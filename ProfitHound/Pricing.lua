-- Profit Hound: Pricing
-- Turns stored auction and vendor prices into cost, revenue and profit per recipe.
local ADDON, ns = ...

-- Auction price for one item: the "market" price (cheapest 15% of listed quantity),
-- which is less fooled by a single cheap listing than the absolute minimum.
function ns.GetAHPrice(itemID)
  local p = itemID and ns.db.prices[itemID]
  if not p then return nil end
  return p.market or p.min, p.t
end

function ns.GetVendorPrice(itemID)
  return itemID and ns.db.vendor[itemID]
end

-- What one unit of a material costs you: the cheaper of vendor and auction house.
function ns.GetMatCost(itemID)
  local ah, v = ns.GetAHPrice(itemID), ns.GetVendorPrice(itemID)
  if ah and v then
    if v <= ah then return v, "vendor" end
    return ah, "AH"
  end
  if v then return v, "vendor" end
  if ah then return ah, "AH" end
  return nil
end

-- Full evaluation of one recipe.
function ns.EvaluateRecipe(r)
  local cost, missing = 0, false
  for _, re in ipairs(r.reagents or {}) do
    local c = ns.GetMatCost(re.id)
    if c then cost = cost + c * re.count else missing = true end
  end
  if not r.reagents or #r.reagents == 0 then missing = true end

  local sell, sellTime = ns.GetAHPrice(r.itemID)
  local made = ((r.minMade or 1) + (r.maxMade or r.minMade or 1)) / 2
  local revenue = sell and sell * made * (1 - ns.db.settings.ahCut)

  local profit = (revenue and not missing) and (revenue - cost) or nil
  return {
    sell     = sell,
    sellTime = sellTime,
    made     = made,
    revenue  = revenue,
    cost     = (not missing) and cost or nil,
    partial  = cost,
    missing  = missing,
    profit   = profit,
    margin   = (profit and cost > 0) and (profit / cost) or nil,
  }
end
