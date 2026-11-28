-- Personal records (docs/PROMPT_MAESTRO.md §5.10, C3/M1). PURE: works on the records table it is given.
-- Key: [charKey][encKey][diff][level]. Queries use the window [L-2, L]. Only victories count; defeats never.
-- No HPS records for healers (HPS rises when the group takes more damage: not an improvement signal).
local _, WS = ...
local Records = {}
WS.Records = Records

local LAST = 10

function Records.EncKey(rec)
  if rec.enc then
    return "e" .. tostring(rec.enc)
  end
  local top
  for _, e in ipairs(rec.en or {}) do
    if e.id and (not top or (e.tot or 0) > (top.tot or 0)) then
      top = e
    end
  end
  return top and ("c" .. tostring(top.id)) or nil
end

local function bucket(db, charKey, encKey, diff, level, create)
  local c = db[charKey]
  if not c then
    if not create then return nil end
    c = {}
    db[charKey] = c
  end
  local e = c[encKey]
  if not e then
    if not create then return nil end
    e = {}
    c[encKey] = e
  end
  local d = e[tostring(diff or 0)]
  if not d then
    if not create then return nil end
    d = {}
    e[tostring(diff or 0)] = d
  end
  local l = d[level or 0]
  if not l and create then
    l = { wins = 0, ult = {} }
    d[level or 0] = l
  end
  return l
end

-- Best and history over the level window [L-2, L].
function Records.Query(db, charKey, encKey, diff, level)
  local out = { wins = 0, best = nil, last = {} }
  if not (charKey and encKey) then
    return out
  end
  for l = (level or 0) - 2, (level or 0) do
    local b = bucket(db, charKey, encKey, diff, l, false)
    if b then
      out.wins = out.wins + (b.wins or 0)
      if b.dps and (not out.best or b.dps > out.best.dps) then
        out.best = b
      end
      for _, v in ipairs(b.ult or {}) do
        out.last[#out.last + 1] = v
      end
    end
  end
  table.sort(out.last, function(a, b) return (a.t or 0) > (b.t or 0) end)
  return out
end

local function median(values)
  if #values == 0 then
    return nil
  end
  local s = {}
  for i, v in ipairs(values) do
    s[i] = v
  end
  table.sort(s)
  local n = #s
  if n % 2 == 1 then
    return s[(n + 1) / 2]
  end
  return (s[n / 2] + s[n / 2 + 1]) / 2
end
Records.Median = median

-- Context for the chronicle BEFORE adding this fight: previous best, median of the last 5 victories, wins.
function Records.Context(db, charKey, rec, role)
  local encKey = Records.EncKey(rec)
  local q = Records.Query(db, charKey, encKey, rec.diff, rec.lvl)
  local last5 = {}
  for i = 1, math.min(5, #q.last) do
    last5[i] = q.last[i].dps
  end
  return { encKey = encKey, wins = q.wins, best = q.best, median5 = median(last5), n5 = #last5, healer = role == "HEALER" }
end

-- Adds a victory. Returns { record = true/false, previous = old best dps }.
function Records.Add(db, charKey, rec, role, myDps, extra)
  if not rec.ok or not charKey or role == "HEALER" or type(myDps) ~= "number" or myDps <= 0 then
    return { record = false }
  end
  local encKey = Records.EncKey(rec)
  if not encKey then
    return { record = false }
  end
  local before = Records.Query(db, charKey, encKey, rec.diff, rec.lvl)
  -- read the previous best BEFORE the bucket is updated (the query returns the bucket itself)
  local previous = before.best and before.best.dps
  local firstWin = before.wins == 0
  local b = bucket(db, charKey, encKey, rec.diff, rec.lvl or 0, true)
  b.wins = (b.wins or 0) + 1
  table.insert(b.ult, 1, { dps = myDps, t = rec.t })
  while #b.ult > LAST do
    table.remove(b.ult)
  end
  local isRecord = previous ~= nil and myDps > previous
  if not b.dps or myDps > b.dps then
    b.dps = myDps
    b.t = rec.t
    b.dur = rec.dur
    b.fight = rec.id
    b.name = rec.encName
    b.sp = extra and extra.sp or nil
    b.idle = extra and extra.idle or nil
  end
  return { record = isRecord, previous = previous, first = firstWin }
end
