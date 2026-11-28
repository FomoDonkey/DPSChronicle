-- The breakdown panel (docs/PROMPT_MAESTRO.md §5.4): live "Mis hechizos" in combat, settled spells and attackers.
-- Opening someone else's row in combat is queued until the fight settles (20 s, or until another combat starts).
local _, WS = ...
local BD = WS:NewModule("Breakdown")
WS.Breakdown = BD

local W, Theme, Sink = WS.Widgets, WS.Theme, WS.SecretSink
local L = WS.L
local ROWS, ROW_H = 16, 20
local EMPTY_TOP = 16 -- the note shown instead of rows, below the column titles

BD.rows = {}

local function newRow(parent, i)
  local row = CreateFrame("Frame", nil, parent)
  row:SetHeight(ROW_H)
  row:SetPoint("TOPLEFT", 0, -(i - 1) * (ROW_H + 1))
  row:SetPoint("TOPRIGHT", 0, -(i - 1) * (ROW_H + 1))
  row.track = row:CreateTexture(nil, "BACKGROUND")
  row.track:SetAllPoints()
  row.track:SetColorTexture(1, 1, 1, 0.04)
  row.bar = CreateFrame("StatusBar", nil, row)
  row.bar:SetPoint("TOPLEFT", 24, 0)
  row.bar:SetPoint("BOTTOMRIGHT")
  row.bar:SetStatusBarTexture(Theme.MEDIA .. "bar")
  row.bar:SetStatusBarColor(0.88, 0.71, 0.35, 0.45)
  row.bar:SetMinMaxValues(0, 1)
  row.text = CreateFrame("Frame", nil, row)
  row.text:SetAllPoints()
  row.text:SetFrameLevel(row.bar:GetFrameLevel() + 1)
  row.icon = row.text:CreateTexture(nil, "OVERLAY")
  row.icon:SetSize(ROW_H - 2, ROW_H - 2)
  row.icon:SetPoint("LEFT", 2, 0)
  row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  row.rank = W.Font(row.text, "value", "OVERLAY", "RIGHT")
  row.rank:SetPoint("LEFT", row.icon, "RIGHT", 2, 0)
  row.rank:SetWidth(20)
  row.name = W.Font(row.text, "name", "OVERLAY", "LEFT")
  row.name:SetPoint("LEFT", row.rank, "RIGHT", 6, 0)
  row.name:SetPoint("RIGHT", row, "RIGHT", -170, 0)
  row.badge = row.text:CreateTexture(nil, "OVERLAY")
  row.badge:SetSize(12, 12)
  row.badge:SetPoint("RIGHT", row, "RIGHT", -152, 0)
  row.badge:Hide()
  row.value = W.Font(row.text, "value", "OVERLAY", "RIGHT")
  row.value:SetPoint("RIGHT", row, "RIGHT", -92, 0)
  row.value:SetWidth(56)
  row.sec = W.Font(row.text, "value", "OVERLAY", "RIGHT")
  row.sec:SetPoint("RIGHT", row, "RIGHT", -44, 0)
  row.sec:SetWidth(46)
  row.pct = W.Font(row.text, "value", "OVERLAY", "RIGHT")
  row.pct:SetPoint("RIGHT", row, "RIGHT", -4, 0)
  row.pct:SetWidth(38)
  Sink.Attach(row)
  row:Hide()
  return row
end

