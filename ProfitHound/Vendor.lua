-- Profit Hound: Vendor flips
-- Learns what every merchant sells (price, stack size, limited stock, where),
-- watches limited-supply restocks, records what you buy from vendors, and reads
-- your auction house sale mails so you can see what your flips actually earned.
local ADDON, ns = ...

local V = {}
ns.Vendor = V

local RECIPE_CLASS = (Enum and Enum.ItemClass and Enum.ItemClass.Recipe) or 9
local DAY = 86400

---------------------------------------------------------------------------
-- Merchant API differs between client builds; read either form.
---------------------------------------------------------------------------
local function merchantInfo(i)
  if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
    local t = C_MerchantFrame.GetItemInfo(i)
    if type(t) == "table" then
      return t.name, t.price, t.stackCount or 1, t.numAvailable, t.hasExtendedCost
    end
  end
  -- name, texture, price, quantity, numAvailable, isPurchasable, isUsable, extendedCost
  local name, _, price, quantity, numAvailable, _, _, extendedCost = GetMerchantItemInfo(i)
  return name, price, quantity or 1, numAvailable, extendedCost
end

local function playerPos()
  if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return end
  local map = C_Map.GetBestMapForUnit("player")
  local pos = map and C_Map.GetPlayerMapPosition(map, "player")
  if pos then
    local x, y = pos:GetXY()
    if x and x > 0 then return math.floor(x * 1000) / 10, math.floor(y * 1000) / 10 end
  end
end

---------------------------------------------------------------------------
-- Merchant scan
---------------------------------------------------------------------------
function V.ScanMerchant()
  if not GetMerchantNumItems then return end
  local now = time()
  local npc = UnitName("npc") or "Merchant"
  local zone = GetZoneText and GetZoneText() or ""
  local x, y = playerPos()

  for i = 1, GetMerchantNumItems() do
    local name, price, stack, numAvailable, extended = merchantInfo(i)
    local link = GetMerchantItemLink(i)
    local id = ns.ItemIDFromLink(link)
    if id and name and price and price > 0 and not extended then
      stack = math.max(stack or 1, 1)
      local unit = price / stack
      ns.db.vendor[id] = unit                        -- used for crafting material costs

      local v = ns.db.vendorItems[id] or {}
      v.name, v.link, v.price, v.stack = name, link, unit, stack
      v.npc, v.zone, v.x, v.y = npc, zone, x, y
      local classID = select(6, ns.GetItemInfoInstant(id))
      v.isRecipe = (classID == RECIPE_CLASS) or v.isRecipe or false

      local limited = numAvailable and numAvailable >= 0
      v.limited = limited or false
      if limited then
        -- Restock learning: you saw it sold out, now it's back.
        if v.stock == 0 and numAvailable > 0 and v.soldOutAt then
          local gap = now - v.soldOutAt
          if gap > 30 then v.restockEst = math.min(v.restockEst or gap, gap) end
          v.soldOutAt = nil
        elseif numAvailable == 0 and not v.soldOutAt then
          v.soldOutAt = now
        end
        v.stock = numAvailable
      else
        v.stock, v.soldOutAt = nil, nil
      end
      v.seen = now
      ns.db.vendorItems[id] = v
    end
  end
  ns.Refresh()
end

local pending = false
local function queueScan()
  if pending then return end
  pending = true
  C_Timer.After(0.3, function() pending = false; V.ScanMerchant() end)
end
ns.On("MERCHANT_SHOW", queueScan)
ns.On("MERCHANT_UPDATE", queueScan)

---------------------------------------------------------------------------
-- Purchases: record every vendor buy, cost per unit and when.
---------------------------------------------------------------------------
ns.On("PLAYER_LOGIN", function()
  if not hooksecurefunc or not BuyMerchantItem then return end
  hooksecurefunc("BuyMerchantItem", function(index, quantity)
    local name, price, stack, _, extended = merchantInfo(index)
    local id = ns.ItemIDFromLink(GetMerchantItemLink(index))
    if not id or not price or price <= 0 or extended then return end
    stack = math.max(stack or 1, 1)
    local units = quantity or stack
    if GetMoney and GetMoney() < price / stack * units then return end  -- couldn't afford it
    table.insert(ns.db.ledger.buys, {
      id = id, name = name, units = units, cost = price / stack * units, t = time(), char = ns.charKey,
    })
  end)
end)

