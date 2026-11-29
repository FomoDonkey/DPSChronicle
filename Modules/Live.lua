-- The row painter (docs/PROMPT_MAESTRO.md §5.1, §5.2, §10.2). Decides what each window shows (live, readable, stored
-- record or empty) and paints rows, footer, header, ghost and tooltips. Together with Threat.lua it is the ONLY code
-- that hands values that may be secret to UI/SecretSink.lua. A possibly-secret API field appears here only as an
-- argument of a SetLive* call or inside Secret.read/num/is (lint, tests/run.py).
local _, WS = ...
local Live = WS:NewModule("Live")
WS.Live = Live

local API, Secret, State, Format, Snapshot, Theme = WS.API, WS.Secret, WS.State, WS.Format, WS.Snapshot, WS.Theme
local read, num = Secret.read, Secret.num
local L = WS.L
local EMPTY = {} -- shared, never written

Live.perf = { n = 0, sum = 0, max = 0, samples = {} }

local function clock()
  return debugprofilestop and debugprofilestop() or (WS.Now() * 1000)
end

-- One API read per (sessionType, meterType) per refresh, shared by every window (§9.5).
local cache = {}
local function readSession(stype, typeKey)
  local k = tostring(stype) .. ":" .. typeKey
  local v = cache[k]
  if v == nil then
    v = API.SessionByType(stype, API.Type[typeKey]) or false
    cache[k] = v
  end
  return v or nil
end

local function firstName(name)
  if WS.settings.firstNames then
    return Format.FirstName(name)
  end
  return name
end

-- Views ----------------------------------------------------------------------------------------------------------------
local function storedFight(id)
  for i = #WS.db.fights, 1, -1 do
    if WS.db.fights[i].id == id then
      return WS.db.fights[i]
    end
  end
end

function Live:View(win)
  local demo = WS.Demo and WS.Demo:View()
  if demo then
    return demo
  end
  local session = win.cfg.session
  local ST = API.SessionType
  if session == "current" then
    local chip, badges = State:ChipCurrent()
    if chip == "UNAVAILABLE" then
      local _, reason = API.MeterAvailable()
      return { mode = "empty", chip = chip, text = L.EMPTY_UNAVAILABLE .. (reason and reason ~= "" and (" (" .. reason .. ")") or "") }
    elseif chip == "EMPTY" then
      return { mode = "empty", chip = "EMPTY", text = L.EMPTY_NO_FIGHTS }
    elseif chip == "PREVIOUS" then
      return { mode = "record", chip = "PREVIOUS", rec = WS.History:LastShown(), badges = { previous = true } }
    elseif chip == "FINAL" then
      local f = State:FightOf(State.S)
      if f and f.record then
        return { mode = "record", chip = "FINAL", rec = f.record, badges = badges, fight = f }
      end
      return { mode = "live", chip = "FINAL", stype = ST.Current, badges = { notSaved = true } }
    end
    return { mode = "live", chip = chip, stype = ST.Current, badges = badges }
  elseif session == "overall" then
    return { mode = "live", chip = State:ChipOverall(), stype = ST.Overall }
  elseif session == "bosses" or session == "run" then
    if not State.R then
      return { mode = "live", chip = "LIVE", stype = ST.Current, subtitle = L.SESSION_WILL_ADD }
    end
    local rec
    if session == "bosses" then
      rec = WS.History:BossesOfVisit()
    else
      rec = WS.History:WholeRun()
    end
    if rec then
      return { mode = "record", chip = "FINAL", rec = rec }
    end
    return { mode = "empty", chip = "EMPTY", text = session == "bosses" and L.EMPTY_NO_BOSSES or L.EMPTY_NO_RUN }
  elseif type(session) == "string" and (session:find("^pastrun:") or session:find("^pastboss:")) then
    -- a finished run (0.3.1): whole or its bosses; gone (history cleared) -> back to the current fight
    local bossesOnly = session:find("^pastboss:") ~= nil
    local rec = WS.History:PastRunRecord(session:sub(bossesOnly and 10 or 9), bossesOnly)
    if rec then
      return { mode = "record", chip = "FINAL", rec = rec }
    end
    win.cfg.session = "current"
    return Live:View(win)
  elseif type(session) == "string" and session:find("^fight:") then
    local rec = storedFight(session:sub(7))
    if rec then
      return { mode = "record", chip = "FINAL", rec = rec }
    end
    win.cfg.session = "current"
    return Live:View(win)
  end
  return { mode = "empty", chip = "EMPTY", text = L.EMPTY_NO_FIGHTS }
