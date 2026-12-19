-- One cannon: where it is, whether it may fire, charge, lock-on and the shot itself.
--
-- States, re-evaluated every C.UPDATE ticks:
--   not-platform / transit / no-planet / planet-off / circuit-off   idle, keeps its charge
--   charging     above a planet, filling up from spare platform power
--   scanning / no-targets / ready                                   full, waiting for a target
--   locked       a target is claimed; after the lock-on time (map setting) the beam fires
local C = require("script.constants")
local T = require("script.targets")
local Config = require("script.config")
local K = {}

local base_buffer = settings.startup["ol-shot-energy"].value * 1e6

local function destroy(obj) if obj and obj.valid then obj.destroy() end end

function K.register(entity, tags)
  local c = {entity = entity, id = entity.unit_number, status = "charging", shots = 0, kills = 0, r = {}}
  if tags and tags.ol_signal then c.signal = tags.ol_signal end
  storage.cannons[c.id] = c
  script.register_on_object_destroyed(entity)
  c.label = rendering.draw_text{text = "", surface = entity.surface, target = {entity = entity, offset = {0, -3.6}},
    only_in_alt_mode = true, use_rich_text = true, alignment = "center", scale = 1.1, color = {1, 1, 1}}
  c.ready = rendering.draw_animation{animation = "ol-cannon-ready", surface = entity.surface,
    target = {entity = entity, offset = {0, -1.05}}, render_layer = "higher-object-under", visible = false}
  K.update(c, game.tick)
  return c
end

local function cancel_lock(c)
  for _, obj in pairs(c.r) do destroy(obj) end
  c.r = {}
  if c.target_id and c.site then T.release(c.site, c.target_id) end
  c.target, c.target_id, c.fire_tick = nil, nil, nil
end
K.cancel_lock = cancel_lock

function K.remove(id)
  local c = storage.cannons[id]
  if not c then return end
  cancel_lock(c)
  destroy(c.label)
  destroy(c.ready)
  storage.cannons[id] = nil
end

-- Where the cannon is: "orbit" with the planet's surface, or why it can't fire.
local function locate(e)
  local platform = e.surface.platform
  if not platform then return "not-platform" end
  local loc = platform.space_location
  if not loc then return "transit" end
  local planet = game.planets[loc.name]
  local surface = planet and planet.surface
  if not surface then return "no-planet", nil, loc.name end
  return "orbit", surface, loc.name
end
K.locate = locate

-- Circuit condition: with a signal chosen and a wire connected, fire only while it is above zero.
local function circuit_allows(c)
  if not c.signal then return true end
  local e = c.entity
  local red = e.get_circuit_network(defines.wire_connector_id.circuit_red)
  local green = e.get_circuit_network(defines.wire_connector_id.circuit_green)
  if not (red or green) then return true end
  local v = 0
  if red then v = v + red.get_signal(c.signal) end
  if green then v = v + green.get_signal(c.signal) end
  return v > 0
end

function K.planet_enabled(force, planet)
  local off = storage.disabled[force.index]
  return not (off and off[planet])
end

local function blast_radius() return Config.get().blast_radius end
local function lock_ticks() return Config.get().lock_ticks end

-- Lock-on ---------------------------------------------------------------------------------------
local function lock(c, target, id, tick)
  local e, surface, force = c.entity, target.surface, c.entity.force
  local d = blast_radius() * 2
  c.lock_ticks = c.lock_ticks or lock_ticks()
  c.target, c.target_id, c.lock_tick, c.fire_tick = target, id, tick, tick + c.lock_ticks
  local args = {surface = surface, target = target, forces = {force}}
  local function with(t) for k, v in pairs(args) do t[k] = v end return t end
  c.r = {
    reticle = rendering.draw_sprite(with{sprite = "ol-reticle-locked", sprite_width = d * 1.6, sprite_height = d * 1.6,
      render_layer = "selection-box"}),
    ring = rendering.draw_circle(with{color = {r = 0.8, g = 0.12, b = 0.06, a = 0.5}, radius = d / 2, width = 3,
      draw_on_ground = true}),
    map = rendering.draw_sprite(with{sprite = "ol-reticle-locked", sprite_width = d, sprite_height = d, render_mode = "chart"}),
    map_label = rendering.draw_text(with{text = "[img=ol-marker-locked]", render_mode = "chart", scale_with_zoom = true,
      scale = 3, use_rich_text = true, alignment = "center", vertical_alignment = "middle", color = C.LOCKED_COLOUR,
      blink_interval = 20}),
    glow = rendering.draw_light(with{sprite = "utility/light_small", scale = d / 6, intensity = 0.25,
      color = {r = 1, g = 0.3, b = 0.2}}),
  }
  storage.locking[c.id] = true
  surface.play_sound{path = "ol-lock-on", position = target.position}
  e.surface.play_sound{path = "ol-lock-on", position = e.position}
