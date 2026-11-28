-- Regressions from the performance / consumption / security audit (0.1.6). Each test reproduces a finding that was
-- confirmed with a probe against 0.1.5.
local WS = NS

local function src(name, guid, class, me, total)
  return { name = name, guid = guid, class = class, me = me, total = total, aps = total / 30,
    spells = { { id = 133, total = total } } }
end
local function pull(name, total)
  local s = SIM.NewSession(name)
  SIM.SetSource(s, "DamageDone", src("Me Person", "Player-1-1", "MAGE", true, total))
  SIM.SetSource(s, "DamageDone", src("Other Person", "Player-1-2", "ROGUE", false, total / 2))
  return s
end
local function settle()
  for _ = 1, 80 do SIM.Advance(0.3) end
end
local function bossWipe(total, hp)
  SIM.EnterCombat()
  SIM.Fire("ENCOUNTER_START", 1001, "Edwin VanCleef", 1, 5)
  local b = pull("Edwin VanCleef", total)
  SIM.Update(b); SIM.Advance(1)
  SIM.Fire("ENCOUNTER_END", 1001, "Edwin VanCleef", 1, 5, 0,
    { { creatureID = 639, creatureName = "Edwin", remainingHealthPercent = hp } })
  SIM.CloseSession(b)
  SIM.LeaveCombat()
  settle()
end

SIM.instance = { inside = true, kind = "party", id = 36, name = "The Deadmines", difficulty = 1 }
SIM.Fire("PLAYER_ENTERING_WORLD", false, false)
settle()

local builds = 0
local realBuild = WS.Snapshot.BuildFight
WS.Snapshot.BuildFight = function(...) builds = builds + 1 return realBuild(...) end

test("attempt numbers count wipes, not rebuilds (0.1.5 showed 'Attempt 8' on the 2nd wipe)", function()
  bossWipe(30000, 40)
  eq(WS.History:Last().att, 1)
  local perTrash = {}
  for i = 1, 4 do
    local before = builds
    SIM.EnterCombat()
    local t = pull("Trash " .. i, 5000)
    SIM.Update(t); SIM.Advance(1); SIM.CloseSession(t)
    SIM.LeaveCombat()
    settle()
    perTrash[i] = builds - before
  end
  -- a new session only rebuilds ITS fight: the cost per fight stays flat instead of growing with memory
  eq(perTrash[4], perTrash[1], "rebuilds per trash fight do not grow (" .. table.concat(perTrash, ",") .. ")")
  ok(perTrash[1] <= 3, "one build per capture priority at most")
  bossWipe(31000, 30)
  eq(WS.History:Last().att, 2, "second wipe is attempt 2")
end)

