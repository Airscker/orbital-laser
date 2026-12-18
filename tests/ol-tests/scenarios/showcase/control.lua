-- Showcase: builds a scene and takes in-game screenshots for the README (tools/showcase.sh).
-- Screenshots land in script-output/. At the end the game pauses in map view on the target, so the
-- map markers can be captured from the window.
local NAME = "ol-orbital-laser-cannon"
local S = {stage = "setup"}
-- "map" (default) ends paused in map view; "gui" ends paused with the cannon's panel open.
local MODE = SHOWCASE_MODE or "map"

local function shot(path, surface, position, zoom, extra)
  local args = {surface = surface, position = position, zoom = zoom, resolution = {1600, 1000}, path = path,
    show_entity_info = true, anti_alias = true, daytime = 0.35, force_render = true}
  for k, v in pairs(extra or {}) do args[k] = v end
  game.take_screenshot(args)
  log("SHOWCASE " .. path)
end

local function api() return remote.call("orbital-laser", "cannon", S.cannon.unit_number) end

local function setup()
  local force = game.forces.player
  force.technologies["ol-orbital-laser"].researched = true
  local nauvis = game.surfaces.nauvis
  nauvis.request_to_generate_chunks({260, 0}, 10)
  nauvis.force_generate_chunk_requests()
  for _, e in pairs(nauvis.find_entities_filtered{area = {{-1200, -1200}, {1200, 1200}}, force = "enemy"}) do e.destroy() end
  local tiles = {}
  for x = 150, 380 do for y = -90, 90 do tiles[#tiles + 1] = {name = (x + y) % 7 == 0 and "dirt-4" or "grass-2", position = {x, y}} end end
  nauvis.set_tiles(tiles)
  for _, e in pairs(nauvis.find_entities_filtered{area = {{150, -90}, {380, 90}}, type = {"tree", "simple-entity", "cliff"}}) do e.destroy() end
  -- A small outpost: radar, a wall and turrets facing east.
  nauvis.create_entity{name = "radar", position = {200, 0}, force = force}
  for y = -14, 14 do nauvis.create_entity{name = "stone-wall", position = {214, y}, force = force} end
  for _, y in pairs({-9, -3, 3, 9}) do nauvis.create_entity{name = "gun-turret", position = {211, y}, force = force} end
  nauvis.create_entity{name = "small-electric-pole", position = {205, 0}, force = force}
  -- Nests: spawners with worms, a second group further out.
  local enemy = game.forces.enemy
  for _, p in pairs({{262, -10}, {270, 4}, {256, 12}}) do nauvis.create_entity{name = "biter-spawner", position = p, force = enemy} end
  nauvis.create_entity{name = "spitter-spawner", position = {300, -30}, force = enemy}
  nauvis.create_entity{name = "biter-spawner", position = {312, -18}, force = enemy}
  for _, p in pairs({{250, -2}, {276, -12}, {262, 22}, {296, -42}, {318, -30}}) do
    nauvis.create_entity{name = "medium-worm-turret", position = p, force = enemy}
  end
  nauvis.create_entity{name = "big-worm-turret", position = {330, 20}, force = enemy}
  for i = 1, 8 do
    local u = nauvis.create_entity{name = i % 3 == 0 and "medium-biter" or "small-biter", position = {245 + i * 4, 30 + (i % 3) * 3}, force = enemy}
    u.disabled_by_script = true
  end
  force.chart(nauvis, {{120, -120}, {420, 120}})

  -- The platform: hub, foundation, solar, the cannon, and power to watch it charge.
  local platform = force.create_space_platform{name = "Orbital battery", planet = "nauvis", starter_pack = "space-platform-starter-pack"}
  platform.apply_starter_pack()
  S.platform = platform
  local ps = platform.surface
  tiles = {}
  for x = -14, 22 do for y = -10, 10 do tiles[#tiles + 1] = {name = "space-platform-foundation", position = {x, y}} end end
  ps.set_tiles(tiles)
  S.cannon = ps.create_entity{name = NAME, position = {10, 0}, force = force, raise_built = true}
  ps.create_entity{name = "substation", position = {5, 3}, force = force}
  for x = 14, 20, 3 do for y = -8, 8, 3 do
    if not (x < 14 and y > -3 and y < 3) then ps.create_entity{name = "solar-panel", position = {x + 1, y + 1}, force = force} end
  end end
  for _, y in pairs({-8, -5, 5, 8}) do
    ps.create_entity{name = "solar-panel", position = {8, y}, force = force}
    ps.create_entity{name = "solar-panel", position = {11, y}, force = force}
  end
  local eei = ps.create_entity{name = "electric-energy-interface", position = {-10, 8}, force = force}
  eei.power_production = 50e6 / 60
  eei.electric_buffer_size = 100e6
  ps.create_entity{name = "substation", position = {-6, 6}, force = force}
  S.cannon.energy = S.cannon.electric_buffer_size * 0.7
end

script.on_event(defines.events.on_tick, function(event)
  local tick = event.tick
  local player = game.get_player(1)
  if S.stage == "setup" and tick == 5 then
    setup()
    S.stage = "charging"
  elseif S.stage == "charging" and tick == 60 then
    shot("ol-platform-charging.png", S.platform.surface, {9, 0.5}, 1.1)
    S.stage = "wait-lock"
  elseif S.stage == "wait-lock" then
    local a = api()
    if a.status == "locked" then
      S.lock_tick, S.target = tick, a.target
      S.stage = "lock"
    end
  elseif S.stage == "lock" and MODE == "gui" and tick == S.lock_tick + 20 then
    player.set_controller{type = defines.controllers.remote, surface = S.platform.surface, position = {9, 0}}
    player.zoom = 1.2
    player.opened = S.cannon
  elseif S.stage == "lock" and MODE == "gui" and tick == S.lock_tick + 70 then
    log("SHOWCASE pause")
    game.tick_paused = true
  elseif S.stage == "lock" and tick == S.lock_tick + 75 then
    shot("ol-lock.png", game.surfaces.nauvis, S.target.position, 0.45)
    shot("ol-platform-ready.png", S.platform.surface, {9, 0.5}, 1.1)
    S.pos = S.target.position
    S.stage = "fire"
  elseif S.stage == "fire" then
    if api().shots >= 1 and not S.beam_tick then S.beam_tick = tick end
    if S.beam_tick and tick == S.beam_tick + 3 then shot("ol-beam.png", game.surfaces.nauvis, S.pos, 0.45) end
    if S.beam_tick and tick == S.beam_tick + 14 then
      shot("ol-impact.png", game.surfaces.nauvis, S.pos, 0.45)
      S.cannon.energy = S.cannon.electric_buffer_size
      S.stage = "lock2"
    end
  elseif S.stage == "lock2" then
    local a = api()
    if a.status == "locked" then S.lock2 = S.lock2 or tick end
    if S.lock2 and tick == S.lock2 + 60 then
      shot("ol-lock2.png", game.surfaces.nauvis, {275, 0}, 0.3)
      if player then
        if player.opened then player.opened = nil end
        player.set_controller{type = defines.controllers.remote, surface = game.surfaces.nauvis, position = {268, 0}}
        player.zoom = 0.12
        S.map_tick = tick
      end
      S.stage = "map"
    end
  elseif S.stage == "map" and tick == S.map_tick + 2 then
    log("SHOWCASE pause")
    game.tick_paused = true
  end
end)
