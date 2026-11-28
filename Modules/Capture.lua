-- Capture (docs/PROMPT_MAESTRO.md §4.4, v4): persistent job queue, one API call per chunk, priorities across jobs,
-- a 2 ms frame budget, the last read at "Activating", identity checks, names-only recapture, and sealing fights.
local _, WS = ...
local Capture = WS:NewModule("Capture")
WS.Capture = Capture

local API, Secret, Snapshot, State = WS.API, WS.Secret, WS.Snapshot, WS.State
local Now = WS.Now
local read, num = Secret.read, Secret.num

local BUDGET_MS = 2
local LAST_READ_MS = 3
local OTHERS_TOP = 5
local GIVE_UP = 20 -- seconds of failed READABLE attempts before a session is "not saved"

local jobs = {}            -- [sessionKey] = job (in memory; mirrored in DPSChronicleCharDB.pending without the data)
Capture.jobs = jobs

local function clock()
  return debugprofilestop and debugprofilestop() or (Now() * 1000)
end

local function spellName(id)
  local name = API.SpellName(id)
  return read(name)
end

-- Chunks ---------------------------------------------------------------------------------------------------------------
-- Each chunk is ONE API call. Returns true when done (accepted), false to retry later.
local function sessionChunk(typeKey)
  return { p = (typeKey == "DamageDone" or typeKey == "HealingDone" or typeKey == "Deaths") and 1
    or (typeKey == "EnemyDamageTaken" and 3 or 2), name = typeKey, run = function(job)
      local t = API.Type[typeKey]
      if t == nil then
        return true -- the type does not exist in this client
      end
      local raw = API.SessionByID(job.id, t)
      local snap = Snapshot.ReadSession(raw, read)
      job.firstTryAt = job.firstTryAt or Now()
      if not snap or not snap.readable then
        return false
      end
      if typeKey == "DamageDone" and #snap.sources == 0 and Now() - job.firstTryAt < 3 then
        return false -- the API can answer empty right at the boundary (Skada): retry for 3 s of readable time
      end
      job.part[typeKey] = snap
      if typeKey == "DamageDone" then
        WS:Trace("capture %s DamageDone: %d sources, total %s, dur %s", job.key, #snap.sources,
          tostring(snap.total), tostring(snap.dur))
      end
      if snap.namesHidden then
        job.namesHidden = true
      end
      return true
    end }
end

-- Your GUID as the game wrote it in this session (the row it flags isLocalPlayer), else UnitGUID("player").
local function myGUID(job)
  local dmg = job.part.DamageDone
  for _, s in ipairs(dmg and dmg.sources or {}) do
    if s.me and s.guid then
      return s.guid
    end
  end
  return API.PlayerGUID()
end

