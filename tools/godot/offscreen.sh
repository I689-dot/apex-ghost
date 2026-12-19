#!/bin/bash
# Godot rendered on the GPU into a display that exists only in memory: no window on the user's screen, no sound (the
# user, 2026-12-19). Same arguments as godot. Each run has its own display, so several can run at once.
#   tools/godot/offscreen.sh --path godot --resolution 1280x720 res://tests/runner.tscn -- res://tests/<test>.gd
# Xvfb without installing it: apt-get download xvfb; dpkg -x xvfb_*.deb ~/.local/opt/xvfb (or XVFB=<path>).
set -u
G=${GODOT_BIN:-$HOME/.local/opt/godot/godot}; D=$(mktemp -d)
"${XVFB:-$HOME/.local/opt/xvfb/usr/bin/Xvfb}" -displayfd 3 -screen 0 ${OFFSCREEN_SIZE:-1920x1080}x24 -nolisten tcp -noreset 3>"$D/n" 2>"$D/log" & X=$!
trap 'kill $X 2>/dev/null; rm -rf "$D"' EXIT
while [ ! -s "$D/n" ]; do kill -0 $X 2>/dev/null || { echo "no virtual display:"; cat "$D/log"; exit 1; }; sleep 0.05; done
unset WAYLAND_DISPLAY APEX_SCREEN
# (a memory-only display has no DRI3: Mesa copies the finished frames to it)
DISPLAY=":$(cat "$D/n")" MESA_VK_WSI_DEBUG=sw "$G" --display-driver x11 --audio-driver Dummy "$@"
