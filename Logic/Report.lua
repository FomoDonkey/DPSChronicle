-- Chat reports (docs/PROMPT_MAESTRO.md §5.11). PURE: plain rows in, chat lines out. UI/Share.lua finds the channels,
-- sends the lines and decides when sharing is allowed (one click, settled numbers, never in combat).
-- Every line is plain text: a "|" starts an escape code and the game refuses the whole line. One line each, at most
-- 255 bytes, cut on a UTF-8 boundary (a cut "n with tilde" is an invalid line). The first line always starts with the
-- addon's name, never translated: whoever reads the report in chat knows what to search for.
local _, WS = ...
local Report = {}
WS.Report = Report

local Format = WS.Format

Report.BRAND = "DPS Chronicle"
Report.MAX_BYTES = 255
Report.DEFAULT_LINES = 5

-- At most `max` bytes, never splitting a UTF-8 character.
function Report.Cut(text, max)
  if #text <= max then
    return text
  end
  local cut = max
  while cut > 0 do
    local b = text:byte(cut + 1) -- the first byte left out must start a character (not 10xxxxxx)
    if not b or b < 128 or b >= 192 then
      break
    end
    cut = cut - 1
  end
  return text:sub(1, cut)
end

-- One plain chat line: no escape codes, no control characters, no line breaks.
function Report.Clean(text)
  text = tostring(text or "")
  text = text:gsub("|", "/")
  text = text:gsub("[%z\1-\31\127]", " ")
  text = text:gsub("  +", " ")
  text = text:gsub("^ ", ""):gsub(" $", "")
  return Report.Cut(text, Report.MAX_BYTES)
end

-- "DPS Chronicle - Damage done: Hogger (1:23)"
function Report.Header(spec)
  local head = Report.BRAND .. " - " .. (spec.title or "")
  if type(spec.subject) == "string" and spec.subject ~= "" then
    head = head .. ": " .. spec.subject
  end
  if type(spec.dur) == "number" and spec.dur > 0 then
    head = head .. " (" .. Format.Duration(spec.dur) .. ")"
  end
  return Report.Clean(head)
end

-- One row: "1. Ana 84.3K (1.20K DPS, 45%)", "1. Ana 1.20K DPS (84.3K, 45%)", "1. Ana 5" or "1. Ana 1:23" (death time).
-- A hidden name becomes "Player 2 (Priest)": never an empty name, never a secret.
function Report.Row(spec, rank, r, pct)
  local name = r.name
  if type(name) ~= "string" or name == "" then
    name = string.format(spec.hidden or "Player %d", rank)
    if type(r.className) == "string" and r.className ~= "" then
      name = name .. " (" .. r.className .. ")"
    end
  end
  local value
  local kind = spec.kind
  local amount = type(r.value) == "number" and r.value == r.value and r.value or 0
  if kind == "deaths" then
    value = (type(r.deathT) == "number" and r.deathT >= 0) and Format.Duration(r.deathT) or "-"
  elseif kind == "count" then
    value = tostring(math.floor(amount + 0.5))
  else
    local dur = (type(spec.dur) == "number" and spec.dur > 0) and spec.dur or nil
    local perSec = dur and amount / dur
    local unit = spec.unit or ""
    local extra = {}
    if kind == "perSecond" and perSec then
      value = Format.Abbrev(perSec) .. " " .. unit
      extra[#extra + 1] = Format.Abbrev(amount)
    else
      value = Format.Abbrev(amount)
      if perSec then
        extra[#extra + 1] = Format.Abbrev(perSec) .. " " .. unit
      end
    end
    if type(pct) == "string" and pct ~= "" and pct ~= "-" then
      extra[#extra + 1] = pct
    end
    if #extra > 0 then
      value = value .. " (" .. table.concat(extra, ", ") .. ")"
    end
  end
  return Report.Clean(rank .. ". " .. name .. " " .. value)
end

-- spec = { title, subject, dur, kind = "amount" | "perSecond" | "count" | "deaths", unit, hidden = "Player %d",
--   rows = { { name, className, value, me, deathT }, ... } (all of them, already sorted), lines = N, solo = bool }
-- Returns the header plus the top N rows; your row is added after them when you are lower ("only me": yours alone).
-- Percentages are of the whole list, so "only me" still shows your real share.
function Report.Lines(spec)
  local out = { Report.Header(spec) }
  local rows = spec.rows or {}
  local values = {}
  for i, r in ipairs(rows) do
    values[i] = (type(r.value) == "number" and r.value == r.value) and r.value or 0
  end
  local pcts = (spec.kind == "amount" or spec.kind == "perSecond") and Format.ListPercents(values) or {}
  local n = math.max(1, math.min(40, math.floor(tonumber(spec.lines) or Report.DEFAULT_LINES)))
  local myIndex
  for i, r in ipairs(rows) do
    if r.me then
      myIndex = i
      break
    end
  end
  local function add(i)
    out[#out + 1] = Report.Row(spec, i, rows[i], pcts[i])
  end
  if spec.solo then
    if myIndex then
      add(myIndex)
    end
  else
    for i = 1, math.min(n, #rows) do
      add(i)
    end
    if myIndex and myIndex > n then
      add(myIndex)
    end
  end
  return out
end
