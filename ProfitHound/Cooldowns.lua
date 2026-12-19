-- Profit Hound: Cooldown timers
-- Keeps a timer for every crafting cooldown on every character, and alerts
-- (chat + raid-warning text + sound) when one becomes ready, including ones
-- that finished while you were logged out or on another character.
local ADDON, ns = ...

-- Cooldowns that come from using an item rather than from a recipe.
local ITEM_CDS = {
  [15846] = "Salt Shaker",   -- Leatherworking: Refined Deeprock Salt
}

local function getItemCooldown(id)
  local fn = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
  if fn then return fn(id) end
end

-- GetTime() counts from when the computer started, in a 32-bit millisecond counter.
-- A cooldown that began before the last restart comes back with its start time
-- wrapped by 2^32 ms (about 49.7 days), so it looks like it started in the future.
local WRAP = 2 ^ 32 / 1000

-- Seconds left on a cooldown, correcting for that wrap.
function ns.CooldownRemaining(start, duration)
  local now = GetTime()
  while start > now do start = start - WRAP end
  return math.max(0, math.min(duration, start + duration - now))
end

local function scanItemCooldowns()
  if not ns.charKey then return end
  local cds = ns.db.cooldowns[ns.charKey]
  for id, label in pairs(ITEM_CDS) do
    if ns.GetItemCount(id) > 0 then
      local e = cds[label] or { prof = "Item", alerted = true }
      local start, dur = getItemCooldown(id)
      if start and dur and start > 0 and dur > 2 then   -- ignore the global cooldown
        local exp = time() + math.floor(ns.CooldownRemaining(start, dur))
        if math.abs((e.expires or 0) - exp) > 60 then e.alerted = false end
        e.expires = exp
      elseif (e.expires or 0) > time() + 60 then
        e.expires, e.alerted = 0, true   -- game says it's ready; drop a stale timer
      else
        e.expires = e.expires or 0
      end
      e.link = select(2, ns.GetItemInfo(id)) or e.link
      cds[label] = e
    end
  end
end

local function alert(name, char)
  local who = (char == ns.charKey) and "" or (" on " .. (char:match("^[^-]+") or char))
  local msg = name .. " is ready" .. who .. "!"
  ns.Print("|cff40ff40" .. msg .. "|r")
  if RaidNotice_AddMessage and RaidWarningFrame and ChatTypeInfo then
    RaidNotice_AddMessage(RaidWarningFrame, msg, ChatTypeInfo["RAID_WARNING"])
  end
  if ns.db.settings.alertSound and PlaySound then
    PlaySound((SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959)
  end
end

local function checkReady()
  local now = time()
  for char, list in pairs(ns.db.cooldowns) do
    for name, e in pairs(list) do
      if (e.expires or 0) > 0 and e.expires <= now and not e.alerted then
        e.alerted = true
        alert(name, char)
      end
    end
  end
end

ns.On("PLAYER_LOGIN", function()
  C_Timer.After(5, function()
    scanItemCooldowns()
    checkReady()
  end)
  C_Timer.NewTicker(5, checkReady)
end)

ns.On("BAG_UPDATE_COOLDOWN", function()
  scanItemCooldowns()
  ns.Refresh()
end)

-- Rows for the cooldown view.
function ns.CooldownRows()
  local rows, now = {}, time()
  for char, list in pairs(ns.db.cooldowns) do
    for name, e in pairs(list) do
      local id = ns.ItemIDFromLink(e.link)
      rows[#rows + 1] = {
        name   = name,
        link   = e.link,
        char   = char:match("^[^-]+") or char,
        prof   = e.prof,
        remain = math.max(0, (e.expires or 0) - now),
        icon   = ns.ItemIcon(id),
      }
    end
  end
  return rows
end
