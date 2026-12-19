-- Profit Hound: Gold Quests
-- Ranks quests by the gold they pay on completion (#1 = most gold), records where
-- each quest starts and is turned in, and sends them to TomTom (or the game's own
-- map pin) in ranking order.
--
-- WoW Forever has no public quest database, so this learns as you play: every
-- quest you open at a quest giver, carry in your log, turn in, or find with a zone
-- scan is recorded with its gold reward and location. The list is account-wide.
local ADDON, ns = ...

local Q = {}
ns.Quests = Q

-- How trustworthy each gold figure is. A higher one is never overwritten by a lower one.
local SOURCE_RANK = { map = 1, log = 2, dialog = 3, complete = 4, paid = 5 }
Q.SOURCE_LABEL = {
  map = "estimated (zone scan)",
  log = "quest log",
  dialog = "quest giver",
  complete = "turn-in window",
  paid = "actually paid",
}

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local function SafeCall(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d = pcall(fn, ...)
  if ok then return a, b, c, d end
  return nil
end
Q.SafeCall = SafeCall

function Q.PlainMoney(copper)
  copper = tonumber(copper) or 0
  local g = math.floor(copper / 10000)
  local s = math.floor((copper % 10000) / 100)
  local c = copper % 100
  if g > 0 then return string.format("%dg %ds %dc", g, s, c) end
  if s > 0 then return string.format("%ds %dc", s, c) end
  return string.format("%dc", c)
end
local PlainMoney = Q.PlainMoney

function Q.ZoneName(mapID)
  if not mapID then return "Unknown zone" end
  local info = SafeCall(C_Map.GetMapInfo, mapID)
  return (info and info.name) or ("Map " .. mapID)
end
local ZoneName = Q.ZoneName

local function PlayerPos()
  local mapID = SafeCall(C_Map.GetBestMapForUnit, "player")
  if not mapID then return nil end
  local pos = SafeCall(C_Map.GetPlayerMapPosition, mapID, "player")
  if not pos then return mapID end
  local x, y = pos:GetXY()
  return mapID, x, y
end

local function IsCompleted(questID)
  if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
    return SafeCall(C_QuestLog.IsQuestFlaggedCompleted, questID) and true or false
  end
  return false
end

function Q.InLog(questID)
  if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
    return SafeCall(C_QuestLog.GetLogIndexForQuestID, questID) ~= nil
  end
  return false
end
local InLog = Q.InLog

-- Reads by questID only; never changes the quest log's selected quest.
local function LogRewardMoney(questID)
  return tonumber((SafeCall(GetQuestLogRewardMoney, questID)))
end

local function QuestLevel(questID)
  if C_QuestLog and C_QuestLog.GetQuestDifficultyLevel then
    return SafeCall(C_QuestLog.GetQuestDifficultyLevel, questID)
  end
end

local function GetRec(questID)
  local rec = ns.db.quests[questID]
  if not rec then
    rec = { id = questID, money = 0, faction = UnitFactionGroup("player") }
    ns.db.quests[questID] = rec
  end
  rec.seen = time()
  return rec
end

local function SetMoney(rec, copper, source)
  copper = tonumber(copper)
  if not copper then return end
  if source ~= "paid" and copper <= 0 then return end
  if SOURCE_RANK[source] >= (SOURCE_RANK[rec.source or ""] or 0) then
    rec.money = copper
    rec.source = source
  end
end

function Q.CountRecorded()
  local n = 0
  for _ in pairs(ns.db.quests) do n = n + 1 end
  return n
end

---------------------------------------------------------------------------
-- Learning: quest giver, quest log, turn-in, zone scan
---------------------------------------------------------------------------
local function OnQuestDetail()
  local questID = SafeCall(GetQuestID)
  if not questID or questID == 0 then return end
  local rec = GetRec(questID)
  rec.title = SafeCall(GetTitleText) or rec.title
  rec.level = QuestLevel(questID) or rec.level
  SetMoney(rec, SafeCall(GetRewardMoney), "dialog")
  local mapID, x, y = PlayerPos()
  if mapID and x then
    rec.start = { map = mapID, x = x, y = y,
      npc = UnitName("questnpc") or UnitName("npc") or (rec.start and rec.start.npc) }
  end
  ns.Refresh()
end

local function OnQuestComplete()
  local questID = SafeCall(GetQuestID)
  if not questID or questID == 0 then return end
  local rec = GetRec(questID)
  rec.title = SafeCall(GetTitleText) or rec.title
  SetMoney(rec, SafeCall(GetRewardMoney), "complete")
  local mapID, x, y = PlayerPos()
  if mapID and x then
    rec.finish = { map = mapID, x = x, y = y, npc = UnitName("questnpc") or UnitName("npc") }
  end
  ns.Refresh()
end

local function OnQuestTurnedIn(questID, _, money)
  if not questID then return end
  local rec = GetRec(questID)
  SetMoney(rec, money or 0, "paid")
  money = tonumber(money) or 0
  if money > 0 then ns.Fun.OnQuestPaid(rec.title or ("Quest " .. questID), money) end
  ns.Refresh()
end

function Q.ScanLog()
  if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries) then return end
  local n = SafeCall(C_QuestLog.GetNumQuestLogEntries) or 0
  for i = 1, n do
    local info = SafeCall(C_QuestLog.GetInfo, i)
    if info and not info.isHeader and not info.isHidden and info.questID and info.questID > 0 then
      local rec = GetRec(info.questID)
      rec.title = info.title or rec.title
      rec.level = info.level or rec.level
      SetMoney(rec, LogRewardMoney(info.questID), "log")
      if C_QuestLog.GetNextWaypoint then
        local mapID, x, y = SafeCall(C_QuestLog.GetNextWaypoint, info.questID)
        if mapID and x and y then rec.nextStep = { map = mapID, x = x, y = y } end
      end
    end
  end
end

-- Zone scan: records the map's available-quest markers ("!") in your zone and
-- tries to read their gold. Gold from a scan is "estimated" until you open the quest.
function Q.ScanZone()
  local mapID = PlayerPos()
  if not mapID then ns.Print("Can't read your current zone.") return end
  if not (C_QuestLine and C_QuestLine.GetAvailableQuestLines) then
    ns.Print("This client doesn't show available quests on the map. Talk to quest givers instead; every quest you open is recorded.")
    return
  end
  SafeCall(C_QuestLine.RequestQuestLinesForMap, mapID)
  ns.SetStatus("Scanning " .. ZoneName(mapID) .. " for quests...")
  C_Timer.After(1.5, function()
    local lines = SafeCall(C_QuestLine.GetAvailableQuestLines, mapID) or {}
    local found = 0
    for _, q in ipairs(lines) do
      if q.questID and q.x and q.y and not IsCompleted(q.questID) then
        local rec = GetRec(q.questID)
        rec.title = rec.title or q.questName
        if not rec.start then rec.start = { map = mapID, x = q.x, y = q.y } end
        if C_TaskQuest and C_TaskQuest.RequestPreloadRewardData then
          SafeCall(C_TaskQuest.RequestPreloadRewardData, q.questID)
        end
        found = found + 1
      end
    end
    C_Timer.After(1.5, function()
      local priced = 0
      for _, q in ipairs(lines) do
        local rec = q.questID and ns.db.quests[q.questID]
        if rec then
          local m = LogRewardMoney(q.questID)
          if m and m > 0 then SetMoney(rec, m, "map"); priced = priced + 1 end
        end
      end
      ns.Print(string.format("Found %d available quest(s) in %s, %d with a gold reward the map could read.",
        found, ZoneName(mapID), priced))
      ns.SetStatus(nil)
      if priced > 0 then
        ns.Fun.Play("coin")
        if ns.FX and ns.FX.CoinBurst then ns.FX.CoinBurst(10) end
      end
      ns.Refresh()
    end)
  end)
end

---------------------------------------------------------------------------
-- Ranking
---------------------------------------------------------------------------
-- Where to send you: the next step (usually the turn-in) for a quest in your
-- log, otherwise the quest giver.
function Q.Target(rec)
  if InLog(rec.id) then
    if rec.nextStep then return rec.nextStep, "Next step" end
    if rec.finish then return rec.finish, "Turn in" end
  end
  if rec.start then return rec.start, "Pick up" end
  if rec.finish then return rec.finish, "Turn in" end
  return nil, nil
end
local Target = Q.Target

function Q.Ranked()
  local list = {}
  local myFaction = UnitFactionGroup("player")
  local myLevel = UnitLevel("player") or 1
  local here = PlayerPos()
  local o = ns.db.questOpts
  for id, rec in pairs(ns.db.quests) do
    local keep = (rec.money or 0) > 0
    if keep and o.hideCompleted and IsCompleted(id) then keep = false end
    if keep and rec.faction and myFaction and rec.faction ~= myFaction then keep = false end
    if keep and o.hideHigh and rec.level and rec.level > myLevel + (o.levelPad or 3) then keep = false end
    if keep and o.zoneOnly then
      local s, f = rec.start, rec.finish
      keep = (s and s.map == here) or (f and f.map == here) or false
    end
    if keep then list[#list + 1] = rec end
  end
  table.sort(list, function(a, b)
    if a.money ~= b.money then return a.money > b.money end
    return (a.title or "") < (b.title or "")
  end)
  return list
end

-- "Pick up: Marshal Hale - Westfall 56.2, 31.4"
function Q.WhereText(rec, colored)
  local t, kind = Target(rec)
  if not t then return colored and "|cffff8040location not recorded yet|r" or "location not recorded yet" end
  local npc = (kind == "Pick up" and rec.start and rec.start.npc) or (kind == "Turn in" and rec.finish and rec.finish.npc)
  local where = string.format("%s%s %.1f, %.1f", npc and (npc .. " - ") or "", ZoneName(t.map), t.x * 100, t.y * 100)
  if colored then return "|cff80ff80" .. kind .. ":|r " .. where end
  return kind .. ": " .. where
end

function Q.WayLine(rank, rec)
  local t, kind = Target(rec)
  if not t then return nil end
  return string.format("/way %s %.1f %.1f %d. %s - %s (%s)", ZoneName(t.map), t.x * 100, t.y * 100, rank,
    rec.title or ("Quest " .. rec.id), PlainMoney(rec.money), kind)
end

---------------------------------------------------------------------------
-- Waypoints and the quest log
---------------------------------------------------------------------------
local uids = {}

function Q.ClearWaypoints()
  if TomTom then
    for _, uid in ipairs(uids) do SafeCall(TomTom.RemoveWaypoint, TomTom, uid) end
  end
  wipe(uids)
  if C_Map.ClearUserWaypoint then SafeCall(C_Map.ClearUserWaypoint) end
end

local function SetBlizzardPin(t)
  if not (C_Map.CanSetUserWaypointOnMap and C_Map.CanSetUserWaypointOnMap(t.map)) then return false end
  C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(t.map, t.x, t.y))
  if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
    C_SuperTrack.SetSuperTrackedUserWaypoint(true)
  end
  return true
end

local function WaypointTitle(rank, rec, kind)
  return string.format("%d. %s (%s) - %s", rank, rec.title or rec.id, PlainMoney(rec.money), kind)
end

function Q.GoTo(rank, rec)
  local t, kind = Target(rec)
  if not t then ns.Print("No location recorded yet for " .. (rec.title or rec.id) .. ".") return end
  local title = WaypointTitle(rank, rec, kind)
  if TomTom and TomTom.AddWaypoint then
    local uid = TomTom:AddWaypoint(t.map, t.x, t.y,
      { title = title, from = ADDON, persistent = false, minimap = true, world = true })
    if uid then
      table.insert(uids, uid)
      SafeCall(TomTom.SetCrazyArrow, TomTom, uid, 15, title)
    end
  elseif not SetBlizzardPin(t) then
    ns.Print("Can't place a pin on this map.")
    return
  end
  ns.Fun.Play("map")
  ns.Print("Waypoint: " .. title)
end

-- Opens the game's quest log with this quest selected (modern quest log inside
-- the world map, or a classic-style QuestLogFrame). Not in combat.
function Q.OpenInQuestLog(rec)
  if not InLog(rec.id) then return false end
  if InCombatLockdown and InCombatLockdown() then
    ns.Print("The quest log opens after combat; click the quest again then.")
    return false
  end
  if QuestMapFrame_OpenToQuestDetails then
    if pcall(QuestMapFrame_OpenToQuestDetails, rec.id) then return true end
  end
  if QuestLogFrame then
    if C_QuestLog and C_QuestLog.SetSelectedQuest then SafeCall(C_QuestLog.SetSelectedQuest, rec.id) end
    if not QuestLogFrame:IsShown() then
      if ToggleQuestLog then SafeCall(ToggleQuestLog) else SafeCall(ShowUIPanel, QuestLogFrame) end
    end
    local idx = SafeCall(C_QuestLog.GetLogIndexForQuestID, rec.id)
    if idx and QuestLog_SetSelection then SafeCall(QuestLog_SetSelection, idx) end
    if QuestLog_Update then SafeCall(QuestLog_Update) end
    return true
  end
  if ToggleQuestLog then
    if C_QuestLog and C_QuestLog.SetSelectedQuest then SafeCall(C_QuestLog.SetSelectedQuest, rec.id) end
    SafeCall(ToggleQuestLog)
    return true
  end
  return false
