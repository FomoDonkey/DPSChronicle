"""Development install: copies DPS Chronicle's runtime files into WoW: Forever's AddOns folder and verifies every file
byte for byte (same method as SafeLoot and BlazonGuild).

Usage:  python tools/install.py            (default path: C:/Program Files (x86)/World of Warcraft/_forever_)
        WOW_FOREVER_DIR=D:/Games/WoW/_forever_ python tools/install.py
Only the TOC, Bindings.xml, LICENSE, the Lua folders and the in-game images are copied: tests/, docs/, tools/ and
research/ never reach the game. Fails if the TOC lists a file that would not travel.
"""
import hashlib
import os
import shutil
import sys

ADDON = "DPSChronicle"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GAME = os.environ.get("WOW_FOREVER_DIR", "C:/Program Files (x86)/World of Warcraft/_forever_")
DEST = os.path.join(GAME, "Interface", "AddOns", ADDON)
RUNTIME_DIRS = ["Core", "Locales", "Logic", "Media", "Modules", "UI"]
RUNTIME_FILES = [ADDON + ".toc", "Bindings.xml", "LICENSE"]
RUNTIME_EXT = (".lua", ".xml", ".tga")
# The addon was called "Warscribe" until 0.1.6. Its folder is removed on install, ONLY if it is ours (its TOC
# names our author): with both folders the game would load two meters.
LEGACY = ["Warscribe"]
AUTHOR = "## Author: FomoDonkey"


def files():
    out = [f for f in RUNTIME_FILES if os.path.exists(os.path.join(ROOT, f))]
    for d in RUNTIME_DIRS:
        for base, _, names in os.walk(os.path.join(ROOT, d)):
            for n in names:
                if n.endswith(RUNTIME_EXT):
                    out.append(os.path.relpath(os.path.join(base, n), ROOT))
    out = sorted(out)
    have = {f.replace(os.sep, "/") for f in out}
    with open(os.path.join(ROOT, ADDON + ".toc"), encoding="utf-8") as toc:
        listed = [l.strip().replace(chr(92), "/") for l in toc if l.strip() and not l.startswith("#")]
    missing = [f for f in listed if f not in have]
    if missing:
        raise SystemExit("The TOC lists files that would not be installed: " + ", ".join(missing))
    return out


def digest(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def main():
    if not os.path.isdir(os.path.join(GAME, "Interface", "AddOns")):
        print(f"AddOns folder not found under {GAME}. Set WOW_FOREVER_DIR.")
        return 1
    copied = files()
    for old in LEGACY:
        folder = os.path.join(GAME, "Interface", "AddOns", old)
        toc = os.path.join(folder, old + ".toc")
        if os.path.isfile(toc) and AUTHOR in open(toc, encoding="utf-8", errors="replace").read():
            shutil.rmtree(folder)
            print(f"Removed the old {old} folder (renamed to {ADDON})")
    if os.path.isdir(DEST):
        shutil.rmtree(DEST)  # removes files deleted from the project
    for rel in copied:
        target = os.path.join(DEST, rel)
        os.makedirs(os.path.dirname(target), exist_ok=True)
        shutil.copy2(os.path.join(ROOT, rel), target)
    bad = [rel for rel in copied if digest(os.path.join(ROOT, rel)) != digest(os.path.join(DEST, rel))]
    if bad:
        print("Incomplete copy:", bad)
        return 1
    print(f"{ADDON} installed in {DEST} ({len(copied)} files verified)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
