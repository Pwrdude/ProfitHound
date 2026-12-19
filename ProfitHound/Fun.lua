-- Profit Hound: Fun
-- Festive theme (gold rush all year, Winter Veil touches in season), sounds,
-- lifetime stats, record tracking and goblin quips for the status bar.
local ADDON, ns = ...

local Fun = {}
ns.Fun = Fun

---------------------------------------------------------------------------
-- Winter Veil: Dec 15 - Jan 2 when festive mode is "auto" (Settings page)
---------------------------------------------------------------------------
function Fun.IsWinterVeil()
  local mode = ns.db and ns.db.settings.festive or "auto"
  if mode == "on" then return true end
  if mode == "off" then return false end
  local t = date("*t")
  return (t.month == 12 and t.day >= 15) or (t.month == 1 and t.day <= 2)
end

---------------------------------------------------------------------------
-- Sounds (all switched off together on the Settings page)
---------------------------------------------------------------------------
local SOUNDS = {
  coin   = { "LOOT_WINDOW_COIN_SOUND", 120 },
  record = { "UI_EPICLOOT_TOAST", 31578, "LEVELUPSOUND", 888 },
  ready  = { "RAID_WARNING", 8959 },
  click  = { "IG_MAINMENU_OPTION_CHECKBOX_ON", 856 },
  open   = { "IG_BACKPACK_OPEN", 862 },
  map    = { "MAP_PING", 3175 },
}

function Fun.Play(kind)
  if not (ns.db and ns.db.settings.alertSound) or not PlaySound then return end
  local list = SOUNDS[kind]
  if not list then return end
  for _, s in ipairs(list) do
    local id = type(s) == "string" and SOUNDKIT and SOUNDKIT[s] or (type(s) == "number" and s or nil)
    if id and pcall(PlaySound, id, "Master") then return end
  end
end

---------------------------------------------------------------------------
-- Goblin quips (original lines) shown under the title
---------------------------------------------------------------------------
local QUIPS = {
  "Buy low, sell high, and never pay retail.",
  "Every vendor is just an auction house that doesn't know it yet.",
  "A coin saved is a coin you can flip twice.",
  "Margins don't lie. Undercutters do.",
  "If it's not on cooldown, it's not making money.",
  "Gold doesn't sleep. Neither should your scanner.",
  "One crafter's trash is another crafter's reagents.",
  "Profit is just patience with a price tag.",
  "Never trust a listing that's too good to be true. Buy it anyway.",
  "The early goblin gets the limited-stock pattern.",
  "Tip: hover a row to see exactly where the gold comes from.",
  "Tip: Shift + mouse wheel scrolls a whole page.",
  "The best quests pay in gold. The rest pay in boar livers.",
  "Every quest giver is a bank that doesn't know it yet.",
  "Don't skip the turn-in. That's where the gold is.",
  "A good hound sniffs out every copper.",
  "Tip: click a quest to open it in your quest log.",
  "Tip: right-click a quest for just its waypoint.",
}
local WINTER_QUIPS = {
  "Greatfather Winter checks his list. Then he checks your margins.",
  "Deck the halls with stacks of gold!",
  "Tis the season to undercut by one copper.",
  "Smokywood Pastures has nothing on these profits.",
  "Wrap your profits in shiny paper this Winter Veil.",
  "Snow is falling, prices are rising. Happy Winter Veil!",
  "The best gift is a crafting cooldown that's ready.",
  "Greatfather Winter has a list. Yours is ranked by gold.",
  "Tis the season to turn in for silver and gold.",
}

