-- Profit Hound: Core
-- CraftProfit, Gold Quests and Reset Hound in one addon.
-- Shared namespace, saved data, event dispatch, API shims, helpers and slash commands.
-- WoW Forever (1.60.x, Interface 16001) runs on the modern game engine: auction
-- house is C_AuctionHouse, professions are C_TradeSkillUI, item calls live in C_Item.
local ADDON, ns = ...

ns.version = "1.2.0"
ns.MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\Media\\"

-- Everything that persists between sessions lives in ProfitHoundDB (account-wide).
local defaults = {
  prices      = {},   -- [itemID] = { min =, market =, qty =, t = }   (copper per single item)
  vendor      = {},   -- [itemID] = copper per item, learned when you open a merchant
  recipes     = {},   -- [profession] = { [recipeName] = recipe }
  cooldowns   = {},   -- [charKey] = { [recipeName] = { prof =, link =, expires =, alerted = } }
  vendorItems = {},   -- [itemID] = { name, price, stack, limited, stock, npc, zone, x, y, restockEst, ... }
  ledger      = { buys = {}, sales = {}, seenMail = {} },   -- vendor purchases and AH sale mails
  stats       = {},   -- lifetime: scans, flipsSold, lifetimeFlipNet, bestFlip, bestCraft
  lastScan    = 0,
  lastFullScan = 0,
  minimap     = { angle = 200, hide = false },
  lastView    = "profit",   -- the tab the window opens on
  quests      = {},   -- [questID] = { id, title, level, money, source, faction, start, finish, nextStep, ... }
  questOpts   = {
    zoneOnly      = false,  -- only quests that start or end in this zone
    hideHigh      = true,   -- hide quests well above your level
    levelPad      = 3,      -- "well above" = more than this many levels
    hideCompleted = true,   -- hide quests this character already finished
    maxWaypoints  = 15,     -- how many to send to TomTom at once
  },
  resets      = {     -- Resets tab (formerly Reset Hound)
    budget      = 5000 * 10000, -- most copper spent on resets per session
    minMargin   = 15,     -- profit after the AH cut, % of what you pay
    minProfit   = 10,     -- skip resets that make less than this many gold
    maxQty      = 1000,   -- most units bought per item per reset
    capMult     = 150,    -- never reset above this % of the item's market median
    duration    = 2,      -- post for 1 = 12h, 2 = 24h, 3 = 48h
    includeGear = false,  -- full scan also looks at non-stackable items
    watch       = {},     -- [itemID] = { maxBuy = copper?, reset = copper? }
    holdings    = {},     -- [itemID] = { target = copper, qty = n } bought, waiting to post
    history     = {},     -- [itemID] = { { t, floor, med, qty }, ... } for the price graph
    snap        = {},     -- [itemID] = last market snapshot, used to spot other resetters
    rivals      = {},     -- [seller] = { resets, dominant, last, items = { [itemID] = time } }
    stats       = {},     -- bought, spent
  },
  imported    = {},   -- which old addons' data has been copied in
  settings    = {
    ahCut        = 0.05,   -- auction house cut taken from the sale price
    alertSound   = true,
    openWithAH   = true,   -- open the window next to the auction house
    hideUnpriced = false,
    festive      = "auto", -- Winter Veil look: "auto" (Dec 15 - Jan 2), "on" or "off"
    snow         = true,   -- falling snow in Winter Veil mode
  },
}

local function fillDefaults(src, dst)
  for k, v in pairs(src) do
    if type(v) == "table" then
      if type(dst[k]) ~= "table" then dst[k] = {} end
      fillDefaults(v, dst[k])
    elseif dst[k] == nil then
      dst[k] = v
    end
  end
end

---------------------------------------------------------------------------
-- API shims: prefer the modern C_ namespaces, fall back to old globals.
---------------------------------------------------------------------------
local C_Item = C_Item or {}

function ns.GetItemInfo(item)
  if C_Item.GetItemInfo then return C_Item.GetItemInfo(item) end
  if GetItemInfo then return GetItemInfo(item) end
end

-- Works without the item being cached: id, type, subtype, equipLoc, icon, classID, subclassID
function ns.GetItemInfoInstant(item)
  if C_Item.GetItemInfoInstant then return C_Item.GetItemInfoInstant(item) end
  if GetItemInfoInstant then return GetItemInfoInstant(item) end
end

