#!/bin/bash
# Every class car's cockpit as a race shows it, on one sheet (one off-screen run). STEER=40: the wheels turned (degrees).
#   tools/godot/cockpit-sheet.sh <out.jpg> [car,car,...]
cd "$(dirname "$0")/../.." || exit 1
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
ids=${2:-$(python3 -c "import json;print(','.join(c['id'] for c in json.load(open('godot/data/cars.json'))['cars'] if c.get('carClass')))")}
PAINT=1 CAR_ID=$ids VIEWS="0,-6" FOV=70 OUT=$D OFFSCREEN_TIMEOUT=240 tools/godot/offscreen.sh --path godot --resolution 960x540 res://tests/runner.tscn -- res://tests/cockpit_view.gd > "$D/log" 2>&1
grep -m3 "SCRIPT ERROR" "$D/log"
python3 -I - "$1" "$D" "$ids" <<'PY'
import json, os, sys
from PIL import Image, ImageDraw, ImageFont
out, D, ids = sys.argv[1], sys.argv[2], sys.argv[3].split(',')
cars = {c['id']: c for c in json.load(open('godot/data/cars.json'))['cars']}
F = ImageFont.load_default(15); W, H, N = 480, 270, min(4, len(ids))
sh = Image.new('RGB', (W * N, H * -(-len(ids) // N)), 'white'); d = ImageDraw.Draw(sh)
for i, k in enumerate(ids):
    x, y = i % N * W, i // N * H; f = f'{D}/cockpit_{k[:12]}_after_0.png' if len(k) < 12 or k[11] != '_' else f'{D}/cockpit_{k[:12]}after_0.png'
    f = f if os.path.exists(f) else f'{D}/cockpit_{k[:12]}_after_0.png'
    if os.path.exists(f): sh.paste(Image.open(f).convert('RGB').resize((W, H)), (x, y))
    t = f"{i + 1}. {cars[k]['name']}"; d.rectangle((x, y, x + d.textlength(t, F) + 8, y + 20), fill='black'); d.text((x + 4, y + 1), t, font=F, fill='white')
sh.save(out, quality=90); print(out, len(ids), 'cars')
PY