---------------------------------------------------------------------------
-- Sales: read auction "sold" invoices from the mailbox. Each mail is counted once.
---------------------------------------------------------------------------
local function scanInvoices()
  if not GetInboxNumItems or not GetInboxInvoiceInfo then return end
  local seen = ns.db.ledger.seenMail
  for i = 1, GetInboxNumItems() do
    local invoiceType, itemName, _, bid, _, deposit, consignment, _, _, _, count = GetInboxInvoiceInfo(i)
    if invoiceType == "seller" and itemName and bid then
      local daysLeft = select(7, GetInboxHeaderInfo(i)) or 30
      -- Sale mails live 30 days, so this recovers roughly when it was sent.
      local sentAt = time() - math.floor((30 - daysLeft) * DAY)
      local key = table.concat({ itemName, bid, deposit or 0, consignment or 0,
        math.floor(sentAt / 3600) }, "|")
      if not seen[key] then
        seen[key] = true
        table.insert(ns.db.ledger.sales, {
          name = itemName, units = (type(count) == "number" and count > 0) and count or nil,
          gross = bid, net = bid - (consignment or 0), t = sentAt, char = ns.charKey,
        })
        if ns.Fun then
          local units = (type(count) == "number" and count > 0) and count or 1
          local ok, err = pcall(ns.Fun.OnSale, itemName, bid - (consignment or 0), units)
          if not ok then ns.ReportError("flip stats", err) end
        end
      end
    end
  end
end
ns.On("MAIL_INBOX_UPDATE", function() C_Timer.After(0.5, scanInvoices) end)

-- Drop ledger entries older than 60 days so the saved file stays small.
ns.On("PLAYER_LOGIN", function()
  local cutoff = time() - 60 * DAY
  for _, list in ipairs({ ns.db.ledger.buys, ns.db.ledger.sales }) do
    for i = #list, 1, -1 do if (list[i].t or 0) < cutoff then table.remove(list, i) end end
  end
end)

---------------------------------------------------------------------------
-- Ledger summaries
---------------------------------------------------------------------------
-- Only items you have bought from a vendor count as flips.
local function flipNames()
  local names = {}
  for _, b in ipairs(ns.db.ledger.buys) do names[b.name] = true end
  return names
end

function V.Ledger(days, itemName)
  local since = time() - (days or 7) * DAY
  local flips = flipNames()
  local spent, earned, bought, sold = 0, 0, 0, 0
  for _, b in ipairs(ns.db.ledger.buys) do
    if b.t >= since and (not itemName or b.name == itemName) then
      spent, bought = spent + b.cost, bought + b.units
    end
  end
  for _, s in ipairs(ns.db.ledger.sales) do
    if s.t >= since and flips[s.name] and (not itemName or s.name == itemName) then
      earned, sold = earned + s.net, sold + (s.units or 1)
    end
  end
  return { spent = spent, earned = earned, net = earned - spent, bought = bought, sold = sold }
end

---------------------------------------------------------------------------
-- Rows for the Flips view
---------------------------------------------------------------------------
-- Time until a cleared limited item is expected back (nil if unknown).
function V.RestockIn(v)
  if not (v.limited and v.soldOutAt and v.restockEst) then return nil end
  return v.soldOutAt + v.restockEst - time()
end

function V.FlipRows(filter)
  local rows = {}
  local cut = ns.db.settings.ahCut
  for id, v in pairs(ns.db.vendorItems) do
    local keep = (filter == "limited" and v.limited) or (filter == "recipes" and v.isRecipe)
      or (filter ~= "limited" and filter ~= "recipes")
    if keep then
      local ah, ahTime = ns.GetAHPrice(id)
      local p = ns.db.prices[id]
      local profit = ah and (ah * (1 - cut) - v.price) or nil
      if not (ns.db.settings.hideUnpriced and not ah) then
        rows[#rows + 1] = {
          id = id, name = v.name, link = v.link, v = v, icon = ns.ItemIcon(id),
          buy = v.price, ah = ah, ahTime = ahTime, listed = p and p.qty,
          profit = profit, margin = (profit and v.price > 0) and (profit / v.price) or nil,
        }
      end
    end
  end
  return rows
end

-- Items worth searching the AH for: limited stock, recipes, and anything
-- already seen listed there. Skips bread, water and other vendor filler.
function V.ScanItemIDs()
  local ids = {}
  for id, v in pairs(ns.db.vendorItems) do
    if v.limited or v.isRecipe or ns.db.prices[id] then ids[#ids + 1] = id end
  end
  table.sort(ids)
  return ids
end
