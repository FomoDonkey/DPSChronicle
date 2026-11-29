-- History, records and the decision to show a chronicle (docs/PROMPT_MAESTRO.md §5.6, §5.10, §9.3).
local _, WS = ...
local History = WS:NewModule("History")
WS.History = History

local API, Records, Insights, Snapshot = WS.API, WS.Records, WS.Insights, WS.Snapshot
local Now = WS.Now

History.visit = nil   -- { inst, name, since } : the current instance visit ("Solo jefes" of this instance)
local lastDefeatHP = {} -- [encKey] = boss health % of the last defeat (W1)

function History:Role()
  local s = WS.settings and WS.settings.role
  if s and s ~= "auto" then
    return s
  end
  return API.Role("player") or "DAMAGER"
end

function History:CharKey()
  return API.PlayerGUID() or "me"
end

-- What is kept in the history (user request, 2026-11-28: "one per mob I kill would be crazy over time"). Dungeons,
-- raids (trash and bosses), battlegrounds and arenas: always. Open world: by default only training dummies, elites,
-- rares and world bosses. Any fight still shows in the meter until the next one; it just is not written to disk.
local NOTABLE = { elite = true, rare = true, rareelite = true, worldboss = true }
-- Training/Target Dummy, Muñeco de entrenamiento. Matched as written, never through string.lower: lower() depends on
-- the C locale and breaks the UTF-8 "ñ" (SafeLoot lesson, see Logic/SpellKeys.lua; it broke here in the test runtime).
local DUMMY = { "Dummy", "dummy", "Mu\195\177eco", "mu\195\177eco" }

local function isDummy(name)
  if type(name) ~= "string" then
    return false
  end
  for _, part in ipairs(DUMMY) do
    if name:find(part, 1, true) then
      return true
    end
  end
  return false
end

