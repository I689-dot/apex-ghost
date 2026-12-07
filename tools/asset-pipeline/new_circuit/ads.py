#!/usr/bin/env python3
"""
Valle Serena: the trackside advertising, drawn here (the Sketchfab props came with real brands' ads; the game is
brand-free: its own name, the circuit's and its invented sponsors, as the boards on the other maps). 1024 x 512 PNGs in
godot/assets/maps/valle_serena/ads/ (blender_build.py puts them on the start gantry's panels and the ad towers).

  python3 tools/asset-pipeline/new_circuit/ads.py
"""
import os

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "../../.."))
OUT = os.path.join(ROOT, "godot/assets/maps/valle_serena/ads")
FONT = os.path.join(ROOT, "godot/assets_static/fonts/BarlowCondensed-ExtraBoldItalic.ttf")
FONT_SUB = os.path.join(ROOT, "godot/assets_static/fonts/BarlowCondensed-SemiBold.ttf")

# name, line, background top / bottom, text colour, accent
ADS = [
    ("gridcorsa", "GRIDCORSA", "RACE ON", (200, 16, 32), (110, 6, 18), (255, 255, 255), (255, 214, 10)),
    ("valle", "VALLE SERENA", "CIRCUIT", (16, 70, 40), (8, 36, 22), (240, 246, 238), (150, 220, 120)),
    ("late_apex", "LATE APEX", "ENERGY DRINK", (20, 20, 24), (40, 40, 48), (255, 214, 10), (255, 255, 255)),
    ("grip", "GRIP+", "PERFORMANCE TYRES", (10, 60, 140), (6, 28, 80), (255, 255, 255), (90, 200, 255)),
]


def draw(name, title, sub, top, bottom, fg, accent):
    w, h = 1024, 512
    im = Image.new("RGB", (w, h))
    d = ImageDraw.Draw(im)
    for y in range(h):
        t = y / (h - 1)
        d.line([(0, y), (w, y)], fill=tuple(int(top[k] * (1 - t) + bottom[k] * t) for k in range(3)))
    # a slanted accent stripe, as racing livery
    d.polygon([(0, h * 0.78), (w, h * 0.62), (w, h * 0.7), (0, h * 0.86)], fill=accent)
    size = 220
    font = ImageFont.truetype(FONT, size)
    while d.textlength(title, font=font) > w * 0.88:
        size -= 8
        font = ImageFont.truetype(FONT, size)
    tw = d.textlength(title, font=font)
    d.text(((w - tw) / 2, h * 0.12), title, font=font, fill=fg)
    fs = ImageFont.truetype(FONT_SUB, 64)
    sw = d.textlength(sub, font=fs)
    d.text(((w - sw) / 2, h * 0.86 - 4), sub, font=fs, fill=fg)
    im.save(os.path.join(OUT, f"ad_{name}.png"))


def board(n):
    """A braking marker: white, a red border, the metres to the corner in black."""
    im = Image.new("RGB", (512, 512), (245, 245, 242))
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, 511, 511], outline=(200, 16, 32), width=36)
    font = ImageFont.truetype(FONT, 300)
    t = str(n)
    tw = d.textlength(t, font=font)
    d.text(((512 - tw) / 2, 60), t, font=font, fill=(16, 16, 18))
    im.save(os.path.join(OUT, f"board_{n}.png"))


def corner(n):
    """A corner number: white on the circuit's green, as the turn boards are."""
    im = Image.new("RGB", (256, 256), (16, 70, 40))
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, 255, 255], outline=(240, 246, 238), width=12)
    font = ImageFont.truetype(FONT, 170)
    t = str(n)
    tw = d.textlength(t, font=font)
    d.text(((256 - tw) / 2, 20), t, font=font, fill=(240, 246, 238))
    im.save(os.path.join(OUT, f"corner_{n}.png"))


def main():
    os.makedirs(OUT, exist_ok=True)
    for a in ADS:
        draw(*a)
    for n in (100, 200, 300):
        board(n)
    for n in range(1, 14):
        corner(n)
    print(f"[ads] {len(ADS)} boards in {OUT}")


if __name__ == "__main__":
    main()
