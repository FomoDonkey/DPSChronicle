# Changelog

## 0.3.2 (2026-11-29) — choose a boss, or a dungeon you already finished
After a real Gnomeregan run: "This dungeon" and "Bosses only" were there, but you could not choose much more.
- **Session is now a submenu** of the meter's menu: it opens when you point at it. It used to be a button that opened a second menu, and the session name in the header hides when the window is narrow. Metric works the same way now.
- **New: "Bosses of this dungeon"** (or "of this raid"): each boss on its own, with its numbers and its name in the header. "Bosses only" still adds them all up.
- **New: "Previous dungeons and raids"**: every finished run (the 10 latest), with "Whole run", "Bosses only" and each of its bosses. They are rebuilt from your history, so runs played with 0.3.0 show up too. A run ends when you go to another dungeon or difficulty, after 30 minutes without a fight there, or when a boss you already killed is pulled again (the instance was reset).
- Sharing a previous run in chat says which one ("The Deadmines, Whole run").

## 0.3.1 (2026-11-29) — share in chat
**New: "Share in chat".** The meter's menu has a new entry: it sends what the window shows (its metric, its fight or run, "Only me" and first names included) to the chat you pick:
- party, raid, instance (dungeon finder), guild, say, or any chat channel you joined ("1. General");
- or **Copy (Discord...)**, which gives you the text to paste anywhere.

The chronicle has a **Share** button too: the fight's damage, or its healing if you healed it.

- The first line always starts with **DPS Chronicle**, then the metric, the fight and its length. The top 5 players follow ("1. Ana 84.3K (1.20K DPS, 45%)"), and your own row if you are lower. Change how many in Settings > More options > "Players when sharing in chat" (3 to 10).
- **Only when you click.** Nothing is ever posted by itself, and never in combat: until the numbers are settled, the menu says you can share once the fight is over. The demo is never shared.
- **No hidden values.** A name the game keeps hidden goes as "Player 2 (Priest)".
- Lines are plain text of at most 255 bytes, so the game never refuses them. If it does anyway, the addon tells you and Copy still gives you the text.

## 0.3.0 (2026-11-28) — whole dungeon runs, and a full review before release
**New: "This dungeon" / "This raid".** The session menu now adds up the whole run: bosses and trash. "Bosses only" adds up the bosses of the run. Both show your spell breakdown and the damage to enemies.
- A run survives a /reload and a run back from the graveyard. A new run starts by itself in another instance or difficulty, after 30 minutes outside, or when you pull again a boss you already killed (the instance was reset).
- Before, "Bosses only" lived in memory only, and a /reload inside forgot the bosses already killed. Two runs of the same dungeon were added together, and its breakdown and enemy list were empty.

**Fixed: the addon never knew which dungeon you were in.** The layer that talks to the game passed on only five values, and the instance ID is the eighth. No fight knew its dungeon, so "Bosses only" never started again in another dungeon, and the chronicle could not show the dungeon's art.

**Fixed: fights captured twice, and one way to lose a fight.**
- After a /reload, a zone change or a cleared history, the game's kept sessions were captured again as new fights. They were labeled by where you stood at that moment, so quest mobs you did not keep came back as dungeon trash.
- The addon now remembers, with your character, which sessions it already dealt with.
- If you pulled again while the previous fight was still unreadable, that fight could be lost. Not any more.

**Fixed in what the chronicle says:**
- "Attempt N" counts the wipes since the last kill in this run, and survives a /reload. It used to count kills too and never start again.
- A healer's kill no longer says "First victory here" every time.
- "More than anyone" is said only when nobody did as many of that one thing (interrupts or dispels).
- A fight split into two game sessions lists each enemy once.

**Fixed in the meter:**
- **"Only me"** shows your real share and the group's total; it read 100%.
- **Deaths** no longer keep the previous metric's numbers.
- **Stale or blank texts** after switching views are gone.
- **The record "ghost"** no longer shows in Overall or freezes after changing metric.
- **Enemies keep their full names in live views.**
- **Overall:** another player's row explains what can be opened, instead of queuing a breakdown that never came.
- **Your own breakdown in Overall** shows Overall, not the current fight.
- **The live tooltip** no longer cuts its text or opens off-screen.
- **The footer** no longer cuts "+ current fight".
- **Elite stars** no longer cover the end of names.
- **One lock for every window.**
- **/dps, /dps show and a click in the history** now show a folded meter.
- **"In combat" visibility** hides the meter as soon as the fight is sealed.
- **Text size and theme apply at once to every panel**, not only to the meter's rows.
- **"Damage to enemies"** switches to the short title instead of being cut.

