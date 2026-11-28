"""Generates DPS Chronicle's own textures (docs/PROMPT_MAESTRO.md §7.8, §7.12) as 32-bit TGA, power-of-two sizes:

  Media/icons.tga      128x128 sheet, 4x4 cells of 32 px (UI/Theme.lua Theme.ICONS order)
  Media/bar.tga        256x32  status bar fill (near white, tinted by the class colour gradient)
  Media/glow.tga       32x64   soft glow for the bar's leading edge
  Media/ink.tga        128x64  gold ink sweep for the FINAL ritual
  Media/fade.tga       256x64  banner fade into the card
  Media/parchment.tga  512x128 dark parchment fallback banner
  Media/logo.tga       64x64   addon icon: copied from art/logo/out/logo.tga (the painted logo)

Painted style (SafeLoot lesson): ink outline, flat colour planes, light on the edges, no glossy 3D.
Drawn at 4x and downsampled for clean edges.

    uv run --with pillow python tools/gen_icons.py
"""
import math
import os
import shutil
import random

from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MEDIA = os.path.join(ROOT, "Media")
S = 4  # supersampling
INK = (20, 14, 8, 255)
GOLD = (224, 182, 90, 255)
GOLD_LIGHT = (255, 230, 168, 255)
GOLD_DARK = (110, 77, 23, 255)


def save(img, name):
    path = os.path.join(MEDIA, name)
    img.save(path, format="TGA")
    print(path, img.size)


def cell_canvas():
    return Image.new("RGBA", (32 * S, 32 * S), (0, 0, 0, 0))


def finish(img):
    return img.resize((32, 32), Image.LANCZOS)


def circle(d, cx, cy, r, fill, outline=INK, width=3):
    d.ellipse([(cx - r) * S, (cy - r) * S, (cx + r) * S, (cy + r) * S], fill=fill, outline=outline, width=width * S)


def poly(d, pts, fill, outline=INK, width=3):
    pts = [(x * S, y * S) for x, y in pts]
    d.polygon(pts, fill=fill)
    d.line(pts + [pts[0]], fill=outline, width=width * S, joint="curve")


