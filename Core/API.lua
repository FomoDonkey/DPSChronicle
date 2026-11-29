-- The ONLY layer that talks to the game (docs/PROMPT_MAESTRO.md §0.3). Every function checks that the API exists,
-- never errors (pcall) and returns nil when something is missing. It never compares or computes with values that can
-- be secret: callers decide what to do with them (SecretSink for live drawing, Secret.read for everything else).
local _, WS = ...
local API = {}
WS.API = API

-- Every value the game returns: it used to keep only the first five, and GetInstanceInfo's instance ID (the eighth)
-- was always nil, so no fight knew its dungeon and "Bosses only" never started again in another one (0.3.0).
local function pass(ok, ...)
  if ok then
    return ...
  end
  return nil
end

local function call(fn, ...)
  if type(fn) ~= "function" then
    return nil
  end
  return pass(pcall(fn, ...))
end
API.Call = call

local DM = C_DamageMeter

-- Meter types and session types (Enum.DamageMeterType / Enum.DamageMeterSessionType) -------------------------------
API.Type = {}
API.SessionType = {}
local TYPE_KEYS = { "DamageDone", "Dps", "HealingDone", "Hps", "Absorbs", "Interrupts", "Dispels", "DamageTaken",
  "AvoidableDamageTaken", "Deaths", "EnemyDamageTaken" }
local function loadEnums()
  local E = Enum and Enum.DamageMeterType
  for _, key in ipairs(TYPE_KEYS) do
    API.Type[key] = E and E[key]
  end
  local S = Enum and Enum.DamageMeterSessionType
  API.SessionType.Overall = S and S.Overall
  API.SessionType.Current = S and S.Current
  API.SessionType.Expired = S and S.Expired
end
loadEnums()
API.TYPE_KEYS = TYPE_KEYS

function API.HasMeter()
  return DM ~= nil and DM.GetCombatSessionFromType ~= nil and API.Type.DamageDone ~= nil
end

function API.MeterAvailable()
  if not (DM and DM.IsDamageMeterAvailable) then
    return false, "no C_DamageMeter"
  end
  local ok, available, reason = pcall(DM.IsDamageMeterAvailable)
  if not ok then
    return false, "error"
  end
  return available and true or false, reason
end

-- Session reads. The tables returned may contain secrets: never compare their numbers outside SecretSink.
function API.SessionByType(sessionType, meterType)
  if not DM or sessionType == nil or meterType == nil then
    return nil
  end
  return call(DM.GetCombatSessionFromType, sessionType, meterType)
end

function API.SessionByID(sessionID, meterType)
  if not DM or type(sessionID) ~= "number" or meterType == nil then
    return nil
  end
  return call(DM.GetCombatSessionFromID, sessionID, meterType)
end

-- A secret GUID as an argument is a Lua error ("AllowedWhenUntainted"): refuse it here (§4.4.5).
local function safeGUID(guid)
  if guid == nil then
    return nil, true
  end
  if WS.Secret.is(guid) then
    return nil, false
  end
  return guid, true
end

function API.SourceByType(sessionType, meterType, guid, creatureID)
  local g, ok = safeGUID(guid)
  if not ok or not DM or WS.Secret.is(creatureID) then
    return nil
  end
  return call(DM.GetCombatSessionSourceFromType, sessionType, meterType, g, creatureID)
end

function API.SourceByID(sessionID, meterType, guid, creatureID)
  local g, ok = safeGUID(guid)
  if not ok or not DM or type(sessionID) ~= "number" or WS.Secret.is(creatureID) then
    return nil
  end
  return call(DM.GetCombatSessionSourceFromID, sessionID, meterType, g, creatureID)
end

-- { {sessionID, name, durationSeconds}, ... } (not secret per the docs; still read defensively by callers)
function API.AvailableSessions()
  if not DM then
    return {}
  end
  local list = call(DM.GetAvailableCombatSessions)
  return type(list) == "table" and list or {}
