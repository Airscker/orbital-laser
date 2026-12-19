# Orbital Laser

A Factorio 2.1 mod for Space Age: **one orbital laser cannon for your space platforms.** Park the
platform above any planet and the cannon finds the enemies down there, locks on and fires. Every
target is marked on the map, so you always know what it will hit next.

![Orbital laser cannon: on the platform, locking on, firing, the map markers and the cannon panel](docs/preview.jpg)

## How it works

- Research **Orbital laser** (red, green, military, blue and space science; after *Space platform
  thruster* and *Laser turret*). Craft the **Orbital laser cannon** anywhere (10 laser turrets,
  20 accumulators, 50 low density structures, 50 processing units), send it up like anything else
  (500 kg, two per rocket), and build it on any space platform. It can't be built on a planet.
- The cannon always works for the planet its platform is **parked above**. Fly the platform to
  another planet and it starts striking there. While the platform travels, it waits and keeps its
  charge; above a place that isn't a planet, it has nothing to do.
- **Power:** it charges like an accumulator, from power the rest of the platform doesn't need:
  50 MJ per shot, at most 5 MW (one shot every 10 s at the most). It never discharges back into
  the platform. The circuit network can read its charge (signal A), like an accumulator's.
- **Targets:** enemy nests, worms and moving enemies (biters, spitters, pentapods) in charted
  territory within 448 tiles of your radars and cargo landing pads. The nearest come first, and
  nests and worms go before wandering units at a similar distance. Demolishers are left alone
  unless you turn them on.
- **The shot:** a 2-second lock-on (a map setting) (a red reticle closes in on the target and you hear a low
  charge hum), then a beam from orbit deals **2500 laser damage to every enemy within 8 tiles**.
  Energy weapons damage research raises it, and higher-quality cannons store more energy and hit
  harder. A target that survives (a behemoth worm) stays first in line for the next shot.
- **Only enemies are hurt.** The blast only damages enemy creatures, never your buildings, other
  teams' or neutral entities. Forces with players are never targeted.

### Seeing what it's aiming at

- **On the map:** a red reticle marks the locked target, and amber reticles numbered 1–8 mark the
  queue. They are drawn at the size of the blast and the labels stay readable at any zoom.
- **In the world:** the same reticles on the ground, a red lock-on reticle that turns and closes in,
  then the beam and the impact.
- **Alerts:** every shot raises an alert that points at the strike, so you can click to look.
- **On the platform:** in alt mode the cannon shows its planet and either its charge or its target.
  Its status line says what it is doing ("Charging (64%) above Nauvis", "In transit…", "Locked on
  to Biter spawner on Nauvis").
- **Cannon panel** (open the cannon): planet, charge, targets in range, the next target with a map
  link and a live camera, shots and kills.

### Your choices

- **Per-planet switches** in the cannon panel turn strikes on or off for each planet, for all your
  cannons (for a peaceful Nauvis, for example).
- **Circuit condition:** choose a signal in the panel; while a wire is connected, the cannon only
  fires when that signal is above zero. Copy-paste and blueprints keep it.

## Balance

| | |
|---|---|
| Energy per shot | 50 MJ (startup setting) |
| Charging power | at most 5 MW, from spare power only (startup setting) |
| Fastest rate of fire | 1 shot / 10 s at full charging power |
| Lock-on time | 2 s (map setting) |
| Damage | 2500 laser per enemy in the blast, plus energy weapons research (map setting) |
| Blast radius | 8 tiles (map setting) |
| Range | 448 tiles from your radars and landing pads, charted ground only; 0 = all charted (map setting) |
| Size, health | 4×4, 2000 HP |

At these numbers one shot clears a nest cluster's spawners (350 HP) and small to big worms, and a
behemoth worm (3000 HP) takes two. Charging at the full 5 MW needs about 28 solar panels above
Nauvis; a platform with 10 panels fires about every 30 s.

## Settings

| Setting | Type | Default |
|---|---|---|
| Energy per shot (MJ) | startup | 50 |
| Maximum charging power (MW) | startup | 5 |
| Lock-on time (seconds) | map | 2 |
| Damage per shot | map | 2500 |
| Blast radius (tiles) | map | 8 |
| Targeting range (tiles, 0 = anywhere charted) | map | 448 |
| Target moving enemies | map | on |
| Target demolishers | map | off |

## For other mods

```lua
remote.call("orbital-laser", "cannon", unit_number)          -- status, planet, charge, shots, kills, target
remote.call("orbital-laser", "site", "player", "nauvis")      -- targets in range and the queue
remote.call("orbital-laser", "set_planet_enabled", "player", "nauvis", false)
```

Cannons built by script need `raise_built = true`. So do radars and cargo landing pads, or the
cannon won't count them until the next time mods change.

## Performance

The mod is built to stay out of the way on big maps:

- Radars and landing pads are tracked as they are built and removed; the map is never searched for them.
- Their ranges are merged once into a set of chunks (rebuilt only when a radar comes or goes), so a
  chunk covered by ten radars is still searched once.
- The search walks those chunks a few dozen per tick and keeps only the best few candidates as it
  goes. It repeats every 30 s, or sooner when the queue runs low.
- Settings are read once; the cannon's status and label are only rewritten when they change.

`tools/bench.sh` measures it. It uses a 1281 × 1281-tile charted Nauvis with 240 spawners, 120 worms,
1200 biters and 25 radars whose ranges overlap, plus 3 cannons firing at the default rate. It times
every tick for a minute, and again without cannons. On an M1 Max:

| Added by the mod, per tick | 1.0.0 before tuning | now |
|---|---|---|
| Mean | 0.19–0.27 ms | 0.03–0.04 ms |
| 99th percentile | 2.3–3.6 ms | 0.05 ms |
| Worst tick | 6.0 ms | 0.2–0.3 ms |

Both runs fired the same 27 shots and killed the same 251 enemies.

## Development

```
orbital-laser/              the mod (what ships)
  prototypes/               cannon (an accumulator that never discharges), effects, technology
  script/                   targeting, cannon state machine, GUI
tools/render.py             ray-traced cannon sprites, shadow and glow; beam, impact, reticles, icon,
                            technology art and thumbnail
tools/make_sounds.py        the four synthesised sounds (needs ffmpeg)
tools/run_tests.sh          headless in-game integration test, in a throwaway profile
tools/bench.sh              times the mod on a busy late-game map (see Performance)
tools/showcase.sh           opens the game on a demo scene and takes the README screenshots
tools/build_release.sh      builds dist/orbital-laser_<version>.zip
tests/ol-tests/             the test, benchmark and showcase scenarios
```

All art and sound is original: rendered and synthesised by the scripts in `tools/`. The circuit
connector and the open/close and accumulator hum sounds are the vanilla ones every machine shares.

## License

MIT
