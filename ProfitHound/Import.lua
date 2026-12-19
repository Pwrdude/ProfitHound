-- Profit Hound: Import
-- One-time copy of CraftProfit's and Gold Quests' saved data into ProfitHoundDB.
--
-- Each addon's saved data loads only with that addon, so the old ones must be
-- enabled for the first Profit Hound login. The .toc lists them as optional
-- dependencies, which makes them load (with their data) before Profit Hound.
-- After the copy, Settings > Old addons can turn them off.
local ADDON, ns = ...

local Import = {}
ns.Import = Import

local OLD = { "CraftProfit", "GoldQuests" }
local OLD_TITLE = { CraftProfit = "CraftProfit", GoldQuests = "Gold Quests" }

local function copy(v)
  if type(v) ~= "table" then return v end
  local t = {}
  for k, x in pairs(v) do t[k] = copy(x) end
  return t
end

-- Copy every key of src into dst (src wins; dst is a fresh install).
local function overlay(dst, src)
  for k, v in pairs(src) do dst[k] = copy(v) end
end

local function importCraftProfit(db, src)
  for _, key in ipairs({ "prices", "vendor", "recipes", "cooldowns", "vendorItems", "stats", "settings" }) do
    if type(src[key]) == "table" then overlay(db[key], src[key]) end
  end
  if type(src.ledger) == "table" then db.ledger = copy(src.ledger) end
  if type(src.minimap) == "table" then
    db.minimap.angle = src.minimap.angle or db.minimap.angle
    db.minimap.hide = src.minimap.hide and true or false
  end
  db.lastScan = math.max(db.lastScan or 0, tonumber(src.lastScan) or 0)
  db.lastFullScan = math.max(db.lastFullScan or 0, tonumber(src.lastFullScan) or 0)
  ns.fillDefaults(db)   -- restore anything an older CraftProfit didn't have
end

local function importGoldQuests(db, src)
  for id, rec in pairs(src.quests or {}) do
    if not db.quests[id] then db.quests[id] = copy(rec) end
  end
  local o = src.opts or {}
  for _, key in ipairs({ "zoneOnly", "hideHigh", "levelPad", "hideCompleted", "maxWaypoints" }) do
    if o[key] ~= nil then db.questOpts[key] = o[key] end
  end
  local st = src.stats or {}
  db.stats.questEarned = (db.stats.questEarned or 0) + (tonumber(st.earned) or 0)
  db.stats.questTurnIns = (db.stats.questTurnIns or 0) + (tonumber(st.turnedIn) or 0)
  if st.best and (st.best.money or 0) > ((db.stats.bestQuest and db.stats.bestQuest.money) or 0) then
    db.stats.bestQuest = copy(st.best)
  end
end

function Import.Run()
  local db = ns.db
  if not db then return end
  local done = {}
  if not db.imported.CraftProfit and type(CraftProfitDB) == "table" then
    local ok, err = pcall(importCraftProfit, db, CraftProfitDB)
    if ok then db.imported.CraftProfit = time(); done[#done + 1] = "CraftProfit" else ns.ReportError("CraftProfit import", err) end
  end
  if not db.imported.GoldQuests and type(GoldQuestsDB) == "table" then
    local ok, err = pcall(importGoldQuests, db, GoldQuestsDB)
    if ok then db.imported.GoldQuests = time(); done[#done + 1] = "Gold Quests" else ns.ReportError("Gold Quests import", err) end
  end
  if #done > 0 then
    C_Timer.After(3, function()
      ns.Print("Copied your " .. table.concat(done, " and ") .. " data into Profit Hound. " ..
        "Turn the old addons off on the Settings page (Old addons), then log out or reload.")
    end)
  end
end

local function isLoaded(name)
  if C_AddOns and C_AddOns.IsAddOnLoaded then return C_AddOns.IsAddOnLoaded(name) end
  if IsAddOnLoaded then return IsAddOnLoaded(name) end
  return false
end

-- Old addons that are running right now, by display name.
function Import.LoadedOld()
  local list = {}
  for _, name in ipairs(OLD) do
    if isLoaded(name) then list[#list + 1] = OLD_TITLE[name] end
  end
  return list
end

-- Turn the old addons off. Takes effect at the next reload or login.
function Import.DisableOld()
  local off = {}
  for _, name in ipairs(OLD) do
    local fn = (C_AddOns and C_AddOns.DisableAddOn) or DisableAddOn
    if fn and pcall(fn, name) then off[#off + 1] = OLD_TITLE[name] end
  end
  if #off > 0 then
    ns.Print("Turned off " .. table.concat(off, " and ") .. ". They stop loading after you log out or reload.")
  end
  return #off
end
