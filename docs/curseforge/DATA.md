# DPS Chronicle on CurseForge: what goes in each field

- **Name:** DPS Chronicle - Damage & Healing Meter (no "[Forever]": the form says not to put the game's name in the title; "Forever" is in the summary and the file's game version)
- **Project:** id 1836642, https://www.curseforge.com/wow/addons/dps-chronicle-damage-healing-meter (created 2026-11-28)
- **Distribution to 3rd party:** allowed (same as SafeLoot)
- **Comments:** allowed
- **Summary:** `summary.txt`
- **Description:** `description.html` (paste in the editor's source view; English first, Spanish below)
- **Logo:** `art/logo/out/logo-400.png` (or `logo-1024.png`)
- **Categories:** Combat as the main one, then Damage Dealer, Healer and Boss Encounters if they exist
- **Licence:** MIT
- **Source:** https://github.com/FomoDonkey/DPSChronicle
- **Issues:** https://github.com/FomoDonkey/DPSChronicle/issues
- **File:** `dist/DPSChronicle-<version>.zip` (made by `python tools/package.py`)
- **Game version:** WoW Forever only
- **Release type:** Beta, until a dungeon boss chronicle and a battleground have been seen in the real client. CurseForge resets the type to Release on every upload: set Beta again each time
- **Changelog:** the section of that version in `CHANGELOG.md`
- **Screenshots:** real ones from the game WITHOUT other players' names (`/dps shots` plays a demo with invented names). The gallery is in `gallery/`, cropped around the add-on windows; the own character's name is blurred where it shows (meter row, player frame behind a panel)
- **Gallery on CurseForge (Media tab):** each image has a title and a description. "Feature Media" (the star) puts an image in the carousel shown ABOVE the description. Only screenshots with the add-on in ENGLISH (the author's request, 2026-11-28). Featured: meter and menu, history, live in combat, pill; "Settings" is only in the Gallery tab. Missing: an English chronicle (take one with `/dps shots` with the add-on in English)
- **Images inside the description:** only "live in combat" (meter section) and "history" (history section), not the carousel's first image. URLs: `https://media.forgecdn.net/attachments/2293/<id>/<name>-png.png` (live 147, history 146)
