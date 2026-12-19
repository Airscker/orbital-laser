-- Headless integration test for Orbital Laser. Run with tools/run_tests.sh.
--
-- A platform parks above Nauvis with a cannon; Nauvis gets a radar, an enemy nest, a worm and a
-- biter, plus player buildings right next to them. The cannon must lock on, fire, kill, never touch
-- player entities, stop in transit, clean up its markers, then work again above Gleba.
local NAME = "ol-orbital-laser-cannon"
local results, failures = {}, 0
local function check(name, ok, detail)
  local line = (ok and "PASS " or "FAIL ") .. name .. (detail ~= nil and ("  [" .. tostring(detail) .. "]") or "")
  results[#results + 1] = line
  log("OLTEST " .. line)
  if not ok then failures = failures + 1 end
end
local function info(text) log("OLTEST INFO " .. text) end
-- Beams still on screen (they have a time to live).
local function storage_beams()
  local list = {}
  for _, obj in pairs(rendering.get_all_objects("orbital-laser")) do
    if obj.type == "animation" and obj.animation == "ol-beam" then list[#list + 1] = obj end
  end
  return list
end

local S = {}
local function api() return remote.call("orbital-laser", "cannon", S.cannon.unit_number) end
local function site(surface) return remote.call("orbital-laser", "site", "player", surface) end

-- Target markers (sprites, labels, rings) of the mod on a surface, by mode. Lights and animations
-- are the flashes of a shot, which fade on their own.
local function markers(surface_name, mode)
  local n = 0
  for _, obj in pairs(rendering.get_all_objects("orbital-laser")) do
    if obj.valid and obj.time_to_live == 0 and obj.type ~= "light" and obj.type ~= "animation"
        and obj.surface.name == surface_name and (mode == nil or obj.render_mode == mode) then n = n + 1 end
  end
  return n
end

local function prepare_ground(surface, area, tile)
  surface.request_to_generate_chunks({(area[1][1] + area[2][1]) / 2, (area[1][2] + area[2][2]) / 2}, 12)
  surface.force_generate_chunk_requests()
  for _, e in pairs(surface.find_entities_filtered{area = {{-1200, -1200}, {1200, 1200}}, force = "enemy"}) do e.destroy() end
  local tiles = {}
  for x = area[1][1], area[2][1] do
    for y = area[1][2], area[2][2] do tiles[#tiles + 1] = {name = tile, position = {x, y}} end
  end
  surface.set_tiles(tiles)
  for _, e in pairs(surface.find_entities_filtered{area = area}) do
    if e.type ~= "character" then e.destroy() end
  end
end

local function make(surface, name, pos, force)
  local e = surface.create_entity{name = name, position = pos, force = force or "player", raise_built = true}
  check("created " .. name .. " on " .. surface.name, e ~= nil)
  return e
end

local steps = {}
local function step(name, timeout, fn) steps[#steps + 1] = {name = name, timeout = timeout, fn = fn} end

-- 1. Setup ------------------------------------------------------------------------------------------
step("setup", 1, function()
  local force = game.forces.player
  local nauvis = game.surfaces.nauvis
  nauvis.always_day = true
  check("cannon prototype exists", prototypes.entity[NAME] ~= nil)
  check("recipe locked before research", not force.recipes[NAME].enabled)
  force.technologies["ol-orbital-laser"].researched = true
  check("research unlocks the recipe", force.recipes[NAME].enabled)
  check("recipe has no planet restriction", prototypes.recipe[NAME].surface_conditions == nil)
  check("fits in a rocket", prototypes.item[NAME].weight <= 1000000, prototypes.item[NAME].weight)

  prepare_ground(nauvis, {{200, -80}, {380, 80}}, "grass-1")
  S.radar = make(nauvis, "radar", {250, 0})
  S.spawner = make(nauvis, "biter-spawner", {290, 0}, "enemy")
  S.worm = make(nauvis, "medium-worm-turret", {290, 45}, "enemy")
  S.biter = make(nauvis, "small-biter", {255, -60}, "enemy")
  S.biter.disabled_by_script = true -- keep it from wandering off during the test
  -- Player buildings inside the first blast, and a "nest" that belongs to the player.
  S.wall = make(nauvis, "stone-wall", {294, 3})
  S.turret = make(nauvis, "gun-turret", {286, -4})
  S.turret.disabled_by_script = true
  S.own_spawner = make(nauvis, "biter-spawner", {320, 0}, "player")
  force.chart(nauvis, {{200, -100}, {400, 100}})

  -- Placement: only on space platforms.
  check("cannot be placed on Nauvis",
    not nauvis.can_place_entity{name = NAME, position = {230, 30}, force = force, build_check_type = defines.build_check_type.manual})

  local platform = force.create_space_platform{name = "Test platform", planet = "nauvis", starter_pack = "space-platform-starter-pack"}
  platform.apply_starter_pack()
  S.platform = platform
  local ps = platform.surface
  local tiles = {}
  for x = -12, 12 do for y = -12, 12 do tiles[#tiles + 1] = {name = "space-platform-foundation", position = {x, y}} end end
  ps.set_tiles(tiles)
  check("can be placed on a space platform",
    ps.can_place_entity{name = NAME, position = {8, 6}, force = force, build_check_type = defines.build_check_type.manual})
  S.cannon = make(ps, NAME, {8, 6})
  check("platform is parked above Nauvis", platform.space_location and platform.space_location.name == "nauvis")
  check("default shot energy is 50 MJ", math.abs(S.cannon.electric_buffer_size - 50e6) < 1, S.cannon.electric_buffer_size)
  check("default charging limit is 5 MW", math.abs(prototypes.entity[NAME].electric_energy_source_prototype.get_input_flow_limit() * 60 - 5e6) < 1,
    prototypes.entity[NAME].electric_energy_source_prototype.get_input_flow_limit() * 60)
  return true
end)

-- 2. Charging state, then lock on -----------------------------------------------------------------
step("wait for the chart", 600, function()
  local force, nauvis = game.forces.player, game.surfaces.nauvis
  for _, e in pairs({S.spawner, S.worm, S.biter}) do
    local p = e.position
    if not force.is_chunk_charted(nauvis, {math.floor(p.x / 32), math.floor(p.y / 32)}) then return end
  end
  info("charted at tick " .. game.tick)
  return true
end)

step("charging without power", 400, function()
  local a = api()
  local st = site("nauvis")
  if game.tick % 60 == 0 then
    local names = {}
    for _, e in pairs(st and st.queue or {}) do names[#names + 1] = e.name .. "@" .. e.position.x .. "," .. e.position.y end
    info("tick " .. game.tick .. " status " .. tostring(a and a.status) .. " count " .. tostring(st and st.count) .. " " .. table.concat(names, " "))
  end
  if a and a.status == "charging" and st and st.count >= 3 then
    check("uncharged cannon is charging", true, a.status)
    check("custom status is shown", S.cannon.custom_status ~= nil)
    S.cannon.energy = S.cannon.electric_buffer_size
    return true
  end
end)

step("lock on to the nearest nest", 300, function()
  local a = api()
  if a.status == "locked" then
    check("locks on to the nest nearest the radar", a.target == S.spawner, a.target and a.target.name)
    local st = site("nauvis")
    check("targets in range counted", st.count >= 3, st.count)
    local players_queued = false
    for _, e in pairs(st.queue) do if e.force.name ~= "enemy" then players_queued = true end end
    check("no player entity is queued", not players_queued)
    check("locked target has map markers", markers("nauvis", "chart") >= 2, markers("nauvis", "chart"))
    check("locked target has a world reticle", markers("nauvis", "game") >= 1, markers("nauvis", "game"))
    check("queued targets are marked too", #st.queue >= 3 and markers("nauvis", "chart") >= 2 + 2 * 2, markers("nauvis", "chart"))
    return true
  end
end)

step("fire and kill the nest", 200, function()
  if not S.spawner.valid then
    local a = api()
    check("nest destroyed by the strike", true)
    check("shot counted", a.shots == 1, a.shots)
    check("kill counted", a.kills >= 1, a.kills)
    check("charge spent", S.cannon.energy < 1, S.cannon.energy)
    S.wait = game.tick + 10
    return true
  end
end)

step("player buildings untouched", 30, function()
  if game.tick < S.wait then return end
  check("player wall in the blast is undamaged", S.wall.valid and S.wall.health == S.wall.max_health, S.wall.valid and S.wall.health)
  local hits = {}
  for k, n in pairs(S.player_hits) do hits[#hits + 1] = k .. " x" .. n end
  local laser = false
  for k in pairs(S.player_hits) do if k:find("^laser") then laser = true end end
  check("no laser damage to any player entity", not laser, table.concat(hits, ", "))
  check("player-owned spawner never targeted", S.own_spawner.valid and S.own_spawner.health == S.own_spawner.max_health)
  check("strike site marked for the alert", #game.surfaces.nauvis.find_entities_filtered{name = "ol-strike-site"} == 1)
  S.cannon.energy = S.cannon.electric_buffer_size
  return true
end)

step("second shot kills the worm", 400, function()
  if not S.worm.valid then
    check("worm destroyed by the second strike", api().shots == 2, api().shots)
    return true
  end
end)

-- Radars are tracked through events, not searched for.
step("radars tracked", 10, function()
  local nauvis = game.surfaces.nauvis
  if not S.radar2 then
    check("existing radar tracked", remote.call("orbital-laser", "centres", "nauvis") == 1, remote.call("orbital-laser", "centres", "nauvis"))
    S.radar2 = nauvis.create_entity{name = "radar", position = {230, 60}, force = "player", raise_built = true}
    check("new radar tracked", remote.call("orbital-laser", "centres", "nauvis") == 2, remote.call("orbital-laser", "centres", "nauvis"))
    S.radar2.destroy()
    return
  end
  check("removed radar forgotten", remote.call("orbital-laser", "centres", "nauvis") == 1, remote.call("orbital-laser", "centres", "nauvis"))
  return true
end)

-- 3. Player choices: per-planet switch and circuit condition -----------------------------------
step("planet switch", 120, function()
  if not S.switched then
    remote.call("orbital-laser", "set_planet_enabled", "player", "nauvis", false)
    S.cannon.energy = S.cannon.electric_buffer_size
    S.switched = game.tick
    return
  end
  -- A planet's markers go once no cannon has been active above it for 3 updates (45 ticks).
  if game.tick < S.switched + 60 then return end
  local a = api()
  check("strikes on Nauvis can be turned off", a.status == "planet-off", a.status)
  check("no shot while turned off", a.shots == 2 and S.biter.valid)
  check("markers removed while turned off", markers("nauvis") == 0, markers("nauvis"))
  remote.call("orbital-laser", "set_planet_enabled", "player", "nauvis", true)
  return true
end)

-- 4. Transit ---------------------------------------------------------------------------------------
step("re-lock before departure", 120, function()
  local a = api()
  if a.status == "locked" then
    check("locks on to the biter after the nest and worm", a.target == S.biter, a.target and a.target.name)
    S.platform.space_connection = "nauvis-gleba"
    S.departed = game.tick
    return true
  end
end)

step("in transit", 120, function()
  if game.tick < S.departed + 60 then return end
  local a = api()
  check("platform is in transit", S.platform.space_location == nil)
  check("cannon stops in transit", a.status == "transit", a.status)
  check("lock cancelled, no shot", a.shots == 2 and S.biter.valid and S.biter.health == S.biter.max_health)
  check("map markers on Nauvis cleaned up", markers("nauvis") == 0, markers("nauvis"))
  check("charge kept in transit", S.cannon.energy > S.cannon.electric_buffer_size * 0.99)
  return true
end)

-- 5. Arrive at another planet -----------------------------------------------------------------------
step("arrive at Gleba", 1, function()
  local gleba = game.planets.gleba.create_surface()
  prepare_ground(gleba, {{-20, -40}, {80, 40}}, "grass-1")
  S.gleba_radar = make(gleba, "radar", {0, 0})
  S.raft = make(gleba, "gleba-spawner", {40, 0}, "enemy")
  game.forces.player.chart(gleba, {{-60, -60}, {100, 60}})
  S.platform.space_location = "gleba"
  return true
end)

step("fires above Gleba", 500, function()
  if api().status == "locked" and not S.gleba_lock then S.gleba_lock = game.tick end
  if (not S.raft.valid or S.raft.health < S.raft.max_health) and not S.gleba_shot then S.gleba_shot = game.tick end
  if S.gleba_shot then
    -- The test mod sets the lock-on time to 1.5 s (settings-updates.lua); status is sampled every 15 ticks.
    local d = S.gleba_lock and S.gleba_shot - S.gleba_lock
    check("lock-on time follows the map setting (1.5 s)", d and d >= 90 + 6 - 16 and d <= 90 + 6 + 2,
      S.gleba_lock and (S.gleba_shot - S.gleba_lock) .. " ticks")
    local a = api()
    check("same cannon works above a different planet", a.planet == "gleba", a.planet)
    check("Gleba nest hit", true, S.raft.valid and S.raft.health or "destroyed")
    return true
  end
end)

-- 6. Removal cleans up ------------------------------------------------------------------------------
step("removal", 120, function()
  if not S.removed then
    if #storage_beams() > 0 then return end -- wait for the beam to fade
    S.cannon.destroy()
    S.removed = game.tick
    return
  end
  if game.tick < S.removed + 60 then return end
  local left = {}
  for _, obj in pairs(rendering.get_all_objects("orbital-laser")) do left[#left + 1] = obj.type .. "@" .. obj.surface.name end
  check("all markers gone after the cannon is removed", #left == 0, table.concat(left, ", "))
  return true
end)

-- Every hit a player entity takes, to prove none of it is the cannon's laser.
S.player_hits = {}
script.on_event(defines.events.on_entity_damaged, function(event)
  if event.entity.force.name == "player" then
    local key = event.damage_type.name .. " by " .. (event.cause and event.cause.name or "nothing")
    S.player_hits[key] = (S.player_hits[key] or 0) + 1
  end
end)

local current, started = 1, nil
script.on_event(defines.events.on_tick, function(event)
  if event.tick < 2 then return end
  local s = steps[current]
  if not s then
    log("OLTEST SUMMARY " .. (#results - failures) .. "/" .. #results .. " passed")
    script.finish_test(failures == 0)
    script.on_event(defines.events.on_tick, nil)
    return
  end
  started = started or event.tick
  local ok, done = pcall(s.fn)
  if not ok then
    check("step '" .. s.name .. "' ran without errors", false, done)
    done = true
  elseif not done and event.tick - started > s.timeout then
    check("step '" .. s.name .. "' finished in time", false, s.timeout .. " ticks")
    done = true
  end
  if done then current, started = current + 1, nil end
end)
