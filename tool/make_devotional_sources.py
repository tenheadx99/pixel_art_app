#!/usr/bin/env python3
"""Generate devotional source PNGs for all 36 entries in tool/devotional_artwork_spec.json.

Produces crisp RGBA pixel-art PNGs in tool/devotional_sources/<id>.png so
`python3 tool/build_artworks.py devotional` can convert them into
assets/pixel_art_devotional/*.json and rebuild manifest.json.
"""
import json
import math
import os
import sys
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TOOL_DIR = os.path.dirname(os.path.abspath(__file__))
OUT_DIR = os.path.join(TOOL_DIR, "devotional_sources")
SPEC_PATH = os.path.join(TOOL_DIR, "devotional_artwork_spec.json")

sys.path.insert(0, TOOL_DIR)
from ganesha_pixel import ganesha_grid  # noqa: E402


# --- Palette constants (RGBA) ---
T = (0, 0, 0, 0)
OUTLINE = (58, 28, 24, 255)
GOLD = (255, 193, 37, 255)
GOLD_LIGHT = (255, 224, 112, 255)
GOLD_DARK = (204, 138, 12, 255)
SAFFRON = (255, 115, 0, 255)
CRIMSON = (214, 36, 48, 255)
MAROON = (132, 18, 36, 255)
PINK = (244, 124, 160, 255)
PINK_LIGHT = (252, 180, 200, 255)
PEACH = (247, 182, 162, 255)
PEACH_SHADE = (224, 146, 126, 255)
BLUE_DIVINE = (46, 128, 224, 255)
BLUE_DARK = (24, 72, 156, 255)
BLUE_LIGHT = (104, 184, 248, 255)
TEAL = (24, 168, 156, 255)
GREEN = (44, 164, 78, 255)
GREEN_LIGHT = (108, 212, 116, 255)
WHITE = (252, 248, 242, 255)
CREAM = (248, 232, 196, 255)
SILVER = (196, 206, 220, 255)
BROWN = (138, 82, 46, 255)
BROWN_LIGHT = (182, 120, 74, 255)
PURPLE = (128, 56, 188, 255)
VIOLET = (176, 108, 232, 255)
YELLOW = (255, 224, 48, 255)
ORANGE = (255, 146, 36, 255)
BLACK_ASH = (68, 72, 86, 255)


def new_canvas(n):
    return Image.new("RGBA", (n, n), T)


def add_outline(im, outline=OUTLINE):
    """Add a 1px dark outline around non-transparent pixels."""
    w, h = im.size
    src = im.load()
    out = im.copy()
    dst = out.load()
    for y in range(h):
        for x in range(w):
            if src[x, y][3] == 0:
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < w and 0 <= ny < h and src[nx, ny][3] > 0:
                        dst[x, y] = outline
                        break
    return out


def draw_halo(d, cx, cy, r_outer, r_inner, c1=GOLD, c2=SAFFRON):
    d.ellipse([cx - r_outer, cy - r_outer, cx + r_outer, cy + r_outer], fill=c2)
    d.ellipse([cx - r_inner, cy - r_inner, cx + r_inner, cy + r_inner], fill=c1)


