"""Captures a mockup page at 1:1 (device scale factor 1) and at 2x for detail.

Usage:  uv run --with playwright python tools/mockup/shot.py <page.html> <out.png> [width height]
Uses the Chromium already installed by Playwright (no download).
"""
import glob
import os
import sys

from playwright.sync_api import sync_playwright

page_path, out = sys.argv[1], sys.argv[2]
w, h = (int(sys.argv[3]), int(sys.argv[4])) if len(sys.argv) > 4 else (1180, 380)
exe = sorted(glob.glob(os.path.expandvars(r"%LOCALAPPDATA%\ms-playwright\chromium-*\chrome-win64\chrome.exe")))[-1]
with sync_playwright() as p:
    browser = p.chromium.launch(executable_path=exe)
    for scale, suffix in ((1, ""), (2, "@2x")):
        pg = browser.new_page(viewport={"width": w, "height": h}, device_scale_factor=scale)
        pg.goto("file:///" + os.path.abspath(page_path).replace("\\", "/"))
        pg.wait_for_timeout(1500)  # web fonts
        target = out.replace(".png", suffix + ".png")
        pg.screenshot(path=target)
        print(target)
    browser.close()
