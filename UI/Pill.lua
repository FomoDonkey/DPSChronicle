-- The solo pill (docs/PROMPT_MAESTRO.md §6.3, §7.6): 120 x 22, your number, chronicle and death badges. It replaces
-- the meter when you play alone, so the meter does not pop in on every quest mob. Click: expand the meter.
local _, WS = ...
local Pill = WS:NewModule("Pill")
WS.Pill = Pill

local W, Theme, Sink = WS.Widgets, WS.Theme, WS.SecretSink
local L = WS.L

local function build()
  local f = W.Panel(UIParent, "DPSChroniclePill", false)
  f:SetSize(132, 22)
  f:SetFrameStrata("MEDIUM")
  f.icon = W.Icon(f, "quill", 14)
  f.icon:SetPoint("LEFT", 4, 0)
  f.value = W.Font(f, "value", "OVERLAY", "RIGHT")
  f.value:SetPoint("LEFT", f.icon, "RIGHT", 2, 0)
  f.value:SetWidth(46)
  f.name = W.Font(f, "small", "OVERLAY", "LEFT") -- unused label slot (sink needs .name)
  f.name:Hide()
  f.unit = W.Font(f, "small", "OVERLAY", "LEFT")
  f.unit:SetPoint("LEFT", f.value, "RIGHT", 2, 0)
  f.unit:SetText(L.UNIT_DPS)
  f.chronicle = W.Icon(f, "seal", 14)
  f.chronicle:SetPoint("RIGHT", -4, 0)
  f.chronicle:Hide()
  f.death = W.Icon(f, "deadly", 13)
  f.death:SetPoint("RIGHT", f.chronicle, "LEFT", -2, 0)
  f.death:Hide()
  Sink.Attach(f)
  f:EnableMouse(true)
  -- the chronicle seal is its own button: click it to reopen the folded chronicle
  f.chronBtn = CreateFrame("Button", nil, f)
  f.chronBtn:SetAllPoints(f.chronicle)
  f.chronBtn:SetScript("OnClick", function(self)
    if not W.IsDragging(self) then
      f.chronicle:Hide()
      self:Hide()
      WS.FightCard:ShowLast()
    end
  end)
  f.chronBtn:Hide()
  -- anywhere else on the pill: unfold the meter
  f:SetScript("OnMouseUp", function()
    if W.IsDragging(f) then
      return -- releasing after moving the pill does not toggle anything
    end
    WS.Meter:Unfold()
  end)
  f:SetScript("OnEnter", function(self)
    if GameTooltip then
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(L.ADDON_NAME, 0.88, 0.71, 0.35)
      GameTooltip:AddLine(L.PILL_TIP, 1, 1, 1, true)
      GameTooltip:Show()
    end
  end)
  f:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  W.MakeMovable(f, "pill", f, f.chronBtn)
  W.RestorePosition(f, "pill", "BOTTOMRIGHT", -360, 220)
  f:Hide()
  return f
end

function Pill:IsShown()
  return self.frame and self.frame:IsShown()
end

function Pill:Update(meterShown)
  self.frame = self.frame or build()
  local s = WS.settings
  -- the pill stands in for the meter: solo in "auto", or anywhere once the player folded the meter
  local show = not meterShown and not s.companion and s.visibility ~= "hidden" and not WS.Meter.userHidden
    and (s.visibility == "auto" or s.collapsed)
  self.frame:SetShown(show and true or false)
end

function Pill:OnEnable()
  WS:On("METER_VISIBILITY", Pill, function(_, shown) Pill:Update(shown) end)
  WS:On("CHRONICLE_FOLDED", Pill, function()
    if Pill.frame then
      Pill.frame.chronicle:Show()
      Pill.frame.chronBtn:Show()
    end
  end)
  local function noSeal()
    if Pill.frame then
      Pill.frame.chronicle:Hide()
      Pill.frame.chronBtn:Hide()
    end
  end
  WS:On("CHRONICLE_SHOWN", Pill, noSeal)
  WS:On("CHRONICLE_CLEARED", Pill, noSeal)
  WS:On("DEATH_BADGE", Pill, function()
    if Pill.frame then Pill.frame.death:Show() end
  end)
  WS:On("COMBAT_STARTED", Pill, function()
    if Pill.frame then Pill.frame.death:Hide() end
  end)
  -- auto-expand the meter for elites/rares, dungeons and your death (§6.3)
  WS:RegisterEvent("PLAYER_TARGET_CHANGED", Pill, function()
    if WS:InCombat() then
      return
    end
    local class = WS.Secret.read(WS.API.Call(UnitClassification, "target"))
    if class == "elite" or class == "rare" or class == "rareelite" or class == "worldboss" then
      if not WS.Meter.expanded then
        WS.Meter.expanded, WS.Meter.autoExpanded = true, true
        WS.Meter:UpdateVisibility()
      end
    elseif WS.Meter.autoExpanded then
      WS.Meter.expanded, WS.Meter.autoExpanded = false, false
      WS.Meter:UpdateVisibility()
    end
  end)
  Pill:Update(WS.Meter:ShouldShow())
end