end

-- Rows: live (possibly secret) -------------------------------------------------------------------------------------------
local function hideRow(row)
  if row:IsShown() then
    row:Hide()
  end
  row.lastClass, row.lastMe = nil, nil
end

-- Per-second unit of a metric's footer: shields and damage taken are not "DPS".
function Live.Unit(typeKey)
  if typeKey == "HealingDone" or typeKey == "Absorbs" then
    return L.UNIT_HPS
  elseif typeKey == "DamageDone" or typeKey == "EnemyDamageTaken" then
    return L.UNIT_DPS
  end
  return L.UNIT_PER_SEC
end

-- Rank labels built once ("1.", "2.", ...): no string building on every refresh.
local RANK_TEXT = {}
for i = 1, 40 do
  RANK_TEXT[i] = i .. "."
end

-- Plain (never secret) text that only changes now and then: set it only when it changes.
local function setPlain(region, text)
  if region.wsText ~= text then
    region.wsText = text
    region:SetText(text)
  end
end
Live.SetPlain = setPlain

local function setRank(row, rank)
  if row.rankShown ~= rank then
    row.rankShown = rank
    row.rank:SetText(RANK_TEXT[rank] or (rank .. "."))
  end
end

-- One reusable table per row describes what the row shows (read by clicks and tooltips).
local function describe(row, live, index, me, class, rec, key, name, enemy)
  local s = row.source
  if not s then
    s = {}
    row.source = s
  end
  s.live, s.index, s.me, s.class, s.record, s.key, s.name = live, index, me, class, rec, key, name
  s.enemy = enemy and true or false
end

local function paintLiveRow(win, row, src, raw, m, rank)
  -- documented NeverSecret, read defensively anyway (Forever already contradicted the docs for specIconID)
  local class = read(src.classFilename)
  local me = read(src.isLocalPlayer) == true
  local snap = row.lastClass ~= class or row.lastMe ~= me
  row.lastClass, row.lastMe = class, me
  WS.Meter:ColorRow(row, class, me, win.cfg.metric == "EnemyDamageTaken")
  setRank(row, rank)
  local nm = src.name
  row.name.wsText = nil -- text set through the sink is not tracked by setPlain
  if Secret.is(nm) then
    row:SetLiveName(nm)
  elseif win.cfg.metric == "EnemyDamageTaken" then
    row:SetLiveName(nm or "?") -- "first names only" is for players, not "Cazador Roca Negra"
  else
    row:SetLiveName(firstName(nm) or "?")
  end
  local readable = num(src.totalAmount, nil) ~= nil and num(raw.totalAmount, nil) ~= nil
  if m.deaths then
    local t = num(src.deathTimeSeconds, nil)
    setPlain(row.value, t and t >= 0 and Format.Duration(t) or "-")
    setPlain(row.sec, "")
    row.showPct = false
    row:SetLiveBar(1, 1, true)
    row:SetLiveShare(0, 1) -- the share thread of the metric shown before stayed under the death rows
  else
    row.value.wsText, row.sec.wsText = nil, nil
    if m.perSecond then
      row:SetLiveValue(src.amountPerSecond)
      row:SetLiveSecondary(src.totalAmount)
    else
      row:SetLiveValue(src.totalAmount)
      if m.count then
        setPlain(row.sec, "")
      else
        row:SetLiveSecondary(src.amountPerSecond)
      end
    end
    row:SetLiveBar(src.totalAmount, raw.maxAmount, snap)
    row:SetLiveShare(src.totalAmount, raw.totalAmount)
    row.showPct = readable and not m.count
    if row.showPct then
      local total = num(raw.totalAmount, 0)
      setPlain(row.pct, total > 0 and Format.Pct(num(src.totalAmount, 0) / total) or "-")
    end
  end
  if row.badgeShown then
    row.badge:Hide()
    row.badgeShown = false
  end
  WS.Meter:LayoutRow(win, row)
  describe(row, true, rank, me, class, nil, nil, nil, win.cfg.metric == "EnemyDamageTaken")
  if not row:IsShown() then
    row:Show()
  end
