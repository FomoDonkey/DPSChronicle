-- Final review of the meter (2026-11-28): visibility, toggles, the lock, "only me", deaths, stale texts, enemies in
-- live rows, Overall clicks, the live tooltip, text size and badges.
local WS = NS
local L = WS.L
local M = WS.Meter
local ME = { name = "La Sombra", guid = "Player-1000-0000A001", class = "WARLOCK" }
local ALLY = { name = "Bruno Albaluz", guid = "Player-1000-0000A002", class = "PRIEST" }

local function world()
  SIM.instance = { inside = false, kind = "none" }
  SIM.Fire("PLAYER_ENTERING_WORLD", false, false)
  SIM.Advance(1)
end

local function groupFight(enemy)
  WS.settings.saveWorld = "all"
  SIM.group = { "party1" }
  SIM.EnterCombat()
  local s = SIM.NewSession(enemy)
  SIM.SetSource(s, "DamageDone", { name = ME.name, guid = ME.guid, class = ME.class, me = true, total = 3000, aps = 100,
    spells = { { id = 686, total = 3000 } } })
  SIM.SetSource(s, "DamageDone", { name = ALLY.name, guid = ALLY.guid, class = ALLY.class, total = 1000, aps = 30 })
  SIM.SetSource(s, "Deaths", { name = ALLY.name, guid = ALLY.guid, class = ALLY.class, total = 1, deathTime = 12,
    recap = 5 })
  SIM.SetSource(s, "EnemyDamageTaken", { name = "Cazador Roca Negra", guid = "Creature-0-1", creatureID = 615,
    classification = "elite", total = 4000 })
  SIM.Update(s)
  SIM.Advance(30)
  SIM.CloseSession(s)
  SIM.LeaveCombat()
  for _ = 1, 40 do SIM.Advance(0.3) end
  SIM.group = {}
  return s
end

local win = M.windows[1]

-- what a label shows: once a label got a secret, reading it back gives a secret (client and mock alike), so read
-- the plain text the addon wrote
local function shown(fs) return fs.wsText or fs._text end

local function rowOf(key)
  for _, row in ipairs(win.rows) do
    if row:IsShown() and row.source and row.source.key == key then return row end
  end
end

