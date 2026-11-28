-- Pure logic: Format, SpellKeys, Snapshot, Records, Insights.
local WS = NS

test("Format.Abbrev: 3 significant figures", function()
  local F = WS.Format
  eq(F.Abbrev(512), "512")
  eq(F.Abbrev(8431), "8.43K")
  eq(F.Abbrev(84312), "84.3K")
  eq(F.Abbrev(843120), "843K")
  eq(F.Abbrev(1234567), "1.23M")
  eq(F.Abbrev(12345678), "12.3M")
  eq(F.Abbrev(-8431), "-8.43K")
  eq(F.Abbrev(0 / 0), "-")
end)

test("Format.Display uses the game's formatter with the same breakpoints", function()
  eq(WS.Format.Display(8431), "8.43K")
  local secret = SIM.secret(84312)
  local out = WS.Format.Display(secret)
  ok(SIM.isSecret(out), "a secret in gives a secret out")
  eq(SIM.reveal(out), "84.3K")
end)

test("Format.ListPercents adds up to 100 with largest remainder and <1%", function()
  local out, ints = WS.Format.ListPercents({ 333, 333, 333, 1 })
  local sum = 0
  for _, v in ipairs(ints) do sum = sum + v end
  eq(sum, 100)
  eq(out[4], "<1%")
  local out2 = WS.Format.ListPercents({ 0, 0 })
  eq(out2[1], "-")
end)

test("Format.Duration and Pct", function()
  eq(WS.Format.Duration(161), "2:41")
  eq(WS.Format.Duration(3725), "1:02:05")
  eq(WS.Format.Pct(0.05), "5.0%")
  eq(WS.Format.Pct(0.237), "24%")
  eq(WS.Format.Pct(0.004), "<1%")
end)

test("Format.FirstName keeps UTF-8 intact and drops surname/realm", function()
  eq(WS.Format.FirstName("Ana Paciente"), "Ana")
  eq(WS.Format.FirstName("Íñigo Ñandú-Realm"), "Íñigo")
  eq(WS.Format.FirstName("Krag"), "Krag")
  eq(WS.Format.FirstName("La Sombra"), "La Sombra", "a 2-letter first word keeps the surname (real client)")
  eq(WS.Format.FirstName("El Peregrino"), "El Peregrino")
end)

test("Format.Display below 1,000 shows whole numbers (no '993.78')", function()
  eq(WS.Format.Display(993.78), "993")
  eq(WS.Format.Abbrev(993.78), "993")
  eq(SIM.reveal(WS.Format.Display(SIM.secret(412.375))), "412", "live per-second values too")
end)

