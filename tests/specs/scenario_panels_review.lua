-- Final review of the panels (2026-11-28): the chronicle card, the guide, the demo, the welcome, commands, dialogs.
local WS = NS
local L = WS.L
local Card = WS.FightCard

local function realRec(tips)
  local rec = WS.Demo:Record()
  rec.demo = nil
  rec.id = "real-" .. tostring(math.random(1e9))
  rec.tips = tips or rec.tips
  return rec
end

local function sealShown()
  return WS.Meter.windows[1].head.chronWanted == true
end

test("the guide's demo card never becomes your last chronicle, and stays while you read its page", function()
  local real = realRec()
  Card:Show(real)
  Card:Fold()
  WS.Guide:Open("chronicle")
  ok(Card.frame:IsShown(), "the demo card is shown on its page")
  ok(Card.shown and Card.shown.demo, "it is the demo")
  eq(Card.rec, real, "your last chronicle is still yours")
  SIM.Advance(20)
  ok(Card.frame:IsShown(), "no auto-fold under the guide's spotlight")
  WS.Guide:Close()
  ok(not Card.frame:IsShown(), "closed with the guide")
  ok(sealShown(), "the seal is your real chronicle's")
  Card:ShowLast()
  eq(Card.shown, real, "/dps chronicle opens yours, not Edwin VanCleef's demo")
  Card:Fold()
end)

test("the demo's ritual and card do not play once combat starts", function()
  Card:Fold()
  local played = 0
  local realPlay = WS.Ritual.Play
  WS.Ritual.Play = function(...) played = played + 1; return realPlay(...) end
  SIM.group = { "party1" } -- in a group the meter stays up in combat: the ritual would show
  WS.Demo:Run(true)
  SIM.Advance(1)
  SIM.EnterCombat()
  SIM.Advance(6)
  ok(not (Card.frame and Card.frame:IsShown()), "no card mid-pull")
  SIM.LeaveCombat()
  SIM.Advance(25)
  ok(not (Card.frame and Card.frame:IsShown()), "and none afterwards")
  eq(played, 0, "no ink ritual over the live meter")
  SIM.group = {}
  WS.Ritual.Play = realPlay
end)

test("the card never opens in combat, whoever asks; a real chronicle waits for the calm", function()
  local rec = realRec()
  SIM.EnterCombat()
  Card:Show(rec)
  ok(not (Card.frame and Card.frame:IsShown()), "not shown")
  eq(Card.pending, rec, "kept for later")
  SIM.LeaveCombat()
  SIM.Advance(2)
  ok(Card.frame:IsShown(), "shown after combat")
  SIM.Advance(16)
  ok(not Card.frame:IsShown(), "and it folds by itself after 15 s")
end)

test("nothing opens the card in combat; a chronicle that arrives then waits, even through a quick re-pull", function()
  local rec = realRec()
  SIM.EnterCombat()
  WS:Fire("CHRONICLE_READY", rec)
  ok(not Card.frame:IsShown(), "not in combat")
  SIM.LeaveCombat()
  SIM.Advance(0.5)
  SIM.EnterCombat() -- the next pack before the 1 s check
  SIM.Advance(1)
  SIM.LeaveCombat()
  SIM.Advance(2)
  ok(Card.frame:IsShown(), "shown at the next calm moment")
  eq(Card.shown, rec)
  Card:Fold()
end)

test("Escape (the game hides the card directly) still leaves the seal to reopen it", function()
  local rec = realRec()
  Card:Show(rec)
  ok(not sealShown(), "no seal while open")
  Card.frame:Hide() -- what UISpecialFrames does on Escape
  ok(sealShown(), "the seal is there")
end)

test("long tips are not cut: two lines, the whole text when clicked, and the card grows to hold them", function()
  local short = string.rep("una frase larga ", 5) -- 80 characters: two lines
  local long = string.rep("una frase larga ", 15) -- 240 characters
  local rec = realRec({
    { icon = "avoid", short = short, long = long },
    { icon = "star", short = "Nuevo récord: 412 DPS (antes 377)", long = "Nuevo récord: 412 DPS (antes 377)" },
    { icon = "interrupt", short = string.format(L.TIP_INTERRUPTS_BEST, 3), long = string.format(L.TIP_INTERRUPTS_BEST, 3) },
  })
  Card:Show(rec)
  local tip = Card.frame.tips[1]
  local before = Card.frame:GetHeight()
  ok(tip.text:GetNumLines() >= 2, "wraps")
  tip:Fire("OnClick", "LeftButton")
  ok(not tip.text:IsTruncated(), "the long text in full")
  ok(Card.frame:GetHeight() > before, "the card grew")
  ok(not Card.frame.tips[3].text:IsTruncated(), "the interrupts tip is whole")
  Card:Fold()
end)

test("'Tips in the chronicle' off: no tips on the card", function()
  WS.settings.insights = false
  Card:Show(realRec())
  ok(not Card.frame.tips[1]:IsShown(), "no tips")
  WS.settings.insights = true
  Card:Fold()
end)

test("after a /reload, /dps chronicle opens the newest boss or notable fight, not the latest trash", function()
  Card.rec = nil
  local db = WS.db
  local bossRec = realRec()
  bossRec.kind = "boss"
  table.insert(db.fights, bossRec)
  table.insert(db.fights, { id = "trash1", kind = "trash", t = 2, dur = 20, src = {}, tips = {}, sp = { me = {}, top = {} } })
  Card:ShowLast()
  eq(Card.shown, bossRec)
  Card:Fold()
end)

test("clearing the history forgets the chronicle and its seal", function()
  Card:Show(realRec())
  Card:Fold()
  ok(sealShown())
  WS.History:Wipe()
  ok(not sealShown(), "no seal")
  Card:ShowLast()
  ok(not Card.frame:IsShown(), "nothing to reopen")
end)

test("the welcome card reopened later starts again at the roles", function()
  WS.Welcome:Show()
  WS.Welcome:Step2()
  WS.Welcome:Show()
  local f = WS.Welcome.frame
  ok(f.roles[1]:IsShown(), "role buttons back")
  ok(not (f.noBtn and f.noBtn:IsShown()), "no stray yes/no")
  eq(f.q:GetText(), L.WELCOME_ROLE_Q)
  f:Hide()
end)

test("'I lead groups' adds the second window at once", function()
  while #WS.settings.windows > 1 do WS.Meter:RemoveWindow(#WS.settings.windows) end
  WS.settings.leader = true
  WS.Welcome:ApplyRole("DAMAGER")
  ok(WS.Meter.windows[2], "the window exists now")
  eq(WS.settings.windows[2].metric, "Interrupts")
  WS.Meter:RemoveWindow(2)
  WS.settings.leader = false
end)

test("/dps help lists the commands (it opened the guide) and the welcome says so", function()
  WS.Guide:Close() -- the welcome's last step opens it
  local before = #SIM.printed
  WS:HandleSlash("help")
  ok(#SIM.printed > before + 3, "the list")
  ok(not (WS.Guide.frame and WS.Guide.frame:IsShown()), "not the guide")
  ok(L.WELCOME_DONE:find("/dps help", 1, true) or L.WELCOME_DONE:find("/dps ayuda", 1, true), "the welcome points to it")
end)

test("the confirm dialog grows to hold a long text", function()
  WS.Confirm(string.rep("palabra ", 40), function() end)
  local f = _G.DPSChronicleConfirm
  ok(not f.text:IsTruncated(), "the whole text")
  ok(f:GetHeight() > 120, "taller than the default")
  f:Hide()
end)