local function mySpellsChunk(typeKey, p)
  return { p = p, name = "me:" .. typeKey, run = function(job)
    local guid = myGUID(job)
    local t = API.Type[typeKey]
    if not guid or t == nil then
      return true
    end
    local raw = API.SourceByID(job.id, t, guid)
    local src = Snapshot.ReadSource(raw, read, spellName)
    if not src or not src.readable then
      return false
    end
    job.part.mySpells = job.part.mySpells or {}
    job.part.mySpells[typeKey] = src
    if typeKey == "DamageDone" or typeKey == "HealingDone" then
      WS:Trace("capture %s my %s spells: %d (raw %s)", job.key, typeKey, #src.spells, raw and "ok" or "nil")
    end
    return true
  end }
end

local function myRecapChunk()
  return { p = 1, name = "me:recap", run = function(job)
    local deaths = job.part.Deaths
    if not deaths then
      return false
    end
    for _, s in ipairs(deaths.sources or {}) do
      if s.me and (s.recap or 0) > 0 then
        local events = API.RecapEvents(s.recap)
        job.part.myRecap = Snapshot.ReadRecap(events, read)
      end
    end
    return true
  end }
end

local function othersChunk()
  return { p = 3, name = "others", run = function(job)
    local dmg = job.part.DamageDone
    if not dmg then
      return true
    end
    job.part.others = job.part.others or {}
    local n = 0
    for _, s in ipairs(dmg.sources) do
      if not s.me and s.guid and n < OTHERS_TOP then
        n = n + 1
        local raw = API.SourceByID(job.id, API.Type.DamageDone, s.guid)
        local src = Snapshot.ReadSource(raw, read, spellName)
        if src and src.readable then
          job.part.others[s.key] = { DamageDone = src }
        end
      end
    end
    return true
  end }
end

local function buildChunks()
  local list = {
    sessionChunk("DamageDone"), sessionChunk("HealingDone"), mySpellsChunk("DamageDone", 1),
    mySpellsChunk("HealingDone", 1), sessionChunk("Deaths"), myRecapChunk(),
    sessionChunk("AvoidableDamageTaken"), sessionChunk("DamageTaken"), sessionChunk("Interrupts"),
    sessionChunk("Dispels"), sessionChunk("Absorbs"), mySpellsChunk("AvoidableDamageTaken", 2),
    mySpellsChunk("DamageTaken", 2), sessionChunk("EnemyDamageTaken"), othersChunk(),
  }
  return list
end

-- Jobs -----------------------------------------------------------------------------------------------------------------
local function persist()
  local pending = {}
  for k, job in pairs(jobs) do
    if not job.finished then
      pending[#pending + 1] = { key = k, epoch = job.epoch, sid = job.id, name = job.name, dur = job.dur }
    end
  end
  if WS.char then
    WS.char.pending = pending
  end
end

local function newJob(k, s)
  local job = { key = k, epoch = s.epoch, id = s.id, name = s.name, dur = s.duration, part = {}, done = {},
    chunks = buildChunks(), createdAt = Now() }
  jobs[k] = job
  persist()
  return job
end

function Capture:PriorityDone(job, p)
  for i, chunk in ipairs(job.chunks) do
    if chunk.p <= p and not job.done[i] then
      return false
    end
  end
  return true
end

local function nextChunk()
  -- priority 1 of ALL jobs before priority 2 of any; most recent job first (§4.4.2)
  local ordered = {}
  local now = Now()
  for _, job in pairs(jobs) do
    -- a job whose chunk just failed waits 1 s (it used to retry, and look up the session list, at 20 Hz: audit)
    if not job.finished and not job.waiting and not (job.retryAt and job.retryAt > now) then
      ordered[#ordered + 1] = job
    end
  end
  table.sort(ordered, function(a, b) return a.createdAt > b.createdAt end)
  for p = 1, 3 do
    for _, job in ipairs(ordered) do
      for i, chunk in ipairs(job.chunks) do
        if chunk.p == p and not job.done[i] then
          return job, i, chunk
        end
      end
    end
  end
end

local scheduled = false
local step

local function schedule()
  if not scheduled then
    scheduled = true
    WS.After(0, step, "Capture.step")
  end
end

local function finishPriority(job)
  local p1 = Capture:PriorityDone(job, 1)
  if p1 and not job.p1 then
    job.p1 = true
    WS:Fire("SESSION_P1", job.key)
  end
  if Capture:PriorityDone(job, 3) then
    job.finished = true
    persist()
    WS:Fire("SESSION_CAPTURED", job.key)
  end
end

step = function()
  scheduled = false
  if not State.R then
    return -- wait for the next readable window (STATE_CHANGED reschedules)
  end
  local start = clock()
  local retried = {}
  while clock() - start < BUDGET_MS do
    local job, i, chunk = nextChunk()
    if not job then
      break
    end
    if retried[job.key .. i] then
      break -- this chunk failed in this frame: try again next frame
    end
    local okRun, accepted = WS.SafeCall("Capture." .. chunk.name, chunk.run, job)
    if okRun and accepted then
      job.done[i] = true
      finishPriority(job)
    elseif not okRun then
      job.done[i] = true -- an error is recorded; never loop on it
      finishPriority(job)
    else
      retried[job.key .. i] = true
      job.retryAt = Now() + 1
      -- Give up ONLY after GIVE_UP seconds of failed attempts while readable, or if the game no longer has the
      -- session. (0.1.0 counted from the job's creation: in a group the game unlocks the data ~7 s after combat,
      -- so sessions that ended mid-combat were dropped. Seen in the real client on 2026-11-28.)
      job.firstFailAt = job.firstFailAt or Now()
      local gone = not Capture:SessionExists(job)
      if chunk.p == 1 and i == 1 and not job.part.DamageDone and (gone or Now() - job.firstFailAt > GIVE_UP) then
        WS:Trace("capture GIVE UP %s (%s, %.1fs failing)", job.key, gone and "session gone" or "still secret",
          Now() - job.firstFailAt)
        job.notSaved = true
        for c = 1, #job.chunks do
          job.done[c] = true
        end
        finishPriority(job)
      end
    end
  end
  if nextChunk() then
    WS.After(0.05, step, "Capture.step")
    scheduled = true
  else
    -- jobs waiting for their 1 s retry: come back then (otherwise they would never be retried)
    for _, job in pairs(jobs) do
      if not job.finished and not job.waiting and job.retryAt then
        WS.After(1, step, "Capture.retry")
        scheduled = true
        break
      end
    end
  end
end

function Capture:Kick()
  schedule()
end

-- Last read at "Activating" (§4.4.5): P1 of S right now, within 3 ms, at most once per S per second.
function Capture:LastRead(k)
  if not k then
    return
  end
  local s = State.sessions[k]
  if not s then
    return
  end
  local job = jobs[k] or newJob(k, s)
  if job.lastReadAt and Now() - job.lastReadAt < 1 then
    return
  end
  job.lastReadAt = Now()
  local start = clock()
  for i, chunk in ipairs(job.chunks) do
    if chunk.p == 1 and not job.done[i] then
      if clock() - start > LAST_READ_MS then
        break
      end
      local okRun, accepted = WS.SafeCall("Capture.lastread." .. chunk.name, chunk.run, job)
      if okRun and accepted then
        job.provisional = job.provisional or {}
        job.provisional[i] = true
        job.done[i] = true
      end
    end
  end
  job.provisionalAt = Now()
  -- not final until the session closes; a later event discards it. A session that is ALREADY closed gets no second
  -- close to wake it up: waiting there left the job asleep forever and lost the fight (review, 2026-11-28)
  job.waiting = s.status == "open" or nil
  finishPriority(job)
end

-- Sealing fights --------------------------------------------------------------------------------------------------------
-- Wipes on a boss since its last kill, for "Attempt 3": in the dungeon run (saved with it, so a /reload keeps it)
-- or, outside a run, in memory. It used to count kills too and never start again (review, 2026-11-28).
local attempts = {}

-- countAttempt: only when a fight is SEALED the first time. (0.1.5 counted on every rebuild too: the second wipe on
-- a boss showed "Attempt 8" in the audit probe.)
local function fightMeta(f, countAttempt)
  local first = f.sids[1] and State.sessions[f.sids[1]]
  local dur = 0
  for _, k in ipairs(f.sids) do
    local s = State.sessions[k]
    local job = jobs[k]
    local d = (job and job.part.DamageDone and job.part.DamageDone.dur) or (s and s.duration) or (s and (s.last - s.first))
    dur = dur + (d or 0)
  end
  local enc = f.enc or {}
  local attempt
  if countAttempt and f.kind == "boss" and enc.id then
    local ak = tostring(enc.id) .. ":" .. tostring(enc.diff)
    local store = attempts
    local v = WS.History and WS.History.visit
    if v and f.inst ~= nil and v.inst == f.inst then
      v.wipes = v.wipes or {}
      store = v.wipes
    end
    attempt = (store[ak] or 0) + 1
    store[ak] = f.success and 0 or attempt -- a kill starts the count again
  end
  return {
    id = tostring(time and time() or 0) .. ":" .. (first and first.epoch or 0) .. ":" .. (first and first.id or 0),
    t = time and time() or 0, dur = dur, kind = f.kind, inst = f.inst, instName = f.instName, enc = enc.id,
    encName = enc.name or (first and first.name), diff = f.diff or enc.diff, ok = f.success, bossHP = f.bossHP,
    level = f.level, hpmax = API.MaxHealth(), att = attempt, grp = f.grp,
  }
end

function Capture:TrySeal(f)
  if f.sealed or f.open or f.dropped or #f.sids == 0 then
    return
  end
  local parts = {}
  local notSaved = true
  for _, k in ipairs(f.sids) do
    local job = jobs[k]
    if not job or not job.p1 then
      if not f.epochEnded then
        return -- wait for priority 1 of every session
      end
    else
      if not job.notSaved then
        notSaved = false
      end
      parts[#parts + 1] = job.part
    end
  end
  for _, k in ipairs(f.sids) do
    State:MarkDone(k) -- stored or not, this session is dealt with: a /reload must not capture it again
  end
  if #parts == 0 or notSaved then
    f.sealed, f.notSaved = true, true
    WS:Trace("fight NOT SAVED (%d sessions: %s)", #f.sids, table.concat(f.sids, ","))
    WS:Fire("FIGHT_NOT_SAVED", f)
    return
  end
  local meta = fightMeta(f, true)
  local rec = Snapshot.BuildFight(meta, parts, WS.SpellKeys.Merge)
  rec.partial = f.epochEnded or nil
  rec.endMissing = f.endMissing or nil
  rec.casts = WS.CastLog and WS.CastLog:Summary(f) or nil
  f.record = rec
  f.sealed = true
  WS:Fire("FIGHT_SETTLED", rec, f)
end

-- Re-seal silently when later priorities or a recapture complete (FINAL "actualizado", no ritual).
function Capture:Refresh(f)
  if not f.sealed or not f.record or f.open then
    return
  end
  local parts = {}
  for _, k in ipairs(f.sids) do
    local job = jobs[k]
    if job and job.p1 then
      parts[#parts + 1] = job.part
    elseif not f.epochEnded then
      return -- a session is being recaptured: keep the sealed record until its priority 1 is back
    end
  end
  if #parts == 0 then
    return
  end
  local meta = fightMeta(f)
  meta.id, meta.t, meta.att = f.record.id, f.record.t, f.record.att
  local rec = Snapshot.BuildFight(meta, parts, WS.SpellKeys.Merge)
  rec.partial, rec.endMissing, rec.casts = f.record.partial, f.record.endMissing, f.record.casts
  f.record = rec
  WS:Fire("FIGHT_UPDATED", rec, f)
end

-- Events -----------------------------------------------------------------------------------------------------------------
function Capture:OnInitialize()
  WS:On("SESSION_CLOSED", Capture, function(_, k, s)
    local job = jobs[k]
    if not job then
      job = newJob(k, s)
    else
      -- the Activating snapshot stands only if no event of S arrived after it and S was not reopened (§4.4.5);
      -- anything else (a reopen, a tail) is a full recapture
      local keep = job.provisionalAt and not job.reopened and s.last <= job.provisionalAt
      if not keep then
        job.part, job.done, job.p1, job.finished, job.notSaved = {}, {}, nil, nil, nil
        job.createdAt = Now()
      end
      job.waiting, job.reopened, job.provisionalAt = nil, nil, nil
    end
    job.name = s.name or job.name
    job.dur = s.duration or job.dur
    WS:Trace("session CLOSED %s (%s) reason=%s revokes=%d R=%s", k, tostring(s.name), tostring(s.closeReason),
      s.revokes or 0, tostring(State.R))
    schedule()
  end)
  WS:On("SESSION_FORGOTTEN", Capture, function(_, k)
    jobs[k] = nil -- its fight left memory: free the captured data too
    persist()
  end)
  WS:On("SESSION_REOPENED", Capture, function(_, k)
    local job = jobs[k]
    if job then
      job.waiting, job.reopened = true, true -- discard in-flight chunks; recapture when it closes again
    end
  end)
  WS:On("LAST_READ", Capture, function(_, k)
    Capture:LastRead(k)
  end)
  WS:On("STATE_CHANGED", Capture, function()
    if State.R then
      schedule()
    end
  end)
  -- only the fight that owns this session (0.1.5 refreshed all ~20 fights in memory on every session: a burst of
  -- rebuilds that could land on the pull frame, found by the audit)
  WS:On("SESSION_P1", Capture, function(_, k)
    local f = State:FightOf(k)
    local job = jobs[k]
    if f and f.sealed and f.notSaved and not f.record and job and job.p1 and not job.notSaved then
      -- it gave up too early but the game kept the session and it was read after all: store it now
      f.sealed, f.notSaved = nil, nil
      WS:Trace("fight RECOVERED (session %s captured after giving up)", tostring(k))
    end
    if f and not f.open then
      if f.sealed then
        Capture:Refresh(f)
      else
        Capture:TrySeal(f)
      end
    end
  end)
  WS:On("SESSION_CAPTURED", Capture, function(_, k)
    local f = State:FightOf(k)
    if f then
      if f.sealed then
        Capture:Refresh(f)
      else
        Capture:TrySeal(f)
      end
    end
  end)
  WS:On("FIGHT_CLOSED", Capture, function(_, f)
    if f.sealed and f.record then
      Capture:Refresh(f)
    else
      Capture:TrySeal(f)
    end
    schedule()
  end)
  WS:On("EPOCH_CHANGED", Capture, function()
    -- old-epoch jobs become final with what they have (§4.3 RESET)
    for k, job in pairs(jobs) do
      if not job.finished then
        if not job.p1 then
          job.notSaved = true
          job.p1 = true
        end
        job.finished = true
      end
    end
    for _, f in ipairs(State.fights) do
      if not f.sealed then
        Capture:TrySeal(f)
      end
    end
    persist()
  end)
  WS:On("RECONCILE", Capture, function()
    Capture:Reconcile()
  end)
end

-- Is the job's session still in the game's list (same id, same name when both are known)?
function Capture:SessionExists(job)
  if job.epoch ~= WS.char.epoch then
    return false
  end
  for _, info in ipairs(API.AvailableSessions()) do
    if read(info.sessionID) == job.id then
      local name = read(info.name)
      return not (job.name and name and name ~= job.name)
    end
  end
  return false
end

-- After /reload or login: capture readable sessions the game still has and we have not stored (§4.4.9).
function Capture:Reconcile()
  local stored = WS.History and WS.History:StoredSessions() or {}
  local epoch = WS.char.epoch
  for _, info in ipairs(API.AvailableSessions()) do
    local id = read(info.sessionID)
    local dur = read(info.durationSeconds)
    if type(id) == "number" and type(dur) == "number" and not (State.ignored and State.ignored[id])
      and not State:IsDone(id) then
      local k = State.Key(epoch, id)
      if not stored[k] and not State.sessions[k] then
        WS:Trace("reconcile: capturing game session %s (%s)", k, tostring(read(info.name)))
        local s = { epoch = epoch, id = id, first = Now(), last = Now() - 60, status = "closed", revokes = 0,
          name = read(info.name), duration = dur, reconciled = true }
        State.sessions[k] = s
        local inside = API.Instance()
        local f = { seq = 0, kind = inside and "trash" or "world", sids = { k }, open = false, closedAt = Now(),
          level = API.PlayerLevel(), reconciled = true }
        s.fight = f
        table.insert(State.fights, f)
        newJob(k, s)
      end
    end
  end
  schedule()
end