test("SpellKeys.Merge groups ranks by name and pets apart", function()
  local merged = WS.SpellKeys.Merge({
    { id = 1, name = "Frostbolt", total = 100 }, { id = 2, name = "Frostbolt", total = 50 },
    { id = 3, name = "Firebolt", total = 80, pet = "Imp" }, { id = 4, name = "Firebolt", total = 10 },
  })
  eq(#merged, 3)
  eq(merged[1].name, "Frostbolt")
  eq(merged[1].total, 150)
  eq(merged[1].ranks, 2)
  eq(merged[2].pet, "Imp")
end)

test("SpellKeys.Merge keeps the attacker apart (Attackers tab) and stores defaults compactly", function()
  local merged = WS.SpellKeys.Merge({
    { id = 9, name = "Cleave", total = 100, other = "Ogre" }, { id = 9, name = "Cleave", total = 50, other = "Troll" },
  }, true)
  eq(#merged, 2, "same spell from two attackers stays two rows")
  local done = WS.SpellKeys.Merge({
    { id = 9, name = "Cleave", total = 100, other = "Ogre" }, { id = 9, name = "Cleave", total = 50, other = "Troll" },
  })
  eq(#done, 1, "damage DONE: one row per spell, whatever the other unit")
  eq(done[1].total, 150)
  ok(merged[1].other == "Ogre" or merged[1].other == "Troll")
  eq(merged[1].avoid, nil)
  eq(merged[1].ranks, nil, "one rank: not stored")
end)

local function rec(opts)
  local parts = { {
    DamageDone = { readable = true, sources = {
      { key = "me", name = "Ana Paciente", guid = "me", class = "ROGUE", me = true, total = opts.myDmg or 60000, aps = 0, index = 1 },
      { key = "k", name = "Krag Hierro", guid = "k", class = "WARRIOR", total = 40000, aps = 0, index = 2 },
    } },
    Deaths = { readable = true, sources = opts.died and {
      { key = "me", name = "Ana Paciente", guid = "me", class = "ROGUE", me = true, total = 0, recap = 7, deathTime = 60, index = 1 } } or {} },
    AvoidableDamageTaken = { readable = true, sources = opts.avoid and {
      { key = "me", name = "Ana Paciente", guid = "me", class = "ROGUE", me = true, total = opts.avoid, index = 1 } } or {} },
    Interrupts = { readable = true, sources = {
      { key = "me", name = "Ana Paciente", guid = "me", class = "ROGUE", me = true, total = opts.kicks or 0, index = 1 },
      { key = "k", name = "Krag Hierro", guid = "k", class = "WARRIOR", total = 1, index = 2 } } },
    mySpells = { AvoidableDamageTaken = { readable = true, spells = opts.avoid and {
      { id = 5740, name = "Rain of Fire", total = opts.avoid, avoid = true } } or {} } },
    myRecap = opts.died and { cause = { name = "Mortal Strike", source = "Vanessa" }, win5 = { total = 4100, avoidable = 2460 } } or nil,
  } }
  return WS.Snapshot.BuildFight({ id = "x", t = 1, dur = 100, kind = "boss", enc = 1, diff = 1, ok = opts.ok ~= false,
    level = 60, hpmax = 4000, bossHP = opts.bossHP, encName = "Boss" }, parts, WS.SpellKeys.Merge)
end

test("Snapshot.BuildFight merges sources across meter types", function()
  local r = rec({})
  eq(r.src.me.tot.DamageDone, 60000)
  eq(r.src.k.tot.DamageDone, 40000)
  eq(WS.Snapshot.Rows(r, "DamageDone")[1].key, "me", "rows sorted by damage")
  eq(r.src.me.aps, nil, "compact: no stored per-second table")
  eq(r.src.me.guid, nil, "compact: the key is the GUID")
  near(WS.Snapshot.Rows(r, "DamageDone")[1].aps, 600, 1e-6, "per second = total / duration")
  eq(WS.Snapshot.Total(r, "DamageDone"), 100000)
end)

test("Insights C1: your death with cause and the 5 s window", function()
  local tips = WS.Insights.Build({ rec = rec({ died = true }), records = { wins = 0 } })
  eq(tips[1].id, "C1")
  ok(contains(tips[1].short, "Mortal Strike"), tips[1].short)
  ok(contains(tips[1].long, "60%"), tips[1].long)
end)

test("Insights C2 fires only above 20% of max health and only where avoidable is active", function()
  local small = WS.Insights.Build({ rec = rec({ avoid = 300 }), avoidableActive = true, records = { wins = 0 } })
  for _, t in ipairs(small) do ok(t.id ~= "C2", "300 of 4000 is below 20%") end
  local big = WS.Insights.Build({ rec = rec({ avoid = 1200 }), avoidableActive = true, records = { wins = 0 } })
  local found
  for _, t in ipairs(big) do if t.id == "C2" then found = t end end
  ok(found, "1200 of 4000 is 30%")
  local inactive = WS.Insights.Build({ rec = rec({ avoid = 1200 }), avoidableActive = false, records = { wins = 0 } })
  for _, t in ipairs(inactive) do ok(t.id ~= "C2", "no C2 where the game does not track avoidable") end
  local muted = WS.Insights.Build({ rec = rec({ avoid = 1200 }), avoidableActive = true, records = { wins = 0 },
    muted = { [found.spellKey] = true } })
  for _, t in ipairs(muted) do ok(t.id ~= "C2", "muted spell") end
end)

test("Insights C3: no record on a first victory; record only above an existing best", function()
  local _, sub = WS.Insights.Build({ rec = rec({}), records = { wins = 0 } })
  eq(sub.kind, "first")
  local tips, sub2 = WS.Insights.Build({ rec = rec({}), records = { wins = 2, best = { dps = 500 }, median5 = 550, n5 = 2 } })
  eq(sub2.kind, "record")
  eq(tips[1].id, "C3")
  local _, sub3 = WS.Insights.Build({ rec = rec({}), records = { wins = 2, best = { dps = 900 }, median5 = 590, n5 = 2 } })
  eq(sub3, nil, "600 vs median 590 is under 5%")
end)

test("Insights: healers get no record or trend stamp", function()
  local tips, sub = WS.Insights.Build({ rec = rec({}), records = { wins = 3, healer = true, best = { dps = 1 }, median5 = 1, n5 = 3 } })
  for _, t in ipairs(tips) do ok(t.id ~= "C3") end
  eq(sub, nil)
end)

test("Insights W1: boss health on a defeat, with the previous attempt", function()
  local tips = WS.Insights.Build({ rec = rec({ ok = false, bossHP = { { pct = 12.4 } } }), prevBossHP = 34, records = { wins = 0 } })
  local w
  for _, t in ipairs(tips) do if t.id == "W1" then w = t end end
  ok(w and contains(w.short, "12%") and contains(w.short, "34%"), w and w.short)
end)

test("Insights C7 praises your utility, max 3 tips, sorted by priority", function()
  local tips = WS.Insights.Build({ rec = rec({ kicks = 3, died = true, avoid = 1200, ok = false, bossHP = { { pct = 5 } } }),
    avoidableActive = true, records = { wins = 0 } })
  ok(#tips <= 3)
  eq(tips[1].id, "C1")
end)

test("Records: defeats never count; record vs previous best; level window", function()
  local db = {}
  local r1 = rec({ myDmg = 50000 })
  local res = WS.Records.Add(db, "char", r1, "DAMAGER", 500)
  ok(res.first and not res.record, "first win is not a record")
  local res2 = WS.Records.Add(db, "char", r1, "DAMAGER", 600)
  ok(res2.record and res2.previous == 500)
  local lost = rec({ ok = false })
  local res3 = WS.Records.Add(db, "char", lost, "DAMAGER", 9999)
  ok(not res3.record)
  local q = WS.Records.Query(db, "char", "e1", 1, 61)
  eq(q.best.dps, 600, "level 60 is inside the window of 61")
  local q2 = WS.Records.Query(db, "char", "e1", 1, 63)
  eq(q2.best, nil, "level 60 is outside the window of 63")
  local heal = WS.Records.Add(db, "char", r1, "HEALER", 9999)
  ok(not heal.record, "no HPS records for healers")
end)
