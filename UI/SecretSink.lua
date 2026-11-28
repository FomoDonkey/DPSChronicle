-- The ONLY receivers of values that may be secret (docs/PROMPT_MAESTRO.md §10.2). Every method passes its value
-- straight to a widget setter that the game documents as accepting secrets (AllowedWhenTainted):
--   FontString:SetText, StatusBar:SetMinMaxValues / SetValue, Texture:SetTexture, Region:SetVertexColorFromBoolean,
--   AbbreviateNumbers (through WS.Format.Display).
-- Nothing here compares, computes, measures (GetWidth/GetText) or anchors anything to a region that received a secret.
-- Only Modules/Live.lua and Modules/Threat.lua call these methods (lint, tests/run.py).
local _, WS = ...
local Sink = {}
WS.SecretSink = Sink

local function interp()
  local e = Enum and Enum.StatusBarInterpolation
  return e and e.ExponentialEaseOut or nil
end
local function immediate()
  local e = Enum and Enum.StatusBarInterpolation
  return e and e.Immediate or nil
end

local methods = {}

function methods:SetLiveName(v)
  self.name:SetText(v)
end

function methods:SetLiveValue(v)
  self.value:SetText(WS.Format.Display(v))
end

function methods:SetLiveSecondary(v)
  if self.sec then
    self.sec:SetText(WS.Format.Display(v))
  end
end

function methods:SetLiveText(region, v)
  region:SetText(v)
end

-- snap = true when this row now belongs to someone else (no easing from one player's value to another's, §5.1)
function methods:SetLiveBar(v, max, snap)
  local mode = snap and immediate() or interp()
  self.bar:SetMinMaxValues(0, max, mode)
  self.bar:SetValue(v, mode)
end

-- the 2 px "share of the total" thread: proportion drawn by the game, never computed by us
function methods:SetLiveShare(v, total)
  if self.share then
    self.share:SetMinMaxValues(0, total)
    self.share:SetValue(v)
  end
end

-- the pace ghost: your secret total against 2 x the expected total of your record (gold tick at 50 %)
function methods:SetLiveGhost(v, max)
  if self.ghost then
    self.ghost:SetMinMaxValues(0, max)
    self.ghost:SetValue(v)
  end
end

function methods:SetLiveIcon(tex)
  if self.icon then
    self.icon:SetTexture(tex)
    self.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  end
end

-- secret booleans (threat "has aggro"): colour chosen by the game; on the bar's TEXTURE (§5.5)
function methods:SetLiveColorFromBoolean(b, colorTrue, colorFalse)
  local tex = self.bar and self.bar:GetStatusBarTexture()
  if tex and tex.SetVertexColorFromBoolean then
    tex:SetVertexColorFromBoolean(b, colorTrue, colorFalse)
  end
end

function Sink.Attach(object)
  for k, fn in pairs(methods) do
    object[k] = fn
  end
  return object
end
