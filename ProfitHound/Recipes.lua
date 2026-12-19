-- Profit Hound: Recipes
-- Learns your recipes, their materials and their cooldowns whenever one of your
-- profession windows is open. Forever uses the modern profession system
-- (C_TradeSkillUI), where every recipe has a recipe ID and a "schematic".
local ADDON, ns = ...

local TS = C_TradeSkillUI

-- Crafts known to have a cooldown even while it's ready (the API only reports a
-- cooldown while it is ticking). Anything else is picked up the first time it is on cooldown.
local KNOWN_CD = { ["Mooncloth"] = true }
local function isCooldownRecipe(name)
  return KNOWN_CD[name] or (type(name) == "string" and name:find("^Transmute") ~= nil)
end

local BASIC = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic or 1

local function storeRecipe(prof, r, cd)
  ns.db.recipes[prof] = ns.db.recipes[prof] or {}
  local old = ns.db.recipes[prof][r.name]
  r.hasCooldown = (old and old.hasCooldown) or (cd ~= nil) or isCooldownRecipe(r.name) or false
  ns.db.recipes[prof][r.name] = r

  if r.hasCooldown and ns.charKey then
    local cds = ns.db.cooldowns[ns.charKey]
    local e = cds[r.name] or { alerted = true }
    e.prof = prof
    e.link = r.link or e.link
    if cd and cd > 0 then
      local exp = time() + math.floor(cd)
      if math.abs((e.expires or 0) - exp) > 60 then e.alerted = false end
      e.expires = exp
    else
      e.expires = 0          -- ready, and you're looking at it, so no alert needed
      e.alerted = true
    end
    cds[r.name] = e
  end
end

local function recipeIDs()
  if TS.GetAllRecipeIDs then
    local ids = TS.GetAllRecipeIDs()
    if ids and #ids > 0 then return ids end
  end
  if TS.GetFilteredRecipeIDs then return TS.GetFilteredRecipeIDs() or {} end
  return {}
end

-- Remaining cooldown in seconds, or nil when the recipe is ready / has none.
local function recipeCooldown(id)
  if not TS.GetRecipeCooldown then return nil end
  local cooldown, _, charges, maxCharges = TS.GetRecipeCooldown(id)
  if (maxCharges or 0) > 0 and charges and (charges > 0 or not cooldown) then return nil end
  return cooldown
end

local function scanProfession()
  if not TS or not TS.GetBaseProfessionInfo then return false end
  if TS.IsTradeSkillReady and not TS.IsTradeSkillReady() then return true end
  if TS.IsDataSourceChanging and TS.IsDataSourceChanging() then return true end
  -- Only your own professions: skip someone else's linked list, guild lists and NPC crafting.
  if (TS.IsTradeSkillLinked and TS.IsTradeSkillLinked()) or (TS.IsTradeSkillGuild and TS.IsTradeSkillGuild())
    or (TS.IsNPCCrafting and TS.IsNPCCrafting()) then return false end

  local info = TS.GetBaseProfessionInfo()
  local prof = info and (info.parentProfessionName or info.professionName)
  if not prof or prof == "" then return false end

  local incomplete, count = false, 0
  for _, id in ipairs(recipeIDs()) do
    local ri = TS.GetRecipeInfo(id)
    if ri and ri.learned and ri.name then
      local sc = TS.GetRecipeSchematic(id, false)
      local outID = sc and sc.outputItemID
      local link
      if TS.GetRecipeOutputItemData then
        local od = TS.GetRecipeOutputItemData(id)
        link = od and od.hyperlink
      end
      if not link and outID then link = select(2, ns.GetItemInfo(outID)) end
      if outID and not link then ns.RequestItem(outID); incomplete = true end

      local reagents = {}
      for _, slot in ipairs(sc and sc.reagentSlotSchematics or {}) do
        local isBasic = slot.reagentType == BASIC
        local mandatory = slot.required ~= false
        local item = slot.reagents and slot.reagents[1]
        if isBasic and mandatory and item and item.itemID then
          local name = ns.ItemName(item.itemID)
          if not name then ns.RequestItem(item.itemID); incomplete = true end
          reagents[#reagents + 1] = { id = item.itemID, name = name or ("item:" .. item.itemID),
            count = slot.quantityRequired or 1 }
        end
      end

      storeRecipe(prof, {
        name = ri.name, recipeID = id, link = link,
        itemID = outID or ns.ItemIDFromLink(link),
        itemName = ns.NameFromLink(link) or (outID and ns.ItemName(outID)),
        minMade = (sc and sc.quantityMin) or 1, maxMade = (sc and sc.quantityMax) or (sc and sc.quantityMin) or 1,
        reagents = reagents,
      }, recipeCooldown(id))
      count = count + 1
    end
  end
  ns.lastProfScan = { prof = prof, count = count }
  return incomplete
end

---------------------------------------------------------------------------
-- These events fire in bursts, and item names that aren't cached yet come
-- back empty, so scans are debounced and retried a few times.
---------------------------------------------------------------------------
local pending, retries = false, 0

local function schedule(delay)
  if pending then return end
  pending = true
  C_Timer.After(delay or 0.5, function()
    pending = false
    local ok, incomplete = pcall(scanProfession)
    if not ok then ns.ReportError("profession scan", incomplete); return end
    ns.Refresh()
    if incomplete and retries < 4 then
      retries = retries + 1
      schedule(2)
    end
  end)
end

ns.On("TRADE_SKILL_SHOW", function() retries = 0; schedule(1) end)
ns.On("TRADE_SKILL_LIST_UPDATE", function() schedule() end)
ns.On("TRADE_SKILL_DATA_SOURCE_CHANGED", function() retries = 0; schedule(1) end)
