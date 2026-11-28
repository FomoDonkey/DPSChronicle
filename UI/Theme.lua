-- Design tokens (docs/PROMPT_MAESTRO.md §7.3), the same values as tools/mockup/meter.html.
local _, WS = ...
local Theme = {}
WS.Theme = Theme

Theme.MEDIA = "Interface\\AddOns\\DPSChronicle\\Media\\"
Theme.FONT_NUM = "Fonts\\ARIALN.TTF"
Theme.FONT_TITLE = "Fonts\\FRIZQT__.TTF"
Theme.FONT_HERO = "Fonts\\MORPHEUS.TTF"

local function hex(h, a)
  local r = tonumber(h:sub(2, 3), 16) / 255
  local g = tonumber(h:sub(4, 5), 16) / 255
  local b = tonumber(h:sub(6, 7), 16) / 255
  return { r, g, b, a or 1 }
end
Theme.hex = hex

-- Themes (chosen by the author on 2026-11-28 after comparing 4 bases over a real screenshot: "D, and an option to switch
-- to D with B's background"). No flat grey anywhere: the old slate base read as "something from the 80s".
--   obsidian: deep warm black (vertical gradient) + a warm glow from the top + a thin gold inner line.
--   rock:     the same, on the game's dark rock texture (Interface\FrameGeneral\UI-Background-Rock), darkened.
--   contrast: accessibility (solid black, white lines, no glow or texture).
local OBSIDIAN = {
  bgTop = hex("#080706", 0.86), bgBottom = hex("#040405", 0.90), glowTop = true, rock = false,
  border = hex("#E0B65A", 0.45), highlight = hex("#FFDC96", 0.18), shadow = hex("#000000", 0.6),
  headLine = hex("#E0B65A", 0.22), footLine = hex("#E0B65A", 0.14),
  fillA = 0.38, fillB = 0.82, track = 0.08, glow = true, share = hex("#FFFFFF", 0.75),
  text = hex("#F2EBDD"), dim = hex("#A89F8E"), gold = hex("#E0B65A"), self = hex("#FFF3CF"),
  good = hex("#5FB878"), worse = hex("#9AA0A6"), avoid = hex("#F08A24"), deadly = hex("#E5484D"),
  seal = hex("#962228", 0.35), sealLine = hex("#E87B70", 0.5), sealText = hex("#F6E7C4"),
  cardTop = hex("#0C0A08", 0.96), cardBottom = hex("#050505", 0.97),
}
local ROCK = {}
for k, v in pairs(OBSIDIAN) do
  ROCK[k] = v
end
ROCK.rock = true
ROCK.rockTint = 0.55        -- the mockup's brightness(.55)
ROCK.rockTile = 300         -- the 1024 px texture shown every 300 px, like the mockup
ROCK.bgTop = hex("#000000", 0.10)
ROCK.bgBottom = hex("#000000", 0.25)

Theme.themes = {
  obsidian = OBSIDIAN,
  rock = ROCK,
  contrast = {
    bgTop = hex("#000000", 1), bgBottom = hex("#000000", 1), glowTop = false, rock = false,
    border = hex("#FFFFFF", 1), highlight = hex("#FFFFFF", 0), shadow = hex("#000000", 1),
    headLine = hex("#FFFFFF", 0.6), footLine = hex("#FFFFFF", 0.4),
    fillA = 0.38, fillB = 0.38, track = 0.10, glow = false, share = hex("#FFFFFF", 1),
    text = hex("#FFFFFF"), dim = hex("#D0D0D0"), gold = hex("#FFD34D"), self = hex("#FFFFFF"),
    good = hex("#5FB878"), worse = hex("#9AA0A6"), avoid = hex("#F08A24"), deadly = hex("#E5484D"),
    seal = hex("#962228", 1), sealLine = hex("#FFFFFF", 1), sealText = hex("#FFFFFF"),
    cardTop = hex("#000000", 1), cardBottom = hex("#000000", 1),
  },
}
Theme.ORDER = { "obsidian", "rock", "contrast" }
Theme.ROCK_TEXTURE = "Interface\\FrameGeneral\\UI-Background-Rock"

function Theme:Get()
  local name = WS.settings and WS.settings.theme or "obsidian"
  return Theme.themes[name] or Theme.themes.obsidian
end

-- Sizes (scale 1.0) and the minimum-size rule: max(size, 9 / UIScale) (§7.3)
Theme.SIZE = { name = 11, value = 11, head = 12, chip = 10, hero = 28, body = 12, small = 10 }
function Theme:FontSize(kind)
  local base = Theme.SIZE[kind] or 11
  local scale = WS.settings and WS.settings.textScale or 1
  local ui = WS.API.UIScale()
  return math.max(math.floor(base * scale + 0.5), math.ceil(9 / math.max(ui, 0.3)))
end

-- Fonts: names use the client's font objects (they follow the client language: Cyrillic, Korean, Chinese);
-- digits use Arial Narrow; titles Friz Quadrata; the chronicle headline Morpheus only on Latin clients.
local LATIN = { enUS = true, enGB = true, esES = true, esMX = true, deDE = true, frFR = true, ptBR = true, itIT = true }
function Theme:NameFont()
  local obj = GameFontHighlightSmall
  if obj and obj.GetFont then
    local path = obj:GetFont()
    if path then
      return path
    end
  end
  return STANDARD_TEXT_FONT or Theme.FONT_TITLE
end
function Theme:HeroFont()
  local loc = GetLocale and GetLocale() or "enUS"
  return LATIN[loc] and Theme.FONT_HERO or Theme.FONT_TITLE
end
function Theme:TitleFont()
  local loc = GetLocale and GetLocale() or "enUS"
  return LATIN[loc] and Theme.FONT_TITLE or Theme:NameFont()
end

-- Icon sheet Media\icons.tga: 128 x 128, 4 x 4 cells of 32 px (tools/gen_icons.py). Symbols are icons, never Unicode.
Theme.ICONS = {
  live = { 0, 0 }, exact = { 1, 0 }, seal = { 2, 0 }, hourglass = { 3, 0 },
  lock = { 0, 1 }, up = { 1, 1 }, down = { 2, 1 }, avoid = { 3, 1 },
  star = { 0, 2 }, eyeoff = { 1, 2 }, quill = { 2, 2 }, chevron = { 3, 2 },
  interrupt = { 0, 3 }, dispel = { 1, 3 }, boss = { 2, 3 }, dot = { 3, 3 },
}
Theme.ICON_FILE = Theme.MEDIA .. "icons"
Theme.SKULL = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8"

function Theme:IconCoords(name)
  local c = Theme.ICONS[name]
  if not c then
    return 0, 1, 0, 1
  end
  local s = 0.25
  return c[1] * s, (c[1] + 1) * s, c[2] * s, (c[2] + 1) * s
end

function Theme:SetIcon(texture, name)
  if name == "deadly" then
    texture:SetTexture(Theme.SKULL)
    texture:SetTexCoord(0, 1, 0, 1)
    return
  end
  texture:SetTexture(Theme.ICON_FILE)
  texture:SetTexCoord(Theme:IconCoords(name))
end

-- Inline icon for a FontString: |Tpath:h:w:x:y:texW:texH:l:r:t:b|t
function Theme:Markup(name, size)
  size = size or 12
  if name == "deadly" then
    return "|T" .. Theme.SKULL .. ":" .. size .. ":" .. size .. "|t"
  end
  local c = Theme.ICONS[name]
  if not c then
    return ""
  end
  local l, t = c[1] * 32, c[2] * 32
  return string.format("|T%s:%d:%d:0:0:128:128:%d:%d:%d:%d|t", Theme.ICON_FILE, size, size, l, l + 32, t, t + 32)
end

function Theme:ClassColor(class)
  local c = class and WS.API.ClassColor(class)
  if c then
    return c.r, c.g, c.b
  end
  return 0.42, 0.45, 0.5 -- slate (enemies, unknown)
end

function Theme:ColorText(rgba, text)
  return string.format("|cff%02x%02x%02x%s|r", rgba[1] * 255, rgba[2] * 255, rgba[3] * 255, text)
end
