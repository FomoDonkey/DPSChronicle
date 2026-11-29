-- SavedVariables: defaults, schema, migrations, validation, pruning (docs/PROMPT_MAESTRO.md §9.3).
-- DPSChronicleDB (account): settings, fights, runs, records, diagnostics, errors.
-- DPSChronicleCharDB (character): window positions, pending capture queue, epoch.
local _, WS = ...
local Store = {}
WS.Store = Store

Store.SCHEMA = 1
Store.MAX_TRASH = 300
Store.MAX_NOTABLE = 150
Store.MAX_WORLD = 150 -- open-world fights kept on purpose (elites, rares, dummies; or all, if you chose so)
Store.MAX_RUNS = 100
Store.KEEP_SPELLS = 30 -- the last 30 trash/world fights keep your spells for the breakdown

local DEFAULTS = {
  schema = 1,
  settings = {
    language = "auto",
    role = "auto",          -- "auto" | "DAMAGER" | "HEALER" | "TANK"
    leader = false,         -- "Dirijo grupos": adds the Actions metric
    theme = "obsidian",     -- "obsidian" | "rock" (obsidian on the game's rock texture) | "contrast"
    textScale = 1.0,        -- 0.8 .. 1.5
    barHeight = 18,         -- 14 .. 32
    visibility = "auto",    -- "auto" (meter in group/instance, pill solo) | "always" | "combat" | "hidden"
    chronicle = true,
    insights = true,
    firstNames = true,
    soloMode = false,       -- "Solo yo"
    sounds = true,
    reduceMotion = false,
    threatRow = "auto",     -- "auto" (tanks) | "on" | "off"
    refreshHz = 4,          -- 2 .. 10
    reportLines = 5,        -- 3 .. 10 players in a report to chat ("Share in chat", only on a click)
    companion = false,      -- no meter windows: chronicles, records and threat only
    onboarded = false,
    menuSeen = false,       -- the header's menu button was used once (it glows until then)
    guideSeen = false,      -- the quick guide was shown once (new and existing users)
    saveWorld = "notable", -- open-world fights kept in the history: notable (dummies, elites, rares) | none | all
    collapsed = false,      -- the meter is folded into the pill (header "-" button; click the pill to unfold)
    mutedSpells = {},       -- C2 "do not warn about this spell": [spellKey] = true
    windows = {
      { metric = "DamageDone", session = "current", rows = 5, width = 240 },
    },
  },
  fights = {},              -- array, oldest first
  runs = {},
  records = {},             -- [charKey][encKey][diff][level] = record
  diagnostics = { report = nil, probes = {} },
  errors = {},
}
Store.DEFAULTS = DEFAULTS

local CHAR_DEFAULTS = {
  positions = {},           -- [windowIndex or panel name] = { point, relPoint, x, y, w, h }
  epoch = 1,
  pending = {},             -- capture queue (§4.4.6)
  pill = nil,
}

local function merge(target, defaults)
  for key, value in pairs(defaults) do
    if type(value) == "table" then
      if type(target[key]) ~= "table" then
        target[key] = {}
        -- a list default (windows) is copied whole, not merged key by key
        if #value > 0 then
          for i, item in ipairs(value) do
            target[key][i] = type(item) == "table" and merge({}, item) or item
          end
        end
      end
      if #value == 0 then
        merge(target[key], value)
      end
    elseif target[key] == nil then
      target[key] = value
    end
  end
  return target
end
Store.Merge = merge

local MIGRATIONS = {
  -- [2] = function(db) ... end,
}

local function keep(record, field, kind)
  local value = record[field]
  if value ~= nil and (type(value) ~= kind or value ~= value) then
    record[field] = nil
  end
end

local RANGES = { textScale = { 0.8, 1.5 }, barHeight = { 14, 32 }, refreshHz = { 2, 10 }, reportLines = { 3, 10 } }
local CHOICES = {
  role = { auto = true, DAMAGER = true, HEALER = true, TANK = true },
  theme = { obsidian = true, rock = true, contrast = true },
  visibility = { auto = true, always = true, combat = true, hidden = true },
  threatRow = { auto = true, on = true, off = true },
  saveWorld = { notable = true, none = true, all = true },
}
local METRICS = { DamageDone = true, Dps = true, HealingDone = true, Hps = true, Absorbs = true, Interrupts = true,
  Dispels = true, DamageTaken = true, AvoidableDamageTaken = true, Deaths = true, EnemyDamageTaken = true }
local SESSIONS = { current = true, overall = true, bosses = true, run = true }

function Store.Validate(db)
  local s = db.settings
  for key, value in pairs(DEFAULTS.settings) do
    local current = s[key]
    if key ~= "windows" and key ~= "mutedSpells" then
      if type(current) ~= type(value) or current ~= current or (CHOICES[key] and not CHOICES[key][current]) then
        s[key] = value
      elseif RANGES[key] then
        s[key] = math.max(RANGES[key][1], math.min(RANGES[key][2], current))
      end
    end
  end
  if type(s.mutedSpells) ~= "table" then
    s.mutedSpells = {}
  end
  local windows = {}
  for _, w in ipairs(type(s.windows) == "table" and s.windows or {}) do
    if type(w) == "table" and METRICS[w.metric] then
      if not (SESSIONS[w.session] or type(w.session) == "number") then
        w.session = "current"
      end
      w.rows = math.max(1, math.min(40, tonumber(w.rows) or 5))
      w.width = math.max(160, math.min(600, tonumber(w.width) or 240))
      windows[#windows + 1] = w
    end
    if #windows >= 4 then
      break
    end
  end
  if #windows == 0 then
    windows[1] = merge({}, DEFAULTS.settings.windows[1])
  end
  s.windows = windows
  local code = s.language
  if code ~= "auto" and code ~= "enUS" and not (WS.Locales and WS.Locales[code]) then
    s.language = "auto"
  end
  for i = #db.fights, 1, -1 do
    local f = db.fights[i]
    if type(f) ~= "table" or type(f.id) ~= "string" or type(f.src) ~= "table" then
      table.remove(db.fights, i)
    else
      keep(f, "t", "number")
      keep(f, "dur", "number")
      keep(f, "kind", "string")
      keep(f, "encName", "string")
      keep(f, "grp", "string")
      keep(f, "lvl", "number")
      keep(f, "hpmax", "number")
      keep(f, "inst", "number")
      for _, field in ipairs({ "sids", "sp", "en", "tips", "bossHP", "complete", "subtitle", "casts", "myRecap" }) do
        keep(f, field, "table")
      end
      -- spell lists and enemies, one level down: a damaged sp.me made the pruning throw at every login, and the
      -- history fell back to memory only (review, 2026-11-28)
      local function spellLists(byType)
        for t, list in pairs(byType) do
          if type(list) ~= "table" then
            byType[t] = nil
          else
            for j = #list, 1, -1 do
              if type(list[j]) ~= "table" or type(list[j].total) ~= "number" then
                table.remove(list, j)
              end
            end
          end
        end
      end
      if f.sp then
        keep(f.sp, "me", "table")
        keep(f.sp, "top", "table")
        spellLists(f.sp.me or {})
        for k, byType in pairs(f.sp.top or {}) do
          if type(byType) ~= "table" then
            f.sp.top[k] = nil
          else
            spellLists(byType)
          end
        end
      end
      for j = #(f.en or {}), 1, -1 do
        if type(f.en[j]) ~= "table" or type(f.en[j].tot) ~= "number" then
          table.remove(f.en, j)
        end
      end
      -- every source row: a table with a table of numeric totals (a bad row broke every repaint, audit)
      for k, row in pairs(f.src) do
        if type(row) ~= "table" or type(row.tot) ~= "table" then
          f.src[k] = nil
        else
          for t, v in pairs(row.tot) do
            if type(v) ~= "number" or v ~= v then
              row.tot[t] = nil
            end
          end
          keep(row, "n", "string")
          keep(row, "c", "string")
          keep(row, "d", "table")
        end
      end
    end
  end
  Store.ValidateRecords(db)
  if type(db.trace) ~= "table" then
    db.trace = nil
  end
  for i = #db.runs, 1, -1 do
    if type(db.runs[i]) ~= "table" then
      table.remove(db.runs, i)
    end
  end
  if type(db.records) ~= "table" then
    db.records = {}
  end
  for i = #db.errors, 1, -1 do
    if type(db.errors[i]) ~= "table" or type(db.errors[i].text) ~= "string" then
      table.remove(db.errors, i)
    end
  end
  if type(db.diagnostics.probes) ~= "table" then
    db.diagnostics.probes = {}
  end
end

-- records[char][enc][diff][level] = { dps, wins, ult = { {dps, t} } }: every level checked (a bad node used to stop
-- the fight from being stored at all, audit)
function Store.ValidateRecords(db)
  if type(db.records) ~= "table" then
    db.records = {}
    return
  end
  local function tableOnly(t)
    for k, v in pairs(t) do
      if type(v) ~= "table" then
        t[k] = nil
      end
    end
  end
  tableOnly(db.records)
  for _, byEnc in pairs(db.records) do
    tableOnly(byEnc)
    for _, byDiff in pairs(byEnc) do
      tableOnly(byDiff)
      for _, byLevel in pairs(byDiff) do
        tableOnly(byLevel)
        for _, b in pairs(byLevel) do
          keep(b, "dps", "number")
          keep(b, "wins", "number")
          keep(b, "t", "number")
          if type(b.ult) ~= "table" then
            b.ult = {}
          end
          for i = #b.ult, 1, -1 do
            if type(b.ult[i]) ~= "table" or type(b.ult[i].dps) ~= "number" then
              table.remove(b.ult, i)
            end
          end
        end
      end
    end
  end
end

local ANCHORS = { TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true, RIGHT = true,
  BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true }

function Store.ValidateChar(char)
  for key, p in pairs(char.positions) do
    -- anchor names must be real anchors: a bad one made SetPoint throw and aborted the meter's setup (audit)
    if type(p) ~= "table" or not ANCHORS[p[1]] or not ANCHORS[p[2]] or type(p[3]) ~= "number"
      or type(p[4]) ~= "number" or p[3] ~= p[3] or p[4] ~= p[4] then
      char.positions[key] = nil
    end
  end
  if type(char.epoch) ~= "number" or char.epoch ~= char.epoch then
    char.epoch = 1
  end
  local v = char.visit
  if v ~= nil and (type(v) ~= "table" or type(v.inst) ~= "number" or type(v.since) ~= "number"
    or type(v.entered) ~= "number" or (v.killed ~= nil and type(v.killed) ~= "table")
    or (v.left ~= nil and type(v.left) ~= "number") or (v.wipes ~= nil and type(v.wipes) ~= "table")) then
    char.visit = nil -- the current dungeon run (History); a damaged one just starts a new run
  end
  if char.seen ~= nil and (type(char.seen) ~= "table" or type(char.seen.ids) ~= "table") then
    char.seen = nil -- rebuilt on the next event
  end
  for i = #char.pending, 1, -1 do
    local p = char.pending[i]
    if type(p) ~= "table" or type(p.sid) ~= "number" or type(p.epoch) ~= "number" then
      table.remove(char.pending, i)
    end
  end
end

-- Tiered retention (§9.3): trash and PvP keep the last 300, open-world fights the last 150, bosses the last 150;
-- records are never pruned.
-- Only out of combat.
function Store:Prune()
  local db = WS.db
  if not db then
    return
  end
  local trash, world, notable = 0, 0, 0
  local run = WS.char and WS.char.visit -- the current dungeon run (History), also right after login
  for i = #db.fights, 1, -1 do
    local f = db.fights[i]
    if f.kind == "world" then
      -- open-world fights kept on purpose (elites, rares, dummies: notable): their own pool, spells kept. They shared
      -- the trash pool and lost their breakdown after one dungeon run (review, 2026-11-28)
      world = world + 1
      if world > Store.MAX_WORLD then
        table.remove(db.fights, i)
      end
    elseif f.kind == "trash" or f.kind == "pvp" then -- PvP never takes boss slots (audit)
      trash = trash + 1
      if trash > Store.MAX_TRASH then
        table.remove(db.fights, i)
      elseif trash > Store.KEEP_SPELLS and f.sp and f.sp.me and next(f.sp.me)
        and not (run and f.inst == run.inst and (f.t or 0) >= (run.since or 0)) then -- "This dungeon" adds up your spells of the whole run
        f.sp.me = {} -- older trash keeps totals only (§9.3)
      end
    else
      notable = notable + 1
      if notable > Store.MAX_NOTABLE then
        table.remove(db.fights, i)
      end
    end
  end
  while #db.runs > Store.MAX_RUNS do
    table.remove(db.runs, 1)
  end
end

function Store:Init()
  DPSChronicleDB = type(DPSChronicleDB) == "table" and DPSChronicleDB or {}
  DPSChronicleCharDB = type(DPSChronicleCharDB) == "table" and DPSChronicleCharDB or {}
  local db = DPSChronicleDB
  local from = tonumber(db.schema) or Store.SCHEMA
  for version = from + 1, Store.SCHEMA do
    if MIGRATIONS[version] then
      WS.SafeCall("migration " .. version, MIGRATIONS[version], db)
    end
  end
  merge(db, DEFAULTS)
  Store.Validate(db)
  db.schema = Store.SCHEMA
  merge(DPSChronicleCharDB, CHAR_DEFAULTS)
  Store.ValidateChar(DPSChronicleCharDB)
  WS.db = db
  WS.char = DPSChronicleCharDB
  WS.settings = db.settings
  Store:Prune()
end

-- Last resort if Init failed: in-memory defaults so the addon still works this session. What was saved is NEVER
-- replaced (SafeLoot lesson: a fallback that assigns the saved variable erases the player's data at logout).
function Store:Fallback()
  self.failed = true
  WS.db, WS.char = merge({}, DEFAULTS), merge({}, CHAR_DEFAULTS)
  WS.settings = WS.db.settings
  if type(DPSChronicleDB) ~= "table" then
    DPSChronicleDB = WS.db
  end
  if type(DPSChronicleCharDB) ~= "table" then
    DPSChronicleCharDB = WS.char
  end
end

function Store:Setting(key)
  return WS.settings and WS.settings[key]
end

function Store:SetSetting(key, value)
  if WS.settings then
    WS.settings[key] = value
    WS:Fire("SETTING_CHANGED", key, value)
  end
end
