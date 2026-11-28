-- The fight chronicle (docs/PROMPT_MAESTRO.md §5.6, §7.6): 320 x 260 card plus a 58 px art banner. Opens only when
-- YOU are out of combat; folds into its pill at once when a combat starts and by itself after 15 s.
local _, WS = ...
local Card = WS:NewModule("FightCard")
WS.FightCard = Card

local W, Theme, Format, Snapshot, Insights = WS.Widgets, WS.Theme, WS.Format, WS.Snapshot, WS.Insights
local L = WS.L
local WIDTH, HEIGHT, BANNER = 320, 260, 58
local AUTO_FOLD = 15

local function build()
  local f = W.Panel(UIParent, "DPSChronicleChronicle", true, "card")
  f:SetSize(WIDTH, HEIGHT + BANNER)
  f:SetFrameStrata("HIGH")
  f:EnableMouse(true)
  -- banner: dungeon art (loading screen when known) faded into the card
  f.banner = f:CreateTexture(nil, "BACKGROUND", nil, 2)
  f.banner:SetPoint("TOPLEFT", 1, -1)
  f.banner:SetPoint("TOPRIGHT", -1, -1)
  f.banner:SetHeight(BANNER)
  f.bannerFade = f:CreateTexture(nil, "BACKGROUND", nil, 3)
  f.bannerFade:SetAllPoints(f.banner)
  f.bannerFade:SetTexture(Theme.MEDIA .. "fade")
  f.place = W.Font(f, "small", "OVERLAY", "LEFT")
  f.place:SetPoint("BOTTOMLEFT", f.banner, "BOTTOMLEFT", 12, 6)
  f.place:SetTextColor(1, 0.94, 0.82, 0.8)
  -- ribbon
  f.boss = W.Font(f, "head", "OVERLAY", "LEFT")
  f.boss:SetPoint("TOPLEFT", f.banner, "BOTTOMLEFT", 12, -6)
  f.meta = W.Font(f, "small", "OVERLAY", "LEFT")
  f.meta:SetPoint("LEFT", f.boss, "RIGHT", 6, 0)
  f.meta:SetTextColor(Theme:Get().dim[1], Theme:Get().dim[2], Theme:Get().dim[3])
  f.close = W.CloseButton(f, function() Card:Fold() end)
  f.close:SetPoint("TOPRIGHT", -6, -BANNER - 4)
  -- headline
  f.hero = W.Font(f, "hero", "OVERLAY", "LEFT")
  f.hero:SetPoint("TOPLEFT", f.boss, "BOTTOMLEFT", 0, -8)
  f.heroUnit = W.Font(f, "body", "OVERLAY", "LEFT")
  f.heroUnit:SetPoint("BOTTOMLEFT", f.hero, "BOTTOMRIGHT", 5, 3)
  f.seal = W.Icon(f, "seal", 22)
  f.seal:SetPoint("TOPRIGHT", -12, -BANNER - 30)
  f.subtitle = W.Font(f, "body", "OVERLAY", "LEFT")
  f.subtitle:SetPoint("TOPLEFT", f.hero, "BOTTOMLEFT", 0, -4)
  f.subtitle:SetPoint("RIGHT", -12, 0)
  -- spells
  f.spellsHead = W.Font(f, "head", "OVERLAY", "LEFT")
  f.spellsHead:SetPoint("TOPLEFT", f.subtitle, "BOTTOMLEFT", 0, -8)
  f.spells = {}
  for i = 1, 3 do
    local r = CreateFrame("Frame", nil, f)
    r:SetHeight(16)
    r:SetPoint("TOPLEFT", f.spellsHead, "BOTTOMLEFT", 0, -4 - (i - 1) * 17)
    r:SetPoint("RIGHT", f, "RIGHT", -12, 0)
    r.icon = r:CreateTexture(nil, "OVERLAY")
    r.icon:SetSize(15, 15)
    r.icon:SetPoint("LEFT")
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.name = W.Font(r, "name", "OVERLAY", "LEFT")
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 5, 0)
    r.name:SetPoint("RIGHT", r, "RIGHT", -110, 0)
    r.track = r:CreateTexture(nil, "ARTWORK")
    r.track:SetColorTexture(1, 1, 1, 0.07)
    r.track:SetSize(70, 6)
    r.track:SetPoint("RIGHT", r, "RIGHT", -36, 0)
    r.fill = r:CreateTexture(nil, "OVERLAY")
    r.fill:SetTexture(Theme.MEDIA .. "bar")
    r.fill:SetVertexColor(1, 0.89, 0.3, 1)
    r.fill:SetHeight(6)
    r.fill:SetPoint("LEFT", r.track, "LEFT")
    r.pct = W.Font(r, "value", "OVERLAY", "RIGHT")
    r.pct:SetPoint("RIGHT")
    r.pct:SetWidth(32)
    f.spells[i] = r
  end
  -- tips
  f.tipsHead = W.Font(f, "head", "OVERLAY", "LEFT")
  f.tips = {}
  for i = 1, 3 do
    local t = CreateFrame("Button", nil, f)
    t:SetHeight(16)
    t.icon = W.Icon(t, "avoid", 13)
    t.icon:SetPoint("LEFT")
    t.text = W.Font(t, "name", "OVERLAY", "LEFT")
    t.text:SetPoint("LEFT", t.icon, "RIGHT", 5, 0)
    t.text:SetPoint("RIGHT", t, "RIGHT", -14, 0)
    t.more = W.Icon(t, "chevron", 10)
    t.more:SetPoint("RIGHT")
    t:SetScript("OnEnter", function(self)
      if GameTooltip and self.long then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.long, 1, 1, 1, 1, true)
        GameTooltip:Show()
      end
    end)
    t:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    t:SetScript("OnClick", function(self)
      if W.IsDragging(self) then
        return
      end
      self.expanded = not self.expanded
      self.text:SetText(self.expanded and self.long or self.short)
    end)
    f.tips[i] = t
  end
  f.praise = W.Font(f, "small", "OVERLAY", "LEFT")
  f.praise:SetTextColor(Theme:Get().dim[1], Theme:Get().dim[2], Theme:Get().dim[3])
  f.btnBreakdown = W.Button(f, L.CARD_BREAKDOWN, function() Card:OpenBreakdown() end, 84)
  f.btnBreakdown:SetPoint("BOTTOMLEFT", 12, 10)
  f.btnCopy = W.Button(f, L.CARD_COPY, function() Card:Copy() end, 70)
  f.btnCopy:SetPoint("LEFT", f.btnBreakdown, "RIGHT", 6, 0)
  -- unroll animation
  local g = f:CreateAnimationGroup()
  local a = g:CreateAnimation("Alpha")
  a:SetFromAlpha(0)
  a:SetToAlpha(1)
  a:SetDuration(0.22)
  local tr = g:CreateAnimation("Translation")
  tr:SetOffset(0, 0)
  tr:SetDuration(0.22)
  f.appear = g
  -- movable from anywhere (tips and buttons included); once moved, it opens where you left it
  local handles = { f, f.btnBreakdown, f.btnCopy, f.close }
  for _, t in ipairs(f.tips) do
    handles[#handles + 1] = t
  end
  W.MakeMovable(f, "chronicle", unpack(handles))
  f:Hide()
  if UISpecialFrames then
    table.insert(UISpecialFrames, "DPSChronicleChronicle")
  end
  return f
end

-- Banner art: the instance's loading screen when Data knows it, else the dark parchment fallback.
local function setBanner(f, rec)
  local art = WS.Data and WS.Data.LoadingScreens and rec.inst and WS.Data.LoadingScreens[rec.inst]
  if art then
    f.banner:SetTexture(art)
    f.banner:SetTexCoord(0, 1, 0.38, 0.62)
  else
    f.banner:SetTexture(Theme.MEDIA .. "parchment")
    f.banner:SetTexCoord(0, 1, 0, 1)
  end
  f.place:SetText(rec.instName or "")
end

function Card:Fill(rec)
  local f = self.frame
  setBanner(f, rec)
  f.boss:SetText(rec.encName or L.FIGHT_UNNAMED)
  local result = rec.ok == true and L.CARD_VICTORY or (rec.ok == false and L.CARD_DEFEAT or "")
  if rec.ok == false and rec.att then
    result = string.format(L.CARD_ATTEMPT, rec.att)
  end
  f.meta:SetText(result .. (result ~= "" and " - " or "") .. Format.Duration(rec.dur or 0))
  local value, unit = Insights.Headline(rec, rec.role)
  f.hero:SetText(value and Format.Abbrev(value) or "-")
  f.heroUnit:SetText(unit == "HPS" and L.UNIT_HPS or L.UNIT_DPS)
  -- subtitle (no Unicode: icons inline)
  local s = rec.subtitle
  local t = Theme:Get()
  if s and s.kind == "record" then
    f.subtitle:SetText(Theme:Markup("star", 12) .. " " .. L.CARD_RECORD)
    f.subtitle:SetTextColor(1, 0.86, 0.55)
  elseif s and s.kind == "first" then
    f.subtitle:SetText(Theme:Markup("seal", 12) .. " " .. L.CARD_FIRST_WIN)
    f.subtitle:SetTextColor(t.text[1], t.text[2], t.text[3])
  elseif s and s.kind == "up" then
    f.subtitle:SetText(Theme:Markup("up", 12) .. " " .. string.format(L.CARD_ABOVE_AVG, s.pct))
    f.subtitle:SetTextColor(t.good[1], t.good[2], t.good[3])
  elseif s and s.kind == "down" then
    f.subtitle:SetText(Theme:Markup("down", 12) .. " " .. string.format(L.CARD_BELOW_AVG, s.pct))
    f.subtitle:SetTextColor(t.worse[1], t.worse[2], t.worse[3])
  else
    f.subtitle:SetText("")
  end
  -- your top 3 spells
  f.spellsHead:SetText(L.CARD_YOUR_SPELLS)
  local me = Snapshot.Me(rec)
  local typeKey = rec.role == "HEALER" and "HealingDone" or "DamageDone"
  local spells = rec.sp and rec.sp.me and rec.sp.me[typeKey] or {}
  local total = me and me.tot[typeKey] or 0
  local maxShare = (spells[1] and total > 0) and spells[1].total / total or 1
  for i, r in ipairs(f.spells) do
    local sp = spells[i]
    if sp and total > 0 then
      local share = sp.total / total
      r.icon:SetTexture(WS.Secret.read(sp.ids and sp.ids[1] and WS.API.SpellTexture(sp.ids[1])) or "Interface\\Icons\\INV_Misc_QuestionMark")
      r.name:SetText(sp.name or "?")
      r.fill:SetWidth(math.max(1, 70 * share / maxShare))
      r.pct:SetText(Format.Pct(share))
      r:Show()
    else
      r:Hide()
    end
  end
  -- tips
  local anchor = f.spells[math.max(1, math.min(3, #spells))]
  if #spells == 0 then
    anchor = f.spellsHead
  end
  local tips = rec.tips or {}
  f.tipsHead:ClearAllPoints()
  f.tipsHead:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -10)
  f.tipsHead:SetText(#tips > 0 and L.CARD_TO_IMPROVE or "")
  local last = f.tipsHead
  for i, tw in ipairs(f.tips) do
    local tip = tips[i]
    if tip then
      tw:ClearAllPoints()
      tw:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -4)
      tw:SetPoint("RIGHT", f, "RIGHT", -12, 0)
      WS.Theme:SetIcon(tw.icon, tip.icon or "dot")
      tw.short, tw.long, tw.expanded = tip.short, tip.long or tip.short, false
      tw.text:SetText(tip.short)
      tw.more:SetShown(tip.long ~= tip.short)
      tw:Show()
      last = tw
    else
      tw:Hide()
    end
  end
  f.praise:ClearAllPoints()
  f.praise:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -8)
  f.praise:SetText(Insights.GroupPraise(rec, Format.FirstName) or "")
  f.seal:SetShown(true)
end

function Card:Show(rec)
  if not rec then
    return
  end
  self.frame = self.frame or build()
  self.rec = rec
  self:Fill(rec)
  local f = self.frame
  f:ClearAllPoints()
  local anchorWin = WS.Meter.windows[1]
  if W.HasSavedPosition("chronicle") then
    W.RestorePosition(f, "chronicle")
  elseif anchorWin and anchorWin.frame:IsShown() then
    local left = anchorWin.frame:GetLeft() or 0
    if left > WIDTH + 20 then
      f:SetPoint("BOTTOMRIGHT", anchorWin.frame, "BOTTOMLEFT", -10, 0)
    else
      f:SetPoint("BOTTOMLEFT", anchorWin.frame, "BOTTOMRIGHT", 10, 0)
    end
  else
    f:SetPoint("CENTER", UIParent, "CENTER", 260, 60)
  end
  f:Show()
  if not WS.settings.reduceMotion then
    f.appear:Stop()
    f.appear:Play()
  end
  if WS.settings.sounds and rec.record and PlaySound then
    PlaySound(SOUNDKIT and SOUNDKIT.UI_ACHIEVEMENT_TOAST or 888)
  end
  if self.foldTimer then
    self.foldTimer:Cancel()
  end
  self.foldTimer = C_Timer and C_Timer.NewTimer and C_Timer.NewTimer(AUTO_FOLD, function() Card:Fold() end) or nil
  WS:Fire("CHRONICLE_SHOWN", rec)
end

-- Folding never loses the chronicle: the pill keeps it (§5.6).
function Card:Fold()
  if self.frame and self.frame:IsShown() then
    self.frame:Hide()
    WS:Fire("CHRONICLE_FOLDED", self.rec)
  end
end

function Card:ShowLast()
  local rec = self.rec
  if not rec then
    local fights = WS.db.fights
    for i = #fights, 1, -1 do
      if fights[i].tips then
        rec = fights[i]
        break
      end
    end
  end
  if rec and not WS:InCombat() then
    self:Show(rec)
  end
end

function Card:OpenBreakdown()
  local rec = self.rec
  if not rec or not WS.Breakdown then
    return
  end
  local win = WS.Meter.windows[1]
  if win then
    WS.Breakdown:Build()
    WS.Breakdown:OpenFromRow(win, { source = { record = rec, me = true, key = select(2, Snapshot.Me(rec)) } })
  end
end

-- Plain-text summary (ASCII) for Discord.
function Card:Copy()
  local rec = self.rec
  if not rec or not WS.CopyBox then
    return
  end
  local lines = {}
  lines[#lines + 1] = (rec.encName or L.FIGHT_UNNAMED) .. " - " .. Format.Duration(rec.dur or 0)
  local value, unit = Insights.Headline(rec, rec.role)
  if value then
    lines[#lines + 1] = Format.Abbrev(value) .. " " .. (unit == "HPS" and L.UNIT_HPS or L.UNIT_DPS)
  end
  for _, tip in ipairs(rec.tips or {}) do
    lines[#lines + 1] = "- " .. (tip.long or tip.short or "")
  end
  WS.CopyBox:Open(table.concat(lines, "\n"))
end

function Card:OnEnable()
  WS:On("CHRONICLE_READY", Card, function(_, rec)
    if WS:InCombat() then
      Card.pending = rec -- opens at the first calm moment
      return
    end
    Card:Show(rec)
  end)
  WS:On("COMBAT_STARTED", Card, function()
    if Card.frame and Card.frame:IsShown() then
      Card.frame.appear:Stop()
      Card:Fold() -- at once, no animation
    end
  end)
  WS:On("COMBAT_ENDED", Card, function()
    local rec = Card.pending
    Card.pending = nil
    if rec then
      WS.After(1, function()
        if not WS:InCombat() then
          Card:Show(rec)
        end
      end, "Card.pending")
    end
  end)
end
