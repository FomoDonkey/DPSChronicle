-- Dungeon and raid runs (user request, 2026-11-28): "This dungeon" adds up every fight of the run (bosses and trash);
-- "Bosses only" adds up its bosses. A run survives a /reload and a run back from the graveyard; a new one starts in
-- another instance or difficulty, after 30 minutes outside, or when a boss already killed in this run is pulled again
-- (the instance was reset). Before 0.3.0 the run lived in memory only and two runs of the same dungeon were added.
local WS = NS
local L = WS.L
local H = WS.History
local ME = { name = "La Sombra", guid = "Player-1000-0000A001", class = "WARLOCK" }
local ALLY = { name = "Bruno Albaluz", guid = "Player-1000-0000A002", class = "PRIEST" }
local DEADMINES = { inside = true, kind = "party", id = 36, name = "The Deadmines", difficulty = 1 }

local function enter(inst)
  SIM.instance = inst
  SIM.Fire("PLAYER_ENTERING_WORLD", false, false)
  SIM.Advance(1)
end

local function leave()
  SIM.instance = { inside = false, kind = "none" }
  SIM.Fire("PLAYER_ENTERING_WORLD", false, false)
  SIM.Advance(1)
end

-- one fight: you (with spells), an ally (with spells only on bosses) and one enemy
local function fight(enemy, mine, boss)
  local before = #DPSChronicleDB.fights
  SIM.group = { "party1" }
  SIM.EnterCombat()
  if boss then SIM.Fire("ENCOUNTER_START", boss.id, enemy, 1, 5) end
  local s = SIM.NewSession(enemy)
  SIM.SetSource(s, "DamageDone", { name = ME.name, guid = ME.guid, class = ME.class, me = true, total = mine,
    aps = mine / 20, spells = { { id = 686, total = mine * 0.75 }, { id = 172, total = mine * 0.25 } } })
  SIM.SetSource(s, "DamageDone", { name = ALLY.name, guid = ALLY.guid, class = ALLY.class, total = 100, aps = 5,
    spells = boss and { { id = 585, total = 100 } } or nil })
  SIM.SetSource(s, "EnemyDamageTaken", { name = enemy, guid = "Creature-0-" .. enemy, creatureID = #enemy,
    classification = boss and "elite" or "normal", total = mine + 100 })
  SIM.Update(s)
  SIM.Advance(20)
  if boss then
    SIM.Fire("ENCOUNTER_END", boss.id, enemy, 1, 5, boss.kill and 1 or 0,
      { { creatureID = boss.id, creatureName = enemy, remainingHealthPercent = boss.kill and 0 or 40 } })
  end
  SIM.CloseSession(s)
  SIM.LeaveCombat()
  for _ = 1, 40 do SIM.Advance(0.3) end
  SIM.group = {}
  return #DPSChronicleDB.fights - before
end

local function myTotal(rec)
  for _, row in pairs(rec and rec.src or {}) do
    if row.me then return row.tot.DamageDone or 0 end
  end
  return 0
end

local function spellSum(list)
  local t = 0
  for _, sp in ipairs(list or {}) do t = t + (sp.total or 0) end
  return t
end

local win = WS.Meter.windows[1]
WS.Meter.forceShown = true
WS.Meter:UpdateVisibility()

test("the game's instance ID reaches the addon (it was always nil: only five values were passed on)", function()
  enter(DEADMINES)
  local inside, kind, id, name, diff = WS.API.Instance()
  ok(inside, "inside")
  eq(kind, "party")
  eq(id, 36, "the eighth value of GetInstanceInfo")
  eq(name, "The Deadmines")
  eq(diff, 1)
  eq(H.visit.inst, 36, "the run knows its dungeon")
  local function many() return 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 end
  eq(select("#", WS.API.Call(many)), 10, "every value comes back")
  ok(not H:InRun({ t = 9e9 }, { since = 0 }), "an unknown dungeon never matches every fight")
end)

