-- Final review of the data pipeline (2026-11-28): what the history keeps, what the chronicle claims, and saved data
-- that must never break the addon.
local WS = NS
local L = WS.L

local function src(key, name, class, me, extra)
  local s = { key = key, guid = key, name = name, class = class, me = me or false, index = 1, total = 0, aps = 0 }
  for k, v in pairs(extra or {}) do s[k] = v end
  return s
end

-- a boss kill: you and Krag, with the interrupts and dispels given
local function bossRec(myKicks, myDispels, kragKicks, kragDispels)
  local parts = { {
    DamageDone = { readable = true, sources = {
      src("me", "Ana Paciente", "ROGUE", true, { total = 6000 }), src("k", "Krag Hierro", "WARRIOR", false, { total = 4000 }) } },
    Interrupts = { readable = true, sources = {
      src("me", "Ana Paciente", "ROGUE", true, { total = myKicks }), src("k", "Krag Hierro", "WARRIOR", false, { total = kragKicks }) } },
    Dispels = { readable = true, sources = {
      src("me", "Ana Paciente", "ROGUE", true, { total = myDispels }), src("k", "Krag Hierro", "WARRIOR", false, { total = kragDispels }) } },
  } }
  return WS.Snapshot.BuildFight({ id = "b", t = 1, dur = 100, kind = "boss", enc = 7, diff = 1, ok = true, level = 60,
    hpmax = 4000, encName = "Boss" }, parts, WS.SpellKeys.Merge)
end

local function tipText(tips, id)
  for _, t in ipairs(tips) do
    if t.id == id then return t.short end
  end
end

test("a healer's kill does not say 'First victory here' every time (healers' wins are not counted)", function()
  local _, sub = WS.Insights.Build({ rec = bossRec(0, 0, 0, 0), records = { wins = 0, healer = true } })
  eq(sub, nil)
  local _, sub2 = WS.Insights.Build({ rec = bossRec(0, 0, 0, 0), records = { wins = 0 } })
  eq(sub2 and sub2.kind, "first", "a damage dealer's first kill still says it")
end)

test("'more than anyone' only when nobody did as many of THAT thing", function()
  local function tip(a, b, c, d)
    return tipText(WS.Insights.Build({ rec = bossRec(a, b, c, d), records = { wins = 1 } }), "C7")
  end
  eq(tip(1, 1, 2, 0), string.format(L.TIP_INTERRUPTS, 1), "1 kick + 1 dispel vs 2 kicks: not the most")
  eq(tip(2, 0, 2, 0), string.format(L.TIP_INTERRUPTS, 2), "a tie is not 'more than anyone'")
  eq(tip(3, 0, 2, 0), string.format(L.TIP_INTERRUPTS_BEST, 3), "strictly more: the most")
  eq(tip(0, 2, 5, 1), string.format(L.TIP_DISPELS_BEST, 2), "dispels compared with dispels")
end)

