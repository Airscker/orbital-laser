-- Orbital Laser: events and the tick loop. The logic lives in script/.
local C = require("script.constants")
local T = require("script.targets")
local K = require("script.cannon")
local Gui = require("script.gui")
local Config = require("script.config")

-- Bumped when storage needs new tables; checked on load paths and lazily in on_tick, so a save
-- made with an older build of the same version is upgraded too.
local SCHEMA = 2

local function init_storage()
  storage.cannons = storage.cannons or {}      -- unit_number -> cannon state
  storage.sites = storage.sites or {}          -- "force:surface" -> target site
  storage.disabled = storage.disabled or {}    -- force index -> {planet name -> true}
  storage.locking = storage.locking or {}      -- cannon ids that are locking on
  storage.pending = storage.pending or {}      -- damage waiting for the beam to land
  storage.beams = storage.beams or {}          -- beams fading out
  storage.strike_sites = storage.strike_sites or {} -- alert anchors
  storage.open = storage.open or {}            -- player index -> cannon id with the panel open
  storage.centres = storage.centres or {}      -- surface index -> {unit number -> radar or landing pad}
  storage.centre_ids = storage.centre_ids or {} -- unit number -> surface index
  storage.centre_version = storage.centre_version or {} -- surface index -> change count
end

local function migrate()
  init_storage()
  T.find_all_centres()
  for _, site in pairs(storage.sites) do T.clear(site) end
  storage.schema = SCHEMA
end

local function register_existing()
  for _, surface in pairs(game.surfaces) do
    for _, e in pairs(surface.find_entities_filtered{name = C.NAME}) do
      if not storage.cannons[e.unit_number] then K.register(e) end
    end
  end
end

script.on_init(function()
  migrate()
  register_existing()
end)

script.on_configuration_changed(function()
  Config.reset()
  migrate()
  register_existing()
end)

script.on_event(defines.events.on_runtime_mod_setting_changed, function(event)
  if event.setting:sub(1, 3) == "ol-" then
    Config.reset()
    T.settings_changed()
  end
end)

-- Radars that change hands: rebuild every site's coverage.
script.on_event(defines.events.on_forces_merged, function() T.settings_changed() end)

-- Building and removing -------------------------------------------------------------------------
local function on_built(event)
  local e = event.entity or event.destination
  if not (e and e.valid) then return end
  if e.name == C.NAME then
    K.register(e, event.tags)
  elseif (e.type == "radar" or e.type == "cargo-landing-pad") and e.unit_number and not e.surface.platform then
    T.add_centre(e)
  end
end
local filter = {{filter = "name", name = C.NAME}, {filter = "type", type = "radar"}, {filter = "type", type = "cargo-landing-pad"}}
for _, ev in pairs({"on_built_entity", "on_robot_built_entity", "on_space_platform_built_entity",
    "script_raised_built", "script_raised_revive", "on_entity_cloned"}) do
  script.on_event(defines.events[ev], on_built, filter)
end

script.on_event(defines.events.on_object_destroyed, function(event)
  local id = event.useful_id
  if not id then return end
  if storage.cannons[id] then K.remove(id) else T.remove_centre(id) end
end)

-- Copy-paste and blueprints carry the circuit signal.
script.on_event(defines.events.on_entity_settings_pasted, function(event)
  local src, dst = event.source, event.destination
  if src.name == C.NAME and dst.name == C.NAME then
    local a, b = storage.cannons[src.unit_number], storage.cannons[dst.unit_number]
    if a and b then
      b.signal = a.signal
      K.update(b, game.tick)
    end
  end
end)

script.on_event(defines.events.on_player_setup_blueprint, function(event)
  local bp = event.stack
  if not (bp and bp.valid_for_read and bp.is_blueprint) then bp = event.record end
  if not bp then return end
  local mapping = event.mapping.get()
  for index, e in pairs(mapping) do
    if e.valid and e.name == C.NAME then
      local c = storage.cannons[e.unit_number]
      if c and c.signal then bp.set_blueprint_entity_tag(index, "ol_signal", c.signal) end
    end
  end
end)

-- GUI ---------------------------------------------------------------------------------------------
script.on_event(defines.events.on_gui_opened, function(event)
  local e = event.entity
  if e and e.valid and e.name == C.NAME then Gui.open(game.get_player(event.player_index), e) end
end)
script.on_event(defines.events.on_gui_closed, function(event)
  if event.entity and event.entity.valid and event.entity.name == C.NAME then
    Gui.destroy(game.get_player(event.player_index))
  end
end)
script.on_event(defines.events.on_gui_checked_state_changed, Gui.on_checked)
script.on_event(defines.events.on_gui_elem_changed, Gui.on_elem_changed)

-- Tick loop ---------------------------------------------------------------------------------------
local function tick_effects(tick)
  local pending = storage.pending
  for i = #pending, 1, -1 do
    if tick >= pending[i].tick then
      local p = table.remove(pending, i)
      K.apply_damage(p)
    end
  end
  local beams = storage.beams
  for i = #beams, 1, -1 do
    local b = beams[i]
    if not b.obj.valid then
      table.remove(beams, i)
    else
      local t = (tick - b.start) / C.BEAM_TICKS
      b.obj.x_scale = b.base * math.max(0.05, 1 - t * t)
    end
  end
  if tick % 60 == 0 then
    local sites = storage.strike_sites
    for i = #sites, 1, -1 do
      if tick >= sites[i].expires or not sites[i].entity.valid then
        if sites[i].entity.valid then sites[i].entity.destroy() end
        table.remove(sites, i)
      end
    end
  end
end

script.on_event(defines.events.on_tick, function(event)
  local tick = event.tick
  if storage.schema ~= SCHEMA then migrate() end
  if tick % C.UPDATE == 0 then
    for _, c in pairs(storage.cannons) do K.update(c, tick) end
    Gui.refresh_all()
  end
  K.tick_locks(tick)
  T.tick(tick)
  tick_effects(tick)
end)

-- For other mods and for the test scenario.
remote.add_interface("orbital-laser", {
  cannon = function(unit_number)
    local c = storage.cannons[unit_number]
    if not c then return nil end
    return {status = c.status, planet = c.planet, charge = c.charge, shots = c.shots, kills = c.kills,
      target = c.target and c.target.valid and c.target or nil}
  end,
  site = function(force, surface)
    local site = storage.sites[game.forces[force].index .. ":" .. game.get_surface(surface).index]
    if not site then return nil end
    local queue = {}
    for _, q in ipairs(site.queue) do if q.entity.valid then queue[#queue + 1] = q.entity end end
    return {count = site.count, queue = queue, scanned = site.scanned}
  end,
  -- Radars and landing pads tracked on a surface.
  centres = function(surface)
    local n = 0
    for _, e in pairs(storage.centres[game.get_surface(surface).index] or {}) do if e.valid then n = n + 1 end end
    return n
  end,
  set_planet_enabled = function(force, planet, enabled)
    local fi = game.forces[force].index
    storage.disabled[fi] = storage.disabled[fi] or {}
    storage.disabled[fi][planet] = (not enabled) or nil
  end,
})
