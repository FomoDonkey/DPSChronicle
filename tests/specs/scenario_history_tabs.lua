-- History tabs (user request, 2026-11-28): All | Solo | Party | Raid | PvP, combined with "bosses only".
local WS = NS
local HP = WS.HistoryPanel
local ME = { name = "La Sombra", guid = "Player-1000-0000A001", class = "WARLOCK", me = true }

local function fight(enemy, setup)
  local before = #DPSChronicleDB.fights
  if setup then setup() end
  SIM.Fire("GROUP_ROSTER_UPDATE")
  SIM.EnterCombat()
  local s = SIM.NewSession(enemy)
  SIM.SetSource(s, "DamageDone", { name = ME.name, guid = ME.guid, class = ME.class, me = true, total = 900, aps = 30,
    spells = { { id = 686, total = 900 } } })
  SIM.Update(s)
  SIM.Advance(1)
  SIM.CloseSession(s)
  SIM.LeaveCombat()
  for _ = 1, 40 do SIM.Advance(0.3) end
  SIM.group, SIM.raid = {}, nil
  return DPSChronicleDB.fights[#DPSChronicleDB.fights], #DPSChronicleDB.fights - before
end

local function dungeon() SIM.instance = { inside = true, kind = "party", id = 36, name = "The Deadmines", difficulty = 1 } end

test("each fight notes who you fought with: solo, party or raid", function()
  dungeon()
  SIM.Fire("PLAYER_ENTERING_WORLD", false, false); SIM.Advance(1)
  local f = fight("Defias Pirate")
  eq(f.grp, "solo")
  f = fight("Defias Overseer", function() SIM.group = { "party1" } end)
  eq(f.grp, "party")
  f = fight("Defias Taskmaster", function() SIM.group = { "party1" }; SIM.raid = true end)
  eq(f.grp, "raid")
end)

test("the tabs filter by who you fought with; PvP has its own; bosses only combines with any tab", function()
  local all = #HP:List("all")
  ok(all >= 3)
  ok(#HP:List("solo") >= 1 and #HP:List("party") >= 1 and #HP:List("raid") >= 1)
  eq(#HP:List("solo") + #HP:List("party") + #HP:List("raid") + #HP:List("pvp"), all, "every fight is in exactly one tab")
  SIM.instance = { inside = true, kind = "pvp", id = 489, name = "Warsong Gulch", difficulty = 0 }
  SIM.Fire("PLAYER_ENTERING_WORLD", false, false); SIM.Advance(1)
  fight("Horde Player", function() SIM.group = { "party1" }; SIM.raid = true end)
  eq(HP.Category(DPSChronicleDB.fights[#DPSChronicleDB.fights]), "pvp", "a battleground goes to PvP, not Raid")
  HP.bossesOnly = true
  eq(#HP:List("solo"), 0, "no bosses fought solo here")
  HP.bossesOnly = false
  dungeon()
  SIM.Fire("PLAYER_ENTERING_WORLD", false, false); SIM.Advance(1)
end)

test("older fights (no group noted) are classified by how many players appear", function()
  local function old(n)
    local src = {}
    for i = 1, n do src["Player-1-" .. i] = { n = "P" .. i, tot = { DamageDone = 10 } } end
    src["Creature-0-1"] = { n = "Wolf", tot = { DamageDone = 5 } }
    return { id = "old" .. n, kind = "world", src = src, t = 1, dur = 10 }
  end
  eq(HP.Category(old(1)), "solo")
  eq(HP.Category(old(4)), "party")
  eq(HP.Category(old(12)), "raid")
end)

test("the panel draws the tabs, switches between them and keeps the selection", function()
  HP:Open()
  local f = HP.frame
  eq(#f.tabs, 5)
  ok(f.tabs[1].line:IsShown(), "All is selected first")
  f.tabs[3]:GetScript("OnClick")(f.tabs[3])
  eq(HP.tab, "party")
  ok(f.tabs[3].line:IsShown() and not f.tabs[1].line:IsShown(), "the gold line follows the selection")
  ok(contains(f.tabs[3].label:GetText(), "("), "the tab shows its count")
  local shown = 0
  for _, r in ipairs(f.rows) do
    if r:IsShown() then
      shown = shown + 1
      eq(HP.Category(r.fight), "party", "only party fights are listed")
    end
  end
  ok(shown >= 1)
  HP:SetTab("all")
  f:Hide()
end)

test("clear history: asks first, then deletes fights, runs and records; settings stay; new fights are saved again", function()
  ok(#DPSChronicleDB.fights > 0, "there is something to clear")
  DPSChronicleDB.records = { ["Player-1"] = { e1 = { ["1"] = { [60] = { dps = 300, wins = 2, ult = {} } } } } }
  WS.settings.theme = "rock"
  WS.History:ConfirmWipe()
  local dialog = _G.DPSChronicleConfirm
  ok(dialog and dialog:IsShown(), "a confirmation dialog first")
  ok(contains(dialog.text:GetText(), tostring(#DPSChronicleDB.fights)), "it says how many fights will go")
  eq(#DPSChronicleDB.fights > 0, true, "nothing deleted before saying yes")
  dialog.yes:GetScript("OnClick")(dialog.yes)
  eq(#DPSChronicleDB.fights, 0, "fights cleared")
  eq(next(DPSChronicleDB.records), nil, "records cleared")
  eq(#DPSChronicleDB.runs, 0, "runs cleared")
  eq(WS.settings.theme, "rock", "settings kept")
  eq(WS.History:LastShown(), nil, "no 'last fight' left to show")
  HP:Open()
  ok(HP.frame.empty:IsShown(), "the history panel is empty")
  HP.frame:Hide()
  WS.settings.theme = "obsidian"
  dungeon()
  SIM.Fire("PLAYER_ENTERING_WORLD", false, false); SIM.Advance(1)
  local _, added = fight("Defias Pirate")
  eq(added, 1, "the next fight is saved normally")
end)
