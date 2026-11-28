-- The chronicle's tips (docs/PROMPT_MAESTRO.md §5.7, v4). Deterministic rules with thresholds; PURE.
-- Never invented, never counterfactual: a rule whose data is missing does not fire. Max 3 tips by priority.
local _, WS = ...
local Insights = {}
WS.Insights = Insights

local Snapshot = WS.Snapshot

Insights.AVOIDABLE_HP_SHARE = 0.20   -- C2: avoidable damage >= 20 % of max health ...
Insights.AVOIDABLE_TOP_SHARE = 0.50  -- ... and one spell >= 50 % of it
Insights.SUBTITLE_DELTA = 0.05       -- subtitle only if |delta| >= 5 %
Insights.UTILITY_MIN = 2             -- C7

local function L()
  return WS.L
end

-- ctx: { role, rec, records = Records.Context(...), prevBossHP (W1), muted = {[spellKey]=true}, avoidableActive }
function Insights.Build(ctx)
  local rec = ctx.rec
  local me = Snapshot.Me(rec)
  local tips = {}
  if not me then
    return tips, nil
  end
  local function add(priority, id, icon, short, long)
    tips[#tips + 1] = { p = priority, id = id, icon = icon, short = short, long = long or short }
  end
  local dur = (rec.dur and rec.dur > 0) and rec.dur or nil

  -- C1: your death
  if me.d and (me.d.n or 0) > 0 then
    local cause = rec.myRecap and rec.myRecap.cause
    if cause and cause.name then
      local short = string.format(L().TIP_DEATH_SHORT, cause.name)
      local long = short
      if cause.source then
        long = string.format(L().TIP_DEATH_BY, cause.name, cause.source)
      end
      local w = rec.myRecap.win5
      if w and w.total and w.total > 0 then
        long = long .. " " .. string.format(L().TIP_DEATH_WINDOW, WS.Format.Abbrev(w.total),
          math.floor(w.avoidable / w.total * 100 + 0.5))
      end
      add(1, "C1", "deadly", short, long)
    else
      add(1, "C1", "deadly", L().TIP_DEATH_UNKNOWN)
    end
  end

  -- W1: defeat progress (boss health left)
  if rec.kind == "boss" and rec.ok == false and rec.bossHP and rec.bossHP[1] and type(rec.bossHP[1].pct) == "number" then
    local pct = math.floor(rec.bossHP[1].pct + 0.5)
    local short
    if type(ctx.prevBossHP) == "number" then
      short = string.format(L().TIP_WIPE_PROGRESS_PREV, pct, math.floor(ctx.prevBossHP + 0.5))
    else
      short = string.format(L().TIP_WIPE_PROGRESS, pct)
    end
    add(1.5, "W1", "boss", short)
  end

  -- C2: avoidable damage (only where the game tracks it)
  local avoid = me.tot.AvoidableDamageTaken
  if ctx.avoidableActive and avoid and avoid > 0 and rec.hpmax and rec.hpmax > 0 then
    local share = avoid / rec.hpmax
    local spells = rec.sp and rec.sp.me and rec.sp.me.AvoidableDamageTaken or {}
    local top = spells[1]
    local diedToIt = rec.myRecap and rec.myRecap.cause and top and rec.myRecap.cause.name == top.name
    if top and not (ctx.muted and ctx.muted[top.key]) and (share >= Insights.AVOIDABLE_HP_SHARE or diedToIt)
      and top.total / avoid >= Insights.AVOIDABLE_TOP_SHARE then
      local short = string.format(L().TIP_AVOID_SHORT, WS.Format.Abbrev(avoid), top.name or "?")
      local long = short .. " " .. string.format(L().TIP_AVOID_LONG, math.floor(share * 100 + 0.5))
      add(2, "C2", "avoid", short, long)
      tips[#tips].spellKey = top.key
    end
  end

  -- C3 / M1: record or first victory (not for healers)
  local subtitle
  local myDps = dur and (me.tot.DamageDone or 0) / dur or nil
  local r = ctx.records
  if rec.ok and r and not r.healer and myDps and myDps > 0 then
    if r.best and myDps > r.best.dps then
      add(3, "C3", "star", string.format(L().TIP_RECORD, WS.Format.Abbrev(myDps), WS.Format.Abbrev(r.best.dps)))
      subtitle = { kind = "record" }
    elseif r.wins == 0 then
      subtitle = { kind = "first" }
    elseif r.median5 and r.n5 >= 1 and r.median5 > 0 then
      local delta = myDps / r.median5 - 1
      if math.abs(delta) >= Insights.SUBTITLE_DELTA then
        subtitle = { kind = delta > 0 and "up" or "down", pct = math.floor(math.abs(delta) * 100 + 0.5) }
      end
    end
  elseif rec.ok and r and not r.healer and r.wins == 0 then
    -- healers' wins are not counted (no DPS record): every kill said "First victory here" (review, 2026-11-28)
    subtitle = { kind = "first" }
  end

  -- M1: the group did not lose anyone
  if rec.ok and rec.complete and rec.complete.Deaths then
    local deaths = 0
    for _, row in pairs(rec.src) do
      deaths = deaths + ((row.d and row.d.n) or 0)
    end
    if deaths == 0 then
      add(6, "M1", "seal", L().TIP_NO_DEATHS)
    end
  end

  -- C7: your utility (positive)
  local mine = (me.tot.Interrupts or 0) + (me.tot.Dispels or 0)
  if mine >= Insights.UTILITY_MIN then
    -- "more than anyone" is about the one thing the tip names, and only when nobody did as many: the sum of both,
    -- and ties, made it claim "more than anyone" falsely (review, 2026-11-28)
    local field = (me.tot.Interrupts or 0) >= (me.tot.Dispels or 0) and "Interrupts" or "Dispels"
    local n = me.tot[field] or 0
    local best = n > 0
    for _, row in pairs(rec.src) do
      if not row.me and (row.tot[field] or 0) >= n then
        best = false
      end
    end
    local text
    if field == "Interrupts" then
      text = string.format(best and L().TIP_INTERRUPTS_BEST or L().TIP_INTERRUPTS, n)
    else
      text = string.format(best and L().TIP_DISPELS_BEST or L().TIP_DISPELS, n)
    end
    add(7, "C7", "interrupt", text)
  end

  table.sort(tips, function(a, b) return a.p < b.p end)
  for i = #tips, 4, -1 do
    tips[i] = nil
  end
  return tips, subtitle
end

-- The positive group line: "Most interrupts: Krag" (only praise, never the worst).
function Insights.GroupPraise(rec, firstName)
  local best, bestN = nil, 1
  for _, row in pairs(rec.src or {}) do
    local n = row.tot.Interrupts or 0
    if n > bestN and not row.me then
      best, bestN = row, n
    end
  end
  if best and best.n then
    return string.format(WS.L.PRAISE_INTERRUPTS, firstName(best.n))
  end
end

-- Headline by role: DPS for damage dealers and tanks, healing per second for healers (no improvement stamp).
function Insights.Headline(rec, role)
  local me = Snapshot.Me(rec)
  if not me or not rec.dur or rec.dur <= 0 then
    return nil
  end
  if role == "HEALER" then
    return (me.tot.HealingDone or 0) / rec.dur, "HPS"
  end
  return (me.tot.DamageDone or 0) / rec.dur, "DPS"
end
