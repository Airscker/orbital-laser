-- Map settings, read once and cached until one of them changes (reading settings.global is an
-- API call that builds a table each time). The cache is derived from the settings alone, so it is
-- the same on every machine in multiplayer.
local Config = {}
local cache

local function read()
  local g = settings.global
  local units, demolishers = g["ol-target-units"].value, g["ol-target-demolishers"].value
  local target_types = {"unit-spawner", "turret"}
  if units then
    target_types[#target_types + 1] = "unit"
    target_types[#target_types + 1] = "spider-unit"
  end
  if demolishers then target_types[#target_types + 1] = "segmented-unit" end
  -- Units are always hurt by the blast (they guard their nests); demolishers only when targeted.
  local damage_types = {"unit-spawner", "turret", "unit", "spider-unit"}
  if demolishers then damage_types[#damage_types + 1] = "segmented-unit" end
  return {
    range = g["ol-range"].value,
    blast_radius = g["ol-blast-radius"].value,
    damage = g["ol-damage"].value,
    lock_ticks = math.max(1, math.floor(g["ol-lock-time"].value * 60 + 0.5)),
    target_types = target_types,
    damage_types = damage_types,
  }
end

function Config.get()
  if not cache then cache = read() end
  return cache
end

function Config.reset() cache = nil end

return Config