end

function Live:PaintLive(win, view)
  local m = WS.Meter.METRICS[win.cfg.metric]
  local raw = readSession(view.stype, m.type)
  local sources = raw and raw.combatSources
  if type(sources) ~= "table" then
    sources = EMPTY
  end
  local count = #sources
  local rows = win.cfg.rows
  local myIndex
  for i = 1, count do
    if read(sources[i].isLocalPlayer) == true then
      myIndex = i
      break
    end
  end
  local solo = WS.settings.soloMode
  local ghostRow
  for i = 1, rows do
    local row = win.rows[i]
    -- which source goes in row i: yours only (solo), or the game order with your row pinned last if hidden (§5.1)
    local idx
    if solo then
      idx = (i == 1) and myIndex or nil
    elseif i <= count then
      idx = i
      if i == rows and rows > 1 and myIndex and myIndex > rows then
        idx = myIndex
      end
    end
    if row and idx then
      paintLiveRow(win, row, sources[idx], raw, m, idx)
      if idx == myIndex then
        ghostRow = row
      end
    elseif row then
      hideRow(row)
    end
  end
  -- "only me" and you are not in this list (enemies, often interrupts or deaths): say so, not a blank window
  local nothing = count == 0 or (solo and not myIndex)
  if nothing then
    setPlain(win.empty, count == 0 and (State.R and L.EMPTY_NO_DATA or L.EMPTY_WAITING)
      or (L["EMPTY_" .. m.type] or L.EMPTY_NO_DATA))
  end
  win.empty:SetShown(nothing)
  -- footer
  setPlain(win.foot.name, L.FOOT_GROUP)
  if raw then
    win.foot.value.wsText = nil
    win.foot:SetLiveValue(raw.totalAmount)
  else
    setPlain(win.foot.value, "-")
  end
  local total = raw and num(raw.totalAmount, nil)
  local dur = API.Duration(view.stype)
  if total and dur and dur > 0 and not m.count and not m.deaths then
    setPlain(win.foot.right, Format.Abbrev(total / dur) .. " " .. Live.Unit(m.type))
  else
    setPlain(win.foot.right, view.subtitle or "")
  end
  -- the ghost compares the CURRENT fight with your record: never the overall total (it sat pinned past the mark)
  local current = view.stype == API.SessionType.Current
  Live:PaintGhost(win, current and ghostRow or nil, current and myIndex and sources[myIndex] or nil, m)
  return dur
end

-- Ghost of your record (§5.1): drawn by the game from your secret total; we only compute the expected total.
function Live:PaintGhost(win, row, src, m)
  if not row or not src or m.type ~= "DamageDone" then
    row = nil -- another metric: your row's ghost goes too (it stayed frozen after Damage -> Healing)
  end
  for _, r in ipairs(win.rows) do
    if r ~= row and r.ghostShown then
      r.ghost:Hide()
      r.ghostShown = false
    end
  end
  if not row then
    return
  end
  local best = Live:RecordForCurrentFight()
  local elapsed = API.Duration(API.SessionType.Current)
  if not best or not elapsed or elapsed < 10 then
    if row.ghostShown then
      row.ghost:Hide()
      row.ghostShown = false
    end
    return
  end
  row:SetLiveGhost(src.totalAmount, best * elapsed * 2)
  if not row.ghostShown then
    row.ghost:Show()
    row.ghostShown = true
  end
