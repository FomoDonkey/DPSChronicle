-- The meter windows: frames, header, rows, footer, menus, moving, resizing, visibility (docs/PROMPT_MAESTRO.md §5.1,
-- §7.6). This file builds and lays out; Modules/Live.lua paints the rows (the only place that may pass secrets).
local _, WS = ...
local Meter = WS:NewModule("Meter")
WS.Meter = Meter

local W, Theme, Sink = WS.Widgets, WS.Theme, WS.SecretSink
local L = WS.L

local HEAD_H, FOOT_H, PAD = 22, 16, 3
local RANK_W, ICON_W, VALUE_W, SEC_W, SELF_W = 18, 14, 52, 40, 3
Meter.windows = {}

-- metric key -> { capture type, primary is per-second?, label key }
Meter.METRICS = {
  DamageDone = { type = "DamageDone", label = "METRIC_DAMAGE" },
  Dps = { type = "DamageDone", perSecond = true, label = "METRIC_DPS" },
  HealingDone = { type = "HealingDone", label = "METRIC_HEALING" },
  Hps = { type = "HealingDone", perSecond = true, label = "METRIC_HPS" },
  Absorbs = { type = "Absorbs", label = "METRIC_ABSORBS" },
  DamageTaken = { type = "DamageTaken", label = "METRIC_TAKEN", lowerBetter = true },
  AvoidableDamageTaken = { type = "AvoidableDamageTaken", label = "METRIC_AVOIDABLE", lowerBetter = true },
  EnemyDamageTaken = { type = "EnemyDamageTaken", label = "METRIC_ENEMIES" },
  Interrupts = { type = "Interrupts", label = "METRIC_INTERRUPTS", count = true },
  Dispels = { type = "Dispels", label = "METRIC_DISPELS", count = true },
  Deaths = { type = "Deaths", label = "METRIC_DEATHS", deaths = true },
}
Meter.METRIC_ORDER = { "DamageDone", "Dps", "HealingDone", "Hps", "Absorbs", "DamageTaken", "AvoidableDamageTaken",
  "EnemyDamageTaken", "Interrupts", "Dispels", "Deaths" }

local function rowHeight()
  local h = WS.settings and WS.settings.barHeight or 18
  -- the row grows with the text: height >= font + 5 (§7.3)
  return math.max(h, Theme:FontSize("name") + 5)
end
Meter.RowHeight = rowHeight

-- Rows -------------------------------------------------------------------------------------------------------------------
local function newRow(win, index)
  local parent = win.body
  local row = CreateFrame("Button", nil, parent)
  row.index = index
  row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  row.track = row:CreateTexture(nil, "BACKGROUND")
  row.track:SetPoint("TOPLEFT")
  row.track:SetPoint("BOTTOMRIGHT", 0, 2)
  row.bar = CreateFrame("StatusBar", nil, row)
  row.bar:SetPoint("TOPLEFT")
  row.bar:SetPoint("BOTTOMRIGHT", 0, 2)
  row.bar:SetStatusBarTexture(Theme.MEDIA .. "bar")
  row.bar:SetMinMaxValues(0, 1)
  row.bar:SetValue(0)
  -- the 2 px class-colour edge at the fill's leading end (§7.4). Anchored to the fill texture; [P3] decides if live.
  row.edge = row.bar:CreateTexture(nil, "OVERLAY")
  row.edge:SetWidth(2)
  local fill = row.bar:GetStatusBarTexture()
  row.edge:SetPoint("TOPRIGHT", fill, "TOPRIGHT", 0, 0)
  row.edge:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT", 0, 0)
  row.glow = row.bar:CreateTexture(nil, "ARTWORK")
  row.glow:SetTexture(Theme.MEDIA .. "glow")
  row.glow:SetWidth(10)
  row.glow:SetPoint("TOPRIGHT", fill, "TOPRIGHT", 4, 2)
  row.glow:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT", 4, -2)
  row.glow:SetBlendMode("ADD")
  row.share = CreateFrame("StatusBar", nil, row)
  row.share:SetPoint("BOTTOMLEFT", 0, 2)
  row.share:SetPoint("BOTTOMRIGHT", 0, 2)
  row.share:SetHeight(2)
  row.share:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
  row.share:SetMinMaxValues(0, 1)
  row.share:SetValue(0)
  row.share:SetFrameLevel(row.bar:GetFrameLevel() + 2)
  row.ghost = CreateFrame("StatusBar", nil, row)
  row.ghost:SetPoint("TOPLEFT", 0, 0)
  row.ghost:SetPoint("TOPRIGHT", 0, 0)
  row.ghost:SetHeight(2)
  row.ghost:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
  row.ghost:SetStatusBarColor(0.88, 0.71, 0.35, 0.9)
  row.ghost:SetFrameLevel(row.bar:GetFrameLevel() + 2)
  row.ghost.tick = row.ghost:CreateTexture(nil, "OVERLAY")
  row.ghost.tick:SetColorTexture(1, 0.9, 0.6, 1)
  row.ghost.tick:SetSize(1, 6)
  row.ghost:Hide()
  row.selfMark = row:CreateTexture(nil, "OVERLAY")
  row.selfMark:SetPoint("TOPLEFT")
  row.selfMark:SetPoint("BOTTOMLEFT", 0, 2)
  row.selfMark:SetWidth(SELF_W)
  row.text = CreateFrame("Frame", nil, row)
  row.text:SetAllPoints()
  row.text:SetFrameLevel(row.share:GetFrameLevel() + 1)
  row.rank = W.Font(row.text, "value", "OVERLAY", "RIGHT")
  row.classIcon = row.text:CreateTexture(nil, "OVERLAY")
  row.classIcon:SetSize(ICON_W, ICON_W)
  row.name = W.Font(row.text, "name", "OVERLAY", "LEFT")
  row.value = W.Font(row.text, "value", "OVERLAY", "RIGHT")
  row.sec = W.Font(row.text, "value", "OVERLAY", "RIGHT")
  row.sec:SetAlpha(0.85)
  row.pct = W.Font(row.text, "value", "OVERLAY", "RIGHT")
  row.badge = row.text:CreateTexture(nil, "OVERLAY")
  row.badge:SetSize(11, 11)
  row.badge:Hide()
  Sink.Attach(row)
  row:SetScript("OnClick", function(self, button)
    if W.IsDragging(self) then
      return
    end
    WS.SafeCall("row click", Meter.RowClicked, Meter, win, self, button)
  end)
  W.AddDragHandle(win.frame, row) -- drag the window from any row; a plain click still opens the breakdown
  row:SetScript("OnEnter", function(self)
    WS.SafeCall("row enter", Meter.RowEnter, Meter, win, self)
  end)
  row:SetScript("OnLeave", function()
    if WS.LiveTooltip then WS.LiveTooltip:Hide() end
    if GameTooltip then GameTooltip:Hide() end
  end)
  row:EnableMouse(true)
  return row
end