-- Targets you had in combat (fallback when the game gives no enemy list): { t = time, notable = bool }
local targets = {}
local function noteTarget()
  if not WS:InCombat() then
    return
  end
  local cls = WS.Secret.read(API.Call(UnitClassification, "target"))
  local name = WS.Secret.read(API.UnitName("target"))
  if NOTABLE[cls] or isDummy(name) then
    targets[#targets + 1] = WS.Now()
    if #targets > 20 then
      table.remove(targets, 1)
    end
  end
end

function History:WorthSaving(rec, fight)
  if rec.kind ~= "world" then
    return true
  end
  local mode = WS.settings.saveWorld or "notable"
  if mode == "all" then
    return true
  elseif mode == "none" then
    return false
  end
  if isDummy(rec.encName) then
    return true
  end
  for _, e in ipairs(rec.en or {}) do
    if NOTABLE[e.cls] or isDummy(e.n) then
      return true
    end
  end
  local from, to = fight and fight.startedAt, fight and (fight.closedAt or WS.Now())
  if from then
    for _, t in ipairs(targets) do
      if t >= from - 2 and t <= to + 1 then
        return true
      end
    end
  end
  return false
end

-- The newest fight to show as "your last fight": the one in memory (even if not saved), else the history's.
-- "Borrar historial y empezamos de 0" (user request, 2026-11-28): saved fights, runs and personal records go; the
-- settings, window positions and guide flags stay. The fights still in memory stop showing as "your last fight".
function History:Wipe()
  local db = WS.db
  local n = #db.fights
  db.fights, db.runs, db.records = {}, {}, {}
  for k in pairs(lastDefeatHP) do
    lastDefeatHP[k] = nil
  end
  for _, f in ipairs(WS.State and WS.State.fights or {}) do
    if not f.open then
      f.record, f.unsaved = nil, nil
    end
  end
  History.virtualCache = {}
  History.version = (History.version or 0) + 1
  if WS.FightCard and WS.FightCard.Forget then
    WS.FightCard:Forget() -- the seal and /dps chronicle pointed at a deleted fight (review)
  end
  WS:Trace("history WIPED (%d fights)", n)
  WS:Fire("HISTORY_CHANGED")
  WS:Fire("REFRESH")
  return n
end

function History:ConfirmWipe()
  local n = #(WS.db and WS.db.fights or {})
  WS.Confirm(string.format(WS.L.WIPE_CONFIRM, n), function()
    History:Wipe()
    WS:Print(WS.L.WIPE_DONE)
  end)
end

function History:LastShown()
  local fights = WS.State and WS.State.fights or {}
  for i = #fights, 1, -1 do
    local f = fights[i]
    if f.record and not f.open and (f.record.dur or 0) >= 1 then
      return f.record
    end
  end
  return History:Last()
end

function History:Last()
  local fights = WS.db and WS.db.fights
  return fights and fights[#fights]
end

function History:StoredSessions()
  local out = {}
  for _, f in ipairs(WS.db and WS.db.fights or {}) do
    for _, k in ipairs(f.sids or {}) do
      out[k] = true
    end
  end
  return out
end

-- Tiered retention: trash keeps totals only (§9.3)
-- Trash/world fights keep YOUR spells (the breakdown of a recent fight must never be empty: reported in the real
-- client 2026-11-28) but drop other players' spells and the enemy list. Store:Prune strips your spells from
-- trash/world fights older than the last 30. (A shallow copy: the live fight keeps its full record.)
local function slim(rec)
  if rec.kind == "trash" or rec.kind == "world" or rec.kind == "pvp" then
    local copy = {}
    for k, v in pairs(rec) do
      copy[k] = v
    end
    -- world fights (now only the notable ones: elites, dummies) keep the other players' top 5 spells too: their
    -- breakdown was empty (screenshot, 2026-11-28). The many trash and PvP fights keep only yours.
    copy.sp = { me = rec.sp and rec.sp.me or {}, top = rec.kind == "world" and rec.sp and rec.sp.top or {} }
    -- the enemy list stays for world fights ("Damage to enemies" was empty in the history for an elite) and for
    -- dungeon trash ("This dungeon" adds up every fight of the run); only the many PvP fights drop it
    if rec.kind == "pvp" then
      copy.en = nil
    end
    return copy
  end
  return rec
end

local function avoidableActive(rec)
  if not (rec.complete and rec.complete.AvoidableDamageTaken) then
    return false
  end
  for _, row in pairs(rec.src) do
    if (row.tot.AvoidableDamageTaken or 0) > 0 then
      return true
    end
  end
  return false
end

-- Is this fight worth a chronicle card? (§5.6)
function History:Notable(rec)
  local _, kind = API.Instance()
  if rec.kind == "boss" then
    return true
  end
  if rec.kind == "pvp" then
    return false
  end
  if rec.kind == "world" and (rec.dur or 0) >= 30 then
    for _, e in ipairs(rec.en or {}) do
      if e.cls == "elite" or e.cls == "rare" or e.cls == "rareelite" or e.cls == "worldboss" then
        return true
      end
    end
  end
  return false
end

function History:OnFightSettled(rec, fight)
  rec.sids = {}
  for _, k in ipairs(fight.sids or {}) do
    rec.sids[#rec.sids + 1] = k
  end
  local role = History:Role()
  local charKey = History:CharKey()
  local db = WS.db
  local me = Snapshot.Me(rec)
  -- records and tips are extras: if they fail (damaged saved data), the fight is still stored (audit)
  local okCtx, records = pcall(Records.Context, db.records, charKey, rec, role)
  local ctx = {
    role = role, rec = rec, muted = WS.settings.mutedSpells, avoidableActive = avoidableActive(rec),
    records = okCtx and records or { wins = 0 },
  }
  local encKey = Records.EncKey(rec)
  if encKey and rec.kind == "boss" then
    ctx.prevBossHP = lastDefeatHP[encKey]
  end
  local okTips, tips, subtitle = pcall(Insights.Build, ctx)
  if not okTips then
    WS:ReportError("Insights", tips)
    tips, subtitle = {}, nil
  end
  -- store the record AFTER computing the context (the context is "before this fight")
  if okCtx and rec.kind == "boss" and rec.ok and me and rec.dur and rec.dur > 0 then
    local myDps = (me.tot.DamageDone or 0) / rec.dur
    local shares = {}
    local spells = rec.sp and rec.sp.me and rec.sp.me.DamageDone or {}
    local total = me.tot.DamageDone or 0
    for i = 1, math.min(5, #spells) do
      shares[i] = { key = spells[i].key, name = spells[i].name, share = total > 0 and spells[i].total / total or 0 }
    end
    local result = Records.Add(db.records, charKey, rec, role, myDps, { sp = shares })
    if result.record then
      rec.record = true
      WS:Fire("RECORD_BROKEN", rec, myDps, result.previous)
    end
  end
  if rec.kind == "boss" and rec.ok == false and encKey and rec.bossHP and rec.bossHP[1] then
    lastDefeatHP[encKey] = rec.bossHP[1].pct
  end
  rec.tips = tips
  rec.subtitle = subtitle
  rec.role = role
  local mySpells = 0
  for _, list in pairs(rec.sp and rec.sp.me or {}) do
    mySpells = mySpells + #list
  end
  local nSources = 0
  for _ in pairs(rec.src) do
    nSources = nSources + 1
  end
  if History:WorthSaving(rec, fight) then
    WS:Trace("fight STORED %s kind=%s dur=%s sessions=%d sources=%d mySpellRows=%d tips=%d", tostring(rec.encName),
      tostring(rec.kind), tostring(rec.dur), #rec.sids, nSources, mySpells, #tips)
    History:NoteBoss(rec) -- before storing: a boss killed again starts a new run
    table.insert(db.fights, slim(rec))
    if not WS:InCombat() then
      WS.Store:Prune()
    end
    History.version = (History.version or 0) + 1
    WS:Fire("HISTORY_CHANGED", rec)
  else
    fight.unsaved = true -- shown in the meter until the next fight, not written to the history
    WS:Trace("fight SHOWN, not kept %s kind=%s dur=%s (open world, saveWorld=%s)", tostring(rec.encName),
      tostring(rec.kind), tostring(rec.dur), tostring(WS.settings.saveWorld))
    WS:Fire("FIGHT_SHOWN", rec)
  end
  if WS.settings.chronicle and History:Notable(rec) then
    WS:Fire("CHRONICLE_READY", rec, fight)
  elseif me and me.d and (me.d.n or 0) > 0 then
    WS:Fire("DEATH_BADGE", rec)
  end
end

function History:OnFightUpdated(rec, fight)
  local db = WS.db
  for i = #db.fights, 1, -1 do
    if db.fights[i].id == rec.id then
      rec.tips, rec.subtitle, rec.role, rec.sids, rec.record = db.fights[i].tips, db.fights[i].subtitle,
        db.fights[i].role, db.fights[i].sids, db.fights[i].record
      db.fights[i] = slim(rec)
      History.version = (History.version or 0) + 1
      WS:Fire("HISTORY_CHANGED", rec, true)
      return
    end
  end
  -- a world fight shown but not kept: its enemy list (elite? rare?) is captured later (priority 3), so decide again
  if fight and fight.unsaved and History:WorthSaving(rec, fight) then
    fight.unsaved = nil
    History:OnFightSettled(rec, fight)
  end
end

-- Instance runs ("This dungeon" and "Bosses only") -----------------------------------------------------------------------
-- A run starts when you enter a dungeon or raid. It survives a /reload and a run back from the graveyard, and a new one
-- starts when you enter another instance or difficulty, come back after RUN_GAP outside, or pull again a boss you
-- already killed in this run (the instance was reset: the new run then starts when you last came in). Before 0.3.0
-- the run lived only in memory: a /reload inside forgot the bosses already killed, and two runs of the same dungeon
-- were added together.
History.RUN_GAP = 30 * 60

local function saveVisit(v)
  History.visit = v
  if WS.char then
    WS.char.visit = v
  end
end

local function newRun(inst, kind, diff, name, since)
  local now = time and time() or 0
  saveVisit({ inst = inst, kind = kind, diff = diff, name = name, since = since or now, entered = now, killed = {} })
  WS:Fire("VISIT_CHANGED", History.visit)
end

function History:UpdateVisit()
  local inside, kind, instID, name, diff = API.Instance()
  local now = time and time() or 0
  local v = History.visit
  if inside and (kind == "party" or kind == "raid") then
    if not v or v.inst ~= instID or v.diff ~= diff or (v.left and now - v.left > History.RUN_GAP) then
      newRun(instID, kind, diff, name)
    elseif v.left then
      v.entered, v.left = now, nil -- back from the graveyard, a repair or a /reload: the same run
      saveVisit(v)
    end
  elseif v and not v.left then
    v.left = now
    saveVisit(v)
  end
end

-- Called for every boss fight kept in the history, before it is stored.
function History:NoteBoss(rec)
  local v = History.visit
  if rec.kind ~= "boss" or not v or rec.inst ~= v.inst or rec.enc == nil then
    return
  end
  v.killed = v.killed or {}
  if v.killed[rec.enc] then
    -- a boss of this run killed again: the instance was reset. The new run began when you last came in.
    newRun(v.inst, v.kind, v.diff, v.name, v.entered)
    v = History.visit
  end
  if rec.ok then
    v.killed[rec.enc] = true
    saveVisit(v)
  end
end

function History:InRun(f, v)
  v = v or History.visit
  return v ~= nil and v.inst ~= nil and f.inst == v.inst and (f.t or 0) >= (v.since or 0)
end

-- Sums several stored fights into one record-like table: players' totals, deaths, enemies and your spells. Other
-- players' spells are summed only when every fight kept them (bosses); trash keeps only yours, so for a whole run
-- their breakdown says so instead of showing a partial list.
local function sumSpells(into, list)
  for _, sp in ipairs(list or {}) do
    local k = sp.key or sp.name or ("#" .. tostring(sp.ids and sp.ids[1]))
    local row = into.by[k]
    if not row then
      row = { key = k, name = sp.name, ids = {}, total = 0, aps = 0, pet = sp.pet, other = sp.other }
      into.by[k] = row
      into.list[#into.list + 1] = row
    end
    for _, id in ipairs(sp.ids or {}) do
      local known = false
      for _, have in ipairs(row.ids) do
        if have == id then known = true end
      end
      if not known then row.ids[#row.ids + 1] = id end
    end
    row.total = row.total + (sp.total or 0)
    row.avoid = row.avoid or sp.avoid
    row.deadly = row.deadly or sp.deadly
  end
end

local function finishSpells(acc, dur)
  for _, row in ipairs(acc.list) do
    row.aps = dur > 0 and row.total / dur or 0
    row.ranks = #row.ids > 1 and #row.ids or nil
  end
  table.sort(acc.list, function(a, b)
    if a.total == b.total then return a.key < b.key end
    return a.total > b.total
  end)
  return acc.list
end

function History:Combine(parts, id)
  local out = { id = id, kind = "virtual", dur = 0, src = {}, en = {}, complete = {}, n = #parts, sp = { me = {}, top = {} } }
  local mine, theirs, enemies = {}, {}, {}
  local othersKept = true
  for _, f in ipairs(parts) do
    out.dur = out.dur + (f.dur or 0)
    for typeKey in pairs(f.complete or {}) do
      out.complete[typeKey] = true
    end
    for k, row in pairs(f.src or {}) do
      local o = out.src[k]
      if not o then
        o = { n = row.n, c = row.c, me = row.me, tot = {}, aps = {} }
        out.src[k] = o
      end
      for t, v in pairs(row.tot or {}) do
        o.tot[t] = (o.tot[t] or 0) + v
      end
      if row.d then
        o.d = { n = ((o.d and o.d.n) or 0) + (row.d.n or 0), t = row.d.t, recap = row.d.recap }
      end
    end
    for _, e in ipairs(f.en or {}) do
      local k = tostring(e.id or e.n)
      local o = enemies[k]
      if not o then
        o = { id = e.id, n = e.n, cls = e.cls, tot = 0 }
        enemies[k] = o
        out.en[#out.en + 1] = o
      end
      o.tot = o.tot + (e.tot or 0)
    end
    for typeKey, list in pairs(f.sp and f.sp.me or {}) do
      mine[typeKey] = mine[typeKey] or { by = {}, list = {} }
      sumSpells(mine[typeKey], list)
    end
    if f.kind ~= "boss" then
      othersKept = false
    end
    for srcKey, byType in pairs(f.sp and f.sp.top or {}) do
      theirs[srcKey] = theirs[srcKey] or {}
      for typeKey, list in pairs(byType) do
        theirs[srcKey][typeKey] = theirs[srcKey][typeKey] or { by = {}, list = {} }
        sumSpells(theirs[srcKey][typeKey], list)
      end
    end
  end
  for _, row in pairs(out.src) do
    for t, v in pairs(row.tot) do
      row.aps[t] = out.dur > 0 and v / out.dur or 0
    end
  end
  for typeKey, acc in pairs(mine) do
    out.sp.me[typeKey] = finishSpells(acc, out.dur)
  end
  if othersKept then
    for srcKey, byType in pairs(theirs) do
      out.sp.top[srcKey] = {}
      for typeKey, acc in pairs(byType) do
        local list = finishSpells(acc, out.dur)
        for i = #list, 6, -1 do list[i] = nil end
        out.sp.top[srcKey][typeKey] = list
      end
    end
  else
    out.othersPartial = true
  end
  return out
end

-- Virtual sessions (§5.3), cached until the stored fights or the run change: rebuilding them on every refresh
-- defeated the painter's record cache (audit, 0.1.6).
History.virtualCache = {}
local function virtual(id, wanted)
  local v = History.visit
  if not v then
    return nil
  end
  local fights = WS.db.fights
  local last = fights[#fights]
  local key = tostring(v.inst) .. ":" .. tostring(v.since) .. ":" .. #fights .. ":" .. tostring(last and last.id)
    .. ":" .. tostring(History.version)
  local c = History.virtualCache[id]
  if c and c.key == key then
    return c.rec
  end
  local parts = {}
  for _, f in ipairs(fights) do
    if History:InRun(f, v) and wanted(f) then
      parts[#parts + 1] = f
    end
  end
  local rec = #parts > 0 and History:Combine(parts, id) or nil
  if rec then
    rec.encName, rec.instName = v.name, v.name
  end
  History.virtualCache[id] = { key = key, rec = rec }
  return rec
end

-- "Bosses only": the bosses of this run.
function History:BossesOfVisit()
  return virtual("bosses", function(f) return f.kind == "boss" end)
end

-- "This dungeon" / "This raid": every fight of this run, bosses and trash.
function History:WholeRun()
  return virtual("run", function(f) return f.kind == "boss" or f.kind == "trash" end)
end

-- The bosses of this run, one by one (oldest first), to look at a single boss.
function History:VisitBosses()
  local out = {}
  local v = History.visit
  if not v then
    return out
  end
  for _, f in ipairs(WS.db.fights) do
    if f.kind == "boss" and History:InRun(f, v) then
      out[#out + 1] = f
    end
  end
  return out
end

-- Past runs (0.3.1), rebuilt from the stored fights: the runs played before this version are listed too. A run is the
-- boss and trash fights of one instance and difficulty in a row. Another one starts in another instance or
-- difficulty, after RUN_GAP without a fight there, or when a boss already killed in it is pulled again (a reset).
-- Open-world fights in between do not cut a run (a trip out to repair). Cached until the stored fights change.
History.runsCache = nil
function History:Runs()
  local fights = WS.db.fights
  local last = fights[#fights]
  local key = #fights .. ":" .. tostring(last and last.id) .. ":" .. tostring(History.version)
  local c = History.runsCache
  if c and c.key == key then
    return c.list
  end
  local list, run = {}, nil
  for _, f in ipairs(fights) do
    if (f.kind == "boss" or f.kind == "trash") and f.inst ~= nil then
      local t = f.t or 0
      local reset = run and f.kind == "boss" and f.enc ~= nil and run.killed[f.enc]
      local otherDiff = run and f.diff ~= nil and run.diff ~= nil and f.diff ~= run.diff
      if not run or run.inst ~= f.inst or otherDiff or t - run.last > History.RUN_GAP or reset then
        run = { inst = f.inst, diff = f.diff, name = f.instName, t = t, last = t, fights = {}, bosses = {}, killed = {},
          key = tostring(f.inst) .. "@" .. tostring(f.id) }
        list[#list + 1] = run
      end
      run.fights[#run.fights + 1] = f
      run.last = math.max(run.last, t + (f.dur or 0))
      run.name = run.name or f.instName
      run.diff = run.diff or f.diff
      if f.kind == "boss" then
        run.bosses[#run.bosses + 1] = f
        if f.ok and f.enc ~= nil then
          run.killed[f.enc] = true
        end
      end
    end
  end
  History.runsCache = { key = key, list = list, records = {} }
  return list
end

-- Finished runs, newest first, without the one you are in ("This dungeon" shows that one).
function History:PastRuns(max)
  local out = {}
  local runs = History:Runs()
  local v = History.visit
  for i = #runs, 1, -1 do
    local r = runs[i]
    local current = false
    for _, f in ipairs(r.fights) do
      if History:InRun(f, v) then
        current = true
        break
      end
    end
    if not current then
      out[#out + 1] = r
      if max and #out >= max then
        break
      end
    end
  end
  return out
end

function History:RunByKey(key)
  for _, r in ipairs(History:Runs()) do
    if r.key == key then
      return r
    end
  end
end

-- A past run added up like "This dungeon" (whole) or "Bosses only" (bosses). The same table until the fights change:
-- the painter caches its rows per record table.
function History:PastRunRecord(key, bossesOnly)
  local r = History:RunByKey(key)
  if not r then
    return nil
  end
  local records = History.runsCache.records
  local ck = key .. (bossesOnly and "#b" or "#a")
  if records[ck] == nil then
    local parts = bossesOnly and r.bosses or r.fights
    local rec = #parts > 0 and History:Combine(parts, bossesOnly and "bosses" or "run") or false
    if rec then
      rec.encName, rec.instName, rec.pastRun, rec.t = r.name, r.name, true, r.t
    end
    records[ck] = rec
  end
  return records[ck] or nil
end

function History:OnInitialize()
  -- the run survives a /reload or a relog (it is checked again on PLAYER_ENTERING_WORLD)
  History.visit = WS.char and WS.char.visit or nil
  -- remember notable targets during combat (fallback for "is this world fight worth keeping?")
  WS:RegisterEvent("PLAYER_TARGET_CHANGED", History, function() noteTarget() end)
  WS:On("COMBAT_STARTED", History, function() noteTarget() end)
  WS:On("FIGHT_SETTLED", History, History.OnFightSettled)
  WS:On("FIGHT_UPDATED", History, History.OnFightUpdated)
  WS:RegisterEvent("PLAYER_ENTERING_WORLD", History, function() History:UpdateVisit() end)
  WS:RegisterEvent("ZONE_CHANGED_NEW_AREA", History, function() History:UpdateVisit() end)
end
