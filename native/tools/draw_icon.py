#!/usr/bin/env python3
"""Draws the app icon into App/Assets.xcassets/AppIcon.appiconset: light, dark and tinted.

Three chevrons that rise, one a stat, and the top one in gold: which copy to power up. An original drawing.
Run with a Python that has Pillow, such as that of ../gopvpsim: ../../gopvpsim/.venv/bin/python tools/draw_icon.py
"""
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

SIZE, SCALE = 1024, 3
N = SIZE * SCALE
OUT = Path(__file__).resolve().parent.parent / "App/Assets.xcassets/AppIcon.appiconset"


def gradient(top, bottom):
    """From the top left corner to the bottom right one."""
    small = Image.new("RGB", (64, 64))
    small.putdata([tuple(round(a + (b - a) * (x + y) / 126) for a, b in zip(top, bottom)) for y in range(64) for x in range(64)])
    return small.resize((N, N), Image.BICUBIC)


def chevron(tip, reach, width):
    """A line with round ends, as a mask. The size of the icon is 1."""
    mask = Image.new("L", (N, N))
    draw = ImageDraw.Draw(mask)
    points = [(0.5 - reach, tip + reach * 0.62), (0.5, tip), (0.5 + reach, tip + reach * 0.62)]
    points = [(x * N, y * N) for x, y in points]
    draw.line(points, fill=255, width=round(width * N))
    for x, y in points:
        r = width * N / 2
        draw.ellipse([x - r, y - r, x + r, y + r], fill=255)
    return mask


def icon(background, colors):
    image = background.convert("RGB")
    # From the bottom up, so that each throws its shadow on the one below.
    for tip, reach, color in zip((0.62, 0.435, 0.25), (0.2, 0.235, 0.27), colors):
        shape = chevron(tip, reach, 0.115)
        shadow = ImageChops.offset(shape, 0, round(0.016 * N)).filter(ImageFilter.GaussianBlur(0.018 * N)).point(lambda v: v * 0.35)
        image.paste((0, 12, 28), mask=shadow)
        image.paste(color if isinstance(color, Image.Image) else Image.new("RGB", (N, N), color), mask=shape)
    return image.resize((SIZE, SIZE), Image.LANCZOS)


# App/Assets.xcassets/IconArt.imageset has light.png and dark.png at 252 pixels, for the About page.
OUT.mkdir(parents=True, exist_ok=True)
GOLD = gradient((255, 224, 60), (255, 178, 0))
icon(gradient((0, 200, 220), (14, 60, 132)), [(72, 178, 214), (232, 248, 252), GOLD]).save(OUT / "light.png")
icon(gradient((16, 50, 78), (4, 12, 24)), [(20, 94, 122), (43, 208, 232), GOLD]).save(OUT / "dark.png")
icon(gradient((40, 40, 40), (8, 8, 8)), [(95, 95, 95), (160, 160, 160), (255, 255, 255)]).convert("L").save(OUT / "tinted.png")
