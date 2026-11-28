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
  History.bossCacheKey, History.bossCache = nil, nil
  History.version = (History.version or 0) + 1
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
    -- the enemy list stays for world fights ("Damage to enemies" was empty in the history for an elite); only the
    -- many trash and PvP fights drop it
    if rec.kind ~= "world" then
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

-- Instance visits (for "Solo jefes") ------------------------------------------------------------------------------------
function History:UpdateVisit()
  local inside, kind, instID, name = API.Instance()
  if inside and (kind == "party" or kind == "raid") then
    if not History.visit or History.visit.inst ~= instID then
      History.visit = { inst = instID, name = name, since = time and time() or 0 }
      WS:Fire("VISIT_CHANGED", History.visit)
    end
  end
end

-- Virtual session "Solo jefes": sum of stored boss fights of the current visit (§5.3). Returns a record-like table.
-- Cached until the stored fights or the visit change: it was rebuilt (a scan of every stored fight and a new table)
-- on every refresh, so the painter's record cache never hit (audit, 0.1.6).
History.bossCacheKey = nil
function History:BossesOfVisit()
  local v = History.visit
  if not v then
    return nil
  end
  local fights = WS.db.fights
  local last = fights[#fights]
  local key = tostring(v.inst) .. ":" .. tostring(v.since) .. ":" .. #fights .. ":" .. tostring(last and last.id)
    .. ":" .. tostring(History.version)
  if History.bossCacheKey == key then
    return History.bossCache
  end
  History.bossCacheKey = key
  History.bossCache = History:BuildBossesOfVisit(v)
  return History.bossCache
end

function History:BuildBossesOfVisit(v)
  local parts = {}
  for _, f in ipairs(WS.db.fights) do
    if f.kind == "boss" and f.inst == v.inst and (f.t or 0) >= v.since then
      parts[#parts + 1] = f
    end
  end
  if #parts == 0 then
    return nil
  end
  local out = { id = "bosses", kind = "virtual", dur = 0, src = {}, order = {}, en = {}, complete = {}, n = #parts }
  for _, f in ipairs(parts) do
    out.dur = out.dur + (f.dur or 0)
    for typeKey in pairs(f.complete or {}) do
      out.complete[typeKey] = true
    end
    for k, row in pairs(f.src) do
      local o = out.src[k]
      if not o then
        o = { n = row.n, c = row.c, me = row.me, tot = {}, aps = {} }
        out.src[k] = o
      end
      for t, v in pairs(row.tot) do
        o.tot[t] = (o.tot[t] or 0) + v
      end
      if row.d then
        o.d = { n = ((o.d and o.d.n) or 0) + (row.d.n or 0), t = row.d.t, recap = row.d.recap }
      end
    end
  end
  for k, row in pairs(out.src) do
    for t, v in pairs(row.tot) do
      row.aps[t] = out.dur > 0 and v / out.dur or 0
    end
  end
  return out
end

function History:OnInitialize()
  -- remember notable targets during combat (fallback for "is this world fight worth keeping?")
  WS:RegisterEvent("PLAYER_TARGET_CHANGED", History, function() noteTarget() end)
  WS:On("COMBAT_STARTED", History, function() noteTarget() end)
  WS:On("FIGHT_SETTLED", History, History.OnFightSettled)
  WS:On("FIGHT_UPDATED", History, History.OnFightUpdated)
  WS:RegisterEvent("PLAYER_ENTERING_WORLD", History, function() History:UpdateVisit() end)
  WS:RegisterEvent("ZONE_CHANGED_NEW_AREA", History, function() History:UpdateVisit() end)
end
