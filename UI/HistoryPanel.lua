-- The full history (user feedback, 2026-11-28: "the past-fights list must not break when it grows"). A fixed set of 14
-- rows that SCROLL (mouse wheel / thumb), so 15 or 300 fights look the same. Tabs All | Solo | Party | Raid | PvP,
-- combined with "bosses only". Each row: time
-- (or date if not today), kind icon, name, duration, your DPS (HPS for healers) and victory/defeat. Click: open the
-- fight in the meter.
local _, WS = ...
local HP = WS:NewModule("HistoryPanel")
WS.HistoryPanel = HP

local W, Theme, Format, Snapshot = WS.Widgets, WS.Theme, WS.Format, WS.Snapshot
local L = WS.L
local ROWS, ROW_H = 14, 20
HP.offset = 0
HP.bossesOnly = false
HP.tab = "all"
-- Tabs (user request, 2026-11-28): what you did alone, in a group of up to 5, in a raid, and battlegrounds.
HP.TABS = { "all", "solo", "party", "raid", "pvp" }
local TAB_TEXT = { all = "HISTORY_TAB_ALL", solo = "HISTORY_TAB_SOLO", party = "HISTORY_TAB_PARTY",
  raid = "HISTORY_TAB_RAID", pvp = "HISTORY_TAB_PVP" }

-- solo / party / raid / pvp. Since 0.2.3 the group is noted when the fight starts (rec.grp); older fights are
-- classified by how many players appear in them.
function HP.Category(f)
  if f.kind == "pvp" then
    return "pvp"
  end
  if f.grp == "solo" or f.grp == "party" or f.grp == "raid" then
    return f.grp
  end
  local players = 0
  for k in pairs(f.src or {}) do
    if type(k) == "string" and k:find("^Player%-") then
      players = players + 1
    end
  end
  if players <= 1 then
    return "solo"
  end
  return players <= 5 and "party" or "raid"
end

function HP:List(tab)
  tab = tab or HP.tab
  local out = {}
  local fights = WS.db and WS.db.fights or {}
  for i = #fights, 1, -1 do
    local f = fights[i]
    if (not HP.bossesOnly or f.kind == "boss") and (tab == "all" or HP.Category(f) == tab) then
      out[#out + 1] = f
    end
  end
  return out
end

function HP:SetTab(tab)
  HP.tab = tab
  HP.offset = 0
  HP:Refresh()
end

local function when(t)
  if not (date and t and t > 0) then
    return ""
  end
  local today = date("%Y-%m-%d")
  if date("%Y-%m-%d", t) == today then
    return date("%H:%M", t)
  end
  return date("%d/%m", t)
end
HP.When = when

local function myValue(f)
  local me = Snapshot.Me(f)
  if not me or not f.dur or f.dur <= 0 then
    return nil
  end
  if f.role == "HEALER" then
    return (me.tot.HealingDone or 0) / f.dur, L.UNIT_HPS
  end
  return (me.tot.DamageDone or 0) / f.dur, L.UNIT_DPS
end

local function newRow(parent, i)
  local r = CreateFrame("Button", nil, parent)
  r:SetHeight(ROW_H)
  r:SetPoint("TOPLEFT", 0, -(i - 1) * (ROW_H + 1))
  r:SetPoint("TOPRIGHT", -10, -(i - 1) * (ROW_H + 1))
  r.bg = r:CreateTexture(nil, "BACKGROUND")
  r.bg:SetAllPoints()
  r.bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.03 or 0)
  r.hl = r:CreateTexture(nil, "HIGHLIGHT")
  r.hl:SetAllPoints()
  r.hl:SetColorTexture(1, 0.85, 0.5, 0.10)
  r.time = W.Font(r, "value", "OVERLAY", "LEFT")
  r.time:SetPoint("LEFT", 4, 0)
  r.time:SetWidth(40)
  r.kind = r:CreateTexture(nil, "OVERLAY")
  r.kind:SetSize(13, 13)
  r.kind:SetPoint("LEFT", 46, 0)
  r.name = W.Font(r, "name", "OVERLAY", "LEFT")
  r.name:SetPoint("LEFT", 64, 0)
  r.name:SetPoint("RIGHT", r, "RIGHT", -190, 0)
  r.dur = W.Font(r, "value", "OVERLAY", "RIGHT")
  r.dur:SetPoint("RIGHT", r, "RIGHT", -140, 0)
  r.dur:SetWidth(44)
  r.value = W.Font(r, "value", "OVERLAY", "RIGHT")
  r.value:SetPoint("RIGHT", r, "RIGHT", -70, 0)
  r.value:SetWidth(66)
  r.result = W.Font(r, "small", "OVERLAY", "RIGHT")
  r.result:SetPoint("RIGHT", r, "RIGHT", -4, 0)
  r.result:SetWidth(62)
  r:SetScript("OnClick", function(self)
    if self.fight and not W.IsDragging(self) then
      local win = WS.Meter.windows[1]
      if win then
        win.cfg.session = "fight:" .. self.fight.id
        WS.Meter:Show() -- also when folded into the pill (the click did nothing you could see)
      end
      HP.selected = self.fight.id
      HP:Refresh()
    end
  end)
  r:Hide()
  return r