**Fixed in the panels:**
- **The guide's demo** never becomes "your last chronicle".
- **Nothing opens in combat**, and the demo stops when combat starts.
- **Chronicle tips** use two lines and show in full when clicked, and the card grows to hold them.
- **Escape on the chronicle** leaves its seal.
- **A chronicle that arrives in combat** is never lost.
- **"/dps chronicle" after a /reload** opens your last boss or notable fight, not the latest trash.
- **Clearing the history** forgets the chronicle.
- **"Tips in the chronicle" now works.** "Rank medals" was never drawn, so the option is gone.
- **"/dps help"** lists the commands.
- **The welcome card** starts again at the roles, closes with Escape, and "I lead groups" adds the second window at once.
- **The confirm dialog** grows to hold its text.
- **History and Welcome** open above the game's settings panel.

**Tests:** 1172 checks, run in an offline copy of the game's API. Every fix was undone on purpose, one at a time, to check that a test catches it. Three independent reviewers read the whole addon first.

## 0.2.9 (2026-11-28) — "Damage to enemies" and notes that are no longer cut
- **Clicking an enemy in "Damage to enemies" no longer opens an empty breakdown.** Only each enemy's total damage is kept, so there are no spells to show. The panel opened anyway and spoke of "this player". The enemy's tooltip now says why there is no breakdown, and no longer offers a click.
- **Enemies keep their full name** with "First names only" on: "Cazador Roca Negra", not "Cazador". The option is for players.
- **The breakdown's note for a player with no saved spells is shown whole**, on several lines. The fix in 0.2.8 turned on word wrap, but every label is limited to one line, so it was still cut with "...". The panel also grows to hold a long note. The same limit is lifted for the guide's notes and the welcome texts.
- The test simulator now counts lines like the client (word wrap, maximum lines, cut text), and the game's tooltip remembers its lines, so all of this is checked offline.

## 0.2.8 (2026-11-28) — fixes from the second batch of screenshots
- **The meter's title no longer stays cut ("Da...").** The game's text width is bounded by the width a label already has. Once cut, the title kept measuring as cut and never grew back. The header now measures the full text (GetUnboundedStringWidth, or an unbounded label).
- **Other players' breakdown in a saved open-world fight (an elite) shows their top spells.** It was empty, because only your spells were kept for world fights. Trash and PvP fights still keep only yours.
- **The breakdown's message wraps and tells the truth.** When no spells were saved for a player it says so; before, it was cut ("...5 hechizos principal...") and promised spells that were not there.
- **An empty history tab says "No fights in this tab"**, instead of claiming the whole history is empty.
- **The pill and "previous fight" skip 0-second sessions.** The game opens one when a mob just touches you, and the pill showed "- DPS".
- The test simulator measures text like the client (bounded and unbounded). Before, an unknown method silently did nothing, so the bug could not be reproduced offline.

## 0.2.7 (2026-11-28) — moving and resizing, and no fights captured twice
- **Resizing works smoothly:**
  - The rows follow the corner while you drag it.
  - Nothing snaps the window back in the middle of the drag.
  - Releasing the mouse anywhere ends the resize. Before, it had to be released over the 14 px grip, or the window could jump back to its old size.
  - With the threat strip shown, the window no longer grows past where you left the corner.
- **Windows keep their header where you put them.** They are anchored by their top-left corner, so changing the number of rows or showing the threat strip no longer moves the header.
- **The game no longer remembers our windows' positions by itself** (layout-local.txt). It had saved its own positions for the chronicle and the guide, which fought the addon's.
- **No fight is captured twice.** The game can send a "reset" without clearing its sessions; the addon then re-captured all 30 of them as new, classified by where you stood at that moment. In a dungeon, they would have been saved again as dungeon trash. Now every new epoch ignores the sessions the game still keeps, the same as at login.
- **Saved open-world fights (elites, dummies) keep their enemy list**, so "Damage to enemies" shows them in the history too.

## 0.2.6 (2026-11-28) — visual fixes from the in-game screenshots
- **The meter's header is laid out from the real text widths**, not from a guess per letter. Space goes by priority:
  1. the menu and fold buttons;
  2. the metric title;
  3. the state chip: its icon, then its word;
  4. the timer;
  5. the chronicle seal;
  6. the session, cut with "..." if needed.

  If the full title ("Damage done") leaves no room, the short one ("Damage") is used first. Fixed from the screenshots:
  - "Combates anteriores" ran over the timer and the chip.
  - The chip lost its word ("FINAL") in a normal 240 px window.
  - The timer is sized to its text: "0:19" no longer reserves room for "16:23".
