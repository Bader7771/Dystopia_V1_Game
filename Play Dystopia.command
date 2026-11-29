#!/bin/bash
# Double-click to play. Uses the Godot 4.7 install on this Mac.
cd "$(dirname "$0")"
GODOT="$(command -v godot || true)"
[ -z "$GODOT" ] && GODOT="/Applications/Godot.app/Contents/MacOS/Godot"
exec "$GODOT" --path . "$@"
