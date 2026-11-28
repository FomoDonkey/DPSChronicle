-- From game reads to DPS Chronicle's own model (docs/PROMPT_MAESTRO.md §4.4, §9.3). PURE: the caller injects `read`
-- (WS.Secret.read in the game) and `spellName`; nothing here touches the game API.
local _, WS = ...
local Snapshot = {}
WS.Snapshot = Snapshot

local function num(read, v)
  v = read(v)
  if type(v) ~= "number" or v ~= v then
    return nil
  end
  return v
end

-- A key that is stable across meter types: GUID, else name|class, else nil (the row cannot be merged).
function Snapshot.SourceKey(src)
  if type(src.guid) == "string" and src.guid ~= "" then
    return src.guid
  end
  if type(src.name) == "string" and src.name ~= "" then
    return src.name .. "|" .. (src.class or "")
  end
  if src.creatureID then
    return "npc:" .. src.creatureID
  end
  return nil
end

-- Raw DamageMeterCombatSession -> { total, max, dur, sources = {...}, namesHidden, readable }
-- readable = false when the amounts were still secret (the chunk must be retried).
function Snapshot.ReadSession(raw, read)
  if type(raw) ~= "table" then
    return nil
  end
  local total = num(read, raw.totalAmount)
  if total == nil then
    return { readable = false }
  end
  local out = { readable = true, total = total, max = num(read, raw.maxAmount) or 0,
    dur = num(read, raw.durationSeconds), sources = {}, namesHidden = false }
  local list = read(raw.combatSources)
  if type(list) ~= "table" then
    return out
  end
  for i, s in ipairs(list) do
    if type(s) == "table" then
      local name, guid = read(s.name), read(s.sourceGUID)
      if name == nil or guid == nil then
        out.namesHidden = true
      end
      local src = {
        index = i, name = type(name) == "string" and name or nil, guid = type(guid) == "string" and guid or nil,
        class = read(s.classFilename), me = read(s.isLocalPlayer) == true, recap = num(read, s.deathRecapID) or 0,
        deathTime = num(read, s.deathTimeSeconds), classification = read(s.classification),
        creatureID = num(read, s.sourceCreatureID), total = num(read, s.totalAmount) or 0,
        aps = num(read, s.amountPerSecond) or 0, enemy = num(read, s.sourceDisplayType) == 2,
      }
      src.key = Snapshot.SourceKey(src)
      out.sources[#out.sources + 1] = src
    end
  end
  return out
end

-- Raw DamageMeterCombatSessionSource -> { total, spells = { {id, name, total, aps, pet, overkill, avoid, deadly, other} } }
function Snapshot.ReadSource(raw, read, spellName)
  if type(raw) ~= "table" then
    return nil
  end
  local total = num(read, raw.totalAmount)
  if total == nil then
    return { readable = false }
  end
  local out = { readable = true, total = total, spells = {} }
  local list = read(raw.combatSpells)
  if type(list) ~= "table" then
    return out
  end
  for _, sp in ipairs(list) do
    if type(sp) == "table" then
      local id = num(read, sp.spellID)
      local details = read(sp.combatSpellDetails)
      local pet = read(sp.creatureName)
      out.spells[#out.spells + 1] = {
        id = id, name = id and spellName and spellName(id) or nil, total = num(read, sp.totalAmount) or 0,
        aps = num(read, sp.amountPerSecond) or 0, pet = (type(pet) == "string" and pet ~= "") and pet or nil,
        overkill = num(read, sp.overkillAmount) or 0, avoid = read(sp.isAvoidable) == true,
        deadly = read(sp.isDeadly) == true,
        other = type(details) == "table" and read(details.unitName) or nil,
      }
    end
  end
  return out
end

-- Death recap events -> { cause = {spellID, spellName, source, amount}, win5 = {total, avoidable} } (local player only)
function Snapshot.ReadRecap(events, read)
  if type(events) ~= "table" or #events == 0 then
    return nil
  end
  local last = events[1] -- Blizzard lists the killing blow first
  local lastT
  local out = { cause = nil, win5 = nil }
  for _, ev in ipairs(events) do
    if type(ev) == "table" then
      local t = num(read, ev.timestamp)
      if t and (not lastT or t > lastT) then
        lastT = t
        last = ev
      end
    end
  end
  if type(last) == "table" then
    out.cause = { spellID = num(read, last.spellId), name = read(last.spellName), source = read(last.sourceName),
      amount = num(read, last.amount), environmental = read(last.environmentalType) }
  end
  if lastT then
    local total, avoid = 0, 0
    for _, ev in ipairs(events) do
      local t = type(ev) == "table" and num(read, ev.timestamp)
      if t and lastT - t <= 5 then
        local amount = num(read, ev.amount) or 0
        total = total + amount
        if read(ev.avoidable) == true then
          avoid = avoid + amount
        end
      end
    end
    out.win5 = { total = total, avoidable = avoid }
  end
  return out
end

-- Builds the stored fight from its sessions' captured parts.
-- meta: { id, t, dur, kind, inst, instName, enc, encName, diff, ok, bossHP, level, hpmax, att }
-- parts: array of per-session captures: { [typeKey] = ReadSession result, mySpells = { [typeKey] = ReadSource }, myRecap,
--   others = { [srcKey] = { DamageDone = ReadSource, HealingDone = ReadSource } } }
function Snapshot.BuildFight(meta, parts, merge)
  local rec = {
    id = meta.id, t = meta.t, dur = meta.dur, kind = meta.kind, inst = meta.inst, instName = meta.instName,
    enc = meta.enc, encName = meta.encName, diff = meta.diff, ok = meta.ok, bossHP = meta.bossHP, lvl = meta.level,
    grp = meta.grp,
    hpmax = meta.hpmax, att = meta.att, src = {}, order = {}, en = {}, sp = { me = {}, top = {} }, namesHidden = false,
    complete = {},
  }
  local enemyRows = {}
  local function addSource(typeKey, s)
    local k = s.key or ("?" .. typeKey .. ":" .. s.index .. ":" .. (s.class or ""))
    local row = rec.src[k]
    if not row then
      -- compact: the key already is the GUID, and per-second values are total / duration (SavedVariables size)
      row = { n = s.name, c = s.class, me = s.me or nil, tot = {} }
      rec.src[k] = row
    end
    row.n = row.n or s.name
    row.tot[typeKey] = (row.tot[typeKey] or 0) + (s.total or 0)
    if typeKey == "Deaths" and (s.recap or 0) > 0 then
      row.d = row.d or {}
      row.d.n = (row.d.n or 0) + 1
      row.d.t = s.deathTime
      row.d.recap = s.recap
    end
  end
  for _, part in ipairs(parts) do
    for typeKey, sess in pairs(part) do
      if type(sess) == "table" and sess.sources and typeKey ~= "EnemyDamageTaken" then
        rec.complete[typeKey] = true
        if sess.namesHidden then
          rec.namesHidden = true
        end
        for _, s in ipairs(sess.sources) do
          addSource(typeKey, s)
        end
      elseif typeKey == "EnemyDamageTaken" and type(sess) == "table" and sess.sources then
        rec.complete.EnemyDamageTaken = true
        for _, s in ipairs(sess.sources) do
          -- one row per enemy: a fight split into two game sessions listed the same enemy twice (review)
          local k = tostring(s.creatureID or s.name)
          local e = enemyRows[k]
          if e then
            e.tot = (e.tot or 0) + (s.total or 0)
          else
            e = { id = s.creatureID, n = s.name, cls = s.classification, tot = s.total }
            enemyRows[k] = e
            rec.en[#rec.en + 1] = e
          end
        end
      end
    end
    for typeKey, source in pairs(part.mySpells or {}) do
      if type(source) == "table" and source.spells then
        local list = rec.sp.me[typeKey] or {}
        for _, sp in ipairs(source.spells) do
          list[#list + 1] = sp
        end
        rec.sp.me[typeKey] = list
      end
    end
    for srcKey, byType in pairs(part.others or {}) do
      rec.sp.top[srcKey] = rec.sp.top[srcKey] or {}
      for typeKey, source in pairs(byType) do
        if type(source) == "table" and source.spells then
          local list = rec.sp.top[srcKey][typeKey] or {}
          for _, sp in ipairs(source.spells) do
            list[#list + 1] = sp
          end
          rec.sp.top[srcKey][typeKey] = list
        end
      end
    end
    if part.myRecap then
      rec.myRecap = part.myRecap
    end
  end
  -- merge ranks/pets and keep the top 5 for other players (§9.3)
  -- the attacker ("other unit") splits rows only for damage TAKEN: for damage or healing done the field is not
  -- verified in the real client and could be a target, which would list your spells once per target
  local BY_ATTACKER = { DamageTaken = true, AvoidableDamageTaken = true }
  for typeKey, list in pairs(rec.sp.me) do
    rec.sp.me[typeKey] = merge(list, BY_ATTACKER[typeKey])
  end
  for srcKey, byType in pairs(rec.sp.top) do
    for typeKey, list in pairs(byType) do
      local merged = merge(list, BY_ATTACKER[typeKey])
      for i = #merged, 6, -1 do
        merged[i] = nil
      end
      byType[typeKey] = merged
    end
  end
  rec.order = nil -- nothing reads it (rows are sorted on demand by Snapshot.Rows)
  return rec
end

-- Helpers for logic and UI -----------------------------------------------------------------------------------------------
function Snapshot.Me(rec)
  for k, row in pairs(rec.src or {}) do
    if row.me then
      return row, k
    end
  end
end

function Snapshot.Total(rec, typeKey)
  local total = 0
  for _, row in pairs(rec.src or {}) do
    total = total + (row.tot[typeKey] or 0)
  end
  return total
end

-- Rows for one metric, sorted desc (deaths by time). Each row: { key, name, class, me, value, aps }
function Snapshot.Rows(rec, typeKey)
  local rows = {}
  if typeKey == "EnemyDamageTaken" then
    for i, e in ipairs(rec.en or {}) do
      rows[#rows + 1] = { key = "npc:" .. tostring(e.id or i), name = e.n, class = nil, enemy = true,
        classification = e.cls, value = e.tot or 0, aps = (rec.dur and rec.dur > 0) and (e.tot or 0) / rec.dur or 0 }
    end
  else
    for k, row in pairs(rec.src or {}) do
      local v = row.tot[typeKey]
      if v and (v > 0 or typeKey == "Deaths") and (typeKey ~= "Deaths" or row.d) then
        rows[#rows + 1] = { key = k, name = row.n, class = row.c, me = row.me, value = v,
          aps = (rec.dur and rec.dur > 0) and v / rec.dur or 0, death = row.d }
      end
    end
  end
  if typeKey == "Deaths" then
    table.sort(rows, function(a, b)
      return ((a.death and a.death.t) or 0) < ((b.death and b.death.t) or 0)
    end)
  else
    table.sort(rows, function(a, b)
      if a.value == b.value then
        return tostring(a.key) < tostring(b.key)
      end
      return a.value > b.value
    end)
  end
  return rows
end