end

-- The reticle closes in and turns while the cannon locks on.
function K.animate_lock(c, tick)
  local r = c.r.reticle
  if not (r and r.valid and c.fire_tick) then return false end
  local p = math.min(1, (tick - c.lock_tick) / (c.lock_ticks or lock_ticks()))
  local d = blast_radius() * 2 * (1.6 - 0.6 * (1 - (1 - p) ^ 3))
  r.sprite_width, r.sprite_height = d, d
  r.orientation = 0.25 * (1 - p) ^ 2
  if c.r.glow and c.r.glow.valid then c.r.glow.intensity = 0.25 + 0.6 * p end
  return true
end

-- The shot ------------------------------------------------------------------------------------
local BEAM_HEIGHT = 48 -- tiles of beam above the target; it rises off screen

local function fire(c, tick)
  local e, target = c.entity, c.target
  local surface, pos, force = target.surface, target.position, e.force
  local radius = blast_radius()
  local damage = Config.get().damage
    * (1 + force.get_ammo_damage_modifier("laser"))
    * (e.electric_buffer_size / base_buffer) -- higher quality cannons store bigger shots
  e.energy = 0

  -- On the planet: the beam, the impact flash, light and sound.
  local beam = rendering.draw_animation{animation = "ol-beam", surface = surface,
    target = {x = pos.x, y = pos.y - BEAM_HEIGHT / 2}, x_scale = 1.6, y_scale = BEAM_HEIGHT / 8,
    time_to_live = C.BEAM_TICKS, render_layer = "air-object", animation_speed = 0.5}
  storage.beams[#storage.beams + 1] = {obj = beam, start = tick, base = 1.6}
  local flash = radius * 2 * 1.25 / 4
  rendering.draw_animation{animation = "ol-impact", surface = surface, target = pos, x_scale = flash, y_scale = flash,
    animation_frame = 0, animation_speed = 0.4, time_to_live = 40, render_layer = "explosion"}
  rendering.draw_light{sprite = "utility/light_medium", surface = surface, target = pos, scale = radius / 2,
    intensity = 1, color = {r = 1, g = 0.45, b = 0.3}, time_to_live = 50}
  surface.play_sound{path = "ol-beam", position = pos}

  -- On the platform: the discharge.
  e.surface.play_sound{path = "ol-fire", position = e.position}
  rendering.draw_animation{animation = "ol-impact", surface = e.surface, target = {entity = e, offset = {0, -1.3}},
    x_scale = 0.9, y_scale = 0.9, animation_frame = 0, animation_speed = 0.4, time_to_live = 40, render_layer = "air-object"}
  rendering.draw_light{sprite = "utility/light_medium", surface = e.surface, target = e, scale = 2, intensity = 0.8,
    color = {r = 1, g = 0.4, b = 0.3}, time_to_live = 30}

  -- Damage lands a few ticks later, when the beam reaches the ground.
  storage.pending[#storage.pending + 1] = {tick = tick + C.DAMAGE_DELAY, surface = surface, position = pos,
    force = force, damage = damage, radius = radius, cannon = c.id, site = c.site, target_id = c.target_id}

  -- Alert every player of the force, pointing at the strike.
  local site_entity = surface.create_entity{name = C.STRIKE_SITE, position = pos, force = force}
  if site_entity then
    storage.strike_sites[#storage.strike_sites + 1] = {entity = site_entity, expires = tick + C.ALERT_TICKS}
    local msg = {"ol-alert.fired", c.planet, target.localised_name}
    for _, player in pairs(force.connected_players) do
      player.add_custom_alert(site_entity, {type = "item", name = C.NAME}, msg, true)
    end
  end
  c.shots = c.shots + 1
  -- The target stays reserved until the damage lands, so it isn't queued again under the beam.
  c.target_id = nil
  cancel_lock(c)
end

-- Called from control.lua once the beam has reached the ground. Only enemy creatures are hurt.
function K.apply_damage(p)
  local surface = p.surface
  if not surface.valid then return end
  local forces = T.target_forces(p.force)
  local kills = 0
  if #forces > 0 then
    for _, victim in pairs(surface.find_entities_filtered{position = p.position, radius = p.radius,
        force = forces, type = T.damage_types()}) do
      if victim.valid and victim.is_entity_with_health then
        victim.damage(p.damage, p.force, "laser")
        if not victim.valid then kills = kills + 1 end
      end
    end
  end
  surface.create_entity{name = "medium-scorchmark-tintable", position = p.position}
  surface.play_sound{path = "ol-impact", position = p.position}
  local c = storage.cannons[p.cannon]
  if c then c.kills = c.kills + kills end
  if p.site and p.target_id then T.release(p.site, p.target_id) end
end

-- Status ----------------------------------------------------------------------------------------
local DIODE = defines.entity_status_diode
local STATUS = {
  ["not-platform"] = DIODE.red, transit = DIODE.yellow, ["no-planet"] = DIODE.yellow, ["planet-off"] = DIODE.red,
  ["circuit-off"] = DIODE.red, charging = DIODE.yellow, scanning = DIODE.yellow, ["no-targets"] = DIODE.yellow,
  ready = DIODE.green, locked = DIODE.green,
}

local function planet_text(planet) return planet and ("[planet=" .. planet .. "]") or "" end

function K.status_caption(c)
  local s = c.status
  local planet = c.planet and {"space-location-name." .. c.planet} or ""
  if s == "charging" then return {"ol-status.charging", planet, math.floor(c.charge * 100)} end
  if s == "locked" and c.target and c.target.valid then return {"ol-status.locked", c.target.localised_name, planet} end
  return {"ol-status." .. s, planet}
end

local function show_status(c)
  local e = c.entity
  -- Only touch the entity and the label when what they show has changed.
  local key = c.status .. "|" .. (c.planet or "") .. "|" .. math.floor(c.charge * 100) .. "|" .. (c.target_id or "") .. "|" .. tostring(c.charge >= 0.999)
  if key == c.shown then return end
  c.shown = key
  e.custom_status = {diode = STATUS[c.status] or DIODE.yellow, label = K.status_caption(c)}
  local text = planet_text(c.planet)
  if c.status == "locked" and c.target and c.target.valid then
    text = text .. " [img=ol-marker-locked] [entity=" .. c.target.name .. "]"
  elseif c.status == "charging" then
    text = text .. " " .. math.floor(c.charge * 100) .. "%"
  elseif c.status == "ready" then
    text = text .. " [img=ol-marker-queued]"
  elseif c.status == "transit" then
    text = "…"
  end
  if c.label.valid then c.label.text = text end
  if c.ready.valid then c.ready.visible = c.charge >= 0.999 end
end

-- Update ----------------------------------------------------------------------------------------
function K.update(c, tick)
  local e = c.entity
  if not e.valid then K.remove(c.id) return end
  local where, surface, planet = locate(e)
  local force = e.force
  c.planet = planet
  c.charge = e.electric_buffer_size > 0 and e.energy / e.electric_buffer_size or 0
  local status = where
  if where == "orbit" then
    if not K.planet_enabled(force, planet) then status = "planet-off"
    elseif not circuit_allows(c) then status = "circuit-off"
    else status = "active" end
  end

  if status ~= "active" then
    if c.target_id then cancel_lock(c) end
    c.site = nil
    c.status = status
    return show_status(c)
  end

  local site = T.get_site(force, surface)
  if c.site and c.site ~= site then cancel_lock(c) end
  c.site = site
  site.active_until = tick + C.UPDATE * 3

  if c.target_id then
    if not c.target.valid then
      -- Killed by something else while we locked on: take the next target, with a short re-lock.
      cancel_lock(c)
      local t, id = T.claim(site, c.id)
      if t then
        c.lock_ticks = math.max(1, math.floor(lock_ticks() / 2))
        lock(c, t, id, tick)
      end
    elseif tick >= c.fire_tick then
      fire(c, tick)
      c.charge = 0
    end
  elseif c.charge >= 0.999 then
    local t, id = T.claim(site, c.id)
    if t then
      c.lock_ticks = lock_ticks()
      lock(c, t, id, tick)
    end
  end

  if c.target_id then c.status = "locked"
  elseif c.charge < 0.999 then c.status = "charging"
  elseif not site.scanned then c.status = "scanning"
  elseif T.peek(site) then c.status = "ready"
  else c.status = "no-targets" end
  show_status(c)
end

-- Fast checks between updates, so the shot lands on time.
function K.tick_locks(tick)
  for id in pairs(storage.locking) do
    local c = storage.cannons[id]
    if not (c and c.target_id) then
      storage.locking[id] = nil
    elseif c.entity.valid and c.target.valid and tick >= c.fire_tick then
      K.update(c, tick)
      storage.locking[id] = nil
    else
      K.animate_lock(c, tick)
    end
  end
end

return K
