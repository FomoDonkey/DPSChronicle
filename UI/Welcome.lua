-- First use in 30 seconds (docs/PROMPT_MAESTRO.md §6.1): role, Blizzard's meter, companion mode, demo with the ritual.
local _, WS = ...
local Welcome = WS:NewModule("Welcome")
WS.Welcome = Welcome

local W, Theme, API = WS.Widgets, WS.Theme, WS.API
local L = WS.L

local ROLES = { { "DAMAGER", "ROLE_DPS" }, { "HEALER", "ROLE_HEALER" }, { "TANK", "ROLE_TANK" } }
local PRESETS = {
  DAMAGER = { { metric = "DamageDone" } },
  HEALER = { { metric = "HealingDone" } },
  TANK = { { metric = "DamageTaken" } },
}

local function otherMeter()
  for _, name in ipairs({ "Details", "Skada", "Recount" }) do
    if API.IsAddOnLoaded(name) then
      return name
    end
  end
end
Welcome.OtherMeter = otherMeter

function Welcome:ApplyRole(role)
  local s = WS.settings
  s.role = role
  local preset = PRESETS[role] or PRESETS.DAMAGER
  local w = s.windows[1]
  w.metric = preset[1].metric
  if s.leader and #s.windows < 2 then
    WS.Meter:AddWindow("Interrupts") -- at once: writing the setting alone showed it only after a /reload (review)
  end
  WS:Fire("SETTING_CHANGED", "role", role)
end

local function build()
  local f = W.Panel(UIParent, "DPSChronicleWelcome", true)
  f:SetSize(380, 250)
  f:SetFrameStrata("DIALOG")
  f:SetPoint("CENTER", 0, 80)
  f:EnableMouse(true)
  f.title = W.Font(f, "hero", "OVERLAY", "CENTER")
  f.title:SetPoint("TOP", 0, -16)
  f.title:SetText(L.ADDON_NAME)
  f.sub = W.Font(f, "body", "OVERLAY", "CENTER")
  f.sub:SetPoint("TOP", f.title, "BOTTOM", 0, -6)
  f.sub:SetPoint("LEFT", 16, 0)
  f.sub:SetPoint("RIGHT", -16, 0)
  W.Wrap(f.sub, 3)
  f.sub:SetText(L.WELCOME_TAGLINE)
  f.q = W.Font(f, "head", "OVERLAY", "CENTER")
  f.q:SetPoint("TOP", f.sub, "BOTTOM", 0, -14)
  f.q:SetText(L.WELCOME_ROLE_Q)
  f.roles = {}
  local preselect = API.Role("player")
  for i, r in ipairs(ROLES) do
    local b = W.Button(f, L[r[2]], function()
      Welcome:ApplyRole(r[1])
      Welcome:Step2()
    end, 104)
    b:SetHeight(30)
    b:SetPoint("TOP", f.q, "BOTTOM", (i - 2) * 112, -10)
    if preselect == r[1] then
      b.edge:SetColorTexture(1, 0.85, 0.45, 1)
    end
    f.roles[i] = b
  end
  f.leader = W.Button(f, L.WELCOME_LEADER, function()
    WS.settings.leader = not WS.settings.leader
    f.leader.label:SetText((WS.settings.leader and "[x] " or "[ ] ") .. L.WELCOME_LEADER)
  end, 200)
  f.leader.label:SetText("[ ] " .. L.WELCOME_LEADER)
  f.leader:SetPoint("TOP", f.roles[2], "BOTTOM", 0, -12)
  f.skip = W.Button(f, L.WELCOME_LATER, function() Welcome:Finish() end, 90)
  f.skip:SetPoint("BOTTOM", 0, 12)
  W.MakeMovable(f, "welcome", f, f.leader, f.skip, unpack(f.roles)) -- (FontStrings cannot be drag handles)
  if UISpecialFrames then
    table.insert(UISpecialFrames, "DPSChronicleWelcome") -- Escape closes it, like the other panels
  end
  return f
end

-- Step 2: Blizzard's meter and other meters, then the demo.
function Welcome:Step2()
  local f = self.frame
  for _, b in ipairs(f.roles) do b:Hide() end
  f.leader:Hide()
  local questions = {}
  if API.GetCVar("damageMeterEnabled") == "1" then
    questions[#questions + 1] = { text = L.WELCOME_HIDE_BLIZZARD, yes = function() API.SetCVar("damageMeterEnabled", "0") end }
  end
  local other = otherMeter()
  if other then
    questions[#questions + 1] = { text = string.format(L.WELCOME_COMPANION, other), yes = function()
      WS.settings.companion = true
    end }
  end
  local function ask(i)
    local q = questions[i]
    if not q then
      Welcome:Finish(true)
      return
    end
    f.q:SetText(q.text)
    W.Wrap(f.q, 3)
    f.q:SetWidth(340)
    f.yesBtn = f.yesBtn or W.Button(f, L.YES, nil, 110)
    f.noBtn = f.noBtn or W.Button(f, L.NO, nil, 110)
    f.yesBtn:SetPoint("TOPRIGHT", f.q, "BOTTOM", -6, -14)
    f.noBtn:SetPoint("TOPLEFT", f.q, "BOTTOM", 6, -14)
    f.yesBtn:SetScript("OnClick", function() WS.SafeCall("welcome yes", q.yes); ask(i + 1) end)
    f.noBtn:SetScript("OnClick", function() ask(i + 1) end)
    f.yesBtn:Show()
    f.noBtn:Show()
  end
  ask(1)
end

function Welcome:Finish(demo)
  WS.settings.onboarded = true
  if self.frame then
    self.frame:Hide()
  end
  WS.Meter:UpdateVisibility()
  if demo and WS.Guide then
    -- after the welcome, the quick guide (its last page offers the demo)
    WS.Guide:Open()
    WS:Print(L.WELCOME_DONE)
  end
  WS:Fire("REFRESH")
end

function Welcome:Show()
  local f = self.frame or build()
  self.frame = f
  -- always from the first step: reopened after step 2 it had no role buttons left (review, 2026-11-28)
  for _, b in ipairs(f.roles) do b:Show() end
  f.leader:Show()
  f.leader.label:SetText((WS.settings.leader and "[x] " or "[ ] ") .. L.WELCOME_LEADER)
  if f.yesBtn then f.yesBtn:Hide() end
  if f.noBtn then f.noBtn:Hide() end
  f.q:SetWidth(0)
  f.q:SetText(L.WELCOME_ROLE_Q)
  W.AboveSettings(f, "DIALOG")
  f:Show()
end

function Welcome:OnEnable()
  if not WS.settings.onboarded then
    WS.After(3, function()
      if not WS:InCombat() then
        Welcome:Show()
      end
    end, "Welcome")
  end
end
