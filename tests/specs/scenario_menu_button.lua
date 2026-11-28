-- The window menu has a visible button (user feedback, 2026-11-28: "a right-click menu nobody will know about").
local WS = NS
local win = WS.Meter.windows[1]
local head = win.head
local function click(b) b:GetScript("OnClick")(b) end

test("the header has a menu button that glows until its first use", function()
  ok(head.menu and head.menu:IsShown(), "three gold lines at the top right")
  eq(#head.menu.lines, 3)
  SIM.Advance(0.1)
  ok(head.menu.glow:IsShown(), "it glows for a new user")
  ok(head.menu.pulse._playing, "softly pulsing")
end)

test("a left click opens the same window menu as a right click, and the glow stops", function()
  SIM.lastMenu = nil
  click(head.menu)
  ok(SIM.lastMenu, "a menu opened")
  local titles = {}
  for _, item in ipairs(SIM.lastMenu.items) do titles[#titles + 1] = item.title or item.text end
  local text = table.concat(titles, "|")
  ok(contains(text, WS.L.MENU_METRIC) and contains(text, WS.L.MENU_THEME) and contains(text, WS.L.MENU_HISTORY),
    "it is the window menu (metric, theme, history...)")
  eq(WS.settings.menuSeen, true, "remembered")
  ok(not head.menu.glow:IsShown(), "no more glow")
  -- right click still works
  SIM.lastMenu = nil
  win.frame:GetScript("OnMouseUp")(win.frame, "RightButton")
  ok(SIM.lastMenu, "right click still opens it")
end)

test("reduce motion: the hint glows without pulsing", function()
  WS.settings.menuSeen, WS.settings.reduceMotion = false, true
  WS:Fire("SETTING_CHANGED", "reduceMotion", true)
  ok(head.menu.glow:IsShown() and not head.menu.pulse._playing, "static glow")
  WS.settings.menuSeen, WS.settings.reduceMotion = true, false
  WS.Meter:UpdateMenuHint()
end)

-- Real-client screenshots (2026-11-28): "Combates anteriores" ran over the timer and the chip; the chip lost its word
-- in a normal 240 px window. The layout must use the measured widths and never overlap.
local function leftEnd()
  return 23 + head.metric:GetWidth() + (head.session:IsShown() and (6 + head.session:GetWidth()) or 0)
end
local function rightStart(width)
  local r = 3 + 16 + 2 + 14
  if head.chip:IsShown() then r = r + 4 + head.chip:GetWidth() end
  if head.timer:IsShown() then r = r + head.timer:GetWidth() + 5 end
  if head.chron:IsShown() then r = r + 16 end
  return width - r
end

test("the header never overlaps, at any width, state, timer or seal", function()
  local p = { head.fold:GetPoint(1) }
  ok(p[2] == head.menu, "fold anchored to the menu button")
  local wide = win.cfg.width
  for _, session in ipairs({ "current", "overall", "bosses" }) do
    win.cfg.session = session
    for _, width in ipairs({ 160, 180, 200, 240, 300, 400 }) do
      WS.Meter:ApplySize(win, width, win.frame:GetHeight())
      for _, chron in ipairs({ false, true }) do
        head.chronWanted = chron
        for _, code in ipairs({ "LIVE", "EXACT", "SETTLING", "FINAL", "PREVIOUS", "EMPTY" }) do
          WS.Meter:SetHeader(win, code, {}, 75)
          WS.Meter:LayoutHeader(win)
          ok(leftEnd() + 4 <= rightStart(width),
            string.format("%s/%s at %d px (seal %s): left ends %d, right starts %d", session, code, width,
              tostring(chron), leftEnd(), rightStart(width)))
        end
      end
    end
  end
  head.chronWanted = false
  win.cfg.session = "current"
  WS.Meter:ApplySize(win, wide, win.frame:GetHeight())
end)

test("a normal 240 px window keeps the chip word, the timer and the session", function()
  WS.Meter:ApplySize(win, 240, win.frame:GetHeight())
  WS.Meter:SetHeader(win, "FINAL", {}, 19)
  WS.Meter:LayoutHeader(win)
  ok(head.chip.label:IsShown(), "FINAL is written, not only its icon")
  ok(head.timer:IsShown(), "the timer is shown")
  ok(head.session:IsShown(), "the session is shown")
end)

test("a long session name is cut to fit instead of running over its neighbours", function()
  WS.Meter:ApplySize(win, 240, win.frame:GetHeight())
  head.session.label:SetText(string.rep("Combates anteriores ", 3))
  WS.Meter:LayoutHeader(win)
  ok(head.session.label:GetWidth() <= rightStart(240) - leftEnd() + head.session:GetWidth(), "its box is limited")
  ok(leftEnd() + 4 <= rightStart(240), "no overlap")
end)

local function shrinkThenGrow()
  WS.Meter:ApplySize(win, 160, win.frame:GetHeight())
  WS.Meter:SetHeader(win, "FINAL", {}, 67)
  WS.Meter:LayoutHeader(win)
  WS.Meter:ApplySize(win, 400, win.frame:GetHeight())
  WS.Meter:SetHeader(win, "FINAL", {}, 67)
  WS.Meter:LayoutHeader(win)
  local text = head.metric.label:GetText()
  ok(head.metric.label:GetWidth() >= #text * 6, "the whole title fits again: " .. text .. " in "
    .. tostring(head.metric.label:GetWidth()))
  eq(text, WS.L[WS.Meter.METRICS[win.cfg.metric].label], "and it is the full title at 400 px")
  WS.Meter:ApplySize(win, 240, win.frame:GetHeight())
end

test("a title cut in a narrow window grows back when the window is wider (screenshot: 'Da...' for good)", function()
  shrinkThenGrow()
end)

test("the same without GetUnboundedStringWidth (a client that only has the bounded GetStringWidth)", function()
  head.metric.label.GetUnboundedStringWidth = false
  head.session.label.GetUnboundedStringWidth = false
  head.chip.label.GetUnboundedStringWidth = false
  head.timer.GetUnboundedStringWidth = false
  shrinkThenGrow()
  head.metric.label.GetUnboundedStringWidth = nil
  head.session.label.GetUnboundedStringWidth = nil
  head.chip.label.GetUnboundedStringWidth = nil
  head.timer.GetUnboundedStringWidth = nil
end)
