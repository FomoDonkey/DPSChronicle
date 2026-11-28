-- Quick guide for every user (user feedback, 2026-11-28): six short illustrated pages, a pulsing gold spotlight on
-- the part being explained, shown once after the welcome (and once to existing users), reopened with /dps guide, the
-- window menu or the settings. While it is open the meter is shown with demo data, so every page has something real
-- to point at.
local _, WS = ...
local Guide = WS:NewModule("Guide")
WS.Guide = Guide

local W, Theme = WS.Widgets, WS.Theme
local L = WS.L
local WIDTH, HEIGHT = 440, 300 -- the longest Spanish page needs ~12 lines

Guide.PAGES = {
  { id = "welcome", icon = "quill", title = "GUIDE_1_TITLE", body = "GUIDE_1_BODY", spot = "meter" },
  { id = "meter", icon = "dot", title = "GUIDE_2_TITLE", body = "GUIDE_2_BODY", spot = "rows" },
  { id = "states", icon = "seal", title = "GUIDE_3_TITLE", body = "GUIDE_3_BODY", spot = "chip", chips = true },
  { id = "chronicle", icon = "star", title = "GUIDE_4_TITLE", body = "GUIDE_4_BODY", spot = "card" },
  { id = "solo", icon = "boss", title = "GUIDE_5_TITLE", body = "GUIDE_5_BODY", spot = "pill" },
  { id = "more", icon = "chevron", title = "GUIDE_6_TITLE", body = "GUIDE_6_BODY", spot = nil },
}

-- Spotlight: a gold frame that pulses around the target (never anchored to anything that shows live secrets).
local function buildSpot()
  local s = CreateFrame("Frame", nil, UIParent)
  s:SetFrameStrata("DIALOG")
  s:SetFrameLevel(50)
  s.lines = {}
  for i = 1, 4 do
    local t = s:CreateTexture(nil, "OVERLAY")
    t:SetColorTexture(1, 0.82, 0.4, 1)
    s.lines[i] = t
  end
  s.lines[1]:SetPoint("TOPLEFT"); s.lines[1]:SetPoint("TOPRIGHT"); s.lines[1]:SetHeight(2)
  s.lines[2]:SetPoint("BOTTOMLEFT"); s.lines[2]:SetPoint("BOTTOMRIGHT"); s.lines[2]:SetHeight(2)
  s.lines[3]:SetPoint("TOPLEFT"); s.lines[3]:SetPoint("BOTTOMLEFT"); s.lines[3]:SetWidth(2)
  s.lines[4]:SetPoint("TOPRIGHT"); s.lines[4]:SetPoint("BOTTOMRIGHT"); s.lines[4]:SetWidth(2)
  local g = s:CreateAnimationGroup()
  g:SetLooping("BOUNCE")
  local a = g:CreateAnimation("Alpha")
  a:SetFromAlpha(1)
  a:SetToAlpha(0.25)
  a:SetDuration(0.7)
  s.pulse = g
  s:Hide()
  return s
end

function Guide:Spot(target, pad)
  self.spot = self.spot or buildSpot()
  local s = self.spot
  if not target or not target:IsShown() then
    s.pulse:Stop()
    s:Hide()
    return
  end
  pad = pad or 4
  s:ClearAllPoints()
  s:SetPoint("TOPLEFT", target, "TOPLEFT", -pad, pad)
  s:SetPoint("BOTTOMRIGHT", target, "BOTTOMRIGHT", pad, -pad)
  s:Show()
  if not WS.settings.reduceMotion then
    s.pulse:Play()
  end
end

local function targetFor(spot)
  local win = WS.Meter.windows[1]
  if spot == "meter" then
    return win and win.frame, 4
  elseif spot == "rows" then
    return win and win.body, 2
  elseif spot == "chip" then
    return win and win.head.chip, 3
  elseif spot == "card" then
    return WS.FightCard.frame, 4
  elseif spot == "pill" then
    return WS.Pill.frame, 3
  end
end

