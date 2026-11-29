# DPS Chronicle — damage & healing meter for WoW: Forever

**Not just who did the most: why, and how to do better.**

In WoW: Forever the combat log is closed to addons, and during combat the game hides exact numbers. Every meter, DPS Chronicle included, shows the game's own damage meter data. DPS Chronicle builds on it in three ways:

- **It tells you which data is exact.** A small chip shows LIVE, EXACT or FINAL. When a fight closes, the numbers are "inked" and sealed.
- **It explains each boss fight.** A short chronicle covers how you died, how much health the boss had left, the avoidable damage you took and whether you beat your record.
- **It stays out of your way.** Alone, you only see a small pill instead of the meter. Fold the meter with its "-" button at any time. It writes in chat only when you click "Share in chat".

**Download:** [CurseForge](https://www.curseforge.com/wow/addons/dps-chronicle-damage-healing-meter) (beta, WoW: Forever only).

In dungeons and raids it adds up the whole run (bosses and trash) or just its bosses, shows each boss on its own, and keeps your previous runs. It also has a full fight history, a breakdown of your spells, a tank threat strip, three themes (Obsidian, Rock, High contrast) and a one-minute guide.

**Share in chat:** the meter's menu (and the chronicle's Share button) sends what the meter shows to your party, raid, instance, guild, say or a chat channel, or copies it for Discord. Only when you click, never in combat, never a hidden value.

## Commands
`/dps` shows or hides the meter. `/dpsc` and `/dpschronicle` do the same, in case another addon also uses `/dps`. Other commands:

| Command | What it does |
|---|---|
| `/dps guide` | Opens the quick guide |
| `/dps history` | Opens the full fight history |
| `/dps chronicle` | Opens the last chronicle |
| `/dps demo` | Plays a simulated fight |
| `/dps settings` | Opens the settings |
| `/dps unlock` | Locks or unlocks the windows |
| `/dps show`, `/dps hide` | Shows or hides the meter |
| `/dps test` | Runs the diagnostics |
| `/dps perf` | Shows performance numbers |

## What it cannot measure (and why)
The game does not give addons hits, crits, misses, overhealing, aura uptime or in-combat timelines. DPS Chronicle never makes them up.

## Development
- Design spec: `docs/PROMPT_MAESTRO.md`.
- Tests: `uv run --with lupa python tests/run.py`. Benchmark: `tests/bench.py`.
- Install for development: `python tools/install.py`. Package for CurseForge: `python tools/package.py`.
- Logo: `art/logo/` (Blender scene + finish). See the header of `art/logo/finish.py`.