test("a fight split into two game sessions lists each enemy once", function()
  local function part(total)
    return { EnemyDamageTaken = { readable = true, sources = {
      { name = "Mor'Ladim", creatureID = 522, classification = "elite", total = total } } } }
  end
  local r = WS.Snapshot.BuildFight({ id = "e", t = 1, dur = 60, kind = "world" }, { part(3000), part(1200) },
    WS.SpellKeys.Merge)
  eq(#r.en, 1, "one row")
  eq(r.en[1].tot, 4200, "both sessions added up")
end)

test("damaged spell lists in the saved history are cleaned, not a crash that disables the history", function()
  local db = { fights = {
    { id = "1", src = {}, kind = "trash", sp = { me = "x", top = 3 } },
    { id = "2", src = {}, kind = "trash", sp = { me = { DamageDone = "x", HealingDone = { 1, { total = 5 } } },
      top = { k = "y", j = { DamageDone = { { total = "z" } } } } }, en = { 3, { tot = 9 } } },
  } }
  -- the rest as Store:Init leaves it before validating (defaults merged)
  for k, v in pairs(WS.db) do
    if db[k] == nil then db[k] = (type(v) == "table" and k ~= "settings") and {} or v end
  end
  local okValidate = pcall(WS.Store.Validate, db)
  ok(okValidate, "validation survives")
  eq(type(db.fights[1].sp.me), "nil", "a string list is dropped")
  eq(db.fights[2].sp.me.DamageDone, nil)
  eq(#db.fights[2].sp.me.HealingDone, 1, "only the good spell stays")
  eq(db.fights[2].sp.top.k, nil)
  eq(#db.fights[2].sp.top.j.DamageDone, 0)
  eq(#db.fights[2].en, 1)
  local saved = WS.db
  WS.db = db
  local okPrune = pcall(WS.Store.Prune, WS.Store)
  WS.db = saved
  ok(okPrune, "pruning works on it")
end)

test("notable open-world fights keep their spells after a long dungeon, and have their own pool", function()
  local saved = WS.db
  local db = { fights = {}, runs = {} }
  local function f(kind, i)
    return { id = kind .. i, kind = kind, t = i, src = {}, sp = { me = { DamageDone = { { total = 1 } } } } }
  end
  table.insert(db.fights, f("world", 0)) -- an elite, then a whole dungeon of trash and a few battlegrounds
  table.insert(db.fights, f("boss", 0))
  for i = 1, 60 do table.insert(db.fights, f("trash", i)) end
  for i = 1, 5 do table.insert(db.fights, f("pvp", i)) end
  WS.db = db
  WS.Store:Prune()
  WS.db = saved
  eq(db.fights[1].kind, "world")
  ok(next(db.fights[1].sp.me), "the elite still has your spells")
  ok(next(db.fights[#db.fights].sp.me), "the newest trash too")
  ok(not next(db.fights[3].sp.me), "older trash keeps totals only")
  local db2 = { fights = {}, runs = {} }
  table.insert(db2.fights, f("boss", 0))
  for i = 1, WS.Store.MAX_WORLD + 10 do table.insert(db2.fights, f("world", i)) end
  WS.db = db2
  WS.Store:Prune()
  WS.db = saved
  eq(db2.fights[1].kind, "boss", "world fights never push a boss out")
  eq(#db2.fights, WS.Store.MAX_WORLD + 1)
end)

-- "Attempt N": wipes since the last kill, in the run (saved with it)
local function enter()
  SIM.instance = { inside = true, kind = "party", id = 36, name = "The Deadmines", difficulty = 1 }
  SIM.Fire("PLAYER_ENTERING_WORLD", false, false)
  SIM.Advance(1)
end

local function pull(kill)
  SIM.EnterCombat()
  SIM.Fire("ENCOUNTER_START", 1001, "Rhahk'Zor", 1, 5)
  local s = SIM.NewSession("Rhahk'Zor")
  SIM.SetSource(s, "DamageDone", { name = "La Sombra", guid = "Player-1000-0000A001", class = "WARLOCK", me = true,
    total = 900, aps = 30, spells = { { id = 686, total = 900 } } })
  SIM.Update(s)
  SIM.Advance(20)
  SIM.Fire("ENCOUNTER_END", 1001, "Rhahk'Zor", 1, 5, kill and 1 or 0,
    { { creatureID = 644, creatureName = "Rhahk'Zor", remainingHealthPercent = kill and 0 or 30 } })
  SIM.CloseSession(s)
  SIM.LeaveCombat()
  for _ = 1, 40 do SIM.Advance(0.3) end
  return DPSChronicleDB.fights[#DPSChronicleDB.fights]
end

test("'Attempt N' counts the wipes since the last kill, and survives a /reload", function()
  enter()
  eq(pull(false).att, 1, "first wipe")
  eq(pull(false).att, 2, "second wipe")
  -- a /reload: memory goes, the run comes back from the saved variables
  WS.History.visit = nil
  WS.History.visit = DPSChronicleCharDB.visit
  eq(pull(false).att, 3, "the count survives the /reload")
  pull(true)
  -- the instance is reset and you come back: a new run
  SIM.instance = { inside = false, kind = "none" }
  SIM.Fire("PLAYER_ENTERING_WORLD", false, false)
  SIM.Advance(60)
  enter()
  eq(pull(false).att, 1, "after a kill the count starts again")
end)
