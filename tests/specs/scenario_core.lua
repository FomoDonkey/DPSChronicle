-- Full addon against the simulated client with poisoned secrets (§4.3, §4.4, §12).
local WS = NS
WS.settings.saveWorld = "all" -- these scenarios test the capture, not what the history keeps

local ME = { name = "Ana Paciente", guid = "Player-1-0001", class = "ROGUE", me = true }
local function src(base, total, extra)
  local s = {}
  for k, v in pairs(base) do s[k] = v end
  s.total, s.aps = total, total / 20
  for k, v in pairs(extra or {}) do s[k] = v end
  return s
end
local KRAG = { name = "Krag Hierro", guid = "Player-1-0002", class = "WARRIOR" }

local function fight(name, total, opts)
  opts = opts or {}
  local s = SIM.NewSession(name, opts.id)
  SIM.SetSource(s, "DamageDone", src(ME, total, { spells = { { id = 1752, total = total * 0.6 }, { id = 1753, total = total * 0.4 } } }))
  SIM.SetSource(s, "DamageDone", src(KRAG, total * 0.8))
  SIM.SetSource(s, "HealingDone", src(ME, 0))
  return s
end

local function chip()
  return (WS.State:ChipCurrent())
end

test("addon loads: window, state, no errors", function()
  ok(WS.Meter.windows[1], "a meter window exists")
  ok(WS.State.R == true)
  eq(chip(), "EMPTY")
end)

test("solo fight: LIVE with secrets drawn by the sink, then FINAL and stored", function()
  SIM.EnterCombat()
  local s = fight("Training Dummy", 20000)
  SIM.Update(s)
  SIM.Advance(0.5)
  eq(chip(), "LIVE")
  WS.Meter.forceShown = true
  WS.Meter:UpdateVisibility()
  WS.Live:Refresh()
  local row = WS.Meter.windows[1].rows[1]
  ok(row:IsShown(), "a row is drawn in combat")
  ok(SIM.isSecret(row.value._text), "the value text is the game's secret string")
  ok(SIM.isSecret(row.bar._value), "the bar value is secret")
  SIM.Update(s)
  SIM.Advance(1)
  SIM.LeaveCombat()
  SIM.CloseSession(s)
  SIM.Advance(6)
  eq(chip(), "FINAL")
  eq(#DPSChronicleDB.fights, 1, "one fight stored")
  local rec = DPSChronicleDB.fights[1]
  eq(rec.src["Player-1-0001"].tot.DamageDone, 20000)
  WS.Live:Refresh()
  eq(WS.Meter.windows[1].rows[1].pct._text ~= "", true, "percentages appear in FINAL")
end)

test("chain pull: a new session id closes the old one; both are captured after combat", function()
  local before = #DPSChronicleDB.fights
  SIM.EnterCombat()
  local a = fight("Defias Pillager", 9000)
  SIM.Update(a)
  SIM.Advance(1)
  local b = fight("Defias Overseer", 7000)
  SIM.CloseSession(a)
  SIM.Update(b)
  SIM.Advance(1)
  SIM.LeaveCombat()
  SIM.CloseSession(b)
  SIM.Advance(8)
  eq(#DPSChronicleDB.fights - before, 2, "two fights stored")
end)

test("boss: death mid-fight shows EXACT; END closes; chronicle fires; record keyed by encounter", function()
  local chron
  WS:On("CHRONICLE_READY", {}, function(_, rec) chron = rec end)
  SIM.instance = { inside = true, kind = "party", id = 36, name = "The Deadmines", difficulty = 1 }
  SIM.Fire("PLAYER_ENTERING_WORLD", false, false)
  SIM.EnterCombat()
  SIM.Fire("ENCOUNTER_START", 1001, "Edwin VanCleef", 1, 5)
  local s = fight("Edwin VanCleef", 30000)
  SIM.Update(s)
  SIM.Advance(1)
  -- you die: out of combat, readable, but the group keeps fighting (events keep coming)
  SIM.LeaveCombat()
  SIM.Update(s)
  SIM.Advance(0.3)
  eq(chip(), "EXACT")
  SIM.Advance(0.5)
  SIM.Update(s)
  SIM.Advance(0.5)
  eq(chip(), "EXACT", "still fighting (boss encounter in progress)")
  SIM.Fire("ENCOUNTER_END", 1001, "Edwin VanCleef", 1, 5, 1, { { creatureID = 639, creatureName = "Edwin", remainingHealthPercent = 0 } })
  SIM.CloseSession(s)
  SIM.Advance(4)
  eq(chip(), "FINAL")
  ok(chron, "the chronicle was requested")
  eq(chron.kind, "boss")
  eq(chron.enc, 1001)
  eq(chron.ok, true)
  ok(WS.FightCard.frame and WS.FightCard.frame:IsShown(), "the card is visible out of combat")
end)

test("the card folds at once when combat starts", function()
  SIM.EnterCombat()
  ok(not WS.FightCard.frame:IsShown(), "folded")
  SIM.LeaveCombat()
  SIM.Advance(5)
end)

test("DAMAGE_METER_RESET during a pending capture: new epoch, no errors, history kept", function()
  local stored = #DPSChronicleDB.fights
  local epoch = DPSChronicleCharDB.epoch
  SIM.EnterCombat()
  local s = fight("Mob", 5000)
  SIM.Update(s)
  SIM.Advance(1)
  C_DamageMeter.ResetAllCombatSessions()
  SIM.LeaveCombat()
  SIM.Advance(6)
  eq(DPSChronicleCharDB.epoch, epoch + 1)
  ok(#DPSChronicleDB.fights >= stored, "history kept")
end)

test("event after FINAL reopens silently and recaptures (FINAL updated)", function()
  SIM.EnterCombat()
  local s = fight("Tail", 10000)
  SIM.Update(s)
  SIM.Advance(1)
  SIM.LeaveCombat()
  SIM.CloseSession(s)
  SIM.Advance(6)
  eq(chip(), "FINAL")
  local n = #DPSChronicleDB.fights
  -- a DoT tick lands after the seal
  SIM.SetSource(s, "DamageDone", src(ME, 12000))
  SIM.Update(s)
  SIM.Advance(10)
  eq(chip(), "FINAL")
  eq(#DPSChronicleDB.fights, n, "the same fight is updated, not duplicated")
  eq(DPSChronicleDB.fights[n].src["Player-1-0001"].tot.DamageDone, 12000, "recaptured value")
end)

test("demo plays through the same painting code", function()
  WS.Demo:Run(true)
  SIM.Advance(2)
  WS.Live:Refresh()
  SIM.Advance(4)
  WS.Live:Refresh()
  ok(WS.Meter.windows[1].rows[1]:IsShown())
  WS.Demo:Stop()
end)

test("/dps test writes a report", function()
  local report = WS.Diagnostics:Run()
  ok(report.P1_hasMeter)
  ok(DPSChronicleDB.diagnostics.report)
  ok(report.P3_secretwrapWorks, "the mock offers secretwrap")
  eq(report.P3_sinkErrors, 0, "drawing real secrets through the sink raises nothing")
end)
