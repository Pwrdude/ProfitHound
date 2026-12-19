-- Profit Hound: Window
-- Profits   - every craftable item, sorted by profit, filterable by profession.
-- Flips     - vendor items that sell on the AH for more than the vendor charges.
-- Cooldowns - every crafting cooldown on every character, with a live countdown.
-- Gold Quests - quests ranked by the gold they pay, where to find them, TomTom waypoints.
-- Resets    - auctions priced under market: buy out the cheap wall, repost higher,
--             with a price graph and a list of other sellers doing the same.
-- Settings  - every option, also under Options > AddOns > Profit Hound.
-- Look: gold-rush theme all year, Winter Veil touches in season (see Fun.lua),
-- a top-3 podium with medals, glowing rows, coin bursts, sparkles and snowfall.
local ADDON, ns = ...

local ROWS, ROW_H, NCOLS = 15, 20, 6
local FRAME_W, FRAME_H = 680, 560
local TABS_Y, FILTER_Y, HEADER_Y, ROW_TOP = -78, -108, -136, -154
local TEXT_INSET = 40   -- medal + item icon in front of the name
local M = ns.MEDIA

local view = "profit"
local selectedProf          -- nil = all professions
local flipFilter = "all"    -- all / limited / recipes
local sortKey, sortDesc = "profit", true
local data = {}
local statusOverride

local f, listArea, scrollText, rows, headers, emptyText, statusText
local skin = {}   -- themed textures and effects, see build()
local offset = 0   -- first row shown (mouse wheel scrolls the list)
local scanFullBtn, scanRecBtn
local questButtons, questChecks = {}, {}
local SyncAllSettings   -- defined with the Settings page below
local tabs = {}
local profButtons, filterButtons = {}, {}
local resetFilter = "queue"   -- queue / post / watch / rivals
local resetFilterButtons, resetWidgets, resetButtons = {}, {}, {}
local resetBuyBtn

local COLS = {
  profit = {
    { "Item", 270, "name" }, { "Sell (each)", 90, "sell" }, { "Mat cost", 90, "cost" },
    { "Profit", 90, "profit" }, { "Margin", 60, "margin" }, { "", 0 },
  },
  flips = {
    { "Item", 230, "name" }, { "Vendor", 75, "buy" }, { "AH", 75, "ah" },
    { "Profit", 80, "profit" }, { "Margin", 55, "margin" }, { "Stock", 100, "stockSort" },
  },
  cd = {
    { "Cooldown", 270, "name" }, { "Character", 130, "char" }, { "Profession", 110, "prof" },
    { "Ready in", 100, "remain" }, { "", 0 }, { "", 0 },
  },
  quests = {
    { "Quest", 236, "name" }, { "Where to find it", 312, "where", "LEFT" }, { "Gold paid", 100, "money" },
    { "", 0 }, { "", 0 }, { "", 0 },
  },
}

-- The Resets tab has four lists; COLS.resets is set to the one showing.
local RESET_COLS = {
  queue  = { { "Item", 230, "name" }, { "Qty", 50, "qty" }, { "You pay", 95, "cost" },
             { "Post at (each)", 95, "target" }, { "Profit", 90, "profit" }, { "", 88, "order" } },
  post   = { { "Item", 230, "name" }, { "Qty", 50, "qty" }, { "", 0 },
             { "Post at (each)", 120, "target" }, { "After cut", 100, "profit" }, { "Where", 148, "status" } },
  watch  = { { "Item", 230, "name" }, { "Max buy", 95, "maxBuy" }, { "Reset at", 95, "reset" },
             { "Lowest now", 100, "floor" }, { "Rivals", 60, "rivals" }, { "Checked", 68, "seen" } },
  rivals = { { "Seller", 230, "name" }, { "Resets", 70, "resets" }, { "Controls", 80, "dominant" },
             { "Items", 60, "items" }, { "Last seen", 120, "last" }, { "", 88 } },
}
local RESET_SORT = { queue = { "order", false }, post = { "profit", true }, watch = { "name", false },
                     rivals = { "resets", true } }
COLS.resets = RESET_COLS.queue

local DEFAULT_SORT = {
  profit = { "profit", true }, flips = { "profit", true }, cd = { "remain", false }, quests = { "money", true },
  resets = { "order", false },
}
local QUEST_ICON_NEW = "Interface\\GossipFrame\\AvailableQuestIcon"
local QUEST_ICON_LOG = "Interface\\GossipFrame\\ActiveQuestIcon"

---------------------------------------------------------------------------
-- Data
---------------------------------------------------------------------------
local function sortData()
  table.sort(data, function(a, b)
    local x, y = a[sortKey], b[sortKey]
    if x == nil and y == nil then return (a.name or "") < (b.name or "") end
    if x == nil then return false end
    if y == nil then return true end
    if x == y then return (a.name or "") < (b.name or "") end
    if sortDesc then return x > y end
    return x < y
  end)
end

-- Text and sort value for the Stock column.
local function stockInfo(v)
  if not v.limited then return "|cff999999unlimited|r", 3 end
  if (v.stock or 0) > 0 then
    return string.format("|cff40ff40%d left|r |cff999999%s|r", v.stock, ns.Ago(v.seen):gsub(" ago", "")), 0
  end
  local back = ns.Vendor.RestockIn(v)
  if back and back > 0 then return "|cffffd200back ~" .. ns.Duration(back) .. "|r", 1 end
  if back then return "|cff40ff40check now|r", 0 end
  return "|cffff8040sold out|r", 2
end

