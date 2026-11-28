-- Demo (docs/PROMPT_MAESTRO.md §5.14): a simulated fight through the SAME painting code. Phase 1 (5 s): bars grow
-- in the "live" look (no %); phase 2: the fight settles with the ritual and the chronicle. For configuring without
-- fighting, for the welcome, and for public screenshots (/dps shots uses English names).
local _, WS = ...
local Demo = WS:NewModule("Demo")
WS.Demo = Demo

local Snapshot, SpellKeys = WS.Snapshot, WS.SpellKeys
local L = WS.L

-- Realistic Forever level-60 numbers for a 2:41 boss (the first demo showed "5.23K DPS" next to a "412 DPS"
-- record tip: seen in the client, 2026-11-28). Ana (you) does 412 DPS, the same figure the record tip quotes.
-- { name, class, damage, healing, interrupts, dispels, you, damage taken }
local DUR = 161
local GROUP = {
  { "Krag Hierromartillo", "WARRIOR", 64400, 0, 1, 0, false, 38200 },
  { "Ana Paciente", "ROGUE", 66332, 0, 3, 0, true, 5100 },
  { "Lia Brasaviva", "MAGE", 58000, 0, 1, 0, false, 4300 },
  { "Teo Sombraluna", "WARLOCK", 46000, 0, 0, 0, false, 6900 },
  { "Bruno Albaluz", "PRIEST", 14900, 61500, 0, 2, false, 3200 },
}
local MY_SPELLS = { { 1752, "DEMO_SPELL_1", 25206 }, { 2098, "DEMO_SPELL_2", 15920 }, { 6603, "DEMO_SPELL_4", 12603 },
  { 53, "DEMO_SPELL_3", 12603 } }
local GROUP_EN = { "Krag Ironhammer", "Ana Patience", "Lia Emberlight", "Teo Shadowmoon", "Bruno Dawnlight" }