function Fun.Quip()
  local pool = QUIPS
  if Fun.IsWinterVeil() and math.random() < 0.6 then pool = WINTER_QUIPS end
  return pool[math.random(#pool)]
end

---------------------------------------------------------------------------
-- Lifetime stats (kept forever, unlike the 60-day ledger)
---------------------------------------------------------------------------
local function stats() return ns.db.stats end

-- Average vendor cost per unit for an item, from the purchase ledger.
local function avgBuyCost(name)
  local cost, units = 0, 0
  for _, b in ipairs(ns.db.ledger.buys) do
    if b.name == name then cost, units = cost + b.cost, units + b.units end
  end
  if units > 0 then return cost / units end
end

function Fun.Celebrate(msg)
  ns.Print("|cffffd200" .. msg .. "|r")
  if RaidNotice_AddMessage and RaidWarningFrame and ChatTypeInfo then
    RaidNotice_AddMessage(RaidWarningFrame, msg, ChatTypeInfo["RAID_WARNING"])
  end
  Fun.Play("record")
  if ns.FX and ns.FX.CoinBurst then ns.FX.CoinBurst(18) end
end

-- Called by Vendor.lua for each newly seen "Auction successful" mail.
function Fun.OnSale(name, net, units)
  local avg = avgBuyCost(name)
  if not avg then return end                 -- not something you bought from a vendor
  local st = stats()
  local profit = net - avg * (units or 1)
  st.flipsSold = (st.flipsSold or 0) + (units or 1)
  st.lifetimeFlipNet = (st.lifetimeFlipNet or 0) + profit
  if profit > 0 and profit > ((st.bestFlip and st.bestFlip.profit) or 0) then
    st.bestFlip = { name = name, profit = profit, t = time() }
    Fun.Celebrate("New record flip! " .. name .. " made " .. ns.Money(profit))
  end
end

-- Called by Scanner.lua when a scan finishes.
function Fun.OnScanComplete(count, aborted)
  local st = stats()
  if not aborted then st.scans = (st.scans or 0) + 1 end
  if count > 0 then Fun.Play("coin") end
  if ns.FX and ns.FX.CoinBurst and count > 0 then ns.FX.CoinBurst(10) end

  -- Best craft right now; celebrate if it beats the all-time record.
  local best, bestName
  for _, list in pairs(ns.db.recipes) do
    for _, r in pairs(list) do
      local ev = r.itemID and ns.EvaluateRecipe(r)
      if ev and ev.profit and (not best or ev.profit > best) then best, bestName = ev.profit, r.itemName or r.name end
    end
  end
  if best and best > 0 and best > ((st.bestCraft and st.bestCraft.profit) or 0) then
    st.bestCraft = { name = bestName, profit = best, t = time() }
    Fun.Celebrate("New top craft! " .. bestName .. " for " .. ns.Money(best) .. " profit")
  end
end

-- Called by Quests.lua when a turn-in pays gold.
function Fun.OnQuestPaid(title, money)
  local st = stats()
  st.questEarned = (st.questEarned or 0) + money
  st.questTurnIns = (st.questTurnIns or 0) + 1
  if money > ((st.bestQuest and st.bestQuest.money) or 0) then
    st.bestQuest = { title = title, money = money, t = time() }
    Fun.Celebrate("New record payday! " .. title .. " paid " .. ns.Money(money))
  else
    Fun.Play("coin")
  end
end

-- One line for the trophy bar at the bottom of the window.
function Fun.TrophyText(view)
  if view == "resets" and ns.Resets then return ns.Resets.TrophyText() end
  local st = stats()
  if view == "quests" then
    local parts = { "Quest gold earned " .. ns.Money(st.questEarned or 0), "Turn-ins: " .. (st.questTurnIns or 0) }
    if st.bestQuest then parts[#parts + 1] = "Best payday: " .. (st.bestQuest.title or "?") .. " " .. ns.Money(st.bestQuest.money) end
    return table.concat(parts, "   |cff8a6a3a·|r   ")
  end
  local parts = {}
  local net = st.lifetimeFlipNet or 0
  parts[#parts + 1] = "Lifetime flips " .. (net >= 0 and "|cff40ff40+|r" or "") .. ns.Money(net)
  if st.bestFlip then parts[#parts + 1] = "Best flip: " .. st.bestFlip.name .. " " .. ns.Money(st.bestFlip.profit) end
  if st.bestCraft then parts[#parts + 1] = "Top craft: " .. st.bestCraft.name .. " " .. ns.Money(st.bestCraft.profit) end
  parts[#parts + 1] = "Scans: " .. (st.scans or 0)
  return table.concat(parts, "   |cff8a6a3a·|r   ")
end
