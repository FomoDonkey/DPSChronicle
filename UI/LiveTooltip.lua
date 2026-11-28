-- Our own tooltip for live data (docs/PROMPT_MAESTRO.md §0.7, §5.1): secrets never go through GameTooltip, where
-- other tooltip addons would read them and throw errors in their own code.
local _, WS = ...
local Tip = {}
WS.LiveTooltip = Tip

local W, Sink = WS.Widgets, WS.SecretSink

local function build()
  local f = W.Panel(UIParent, "DPSChronicleLiveTooltip", false)
  f:SetFrameStrata("TOOLTIP")
  f:SetSize(180, 58)
  f.name = W.Font(f, "body", "OVERLAY", "LEFT")
  f.name:SetPoint("TOPLEFT", 8, -7)
  f.name:SetPoint("TOPRIGHT", -8, -7)
  f.value = W.Font(f, "value", "OVERLAY", "LEFT")
  f.value:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -4)
  f.value:SetWidth(80)
  f.sec = W.Font(f, "value", "OVERLAY", "RIGHT")
  f.sec:SetPoint("TOPRIGHT", f.name, "BOTTOMRIGHT", 0, -4)
  f.sec:SetWidth(80)
  f.foot = W.Font(f, "small", "OVERLAY", "LEFT")
  f.foot:SetPoint("BOTTOMLEFT", 8, 6)
  f.foot:SetWidth(164)
  W.Wrap(f.foot, 4) -- one line cut "For enemies only the total..." (review)
  W.Tint(f.foot, "dim")
  f:SetClampedToScreen(true)
  Sink.Attach(f)
  f:Hide()
  return f
end

function Tip:Begin(owner)
  self.frame = self.frame or build()
  local f = self.frame
  f.name:SetText("")
  f.value:SetText("")
  f.sec:SetText("")
  f.foot:SetText("")
  f:ClearAllPoints()
  -- on the side with room: left of the meter, or right of it when the meter sits at the left edge (off-screen)
  local left = owner.GetLeft and owner:GetLeft()
  if type(left) == "number" and left < f:GetWidth() + 12 then
    f:SetPoint("LEFT", owner, "RIGHT", 6, 0)
  else
    f:SetPoint("RIGHT", owner, "LEFT", -6, 0)
  end
end

-- The footer is plain text (never secret), so it can be measured: the box grows to hold it and follows text size.
function Tip:SetFooter(text)
  local f = self.frame
  f.foot:SetText(text or "")
  local Theme = WS.Theme
  local footH = tonumber(f.foot:GetStringHeight()) or Theme:FontSize("small")
  f:SetHeight(math.ceil(7 + Theme:FontSize("body") + 3 + 4 + Theme:FontSize("value") + 3 + 6 + footH + 6))
end

function Tip:Show()
  if self.frame then
    self.frame:Show()
  end
end

function Tip:Hide()
  if self.frame then
    self.frame:Hide()
  end
end
