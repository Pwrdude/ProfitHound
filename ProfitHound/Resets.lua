-- Profit Hound: Resets (formerly Reset Hound)
-- Finds auctions priced well under the market, buys out the cheap listings and
-- reposts them at the reset price. Also keeps a price history per item (graph)
-- and spots other sellers who reset the same markets.
--
-- Every buy and every post is one click by you. Blizzard requires a real click
-- (hardware event) for each; automating that would be botting.
local ADDON, ns = ...

local AH = C_AuctionHouse
local R = {}
ns.Resets = R

local SEARCH_TIMEOUT = 8      -- seconds to wait for one item before skipping it
local CACHE_WAIT     = 3      -- seconds to wait for item data before skipping it
local BUY_TIMEOUT    = 10     -- seconds before a silent server is given up on
local MAX_POINTS     = 200    -- price history points kept per item
local MERGE_SECS     = 120    -- scans this close together replace the last point
local RESET_WINDOW   = 6 * 3600
local MAX_FINDS      = 25     -- full-scan finds re-checked live
local SORTS = { { sortOrder = 0, reverseSort = false } }   -- 0 = price, cheapest first

R.queue   = {}   -- buy queue, best profit first
R.finds   = {}   -- item IDs the last full scan flagged
local scan       -- live search state
local buy = {}   -- buy state: { state = nil|"quoting"|"ready"|"confirming", entry, t }

local function db() return ns.db.resets end
local function cut() return 1 - (ns.db.settings.ahCut or 0.05) end
local function toSilver(c) return math.floor(c / 100) * 100 end
local function name(id) return ns.ItemName(id) or ("item " .. id) end

function R.IsScanning() return scan ~= nil end
function R.Spent() return ns.resetSpent or 0 end

---------------------------------------------------------------------------
-- The reset math.
-- ladder: listings sorted cheapest first:
--   { price = unit copper, qty = n, mine = bool, auctionID = id?, buyout = copper? }
-- Walks up the ladder. At each listing it asks: "if I buy everything below this
-- and repost 1 silver under it, what do I make after the AH cut?" It keeps the
-- most profitable step that clears your margin, profit, quantity and budget limits.
-- Your own listings are never bought; they end the walk.
---------------------------------------------------------------------------
local function weightedMedian(ladder)
  local total = 0
  for _, l in ipairs(ladder) do total = total + l.qty end
  local run = 0
  for _, l in ipairs(ladder) do
    run = run + l.qty
    if run >= total / 2 then return l.price end
  end
  return 0
end

