-- Secret values (docs/PROMPT_MAESTRO.md §10). Outside UI/SecretSink.lua, every value that comes from the game goes
-- through Secret.read before it is compared, used in arithmetic or tested with `if`.
local _, WS = ...
local Secret = {}
WS.Secret = Secret

local issecret = issecretvalue

-- True when the game marks v as secret. Without the API (old clients, tests without secrets) nothing is secret.
function Secret.is(v)
  if issecret then
    return issecret(v) and true or false
  end
  return false
end

-- v when it can be read, nil when it is secret.
function Secret.read(v)
  if issecret and issecret(v) then
    return nil
  end
  return v
end

-- Number or fallback: never nil, never secret, never NaN.
function Secret.num(v, fallback)
  if issecret and issecret(v) then
    return fallback
  end
  if type(v) ~= "number" or v ~= v then
    return fallback
  end
  return v
end

-- True if any value inside t (recursively, up to `depth` levels) is secret or the table itself is secret.
function Secret.hasSecrets(t, depth)
  if issecret and issecret(t) then
    return true
  end
  if type(t) ~= "table" then
    return false
  end
  if issecrettable and issecrettable(t) then
    return true
  end
  depth = depth or 6
  if depth <= 0 then
    return false
  end
  for k, v in pairs(t) do
    if issecret and (issecret(k) or issecret(v)) then
      return true
    end
    if type(v) == "table" and Secret.hasSecrets(v, depth - 1) then
      return true
    end
  end
  return false
end

-- R in §4.3: combat addon restrictions are NOT in effect, so C_DamageMeter values are readable.
-- Inside ADDON_RESTRICTION_STATE_CHANGED the API always answers false: the State module passes the payload instead.
function Secret.readable()
  local RA = C_RestrictedActions
  local kind = Enum and Enum.AddOnRestrictionType and Enum.AddOnRestrictionType.Combat
  if RA and RA.IsAddOnRestrictionActive and kind ~= nil then
    local ok, active = pcall(RA.IsAddOnRestrictionActive, kind)
    if ok and type(active) == "boolean" then
      return not active
    end
  end
  -- fallback: without the restriction API, combat lockdown is the best signal
  return not (InCombatLockdown and InCombatLockdown())
end
