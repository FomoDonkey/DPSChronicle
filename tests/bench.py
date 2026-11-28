"""DPS Chronicle performance and memory benchmark (docs/PROMPT_MAESTRO.md §9.5-9.6), offline in Lua 5.1 (lupa).

  uv run --with lupa python tests/bench.py

Measures, against the simulated client:
  1. Cost of one meter refresh (addon side = total minus the simulated API read), live (secret) and settled,
     with 5 and 40 sources, and the garbage created per refresh (KB, with the collector stopped).
  2. Memory after a long session: 300 fights through the real state machine and capture (in-memory tables).
  3. Size of DPSChronicleDB once written like SavedVariables (450 stored fights).
Lupa timings are not the game's, but they compare versions fairly (same machine, same mock).
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import run as harness  # noqa: E402  (reuses the runtime loader; running it as a module does not run the checks)

BENCH = r"""
local WS = NS
local function mksources(s, n)
  for i = 1, n do
    SIM.SetSource(s, "DamageDone", { name = "Player " .. i .. " Surname", guid = "Player-1-" .. i, class = (i % 2 == 0) and "MAGE" or "ROGUE",
      me = (i == 3), total = 100000 - i * 900, aps = (100000 - i * 900) / 60,
      spells = { { id = 133, total = 50000 }, { id = 116, total = 30000 }, { id = 2136, total = 20000 } } })
    SIM.SetSource(s, "HealingDone", { name = "Player " .. i .. " Surname", guid = "Player-1-" .. i, class = "PRIEST", total = 5000 + i })
  end
end

local function measure(label, n, live, rows)
  local win = WS.Meter.windows[1]
  win.cfg.rows = rows
  WS.Meter:ApplyLayout(win)
  WS.Meter.forceShown = true
  WS.Meter:UpdateVisibility()
  local s = SIM.NewSession("Bench " .. label)
  mksources(s, n)
  if live then SIM.EnterCombat() end
  SIM.Update(s)
  WS.Live:Refresh()
  local N = 1000
  -- Freeze the API: every read returns the same pre-built (secret, if live) session, so the loop measures ONLY the
  -- addon's own work and garbage (the simulated API's cost is not the game's and varied a lot between runs).
  local realGet = C_DamageMeter.GetCombatSessionFromType
  local frozen = {}
  C_DamageMeter.GetCombatSessionFromType = function(st, mt)
    local k = st .. ":" .. mt
    frozen[k] = frozen[k] or realGet(st, mt)
    return frozen[k]
  end
  WS.Live:Refresh()
  collectgarbage("collect")
  collectgarbage("stop")
  local m0 = collectgarbage("count")
  local t1 = os.clock()
  for _ = 1, N do
    WS.Live:Refresh()
  end
  local addon = (os.clock() - t1) / N * 1000
  local kb = (collectgarbage("count") - m0) / N
  collectgarbage("restart")
  C_DamageMeter.GetCombatSessionFromType = realGet
  if live then SIM.LeaveCombat(); SIM.CloseSession(s); SIM.Advance(8) end
  return string.format("%-30s addon %.3f ms/refresh | addon garbage %.2f KB/refresh", label, addon, kb)
end

function BENCH_REFRESH()
  local out = {}
  out[#out + 1] = measure("live, 5 sources, 5 rows", 5, true, 5)
  out[#out + 1] = measure("live, 40 sources, 5 rows", 40, true, 5)
  out[#out + 1] = measure("live, 40 sources, 25 rows", 40, true, 25)
  -- settled: the window shows the stored record of the last fight
  local win = WS.Meter.windows[1]
  win.cfg.rows = 5
  WS.Meter:ApplyLayout(win)
  WS.Live:Refresh()
  local N = 300
  collectgarbage("collect"); collectgarbage("stop")
  local m0, t1 = collectgarbage("count"), os.clock()
  for _ = 1, N do WS.Live:Refresh() end
  out[#out + 1] = string.format("%-34s total %.3f ms | garbage %.2f KB/refresh", "settled (record), 40 sources",
    (os.clock() - t1) / N * 1000, (collectgarbage("count") - m0) / N)
  collectgarbage("restart")
  return table.concat(out, "\n")
end

function BENCH_LONG_SESSION(fights)
  WS.Meter.forceShown = false
  collectgarbage("collect")
  local before = collectgarbage("count")
  for f = 1, fights do
    SIM.EnterCombat()
    local s = SIM.NewSession("Mob " .. (f % 37))
    mksources(s, 5)
    for _ = 1, 6 do SIM.Update(s); SIM.Advance(0.5) end
    SIM.LeaveCombat()
    SIM.CloseSession(s)
    SIM.Advance(6)
    -- the game keeps only recent sessions: drop old ones like the server does
    if #SIM.meter.order > 30 then
      local old = table.remove(SIM.meter.order, 1)
      SIM.meter.sessions[old] = nil
    end
  end
  collectgarbage("collect")
  local after = collectgarbage("count")
  local nSessions, nJobs = 0, 0
  for _ in pairs(WS.State.sessions) do nSessions = nSessions + 1 end
  for _ in pairs(WS.Capture.jobs) do nJobs = nJobs + 1 end
  return string.format("%d fights: Lua memory +%.0f KB | State.sessions=%d | Capture.jobs=%d | State.fights=%d | stored=%d | trace=%d",
    fights, after - before, nSessions, nJobs, #WS.State.fights, #DPSChronicleDB.fights, #(DPSChronicleDB.trace or {}))
end

-- SavedVariables-like serializer (one entry per line, like the game writes it)
local function ser(v, out, ind)
  local t = type(v)
  if t == "table" then
    out[#out + 1] = "{\n"
    for k, x in pairs(v) do
      out[#out + 1] = ind .. "  [" .. (type(k) == "string" and string.format("%q", k) or tostring(k)) .. "] = "
      ser(x, out, ind .. "  ")
      out[#out + 1] = ",\n"
    end
    out[#out + 1] = ind .. "}"
  elseif t == "string" then
    out[#out + 1] = string.format("%q", v)
  else
    out[#out + 1] = tostring(v)
  end
end

function BENCH_SV_SIZE()
  local out = {}
  ser(DPSChronicleDB, out, "")
  local text = table.concat(out)
  local fights = {}
  ser(DPSChronicleDB.fights, fights, "")
  return string.format("DPSChronicleDB: %.0f KB (fights %.0f KB, %d fights)", #text / 1024, #table.concat(fights) / 1024,
    #DPSChronicleDB.fights)
end
"""


def main():
    lua = harness.runtime()
    lua.execute(BENCH)
    print("== 1. Refresh cost and garbage")
    print(lua.eval("BENCH_REFRESH()"))
    print("== 2. Long session (in-memory growth)")
    print(lua.eval("BENCH_LONG_SESSION(300)"))
    print("== 3. SavedVariables size")
    print(lua.eval("BENCH_SV_SIZE()"))
    print(lua.eval("BENCH_LONG_SESSION(200)"))
    print(lua.eval("BENCH_SV_SIZE()"))


if __name__ == "__main__":
    main()
