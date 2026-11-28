-- Fights must never be captured twice, nor lost (review, 2026-11-28). Before 0.3.0 only memory knew which of the
-- game's kept sessions were already dealt with: after a /reload, a zone change or a cleared history they were
-- captured again as new fights, classified by where you stood at that moment (quest mobs became dungeon trash).
-- And a capture that started while its session was already closed waited forever for a close that never came.
local WS = NS
local ME = { name = "La Sombra", guid = "Player-1000-0000A001", class = "ROGUE" }

local function src(total)
  return { name = ME.name, guid = ME.guid, class = ME.class, me = true, total = total, aps = total / 10,
    spells = { { id = 1752, total = total } } }
end

local function kill(name, total)
  SIM.EnterCombat()
  local s = SIM.NewSession(name)
  SIM.SetSource(s, "DamageDone", src(total))
  SIM.Update(s)
  SIM.Advance(1)
  SIM.CloseSession(s)
  SIM.LeaveCombat()
  SIM.Advance(8)
  return s
end

-- a /reload: a fresh Lua state keeps only the saved variables; the game keeps its sessions
local function reload()
  WS.State.sessions = {}
  WS.State.fights = {}
  WS.State.ignored = nil
  WS.State.S = nil
  for k in pairs(WS.Capture.jobs) do WS.Capture.jobs[k] = nil end
  SIM.Fire("PLAYER_ENTERING_WORLD", false, true)
  SIM.Advance(15)
end

local function world()
  SIM.instance = { inside = false, kind = "none" }
  SIM.Fire("PLAYER_ENTERING_WORLD", false, false)
  SIM.Advance(2)
end

local function count() return #DPSChronicleDB.fights end

test("the sessions from before login stay ignored after a /reload", function()
  WS.settings.saveWorld = "all"
  local old = SIM.NewSession("Horror viejo")
  SIM.SetSource(old, "DamageDone", src(300))
  SIM.CloseSession(old)
  SIM.meter.current = nil
  SIM.Fire("PLAYER_ENTERING_WORLD", true, false) -- login: the game still lists a session from before
  SIM.Advance(5)
  local before = count()
  reload()
  eq(count() - before, 0, "not stored after the /reload")
end)

test("quest mobs not kept are not stored as dungeon trash after a /reload inside a dungeon", function()
  world()
  WS.settings.saveWorld = "notable"
  local before = count()
  kill("Lobo", 100); kill("Lobo dos", 101); kill("Lobo tres", 102)
  eq(count() - before, 0, "quest mobs not kept")
  SIM.instance = { inside = true, kind = "party", id = 33, name = "Shadowfang Keep", difficulty = 1 }
  reload()
  eq(count() - before, 0, "still not kept after the /reload")
end)

test("more than 20 quest mobs, then zoning into a dungeon (no /reload): none comes back as trash", function()
  world()
  WS.settings.saveWorld = "notable"
  local before = count()
  for i = 1, 25 do kill("Lobo " .. i, 100 + i) end
  eq(count() - before, 0)
  SIM.instance = { inside = true, kind = "party", id = 33, name = "Shadowfang Keep", difficulty = 1 }
  SIM.Fire("PLAYER_ENTERING_WORLD", false, false)
  SIM.Advance(15)
  eq(count() - before, 0, "the ones that left memory are not captured again")
end)

test("a cleared history stays clear after a /reload", function()
  world()
  WS.settings.saveWorld = "all"
  kill("A", 100); kill("B", 101); kill("C", 102)
  WS.History:Wipe()
  eq(count(), 0)
  reload()
  eq(count(), 0, "the game's kept sessions did not refill it")
end)

test("a late event of an already stored fight after a /reload is not a new fight", function()
  world()
  WS.settings.saveWorld = "all"
  local s = kill("Tardío", 400)
  local before = count()
  reload()
  SIM.Update(s) -- a DoT tick or an add of that session arrives after the /reload
  SIM.Advance(15)
  eq(count() - before, 0, "stored once")
end)

test("a fight in progress during a /reload is still captured", function()
  world()
  WS.settings.saveWorld = "all"
  local before = count()
  SIM.EnterCombat()
  local s = SIM.NewSession("En curso")
  SIM.SetSource(s, "DamageDone", src(700))
  SIM.Update(s)
  SIM.Advance(1)
  reload()
  SIM.Update(s)
  SIM.Advance(1)
  SIM.CloseSession(s)
  SIM.LeaveCombat()
  SIM.Advance(15)
  eq(count() - before, 1, "captured once")
end)

test("pulling again while the previous closed fight is still unreadable does not lose it", function()
  world()
  WS.settings.saveWorld = "all"
  local before = count()
  SIM.EnterCombat()
  local a = SIM.NewSession("Grupo A")
  SIM.SetSource(a, "DamageDone", src(500))
  SIM.Update(a)
  SIM.Advance(1)
  SIM.CloseSession(a)
  SIM.LeaveCombat()
  SIM.restricted = true -- the data stays secret a while after combat (P4)
  SIM.Advance(5)
  -- the next pull before it unlocks
  SIM.EnterCombat()
  local b = SIM.NewSession("Grupo B")
  SIM.SetSource(b, "DamageDone", src(600))
  SIM.Update(b)
  SIM.Advance(1)
  SIM.CloseSession(b)
  SIM.LeaveCombat()
  SIM.restricted = false
  SIM.Advance(30)
  eq(count() - before, 2, "both fights stored")
end)