local function part(scale, english)
  local p = { DamageDone = { readable = true, sources = {} }, HealingDone = { readable = true, sources = {} },
    Deaths = { readable = true, sources = {} }, Interrupts = { readable = true, sources = {} },
    Dispels = { readable = true, sources = {} }, AvoidableDamageTaken = { readable = true, sources = {} },
    DamageTaken = { readable = true, sources = {} } }
  for i, g in ipairs(GROUP) do
    local name = english and GROUP_EN[i] or g[1]
    local guid = "Demo-" .. i
    local base = { name = name, guid = guid, key = guid, class = g[2], me = g[7] or false, index = i }
    local function src(total)
      local s = {}
      for k, v in pairs(base) do s[k] = v end
      s.total = total * scale
      s.aps = total * scale / DUR
      return s
    end
    table.insert(p.DamageDone.sources, src(g[3]))
    if g[4] > 0 then table.insert(p.HealingDone.sources, src(g[4])) end
    if g[5] > 0 then table.insert(p.Interrupts.sources, src(g[5])) end
    if g[6] > 0 then table.insert(p.Dispels.sources, src(g[6])) end
    table.insert(p.DamageTaken.sources, src(g[8]))
    if g[7] then table.insert(p.AvoidableDamageTaken.sources, src(760)) end
  end
  -- real spell IDs, so the icons are the game's (the first demo drew red question marks)
  local spells = {}
  for _, s in ipairs(MY_SPELLS) do
    spells[#spells + 1] = { id = s[1], name = L[s[2]], total = s[3] * scale, aps = s[3] * scale / DUR }
  end
  p.mySpells = {
    DamageDone = { readable = true, spells = spells },
    AvoidableDamageTaken = { readable = true, spells = { { id = 5740, name = L.DEMO_SPELL_AVOID, total = 760 * scale,
      aps = 760 * scale / DUR, avoid = true } } },
  }
  return p
end

function Demo:Record(english)
  local rec = Snapshot.BuildFight({ id = "demo", t = time and time() or 0, dur = DUR, kind = "boss",
    encName = "Edwin VanCleef", instName = english and "The Deadmines" or L.DEMO_PLACE,
    ok = true, level = 60, hpmax = 4200 }, { part(1, english) }, SpellKeys.Merge)
  rec.role = "DAMAGER"
  rec.subtitle = { kind = "record" }
  rec.record = true
  rec.demo = true
  rec.tips = {
    { icon = "avoid", short = string.format(L.TIP_AVOID_SHORT, "760", L.DEMO_SPELL_AVOID),
      long = string.format(L.TIP_AVOID_SHORT, "760", L.DEMO_SPELL_AVOID) .. " " .. string.format(L.TIP_AVOID_LONG, 18) },
    { icon = "star", short = string.format(L.TIP_RECORD, "412", "377"), long = string.format(L.TIP_RECORD, "412", "377") },
    { icon = "interrupt", short = string.format(L.TIP_INTERRUPTS_BEST, 3), long = string.format(L.TIP_INTERRUPTS_BEST, 3) },
  }
  return rec
end

function Demo:View()
  if not Demo.active then
    return nil
  end
  local elapsed = WS.Now() - Demo.startedAt
  if elapsed < 5 and Demo.withLive then
    local scale = math.max(0.05, elapsed / 5)
    local rec = Snapshot.BuildFight({ id = "demo-live", dur = DUR * scale, kind = "boss", encName = "Edwin VanCleef" },
      { part(scale, Demo.english) }, SpellKeys.Merge)
    return { mode = "record", chip = "LIVE", rec = rec, hidePct = true }
  end
  return { mode = "record", chip = "FINAL", rec = Demo.rec }
end

-- Static demo data for the guide: the settled record, no ritual, no card, no timer (Guide stops it).
function Demo:Show()
  Demo.active, Demo.static, Demo.withLive = true, true, false
  Demo.startedAt = WS.Now() - 10
  Demo.rec = Demo:Record()
  Demo.run = (Demo.run or 0) + 1
end

function Demo:Run(withLive, english)
  if WS:InCombat() then
    return
  end
  Demo.run = (Demo.run or 0) + 1
  local run = Demo.run
  Demo.static = false
  Demo.active = true
  Demo.withLive = withLive
  Demo.english = english
  Demo.startedAt = WS.Now()
  Demo.rec = Demo:Record(english)
  WS.Meter.forceShown = true
  WS.Meter:UpdateVisibility()
  local ticker = WS.Ticker(0.25, function() WS:Fire("REFRESH") end, "Demo.tick")
  WS.After(withLive and 5 or 0.1, function()
    ticker:Cancel()
    if run ~= Demo.run then
      return -- a newer demo (or the guide) took over
    end
    WS:Fire("REFRESH")
    WS.Live:Refresh()
    for _, win in pairs(WS.Meter.windows) do
      if win.frame:IsShown() then
        WS.Ritual:Play(win, Demo.rec)
      end
    end
    WS.After(0.8, function() WS.FightCard:Show(Demo.rec) end, "Demo.card")
  end, "Demo.settle")
  WS.After(withLive and 25 or 20, function()
    if run == Demo.run then
      Demo:Stop()
    end
  end, "Demo.stop")
end

function Demo:Stop()
  if not Demo.active then
    return
  end
  Demo.active, Demo.static = false, false
  Demo.run = (Demo.run or 0) + 1 -- its timers see a newer run and do nothing (the ritual and card played mid-pull)
  WS.Meter.forceShown = false
  WS.Meter:UpdateVisibility()
  WS:Fire("REFRESH")
end

function Demo:OnEnable()
  WS:On("COMBAT_STARTED", Demo, function() Demo:Stop() end)
  WS:RegisterCommand("demo", function() Demo:Run(true) end, L.CMD_DEMO)
  WS:RegisterCommand("shots", function() Demo:Run(false, true) end, L.CMD_SHOTS)
end
