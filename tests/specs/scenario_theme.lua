-- Themes chosen on 2026-11-28: obsidian (default) and obsidian on the game's rock; contrast for accessibility.
local WS = NS

test("default theme is obsidian; the old 'forja' setting falls back to it", function()
  eq(WS.settings.theme, "obsidian")
  WS.settings.theme = "forja"
  WS.Store.Validate(DPSChronicleDB)
  eq(WS.settings.theme, "obsidian")
end)

test("switching themes re-styles every panel without errors", function()
  WS.Demo:Run(false)
  SIM.Advance(1)
  WS.FightCard:Show(WS.Demo.rec)
  for _, theme in ipairs({ "rock", "contrast", "obsidian", "rock" }) do
    WS.Store:SetSetting("theme", theme)
    WS.Live:Refresh()
  end
  local panel = WS.Meter.windows[1].frame
  ok(panel.rock:IsShown(), "the rock layer is shown in the rock theme")
  WS.Store:SetSetting("theme", "obsidian")
  ok(not panel.rock:IsShown(), "and hidden in obsidian")
  WS.Demo:Stop()
end)

test("if the client lacks the rock texture, the panel falls back to obsidian", function()
  local panel = WS.Meter.windows[1].frame
  local real = panel.rock.SetTexture
  panel.rock.SetTexture = function() return false end
  WS.Store:SetSetting("theme", "rock")
  ok(not panel.rock:IsShown(), "rock hidden when SetTexture fails")
  panel.rock.SetTexture = real
  WS.Store:SetSetting("theme", "obsidian")
end)

test("the window menu offers the three themes", function()
  WS.Meter:WindowMenu(WS.Meter.windows[1])
  local found
  for _, item in ipairs(SIM.lastMenu.items) do
    if item.text == WS.L.MENU_THEME then found = item end
  end
  ok(found and #found.items == 3, "Theme submenu with 3 choices")
  found.items[2].fn()
  eq(WS.settings.theme, "rock")
  WS.Store:SetSetting("theme", "obsidian")
end)
