#!/bin/bash
# Cuts the merged steering wheels out of the installed class cars (class-cars.json "wheel"), all at once.
#   tools/godot/cut-wheels.sh [car id ...]      WHY=1: the pieces round each hub that stay
cd "$(dirname "$0")/../.." || exit 1
python3 - "$@" <<'PY' | xargs -P 5 -d '\n' -I{} sh -c '{}'
import json, os, shlex, sys
for k, c in json.load(open('tools/godot/class-cars.json'))['cars'].items():
    if 'wheel' in c and (len(sys.argv) < 2 or k in sys.argv[1:]):
        f = [p for p in (f'godot/assets/cars/{k}/{n}.glb' for n in ('cockpit', 'lod0', 'lod1')) if os.path.exists(p)]
        print(f"node tools/godot/cut-wheel.mjs {shlex.quote(json.dumps(c['wheel']))} {' '.join(f)} 2>&1 | grep -E '^.wheel|Error' | sed 's/^/{k} /'")
PY