def draw_crown(d, cx, top_y, w, h, base=GOLD, hi=GOLD_LIGHT, jewel=CRIMSON):
    d.polygon([
        (cx - w // 2, top_y + h),
        (cx - w // 3, top_y + h // 3),
        (cx - w // 6, top_y + h // 2),
        (cx, top_y),
        (cx + w // 6, top_y + h // 2),
        (cx + w // 3, top_y + h // 3),
        (cx + w // 2, top_y + h),
    ], fill=base)
    d.rectangle([cx - w // 2, top_y + h - max(2, h // 4), cx + w // 2, top_y + h], fill=hi)
    d.rectangle([cx - 1, top_y + h // 2, cx + 1, top_y + h // 2 + 1], fill=jewel)


def draw_deity_portrait(n, skin, skin_shade, robe, robe2, crown_style="mukut",
                        tilak=CRIMSON, accessory=None):
    im = new_canvas(n)
    d = ImageDraw.Draw(im)
    cx = n // 2
    s = n / 32.0

    # Halo behind head
    draw_halo(d, cx, int(13 * s), int(11 * s), int(8.5 * s), GOLD_LIGHT, SAFFRON)

    # Shoulders / Robe
    d.pieslice([int(4 * s), int(20 * s), int(28 * s), int(40 * s)], 180, 360, fill=robe)
    d.polygon([
        (int(10 * s), int(21 * s)),
        (cx, int(29 * s)),
        (int(22 * s), int(21 * s)),
    ], fill=robe2)
    # Garland
    d.arc([int(9 * s), int(18 * s), int(23 * s), int(29 * s)], 15, 165, fill=GOLD, width=max(1, int(1.8 * s)))

    # Neck & Head
    d.rectangle([int(13 * s), int(18 * s), int(19 * s), int(22 * s)], fill=skin_shade)
    d.ellipse([int(9.5 * s), int(9 * s), int(22.5 * s), int(21 * s)], fill=skin)

    # Eyes
    ey = int(14.5 * s)
    d.rectangle([int(12 * s), ey, int(13 * s), ey + max(1, int(1.2 * s))], fill=OUTLINE)
    d.rectangle([int(19 * s), ey, int(20 * s), ey + max(1, int(1.2 * s))], fill=OUTLINE)
    # Smile
    d.arc([int(13.5 * s), int(16 * s), int(18.5 * s), int(19 * s)], 20, 160, fill=CRIMSON, width=1)

    # Tilak
    d.rectangle([cx - max(1, int(0.8 * s)), int(10.8 * s), cx + max(1, int(0.8 * s)), int(13 * s)], fill=tilak)

    # Crown / Hair
    if crown_style == "mukut":
        draw_crown(d, cx, int(2 * s), int(12 * s), int(8 * s))
    elif crown_style == "jata":
        # Shiva's matted hair bun + crescent moon
        d.ellipse([int(11 * s), int(3 * s), int(21 * s), int(11 * s)], fill=BLACK_ASH)
        d.ellipse([int(13 * s), int(1.5 * s), int(19 * s), int(6 * s)], fill=BROWN)
        d.arc([int(16 * s), int(4 * s), int(20 * s), int(8 * s)], 40, 220, fill=WHITE, width=max(1, int(1.2 * s)))
    elif crown_style == "peacock":
        d.ellipse([int(10 * s), int(5 * s), int(22 * s), int(11 * s)], fill=OUTLINE)
        draw_crown(d, cx, int(3.5 * s), int(10 * s), int(6 * s))
        # Peacock feather
        d.ellipse([int(17 * s), int(1 * s), int(23 * s), int(7 * s)], fill=GREEN)
        d.ellipse([int(18.5 * s), int(2.5 * s), int(21.5 * s), int(5.5 * s)], fill=BLUE_DIVINE)
        d.point((int(20 * s), int(4 * s)), fill=GOLD)
    elif crown_style == "ushnisha":
        # Buddha curls
        d.ellipse([int(10 * s), int(5 * s), int(22 * s), int(12 * s)], fill=BLUE_DARK)
        d.ellipse([int(13.5 * s), int(2.5 * s), int(18.5 * s), int(7 * s)], fill=BLUE_DARK)

    # Optional accessory
    if accessory == "flute":
        d.line([(int(7 * s), int(19 * s)), (int(25 * s), int(17 * s))], fill=GOLD_LIGHT, width=max(1, int(1.5 * s)))
    elif accessory == "trishul":
        tx = int(26 * s)
        d.line([(tx, int(4 * s)), (tx, int(29 * s))], fill=GOLD, width=max(1, int(1.4 * s)))
        d.arc([tx - int(3 * s), int(3 * s), tx + int(3 * s), int(10 * s)], 0, 180, fill=GOLD, width=max(1, int(1.4 * s)))
    elif accessory == "bow":
        d.arc([int(22 * s), int(4 * s), int(29 * s), int(27 * s)], 270, 90, fill=GOLD, width=max(1, int(1.5 * s)))
        d.line([(int(25 * s), int(4 * s)), (int(25 * s), int(27 * s))], fill=CREAM, width=1)
    elif accessory == "chakra":
        d.ellipse([int(22 * s), int(5 * s), int(29 * s), int(12 * s)], fill=GOLD, outline=SAFFRON)
        d.ellipse([int(24 * s), int(7 * s), int(27 * s), int(10 * s)], fill=CRIMSON)
    elif accessory == "veena":
        d.line([(int(6 * s), int(28 * s)), (int(24 * s), int(10 * s))], fill=BROWN_LIGHT, width=max(1, int(2 * s)))
        d.ellipse([int(5 * s), int(24 * s), int(11 * s), int(30 * s)], fill=GOLD)
    elif accessory == "lotus":
        d.polygon([(int(23 * s), int(22 * s)), (int(26 * s), int(17 * s)), (int(29 * s), int(22 * s))], fill=PINK)
        d.polygon([(int(24 * s), int(22 * s)), (int(26 * s), int(18 * s)), (int(28 * s), int(22 * s))], fill=PINK_LIGHT)
    elif accessory == "mace":
        d.line([(int(25 * s), int(10 * s)), (int(25 * s), int(28 * s))], fill=GOLD, width=max(1, int(1.5 * s)))
        d.ellipse([int(22 * s), int(6 * s), int(28 * s), int(12 * s)], fill=GOLD_LIGHT)

    return add_outline(im)


def draw_couple(n):
    """Radha-Krishna side-by-side portrait."""
    im = new_canvas(n)
    d = ImageDraw.Draw(im)
    s = n / 48.0
    draw_halo(d, int(24 * s), int(20 * s), int(18 * s), int(14 * s), GOLD_LIGHT, SAFFRON)

    # Krishna (left)
    d.pieslice([int(4 * s), int(30 * s), int(26 * s), int(54 * s)], 180, 360, fill=YELLOW)
    d.ellipse([int(9 * s), int(14 * s), int(23 * s), int(28 * s)], fill=BLUE_DIVINE)
    draw_crown(d, int(16 * s), int(5 * s), int(12 * s), int(9 * s))
    d.ellipse([int(19 * s), int(3 * s), int(25 * s), int(9 * s)], fill=GREEN)

    # Radha (right)
    d.pieslice([int(22 * s), int(30 * s), int(44 * s), int(54 * s)], 180, 360, fill=CRIMSON)
    d.ellipse([int(25 * s), int(15 * s), int(39 * s), int(29 * s)], fill=PEACH)
    d.arc([int(24 * s), int(11 * s), int(40 * s), int(27 * s)], 180, 360, fill=CRIMSON, width=max(2, int(3 * s)))
    d.point((int(32 * s), int(18 * s)), fill=CRIMSON)

    # Flute
    d.line([(int(10 * s), int(28 * s)), (int(34 * s), int(25 * s))], fill=GOLD_LIGHT, width=max(2, int(2 * s)))
    return add_outline(im)


def draw_nataraja(n):
    im = new_canvas(n)
    d = ImageDraw.Draw(im)
    cx, cy = n // 2, n // 2
    s = n / 48.0
    # Outer ring of fire (Prabhamandala)
    d.ellipse([int(4 * s), int(4 * s), int(44 * s), int(44 * s)], outline=SAFFRON, width=max(2, int(2.5 * s)))
    d.ellipse([int(7 * s), int(7 * s), int(41 * s), int(41 * s)], outline=GOLD, width=max(1, int(1.5 * s)))
    # Dancing figure
    d.ellipse([int(20 * s), int(10 * s), int(28 * s), int(18 * s)], fill=BLUE_LIGHT)
    d.polygon([(int(21 * s), int(18 * s)), (int(27 * s), int(18 * s)), (int(29 * s), int(30 * s)), (int(19 * s), int(30 * s))], fill=SAFFRON)
    # 4 arms
    d.line([(int(21 * s), int(20 * s)), (int(11 * s), int(15 * s))], fill=BLUE_LIGHT, width=max(2, int(2 * s)))
    d.line([(int(27 * s), int(20 * s)), (int(37 * s), int(15 * s))], fill=BLUE_LIGHT, width=max(2, int(2 * s)))
    d.line([(int(21 * s), int(22 * s)), (int(13 * s), int(28 * s))], fill=BLUE_LIGHT, width=max(2, int(2 * s)))
    d.line([(int(27 * s), int(22 * s)), (int(35 * s), int(26 * s))], fill=BLUE_LIGHT, width=max(2, int(2 * s)))
    # Raised leg & standing leg
    d.line([(int(23 * s), int(30 * s)), (int(23 * s), int(40 * s))], fill=BLUE_LIGHT, width=max(2, int(2 * s)))
    d.line([(int(26 * s), int(30 * s)), (int(33 * s), int(25 * s))], fill=BLUE_LIGHT, width=max(2, int(2 * s)))
    # Lotus pedestal
    d.ellipse([int(16 * s), int(38 * s), int(32 * s), int(42 * s)], fill=PINK)
    return add_outline(im)


def draw_matsya(n):
    im = new_canvas(n)
    d = ImageDraw.Draw(im)
    s = n / 24.0
    d.ellipse([int(3 * s), int(7 * s), int(18 * s), int(17 * s)], fill=TEAL)
    d.polygon([(int(17 * s), int(12 * s)), (int(22 * s), int(7 * s)), (int(22 * s), int(17 * s))], fill=GOLD)
    d.polygon([(int(9 * s), int(7 * s)), (int(13 * s), int(3 * s)), (int(15 * s), int(7 * s))], fill=SAFFRON)
    d.ellipse([int(6 * s), int(10 * s), int(8 * s), int(12 * s)], fill=WHITE)
    d.point((int(6 * s), int(11 * s)), fill=OUTLINE)
    return add_outline(im)


def draw_kurma(n):
    im = new_canvas(n)
    d = ImageDraw.Draw(im)
    s = n / 24.0
    d.chord([int(4 * s), int(6 * s), int(20 * s), int(20 * s)], 180, 360, fill=GREEN)
    d.rectangle([int(5 * s), int(13 * s), int(19 * s), int(15 * s)], fill=GOLD)
    d.ellipse([int(18 * s), int(10 * s), int(22 * s), int(14 * s)], fill=GREEN_LIGHT)
    d.rectangle([int(6 * s), int(15 * s), int(9 * s), int(19 * s)], fill=GREEN_LIGHT)
    d.rectangle([int(15 * s), int(15 * s), int(18 * s), int(19 * s)], fill=GREEN_LIGHT)
    return add_outline(im)


def draw_nandi(n):
    im = new_canvas(n)
    d = ImageDraw.Draw(im)
    s = n / 24.0
    # Sacred white bull sitting
    d.rounded_rectangle([int(5 * s), int(11 * s), int(18 * s), int(19 * s)], radius=3, fill=WHITE)
    d.ellipse([int(14 * s), int(6 * s), int(21 * s), int(13 * s)], fill=WHITE)
    # Horns & hump
    d.ellipse([int(9 * s), int(8 * s), int(14 * s), int(12 * s)], fill=CREAM)
    d.line([(int(16 * s), int(6 * s)), (int(14 * s), int(3 * s))], fill=GOLD, width=2)
    d.line([(int(19 * s), int(6 * s)), (int(21 * s), int(3 * s))], fill=GOLD, width=2)
    # Garland & cloth
    d.rectangle([int(7 * s), int(11 * s), int(14 * s), int(16 * s)], fill=CRIMSON)
    d.line([(int(14 * s), int(12 * s)), (int(17 * s), int(15 * s))], fill=GOLD, width=2)
    return add_outline(im)


def draw_garuda(n):
    im = new_canvas(n)
    d = ImageDraw.Draw(im)
    s = n / 32.0
    # Spread golden wings
    d.polygon([(int(16 * s), int(14 * s)), (int(2 * s), int(6 * s)), (int(5 * s), int(20 * s))], fill=GOLD)
    d.polygon([(int(16 * s), int(14 * s)), (int(30 * s), int(6 * s)), (int(27 * s), int(20 * s))], fill=GOLD)
    d.polygon([(int(16 * s), int(16 * s)), (int(5 * s), int(12 * s)), (int(8 * s), int(22 * s))], fill=SAFFRON)
    d.polygon([(int(16 * s), int(16 * s)), (int(27 * s), int(12 * s)), (int(24 * s), int(22 * s))], fill=SAFFRON)
    # Body & crowned head
    d.ellipse([int(12 * s), int(12 * s), int(20 * s), int(26 * s)], fill=CRIMSON)
    d.ellipse([int(12 * s), int(6 * s), int(20 * s), int(14 * s)], fill=WHITE)
    draw_crown(d, int(16 * s), int(1 * s), int(8 * s), int(5 * s))
    return add_outline(im)


def draw_kamadhenu(n):
    im = new_canvas(n)
    d = ImageDraw.Draw(im)
    s = n / 24.0
    d.rounded_rectangle([int(4 * s), int(10 * s), int(16 * s), int(17 * s)], radius=2, fill=WHITE)
    d.ellipse([int(14 * s), int(6 * s), int(20 * s), int(12 * s)], fill=CREAM)
    d.rectangle([int(5 * s), int(17 * s), int(7 * s), int(21 * s)], fill=CREAM)
    d.rectangle([int(13 * s), int(17 * s), int(15 * s), int(21 * s)], fill=CREAM)
    d.rectangle([int(7 * s), int(10 * s), int(13 * s), int(15 * s)], fill=SAFFRON)
    d.point((int(17 * s), int(8 * s)), fill=CRIMSON)
    return add_outline(im)


def draw_naga(n):
    im = new_canvas(n)
    d = ImageDraw.Draw(im)
    s = n / 24.0
    # Coiled serpent with hood
    d.ellipse([int(5 * s), int(15 * s), int(19 * s), int(21 * s)], fill=TEAL)
    d.ellipse([int(7 * s), int(13 * s), int(17 * s), int(18 * s)], fill=GREEN)
    d.ellipse([int(8 * s), int(3 * s), int(16 * s), int(12 * s)], fill=BLUE_DIVINE)
    d.ellipse([int(10 * s), int(5 * s), int(14 * s), int(10 * s)], fill=GOLD)
    d.point((int(11 * s), int(6 * s)), fill=CRIMSON)
    d.point((int(13 * s), int(6 * s)), fill=CRIMSON)
    return add_outline(im)


def draw_diwali_diya(n):
    im = new_canvas(n)
    d = ImageDraw.Draw(im)
    s = n / 32.0
    cx = 16 * s
    # Radiant flame
    d.polygon([(cx, int(3 * s)), (int(11 * s), int(13 * s)), (int(21 * s), int(13 * s))], fill=ORANGE)
    d.polygon([(cx, int(6 * s)), (int(13 * s), int(13 * s)), (int(19 * s), int(13 * s))], fill=YELLOW)
    d.ellipse([int(14 * s), int(10 * s), int(18 * s), int(14 * s)], fill=WHITE)
    # Ornate bowl
    d.chord([int(5 * s), int(10 * s), int(27 * s), int(27 * s)], 0, 180, fill=CRIMSON)
    d.rectangle([int(6 * s), int(17 * s), int(26 * s), int(20 * s)], fill=GOLD)
    d.rectangle([int(11 * s), int(26 * s), int(21 * s), int(29 * s)], fill=GOLD_DARK)
    return add_outline(im)


def draw_rangoli(n):
    im = new_canvas(n)
    d = ImageDraw.Draw(im)
    cx = cy = n / 2.0
    px = im.load()
    colors = [CRIMSON, GOLD, SAFFRON, TEAL, PURPLE, PINK, GREEN]
    for y in range(n):
        for x in range(n):
            dx = x - cx + 0.5
            dy = y - cy + 0.5
            r = math.hypot(dx, dy)
            if r > n * 0.46:
                continue
            ang = (math.atan2(dy, dx) + math.pi) / (2 * math.pi)
            petal = abs(math.sin(ang * 8 * math.pi))
            ring = int((r / (n * 0.46)) * 5)
            if r < n * 0.12:
                px[x, y] = GOLD
            elif petal > 0.35 or ring % 2 == 0:
                px[x, y] = colors[(ring + int(ang * 8)) % len(colors)]
    return add_outline(im)


def draw_holi(n):
    im = new_canvas(n)
    d = ImageDraw.Draw(im)
    s = n / 24.0
    # Festive color bowls / splashes
    d.ellipse([int(2 * s), int(3 * s), int(12 * s), int(13 * s)], fill=PINK)
    d.ellipse([int(12 * s), int(3 * s), int(22 * s), int(13 * s)], fill=YELLOW)
    d.ellipse([int(2 * s), int(12 * s), int(12 * s), int(22 * s)], fill=TEAL)
    d.ellipse([int(12 * s), int(12 * s), int(22 * s), int(22 * s)], fill=SAFFRON)
    d.ellipse([int(8 * s), int(8 * s), int(16 * s), int(16 * s)], fill=PURPLE)
    d.ellipse([int(10 * s), int(10 * s), int(14 * s), int(14 * s)], fill=WHITE)
    return add_outline(im)


def draw_navratri(n):
    im = new_canvas(n)
    d = ImageDraw.Draw(im)
    s = n / 32.0
    # Decorated Garba pot with diya on top
    d.ellipse([int(8 * s), int(11 * s), int(24 * s), int(28 * s)], fill=CRIMSON)
    d.rectangle([int(11 * s), int(8 * s), int(21 * s), int(12 * s)], fill=GOLD)
    d.rectangle([int(9 * s), int(17 * s), int(23 * s), int(20 * s)], fill=SAFFRON)
    # Dandiya sticks crossed
    d.line([(int(4 * s), int(28 * s)), (int(28 * s), int(12 * s))], fill=TEAL, width=2)
    d.line([(int(28 * s), int(28 * s)), (int(4 * s), int(12 * s))], fill=YELLOW, width=2)
    # Top flame
    d.polygon([(int(16 * s), int(2 * s)), (int(13 * s), int(8 * s)), (int(19 * s), int(8 * s))], fill=ORANGE)
    return add_outline(im)


def render_ganesha():
    w, h, rows, pal = ganesha_grid()
    im = new_canvas(w)
    px = im.load()
    for y in range(h):
        for x in range(w):
            k = rows[y][x]
            if k != "0":
                r, g, b = pal[k]
                px[x, y] = (r, g, b, 255)
    return im


GENERATORS = {
    "ganesha": lambda n: render_ganesha(),
    "krishna_flute": lambda n: draw_deity_portrait(n, BLUE_DIVINE, BLUE_DARK, YELLOW, SAFFRON, "peacock", WHITE, "flute"),
    "radha_krishna": draw_couple,
    "shiva": lambda n: draw_deity_portrait(n, BLUE_LIGHT, BLUE_DIVINE, SAFFRON, BROWN, "jata", WHITE, "trishul"),
    "nataraja": draw_nataraja,
    "vishnu": lambda n: draw_deity_portrait(n, BLUE_DIVINE, BLUE_DARK, GOLD, YELLOW, "mukut", WHITE, "chakra"),
    "brahma": lambda n: draw_deity_portrait(n, PEACH, PEACH_SHADE, SAFFRON, CRIMSON, "mukut", GOLD, "lotus"),
    "hanuman": lambda n: draw_deity_portrait(n, SAFFRON, CRIMSON, GOLD, CRIMSON, "mukut", WHITE, "mace"),
    "rama": lambda n: draw_deity_portrait(n, BLUE_DIVINE, BLUE_DARK, SAFFRON, GOLD, "mukut", WHITE, "bow"),
    "murugan": lambda n: draw_deity_portrait(n, PEACH, PEACH_SHADE, CRIMSON, GOLD, "mukut", SAFFRON, "trishul"),
    "kubera": lambda n: draw_deity_portrait(n, PEACH, PEACH_SHADE, GOLD, GREEN, "mukut", CRIMSON, "mace"),
    "indra": lambda n: draw_deity_portrait(n, GOLD_LIGHT, GOLD, CRIMSON, PURPLE, "mukut", WHITE, "chakra"),
    "lakshmi": lambda n: draw_deity_portrait(n, PEACH, PEACH_SHADE, CRIMSON, GOLD, "mukut", CRIMSON, "lotus"),
    "saraswati": lambda n: draw_deity_portrait(n, PEACH, PEACH_SHADE, WHITE, GOLD, "mukut", CRIMSON, "veena"),
    "durga": lambda n: draw_deity_portrait(n, GOLD_LIGHT, PEACH_SHADE, CRIMSON, SAFFRON, "mukut", CRIMSON, "trishul"),
    "kali": lambda n: draw_deity_portrait(n, BLUE_DARK, BLACK_ASH, CRIMSON, MAROON, "mukut", CRIMSON, "trishul"),
    "parvati": lambda n: draw_deity_portrait(n, PEACH, PEACH_SHADE, GREEN, GOLD, "mukut", CRIMSON, "lotus"),
    "sita": lambda n: draw_deity_portrait(n, PEACH, PEACH_SHADE, SAFFRON, GOLD, "mukut", CRIMSON, "lotus"),
    "ganga": lambda n: draw_deity_portrait(n, PEACH, PEACH_SHADE, TEAL, BLUE_LIGHT, "mukut", WHITE, "lotus"),
    "annapurna": lambda n: draw_deity_portrait(n, PEACH, PEACH_SHADE, CRIMSON, YELLOW, "mukut", CRIMSON, "lotus"),
    "matsya": draw_matsya,
    "kurma": draw_kurma,
    "varaha": lambda n: draw_deity_portrait(n, BROWN_LIGHT, BROWN, GOLD, SAFFRON, "mukut", WHITE, "chakra"),
    "narasimha": lambda n: draw_deity_portrait(n, GOLD, SAFFRON, CRIMSON, GOLD, "mukut", WHITE, "chakra"),
    "vamana": lambda n: draw_deity_portrait(n, PEACH, PEACH_SHADE, SAFFRON, WHITE, "ushnisha", WHITE, None),
    "parashurama": lambda n: draw_deity_portrait(n, PEACH, PEACH_SHADE, SAFFRON, BROWN, "jata", CRIMSON, "bow"),
    "buddha": lambda n: draw_deity_portrait(n, GOLD_LIGHT, GOLD, SAFFRON, MAROON, "ushnisha", CRIMSON, "lotus"),
    "kalki": lambda n: draw_deity_portrait(n, WHITE, SILVER, BLUE_DIVINE, GOLD, "mukut", CRIMSON, "chakra"),
    "nandi": draw_nandi,
    "garuda": draw_garuda,
    "kamadhenu": draw_kamadhenu,
    "naga": draw_naga,
    "diwali_diya": draw_diwali_diya,
    "rangoli": draw_rangoli,
    "holi": draw_holi,
    "navratri": draw_navratri,
}


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    with open(SPEC_PATH, "r", encoding="utf-8") as f:
        specs = json.load(f)

    for entry in specs:
        art_id = entry["id"]
        n = entry["grid"]
        gen = GENERATORS[art_id]
        im = gen(n)
        out_path = os.path.join(OUT_DIR, f"{art_id}.png")
        im.save(out_path)
    print(f"Generated {len(specs)} devotional source PNGs in {OUT_DIR}")


if __name__ == "__main__":
    main()
