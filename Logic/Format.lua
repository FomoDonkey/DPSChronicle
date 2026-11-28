-- Number, time and percentage formatting (docs/PROMPT_MAESTRO.md §6.4). PURE except Format.Display, which calls the
-- game's AbbreviateNumbers (accepts secrets) so live and final values use the SAME formatter and nothing jumps.
local _, WS = ...
local Format = {}
WS.Format = Format

-- 3 significant figures: 8.43K / 84.3K / 843K / 1.23M / 12.3M / 123M. Order: largest to smallest (API docs).
-- significandDivisor * fractionDivisor = the named order (1e3, 1e6, 1e9).
Format.BREAKPOINTS = {
  { breakpoint = 1e11, abbreviation = "B", significandDivisor = 1e9, fractionDivisor = 1, abbreviationIsGlobal = false },
  { breakpoint = 1e10, abbreviation = "B", significandDivisor = 1e8, fractionDivisor = 10, abbreviationIsGlobal = false },
  { breakpoint = 1e9, abbreviation = "B", significandDivisor = 1e7, fractionDivisor = 100, abbreviationIsGlobal = false },
  { breakpoint = 1e8, abbreviation = "M", significandDivisor = 1e6, fractionDivisor = 1, abbreviationIsGlobal = false },
  { breakpoint = 1e7, abbreviation = "M", significandDivisor = 1e5, fractionDivisor = 10, abbreviationIsGlobal = false },
  { breakpoint = 1e6, abbreviation = "M", significandDivisor = 1e4, fractionDivisor = 100, abbreviationIsGlobal = false },
  { breakpoint = 1e5, abbreviation = "K", significandDivisor = 1e3, fractionDivisor = 1, abbreviationIsGlobal = false },
  { breakpoint = 1e4, abbreviation = "K", significandDivisor = 1e2, fractionDivisor = 10, abbreviationIsGlobal = false },
  { breakpoint = 1e3, abbreviation = "K", significandDivisor = 1e1, fractionDivisor = 100, abbreviationIsGlobal = false },
  -- below 1,000: whole numbers. Without this the game printed "993.78" (seen in the real client, 2026-11-28),
  -- and live per-second values (secret, so we cannot round them ourselves) would show decimals too.
  { breakpoint = 0, abbreviation = "", significandDivisor = 1, fractionDivisor = 1, abbreviationIsGlobal = false },
}

-- Pure version of the same rules (tests, history, chat reports). Truncates, like the game.
function Format.Abbrev(n)
  if type(n) ~= "number" or n ~= n then
    return "-"
  end
  local sign = n < 0 and "-" or ""
  n = math.abs(n)
  for _, b in ipairs(Format.BREAKPOINTS) do
    if n >= b.breakpoint then
      local significand = math.floor(n / b.significandDivisor)
      local decimals = b.fractionDivisor >= 100 and 2 or (b.fractionDivisor >= 10 and 1 or 0)
      local value = significand / b.fractionDivisor
      return sign .. string.format("%." .. decimals .. "f", value) .. b.abbreviation
    end
  end
  return sign .. tostring(math.floor(n))
end

local options
local function abbrevOptions()
  if options then
    return options
  end
  options = { breakpointData = Format.BREAKPOINTS }
  if CreateAbbreviateConfig then
    local ok, config = pcall(CreateAbbreviateConfig, Format.BREAKPOINTS)
    if ok and config then
      options = { config = config }
    end
  end
  return options
end

-- Formatter for anything shown in a row (value may be secret). Never compares or computes with v.
function Format.Display(v)
  if AbbreviateNumbers then
    local ok, text = pcall(AbbreviateNumbers, v, abbrevOptions())
    if ok then
      return text
    end
    -- options rejected (P3b): the game's default abbreviation still accepts secrets
    ok, text = pcall(AbbreviateNumbers, v)
    if ok then
      return text
    end
  end
  if WS.Secret and WS.Secret.is(v) then
    return "?"
  end
  return Format.Abbrev(v)
end

-- m:ss (or h:mm:ss)
function Format.Duration(seconds)
  if type(seconds) ~= "number" or seconds ~= seconds or seconds < 0 then
    return "-"
  end
  seconds = math.floor(seconds + 0.5)
  local h = math.floor(seconds / 3600)
  local m = math.floor((seconds % 3600) / 60)
  local s = seconds % 60
  if h > 0 then
    return string.format("%d:%02d:%02d", h, m, s)
  end
  return string.format("%d:%02d", m, s)
end

-- A single percentage: one decimal below 10 %, integers above.
function Format.Pct(fraction)
  if type(fraction) ~= "number" or fraction ~= fraction then
    return "-"
  end
  local p = fraction * 100
  if p > 0 and p < 1 then
    return "<1%"
  end
  if p < 10 then
    return string.format("%.1f%%", p)
  end
  return string.format("%d%%", math.floor(p + 0.5))
end

-- Integer percentages for a list that add up to exactly 100 (largest remainder). Values < 1 % show "<1%".
-- Returns an array of strings in the same order as `amounts`.
function Format.ListPercents(amounts)
  local total = 0
  for _, a in ipairs(amounts) do
    total = total + math.max(0, a)
  end
  local out = {}
  if total <= 0 then
    for i = 1, #amounts do
      out[i] = "-"
    end
    return out, {}
  end
  local floors, rest, sum = {}, {}, 0
  for i, a in ipairs(amounts) do
    local exact = math.max(0, a) / total * 100
    floors[i] = math.floor(exact)
    rest[#rest + 1] = { i = i, r = exact - floors[i] }
    sum = sum + floors[i]
  end
  table.sort(rest, function(x, y)
    if x.r == y.r then
      return x.i < y.i
    end
    return x.r > y.r
  end)
  for k = 1, 100 - sum do
    local entry = rest[k]
    if entry then
      floors[entry.i] = floors[entry.i] + 1
    end
  end
  for i, a in ipairs(amounts) do
    if floors[i] == 0 and a > 0 then
      out[i] = "<1%"
    else
      out[i] = floors[i] .. "%"
    end
  end
  return out, floors
end

-- "Nombre Apellido" -> "Nombre"; also drops "-Realm". Readable strings only.
-- A first word of 2 letters or fewer ("La Sombra", "El Peregrino") keeps both words: "La" alone says nothing
-- (seen in the real client, 2026-11-28).
function Format.FirstName(full)
  if type(full) ~= "string" or full == "" then
    return full
  end
  local name = full:match("^([^%-]+)") or full
  -- explicit ASCII space, not %S: %s depends on the C locale and can split UTF-8 bytes (SafeLoot lesson)
  local first, second = name:match("^([^ ]+) ([^ ]+)")
  if not first then
    return name
  end
  local _, letters = first:gsub("[^\128-\191]", "") -- UTF-8 characters, not bytes
  if letters <= 2 then -- "La", "El", "Le", "De": articles, not names ("Ana" stays "Ana")
    return first .. " " .. second
  end
  return first
end
