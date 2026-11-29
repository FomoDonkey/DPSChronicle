-- "Share in chat" (docs/PROMPT_MAESTRO.md §5.11): only on a click, only settled numbers, never in combat, never the
-- demo. What you share is what the window shows (metric, session, "only me", first names). Logic/Report.lua writes
-- the lines (the first one always says "DPS Chronicle"); this file lists the channels you can use right now, sends
-- through Core/API.lua and notes P12 (does a report reach the group inside an instance?) for /dps test.
local _, WS = ...
local Share = WS:NewModule("Share")
WS.Share = Share

local API, Secret, Format, Snapshot, Report = WS.API, WS.Secret, WS.Format, WS.Snapshot, WS.Report
local L = WS.L

-- Names as the window writes them: "first names only" is for players, never for "Cazador Roca Negra".
local function shownName(name, enemy)
  if type(name) ~= "string" or name == "" then
    return nil
  end
  if enemy or not WS.settings.firstNames then
    return name
  end
  return Format.FirstName(name)
end

local function kindOf(m)
  if m.deaths then
    return "deaths"
  elseif m.count then
    return "count"
  elseif m.perSecond then
    return "perSecond"
  end
  return "amount"
end

local function newSpec(m, subject, dur, rows)
  return {
    title = L[m.label] or m.type, subject = subject, dur = dur, kind = kindOf(m), unit = WS.Live.Unit(m.type),
    rows = rows, lines = WS.settings.reportLines, solo = WS.settings.soloMode and true or false,
    hidden = L.SHARE_PLAYER,
  }
end

-- Rows of a stored fight (our own model: plain values).
function Share:RecordRows(rec, typeKey)
  local rows = {}
  for i, r in ipairs(Snapshot.Rows(rec, typeKey)) do
    rows[i] = { name = shownName(r.name, r.enemy), className = API.ClassName(r.class), value = r.value, me = r.me,
      deathT = r.death and r.death.t }
  end
  return rows
end

-- Rows of a game session (Overall, or a fight that was not saved), only when its numbers are readable.
function Share:SessionRows(stype, typeKey)
  local s = Snapshot.ReadSession(API.SessionByType(stype, API.Type[typeKey]), Secret.read)
  if not s or not s.readable then
    return nil
  end
  local rows = {}
  for i, src in ipairs(s.sources) do
    rows[i] = { name = shownName(src.name, src.enemy or typeKey == "EnemyDamageTaken"), className = API.ClassName(src.class),
      value = src.total, me = src.me, deathT = src.deathTime }
  end
  return rows, s.dur
end

-- "Hogger"; a run: "The Deadmines, This dungeon", "The Deadmines, Whole run" (a past one) or "..., Bosses only".
function Share:Subject(rec)
  local name = rec.encName or L.FIGHT_UNNAMED
  if rec.kind == "virtual" then
    local what = L.SESSION_BOSSES
    if rec.id == "run" then
      what = rec.pastRun and L.SESSION_RUN_WHOLE or WS.Meter:SessionLabel("run")
    end
    return name .. ", " .. what
  end
  return name
end

local function notNow()
  if WS:InCombat() then
    return L.SHARE_AFTER_COMBAT
  end
  if WS.Demo and WS.Demo.active then
    return L.SHARE_DEMO
  end
end

-- A stored fight with one metric ("DamageDone"...): the report spec, or nil and why not.
function Share:FromRecord(rec, metricKey)
  local why = notNow()
  if why then
    return nil, why
  end
  local m = WS.Meter.METRICS[metricKey]
  if not rec or rec.demo or not m then
    return nil, rec and rec.demo and L.SHARE_DEMO or L.SHARE_NOTHING
  end
  local rows = Share:RecordRows(rec, m.type)
  if #rows == 0 then
    return nil, L.SHARE_NOTHING
  end
  return newSpec(m, Share:Subject(rec), rec.dur, rows)
end

