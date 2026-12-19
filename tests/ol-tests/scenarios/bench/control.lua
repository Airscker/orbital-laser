-- Benchmark map for Orbital Laser, run by tools/bench.sh. It builds a busy late-game Nauvis, then
-- logs how long every tick takes (the game plus every script), so two builds of the mod can be
-- compared, and against a run without cannons (script.test_arg "baseline").
--
-- Nauvis: 1281 x 1281 tiles of generated, charted map with 120 nests at fixed spots (240 spawners,
-- 120 worms, 1200 biters), and 25 radars on a 240-tile grid (their ranges overlap, as in a real base).
-- Above it, one platform with 3 cannons; each gets a full charge every 10 s, staggered, which is
-- what the default 5 MW charging gives.
local NAME = "ol-orbital-laser-cannon"
local R = 640

local function setup()
  local force, nauvis = game.forces.player, game.surfaces.nauvis
  game.map_settings.enemy_expansion.enabled = false
  game.map_settings.pollution.enabled = false
  nauvis.always_day = true
  force.technologies["ol-orbital-laser"].researched = true
  nauvis.request_to_generate_chunks({0, 0}, R / 32)
  nauvis.force_generate_chunk_requests()

  -- The map seed differs from run to run, so the natural enemies make way for a fixed layout:
  -- 120 nests (2 spawners, a worm, 10 biters) at pseudo-random spots 200-620 tiles out, on cleared grass.
  for _, e in pairs(nauvis.find_entities_filtered{force = "enemy"}) do e.destroy() end
  local seed = 12345
  local function rand() seed = (seed * 1103515245 + 12345) % 2147483648; return seed / 2147483648 end
  local nests, units = 0, 0
  for _ = 1, 120 do
    local a, r = rand() * 2 * math.pi, 200 + rand() * 420
    local x, y = math.floor(r * math.cos(a)), math.floor(r * math.sin(a))
    local area = {{x - 12, y - 12}, {x + 12, y + 12}}
    for _, e in pairs(nauvis.find_entities_filtered{area = area}) do
      if e.type ~= "character" then e.destroy() end
    end
    local tiles = {}
    for tx = x - 12, x + 12 do for ty = y - 12, y + 12 do tiles[#tiles + 1] = {name = "grass-1", position = {tx, ty}} end end
    nauvis.set_tiles(tiles)
    for _, p in ipairs({{-4, 0}, {4, 0}}) do
      if nauvis.create_entity{name = "biter-spawner", position = {x + p[1], y + p[2]}, force = "enemy"} then nests = nests + 1 end
    end
    nauvis.create_entity{name = "medium-worm-turret", position = {x, y + 6}, force = "enemy"}
    for k = 1, 10 do
      local b = k * 0.628
      if nauvis.create_entity{name = "small-biter", position = {x + 9 * math.cos(b), y + 9 * math.sin(b)}, force = "enemy"} then
        units = units + 1
      end
    end
  end
  local spawners = nauvis.find_entities_filtered{type = "unit-spawner"}

  local radars = 0
  for x = -480, 480, 240 do
    for y = -480, 480, 240 do
      for _, e in pairs(nauvis.find_entities_filtered{area = {{x - 3, y - 3}, {x + 3, y + 3}}}) do
        if e.type ~= "character" then e.destroy() end
      end
      local tiles = {}
      for dx = -2, 2 do for dy = -2, 2 do tiles[#tiles + 1] = {name = "grass-1", position = {x + dx, y + dy}} end end
      nauvis.set_tiles(tiles)
      local r = nauvis.create_entity{name = "radar", position = {x, y}, force = force, raise_built = true}
      if r then r.destructible = false; radars = radars + 1 end
    end
  end
  force.chart(nauvis, {{-R, -R}, {R, R}})
  log("OLBENCH map: " .. #spawners .. " nests, " .. nauvis.count_entities_filtered{type = "turret", force = "enemy"}
    .. " worms, " .. units .. " biters, " .. radars .. " radars")
end

local function build_platform()
  local force = game.forces.player
  local platform = force.create_space_platform{name = "Bench", planet = "nauvis", starter_pack = "space-platform-starter-pack"}
  platform.apply_starter_pack()
  local ps = platform.surface
  local tiles = {}
  for x = -16, 16 do for y = -16, 16 do tiles[#tiles + 1] = {name = "space-platform-foundation", position = {x, y}} end end
  ps.set_tiles(tiles)
  storage.cannons = {}
  if script.test_arg == "baseline" then return end
  for i, x in ipairs({-8, 0, 8}) do
    storage.cannons[i] = ps.create_entity{name = NAME, position = {x, 10}, force = force, raise_built = true}
  end
end

-- Time from this handler to the same handler next tick: one whole tick. Logged outside the timing.
local profiler

script.on_event(defines.events.on_tick, function(event)
  local tick = event.tick
  if profiler then
    profiler.stop()
    log({"", "OLPROF ", profiler})
    profiler = nil
  end
  storage.phase = storage.phase or "setup"
  if storage.phase == "setup" then
    setup()
    storage.phase = "chart"
  elseif storage.phase == "chart" then
    local force, nauvis = game.forces.player, game.surfaces.nauvis
    local edge = R / 32 - 2
    if (force.is_chunk_charted(nauvis, {edge, edge}) and force.is_chunk_charted(nauvis, {-edge, -edge})
        and force.is_chunk_charted(nauvis, {edge, -edge}) and force.is_chunk_charted(nauvis, {-edge, edge}))
        or tick > 1800 then
      build_platform()
      storage.phase = "warm"
      storage.save_at = tick + 120
    end
  elseif storage.phase == "warm" then
    if tick >= storage.save_at then
      log("OLBENCH timing from tick " .. tick)
      storage.phase = "run"
      storage.start = tick
    end
  end
  if storage.phase == "run" and (tick - storage.start) % 600 == 599 then
    local shots, kills = 0, 0
    for _, c in ipairs(storage.cannons) do
      local st = c.valid and remote.call("orbital-laser", "cannon", c.unit_number)
      if st then shots, kills = shots + st.shots, kills + st.kills end
    end
    local site = remote.call("orbital-laser", "site", "player", "nauvis")
    log("OLBENCH after " .. (tick - storage.start + 1) .. " ticks: " .. shots .. " shots, " .. kills .. " kills, "
      .. (site and site.count or 0) .. " targets in range, " .. (site and #site.queue or 0) .. " queued")
  end
  -- Charging: each cannon refills every 10 s, staggered.
  if storage.cannons then
    for i, c in ipairs(storage.cannons) do
      if c.valid and (tick + i * 200) % 600 == 0 then c.energy = c.electric_buffer_size end
    end
  end
  if storage.phase == "run" then profiler = helpers.create_profiler() end
end)