world()
groupFight("Cazador Roca Negra")
local groupId = DPSChronicleDB.fights[#DPSChronicleDB.fights].id

local function showFight(metric)
  M:Show()
  win.cfg.metric = metric
  win.cfg.session = "fight:" .. groupId
  WS.Live:Refresh()
end

-- the game's Overall session (readable out of combat): you, the ally and the elite
local overall = SIM.meter.overall
SIM.SetSource(overall, "DamageDone", { name = ME.name, guid = ME.guid, class = ME.class, me = true, total = 3000, aps = 100 })
SIM.SetSource(overall, "DamageDone", { name = ALLY.name, guid = ALLY.guid, class = ALLY.class, total = 1000, aps = 30 })
SIM.SetSource(overall, "EnemyDamageTaken", { name = "Cazador Roca Negra", guid = "Creature-0-1", creatureID = 615,
  classification = "elite", total = 4000 })

test("/dps, /dps show and a history click unfold a folded meter (they did nothing)", function()
  M:Fold()
  ok(not win.frame:IsShown(), "folded")
  M:ToggleAll()
  ok(win.frame:IsShown(), "/dps shows it")
  ok(not WS.settings.collapsed, "and it is no longer folded")
  M:Fold()
  WS:HandleSlash("show")
  ok(win.frame:IsShown(), "/dps show")
  M:Fold()
  WS.settings.visibility = "combat" -- out of combat this mode hides the meter: /dps must still show it
  M:Hide()
  M:ToggleAll()
  ok(win.frame:IsShown(), "/dps in 'In combat' mode")
  WS.settings.visibility = "auto"
  M:Fold()
  WS.HistoryPanel:Open()
  WS.HistoryPanel:Refresh()
  local row = WS.HistoryPanel.frame.rows[1]
  row:Fire("OnClick", "LeftButton")
  ok(win.frame:IsShown(), "a fight clicked in the history shows the meter")
  WS.HistoryPanel.frame:Hide()
  M:Hide()
end)

test("'In combat' visibility hides the meter when the fight is sealed, not at the next zone change", function()
  WS.settings.visibility = "combat"
  M.expanded, M.userHidden = false, false
  SIM.EnterCombat()
  local s = SIM.NewSession("Lobo")
  SIM.SetSource(s, "DamageDone", { name = ME.name, guid = ME.guid, class = ME.class, me = true, total = 100, aps = 10 })
  SIM.Update(s)
  SIM.Advance(1)
  M:UpdateVisibility()
  ok(win.frame:IsShown(), "shown in combat")
  SIM.CloseSession(s)
  SIM.LeaveCombat()
  for _ = 1, 40 do SIM.Advance(0.3) end
  eq(WS.State:ChipCurrent(), "FINAL")
  ok(not win.frame:IsShown(), "hidden once FINAL")
  WS.settings.visibility = "auto"
end)

test("one lock for all windows (they could end up opposite)", function()
  M:AddWindow()
  local w2 = M.windows[2]
  ok(w2, "second window")
  win.locked, win.cfg.locked = true, true
  w2.locked, w2.cfg.locked = false, false
  M:ToggleLock()
  eq(win.locked, w2.locked, "both the same")
  M:ToggleLock()
  eq(win.locked, w2.locked)
  local locked = win.locked
  M:RemoveWindow(2)
  M:AddWindow()
  eq(M.windows[2].locked, locked, "a new window starts with the same lock")
  M:RemoveWindow(2)
  if win.locked then M:ToggleLock() end
end)

test("'only me' keeps your real share and the group's total (it read 100%)", function()
  WS.settings.soloMode = true
  showFight("DamageDone")
  local mine = rowOf(ME.guid)
  ok(mine, "your row")
  eq(shown(mine.pct), WS.Format.Pct(3000 / 4000), "75%, not 100%")
  eq(shown(win.foot.value), WS.Format.Display(4000), "the group's total")
  ok(not rowOf(ALLY.guid), "only you")
  WS.settings.soloMode = false
end)

test("stored deaths do not keep the previous metric's numbers next to each death", function()
  showFight("DamageDone")
  showFight("Deaths")
  local dead = rowOf(ALLY.guid)
  ok(dead, "the death row")
  eq(shown(dead.sec), "", "no DPS left over")
end)

test("a view that empties the window does not leave its footer blank afterwards", function()
  showFight("DamageDone")
  local foot = win.foot.name._text -- what the label really holds (its cache could hide a stale label)
  ok(foot and foot ~= "", "footer")
  win.cfg.session = "bosses" -- outside a dungeon: empty
  WS.Live:Refresh()
  ok(win.empty:IsShown())
  showFight("DamageDone")
  eq(win.foot.name._text, foot, "the footer is back")
end)

test("live rows keep enemies' full names with 'first names only' (readable views: Overall)", function()
  WS.settings.firstNames = true
  M:Show()
  win.cfg.metric = "EnemyDamageTaken"
  win.cfg.session = "overall"
  WS.Live:Refresh()
  eq(shown(win.rows[1].name), "Cazador Roca Negra")
  win.cfg.metric = "DamageDone"
  WS.Live:Refresh()
  local ally
  for _, row in ipairs(win.rows) do
    if row:IsShown() and row.source and not row.source.me then ally = row end
  end
  eq(ally and shown(ally.name), "Bruno", "players still show their first name")
  win.cfg.session = "current"
end)

test("Overall: another player's row opens a clear note, not a queue that never opens", function()
  M:Show()
  win.cfg.metric = "DamageDone"
  win.cfg.session = "overall"
  WS.Live:Refresh()
  local other
  for _, row in ipairs(win.rows) do
    if row:IsShown() and row.source and row.source.live and not row.source.me then other = row end
  end
  ok(other, "another player's live row")
  local printed = #SIM.printed
  M:RowClicked(win, other, "LeftButton")
  ok(WS.Breakdown:IsShown(), "the panel opens")
  eq(WS.Breakdown.frame.empty:GetText(), L.BD_OVERALL_OTHERS)
  eq(#SIM.printed, printed, "nothing queued, nothing printed")
  ok(not win.head.queued:IsShown(), "no hourglass")
  WS.Breakdown:Close()
  win.cfg.session = "current"
end)

test("the live tooltip's footer wraps and the box grows to hold it", function()
  local tip = WS.LiveTooltip
  tip:Begin(win.rows[1])
  local small = tip.frame:GetHeight()
  tip:SetFooter(L.TIP_ENEMY_TOTAL_ONLY)
  ok(not tip.frame.foot:IsTruncated(), "the whole text")
  ok(tip.frame:GetHeight() > small or tip.frame.foot:GetNumLines() == 1, "taller for a longer footer")
  tip:Hide()
end)

test("a new text size reaches every panel's labels, not only the meter's rows", function()
  WS.Breakdown:Build()
  local title = WS.Breakdown.frame.title
  local _, before = title:GetFont()
  WS.settings.textScale = 1.3
  WS:Fire("SETTING_CHANGED", "textScale", 1.3)
  local _, after = title:GetFont()
  ok(after > before, "the breakdown's title grew")
  WS.settings.textScale = 1
  WS:Fire("SETTING_CHANGED", "textScale", 1)
end)

test("a badge (elite star) does not cover the end of the name", function()
  showFight("EnemyDamageTaken")
  local row = win.rows[1]
  ok(row.badgeShown, "elite star shown")
  local _, _, _, x = row.name:GetPoint(2)
  local _, _, _, bx = row.badge:GetPoint(1)
  ok(x <= bx - 11, "the name ends left of the badge")
  win.cfg.metric = "DamageDone"
  win.cfg.session = "current"
  M:Hide()
end)