-- What a meter window shows right now: the report spec, or nil and why not.
function Share:FromWindow(win)
  local why = notNow()
  if why then
    return nil, why
  end
  local m = WS.Meter.METRICS[win.cfg.metric]
  local view = WS.Live:View(win)
  if not m or not view then
    return nil, L.SHARE_NOTHING
  end
  if view.mode == "record" and view.rec then
    if view.chip == "LIVE" then
      return nil, L.SHARE_AFTER_COMBAT
    end
    return Share:FromRecord(view.rec, win.cfg.metric)
  elseif view.mode == "live" then
    local rows, dur = Share:SessionRows(view.stype, m.type)
    if not rows then -- its amounts are still secret
      return nil, L.SHARE_AFTER_COMBAT
    end
    if #rows == 0 then
      return nil, L.SHARE_NOTHING
    end
    local subject = view.stype == API.SessionType.Overall and L.SESSION_OVERALL or L.SESSION_CURRENT
    return newSpec(m, subject, API.Duration(view.stype) or dur, rows)
  end
  return nil, L.SHARE_NOTHING
end

-- Channels you can write in right now. Copy is always there (Discord, forums...).
function Share:Channels()
  local list = {}
  local g = API.GroupKinds()
  if g.instance then
    list[#list + 1] = { chatType = "INSTANCE_CHAT", label = L.SHARE_INSTANCE }
  end
  if g.raid then
    list[#list + 1] = { chatType = "RAID", label = L.SHARE_RAID }
  end
  if g.home then
    list[#list + 1] = { chatType = "PARTY", label = L.SHARE_PARTY }
  end
  if API.InGuild() then
    list[#list + 1] = { chatType = "GUILD", label = L.SHARE_GUILD }
  end
  list[#list + 1] = { chatType = "SAY", label = L.SHARE_SAY }
  for _, c in ipairs(API.ChatChannels()) do
    list[#list + 1] = { chatType = "CHANNEL", target = c.id, label = c.id .. ". " .. c.name }
  end
  return list
end

-- Sends the report (all lines inside the click: SAY and channels need it). Returns the lines.
function Share:Send(spec, channel)
  local lines = Report.Lines(spec)
  if channel.chatType == "COPY" then
    if WS.CopyBox then
      WS.CopyBox:Open(table.concat(lines, "\n"))
    end
    return lines
  end
  if WS:InCombat() then
    WS:Print(L.SHARE_AFTER_COMBAT) -- the menu was opened before the pull
    return nil
  end
  local sent = 0
  for _, line in ipairs(lines) do
    if not API.SendChat(line, channel.chatType, channel.target) then
      break
    end
    sent = sent + 1
  end
  local inside, kind = API.Instance()
  if WS.Diagnostics and WS.Diagnostics.Note then
    WS.Diagnostics.Note("P12_report", { chatType = channel.chatType, inside = inside, kind = kind,
      lockdown = API.ChatLockdown(), lines = #lines, sent = sent })
  end
  if sent < #lines then
    WS:Print(L.SHARE_FAILED)
  end
  return lines
end

-- The channels (or why not) inside a MenuUtil description. getSpec runs when the menu opens.
function Share:AddChannels(desc, getSpec)
  local ok, spec, why = pcall(getSpec)
  if not ok then
    WS:ReportError("Share", spec)
    spec, why = nil, L.SHARE_NOTHING
  end
  if not spec then
    local note = desc:CreateButton(why or L.SHARE_NOTHING, function() end)
    if note and note.SetEnabled then
      note:SetEnabled(false)
    end
    return
  end
  for _, channel in ipairs(Share:Channels()) do
    desc:CreateButton(channel.label, function()
      WS.SafeCall("share", Share.Send, Share, spec, channel)
    end)
  end
  if desc.CreateDivider then
    desc:CreateDivider()
  end
  desc:CreateButton(L.SHARE_COPY, function()
    WS.SafeCall("share copy", Share.Send, Share, spec, { chatType = "COPY" })
  end)
end

-- "Share in chat >" in an existing menu (the meter's).
function Share:AddMenu(root, getSpec)
  local menu = root:CreateButton(L.SHARE_MENU)
  Share:AddChannels(menu, getSpec)
  return menu
end

-- A menu of its own, under a button (the chronicle's "Share").
function Share:OpenMenu(owner, getSpec)
  if MenuUtil and MenuUtil.CreateContextMenu then
    MenuUtil.CreateContextMenu(owner, function(_, root)
      WS.SafeCall("share menu", function()
        root:CreateTitle(L.SHARE_MENU)
        Share:AddChannels(root, getSpec)
      end)
    end)
  end
end
