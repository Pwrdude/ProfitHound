-- Profit Hound: Auction house scanner (modern C_AuctionHouse, as used by WoW Forever)
--   Full scan    - C_AuctionHouse.ReplicateItems downloads every auction at once.
--                  The server allows this about once every 15 minutes.
--   Item search  - searches item by item (your recipes' products and materials, or
--                  vendor items). Slower per item but usable any time.
local ADDON, ns = ...

local AH = C_AuctionHouse
local S = {}
ns.Scanner = S
ns.ahOpen = false

local BATCH          = 500   -- replicate rows processed per frame
local FULL_COOLDOWN  = 15 * 60
local FULL_TIMEOUT   = 90
local SEARCH_TIMEOUT = 8     -- seconds to wait for one item before skipping it
local CACHE_WAIT     = 3     -- seconds to wait for item data before skipping it

local state
local worker = CreateFrame("Frame")
worker:Hide()

function S.IsScanning() return state ~= nil end

local function add(itemID, unitPrice, qty)
  if not (itemID and unitPrice and unitPrice > 0 and qty and qty > 0) then return end
  local list = state.seen[itemID]
  if not list then list = {}; state.seen[itemID] = list end
  list[#list + 1] = unitPrice
  list[#list + 1] = qty
end

-- Lowest price, and the "market" price: what it costs to buy the cheapest 15% of supply.
local function summarize(list)
  local entries = {}
  for k = 1, #list, 2 do entries[#entries + 1] = { list[k], list[k + 1] } end
  table.sort(entries, function(a, b) return a[1] < b[1] end)
  local total = 0
  for _, e in ipairs(entries) do total = total + e[2] end
  local target = math.max(1, total * 0.15)
  local cum, market = 0, entries[1][1]
  for _, e in ipairs(entries) do
    cum = cum + e[2]
    market = e[1]
    if cum >= target then break end
  end
  return math.floor(entries[1][1]), math.floor(market), total
end

local function finish(aborted)
  local now, n = time(), 0
  for id, list in pairs(state.seen) do
    local mn, mk, q = summarize(list)
    ns.db.prices[id] = { min = mn, market = mk, qty = q, t = now }
    n = n + 1
  end
  -- Items searched for but not listed: drop their old price so it isn't trusted.
  if state.mode == "search" then
    for _, id in ipairs(state.queue) do
      if not state.seen[id] and state.done and state.done[id] then ns.db.prices[id] = nil end
    end
  end
  if n > 0 then ns.db.lastScan = now end
  if state.mode == "full" and not aborted and ns.Resets then
    local ok, err = pcall(ns.Resets.OnFullScan, state.raw)
    if not ok then ns.ReportError("reset finder", err) end
  end
  if aborted then
    ns.Print(string.format("Scan stopped early; saved prices for %d items.", n))
  else
    ns.Print(string.format("Scan complete: prices for %d items.", n))
  end
  state = nil
  worker:Hide()
  ns.SetStatus(nil)
  ns.Refresh()
  if ns.Fun then
    local ok, err = pcall(ns.Fun.OnScanComplete, n, aborted)
    if not ok then ns.ReportError("scan stats", err) end
  end
end

---------------------------------------------------------------------------
-- Full scan
---------------------------------------------------------------------------
function S.FullScanReadyIn()
  return math.max(0, (ns.db.lastFullScan or 0) + FULL_COOLDOWN - time())
end

function S.StartFull()
  if not ns.ahOpen then ns.Print("Open the auction house first."); return end
  if state then ns.Print("A scan is already running."); return end
  if ns.Resets and ns.Resets.IsScanning() then ns.Print("Wait for the reset check to finish."); return end
  if not (AH and AH.ReplicateItems) then ns.Print("This client has no full-scan API."); return end
  local wait = S.FullScanReadyIn()
  if wait > 0 then
    ns.Print("Full scan is allowed once every 15 minutes; next in " .. ns.Duration(wait) ..
      ". Use Scan Recipes / Scan Flips meanwhile.")
    return
  end
  state = { mode = "full", seen = {}, raw = {}, waiting = true, sentAt = GetTime() }
  ns.db.lastFullScan = time()
  AH.ReplicateItems()
  ns.Print("Full scan started. The game may stutter for a few seconds while it downloads.")
  ns.SetStatus("Full scan: waiting for the server...")
  worker:Show()
end

ns.On("REPLICATE_ITEM_LIST_UPDATE", function()
  if state and state.mode == "full" and state.waiting then
    state.waiting = false
    state.total = AH.GetNumReplicateItems() or 0
    state.idx = 0
  end
end)

---------------------------------------------------------------------------
-- Item-by-item search
---------------------------------------------------------------------------
-- Item IDs of every product and auction-bought material in your recipes.
function S.RecipeItemIDs(prof)
  local ids, seen = {}, {}
  local function addID(id) if id and not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
  for p, list in pairs(ns.db.recipes) do
    if not prof or p == prof then
      for _, r in pairs(list) do
        addID(r.itemID)
        for _, re in ipairs(r.reagents or {}) do
          if not ns.db.vendor[re.id] then addID(re.id) end
        end
      end
    end
  end
  table.sort(ids)
  return ids
end

function S.StartTargeted(ids, what)
  if not ns.ahOpen then ns.Print("Open the auction house first."); return end
  if state then ns.Print("A scan is already running."); return end
  if ns.Resets and ns.Resets.IsScanning() then ns.Print("Wait for the reset check to finish."); return end
  what = what or "items"
  if not ids or #ids == 0 then
    if what:find("recipe") then
      ns.Print("No recipes known yet. Open your profession windows first, then scan.")
    else
      ns.Print("No " .. what .. " to scan yet. Talk to some vendors first, then scan.")
    end
    return
  end
  state = { mode = "search", seen = {}, done = {}, queue = ids, qi = 1, phase = "next", what = what }
  ns.Print(string.format("Searching the auction house for %d %s...", #ids, what))
  worker:Show()
end

function S.Stop()
  if state then finish(true) end
end

local function currentID() return state and state.queue[state.qi] end

local function nextItem()
  state.qi = state.qi + 1
  state.phase = "next"
  if state.qi > #state.queue then finish(false) end
end

local function readCommodity(itemID)
  for i = 1, AH.GetNumCommoditySearchResults(itemID) or 0 do
    local r = AH.GetCommoditySearchResultInfo(itemID, i)
    if r then add(itemID, r.unitPrice, r.quantity) end
  end
end

local function readItem(itemKey)
  for i = 1, AH.GetNumItemSearchResults(itemKey) or 0 do
    local r = AH.GetItemSearchResultInfo(itemKey, i)
    if r and r.buyoutAmount then add(itemKey.itemID, r.buyoutAmount / math.max(r.quantity or 1, 1), r.quantity or 1) end
  end
end

ns.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(itemID)
  if not (state and state.mode == "search" and state.phase == "wait") then return end
  if itemID ~= currentID() then return end
  if AH.HasFullCommoditySearchResults and not AH.HasFullCommoditySearchResults(itemID) then
    if AH.RequestMoreCommoditySearchResults then AH.RequestMoreCommoditySearchResults(itemID) end
    return
  end
  readCommodity(itemID)
  state.done[itemID] = true
  nextItem()
end)

ns.On("ITEM_SEARCH_RESULTS_UPDATED", function(itemKey)
  if not (state and state.mode == "search" and state.phase == "wait") then return end
  if type(itemKey) ~= "table" or itemKey.itemID ~= currentID() then return end
  if AH.HasFullItemSearchResults and not AH.HasFullItemSearchResults(itemKey) then
    if AH.RequestMoreItemSearchResults then AH.RequestMoreItemSearchResults(itemKey) end
    return
  end
  readItem(itemKey)
  state.done[itemKey.itemID] = true
  nextItem()
end)

---------------------------------------------------------------------------
-- Auction house open / close
---------------------------------------------------------------------------
ns.On("AUCTION_HOUSE_SHOW", function()
  ns.ahOpen = true
  if ns.ShowAHButton then ns.ShowAHButton() end
  if ns.db.settings.openWithAH and ns.ShowMain then ns.ShowMain(nil, true) end
  ns.Refresh()
end)

ns.On("AUCTION_HOUSE_CLOSED", function()
  ns.ahOpen = false
  if state then finish(true) end
  ns.Refresh()
end)

---------------------------------------------------------------------------
-- Worker: runs each frame while a scan is active
---------------------------------------------------------------------------
local function step()
  if not state then worker:Hide(); return end
  local now = GetTime()

  if state.mode == "full" then
    if state.waiting then
      if now - state.sentAt > FULL_TIMEOUT then
        ns.Print("The server did not answer the full scan.")
        finish(true)
      end
      return
    end
    local last = math.min(state.idx + BATCH, state.total) - 1
    for i = state.idx, last do
      -- name, texture, count, quality, usable, level, levelType, minBid, minIncrement,
      -- buyoutPrice, bidAmount, highBidder, bidderFullName, owner, ownerFullName, saleStatus, itemID, hasAllInfo
      local _, _, count, _, _, _, _, _, _, buyout, _, _, _, owner, _, _, itemID = AH.GetReplicateItemInfo(i)
      if count and count > 0 and buyout and buyout > 0 then
        add(itemID, buyout / count, count)
        if itemID then   -- the Resets tab also wants who is selling (price, qty, seller)
          local r = state.raw[itemID]
          if not r then r = {}; state.raw[itemID] = r end
          local n = #r
          r[n + 1] = buyout / count
          r[n + 2] = count
          r[n + 3] = owner or false
        end
      end
    end
    state.idx = last + 1
    ns.SetStatus(string.format("Full scan: reading %d / %d auctions", state.idx, state.total))
    if state.idx >= state.total then finish(false) end
    return
  end

  -- Item-by-item search
  if state.phase == "next" then
    if AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then return end
    local id = currentID()
    state.key = AH.MakeItemKey(id)
    state.phase, state.since = "cache", now
    ns.RequestItem(id)
  end
  if state.phase == "cache" then
    -- The search is ignored unless the item is in the game's cache.
    if AH.GetItemKeyInfo(state.key) then
      AH.SendSearchQuery(state.key, { { sortOrder = 0, reverseSort = false } }, false)
      state.phase, state.since = "wait", now
      ns.SetStatus(string.format("Searching %d / %d: %s", state.qi, #state.queue,
        ns.ItemName(currentID()) or ("item " .. currentID())))
    elseif now - state.since > CACHE_WAIT then
      nextItem()
    end
    return
  end
  if state.phase == "wait" and now - state.since > SEARCH_TIMEOUT then
    nextItem()   -- no answer; skip this one
  end
end

worker:SetScript("OnUpdate", function()
  local ok, err = pcall(step)
  if not ok then
    ns.ReportError("auction scan", err)
    if state then finish(true) end
  end
end)
