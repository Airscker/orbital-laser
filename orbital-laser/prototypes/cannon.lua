-- The orbital laser cannon. It is an accumulator that never discharges: it charges from the
-- platform's spare power (like any accumulator, after every other machine is served), and the
-- script empties it when it fires. That keeps power, charge and the circuit charge signal native.
--
-- All sprites are original renders from tools/render.py.
local NAME = "ol-orbital-laser-cannon"
local G = "__orbital-laser__/graphics/"
local M = require("graphics.entity.cannon.sprite-meta")
local shot_mj = settings.startup["ol-shot-energy"].value
local rate_mw = settings.startup["ol-charge-rate"].value

local function layer(file, extra)
  local l = {filename = G .. "entity/cannon/" .. file, priority = "high", width = M.width, height = M.height,
    shift = M.shift, scale = 0.5}
  for k, v in pairs(extra or {}) do l[k] = v end
  return l
end
local shadow = {filename = G .. "entity/cannon/cannon-shadow.png", priority = "high", width = M.shadow_width,
  height = M.shadow_height, shift = M.shadow_shift, scale = 0.5, draw_as_shadow = true}

local icons = {{icon = G .. "icons/orbital-laser-cannon.png", icon_size = 64}}

data:extend({
  {
    type = "accumulator",
    name = NAME,
    icons = icons,
    flags = {"placeable-player", "player-creation"},
    minable = {mining_time = 1, result = NAME},
    max_health = 2000,
    corpse = "big-remnants",
    dying_explosion = "big-explosion",
    collision_box = {{-1.8, -1.8}, {1.8, 1.8}},
    selection_box = {{-2, -2}, {2, 2}},
    drawing_box_vertical_extension = 2,
    -- Space platforms are the only surfaces without air.
    surface_conditions = {{property = "pressure", min = 0, max = 0}},
    resistances = {{type = "impact", percent = 50}, {type = "fire", percent = 50}},
    energy_source = {
      type = "electric",
      buffer_capacity = shot_mj .. "MJ",
      usage_priority = "tertiary",
      input_flow_limit = rate_mw .. "MW",
      output_flow_limit = "0W",
    },
    chargable_graphics = {
      picture = {layers = {layer("cannon.png"), shadow}},
      charge_animation = {layers = {
        layer("cannon.png", {frame_count = 1, repeat_count = M.frames}),
        layer("cannon-charge-glow.png", {frame_count = M.frames, line_length = M.line_length,
          animation_speed = 0.35, draw_as_glow = true, blend_mode = "additive"}),
        util.merge({shadow, {frame_count = 1, repeat_count = M.frames}}),
      }},
      charge_cooldown = 30,
      charge_light = {intensity = 0.35, size = 9, shift = {0, -1.2}, color = {1, 0.25, 0.15}},
    },
    circuit_connector = circuit_connector_definitions.create_single(universal_connector_template,
      {variation = 26, main_offset = util.by_pixel(40, 40), shadow_offset = util.by_pixel(44, 46), show_shadow = true}),
    circuit_wire_max_distance = default_circuit_wire_max_distance,
    default_output_signal = {type = "virtual", name = "signal-A"},
    impact_category = "metal-large",
    open_sound = {filename = "__base__/sound/open-close/electric-large-open.ogg", volume = 0.6},
    close_sound = {filename = "__base__/sound/open-close/electric-large-close.ogg", volume = 0.6},
    working_sound = {
      main_sounds = {{
        sound = {filename = "__base__/sound/accumulator-working.ogg", volume = 0.35, audible_distance_modifier = 0.6},
        match_volume_to_activity = true,
        activity_to_volume_modifiers = {offset = 2, inverted = true},
        fade_in_ticks = 4, fade_out_ticks = 20,
      }},
      max_sounds_per_prototype = 2,
    },
  },
  {
    type = "item",
    name = NAME,
    icons = icons,
    subgroup = "space-platform",
    order = "z[orbital-laser-cannon]",
    place_result = NAME,
    stack_size = 5,
    weight = 500 * kg,
  },
  {
    type = "recipe",
    name = NAME,
    enabled = false,
    energy_required = 30,
    ingredients = {
      {type = "item", name = "laser-turret", amount = 10},
      {type = "item", name = "accumulator", amount = 20},
      {type = "item", name = "low-density-structure", amount = 50},
      {type = "item", name = "processing-unit", amount = 50},
    },
    results = {{type = "item", name = NAME, amount = 1}},
  },
})