local function buildData()
  wipe(data)
  if view == "profit" then
    for prof, list in pairs(ns.db.recipes) do
      if not selectedProf or selectedProf == prof then
        for _, r in pairs(list) do
          if r.itemID then
            local ev = ns.EvaluateRecipe(r)
            if not (ns.db.settings.hideUnpriced and not ev.profit) then
              data[#data + 1] = {
                name = r.itemName or r.name, link = r.link, recipe = r, ev = ev, prof = prof,
                sell = ev.sell, cost = ev.cost, profit = ev.profit, margin = ev.margin,
                icon = ns.ItemIcon(r.itemID),
              }
            end
          end
        end
      end
    end
  elseif view == "flips" then
    for _, row in ipairs(ns.Vendor.FlipRows(flipFilter)) do
      row.stockText, row.stockSort = stockInfo(row.v)
      data[#data + 1] = row
    end
  elseif view == "resets" then
    for _, row in ipairs(ns.Resets.Rows(resetFilter)) do data[#data + 1] = row end
  elseif view == "quests" then
    local Q = ns.Quests
    for rank, rec in ipairs(Q.Ranked()) do
      local inLog = Q.InLog(rec.id)
      data[#data + 1] = {
        quest = rec, questRank = rank, rank = rank <= 3 and rank or nil,
        name = (rec.title or ("Quest " .. rec.id)) .. (rec.level and (" |cff999999[" .. rec.level .. "]|r") or ""),
        inLog = inLog, where = Q.WhereText(rec, false), whereText = Q.WhereText(rec, true),
        money = rec.money, icon = inLog and QUEST_ICON_LOG or QUEST_ICON_NEW,
      }
    end
  else
    for _, row in ipairs(ns.CooldownRows()) do data[#data + 1] = row end
  end
  sortData()

  -- Podium: the three most profitable rows get gold, silver and bronze,
  -- wherever the current sort puts them. (Gold Quests ranks by gold above.)
  if view == "profit" or view == "flips" then
    local best = {}
    for _, d in ipairs(data) do
      d.rank = nil
      if d.profit and d.profit > 0 then best[#best + 1] = d end
    end
    table.sort(best, function(a, b) return a.profit > b.profit end)
    for r = 1, math.min(3, #best) do best[r].rank = r end
  end
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
local MEDAL_GLOW = { { 1, 0.78, 0.2 }, { 0.8, 0.85, 0.95 }, { 0.85, 0.5, 0.25 } }

local function layoutColumns()
  COLS.resets = RESET_COLS[resetFilter]
  local cols = COLS[view]
  local x = 0
  for c = 1, NCOLS do
    local col = cols[c]
    local h = headers[c]
    h:ClearAllPoints()
    h:SetPoint("TOPLEFT", f, "TOPLEFT", 16 + x + (c == 1 and TEXT_INSET or 0), HEADER_Y)
    h:SetSize(math.max(col[2] - (c == 1 and TEXT_INSET or 0), 1), 18)
    local arrow = (col[3] and col[3] == sortKey) and (sortDesc and " |cffffd200v|r" or " |cffffd200^|r") or ""
    h.text:SetText(col[1] .. arrow)
    h.text:SetJustifyH(col[4] or (c == 1 and "LEFT" or "RIGHT"))
    h.key = col[3]
    h:SetShown(col[2] > 0)
    for i = 1, ROWS do
      local fs = rows[i].cells[c]
      fs:ClearAllPoints()
      local inset = (c == 1) and TEXT_INSET or 0
      fs:SetPoint("LEFT", rows[i], "LEFT", x + inset, 0)
      fs:SetWidth(math.max(col[2] - inset - 6, 1))
      fs:SetJustifyH(col[4] or (c == 1 and "LEFT" or "RIGHT"))
      fs:SetShown(col[2] > 0)
    end
    x = x + col[2]
  end
end

local function setProfButtons()
  local profs = {}
  for p in pairs(ns.db.recipes) do profs[#profs + 1] = p end
  table.sort(profs)
  table.insert(profs, 1, "All")
  for i, p in ipairs(profs) do
    local b = profButtons[i]
    if not b then
      b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
      b:SetSize(100, 20)
      b:SetPoint("TOPLEFT", f, "TOPLEFT", 16 + (i - 1) * 104, FILTER_Y)
      b:SetScript("OnClick", function(self)
        selectedProf = (self.prof ~= "All") and self.prof or nil
        offset = 0
        ns.Fun.Play("click")
        ns.Refresh()
      end)
      profButtons[i] = b
    end
    b.prof = p
    b:SetText(p)
    if (p == "All" and not selectedProf) or p == selectedProf then b:LockHighlight() else b:UnlockHighlight() end
    b:SetShown(view == "profit" and i <= 6)
  end
  for i = #profs + 1, #profButtons do profButtons[i]:Hide() end

  for _, b in ipairs(filterButtons) do
    b:SetShown(view == "flips")
    if b.key == flipFilter then b:LockHighlight() else b:UnlockHighlight() end
  end
  for key, cb in pairs(questChecks) do
    cb:SetShown(view == "quests")
    cb:SetChecked(ns.db.questOpts[key])
  end
  for _, b in ipairs(resetFilterButtons) do
    b:SetShown(view == "resets")
    if b.key == resetFilter then b:LockHighlight() else b:UnlockHighlight() end
  end
  for _, w in ipairs(resetWidgets) do w:SetShown(view == "resets") end
end

local function setStatus()
  local quests = view == "quests"
  local resets = view == "resets"
  statusText:SetPoint("RIGHT", f, "RIGHT", quests and -380 or resets and -450 or -250, 0)
  if statusOverride then
    statusText:SetText("|cffffd200" .. statusOverride .. "|r")
  elseif quests then
    local txt = string.format("%d ranked / %d quests recorded", #data, ns.Quests.CountRecorded())
    if not TomTom then txt = txt .. "\n|cffff8040TomTom not loaded - map pin only|r" end
    statusText:SetText(txt)
  elseif view == "profit" or view == "flips" then
    local n = 0
    for _ in pairs(ns.db.prices) do n = n + 1 end
    local txt = string.format("Prices: %d items, updated %s", n, ns.Ago(ns.db.lastScan))
    if view == "flips" then
      local l = ns.Vendor.Ledger(7)
      txt = txt .. string.format("\nFlips 7d: spent %s, earned %s, net %s",
        ns.Money(l.spent), ns.Money(l.earned), ns.Money(l.net))
    elseif not ns.ahOpen then
      txt = txt .. "  |cff999999(open the AH to scan)|r"
    end
    statusText:SetText(txt)
  elseif resets then
    statusText:SetText(ns.Resets.StatusText())
  elseif view == "settings" then
    statusText:SetText("Changes are saved right away.")
  else
    statusText:SetText("Open a profession to refresh its cooldowns. Alerts fire on any character.")
  end
  local canScan = ns.ahOpen and not ns.Scanner.IsScanning()
  local wait = ns.Scanner.FullScanReadyIn()
  scanFullBtn:SetText(wait > 0 and ("Full in " .. math.ceil(wait / 60) .. "m") or "Full Scan")
  scanFullBtn:SetEnabled(canScan and wait == 0)
  scanRecBtn:SetEnabled(canScan)
  scanRecBtn:SetText(view == "flips" and "Scan Flips" or "Scan Recipes")
  scanFullBtn:SetShown(view == "profit" or view == "flips" or resets)
  scanRecBtn:SetShown(view == "profit" or view == "flips")
  for _, b in ipairs(questButtons) do b:SetShown(quests) end
  for _, b in ipairs(resetButtons) do b:SetShown(resets) end
  if resetBuyBtn then resetBuyBtn:SetText(ns.Resets.BuyLabel()) end
  skin.trophy:SetText(ns.Fun.TrophyText(view))
end

-- One cell of the Resets tab.
local MONEY_KEYS = { cost = true, target = true, profit = true, floor = true }
local function resetCell(d, key)
  if not key then return "" end
  local v = d[key]
  if key == "order" then return d.status or "" end
  if key == "maxBuy" then return v and ns.Money(v) or "|cff999999any|r" end
  if key == "reset" then return v and ns.Money(v) or "|cff999999auto|r" end
  if MONEY_KEYS[key] then return v and ns.Money(v) or "" end
  if key == "seen" or key == "last" then return v and ns.Ago(v):gsub(" ago", "") or "" end
  if v == nil then return "" end
  return tostring(v)
end

local function pct(m)
  if not m then return "" end
  return string.format("%s%d%%|r", m >= 0 and "|cff40ff40" or "|cffff4040", math.floor(m * 100 + 0.5))
end

-- Turn a row's glow on (r,g,b) or off (nil).
local function setGlow(row, color)
  if color then
    row.glow:SetVertexColor(color[1], color[2], color[3])
    row.glow:Show()
    if row.glowAnim and not row.glowAnim:IsPlaying() then row.glowAnim:Play() end
  else
    if row.glowAnim then row.glowAnim:Stop() end
    row.glow:Hide()
  end
end

local function drawRows()
  offset = math.max(0, math.min(offset, #data - ROWS))
  local off = offset
  if #data > ROWS then
    scrollText:SetText(string.format("%d-%d of %d  (mouse wheel to scroll)", off + 1, math.min(off + ROWS, #data), #data))
  else
    scrollText:SetText(#data > 0 and (#data .. " rows") or "")
  end
  for i = 1, ROWS do
    local row, d = rows[i], data[i + off]
    row.data = d
    if d then
      local c = row.cells
      row.icon:SetTexture(d.icon)
      c[1]:SetText(d.link or d.name)
      if d.rank then
        row.medal:SetTexture(M .. "Medal" .. d.rank)
        row.medal:Show()
        setGlow(row, MEDAL_GLOW[d.rank])
      else
        row.medal:Hide()
        setGlow(row, nil)
      end
      if view == "profit" then
        c[2]:SetText(ns.Money(d.sell))
        c[3]:SetText(d.cost and ns.Money(d.cost) or "|cffff8040missing|r")
        c[4]:SetText(ns.Money(d.profit))
        c[5]:SetText(pct(d.margin))
        c[6]:SetText("")
      elseif view == "resets" then
        local cols = COLS.resets
        for k = 2, NCOLS do c[k]:SetText(resetCell(d, cols[k][3])) end
        setGlow(row, d.isNext and { 0.25, 1, 0.35 } or nil)
      elseif view == "quests" then
        if not d.rank then
          row.medal:Hide()
        end
        c[1]:SetText(d.name .. (d.inLog and "  |cffffff66(in log)|r" or ""))
        c[2]:SetText(d.whereText)
        c[3]:SetText(ns.Money(d.money) .. (d.quest.source == "map" and " |cff999999est.|r" or ""))
        c[4]:SetText("")
        c[5]:SetText("")
        c[6]:SetText("")
      elseif view == "flips" then
        c[2]:SetText(ns.Money(d.buy))
        c[3]:SetText(ns.Money(d.ah))
        c[4]:SetText(ns.Money(d.profit))
        c[5]:SetText(pct(d.margin))
        c[6]:SetText(d.stockText)
      else
        local ready = d.remain <= 0
        c[2]:SetText(d.char)
        c[3]:SetText(d.prof or "")
        c[4]:SetText(ready and "|cff40ff40Ready!|r" or ns.Duration(d.remain))
        c[5]:SetText("")
        c[6]:SetText("")
        setGlow(row, ready and { 0.25, 1, 0.35 } or nil)
      end
      row:Show()
    else
      setGlow(row, nil)
      row:Hide()
    end
  end
  if #data == 0 then
    local msg
    if view == "profit" then
      msg = "No recipes yet.\n\nOpen each of your profession windows once so Profit Hound can learn your recipes,\nthen open the auction house and press Full Scan or Scan Recipes.\n\nVisiting a trade goods vendor teaches it vendor prices for thread, vials and so on."
    elseif view == "resets" then
      msg = ({
        queue  = "Nothing queued.\n\nAdd items on the Watchlist (shift-click an item into the box above, then Add),\n" ..
                 "or press Full Scan to look at every item. Then press Find Resets: it checks live prices\n" ..
                 "and queues the buys that clear your limits (set them on the Settings tab).\n\n" ..
                 "Buy Next buys one at a time; your purchases arrive in the mailbox, then Post Next relists them.",
        post   = "Nothing waiting to post.\n\nItems you buy on the Buy Queue show up here until you post them.",
        watch  = "Your watchlist is empty.\n\nShift-click an item into the Item box above (or type its ID), set a\n" ..
                 "max buy price and a reset price if you want (blank = automatic), then press Add.",
        rivals = "No rivals spotted yet.\n\nThey appear when an item's cheap stock vanishes between two of your checks\n" ..
                 "and one seller owns most of the new lowest listings, or when a full scan shows\n" ..
                 "one seller holding half of an item's listings.",
      })[resetFilter]
    elseif view == "quests" then
      msg = "No ranked quests yet.\n\nTalk to quest givers, keep quests in your log, or press Scan Zone.\n" ..
        "Every quest with a gold reward is recorded and ranked here, #1 first.\n\n" ..
        "Click a quest to open it in your quest log; right-click for just its waypoint."
    elseif view == "flips" then
      msg = "No vendor items yet.\n\nTalk to vendors as you travel: every item they sell is recorded, including\nlimited-stock recipes and when they restock. Then open the auction house\nand press Full Scan or Scan Flips to see what sells for more than the vendor price."
    else
      msg = "No cooldown crafts found yet.\n\nOpen the profession that has them (Tailoring for Mooncloth, Alchemy for transmutes)\nor carry a Salt Shaker, and the timers will appear here."
    end
    emptyText:SetText(msg)
    emptyText:Show()
  else
    emptyText:Hide()
  end
end

function ns.Refresh()
  if not f or not f:IsShown() then return end
  for key, t in pairs(tabs) do
    if key == view then t:LockHighlight() else t:UnlockHighlight() end
  end
  skin.settings:SetShown(view == "settings")
  if view == "settings" then
    wipe(data)
    setProfButtons()
    setStatus()
    SyncAllSettings()
    return
  end
  buildData()
  layoutColumns()
  setProfButtons()
  setStatus()
  drawRows()
end

function ns.SetStatus(msg)
  statusOverride = msg
  if f and f:IsShown() then setStatus() end
end

---------------------------------------------------------------------------
-- Tooltips
---------------------------------------------------------------------------
local W = { 1, 1, 1 }
local function line(l, r, lc)
  lc = lc or W
  GameTooltip:AddDoubleLine(l, r, lc[1], lc[2], lc[3], 1, 1, 1)
end

local function craftTooltip(d)
  local ev = d.ev
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("Profit Hound - " .. d.prof, 0.2, 1, 0.6)
  for _, re in ipairs(d.recipe.reagents or {}) do
    local cost, src = ns.GetMatCost(re.id)
    line(re.count .. "x " .. re.name,
      cost and (ns.Money(cost * re.count) .. " |cff999999" .. src .. "|r") or "|cffff4040no price|r")
  end
  if ev.made ~= 1 then line("Makes (average)", tostring(ev.made)) end
  line("Sale after " .. math.floor(ns.db.settings.ahCut * 100 + 0.5) .. "% AH cut", ns.Money(ev.revenue))
  line("Profit per craft", ns.Money(ev.profit), { 1, 0.82, 0 })
  if ev.sellTime then line("Sell price seen", ns.Ago(ev.sellTime), { 0.6, 0.6, 0.6 }) end
end

local function flipTooltip(d)
  local v = d.v
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("Profit Hound - vendor flip", 0.2, 1, 0.6)
  local where = v.zone or ""
  if v.x then where = string.format("%s (%.1f, %.1f)", where, v.x, v.y) end
  line("Sold by", (v.npc or "?") .. "  |cff999999" .. where .. "|r")
  line("Vendor price (each)", ns.Money(v.price))
  if v.stack and v.stack > 1 then line("Sold in stacks of", tostring(v.stack)) end
  if v.limited then
    line("Limited stock", (v.stock or 0) .. " when last seen " .. ns.Ago(v.seen))
    if v.restockEst then line("Restocks within", "~" .. ns.Duration(v.restockEst)) end
    GameTooltip:AddLine("Stock is shared by everyone on your layer.", 0.6, 0.6, 0.6)
  end
  if d.ah then
    line("AH price (each)", ns.Money(d.ah))
    line("Listed on AH", tostring(d.listed or "?") .. " |cff999999seen " .. ns.Ago(d.ahTime) .. "|r")
    line("Profit after " .. math.floor(ns.db.settings.ahCut * 100 + 0.5) .. "% cut", ns.Money(d.profit), { 1, 0.82, 0 })
    local sellPrice = select(11, ns.GetItemInfo(d.id))
    if sellPrice and sellPrice > 0 then
      line("Deposit at risk (24h)", ns.Money(math.max(1, sellPrice * 0.10)), { 0.6, 0.6, 0.6 })
    end
  else
    GameTooltip:AddLine("No AH price yet - scan while the auction house is open.", 1, 0.5, 0.25)
  end
  local l = ns.Vendor.Ledger(30, v.name)
  if l.bought > 0 or l.sold > 0 then
    line("Your flips (30d)", string.format("bought %d, sold %d, net %s", l.bought, l.sold, ns.Money(l.net)))
  end
end

local function questTooltip(d)
  local r, Q = d.quest, ns.Quests
  GameTooltip:AddLine(string.format("#%d  %s", d.questRank, r.title or r.id), 1, 0.82, 0)
  GameTooltip:AddDoubleLine("Gold reward", ns.Money(r.money), 1, 1, 1, 1, 1, 1)
  GameTooltip:AddDoubleLine("Gold figure from", Q.SOURCE_LABEL[r.source] or "?", 1, 1, 1, 0.7, 0.7, 0.7)
  if r.level then GameTooltip:AddDoubleLine("Quest level", tostring(r.level), 1, 1, 1, 1, 1, 1) end
  for _, p in ipairs({ { r.start, "Starts", 0.6, 1, 0.6 }, { r.finish, "Turn in", 0.6, 0.8, 1 } }) do
    local t = p[1]
    if t then
      GameTooltip:AddLine(string.format("%s: %s%s  %.1f, %.1f", p[2], t.npc and (t.npc .. ", ") or "",
        Q.ZoneName(t.map), t.x * 100, t.y * 100), p[3], p[4], p[5])
    end
  end
  if d.inLog then
    GameTooltip:AddLine("In your quest log", 1, 1, 0.4)
    GameTooltip:AddLine("Click: open it in your quest log and set a waypoint.", 0.5, 0.5, 0.5)
  else
    GameTooltip:AddLine("Click: set a waypoint to pick it up.", 0.5, 0.5, 0.5)
  end
  GameTooltip:AddLine("Right-click: waypoint only.", 0.5, 0.5, 0.5)
end

local function rowOnEnter(self)
  local d = self.data
  if not d then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  if d.quest then
    questTooltip(d)
    GameTooltip:Show()
    return
  end
  if d.resetRow then
    local hl = d.link and d.link:match("|H(.-)|h")
    if hl then GameTooltip:SetHyperlink(hl) else GameTooltip:AddLine(d.name, 1, 1, 1) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Profit Hound - resets", 0.2, 1, 0.6)
    if d.resetRow == "queue" then
      local e = d.entry
      line("Buy", string.format("%dx for %s", e.qty, ns.Money(e.cost)))
      if e.kind == "commodity" then line("Highest price paid (each)", ns.Money(e.maxUnit)) end
      line("Post at (each)", ns.Money(e.target))
      line("Profit after " .. math.floor(ns.db.settings.ahCut * 100 + 0.5) .. "% cut", ns.Money(e.profit), { 1, 0.82, 0 })
      GameTooltip:AddLine("Right-click: skip this buy.", 0.5, 0.5, 0.5)
    elseif d.resetRow == "watch" then
      GameTooltip:AddLine("Right-click: stop watching.", 0.5, 0.5, 0.5)
    end
    local rv = d.itemID and ns.Resets.RivalsFor(d.itemID) or {}
    if #rv > 0 then GameTooltip:AddLine("Rivals here: " .. table.concat(rv, ", "), 1, 0.5, 0.5, true) end
    if d.resetRow == "rival" then
      GameTooltip:AddLine("Seen resetting " .. d.resets .. " time(s) and controlling " .. d.dominant .. " market(s).", 1, 1, 1, true)
    else
      GameTooltip:AddLine("Click: price graph. Shift-click: link in chat.", 0.5, 0.5, 0.5)
    end
    GameTooltip:Show()
    return
  end
  local link = d.link and d.link:match("|H(.-)|h")
  if link then GameTooltip:SetHyperlink(link) else GameTooltip:AddLine(d.name, 1, 1, 1) end
  if d.recipe then craftTooltip(d) elseif d.v then flipTooltip(d) end
  if d.link then GameTooltip:AddLine("Shift-click to link in chat.", 0.5, 0.5, 0.5) end
  GameTooltip:Show()
end

---------------------------------------------------------------------------
-- Animation helpers (all guarded, so an API difference only loses the effect)
---------------------------------------------------------------------------
local function alphaAnim(ag, from, to, dur, order, delay)
  local a = ag:CreateAnimation("Alpha")
  if a.SetFromAlpha then a:SetFromAlpha(from); a:SetToAlpha(to) else a:SetChange(to - from) end
  a:SetDuration(dur)
  if order then a:SetOrder(order) end
  if delay then a:SetStartDelay(delay) end
  return a
end

local function scaleAnim(ag, from, to, dur, order)
  local a = ag:CreateAnimation("Scale")
  if a.SetScaleFrom then a:SetScaleFrom(from, from); a:SetScaleTo(to, to) else a:SetScale(to / from, to / from) end
  a:SetDuration(dur)
  if order then a:SetOrder(order) end
  return a
end

-- A sparkle that twinkles forever, starting after `delay` seconds.
local function twinkle(tex, delay, period)
  local ok = pcall(function()
    local ag = tex:CreateAnimationGroup()
    ag:SetLooping("REPEAT")
    alphaAnim(ag, 0, 1, 0.35, 1, delay)
    scaleAnim(ag, 0.4, 1.2, 0.35, 1)
    alphaAnim(ag, 1, 0, 0.6, 2)
    alphaAnim(ag, 0, 0, period or 2.5, 3)
    tex:SetAlpha(0)
    ag:Play()
  end)
  if not ok then tex:SetAlpha(0.8) end
end

ns.FX = {}

-- Gold coins pop out of the title icon and fall away.
function ns.FX.CoinBurst(n)
  if not f or not f:IsShown() or not skin.coins then return end
  for i = 1, math.min(n or 10, #skin.coins) do
    local c = skin.coins[i]
    if c.anim then
      C_Timer.After((i - 1) * 0.05, function()
        c.anim:Stop()
        c.move:SetOffset(math.random(-60, 260), math.random(-220, -40))
        c:SetAlpha(1)
        c:Show()
        c.anim:Play()
      end)
    end
  end
end

---------------------------------------------------------------------------
-- Snowfall (Winter Veil): drifting flakes behind the list
---------------------------------------------------------------------------
local FLAKES = 34
local function resetFlake(fl, top)
  local w, h = FRAME_W - 16, FRAME_H - 16
  fl.x = math.random(0, w)
  fl.y = top and -math.random(0, 40) or -math.random(0, h)
  fl.speed = math.random(14, 38)
  fl.sway = math.random() * 2 * math.pi
  local sz = math.random(6, 14)
  fl:SetSize(sz, sz)
  fl:SetAlpha(0.25 + math.random() * 0.55)
end

local function snowStep(_, dt)
  local h = FRAME_H - 16
  for _, fl in ipairs(skin.flakes) do
    fl.y = fl.y - fl.speed * dt
    fl.sway = fl.sway + dt * 1.3
    if -fl.y > h then resetFlake(fl, true) end
    fl:ClearAllPoints()
    fl:SetPoint("TOPLEFT", skin.snow, "TOPLEFT", fl.x + math.sin(fl.sway) * 8, fl.y)
  end
end

---------------------------------------------------------------------------
-- Theme: gold rush all year, Winter Veil in season
---------------------------------------------------------------------------
function ns.ApplyTheme()
  if not f then return end
  local winter = ns.Fun.IsWinterVeil()
  skin.bg:SetTexture(M .. (winter and "BackgroundWinter" or "Background"))
  skin.banner:SetTexture(M .. (winter and "BannerWinter" or "Banner"))
  if winter then skin.title:SetTextColor(1, 0.97, 0.92) else skin.title:SetTextColor(1, 0.84, 0.3) end
  skin.ribbon:SetShown(winter)
  skin.hollyL:SetShown(winter)
  skin.hollyR:SetShown(winter)
  local snowOn = winter and ns.db.settings.snow
  skin.snow:SetShown(snowOn)
  skin.snow:SetScript("OnUpdate", snowOn and snowStep or nil)
  if f.SetBackdropBorderColor then
    if winter then f:SetBackdropBorderColor(0.85, 0.92, 1) else f:SetBackdropBorderColor(1, 0.78, 0.3) end
  end
end

---------------------------------------------------------------------------
-- Build the frame (once, on first open)
---------------------------------------------------------------------------
local function button(parent, w, h, text, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, h)
  b:SetText(text)
  b:SetScript("OnClick", onClick)
  return b
end

local function setFancyFont(fs, size)
  fs:SetFontObject("GameFontNormalLarge")
  pcall(fs.SetFont, fs, "Fonts\\MORPHEUS.TTF", size, "OUTLINE")
end

---------------------------------------------------------------------------
-- Settings: one set of controls, built into the window's Settings tab and into
-- the game's Options > AddOns > Profit Hound panel. No slash commands needed.
---------------------------------------------------------------------------
local settingsSyncs = {}

SyncAllSettings = function()
  for _, fn in ipairs(settingsSyncs) do fn() end
end

local function SettingsChanged()
  SyncAllSettings()
  ns.ApplyTheme()
  if ns.UpdateMinimapButton then ns.UpdateMinimapButton() end
  ns.Refresh()
end

local function BuildSettings(p)
  local syncs = {}
  local L, R = 16, 336          -- the two columns
  local function tip(w, text)
    w:HookScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine(text, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    w:HookScript("OnLeave", function() GameTooltip:Hide() end)
  end
  local function section(x, y, text)
    local fs = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("TOPLEFT", x, y)
    fs:SetText(text)
    local ln = p:CreateTexture(nil, "ARTWORK")
    ln:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -3)
    ln:SetSize(296, 1)
    ln:SetColorTexture(1, 0.78, 0.3, 0.6)
  end
  local function check(x, y, label, get, set, help)
    local cb = CreateFrame("CheckButton", nil, p, "UICheckButtonTemplate")
    cb:SetSize(22, 22)
    cb:SetPoint("TOPLEFT", x + 4, y)
    local fs = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("LEFT", cb, "RIGHT", 3, 0)
    fs:SetText(label)
    cb:SetScript("OnClick", function(self)
      set(self:GetChecked() and true or false)
      ns.Fun.Play("click")
      SettingsChanged()
    end)
    if help then tip(cb, help) end
    syncs[#syncs + 1] = function() cb:SetChecked(get()) end
  end
  local function stepper(x, y, label, get, set, lo, hi, help)
    local fs = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", x + 8, y - 5)
    fs:SetText(label)
    local val = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    val:SetPoint("TOPLEFT", x + 236, y - 4)
    val:SetWidth(30)
    val:SetJustifyH("CENTER")
    local function step(d)
      set(math.max(lo, math.min(hi, get() + d * (IsShiftKeyDown() and 5 or 1))))
      ns.Fun.Play("click")
      SettingsChanged()
    end
    local minus = button(p, 24, 20, "-", function() step(-1) end)
    minus:SetPoint("RIGHT", val, "LEFT", -2, 0)
    local plus = button(p, 24, 20, "+", function() step(1) end)
    plus:SetPoint("LEFT", val, "RIGHT", 2, 0)
    if help then tip(minus, help); tip(plus, help) end
    syncs[#syncs + 1] = function() val:SetText(tostring(get())) end
  end
  -- A button that asks by turning red: click again within 5 seconds to confirm.
  local function confirmButton(x, y, w, label, onConfirm, help)
    local b, armed
    b = button(p, w, 22, label, function()
      ns.Fun.Play("click")
      if not armed then
        armed = true
        b:SetText("|cffff4040Click again to confirm|r")
        C_Timer.After(5, function() if armed then armed = false; b:SetText(label) end end)
      else
        armed = false
        b:SetText(label)
        onConfirm()
        SettingsChanged()
      end
    end)
    b:SetPoint("TOPLEFT", x + 6, y)
    if help then tip(b, help) end
    return b
  end
  local S, O = function() return ns.db.settings end, function() return ns.db.questOpts end

  -- Left column: look and sound, Gold Quests
  section(L, -10, "Look and sound")
  local fl = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  fl:SetPoint("TOPLEFT", L + 8, -36)
  fl:SetText("Winter Veil look")
  local modeBtns = {}
  for i, m in ipairs({ { "auto", "Auto" }, { "on", "On" }, { "off", "Off" } }) do
    local b = button(p, 56, 20, m[2], function()
      S().festive = m[1]
      ns.Fun.Play("click")
      SettingsChanged()
    end)
    b:SetPoint("TOPLEFT", L + 112 + (i - 1) * 60, -32)
    b.mode = m[1]
    modeBtns[i] = b
  end
  tip(modeBtns[1], "Auto turns on snow, holly and the candy-cane ribbon from Dec 15 to Jan 2.")
  syncs[#syncs + 1] = function()
    for _, b in ipairs(modeBtns) do
      if b.mode == S().festive then b:LockHighlight() else b:UnlockHighlight() end
    end
  end
  check(L, -58, "Falling snow (during Winter Veil)", function() return S().snow end, function(v) S().snow = v end)
  check(L, -80, "Sounds (coins, alerts, record paydays)", function() return S().alertSound end,
    function(v) S().alertSound = v end, "Also the sound when a crafting cooldown is ready.")
  check(L, -102, "Show minimap button", function() return not ns.db.minimap.hide end,
    function(v) ns.db.minimap.hide = not v end,
    "Left-click opens Profit Hound. Right-click opens the cooldowns. Drag to move it.")

  section(L, -136, "Gold Quests")
  check(L, -160, "Hide quests already completed", function() return O().hideCompleted end,
    function(v) O().hideCompleted = v end)
  check(L, -182, "Hide quests too far above my level", function() return O().hideHigh end,
    function(v) O().hideHigh = v end)
  stepper(L, -206, "Levels above me that still count", function() return O().levelPad end,
    function(v) O().levelPad = v end, 0, 10,
    "A quest more than this many levels above you is hidden when the box above is checked.")
  stepper(L, -230, "Quests to send to TomTom at once", function() return O().maxWaypoints end,
    function(v) O().maxWaypoints = v end, 1, 50, "Send to TomTom adds this many, #1 first. Shift-click: 5 at a time.")
  local cw = button(p, 130, 22, "Clear Waypoints", function() ns.Fun.Play("click"); ns.Quests.ClearWaypoints() end)
  cw:SetPoint("TOPLEFT", L + 6, -258)
  tip(cw, "Removes the quest waypoints Profit Hound added to TomTom and the map pin.")
  confirmButton(L + 136, -258, 160, "Clear Recorded Quests", function()
    wipe(ns.db.quests)
    ns.Print("Recorded quests cleared. Your gold stats are kept.")
  end, "Deletes the recorded quest list so it can be rebuilt. Click twice to confirm.")

  -- Right column: auction house, saved data, old addons
  section(R, -10, "Auction house and crafting")
  check(R, -34, "Open next to the auction house", function() return S().openWithAH end,
    function(v) S().openWithAH = v end)
  check(R, -56, "Hide items without an auction price", function() return S().hideUnpriced end,
    function(v) S().hideUnpriced = v end)
  stepper(R, -82, "Auction house cut (%)", function() return math.floor((S().ahCut or 0.05) * 100 + 0.5) end,
    function(v) S().ahCut = v / 100 end, 0, 25, "5 at your faction's auction house, 15 at neutral ones.")

  section(R, -116, "Saved data")
  confirmButton(R, -140, 180, "Clear Auction Prices", function()
    wipe(ns.db.prices); ns.db.lastScan = 0
    ns.Print("Auction prices cleared.")
  end, "Forgets every scanned auction price. Click twice to confirm.")
  confirmButton(R, -166, 180, "Clear Flip Ledger", function()
    ns.db.ledger = { buys = {}, sales = {}, seenMail = {} }
    ns.Print("Flip ledger cleared.")
  end, "Forgets vendor purchases and auction sales used for flip profit. Click twice to confirm.")

  section(R, -200, "Old addons")
  local oldText = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  oldText:SetPoint("TOPLEFT", R + 8, -224)
  oldText:SetWidth(290)
  oldText:SetJustifyH("LEFT")
  local offBtn, reloadBtn
  offBtn = button(p, 180, 22, "Turn Off Old Addons", function()
    ns.Fun.Play("click")
    if ns.Import.DisableOld() > 0 then ns.oldTurnedOff = true end
    SettingsChanged()
  end)
  offBtn:SetPoint("TOPLEFT", R + 6, -258)
  tip(offBtn, "Stops CraftProfit and Gold Quests from loading. Your data is already in Profit Hound.")
  reloadBtn = button(p, 110, 22, "Reload Now", function() ReloadUI() end)
  reloadBtn:SetPoint("LEFT", offBtn, "RIGHT", 6, 0)
  syncs[#syncs + 1] = function()
    local running = ns.Import.LoadedOld()
    if ns.oldTurnedOff then
      oldText:SetText("Turned off. They stop loading after you reload or log out.")
      offBtn:Hide(); reloadBtn:Show()
    elseif #running > 0 then
      oldText:SetText("|cffffd200" .. table.concat(running, " and ") .. (#running > 1 and " are" or " is") ..
        " still running.|r Their data is already copied into Profit Hound, so you can turn them off.")
      offBtn:Show(); reloadBtn:Hide()
    else
      oldText:SetText("CraftProfit and Gold Quests aren't running. Nothing to do here.")
      offBtn:Hide(); reloadBtn:Hide()
    end
  end

  -- Bottom: Resets tab limits
  local RS = function() return ns.db.resets end
  local function numBox(x, y, label, get, set, help)
    local fs = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", x + 8, y - 5)
    fs:SetText(label)
    local e = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
    e:SetSize(70, 20)
    e:SetPoint("TOPLEFT", x + 214, y - 1)
    e:SetAutoFocus(false)
    e:SetJustifyH("RIGHT")
    local function commit(self)
      local n = tonumber((self:GetText() or ""):match("[%d%.]+"))
      if n then set(n) end
      self:SetText(tostring(get()))
    end
    e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEditFocusLost", commit)
    if help then tip(e, help) end
    syncs[#syncs + 1] = function() if not e:HasFocus() then e:SetText(tostring(get())) end end
  end
  section(L, -292, "Auction resets")
  numBox(L, -314, "Spend at most per session (gold)", function() return math.floor(RS().budget / 10000) end,
    function(v) RS().budget = math.floor(v) * 10000 end, "Resets stop queueing buys once you've spent this much since you logged in.")
  numBox(L, -338, "Skip resets making under (gold)", function() return RS().minProfit end,
    function(v) RS().minProfit = v end, "Profit after the auction house cut, for the whole reset.")
  numBox(L, -362, "Most units bought per item", function() return RS().maxQty end,
    function(v) RS().maxQty = math.max(1, math.floor(v)) end)
  section(R, -292, "Reset limits and posting")
  numBox(R, -314, "Minimum margin (% of what you pay)", function() return RS().minMargin end,
    function(v) RS().minMargin = v end, "15 means you must clear 15% more than you paid, after the cut.")
  numBox(R, -338, "Never reset above (% of median)", function() return RS().capMult end,
    function(v) RS().capMult = math.max(100, math.floor(v)) end,
    "Stops automatic resets from chasing a few overpriced listings. 150 = 1.5x the usual price.")
  local dl = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  dl:SetPoint("TOPLEFT", R + 8, -366)
  dl:SetText("Post for")
  local durBtns = {}
  for i, h in ipairs({ "12h", "24h", "48h" }) do
    local b = button(p, 44, 20, h, function() RS().duration = i; ns.Fun.Play("click"); SettingsChanged() end)
    b:SetPoint("TOPLEFT", R + 70 + (i - 1) * 48, -362)
    b.dur = i
    durBtns[i] = b
  end
  check(R + 216, -362, "Gear", function() return RS().includeGear end, function(v) RS().includeGear = v end,
    "Full scan also looks for resets on gear and other non-stackable items (less reliable: item levels differ).")
  syncs[#syncs + 1] = function()
    for _, b in ipairs(durBtns) do if b.dur == RS().duration then b:LockHighlight() else b:UnlockHighlight() end end
  end

  local function sync() for _, fn in ipairs(syncs) do fn() end end
  settingsSyncs[#settingsSyncs + 1] = sync
  p:HookScript("OnShow", sync)
  return sync
end

-- The Settings tab: a page over the list area of the main window.
local function buildSettingsPage()
  local pg = CreateFrame("Frame", nil, f)
  pg:SetPoint("TOPLEFT", f, "TOPLEFT", 12, FILTER_Y + 4)
  pg:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 68)
  pg:SetFrameLevel(f:GetFrameLevel() + 8)
  pg:EnableMouse(true)
  local bg = pg:CreateTexture(nil, "BACKGROUND")
  bg:SetPoint("TOPLEFT", pg, "TOPLEFT")
  bg:SetPoint("BOTTOMRIGHT", pg, "BOTTOMRIGHT")
  bg:SetColorTexture(0.03, 0.05, 0.08, 0.97)
  local ln = pg:CreateTexture(nil, "ARTWORK")
  ln:SetPoint("TOPLEFT", pg, "TOPLEFT")
  ln:SetPoint("TOPRIGHT", pg, "TOPRIGHT")
  ln:SetHeight(1)
  ln:SetColorTexture(1, 0.78, 0.3, 0.7)
  BuildSettings(pg)
  pg:Hide()
  skin.settings = pg
end

-- Options > AddOns > Profit Hound
local function registerOptions()
  if ns.optionsRegistered or not (Settings and Settings.RegisterCanvasLayoutCategory) then return end
  ns.optionsRegistered = true
  local ok, err = pcall(function()
    local panel = CreateFrame("Frame")
    panel.name = "Profit Hound"
    local title = panel:CreateFontString(nil, "OVERLAY")
    setFancyFont(title, 22)
    title:SetTextColor(1, 0.84, 0.3)
    title:SetPoint("TOPLEFT", 16, -12)
    title:SetText("Profit Hound")
    local icon = panel:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(M .. "Icon")
    icon:SetSize(40, 40)
    icon:SetPoint("TOPRIGHT", -20, -6)
    local body = CreateFrame("Frame", nil, panel)
    body:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -48)
    body:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT")
    BuildSettings(body)
    local open = button(panel, 160, 24, "Open Profit Hound", function()
      if not (f and f:IsShown()) then ns.ShowMain(nil) end
    end)
    open:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -70, -14)
    local category = Settings.RegisterCanvasLayoutCategory(panel, "Profit Hound")
    Settings.RegisterAddOnCategory(category)
  end)
  if not ok then ns.ReportError("options panel", err) end
end
ns.On("PLAYER_LOGIN", registerOptions)

---------------------------------------------------------------------------
-- Copy window: the ranked quests as /way commands, ready for Ctrl+C
---------------------------------------------------------------------------
local copyFrame
function ns.ShowWayList()
  local lines = {}
  for rank, rec in ipairs(ns.Quests.Ranked()) do
    local l = ns.Quests.WayLine(rank, rec)
    if l then lines[#lines + 1] = l end
  end
  if #lines == 0 then ns.Print("No quests with a known location yet.") return end
  if not copyFrame then
    local c = CreateFrame("Frame", "ProfitHoundWayFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    c:SetSize(600, 340)
    c:SetPoint("CENTER", 0, 40)
    c:SetFrameStrata("DIALOG")
    c:SetClampedToScreen(true)
    c:SetMovable(true)
    c:EnableMouse(true)
    c:RegisterForDrag("LeftButton")
    c:SetScript("OnDragStart", c.StartMoving)
    c:SetScript("OnDragStop", c.StopMovingOrSizing)
    tinsert(UISpecialFrames, "ProfitHoundWayFrame")
    if c.SetBackdrop then
      c:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 } })
      c:SetBackdropBorderColor(1, 0.78, 0.3)
    end
    c.bg = c:CreateTexture(nil, "BACKGROUND")
    c.bg:SetPoint("TOPLEFT", 4, -4)
    c.bg:SetPoint("BOTTOMRIGHT", -4, 4)
    local close = CreateFrame("Button", nil, c, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)
    close:SetScript("OnClick", function() c:Hide() end)
    local t = c:CreateFontString(nil, "OVERLAY")
    setFancyFont(t, 18)
    t:SetTextColor(1, 0.84, 0.3)
    t:SetPoint("TOP", 0, -12)
    t:SetText("TomTom /way list")
    local hint = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hint:SetPoint("TOP", t, "BOTTOM", 0, -2)
    hint:SetText("Ranked #1 first. Press Ctrl+C to copy, Escape to close.")
    local box = c:CreateTexture(nil, "ARTWORK")
    box:SetPoint("TOPLEFT", 12, -50)
    box:SetPoint("BOTTOMRIGHT", -12, 12)
    box:SetColorTexture(0, 0, 0, 0.5)
    local sf = CreateFrame("ScrollFrame", nil, c, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 18, -56)
    sf:SetPoint("BOTTOMRIGHT", -34, 16)
    local eb = CreateFrame("EditBox", nil, sf)
    eb:SetMultiLine(true)
    eb:SetFontObject(ChatFontNormal)
    eb:SetWidth(540)
    eb:SetAutoFocus(false)
    eb:SetScript("OnEscapePressed", function() c:Hide() end)
    sf:SetScrollChild(eb)
    c.edit = eb
    copyFrame = c
  end
  copyFrame.bg:SetTexture(M .. (ns.Fun.IsWinterVeil() and "BackgroundWinter" or "Background"))
  copyFrame.edit:SetText(table.concat(lines, "\n"))
  copyFrame:Show()
  copyFrame.edit:SetFocus()
  copyFrame.edit:HighlightText()
end

local function build()
  f = CreateFrame("Frame", "ProfitHoundFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  f:SetSize(FRAME_W, FRAME_H)
  f:SetPoint("CENTER")
  f:SetFrameStrata("HIGH")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f:Hide()
  tinsert(UISpecialFrames, "ProfitHoundFrame")   -- Escape closes it
  if f.SetBackdrop then
    f:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 16,
      insets = { left = 4, right = 4, top = 4, bottom = 4 } })
  end

  skin.bg = f:CreateTexture(nil, "BACKGROUND")
  skin.bg:SetPoint("TOPLEFT", 4, -4)
  skin.bg:SetPoint("BOTTOMRIGHT", -4, 4)

  -- Snow sits above the background but below everything else.
  skin.snow = CreateFrame("Frame", nil, f)
  skin.snow:SetPoint("TOPLEFT", 8, -8)
  skin.snow:SetPoint("BOTTOMRIGHT", -8, 8)
  skin.snow:SetFrameLevel(f:GetFrameLevel() + 1)
  if skin.snow.SetClipsChildren then skin.snow:SetClipsChildren(true) end
  skin.flakes = {}
  for i = 1, FLAKES do
    local fl = skin.snow:CreateTexture(nil, "ARTWORK")
    fl:SetTexture(M .. "Snowflake")
    resetFlake(fl, false)
    fl:SetPoint("TOPLEFT", skin.snow, "TOPLEFT", fl.x, fl.y)
    skin.flakes[i] = fl
  end

  -- Title banner with the Profit Hound icon, sparkles and a rotating quip.
  local top = CreateFrame("Frame", nil, f)
  top:SetPoint("TOPLEFT", f, "TOPLEFT")
  top:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT")
  top:SetFrameLevel(f:GetFrameLevel() + 3)
  skin.banner = top:CreateTexture(nil, "ARTWORK")
  skin.banner:SetSize(560, 60)
  skin.banner:SetPoint("TOP", 6, -8)
  skin.icon = top:CreateTexture(nil, "OVERLAY")
  skin.icon:SetTexture(M .. "Icon")
  skin.icon:SetSize(70, 70)
  skin.icon:SetPoint("CENTER", skin.banner, "LEFT", 8, -1)
  skin.title = top:CreateFontString(nil, "OVERLAY")
  setFancyFont(skin.title, 28)
  skin.title:SetPoint("CENTER", skin.banner, "CENTER", 10, 8)
  skin.title:SetText("Profit Hound")
  skin.quip = top:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  skin.quip:SetPoint("CENTER", skin.banner, "CENTER", 10, -14)
  skin.quip:SetWidth(440)
  skin.quip:SetTextColor(1, 0.9, 0.65)
  skin.quip:SetText(ns.Fun.Quip())
  pcall(function()
    skin.quipFade = skin.quip:CreateAnimationGroup()
    alphaAnim(skin.quipFade, 0, 1, 0.8)
  end)
  local spots = { { -24, 26, 0 }, { 30, 22, 0.9 }, { 26, -28, 1.7 }, { 250, 18, 0.5 }, { -150, 20, 1.3 } }
  for _, sp in ipairs(spots) do
    local s = top:CreateTexture(nil, "OVERLAY")
    s:SetTexture(M .. "Sparkle")
    s:SetSize(18, 18)
    s:SetPoint("CENTER", sp[1] < 100 and sp[1] > -100 and skin.icon or skin.title, "CENTER", sp[1], sp[2])
    s:SetBlendMode("ADD")
    twinkle(s, sp[3], 2 + sp[3])
  end
  skin.ribbon = top:CreateTexture(nil, "ARTWORK")
  skin.ribbon:SetTexture(M .. "Ribbon")
  skin.ribbon:SetPoint("TOPLEFT", 10, -70)
  skin.ribbon:SetPoint("TOPRIGHT", -10, -70)
  skin.ribbon:SetHeight(6)
  skin.hollyL = top:CreateTexture(nil, "OVERLAY")
  skin.hollyL:SetTexture(M .. "Holly")
  skin.hollyL:SetSize(56, 56)
  skin.hollyL:SetPoint("TOPLEFT", -14, 16)
  skin.hollyR = top:CreateTexture(nil, "OVERLAY")
  skin.hollyR:SetTexture(M .. "Holly")
  skin.hollyR:SetSize(56, 56)
  skin.hollyR:SetPoint("TOPRIGHT", 14, 16)
  skin.hollyR:SetTexCoord(1, 0, 0, 1)   -- mirrored

  -- Coins for the burst effect.
  skin.coins = {}
  for i = 1, 18 do
    local c = top:CreateTexture(nil, "OVERLAY")
    c:SetTexture(M .. "Coin")
    c:SetSize(16, 16)
    c:SetPoint("CENTER", skin.icon, "CENTER")
    c:Hide()
    pcall(function()
      local ag = c:CreateAnimationGroup()
      c.move = ag:CreateAnimation("Translation")
      c.move:SetDuration(1.1)
      if c.move.SetSmoothing then c.move:SetSmoothing("OUT") end
      scaleAnim(ag, 0.6, 1.3, 1.1)
      alphaAnim(ag, 1, 0, 0.5, nil, 0.6)
      ag:SetScript("OnFinished", function() c:Hide() end)
      c.anim = ag
    end)
    skin.coins[i] = c
  end

  -- Close button belongs to the whole window (the template hides its parent),
  -- and sits above the banner layer so it stays clickable.
  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4)
  close:SetFrameLevel(f:GetFrameLevel() + 10)
  close:SetScript("OnClick", function() f:Hide() end)
  skin.top = top

  -- Tabs
  local prev
  for _, t in ipairs({ { "profit", "Profits", 100 }, { "flips", "Vendor Flips", 104 }, { "cd", "Cooldowns", 96 },
                        { "quests", "Gold Quests", 104 }, { "resets", "Resets", 86 }, { "settings", "Settings", 86 } }) do
    local b = button(f, t[3], 24, t[2], function() ns.Fun.Play("click"); ns.ShowMain(t[1]) end)
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 6, 0) else b:SetPoint("TOPLEFT", 16, TABS_Y) end
    b:SetFrameLevel(f:GetFrameLevel() + 4)
    tabs[t[1]] = b
    prev = b
  end

  for i, t in ipairs({ { "all", "All" }, { "limited", "Limited stock" }, { "recipes", "Recipes" } }) do
    local b = button(f, 120, 20, t[2], function() flipFilter = t[1]; offset = 0; ns.Fun.Play("click"); ns.Refresh() end)
    b:SetPoint("TOPLEFT", f, "TOPLEFT", 16 + (i - 1) * 124, FILTER_Y)
    b.key = t[1]
    filterButtons[i] = b
  end

  -- Gold Quests filters (same row as the profession and flip filters)
  for i, q in ipairs({ { "zoneOnly", "This zone only" }, { "hideHigh", "Hide too-high level" },
                       { "hideCompleted", "Hide completed" } }) do
    local cb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    cb:SetSize(22, 22)
    cb:SetPoint("TOPLEFT", f, "TOPLEFT", 14 + (i - 1) * 150, FILTER_Y + 1)
    cb:SetFrameLevel(f:GetFrameLevel() + 4)
    local fs = cb:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    fs:SetText(q[2])
    cb:SetScript("OnClick", function(self)
      ns.db.questOpts[q[1]] = self:GetChecked() and true or false
      offset = 0
      ns.Fun.Play("click")
      ns.Refresh()
    end)
    questChecks[q[1]] = cb
  end

  -- Resets: list buttons and the watchlist "add item" boxes (same row as the other filters)
  for i, t in ipairs({ { "queue", "Buy Queue" }, { "post", "To Post" }, { "watch", "Watchlist" }, { "rivals", "Rivals" } }) do
    local b = button(f, 80, 20, t[2], function()
      resetFilter = t[1]
      offset = 0
      sortKey, sortDesc = RESET_SORT[t[1]][1], RESET_SORT[t[1]][2]
      ns.Fun.Play("click")
      ns.Refresh()
    end)
    b:SetPoint("TOPLEFT", f, "TOPLEFT", 16 + (i - 1) * 84, FILTER_Y)
    b:SetFrameLevel(f:GetFrameLevel() + 4)
    b.key = t[1]
    resetFilterButtons[i] = b
  end
  local function box(x, w, hint, tipText)
    local e = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    e:SetSize(w, 20)
    e:SetPoint("TOPLEFT", f, "TOPLEFT", x, FILTER_Y)
    e:SetAutoFocus(false)
    e:SetFrameLevel(f:GetFrameLevel() + 4)
    local ph = e:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    ph:SetPoint("LEFT", 2, 0)
    ph:SetText(hint)
    local function upd() ph:SetShown(e:GetText() == "" and not e:HasFocus()) end
    e:HookScript("OnTextChanged", upd)
    e:HookScript("OnEditFocusGained", upd)
    e:HookScript("OnEditFocusLost", upd)
    e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:HookScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(tipText, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    e:HookScript("OnLeave", function() GameTooltip:Hide() end)
    resetWidgets[#resetWidgets + 1] = e
    return e
  end
  local itemBox = box(358, 126, "Item (shift-click)", "Shift-click an item from your bags, chat or the auction house into this box, or type its item ID.")
  local maxBox = box(492, 50, "Max", "Most you'll pay for one, in gold (12, 12.5 or 12g50s). Blank: no limit.")
  local resetBox = box(550, 50, "Reset", "Price to repost at, in gold. Blank: automatic (1 silver under the next price wall).")
  local addBtn = button(f, 48, 20, "Add", function()
    local id = ns.ItemIDFromLink(itemBox:GetText()) or tonumber((itemBox:GetText() or ""):match("^%s*(%d+)%s*$"))
    if not id then ns.Print("Shift-click an item into the Item box, or type its item ID."); return end
    ns.Resets.AddWatch(id, ns.Resets.ParseGold(maxBox:GetText()), ns.Resets.ParseGold(resetBox:GetText()))
    itemBox:SetText(""); maxBox:SetText(""); resetBox:SetText("")
    itemBox:ClearFocus(); maxBox:ClearFocus(); resetBox:ClearFocus()
    ns.Fun.Play("click")
  end)
  addBtn:SetPoint("TOPLEFT", f, "TOPLEFT", 606, FILTER_Y)
  addBtn:SetFrameLevel(f:GetFrameLevel() + 4)
  resetWidgets[#resetWidgets + 1] = addBtn
  local function insertLink(text)
    if type(text) == "string" and itemBox:HasFocus() and text:find("|Hitem:") then itemBox:SetText(text) end
  end
  if ChatFrameUtil and ChatFrameUtil.InsertLink then hooksecurefunc(ChatFrameUtil, "InsertLink", insertLink) end
  if ChatEdit_InsertLink then hooksecurefunc("ChatEdit_InsertLink", insertLink) end

  -- Column headers on a thin gold-edged strip
  local hbar = f:CreateTexture(nil, "ARTWORK")
  hbar:SetPoint("TOPLEFT", 12, HEADER_Y + 2)
  hbar:SetPoint("TOPRIGHT", -12, HEADER_Y + 2)
  hbar:SetHeight(20)
  hbar:SetColorTexture(0, 0, 0, 0.45)
  local hline = f:CreateTexture(nil, "ARTWORK")
  hline:SetPoint("TOPLEFT", hbar, "BOTTOMLEFT")
  hline:SetPoint("TOPRIGHT", hbar, "BOTTOMRIGHT")
  hline:SetHeight(1)
  hline:SetColorTexture(1, 0.78, 0.3, 0.7)

  headers = {}
  for c = 1, NCOLS do
    local h = CreateFrame("Button", nil, f)
    h:SetFrameLevel(f:GetFrameLevel() + 4)
    h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    h.text:SetAllPoints(h)
    h.text:SetJustifyH(c == 1 and "LEFT" or "RIGHT")
    h:SetScript("OnClick", function(self)
      if not self.key then return end
      if sortKey == self.key then
        sortDesc = not sortDesc
      else
        sortKey = self.key
        local k = self.key
        sortDesc = not (k == "name" or k == "char" or k == "prof" or k == "remain" or k == "buy" or k == "stockSort" or k == "where" or k == "order")
      end
      ns.Fun.Play("click")
      ns.Refresh()
    end)
    headers[c] = h
  end

  -- The list scrolls with the mouse wheel (3 rows per notch, Shift for a page).
  listArea = CreateFrame("Frame", nil, f)
  listArea:SetPoint("TOPLEFT", 16, ROW_TOP)
  listArea:SetSize(FRAME_W - 32, ROWS * ROW_H)
  listArea:SetFrameLevel(f:GetFrameLevel() + 2)
  listArea:EnableMouseWheel(true)
  listArea:SetScript("OnMouseWheel", function(_, delta)
    offset = offset - delta * (IsShiftKeyDown() and ROWS or 3)
    drawRows()
  end)
  scrollText = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  scrollText:SetPoint("TOPRIGHT", listArea, "BOTTOMRIGHT", -4, -3)

  rows = {}
  for i = 1, ROWS do
    local row = CreateFrame("Button", nil, f)
    row:SetSize(FRAME_W - 32, ROW_H)
    row:SetPoint("TOPLEFT", 16, ROW_TOP - (i - 1) * ROW_H)
    row:SetFrameLevel(f:GetFrameLevel() + 3)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(row)
    bg:SetColorTexture(0, 0, 0, i % 2 == 0 and 0.35 or 0.2)
    row.glow = row:CreateTexture(nil, "BORDER")
    row.glow:SetTexture(M .. "Glow")
    row.glow:SetPoint("TOPLEFT", -6, 4)
    row.glow:SetPoint("BOTTOMRIGHT", 6, -4)
    row.glow:SetBlendMode("ADD")
    row.glow:Hide()
    pcall(function()
      row.glowAnim = row.glow:CreateAnimationGroup()
      row.glowAnim:SetLooping("BOUNCE")
      alphaAnim(row.glowAnim, 0.12, 0.4, 0.9)
    end)
    row.medal = row:CreateTexture(nil, "OVERLAY")
    row.medal:SetSize(19, 19)
    row.medal:SetPoint("LEFT", 0, 0)
    row.medal:Hide()
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(17, 17)
    row.icon:SetPoint("LEFT", 20, 0)
    row.cells = {}
    for c = 1, NCOLS do
      local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      fs:SetJustifyH(c == 1 and "LEFT" or "RIGHT")
      if fs.SetWordWrap then fs:SetWordWrap(false) end
      row.cells[c] = fs
    end
    row:EnableMouseWheel(true)
    row:SetScript("OnMouseWheel", function(_, delta) listArea:GetScript("OnMouseWheel")(listArea, delta) end)
    row:SetScript("OnEnter", rowOnEnter)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self, btn)
      local d = self.data
      if not d then return end
      if d.quest then
        if btn == "RightButton" then ns.Quests.GoTo(d.questRank, d.quest) else ns.Quests.Click(d.questRank, d.quest) end
      elseif d.resetRow then
        if d.link and IsModifiedClick("CHATLINK") then
          ns.InsertChatLink(d.link)
        elseif btn == "RightButton" then
          if d.resetRow == "queue" then ns.Resets.Skip(d.entry)
          elseif d.resetRow == "watch" then ns.Resets.RemoveWatch(d.itemID) end
        elseif d.itemID then
          ns.Fun.Play("click")
          ns.Resets.ShowGraph(d.itemID)
        end
      elseif d.link and IsModifiedClick("CHATLINK") then
        ns.InsertChatLink(d.link)
      end
    end)
    rows[i] = row
  end

  emptyText = f:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  emptyText:SetPoint("TOP", f, "TOP", 0, ROW_TOP - 40)
  emptyText:SetWidth(FRAME_W - 60)

  -- Trophy bar: lifetime flip profit, records and scan count
  local tbar = CreateFrame("Frame", nil, f)
  tbar:SetPoint("BOTTOMLEFT", 12, 44)
  tbar:SetPoint("BOTTOMRIGHT", -12, 44)
  tbar:SetHeight(20)
  tbar:SetFrameLevel(f:GetFrameLevel() + 3)
  local tbg = tbar:CreateTexture(nil, "BACKGROUND")
  tbg:SetAllPoints(tbar)
  tbg:SetColorTexture(0, 0, 0, 0.45)
  local tline = tbar:CreateTexture(nil, "ARTWORK")
  tline:SetPoint("TOPLEFT")
  tline:SetPoint("TOPRIGHT")
  tline:SetHeight(1)
  tline:SetColorTexture(1, 0.78, 0.3, 0.7)
  local tcoin = tbar:CreateTexture(nil, "OVERLAY")
  tcoin:SetTexture(M .. "Coin")
  tcoin:SetSize(14, 14)
  tcoin:SetPoint("LEFT", 6, 0)
  skin.trophy = tbar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  skin.trophy:SetPoint("LEFT", tcoin, "RIGHT", 6, 0)
  skin.trophy:SetPoint("RIGHT", -6, 0)
  skin.trophy:SetJustifyH("LEFT")
  if skin.trophy.SetWordWrap then skin.trophy:SetWordWrap(false) end

  statusText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  statusText:SetPoint("BOTTOMLEFT", 16, 12)
  statusText:SetPoint("RIGHT", f, "RIGHT", -250, 0)
  statusText:SetJustifyH("LEFT")

  scanFullBtn = button(f, 110, 22, "Full Scan", function() ns.Scanner.StartFull(); ns.Refresh() end)
  scanFullBtn:SetPoint("BOTTOMRIGHT", -14, 12)
  scanFullBtn:SetFrameLevel(f:GetFrameLevel() + 4)

  scanRecBtn = button(f, 110, 22, "Scan Recipes", function()
    if view == "flips" then
      ns.Scanner.StartTargeted(ns.Vendor.ScanItemIDs(), "vendor items")
    else
      ns.Scanner.StartTargeted(ns.Scanner.RecipeItemIDs(selectedProf), "recipe items")
    end
    ns.Refresh()
  end)
  scanRecBtn:SetPoint("RIGHT", scanFullBtn, "LEFT", -6, 0)
  scanRecBtn:SetFrameLevel(f:GetFrameLevel() + 4)

  -- Gold Quests buttons (same spot as the scan buttons)
  local qScan = button(f, 100, 22, "Scan Zone", function() ns.Fun.Play("click"); ns.Quests.ScanZone() end)
  qScan:SetPoint("BOTTOMRIGHT", -14, 12)
  local qCopy = button(f, 116, 22, "Copy /way List", function() ns.Fun.Play("click"); ns.ShowWayList() end)
  qCopy:SetPoint("RIGHT", qScan, "LEFT", -6, 0)
  local qSend = button(f, 140, 22, "Send to TomTom", function() ns.Quests.SendAll() end)
  qSend:SetPoint("RIGHT", qCopy, "LEFT", -6, 0)
  for _, b in ipairs({ qScan, qCopy, qSend }) do
    b:SetFrameLevel(f:GetFrameLevel() + 4)
    questButtons[#questButtons + 1] = b
  end

  -- Resets buttons, left of Full Scan. Buy Next and Post Next must be your own clicks.
  local rFind = button(f, 100, 22, "Find Resets", function() ns.Fun.Play("click"); ns.Resets.FindResets() end)
  rFind:SetPoint("RIGHT", scanFullBtn, "LEFT", -6, 0)
  resetBuyBtn = button(f, 110, 22, "Buy Next", function() ns.Resets.BuyNext() end)
  resetBuyBtn:SetPoint("RIGHT", rFind, "LEFT", -6, 0)
  local rPost = button(f, 90, 22, "Post Next", function() ns.Resets.PostNext() end)
  rPost:SetPoint("RIGHT", resetBuyBtn, "LEFT", -6, 0)
  for _, b in ipairs({ rFind, resetBuyBtn, rPost }) do
    b:SetFrameLevel(f:GetFrameLevel() + 4)
    resetButtons[#resetButtons + 1] = b
  end

  buildSettingsPage()

  -- Live countdowns (cooldowns / flips) and a new quip every 25 seconds.
  local elapsed, quipTime = 0, 0
  f:SetScript("OnUpdate", function(_, dt)
    elapsed, quipTime = elapsed + dt, quipTime + dt
    if elapsed >= 1 and (view == "flips" or view == "cd") then
      elapsed = 0
      buildData()
      drawRows()
    end
    if quipTime >= 25 then
      quipTime = 0
      skin.quip:SetText(ns.Fun.Quip())
      if skin.quipFade then skin.quipFade:Play() end
    end
  end)

  f:SetScript("OnShow", function()
    skin.top:Show()   -- in case an older build hid the banner layer
    ns.ApplyTheme()
    ns.Refresh()
  end)
end

function ns.ShowMain(which, besideAH)
  if not f then
    view = ns.db.lastView or "profit"
    if not COLS[view] then view = "profit" end
    sortKey, sortDesc = DEFAULT_SORT[view][1], DEFAULT_SORT[view][2]
    build()
  end
  -- Next to the auction house, show crafting or flips rather than quests or settings.
  if besideAH and not which and view ~= "profit" and view ~= "flips" and view ~= "resets" then which = "profit" end
  if which and which ~= view then
    view = which
    offset = 0
    if DEFAULT_SORT[view] then sortKey, sortDesc = DEFAULT_SORT[view][1], DEFAULT_SORT[view][2] end
    if view == "resets" then sortKey, sortDesc = RESET_SORT[resetFilter][1], RESET_SORT[resetFilter][2] end
  end
  if COLS[view] then ns.db.lastView = view end
  local ahFrame = AuctionHouseFrame or AuctionFrame
  if besideAH and ahFrame and ahFrame:IsShown() then
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", ahFrame, "TOPRIGHT", 4, 0)
  end
  if f:IsShown() then ns.Refresh() else f:Show() end
end

function ns.ShowSettings() ns.ShowMain("settings") end

function ns.ToggleMain(which)
  if f and f:IsShown() and (not which or which == view) then
    f:Hide()
  else
    ns.ShowMain(which)
  end
end

---------------------------------------------------------------------------
-- Minimap button: left-click opens the window on the tab you used last,
-- right-click the cooldowns, drag to move it. Settings can hide it.
---------------------------------------------------------------------------
local mmButton

local function placeMinimapButton()
  local a = math.rad(ns.db.minimap.angle or 200)
  local r = (Minimap:GetWidth() / 2) + 5
  mmButton:ClearAllPoints()
  mmButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end

function ns.UpdateMinimapButton()
  if not mmButton then return end
  mmButton:SetShown(not ns.db.minimap.hide)
end

local function createMinimapButton()
  if not Minimap or mmButton then return end
  mmButton = CreateFrame("Button", "ProfitHoundMinimapButton", Minimap)
  mmButton:SetSize(31, 31)
  mmButton:SetFrameStrata("MEDIUM")
  mmButton:SetFrameLevel(8)
  mmButton:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  mmButton:RegisterForDrag("LeftButton")
  mmButton:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")

  -- The Profit Hound icon already has its own round frame, so no extra border.
  local icon = mmButton:CreateTexture(nil, "ARTWORK")
  icon:SetTexture(M .. "Icon")
  icon:SetAllPoints(mmButton)

  mmButton:SetScript("OnClick", function(_, btn)
    if btn == "RightButton" then ns.ToggleMain("cd") else ns.ToggleMain(nil) end
  end)
  mmButton:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local cx, cy = GetCursorPosition()
      local scale = Minimap:GetEffectiveScale()
      ns.db.minimap.angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
      placeMinimapButton()
    end)
  end)
  mmButton:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  mmButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("Profit Hound")
    GameTooltip:AddLine("Left-click: open (crafting profits, vendor flips, cooldowns, gold quests, resets)", 1, 1, 1)
    GameTooltip:AddLine("Right-click: cooldown timers", 1, 1, 1)
    GameTooltip:AddLine("Drag to move. Settings tab can hide it.", 0.6, 0.6, 0.6)
    GameTooltip:Show()
  end)
  mmButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

  placeMinimapButton()
  ns.UpdateMinimapButton()
end

ns.On("PLAYER_LOGIN", function() createMinimapButton() end)

---------------------------------------------------------------------------
-- A "Profit Hound" button on the auction house window.
---------------------------------------------------------------------------
local ahButton
function ns.ShowAHButton()
  local ahFrame = AuctionHouseFrame or AuctionFrame
  if not ahFrame or ahButton then return end
  ahButton = CreateFrame("Button", nil, ahFrame, "UIPanelButtonTemplate")
  ahButton:SetSize(110, 22)
  ahButton:SetText("Profit Hound")
  ahButton:SetPoint("TOPRIGHT", ahFrame, "TOPRIGHT", -30, -1)
  ahButton:SetFrameLevel(ahFrame:GetFrameLevel() + 20)
  ahButton:SetScript("OnClick", function() ns.ToggleMain(nil) ; if f and f:IsShown() then ns.ShowMain(nil, true) end end)
end
