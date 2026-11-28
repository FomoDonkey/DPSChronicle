-- The FINAL ritual (docs/PROMPT_MAESTRO.md §7.2): when a fight settles (always out of combat, so no secrets), a gold
-- ink sweep crosses the meter, the % column "writes itself" in its wake, the chip becomes a wax seal, and your row
-- flashes if you broke a record. AnimationGroups only (no OnUpdate). "Reduce motion": a 150 ms fade.
local _, WS = ...
local Ritual = WS:NewModule("Ritual")
WS.Ritual = Ritual

local Theme = WS.Theme
local SWEEP, STAGGER = 0.35, 0.03

local function ensure(win)
  if win.ink then
    return
  end
  local ink = win.body:CreateTexture(nil, "OVERLAY", nil, 7)
  ink:SetTexture(Theme.MEDIA .. "ink")
  ink:SetBlendMode("ADD")
  ink:SetWidth(70)
  ink:SetPoint("TOPLEFT", win.body, "TOPLEFT", -70, 0)
  ink:SetPoint("BOTTOMLEFT", win.body, "BOTTOMLEFT", -70, 0)
  ink:SetAlpha(0)
  local g = ink:CreateAnimationGroup()
  local move = g:CreateAnimation("Translation")
  move:SetDuration(SWEEP)
  move:SetSmoothing("IN_OUT")
  local fadeIn = g:CreateAnimation("Alpha")
  fadeIn:SetFromAlpha(0)
  fadeIn:SetToAlpha(0.9)
  fadeIn:SetDuration(SWEEP * 0.3)
  local fadeOut = g:CreateAnimation("Alpha")
  fadeOut:SetFromAlpha(0.9)
  fadeOut:SetToAlpha(0)
  fadeOut:SetStartDelay(SWEEP * 0.7)
  fadeOut:SetDuration(SWEEP * 0.3)
  g:SetScript("OnFinished", function() ink:SetAlpha(0) end)
  win.ink, win.inkGroup, win.inkMove = ink, g, move
  -- chip stamp
  local stamp = win.head.chip:CreateAnimationGroup()
  local scale = stamp:CreateAnimation("Scale")
  scale:SetScaleFrom(1.5, 1.5)
  scale:SetScaleTo(1, 1)
  scale:SetDuration(0.18)
  scale:SetSmoothing("OUT")
  win.stamp = stamp
end

local function fadeRegion(region, delay, duration)
  if not region.wsFade then
    local g = region:CreateAnimationGroup()
    local a = g:CreateAnimation("Alpha")
    a:SetFromAlpha(0)
    a:SetToAlpha(1)
    region.wsFade, region.wsFadeAnim = g, a
  end
  region.wsFadeAnim:SetStartDelay(delay)
  region.wsFadeAnim:SetDuration(duration)
  region.wsFade:Stop()
  region.wsFade:Play()
end

local function flashRow(row)
  if not row.flash then
    local tex = row.text:CreateTexture(nil, "OVERLAY", nil, 6)
    tex:SetAllPoints(row)
    tex:SetColorTexture(1, 0.86, 0.5, 1)
    tex:SetBlendMode("ADD")
    tex:SetAlpha(0)
    local g = tex:CreateAnimationGroup()
    local up = g:CreateAnimation("Alpha")
    up:SetFromAlpha(0)
    up:SetToAlpha(0.45)
    up:SetDuration(0.2)
    local down = g:CreateAnimation("Alpha")
    down:SetFromAlpha(0.45)
    down:SetToAlpha(0)
    down:SetStartDelay(0.2)
    down:SetDuration(0.4)
    g:SetScript("OnFinished", function() tex:SetAlpha(0) end)
    row.flash, row.flashGroup = tex, g
  end
  row.flashGroup:Stop()
  row.flashGroup:Play()
end

function Ritual:Play(win, rec)
  ensure(win)
  local reduce = WS.settings.reduceMotion
  if reduce then
    for _, row in ipairs(win.rows) do
      if row:IsShown() then
        fadeRegion(row.pct, 0, 0.15)
      end
    end
    return
  end
  local width = win.body:GetWidth() + 140
  win.inkMove:SetOffset(width, 0)
  win.inkGroup:Stop()
  win.inkGroup:Play()
  for i, row in ipairs(win.rows) do
    if row:IsShown() then
      fadeRegion(row.pct, (i - 1) * STAGGER + SWEEP * 0.3, 0.2)
      fadeRegion(row.name, (i - 1) * STAGGER + SWEEP * 0.3, 0.2)
    end
  end
  win.stamp:Stop()
  win.stamp:Play()
  if rec and rec.record then
    for _, row in ipairs(win.rows) do
      if row:IsShown() and row.isMe then
        flashRow(row)
      end
    end
  end
end

function Ritual:OnEnable()
  WS:On("FIGHT_SETTLED", Ritual, function(_, rec, fight)
    if fight and fight.ritualDone then
      return -- once per fight: recaptures are silent (§4.3)
    end
    if fight then
      fight.ritualDone = true
    end
    -- play after the windows repainted with the settled record
    WS.After(0.05, function()
      WS.Live:Refresh() -- paint the settled record first, then ink it
      for _, win in pairs(WS.Meter.windows) do
        if win.frame:IsShown() and win.cfg.session == "current" then
          Ritual:Play(win, rec)
        end
      end
    end, "Ritual")
  end)
end