def ember():
    img = cell_canvas()
    glow = Image.new("RGBA", img.size, (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse([6 * S, 6 * S, 26 * S, 26 * S], fill=(255, 170, 60, 140))
    glow = glow.filter(ImageFilter.GaussianBlur(4 * S))
    img.alpha_composite(glow)
    d = ImageDraw.Draw(img)
    circle(d, 16, 16, 7, (255, 196, 107, 255), width=2)
    circle(d, 14.5, 14.5, 3, (255, 240, 200, 255), outline=None, width=0)
    return finish(img)


def eye(slashed=False):
    img = cell_canvas()
    d = ImageDraw.Draw(img)
    pts = []
    for i in range(0, 361, 10):
        a = math.radians(i)
        pts.append((16 + 12 * math.cos(a), 16 + 7 * math.sin(a) * (1 if i <= 180 else 1)))
    poly(d, pts, (235, 228, 214, 255), width=2)
    circle(d, 16, 16, 4.5, (90, 140, 190, 255), width=2)
    circle(d, 16, 16, 1.8, INK, outline=None, width=0)
    if slashed:
        d.line([6 * S, 26 * S, 26 * S, 6 * S], fill=INK, width=5 * S)
        d.line([6 * S, 26 * S, 26 * S, 6 * S], fill=(229, 72, 77, 255), width=3 * S)
    return finish(img)


def seal():
    img = cell_canvas()
    d = ImageDraw.Draw(img)
    # wax blob with uneven rim
    pts = []
    rnd = random.Random(7)
    for i in range(0, 360, 20):
        a = math.radians(i)
        r = 12.5 + rnd.uniform(-1.2, 1.2)
        pts.append((16 + r * math.cos(a), 16 + r * math.sin(a)))
    poly(d, pts, (150, 34, 40, 255), width=2)
    circle(d, 16, 16, 8.5, (182, 48, 52, 255), outline=(95, 18, 22, 255), width=2)
    # embossed gold star in the centre. (v1 had a diagonal quill line: at 10-14 px it read as a "no entry" sign,
    # seen in the real client on 2026-11-28.)
    star = []
    for i in range(10):
        a = math.radians(-90 + i * 36)
        r = 6.2 if i % 2 == 0 else 2.6
        star.append(((16 + r * math.cos(a)) * S, (16.4 + r * math.sin(a)) * S))
    d.polygon(star, fill=GOLD)
    d.line(star + [star[0]], fill=GOLD_DARK, width=S)
    # highlight on the top edge
    d.arc([5 * S, 5 * S, 27 * S, 27 * S], 200, 300, fill=(230, 120, 110, 255), width=2 * S)
    return finish(img)


def hourglass():
    img = cell_canvas()
    d = ImageDraw.Draw(img)
    poly(d, [(9, 6), (23, 6), (16, 16)], (235, 210, 150, 255), width=2)
    poly(d, [(16, 16), (23, 26), (9, 26)], (235, 210, 150, 255), width=2)
    poly(d, [(12, 23), (20, 23), (16, 18)], GOLD, outline=GOLD, width=1)
    d.rectangle([7 * S, 4 * S, 25 * S, 7 * S], fill=GOLD_DARK, outline=INK, width=S)
    d.rectangle([7 * S, 25 * S, 25 * S, 28 * S], fill=GOLD_DARK, outline=INK, width=S)
    return finish(img)


def lock():
    img = cell_canvas()
    d = ImageDraw.Draw(img)
    d.arc([10 * S, 5 * S, 22 * S, 19 * S], 180, 360, fill=INK, width=5 * S)
    d.arc([10 * S, 5 * S, 22 * S, 19 * S], 180, 360, fill=(190, 190, 195, 255), width=3 * S)
    d.rounded_rectangle([8 * S, 13 * S, 24 * S, 27 * S], radius=2 * S, fill=GOLD, outline=INK, width=2 * S)
    circle(d, 16, 19, 2, INK, outline=None, width=0)
    return finish(img)


def arrow(up):
    img = cell_canvas()
    d = ImageDraw.Draw(img)
    if up:
        poly(d, [(16, 6), (27, 24), (5, 24)], (95, 184, 120, 255), width=2)
    else:
        poly(d, [(5, 8), (27, 8), (16, 26)], (154, 160, 166, 255), width=2)
    return finish(img)


def warning():
    img = cell_canvas()
    d = ImageDraw.Draw(img)
    poly(d, [(16, 4), (29, 27), (3, 27)], (240, 138, 36, 255), width=2)
    d.rectangle([14.6 * S, 11 * S, 17.4 * S, 20 * S], fill=INK)
    circle(d, 16, 23.5, 1.6, INK, outline=None, width=0)
    return finish(img)


def star():
    img = cell_canvas()
    d = ImageDraw.Draw(img)
    pts = []
    for i in range(10):
        a = math.radians(-90 + i * 36)
        r = 13 if i % 2 == 0 else 5.5
        pts.append((16 + r * math.cos(a), 17 + r * math.sin(a)))
    poly(d, pts, GOLD, width=2)
    poly(d, [pts[0], pts[1], (16, 17), pts[9]], GOLD_LIGHT, outline=GOLD_LIGHT, width=1)
    return finish(img)


def quill():
    """A feather: a leaf-shaped vane around a curved rachis, a few barbs, and a dark nib."""
    img = cell_canvas()
    d = ImageDraw.Draw(img)
    # rachis from the tip (top right) to the nib (bottom left), slightly curved
    spine = [(27 - t * 19 + 2.5 * math.sin(t * math.pi), 3 + t * 22) for t in [i / 12 for i in range(13)]]
    left, right = [], []
    for i, (x, y) in enumerate(spine):
        t = i / 12
        w = 6.5 * math.sin(math.pi * min(1, t * 1.15)) if t < 0.86 else 0.4
        left.append((x - w * 0.75, y - w * 0.55))
        right.append((x + w * 0.75, y + w * 0.55))
    vane = left + right[::-1]
    poly(d, vane, (238, 230, 212, 255), width=2)
    # shade one half, like light from the left
    shade = [spine[i] for i in range(13)] + right[::-1]
    d.polygon([(x * S, y * S) for x, y in shade], fill=(196, 186, 166, 255))
    # barbs
    for i in range(2, 10, 2):
        x, y = spine[i]
        d.line([x * S, y * S, (x + 4) * S, (y + 3.4) * S], fill=(150, 140, 122, 255), width=S)
    d.line([(x * S, y * S) for x, y in spine], fill=GOLD_DARK, width=int(1.6 * S))
    # nib
    nx, ny = spine[-1]
    d.line([nx * S, ny * S, (nx - 3.5) * S, (ny + 4) * S], fill=INK, width=3 * S)
    return finish(img)


def chevron():
    img = cell_canvas()
    d = ImageDraw.Draw(img)
    d.line([12 * S, 8 * S, 21 * S, 16 * S, 12 * S, 24 * S], fill=INK, width=6 * S, joint="curve")
    d.line([12 * S, 8 * S, 21 * S, 16 * S, 12 * S, 24 * S], fill=(232, 224, 208, 255), width=3 * S, joint="curve")
    return finish(img)


def interrupt():
    img = cell_canvas()
    d = ImageDraw.Draw(img)
    circle(d, 16, 16, 11, (60, 120, 200, 255), width=2)
    d.line([9 * S, 23 * S, 23 * S, 9 * S], fill=(245, 245, 245, 255), width=4 * S)
    circle(d, 16, 16, 11, None, outline=INK, width=2)
    return finish(img)


def dispel():
    img = cell_canvas()
    d = ImageDraw.Draw(img)
    for i in range(4):
        a = math.radians(45 + i * 90)
        x, y = 16 + 9 * math.cos(a), 16 + 9 * math.sin(a)
        circle(d, x, y, 3.2, (170, 220, 255, 255), width=1)
    pts = []
    for i in range(8):
        a = math.radians(i * 45)
        r = 9 if i % 2 == 0 else 3
        pts.append((16 + r * math.cos(a), 16 + r * math.sin(a)))
    poly(d, pts, (235, 248, 255, 255), width=2)
    return finish(img)


def crown():
    img = cell_canvas()
    d = ImageDraw.Draw(img)
    poly(d, [(5, 24), (6, 10), (11, 17), (16, 7), (21, 17), (26, 10), (27, 24)], GOLD, width=2)
    d.rectangle([5 * S, 23 * S, 27 * S, 27 * S], fill=GOLD_DARK, outline=INK, width=S)
    circle(d, 16, 19, 2, (182, 48, 52, 255), width=1)
    return finish(img)


def dot():
    img = cell_canvas()
    d = ImageDraw.Draw(img)
    circle(d, 16, 16, 5, GOLD, width=2)
    return finish(img)


def icons():
    cells = [ember(), eye(), seal(), hourglass(),
             lock(), arrow(True), arrow(False), warning(),
             star(), eye(True), quill(), chevron(),
             interrupt(), dispel(), crown(), dot()]
    sheet = Image.new("RGBA", (128, 128), (0, 0, 0, 0))
    for i, cell in enumerate(cells):
        sheet.alpha_composite(cell, ((i % 4) * 32, (i // 4) * 32))
    save(sheet, "icons.tga")


def bar():
    rnd = random.Random(3)
    img = Image.new("RGBA", (256, 32), (255, 255, 255, 255))
    px = img.load()
    for y in range(32):
        # gentle vertical shading: lighter top, slightly darker bottom (the class gradient tints it)
        shade = 1.0 - 0.10 * (y / 31.0)
        for x in range(256):
            grain = rnd.uniform(-0.05, 0.05) if (x + y) % 3 == 0 else 0
            v = max(0, min(255, int(255 * (shade + grain))))
            px[x, y] = (v, v, v, 255)
    for x in range(256):
        px[x, 0] = (255, 255, 255, 255)
    save(img, "bar.tga")


def glow():
    img = Image.new("RGBA", (32, 64), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.ellipse([4, 4, 28, 60], fill=(255, 255, 255, 200))
    img = img.filter(ImageFilter.GaussianBlur(5))
    save(img, "glow.tga")


def ink():
    rnd = random.Random(11)
    img = Image.new("RGBA", (128, 64), (0, 0, 0, 0))
    px = img.load()
    for x in range(128):
        t = x / 127.0
        a = math.sin(math.pi * t) ** 2  # transparent -> gold -> transparent
        for y in range(64):
            streak = 0.75 + 0.25 * math.sin(y * 0.9 + rnd.uniform(0, 0.6))
            alpha = int(230 * a * streak)
            px[x, y] = (255, 214, 130, max(0, min(255, alpha)))
    img = img.filter(ImageFilter.GaussianBlur(1))
    save(img, "ink.tga")


def fade():
    img = Image.new("RGBA", (256, 64), (0, 0, 0, 0))
    px = img.load()
    for y in range(64):
        a = int(255 * (y / 63.0) ** 1.6)
        for x in range(256):
            px[x, y] = (20, 23, 29, a)
    save(img, "fade.tga")


def parchment():
    rnd = random.Random(5)
    img = Image.new("RGBA", (512, 128), (42, 34, 26, 255))
    d = ImageDraw.Draw(img)
    for _ in range(900):
        x, y = rnd.randint(0, 511), rnd.randint(0, 127)
        r = rnd.randint(1, 6)
        c = rnd.randint(-14, 14)
        d.ellipse([x - r, y - r, x + r, y + r], fill=(58 + c, 46 + c, 33 + c, 90))
    img = img.filter(ImageFilter.GaussianBlur(2))
    # warm light from the top right, like a torch
    light = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ld = ImageDraw.Draw(light)
    ld.ellipse([300, -120, 640, 160], fill=(255, 190, 110, 70))
    light = light.filter(ImageFilter.GaussianBlur(40))
    img.alpha_composite(light)
    save(img, "parchment.tga")


def logo():
    """The addon icon now comes from the painted logo (art/logo/finish.py writes art/logo/out/logo.tga). The drawn
    quill-over-seal below is only a fallback when that file is missing."""
    painted = os.path.join(os.path.dirname(MEDIA), "art", "logo", "out", "logo.tga")
    if os.path.exists(painted):
        shutil.copyfile(painted, os.path.join(MEDIA, "logo.tga"))
        return
    big = Image.new("RGBA", (64 * S, 64 * S), (0, 0, 0, 0))
    d = ImageDraw.Draw(big)
    d.ellipse([2 * S, 2 * S, 62 * S, 62 * S], fill=(42, 34, 26, 255), outline=GOLD_DARK, width=3 * S)
    d.ellipse([6 * S, 6 * S, 58 * S, 58 * S], outline=GOLD, width=2 * S)
    small = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    q = quill().resize((40 * S, 40 * S), Image.LANCZOS)
    big.alpha_composite(q, (12 * S, 10 * S))
    s = seal().resize((22 * S, 22 * S), Image.LANCZOS)
    big.alpha_composite(s, (8 * S, 34 * S))
    img = big.resize((64, 64), Image.LANCZOS)
    save(img, "logo.tga")


if __name__ == "__main__":
    os.makedirs(MEDIA, exist_ok=True)
    icons()
    bar()
    glow()
    ink()
    fade()
    parchment()
    logo()