-- Lays out one row for the window width (§7.6 width rules). Anchors are fixed numbers (never from secrets).
-- Layout and colour only change with the width, the % column, the class/you and the theme. Re-anchoring and
-- re-colouring every row on every refresh cost most of the painter's time (benchmark, 2026-11-28): both are cached
-- per row and invalidated by Meter.layoutVersion (bumped on theme, text size, bar height and size changes).
Meter.layoutVersion = 1

function Meter:LayoutRow(win, row)
  local width = win.frame:GetWidth()
  local badge = row.badgeShown == true -- the name makes room for it
  if row.lw == width and row.lp == row.showPct and row.lv == Meter.layoutVersion and row.lb == badge then
    return
  end
  row.lw, row.lp, row.lv, row.lb = width, row.showPct, Meter.layoutVersion, badge
  local showSec = width >= 220
  local showRank = width >= 190
  local showName = width >= 170
  local x = SELF_W + 1
  row.rank:ClearAllPoints()
  row.rank:SetShown(showRank)
  if showRank then
    row.rank:SetPoint("LEFT", row, "LEFT", x, 0)
    row.rank:SetWidth(RANK_W - 3)
    x = x + RANK_W
  end
  row.classIcon:ClearAllPoints()
  row.classIcon:SetPoint("LEFT", row, "LEFT", x, 0)
  x = x + ICON_W + 4
  local right = 4
  row.sec:ClearAllPoints()
  row.pct:ClearAllPoints()
  row.sec:SetShown(showSec and not row.showPct)
  row.pct:SetShown(showSec and row.showPct)
  if showSec then
    row.sec:SetPoint("RIGHT", row, "RIGHT", -right, 0)
    row.sec:SetWidth(SEC_W)
    row.pct:SetPoint("RIGHT", row, "RIGHT", -right, 0)
    row.pct:SetWidth(SEC_W)
    right = right + SEC_W + 4
  end
  row.value:ClearAllPoints()
  row.value:SetPoint("RIGHT", row, "RIGHT", -right, 0)
  row.value:SetWidth(VALUE_W)
  right = right + VALUE_W + 2
  row.badge:ClearAllPoints()
  row.badge:SetPoint("RIGHT", row, "RIGHT", -right, 0)
  row.name:ClearAllPoints()
  row.name:SetShown(showName)
  if showName then
    -- both sides anchored to the row: the name never sizes anything (§10.2.5)
    row.name:SetPoint("LEFT", row, "LEFT", x, 0)
    -- clear of the badge (elite star, avoidable icon): it covered the end of long names (review)
    row.name:SetPoint("RIGHT", row, "RIGHT", -right - 2 - (row.badgeShown and 13 or 0), 0)
  end
  local t = Theme:Get()
  W.SetColor(row.selfMark, t.self)
  row.share:SetStatusBarColor(t.share[1], t.share[2], t.share[3], t.share[4])
  row.glow:SetShown(t.glow)
  row.ghost.tick:ClearAllPoints()
  row.ghost.tick:SetPoint("TOP", row.ghost, "TOPLEFT", math.floor(width / 2), 2)
end

-- Colours a row for a class (classFilename is never secret) and marks it as yours or not.
function Meter:ColorRow(row, class, isMe, enemy)
  isMe, enemy = isMe and true or false, enemy and true or false
  if row.cc == class and row.cm == isMe and row.ce == enemy and row.cv == Meter.layoutVersion then
    return
  end
  row.cc, row.cm, row.ce, row.cv = class, isMe, enemy, Meter.layoutVersion
  local t = Theme:Get()
  local r, g, b = Theme:ClassColor(not enemy and class or nil)
  row.track:SetColorTexture(r, g, b, t.track)
  local tex = row.bar:GetStatusBarTexture()
  if tex.SetGradient and CreateColor then
    tex:SetVertexColor(1, 1, 1, 1)
    tex:SetGradient("HORIZONTAL", CreateColor(r, g, b, t.fillA), CreateColor(r, g, b, t.fillB))
  else
    row.bar:SetStatusBarColor(r, g, b, t.fillB)
  end
  row.edge:SetColorTexture(r, g, b, 1)
  row.glow:SetVertexColor(r, g, b, 0.75)
  if class and not enemy and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class] then
    row.classIcon:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
    local c = CLASS_ICON_TCOORDS[class]
    row.classIcon:SetTexCoord(c[1], c[2], c[3], c[4])
    row.classIcon:Show()
  elseif enemy then
    Theme:SetIcon(row.classIcon, "boss")
    row.classIcon:Show()
  else
    row.classIcon:SetColorTexture(r, g, b, 1)
    row.classIcon:Show()
  end
  row.selfMark:SetShown(isMe and true or false)
  row.isMe = isMe and true or false
end

-- Window -----------------------------------------------------------------------------------------------------------------
local function chipText(code)
  if code == "LIVE" then return L.CHIP_LIVE, "live"
  elseif code == "EXACT" then return L.CHIP_EXACT, "exact"
  elseif code == "SETTLING" then return L.CHIP_SETTLING, "hourglass"
  elseif code == "FINAL" or code == "PREVIOUS" then return L.CHIP_FINAL, "seal"
  elseif code == "LOCKED" then return L.CHIP_LOCKED, "lock"
  elseif code == "UNAVAILABLE" then return L.CHIP_UNAVAILABLE, "lock"
  end
  return "", nil
end
Meter.ChipText = chipText

