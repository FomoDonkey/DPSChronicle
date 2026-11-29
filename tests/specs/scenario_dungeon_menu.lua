-- Choosing what to see in dungeons (0.3.1, the author's request after a real Gnomeregan run: "I saw you added it but
-- you cannot choose"). The window menu's "Session" and "Metric" are real submenus (they were buttons that opened
-- another menu from inside a click); "Bosses of this dungeon" lists each boss on its own; "Previous dungeons and
-- raids" keeps every finished run (whole, its bosses added up, or one boss), rebuilt from the stored fights.
local WS = NS
local L = WS.L
local H = WS.History
local M = WS.Meter
local ME = { name = "La Sombra", guid = "Player-1000-0000A001", class = "WARLOCK" }
local ALLY = { name = "Bruno Albaluz", guid = "Player-1000-0000A002", class = "PRIEST" }
local DEADMINES = { inside = true, kind = "party", id = 36, name = "The Deadmines", difficulty = 1 }
local GNOMEREGAN = { inside = true, kind = "party", id = 90, name = "Gnomeregan", difficulty = 1 }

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

local function fight(enemy, mine, boss)
  SIM.group = { "party1" }
  SIM.EnterCombat()
  if boss then SIM.Fire("ENCOUNTER_START", boss.id, enemy, 1, 5) end
  local s = SIM.NewSession(enemy)
  SIM.SetSource(s, "DamageDone", { name = ME.name, guid = ME.guid, class = ME.class, me = true, total = mine,
    aps = mine / 20, spells = { { id = 686, total = mine } } })
  SIM.SetSource(s, "DamageDone", { name = ALLY.name, guid = ALLY.guid, class = ALLY.class, total = 100, aps = 5 })
  SIM.Update(s)
  SIM.Advance(20)
  if boss then
    SIM.Fire("ENCOUNTER_END", boss.id, enemy, 1, 5, 1,
      { { creatureID = boss.id, creatureName = enemy, remainingHealthPercent = 0 } })
  end
  SIM.CloseSession(s)
  SIM.LeaveCombat()
  for _ = 1, 40 do SIM.Advance(0.3) end
  SIM.group = {}
  return DPSChronicleDB.fights[#DPSChronicleDB.fights]
end

local function myTotal(rec)
  for _, row in pairs(rec and rec.src or {}) do
    if row.me then return row.tot.DamageDone or 0 end
  end
  return 0
end

local function find(items, text)
  for _, item in ipairs(items or {}) do
    if item.text == text then return item end
  end
end

local function findStart(items, prefix)
  for _, item in ipairs(items or {}) do
    if type(item.text) == "string" and item.text:sub(1, #prefix) == prefix then return item end
  end
end

local function contains(text, part) return type(text) == "string" and text:find(part, 1, true) ~= nil end

local win = M.windows[1]
M.forceShown = true
M:UpdateVisibility()

-- the window menu's "Session" submenu
local function sessionMenu()
  M:WindowMenu(win)
  local s = find(SIM.lastMenu.items, L.MENU_SESSION)
  ok(s, "the window menu has Session")
  return s
end

local function view()
  WS.Live:Refresh()
  return win.view
end

WS.settings.saveWorld = "all"
enter(DEADMINES)
local t1 = fight("Minero Defias", 1000)
local b1 = fight("Rhahk'Zor", 2000, { id = 1001 })
local t2 = fight("Pirata Defias", 1500)
local b2 = fight("Sneed", 3000, { id = 1002 })

test("'Session' and 'Metric' are submenus of the window menu: they open on hover, no second menu", function()
  M:WindowMenu(win)
  local metric = find(SIM.lastMenu.items, L.MENU_METRIC)
  ok(metric and #metric.items == #M.METRIC_ORDER, "every metric inside")
  local healing = find(metric.items, L.METRIC_HEALING)
  healing.fn()
  eq(win.cfg.metric, "HealingDone", "chosen right there")
  win.cfg.metric = "DamageDone"
  local s = sessionMenu()
  for _, key in ipairs({ "current", "run", "bosses", "overall" }) do
    ok(find(s.items, M:SessionLabel(key)), "has " .. key)
  end
  ok(find(s.items, L.SESSION_PAST), "and the past fights")
end)

test("'Bosses of this dungeon': each boss on its own, with its own numbers and name in the header", function()
  local list = find(sessionMenu().items, L.SESSION_RUN_BOSSES)
  ok(list, "the list is there inside a dungeon")
  eq(#list.items, 2, "both bosses, not the trash")
  local sneed = findStart(list.items, "Sneed")
  ok(sneed, "named by the boss")
  eq(sneed.value, "fight:" .. b2.id)
  sneed.fn()
  local v = view()
  eq(v.mode, "record")
  eq(v.chip, "FINAL")
  eq(myTotal(v.rec), 3000, "Sneed alone, not the bosses added up")
  eq(win.head.session.label._text, "Sneed", "the header names the boss (it said 'Past fights')")
  ok(findStart(find(sessionMenu().items, L.SESSION_RUN_BOSSES).items, "Sneed").isSelected(), "shown as chosen")
  -- the header's own session menu has the same list
  M:SessionMenu(win)
  ok(find(SIM.lastMenu.items, L.SESSION_RUN_BOSSES), "also from the header")
  win.cfg.session = "current"
end)

test("the run you are in is not a 'previous' one", function()
  eq(#H:PastRuns(), 0)
  ok(not find(sessionMenu().items, L.SESSION_PAST_RUNS), "no list yet")
end)

leave()
enter(GNOMEREGAN)
local g1 = fight("Saqueador irradiado", 700)

test("'Previous dungeons and raids': a finished run, whole, its bosses added up, or one boss", function()
  local list = find(sessionMenu().items, L.SESSION_PAST_RUNS)
  ok(list, "the list appears once a run is over")
  eq(#list.items, 1, "the Deadmines (Gnomeregan is 'This dungeon')")
  local run = list.items[1]
  ok(contains(run.text, "The Deadmines") and contains(run.text, string.format(L.FOOT_BOSSES, 2)), run.text)
  local whole = find(run.items, L.SESSION_RUN_WHOLE)
  whole.fn()
  local v = view()
  eq(myTotal(v.rec), 1000 + 2000 + 1500 + 3000, "the whole Deadmines run, trash included")
  eq(win.head.session.label._text, "The Deadmines")
  eq(win.foot.name._text, string.format(L.FOOT_FIGHTS, 4))
  find(run.items, L.SESSION_BOSSES).fn()
  v = view()
  eq(myTotal(v.rec), 5000, "its two bosses")
  eq(win.head.session.label._text, string.format(L.SESSION_PAST_BOSSES, "The Deadmines"))
  local again = H:PastRunRecord(H:PastRuns()[1].key, true)
  ok(again == v.rec, "the same record between refreshes (the painter caches its rows per record)")
  findStart(run.items, "Rhahk'Zor").fn()
  eq(myTotal(view().rec), 2000, "one boss of a past run")
  -- "This dungeon" is Gnomeregan now
  win.cfg.session = "run"
  eq(myTotal(view().rec), 700)
  win.cfg.session = "current"
end)

test("sharing a previous run says which one", function()
  win.cfg.session = "pastrun:" .. H:PastRuns()[1].key
  WS.Live:Refresh()
  local spec = WS.Share:FromWindow(win)
  ok(spec, "shareable")
  eq(spec.subject, "The Deadmines, " .. L.SESSION_RUN_WHOLE)
  win.cfg.session = "current"
end)

test("a reset (a boss killed again) starts a new run; the old one stays in the list", function()
  leave()
  enter(DEADMINES) -- within 30 minutes: the same run as far as the visit knows...
  fight("Rhahk'Zor", 2500, { id = 1001 }) -- ...but Rhahk'Zor is already dead in it: the instance was reset
  local runs = H:PastRuns()
  local deadmines = 0
  for _, r in ipairs(runs) do
    if r.inst == 36 then deadmines = deadmines + 1 end
  end
  eq(deadmines, 1, "the first Deadmines run is a past one; the new one is 'This dungeon'")
  local first
  for _, r in ipairs(runs) do if r.inst == 36 then first = r end end
  eq(#first.bosses, 2, "with its own two bosses")
  eq(myTotal(H:WholeRun()), 2500, "This dungeon: the new run only")
end)

test("runs played before this version are listed too (rebuilt from the stored fights)", function()
  local saved = H.visit
  H.visit = nil -- like data from 0.3.0: no record of past runs, only fights
  H.runsCache = nil
  local runs = H:Runs()
  ok(#runs >= 3, "Deadmines, Gnomeregan and the Deadmines again: " .. #runs)
  eq(runs[1].name, "The Deadmines")
  eq(#runs[1].fights, 4)
  H.visit = saved
end)

test("an open-world fight between two dungeon fights does not cut the run; 30 minutes without one does", function()
  local fights = DPSChronicleDB.fights
  local base = #fights
  local function add(kind, inst, t, enc)
    fights[#fights + 1] = { id = "x" .. #fights, t = t, dur = 10, kind = kind, inst = inst, instName = "Test", diff = 1,
      enc = enc, encName = enc and ("Boss " .. enc) or "Mob", ok = enc and true or nil, src = {} }
  end
  local t0 = 1900000000
  add("trash", 999, t0)
  add("world", nil, t0 + 60)
  add("boss", 999, t0 + 120, 5)
  add("trash", 999, t0 + 120 + 31 * 60) -- 31 minutes later
  H.runsCache = nil
  local runs, mine = H:Runs(), {}
  for _, r in ipairs(runs) do if r.inst == 999 then mine[#mine + 1] = r end end
  eq(#mine, 2)
  eq(#mine[1].fights, 2, "trash + boss, the world fight in between ignored")
  eq(#mine[2].fights, 1)
  for i = #fights, base + 1, -1 do fights[i] = nil end
  H.runsCache = nil
end)

test("the same dungeon again without a break, a boss killed again: two runs (the instance was reset)", function()
  local fights = DPSChronicleDB.fights
  local base = #fights
  local t0 = 1910000000
  local function add(t, enc)
    fights[#fights + 1] = { id = "r" .. #fights, t = t, dur = 10, kind = enc and "boss" or "trash", inst = 998,
      instName = "Reset", diff = 1, enc = enc, encName = enc and "Boss" or "Mob", ok = enc and true or nil, src = {} }
  end
  add(t0)
  add(t0 + 60, 7)
  add(t0 + 300) -- 5 minutes later, same dungeon: still the first run...
  add(t0 + 360, 7) -- ...until its boss dies again
  H.runsCache = nil
  local mine = {}
  for _, r in ipairs(H:Runs()) do if r.inst == 998 then mine[#mine + 1] = r end end
  eq(#mine, 2)
  eq(#mine[1].fights, 3, "trash, boss, trash")
  eq(#mine[2].fights, 1, "the boss again starts the new run")
  for i = #fights, base + 1, -1 do fights[i] = nil end
  H.runsCache = nil
end)

test("a previous run chosen and then the history cleared: back to the current fight, no error", function()
  win.cfg.session = "pastboss:" .. H:PastRuns()[1].key
  WS.Live:Refresh()
  WS.History:Wipe()
  WS.Live:Refresh()
  eq(win.cfg.session, "current")
end)