end

function API.Duration(sessionType)
  if not DM or sessionType == nil then
    return nil
  end
  return WS.Secret.num(call(DM.GetSessionDurationSeconds, sessionType), nil)
end

-- Only when the player asks for it (button with confirmation). Never as a reaction to anything (§4.4.9).
function API.ResetGameMeter()
  if DM and DM.ResetAllCombatSessions then
    return call(DM.ResetAllCombatSessions) ~= false
  end
end

-- Units ------------------------------------------------------------------------------------------------------------
function API.PlayerGUID()
  return WS.Secret.read(call(UnitGUID, "player"))
end

function API.PlayerClass()
  local _, class = call(UnitClass, "player")
  return WS.Secret.read(class)
end

function API.PlayerLevel()
  return WS.Secret.num(call(UnitLevel, "player"), 0)
end

function API.MaxHealth()
  return WS.Secret.num(call(UnitHealthMax, "player"), nil)
end

function API.Role(unit)
  local role = WS.Secret.read(call(UnitGroupRolesAssigned, unit or "player"))
  if role == "TANK" or role == "HEALER" or role == "DAMAGER" then
    return role
  end
  return nil
end

function API.IsDeadOrGhost()
  return WS.Secret.read(call(UnitIsDeadOrGhost, "player")) == true
end

function API.InGroup()
  return WS.Secret.read(call(IsInGroup)) == true
end

function API.InRaid()
  return WS.Secret.read(call(IsInRaid)) == true
end

function API.GroupSize()
  return WS.Secret.num(call(GetNumGroupMembers), 0)
end

function API.UnitExists(unit)
  return WS.Secret.read(call(UnitExists, unit)) == true
end

function API.UnitName(unit)
  local name, realm = call(UnitName, unit)
  name = WS.Secret.read(name)
  return name, WS.Secret.read(realm)
end

function API.UnitClass(unit)
  local _, class = call(UnitClass, unit)
  return WS.Secret.read(class)
end

-- "PRIEST" -> "Sacerdote" (the client's language), or nil.
function API.ClassName(classFilename)
  classFilename = WS.Secret.read(classFilename)
  local names = LOCALIZED_CLASS_NAMES_MALE
  if type(classFilename) ~= "string" or type(names) ~= "table" then
    return nil
  end
  local name = WS.Secret.read(names[classFilename])
  return type(name) == "string" and name or nil
end

-- inInstance, instanceType ("none", "party", "raid", "pvp", "arena"), mapID (instanceID), name, difficultyID
function API.Instance()
  local name, kind, difficultyID, _, _, _, _, instanceID = call(GetInstanceInfo)
  local inside = WS.Secret.read(call(IsInInstance)) == true
  return inside, WS.Secret.read(kind) or "none", WS.Secret.num(instanceID, nil), WS.Secret.read(name),
    WS.Secret.num(difficultyID, nil)
end

function API.ClassColor(classFilename)
  classFilename = WS.Secret.read(classFilename) -- never index a table with a possibly-secret value
  if type(classFilename) ~= "string" then
    return nil
  end
  if C_ClassColor and C_ClassColor.GetClassColor then
    local c = call(C_ClassColor.GetClassColor, classFilename)
    if c then
      return c
    end
  end
  local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFilename]
  return c
end

function API.SpellName(spellID)
  if C_Spell and C_Spell.GetSpellName then
    return call(C_Spell.GetSpellName, spellID)
  end
  local name = GetSpellInfo and call(GetSpellInfo, spellID)
  return name
end

function API.SpellTexture(spellID)
  if C_Spell and C_Spell.GetSpellTexture then
    return call(C_Spell.GetSpellTexture, spellID)
  end
end

-- Threat (§5.5). Values can be secret against bosses and can be nothing at all: callers use the nil-safe pattern.
function API.ThreatDetailed(unit, mob)
  return call(UnitDetailedThreatSituation, unit, mob)
end