end

-- Left-click on a quest row: quest log with the quest selected, plus its waypoint.
function Q.Click(rank, rec)
  if not Q.OpenInQuestLog(rec) and not InLog(rec.id) then
    ns.Print((rec.title or ("Quest " .. rec.id)) .. " isn't in your quest log yet, so here's a waypoint to pick it up.")
  end
  Q.GoTo(rank, rec)
end

-- The ranked list to TomTom, #1 first, with the arrow on #1.
function Q.SendAll()
  local list = Q.Ranked()
  if #list == 0 then ns.Print("No ranked quests to send yet.") return end
  if not (TomTom and TomTom.AddWaypoint) then
    ns.Print("TomTom isn't loaded, so only #1 goes on the map pin. Use Copy /way List for the rest.")
    for i, rec in ipairs(list) do
      local t = Target(rec)
      if t then
        SetBlizzardPin(t)
        ns.Fun.Play("map")
        ns.Print("Pinned #" .. i .. ": " .. (rec.title or rec.id))
        return
      end
    end
    return
  end
  Q.ClearWaypoints()
  local sent, first = 0, nil
  for rank, rec in ipairs(list) do
    if sent >= (ns.db.questOpts.maxWaypoints or 15) then break end
    local t, kind = Target(rec)
    if t then
      local title = WaypointTitle(rank, rec, kind)
      local uid = TomTom:AddWaypoint(t.map, t.x, t.y,
        { title = title, from = ADDON, persistent = false, minimap = true, world = true })
      if uid then
        table.insert(uids, uid)
        sent = sent + 1
        first = first or { uid = uid, title = title }
      end
    end
  end
  if first then SafeCall(TomTom.SetCrazyArrow, TomTom, first.uid, 15, first.title) end
  ns.Fun.Play("coin")
  if ns.FX and ns.FX.CoinBurst then ns.FX.CoinBurst(12) end
  ns.Print(string.format("Sent %d quest waypoint(s) to TomTom in ranking order. Arrow is on #1.", sent))
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local logPending = false
local function QueueLogScan()
  if logPending or not ns.db then return end
  logPending = true
  C_Timer.After(1, function()
    logPending = false
    local ok, err = pcall(Q.ScanLog)
    if not ok then ns.ReportError("quest log scan", err) end
    ns.Refresh()
  end)
end

ns.On("PLAYER_LOGIN", QueueLogScan)
ns.On("QUEST_DETAIL", function() if ns.db then OnQuestDetail() end end)
ns.On("QUEST_COMPLETE", function() if ns.db then OnQuestComplete() end end)
ns.On("QUEST_TURNED_IN", function(...) if ns.db then OnQuestTurnedIn(...) end end)
ns.On("QUEST_ACCEPTED", QueueLogScan)
ns.On("QUEST_LOG_UPDATE", QueueLogScan)
ns.On("ZONE_CHANGED_NEW_AREA", function() ns.Refresh() end)
