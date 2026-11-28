-- Folding (user feedback, 2026-11-28: "how does it fold?"): the header "-" folds the meter into the pill anywhere, the pill
-- unfolds it, the state is remembered, and a folded chronicle leaves a seal to reopen it.
local WS = NS

test("in a group, the header '-' folds the meter into the pill; clicking the pill unfolds it", function()
  SIM.group = { "party1" }
  SIM.units.party1 = { name = "Krag Hierro", class = "WARRIOR", guid = "Player-1-0002", level = 60 }
  WS.Meter:UpdateVisibility()
  local win = WS.Meter.windows[1]
  ok(win.frame:IsShown(), "meter shown in a group")
  win.head.fold:Fire("OnClick", "LeftButton")
  ok(WS.settings.collapsed, "remembered as folded")
  ok(not win.frame:IsShown(), "meter folded")
  ok(WS.Pill.frame:IsShown(), "the pill stands in for it, even in a group")
  WS.Pill.frame:Fire("OnMouseUp", "LeftButton")
  ok(not WS.settings.collapsed)
  ok(win.frame:IsShown(), "unfolded")
  ok(not WS.Pill.frame:IsShown(), "pill gone")
end)

test("an elite target does not unfold a meter the player folded", function()
  SIM.group = {}
  WS.Meter:Fold()
  UnitClassification = function() return "elite" end
  SIM.Fire("PLAYER_TARGET_CHANGED")
  ok(not WS.Meter.windows[1].frame:IsShown(), "still folded")
  UnitClassification = nil
  WS.Meter:Unfold()
end)

test("a folded chronicle leaves a seal in the header and on the pill; the seal reopens it", function()
  local win = WS.Meter.windows[1]
  local rec = WS.Demo:Record()
  rec.demo = nil -- a real chronicle (the demo's never leaves a seal: it is not your last chronicle)
  WS.FightCard:Show(rec)
  ok(not win.head.chron:IsShown(), "no seal while the card is open")
  WS.FightCard:Fold()
  ok(win.head.chron:IsShown(), "seal in the header")
  ok(WS.Pill.frame.chronBtn:IsShown(), "seal on the pill")
  win.head.chron:Fire("OnClick", "LeftButton")
  ok(WS.FightCard.frame:IsShown(), "the chronicle is open again")
  ok(not win.head.chron:IsShown(), "seal gone")
  WS.FightCard:Fold()
end)