end

function Live:RecordForCurrentFight()
  local f = State:CurrentEncounterFight()
  if not f or not f.enc or not f.enc.id then
    return nil
  end
  if f.ghostBest == nil then
    local q = WS.Records.Query(WS.db.records, WS.History:CharKey(), "e" .. tostring(f.enc.id), f.enc.diff, f.level)
    f.ghostBest = q.best and q.best.dps or false
  end
  return f.ghostBest or nil
end

-- Rows: stored records (readable, our own model) -----------------------------------------------------------------------
-- A record never changes once built (an update creates a new record), so its rows, percentages and totals are
-- computed once per (record, metric, solo) and cached in a weak table (never saved to disk).
local recordCache = setmetatable({}, { __mode = "k" })

local function recordRows(rec, typeKey, solo)
  local byRec = recordCache[rec]
  if not byRec then
    byRec = {}
    recordCache[rec] = byRec
  end
  local ck = solo and (typeKey .. ":solo") or typeKey
  local c = byRec[ck]
  if c then
    return c
  end
  local rows = Snapshot.Rows(rec, typeKey)
  local values, total = {}, 0
  for i, r in ipairs(rows) do
    values[i] = r.value
    total = total + r.value
  end
  local pcts = Format.ListPercents(values)
  local max = rows[1] and rows[1].value or 0
  local myIndex
  for i, r in ipairs(rows) do
    if r.me then myIndex = i end
  end
  if solo then
    -- "only me": your row alone, but with your real share of the group (it read 100%) and the group's total
    rows = myIndex and { rows[myIndex] } or {}
    pcts = myIndex and { pcts[myIndex] } or {}
    myIndex = myIndex and 1 or nil
  end
  c = { rows = rows, pcts = pcts, max = max, total = total, myIndex = myIndex }
  byRec[ck] = c
  return c
end