- The footer's right number ("37 DPS") no longer touches the resize grip.
- The pill: the number sits next to "DPS" (it floated at the left with a wide gap). The pill is a little wider, so the chronicle and death badges never cover "DPS".

## 0.2.5 (2026-11-28) — a visible menu button
- **The window menu has its own button:** three gold lines at the top right of the meter. Before, it opened only with a right-click, which most players would never find. Right-click still works.
  - Until you use it once, the button glows softly (a static glow with "Reduce motion").
  - Its tooltip lists what is inside: metric, session, theme, history, guide, lock, settings.
- The fold button "-" moves just left of it.
- On very narrow windows, a long state word in the chip shows as its icon only, so it never runs into the title.
- The quick guide (page 2) points to the new button.

## 0.2.4 (2026-11-28) — clear history
- **Clear history**, to start from zero: `/dps borrar` (or `/dps wipe`), or Options > AddOns > DPS Chronicle > "Clear history". It asks first and says how many fights will go. It deletes your saved fights, runs and personal records; settings, window positions and the guide stay.

## 0.2.3 (2026-11-28) — history tabs: solo, party, raid, PvP
- **The history has tabs: All, Solo, Party, Raid and PvP.** Each one shows its count, and "Bosses only" combines with any of them (for example, raid bosses only).
  - Every fight now notes who you fought with when it starts: alone, in a group of up to 5, or in a raid. Battlegrounds and arenas go to PvP.
  - Fights saved before this version are classified by how many players appear in them.
- The history panel is a little wider and taller, to fit the tabs.

## 0.2.2 (2026-11-28) — a history without quest mobs
- **What the history keeps.** Dungeons, raids (trash and bosses), battlegrounds and arenas are always kept. In the open world, by default only training dummies, elites, rares and world bosses are kept, so quest mobs no longer fill the history or push out your dungeons and battlegrounds.
  - Any fight still shows in the meter and the pill until the next one; it just is not written to the history.
  - New setting under Options > AddOns > DPS Chronicle > More options: "Open-world fights in the history": dummies, elites and rares / none / all.
  - The enemy list arrives after the fight is first saved, so a world fight is decided again when it is complete (an elite is kept even if that list comes late). If the game gives no enemy list, an elite or rare target during the fight is enough.
- Training dummies are recognised by name ("Training Dummy", "Muñeco de entrenamiento") without `string.lower`, which depends on the system locale and broke the "ñ".

## 0.2.1 (2026-11-28) — live in combat, and no more lost fights
Found in the real client's trace (solo, a few wolves) and confirmed in the older saved data: 45 of 195 fights had been lost.
- **The game only says "Activating" when combat starts, never "Active".** Before, the addon waited for "Active", so it believed the data was readable all combat long. That caused four problems:
  - The chip said EXACT instead of LIVE.
  - Sessions closed in the middle of the fight.
  - Captures failed and gave up after 20 s, so the fight was "not saved".
  - The pill lost your live number mid-fight.

  Now "Activating" means: read one last time, then wait until combat ends.
