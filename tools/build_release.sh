#!/bin/bash
# Builds dist/orbital-laser_<version>.zip in the layout the mod portal expects.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION=$(python3 -c "import json,sys; print(json.load(open(sys.argv[1]))['version'])" "$ROOT/orbital-laser/info.json")
NAME="orbital-laser_$VERSION"
STAGE="$(mktemp -d)"
mkdir -p "$ROOT/dist"
cp -R "$ROOT/orbital-laser" "$STAGE/$NAME"
find "$STAGE/$NAME" -name ".DS_Store" -delete
rm -f "$ROOT/dist/$NAME.zip"
(cd "$STAGE" && zip -qr -X "$ROOT/dist/$NAME.zip" "$NAME")
rm -rf "$STAGE"
echo "built dist/$NAME.zip ($(du -h "$ROOT/dist/$NAME.zip" | cut -f1))"