-- Panel -----------------------------------------------------------------------------------------------------------------
local function build()
  local f = W.Panel(UIParent, "DPSChronicleGuide", true, "card")
  f:SetSize(WIDTH, HEIGHT)
  f:SetFrameStrata("FULLSCREEN_DIALOG") -- above the settings panel when opened from it
  f:EnableMouse(true)
  f.icon = W.Icon(f, "quill", 28)
  f.icon:SetPoint("TOPLEFT", 16, -14)
  f.title = W.Font(f, "hero", "OVERLAY", "LEFT")
  f.title:SetPoint("LEFT", f.icon, "RIGHT", 10, 0)
  f.title:SetPoint("RIGHT", f, "RIGHT", -40, 0)
  f.close = W.CloseButton(f, function() Guide:Close() end)
  f.close:SetPoint("TOPRIGHT", -4, -4)
  f.body = W.Font(f, "body", "OVERLAY", "LEFT")
  f.body:SetPoint("TOPLEFT", f.icon, "BOTTOMLEFT", 0, -12)
  f.body:SetPoint("RIGHT", f, "RIGHT", -18, 0)
  f.body:SetWordWrap(true)
  f.body:SetJustifyV("TOP")
  if f.body.SetMaxLines then
    f.body:SetMaxLines(12)
  end
  f.body:SetSpacing(3)
  -- example chips for the "states" page
  f.chips = {}
  local examples = { { "live", "CHIP_LIVE", "GUIDE_CHIP_LIVE" }, { "exact", "CHIP_EXACT", "GUIDE_CHIP_EXACT" },
    { "seal", "CHIP_FINAL", "GUIDE_CHIP_FINAL" } }
  for i, e in ipairs(examples) do
    local c = CreateFrame("Frame", nil, f)
    c:SetSize(124, 34)
    c:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16 + (i - 1) * 134, 50)
    c.icon = W.Icon(c, e[1], 14)
    c.icon:SetPoint("TOPLEFT", 0, 0)
    c.word = W.Font(c, "chip", "OVERLAY", "LEFT")
    c.word:SetPoint("LEFT", c.icon, "RIGHT", 4, 0)
    c.word:SetText(L[e[2]])
    c.note = W.Font(c, "small", "OVERLAY", "LEFT")
    c.note:SetPoint("TOPLEFT", c.icon, "BOTTOMLEFT", 0, -3)
    c.note:SetPoint("RIGHT", c, "RIGHT", 0, 0)
    c.note:SetWordWrap(true)
    c.note:SetText(L[e[3]])
    local dim = Theme:Get().dim
    c.note:SetTextColor(dim[1], dim[2], dim[3])
    f.chips[i] = c
  end
  f.dots = W.Font(f, "small", "OVERLAY", "CENTER")
  f.dots:SetPoint("BOTTOM", 0, 18)
  f.back = W.Button(f, L.GUIDE_BACK, function() Guide:Go(Guide.page - 1) end, 84)
  f.back:SetPoint("BOTTOMLEFT", 14, 12)
  f.next = W.Button(f, L.GUIDE_NEXT, function() Guide:Go(Guide.page + 1) end, 104)
  f.next:SetPoint("BOTTOMRIGHT", -14, 12)
  f.demo = W.Button(f, L.GUIDE_DEMO, function()
    Guide:Close()
    WS.Demo:Run(true)
  end, 104)
  f.demo:SetPoint("RIGHT", f.next, "LEFT", -8, 0)
  W.MakeMovable(f, "guide", f, f.back, f.next, f.demo)
  if UISpecialFrames then
    table.insert(UISpecialFrames, "DPSChronicleGuide")
  end
  f:SetScript("OnHide", function() Guide:Cleanup() end)
  f:Hide()
  return f
end

function Guide:Go(index)
  local f = self.frame
  local n = #Guide.PAGES
  if index > n then
    self:Close()
    return
  end
  index = math.max(1, index)
  self.page = index
  local p = Guide.PAGES[index]
  Theme:SetIcon(f.icon, p.icon)
  f.title:SetText(L[p.title])
  f.body:SetText(L[p.body])
  for _, c in ipairs(f.chips) do
    c:SetShown(p.chips == true)
  end
  local dots = {}
  for i = 1, n do
    dots[i] = i == index and "|cffe0b65a" .. i .. "|r" or tostring(i)
  end
  f.dots:SetText(table.concat(dots, "  "))
  f.back:SetShown(index > 1)
  f.next.label:SetText(index == n and L.GUIDE_START or L.GUIDE_NEXT)
  f.demo:SetShown(index == n)
  -- things to point at: the chronicle card on its page, the pill on its page
  if p.spot == "card" then
    WS.FightCard:Show(WS.Demo:Record())
  elseif WS.FightCard.frame and WS.FightCard.frame:IsShown() and self.cardShown then
    WS.FightCard:Fold()
  end
  self.cardShown = p.spot == "card"
  if p.spot == "pill" then
    WS.Pill:Update(false)
    WS.Pill.frame:Show()
  elseif self.pillWasHidden and WS.Pill.frame then
    WS.Pill:Update(WS.Meter:ShouldShow())
  end
  local target, pad = targetFor(p.spot)
  self:Spot(target, pad)
end

function Guide:Open(pageId)
  if WS:InCombat() then
    WS:AfterCombat("guide", function() Guide:Open(pageId) end)
    return
  end
  self.frame = self.frame or build()
  self.pillWasHidden = not (WS.Pill.frame and WS.Pill.frame:IsShown())
  -- show the meter with demo data so the pages point at something real
  WS.Meter.forceShown = true
  WS.Meter:UpdateVisibility()
  if WS.Demo and not WS.Demo.active and not WS.History:Last() then
    WS.Demo:Show()
  end
  WS:Fire("REFRESH")
  local f = self.frame
  if W.HasSavedPosition("guide") then
    W.RestorePosition(f, "guide")
  else
    f:ClearAllPoints()
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 140)
  end
  local index = 1
  for i, p in ipairs(Guide.PAGES) do
    if p.id == pageId then
      index = i
    end
  end
  f:Show()
  self:Go(index)
  WS.settings.guideSeen = true
end

function Guide:Close()
  if self.frame then
    self.frame:Hide()
  end
end

-- Leaves the screen as it was (called on hide, also by ESC).
function Guide:Cleanup()
  self:Spot(nil)
  if self.cardShown then
    WS.FightCard:Fold()
    self.cardShown = false
  end
  if WS.Demo and WS.Demo.static then
    WS.Demo:Stop()
  end
  WS.Meter.forceShown = false
  WS.Meter:UpdateVisibility()
  WS:Fire("REFRESH")
end

function Guide:OnEnable()
  WS:RegisterCommand("guide", function() Guide:Open() end, L.CMD_GUIDE, { "guia", "ayuda", "help" })
  -- once for everyone: new users after the welcome; existing users (welcome already done) on their next login
  if WS.settings.onboarded and not WS.settings.guideSeen then
    WS.After(4, function()
      if not WS:InCombat() and not WS.settings.guideSeen then
        Guide:Open()
      end
    end, "Guide.first")
  end
end
