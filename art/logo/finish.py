"""DPS Chronicle logo: the finish. Takes the render of dpschronicle_tome.py and builds every size.

    uv run --with opencv-python-headless --with numpy --with pillow python art/logo/finish.py RAW.png OUT_DIR

Its own look (not SafeLoot's painter): the addon's Obsidian theme (warm black, gold #E0B65A, seal red #962228),
the bars' light rising off the page like glowing ink, a few motes of that light drifting up, a fine grain, and a
frame of thin gold lines with corner guards like the tome's own. Exports logo-1024/512/400, emblem-1024 (transparent),
icon-256 and the in-game Media/logo.tga (64x64), plus preview.png at real sizes.
"""
import json
import os
import struct
import sys

import cv2
import numpy as np
from PIL import Image, ImageFilter

RAW, OUT = sys.argv[1], sys.argv[2]
os.makedirs(OUT, exist_ok=True)
S = 1024
rng = np.random.default_rng(3)
raw = np.asarray(Image.open(RAW).convert("RGBA").resize((S, S), Image.LANCZOS), np.float32) / 255
MASK = RAW[:-4] + "_bars.png"
mask_raw = (np.asarray(Image.open(MASK).convert("RGBA").resize((S, S), Image.LANCZOS), np.float32) / 255)[..., 3]
rgb, alpha = raw[..., :3], raw[..., 3:]
yy, xx = np.mgrid[0:S, 0:S].astype(np.float32) / S
g = lambda a, s: cv2.GaussianBlur(a, (0, 0), s)  # noqa: E731
col = lambda h: np.array([int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)], np.float32)  # noqa: E731
mix = lambda a, b, t: a * (1 - t[..., None]) + b * t[..., None]  # noqa: E731
screen = lambda a, b: 1 - (1 - np.clip(a, 0, 1)) * (1 - np.clip(b, 0, 1))  # noqa: E731

