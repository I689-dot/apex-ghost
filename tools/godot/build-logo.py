#!/usr/bin/env python3
"""The app's logo in every shape it is shown in, from the user's picture (2026-12-22: a red car on the grid under five red
lights): build-logo.py <picture> <store dir>. godot/icon.png, the Android launcher's adaptive layers (the picture is the
background, inside what a round mask keeps; the foreground is empty), the launch screen (assets_static/ui/boot.png: the
picture melting into the splash's colour over the name in the menus' lettering), and the store's icon (512, square, no
corners: Google Play cuts them) and feature graphic (1024x500)."""
import os, sys
from PIL import Image, ImageDraw, ImageFilter, ImageFont
R = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'godot'))
src, store = Image.open(sys.argv[1]).convert('RGB'), sys.argv[2]
os.makedirs(store, exist_ok=True)
BG = (5, 5, 6)  # project.godot boot_splash/bg_color
S = Image.LANCZOS

def name(size):
    f = ImageFont.truetype(R + '/assets_static/fonts/Saira-Italic.ttf', size)
    f.set_variation_by_axes([900, 112])
    return f

def write_name(img, x, y, size):  # x: the middle
    d = ImageDraw.Draw(img); f = name(size); a, b = d.textlength('Grid', font=f), d.textlength('Corsa', font=f)
    x -= (a + b) / 2
    d.text((x, y), 'Grid', font=f, fill=(255, 255, 255), anchor='lm'); d.text((x + a, y), 'Corsa', font=f, fill=(255, 43, 61), anchor='lm')

def melt(w, h, edge):  # opaque in the middle, gone at the edges
    m = Image.new('L', (w, h), 0); ImageDraw.Draw(m).rectangle([edge, edge, w - edge - 1, h - edge - 1], fill=255)
    return m.filter(ImageFilter.GaussianBlur(edge * 0.42))

# close in: the lights, the car and its grid box fill the square
tight = src.crop((92, 100, 932, 940))
tight.resize((512, 512), S).save(store + '/icon_512.png', optimize=True)
icon = tight.resize((512, 512), S).convert('RGBA'); m = Image.new('L', (2048, 2048), 0)
ImageDraw.Draw(m).rounded_rectangle([0, 0, 2047, 2047], 380, fill=255); icon.putalpha(m.resize((512, 512), S)); icon.save(R + '/icon.png', optimize=True)
tight.resize((192, 192), S).save(R + '/assets_static/ui/launcher_192.png', optimize=True)
# adaptive: a launcher keeps the middle two thirds, often a circle
n = 1024; k = 780; back = src.resize((n, n), S).filter(ImageFilter.GaussianBlur(60)); p = src.resize((k, k), S)
back.paste(p, ((n - k) // 2, (n - k) // 2 - 4), melt(k, k, 60)); back.resize((432, 432), S).save(R + '/assets_static/ui/launcher_back_432.png', optimize=True)
Image.new('RGBA', (432, 432), (0, 0, 0, 0)).save(R + '/assets_static/ui/launcher_front_432.png')
boot = Image.new('RGB', (1920, 1080), BG); p = src.resize((800, 800), S)
boot.paste(p, (560, 40), melt(800, 800, 90)); write_name(boot, 960, 930, 150); boot.save(R + '/assets_static/ui/boot.png', optimize=True)
feat = Image.new('RGB', (1024, 500), BG); p = src.resize((620, 620), S).crop((0, 60, 620, 560))
feat.paste(p, (430, 0), melt(620, 500, 50)); write_name(feat, 262, 250, 92); feat.save(store + '/feature_1024x500.png', optimize=True)