function Meter:CreateWindow(index)
  local cfg = WS.settings.windows[index]
  local win = { index = index, cfg = cfg, rows = {} }
  local f = W.Panel(UIParent, "DPSChronicleMeter" .. index, true)
  f:SetFrameStrata("MEDIUM")
  f:SetClampedToScreen(true)
  win.frame = f
  f.win = win
  -- header
  local head = CreateFrame("Frame", nil, f)
  head:SetPoint("TOPLEFT", 0, 0)
  head:SetPoint("TOPRIGHT", 0, 0)
  head:SetHeight(HEAD_H)
  head.bg = head:CreateTexture(nil, "BACKGROUND", nil, 1)
  head.bg:SetAllPoints()
  head.line = head:CreateTexture(nil, "BORDER")
  head.line:SetPoint("BOTTOMLEFT")
  head.line:SetPoint("BOTTOMRIGHT")
  head.line:SetHeight(1)
  win.head = head
  head.crest = W.Icon(head, "quill", 14, "ARTWORK")
  head.crest:SetPoint("LEFT", 5, 0)
  head.metric = CreateFrame("Button", nil, head)
  head.metric.label = W.Font(head.metric, "head", "OVERLAY", "LEFT")
  head.metric.label:SetPoint("LEFT")
  if head.metric.label.SetWordWrap then head.metric.label:SetWordWrap(false) end
  head.metric:SetPoint("LEFT", head.crest, "RIGHT", 4, 0)
  head.metric:SetHeight(HEAD_H)
  head.metric:SetScript("OnClick", function(self)
    if not W.IsDragging(self) then WS.SafeCall("metric menu", Meter.MetricMenu, Meter, win) end
  end)
  head.session = CreateFrame("Button", nil, head)
  head.session.label = W.Font(head.session, "body", "OVERLAY", "LEFT")
  head.session.label:SetPoint("LEFT")
  if head.session.label.SetWordWrap then head.session.label:SetWordWrap(false) end
  head.session:SetPoint("LEFT", head.metric, "RIGHT", 6, 0)
  head.session:SetHeight(HEAD_H)
  head.session:SetScript("OnClick", function(self)
    if not W.IsDragging(self) then WS.SafeCall("session menu", Meter.SessionMenu, Meter, win) end
  end)
  -- fold button "-": collapses the meter into the pill anywhere (solo, group, instance); a click on the pill
  -- unfolds it (user feedback, 2026-11-28: "how does it fold?" — there was no way to do it by hand)
  -- menu button (three gold lines), right-most: the window menu was only on right-click and "nobody will know it
  -- exists" (user feedback, 2026-11-28). Drawn with textures (no new file, crisp in every theme). Until its first
  -- use it glows softly (static with "reduce motion").
  head.menu = CreateFrame("Button", nil, head)
  head.menu:SetSize(16, 16)
  head.menu:SetPoint("RIGHT", -3, 0)
  head.menu.glow = CreateFrame("Frame", nil, head.menu)
  head.menu.glow:SetPoint("TOPLEFT", -1, 1)
  head.menu.glow:SetPoint("BOTTOMRIGHT", 1, -1)
  head.menu.glow.tex = head.menu.glow:CreateTexture(nil, "BACKGROUND")
  head.menu.glow.tex:SetAllPoints()
  head.menu.glow.tex:SetColorTexture(1, 0.82, 0.4, 0.3)
  local pulse = head.menu.glow:CreateAnimationGroup()
  pulse:SetLooping("BOUNCE")
  local fade = pulse:CreateAnimation("Alpha")
  fade:SetFromAlpha(1)
  fade:SetToAlpha(0.15)
  fade:SetDuration(0.9)
  head.menu.pulse = pulse
  head.menu.lines = {}
  for i = 1, 3 do
    local line = head.menu:CreateTexture(nil, "ARTWORK")
    line:SetSize(10, 2)
    line:SetPoint("CENTER", 0, (2 - i) * 4)
    line:SetColorTexture(0.88, 0.71, 0.35, 1)
    head.menu.lines[i] = line
  end
  head.menu.hl = head.menu:CreateTexture(nil, "HIGHLIGHT")
  head.menu.hl:SetAllPoints()
  head.menu.hl:SetColorTexture(1, 0.85, 0.5, 0.18)
  head.menu:SetScript("OnClick", function(self)
    if W.IsDragging(self) then
      return
    end
    if not WS.settings.menuSeen then
      WS.settings.menuSeen = true
      Meter:UpdateMenuHint()
    end
    WS.SafeCall("window menu", Meter.WindowMenu, Meter, win)
  end)
  head.menu:SetScript("OnEnter", function(self)
    if GameTooltip then
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(L.ADDON_NAME, 0.88, 0.71, 0.35)
      GameTooltip:AddLine(L.MENU_BUTTON_TIP, 1, 1, 1, true)
      GameTooltip:Show()
    end
  end)
  head.menu:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  head.fold = CreateFrame("Button", nil, head)
  head.fold:SetSize(14, 14)
  head.fold:SetPoint("RIGHT", head.menu, "LEFT", -2, 0)
  head.fold:SetNormalTexture("Interface\\Buttons\\UI-MinusButton-Up")
  head.fold:SetPushedTexture("Interface\\Buttons\\UI-MinusButton-Down")
  head.fold:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")
  head.fold:SetScript("OnClick", function(self)
    if not W.IsDragging(self) then Meter:Fold() end
  end)
  head.fold:SetScript("OnEnter", function(self)
    if GameTooltip then
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(L.FOLD_TIP, 1, 1, 1, 1, true)
      GameTooltip:Show()
    end
  end)
  head.fold:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  -- chip (icon + one word), clickable: explains the state (§4.3)
  head.chip = CreateFrame("Button", nil, head)
  head.chip:SetHeight(14)
  head.chip:SetPoint("RIGHT", head.fold, "LEFT", -4, 0)
  head.chip.outline = head.chip:CreateTexture(nil, "BACKGROUND", nil, -1)
  head.chip.outline:SetPoint("TOPLEFT", -1, 1)
  head.chip.outline:SetPoint("BOTTOMRIGHT", 1, -1)
  head.chip.bg = head.chip:CreateTexture(nil, "BACKGROUND")
  head.chip.bg:SetAllPoints()
  head.chip.icon = W.Icon(head.chip, "live", 10)
  head.chip.icon:SetPoint("LEFT", 3, 0)
  head.chip.label = W.Font(head.chip, "chip", "OVERLAY", "LEFT")
  head.chip.label:SetPoint("LEFT", head.chip.icon, "RIGHT", 2, 0)
  head.chip:SetScript("OnClick", function(self)
    if not W.IsDragging(self) then WS.SafeCall("chip", Meter.ExplainChip, Meter, win) end
  end)
  head.chip:SetScript("OnEnter", function(self) Meter:ChipTooltip(win, self) end)
  head.chip:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  head.timer = W.Font(head, "value", "OVERLAY", "RIGHT")
  head.timer:SetPoint("RIGHT", head.chip, "LEFT", -5, 0)
  head.timer:SetWidth(46) -- "16:23" was cut to "16:2..." at 36 px (client, 2026-11-28)
  head.err = head:CreateTexture(nil, "OVERLAY")
  head.err:SetSize(5, 5)
  head.err:SetColorTexture(0.9, 0.3, 0.3, 1)
  head.err:SetPoint("TOPRIGHT", -1, -1)
  head.err:Hide()
  head.queued = W.Icon(head, "hourglass", 10)
  head.queued:SetPoint("RIGHT", head.timer, "LEFT", -2, 0)
  head.queued:Hide()
  -- a folded chronicle leaves its seal here: one click and it opens again
  head.chron = CreateFrame("Button", nil, head)
  head.chron:SetSize(14, 14)
  head.chron:SetPoint("RIGHT", head.timer, "LEFT", -2, 0)
  head.chron.icon = W.Icon(head.chron, "seal", 14)
  head.chron.icon:SetAllPoints()
  head.chron:SetScript("OnClick", function(self)
    if not W.IsDragging(self) then DPSChronicle_LastChronicle() end
  end)
  head.chron:SetScript("OnEnter", function(self)
    if GameTooltip then
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(L.CHRONICLE_BADGE_TIP, 1, 1, 1, 1, true)
      GameTooltip:Show()
    end
  end)
  head.chron:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  head.chron:Hide()
  -- threat strip (tank), body, footer
  win.threat = CreateFrame("Frame", nil, f)
  win.threat:SetPoint("TOPLEFT", head, "BOTTOMLEFT", PAD, -2)
  win.threat:SetPoint("TOPRIGHT", head, "BOTTOMRIGHT", -PAD, -2)
  win.threat:SetHeight(1)
  win.threat:Hide()
  win.body = CreateFrame("Frame", nil, f)
  win.body:SetPoint("TOPLEFT", head, "BOTTOMLEFT", PAD, -PAD)
  win.body:SetPoint("TOPRIGHT", head, "BOTTOMRIGHT", -PAD, -PAD)
  local foot = CreateFrame("Frame", nil, f)
  foot:SetPoint("BOTTOMLEFT", 0, 0)
  foot:SetPoint("BOTTOMRIGHT", 0, 0)
  foot:SetHeight(FOOT_H)
  foot.line = foot:CreateTexture(nil, "BORDER")
  foot.line:SetPoint("TOPLEFT")
  foot.line:SetPoint("TOPRIGHT")
  foot.line:SetHeight(1)
  foot.name = W.Font(foot, "body", "OVERLAY", "LEFT")
  foot.name:SetPoint("LEFT", 7, 0)
  foot.value = W.Font(foot, "value", "OVERLAY", "LEFT")
  foot.value:SetPoint("LEFT", foot.name, "RIGHT", 4, 0)
  foot.value:SetWidth(60)
  foot.right = W.Font(foot, "value", "OVERLAY", "RIGHT")
  foot.right:SetPoint("RIGHT", -18, 0) -- clear of the resize grip (screenshot: "37 DPS" touched it)
  foot.right:SetPoint("LEFT", foot.value, "RIGHT", 4, 0) -- all the room left (a fixed 90 px cut the texts)
  Sink.Attach(foot)
  win.foot = foot
  -- empty state text
  win.empty = W.Font(win.body, "body", "OVERLAY", "CENTER")
  win.empty:SetPoint("TOPLEFT", 6, -6)
  win.empty:SetPoint("TOPRIGHT", -6, -6)
  win.empty:SetWordWrap(true)
  if win.empty.SetMaxLines then win.empty:SetMaxLines(3) end
  win.empty:Hide()
  -- resize grip
  local grip = CreateFrame("Button", nil, f)
  grip:SetSize(14, 14)
  grip:SetPoint("BOTTOMRIGHT", -1, 1)
  grip:SetFrameLevel(f:GetFrameLevel() + 20)
  grip.tex = grip:CreateTexture(nil, "OVERLAY")
  grip.tex:SetAllPoints()
  grip.tex:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip.tex:SetAlpha(0.45)
  grip:SetScript("OnEnter", function()
    grip.tex:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip.tex:SetAlpha(1)
  end)
  grip:SetScript("OnLeave", function()
    grip.tex:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip.tex:SetAlpha(0.45)
  end)
  -- Resize (real client, 2026-11-28: "it does not stretch well, it does weird things"): the rows follow the corner
  -- WHILE dragging; the header stays put (top-left anchor); releasing the button anywhere ends the resize (not only
  -- over the 14 px grip); then the height snaps to whole rows and the position is saved.
  local function finishSizing()
    if not win.sizing then
      return
    end
    f:StopMovingOrSizing()
    win.sizing = false
    grip:SetScript("OnUpdate", nil)
    Meter:ApplySize(win, f:GetWidth(), f:GetHeight())
    W.AnchorTopLeft(f, true)
  end
  grip:SetScript("OnMouseDown", function()
    if not win.locked then
      W.AnchorTopLeft(f)
      f:SetResizable(true)
      if f.SetResizeBounds then
        f:SetResizeBounds(160, 80, 600, 900)
      end
      f:StartSizing("BOTTOMRIGHT")
      win.sizing = true
      grip:SetScript("OnUpdate", function()
        if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then
          finishSizing()
        end
      end)
    end
  end)
  grip:SetScript("OnMouseUp", finishSizing)
  f:HookScript("OnSizeChanged", function()
    if win.sizing then
      WS.SafeCall("live resize", Meter.LiveSize, Meter, win)
    end
  end)
  win.grip = grip
  -- drag from anywhere: the frame, the header with its labels and chip, and the footer (each row adds itself)
  W.MakeMovable(f, "meter" .. index, f, head, head.metric, head.session, head.chip, head.fold, head.menu, head.chron, foot)
  win.locked = cfg.locked and true or false
  f.locked = win.locked
  grip:SetShown(not win.locked)
  head:SetScript("OnMouseUp", function(_, button)
    if button == "RightButton" then
      WS.SafeCall("window menu", Meter.WindowMenu, Meter, win)
    end
  end)
  f:SetScript("OnMouseUp", function(_, button)
    if button == "RightButton" then
      WS.SafeCall("window menu", Meter.WindowMenu, Meter, win)
    end
  end)
  f:EnableMouse(true)
  Meter.windows[index] = win
  Meter:ApplyLayout(win)
  WS.After(0, function() Meter:UpdateMenuHint() end, "menu hint")
  W.RestorePosition(f, "meter" .. index, "BOTTOMRIGHT", -360 - (index - 1) * 250, 220)
  W.AnchorTopLeft(f)
  return win