function ns.GetItemCount(id)
  if C_Item.GetItemCount then return C_Item.GetItemCount(id) or 0 end
  if GetItemCount then return GetItemCount(id) or 0 end
  return 0
end

function ns.ItemIcon(itemID)
  if not itemID then return nil end
  if C_Item.GetItemIconByID then return C_Item.GetItemIconByID(itemID) end
  return (select(5, ns.GetItemInfoInstant(itemID)))
end

function ns.ItemName(itemID)
  if not itemID then return nil end
  if C_Item.GetItemNameByID then
    local n = C_Item.GetItemNameByID(itemID)
    if n then return n end
  end
  return (ns.GetItemInfo(itemID))
end

-- Ask the game to load item data it hasn't cached yet.
function ns.RequestItem(itemID)
  if itemID and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
end

function ns.InsertChatLink(link)
  if ChatFrameUtil and ChatFrameUtil.InsertLink then return ChatFrameUtil.InsertLink(link) end
  if ChatEdit_InsertLink then return ChatEdit_InsertLink(link) end
end

---------------------------------------------------------------------------
-- Event dispatch: any file can call ns.On("EVENT", function(...) end).
-- An event this client doesn't know is reported once instead of breaking the addon.
---------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
local handlers = {}
ns.badEvents = {}

local function eventIsValid(event)
  if C_EventUtils and C_EventUtils.IsEventValid then return C_EventUtils.IsEventValid(event) end
  return true
end

function ns.On(event, fn)
  if not handlers[event] then
    local ok = eventIsValid(event) and pcall(eventFrame.RegisterEvent, eventFrame, event)
    if not ok then
      ns.badEvents[#ns.badEvents + 1] = event
      return
    end
    handlers[event] = {}
  end
  table.insert(handlers[event], fn)
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
  local list = handlers[event]
  if not list then return end
  for _, fn in ipairs(list) do
    local ok, err = pcall(fn, ...)
    if not ok then ns.ReportError(event, err) end
  end
end)

