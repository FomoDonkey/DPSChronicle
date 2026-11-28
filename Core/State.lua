-- The state machine (docs/PROMPT_MAESTRO.md §4.3, v4): readable signal R, epochs, sessions by (epoch, id), closing,
-- fights as sets of sessions, and the chip each window shows. It never reads a C_DamageMeter amount: only event
-- payloads (not secret), the restriction state, encounter events and GetAvailableCombatSessions metadata.
local _, WS = ...
local State = WS:NewModule("State")
WS.State = State

local API, Secret = WS.API, WS.Secret
local Now = WS.Now

State.R = true             -- combat addon restrictions NOT in effect
State.S = nil              -- key of the Current session ("epoch:id") or nil (empty)
State.sessions = {}        -- [key] = { epoch, id, first, last, status = "open"|"closed", revokes, fight }
State.fights = {}          -- open and recently closed fights, newest last
State.Q0 = 4               -- seconds of quiet before closing, until Q is measured (§4.3)

local GROUP_EXTENSION_MAX = 30
local TICK = 0.3

local function key(epoch, id)
  return epoch .. ":" .. id
end
State.Key = key

local function epoch()
  return WS.char and WS.char.epoch or 1
end

-- Per epoch, saved with the character: the game sessions seen, the ones already dealt with (stored, shown but not
-- kept, or forgotten), and the ones from before the epoch (ignored). Before 0.3.0 only memory knew the last two:
-- after a /reload, a zone change or a cleared history, the game's kept sessions were captured again as new fights,
-- classified by where you stood at that moment (review, 2026-11-28).
local function seenTable()
  local char = WS.char
  if type(char.seen) ~= "table" or char.seen.epoch ~= char.epoch then
    char.seen = { epoch = char.epoch, ids = {}, done = {}, ignored = {} }
  end
  char.seen.done = char.seen.done or {}
  char.seen.ignored = char.seen.ignored or {}
  return char.seen
end

local function seenSet()
  return seenTable().ids
end

-- A session whose fight was stored, not kept or forgotten: never capture it again in this epoch.
function State:MarkDone(k)
  local e, id = tostring(k or ""):match("^(%d+):(%d+)$")
  if tonumber(e) == epoch() and tonumber(id) then
    seenTable().done[tonumber(id)] = true
  end
end

function State:IsDone(id)
  return seenTable().done[id] == true
end

-- After a /reload memory is empty: the sessions from before this epoch are still to be ignored.
function State:RestoreIgnored()
  if State.ignored == nil and WS.char then
    State.ignored = {}
    for id in pairs(seenTable().ignored) do
      State.ignored[id] = true
    end
  end
end

