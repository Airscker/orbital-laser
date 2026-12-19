#!/bin/bash
# Times the mod on a busy late-game map (tests/ol-tests/scenarios/bench): 1281 x 1281 charted tiles
# with 120 nests at fixed spots (240 spawners, 120 worms, 1200 biters), 25 radars with overlapping ranges, and 3 cannons
# firing at the default rate. The scenario logs the length of every tick; this script reports the
# mean, the 99th percentile and the worst tick, for the mod and for a run without cannons, so the
# difference is what the mod costs.
#
#   tools/bench.sh                          # the mod in this repo
#   MOD=/path/to/orbital-laser tools/bench.sh   # another copy, e.g. an older commit
#   TICKS=7200 tools/bench.sh               # a longer run (default 3600 = 1 minute)
#
# Uses a throwaway profile under $TMPDIR, so your saves, settings and mod list are untouched.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MOD="${MOD:-$ROOT/orbital-laser}"
TICKS="${TICKS:-3600}"
FACTORIO="${FACTORIO:-$HOME/Library/Application Support/Steam/steamapps/common/Factorio/factorio.app/Contents/MacOS/factorio}"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/ol-bench.XXXXXX")"
mkdir -p "$WORK/mods" "$WORK/write"
ln -s "$MOD" "$WORK/mods/orbital-laser"
ln -s "$ROOT/tests/ol-tests" "$WORK/mods/ol-tests"
printf '[path]\nread-data=__PATH__system-read-data__\nwrite-data=%s\n' "$WORK/write" > "$WORK/config.ini"
cat > "$WORK/mods/mod-list.json" <<JSON
{"mods":[{"name":"base","enabled":true},{"name":"elevated-rails","enabled":true},{"name":"quality","enabled":true},
{"name":"recycler","enabled":true},{"name":"space-age","enabled":true},{"name":"orbital-laser","enabled":true},{"name":"ol-tests","enabled":true}]}
JSON

run() { # $1 = label, $2 = test arg
  "$FACTORIO" --config "$WORK/config.ini" --mod-directory "$WORK/mods" --test-scenario ol-tests/bench \
    --test-arg "$2" --test-ticks $((TICKS + 2200)) > "$WORK/$1.log" 2>&1 || true
}
run cannons cannons
run baseline baseline

python3 - "$WORK" "$TICKS" <<'PY'
import sys, re
work, ticks = sys.argv[1], int(sys.argv[2])
def load(name):
    t, info = [], []
    for line in open(f"{work}/{name}.log"):
        m = re.search(r"OLPROF Duration: ([\d.]+)ms", line)
        if m: t.append(float(m.group(1)))
        elif "OLBENCH" in line: info.append(line.split("OLBENCH ", 1)[1].strip())
    return t[:ticks], info
def stats(t):
    s = sorted(t); n = len(s)
    return sum(s) / n, s[int(n * 0.99)], s[-1], n
c, ci = load("cannons"); b, _ = load("baseline")
for line in ci[:1] + ci[-1:]: print("  " + line)
for label, t in (("with cannons", c), ("baseline", b)):
    mean, p99, worst, n = stats(t)
    print(f"  {label:13s} {n} ticks: mean {mean:.3f} ms, p99 {p99:.3f} ms, worst {worst:.3f} ms")
cm, cp, cw, _ = stats(c); bm, bp, bw, _ = stats(b)
print(f"  mod cost      mean {cm - bm:+.3f} ms, p99 {cp - bp:+.3f} ms, worst {cw - bw:+.3f} ms per tick")
PY
echo "  logs: $WORK"