-- Show each distinct error once per session in chat (it is also in WoW's own log).
local reported = {}
function ns.ReportError(where, err)
  local key = tostring(where) .. tostring(err)
  if reported[key] then return end
  reported[key] = true
  ns.Print("|cffff4040error in " .. tostring(where) .. ": " .. tostring(err) .. "|r")
end

-- UI.lua replaces these; stubs keep early calls safe.
ns.Refresh   = function() end
ns.SetStatus = function() end

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
function ns.Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cffffd200Profit Hound|r: " .. tostring(msg))
end

function ns.ItemIDFromLink(link)
  if type(link) ~= "string" then return nil end
  return tonumber(link:match("item:(%d+)"))
end

function ns.NameFromLink(link)
  if type(link) ~= "string" then return nil end
  return link:match("%[(.-)%]")
end

-- Copper amount to colored g/s/c text. Handles nil and negative values.
function ns.Money(c)
  if c == nil then return "|cff777777--|r" end
  local neg = c < 0
  c = math.floor(math.abs(c) + 0.5)
  local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local txt
  if g > 0 then
    txt = string.format("|cffffd700%dg|r |cffc7c7cf%ds|r", g, s)
  elseif s > 0 then
    txt = string.format("|cffc7c7cf%ds|r |cffeda55f%dc|r", s, cp)
  else
    txt = string.format("|cffeda55f%dc|r", cp)
  end
  if neg then txt = "|cffff4040-|r" .. txt end
  return txt
end

function ns.Duration(sec)
  sec = math.floor(sec or 0)
  if sec <= 0 then return "Ready" end
  local d = math.floor(sec / 86400)
  local h = math.floor(sec % 86400 / 3600)
  local m = math.floor(sec % 3600 / 60)
  local s = sec % 60
  if d > 0 then return string.format("%dd %dh", d, h) end
  if h > 0 then return string.format("%dh %dm", h, m) end
  if m > 0 then return string.format("%dm %ds", m, s) end
  return s .. "s"
end

function ns.Ago(t)
  if not t or t == 0 then return "never" end
  local d = time() - t
  if d < 60 then return "just now" end
  return ns.Duration(d) .. " ago"
end

-- "Name-Realm"; the realm can be blank right at login, so it fills in later.
function ns.UpdateCharKey()
  local name = UnitName("player")
  local realm = (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName and GetRealmName()) or ""
  if not name or not ns.db then return end
  local key = (realm ~= "") and (name .. "-" .. realm) or name
  local cds = ns.db.cooldowns
  cds[key] = cds[key] or {}
  -- Fold in timers saved under an incomplete key ("Name" or "Name-") from earlier logins.
  for _, old in ipairs({ ns.charKey, name, name .. "-" }) do
    if old and old ~= key and cds[old] then
      for k, v in pairs(cds[old]) do cds[key][k] = cds[key][k] or v end
      cds[old] = nil
    end
  end
  ns.charKey = key
end

-- Warn loudly if this client is missing an API we depend on.
function ns.CheckAPI(verbose)
  local needed = {
    { "C_AuctionHouse", "ReplicateItems" }, { "C_AuctionHouse", "GetReplicateItemInfo" },
    { "C_AuctionHouse", "SendSearchQuery" }, { "C_AuctionHouse", "MakeItemKey" },
    { "C_TradeSkillUI", "GetRecipeSchematic" }, { "C_TradeSkillUI", "GetRecipeInfo" },
    { "C_TradeSkillUI", "GetBaseProfessionInfo" }, { "C_TradeSkillUI", "GetRecipeCooldown" },
    { "C_Item", "GetItemInfo" }, { "C_Item", "GetItemCount" },
    { "C_Timer", "After" }, { nil, "GetMerchantNumItems" }, { nil, "GetInboxInvoiceInfo" },
  }
  local missing = {}
  for _, n in ipairs(needed) do
    local ok
    if n[1] then ok = _G[n[1]] and _G[n[1]][n[2]] else ok = _G[n[2]] end
    if not ok then missing[#missing + 1] = (n[1] and (n[1] .. ".") or "") .. n[2] end
  end
  for _, e in ipairs(ns.badEvents) do missing[#missing + 1] = "event " .. e end
  if #missing > 0 then
    ns.Print("|cffff4040This client is missing: " .. table.concat(missing, ", ") ..
      ". Some features will not work.|r")
  elseif verbose then
    local _, build, _, iface = GetBuildInfo()
    ns.Print(string.format("All required APIs present (client %s, interface %s, version %s).",
      tostring(build), tostring(iface), ns.version))
  end
end

---------------------------------------------------------------------------
-- Startup
---------------------------------------------------------------------------
ns.fillDefaults = function(dst) fillDefaults(defaults, dst) end

ns.On("ADDON_LOADED", function(name)
  if name ~= ADDON then return end
  ProfitHoundDB = ProfitHoundDB or {}
  fillDefaults(defaults, ProfitHoundDB)
  ns.db = ProfitHoundDB
  if ns.Import then ns.Import.Run() end     -- copy in CraftProfit / Gold Quests data once
end)

ns.On("PLAYER_LOGIN", function()
  if ns.Import then ns.Import.Run() end     -- in case an old addon loaded after us
  ns.UpdateCharKey()
  ns.CheckAPI(false)
end)

ns.On("PLAYER_ENTERING_WORLD", function() ns.UpdateCharKey() end)

---------------------------------------------------------------------------
-- Slash commands. Everything is also in the window (minimap button) and its
-- Settings page, so none of these are needed.
---------------------------------------------------------------------------
SLASH_PROFITHOUND1 = "/ph"
SLASH_PROFITHOUND2 = "/profithound"
SlashCmdList.PROFITHOUND = function(input)
  local cmd = (input or ""):lower():match("^%s*(%S*)")
  if cmd == "" then
    ns.ToggleMain(nil)
  elseif cmd == "profit" or cmd == "profits" then
    ns.ToggleMain("profit")
  elseif cmd == "flips" then
    ns.ToggleMain("flips")
  elseif cmd == "cd" or cmd == "cooldowns" then
    ns.ToggleMain("cd")
  elseif cmd == "quests" or cmd == "gold" then
    ns.ToggleMain("quests")
  elseif cmd == "resets" or cmd == "reset" then
    ns.ToggleMain("resets")
  elseif cmd == "settings" or cmd == "options" then
    ns.ShowSettings()
  elseif cmd == "debug" then
    ns.CheckAPI(true)
  else
    ns.Print("Click the Profit Hound button on the minimap. Everything, settings included, is in that window.")
    ns.Print("Shortcuts: /ph, /ph profit, /ph flips, /ph cd, /ph quests, /ph resets, /ph settings, /ph debug")
  end
end
