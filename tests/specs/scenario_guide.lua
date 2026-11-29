-- Quick guide and scrolling history (0.1.4, user feedback, 2026-11-28).
local WS = NS

test("the guide walks 6 pages, spotlighting what each one explains", function()
  WS.Guide:Open()
  local f = WS.Guide.frame
  ok(f:IsShown(), "guide shown")
  ok(WS.Meter.windows[1].frame:IsShown(), "the meter is shown while the guide is open")
  for i = 1, #WS.Guide.PAGES do
    eq(WS.Guide.page, i)
    local p = WS.Guide.PAGES[i]
    if p.spot then
      ok(WS.Guide.spot and WS.Guide.spot:IsShown(), "spotlight on page " .. i)
    end
    if p.spot == "card" then
      ok(WS.FightCard.frame:IsShown(), "the chronicle is shown on its page")
    end
    f.next:Fire("OnClick", "LeftButton")
  end
  ok(not f:IsShown(), "the last Next closes it")
  ok(WS.settings.guideSeen, "marked as seen")
  ok(not WS.Guide.spot:IsShown(), "spotlight gone")
  ok(not (WS.FightCard.frame and WS.FightCard.frame:IsShown()), "card folded")
  ok(not WS.Meter.forceShown, "the meter goes back to its own visibility")
end)

test("clicking the state chip opens the guide on the states page (no chat spam)", function()
  local printed = #SIM.printed
  WS.Meter:ExplainChip(WS.Meter.windows[1])
  eq(WS.Guide.PAGES[WS.Guide.page].id, "states")
  eq(#SIM.printed, printed, "nothing printed to chat")
  WS.Guide:Close()
end)

local function fakeFights(n)
  for i = 1, n do
    table.insert(DPSChronicleDB.fights, { id = "fake" .. i, t = 1800000000 + i, dur = 30 + i, kind = (i % 5 == 0) and "boss" or "trash",
      ok = (i % 5 == 0) and true or nil, encName = "Mob " .. i, src = { me = { me = true, tot = { DamageDone = 3000 + i } } },
      order = { "me" }, complete = { DamageDone = true } })
  end
end

test("history: 14 rows whatever the size, the wheel scrolls, filter and click work", function()
  fakeFights(40)
  WS.HistoryPanel:Open()
  local f = WS.HistoryPanel.frame
  local shown = 0
  for _, r in ipairs(f.rows) do if r:IsShown() then shown = shown + 1 end end
  eq(shown, 14, "never more than 14 rows drawn")
  eq(f.rows[1].fight.encName, DPSChronicleDB.fights[#DPSChronicleDB.fights].encName, "newest first")
  f:Fire("OnMouseWheel", -1)
  eq(WS.HistoryPanel.offset, 3, "the wheel scrolls 3 rows")
  for _ = 1, 50 do f:Fire("OnMouseWheel", -1) end
  ok(WS.HistoryPanel.offset <= #WS.HistoryPanel:List() - 14, "never scrolls past the end")
  f.filter:Fire("OnClick", "LeftButton")
  for _, fight in ipairs(WS.HistoryPanel:List()) do eq(fight.kind, "boss") end
  f.rows[1]:Fire("OnClick", "LeftButton")
  ok(WS.Meter.windows[1].cfg.session:find("^fight:"), "the meter shows that fight")
  WS.Meter.windows[1].cfg.session = "current"
  f.filter:Fire("OnClick", "LeftButton")
  f:Hide()
end)

test("the past-fights submenu stays short and links to the full history", function()
  WS.Meter:SessionMenu(WS.Meter.windows[1])
  local past
  for _, item in ipairs(SIM.lastMenu.items) do
    if item.text == WS.L.SESSION_PAST then past = item end
  end
  ok(past, "submenu exists")
  local entries = 0
  for _, item in ipairs(past.items) do
    if not item.divider then entries = entries + 1 end -- the mock records dividers since 0.3.1
  end
  ok(entries <= 13, "12 fights + the full-history entry at most, got " .. entries)
  eq(past.items[#past.items].text, WS.L.HISTORY_OPEN)
end)
