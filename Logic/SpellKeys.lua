-- Spell identity across ranks (docs/PROMPT_MAESTRO.md §4.1): Forever has spell ranks (one spellID per rank), so a
-- spell is keyed by its normalised NAME, plus the pet/guardian name (creatureName) when there is one. PURE.
local _, WS = ...
local SpellKeys = {}
WS.SpellKeys = SpellKeys

-- ASCII-only lowercase (string.lower depends on the C locale and can break UTF-8: SafeLoot lesson).
local function lowerAscii(s)
  return (s:gsub("[A-Z]", function(c) return string.char(c:byte() + 32) end))
end

function SpellKeys.Normalize(name)
  if type(name) ~= "string" or name == "" then
    return nil
  end
  -- drop a trailing rank marker if the client adds one ("(Rank 3)", "(Rango 3)")
  local base = name:gsub("%s*%(%a+ %d+%)$", "")
  return lowerAscii(base)
end

-- key for a spell row: "name" or "name|pet"
function SpellKeys.Key(name, pet)
  local n = SpellKeys.Normalize(name)
  if not n then
    return nil
  end
  if type(pet) == "string" and pet ~= "" then
    return n .. "|" .. pet
  end
  return n
end

-- Merges a list of spell rows { id, name, total, aps, pet, overkill, avoid, deadly, casts } by key.
-- Returns rows sorted by total desc: { key, name, ids = {...}, total, aps, pet, overkill, avoid, deadly, ranks }
-- The attacker ("other" unit, damage taken) is part of the key and is kept: 0.1.5 dropped it, so the Attackers tab
-- would have shown every attacker as "Unknown" (audit, 2026-11-28).
-- Stored compactly: avoid/deadly only when true, overkill only when > 0, ranks only when > 1 (SavedVariables size).
function SpellKeys.Merge(spells, byAttacker)
  local byKey, out = {}, {}
  for _, sp in ipairs(spells or {}) do
    local k = SpellKeys.Key(sp.name, sp.pet) or ("#" .. tostring(sp.id))
    if byAttacker and type(sp.other) == "string" and sp.other ~= "" then
      k = k .. "@" .. sp.other
    end
    local row = byKey[k]
    if not row then
      row = { key = k, name = sp.name, ids = {}, total = 0, aps = 0, pet = sp.pet, other = byAttacker and sp.other or nil }
      byKey[k] = row
      out[#out + 1] = row
    end
    local known = false
    for _, id in ipairs(row.ids) do
      if id == sp.id then known = true end
    end
    if not known then
      row.ids[#row.ids + 1] = sp.id
    end
    row.total = row.total + (sp.total or 0)
    row.aps = row.aps + (sp.aps or 0)
    if (sp.overkill or 0) > 0 then
      row.overkill = (row.overkill or 0) + sp.overkill
    end
    if sp.avoid == true then row.avoid = true end
    if sp.deadly == true then row.deadly = true end
  end
  for _, row in ipairs(out) do
    if #row.ids > 1 then
      row.ranks = #row.ids
    end
  end
  table.sort(out, function(a, b)
    if a.total == b.total then
      return a.key < b.key
    end
    return a.total > b.total
  end)
  return out
end
