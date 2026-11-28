-- What the history keeps (user request, 2026-11-28): dungeons, raids, battlegrounds always; in the open world only
-- training dummies, elites, rares and world bosses (setting saveWorld). Any fight still shows in the meter.
local WS = NS
local ME = { name = "La Sombra", guid = "Player-1000-0000A001", class = "WARLOCK", me = true }

local function fight(enemy, cls, opts)
  opts = opts or {}
  local before = #DPSChronicleDB.fights
  if opts.target then
    SIM.units.target = { name = enemy, guid = "Creature-0-1", class = "WARRIOR", classification = opts.target }
  end
  SIM.EnterCombat()
  local s = SIM.NewSession(enemy)
  SIM.SetSource(s, "DamageDone", { name = ME.name, guid = ME.guid, class = ME.class, me = true, total = 1200, aps = 40,
    spells = { { id = 686, total = 1200 } } })
  if not opts.noEnemyList then
    SIM.SetSource(s, "EnemyDamageTaken", { name = enemy, guid = "Creature-0-1", creatureID = 1765, classification = cls,
      total = 1200 })
  end
  SIM.Update(s)
  SIM.Advance(1)
  if opts.target then SIM.Fire("PLAYER_TARGET_CHANGED") end
  SIM.Advance(1)
  SIM.CloseSession(s)
  SIM.LeaveCombat()
  for _ = 1, 40 do SIM.Advance(0.3) end
  SIM.units.target = nil
  return #DPSChronicleDB.fights - before
end

local function world() SIM.instance = { inside = false, kind = "none" } SIM.Fire("PLAYER_ENTERING_WORLD", false, false) SIM.Advance(1) end

test("open world: a quest mob is shown but not kept in the history", function()
  world()
  eq(fight("Colmillovil Nocturno", "normal"), 0, "not saved")
  local rec = WS.History:LastShown()
  ok(rec and rec.encName == "Colmillovil Nocturno", "but it is the fight the meter and the pill show")
  WS.Live:Refresh()
  ok(WS.Pill.frame.value:GetText() ~= "-", "the pill shows its DPS")
end)

test("open world: elites, rares, world bosses and training dummies are kept", function()
  world()
  eq(fight("Mor'Ladim", "elite"), 1, "elite")
  local en = DPSChronicleDB.fights[#DPSChronicleDB.fights].en
  ok(en and en[1] and en[1].cls == "elite", "the stored elite keeps its enemy list (Damage to enemies in the history)")
  eq(fight("Cazador raro", "rare"), 1, "rare")
  eq(fight("Mu\195\177eco de entrenamiento", "normal"), 1, "training dummy (Spanish name)")
  eq(fight("Training Dummy", "normal"), 1, "training dummy (English name)")
end)

test("open world: a notable target in combat is enough when the game gives no enemy list", function()
  world()
  eq(fight("Ogro guerrero", "normal", { noEnemyList = true, target = "elite" }), 1)
  eq(fight("Lobo", "normal", { noEnemyList = true, target = "normal" }), 0)
end)

test("dungeons (trash too) and battlegrounds are always kept", function()
  SIM.instance = { inside = true, kind = "party", id = 36, name = "The Deadmines", difficulty = 1 }
  SIM.Fire("PLAYER_ENTERING_WORLD", false, false); SIM.Advance(1)
  eq(fight("Defias Pirate", "normal"), 1, "dungeon trash")
  SIM.instance = { inside = true, kind = "pvp", id = 489, name = "Warsong Gulch", difficulty = 0 }
  SIM.Fire("PLAYER_ENTERING_WORLD", false, false); SIM.Advance(1)
  eq(fight("Horde Player", "normal"), 1, "battleground")
  world()
end)

test("the setting: all keeps every world fight, none keeps no world fight", function()
  world()
  WS.settings.saveWorld = "all"
  eq(fight("Colmillovil Nocturno", "normal"), 1, "all")
  WS.settings.saveWorld = "none"
  eq(fight("Mor'Ladim", "elite"), 0, "none")
  WS.settings.saveWorld = "notable"
end)

test("a saved world fight keeps the other players' top spells (their breakdown was empty)", function()
  world()
  SIM.group = { "party1" }
  SIM.EnterCombat()
  local s = SIM.NewSession("Eliza")
  SIM.SetSource(s, "DamageDone", { name = ME.name, guid = ME.guid, class = ME.class, me = true, total = 900, aps = 30,
    spells = { { id = 686, total = 900 } } })
  SIM.SetSource(s, "DamageDone", { name = "Aldric Varen", guid = "Player-1000-0000A003", class = "PALADIN", total = 6800,
    aps = 100, spells = { { id = 35395, total = 5000 }, { id = 6603, total = 1800 } } })
  SIM.SetSource(s, "EnemyDamageTaken", { name = "Eliza", guid = "Creature-0-2", creatureID = 314, classification = "elite", total = 7700 })
  SIM.Update(s); SIM.Advance(1); SIM.CloseSession(s); SIM.LeaveCombat()
  for _ = 1, 40 do SIM.Advance(0.3) end
  SIM.group = {}
  local rec = DPSChronicleDB.fights[#DPSChronicleDB.fights]
  eq(rec.encName, "Eliza")
  local top = rec.sp.top["Player-1000-0000A003"]
  ok(top and top.DamageDone and #top.DamageDone >= 1, "the paladin's spells are kept")
end)

test("'your last fight' skips the 0-second blips (the pill showed '- DPS')", function()
  world()
  WS.settings.saveWorld = "all"
  fight("Mor'Ladim", "elite")
  local good = WS.History:LastShown()
  -- a session the game opens when a mob just touches you: no duration
  SIM.EnterCombat()
  local s = SIM.NewSession("Eliza")
  SIM.SetSource(s, "DamageDone", { name = ME.name, guid = ME.guid, class = ME.class, me = true, total = 3, aps = 0,
    spells = { { id = 686, total = 3 } } })
  SIM.Update(s); SIM.CloseSession(s); SIM.LeaveCombat()
  for _ = 1, 40 do SIM.Advance(0.3) end
  WS.settings.saveWorld = "notable"
  local shown = WS.History:LastShown()
  ok(shown and (shown.dur or 0) >= 1, "a real fight is shown, not the blip")
end)

test("an empty tab says so, it does not claim the history is empty", function()
  local HP = WS.HistoryPanel
  ok(#DPSChronicleDB.fights > 0)
  HP:Open()
  HP:SetTab("raid")
  eq(HP.frame.empty:GetText(), WS.L.HISTORY_EMPTY_TAB)
  HP:SetTab("all")
  HP.frame:Hide()
end)