function R.FindReset(ladder, itemID)
  local o = db()
  local w = o.watch[itemID] or {}
  local budgetLeft = o.budget - R.Spent()
  if #ladder < 2 or budgetLeft <= 0 then return nil end

  local ref, keep = weightedMedian(ladder), cut()
  local best
  local cost, qty, maxUnit, buys = 0, 0, 0, {}

  local function consider(target)
    if qty == 0 or target <= 0 then return end
    local net = target * keep
    local profit = qty * net - cost
    local margin = net / (cost / qty) - 1
    if margin >= o.minMargin / 100 and profit >= o.minProfit * 10000 and cost <= budgetLeft
       and (not best or profit > best.profit) then
      local copy = {}
      for i = 1, #buys do copy[i] = buys[i] end
      best = { itemID = itemID, qty = qty, cost = cost, target = target, profit = profit,
               maxUnit = maxUnit, ref = ref, buys = copy }
    end
  end
  local function canAdd(l)
    if w.maxBuy and l.price > w.maxBuy then return false end
    if qty + l.qty > o.maxQty then return false end
    return cost + l.price * l.qty <= budgetLeft
  end
  local function add(l)
    cost, qty, maxUnit = cost + l.price * l.qty, qty + l.qty, l.price
    if l.auctionID then buys[#buys + 1] = { auctionID = l.auctionID, buyout = l.buyout, qty = l.qty } end
  end

  if w.reset then
    -- Fixed reset price: buy everything cheap enough to clear your margin at that price.
    local target = toSilver(w.reset)
    local ceiling = target * keep / (1 + o.minMargin / 100)
    for _, l in ipairs(ladder) do
      if l.mine or l.price > ceiling or not canAdd(l) then break end
      add(l)
    end
    consider(target)
    return best
  end

  -- Automatic: undercut the next price "wall" by 1 silver, never above the cap.
  for _, l in ipairs(ladder) do
    local target = toSilver(l.price - 100)
    if target > ref * o.capMult / 100 then break end
    consider(target)
    if l.mine or not canAdd(l) then break end
    add(l)
  end
  return best
end

---------------------------------------------------------------------------
-- Price history and rivals
---------------------------------------------------------------------------
local function summarize(ladder)
  local total = 0
  for _, l in ipairs(ladder) do total = total + l.qty end
  return ladder[1] and ladder[1].price or 0, weightedMedian(ladder), total
end

local function isMe(who)
  local me = UnitName("player")
  return who == me or (me ~= nil and who:sub(1, #me + 1) == me .. "-")
end

local function rival(who)
  local r = db().rivals[who]
  if not r then
    r = { resets = 0, dominant = 0, last = 0, items = {} }
    db().rivals[who] = r
  end
  return r
end

-- Quantity each seller holds among listings priced at or under `limit`.
local function ownerShare(ladder, limit)
  local by, total = {}, 0
  for _, l in ipairs(ladder) do
    if l.price > limit then break end
    total = total + l.qty
    if l.owners then
      local n = math.max(#l.owners, 1)   -- one listing can group several sellers
      for _, who in ipairs(l.owners) do by[who] = (by[who] or 0) + l.qty / n end
    end
  end
  return by, total
end

-- Saves a snapshot for the graph. On a live search it also compares with the
-- last snapshot: cheap stock gone, floor up 20%+, and one seller owning most of
-- the new floor means someone else reset this market.
function R.RecordMarket(itemID, ladder, fromFullScan)
  if #ladder == 0 then return end
  local o, now = db(), time()
  local floor, med, total = summarize(ladder)

  local h = o.history[itemID] or {}
  o.history[itemID] = h
  local point = { t = now, floor = floor, med = med, qty = total }
  if h[#h] and now - h[#h].t < MERGE_SECS then h[#h] = point else h[#h + 1] = point end
  while #h > MAX_POINTS do table.remove(h, 1) end

  local prev = o.snap[itemID]
  if prev and not fromFullScan and now - prev.t < RESET_WINDOW and prev.cheapQty > 0 then
    local cheapNow = 0
    for _, l in ipairs(ladder) do
      if l.price >= prev.med * 0.8 then break end
      cheapNow = cheapNow + l.qty
    end
    local boughtByMe = (R.myBuys and R.myBuys[itemID] or 0) > prev.t
    if not boughtByMe and cheapNow <= prev.cheapQty * 0.2 and floor >= prev.floor * 1.2 then
      -- The resetter is a seller now near the new floor whose stock grew by at
      -- least 30% of the cheap stock that vanished (they bought it and relisted).
      local by = ownerShare(ladder, floor * 1.05)
      local vanished = prev.cheapQty - cheapNow
      local before = prev.owners or {}
      for who, q in pairs(by) do
        local grew = q - (before[who] or 0)
        if not isMe(who) and vanished > 0 and grew >= vanished * 0.3 then
          local r = rival(who)
          r.resets, r.last, r.items[itemID] = r.resets + 1, now, now
          ns.Print(string.format("|cffff6060Possible reset|r on %s: lowest price %s -> %s and the cheap stock is gone. Likely %s (listed %d new near the new price).",
            name(itemID), ns.Money(prev.floor), ns.Money(floor), who, math.floor(grew + 0.5)))
          ns.Fun.Play("ready")
        end
      end
    end
  end

  local cheapQty = 0
  for _, l in ipairs(ladder) do
    if l.price >= med * 0.8 then break end
    cheapQty = cheapQty + l.qty
  end
  -- Each seller's listed quantity, kept for the 30 biggest so saved data stays small.
  local all = ownerShare(ladder, math.huge)
  local list = {}
  for who, q in pairs(all) do list[#list + 1] = { who, q } end
  table.sort(list, function(x, y) return x[2] > y[2] end)
  local owners = {}
  for k = 1, math.min(#list, 30) do owners[list[k][1]] = list[k][2] end
  o.snap[itemID] = { t = now, floor = floor, med = med, total = total, cheapQty = cheapQty, owners = owners }
end

-- Full scan only (it names the seller of every auction): anyone holding half or
-- more of an item's listed quantity across at least 5 auctions controls it.
local function checkDominance(itemID, ladder)
  local qBy, nBy, total = {}, {}, 0
  for _, l in ipairs(ladder) do
    total = total + l.qty
    local who = l.owners and l.owners[1]
    if who then qBy[who] = (qBy[who] or 0) + l.qty; nBy[who] = (nBy[who] or 0) + 1 end
  end
  local now = time()
  for who, q in pairs(qBy) do
    if not isMe(who) and total > 0 and q / total >= 0.5 and nBy[who] >= 5 then
      local r = rival(who)
      if (r.items[itemID] or 0) < now - 3600 then r.dominant = r.dominant + 1 end
      r.last, r.items[itemID] = now, now
    end
  end
end

function R.RivalsFor(itemID)
  local out = {}
  for who, r in pairs(db().rivals) do if r.items[itemID] then out[#out + 1] = who end end
  table.sort(out)
  return out
end

---------------------------------------------------------------------------
-- Full scan: Scanner.lua hands over every auction as flat triples
-- (unit price, quantity, seller) per item. Read a slice per frame.
---------------------------------------------------------------------------
function R.OnFullScan(raw)
  local ids = {}
  for id in pairs(raw) do ids[#ids + 1] = id end
  local o, me, i, found = db(), UnitName("player"), 0, {}
  local function step()
    local stop = math.min(i + 400, #ids)
    while i < stop do
      i = i + 1
      local id, flat = ids[i], raw[ids[i]]
      if #flat >= 9 then   -- at least 3 auctions
        local stack = select(8, ns.GetItemInfo(id))
        if o.includeGear or stack == nil or stack > 1 or o.watch[id] then
          local ladder = {}
          for k = 1, #flat, 3 do
            local who = flat[k + 2]
            ladder[#ladder + 1] = { price = flat[k], qty = flat[k + 1], mine = (who ~= nil and who == me),
                                    owners = who and { who } or nil }
          end
          table.sort(ladder, function(a, b) return a.price < b.price end)
          checkDominance(id, ladder)
          if o.watch[id] then R.RecordMarket(id, ladder, true) end
          local plan = R.FindReset(ladder, id)
          if plan then found[#found + 1] = plan end
        end
      end
    end
    if i < #ids then C_Timer.After(0, step); return end
    table.sort(found, function(a, b) return a.profit > b.profit end)
    wipe(R.finds)
    for k = 1, math.min(#found, MAX_FINDS) do R.finds[k] = found[k].itemID end
    if #found > 0 then
      ns.Print(string.format("Full scan found %d possible reset(s). Open the Resets tab and press Find Resets to check the best %d live.",
        #found, #R.finds))
    end
    ns.Refresh()
  end
  step()
end

---------------------------------------------------------------------------
-- Live search: the watchlist plus the last full scan's finds, one at a time.
---------------------------------------------------------------------------
local worker = CreateFrame("Frame")
worker:Hide()

function R.ClearBuy()
  if buy.state == "quoting" or buy.state == "ready" then pcall(AH.CancelCommoditiesPurchase) end
  buy.state, buy.entry = nil, nil
end

function R.FindResets()
  if not ns.ahOpen then ns.Print("Open the auction house first."); return end
  if scan then ns.Print("Already checking prices."); return end
  if ns.Scanner.IsScanning() then ns.Print("Wait for the price scan to finish."); return end
  local ids, seen = {}, {}
  for id in pairs(db().watch) do seen[id] = true; ids[#ids + 1] = id end
  for _, id in ipairs(R.finds) do if not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
  if #ids == 0 then
    ns.Print("Nothing to check yet. Add items to the watchlist, or run a Full Scan to find resets across every item.")
    return
  end
  R.ClearBuy()
  wipe(R.queue)
  scan = { ids = ids, i = 1, phase = "next", deals = {} }
  ns.Print(string.format("Checking %d item(s) for resets...", #ids))
  worker:Show()
  ns.Refresh()
end

local function finishScan(aborted)
  local deals = scan.deals
  scan = nil
  worker:Hide()
  table.sort(deals, function(a, b) return a.profit > b.profit end)
  wipe(R.queue)
  local keep = cut()
  for _, d in ipairs(deals) do
    if d.kind == "commodity" then
      R.queue[#R.queue + 1] = { kind = "commodity", itemID = d.itemID, qty = d.qty, cost = d.cost,
                                maxUnit = d.maxUnit, target = d.target, profit = d.profit }
    else
      for _, b in ipairs(d.buys) do
        R.queue[#R.queue + 1] = { kind = "item", itemID = d.itemID, auctionID = b.auctionID, buyout = b.buyout,
                                  qty = b.qty, cost = b.buyout, target = d.target,
                                  profit = b.qty * d.target * keep - b.buyout }
      end
    end
  end
  if aborted then
    ns.Print("Reset check stopped early.")
  elseif #deals == 0 then
    ns.Print("No resets clear your limits right now.")
  else
    ns.Print(string.format("%d reset(s) found, %d buy(s) queued. Press Buy Next to work through them.", #deals, #R.queue))
    ns.Fun.Play("coin")
  end
  ns.Refresh()
end

local function nextItem()
  scan.i, scan.phase = scan.i + 1, "next"
  if scan.i > #scan.ids then finishScan(false) else ns.Refresh() end
end

local function currentID() return scan and scan.ids[scan.i] end

worker:SetScript("OnUpdate", function()
  local ok, err = pcall(function()
    if not scan then worker:Hide(); return end
    local now = GetTime()
    if scan.phase == "next" then
      if AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then return end
      local id = currentID()
      scan.key, scan.phase, scan.since = AH.MakeItemKey(id), "cache", now
      ns.RequestItem(id)
    end
    if scan.phase == "cache" then
      if AH.GetItemKeyInfo(scan.key) then   -- the search is ignored until the item is cached
        AH.SendSearchQuery(scan.key, SORTS, true)
        scan.phase, scan.since = "wait", now
      elseif now - scan.since > CACHE_WAIT then
        nextItem()
      end
      return
    end
    if scan.phase == "wait" and now - scan.since > SEARCH_TIMEOUT then nextItem() end
  end)
  if not ok then
    ns.ReportError("reset check", err)
    if scan then finishScan(true) end
  end
end)

local function byPrice(a, b) return a.price < b.price end

local function addDeal(plan, kind)
  if plan then plan.kind = kind; scan.deals[#scan.deals + 1] = plan end
end

ns.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(itemID)
  if not (scan and scan.phase == "wait" and itemID == currentID()) then return end
  local ladder = {}
  for i = 1, AH.GetNumCommoditySearchResults(itemID) or 0 do
    local r = AH.GetCommoditySearchResultInfo(itemID, i)
    if r and r.unitPrice and r.unitPrice > 0 then
      ladder[#ladder + 1] = { price = r.unitPrice, qty = r.quantity, mine = r.containsOwnerItem, owners = r.owners }
    end
  end
  table.sort(ladder, byPrice)
  R.RecordMarket(itemID, ladder)
  addDeal(R.FindReset(ladder, itemID), "commodity")
  nextItem()
end)

ns.On("ITEM_SEARCH_RESULTS_UPDATED", function(itemKey)
  if not (scan and scan.phase == "wait" and type(itemKey) == "table" and itemKey.itemID == currentID()) then return end
  local id, ladder = itemKey.itemID, {}
  for i = 1, AH.GetNumItemSearchResults(itemKey) or 0 do
    local r = AH.GetItemSearchResultInfo(itemKey, i)
    if r and r.buyoutAmount and r.buyoutAmount > 0 then
      local q = math.max(r.quantity or 1, 1)
      ladder[#ladder + 1] = { price = r.buyoutAmount / q, qty = q, mine = r.containsOwnerItem,
                              auctionID = r.auctionID, buyout = r.buyoutAmount, owners = r.owners }
    end
  end
  table.sort(ladder, byPrice)
  R.RecordMarket(id, ladder)
  addDeal(R.FindReset(ladder, id), "item")
  nextItem()
end)

ns.On("AUCTION_HOUSE_CLOSED", function()
  if scan then finishScan(true) end
  R.ClearBuy()
end)

---------------------------------------------------------------------------
-- Buying.
--   Stackable goods: click 1 asks the server for the real total; if it still
--   fits your limits, click 2 confirms. If the price moved it is skipped.
--   Other items: one click buys that auction at its buyout.
---------------------------------------------------------------------------
local function dropCurrent(msg)
  if msg then ns.Print(msg) end
  if buy.entry and R.queue[1] == buy.entry then table.remove(R.queue, 1) end
  buy.state, buy.entry = nil, nil
  ns.Refresh()
end

function R.BuyLabel()
  if buy.state == "ready" then return "|cff40ff40Confirm Buy|r" end
  if buy.state then return "Waiting..." end
  return #R.queue > 0 and string.format("Buy Next (%d)", #R.queue) or "Buy Next"
end

function R.NextStatus(entry)
  if entry ~= R.queue[1] then return "" end
  if buy.state == "ready" then return "|cff40ff40confirm|r" end
  if buy.state then return "|cffffd200waiting|r" end
  return "|cff40ff40next|r"
end

function R.BuyNext()
  if not ns.ahOpen then ns.Print("Open the auction house first."); return end
  if buy.state and buy.state ~= "ready" and GetTime() - (buy.t or 0) > BUY_TIMEOUT then R.ClearBuy() end
  if buy.state == "quoting" or buy.state == "confirming" then ns.Print("Waiting on the server..."); return end
  local e = R.queue[1]
  if not e then ns.Print("Nothing queued. Press Find Resets first."); return end

  if buy.state == "ready" and buy.entry == e then
    buy.state, buy.t = "confirming", GetTime()
    AH.ConfirmCommoditiesPurchase(e.itemID, e.qty)
    ns.Refresh()
    return
  end

  local left = db().budget - R.Spent()
  if e.cost > left then
    table.remove(R.queue, 1)
    ns.Print(string.format("Skipped %s: over your session budget (%s left).", name(e.itemID), ns.Money(left)))
    ns.Refresh()
    return
  end
  buy.entry, buy.t = e, GetTime()
  if e.kind == "commodity" then
    buy.state = "quoting"
    AH.StartCommoditiesPurchase(e.itemID, e.qty)
  else
    buy.state = "confirming"
    AH.PlaceBid(e.auctionID, e.buyout)
  end
  ns.Refresh()
end

function R.Skip(entry)
  for i, e in ipairs(R.queue) do
    if e == entry then
      if buy.entry == e then R.ClearBuy() end
      table.remove(R.queue, i)
      break
    end
  end
  ns.Refresh()
end

local function record(e, paid)
  ns.resetSpent = R.Spent() + paid
  local o = db()
  local h = o.holdings[e.itemID] or { qty = 0 }
  h.qty, h.target = h.qty + e.qty, e.target
  o.holdings[e.itemID] = h
  o.stats.bought = (o.stats.bought or 0) + 1
  o.stats.spent = (o.stats.spent or 0) + paid
  R.myBuys = R.myBuys or {}
  R.myBuys[e.itemID] = time()   -- so our own reset isn't flagged as a rival's
  ns.Print(string.format("Bought %dx %s for %s. Post them at %s each.", e.qty, name(e.itemID), ns.Money(paid), ns.Money(e.target)))
  ns.Fun.Play("coin")
  dropCurrent()
end

ns.On("COMMODITY_PRICE_UPDATED", function(unitPrice, totalPrice)
  local e = buy.entry
  if buy.state ~= "quoting" or not e then return end
  local left = db().budget - R.Spent()
  local profit = e.qty * e.target * cut() - totalPrice
  if totalPrice > e.cost * 1.01 + 1 or totalPrice > left or profit < db().minProfit * 10000 then
    pcall(AH.CancelCommoditiesPurchase)
    dropCurrent(string.format("Price moved on %s (now %s for %d). Skipped; press Find Resets to re-check.",
      name(e.itemID), ns.Money(totalPrice), e.qty))
    return
  end
  e.quote, buy.state = totalPrice, "ready"
  ns.Print(string.format("%dx %s for %s. Click Confirm Buy to buy.", e.qty, name(e.itemID), ns.Money(totalPrice)))
  ns.Refresh()
end)

ns.On("COMMODITY_PRICE_UNAVAILABLE", function()
  if buy.state ~= "quoting" then return end
  pcall(AH.CancelCommoditiesPurchase)
  dropCurrent("Those listings are gone. Skipped.")
end)

ns.On("COMMODITY_PURCHASE_SUCCEEDED", function()
  local e = buy.entry
  if buy.state == "confirming" and e and e.kind == "commodity" then record(e, e.quote or e.cost) end
end)

ns.On("COMMODITY_PURCHASE_FAILED", function()
  if buy.state == "confirming" then dropCurrent("Purchase failed. Skipped.") end
end)

ns.On("AUCTION_HOUSE_PURCHASE_COMPLETED", function(auctionID)
  local e = buy.entry
  if e and e.kind == "item" and e.auctionID == auctionID then record(e, e.buyout) end
end)

ns.On("AUCTION_HOUSE_SHOW_ERROR", function()
  local e = buy.entry
  if buy.state == "confirming" and e and e.kind == "item" then
    dropCurrent("That auction couldn't be bought (sold or cancelled). Skipped.")
  end
end)

---------------------------------------------------------------------------
-- Posting: one bought item per click at its reset price.
-- Auction purchases arrive in your mailbox; take them out first.
---------------------------------------------------------------------------
local function findInBags(itemID)
  local last = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
  for bag = 0, last do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      if C_Container.GetContainerItemID(bag, slot) == itemID then
        local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
        if C_Item.DoesItemExist(loc) and not C_Item.IsBound(loc) then return loc end
      end
    end
  end
end

function R.PostNext()
  if not ns.ahOpen then ns.Print("Open the auction house first."); return end
  local o = db()
  local d = o.duration
  for itemID, h in pairs(o.holdings) do
    local loc = findInBags(itemID)
    if loc then
      local price = toSilver(h.target)
      if AH.GetItemCommodityStatus(loc) == Enum.ItemCommodityStatus.Commodity then
        local qty = math.min(AH.GetAvailablePostCount(loc) or 0, h.qty)
        if qty > 0 then
          local deposit = AH.CalculateCommodityDeposit(itemID, d, qty) or 0
          AH.PostCommodity(loc, d, qty, price)
          ns.Print(string.format("Posted %dx %s at %s each (deposit %s).", qty, name(itemID), ns.Money(price), ns.Money(deposit)))
        end
        o.holdings[itemID] = nil
      else
        local deposit = AH.CalculateItemDeposit(loc, d, 1) or 0
        AH.PostItem(loc, d, 1, nil, price)
        h.qty = h.qty - 1
        if h.qty <= 0 then o.holdings[itemID] = nil end
        ns.Print(string.format("Posted %s at %s (deposit %s).", name(itemID), ns.Money(price), ns.Money(deposit)))
      end
      ns.Refresh()
      return
    end
  end
  if next(o.holdings) then
    ns.Print("Your bought items aren't in your bags. Auction purchases arrive by mail; collect them, then post.")
  else
    ns.Print("Nothing waiting to post.")
  end
end

---------------------------------------------------------------------------
-- Watchlist
---------------------------------------------------------------------------
function R.AddWatch(itemID, maxBuy, reset)
  db().watch[itemID] = { maxBuy = maxBuy, reset = reset }
  ns.RequestItem(itemID)
  ns.Print("Watching " .. name(itemID) .. ".")
  ns.Refresh()
end

function R.RemoveWatch(itemID)
  if db().watch[itemID] then
    db().watch[itemID] = nil
    ns.Print("Stopped watching " .. name(itemID) .. ".")
    ns.Refresh()
  end
end

-- Accepts "12", "12.5", "12g50s", "75s"; returns copper or nil.
function R.ParseGold(s)
  if not s then return nil end
  s = s:lower():gsub("%s", "")
  if s == "" then return nil end
  local n = tonumber(s)
  if n then return n > 0 and math.floor(n * 10000 + 0.5) or nil end
  local g = tonumber(s:match("([%d%.]+)g")) or 0
  local sv = tonumber(s:match("(%d+)s")) or 0
  local c = tonumber(s:match("(%d+)c")) or 0
  local total = math.floor(g * 10000 + sv * 100 + c + 0.5)
  return total > 0 and total or nil
end

---------------------------------------------------------------------------
-- Rows for the Resets tab (UI.lua draws them)
---------------------------------------------------------------------------
local function link(id) return (select(2, ns.GetItemInfo(id))) end

function R.Rows(filter)
  local o, rows = db(), {}
  if filter == "queue" then
    for i, e in ipairs(R.queue) do
      rows[#rows + 1] = { resetRow = "queue", entry = e, itemID = e.itemID, name = name(e.itemID), link = link(e.itemID),
        icon = ns.ItemIcon(e.itemID), qty = e.qty, cost = e.cost, target = e.target, profit = e.profit,
        status = R.NextStatus(e), isNext = (i == 1), order = i }
    end
  elseif filter == "post" then
    local keep = cut()
    for id, h in pairs(o.holdings) do
      local inBags = ns.GetItemCount(id) > 0
      rows[#rows + 1] = { resetRow = "post", itemID = id, name = name(id), link = link(id), icon = ns.ItemIcon(id),
        qty = h.qty, target = h.target, profit = h.qty * h.target * keep,
        status = inBags and "|cff40ff40in bags|r" or "|cffffd200check mail|r" }
    end
  elseif filter == "watch" then
    for id, w in pairs(o.watch) do
      local s = o.snap[id]
      rows[#rows + 1] = { resetRow = "watch", itemID = id, name = name(id), link = link(id), icon = ns.ItemIcon(id),
        maxBuy = w.maxBuy, reset = w.reset, floor = s and s.floor, seen = s and s.t, rivals = #R.RivalsFor(id) }
    end
  else
    for who, r in pairs(o.rivals) do
      local n = 0
      for _ in pairs(r.items) do n = n + 1 end
      rows[#rows + 1] = { resetRow = "rival", rival = who, name = "|cffff8080" .. who .. "|r", resets = r.resets,
        dominant = r.dominant, items = n, last = r.last }
    end
  end
  return rows
end

function R.StatusText()
  local o = db()
  local txt = string.format("Spent %s of %s this session", ns.Money(R.Spent()), ns.Money(o.budget))
  if scan then
    txt = txt .. string.format("\n|cffffd200Checking %d / %d: %s|r", scan.i, #scan.ids, name(scan.ids[scan.i]))
  elseif #R.finds > 0 then
    txt = txt .. string.format("\n%d full-scan find(s) ready to check", #R.finds)
  elseif not ns.ahOpen then
    txt = txt .. "  |cff999999(open the AH)|r"
  end
  return txt
end

function R.TrophyText()
  local st = db().stats
  local n = 0
  for _ in pairs(db().rivals) do n = n + 1 end
  return table.concat({
    "Resets bought: " .. (st.bought or 0),
    "Spent on resets " .. ns.Money(st.spent or 0),
    "Rivals spotted: " .. n,
  }, "   |cff8a6a3a·|r   ")
end

---------------------------------------------------------------------------
-- Price graph: lowest price and market median over time, one item per page.
---------------------------------------------------------------------------
local PW, PH = 380, 180
local g

local function graphItems()
  local o, ids = db(), {}
  for id, h in pairs(o.history) do if #h > 0 then ids[#ids + 1] = id end end
  table.sort(ids, function(a, b)
    local wa, wb = o.watch[a] and 0 or 1, o.watch[b] and 0 or 1
    if wa ~= wb then return wa < wb end
    return name(a) < name(b)
  end)
  return ids
end

local function drawGraph()
  for _, l in ipairs(g.lines) do l:Hide() end
  local ids = graphItems()
  local o = db()
  if #ids == 0 then
    g.item:SetText("")
    g.empty:SetText("No price history yet.\nPress Find Resets a few times while the auction house is open.")
    g.yTop:SetText(""); g.yBot:SetText(""); g.xL:SetText(""); g.xR:SetText(""); g.rivals:SetText("")
    return
  end
  g.empty:SetText("")
  if g.want then
    for k, id in ipairs(ids) do if id == g.want then g.index = k end end
    g.want = nil
  end
  if g.index < 1 then g.index = #ids elseif g.index > #ids then g.index = 1 end
  local id = ids[g.index]
  local h = o.history[id]
  g.item:SetText(string.format("%s  |cff999999(%d of %d)|r", link(id) or name(id), g.index, #ids))

  local tmin, tmax = h[1].t, h[#h].t
  if tmax <= tmin then tmax = tmin + 1 end
  local pmin, pmax = math.huge, 0
  for _, p in ipairs(h) do
    pmin, pmax = math.min(pmin, p.floor, p.med), math.max(pmax, p.floor, p.med)
  end
  local pad = (pmax - pmin) * 0.08
  pmin, pmax = math.max(0, pmin - pad), pmax + pad
  if pmax <= pmin then pmax = pmin + 100 end
  local function X(p) return (p.t - tmin) / (tmax - tmin) * PW end
  local function Y(v) return (v - pmin) / (pmax - pmin) * PH end

  local n = 0
  local function line(x1, y1, x2, y2, r, gr, b)
    n = n + 1
    local l = g.lines[n]
    if not l then
      l = g.plot:CreateLine(nil, "OVERLAY")
      l:SetThickness(2)
      g.lines[n] = l
    end
    l:SetColorTexture(r, gr, b, 1)
    l:SetStartPoint("BOTTOMLEFT", g.plot, x1, y1)
    l:SetEndPoint("BOTTOMLEFT", g.plot, x2, y2)
    l:Show()
  end
  for _, s in ipairs({ { "med", 0.3, 0.6, 1 }, { "floor", 1, 0.82, 0 } }) do
    local key = s[1]
    if #h == 1 then
      line(0, Y(h[1][key]), PW, Y(h[1][key]), s[2], s[3], s[4])
    else
      for i = 2, #h do line(X(h[i - 1]), Y(h[i - 1][key]), X(h[i]), Y(h[i][key]), s[2], s[3], s[4]) end
    end
  end

  g.yTop:SetText(ns.Money(pmax))
  g.yBot:SetText(ns.Money(pmin))
  g.xL:SetText(date("%m/%d %H:%M", tmin))
  g.xR:SetText(date("%m/%d %H:%M", h[#h].t))

  local lines = { "|cffffd200Sellers seen resetting or controlling this item:|r" }
  local names = R.RivalsFor(id)
  if #names == 0 then lines[#lines + 1] = "  none spotted yet" end
  for _, who in ipairs(names) do
    local r = o.rivals[who]
    lines[#lines + 1] = string.format("  |cffff8080%s|r  %d reset(s), controls %d market(s), last seen %s",
      who, r.resets, r.dominant, ns.Ago(r.last))
  end
  g.rivals:SetText(table.concat(lines, "\n"))
end

local function buildGraph()
  g = CreateFrame("Frame", "ProfitHoundGraphFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  g:SetSize(440, 340)
  g:SetPoint("CENTER", 0, 40)
  g:SetFrameStrata("DIALOG")
  g:SetClampedToScreen(true)
  g:SetMovable(true)
  g:EnableMouse(true)
  g:RegisterForDrag("LeftButton")
  g:SetScript("OnDragStart", g.StartMoving)
  g:SetScript("OnDragStop", g.StopMovingOrSizing)
  tinsert(UISpecialFrames, "ProfitHoundGraphFrame")
  if g.SetBackdrop then
    g:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 16,
      insets = { left = 4, right = 4, top = 4, bottom = 4 } })
    g:SetBackdropBorderColor(1, 0.78, 0.3)
  end
  g.bg = g:CreateTexture(nil, "BACKGROUND")
  g.bg:SetPoint("TOPLEFT", 4, -4)
  g.bg:SetPoint("BOTTOMRIGHT", -4, 4)
  local close = CreateFrame("Button", nil, g, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -4, -4)
  close:SetScript("OnClick", function() g:Hide() end)

  local title = g:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  pcall(title.SetFont, title, "Fonts\\MORPHEUS.TTF", 18, "OUTLINE")
  title:SetTextColor(1, 0.84, 0.3)
  title:SetPoint("TOP", 0, -12)
  title:SetText("Price History")

  g.item = g:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  g.item:SetPoint("TOP", 0, -36)
  for _, b in ipairs({ { "<", -1, "TOPLEFT", 14 }, { ">", 1, "TOPRIGHT", -14 } }) do
    local btn = CreateFrame("Button", nil, g, "UIPanelButtonTemplate")
    btn:SetSize(28, 20)
    btn:SetPoint(b[3], b[4], -32)
    btn:SetText(b[1])
    btn:SetScript("OnClick", function() g.index = g.index + b[2]; ns.Fun.Play("click"); drawGraph() end)
  end

  g.plot = CreateFrame("Frame", nil, g)
  g.plot:SetSize(PW, PH)
  g.plot:SetPoint("TOPLEFT", 30, -78)
  local bg = g.plot:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 0.5)
  for i = 1, 3 do
    local gl = g.plot:CreateTexture(nil, "BORDER")
    gl:SetColorTexture(1, 0.78, 0.3, 0.12)
    gl:SetSize(PW, 1)
    gl:SetPoint("BOTTOMLEFT", 0, PH * i / 4)
  end
  local function fs(font, ...)
    local s = g:CreateFontString(nil, "OVERLAY", font)
    s:SetPoint(...)
    return s
  end
  g.yTop  = fs("GameFontHighlightSmall", "BOTTOMLEFT", g.plot, "TOPLEFT", 0, 2)
  g.yBot  = fs("GameFontHighlightSmall", "TOPLEFT", g.plot, "BOTTOMLEFT", 0, -2)
  g.xL    = fs("GameFontDisableSmall", "TOPLEFT", g.plot, "BOTTOMLEFT", 0, -16)
  g.xR    = fs("GameFontDisableSmall", "TOPRIGHT", g.plot, "BOTTOMRIGHT", 0, -16)
  g.empty = fs("GameFontDisable", "CENTER", g.plot, "CENTER", 0, 0)
  local legend = fs("GameFontHighlightSmall", "TOPRIGHT", g.plot, "BOTTOMRIGHT", 0, -2)
  legend:SetText("|cffffd200- Lowest price|r   |cff4d99ff- Market median|r")
  g.rivals = fs("GameFontHighlightSmall", "TOPLEFT", g.plot, "BOTTOMLEFT", 0, -34)
  g.rivals:SetWidth(PW)
  g.rivals:SetJustifyH("LEFT")

  g.lines, g.index = {}, 1
  g:SetScript("OnShow", drawGraph)
  g:Hide()
end

function R.ShowGraph(itemID)
  if not g then buildGraph() end
  g.bg:SetTexture(ns.MEDIA .. (ns.Fun.IsWinterVeil() and "BackgroundWinter" or "Background"))
  g.want = itemID
  if g:IsShown() then drawGraph() else g:Show() end
end
