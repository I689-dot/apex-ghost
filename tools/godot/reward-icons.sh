#!/usr/bin/env bash
# The phone's reward pictures and the career rivals' helmets (godot/assets_static/ui/rewards/*.png), rendered by
# godot/tests/reward_icons.gd (in tests/runner.tscn: it reads Progression.RIVALS) in a small window (on screen
# APEX_SCREEN, default 1: the LG) for a few seconds.
set -euo pipefail
here="$(cd "$(dirname "$0")/../.." && pwd)"
godot="${GODOT:-$HOME/.local/opt/godot/godot}"
cd "$here/godot"
"$godot" --path . --screen "${APEX_SCREEN:-1}" --resolution 320x320 res://tests/runner.tscn -- res://tests/reward_icons.gd
"$godot" --headless --path . --import >/dev/null 2>&1