test("This dungeon adds up every fight of the run; Bosses only adds up its bosses", function()
  enter(DEADMINES)
  eq(fight("Defias Pirate", 1000), 1, "trash kept")
  eq(fight("Rhahk'Zor", 3000, { id = 1001, kill = true }), 1, "boss kept")
  eq(fight("Defias Miner", 500), 1, "more trash")
  local run, bosses = H:WholeRun(), H:BossesOfVisit()
  eq(run and run.n, 3, "three fights in the run")
  eq(myTotal(run), 4500, "your damage in the whole run")
  eq(bosses and bosses.n, 1, "one boss")
  eq(myTotal(bosses), 3000, "your damage on bosses")
  eq(run.encName, "The Deadmines", "the run is named after the dungeon")
  eq(#run.en, 3, "Damage to enemies lists the trash too")
  eq(DPSChronicleDB.fights[#DPSChronicleDB.fights].inst, 36, "each stored fight knows its dungeon")
end)

test("both views have your spells, adding up to your damage (the bosses breakdown was empty)", function()
  local run, bosses = H:WholeRun(), H:BossesOfVisit()
  eq(spellSum(run.sp.me.DamageDone), 4500, "your spells over the whole run")
  eq(spellSum(bosses.sp.me.DamageDone), 3000, "your spells on bosses")
  eq(#run.sp.me.DamageDone, 2, "one row per spell, not one per fight")
end)

test("the meter shows the run, and the session menu names it", function()
  win.cfg.metric = "DamageDone"
  win.cfg.session = "run"
  WS.Live:Refresh()
  eq(WS.Meter:SessionLabel("run"), L.SESSION_RUN_DUNGEON)
  local mine
  for _, row in ipairs(win.rows) do
    if row:IsShown() and row.source and row.source.me then mine = row end
  end
  ok(mine, "your row is drawn")
  WS.Meter:RowClicked(win, mine, "LeftButton")
  ok(WS.Breakdown:IsShown() and WS.Breakdown.rows[1]:IsShown(), "your breakdown of the run has spells")
  WS.Breakdown:Close()
end)

test("in a whole run, another player's breakdown says why it has no spells (trash keeps only yours)", function()
  win.cfg.session = "run"
  WS.Live:Refresh()
  local ally
  for _, row in ipairs(win.rows) do
    if row:IsShown() and row.source and row.source.key == ALLY.guid then ally = row end
  end
  ok(ally, "the ally's row is drawn")
  WS.Meter:RowClicked(win, ally, "LeftButton")
  eq(WS.Breakdown.frame.empty:GetText(), L.BD_NONE_OTHER_RUN)
  ok(not WS.Breakdown.rows[1]:IsShown(), "no partial list")
  WS.Breakdown:Close()
  win.cfg.session = "bosses"
  WS.Live:Refresh()
  for _, row in ipairs(win.rows) do
    if row:IsShown() and row.source and row.source.key == ALLY.guid then ally = row end
  end
  WS.Meter:RowClicked(win, ally, "LeftButton")
  ok(WS.Breakdown.rows[1]:IsShown(), "on bosses every fight kept their spells: the list is shown")
  WS.Breakdown:Close()
end)

test("the run is saved for a /reload and a run back from the graveyard keeps it", function()
  local since = H.visit.since
  ok(DPSChronicleCharDB.visit == H.visit, "saved with the character")
  -- what OnInitialize does after a /reload: the run comes back from the saved variables
  H.visit = nil
  H.visit = DPSChronicleCharDB.visit
  SIM.Fire("PLAYER_ENTERING_WORLD", false, true)
  SIM.Advance(1)
  eq(H.visit.since, since, "same run after the reload")
  leave()
  ok(H.visit.left, "you left (a ghost outside)")
  SIM.epochTime = SIM.epochTime + 3 * 60
  enter(DEADMINES)
  eq(H.visit.since, since, "same run after running back")
  eq(fight("Sneed", 2000, { id = 1002, kill = true }), 1)
  eq(H:BossesOfVisit().n, 2, "both bosses of the run")
end)

test("a wipe does not start a new run; the kill afterwards adds up", function()
  local since = H.visit.since
  fight("Gilnid", 800, { id = 1003, kill = false })
  fight("Gilnid", 1200, { id = 1003, kill = true })
  eq(H.visit.since, since, "same run")
  eq(H:BossesOfVisit().n, 4, "both attempts count as boss fights of the run")
end)

test("the same dungeon again (reset): a killed boss pulled again starts a new run from when you came in", function()
  leave()
  SIM.epochTime = SIM.epochTime + 60
  enter(DEADMINES)
  local entered = H.visit.entered
  fight("Defias Pirate", 700)
  fight("Rhahk'Zor", 2500, { id = 1001, kill = true })
  eq(H.visit.since, entered, "the new run starts when you came in")
  local run, bosses = H:WholeRun(), H:BossesOfVisit()
  eq(run.n, 2, "the trash after coming in and the boss")
  eq(myTotal(run), 3200)
  eq(bosses.n, 1, "only this run's boss")
  eq(myTotal(bosses), 2500)
end)

test("more than 30 minutes outside, another dungeon or another difficulty start a new run", function()
  local since = H.visit.since
  leave()
  SIM.epochTime = SIM.epochTime + 31 * 60
  enter(DEADMINES)
  ok(H.visit.since > since, "a new run after a long break")
  eq(H:WholeRun(), nil, "nothing in it yet")
  since = H.visit.since
  SIM.epochTime = SIM.epochTime + 5
  enter({ inside = true, kind = "party", id = 48, name = "Blackfathom Deeps", difficulty = 1 })
  ok(H.visit.inst == 48 and H.visit.since > since, "another dungeon")
  eq(H:BossesOfVisit(), nil, "the Deadmines bosses are not added to it")
  since = H.visit.since
  SIM.epochTime = SIM.epochTime + 5
  enter({ inside = true, kind = "party", id = 48, name = "Blackfathom Deeps", difficulty = 2 })
  ok(H.visit.since > since, "another difficulty")
  enter({ inside = true, kind = "raid", id = 409, name = "Molten Core", difficulty = 9 })
  eq(WS.Meter:SessionLabel("run"), L.SESSION_RUN_RAID, "in a raid it says This raid")
end)

test("a long run keeps your spells in every fight (older trash used to lose them)", function()
  enter(DEADMINES)
  for i = 1, 35 do
    fight("Defias Thug " .. i, 100)
  end
  local run = H:WholeRun()
  eq(run.n, 35)
  eq(spellSum(run.sp.me.DamageDone), 3500, "no fight of the run lost your spells")
end)

test("a damaged saved run is dropped, not a crash", function()
  for _, bad in ipairs({ "x", { inst = "36", since = 1, entered = 1 }, { inst = 36, since = 1, entered = 1, killed = 3 } }) do
    local char = { positions = {}, epoch = 1, pending = {}, visit = bad }
    WS.Store.ValidateChar(char)
    eq(char.visit, nil)
  end
  local char = { positions = {}, epoch = 1, pending = {}, visit = { inst = 36, since = 5, entered = 6, killed = {} } }
  WS.Store.ValidateChar(char)
  ok(char.visit, "a good one stays")
end)

win.cfg.session = "current"
WS.Meter.forceShown = false
WS.Meter:UpdateVisibility()
leave()
