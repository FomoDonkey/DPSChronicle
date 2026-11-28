-- DPS Chronicle: namespace, event bus, internal messages, modules, combat queue, errors, slash command.
-- Rules: docs/PROMPT_MAESTRO.md. Every handler runs inside xpcall so a bug in one module never breaks another and
-- never shows a Lua error to the player (promise n.1). Pattern proven in the real client by SafeLoot.
local ADDON, WS = ...
WS.name = ADDON
WS.L = {}        -- active strings (English base, overridden by the chosen language)
WS.Locales = {}  -- other languages: WS.Locales.esES = { KEY = "..." }
WS.modules = {}

local moduleOrder = {}
local handlers = {}   -- event -> { {owner, fn}, ... }
local listeners = {}  -- internal message -> { {owner, fn}, ... }
local afterCombat = {}

local frame = CreateFrame("Frame")
WS.eventFrame = frame

local function metadata(field)
  if C_AddOns and C_AddOns.GetAddOnMetadata then
    return C_AddOns.GetAddOnMetadata(ADDON, field)
  elseif GetAddOnMetadata then
    return GetAddOnMetadata(ADDON, field)
  end
end
WS.version = metadata("Version") or "dev"

-- Errors -------------------------------------------------------------------------------------------------------
local function errorHandler(err)
  local trace = debugstack and debugstack(2, 6, 0) or ""
  return tostring(err) .. "\n" .. trace
end

WS.errorCount = 0
function WS:ReportError(where, err)
  local db = DPSChronicleDB
  local text = tostring(where) .. ": " .. tostring(err)
  WS.errorCount = WS.errorCount + 1
  if type(db) == "table" then
    if type(db.errors) ~= "table" then
      db.errors = {}
    end
    local found
    for i = 1, #db.errors do
      local e = db.errors[i]
      if type(e) == "table" and e.text == text then
        found = e
        break
      end
    end
    if found then
      found.count = (found.count or 1) + 1
      found.t = time and time() or 0
    else
      table.insert(db.errors, { text = text, t = time and time() or 0, count = 1, v = WS.version })
      while #db.errors > 50 do
        table.remove(db.errors, 1)
      end
    end
  end
  if WS.debug then
    WS:Print("|cffff5555error|r " .. text)
  end
  WS:Fire("ERROR_REPORTED")
end

