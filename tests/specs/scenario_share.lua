-- "Share in chat" (0.3.1): the meter's menu and the chronicle send what you see to the chat you pick, only on a
-- click, never in combat, never a secret, never the demo; the first line always says "DPS Chronicle".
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

local function fight(enemy, extra)
  WS.settings.saveWorld = "all"
  SIM.EnterCombat()
  local s = SIM.NewSession(enemy)
  SIM.SetSource(s, "DamageDone", { name = ME.name, guid = ME.guid, class = ME.class, me = true, total = 3000, aps = 100,
    spells = { { id = 686, total = 3000 } } })
  SIM.SetSource(s, "DamageDone", { name = ALLY.name, guid = ALLY.guid, class = ALLY.class, total = 1000, aps = 30 })
  SIM.SetSource(s, "HealingDone", { name = ALLY.name, guid = ALLY.guid, class = ALLY.class, total = 2500, aps = 80 })
  SIM.SetSource(s, "Deaths", { name = ALLY.name, guid = ALLY.guid, class = ALLY.class, total = 1, deathTime = 12,
    recap = 5 })
  if extra then extra(s) end
  SIM.Update(s)
  SIM.Advance(30)
  SIM.CloseSession(s)
  SIM.LeaveCombat()
  for _ = 1, 40 do SIM.Advance(0.3) end
  return DPSChronicleDB.fights[#DPSChronicleDB.fights]
end

local win = M.windows[1]

local function find(items, text)
  for _, item in ipairs(items or {}) do
    if item.text == text then return item end
  end
end

-- the meter's menu, then its "Share in chat" submenu
local function shareMenu()
  M:WindowMenu(win)
  local menu = find(SIM.lastMenu.items, L.SHARE_MENU)
  ok(menu, "the meter's menu has 'Share in chat'")
  return menu
end

local function labels(items)
  local out = {}
  for _, item in ipairs(items) do
    if item.text then out[#out + 1] = item.text end
  end
  return table.concat(out, " | ")
end

local function show(metric, session)
  M:Show()
  win.cfg.metric = metric
  win.cfg.session = session
  WS.Live:Refresh()
end

local function clearChat()
  for i = #SIM.chat, 1, -1 do SIM.chat[i] = nil end
end

world()
SIM.group = { "party1" }
SIM.guild = true
SIM.channels = { { 1, "General" }, { 2, "Comercio" }, { 4, "Oculto", true } }
local rec = fight("Cazador Roca Negra")

test("the channels: party, guild, say, the joined channels (not disabled ones) and Copy", function()
  show("DamageDone", "fight:" .. rec.id)
  local menu = shareMenu()
  eq(labels(menu.items), table.concat({ L.SHARE_PARTY, L.SHARE_GUILD, L.SHARE_SAY, "1. General", "2. Comercio",
    L.SHARE_COPY }, " | "))
  ok(not find(menu.items, L.SHARE_RAID) and not find(menu.items, L.SHARE_INSTANCE), "no raid, no dungeon finder group")
end)

test("party: the header names the addon, then each player as the window shows them", function()
  clearChat()
  show("DamageDone", "fight:" .. rec.id)
  find(shareMenu().items, L.SHARE_PARTY).fn()
  eq(#SIM.chat, 3, "header + 2 players")
  for _, line in ipairs(SIM.chat) do
    eq(line.chatType, "PARTY")
  end
  eq(SIM.chat[1].msg, "DPS Chronicle - " .. L.METRIC_DAMAGE .. ": Cazador Roca Negra (" .. WS.Format.Duration(rec.dur) .. ")")
  ok(SIM.chat[1].msg:find("^DPS Chronicle"), "the addon's name comes first, in every language")
  local perSec = WS.Format.Abbrev(3000 / rec.dur)
  eq(SIM.chat[2].msg, "1. La Sombra 3.00K (" .. perSec .. " " .. L.UNIT_DPS .. ", 75%)", "first names, like the window")
  ok(SIM.chat[3].msg:find("^2%. Bruno 1%.00K"), SIM.chat[3].msg)
  local probe = DPSChronicleDB.diagnostics.probes.P12_report
  ok(probe and probe.last.chatType == "PARTY" and probe.last.sent == 3, "P12 noted for /dps test")
end)

test("a chat channel gets its number; Copy opens the text and sends nothing", function()
  clearChat()
  show("DamageDone", "fight:" .. rec.id)
  find(shareMenu().items, "2. Comercio").fn()
  eq(SIM.chat[1].chatType, "CHANNEL")
  eq(SIM.chat[1].target, 2)
  clearChat()
  find(shareMenu().items, L.SHARE_COPY).fn()
  eq(#SIM.chat, 0, "Copy sends nothing")
  local box = WS.CopyBox.frame
  ok(box and box:IsShown(), "copy box open")
  ok(contains(box.edit._text, "DPS Chronicle - "), "with the report")
  box:Hide()
end)

test("deaths and counts: what the window shows", function()
  clearChat()
  show("Deaths", "fight:" .. rec.id)
  find(shareMenu().items, L.SHARE_SAY).fn()
  eq(SIM.chat[1].chatType, "SAY")
  ok(contains(SIM.chat[1].msg, L.METRIC_DEATHS), SIM.chat[1].msg)
  eq(SIM.chat[2].msg, "1. Bruno 0:12")
end)

test("in combat: no channels, only why; and a menu opened before the pull sends nothing", function()
  show("DamageDone", "fight:" .. rec.id)
  local before = shareMenu()
  SIM.EnterCombat()
  local menu = shareMenu()
  eq(#menu.items, 1)
  eq(menu.items[1].text, L.SHARE_AFTER_COMBAT)
  ok(menu.items[1].disabled, "shown greyed out")
  clearChat()
  find(before.items, L.SHARE_PARTY).fn()
  eq(#SIM.chat, 0, "nothing in combat")
  ok(contains(SIM.printed[#SIM.printed], L.SHARE_AFTER_COMBAT), "and it says why")
  -- the live current fight is secret: nothing to read, nothing sent, no error
  show("DamageDone", "current")
  local live = shareMenu()
  eq(live.items[1].text, L.SHARE_AFTER_COMBAT)
  SIM.LeaveCombat()
  for _ = 1, 40 do SIM.Advance(0.3) end
end)

test("just out of combat, numbers still locked (about 7 s in a group): it says to wait, no error", function()
  SIM.EnterCombat()
  local s = SIM.NewSession("Kobold")
  SIM.SetSource(s, "DamageDone", { name = ME.name, guid = ME.guid, class = ME.class, me = true, total = 900, aps = 90 })
  SIM.Update(s)
  SIM.combat = false -- you left combat, but the game has not unlocked the numbers yet
  SIM.units.player.combat = false
  show("DamageDone", "overall")
  local menu = shareMenu()
  eq(menu.items[1].text, L.SHARE_AFTER_COMBAT)
  eq(#menu.items, 1)
  SIM.combat = true
  SIM.CloseSession(s)
  SIM.LeaveCombat()
  for _ = 1, 40 do SIM.Advance(0.3) end
end)

test("Overall (the game's session) out of combat: readable, so it can be shared", function()
  local overall = SIM.meter.overall
  SIM.SetSource(overall, "DamageDone", { name = ME.name, guid = ME.guid, class = ME.class, me = true, total = 6000, aps = 100 })
  SIM.SetSource(overall, "DamageDone", { name = ALLY.name, guid = ALLY.guid, class = ALLY.class, total = 2000, aps = 30 })
  clearChat()
  show("DamageDone", "overall")
  find(shareMenu().items, L.SHARE_PARTY).fn()
  ok(contains(SIM.chat[1].msg, ": " .. L.SESSION_OVERALL), SIM.chat[1].msg)
  ok(SIM.chat[2].msg:find("^1%. La Sombra 6%.00K"), SIM.chat[2].msg)
end)

test("hidden names go as 'Player N (class)': a secret never reaches the chat", function()
  SIM.hideNames = true
  local hidden = fight("Lobo Hambriento")
  SIM.hideNames = false
  clearChat()
  show("DamageDone", "fight:" .. hidden.id)
  find(shareMenu().items, L.SHARE_PARTY).fn()
  ok(#SIM.chat >= 3, "sent")
  ok(contains(SIM.chat[3].msg, string.format(L.SHARE_PLAYER, 2) .. " (Sacerdote)"), SIM.chat[3].msg)
end)

test("raid and dungeon finder groups get their own chats", function()
  SIM.raid, SIM.instanceGroup = true, true
  show("DamageDone", "fight:" .. rec.id)
  local items = shareMenu().items
  ok(find(items, L.SHARE_INSTANCE) and find(items, L.SHARE_RAID) and find(items, L.SHARE_PARTY), labels(items))
  clearChat()
  find(items, L.SHARE_INSTANCE).fn()
  eq(SIM.chat[1].chatType, "INSTANCE_CHAT")
  SIM.raid, SIM.instanceGroup = false, false
end)

test("'Players when sharing' and 'only me': top N plus your row, or yours alone", function()
  local big = fight("Gnoll", function(s)
    for i = 1, 4 do
      SIM.SetSource(s, "DamageDone", { name = "Extra" .. i .. " Uno", guid = "Player-1000-0000B00" .. i, class = "MAGE",
        total = 5000 + i * 100, aps = 150 })
    end
  end)
  WS.settings.reportLines = 3
  clearChat()
  show("DamageDone", "fight:" .. big.id)
  find(shareMenu().items, L.SHARE_PARTY).fn()
  eq(#SIM.chat, 5, "header + 3 + yours")
  ok(SIM.chat[5].msg:find("^5%. La Sombra"), "your own rank: " .. SIM.chat[5].msg)
  WS.settings.soloMode = true
  clearChat()
  find(shareMenu().items, L.SHARE_PARTY).fn()
  eq(#SIM.chat, 2, "header + you")
  ok(SIM.chat[2].msg:find("^5%. La Sombra"), SIM.chat[2].msg)
  WS.settings.soloMode = false
  WS.settings.reportLines = 5
end)

test("the chronicle's Share button: damage, or healing when you healed", function()
  WS.FightCard:Show(rec)
  local card = WS.FightCard.frame
  ok(card.btnShare, "the card has a Share button")
  card.btnShare:Fire("OnClick", "LeftButton")
  eq(SIM.lastMenu.items[1].title, L.SHARE_MENU)
  clearChat()
  find(SIM.lastMenu.items, L.SHARE_PARTY).fn()
  ok(contains(SIM.chat[1].msg, L.METRIC_DAMAGE), SIM.chat[1].msg)
  rec.role = "HEALER"
  card.btnShare:Fire("OnClick", "LeftButton")
  clearChat()
  find(SIM.lastMenu.items, L.SHARE_PARTY).fn()
  ok(contains(SIM.chat[1].msg, L.METRIC_HEALING), SIM.chat[1].msg)
  ok(SIM.chat[2].msg:find("^1%. Bruno 2%.50K"), SIM.chat[2].msg)
  rec.role = nil
  card:Hide()
end)

test("the demo is never shared, in its live part either (and it says it is the demo)", function()
  WS.Demo:Show()
  WS.Live:Refresh()
  local menu = shareMenu()
  eq(menu.items[1].text, L.SHARE_DEMO)
  eq(#menu.items, 1)
  WS.Demo:Stop()
  WS.Demo:Run(true)
  SIM.Advance(1) -- the demo's first seconds look live
  local live = shareMenu()
  eq(live.items[1].text, L.SHARE_DEMO, "not 'after the fight': there is no fight")
  WS.Demo:Stop()
  -- the demo's chronicle card (the guide shows it) is not a real fight either
  clearChat()
  WS.FightCard:Show(WS.Demo:Record())
  WS.FightCard.frame.btnShare:Fire("OnClick", "LeftButton")
  eq(SIM.lastMenu.items[2].text, L.SHARE_DEMO)
  eq(#SIM.chat, 0)
  WS.FightCard.frame:Hide()
end)

test("a 'live' looking record (not settled yet) is not shared", function()
  local view = { mode = "record", chip = "LIVE", rec = rec }
  local real = WS.Live.View
  WS.Live.View = function() return view end
  local spec, why = WS.Share:FromWindow(win)
  WS.Live.View = real
  eq(spec, nil)
  eq(why, L.SHARE_AFTER_COMBAT)
end)

test("if the game refuses a line, it stops and says so (no error, no half report spam)", function()
  SIM.chatFails = true
  clearChat()
  show("DamageDone", "fight:" .. rec.id)
  find(shareMenu().items, L.SHARE_PARTY).fn()
  SIM.chatFails = false
  eq(#SIM.chat, 0)
  ok(contains(SIM.printed[#SIM.printed], L.SHARE_FAILED), "it says so")
  eq(DPSChronicleDB.diagnostics.probes.P12_report.last.sent, 0)
end)

test("the setting is kept within 3..10", function()
  WS.settings.reportLines = 99
  WS.Store.Validate(DPSChronicleDB)
  eq(WS.settings.reportLines, 10)
  WS.settings.reportLines = 5
end)
