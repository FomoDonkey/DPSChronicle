-- Tank threat strip (docs/PROMPT_MAESTRO.md §5.5, F1): the threat of each party member on YOUR target, as thin
-- class-coloured threads. Readable against trash (we can rank and label the highest); secret against bosses (drawn
-- by the game through SecretSink, never compared). Nil-safe: the API may return nothing.
-- Audit (0.1.6): the bars are built ONCE out of combat, and the strip's space is reserved or released only out of
-- combat (in a group, for tanks). In combat only the values change: no frames created, no window resize.
local _, WS = ...
local Threat = WS:NewModule("Threat")
WS.Threat = Threat

local API, Secret, Theme, W, Sink = WS.API, WS.Secret, WS.Theme, WS.Widgets, WS.SecretSink
local L = WS.L
local UNITS = { "party1", "party2", "party3", "party4" }
local STRIP_H = 18

function Threat:Wanted()
  local s = WS.settings
  if s.threatRow == "off" or s.companion then
    return false
  end
  if s.threatRow == "on" then
    return API.InGroup()
  end
  return WS.History:Role() == "TANK" and API.InGroup()
end

-- Builds the strip's bars for a window (out of combat; at load after /reload in combat it is allowed: §9.2).
function Threat:Prepare(win)
  if win.threatBars then
    return
  end
  local strip = win.threat
  strip:SetHeight(STRIP_H)
  strip.label = W.Font(strip, "small", "OVERLAY", "LEFT")
  strip.label:SetPoint("LEFT", 2, 0)
  strip.label:SetWidth(44)
  strip.label:SetText(L.THREAT_LABEL)
  win.threatBars = {}
  for i = 1, 4 do
    local holder = {}
    local bar = CreateFrame("StatusBar", nil, strip)
    bar:SetPoint("TOPLEFT", strip, "TOPLEFT", 48, -1 - (i - 1) * 4)
    bar:SetPoint("TOPRIGHT", strip, "TOPRIGHT", -2, -1 - (i - 1) * 4)
    bar:SetHeight(3)
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    bar:SetMinMaxValues(0, 100)
    bar:SetValue(0)
    bar.bg = bar:CreateTexture(nil, "BACKGROUND")
    bar.bg:SetAllPoints()
    bar.bg:SetColorTexture(1, 1, 1, 0.06)
    holder.bar = bar
    Sink.Attach(holder)
    win.threatBars[i] = holder
  end
end

-- Reserve or release the strip's space: only out of combat (a resize re-lays out every row).
function Threat:UpdateReservation()
  local win = WS.Meter.windows[1]
  if not win then
    return
  end
  local wanted = Threat:Wanted()
  if wanted == win.threat:IsShown() then
    return
  end
  if WS:InCombat() then
    WS:AfterCombat("threat strip", function() Threat:UpdateReservation() end)
    return
  end
  self:Prepare(win)
  win.threat:SetShown(wanted)
  WS.Meter:ApplyLayout(win)
end

function Threat:Paint()
  local win = WS.Meter.windows[1]
  if not win or not win.threat:IsShown() or not win.threatBars then
    return
  end
  local hasTarget = API.UnitExists("target") and WS:InCombat()
  local best, bestUnit
  for i, unit in ipairs(UNITS) do
    local holder = win.threatBars[i]
    if hasTarget and API.UnitExists(unit) then
      local isTanking, status, pct = API.ThreatDetailed(unit, "target")
      local r, g, b = Theme:ClassColor(API.UnitClass(unit))
      holder.bar:SetStatusBarColor(r, g, b, 0.95)
      if Secret.is(pct) or pct ~= nil then
        holder:SetLiveBar(pct, 100)
        local readable = Secret.read(pct)
        if type(readable) == "number" and (not best or readable > best) then
          best, bestUnit = readable, unit
        end
      else
        holder.bar:SetValue(0)
      end
    else
      holder.bar:SetValue(0) -- the space stays; only the value goes to zero
    end
  end
  -- against trash the values are readable: name the closest to pulling (never against bosses: secret)
  if bestUnit and best and best >= 80 then
    local name = API.UnitName(bestUnit)
    win.threat.label:SetText(name and WS.Format.FirstName(name) or L.THREAT_LABEL)
    win.threat.label:SetTextColor(1, 0.55, 0.3)
  else
    win.threat.label:SetText(L.THREAT_LABEL)
    local dim = Theme:Get().dim
    win.threat.label:SetTextColor(dim[1], dim[2], dim[3])
  end
end

local pending = false
local function schedule()
  if pending then
    return
  end
  pending = true
  WS.After(0.25, function()
    pending = false
    Threat:Paint()
  end, "Threat.Paint")
end

function Threat:OnEnable()
  for _, win in pairs(WS.Meter.windows) do
    Threat:Prepare(win)
  end
  for _, event in ipairs({ "UNIT_THREAT_LIST_UPDATE", "UNIT_THREAT_SITUATION_UPDATE", "PLAYER_TARGET_CHANGED" }) do
    WS:RegisterEvent(event, Threat, schedule)
  end
  -- joining a group, a role or spec change, a loading screen: the strip is reserved (or released) then
  for _, event in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_ROLES_ASSIGNED", "PLAYER_SPECIALIZATION_CHANGED",
    "PLAYER_ENTERING_WORLD" }) do
    WS:RegisterEvent(event, Threat, function() Threat:UpdateReservation() end)
  end
  WS:On("COMBAT_STARTED", Threat, schedule)
  WS:On("COMBAT_ENDED", Threat, function()
    Threat:UpdateReservation()
    schedule()
  end)
  WS:On("SETTING_CHANGED", Threat, function() Threat:UpdateReservation() end)
  Threat:UpdateReservation()
end