end

-- The menu button glows until it is used once (static glow with "reduce motion").
function Meter:UpdateMenuHint()
  local hint = not WS.settings.menuSeen
  for _, win in pairs(Meter.windows) do
    local menu = win.head.menu
    menu.glow:SetShown(hint)
    if hint and not WS.settings.reduceMotion then
      menu.pulse:Play()
    else
      menu.pulse:Stop()
    end
  end
end

-- How many rows fit in a height (the threat strip counts: 0.2.6 forgot it, so the window grew after a resize).
local function rowsFor(win, height)
  local threatH = win.threat:IsShown() and (win.threat:GetHeight() + 2) or 0
  local rows = math.floor((height - HEAD_H - FOOT_H - PAD * 2 - threatH + 1) / (rowHeight() + 1))
  return math.max(1, math.min(40, rows))
end

function Meter:ApplySize(win, width, height)
  local cfg = win.cfg
  cfg.width = math.max(160, math.min(600, math.floor(width + 0.5)))
  cfg.rows = rowsFor(win, height)
  Meter:ApplyLayout(win)
  WS:Fire("WINDOW_LAYOUT", win)
end

-- While the corner is dragged: rows and header follow the size; the frame's own size is left to the game.
function Meter:LiveSize(win)
  local f = win.frame
  local width = math.max(160, math.min(600, math.floor(f:GetWidth() + 0.5)))
  local rows = rowsFor(win, f:GetHeight())
  if width == win.cfg.width and rows == win.cfg.rows then
    return
  end
  win.cfg.width, win.cfg.rows = width, rows
  Meter.layoutVersion = Meter.layoutVersion + 1
  Meter:LayoutRows(win)
  win.head.hWidth = nil
  Meter:LayoutHeader(win)
  if WS.Live then
    WS.Live:Schedule()
  end
end

