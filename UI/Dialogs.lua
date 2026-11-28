-- Our own small dialogs (no StaticPopup of the game: no taint, §10.6): a confirmation card and a copy box.
local _, WS = ...
local W, Theme = WS.Widgets, WS.Theme
local L = WS.L

-- Confirmation -----------------------------------------------------------------------------------------------------------
local confirm
function WS.Confirm(text, onYes)
  if not confirm then
    local f = W.Panel(UIParent, "DPSChronicleConfirm", true)
    f:SetSize(340, 120)
    f:SetFrameStrata("DIALOG")
    f:SetPoint("CENTER", 0, 120)
    f:EnableMouse(true)
    f.text = W.Font(f, "body", "OVERLAY", "CENTER")
    f.text:SetPoint("TOPLEFT", 14, -14)
    f.text:SetPoint("TOPRIGHT", -14, -14)
    f.text:SetWidth(312)
    W.Wrap(f.text, 12)
    f.yes = W.Button(f, L.YES, function()
      f:Hide()
      if f.onYes then WS.SafeCall("confirm", f.onYes) end
    end, 100)
    f.yes:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -6, 12)
    f.no = W.Button(f, L.NO, function() f:Hide() end, 100)
    f.no:SetPoint("BOTTOMLEFT", f, "BOTTOM", 6, 12)
    W.MakeMovable(f, "confirm", f, f.yes, f.no)
    if W.HasSavedPosition("confirm") then W.RestorePosition(f, "confirm") end
    if UISpecialFrames then table.insert(UISpecialFrames, "DPSChronicleConfirm") end
    confirm = f
  end
  confirm.text:SetText(text)
  confirm.onYes = onYes
  local textH = tonumber(confirm.text:GetStringHeight()) or 40
  confirm:SetHeight(math.max(120, math.ceil(14 + textH + 14 + 18 + 12)))
  confirm:Show()
end

-- Copy box: select-all text for Ctrl+C (Discord summaries, diagnostics) -----------------------------------------------
local CopyBox = {}
WS.CopyBox = CopyBox

function CopyBox:Open(text)
  if not self.frame then
    local f = W.Panel(UIParent, "DPSChronicleCopy", true)
    f:SetSize(420, 220)
    f:SetFrameStrata("DIALOG")
    f:SetPoint("CENTER", 0, 80)
    f:EnableMouse(true)
    f.title = W.Font(f, "head", "OVERLAY", "LEFT")
    f.title:SetPoint("TOPLEFT", 12, -10)
    f.title:SetText(L.COPY_TITLE)
    f.close = W.CloseButton(f, function() f:Hide() end)
    f.close:SetPoint("TOPRIGHT", -8, -8)
    local edit = CreateFrame("EditBox", nil, f)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(true)
    edit:SetFontObject(ChatFontNormal or GameFontHighlightSmall)
    edit:SetPoint("TOPLEFT", 12, -34)
    edit:SetPoint("BOTTOMRIGHT", -12, 12)
    edit:SetScript("OnEscapePressed", function() f:Hide() end)
    f.edit = edit
    W.MakeMovable(f, "copy", f, f.close)
    if W.HasSavedPosition("copy") then W.RestorePosition(f, "copy") end
    if UISpecialFrames then table.insert(UISpecialFrames, "DPSChronicleCopy") end
    self.frame = f
  end
  self.frame.edit:SetText(text or "")
  self.frame:Show()
  self.frame.edit:SetFocus()
  self.frame.edit:HighlightText()
end
