-- "Damage to enemies" and the breakdown's note (real-client screenshots, 2026-11-28):
--  * clicking an enemy opened an empty breakdown that spoke of "this player", cut with "...";
--  * "first names only" turned "Cazador Roca Negra" into "Cazador";
--  * a wrapped label still showed one line: W.Font caps every string at 1 line, SetWordWrap(true) does not lift it.
local WS = NS
local L = WS.L
local ME = { name = "La Sombra", guid = "Player-1000-0000A001", class = "WARLOCK" }
local ALLY = { name = "Bruno Albaluz", guid = "Player-1000-0000A002", class = "PRIEST" }
local ENEMY = "Cazador Roca Negra"

local function eliteFight()
  SIM.instance = { inside = false, kind = "none" }
  SIM.Fire("PLAYER_ENTERING_WORLD", false, false)
  SIM.Advance(1)
  SIM.EnterCombat()
  local s = SIM.NewSession(ENEMY)
  SIM.SetSource(s, "DamageDone", { name = ME.name, guid = ME.guid, class = ME.class, me = true, total = 1200, aps = 40,
    spells = { { id = 686, total = 1200 } } })
  SIM.SetSource(s, "DamageDone", { name = ALLY.name, guid = ALLY.guid, class = ALLY.class, total = 300, aps = 10 })
  SIM.SetSource(s, "EnemyDamageTaken", { name = ENEMY, guid = "Creature-0-1", creatureID = 615, classification = "elite",
    total = 1500 })
  SIM.Update(s)
  SIM.Advance(2)
  SIM.CloseSession(s)
  SIM.LeaveCombat()
  for _ = 1, 40 do SIM.Advance(0.3) end
  return DPSChronicleDB.fights[#DPSChronicleDB.fights]
end

local function has(list, text)
  for _, t in ipairs(list or {}) do
    if t == text then return true end
  end
  return false
end

local rec = eliteFight()
local win = WS.Meter.windows[1]
local saved = { metric = win.cfg.metric, session = win.cfg.session, firstNames = WS.settings.firstNames }

local function show(metric)
  WS.Meter.forceShown = true -- alone, the pill replaces the meter
  WS.Meter:UpdateVisibility()
  win.cfg.metric = metric
  win.cfg.session = "fight:" .. rec.id
  WS.Live:Refresh()
end

local function rowOf(key)
  for _, row in ipairs(win.rows) do
    if row:IsShown() and row.source and row.source.key == key then return row end
  end
end

test("an elite fight is kept with its enemy list", function()
  ok(rec and rec.en and rec.en[1] and rec.en[1].n == ENEMY, "the enemy list is stored")
end)

test("Damage to enemies: an enemy keeps its full name, even with 'first names only'", function()
  WS.settings.firstNames = true
  show("EnemyDamageTaken")
  local row = win.rows[1]
  eq(row.name:GetText(), ENEMY, "not just 'Cazador'")
  ok(row.source.enemy, "the row knows it is an enemy")
  show("DamageDone")
  local ally = rowOf(ALLY.guid)
  ok(ally, "the ally's row is drawn")
  eq(ally.name:GetText(), "Bruno", "players still show their first name")
  ok(not ally.source.enemy, "a player is not an enemy")
end)

test("Damage to enemies: clicking an enemy opens no empty breakdown, and its tooltip says why", function()
  show("EnemyDamageTaken")
  local row = win.rows[1]
  WS.Breakdown:Close()
  WS.Meter:RowClicked(win, row, "LeftButton")
  ok(not WS.Breakdown:IsShown(), "no breakdown that talks about 'this player'")
  WS.Live:RowTooltip(win, row)
  eq(GameTooltip._text, ENEMY, "the tooltip shows the full name")
  ok(has(GameTooltip._lines, L.TIP_ENEMY_TOTAL_ONLY), "it says only the total is kept")
  ok(not has(GameTooltip._lines, L.TIP_CLICK_BREAKDOWN), "and does not offer a click that opens nothing")
end)

test("a player's row still opens the breakdown, and its tooltip still offers it", function()
  show("DamageDone")
  local mine = rowOf(ME.guid)
  WS.Live:RowTooltip(win, mine)
  ok(has(GameTooltip._lines, L.TIP_CLICK_BREAKDOWN), "click hint for players")
  WS.Meter:RowClicked(win, mine, "LeftButton")
  ok(WS.Breakdown:IsShown(), "your breakdown opens")
  ok(WS.Breakdown.rows[1]:IsShown(), "with your spells")
  WS.Breakdown:Close()
end)

test("the note for a player with no saved spells is shown whole, on several lines, inside the panel", function()
  show("DamageDone")
  WS.Meter:RowClicked(win, rowOf(ALLY.guid), "LeftButton")
  ok(WS.Breakdown:IsShown(), "the ally's breakdown opens")
  local f = WS.Breakdown.frame
  local note = f.empty
  eq(note:GetText(), L.BD_NONE_OTHER)
  ok(note:IsShown(), "the note is shown")
  ok(not note:IsTruncated(), "not cut with '...' (it was, in the client)")
  ok(note:GetNumLines() >= 2, "it wraps onto more lines")
  ok(f:GetHeight() >= 72 + 16 + note:GetStringHeight() + 14, "the panel is tall enough for the note")
  WS.Breakdown:Close()
end)

test("a long note makes the panel taller instead of spilling below it", function()
  WS.Breakdown:Build()
  local f = WS.Breakdown.frame
  WS.Breakdown:SetEmpty(string.rep("word ", 70))
  WS.Breakdown:FitRows(0)
  ok(f.empty:GetNumLines() >= 4, "a four-line note")
  ok(f:GetHeight() >= 72 + 16 + f.empty:GetStringHeight() + 14, "the panel grows to hold it")
  WS.Breakdown:SetEmpty(nil)
end)

test("every label that wraps can use more than one line", function()
  WS.Welcome:Show()
  WS.Welcome.frame:Hide()
  WS.Guide:Open()
  WS.Guide:Close()
  WS.Breakdown:Build()
  local wrapped, capped = 0, {}
  for _, w in ipairs(SIM.frames) do
    if w._kind == "FontString" and w._wrap == true then
      wrapped = wrapped + 1
      if w._maxLines == 1 then
        -- ASCII only: cutting UTF-8 by bytes splits a letter and breaks the runner's report
        capped[#capped + 1] = (tostring(w._text):gsub("[\128-\255]+", "?")):sub(1, 40)
      end
    end
  end
  ok(wrapped >= 4, "the wrapped labels were built (" .. wrapped .. ")")
  eq(#capped, 0, "wrapped but capped at one line: " .. table.concat(capped, " / "))
end)

win.cfg.metric, win.cfg.session, WS.settings.firstNames = saved.metric, saved.session, saved.firstNames
WS.Meter.forceShown = false
WS.Meter:UpdateVisibility()
