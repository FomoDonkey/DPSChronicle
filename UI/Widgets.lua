-- Small building blocks drawn with plain textures (no templates that might not exist in Forever). §7.
local _, WS = ...
local W = {}
WS.Widgets = W

local Theme = WS.Theme

local function setColor(tex, c, a)
  tex:SetColorTexture(c[1], c[2], c[3], a or c[4] or 1)
end
W.SetColor = setColor

-- FontString with the right font for its kind. kind: "name" | "value" | "head" | "chip" | "hero" | "body" | "small"
-- Every label made here is remembered (weakly) with its kind and colour role, so a new text size or theme applies at
-- once to all of them: before 0.3.0 only the meter's rows changed until a /reload (review, 2026-11-28).
W.fonts = setmetatable({}, { __mode = "k" })
W.tints = setmetatable({}, { __mode = "k" })

function W.Font(parent, kind, layer, justify)
  local fs = parent:CreateFontString(nil, layer or "OVERLAY")
  W.fonts[fs] = kind or "body"
  W.StyleFont(fs, kind)
  fs:SetJustifyH(justify or "LEFT")
  fs:SetWordWrap(false)
  if fs.SetMaxLines then
    fs:SetMaxLines(1)
  end
  return fs
end

-- A W.Font that wraps onto up to `lines` lines. SetWordWrap(true) alone is not enough: W.Font caps every string
-- at 1 line, and the text is cut with "..." (the breakdown's note for other players, seen in the client, 2026-11-28).
function W.Wrap(fs, lines)
  fs:SetWordWrap(true)
  if fs.SetMaxLines then
    fs:SetMaxLines(lines)
  end
  return fs
end

function W.StyleFont(fs, kind)
  local path
  if kind == "value" or kind == "chip" then
    path = Theme.FONT_NUM
  elseif kind == "head" then
    path = Theme:TitleFont()
  elseif kind == "hero" then
    path = Theme:HeroFont()
  else
    path = Theme:NameFont()
  end
  local size = Theme:FontSize(kind)
  if not fs:SetFont(path, size, "OUTLINE") then
    fs:SetFont(STANDARD_TEXT_FONT or Theme.FONT_TITLE, size, "OUTLINE")
  end
  fs:SetShadowOffset(1, -1)
  fs:SetShadowColor(0, 0, 0, 0.8)
  local t = Theme:Get()
  local c = t[W.tints[fs] or ((kind == "head") and "gold" or "text")] or t.text
  fs:SetTextColor(c[1], c[2], c[3], 1)
end

-- Panels opened from the game's settings panel (History, Welcome) must sit above it, like the guide does.
function W.AboveSettings(frame, normal)
  local settings = SettingsPanel
  frame:SetFrameStrata((settings and settings.IsShown and settings:IsShown()) and "FULLSCREEN_DIALOG" or normal)
end

-- A label that keeps a theme colour (dim, gold...) through theme changes.
function W.Tint(fs, role)
  W.tints[fs] = role
  local c = Theme:Get()[role] or Theme:Get().text
  fs:SetTextColor(c[1], c[2], c[3], 1)
end

-- New text size or theme: every label at once.
function W.RestyleAll()
  for fs, kind in pairs(W.fonts) do
    W.StyleFont(fs, kind)
  end
end

-- A themed panel (§7, themes chosen 2026-11-28): no flat colour. Layers, back to front:
--   outer 1 px shadow ring -> vertical warm-black gradient -> (rock theme) the game's rock texture, darkened and tiled
--   -> warm glow from the top -> 1 px gold inner line + 1 px light line under the top edge.
-- kind = "card" uses the slightly more opaque card colours. Every panel re-styles itself when the theme changes.
local WHITE = "Interface\\Buttons\\WHITE8X8"
W.panels = {}

local function gradient(tex, top, bottom)
  tex:SetTexture(WHITE)
  if tex.SetGradient and CreateColor then
    tex:SetVertexColor(1, 1, 1, 1)
    tex:SetGradient("VERTICAL", CreateColor(bottom[1], bottom[2], bottom[3], bottom[4]),
      CreateColor(top[1], top[2], top[3], top[4]))
  else
    tex:SetColorTexture(top[1], top[2], top[3], top[4])
  end
end

local function layoutPanel(f)
  local t = Theme:Get()
  local w, h = f:GetWidth() or 0, f:GetHeight() or 0
  if f.rock:IsShown() and w > 0 and h > 0 then
    local tile = t.rockTile or 300
    f.rock:SetTexCoord(0, w / tile, 0, h / tile)
  end
  f.glow:SetHeight(math.max(20, math.min(90, h * 0.6)))
end

function W.Panel(parent, name, _, kind)
  local f = CreateFrame("Frame", name, parent or UIParent)
  f.kind = kind
  f.outer = f:CreateTexture(nil, "BACKGROUND", nil, -8)
  f.outer:SetPoint("TOPLEFT", -1, 1)
  f.outer:SetPoint("BOTTOMRIGHT", 1, -1)
  f.base = f:CreateTexture(nil, "BACKGROUND", nil, -7)
  f.base:SetAllPoints()
  f.rock = f:CreateTexture(nil, "BACKGROUND", nil, -6)
  f.rock:SetAllPoints()
  f.glow = f:CreateTexture(nil, "BACKGROUND", nil, -5)
  f.glow:SetPoint("TOPLEFT")
  f.glow:SetPoint("TOPRIGHT")
  f.edges = {}
  for i = 1, 4 do
    f.edges[i] = f:CreateTexture(nil, "BORDER")
  end
  f.edges[1]:SetPoint("TOPLEFT"); f.edges[1]:SetPoint("TOPRIGHT"); f.edges[1]:SetHeight(1)
  f.edges[2]:SetPoint("BOTTOMLEFT"); f.edges[2]:SetPoint("BOTTOMRIGHT"); f.edges[2]:SetHeight(1)
  f.edges[3]:SetPoint("TOPLEFT"); f.edges[3]:SetPoint("BOTTOMLEFT"); f.edges[3]:SetWidth(1)
  f.edges[4]:SetPoint("TOPRIGHT"); f.edges[4]:SetPoint("BOTTOMRIGHT"); f.edges[4]:SetWidth(1)
  f.highlight = f:CreateTexture(nil, "BORDER", nil, 1)
  f.highlight:SetPoint("TOPLEFT", 1, -1)
  f.highlight:SetPoint("TOPRIGHT", -1, -1)
  f.highlight:SetHeight(1)
  function f:ApplyTheme()
    local t = Theme:Get()
    local top, bottom = t.bgTop, t.bgBottom
    if self.kind == "card" then
      top, bottom = t.cardTop, t.cardBottom
    end
    local rockOK = false
    if t.rock then
      -- SetTexture answers false when the file does not exist in this client: then fall back to obsidian
      local ok = self.rock:SetTexture(Theme.ROCK_TEXTURE, "REPEAT", "REPEAT")
      rockOK = ok ~= false
      if rockOK then
        local k = t.rockTint or 0.55
        self.rock:SetVertexColor(k, k, k, 1)
        self.rock:SetHorizTile(true)
        self.rock:SetVertTile(true)
      end
    end
    self.rock:SetShown(rockOK)
    if t.rock and not rockOK then
      top, bottom = Theme.themes.obsidian.bgTop, Theme.themes.obsidian.bgBottom
    end
    gradient(self.base, top, bottom)
    -- warm light from the top (mockup D: rgba(224,170,80,.16) fading out), drawn with the game's own white texture
    self.glow:SetShown(t.glowTop and true or false)
    gradient(self.glow, { 0.88, 0.67, 0.31, 0.16 }, { 0.88, 0.67, 0.31, 0 })
    for _, e in ipairs(self.edges) do
      setColor(e, t.border)
    end
    setColor(self.highlight, t.highlight)
    setColor(self.outer, t.shadow)
    layoutPanel(self)
  end
  f:SetScript("OnSizeChanged", function(self) layoutPanel(self) end)
  f:ApplyTheme()
  table.insert(W.panels, f)
  return f
end

function W.RefreshPanels()
  for _, p in ipairs(W.panels) do
    p:ApplyTheme()
  end
end

-- Icon texture from the sheet (or the client's skull).
function W.Icon(parent, name, size, layer)
  local tex = parent:CreateTexture(nil, layer or "OVERLAY")
  tex:SetSize(size or 12, size or 12)
  if name then
    Theme:SetIcon(tex, name)
  end
  return tex
end

-- Flat button with a label FontString (never Button:SetText with data, §10.1).
function W.Button(parent, label, onClick, width)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(width or 72, 18)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.edge = b:CreateTexture(nil, "BORDER")
  b.edge:SetPoint("TOPLEFT", -1, 1)
  b.edge:SetPoint("BOTTOMRIGHT", 1, -1)
  b.hl = b:CreateTexture(nil, "HIGHLIGHT")
  b.hl:SetAllPoints()
  b.hl:SetColorTexture(1, 0.85, 0.5, 0.12)
  b.label = W.Font(b, "body", "OVERLAY", "CENTER")
  b.label:SetPoint("LEFT", 4, 0)
  b.label:SetPoint("RIGHT", -4, 0)
  b.label:SetText(label or "")
  local t = Theme:Get()
  b.bg:SetColorTexture(0.27, 0.2, 0.09, 0.85)
  b.edge:SetColorTexture(t.border[1], t.border[2], t.border[3], 0.6)
  b.edge:SetDrawLayer("BACKGROUND", -1)
  b:SetScript("OnClick", function(self, button)
    if W.IsDragging(self) then
      return -- the click that ends a drag of the window is not a click
    end
    if onClick then
      WS.SafeCall("button", onClick, self, button)
    end
  end)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  return b
end

-- The game's own red close button ("X"): a flat 18 px button showed "..." instead (seen in the client 2026-11-28).
function W.CloseButton(parent, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(22, 22)
  b:SetNormalTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Up")
  b:SetPushedTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Down")
  b:SetHighlightTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Highlight", "ADD")
  b:SetScript("OnClick", function(self)
    if not W.IsDragging(self) and onClick then
      WS.SafeCall("close", onClick, self)
    end
  end)
  return b
end

-- Moving windows comfortably (user feedback, 2026-11-28): drag from ANY part of a window (header, labels, rows,
-- footer, buttons), a plain click still does its job, edges snap to the screen and to other DPS Chronicle windows
-- (8 px magnet, §7.11), and the position is remembered per character.
local SNAP = 8
W.movables = {}

local function num(v, fallback)
  if WS.Secret then
    return WS.Secret.num(v, fallback)
  end
  return type(v) == "number" and v or fallback
end

-- Snaps the frame's edges to the screen and to the other shown movable windows; returns left, bottom.
function W.Snap(frame)
  local left, bottom = num(frame:GetLeft(), 0), num(frame:GetBottom(), 0)
  local width, height = num(frame:GetWidth(), 0), num(frame:GetHeight(), 0)
  local right, top = left + width, bottom + height
  local sw = num(UIParent and UIParent:GetWidth(), GetScreenWidth and GetScreenWidth() or 1920)
  local sh = num(UIParent and UIParent:GetHeight(), GetScreenHeight and GetScreenHeight() or 1080)
  local dx, dy
  local function tryX(target, edge)
    local d = target - edge
    if math.abs(d) <= SNAP and (not dx or math.abs(d) < math.abs(dx)) then dx = d end
  end
  local function tryY(target, edge)
    local d = target - edge
    if math.abs(d) <= SNAP and (not dy or math.abs(d) < math.abs(dy)) then dy = d end
  end
  tryX(0, left); tryX(sw, right); tryY(0, bottom); tryY(sh, top)
  for _, other in ipairs(W.movables) do
    if other ~= frame and other:IsShown() then
      local ol, ob = num(other:GetLeft(), nil), num(other:GetBottom(), nil)
      if ol and ob then
        local orr, ot = ol + num(other:GetWidth(), 0), ob + num(other:GetHeight(), 0)
        local overlapY = bottom <= ot + SNAP and top >= ob - SNAP
        local overlapX = left <= orr + SNAP and right >= ol - SNAP
        if overlapY then
          tryX(orr + 2, left); tryX(ol - 2, right); tryX(ol, left); tryX(orr, right)
        end
        if overlapX then
          tryY(ot + 2, bottom); tryY(ob - 2, top); tryY(ob, bottom); tryY(ot, top)
        end
      end
    end
  end
  return left + (dx or 0), bottom + (dy or 0)
end

-- Windows are anchored by their TOP-left corner: when their height changes (rows, threat strip, a resize), the
-- header stays where the player put it. (Until 0.2.6 they were anchored by the bottom: every height change moved
-- the header, seen in the real client, 2026-11-28.)
local function placeTopLeft(frame, left, top)
  frame:ClearAllPoints()
  frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
  if WS.char and frame.moveKey then
    WS.char.positions[frame.moveKey] = { "TOPLEFT", "BOTTOMLEFT", left, top }
  end
end

-- Re-anchors a window by its top-left corner without moving it on screen; saves the position if asked.
function W.AnchorTopLeft(frame, save)
  local left, top = num(frame:GetLeft(), nil), num(frame:GetTop(), nil)
  if not left or not top then
    return
  end
  left, top = math.floor(left + 0.5), math.floor(top + 0.5)
  if save then
    placeTopLeft(frame, left, top)
  else
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
  end
end

-- The game must not also remember where our windows are (layout-local.txt): it restored the chronicle and the guide
-- to its own positions, fighting ours (seen in the real client's layout cache, 2026-11-28).
local function notUserPlaced(frame)
  if frame.SetUserPlaced then
    pcall(frame.SetUserPlaced, frame, false)
  end
end

local function stopMoving(frame)
  frame:StopMovingOrSizing()
  notUserPlaced(frame)
  local x, y = W.Snap(frame)
  local height = num(frame:GetHeight(), 0)
  placeTopLeft(frame, math.floor(x + 0.5), math.floor(y + height + 0.5))
  -- the click that follows a drag must not open menus or breakdowns
  WS.After(0.05, function() frame.dragging = false end, "drag end")
  WS:Fire("WINDOW_MOVED", frame)
end

-- Adds one more part of the window from which it can be dragged (buttons keep their clicks).
function W.AddDragHandle(frame, handle)
  handle:EnableMouse(true)
  handle:RegisterForDrag("LeftButton")
  handle:SetScript("OnDragStart", function()
    if frame.locked then
      return
    end
    frame.dragging = true
    frame:StartMoving()
  end)
  handle:SetScript("OnDragStop", function()
    if frame.dragging then
      stopMoving(frame)
    end
  end)
end

function W.MakeMovable(frame, key, ...)
  frame:SetMovable(true)
  frame:SetClampedToScreen(true)
  if frame.SetDontSavePosition then
    pcall(frame.SetDontSavePosition, frame, true) -- we keep the position ourselves (per character)
  end
  notUserPlaced(frame)
  frame.moveKey = key
  local handles = { ... }
  if #handles == 0 then
    handles[1] = frame
  end
  for _, h in ipairs(handles) do
    W.AddDragHandle(frame, h)
  end
  table.insert(W.movables, frame)
end

-- True while the window that contains `region` is being dragged (or just was).
function W.IsDragging(region)
  local p = region
  while p do
    if p.dragging then
      return true
    end
    p = p.GetParent and p:GetParent() or nil
  end
  return false
end

function W.HasSavedPosition(key)
  return WS.char and WS.char.positions[key] ~= nil
end

function W.RestorePosition(frame, key, defaultPoint, defaultX, defaultY)
  local p = WS.char and WS.char.positions[key]
  frame:ClearAllPoints()
  if p then
    frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
  else
    frame:SetPoint(defaultPoint or "CENTER", UIParent, defaultPoint or "CENTER", defaultX or 0, defaultY or 0)
  end
end