end

local function build()
  local f = W.Panel(UIParent, "DPSChronicleHistory", true, "card")
  f:SetSize(500, 108 + ROWS * (ROW_H + 1))
  f:SetFrameStrata("HIGH")
  f:EnableMouse(true)
  f.title = W.Font(f, "head", "OVERLAY", "LEFT")
  f.title:SetPoint("TOPLEFT", 14, -12)
  f.title:SetText(L.HISTORY_TITLE)
  f.count = W.Font(f, "small", "OVERLAY", "LEFT")
  f.count:SetPoint("LEFT", f.title, "RIGHT", 10, 0)
  W.Tint(f.count, "dim")
  f.close = W.CloseButton(f, function() f:Hide() end)
  f.close:SetPoint("TOPRIGHT", -4, -4)
  -- tabs: All | Solo | Party | Raid | PvP (text + a gold underline on the selected one, count in brackets)
  f.tabs = {}
  local x = 12
  for _, key in ipairs(HP.TABS) do
    local tab = CreateFrame("Button", nil, f)
    tab.key = key
    tab:SetSize(72, 20) -- 5 tabs end at x = 380; "Bosses only" starts at 390
    tab:SetPoint("TOPLEFT", x, -34)
    x = x + 74
    tab.label = W.Font(tab, "small", "OVERLAY", "CENTER")
    tab.label:SetAllPoints()
    tab.line = tab:CreateTexture(nil, "ARTWORK")
    tab.line:SetPoint("BOTTOMLEFT", 6, 0)
    tab.line:SetPoint("BOTTOMRIGHT", -6, 0)
    tab.line:SetHeight(2)
    tab.line:SetColorTexture(0.88, 0.71, 0.35, 1)
    tab.hl = tab:CreateTexture(nil, "HIGHLIGHT")
    tab.hl:SetAllPoints()
    tab.hl:SetColorTexture(1, 0.85, 0.5, 0.08)
    tab:SetScript("OnClick", function(self)
      if not W.IsDragging(self) then
        HP:SetTab(self.key)
      end
    end)
    tab:SetScript("OnEnter", function(self)
      if GameTooltip then
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L[TAB_TEXT[self.key]], 0.88, 0.71, 0.35)
        GameTooltip:AddLine(L[TAB_TEXT[self.key] .. "_TIP"], 1, 1, 1, true)
        GameTooltip:Show()
      end
    end)
    tab:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    f.tabs[#f.tabs + 1] = tab
  end
  -- "bosses only" combines with any tab: gold when on, dim when off
  f.filter = W.Button(f, L.HISTORY_FILTER_BOSSES, function()
    HP.bossesOnly = not HP.bossesOnly
    HP.offset = 0
    HP:Refresh()
  end, 96)
  f.filter:SetPoint("TOPRIGHT", -14, -34)
  f.head = W.Font(f, "small", "OVERLAY", "RIGHT")
  f.head:SetPoint("TOPRIGHT", -18, -62)
  f.head:SetText(L.HISTORY_COLUMNS)
  W.Tint(f.head, "dim")
  f.list = CreateFrame("Frame", nil, f)
  f.list:SetPoint("TOPLEFT", 12, -78)
  f.list:SetPoint("BOTTOMRIGHT", -12, 26)
  f.rows = {}
  for i = 1, ROWS do
    f.rows[i] = newRow(f.list, i)
  end
  -- scroll thumb (visual position; the wheel moves it)
  f.track = f.list:CreateTexture(nil, "BACKGROUND")
  f.track:SetPoint("TOPRIGHT", 0, 0)
  f.track:SetPoint("BOTTOMRIGHT", 0, 0)
  f.track:SetWidth(4)
  f.track:SetColorTexture(1, 1, 1, 0.06)
  f.thumb = f.list:CreateTexture(nil, "ARTWORK")
  f.thumb:SetWidth(4)
  f.thumb:SetColorTexture(0.88, 0.71, 0.35, 0.8)
  f.empty = W.Font(f.list, "body", "OVERLAY", "CENTER")
  f.empty:SetPoint("TOP", 0, -40)
  f.empty:SetText(L.HISTORY_EMPTY)
  f.hint = W.Font(f, "small", "OVERLAY", "LEFT")
  f.hint:SetPoint("BOTTOMLEFT", 14, 9)
  f.hint:SetText(L.HISTORY_HINT)
  W.Tint(f.hint, "dim")
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", function(_, delta)
    HP.offset = HP.offset - delta * 3
    HP:Refresh()
  end)
  W.MakeMovable(f, "history", f, f.filter, unpack(f.tabs))
  if UISpecialFrames then
    table.insert(UISpecialFrames, "DPSChronicleHistory")
  end
  f:Hide()
  return f
