#!/usr/bin/env python3
"""Draws the app icon into App/Assets.xcassets/AppIcon.appiconset: light, dark and tinted.

A shield in four quarters, one of them gold: several tools for battling in one kit. An original drawing.
Also writes the two small copies for the About page, into App/Assets.xcassets/IconArt.imageset.
Run with a Python that has Pillow, such as that of ../gopvpsim: ../../gopvpsim/.venv/bin/python tools/draw_icon.py
"""
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

SIZE, SCALE = 1024, 3
N = SIZE * SCALE
ASSETS = Path(__file__).resolve().parent.parent / "App/Assets.xcassets"
OUT = ASSETS / "AppIcon.appiconset"
ART = ASSETS / "IconArt.imageset"


def gradient(top, bottom):
    """From the top left corner to the bottom right one."""
    small = Image.new("RGB", (64, 64))
    small.putdata([tuple(round(a + (b - a) * (x + y) / 126) for a, b in zip(top, bottom)) for y in range(64) for x in range(64)])
    return small.resize((N, N), Image.BICUBIC)


def shield(top=0.14, bottom=0.89, half=0.33, split=0.44):
    """A mask. Straight sides down to `split` of the height, then in to a point. The size of the icon is 1."""
    bend = top + (bottom - top) * split
    right = [(0.5 + half, top), (0.5 + half, bend)]
    right += [(0.5 + half * (1 - (i / 40) ** 1.8), bend + (bottom - bend) * i / 40) for i in range(1, 41)]
    points = right + [(1 - x, y) for x, y in reversed(right)]
    mask = Image.new("L", (N, N))
    ImageDraw.Draw(mask).polygon([(x * N, y * N) for x, y in points], fill=255)
    # Blurred and cut again, which rounds the corners.
    return mask.filter(ImageFilter.GaussianBlur(0.03 * N)).point(lambda v: 255 if v > 127 else 0)


def quarter(whole, x0, y0, x1, y1):
    part = Image.new("L", (N, N))
    ImageDraw.Draw(part).rectangle([x0 * N, y0 * N, x1 * N, y1 * N], fill=255)
    return ImageChops.multiply(whole, part)


def icon(background, colors, gap=0.022, mid=0.47):
    """`colors`: top left, top right, bottom left, bottom right."""
    image = background.convert("RGB")
    whole = shield()
    boxes = [(0, 0, 0.5 - gap, mid - gap), (0.5 + gap, 0, 1, mid - gap), (0, mid + gap, 0.5 - gap, 1), (0.5 + gap, mid + gap, 1, 1)]
    # The gold one last, so that no shadow falls on it.
    for box, color in reversed(list(zip(boxes, colors))):
        shape = quarter(whole, *box)
        shadow = ImageChops.offset(shape, 0, round(0.016 * N)).filter(ImageFilter.GaussianBlur(0.018 * N)).point(lambda v: v * 0.35)
        image.paste((0, 12, 28), mask=shadow)
        image.paste(color if isinstance(color, Image.Image) else Image.new("RGB", (N, N), color), mask=shape)
    return image.resize((SIZE, SIZE), Image.LANCZOS)


OUT.mkdir(parents=True, exist_ok=True)
GOLD = gradient((255, 224, 60), (255, 178, 0))
light = icon(gradient((0, 200, 220), (14, 60, 132)), [GOLD, (232, 248, 252), (232, 248, 252), (72, 178, 214)])
dark = icon(gradient((16, 50, 78), (4, 12, 24)), [GOLD, (43, 208, 232), (43, 208, 232), (20, 94, 122)])
tinted = icon(gradient((40, 40, 40), (8, 8, 8)), [(255, 255, 255), (160, 160, 160), (160, 160, 160), (95, 95, 95)])
light.save(OUT / "light.png")
dark.save(OUT / "dark.png")
tinted.convert("L").save(OUT / "tinted.png")
# The About page shows it at 84 points.
light.resize((252, 252), Image.LANCZOS).save(ART / "light.png")
dark.resize((252, 252), Image.LANCZOS).save(ART / "dark.png")