# Re-frame: centre the subject's bounding box with a margin (the render leaves room for the quill) ---------------------
ys, xs = np.where(alpha[..., 0] > 0.05)
x0, x1, y0, y1 = xs.min(), xs.max(), ys.min(), ys.max()
side = int(max(x1 - x0, y1 - y0) * 1.16)
cx, cy = (x0 + x1) // 2, (y0 + y1) // 2 + int(side * 0.02)
pad = side
big = np.zeros((S + 2 * pad, S + 2 * pad, 5), np.float32)
big[pad:pad + S, pad:pad + S, :4] = raw
big[pad:pad + S, pad:pad + S, 4] = mask_raw
crop = big[cy - side // 2 + pad: cy - side // 2 + pad + side, cx - side // 2 + pad: cx - side // 2 + pad + side]
raw = cv2.resize(np.ascontiguousarray(crop[..., :4]), (S, S), interpolation=cv2.INTER_AREA)
mask = cv2.resize(np.ascontiguousarray(crop[..., 4]), (S, S), interpolation=cv2.INTER_AREA)  # max 4 channels per resize
rgb, alpha = raw[..., :3], raw[..., 3:]
META = RAW[:-4] + "_meta.json"
tip_u, tip_v = json.load(open(META))["tip"] if os.path.exists(META) else (0.7, 0.6)
TX = ((tip_u * S) - (cx - side // 2)) / side
TY = (((1 - tip_v) * S) - (cy - side // 2)) / side

# Subject grade: a touch warmer and deeper --------------------------------------------------------------------------------
lum = (rgb @ np.array([0.2126, 0.7152, 0.0722], np.float32))[..., None]
rgb = np.clip(rgb * (0.86 + 0.3 * lum) * np.array([1.03, 1.0, 0.95], np.float32), 0, 1)

# Where the glowing bars are: the exact mask rendered by the scene (visible parts only) ------------------------------
mx = rgb.max(-1)
bars = np.clip(mask, 0, 1)
bar_rgb = rgb * bars[..., None]

# Background: the Obsidian theme -----------------------------------------------------------------------------------------
bg = mix(np.ones((S, S, 3), np.float32) * col("080706"), col("040405"), yy)
noise = np.zeros((S, S), np.float32)
for o, amp in ((5, 1.0), (11, 0.5), (23, 0.25)):
    noise += cv2.resize(rng.random((o, o)).astype(np.float32), (S, S), interpolation=cv2.INTER_CUBIC) * amp
noise = (noise - noise.min()) / (noise.max() - noise.min())
# warm light from the top (as in the theme) and the bars' light rising behind the book
top = np.exp(-(((xx - 0.5) / 0.55) ** 2 + ((yy + 0.05) / 0.32) ** 2))
bg = screen(bg, col("3a2410") * (top * (0.55 + 0.45 * noise))[..., None])
bx, by = (np.average(xx, weights=bars + 1e-6), np.average(yy, weights=bars + 1e-6)) if bars.sum() > 10 else (0.6, 0.45)
rise = np.exp(-(((xx - bx) / 0.3) ** 2 + ((yy - by + 0.12) / 0.34) ** 2))
bg = screen(bg, col("7a2a12") * (rise * (0.5 + 0.6 * noise))[..., None] * 0.8)
bg = screen(bg, col("e0b65a") * (np.exp(-(((xx - bx) / 0.12) ** 2 + ((yy - by + 0.05) / 0.16) ** 2)) * 0.18)[..., None])
ox, oy = bx, by + 0.04
ang = np.arctan2(xx - ox, oy - yy)          # 0 = straight up
dist = np.sqrt((xx - ox) ** 2 + (yy - oy) ** 2)
rays = np.zeros_like(ang)
for k in range(9):
    rays += np.sin(ang * rng.integers(9, 31) + rng.uniform(0, 6.28))
rays = np.clip(rays / 3.0, -1, 1) * 0.5 + 0.5
cone = np.exp(-(ang / 0.75) ** 2) * (yy < oy) * np.exp(-dist / 0.55)
bg = screen(bg, col("b4561e") * (cone * (0.25 + 0.75 * rays ** 2) * 0.55)[..., None])
bg = screen(bg, col("ffd27a") * (cone * rays ** 6 * 0.35)[..., None])
# a soft shadow under the book
foot = np.exp(-(((xx - 0.5) / 0.42) ** 2 + ((yy - 0.8) / 0.08) ** 2))
bg = mix(bg, col("020202"), foot * 0.6)

img = bg * (1 - alpha) + rgb * alpha

# The bars' light: bloom of their own colours, stronger upward (light rising off the ink) -------------------------------
up = np.zeros_like(bar_rgb)
shifted = bar_rgb.copy()
for k in range(1, 7):
    shifted = np.roll(shifted, -6, axis=0) * 0.82
    up += shifted
bloom = g(bar_rgb, 3) * 1.0 + g(bar_rgb, 12) * 1.1 + g(bar_rgb, 36) * 0.8 + g(up, 18) * 0.5
img = screen(img, bloom)
spill = (g(bar_rgb, 20) * 1.4 + g(bar_rgb, 55) * 0.8) * alpha * (1 - bars[..., None])
img = screen(img, spill * 0.75)
# white-hot cores of the bars
core = np.clip((bars - 0.6) / 0.4, 0, 1) * np.clip((mx - 0.85) / 0.15, 0, 1)
img = screen(img, np.ones(3, np.float32) * g(core, 1.5)[..., None] * 0.35)

# Motes of light drifting up from the bars ---------------------------------------------------------------------------------
motes = np.zeros((S, S, 3), np.float32)
palette = [col("ff5a3a"), col("ff9a2e"), col("ffd457"), col("5df07c"), col("fff0c8")]
for _ in range(80):
    mx_, my_ = bx + rng.normal(0, 0.14), by - abs(rng.normal(0.1, 0.16))
    if not (0.06 < mx_ < 0.94 and 0.05 < my_ < 0.9):
        continue
    x, y = int(mx_ * S), int(my_ * S)
    if alpha[y, x, 0] > 0.4:
        continue
    c = palette[rng.integers(0, len(palette))] * rng.uniform(0.6, 1.0)
    r = rng.uniform(1.2, 3.4)
    if rng.random() < 0.35:  # a tiny bar of light, the meter's own shape, rising
        w_ = int(rng.uniform(5, 13))
        cv2.rectangle(motes, (x - w_, y - 1), (x + w_, y + 1), tuple(float(v) for v in c), -1, cv2.LINE_AA)
    else:
        cv2.ellipse(motes, (x, y), (max(1, int(r)), max(1, int(r * rng.uniform(1.2, 2.4)))), rng.uniform(-20, 20), 0, 360,
                    tuple(float(v) for v in c), -1, cv2.LINE_AA)
img = screen(img, motes + g(motes, 4) * 1.4 + g(motes, 12) * 0.6)

px_, py_ = TX * S, TY * S
dx_, dy_ = (xx * S - px_), (yy * S - py_)
rr = np.sqrt(dx_ ** 2 + dy_ ** 2) + 1e-3
glow_ = np.exp(-(rr / 14) ** 2) + 0.5 * np.exp(-(rr / 40) ** 2) + 0.2 * np.exp(-(rr / 110) ** 2)
star_ = (np.exp(-(dy_ / 1.6) ** 2) * np.exp(-np.abs(dx_) / 70) + np.exp(-(dx_ / 1.6) ** 2) * np.exp(-np.abs(dy_) / 55)) * 0.9
diag_ = (np.exp(-((dx_ - dy_) / 2.2) ** 2) + np.exp(-((dx_ + dy_) / 2.2) ** 2)) * np.exp(-rr / 26) * 0.5
img = screen(img, col("ff8a3a") * (glow_ * 0.55)[..., None])
img = screen(img, col("fff3d6") * np.clip(np.exp(-(rr / 6) ** 2) + star_ + diag_, 0, 1)[..., None])

# Fine grain (paper-like), contrast, vignette --------------------------------------------------------------------------------
grain = g(rng.normal(0, 1, (S, S)).astype(np.float32), 0.7)
img = np.clip(img * (1 + 0.035 * grain[..., None]), 0, 1)
img = img + 0.12 * (img - 0.5) * 4 * img * (1 - img)
d = np.sqrt(((xx - 0.5) / 0.5) ** 2 + ((yy - 0.5) / 0.5) ** 2)
img = np.clip(img * np.clip(1.1 - 0.45 * np.clip(d - 0.5, 0, 1) ** 1.3, 0, 1)[..., None], 0, 1)
full = img.copy()


# Frame: thin gold lines and gold corner guards, like the tome's own covers --------------------------------------------------
def framed(a):
    a = a.copy()
    u = np.minimum(np.minimum(xx, 1 - xx), np.minimum(yy, 1 - yy))
    gold = col("e0b65a")
    shade = np.clip(0.75 + 0.5 * (0.5 - yy) + 0.25 * (0.5 - xx), 0.45, 1.15)[..., None]
    outer = (u < 0.006).astype(np.float32)[..., None]
    line1 = np.clip(1 - np.abs(u - 0.0115) / 0.0028, 0, 1)[..., None]
    line2 = np.clip(1 - np.abs(u - 0.022) / 0.0016, 0, 1)[..., None] * 0.7
    inner = np.exp(-(np.clip(u - 0.024, 0, 1) / 0.03) ** 2)[..., None] * 0.55
    a = a * (1 - inner)
    a = a * (1 - line1) + gold * shade * line1
    a = a * (1 - line2) + gold * shade * line2
    # corner guards: a gold triangle in each corner with a darker inner edge
    cu = np.minimum(xx, 1 - xx) + np.minimum(yy, 1 - yy)
    guard = np.clip((0.088 - cu) / 0.004, 0, 1)[..., None]
    edge = np.clip(1 - np.abs(cu - 0.084) / 0.004, 0, 1)[..., None]
    rivet = np.zeros((S, S), np.float32)
    for cx_, cy_ in ((0.03, 0.03), (0.97, 0.03), (0.03, 0.97), (0.97, 0.97)):
        rivet = np.maximum(rivet, np.clip(1 - np.sqrt((xx - cx_) ** 2 + (yy - cy_) ** 2) / 0.009, 0, 1))
    metal = gold * shade * (0.85 + 0.3 * (1 - cu / 0.088))[..., None]
    a = a * (1 - guard) + metal * guard
    a = a * (1 - edge) + col("5a3a12") * edge
    a = a + rivet[..., None] ** 0.6 * 0.35
    a = a * (1 - outer) + col("050404") * outer
    return np.clip(a, 0, 1)


def to_img(a, size=None, sharpen=True):
    im = Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8), "RGB")
    if size and size != im.size[0]:
        im = im.resize((size, size), Image.LANCZOS)
    return im.filter(ImageFilter.UnsharpMask(1.0, 50, 2)) if sharpen else im


logo = framed(full)
for size in (1024, 512, 400):
    to_img(logo, size).save(os.path.join(OUT, "logo-%d.png" % size), optimize=True)
em = np.concatenate([np.clip(rgb * alpha + bloom * 0.6, 0, 1), np.clip(g(alpha[..., 0], 0.8) + g(bars, 10) * 0.5, 0, 1)[..., None]], -1)
Image.fromarray((np.clip(em, 0, 1) * 255).astype(np.uint8), "RGBA").save(os.path.join(OUT, "emblem-1024.png"), optimize=True)

# In-game icon: a tighter crop on the open pages and the quill, framed again at its own scale --------------------------------
ICON = tuple(float(v) for v in os.environ.get("ICON", "0.5,0.5,0.34").split(","))
half, ex, ey = int(S * ICON[2]), int(S * ICON[0]), int(S * ICON[1])
icrop = cv2.resize(full[max(0, ey - half):ey + half, max(0, ex - half):ex + half], (S, S), interpolation=cv2.INTER_AREA)
icon = framed(icrop)
to_img(icon, 256).save(os.path.join(OUT, "icon-256.png"), optimize=True)


def tga(path, size):
    im = to_img(icon, size).convert("RGBA")
    with open(path, "wb") as f:
        f.write(struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, size, size, 32, 0x28))
        f.write(np.asarray(im)[..., [2, 1, 0, 3]].tobytes())


tga(os.path.join(OUT, "logo.tga"), 64)

pv = Image.new("RGB", (980, 300), (30, 30, 30))
x = 20
for size in (256, 128, 96, 64):
    pv.paste(to_img(logo, size), (x, 22))
    x += size + 18
for size in (64, 48, 32, 20):
    pv.paste(to_img(icon, size), (x, 22))
    x += size + 14
pv.save(os.path.join(OUT, "preview.png"))
print("finished in", OUT)