function Meter:ApplyLayout(win)
  if win.sizing then
    return -- never fight the player's drag: the resize ends with its own layout
  end
  Meter.layoutVersion = Meter.layoutVersion + 1 -- every row re-anchors and re-colours once
  local cfg = win.cfg
  local f = win.frame
  local rh = rowHeight()
  local threatH = win.threat:IsShown() and (win.threat:GetHeight() + 2) or 0
  f:SetWidth(cfg.width)
  f:SetHeight(HEAD_H + PAD + threatH + cfg.rows * (rh + 1) - 1 + PAD + FOOT_H)
  Meter:LayoutRows(win)
  Meter:ApplyTheme(win)
end

-- Body and rows for the window's current rows (shared by the final layout and the live resize).
function Meter:LayoutRows(win)
  local cfg = win.cfg
  local rh = rowHeight()
  local threatH = win.threat:IsShown() and (win.threat:GetHeight() + 2) or 0
  win.body:ClearAllPoints()
  win.body:SetPoint("TOPLEFT", win.head, "BOTTOMLEFT", PAD, -PAD - threatH)
  win.body:SetPoint("TOPRIGHT", win.head, "BOTTOMRIGHT", -PAD, -PAD - threatH)
  win.body:SetHeight(cfg.rows * (rh + 1))
  for i = 1, cfg.rows do
    local row = win.rows[i] or newRow(win, i)
    win.rows[i] = row
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", win.body, "TOPLEFT", 0, -(i - 1) * (rh + 1))
    row:SetPoint("TOPRIGHT", win.body, "TOPRIGHT", 0, -(i - 1) * (rh + 1))
    row:SetHeight(rh)
    Meter:LayoutRow(win, row)
  end
  for i = cfg.rows + 1, #win.rows do
    win.rows[i]:Hide()
  end
end

function Meter:ApplyTheme(win)
  local t = Theme:Get()
  win.frame:ApplyTheme()
  -- the header sits on the panel's own base (no separate grey band): only a thin gold line under it
  win.head.bg:SetColorTexture(0, 0, 0, 0)
  W.SetColor(win.head.line, t.headLine)
  W.SetColor(win.foot.line, t.footLine)
  win.head.crest:Hide()
  win.head.metric:ClearAllPoints()
  win.head.metric:SetPoint("LEFT", win.head, "LEFT", 7, 0)
  local dim = t.dim
  win.foot.name:SetTextColor(dim[1], dim[2], dim[3])
  win.foot.right:SetTextColor(dim[1], dim[2], dim[3])
  win.head.timer:SetTextColor(dim[1], dim[2], dim[3])
end

-- Header texts: metric + session labels, timer, chip
function Meter:SetHeader(win, chipCode, badges, timerSeconds)
  local cfg = win.cfg
  local m = Meter.METRICS[cfg.metric]
  local width = win.frame:GetWidth()
  local head = win.head
  -- labels, widths and chip style only change with the metric, the session, the width, the state or the theme
  -- "This dungeon" becomes "This raid" with the run; a boss or a past run shows its own name
  local sessionLabel = Meter:SessionLabel(cfg.session, win.view and win.view.rec)
  if head.hMetric ~= cfg.metric or head.hSession ~= sessionLabel or head.hWidth ~= width or head.hv ~= Meter.layoutVersion then
    head.hMetric, head.hSession, head.hWidth, head.hv = cfg.metric, sessionLabel, width, Meter.layoutVersion
    -- full and short titles: the layout uses the short one only when the full one leaves no room for the session
    head.metricFull = L[m.label] or cfg.metric
    head.metricShort = L[m.label .. "_SHORT"] or head.metricFull
    head.metric.label:SetText(head.metricFull)
    head.session.label:SetText(sessionLabel)
    head.hChip = nil
    head.dirty = true
  end
  if head.hChip ~= chipCode then
    head.hChip = chipCode
    head.dirty = true
    local text, icon = chipText(chipCode)
    head.chip.label:SetText(text)
    if icon then
      Theme:SetIcon(head.chip.icon, icon)
    end
    -- no state, no pill (an empty pill showed in "Bosses only" with no bosses yet)
    head.chip:SetShown(text ~= "")
    local t = Theme:Get()
    local chip = head.chip
    if chipCode == "FINAL" or chipCode == "PREVIOUS" then
      -- the wax seal (mockup D): dark red pill, red outline, ivory text
      W.SetColor(chip.bg, t.seal)
      W.SetColor(chip.outline, t.sealLine)
      chip.label:SetTextColor(t.sealText[1], t.sealText[2], t.sealText[3])
    elseif chipCode == "LIVE" then
      chip.bg:SetColorTexture(1, 0.75, 0.35, 0.14)
      chip.outline:SetColorTexture(1, 0.8, 0.45, 0.45)
      chip.label:SetTextColor(1, 0.91, 0.78)
    else
      chip.bg:SetColorTexture(1, 1, 1, 0.08)
      chip.outline:SetColorTexture(1, 1, 1, 0.25)
      chip.label:SetTextColor(t.text[1], t.text[2], t.text[3])
    end
  end
  win.chipCode, win.badges = chipCode, badges
  local seconds = type(timerSeconds) == "number" and math.floor(timerSeconds) or nil
  if head.hTimer ~= seconds then
    if (head.hTimer == nil) ~= (seconds == nil) then
      head.dirty = true -- the timer appears or goes: the header is laid out again
    end
    head.hTimer = seconds
    if seconds then
      local text = WS.Format.Duration(seconds)
      head.timer:SetText(text)
      if #text ~= head.hTimerLen then
        head.hTimerLen = #text -- "9:59" -> "10:00": the timer needs a little more room
        head.dirty = true
      end
    end
  end
  if head.dirty then
    head.dirty = false
    Meter:LayoutHeader(win)
  end
  local hasErrors = WS.errorCount > 0
  if head.hErr ~= hasErrors then
    head.hErr = hasErrors
    head.err:SetShown(hasErrors)
  end
end

-- Header layout from the REAL text widths (GetStringWidth). 0.2.5 guessed 6-7 px per letter: in the real client the
-- chip lost its word in a normal 240 px window and "Combates anteriores" ran over the timer and the chip
-- (screenshots, 2026-11-28). Space goes by priority, right to left: menu and fold (always), the metric title, the
-- chip (its icon at least, then its word), the timer, the chronicle seal; the session gets what is left, cut with
-- "..." (hidden under 24 px).
local CREST, GAP = 23, 6
local function textWidth(fs)
  -- GetStringWidth is bounded by the width the label already has: once cut ("Da..."), it measured the cut text and
  -- never grew back (screenshot, 2026-11-28). The unbounded width is the real one.
  local measure = fs.GetUnboundedStringWidth or fs.GetStringWidth
  if not fs.GetUnboundedStringWidth then
    fs:SetWidth(0) -- 0 = no limit, then GetStringWidth gives the full text
  end
  local ok, w = pcall(measure, fs)
  if ok and type(w) == "number" and w == w and w >= 0 then -- header texts are ours: never secret
    return math.ceil(w)
  end
  local text = fs:GetText()
  return type(text) == "string" and #text * 6 or 40