function Live:PaintRecord(win, view)
  local m = WS.Meter.METRICS[win.cfg.metric]
  local rec = view.rec
  local c = recordRows(rec, m.type, WS.settings.soloMode)
  local rows, pcts, max, total, myIndex = c.rows, c.pcts, c.max, c.total, c.myIndex
  local dur = (rec.dur and rec.dur > 0) and rec.dur or nil
  local nRows = win.cfg.rows
  for i = 1, nRows do
    local row = win.rows[i]
    local idx = (i <= #rows) and i or nil
    if idx and i == nRows and nRows > 1 and myIndex and myIndex > nRows then
      idx = myIndex
    end
    local r = idx and rows[idx]
    if row and r then
      local isMe = r.me and true or false
      local snap = row.lastClass ~= r.class or row.lastMe ~= isMe
      row.lastClass, row.lastMe = r.class, isMe
      WS.Meter:ColorRow(row, r.class, r.me, r.enemy)
      setRank(row, idx)
      -- "first names only" is for players: "Cazador Roca Negra" is not "Cazador" (seen in the client, 2026-11-28)
      setPlain(row.name, (r.enemy and r.name or firstName(r.name)) or L.NAME_HIDDEN)
      if m.deaths then
        local t = r.death and r.death.t
        setPlain(row.value, t and t >= 0 and Format.Duration(t) or "-")
        setPlain(row.sec, "") -- the previous metric's value stayed next to each death time
        row.showPct = false
        row:SetLiveBar(1, 1, true)
        row:SetLiveShare(0, 1)
      else
        local value = r.value
        if m.perSecond then
          value = dur and r.value / dur or 0
          setPlain(row.sec, Format.Display(r.value))
        elseif not m.count then
          setPlain(row.sec, Format.Display(dur and r.value / dur or 0))
        else
          setPlain(row.sec, "")
        end
        setPlain(row.value, Format.Display(value))
        row:SetLiveBar(r.value, max, snap)
        row:SetLiveShare(r.value, total)
        row.showPct = not m.count and not view.hidePct
        setPlain(row.pct, pcts[idx] or "")
      end
      local badge
      if m.type == "AvoidableDamageTaken" then
        badge = "avoid"
      elseif r.enemy and (r.classification == "elite" or r.classification == "worldboss" or r.classification == "rareelite") then
        badge = r.classification == "worldboss" and "boss" or "star"
      end
      if badge ~= row.badgeIcon then
        row.badgeIcon = badge
        if badge then
          Theme:SetIcon(row.badge, badge)
        end
      end
      if (badge ~= nil) ~= (row.badgeShown == true) then
        row.badge:SetShown(badge ~= nil)
        row.badgeShown = badge ~= nil
      end
      WS.Meter:LayoutRow(win, row)
      describe(row, false, idx, r.me, r.class, rec, r.key, r.name, r.enemy)
      if row.ghostShown then
        row.ghost:Hide()
        row.ghostShown = false
      end
      if not row:IsShown() then
        row:Show()
      end
    elseif row then
      hideRow(row)
    end
  end
  if #rows == 0 then
    setPlain(win.empty, L["EMPTY_" .. m.type] or L.EMPTY_NO_DATA)
  end
  win.empty:SetShown(#rows == 0)
  local footName = L.FOOT_GROUP
  if rec.kind == "virtual" then
    footName = string.format(rec.id == "run" and L.FOOT_FIGHTS or L.FOOT_BOSSES, rec.n or 0)
  end
  setPlain(win.foot.name, footName)
  setPlain(win.foot.value, Format.Display(total))
  if dur and not m.count and not m.deaths then
    setPlain(win.foot.right, Format.Abbrev(total / dur) .. " " .. Live.Unit(m.type))
  else
    setPlain(win.foot.right, "")
  end
  return rec.dur
end

function Live:PaintEmpty(win, view)
  for _, row in ipairs(win.rows) do
    hideRow(row)
  end
  -- through setPlain: a plain SetText left its cache stale, so the next view skipped the same text (blank footer)
  setPlain(win.empty, view.text or "")
  win.empty:Show()
  win.foot.value.wsText = nil
  setPlain(win.foot.name, "")
  setPlain(win.foot.value, "")
  setPlain(win.foot.right, "")
end

function Live:PaintWindow(win)
  local view = Live:View(win)
  win.view = view
  local dur
  if view.mode == "live" then
    dur = Live:PaintLive(win, view)
  elseif view.mode == "record" and view.rec then
    dur = Live:PaintRecord(win, view)
  else
    Live:PaintEmpty(win, view)
  end
  WS.Meter:SetHeader(win, view.chip, view.badges, dur)
end

-- Refresh scheduling (≤ refreshHz, only visible windows, only when something changed) -----------------------------------
local pending = false
function Live:Refresh()
  pending = false
  local start = clock()
  cache = {}
  for _, win in pairs(WS.Meter.windows) do
    if win.frame:IsShown() then
      WS.SafeCall("paint window", Live.PaintWindow, Live, win)
    end
  end
  if WS.Pill and WS.Pill:IsShown() then
    WS.SafeCall("paint pill", Live.PaintPill, Live)
  end
  if WS.Breakdown and WS.Breakdown:IsLive() then
    WS.SafeCall("paint breakdown", Live.PaintBreakdownLive, Live)
  end
  local ms = clock() - start
  local p = Live.perf
  p.n = p.n + 1
  p.sum = p.sum + ms
  p.max = math.max(p.max, ms)
  p.samples[(p.n - 1) % 200 + 1] = ms
end

function Live:Schedule()
  if pending then
    return
  end
  pending = true
  local hz = WS.settings and WS.settings.refreshHz or 4
  WS.After(1 / hz, function() Live:Refresh() end, "Live.Refresh")
end

-- Pill (solo): your value + ghost ------------------------------------------------------------------------------------------
function Live:PaintPill()
  local pill = WS.Pill.frame
  local ST = API.SessionType
  if not State.R or (State.S and State:ChipCurrent() ~= "FINAL") then
    local raw = readSession(ST.Current, "DamageDone")
    local sources = raw and raw.combatSources or {}
    for i = 1, #sources do
      local src = sources[i]
      if read(src.isLocalPlayer) == true then
        pill:SetLiveValue(src.amountPerSecond)
        return
      end
    end
    pill.value:SetText("-")
    return
  end
  local rec = WS.History:LastShown()
  local me = rec and Snapshot.Me(rec)
  if me and rec.dur and rec.dur > 0 then
    pill:SetLiveValue((me.tot.DamageDone or 0) / rec.dur)
  else
    pill.value:SetText("-")
  end
end

-- Breakdown painting -----------------------------------------------------------------------------------------------------
-- Live "Mis hechizos": your own source read in combat by type (your GUID is not secret, §5.4).
function Live:PaintBreakdownLive()
  local bd = WS.Breakdown
  local m = WS.Meter.METRICS[bd.metric] or WS.Meter.METRICS.DamageDone
  local guid = API.PlayerGUID()
  -- the session the breakdown was opened from: Overall showed the current fight's spells (review)
  local raw = guid and API.SourceByType(bd.stype or API.SessionType.Current, API.Type[m.type], guid)
  local spells = raw and raw.combatSpells
  if type(spells) ~= "table" then
    spells = {}
  end
  if bd.lastLiveCount ~= #spells then
    bd.lastLiveCount = #spells
    bd:FitRows(#spells)
    WS:Trace("breakdown LIVE %s: %d spells (raw %s, guid %s)", tostring(bd.metric), #spells, raw and "ok" or "nil",
      guid and "ok" or "nil")
  end
  local rows = bd.rows
  for i = 1, #rows do
    local row = rows[i]
    local sp = spells[i]
    if sp then
      local id = sp.spellID -- lint-ok: only passed to the sink or to Secret.is below
      setRank(row, i)
      if Secret.is(id) then
        row.shownSpell = nil
        row:SetLiveIcon(API.SpellTexture(id))
        row:SetLiveName(API.SpellName(id))
      elseif row.shownSpell ~= id then
        -- readable ID: look the name and icon up only when the row's spell changes (audit, 0.1.6)
        row.shownSpell = id
        row.icon:SetTexture(API.SpellTexture(id))
        row:SetLiveName(API.SpellName(id) or "?")
      end
      row:SetLiveValue(sp.totalAmount)
      row:SetLiveSecondary(sp.amountPerSecond)
      row:SetLiveBar(sp.totalAmount, raw.maxAmount)
      setPlain(row.pct, "")
      if row.badge:IsShown() then
        row.badge:Hide()
      end
      if not row:IsShown() then
        row:Show()
      end
    else
      row:Hide()
    end
  end
  bd:SetEmpty(#spells == 0 and L.EMPTY_NO_SPELLS or nil)
end

-- Settled breakdown rows from a record's spell list (plain values).
function Live:PaintSpellRows(rows, spells, emptyText)
  local values = {}
  for i, sp in ipairs(spells) do
    values[i] = sp.total or 0
  end
  local pcts = Format.ListPercents(values)
  local max = values[1] or 0
  for i = 1, #rows do
    local row = rows[i]
    local sp = spells[i]
    if sp then
      setRank(row, i)
      row.shownSpell = nil -- the live cache must not survive a settled paint
      local tex = sp.ids and sp.ids[1] and API.SpellTexture(sp.ids[1])
      row.icon:SetTexture(read(tex) or "Interface\\Icons\\INV_Misc_QuestionMark")
      local label = sp.name or "?"
      if sp.pet then
        label = label .. " (" .. sp.pet .. ")"
      end
      if (sp.ranks or 1) > 1 then
        label = label .. " " .. string.format(L.RANKS, sp.ranks)
      end
      row:SetLiveName(label)
      row:SetLiveValue(sp.total or 0)
      row:SetLiveSecondary(sp.aps or 0)
      row:SetLiveBar(sp.total or 0, max)
      setPlain(row.pct, pcts[i] or "") -- the live breakdown clears it with setPlain: a plain SetText left it stale
      if sp.deadly then
        Theme:SetIcon(row.badge, "deadly")
        row.badge:Show()
      elseif sp.avoid then
        Theme:SetIcon(row.badge, "avoid")
        row.badge:Show()
      else
        row.badge:Hide()
      end
      row:Show()
    else
      row:Hide()
    end
  end
  WS.Breakdown:SetEmpty(#spells == 0 and (emptyText or L.EMPTY_NO_SPELLS) or nil)
end

-- Tooltips -----------------------------------------------------------------------------------------------------------------
function Live:RowTooltip(win, row)
  local src = row.source
  if not src then
    return
  end
  if src.live then
    -- live data goes to our own tooltip, never GameTooltip (other addons would read secrets from it, §0.7)
    local tip = WS.LiveTooltip
    if not tip then
      return
    end
    tip:Begin(row)
    local raw = readSession(win.view and win.view.stype or API.SessionType.Current, WS.Meter.METRICS[win.cfg.metric].type)
    local s = raw and raw.combatSources and raw.combatSources[src.index]
    if s then
      tip.frame:SetLiveName(s.name)
      tip.frame:SetLiveValue(s.totalAmount)
      tip.frame:SetLiveSecondary(s.amountPerSecond)
    end
    local enemies = win.cfg.metric == "EnemyDamageTaken"
    local overall = win.view and win.view.stype == API.SessionType.Overall
    local footer
    if enemies then
      footer = L.TIP_ENEMY_TOTAL_ONLY
    elseif overall then
      footer = src.me and L.TIP_CLICK_BREAKDOWN or L.BD_OVERALL_OTHERS
    else
      footer = src.me and L.TIP_YOU_LIVE or L.TIP_LIVE_DETAILS
    end
    tip:SetFooter(footer)
    tip:Show()
    return
  end
  if src.record then
    -- settled data is plain: the window shows it in the game's tooltip (UI, not this file)
    WS.Meter:RecordTooltip(win, row, src.enemy and src.name or firstName(src.name))
  end
end

-- Lifecycle ------------------------------------------------------------------------------------------------------------------
function Live:OnEnable()
  for _, message in ipairs({ "METER_UPDATED", "STATE_CHANGED", "STATE_TICK", "REFRESH", "HISTORY_CHANGED",
    "FIGHT_SETTLED", "FIGHT_UPDATED", "SESSION_CLOSED", "EPOCH_CHANGED", "METER_VISIBILITY", "WINDOW_LAYOUT" }) do
    WS:On(message, Live, function() Live:Schedule() end)
  end
  WS:RegisterEvent("DAMAGE_METER_RESET", Live, function() Live:Schedule() end)
  Live:Schedule()
end

-- /dps test (P3): draw a real secret (secretwrap) through the sink out of combat; the caller counts errors.
function Live:SelfTest(row, secret)
  row:SetLiveName(secret)
  row:SetLiveValue(secret)
  row:SetLiveSecondary(secret)
  row:SetLiveBar(secret, secret)
  row:SetLiveShare(secret, secret)
  WS.After(1, function() Live:Schedule() end, "selftest repaint")
end

function Live:PerfSummary()
  local p = Live.perf
  local sorted = {}
  for i, v in ipairs(p.samples) do
    sorted[i] = v
  end
  table.sort(sorted)
  local p95 = sorted[math.max(1, math.floor(#sorted * 0.95))] or 0
  return p.n, p.n > 0 and p.sum / p.n or 0, p95, p.max
end
