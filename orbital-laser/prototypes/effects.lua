-- Script-drawn visuals and sounds. Everything here is original: rendered by tools/render.py and
-- synthesised by tools/make_sounds.py.
local G = "__orbital-laser__/graphics/"
local S = "__orbital-laser__/sound/"
local M = require("graphics.entity.cannon.sprite-meta")

local function sound(name, file, volume, distance)
  return {type = "sound", name = name, category = "game-effect", audible_distance_modifier = distance or 1,
    variations = {{filename = S .. file, volume = volume}}}
end

data:extend({
  -- The beam from orbit: 8 frames, 2 x 8 tiles; the script stretches it up into the sky.
  {type = "animation", name = "ol-beam", filename = G .. "entity/beam/orbital-beam.png",
    width = 128, height = 512, frame_count = 8, line_length = 8, scale = 0.5, animation_speed = 0.5,
    draw_as_glow = true, blend_mode = "additive", priority = "high"},
  -- Impact flash and shock ring: 16 frames, 4 x 4 tiles at scale 1 (stretched to the blast radius).
  {type = "animation", name = "ol-impact", filename = G .. "entity/beam/orbital-impact.png",
    width = 256, height = 256, frame_count = 16, line_length = 4, scale = 0.5, animation_speed = 0.4,
    draw_as_glow = true, blend_mode = "additive", priority = "high"},
  -- The cannon fully charged (drawn by the script while it waits or locks on).
  {type = "animation", name = "ol-cannon-ready", filename = G .. "entity/cannon/cannon-ready-glow.png",
    width = M.width, height = M.height, frame_count = 1, scale = 0.5,
    draw_as_glow = true, blend_mode = "additive", priority = "high"},

  -- Target markers: world and map.
  {type = "sprite", name = "ol-reticle-locked", filename = G .. "reticle/locked.png", size = 256, flags = {"gui-icon"}},
  {type = "sprite", name = "ol-reticle-queued", filename = G .. "reticle/queued.png", size = 256, flags = {"gui-icon"}},
  {type = "sprite", name = "ol-marker-locked", filename = G .. "reticle/locked-small.png", size = 64, flags = {"gui-icon"}},
  {type = "sprite", name = "ol-marker-queued", filename = G .. "reticle/queued-small.png", size = 64, flags = {"gui-icon"}},

  sound("ol-lock-on", "lock-on.ogg", 0.45, 0.8),
  sound("ol-fire", "fire.ogg", 0.6, 1),
  sound("ol-beam", "beam.ogg", 0.55, 1),
  sound("ol-impact", "impact.ogg", 0.8, 1),

  -- An invisible anchor at the strike point, so the "fired" alert can point at the spot.
  {type = "simple-entity-with-force", name = "ol-strike-site", icons = {{icon = G .. "icons/orbital-laser-cannon.png", icon_size = 64}},
    flags = {"not-on-map", "placeable-off-grid", "not-blueprintable", "not-deconstructable", "not-flammable", "no-copy-paste", "not-upgradable"},
    hidden = true, collision_mask = {layers = {}}, selectable_in_game = false, max_health = 1,
    is_military_target = false, picture = util.empty_sprite()},
})
