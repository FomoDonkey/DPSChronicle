-- Regressions from the first real-client session (2026-11-28, Mor'Ladim with a group, desktop PC).
local WS = NS
WS.settings.saveWorld = "all" -- these scenarios test the capture, not what the history keeps

local ME = { name = "La Sombra", guid = "Player-1000-0000A001", class = "WARLOCK", me = true }
local MAGE = { name = "Aren Velmor", guid = "Player-1000-0000A002", class = "MAGE" }
local function src(base, total, spells)
  local s = {}
  for k, v in pairs(base) do s[k] = v end
  s.total, s.aps, s.spells = total, total / 30, spells
  return s
end

-- In a group the game unlocked the data ~7 s after leaving combat (P4 = 7078 ms in the real client).
local function leaveCombatWithLag(lag)
  SIM.combat = false
  SIM.units.player.combat = false
  SIM.Fire("PLAYER_REGEN_ENABLED")
  SIM.Advance(lag)
  SIM.restricted = false
  SIM.dispatchingRestriction = true
  SIM.Fire("ADDON_RESTRICTION_STATE_CHANGED", Enum.AddOnRestrictionType.Combat, Enum.AddOnRestrictionState.Inactive)
  SIM.dispatchingRestriction = false
end

test("Mor'Ladim: the game splits the fight in two sessions; both are captured and stitched into ONE fight", function()
  local before = #DPSChronicleDB.fights
  SIM.EnterCombat()
  local a = SIM.NewSession("Mor'Ladim")
  SIM.SetSource(a, "DamageDone", src(ME, 900, { { id = 686, total = 900 } }))
  SIM.SetSource(a, "DamageDone", src(MAGE, 1500))
  SIM.Update(a)
  SIM.Advance(1.5)
  -- the game opens a second session for the same enemy while the fight goes on
  SIM.CloseSession(a)
  local b = SIM.NewSession("Mor'Ladim")
  SIM.SetSource(b, "DamageDone", src(ME, 1259, { { id = 686, total = 1000 }, { id = 172, total = 259 } }))
  SIM.SetSource(b, "DamageDone", src(MAGE, 2191))
  SIM.Update(b)
  SIM.Advance(1)
  SIM.CloseSession(b)
  leaveCombatWithLag(7)
  SIM.Advance(10)
  eq(#DPSChronicleDB.fights - before, 1, "one fight, not two (and none lost)")
  local rec = DPSChronicleDB.fights[#DPSChronicleDB.fights]
  eq(#rec.sids, 2, "both game sessions belong to it")
  eq(rec.src[ME.guid].tot.DamageDone, 2159, "900 + 1259: the first part is no longer lost")
  eq(rec.src[MAGE.guid].tot.DamageDone, 3691)
end)

test("a stored world fight keeps your spells: the breakdown is not empty", function()
  local rec = DPSChronicleDB.fights[#DPSChronicleDB.fights]
  local spells = rec.sp and rec.sp.me and rec.sp.me.DamageDone or {}
  ok(#spells >= 1, "your spells are kept")
  local win = WS.Meter.windows[1]
  WS.Breakdown:OpenFromRow(win, { source = { record = rec, me = true, key = ME.guid } })
  ok(WS.Breakdown.rows[1]:IsShown(), "the first spell row is drawn")
  WS.Breakdown:Close()
end)

test("a session whose data is still secret long after combat is NOT dropped too early", function()
  local before = #DPSChronicleDB.fights
  SIM.EnterCombat()
  local s = SIM.NewSession("Ogro Pu\195\177astilla")
  SIM.SetSource(s, "DamageDone", src(ME, 700, { { id = 686, total = 700 } }))
  SIM.Update(s)
  SIM.Advance(2)
  SIM.CloseSession(s)
  leaveCombatWithLag(12)
  SIM.Advance(6)
  eq(#DPSChronicleDB.fights - before, 1, "captured after a 12 s unlock")
end)

test("initial login: old game sessions kept by the server are ignored, not stored again", function()
  local before = #DPSChronicleDB.fights
  local old = SIM.NewSession("Horror esquel\195\169tico")
  SIM.SetSource(old, "DamageDone", src(ME, 300))
  SIM.CloseSession(old)
  SIM.meter.current = nil
  SIM.Fire("PLAYER_ENTERING_WORLD", true, false)
  SIM.Advance(5)
  eq(#DPSChronicleDB.fights, before, "nothing from before the login is captured")
end)

test("the trace records what happened (readable from disk)", function()
  ok(type(DPSChronicleDB.trace) == "table" and #DPSChronicleDB.trace > 5, "trace lines exist")
  local text = table.concat(DPSChronicleDB.trace, "\n")
  ok(contains(text, "STITCHED"), "the stitch is traced")
  ok(contains(text, "fight STORED"), "stored fights are traced")
end)

-- Second real-client session (2026-11-28, solo, "Colmillovil Nocturno" wolves). The client dispatched ONLY
-- Activating (1) on entering combat and Inactive (0) on leaving: never Active.
local function newTraceLines(from)
  local out = {}
  for i = from + 1, #DPSChronicleDB.trace do out[#out + 1] = DPSChronicleDB.trace[i] end
  return table.concat(out, "\n")
end

test("real client: after Activating the data is NOT readable until Inactive (no give-up mid-combat)", function()
  local before, traced = #DPSChronicleDB.fights, #DPSChronicleDB.trace
  SIM.EnterCombat()
  eq(WS.State.R, false, "restricted right after the Activating dispatch")
  local s = SIM.NewSession("Colmillovil Nocturno")
  SIM.SetSource(s, "DamageDone", src(ME, 1294, { { id = 686, total = 1294 } }))
  SIM.Update(s)
  SIM.Advance(1)
  eq(WS.State:ChipCurrent(), "LIVE", "the chip says LIVE in combat")
  for _ = 1, 40 do SIM.Advance(1) end -- a long fight with quiet gaps (the real one gave up at 27 s)
  ok(not contains(newTraceLines(traced), "GIVE UP"), "no give-up while in combat")
  SIM.CloseSession(s)
  leaveCombatWithLag(2)
  SIM.Advance(8)
  eq(#DPSChronicleDB.fights - before, 1, "stored once combat ends")
end)

test("the pill shows your live number in combat when the meter is folded", function()
  WS.settings.collapsed = true
  WS.Meter:UpdateVisibility()
  SIM.EnterCombat()
  local s = SIM.NewSession("Colmillovil Nocturno")
  SIM.SetSource(s, "DamageDone", src(ME, 800, { { id = 686, total = 800 } }))
  SIM.Update(s)
  SIM.Advance(2)
  ok(WS.Pill:IsShown(), "the pill stands in for the folded meter")
  ok(SIM.isSecret(WS.Pill.frame.value:GetText()), "the live (secret) DPS is drawn, not '-'")
  SIM.CloseSession(s)
  leaveCombatWithLag(2)
  SIM.Advance(8)
  WS.settings.collapsed = false
  WS.Meter:UpdateVisibility()
end)

test("two pulls of mobs with the same name, combat ended between them, are two fights", function()
  local before = #DPSChronicleDB.fights
  for i = 1, 2 do
    SIM.EnterCombat()
    local s = SIM.NewSession("Colmillovil Nocturno")
    SIM.SetSource(s, "DamageDone", src(ME, 1000 + i, { { id = 686, total = 1000 + i } }))
    SIM.Update(s)
    SIM.Advance(1)
    SIM.CloseSession(s)
    leaveCombatWithLag(1)
    SIM.Advance(3) -- the next pull comes well inside the 10 s stitch window
  end
  SIM.Advance(10)
  eq(#DPSChronicleDB.fights - before, 2, "not merged into one")
end)

test("a fight given up too early is recovered when its session is read after all", function()
  local before, traced = #DPSChronicleDB.fights, #DPSChronicleDB.trace
  SIM.EnterCombat()
  local s = SIM.NewSession("Colmillovil Nocturno")
  SIM.SetSource(s, "DamageDone", src(ME, 1294, { { id = 686, total = 1294 } }))
  SIM.Update(s)
  SIM.Advance(1)
  SIM.CloseSession(s)
  SIM.LeaveCombat()
  SIM.restricted = true -- the game still hides the data although the restriction is over
  SIM.Advance(26)
  ok(contains(newTraceLines(traced), "NOT SAVED"), "given up first")
  SIM.restricted = false
  SIM.Update(s) -- the game touches the session again (reopened), then it closes and is read
  SIM.Advance(1)
  SIM.CloseSession(s)
  SIM.Advance(10)
  eq(#DPSChronicleDB.fights - before, 1, "recovered and stored")
end)

test("a game 'reset' that keeps its sessions does not capture them again (trace: 30 old fights re-captured)", function()
  local function kill(name, total)
    SIM.EnterCombat()
    local s = SIM.NewSession(name)
    SIM.SetSource(s, "DamageDone", src(ME, total, { { id = 686, total = total } }))
    SIM.Update(s)
    SIM.Advance(1)
    SIM.CloseSession(s)
    leaveCombatWithLag(1)
    SIM.Advance(6)
  end
  local before = #DPSChronicleDB.fights
  kill("Lobo feroz", 501)
  kill("Lobo feroz rabioso", 502)
  local mid = #DPSChronicleDB.fights
  eq(mid - before, 2)
  SIM.Fire("DAMAGE_METER_RESET") -- like the real client: the game's list is NOT cleared
  SIM.Fire("PLAYER_ENTERING_WORLD", false, false) -- reconcile runs on every loading screen
  SIM.Advance(10)
  eq(#DPSChronicleDB.fights, mid, "nothing captured twice")
  kill("Lobo nuevo", 503)
  eq(#DPSChronicleDB.fights, mid + 1, "a fight after the reset is captured normally")
end)