function BD:Build()
  if self.frame then
    return
  end
  local f = W.Panel(UIParent, "DPSChronicleBreakdown", true)
  f:SetSize(520, 420)
  f:SetFrameStrata("HIGH")
  f:SetToplevel(true)
  f:EnableMouse(true)
  W.RestorePosition(f, "breakdown", "CENTER", 0, 40)
  W.MakeMovable(f, "breakdown")
  f.title = W.Font(f, "head", "OVERLAY", "LEFT")
  f.title:SetPoint("TOPLEFT", 12, -10)
  f.title:SetPoint("TOPRIGHT", -40, -10)
  f.sub = W.Font(f, "small", "OVERLAY", "LEFT")
  f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -3)
  W.Tint(f.sub, "dim")
  f.close = W.CloseButton(f, function() BD:Close() end)
  f.close:SetPoint("TOPRIGHT", -8, -8)
  f.tabSpells = W.Button(f, L.TAB_SPELLS, function() BD:SetTab("spells") end, 96)
  f.tabSpells:SetPoint("TOPLEFT", 12, -46)
  f.tabAttackers = W.Button(f, L.TAB_ATTACKERS, function() BD:SetTab("attackers") end, 96)
  f.tabAttackers:SetPoint("LEFT", f.tabSpells, "RIGHT", 6, 0)
  f.head = W.Font(f, "small", "OVERLAY", "RIGHT")
  f.head:SetPoint("TOPRIGHT", -16, -50)
  f.head:SetText(L.BD_COLUMNS)
  W.Tint(f.head, "dim")
  f.list = CreateFrame("Frame", nil, f)
  f.list:SetPoint("TOPLEFT", 12, -72)
  f.list:SetPoint("BOTTOMRIGHT", -12, 12)
  for i = 1, ROWS do
    BD.rows[i] = newRow(f.list, i)
  end
  f.empty = W.Font(f.list, "body", "OVERLAY", "CENTER")
  f.empty:SetPoint("TOP", 0, -EMPTY_TOP)
  f.empty:SetWidth(440)
  W.Wrap(f.empty, 4)
  f:Hide()
  if UISpecialFrames then
    table.insert(UISpecialFrames, "DPSChronicleBreakdown")
  end
  self.frame = f
end

-- The panel fits its content: 4 spells used to leave a big black gap (seen in the client, 2026-11-28).
-- With no rows, the note decides: a two-line note used to spill below the panel.
function BD:FitRows(n)
  if self.frame then
    local rows = math.max(3, math.min(ROWS, n or 0))
    local body = rows * (ROW_H + 1)
    local empty = self.frame.empty
    if (n or 0) == 0 and empty:IsShown() and empty.GetStringHeight then
      body = math.max(body, EMPTY_TOP + (tonumber(empty:GetStringHeight()) or 0) + 12)
    end
    self.frame:SetHeight(72 + body + 14)
  end
end

function BD:SetEmpty(text)
  if self.frame then
    self.frame.empty:SetText(text or "")
    self.frame.empty:SetShown(text ~= nil)
  end
end

function BD:IsShown()
  return self.frame and self.frame:IsShown()
end

function BD:IsLive()
  return self.live and self:IsShown()
end

function BD:Close()
  if self.frame then
    self.frame:Hide()
  end
  self.live = false
end

local function takenMetric(metric)
  return metric == "DamageTaken" or metric == "AvoidableDamageTaken"
end

-- Opens from a meter row (§5.1 interaction).
function BD:OpenFromRow(win, row)
  local src = row.source
  if not src then
    return
  end
  if win.cfg.metric == "EnemyDamageTaken" then
    -- only each enemy's total is kept: the panel would open empty, talking about "this player" (seen in the
    -- client, 2026-11-28). The row's tooltip says why there is no breakdown.
    return
  end
  self:Build()
  self.metric = win.cfg.metric
  local overall = win.view and win.view.stype == WS.API.SessionType.Overall
  if src.live then
    self.frame.tabAttackers:SetShown(false) -- live: your spells only (the tab stayed from a damage-taken breakdown)
    if src.me then
      self.live = true
      self.stype = overall and WS.API.SessionType.Overall or WS.API.SessionType.Current
      self.record, self.key = nil, nil
      self.frame.title:SetText(L.BD_MY_SPELLS_LIVE)
      self.frame.sub:SetText(overall and L.SESSION_OVERALL or L.BD_LIVE_NOTE)
      self:SetTab("spells")
      self.frame:Show()
      WS:Fire("REFRESH")
    elseif overall then
      -- Overall never becomes a stored fight: queuing it waited forever (review). Say what is possible instead.
      self.live, self.record = false, nil
      self.frame.title:SetText((WS.Format.FirstName(src.name) or L.NAME_HIDDEN) .. " - " .. L.SESSION_OVERALL)
      self.frame.sub:SetText("")
      WS.Live:PaintSpellRows(BD.rows, {}, L.BD_OVERALL_OTHERS)
      self:FitRows(0)
      self.frame:Show()
    else
      -- someone else's row in combat: open when the fight settles (20 s max, cancelled by a new combat)
      self.queued = { win = win, index = row.index, expires = WS.Now() + 20 }
      win.head.queued:Show()
      WS:Print(L.BD_QUEUED)
    end
    return
  end
  self.live = false
  self.record, self.key, self.isMe, self.name = src.record, src.key, src.me, src.name
  local m = WS.Meter.METRICS[self.metric]
  local shown = src.name and (WS.settings.firstNames and WS.Format.FirstName(src.name) or src.name)
  self.frame.title:SetText((src.me and L.BD_YOU or shown or L.NAME_HIDDEN) .. " - " .. (L[m.label] or ""))
  local rec = src.record
  self.frame.sub:SetText((rec.encName or L.FIGHT_UNNAMED) .. " - " .. WS.Format.Duration(rec.dur or 0))
  self.frame.tabAttackers:SetShown(takenMetric(self.metric))
  self:SetTab(takenMetric(self.metric) and "attackers" or "spells")
  self.frame:Show()
