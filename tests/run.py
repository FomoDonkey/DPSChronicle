"""DPS Chronicle offline checks (docs/PROMPT_MAESTRO.md §12).

Runs every check in real Lua 5.1 (WoW's version) via lupa:
  1. syntax of every .lua file and a TOC that lists existing files only;
  2. logic specs (pure modules);
  3. full-addon scenarios against a simulated WoW: Forever client with POISONED secrets (tests/wow_mock.lua);
  4. no leaked globals; no error recorded by the addon's own error handler;
  5. every text key exists in every language; texts use Latin-1 only (symbols are icons, §6.5);
  6. secret-firewall lint (§10.3);
  7. the game's xpcall (passes arguments) and plain Lua 5.1's (does not), both paths.

Usage (no install needed):  uv run --with lupa python tests/run.py
This does NOT prove anything works in the real client: see the in-game probes (/dps test) in the PROMPT.
"""
import os
import re
import sys

try:
    import lupa.lua51 as lua51
except ImportError:
    print("lupa is missing. Run: uv run --with lupa python tests/run.py")
    sys.exit(2)

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ADDON = "DPSChronicle"
LANGS = ["enUS", "esES"]


def read(path):
    with open(os.path.join(ROOT, path), encoding="utf-8") as f:
        return f.read()


def toc_files():
    files = []
    for line in read(ADDON + ".toc").splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            files.append(line.replace("\\", "/"))
    return files


def all_lua():
    out = []
    for base, dirs, names in os.walk(ROOT):
        dirs[:] = [d for d in dirs if not d.startswith(".") and d not in ("dist", "research", "docs")]
        for n in names:
            if n.endswith(".lua"):
                out.append(os.path.relpath(os.path.join(base, n), ROOT).replace("\\", "/"))
    return sorted(out)


failures = []
passed = 0


def check(name, ok, detail=""):
    global passed
    if ok:
        passed += 1
    else:
        failures.append(f"{name}: {detail}")


# 1. Syntax ---------------------------------------------------------------------------------------------------------
def syntax():
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    compile_ = lua.eval("function(src, name) local f, err = loadstring(src, '@' .. name); return err end")
    for path in all_lua():
        err = compile_(read(path), path)
        check("syntax " + path, err is None, err)
    for path in toc_files():
        check("toc lists existing file " + path, os.path.exists(os.path.join(ROOT, path)), "missing")


# 2-4. Runtime with the simulated client -------------------------------------------------------------------------------
HARNESS = r"""
local results = {}
function test(name, fn)
  local ok, err = xpcall(fn, function(e) return tostring(e) .. "\n" .. debug.traceback() end)
  table.insert(results, { name = name, ok = ok, err = err })
end
function eq(a, b, msg)
  if a ~= b then error((msg or "values differ") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end
function ok(v, msg) if not v then error(msg or "expected true", 2) end end
function near(a, b, tol, msg) if math.abs(a - b) > (tol or 1e-6) then error((msg or "not near") .. ": " .. tostring(a) .. " vs " .. tostring(b), 2) end end
function contains(text, part) return type(text) == "string" and text:find(part, 1, true) ~= nil end
function RESULTS() return results end
"""

GAME_XPCALL = """local real = xpcall
function xpcall(f, handler, ...)
  local n, args = select('#', ...), { ... }
  if n == 0 then return real(f, handler) end
  return real(function() return f(unpack(args, 1, n)) end, handler)
end"""


def runtime(prepare=""):
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    lua.execute(HARNESS)
    lua.execute(read("tests/wow_mock.lua"))
    if prepare:
        lua.execute(prepare)
    lua.execute("BEFORE_GLOBALS = {}; for k in pairs(_G) do BEFORE_GLOBALS[k] = true end")
    lua.execute("NS = {}")
    runner = lua.eval("function(src, name) local f = assert(loadstring(src, '@' .. name)); f('" + ADDON + "', NS) end")
    for path in toc_files():
        if path.endswith(".lua"):
            runner(read(path), path)
    lua.execute("SIM.Fire('ADDON_LOADED', '" + ADDON + "')")
    lua.execute("SIM.Fire('PLAYER_LOGIN'); SIM.Fire('PLAYER_ENTERING_WORLD', true, false); SIM.RunTimers()")
    return lua


ALLOWED_GLOBALS = {"SLASH_DPSCHRONICLE1", "SLASH_DPSCHRONICLE2", "SLASH_DPSCHRONICLE3", "NS", "BEFORE_GLOBALS"}


