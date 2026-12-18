return {
  NAME = "ol-orbital-laser-cannon",
  STRIKE_SITE = "ol-strike-site",
  UPDATE = 15,            -- ticks between cannon updates
  LOCK_TICKS = 120,       -- lock-on time before the shot: the reticle closes in for 2 s
  BEAM_TICKS = 45,        -- how long the beam stays visible
  DAMAGE_DELAY = 6,       -- the beam reaches the ground a moment after it appears
  SCAN_INTERVAL = 300,    -- each planet's target list is refreshed every 5 s while a cannon is above it
  QUEUE_SIZE = 8,         -- queued targets shown on the map, per planet
  ALERT_TICKS = 60 * 20,  -- the "fired" alert points at the strike for 20 s
  -- Stationary targets go first when they are about as close as a moving one.
  PRIORITY = {["unit-spawner"] = 64, ["turret"] = 32},
  LOCKED_COLOUR = {r = 1, g = 0.24, b = 0.16, a = 1},
  QUEUED_COLOUR = {r = 1, g = 0.72, b = 0.16, a = 1},
}