-- Q: measured from event intervals in combat (P5), clamp(3 x median, 2, 6); Q0 until 20 intervals exist.
local intervals = {}
local lastEventAt
-- Q is recomputed only when a new interval arrives (it was copied and sorted on every 0.3 s tick for each open
-- session: audit, 0.1.6).
local cachedQ
local function recomputeQ()
  if #intervals < 20 then
    cachedQ = nil
    return
  end
  local sorted = {}
  for i, v in ipairs(intervals) do
    sorted[i] = v
  end
  table.sort(sorted)
  local median = sorted[math.floor((#sorted + 1) / 2)]
  -- floor of 3 s: with 2 s the real client reopened 13 sessions in 36 fights (2026-11-28)
  cachedQ = math.max(3, math.min(6, 3 * median))
  if WS.db and WS.db.diagnostics then
    WS.db.diagnostics.q = cachedQ
  end
end

local function measure(now)
  if lastEventAt and now > lastEventAt then
    local gap = now - lastEventAt
    if gap <= 10 then
      intervals[#intervals + 1] = gap
      if #intervals > 60 then
        table.remove(intervals, 1)
      end
      recomputeQ()
    end
  end
  lastEventAt = now
end

function State:Q()
  if cachedQ then
    return cachedQ
  end
  local saved = WS.db and WS.db.diagnostics and WS.db.diagnostics.q
  return type(saved) == "number" and saved or State.Q0
end

-- Fights --------------------------------------------------------------------------------------------------------------
-- Keep the last 20 fights in memory; a forgotten fight takes its sessions (and their capture jobs) with it.
-- Before 0.1.6 sessions and jobs were never freed: +12 MB after 300 fights in the benchmark.
-- Only fights that are already saved (sealed, dropped or "not saved") may leave memory: evicting an unsealed one
-- threw its data away (audit probe: 25 sessions in one long combat stored only 20 fights). While older ones are
-- still pending the list may grow past 20; it is trimmed again when a new fight opens or a fight is saved.
function State:TrimFights(keepFight)
  local i = 1
  while #State.fights > 20 and i <= #State.fights do
    local old = State.fights[i]
    if old ~= keepFight and (old.sealed or old.dropped) and not old.open then
      table.remove(State.fights, i)
      for _, k in ipairs(old.sids or {}) do
        local s = State.sessions[k]
        if s and s.status ~= "open" and k ~= State.S then
          State.sessions[k] = nil
          WS:Fire("SESSION_FORGOTTEN", k)
        end
      end
    else
      i = i + 1
    end
  end
end

local fightSeq = 0
local function newFight(kind, enc)
  fightSeq = fightSeq + 1
  local inside, instKind, instID, instName, diff = API.Instance()
  local f = {
    seq = fightSeq, kind = kind, sids = {}, open = true, startedAt = Now(), enc = enc,
    inst = inside and instID or nil, instName = inside and instName or nil, instKind = instKind, diff = diff,
    level = API.PlayerLevel(), sealed = false,
    -- who you fought with, noted at the start (history tabs: solo / party / raid)
    grp = API.InRaid() and "raid" or (API.InGroup() and "party" or "solo"),
  }
  table.insert(State.fights, f)
  State:TrimFights(f)
  return f
end

local function attach(fight, k)
  local s = State.sessions[k]
  if not s then
    return
  end
  if s.fight and s.fight ~= fight then
    -- move: a trash fight that only held this session disappears
    local old = s.fight
    for i = #old.sids, 1, -1 do
      if old.sids[i] == k then
        table.remove(old.sids, i)
      end
    end
    if #old.sids == 0 then
      old.open, old.dropped = false, true
    end
  end
  s.fight = fight
  for _, existing in ipairs(fight.sids) do
    if existing == k then
      return
    end
  end
  table.insert(fight.sids, k)
end

function State:CurrentEncounterFight()
  local f = State.encounter
  if f and f.open then
    return f
  end
end

local function trashKind()
  local inside, kind = API.Instance()
  if kind == "pvp" or kind == "arena" then
    return "pvp"
  end
  return inside and "trash" or "world"
end

-- Sessions -----------------------------------------------------------------------------------------------------------
local STITCH_GAP = 10 -- seconds: a new session against the same enemy this soon is the same world/trash fight

local function sessionName(id)
  for _, info in ipairs(API.AvailableSessions()) do
    if Secret.read(info.sessionID) == id then
      return Secret.read(info.name)
    end
  end
end

-- The game can split one fight into several sessions (seen in the real client: Mor'Ladim, sessions 1068 + 1069).
-- Outside encounters, a session with the same enemy name that starts within STITCH_GAP of the previous fight's last
-- event joins that fight instead of starting a new one.
local function stitchTarget(name)
  if not name then
    return nil
  end
  local f = State.fights[#State.fights]
  if not f or f.dropped or (f.kind ~= "world" and f.kind ~= "trash") then
    return nil
  end
  local lastSession = f.sids[#f.sids] and State.sessions[f.sids[#f.sids]]
  if not lastSession or lastSession.name ~= name or Now() - (lastSession.last or 0) > STITCH_GAP then
    return nil
  end
  -- only a session the game opened INSIDE the same combat (Mor'Ladim): if combat ended since that fight's first
  -- session, this is a new pull of a mob with the same name (real client: 3 wolves merged into one fight)
  local first = f.sids[1] and State.sessions[f.sids[1]]
  if State.combatEndedAt and first and State.combatEndedAt >= (first.first or 0) then
    return nil
  end
  return f
end

local function openSession(id)
  local e = epoch()
  local k = key(e, id)
  local s = State.sessions[k]
  if s then
    return s, k
  end
  s = { epoch = e, id = id, first = Now(), last = Now(), status = "open", revokes = 0, name = sessionName(id) }
  State.sessions[k] = s
  seenSet()[id] = true
  local fight = State:CurrentEncounterFight()
  if not fight then
    fight = stitchTarget(s.name)
    if fight then
      fight.open = true
      fight.stitched = (fight.stitched or 0) + 1
      WS:Trace("session %s STITCHED to the previous fight (%s)", k, tostring(s.name))
    else
      fight = newFight(trashKind())
    end
  end
  attach(fight, k)
  WS:Trace("session OPENED %s (%s) fight=%s R=%s", k, tostring(s.name), fight.kind, tostring(State.R))
  WS:Fire("SESSION_OPENED", k)
  return s, k
end

function State:Close(k, reason)
  local s = k and State.sessions[k]
  if not s or s.status ~= "open" then
    return
  end
  s.status = "closed"
  s.closedAt = Now()
  s.closeReason = reason
  WS:Fire("SESSION_CLOSED", k, s)
  State:CheckFights()
end

-- An event for a session that was already captured: reopen it (FINAL revocable, §4.3). The chip stays FINAL with
-- the "updated" badge; the recapture is silent.
local function reopen(k)
  local s = State.sessions[k]
  if not s then
    return
  end
  if s.status == "closed" then
    WS:Trace("session REOPENED %s (%s) after %.1fs", k, tostring(s.name), Now() - (s.closedAt or Now()))
    s.status = "open"
    s.revokes = (s.revokes or 0) + 1
    s.last = Now()
    if s.fight then
      s.fight.updated = s.fight.sealed or s.fight.updated
      if not s.fight.open and not s.fight.dropped then
        s.fight.open = true
        s.fight.reopened = true
      end
    end
    WS:Fire("SESSION_REOPENED", k, s)
  end
end

function State:QEffective(s)
  local q = State:Q()
  local f = s.fight
  if f and f.endedAt then
    q = 1 -- ENCOUNTER_END only shortens the wait (never closes on its own)
  elseif s.durationKnown then
    q = 1 -- the game gave the session a duration: it is most likely over
  else
    -- in a 5-player instance group, a member still fighting delays closing (never beyond 30 s)
    local inside = API.Instance()
    if inside and API.InGroup() and not API.InRaid() and API.GroupSize() <= 5 then
      for i = 1, 4 do
        local unit = "party" .. i
        if API.UnitExists(unit) and Secret.read(API.Call(UnitAffectingCombat, unit)) == true then
          q = math.max(q, math.min(GROUP_EXTENSION_MAX, Now() - s.last + TICK))
          break
        end
      end
    end
  end
  if (s.revokes or 0) > 0 then
    q = math.min(GROUP_EXTENSION_MAX, q * 2 ^ s.revokes)
  end
  return q
end

-- duration known in GetAvailableCombatSessions = a hint that the session ended (P2)
local function refreshDurations()
  for _, info in ipairs(API.AvailableSessions()) do
    local id = Secret.read(info.sessionID)
    local dur = Secret.read(info.durationSeconds)
    if type(id) == "number" then
      local s = State.sessions[key(epoch(), id)]
      if s and type(dur) == "number" then
        s.durationKnown = true
        s.duration = dur
      end
      if s then
        s.name = Secret.read(info.name) or s.name
      end
    end
  end
end

-- Ticker: only alive while a session or fight is open ------------------------------------------------------------------
local ticker
local function anythingOpen()
  for _, s in pairs(State.sessions) do
    if s.status == "open" then
      return true
    end
  end
  for _, f in ipairs(State.fights) do
    if f.open then
      return true
    end
  end
  return false
end

function State:Tick()
  local now = Now()
  if State.R then
    refreshDurations()
    for k, s in pairs(State.sessions) do
      if s.status == "open" and s.epoch == epoch() and now - s.last >= State:QEffective(s) then
        State:Close(k, "quiet")
      end
    end
  end
  State:CheckFights()
  WS:Fire("STATE_TICK")
  if not anythingOpen() and ticker then
    ticker:Cancel()
    ticker = nil
  end
end

local function ensureTicker()
  if not ticker then
    ticker = WS.Ticker(TICK, function() State:Tick() end, "State.Tick")
  end
end

-- A fight closes when it has no open session (and, for bosses, when the encounter ended or a fallback fired).
function State:CheckFights()
  local now = Now()
  for _, f in ipairs(State.fights) do
    if f.open and not f.dropped then
      local allClosed = #f.sids > 0
      for _, k in ipairs(f.sids) do
        local s = State.sessions[k]
        if s and s.status == "open" then
          allClosed = false
        end
      end
      if f.kind == "boss" and not f.endedAt then
        -- END never arrived: close after 10 s of calm with no boss unit (endMissing)
        if allClosed and State.R and not API.UnitExists("boss1") then
          f.calmSince = f.calmSince or now
          if now - f.calmSince >= 10 then
            f.endedAt, f.endMissing = now, true
          end
        else
          f.calmSince = nil
        end
      end
      if allClosed and (f.kind ~= "boss" or f.endedAt) then
        f.open = false
        f.closedAt = now
        WS:Fire("FIGHT_CLOSED", f)
      end
    end
  end
end

-- Event handlers ---------------------------------------------------------------------------------------------------------
local events = {}

function events:ADDON_RESTRICTION_STATE_CHANGED(_, kind, state)
  local combat = Enum and Enum.AddOnRestrictionType and Enum.AddOnRestrictionType.Combat
  if kind ~= combat then
    return
  end
  local S = Enum.AddOnRestrictionState or {}
  local inactive = state == (S.Inactive or 0)
  -- inside this handler the API answers false: R comes ONLY from the payload (§4.3)
  WS:Trace("restriction combat state=%s", tostring(state))
  if inactive then
    State.R = true
    State.combatEndedAt = Now()
    ensureTicker()
  else
    -- The real client (2026-11-28) dispatches ONLY Activating (1) on entering combat, then Inactive (0) on leaving:
    -- never Active (2). 0.1.x waited for Active, so it believed the data readable all combat long: sessions closed
    -- mid-combat, captures failed and gave up (45 of 195 fights "not saved"), the chip said EXACT instead of LIVE.
    -- Activating = still readable during this dispatch: last read now, then restricted until Inactive.
    if state == (S.Activating or 1) then
      State.R = true
      WS:Fire("LAST_READ", State.S)
    end
    State.R = false
  end
  WS:Fire("STATE_CHANGED")
end

function events:DAMAGE_METER_COMBAT_SESSION_UPDATED(_, mtype, id)
  local readId = Secret.read(id)
  if type(readId) ~= "number" or readId == 0 then
    return -- Overall
  end
  local now = Now()
  local e = epoch()
  local k = key(e, readId)
  local seen = seenSet()
  if not State.sessions[k] and State:IsDone(readId) then
    return -- a late event of a session already dealt with (after a /reload, or forgotten): not a new fight
  end
  if not seen[readId] or not State.sessions[k] then
    -- a Current session we had not seen: the previous one is over
    if State.S and State.S ~= k then
      State:Close(State.S, "new id")
    end
    openSession(readId)
    State.S = k
  elseif k ~= State.S then
    -- tail of an older session (DoTs, adds)
    reopen(k)
  else
    reopen(k)
  end
  local s = State.sessions[k]
  if s then
    if now ~= s.last then
      measure(now)
    end
    s.last = now
  end
  ensureTicker()
  WS:Fire("METER_UPDATED", mtype, k)
end

function events:DAMAGE_METER_CURRENT_SESSION_UPDATED()
  if State.S then
    State:Close(State.S, "current changed")
  end
  State.S = nil
  State:ResolveCurrent()
  WS:Fire("STATE_CHANGED")
end

function events:DAMAGE_METER_RESET()
  State:NewEpoch("reset")
end

function events:ENCOUNTER_START(_, encounterID, name, difficultyID, groupSize)
  local prev = State:CurrentEncounterFight()
  if prev and not prev.endedAt then
    prev.endedAt, prev.endMissing = Now(), true
  end
  local f = newFight("boss", { id = Secret.read(encounterID), name = Secret.read(name), diff = Secret.read(difficultyID),
    size = Secret.read(groupSize) })
  State.encounter = f
  -- the pull's session may have started a moment before START: it belongs to the boss if it is still open
  if State.S and State.sessions[State.S] and State.sessions[State.S].status == "open" then
    attach(f, State.S)
  end
  ensureTicker()
  WS:Fire("ENCOUNTER_STARTED", f)
end

function events:ENCOUNTER_END(_, encounterID, name, difficultyID, groupSize, success, unitStatus)
  local f = State:CurrentEncounterFight()
  if not f then
    return
  end
  f.endedAt = Now()
  f.success = Secret.read(success) == 1 or Secret.read(success) == true
  f.bossHP = {}
  if type(unitStatus) == "table" and not Secret.is(unitStatus) then
    for _, u in ipairs(unitStatus) do
      if type(u) == "table" then
        local pct = Secret.read(u.remainingHealthPercent)
        f.bossHP[#f.bossHP + 1] = { id = Secret.read(u.creatureID), name = Secret.read(u.creatureName), pct = pct }
      end
    end
  end
  State.encounter = nil
  ensureTicker()
  WS:Fire("ENCOUNTER_ENDED", f)
end

function events:PLAYER_ENTERING_WORLD(_, isInitialLogin, isReload)
  State:RestoreIgnored()
  if isInitialLogin and not isReload then
    -- the game keeps its sessions across logins (seen 2026-11-28: 30 old fights after a restart). They are from
    -- before this login: never adopt or reconcile them (§4.4.10). NewEpoch ignores them.
    State.ignored = {}
    State:NewEpoch("login")
  end
  -- a boss fight never survives a zone change without its END
  local f = State:CurrentEncounterFight()
  if f and not f.endedAt and not isReload then
    f.endedAt, f.endMissing = Now(), true
    State.encounter = nil
  end
  State.R = Secret.readable()
  State:ResolveCurrent()
  ensureTicker()
  WS:Fire("RECONCILE")
end

function State:NewEpoch(reason)
  local char = WS.char
  char.epoch = (char.epoch or 1) + 1
  char.seen = { epoch = char.epoch, ids = {}, done = {}, ignored = {} }
  -- The sessions the game still lists at this moment are from BEFORE this epoch: never capture them again. The real
  -- client sent DAMAGE_METER_RESET without clearing its 30 sessions, and the new epoch re-captured all of them
  -- (keys are epoch:id) as if they were new, classified by where the player stood NOW (trace, 2026-11-28).
  State.ignored = State.ignored or {}
  local n = 0
  for _, info in ipairs(API.AvailableSessions()) do
    local id = Secret.read(info.sessionID)
    if type(id) == "number" then
      State.ignored[id] = true
      char.seen.ids[id] = true
      char.seen.ignored[id] = true -- kept for a /reload
      n = n + 1
    end
  end
  WS:Trace("epoch %d (%s): %d sessions kept by the game ignored", char.epoch, tostring(reason), n)
  for k, s in pairs(State.sessions) do
    if s.status == "open" then
      s.status = "closed"
      s.closeReason = reason
    end
  end
  for _, f in ipairs(State.fights) do
    if f.open then
      f.open = false
      f.closedAt = Now()
      f.epochEnded = true
    end
  end
  State.S = nil
  State.encounter = nil
  WS:Fire("EPOCH_CHANGED", reason)
end

-- S from GetAvailableCombatSessions: the newest session (or the one without a duration) not yet adopted.
function State:ResolveCurrent()
  local list = API.AvailableSessions()
  local candidate
  for _, info in ipairs(list) do
    local id = Secret.read(info.sessionID)
    if type(id) == "number" and not (State.ignored and State.ignored[id]) and not State:IsDone(id) then
      local dur = Secret.read(info.durationSeconds)
      if dur == nil then
        candidate = id -- open session
      end
    end
  end
  if candidate and not State.sessions[key(epoch(), candidate)] then
    openSession(candidate)
    State.S = key(epoch(), candidate)
  end
end

-- Chips (§4.3). Returns code, badges table. code: UNAVAILABLE | LIVE | EXACT | SETTLING | FINAL | PREVIOUS | EMPTY | LOCKED | NOTSAVED
function State:FightOf(k)
  local s = k and State.sessions[k]
  return s and s.fight
end

function State:ChipCurrent()
  local available = API.MeterAvailable()
  if not available and API.HasMeter() then
    return "UNAVAILABLE"
  end
  if not State.S then
    if not State.R then
      return "LIVE"
    end
    if WS.History and WS.History:Last() then
      return "PREVIOUS"
    end
    return "EMPTY"
  end
  if not State.R then
    return "LIVE"
  end
  local s = State.sessions[State.S]
  local f = s and s.fight
  if f and f.open then
    if (s and Now() - s.last <= 1) or (f.kind == "boss" and not f.endedAt) then
      return "EXACT"
    end
    return "SETTLING"
  end
  if f and not f.sealed then
    if f.closedAt and Now() - f.closedAt >= 10 then
      return "FINAL", { incomplete = true }
    end
    return "SETTLING"
  end
  if f and f.sealed then
    return "FINAL", { updated = f.updated, incomplete = f.incomplete, notSaved = f.notSaved,
      namesHidden = f.record and f.record.namesHidden }
  end
  return "SETTLING"
end

function State:ChipOverall()
  if not State.R then
    return "LIVE"
  end
  return "EXACT"
end

-- Lifecycle ----------------------------------------------------------------------------------------------------------------
function State:OnInitialize()
  -- a fight that was just saved may let older ones leave memory (deferred: never inside the saving event itself)
  local function trimLater()
    WS.After(0, function() State:TrimFights() end, "State.trim")
  end
  WS:On("FIGHT_SETTLED", State, trimLater)
  WS:On("FIGHT_NOT_SAVED", State, trimLater)
  State.R = Secret.readable()
  State:RestoreIgnored()
  for event, fn in pairs(events) do
    WS:RegisterEvent(event, events, fn)
  end
end
