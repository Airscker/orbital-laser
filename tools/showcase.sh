#!/bin/bash
# Opens the game (with graphics) on the showcase scenario in a throwaway profile and takes the
# README screenshots. They are written to $WORK/write/script-output; the game then pauses in map
# view. Quit the game when done.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FACTORIO="${FACTORIO:-$HOME/Library/Application Support/Steam/steamapps/common/Factorio/factorio.app/Contents/MacOS/factorio}"
WORK="${WORK:-$(mktemp -d "${TMPDIR:-/tmp}/ol-show.XXXXXX")}"
mkdir -p "$WORK/mods" "$WORK/write"
ln -sf "$ROOT/orbital-laser" "$WORK/mods/orbital-laser"
ln -sf "$ROOT/tests/ol-tests" "$WORK/mods/ol-tests"
printf '[path]\nread-data=__PATH__system-read-data__\nwrite-data=%s\n[general]\nlocale=%s\n' "$WORK/write" "${LOCALE:-en}" > "$WORK/config.ini"
cat > "$WORK/mods/mod-list.json" <<JSON
{"mods":[{"name":"base","enabled":true},{"name":"elevated-rails","enabled":true},{"name":"quality","enabled":true},
{"name":"recycler","enabled":true},{"name":"space-age","enabled":true},{"name":"orbital-laser","enabled":true},{"name":"ol-tests","enabled":true}]}
JSON
echo "work: $WORK"
SteamAppId=427520 SteamGameId=427520 exec "$FACTORIO" --config "$WORK/config.ini" --mod-directory "$WORK/mods" --load-scenario ol-tests/${SCENARIO:-showcase} --window-size 1600x1000 > "$WORK/out.log" 2>&1