end

function BD:SetTab(tab)
  self.tab = tab
  if self.live then
    WS:Fire("REFRESH")
    return
  end
  local rec = self.record
  if not rec then
    return
  end
  local m = WS.Meter.METRICS[self.metric] or WS.Meter.METRICS.DamageDone
  local spells
  if self.isMe then
    spells = rec.sp and rec.sp.me and rec.sp.me[m.type] or {}
  else
    spells = rec.sp and rec.sp.top and rec.sp.top[self.key] and rec.sp.top[self.key][m.type] or {}
  end
  if tab == "attackers" then
    -- group the spells by "the other unit" (for damage taken: who hit you)
    local by, list = {}, {}
    for _, sp in ipairs(spells) do
      local who = sp.other or L.UNKNOWN
      local row = by[who]
      if not row then
        row = { name = who, total = 0, aps = 0, ids = sp.ids }
        by[who] = row
        list[#list + 1] = row
      end
      row.total = row.total + (sp.total or 0)
      row.aps = row.aps + (sp.aps or 0)
      row.avoid = row.avoid or sp.avoid
      row.deadly = row.deadly or sp.deadly
    end
    table.sort(list, function(a, b) return a.total > b.total end)
    spells = list
  end
  -- a whole run keeps no list for other players (History:Combine): trash keeps only your spells
  local empty = (not self.isMe and next(spells) == nil)
    and (rec.othersPartial and L.BD_NONE_OTHER_RUN or L.BD_NONE_OTHER) or nil
  WS:Trace("breakdown %s %s tab=%s rows=%d fight=%s", self.isMe and "me" or "other", tostring(self.metric), tostring(tab),
    #spells, tostring(rec.encName))
  WS.Live:PaintSpellRows(BD.rows, spells, empty)
  BD:FitRows(#spells)
end

function BD:OnEnable()
  WS:On("FIGHT_SETTLED", BD, function(_, rec)
    if BD.live and BD:IsShown() and rec then
      -- the live view of your spells becomes the settled one, in place
      BD.live = false
      BD.record, BD.isMe, BD.key = rec, true, nil
      BD.frame.title:SetText(L.BD_YOU .. " - " .. (L[WS.Meter.METRICS[BD.metric].label] or ""))
      BD.frame.sub:SetText((rec.encName or L.FIGHT_UNNAMED) .. " - " .. WS.Format.Duration(rec.dur or 0))
      BD:SetTab("spells")
    end
    local q = BD.queued
    BD.queued = nil
    if q then
      q.win.head.queued:Hide()
      if WS.Now() <= q.expires then
        WS.After(0.5, function()
          local row = q.win.rows[q.index]
          if row and row.source and row.source.record then
            BD:OpenFromRow(q.win, row)
          end
        end, "Breakdown.queued")
      end
    end
  end)
  WS:On("COMBAT_STARTED", BD, function()
    if BD.queued then
      BD.queued.win.head.queued:Hide()
      BD.queued = nil
    end
  end)
end
