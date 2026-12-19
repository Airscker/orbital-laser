return {
  NAME = "ol-orbital-laser-cannon",
  STRIKE_SITE = "ol-strike-site",
  UPDATE = 15,            -- ticks between cannon updates
  BEAM_TICKS = 45,        -- how long the beam stays visible
  DAMAGE_DELAY = 6,       -- the beam reaches the ground a moment after it appears
  SCAN_INTERVAL = 1800,   -- each planet's target list is refreshed every 30 s while a cannon is above it,
  RESCAN_DELAY = 60,      -- or 1 s after fewer than two targets are left to claim
  QUEUE_SIZE = 8,         -- queued targets shown on the map, per planet
  ALERT_TICKS = 60 * 20,  -- the "fired" alert points at the strike for 20 s
  -- Stationary targets go first when they are about as close as a moving one.
  PRIORITY = {["unit-spawner"] = 64, ["turret"] = 32},
  LOCKED_COLOUR = {r = 1, g = 0.24, b = 0.16, a = 1},
  QUEUED_COLOUR = {r = 1, g = 0.72, b = 0.16, a = 1},
}
