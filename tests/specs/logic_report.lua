-- Pure logic of the chat reports (Logic/Report.lua, 0.3.1): header, rows, your row, "only me", cleaning and cutting.
local WS = NS
local R = WS.Report

local function spec(over)
  local s = { title = "Damage done", subject = "Hogger", dur = 30, kind = "amount", unit = "DPS", hidden = "Player %d",
    lines = 5, rows = {
      { name = "Ana", value = 3000, me = true },
      { name = "Bruno", value = 1000 },
    } }
  for k, v in pairs(over or {}) do s[k] = v end
  return s
end

test("Report: the first line starts with the addon's name, then metric, fight and duration", function()
  local lines = R.Lines(spec())
  eq(lines[1], "DPS Chronicle - Damage done: Hogger (0:30)")
  eq(R.BRAND, "DPS Chronicle")
  eq(R.Header(spec({ subject = "", dur = 0 })), "DPS Chronicle - Damage done", "no subject, no duration: no empty bits")
end)

test("Report: amount rows carry per second and share; per-second rows lead with it", function()
  local lines = R.Lines(spec())
  eq(#lines, 3)
  eq(lines[2], "1. Ana 3.00K (100 DPS, 75%)")
  eq(lines[3], "2. Bruno 1.00K (33 DPS, 25%)")
  local dps = R.Lines(spec({ kind = "perSecond" }))
  eq(dps[2], "1. Ana 100 DPS (3.00K, 75%)")
end)

test("Report: counts and deaths have no share", function()
  local c = R.Lines(spec({ kind = "count", rows = { { name = "Ana", value = 5 } } }))
  eq(c[2], "1. Ana 5")
  local d = R.Lines(spec({ kind = "deaths", rows = { { name = "Bruno", value = 1, deathT = 12 } } }))
  eq(d[2], "1. Bruno 0:12")
end)

test("Report: a hidden name becomes 'Player N (class)', never empty", function()
  local lines = R.Lines(spec({ hidden = "Jugador %d", rows = {
    { name = "Ana", value = 3000, me = true }, { name = nil, className = "Sacerdote", value = 1000 } } }))
  eq(lines[3], "2. Jugador 2 (Sacerdote) 1.00K (33 DPS, 25%)")
end)

test("Report: top N, then your row when you are lower; 'only me' shows your real share", function()
  local rows = {}
  for i = 1, 6 do rows[i] = { name = "P" .. i, value = 700 - i * 100, me = i == 6 } end
  local lines = R.Lines(spec({ lines = 3, rows = rows }))
  eq(#lines, 5, "header + 3 + yours")
  ok(lines[4]:find("^3%. P3 "), lines[4])
  ok(lines[5]:find("^6%. P6 "), "your own rank, not 4: " .. lines[5])
  local solo = R.Lines(spec({ solo = true }))
  eq(#solo, 2)
  eq(solo[2], "1. Ana 3.00K (100 DPS, 75%)", "75% of the group, not 100%")
end)

test("Report: no escape codes, no line breaks, at most 255 bytes cut on a UTF-8 boundary", function()
  eq(R.Clean("a|cffff0000b|r\nc"), "a/cffff0000b/r c")
  local long = "ab" .. string.rep("\195\177", 200) -- "ab" + 200 x "n with tilde" (2 bytes each) = 402 bytes
  local cut = R.Clean(long)
  eq(#cut, 254, "byte 255 starts a letter: cut before it")
  eq(cut:byte(#cut), 177, "ends on a whole letter")
  local lines = R.Lines(spec({ subject = string.rep("Z", 400) }))
  ok(#lines[1] <= 255, "header within 255 bytes")
end)
