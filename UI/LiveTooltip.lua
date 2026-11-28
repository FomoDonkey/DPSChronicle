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
  f.foot:SetPoint("BOTTOMRIGHT", -8, 6)
  local dim = WS.Theme:Get().dim
  f.foot:SetTextColor(dim[1], dim[2], dim[3])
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
  f:SetPoint("RIGHT", owner, "LEFT", -6, 0)
end

function Tip:SetFooter(text)
  self.frame.foot:SetText(text or "")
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