function API.ThreatStatus(unit, mob)
  return call(UnitThreatSituation, unit, mob)
end

-- Death recap (§5.8)
function API.RecapEvents(recapID)
  if C_DeathRecap and C_DeathRecap.GetRecapEvents and type(recapID) == "number" then
    local events = call(C_DeathRecap.GetRecapEvents, recapID)
    if type(events) == "table" and not WS.Secret.hasSecrets(events, 3) then
      return events
    end
  end
end

function API.OpenDeathRecap(recapID)
  if type(recapID) ~= "number" or recapID <= 0 then
    return false
  end
  if OpenDeathRecapUI then
    return call(OpenDeathRecapUI, recapID) ~= false
  end
  return false
end

-- Chat (§10.4, §5.11) --------------------------------------------------------------------------------------------------
-- Only after a click on "Share in chat" (UI/Share.lua). A secret never reaches the game's chat: refused here as well.
-- SAY and CHANNEL need a hardware event in the open world, so every line is sent in the click itself (no timers).
function API.SendChat(message, chatType, target)
  if type(message) ~= "string" or WS.Secret.is(message) or message == "" then
    return false
  end
  local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  if type(send) ~= "function" then
    return false
  end
  local ok = pcall(send, message, chatType, nil, target)
  return ok
end

-- "API security restrictions regarding chat messaging are in effect" (ChatInfo docs, forever branch). Noted with each
-- report for P12; it does not block sending (SendChatMessage is restricted for macros, not for addons).
function API.ChatLockdown()
  if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
    return WS.Secret.read(call(C_ChatInfo.InChatMessagingLockdown)) == true
  end
  return false
end

-- Your groups: the home party, its raid and the dungeon finder's instance group (each has its own chat).
function API.GroupKinds()
  local home, inst = LE_PARTY_CATEGORY_HOME or 1, LE_PARTY_CATEGORY_INSTANCE or 2
  return {
    home = WS.Secret.read(call(IsInGroup, home)) == true,
    raid = WS.Secret.read(call(IsInRaid, home)) == true,
    instance = WS.Secret.read(call(IsInGroup, inst)) == true,
  }
end

function API.InGuild()
  return WS.Secret.read(call(IsInGuild)) == true
end

-- The chat channels you joined ("1. General"): GetChannelList gives id, name, disabled for each one.
local function packAll(...)
  return { n = select("#", ...), ... }
end
function API.ChatChannels()
  local out = {}
  if type(GetChannelList) ~= "function" then
    return out
  end
  local list = packAll(pcall(GetChannelList))
  if not list[1] then
    return out
  end
  for i = 2, list.n, 3 do
    local id, name, disabled = WS.Secret.num(list[i], nil), WS.Secret.read(list[i + 1]), WS.Secret.read(list[i + 2])
    if id and type(name) == "string" and name ~= "" and disabled ~= true then
      out[#out + 1] = { id = id, name = name }
    end
  end
  return out
end

-- CVars ------------------------------------------------------------------------------------------------------------
function API.GetCVar(name)
  if C_CVar and C_CVar.GetCVar then
    return call(C_CVar.GetCVar, name)
  end
  return GetCVar and call(GetCVar, name)
end

function API.SetCVar(name, value)
  if C_CVar and C_CVar.SetCVar then
    return call(C_CVar.SetCVar, name, value)
  end
  return SetCVar and call(SetCVar, name, value)
end

-- Other addons --------------------------------------------------------------------------------------------------------
function API.IsAddOnLoaded(name)
  if C_AddOns and C_AddOns.IsAddOnLoaded then
    return call(C_AddOns.IsAddOnLoaded, name) and true or false
  end
  return IsAddOnLoaded and call(IsAddOnLoaded, name) and true or false
end

function API.UIScale()
  local s = UIParent and UIParent.GetEffectiveScale and call(UIParent.GetEffectiveScale, UIParent)
  return WS.Secret.num(s, 1)
end