-- Trace: a ring buffer of what the addon decided (sessions, captures, fights, breakdowns), saved in
-- DPSChronicleDB.trace so a problem seen in the game can be read from disk after /reload (format: "t=<GetTime> text").
local TRACE_MAX = 400
function WS:Trace(fmt, ...)
  local db = DPSChronicleDB
  if type(db) ~= "table" then
    return
  end
  if type(db.trace) ~= "table" then
    db.trace = {}
  end
  local ok, text = pcall(string.format, fmt, ...)
  if not ok or (issecretvalue and issecretvalue(text)) or type(text) ~= "string" then
    return -- never a secret, never an error from tracing
  end
  local t = GetTime and GetTime() or 0
  db.trace[#db.trace + 1] = string.format("%.1f %s", t, text)
  if #db.trace > TRACE_MAX then
    table.remove(db.trace, 1)
  end
end

-- The game's xpcall passes extra arguments on; plain Lua 5.1 (the tests) drops them: there they travel in a closure.
local unpackArgs = unpack or table.unpack
local passesArguments = select(2, xpcall(function(value) return value end, function(err) return err end, 1)) == 1

local function safeCall(where, fn, ...)
  local ok, err
  if passesArguments then
    ok, err = xpcall(fn, errorHandler, ...)
  else
    local n, args = select("#", ...), { ... }
    ok, err = xpcall(function() return fn(unpackArgs(args, 1, n)) end, errorHandler)
  end
  if not ok then
    WS:ReportError(where, err)
  end
  return ok, err
end
WS.SafeCall = safeCall

-- Game events ---------------------------------------------------------------------------------------------------
function WS:RegisterEvent(event, owner, fn)
  local list = handlers[event]
  if not list then
    list = {}
    handlers[event] = list
    local ok = pcall(frame.RegisterEvent, frame, event)
    if not ok then
      handlers[event] = nil
      WS.missingEvents = WS.missingEvents or {}
      WS.missingEvents[event] = true -- reported by /dps test, not an error: some events may not exist in Forever
      return false
    end
  end
  table.insert(list, { owner = owner, fn = fn })
  return true
end

function WS:UnregisterEvent(event, owner)
  local list = handlers[event]
  if not list then
    return
  end
  local kept = {} -- a new list: a handler may unregister itself while its event is being delivered
  for _, h in ipairs(list) do
    if h.owner ~= owner then
      kept[#kept + 1] = h
    end
  end
  if #kept == 0 then
    handlers[event] = nil
    frame:UnregisterEvent(event)
  else
    handlers[event] = kept
  end
end

frame:SetScript("OnEvent", function(_, event, ...)
  local list = handlers[event]
  if not list then
    return
  end
  for i = 1, #list do
    local h = list[i]
    if h then
      safeCall(event, h.fn, h.owner, event, ...)
    end
  end
end)

-- Actions blocked by the game because of this addon (pcall cannot catch them): count them as errors.
local blocked = {}
function blocked:OnBlocked(event, addon, fn)
  if addon == ADDON then
    WS:ReportError(event, tostring(fn))
  end
end
WS:RegisterEvent("ADDON_ACTION_BLOCKED", blocked, blocked.OnBlocked)
WS:RegisterEvent("ADDON_ACTION_FORBIDDEN", blocked, blocked.OnBlocked)

-- Internal messages -----------------------------------------------------------------------------------------------
function WS:On(message, owner, fn)
  listeners[message] = listeners[message] or {}
  table.insert(listeners[message], { owner = owner, fn = fn })
end

function WS:Fire(message, ...)
  local list = listeners[message]
  if not list then
    return
  end
  for i = 1, #list do
    local h = list[i]
    safeCall(message, h.fn, h.owner, ...)
  end
end

-- Modules -----------------------------------------------------------------------------------------------------------
function WS:NewModule(name)
  local module = { name = name }
  WS.modules[name] = module
  table.insert(moduleOrder, module)
  return module
end

-- Time and timers -----------------------------------------------------------------------------------------------------
function WS.Now()
  return GetTime and GetTime() or 0
end

function WS.After(seconds, fn, where)
  if C_Timer and C_Timer.After then
    C_Timer.After(seconds, function() safeCall(where or "timer", fn) end)
  else
    safeCall(where or "timer", fn)
  end
end

-- A repeating timer that can be cancelled. Never a permanent OnUpdate (§7.9).
function WS.Ticker(seconds, fn, where)
  if C_Timer and C_Timer.NewTicker then
    return C_Timer.NewTicker(seconds, function() safeCall(where or "ticker", fn) end)
  end
  return { Cancel = function() end }
end

-- Combat ------------------------------------------------------------------------------------------------------------------
function WS:InCombat()
  return (InCombatLockdown and InCombatLockdown()) and true or false
end

-- Runs fn now, or as soon as combat ends (settings, frames that touch protected UI...).
function WS:AfterCombat(key, fn)
  if not WS:InCombat() then
    safeCall(key, fn)
    return
  end
  afterCombat[key] = fn
end

-- Many calls in a short burst run fn once, `delay` seconds after the first one.
local pending = {}
function WS:Debounce(key, delay, fn)
  if pending[key] then
    pending[key] = fn
    return
  end
  pending[key] = fn
  WS.After(delay, function()
    local latest = pending[key]
    pending[key] = nil
    if latest then
      latest()
    end
  end, key)
end

-- Languages ------------------------------------------------------------------------------------------------------------------
WS.LANGUAGES = { "enUS", "esES" }
local CLIENT_TO_LANGUAGE = { esES = "esES", esMX = "esES" }

function WS:ResolveLanguage(choice)
  if choice and choice ~= "auto" then
    return choice
  end
  local client = GetLocale and GetLocale() or "enUS"
  return CLIENT_TO_LANGUAGE[client] or "enUS"
end

function WS:ApplyLocale()
  local choice = WS.settings and WS.settings.language or "auto"
  local code = WS:ResolveLanguage(choice)
  local strings = WS.Locales[code]
  if code ~= "enUS" and strings then
    for key, value in pairs(strings) do
      WS.L[key] = value
    end
  end
  WS.language = strings and code or "enUS"
  BINDING_HEADER_DPSCHRONICLE = WS.L.ADDON_NAME
  BINDING_NAME_DPSCHRONICLE_TOGGLE = WS.L.BINDING_TOGGLE
  BINDING_NAME_DPSCHRONICLE_NEXT_METRIC = WS.L.BINDING_NEXT_METRIC
  BINDING_NAME_DPSCHRONICLE_LAST_CHRONICLE = WS.L.BINDING_LAST_CHRONICLE
  BINDING_NAME_DPSCHRONICLE_UNLOCK = WS.L.BINDING_UNLOCK
end

-- Output ------------------------------------------------------------------------------------------------------------------------
function WS:Print(message)
  local chat = DEFAULT_CHAT_FRAME
  if chat and chat.AddMessage then
    chat:AddMessage("|cffe0b65aDPS Chronicle|r: " .. tostring(message))
  end
end

-- Lifecycle -------------------------------------------------------------------------------------------------------------------------
local lifecycle = {}

function lifecycle:ADDON_LOADED(_, name)
  if name ~= ADDON then
    return
  end
  WS:UnregisterEvent("ADDON_LOADED", lifecycle)
  if not safeCall("Store.Init", WS.Store.Init, WS.Store) then
    WS.Store:Fallback()
  end
  safeCall("ApplyLocale", WS.ApplyLocale, WS)
  for _, module in ipairs(moduleOrder) do
    if module.OnInitialize then
      safeCall(module.name .. ".OnInitialize", module.OnInitialize, module)
    end
  end
end

function lifecycle:PLAYER_LOGIN()
  for _, module in ipairs(moduleOrder) do
    if module.OnEnable then
      safeCall(module.name .. ".OnEnable", module.OnEnable, module)
    end
  end
  WS.enabled = true
  if WS.Store.failed then
    WS:Print(WS.L.STORE_FALLBACK)
  end
  WS:Fire("ENABLED")
end

function lifecycle:PLAYER_REGEN_ENABLED()
  local queued = afterCombat
  afterCombat = {}
  for key, fn in pairs(queued) do
    safeCall(key, fn)
  end
  WS:Fire("COMBAT_ENDED")
end

function lifecycle:PLAYER_REGEN_DISABLED()
  WS:Fire("COMBAT_STARTED")
end

WS:RegisterEvent("ADDON_LOADED", lifecycle, lifecycle.ADDON_LOADED)
WS:RegisterEvent("PLAYER_LOGIN", lifecycle, lifecycle.PLAYER_LOGIN)
WS:RegisterEvent("PLAYER_REGEN_ENABLED", lifecycle, lifecycle.PLAYER_REGEN_ENABLED)
WS:RegisterEvent("PLAYER_REGEN_DISABLED", lifecycle, lifecycle.PLAYER_REGEN_DISABLED)

-- Slash command -------------------------------------------------------------------------------------------------------------------------
local commands = {}

function WS:RegisterCommand(word, fn, help, aliases)
  commands[word] = { fn = fn, help = help }
  for _, alias in ipairs(aliases or {}) do
    commands[alias] = { fn = fn, help = help, alias = true }
  end
end

function WS:HandleSlash(input)
  input = (input or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local word, rest = input:match("^(%S+)%s*(.-)$")
  word = word and word:gsub("[A-Z]", string.lower) or ""
  local command = commands[word] -- "help", "ayuda" or any unknown word: the list below
  if command then
    safeCall("/dps " .. word, command.fn, rest)
  elseif word == "" then
    DPSChronicle_Toggle()
  else
    WS:Print(WS.L.HELP_HEADER)
    local names = {}
    for name, info in pairs(commands) do
      if not info.alias and info.help then
        names[#names + 1] = name
      end
    end
    table.sort(names)
    for _, name in ipairs(names) do
      WS:Print("/dps " .. name .. " - " .. (commands[name].help or ""))
    end
  end
end

SLASH_DPSCHRONICLE1 = "/dpschronicle"
SLASH_DPSCHRONICLE2 = "/dps"
SLASH_DPSCHRONICLE3 = "/dpsc" -- in case another addon also claims /dps
SlashCmdList.DPSCHRONICLE = function(input)
  WS:HandleSlash(input)
end

WS:RegisterCommand("debug", function()
  WS.debug = not WS.debug
  WS:Print("debug " .. (WS.debug and "ON" or "OFF"))
end)

-- Globals required by the TOC (addon compartment) and Bindings.xml -----------------------------------------------------------------------
function DPSChronicle_Toggle()
  if WS.Meter then
    safeCall("toggle", WS.Meter.ToggleAll, WS.Meter)
  end
end

function DPSChronicle_NextMetric()
  if WS.Meter then
    safeCall("nextMetric", WS.Meter.CycleMetric, WS.Meter, 1)
  end
end

function DPSChronicle_LastChronicle()
  if WS.FightCard then
    safeCall("lastChronicle", WS.FightCard.ShowLast, WS.FightCard)
  end
end

function DPSChronicle_Unlock()
  if WS.Meter then
    safeCall("unlock", WS.Meter.ToggleLock, WS.Meter)
  end
end

function DPSChronicle_OnAddonCompartmentClick(_, button)
  if button == "RightButton" and WS.SettingsPanel then
    safeCall("settings", WS.SettingsPanel.Open, WS.SettingsPanel)
  else
    DPSChronicle_Toggle()
  end
end

function DPSChronicle_OnAddonCompartmentEnter(_, menuButton)
  if not GameTooltip then
    return
  end
  GameTooltip:SetOwner(menuButton or UIParent, "ANCHOR_LEFT")
  GameTooltip:SetText(WS.L.ADDON_NAME or "DPS Chronicle", 0.88, 0.71, 0.35)
  GameTooltip:AddLine(WS.L.COMPARTMENT_LEFT, 1, 1, 1)
  GameTooltip:AddLine(WS.L.COMPARTMENT_RIGHT, 1, 1, 1)
  GameTooltip:Show()
end

function DPSChronicle_OnAddonCompartmentLeave()
  if GameTooltip then
    GameTooltip:Hide()
  end
end