end

local function planHeader(win, metricText)
  local head = win.head
  local width = win.frame:GetWidth()
  head.metric.label:SetText(metricText)
  local fullW = textWidth(head.metric.label) + 4
  local plan = { metricW = math.min(110, fullW), metricCut = fullW > 110 }
  local free = width - CREST - plan.metricW - (3 + 16 + 2 + 14) - 4 -- left of the fold button, right of the title
  plan.chipShown = head.chip:IsShown()
  if plan.chipShown then
    plan.wordW = textWidth(head.chip.label) + 20
    free = free - 16 - 4 -- its icon, always
    plan.word = free >= plan.wordW - 16
    if plan.word then
      free = free - (plan.wordW - 16)
    end
  end
  if head.hTimer ~= nil then
    plan.timerW = textWidth(head.timer) + 4
    plan.timer = free >= plan.timerW + 5
    if plan.timer then
      free = free - plan.timerW - 5
    end
  end
  plan.chron = head.chronWanted and free >= 16
  if plan.chron then
    free = free - 16
  end
  plan.sessionAvail = free - GAP
  plan.session = plan.sessionAvail >= 24
  return plan
end

function Meter:LayoutHeader(win)
  local head = win.head
  local plan = planHeader(win, head.metricFull or head.metric.label:GetText() or "")
  if (not plan.session or plan.metricCut) and head.metricShort and head.metricShort ~= head.metricFull then
    local short = planHeader(win, head.metricShort)
    -- also when the full title is cut anyway: "Damage to ene..." when "Enemies" fits (review)
    if short.session or (short.word and not plan.word) or (short.timer and not plan.timer)
      or (plan.metricCut and not short.metricCut) then
      plan = short -- the short title ("Damage") makes room for the rest
    else
      head.metric.label:SetText(head.metricFull)
    end
  end
  head.metric:SetWidth(plan.metricW)
  head.metric.label:SetWidth(plan.metricW)
  if plan.chipShown then
    head.chip.label:SetShown(plan.word)
    head.chip:SetWidth(plan.word and plan.wordW or 16)
  end
  local anchor, gap = plan.chipShown and head.chip or head.fold, 4
  head.timer:SetShown(plan.timer and true or false)
  if plan.timer then
    head.timer:SetWidth(plan.timerW)
    head.timer:ClearAllPoints()
    head.timer:SetPoint("RIGHT", anchor, "LEFT", -5, 0)
    anchor, gap = head.timer, 2
  end
  -- chronicle seal and the "queued" hourglass sit left of whatever is last on the right
  head.chron:SetShown(plan.chron and true or false)
  head.chron:ClearAllPoints()
  head.chron:SetPoint("RIGHT", anchor, "LEFT", -gap, 0)
  head.queued:ClearAllPoints()
  head.queued:SetPoint("RIGHT", anchor, "LEFT", -gap, 0)
  -- session: what is left, cut by the game with "..."
  head.session:SetShown(plan.session)
  if plan.session then
    local w = math.min(textWidth(head.session.label) + 4, plan.sessionAvail)
    head.session:SetWidth(w)
    head.session.label:SetWidth(w)
  end
end

-- rec (optional): the record the window shows, for the name of a boss ("Grubbis") or a past run ("Gnomeregan").
function Meter:SessionLabel(session, rec)
  if session == "current" then return L.SESSION_CURRENT end
  if session == "overall" then return L.SESSION_OVERALL end
  if session == "bosses" then return L.SESSION_BOSSES end
  if session == "run" then
    local v = WS.History and WS.History.visit
    return (v and v.kind == "raid") and L.SESSION_RUN_RAID or L.SESSION_RUN_DUNGEON
  end
  if type(session) == "string" and rec and type(rec.encName) == "string" then
    if session:find("^pastboss:") then
      return string.format(L.SESSION_PAST_BOSSES, rec.encName)
    elseif session:find("^pastrun:") or session:find("^fight:") then
      return rec.encName
    end
  end
  return L.SESSION_PAST
end

-- Visibility (§6.3) ----------------------------------------------------------------------------------------------------
function Meter:ShouldShow()
  local s = WS.settings
  if Meter.forceShown then
    return true -- demo and guide
  end
  if s.companion or Meter.userHidden then
    return false
  end
  if Meter.expanded == true and not Meter.autoExpanded then
    return true -- you asked for it (/dps, the pill, a fight from the history): it was ignored when folded (review)
  end
  if s.collapsed or s.visibility == "hidden" then
    return false -- folded into the pill by the player (it stays folded until the pill is clicked)
  end
  if s.visibility == "always" then
    return true
  end
  if s.visibility == "combat" then
    return WS:InCombat() or (WS.State.S ~= nil and WS.State:ChipCurrent() ~= "FINAL")
  end
  -- auto: the meter in a group or an instance; solo, the pill (unless it expanded)
  local inside = WS.API.Instance()
  return inside or WS.API.InGroup() or Meter.expanded == true
end

function Meter:UpdateVisibility()
  local show = Meter:ShouldShow()
  for _, win in pairs(Meter.windows) do
    win.frame:SetShown(show)
  end
  WS:Fire("METER_VISIBILITY", show)
end

-- Fold into the pill / unfold from it (remembered between sessions).
function Meter:Fold()
  WS.settings.collapsed = true
  Meter.expanded = false
  Meter:UpdateVisibility()
end

function Meter:Unfold()
  Meter:Show()
end

-- Show the meter because you asked: unfolds it, whatever the visibility setting says.
function Meter:Show()
  WS.settings.collapsed = false
  Meter.userHidden = false
  Meter.expanded = true
  Meter.autoExpanded = false -- your request, not the elite-target one
  Meter:UpdateVisibility()
  WS:Fire("REFRESH")
end

function Meter:Hide()
  Meter.userHidden = true
  Meter.expanded = false
  Meter:UpdateVisibility()
end

function Meter:ToggleAll()
  if Meter:ShouldShow() then
    Meter:Hide()
  else
    Meter:Show()
  end
end

-- One lock for every window: each window used to flip its own state, so they could end up opposite (review).
function Meter:ToggleLock()
  local first = Meter.windows[1]
  local locked = not (first and first.locked)
  for _, win in pairs(Meter.windows) do
    win.locked = locked
    win.cfg.locked = locked -- remembered between sessions
    win.frame.locked = locked
    win.grip:SetShown(not locked)
    win.frame:EnableMouse(not (locked and WS.settings.clickThrough))
  end
  WS:Print(locked and L.LOCKED or L.UNLOCKED)
end

