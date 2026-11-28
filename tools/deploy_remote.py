"""Deploys DPS Chronicle to another Windows PC over SSH and verifies every file (same method as SafeLoot).

Usage:  python tools/deploy_remote.py --yes      (without --yes it only shows what it would do)
        add --live to update while WoW is open: changed .lua files load with /reload (new files need a restart)
The target comes from tools/remote.local.json (not in git: it holds your own PC's address), e.g.
    {"remote": "user@192.168.1.50", "addons": "D:/Games/World of Warcraft/_forever_/Interface/AddOns"}
or from the environment variables DPSCHRONICLE_REMOTE and DPSCHRONICLE_REMOTE_ADDONS.
Steps: zip the runtime files (same selection as install.py) -> scp zip + PowerShell script -> unzip into
AddOns/DPSChronicle (replacing the old copy) -> compare SHA256 of every file with the local zip. Refuses to run while
WoW is open on the remote PC unless --live is given.
"""
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import install  # noqa: E402  (shares the list of runtime files)

ADDON = install.ADDON
ROOT = install.ROOT
_LOCAL = os.path.join(os.path.dirname(os.path.abspath(__file__)), "remote.local.json")
_CONFIG = json.load(open(_LOCAL, encoding="utf-8")) if os.path.exists(_LOCAL) else {}
REMOTE = os.environ.get("DPSCHRONICLE_REMOTE", _CONFIG.get("remote"))
ADDONS = os.environ.get("DPSCHRONICLE_REMOTE_ADDONS", _CONFIG.get("addons"))

PS1 = r"""
$ErrorActionPreference = 'Stop'
$addons = '__ADDONS__'
$live = [bool]__LIVE__
$zip = Join-Path $HOME '__ADDON__-deploy.zip'
if (-not (Test-Path $addons)) { throw "AddOns folder not found: $addons" }
if ((Get-Process Wow -ErrorAction SilentlyContinue) -and -not $live) { Write-Output 'WOW_RUNNING'; Remove-Item -Force $zip; exit 3 }
$dest = Join-Path $addons '__ADDON__'
# the addon was called Warscribe until 0.1.6: remove that folder, only if its TOC names our author
$legacy = Join-Path $addons 'Warscribe'
$legacyToc = Join-Path $legacy 'Warscribe.toc'
if ((Test-Path $legacyToc) -and (Select-String -Path $legacyToc -SimpleMatch '## Author: FomoDonkey' -Quiet)) {
  Remove-Item -Recurse -Force $legacy; Write-Output 'LEGACY_REMOVED Warscribe'
}
if (Test-Path $dest) { Remove-Item -Recurse -Force $dest }
Expand-Archive -Path $zip -DestinationPath $addons -Force
Get-ChildItem -Path $dest -Recurse -File | ForEach-Object {
  $rel = $_.FullName.Substring($addons.TrimEnd([char]92).Length + 1).Replace([string][char]92, '/')
  Write-Output ((Get-FileHash -Algorithm SHA256 -Path $_.FullName).Hash.ToLower() + ' ' + $rel)
}
Remove-Item -Force $zip
"""


def version():
    for line in open(os.path.join(ROOT, ADDON + ".toc"), encoding="utf-8"):
        if line.startswith("## Version:"):
            return line.split(":", 1)[1].strip()
    return "dev"


def main():
    # safety: it changes another PC, so it never runs by accident (SafeLoot lesson: "--help" once deployed)
    if "--yes" not in sys.argv:
        print(__doc__)
        print(f"Target: {REMOTE or '(none)'} -> {ADDONS or '(none)'}")
        print("Nothing was done. Run again with --yes to deploy.")
        return 0
    if not REMOTE or not ADDONS:
        print("No target: create tools/remote.local.json (see the docstring) or set DPSCHRONICLE_REMOTE/_ADDONS.")
        return 2
    # audit (0.1.6): the target must be a plain user@host (a value starting with "-" would become an ssh/scp
    # option), and the AddOns path must not break out of the PowerShell string
    if not re.fullmatch(r"[A-Za-z0-9._-]+@[A-Za-z0-9.-]+", REMOTE) or REMOTE.startswith("-"):
        print("Refusing: the remote must look like user@host, got %r" % REMOTE)
        return 2
    if any(c in ADDONS for c in "'\"`$\r\n"):
        print("Refusing: the AddOns path has a quote, $, backtick or newline: %r" % ADDONS)
        return 2
    tmp = tempfile.mkdtemp()
    try:
        return deploy(tmp)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)  # the temporary zip and script never stay behind


def deploy(tmp):
    zip_path = os.path.join(tmp, ADDON + "-deploy.zip")
    local = {}
    with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as z:
        for rel in install.files():
            data = open(os.path.join(ROOT, rel), "rb").read()
            arc = ADDON + "/" + rel.replace(os.sep, "/")
            z.writestr(arc, data)
            local[arc] = hashlib.sha256(data).hexdigest()
    ps1_path = os.path.join(tmp, "dpschronicle_deploy.ps1")
    with open(ps1_path, "w", encoding="utf-8") as f:
        f.write(PS1.replace("__ADDONS__", ADDONS.replace("/", "\\")).replace("__ADDON__", ADDON)
                .replace("__LIVE__", "1" if "--live" in sys.argv else "0"))
    subprocess.run(["scp", "-q", "-o", "BatchMode=yes", "--", zip_path, ps1_path, REMOTE + ":"], check=True)
    result = subprocess.run(
        ["ssh", "-o", "BatchMode=yes", "--", REMOTE,
         "powershell -NoProfile -ExecutionPolicy Bypass -File dpschronicle_deploy.ps1; Remove-Item dpschronicle_deploy.ps1"],
        capture_output=True, text=True, encoding="utf-8", errors="replace")
    if "WOW_RUNNING" in result.stdout:
        print("WoW is running on the remote PC: close it and run again (or use --live for changed .lua files).")
        return 3
    remote = {}
    for line in result.stdout.splitlines():
        parts = line.strip().split(" ", 1)
        if len(parts) == 2 and len(parts[0]) == 64:
            remote[parts[1]] = parts[0]
    missing = sorted(f for f in local if f not in remote)
    mismatched = sorted(f for f in local if f in remote and remote[f] != local[f])
    extra = sorted(f for f in remote if f not in local)
    if missing or mismatched or extra or result.returncode != 0:
        print("Deploy FAILED", {"missing": missing, "mismatched": mismatched, "extra": extra})
        print(result.stdout[-1500:], result.stderr[-1500:])
        return 1
    if "LEGACY_REMOVED" in result.stdout:
        print("Removed the old Warscribe folder on the remote PC (renamed to %s)" % ADDON)
    print(f"{ADDON} {version()} deployed to {REMOTE} ({len(local)} files verified byte for byte)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
