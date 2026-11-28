-- Moving windows comfortably (user feedback, 2026-11-28): drag from anywhere, clicks survive, magnet, saved, lockable.
local WS = NS

local function place(frame, left, bottom)
  frame.GetLeft = function() return left end
  frame.GetBottom = function() return bottom end
end

test("dragging from a ROW moves the meter; the click that ends the drag does not open the breakdown", function()
  local win = WS.Meter.windows[1]
  local row = win.rows[1]
  local opened = false
  local real = WS.Breakdown.OpenFromRow
  WS.Breakdown.OpenFromRow = function() opened = true end
  row:Fire("OnDragStart")
  ok(win.frame.dragging, "dragging started from the row")
  place(win.frame, 700, 300)
  row:Fire("OnDragStop")
  row:Fire("OnClick", "LeftButton")
  ok(not opened, "no breakdown after a drag")
  SIM.Advance(0.1)
  ok(not win.frame.dragging)
  local p = DPSChronicleCharDB.positions.meter1
  eq(p[1], "TOPLEFT", "anchored by the top-left corner: height changes keep the header in place")
  eq(p[3], 700)
  eq(p[4], 300 + win.frame:GetHeight(), "the top edge")
  WS.Breakdown.OpenFromRow = real
end)

test("the header labels, the chip and the footer are drag handles too", function()
  local win = WS.Meter.windows[1]
  for _, h in ipairs({ win.head, win.head.metric, win.head.session, win.head.chip, win.foot }) do
    ok(h:GetScript("OnDragStart"), "has a drag handler")
  end
end)

test("magnet: 5 px from the screen edge snaps to it", function()
  local win = WS.Meter.windows[1]
  win.frame:GetScript("OnDragStart")
  win.frame:Fire("OnDragStart")
  place(win.frame, 5, 4)
  win.frame:Fire("OnDragStop")
  local p = DPSChronicleCharDB.positions.meter1
  eq(p[3], 0, "left edge snapped")
  eq(p[4], win.frame:GetHeight(), "bottom edge snapped (saved as its top)")
  SIM.Advance(0.1)
end)

test("a locked window does not move, and the lock is remembered", function()
  local win = WS.Meter.windows[1]
  WS.Meter:ToggleLock()
  ok(win.locked and win.cfg.locked, "locked and saved")
  win.rows[1]:Fire("OnDragStart")
  ok(not win.frame.dragging, "no drag while locked")
  WS.Meter:ToggleLock()
  ok(not win.cfg.locked)
end)

test("the chronicle is movable and reopens where it was left", function()
  WS.FightCard:Show(WS.Demo:Record())
  local f = WS.FightCard.frame
  f:Fire("OnDragStart")
  place(f, 400, 500)
  f:Fire("OnDragStop")
  SIM.Advance(0.1)
  WS.FightCard:Fold()
  WS.FightCard:Show(WS.Demo:Record())
  local point, _, _, x, y = f:GetPoint(1)
  eq(point, "TOPLEFT")
  eq(x, 400)
  eq(y, 500 + f:GetHeight())
  WS.FightCard:Fold()
end)

test("releasing the pill after moving it does not toggle the meter", function()
  WS.Pill:Update(false)
  local pill = WS.Pill.frame
  local before = WS.Meter.expanded
  pill:Fire("OnDragStart")
  place(pill, 300, 300)
  pill:Fire("OnDragStop")
  pill:Fire("OnMouseUp", "LeftButton")
  eq(WS.Meter.expanded, before, "no toggle on release")
  SIM.Advance(0.1)
end)


-- Resize (real client, 2026-11-28: "it does not stretch well, it does weird things")
test("resizing: rows follow the corner while dragging, nothing fights the drag, releasing anywhere ends it", function()
  local win = WS.Meter.windows[1]
  local f, grip = win.frame, win.grip
  local rows0, h0 = win.cfg.rows, f:GetHeight()
  grip:GetScript("OnMouseDown")(grip)
  ok(win.sizing, "sizing started")
  f:SetHeight(h0 + 3 * 19 + 7) -- not a whole number of rows: a layout snapping the frame would show
  f:SetWidth(300)
  f:GetScript("OnSizeChanged")(f)
  ok(win.cfg.rows > rows0, "more rows while still dragging")
  ok(win.rows[win.cfg.rows]:IsShown(), "the new rows are drawn at once")
  local h1 = f:GetHeight()
  WS.Meter:ApplyLayout(win) -- e.g. the threat strip appearing in the middle of the drag
  eq(f:GetHeight(), h1, "no layout snaps the frame back during the drag")
  -- the button is released away from the 14 px grip: OnMouseUp never reaches it
  local realDown = IsMouseButtonDown
  IsMouseButtonDown = function() return false end
  grip:GetScript("OnUpdate")(grip, 0.016)
  IsMouseButtonDown = realDown
  ok(not win.sizing, "the resize ended anyway")
  eq(win.cfg.width, 300, "the new width is kept")
  ok(win.cfg.rows > rows0, "the new rows are kept")
  eq(DPSChronicleCharDB.positions.meter1[1], "TOPLEFT", "and the position is saved by its top-left corner")
  WS.Meter:ApplySize(win, 240, h0)
end)

test("with the threat strip shown, a resize does not make the window grow past the corner", function()
  local win = WS.Meter.windows[1]
  WS.Threat:Prepare(win)
  win.threat:Show()
  WS.Meter:ApplySize(win, 240, 200)
  ok(win.frame:GetHeight() <= 200, "fits in the dragged height (was taller by the strip)")
  win.threat:Hide()
  WS.Meter:ApplyLayout(win)
end)