end

function HP:Refresh()
  local f = self.frame
  if not f then
    return
  end
  local list = HP:List()
  local maxOffset = math.max(0, #list - ROWS)
  HP.offset = math.max(0, math.min(HP.offset, maxOffset))
  local t = Theme:Get()
  -- tabs: label with its count; the selected one bright with a gold line, the others dim
  for _, tab in ipairs(f.tabs) do
    local n = #HP:List(tab.key)
    tab.label:SetText(n > 0 and string.format("%s (%d)", L[TAB_TEXT[tab.key]], n) or L[TAB_TEXT[tab.key]])
    local on = tab.key == HP.tab
    local c = on and t.text or t.dim
    tab.label:SetTextColor(c[1], c[2], c[3])
    tab.line:SetShown(on)
  end
  local fc = HP.bossesOnly and t.gold or t.dim
  f.filter.label:SetTextColor(fc[1], fc[2], fc[3])
  f.count:SetText(#list > 0 and string.format(L.HISTORY_COUNT, HP.offset + 1, math.min(#list, HP.offset + ROWS), #list) or "")
  for i, r in ipairs(f.rows) do
    local fight = list[HP.offset + i]
    r.fight = fight
    if fight then
      r.time:SetText(when(fight.t))
      if fight.kind == "boss" then
        Theme:SetIcon(r.kind, "boss")
      elseif fight.kind == "pvp" then
        Theme:SetIcon(r.kind, "interrupt")
      else
        Theme:SetIcon(r.kind, "dot")
      end
      r.name:SetText(fight.encName or L.FIGHT_UNNAMED)
      r.dur:SetText(Format.Duration(fight.dur or 0))
      local v, unit = myValue(fight)
      r.value:SetText(v and (Format.Abbrev(v) .. " " .. unit) or "-")
      if fight.kind == "boss" and fight.ok == true then
        r.result:SetText(L.CARD_VICTORY)
        r.result:SetTextColor(t.good[1], t.good[2], t.good[3])
      elseif fight.kind == "boss" and fight.ok == false then
        r.result:SetText(fight.att and string.format(L.CARD_ATTEMPT, fight.att) or L.CARD_DEFEAT)
        r.result:SetTextColor(t.worse[1], t.worse[2], t.worse[3])
      else
        r.result:SetText("")
      end
      r.bg:SetColorTexture(1, 0.85, 0.5, HP.selected == fight.id and 0.14 or (i % 2 == 0 and 0.03 or 0))
      r:Show()
    else
      r:Hide()
    end
  end
  local emptyText = L.HISTORY_EMPTY
  if WS.db and #WS.db.fights > 0 then
    emptyText = HP.bossesOnly and L.HISTORY_EMPTY_BOSSES or L.HISTORY_EMPTY_TAB -- the filter is part of the reason
  end
  f.empty:SetText(emptyText)
  f.empty:SetShown(#list == 0)
  -- thumb size and position
  local h = f.list:GetHeight() or (ROWS * (ROW_H + 1))
  if #list > ROWS and h > 0 then
    local size = math.max(16, h * ROWS / #list)
    local y = (h - size) * (HP.offset / maxOffset)
    f.thumb:ClearAllPoints()
    f.thumb:SetPoint("TOPRIGHT", f.list, "TOPRIGHT", 0, -y)
    f.thumb:SetHeight(size)
    f.thumb:Show()
    f.track:Show()
  else
    f.thumb:Hide()
    f.track:Hide()
  end
end

function HP:Open()
  self.frame = self.frame or build()
  if W.HasSavedPosition("history") then
    W.RestorePosition(self.frame, "history")
  else
    self.frame:ClearAllPoints()
    self.frame:SetPoint("CENTER", UIParent, "CENTER", -120, 60)
  end
  HP.offset = 0
  W.AboveSettings(self.frame, "HIGH")
  self.frame:Show()
  HP:Refresh()
end

function HP:Toggle()
  if self.frame and self.frame:IsShown() then
    self.frame:Hide()
  else
    self:Open()
  end
end

function HP:OnEnable()
  WS:RegisterCommand("history", function() HP:Toggle() end, L.CMD_HISTORY, { "historial" })
  WS:On("HISTORY_CHANGED", HP, function()
    if HP.frame and HP.frame:IsShown() then
      HP:Refresh()
    end
  end)
end
