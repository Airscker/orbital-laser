#!/bin/bash
# Runs the headless in-game integration test against the local Factorio install.
# Uses a throwaway profile under $TMPDIR, so your saves, settings and mod list are untouched.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FACTORIO="${FACTORIO:-$HOME/Library/Application Support/Steam/steamapps/common/Factorio/factorio.app/Contents/MacOS/factorio}"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/ol-test.XXXXXX")"
mkdir -p "$WORK/mods" "$WORK/write"
ln -s "$ROOT/orbital-laser" "$WORK/mods/orbital-laser"
ln -s "$ROOT/tests/ol-tests" "$WORK/mods/ol-tests"
printf '[path]\nread-data=__PATH__system-read-data__\nwrite-data=%s\n' "$WORK/write" > "$WORK/config.ini"
cat > "$WORK/mods/mod-list.json" <<JSON
{"mods":[{"name":"base","enabled":true},{"name":"elevated-rails","enabled":true},{"name":"quality","enabled":true},
{"name":"recycler","enabled":true},{"name":"space-age","enabled":true},{"name":"orbital-laser","enabled":true},{"name":"ol-tests","enabled":true}]}
JSON
set +e
"$FACTORIO" --config "$WORK/config.ini" --mod-directory "$WORK/mods" --test-scenario ol-tests/integration --test-ticks 20000 > "$WORK/out.log" 2>&1
code=$?
set -e
grep -E "OLTEST|Error|error" "$WORK/out.log" | sed 's/.*OLTEST /  /'
echo "log: $WORK/out.log"
exit $code