def run_spec(spec_path, prepare="", label=None):
    label = label or os.path.basename(spec_path)
    try:
        lua = runtime(prepare)
        lua.execute(read(spec_path))
    except Exception as e:  # a crash while loading is a failure, not a test runner error
        check(f"{label} · loads", False, str(e)[:2000])
        return
    for r in lua.eval("RESULTS()").values():
        check(f"{label} · {r.name}", r.ok, r.err)
    errs = lua.eval("DPSChronicleDB and DPSChronicleDB.errors or {}")
    texts = [e.text for e in errs.values()]
    check(f"{label} · no internal errors", not texts, "; ".join(texts)[:3000])
    leaked = lua.eval("""(function()
      local out = {}
      for k in pairs(_G) do
        local s = tostring(k)
        if not BEFORE_GLOBALS[k] and not s:find('^DPSChronicle') and not s:find('^BINDING_') then out[#out + 1] = s end
      end
      return table.concat(out, ',')
    end)()""")
    leaked = ",".join(g for g in leaked.split(",") if g and g not in ALLOWED_GLOBALS)
    check(f"{label} · no leaked globals", leaked == "", leaked)


# 5. Locales --------------------------------------------------------------------------------------------------------------
def locales():
    key_re = re.compile(r'^L\.(\w+) = ', re.M)
    val_re = re.compile(r'^L\.\w+ = "(.*)"\s*$', re.M)
    langs = {}
    for code in LANGS:
        text = read(f"Locales/{code}.lua")
        langs[code] = set(key_re.findall(text))
        for value in val_re.findall(text):
            bad = [c for c in value if ord(c) > 0xFF]
            check(f"locale {code} Latin-1 only", not bad, f"{value[:40]!r} has {bad}")
    base = langs["enUS"]
    for code, keys in langs.items():
        check(f"locale {code} complete", not (base - keys), "missing " + ", ".join(sorted(base - keys)))
        check(f"locale {code} has no unknown keys", not (keys - base), "extra " + ", ".join(sorted(keys - base)))
    used = set()
    for path in all_lua():
        if path.startswith("Locales/") or path.startswith("tests/"):
            continue
        src = re.sub(r"--[^\n]*", "", read(path))
        used |= set(re.findall(r'\bL\.([A-Z][A-Z0-9_]+)\b', src))
    for k in sorted(used):
        check(f"key {k} exists", k in base, "not in enUS")


# 6. Secret-firewall lint (§10.3) -------------------------------------------------------------------------------------------
SECRET_FIELDS = r"\.(totalAmount|amountPerSecond|maxAmount|isAvoidable|isDeadly|deathTimeSeconds|sourceGUID|overkillAmount|sourceCreatureID|creatureName|isPet|isMob|unitName|classFilename|isLocalPlayer|spellID)\b"
SAFE_ON_LINE = ("read(", "num(", "Secret.is(", "issecretvalue(", ":SetLive", "Sink.", "-- lint-ok")


def lint():
    sink_callers = {"Modules/Live.lua", "Modules/Threat.lua"}
    for path in all_lua():
        if path.startswith("tests/") or path.startswith("Locales/"):
            continue
        src = read(path)
        lines = src.splitlines()
        # (a) SetLive* only called from the sink callers (and defined in the sink)
        if path not in sink_callers and path != "UI/SecretSink.lua":
            for i, line in enumerate(lines, 1):
                code = line.split("--")[0]
                if re.search(r":SetLive\w*\(", code):
                    check(f"lint {path}:{i} SetLive* outside Live/Threat", False, line.strip())
        # (b) raw API fields that can be secret: only through Secret.read/num/is or a sink call (Modules/ and Core/State)
        if path.startswith("Modules/") or path in ("Core/State.lua",):
            for i, line in enumerate(lines, 1):
                code = line.split("--")[0]
                if re.search(SECRET_FIELDS, code) and not any(tok in line for tok in SAFE_ON_LINE):
                    check(f"lint {path}:{i} raw secret-capable field", False, line.strip())
        # (c) GameTooltip never receives live data: no GameTooltip in Live/Threat/SecretSink
        if path in sink_callers or path == "UI/SecretSink.lua":
            check(f"lint {path} no GameTooltip", "GameTooltip" not in re.sub(r"--[^\n]*", "", src), "uses GameTooltip")
    check("lint ran", True)


def main():
    syntax()
    specs = sorted(f for f in os.listdir(os.path.join(ROOT, "tests", "specs")) if f.endswith(".lua"))
    for spec in specs:
        run_spec(f"tests/specs/{spec}")
    # the game's xpcall passes extra arguments (plain Lua 5.1 does not): the scenarios again through that path
    for spec in [s for s in specs if s.startswith("scenario")]:
        run_spec(f"tests/specs/{spec}", GAME_XPCALL, label=spec + " (game xpcall)")
    locales()
    lint()
    print(f"{passed} checks passed, {len(failures)} failed")
    for f in failures:
        print("FAIL", f)
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
