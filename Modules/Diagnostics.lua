-- In-game probes (docs/PROMPT_MAESTRO.md §11). /dps test runs what can be checked right now and saves a report in
-- DPSChronicleDB.diagnostics (read from WTF/Account/<account>/SavedVariables/DPSChronicle.lua after /reload or logout).
-- Passive probes (P4 settle timing, P5 event cadence, P8 encounters, P13 deaths, P15/P16/P21 data seen) are
-- recorded continuously while playing.
local _, WS = ...
local Diag = WS:NewModule("Diagnostics")
WS.Diagnostics = Diag

local API, Secret, State, Format = WS.API, WS.Secret, WS.State, WS.Format
local L = WS.L

local function probes()
  local d = WS.db.diagnostics
  d.probes = d.probes or {}
  return d.probes
end

local function note(key, value)
  local p = probes()
  local entry = p[key] or { count = 0 }
  entry.count = (entry.count or 0) + 1
  entry.last = value
  entry.t = time and time() or 0
  p[key] = entry
end
Diag.Note = note

-- Passive observations ----------------------------------------------------------------------------------------------------
local regenAt
local function onRegenEnabled()
  regenAt = WS.Now()
end

function Diag:OnInitialize()
  WS:On("COMBAT_ENDED", Diag, onRegenEnabled)
  WS:On("STATE_CHANGED", Diag, function()
    if regenAt and State.R then
      note("P4_regen_to_R_ms", math.floor((WS.Now() - regenAt) * 1000))
      regenAt = nil
    end
  end)
  WS:On("ENCOUNTER_STARTED", Diag, function(_, f)
    note("P8_encounter_start", f.enc and f.enc.id)
  end)
  WS:On("ENCOUNTER_ENDED", Diag, function(_, f)
    note("P8_encounter_end", { success = f.success, bossHP = f.bossHP and f.bossHP[1] and f.bossHP[1].pct })
  end)
  WS:On("SESSION_CLOSED", Diag, function(_, k, s)
    note("P2_session_closed", { reason = s.closeReason, dur = s.duration, revokes = s.revokes })
  end)
  WS:On("SESSION_REOPENED", Diag, function()
    note("P2_session_reopened", true)
  end)
  WS:On("FIGHT_SETTLED", Diag, function(_, rec, f)
    note("P5_Q_seconds", State:Q())
    note("fight_settled_ms", f.closedAt and math.floor((WS.Now() - f.closedAt) * 1000) or nil)
    note("P13_sessions_per_fight", #(f.sids or {}))
    local absorbs, avoid, pets = 0, 0, 0
    for _, row in pairs(rec.src) do
      absorbs = absorbs + (row.tot.Absorbs or 0)
      avoid = avoid + (row.tot.AvoidableDamageTaken or 0)
    end
    for _, sp in ipairs(rec.sp and rec.sp.me and rec.sp.me.DamageDone or {}) do
      if sp.pet then pets = pets + 1 end
    end
    note("P15_absorbs_seen", absorbs > 0)
    note("P16_avoidable_seen_" .. (rec.kind or "?"), avoid > 0)
    note("P21_pet_spells", pets)
    if rec.namesHidden then
      note("names_hidden_after_combat", true)
    end
  end)
  WS:On("FIGHT_NOT_SAVED", Diag, function()
    note("fight_not_saved", true)
  end)
end

-- Active test (/dps test) ------------------------------------------------------------------------------------------------
function Diag:Run()
  local report = { t = time and time() or 0, version = WS.version }
  if GetBuildInfo then
    local v, build, _, toc = GetBuildInfo()
    report.build = tostring(v) .. "." .. tostring(build)
    report.toc = toc
  end
  -- P1
  report.P1_hasMeter = API.HasMeter()
  local available, reason = API.MeterAvailable()
  report.P1_available, report.P1_reason = available, Secret.read(reason)
  report.P1_blizzardMeterCVar = API.GetCVar("damageMeterEnabled")
  report.P1_restricted = not Secret.readable()
  -- P2
  local sessions = {}
  for _, info in ipairs(API.AvailableSessions()) do
    sessions[#sessions + 1] = { id = Secret.read(info.sessionID), name = Secret.read(info.name),
      dur = Secret.read(info.durationSeconds) }
  end
  report.P2_sessions = sessions
  local d = WS.db.diagnostics
  report.P2_previousList = d.lastSessions
  d.lastSessions = sessions
  report.P2_epoch = WS.char.epoch
  -- P3: secrets for addons
  report.P3_secretwrap = type(secretwrap) == "function"
  if type(secretwrap) == "function" then
    local ok, s = pcall(secretwrap, 1234)
    report.P3_secretwrapWorks = ok and Secret.is(s) or false
    if ok and Secret.is(s) and WS.Meter.windows[1] then
      -- draw a real secret through the sink (out of combat) and see if anything errors
      local row = WS.Meter.windows[1].rows[1]
      local before = WS.errorCount
      WS.SafeCall("P3 sink", function()
        WS.Live:SelfTest(row, s)
      end)
      report.P3_sinkErrors = WS.errorCount - before
      if row.name.IsAnchoringSecret then
        report.P3_nameAnchoringSecret = row.name:IsAnchoringSecret()
      end
    end
  end
  report.P3_forcedCVar = API.GetCVar("addonCombatRestrictionsForced")
  -- P3b: number formatting
  report.P3b_format = { Format.Display(8431), Format.Display(84312), Format.Display(1234567) }
  report.P3b_createConfig = type(CreateAbbreviateConfig) == "function"
  -- P7 casts seen
  report.P7_casts = WS.CastLog and WS.CastLog.seen
  -- P10 threat on the target, readable?
  if API.UnitExists("target") then
    local _, status, pct = API.ThreatDetailed("player", "target")
    report.P10_threatReadable = not Secret.is(pct) and pct ~= nil
  end
  -- Errors and perf
  report.errors = #(WS.db.errors or {})
  local n, avg, p95, max = WS.Live:PerfSummary()
  report.perf = { n = n, avgMs = avg, p95Ms = p95, maxMs = max }
  report.missingEvents = WS.missingEvents
  report.passive = probes()
  d.report = report
  WS:Print(string.format(L.DIAG_DONE, report.P1_available and L.YES or L.NO, #sessions, report.errors))
  WS:Print(L.DIAG_SAVED)
  return report
end

function Diag:Perf()
  local n, avg, p95, max = WS.Live:PerfSummary()
  local mem
  if UpdateAddOnMemoryUsage and GetAddOnMemoryUsage then
    pcall(UpdateAddOnMemoryUsage)
    mem = GetAddOnMemoryUsage("DPSChronicle")
  end
  WS:Print(string.format(L.PERF_LINE, n, avg, p95, max, mem and (mem / 1024) or 0))
end

function Diag:OnEnable()
  WS:RegisterCommand("test", function() Diag:Run() end, L.CMD_TEST)
  WS:RegisterCommand("perf", function() Diag:Perf() end, L.CMD_PERF)
  WS:RegisterCommand("unlock", function() WS.Meter:ToggleLock() end, L.CMD_UNLOCK)
  WS:RegisterCommand("show", function() WS.Meter.expanded = true; WS.Meter.userHidden = false; WS.Meter:UpdateVisibility() end, L.CMD_SHOW)
  WS:RegisterCommand("hide", function() WS.Meter.userHidden = true; WS.Meter:UpdateVisibility() end, L.CMD_HIDE)
  WS:RegisterCommand("welcome", function() WS.Welcome:Show() end, L.CMD_WELCOME)
  WS:RegisterCommand("settings", function() WS.SettingsPanel:Open() end, L.CMD_SETTINGS, { "ajustes", "config" })
  WS:RegisterCommand("wipe", function() WS.History:ConfirmWipe() end, L.CMD_WIPE, { "borrar" })
  WS:RegisterCommand("chronicle", function() WS.FightCard:ShowLast() end, L.CMD_CHRONICLE, { "cronica" })
end
