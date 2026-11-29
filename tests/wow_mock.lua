-- Simulated WoW: Forever client for DPS Chronicle's offline tests (docs/PROMPT_MAESTRO.md §12).
-- Not an emulator: enough to load every file, fire events, drive C_DamageMeter sessions and observe what the addon
-- draws and stores. SECRET VALUES ARE POISONED: arithmetic, comparison, #, indexing, tostring and the setters the
-- real client rejects all raise "attempt to ... a secret value", like the game (wiki Secret_values + forever docs).
-- Known blind spots (Lua 5.1): `secret == number` and `if secretBoolean` cannot be trapped -> the lint covers them.
SIM = {
  now = 1000, epochTime = 1800000000,
  locale = "esES",
  restricted = false,      -- combat addon restriction (secret C_DamageMeter values)
  hideNames = false,       -- names/GUIDs stay secret even when readable (Details #1153)
  combat = false,
  frames = {}, timers = {}, events = {}, printed = {}, sounds = {}, cvars = { damageMeterEnabled = "0" },
  units = { player = { name = "Ana Paciente", class = "ROGUE", guid = "Player-1-0001", level = 60, role = "DAMAGER",
    hpmax = 4000 } },
  group = {},              -- { "party1", ... }
  instance = { inside = false, kind = "none", id = nil, name = nil, difficulty = nil },
  meter = { available = true, nextID = 1, sessions = {}, order = {}, current = nil, overall = nil },
  casts = {},
  menus = {}, settings = {}, chat = {},
}

local unpack = unpack or table.unpack
local function noop() end

-- Secrets -------------------------------------------------------------------------------------------------------
local SECRET = setmetatable({}, { __mode = "k" }) -- proxy -> real value
local secretMeta = {}
local function poison(what)
  return function() error("attempt to " .. what .. " a secret value", 2) end
end
local function newSecret(v)
  local p = newproxy(true)
  local mt = getmetatable(p)
  for k, f in pairs(secretMeta) do
    mt[k] = f
  end
  SECRET[p] = v
  return p
end
secretMeta.__add = poison("perform arithmetic on")
secretMeta.__sub = poison("perform arithmetic on")
secretMeta.__mul = poison("perform arithmetic on")
secretMeta.__div = poison("perform arithmetic on")
secretMeta.__mod = poison("perform arithmetic on")
secretMeta.__pow = poison("perform arithmetic on")
secretMeta.__unm = poison("perform arithmetic on")
secretMeta.__lt = poison("compare")
secretMeta.__le = poison("compare")
secretMeta.__eq = poison("compare")
secretMeta.__len = poison("get the length of")
secretMeta.__index = poison("index")
secretMeta.__newindex = poison("index")
secretMeta.__call = poison("call")
secretMeta.__tostring = poison("convert")
-- concatenation is allowed for string/number secrets: the result is secret
secretMeta.__concat = function(a, b)
  local ra = SECRET[a] ~= nil and SECRET[a] or a
  local rb = SECRET[b] ~= nil and SECRET[b] or b
  return newSecret(tostring(ra) .. tostring(rb))
end

function SIM.secret(v)
  if v == nil then
    return nil
  end
  return newSecret(v)
end
function SIM.reveal(v)
  if SECRET[v] ~= nil then
    return SECRET[v]
  end
  return v
end
function SIM.isSecret(v)
  return type(v) == "userdata" and SECRET[v] ~= nil
end

function issecretvalue(v)
  return SIM.isSecret(v)
end
function issecrettable(t)
  return false
end
function canaccessvalue(v)
  return not SIM.isSecret(v)
end
function secretwrap(...)
  local out = { ... }
  for i = 1, select("#", ...) do
    out[i] = newSecret(out[i])
  end
  return unpack(out, 1, select("#", ...))
end

-- string.format accepts secrets in the game (result secret); plain Lua would call __tostring and fail
local realFormat = string.format
string.format = function(fmt, ...)
  local n, args, secret = select("#", ...), { ... }, false
  for i = 1, n do
    if SIM.isSecret(args[i]) then
      args[i] = SECRET[args[i]]
      secret = true
    end
  end
  local s = realFormat(fmt, unpack(args, 1, n))
  return secret and newSecret(s) or s
end
format = string.format

local realToString = tostring
tostring = function(v)
  if SIM.isSecret(v) then
    error("attempt to convert a secret value", 2)
  end
  return realToString(v)
end

-- Time -----------------------------------------------------------------------------------------------------------
function GetTime() return SIM.now end
function time() return SIM.epochTime + math.floor(SIM.now) end
function debugprofilestop() return SIM.now * 1000 end
function date(fmt) return "2026-11-27" end
C_Timer = {}
function C_Timer.After(seconds, fn)
  table.insert(SIM.timers, { at = SIM.now + seconds, fn = fn })
end
-- a one-shot timer that can be cancelled (the chronicle's auto-fold): it was missing, so the fold never ran in tests
function C_Timer.NewTimer(seconds, fn)
  local t = { cancelled = false }
  function t:Cancel() self.cancelled = true end
  C_Timer.After(seconds, function() if not t.cancelled then fn() end end)
  return t
end
function C_Timer.NewTicker(seconds, fn)
  local ticker = { cancelled = false }
  function ticker:Cancel() self.cancelled = true end
  local function schedule()
    table.insert(SIM.timers, { at = SIM.now + seconds, fn = function()
      if not ticker.cancelled then
        fn(ticker)
        schedule()
      end
    end })
  end
  schedule()
  return ticker
end
-- run timers due up to now + dt (in order), advancing the clock
function SIM.Advance(dt)
  local target = SIM.now + (dt or 0)
  for _ = 1, 100000 do
    table.sort(SIM.timers, function(a, b) return a.at < b.at end)
    local t = SIM.timers[1]
    if not t or t.at > target then
      break
    end
    table.remove(SIM.timers, 1)
    SIM.now = math.max(SIM.now, t.at)
    t.fn()
  end
  SIM.now = target
end
function SIM.RunTimers() SIM.Advance(0) end

-- Widgets --------------------------------------------------------------------------------------------------------
local Widget = {}
-- Unknown verb-named METHODS are accepted and do nothing; unknown FIELDS are nil, like the real client.
local VERBS = { "Set", "Get", "Is", "Has", "Enable", "Disable", "Register", "Unregister", "Start", "Stop", "Clear",
  "Highlight", "Hook", "Play", "Add", "Create", "Lock", "Unlock", "Raise", "Lower", "Apply", "Insert", "Can", "Adjust",
  "Close", "Open" }
Widget.__index = function(self, key)
  local method = Widget[key]
  if method ~= nil then
    return method
  end
  if type(key) == "string" then
    for _, verb in ipairs(VERBS) do
      if key:sub(1, #verb) == verb and (#key == #verb or key:sub(#verb + 1, #verb + 1):match("%u")) then
        return noop
      end
    end
  end
  return nil
end

local function rejectSecrets(name, ...)
  for i = 1, select("#", ...) do
    if SIM.isSecret((select(i, ...))) then
      error(name .. "() does not accept secret values from addon code", 3)
    end
  end
end

local function newWidget(kind, name, parent)
  local w = setmetatable({ _kind = kind, _name = name, _parent = parent, _shown = true, _scripts = {}, _text = "",
    _points = {}, _alpha = 1, _width = 100, _height = 20, _events = {}, _children = {}, _min = 0, _max = 1, _value = 0,
    _mouse = false }, Widget)
  table.insert(SIM.frames, w)
  if parent and parent._children then
    table.insert(parent._children, w)
  end
  if name then
    _G[name] = w
  end
  return w
end
SIM.newWidget = newWidget

function Widget:GetObjectType() return self._kind end
function Widget:GetName() return self._name end
function Widget:GetParent() return self._parent end
function Widget:SetParent(p) self._parent = p end
function Widget:SetScript(event, fn) self._scripts[event] = fn end
function Widget:GetScript(event) return self._scripts[event] end
function Widget:HookScript(event, fn)
  local old = self._scripts[event]
  self._scripts[event] = function(...)
    if old then old(...) end
    fn(...)
  end
end
function Widget:Fire(event, ...)
  local fn = self._scripts[event]
  if fn then return fn(self, ...) end
end
function Widget:Show() local was = self._shown; self._shown = true; if not was and self._scripts.OnShow then self._scripts.OnShow(self) end end
function Widget:Hide() local was = self._shown; self._shown = false; if was and self._scripts.OnHide then self._scripts.OnHide(self) end end
function Widget:SetShown(v) rejectSecrets("SetShown", v); if v then self:Show() else self:Hide() end end
function Widget:IsShown() return self._shown end
function Widget:IsVisible()
  local w = self
  while w do
    if not w._shown then return false end
    w = w._parent
  end
  return true
end
function Widget:SetWidth(v) rejectSecrets("SetWidth", v); self._width = v end
function Widget:SetHeight(v) rejectSecrets("SetHeight", v); self._height = v end
function Widget:SetSize(w, h) rejectSecrets("SetSize", w, h); self._width, self._height = w, h end
function Widget:GetWidth() return self._width end
function Widget:GetHeight() return self._height end
function Widget:GetSize() return self._width, self._height end
function Widget:SetPoint(...) rejectSecrets("SetPoint", ...); table.insert(self._points, { ... }) end
function Widget:ClearAllPoints() self._points = {} end
function Widget:GetPoint(i) local p = self._points[i or 1]; if p then return unpack(p) end end
function Widget:GetNumPoints() return #self._points end
function Widget:SetAllPoints() self._points = { { "ALL" } } end
function Widget:SetFrameLevel(l) self._level = l end
function Widget:GetFrameLevel() return self._level or 1 end
function Widget:SetAlpha(a) self._alpha = a end
function Widget:GetAlpha() return self._alpha end
function Widget:EnableMouse(v) self._mouse = v and true or false end
function Widget:IsMouseEnabled() return self._mouse end
function Widget:GetEffectiveScale() return 1 end
function Widget:GetLeft() return 100 end
function Widget:GetRight() return 100 + (SIM.isSecret(self._width) and 0 or self._width) end
function Widget:GetTop() return 600 end
function Widget:GetBottom() return 600 - self._height end
function Widget:GetCenter() return 300, 400 end
function Widget:RegisterEvent(e) self._events[e] = true; SIM.events[e] = SIM.events[e] or {}; SIM.events[e][self] = true end
function Widget:UnregisterEvent(e) self._events[e] = nil; if SIM.events[e] then SIM.events[e][self] = nil end end
function Widget:UnregisterAllEvents() for e in pairs(self._events) do self:UnregisterEvent(e) end end
-- text (FontString / Button / EditBox)
function Widget:SetText(t)
  if self._kind == "Button" or self._kind == "CheckButton" then
    rejectSecrets("Button:SetText", t)
  end
  self._text = t
  if SIM.isSecret(t) then self._secretAspect = true end
end
function Widget:SetFormattedText(fmt, ...)
  if self._kind == "Button" then rejectSecrets("Button:SetFormattedText", ...) end
  self:SetText(string.format(fmt, ...))
end
function Widget:GetText()
  if self._secretAspect then return newSecret(SECRET[self._text] or self._text) end
  return self._text
end
function Widget:SetToDefaults() self._secretAspect = nil; self._secretTex = nil; self._text = ""; self._value = 0 end
function Widget:GetStringWidth()
  if self._secretAspect then return newSecret(50) end
  -- like the real client: bounded by the width the string already has (a cut label measures as cut)
  local w = #(realToString(self._text or "")) * 6
  if type(self._width) == "number" and self._width > 0 and w > self._width then return self._width end
  return w
end
-- the real client's unbounded measure (the full text, whatever width the string has)
function Widget:GetUnboundedStringWidth()
  if self._secretAspect then return newSecret(50) end
  return #(realToString(self._text or "")) * 6
end
-- Lines like the real client: word wrap is on by default and MaxLines 0 means "no cap". SetWordWrap(true) does not
-- lift a MaxLines of 1: the text is still cut with "..." (the breakdown's note, seen in the client, 2026-11-28).
local LINE_H = 14
function Widget:SetWordWrap(on) self._wrap = on and true or false end
function Widget:CanWordWrap() return self._wrap ~= false end
function Widget:SetMaxLines(n) self._maxLines = n end
function Widget:GetMaxLines() return self._maxLines or 0 end
local function linesOf(fs)
  local need = 1
  local w = #(realToString(fs._text or "")) * 6
  if fs._wrap ~= false and type(fs._width) == "number" and fs._width > 0 then
    need = math.max(1, math.ceil(w / fs._width))
  end
  local cap = (fs._wrap == false) and 1 or ((fs._maxLines or 0) > 0 and fs._maxLines or math.huge)
  return math.min(need, cap), need > cap or (fs._wrap == false and type(fs._width) == "number" and w > fs._width)
end
function Widget:GetNumLines() return (linesOf(self)) end
function Widget:IsTruncated() local _, cut = linesOf(self); return cut end
function Widget:GetStringHeight() return (linesOf(self)) * LINE_H end
function Widget:SetFontObject(f) self._font = f end
function Widget:GetFontObject() return self._font end
function Widget:SetFont(path, size, flags) self._fontPath, self._fontSize = path, size; return true end
function Widget:GetFont() return self._fontPath or "Fonts\\FRIZQT__.TTF", self._fontSize or 12, "" end
-- status bars
function Widget:SetMinMaxValues(a, b) self._min, self._max = a, b end
function Widget:GetMinMaxValues() return self._min, self._max end
function Widget:SetValue(v) self._value = v end
function Widget:GetValue() return self._value end
function Widget:SetStatusBarTexture(t)
  self._barTexture = type(t) == "table" and t or newWidget("Texture", nil, self)
  if type(t) ~= "table" then self._barTexture._texture = t end
end
function Widget:GetStatusBarTexture()
  if not self._barTexture then self._barTexture = newWidget("Texture", nil, self) end
  return self._barTexture
end
function Widget:SetStatusBarColor(r, g, b, a) self._color = { r, g, b, a } end
-- textures
function Widget:SetTexture(t) self._texture = t; if SIM.isSecret(t) then self._secretTex = true end end
function Widget:GetTexture() return self._texture end
function Widget:SetAtlas(a) self._atlas = a end
function Widget:SetColorTexture(r, g, b, a) self._color = { r, g, b, a } end
function Widget:SetVertexColor(r, g, b, a) self._vertex = { r, g, b, a } end
function Widget:SetVertexColorFromBoolean(b, cTrue, cFalse)
  if type(cTrue) ~= "table" or type(cFalse) ~= "table" then error("SetVertexColorFromBoolean expects ColorMixins", 2) end
  self._vertexFromBool = b
end
function Widget:SetAlphaFromBoolean(b, a1, a2) self._alphaFromBool = b end
-- animation groups
function Widget:CreateAnimationGroup()
  local g = newWidget("AnimationGroup", nil, self)
  function g:CreateAnimation(kind) return newWidget(kind or "Animation", nil, g) end
  function g:Play() g._playing = true; if g._scripts.OnPlay then g._scripts.OnPlay(g) end
    if g._scripts.OnFinished then C_Timer.After(0.01, function() g._playing = false; g._scripts.OnFinished(g) end) end end
  function g:Stop() g._playing = false end
  function g:IsPlaying() return g._playing end
  return g
end
function Widget:CreateFontString(name) return newWidget("FontString", name, self) end
function Widget:CreateTexture(name) return newWidget("Texture", name, self) end
function Widget:CreateLine(name) return newWidget("Line", name, self) end
function Widget:GetChildren() return unpack(self._children) end

function CreateFrame(kind, name, parent, template)
  local w = newWidget(kind or "Frame", name, parent)
  w._template = template
  if kind == "Button" or kind == "CheckButton" then
    w.Text = newWidget("FontString", nil, w)
  end
  return w
end

UIParent = newWidget("Frame", "UIParent")
UIParent._width, UIParent._height = 1920, 1080
WorldFrame = newWidget("Frame", "WorldFrame")
DEFAULT_CHAT_FRAME = newWidget("Frame", "ChatFrame1")
function DEFAULT_CHAT_FRAME:AddMessage(msg) table.insert(SIM.printed, msg) end
GameTooltip = newWidget("GameTooltip", "GameTooltip")
function GameTooltip:SetText(t) rejectSecrets("GameTooltip(test policy: no live data)", t); self._text = t; self._lines = {} end
function GameTooltip:AddLine(t)
  rejectSecrets("GameTooltip(test policy: no live data)", t)
  self._lines = self._lines or {}
  table.insert(self._lines, t)
end
function GameTooltip:AddDoubleLine(a, b)
  rejectSecrets("GameTooltip(test policy: no live data)", a, b)
  self._lines = self._lines or {}
  table.insert(self._lines, tostring(a) .. " | " .. tostring(b))
end
UISpecialFrames = {}
function CreateColor(r, g, b, a) return { r = r, g = g, b = b, a = a or 1, GetRGB = function(c) return c.r, c.g, c.b end,
  GetRGBA = function(c) return c.r, c.g, c.b, c.a end } end
function Mixin(t, ...) for i = 1, select("#", ...) do for k, v in pairs((select(i, ...))) do t[k] = v end end return t end
function CreateFromMixins(...) return Mixin({}, ...) end
function PlaySound(kit) table.insert(SIM.sounds, kit) end
SOUNDKIT = setmetatable({}, { __index = function(_, k) return k end })
GameFontNormal, GameFontHighlight, GameFontHighlightSmall, GameFontNormalLarge, GameFontDisableSmall = {}, {}, {}, {}, {}
STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
function GetLocale() return SIM.locale end
function InCombatLockdown() return SIM.combat end
function GetScreenWidth() return 1920 end
function GetScreenHeight() return 1080 end
function IsShiftKeyDown() return false end
function IsAltKeyDown() return false end
function IsControlKeyDown() return false end

RAID_CLASS_COLORS = {
  WARRIOR = { r = 0.78, g = 0.61, b = 0.43 }, ROGUE = { r = 1, g = 0.96, b = 0.41 }, MAGE = { r = 0.25, g = 0.78, b = 0.92 },
  PRIEST = { r = 1, g = 1, b = 1 }, HUNTER = { r = 0.67, g = 0.83, b = 0.45 }, WARLOCK = { r = 0.53, g = 0.53, b = 0.93 },
  PALADIN = { r = 0.96, g = 0.55, b = 0.73 }, DRUID = { r = 1, g = 0.49, b = 0.04 }, SHAMAN = { r = 0, g = 0.44, b = 0.87 },
}
for _, c in pairs(RAID_CLASS_COLORS) do
  c.GetRGB = function(self) return self.r, self.g, self.b end
end
C_ClassColor = { GetClassColor = function(class) return RAID_CLASS_COLORS[class] end }

-- Enums --------------------------------------------------------------------------------------------------------
Enum = {
  DamageMeterType = { DamageDone = 0, Dps = 1, HealingDone = 2, Hps = 3, Absorbs = 4, Interrupts = 5, Dispels = 6,
    DamageTaken = 7, AvoidableDamageTaken = 8, Deaths = 9, EnemyDamageTaken = 10 },
  DamageMeterSessionType = { Overall = 0, Current = 1, Expired = 2 },
  AddOnRestrictionType = { Combat = 0, Encounter = 1 },
  AddOnRestrictionState = { Inactive = 0, Activating = 1, Active = 2 },
  StatusBarInterpolation = { Immediate = 0, ExponentialEaseOut = 1 },
}

C_RestrictedActions = {
  IsAddOnRestrictionActive = function(kind)
    if SIM.dispatchingRestriction then return false end -- documented quirk
    return SIM.restricted
  end,
}

-- Units -----------------------------------------------------------------------------------------------------------
local function unit(u) return SIM.units[u] end
function UnitGUID(u) local x = unit(u); return x and x.guid end
function UnitName(u) local x = unit(u); if not x then return nil end; return x.name:match("^([^ ]+)"), nil end
function UnitFullName(u) local x = unit(u); if x then return x.name end end
function UnitClass(u) local x = unit(u); if x then return x.class, x.class end end
function UnitLevel(u) local x = unit(u); return x and x.level or 0 end
function UnitHealthMax(u) local x = unit(u); return x and x.hpmax or 0 end
function UnitExists(u) return unit(u) ~= nil end
function UnitClassification(u) local x = unit(u); return x and (x.classification or "normal") end
function UnitIsDeadOrGhost(u) local x = unit(u); return x and x.dead or false end
function UnitAffectingCombat(u) local x = unit(u); return x and x.combat or false end
function UnitGroupRolesAssigned(u) local x = unit(u); return x and x.role or "NONE" end
LE_PARTY_CATEGORY_HOME, LE_PARTY_CATEGORY_INSTANCE = 1, 2
-- the dungeon finder's group is its own category (INSTANCE_CHAT); SIM.instanceGroup = true puts you in one
function IsInGroup(category)
  if category == LE_PARTY_CATEGORY_INSTANCE then return SIM.instanceGroup == true end
  return #SIM.group > 0
end
function IsInRaid(category)
  if category == LE_PARTY_CATEGORY_INSTANCE then return false end
  return SIM.raid == true
end
function IsInGuild() return SIM.guild == true end
-- joined chat channels: id, name, disabled for each (SIM.channels = { { 1, "General" }, ... })
function GetChannelList()
  local out = {}
  for _, c in ipairs(SIM.channels or {}) do
    out[#out + 1] = c[1]; out[#out + 1] = c[2]; out[#out + 1] = c[3] or false
  end
  return unpack(out)
end
LOCALIZED_CLASS_NAMES_MALE = { WARRIOR = "Guerrero", ROGUE = "Picaro", MAGE = "Mago", PRIEST = "Sacerdote",
  HUNTER = "Cazador", WARLOCK = "Brujo", PALADIN = "Paladin", DRUID = "Druida", SHAMAN = "Chaman" }
function GetNumGroupMembers() return #SIM.group > 0 and #SIM.group + 1 or 0 end
function IsInInstance() return SIM.instance.inside, SIM.instance.kind end
function GetInstanceInfo()
  local i = SIM.instance
  return i.name or "Azeroth", i.kind, i.difficulty or 0, "", 5, 0, false, i.id or 0
end
function UnitDetailedThreatSituation(u, mob)
  local x = unit(u)
  if not x or not x.threat then return nil end
  local th = x.threat
  if SIM.bossTarget then
    return newSecret(th.tanking), newSecret(th.status), newSecret(th.pct), newSecret(th.pct), newSecret(th.raw or 0)
  end
  return th.tanking, th.status, th.pct, th.pct, th.raw or 0
end
function UnitThreatSituation(u, mob) local x = unit(u); return x and x.threat and x.threat.status or nil end

C_Spell = {
  GetSpellName = function(id) return SIM.spells and SIM.spells[id] and SIM.spells[id].name or ("Spell " .. realToString(SECRET[id] or id)) end,
  GetSpellTexture = function(id) if SIM.isSecret(id) then return newSecret(136000) end return 136000 + (id % 100) end,
}
C_AddOns = {
  GetAddOnMetadata = function(addon, field) if field == "Version" then return "0.1.0" end end,
  IsAddOnLoaded = function(name) return SIM.loadedAddons and SIM.loadedAddons[name] or false end,
}
C_CVar = { GetCVar = function(k) return SIM.cvars[k] end, SetCVar = function(k, v) SIM.cvars[k] = realToString(v); return true end }
-- like the game: a secret is a Lua error; a line over 255 bytes or with a "|" that is not an escape code is refused
C_ChatInfo = {
  SendChatMessage = function(msg, chatType, _, target)
    rejectSecrets("SendChatMessage", msg)
    if type(msg) ~= "string" or #msg > 255 then error("SendChatMessage: message too long", 2) end
    if msg:find("|", 1, true) then error("SendChatMessage: invalid escape code in chat message", 2) end
    if SIM.chatFails then error("SendChatMessage: blocked", 2) end
    table.insert(SIM.chat, { msg = msg, chatType = chatType, target = target })
  end,
  InChatMessagingLockdown = function() return SIM.chatLockdown == true end,
}
C_VoiceChat = { SpeakText = noop, GetTtsVoices = function() return { { voiceID = 0 } } end }
C_DeathRecap = {
  GetRecapEvents = function(id) return SIM.recaps and SIM.recaps[id] end,
  HasRecapEvents = function(id) return SIM.recaps and SIM.recaps[id] ~= nil end,
  GetRecapMaxHealth = function(id) return SIM.units.player.hpmax end,
}
function OpenDeathRecapUI(id) SIM.openedRecap = id end

-- AbbreviateNumbers: accepts secrets (result secret) and the breakpoint options of the real API -----------------------
local function abbreviate(n, options)
  local data = options and (options.breakpointData or (options.config and options.config.data))
  if data then
    for _, b in ipairs(data) do
      if n >= b.breakpoint then
        local value = math.floor(n / b.significandDivisor) / b.fractionDivisor
        local decimals = b.fractionDivisor >= 100 and 2 or (b.fractionDivisor >= 10 and 1 or 0)
        return realFormat("%." .. decimals .. "f", value) .. b.abbreviation
      end
    end
    return realToString(math.floor(n + 0.5))
  end
  if n >= 1e6 then return realFormat("%.1fM", n / 1e6) end
  if n >= 1e3 then return realFormat("%.1fK", n / 1e3) end
  return realToString(math.floor(n + 0.5))
end
function AbbreviateNumbers(n, options)
  if SIM.isSecret(n) then
    return newSecret(abbreviate(SECRET[n], options))
  end
  if type(n) ~= "number" then error("AbbreviateNumbers: number expected", 2) end
  return abbreviate(n, options)
end
AbbreviateLargeNumbers = AbbreviateNumbers
function CreateAbbreviateConfig(data) return { data = data } end
function BreakUpLargeNumbers(n) if SIM.isSecret(n) then return newSecret(realToString(SECRET[n])) end return realToString(n) end

-- C_DamageMeter ---------------------------------------------------------------------------------------------------------
-- A session: { id, name, start, duration (nil while open), types = { [type] = { sources = { {...} } } } }
-- A source: { name, guid, class, me, recap, deathTime, classification, total, aps, creatureID, spells = { {...} } }
local DMT = Enum.DamageMeterType
local function sc(v) -- value secret while restricted
  if SIM.restricted then return newSecret(v) end
  return v
end
local function scName(v)
  if SIM.restricted or SIM.hideNames then return newSecret(v) end
  return v
end
local function sortedSources(sess, mtype)
  local list = {}
  local data = sess.types[mtype]
  if data then
    for _, s in ipairs(data.sources) do list[#list + 1] = s end
  end
  if mtype ~= DMT.Deaths then
    table.sort(list, function(a, b) return (a.total or 0) > (b.total or 0) end)
  end
  return list
end
local function buildSession(sess, mtype)
  local out = { combatSources = {}, maxAmount = 0, totalAmount = 0, durationSeconds = sess.duration }
  local total, max = 0, 0
  for i, s in ipairs(sortedSources(sess, mtype)) do
    total = total + (s.total or 0)
    max = math.max(max, s.total or 0)
    out.combatSources[i] = {
      sourceGUID = scName(s.guid), sourceCreatureID = sc(s.creatureID), name = scName(s.name),
      classFilename = s.class or "", specIconID = newSecret(0), totalAmount = sc(s.total or 0),
      amountPerSecond = sc(s.aps or 0), isLocalPlayer = s.me and true or false, deathRecapID = s.recap or 0,
      deathTimeSeconds = sc(s.deathTime or 0), classification = s.classification or "normal",
      sourceDisplayType = sc(s.enemy and 2 or 1), factionGroup = sc("Alliance"),
    }
  end
  out.maxAmount = sc(max)
  out.totalAmount = sc(total)
  if SIM.restricted then out.durationSeconds = nil end
  return out
end
local function buildSource(sess, mtype, guid, creatureID)
  local data = sess.types[mtype]
  local out = { combatSpells = {}, maxAmount = sc(0), totalAmount = sc(0) }
  if not data then return out end
  for _, s in ipairs(data.sources) do
    if (guid and s.guid == guid) or (creatureID and s.creatureID == creatureID) then
      local max = 0
      for i, sp in ipairs(s.spells or {}) do
        max = math.max(max, sp.total)
        out.combatSpells[i] = { spellID = sc(sp.id), totalAmount = sc(sp.total), amountPerSecond = sc(sp.aps or 0),
          creatureName = sc(sp.pet or ""), overkillAmount = sc(sp.overkill or 0), isAvoidable = sc(sp.avoidable or false),
          isDeadly = sc(sp.deadly or false), combatSpellDetails = { unitName = sc(sp.other or ""),
            unitClassFilename = sp.otherClass or "", classification = "normal", isPet = sc(false), isMob = sc(true),
            amount = sc(sp.total), specIconID = newSecret(0) } }
      end
      out.maxAmount = sc(max)
      out.totalAmount = sc(s.total or 0)
    end
  end
  return out
end
local function checkArgs(...)
  for i = 1, select("#", ...) do
    if SIM.isSecret((select(i, ...))) then
      error("C_DamageMeter: secret arguments are not allowed from addon code", 3)
    end
  end
end
SIM.apiCalls = 0
C_DamageMeter = {
  IsDamageMeterAvailable = function() return SIM.meter.available, SIM.meter.available and "" or "level" end,
  GetAvailableCombatSessions = function()
    local out = {}
    for _, id in ipairs(SIM.meter.order) do
      local s = SIM.meter.sessions[id]
      out[#out + 1] = { sessionID = id, name = s.name, durationSeconds = s.duration }
    end
    return out
  end,
  GetCombatSessionFromID = function(id, mtype)
    checkArgs(id, mtype); SIM.apiCalls = SIM.apiCalls + 1
    local s = SIM.meter.sessions[id]
    if not s then return { combatSources = {}, maxAmount = 0, totalAmount = 0 } end
    return buildSession(s, mtype)
  end,
  GetCombatSessionFromType = function(stype, mtype)
    checkArgs(stype, mtype); SIM.apiCalls = SIM.apiCalls + 1
    local s = stype == Enum.DamageMeterSessionType.Overall and SIM.meter.overall or SIM.meter.sessions[SIM.meter.current or -1]
    if not s then return { combatSources = {}, maxAmount = sc(0), totalAmount = sc(0) } end
    return buildSession(s, mtype)
  end,
  GetCombatSessionSourceFromID = function(id, mtype, guid, creatureID)
    checkArgs(id, mtype, guid, creatureID); SIM.apiCalls = SIM.apiCalls + 1
    local s = SIM.meter.sessions[id]
    if not s then return { combatSpells = {}, maxAmount = 0, totalAmount = 0 } end
    return buildSource(s, mtype, guid, creatureID)
  end,
  GetCombatSessionSourceFromType = function(stype, mtype, guid, creatureID)
    checkArgs(stype, mtype, guid, creatureID); SIM.apiCalls = SIM.apiCalls + 1
    local s = stype == Enum.DamageMeterSessionType.Overall and SIM.meter.overall or SIM.meter.sessions[SIM.meter.current or -1]
    if not s then return { combatSpells = {}, maxAmount = sc(0), totalAmount = sc(0) } end
    return buildSource(s, mtype, guid, creatureID)
  end,
  GetSessionDurationSeconds = function(stype)
    local s = SIM.meter.sessions[SIM.meter.current or -1]
    if not s then return nil end
    return (s.duration or (SIM.now - s.start))
  end,
  ResetAllCombatSessions = function()
    SIM.meter.sessions, SIM.meter.order, SIM.meter.current = {}, {}, nil
    SIM.Fire("DAMAGE_METER_RESET")
  end,
}

-- Scenario helpers --------------------------------------------------------------------------------------------------
-- Opens a new Current session (id grows unless `id` is given) and returns it.
function SIM.NewSession(name, id)
  local m = SIM.meter
  id = id or m.nextID
  m.nextID = math.max(m.nextID, id) + 1
  local s = { id = id, name = name or "Combat", start = SIM.now, duration = nil, types = {} }
  m.sessions[id] = s
  table.insert(m.order, id)
  m.current = id
  m.overall = m.overall or { id = 0, name = "Overall", start = SIM.now, types = {} }
  return s
end
-- Adds/updates a source of a session for one meter type: SIM.SetSource(s, "DamageDone", { name=..., total=... })
function SIM.SetSource(sess, typeKey, src)
  local mtype = DMT[typeKey]
  sess.types[mtype] = sess.types[mtype] or { sources = {} }
  local list = sess.types[mtype].sources
  for i, s in ipairs(list) do
    if (src.guid and s.guid == src.guid) or (src.creatureID and s.creatureID == src.creatureID and not src.guid) then
      list[i] = src
      return src
    end
  end
  table.insert(list, src)
  return src
end
function SIM.CloseSession(sess)
  sess.duration = SIM.now - sess.start
end
function SIM.Update(sess, typeKey)
  SIM.Fire("DAMAGE_METER_COMBAT_SESSION_UPDATED", DMT[typeKey or "DamageDone"], sess and sess.id or 0)
end
function SIM.EnterCombat()
  SIM.dispatchingRestriction = true
  SIM.Fire("ADDON_RESTRICTION_STATE_CHANGED", Enum.AddOnRestrictionType.Combat, Enum.AddOnRestrictionState.Activating)
  SIM.dispatchingRestriction = false
  SIM.restricted = true
  SIM.combat = true
  SIM.units.player.combat = true
  SIM.Fire("PLAYER_REGEN_DISABLED")
  -- Like the real client (traces of 2026-11-28): NO "Active" event follows "Activating". Until then this mock sent
  -- Active, which hid that the addon believed the data readable all combat long.
end
function SIM.LeaveCombat()
  SIM.combat = false
  SIM.units.player.combat = false
  SIM.Fire("PLAYER_REGEN_ENABLED")
  SIM.restricted = false
  SIM.dispatchingRestriction = true
  SIM.Fire("ADDON_RESTRICTION_STATE_CHANGED", Enum.AddOnRestrictionType.Combat, Enum.AddOnRestrictionState.Inactive)
  SIM.dispatchingRestriction = false
end

-- Events ------------------------------------------------------------------------------------------------------------
function SIM.Fire(event, ...)
  local list = SIM.events[event]
  if not list then return end
  local frames = {}
  for f in pairs(list) do frames[#frames + 1] = f end
  for _, f in ipairs(frames) do
    if f._scripts.OnEvent then f._scripts.OnEvent(f, event, ...) end
  end
end

-- Native UI services ---------------------------------------------------------------------------------------------------
Settings = {
  RegisterVerticalLayoutCategory = function(name) local c = { name = name, ID = name }; function c:GetID() return self.ID end; return c, {} end,
  RegisterAddOnCategory = function(c) SIM.settings.category = c end,
  RegisterAddOnSetting = function(category, variable, key, tbl, kind, name, default)
    local s = { variable = variable, key = key, tbl = tbl, default = default }
    function s:GetValue() return tbl[key] end
    function s:SetValue(v) tbl[key] = v; if s.cb then s.cb(s, v) end end
    function s:SetValueChangedCallback(cb) s.cb = cb end
    SIM.settings[variable] = s
    return s
  end,
  CreateCheckbox = noop, CreateSlider = noop, CreateDropdown = noop, CreateControlTextContainer = function()
    local c = { items = {} }; function c:Add(v, l) table.insert(self.items, { v, l }) end; function c:GetData() return self.items end; return c end,
  CreateSliderOptions = function() local o = {}; function o:SetLabelFormatter() end; return o end,
  OpenToCategory = function(id) SIM.settings.opened = id end,
  VarType = { Boolean = "boolean", Number = "number", String = "string" },
}
MinimalSliderWithSteppersMixin = { Label = { Right = 1 } }
MenuUtil = { CreateContextMenu = function(owner, gen) local root = { items = {} }
  function root:CreateTitle(t) table.insert(self.items, { title = t }) end
  local function element(c) function c:SetEnabled(v) self.disabled = not v end; return c end
  function root:CreateButton(t, fn) local b = element({ text = t, fn = fn, items = {} }); table.insert(self.items, b)
    function b:CreateButton(t2, fn2) local c = element({ text = t2, fn = fn2 }); table.insert(self.items, c); return c end
    function b:CreateRadio(t2, isSel, setSel, v) local c = { text = t2, fn = function() setSel(v) end }; table.insert(self.items, c); return c end
    function b:CreateTitle(t2) table.insert(self.items, { title = t2 }) end
    function b:CreateDivider() table.insert(self.items, { divider = true }) end
    return b end
  function root:CreateRadio(t, isSel, setSel, v) local c = { text = t, fn = function() setSel(v) end }; table.insert(self.items, c); return c end
  function root:CreateCheckbox(t, isSel, setSel, v) local c = { text = t, fn = function() setSel(v) end }; table.insert(self.items, c); return c end
  function root:CreateDivider() table.insert(self.items, { divider = true }) end
  gen(owner, root); SIM.lastMenu = root; return root end }
SlashCmdList = {}
hooksecurefunc = function(a, b, c)
  if type(a) == "table" then local old = a[b]; a[b] = function(...) local r = { old(...) }; c(...); return unpack(r) end
  else local old = _G[a]; _G[a] = function(...) local r = { old(...) }; b(...); return unpack(r) end end
end
function SIM.Fired(event) return SIM.events[event] ~= nil end