test("a long chain of sessions in one combat loses no fight (0.1.5 kept 20 of 25)", function()
  local before = #DPSChronicleDB.fights
  SIM.EnterCombat()
  for i = 1, 25 do
    local s = SIM.NewSession("Pack " .. i)
    SIM.SetSource(s, "DamageDone", src("Me Person", "Player-1-1", "MAGE", true, 1000 + i))
    SIM.Update(s); SIM.Advance(1); SIM.CloseSession(s)
  end
  SIM.LeaveCombat()
  for _ = 1, 200 do SIM.Advance(0.3) end
  eq(#DPSChronicleDB.fights - before, 25)
  ok(#WS.State.fights <= 20, "memory is trimmed again once they are saved")
end)

test("PvP fights are slimmed like trash (no other players' spells or enemy list kept)", function()
  SIM.instance = { inside = true, kind = "pvp", id = 489, name = "Warsong Gulch", difficulty = 0 }
  SIM.Fire("PLAYER_ENTERING_WORLD", false, false)
  settle()
  SIM.EnterCombat()
  local p = pull("Horde Player", 8000)
  SIM.Update(p); SIM.Advance(1); SIM.CloseSession(p); SIM.LeaveCombat(); settle()
  local last = WS.History:Last()
  eq(last.kind, "pvp")
  eq(next(last.sp.top), nil, "no top-players spells")
  eq(last.en, nil, "no enemy list")
  SIM.instance = { inside = true, kind = "party", id = 36, name = "The Deadmines", difficulty = 1 }
  SIM.Fire("PLAYER_ENTERING_WORLD", false, false)
  settle()
end)

test("tank threat strip: reserved out of combat, no frames and no resize in combat", function()
  local win = WS.Meter.windows[1]
  WS.settings.role = "TANK"
  SIM.group = { "party1" }
  SIM.units.party1 = { name = "Bob Smith", guid = "Player-1-9", class = "PRIEST",
    threat = { tanking = false, status = 0, pct = 50 } }
  SIM.Fire("GROUP_ROSTER_UPDATE")
  SIM.Advance(0.5)
  ok(win.threat:IsShown(), "the strip is reserved when you tank in a group")
  local frames = 0
  local realCF = CreateFrame
  CreateFrame = function(...)
    if InCombatLockdown() then frames = frames + 1 end
    return realCF(...)
  end
  SIM.EnterCombat()
  SIM.units.target = { name = "Mob", guid = "Creature-1", class = "WARRIOR" }
  SIM.Fire("PLAYER_TARGET_CHANGED")
  SIM.Advance(0.5)
  local h1, v1 = win.frame:GetHeight(), WS.Meter.layoutVersion
  ok(win.threatBars[1].bar:GetValue() > 0, "the party member's threat is drawn")
  SIM.units.target = nil
  SIM.Fire("PLAYER_TARGET_CHANGED")
  SIM.Advance(0.5)
  CreateFrame = realCF
  eq(frames, 0, "no frame created in combat")
  eq(win.frame:GetHeight(), h1, "the window keeps its height")
  eq(WS.Meter.layoutVersion, v1, "no re-layout of every row")
  SIM.LeaveCombat()
  WS.settings.role = "auto"
  SIM.group = {}
  SIM.units.party1 = nil
  SIM.Fire("GROUP_ROSTER_UPDATE")
  settle()
  ok(not win.threat:IsShown(), "released after combat when no longer wanted")
end)

test("removing and adding a window reuses its frame (no leak)", function()
  WS.Meter:AddWindow()
  local second = WS.Meter.windows[2]
  ok(second, "a second window")
  local frame = second.frame
  WS.Meter:RemoveWindow(2)
  WS.Meter:AddWindow()
  ok(WS.Meter.windows[2].frame == frame, "the same frame is back")
  ok(WS.Meter.windows[2].cfg == WS.settings.windows[2], "with the new settings")
  WS.Meter:RemoveWindow(2)
end)

test("damaged saved data is repaired instead of breaking features", function()
  local db = {
    records = { me = "bad", ["Player-1-1"] = { [1001] = "bad", [1002] = { [1] = { [60] = { dps = "x", ult = { "bad", { dps = 5 } } } } } } },
    fights = {
      "junk",
      { id = "f1", t = 1, dur = 10, kind = "boss", encName = 7, sids = "bad",
        src = { a = "bad", b = { tot = "bad" }, c = { n = 5, tot = { DamageDone = "x", HealingDone = 10 } } } },
    },
    trace = "bad",
  }
  local function copy(t)
    local out = {}
    for k, v in pairs(t) do out[k] = type(v) == "table" and copy(v) or v end
    return out
  end
  for k, v in pairs(WS.Store.DEFAULTS) do
    if db[k] == nil then db[k] = type(v) == "table" and copy(v) or v end
  end
  WS.Store.Validate(db)
  eq(#db.fights, 1, "the junk entry is gone")
  local f = db.fights[1]
  eq(f.encName, nil); eq(f.sids, nil)
  eq(f.src.a, nil); eq(f.src.b, nil)
  eq(f.src.c.n, nil); eq(f.src.c.tot.DamageDone, nil); eq(f.src.c.tot.HealingDone, 10)
  eq(db.records.me, nil); eq(db.records["Player-1-1"][1001], nil)
  local b = db.records["Player-1-1"][1002][1][60]
  eq(b.dps, nil); eq(#b.ult, 1); eq(b.ult[1].dps, 5)
  eq(db.trace, nil)
  -- the Records helpers work on the repaired tree
  local okCtx = pcall(WS.Records.Context, db.records, "Player-1-1", { kind = "boss", enc = 1002, diff = 1, lvl = 60 }, "DAMAGER")
  ok(okCtx, "records context runs")

  local char = { positions = { meter1 = { "NOWHERE", "BOTTOMLEFT", 10, 10 }, chronicle = { "TOPLEFT", "TOPLEFT", 0 / 0, 1 },
    pill = { "BOTTOMLEFT", "BOTTOMLEFT", 5, 6 } }, seen = { ids = "bad" }, epoch = "x", pending = {} }
  WS.Store.ValidateChar(char)
  eq(char.positions.meter1, nil, "a bad anchor name is dropped (it made SetPoint throw)")
  eq(char.positions.chronicle, nil, "NaN dropped")
  ok(char.positions.pill, "a good position stays")
  eq(char.seen, nil, "a bad seen set is rebuilt")
  eq(char.epoch, 1)
end)

test("a broken records table does not stop the fight from being stored", function()
  local real = WS.Records.Context
  WS.Records.Context = function() error("damaged records") end
  local before = #DPSChronicleDB.fights
  bossWipe(20000, 50)
  WS.Records.Context = real
  eq(#DPSChronicleDB.fights - before, 1, "stored anyway")
end)