function Meter:CycleMetric(step)
  local win = Meter.windows[1]
  if not win then
    return
  end
  local order = Meter.METRIC_ORDER
  local pos = 1
  for i, k in ipairs(order) do
    if k == win.cfg.metric then
      pos = i
    end
  end
  win.cfg.metric = order[(pos - 1 + (step or 1)) % #order + 1]
  WS:Fire("REFRESH")
end

-- Menus (MenuUtil, §10.6) ------------------------------------------------------------------------------------------------
local function contextMenu(owner, build)
  if MenuUtil and MenuUtil.CreateContextMenu then
    MenuUtil.CreateContextMenu(owner, function(_, root)
      WS.SafeCall("menu", build, root)
    end)
  end
end

-- The metric and session choices are filled into any menu description: the header's own menus (click the title or
-- the session) and the window menu's "Metric >" and "Session >" submenus. Those used to be buttons that opened
-- another menu from inside a click, and the session label in the header hides in a narrow window (0.3.1: "I can't
-- find where to choose", in the real client).
function Meter:FillMetricMenu(desc, win)
  for _, key in ipairs(Meter.METRIC_ORDER) do
    local m = Meter.METRICS[key]
    desc:CreateRadio(L[m.label], function(v) return win.cfg.metric == v end, function(v)
      win.cfg.metric = v
      WS:Fire("REFRESH")
    end, key)
  end
end

function Meter:MetricMenu(win)
  contextMenu(win.head.metric, function(root)
    root:CreateTitle(L.MENU_METRIC)
    Meter:FillMetricMenu(root, win)
  end)
end

local function bossLabel(f)
  return (f.encName or L.FIGHT_UNNAMED) .. "  " .. WS.Format.Duration(f.dur or 0) .. (f.ok == false and ("  " .. L.CARD_DEFEAT) or "")
end

function Meter:FillSessionMenu(desc, win)
  local function choose(v)
    win.cfg.session = v
    WS:Fire("REFRESH")
  end
  local function isChosen(v) return win.cfg.session == v end
  for _, key in ipairs({ "current", "run", "bosses", "overall" }) do
    desc:CreateRadio(Meter:SessionLabel(key), isChosen, choose, key)
  end
  local H = WS.History
  -- each boss of this run on its own (0.3.1): "Bosses only" adds them all up
  local bosses = H and H:VisitBosses() or {}
  if #bosses > 0 then
    local v = H.visit
    local list = desc:CreateButton((v and v.kind == "raid") and L.SESSION_RUN_BOSSES_RAID or L.SESSION_RUN_BOSSES)
    for _, f in ipairs(bosses) do
      list:CreateRadio(bossLabel(f), isChosen, choose, "fight:" .. f.id)
    end
  end
  -- finished runs, newest first (0.3.1): the whole run, its bosses added up, or one boss
  local runs = H and H:PastRuns(10) or {}
  if #runs > 0 then
    local list = desc:CreateButton(L.SESSION_PAST_RUNS)
    for _, r in ipairs(runs) do
      local when = WS.HistoryPanel and WS.HistoryPanel.When(r.t) or ""
      local label = when .. "  " .. (r.name or L.FIGHT_UNNAMED) .. "  " .. string.format(L.FOOT_BOSSES, #r.bosses)
      local item = list:CreateButton(label)
      item:CreateRadio(L.SESSION_RUN_WHOLE, isChosen, choose, "pastrun:" .. r.key)
      if #r.bosses > 0 then
        item:CreateRadio(L.SESSION_BOSSES, isChosen, choose, "pastboss:" .. r.key)
        if item.CreateDivider then
          item:CreateDivider()
        end
        for _, f in ipairs(r.bosses) do
          item:CreateRadio(bossLabel(f), isChosen, choose, "fight:" .. f.id)
        end
      end
    end
  end
  -- the last 12 fights only (the menu never grows: the full list lives in the scrolling history panel)
  local past = desc:CreateButton(L.SESSION_PAST)
  local fights = WS.db.fights
  for i = #fights, math.max(1, #fights - 11), -1 do
    local f = fights[i]
    local when = WS.HistoryPanel and WS.HistoryPanel.When(f.t) or ""
    local mark = f.kind == "boss" and (Theme:Markup("boss", 12) .. " ") or ""
    local label = when .. "  " .. mark .. (f.encName or L.FIGHT_UNNAMED) .. "  " .. WS.Format.Duration(f.dur or 0)
    past:CreateButton(label, function()
      win.cfg.session = "fight:" .. f.id
      WS:Fire("REFRESH")
    end)
  end
  if #fights == 0 then
    past:CreateButton(L.HISTORY_EMPTY, function() end)
  end
  if past.CreateDivider then
    past:CreateDivider()
  end
  past:CreateButton(L.HISTORY_OPEN, function()
    if WS.HistoryPanel then WS.HistoryPanel:Open() end
  end)
end

function Meter:SessionMenu(win)
  contextMenu(win.head.session, function(root)
    root:CreateTitle(L.MENU_SESSION)
    Meter:FillSessionMenu(root, win)
  end)
end

function Meter:WindowMenu(win)
  contextMenu(win.frame, function(root)
    root:CreateTitle(L.ADDON_NAME)
    Meter:FillMetricMenu(root:CreateButton(L.MENU_METRIC), win)
    Meter:FillSessionMenu(root:CreateButton(L.MENU_SESSION), win)
    if WS.Share then
      -- what this window shows, to the chat you pick (only now, on this click)
      WS.Share:AddMenu(root, function() return WS.Share:FromWindow(win) end)
    end
    local themes = root:CreateButton(L.MENU_THEME)
    for _, key in ipairs(Theme.ORDER) do
      themes:CreateRadio(L["CHOICE_theme_" .. key] or key, function(v) return WS.settings.theme == v end, function(v)
        WS.Store:SetSetting("theme", v)
      end, key)
    end
    root:CreateCheckbox(L.MENU_SOLO, function() return WS.settings.soloMode end, function()
      WS.settings.soloMode = not WS.settings.soloMode
      WS:Fire("REFRESH")
    end)
    root:CreateButton(win.locked and L.MENU_UNLOCK or L.MENU_LOCK, function() Meter:ToggleLock() end)
    if #Meter.windows < 2 then
      root:CreateButton(L.MENU_ADD_WINDOW, function() Meter:AddWindow() end)
    elseif win.index > 1 then
      root:CreateButton(L.MENU_REMOVE_WINDOW, function() Meter:RemoveWindow(win.index) end)
    end
    root:CreateButton(L.MENU_LAST_CHRONICLE, function() DPSChronicle_LastChronicle() end)
    root:CreateButton(L.MENU_HISTORY, function() if WS.HistoryPanel then WS.HistoryPanel:Open() end end)
    root:CreateButton(L.MENU_GUIDE, function() if WS.Guide then WS.Guide:Open() end end)
    root:CreateButton(L.MENU_SETTINGS, function() if WS.SettingsPanel then WS.SettingsPanel:Open() end end)
    root:CreateButton(L.MENU_RESET_GAME, function() Meter:ConfirmReset() end)
  end)
end

function Meter:AddWindow(metric)
  local windows = WS.settings.windows
  if #windows >= 2 then
    return
  end
  local first = Meter.windows[1]
  windows[#windows + 1] = { metric = metric or "HealingDone", session = "current", rows = 5, width = 240,
    locked = first and first.locked or nil } -- the same lock as the others
  local index = #windows
  local pooled = Meter.pool and Meter.pool[index]
  if pooled then
    -- reuse the frame of a removed window: frames are never destroyed in WoW, so creating a new one each time
    -- leaked a frame (and reused the global name) on every remove + add (audit, 0.1.6)
    Meter.pool[index] = nil
    pooled.cfg = windows[index]
    pooled.locked = pooled.cfg.locked and true or false
    pooled.frame.locked = pooled.locked
    pooled.grip:SetShown(not pooled.locked)
    pooled.head.hv = nil -- header caches: repaint everything
    Meter.windows[index] = pooled
    Meter:ApplyLayout(pooled)
  else
    Meter:CreateWindow(index)
  end
  Meter:UpdateVisibility()
  WS:Fire("REFRESH")
end

function Meter:RemoveWindow(index)
  local win = Meter.windows[index]
  if win then
    win.frame:Hide()
    Meter.windows[index] = nil
    Meter.pool = Meter.pool or {}
    Meter.pool[index] = win
    table.remove(WS.settings.windows, index)
  end
end

-- "Reiniciar datos del juego": explicit, confirmed, and it says it wipes Blizzard's and other meters' data (§5.3).
function Meter:ConfirmReset()
  if WS.Confirm then
    WS.Confirm(L.RESET_GAME_CONFIRM, function()
      WS.API.ResetGameMeter()
    end)
  end
end

-- Row interaction --------------------------------------------------------------------------------------------------------
function Meter:RowClicked(win, row, button)
  if button == "RightButton" then
    Meter:WindowMenu(win)
    return
  end
  if WS.Breakdown then
    WS.Breakdown:OpenFromRow(win, row)
  end
end

function Meter:RowEnter(win, row)
  if WS.Live then
    WS.Live:RowTooltip(win, row)
  end
end

-- Tooltip for SETTLED rows only (plain values from our own record; live rows use WS.LiveTooltip, §0.7).
function Meter:RecordTooltip(win, row, shownName)
  local src = row.source
  if not GameTooltip or not src or not src.record then
    return
  end
  GameTooltip:SetOwner(row, "ANCHOR_LEFT")
  GameTooltip:SetText(shownName or L.NAME_HIDDEN, 1, 1, 1)
  if src.enemy then
    -- only each enemy's total is kept: no spells, and no "click" (it opens nothing)
    GameTooltip:AddLine(L.TIP_ENEMY_TOTAL_ONLY, 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
    return
  end
  local rec = src.record
  local m = Meter.METRICS[win.cfg.metric]
  local spells = (src.me and rec.sp and rec.sp.me and rec.sp.me[m.type])
    or (rec.sp and rec.sp.top and rec.sp.top[src.key] and rec.sp.top[src.key][m.type]) or {}
  local total = 0
  for _, sp in ipairs(spells) do
    total = total + (sp.total or 0)
  end
  for i = 1, math.min(3, #spells) do
    local sp = spells[i]
    GameTooltip:AddDoubleLine(sp.name or "?", WS.Format.Abbrev(sp.total) .. "  "
      .. WS.Format.Pct(total > 0 and sp.total / total or 0), 1, 0.95, 0.85, 1, 1, 1)
  end
  GameTooltip:AddLine(L.TIP_CLICK_BREAKDOWN, 0.6, 0.6, 0.6)
  GameTooltip:Show()
end

-- Clicking the chip opens the guide on the page that explains the states (it used to print to chat, which
-- repeated the line on every click: seen in the client, 2026-11-28).
function Meter:ExplainChip(win)
  if WS.Guide then
    WS.Guide:Open("states")
  end
end

function Meter:ChipTooltip(win, owner)
  if not GameTooltip then
    return
  end
  GameTooltip:SetOwner(owner, "ANCHOR_BOTTOMLEFT")
  local code = win.chipCode or "LIVE"
  GameTooltip:SetText(L["CHIP_LONG_" .. code] or L.CHIP_LONG_LIVE, 1, 1, 1)
  local b = win.badges or {}
  if b.updated then GameTooltip:AddLine(L.BADGE_UPDATED, 0.8, 0.8, 0.8, true) end
  if b.incomplete then GameTooltip:AddLine(L.BADGE_INCOMPLETE, 0.8, 0.8, 0.8, true) end
  if b.notSaved then GameTooltip:AddLine(L.BADGE_NOT_SAVED, 0.8, 0.8, 0.8, true) end
  if b.namesHidden then GameTooltip:AddLine(L.BADGE_NAMES_HIDDEN, 0.8, 0.8, 0.8, true) end
  GameTooltip:AddLine(L.CHIP_CLICK, 0.6, 0.6, 0.6, true)
  GameTooltip:Show()
end

-- Lifecycle ----------------------------------------------------------------------------------------------------------------
function Meter:OnEnable()
  for i = 1, #WS.settings.windows do
    Meter:CreateWindow(i)
  end
  Meter:UpdateVisibility()
  for _, event in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA" }) do
    WS:RegisterEvent(event, Meter, function() Meter:UpdateVisibility() end)
  end
  WS:On("COMBAT_STARTED", Meter, function() Meter:UpdateVisibility() end)
  WS:On("COMBAT_ENDED", Meter, function() Meter:UpdateVisibility() end)
  -- "in combat" hides the meter when the fight is sealed (FINAL), seconds after combat ends: nothing rechecked it
  local function combatOnly()
    if WS.settings.visibility == "combat" then
      Meter:UpdateVisibility()
    end
  end
  for _, message in ipairs({ "STATE_CHANGED", "FIGHT_SETTLED", "FIGHT_NOT_SAVED", "FIGHT_SHOWN" }) do
    WS:On(message, Meter, combatOnly)
  end
  WS:On("SETTING_CHANGED", Meter, function(_, key)
    if key == "reduceMotion" then
      Meter:UpdateMenuHint()
    end
    if key == "theme" then
      W.RefreshPanels() -- every panel (meter, chronicle, breakdown, pill, tooltip, dialogs) re-styles itself
    end
    if key == "theme" or key == "textScale" or key == "barHeight" then
      W.RestyleAll() -- every label of every panel, not only the meter's rows
      for _, win in pairs(Meter.windows) do
        Meter:ApplyLayout(win)
      end
    end
    Meter:UpdateVisibility()
    WS:Fire("REFRESH")
  end)
  WS:On("CHRONICLE_FOLDED", Meter, function()
    for _, win in pairs(Meter.windows) do
      win.head.chronWanted = true
      Meter:LayoutHeader(win)
    end
  end)
  local function noSeal()
    for _, win in pairs(Meter.windows) do
      win.head.chronWanted = false
      Meter:LayoutHeader(win)
    end
  end
  WS:On("CHRONICLE_SHOWN", Meter, noSeal)
  WS:On("CHRONICLE_CLEARED", Meter, noSeal)
  WS:On("ERROR_REPORTED", Meter, function()
    for _, win in pairs(Meter.windows) do
      win.head.err:Show()
    end
  end)
end
