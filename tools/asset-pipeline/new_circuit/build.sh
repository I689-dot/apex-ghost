#!/usr/bin/env bash
# Valle Serena (docs/prompts/new-circuit.md): the layout, its data and first collision, the optimised racing line.
#   tools/asset-pipeline/new_circuit/build.sh [work_dir]    (then: HZ=60 godot ... -s tests/ailap.gd -- <its layout index>)
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../../.." && pwd)"
work="${1:-$(mktemp -d)}"
python3 "$here/layout.py" "$work"
python3 "$here/data.py" "$work/layout.json"
cd "$root"
TRACK_FILE=godot/data/tracks/valle_serena.json TRACK_ROOT=godot RACELINE_OUT=godot/data/racelines \
  corepack pnpm tsx tools/sim/raceline.ts --track valle_serena | grep -E "min lap time|wrote"
echo "work files: $work"
