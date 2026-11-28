-- Your own casts (docs/PROMPT_MAESTRO.md §4.2): UNIT_SPELLCAST_* is not secret for the player and the pet, except
-- spells flagged one by one. The time is always logged; the spellID only when it can be read. F1 uses it for cast
-- counts in the breakdown; F2 builds "busy time" (C5) on top of it.
local _, WS = ...
local CastLog = WS:NewModule("CastLog")
WS.CastLog = CastLog

local Secret = WS.Secret
local MAX = 3000
-- ring buffer of parallel arrays: no table per cast and no shifting of 3,000 entries (audit, 0.1.6)
local times, ids = {}, {}
local head, size = 0, 0
CastLog.loadedAt = 0
CastLog.seen = { casts = 0, secretIDs = 0, starts = 0, channels = 0 }

local function push(t, id)
  head = head % MAX + 1
  times[head], ids[head] = t, id or false
  if size < MAX then
    size = size + 1
  end
end

function CastLog:OnSucceeded(_, unit, castGUID, spellID)
  if Secret.is(unit) or (unit ~= "player" and unit ~= "pet") then
    return
  end
  local id = Secret.read(spellID)
  CastLog.seen.casts = CastLog.seen.casts + 1
  if WS:InCombat() then
    CastLog.seen.inCombat = (CastLog.seen.inCombat or 0) + 1
  end
  if id == nil then
    CastLog.seen.secretIDs = CastLog.seen.secretIDs + 1
  end
  push(WS.Now(), id)
end

-- Casts per spellID inside a fight's time window, and how much of the fight the log covers.
function CastLog:Summary(fight)
  if not fight or not fight.startedAt then
    return nil
  end
  local stop = fight.closedAt or WS.Now()
  local counts, n = {}, 0
  for i = 1, size do
    local t = times[i]
    if t and t >= fight.startedAt and t <= stop then
      n = n + 1
      local id = ids[i]
      if id then
        counts[id] = (counts[id] or 0) + 1
      end
    end
  end
  local coverage = 1
  if CastLog.loadedAt > fight.startedAt then
    coverage = 0
  end
  return { n = n, counts = counts, coverage = coverage }
end

-- Unit events are registered for the player and the pet only (RegisterUnitEvent). In 0.1.0 a plain RegisterEvent
-- saw 0 casts in a 64 s fight in the real client (2026-11-28).
function CastLog:OnInitialize()
  CastLog.loadedAt = WS.Now()
  local f = CreateFrame("Frame")
  CastLog.frame = f
  local function reg(event)
    if f.RegisterUnitEvent then
      local ok = pcall(f.RegisterUnitEvent, f, event, "player", "pet")
      if ok then
        return
      end
    end
    pcall(f.RegisterEvent, f, event)
  end
  reg("UNIT_SPELLCAST_SUCCEEDED")
  reg("UNIT_SPELLCAST_START")
  reg("UNIT_SPELLCAST_CHANNEL_START")
  f:SetScript("OnEvent", function(_, event, unit, ...)
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
      WS.SafeCall(event, CastLog.OnSucceeded, CastLog, event, unit, ...)
    elseif not Secret.is(unit) and unit == "player" then
      if event == "UNIT_SPELLCAST_START" then
        CastLog.seen.starts = CastLog.seen.starts + 1
      else
        CastLog.seen.channels = CastLog.seen.channels + 1
      end
    end
  end)
end