- **A fight given up too early is recovered** when the game later lets its session be read.
- **Separate pulls of mobs with the same name are separate fights.** Sessions are joined only if the game split one fight in two, inside the same combat (Mor'Ladim). Before, three wolves killed in a row became one fight.
- The test simulator now behaves like the real client ("Activating", never "Active"). That gap is what let this through. New tests come from the real trace and are mutation-tested.

## 0.2.0 (2026-11-28) — new name: DPS Chronicle
- **Warscribe is now DPS Chronicle.** The new name says what it is, so players find it by searching "dps", "damage meter" or "healing meter".
  - Commands: `/dps`, plus `/dpsc` and `/dpschronicle` in case another addon also uses `/dps`.
  - Folder: `DPSChronicle`. The old `Warscribe` folder must be removed; with both, the game would load two meters.
  - The saved data starts fresh under the new name. The old `Warscribe.lua` file is left untouched.
- **New logo:** an open tome whose ink is a damage meter, glowing bars that rise off the page while a golden quill writes the longest one, sealed with the addon's star. Painted in the Obsidian theme's colours; it is also the icon in the AddOns list.
- The addon's notes now say "DPS, damage & healing meter", so the in-game AddOns list describes it too.
- Fixed: the key bindings header was declared on every binding, and the game logged "loaded more than once" (seen in the real client's FrameXML.log).
- Safer spell breakdown: spells are split by attacker only for damage taken. For damage or healing done, the "other unit" field is not verified in the real client and could have listed your spells once per target.

## 0.1.6 (2026-11-28) — performance, memory and security audit
Measured offline with `tests/bench.py` and the same simulated client for both versions (40 players, 25 rows, values secret as in combat).
- **Lighter in combat.** The meter now only rewrites what changed: texts, positions, colours, the header and the record view are cached.
  - Garbage created by the addon's own code per refresh: **100 KB → 1.3 KB**. With 5 rows: 30 KB → 10 KB in total.
  - Time per refresh: about **2x less** live (0.54 → 0.24 ms with 5 rows, 2.6 → 1.2 ms with 25), measured back to back on the same machine.
  - The settled view (a stored fight) is about 5x cheaper and creates no garbage (48 KB → 0.9 KB).
- **No more memory growth in long sessions.** Sessions and capture data of fights that left memory were never freed: 300 fights used +12.8 MB. Now memory stays flat at 20 fights.
- **Smaller saved file.** 300 fights take 635 KB instead of 912 KB. Stored fights no longer keep per-second tables, GUID copies or a sort order, which are computed on demand.
- **Fixes found by the audit:**
  - The attempt number counted rebuilds: a second wipe could show "Attempt 8". Each new session also rebuilt every fight in memory, which could land on the pull frame. Now only the session's own fight is rebuilt.
  - Fights are no longer lost in long chains. Before, 25 sessions in one combat (a battleground or a chain pull) stored only 20 fights.
  - The Attackers tab keeps each attacker apart. Before, the same spell from two enemies was merged and shown as "Unknown".
  - PvP fights are slimmed like trash, and they no longer take boss history slots.
  - The tank threat strip no longer creates frames or resizes the window in combat. Its space is reserved out of combat, when you tank in a group.
  - Removing and adding a second window reuses its frame instead of leaking one.
  - Your casts are kept in a ring buffer: no table per cast. The quiet-time median is computed only when it changes, and a capture that fails waits 1 s before retrying instead of retrying 20 times a second.
- **Robust against a damaged SavedVariables file.** These are now repaired at load instead of breaking features:
  - records;
  - stored fights and their rows;
  - window positions with an invalid anchor (one stopped the meter from setting up);
  - the "seen sessions" set.
  
  If the records or tips fail, the fight is still stored.
- **Security and privacy:**
  - Fields documented as never secret (class, "is you", spell ID) are read defensively, and the secret-firewall lint now covers them.
  - The guide no longer closes Blizzard's settings panel from addon code, which could spread taint. It opens on top of the panel instead.
  - The remote-deploy tool validates its target and path, and deletes its temporary files.
  - No personal names or character IDs are left in the addon's files.
- 879 offline checks. New audit scenarios are mutation-tested: each old bug, put back, makes a test fail.

## 0.1.5 (2026-11-28) — folding by hand
- **New "-" button in the meter's header** folds the meter into the pill anywhere: alone, in a group or in an instance. Click the pill to unfold it. The state is remembered between sessions, and an elite target never unfolds a meter you folded.
- **Reopening a folded chronicle.** It leaves a seal in the meter's header and on the pill; click either seal to open it again.
- **The guide explains both** (page 4: the chronicle's seal; page 5: "Folding the meter").

## 0.1.4 (2026-11-28) — quick guide, full history, fixes from the first screenshots
- **Quick guide for every user.** Six short pages, with a pulsing gold spotlight on what each page explains: the meter, the rows, the state chip, the chronicle and the pill.
  - It shows once after the welcome, and once to existing users.
  - Open it again with `/dps guide`, right-click > Quick guide, or Settings.
  - Clicking the state chip now opens the page about states instead of printing to chat.
- **Full history.** A scrolling panel (`/dps history`, right-click > History) with time or date, kind, name, duration, your DPS/HPS and result. It has a "Bosses only" filter, and a click shows that fight in the meter. It always draws 14 rows, so 15 or 300 fights look the same. The "Past fights" submenu now shows only the last 12 with time and a boss mark, plus "Full history...".
- **Fixes from the real-client screenshots:**
  - Values below 1,000 are whole numbers: "993.78" is gone, and live per-second values too.
  - Names whose first word has 2 letters ("La Sombra", "El Peregrino") keep the surname, instead of showing "La".
  - The demo uses realistic Forever numbers (412 DPS, matching its record tip) and real spell icons.
  - The wax seal has a gold star instead of a diagonal line, which read as a "no entry" sign.
  - Close buttons are the game's red X (they used to show "...").
  - The breakdown fits its content.
  - The header timer is no longer cut ("16:2..."). The chip is wider, and hidden when there is no state.

## 0.1.3 (2026-11-28) — windows move comfortably
- **Drag from anywhere.** The meter moves from any part: header, metric and session labels, chip, rows and footer. A plain click still opens the menu or the breakdown, and the click that ends a drag is ignored.
- **8 px magnet.** Windows snap to the screen edges and to the other DPS Chronicle windows (meter, chronicle, pill, breakdown, dialogs).
- **More movable windows.** The chronicle, the pill, the welcome card, the confirmation and the copy box all move. The chronicle reopens where you left it, and releasing the pill after moving it no longer toggles the meter.
- **Lock and resize.** The lock is remembered between sessions. The resize grip is bigger, lights up on hover and has size limits (160 to 600 px wide).

## 0.1.2 (2026-11-28) — new look: no more flat grey
- **Obsidian is the new default theme**, chosen by the author over a real screenshot from 4 options. It is a deep warm black gradient with a warm light from the top, a thin gold inner edge and a light line under the top.
- **Obsidian on rock**: the same look on the game's own dark rock texture (`UI-Background-Rock`, darkened). It falls back to obsidian if the client does not have the texture.
- **Switching themes:** right-click the meter > Theme, or Settings. Every panel (meter, chronicle, breakdown, pill, tooltip, dialogs) re-styles at once. High contrast stays for accessibility.
- **FINAL chip** is now a wax seal (dark red with an ivory label). The header no longer has its own grey band.

## 0.1.1 (2026-11-28) — fixes from the first real-client session (Mor'Ladim with a group)
- **Lost part of a fight.** The game split Mor'Ladim into two sessions. The one that ended mid-combat was dropped, because the "give up" timer counted from the job's creation and in a group the game unlocks the data about 7 s after combat. Now the timer counts only failed *readable* attempts (20 s), and a session is given up only if the game no longer has it.
- **One fight, not two.** Outside encounters, a new session against the same enemy within 10 s joins the previous fight.
- **Empty spell breakdown.** Stored world/trash fights now keep your spells (the last 30). Your spells are read with the GUID the game itself marks as yours.
- **Old game sessions.** The game keeps its sessions across logins; they are ignored at login instead of being stored again.
- **Your casts** are registered with RegisterUnitEvent for player and pet (0 were seen in 0.1.0).
- **Fewer reopenings.** The minimum quiet time before closing a session is now 3 s.
- **"Copy" in the chronicle** no longer errors on tips without a long text.
- **New trace log** in `DPSChronicleDB.trace` (last 400 lines) to read in-game behaviour from disk after /reload.

## 0.1.0 (2026-11-27) — first build, not yet tested in the game client
- **Damage meter for WoW: Forever on top of the game's `C_DamageMeter`.** It covers 11 metrics: damage, DPS, healing, HPS, shields, damage taken, avoidable damage, damage to enemies, interrupts, dispels and deaths.
- **Honest state chip:**
  - LIVE: the game hides exact numbers in combat.
  - EXACT: the numbers are readable but the fight is still going.
  - Settling, then FINAL: the fight is closed, read and saved.
  - Fights are closed per game session, can be re-captured silently, and are grouped per boss encounter.
- **Secret-safe drawing.** Only `UI/SecretSink.lua` receives possibly-secret values, and only through setters that accept them.
- **The FINAL ritual.** A gold ink sweep crosses the meter, the percentages write themselves in its wake and the chip becomes a wax seal.
- **Fight chronicle after each boss.** It shows your headline, a record or your trend, your top spells, and up to 3 factual tips:
  - your death;
  - how much health the boss had left on a defeat;
  - avoidable damage;
  - a new record or first victory;
  - your interrupts and dispels.
- **Pace ghost.** During a boss fight, a bar shows your live pace against your personal record without reading a secret.
- **Breakdowns.** Your spells live in combat; settled spells (ranks merged by name, pets by name) and attackers afterwards.
- **Other features:**
  - a threat strip for tanks;
  - a solo pill instead of a window popping up on every quest mob;
  - an "Only me" mode;
  - companion mode next to Details!/Skada/Recount;
  - "Bosses only" session;
  - personal records by encounter, difficulty and level.
- **Forge theme and a high-contrast theme.** Icons are our own textures (no Unicode symbols).
- **Tooling and tests:**
  - `/dps test` diagnostics with a report saved to disk, `/dps demo`, `/dps shots` and `/dps perf`;
  - English and Spanish;
  - 695 offline checks with a simulated client whose secret values raise errors like the real one, plus a firewall lint and 3 deliberate mutations, all caught.
