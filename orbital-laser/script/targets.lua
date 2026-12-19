-- Target finding, one "site" per (force, planet surface).
--
-- While at least one cannon of a force is above a planet, the site looks for enemy creatures within
-- range of the force's radars and cargo landing pads, in charted chunks, nearest first (nests and
-- worms ahead of wandering units at a similar distance). The best few distinct strike spots form the
-- queue, and each queued target gets a marker on the map and in the world. When no cannon is above
-- the planet any more, the site is cleared with its markers.
--
-- Performance: big bases have dozens of radars whose ranges overlap, and thousands of biters.
--   * Radars and landing pads are tracked through build/destroy events, never searched for.
--   * Their ranges are merged once into "coverage": the set of chunks in range, as row spans, with
--     each chunk's distance to the nearest radar. It is rebuilt only when a radar comes or goes or
--     the range setting changes, one radar per tick.
--   * A scan walks the spans a few dozen chunks per tick, so every chunk is searched once, and keeps
--     only the best few candidates as it goes instead of collecting and sorting everything.
--   * Scans repeat every 30 s, or sooner when the queue runs low.
local C = require("script.constants")
local Config = require("script.config")
local T = {}

local CHUNKS_PER_TICK = 48   -- chunks searched per tick while scanning
local CENTRES_PER_TICK = 2   -- radars merged into the coverage per tick
local KEEP = C.QUEUE_SIZE * 2 -- candidates kept while scanning
local floor, sqrt = math.floor, math.sqrt

local function chunk_key(cx, cy) return cx * 1048576 + cy end

-- Creature types the cannon locks on to / the blast hurts.
function T.target_types() return Config.get().target_types end
function T.damage_types() return Config.get().damage_types end

-- Forces that may be struck: enemies of the cannon's force that no player belongs to. Players'
-- buildings, other teams in PvP, neutral and cease-fire forces are never targets. Worms are of
-- type "turret", which no player-built turret uses.
function T.target_forces(force)
  local list = {}
  for _, f in pairs(game.forces) do
    if f ~= force and f.name ~= "neutral" and #f.players == 0 and force.is_enemy(f) then list[#list + 1] = f end
  end
  return list
end

function T.get_site(force, surface)
  local key = force.index .. ":" .. surface.index
  local site = storage.sites[key]
  if not site then
    site = {key = key, force = force, surface = surface, queue = {}, count = 0, markers = {},
      reserved = {}, next_scan = 0, active_until = 0, scanned = false}
    storage.sites[key] = site
  end
  return site
end

-- Radars and landing pads --------------------------------------------------------------------------
-- storage.centres[surface index][unit number] = entity; storage.centre_version[surface index] counts
-- changes, so a site knows when to rebuild its coverage.
local function bump(surface_index)
  storage.centre_version[surface_index] = (storage.centre_version[surface_index] or 0) + 1
end

function T.add_centre(e)
  local si = e.surface.index
  local list = storage.centres[si]
  if not list then list = {}; storage.centres[si] = list end
  list[e.unit_number] = e
  storage.centre_ids[e.unit_number] = si
  script.register_on_object_destroyed(e)
  bump(si)
end

-- Returns true if the id was a radar or landing pad.
function T.remove_centre(id)
  local si = storage.centre_ids[id]
  if not si then return false end
  storage.centre_ids[id] = nil
  if storage.centres[si] then storage.centres[si][id] = nil end
  bump(si)
  return true
end

function T.find_all_centres()
  storage.centres, storage.centre_ids = {}, {}
  for _, surface in pairs(game.surfaces) do
    if not surface.platform then
      for _, e in pairs(surface.find_entities_filtered{type = {"radar", "cargo-landing-pad"}}) do
        if e.unit_number then T.add_centre(e) end
      end
    end
  end
end

-- Everything that depends on the settings starts over.
function T.settings_changed()
  for si in pairs(storage.centre_version) do bump(si) end
  for _, site in pairs(storage.sites) do site.scan, site.next_scan = nil, 0 end
end

-- Markers --------------------------------------------------------------------------------------
local function destroy_marker(m)
  for _, obj in pairs{m.world, m.map, m.label} do if obj.valid then obj.destroy() end end
end

local function queued_marker(site, entity)
  local d = Config.get().blast_radius * 2
  local args = {surface = site.surface, target = entity, forces = {site.force}}
  local function with(t) for k, v in pairs(args) do t[k] = v end return t end
  return {
    world = rendering.draw_sprite(with{sprite = "ol-reticle-queued", sprite_width = d, sprite_height = d,
      render_layer = "radius-visualization", tint = {r = 0.7, g = 0.7, b = 0.7, a = 0.7}}),
    map = rendering.draw_sprite(with{sprite = "ol-reticle-queued", sprite_width = d, sprite_height = d, render_mode = "chart"}),
    label = rendering.draw_text(with{text = "", render_mode = "chart", scale_with_zoom = true, scale = 2.2,
      use_rich_text = true, alignment = "center", vertical_alignment = "middle", color = C.QUEUED_COLOUR}),
  }
end

function T.update_markers(site)
  local keep = {}
  local n = 0
  for _, q in ipairs(site.queue) do
    local e = q.entity
    if e.valid and not site.reserved[q.id] then
      n = n + 1
      keep[q.id] = true
      local m = site.markers[q.id]
      if m and not m.label.valid then destroy_marker(m); m = nil end
      if not m then
        m = queued_marker(site, e)
        site.markers[q.id] = m
      end
      if m.n ~= n then
        m.label.text = "[img=ol-marker-queued]" .. n
        m.n = n
      end
    end
  end
  for id, m in pairs(site.markers) do
    if not keep[id] then destroy_marker(m); site.markers[id] = nil end
  end
end

function T.clear(site)
  for _, m in pairs(site.markers) do destroy_marker(m) end
  site.markers, site.queue, site.count, site.scan, site.scanned, site.next_scan = {}, {}, 0, nil, false, 0
  site.reserved = {}
  site.coverage, site.building = nil, nil
end

-- Coverage ---------------------------------------------------------------------------------------
local function begin_coverage(site, range)
  local centres = {}
  local list = storage.centres[site.surface.index]
  if list then
    for id, e in pairs(list) do
      if e.valid then
        if e.force == site.force then local p = e.position; centres[#centres + 1] = {p.x, p.y} end
      else
        list[id] = nil
      end
    end
  end
  if #centres == 0 then
    local p = site.force.get_spawn_position(site.surface)
    centres[1] = {p.x, p.y}
  end
  site.building = {version = storage.centre_version[site.surface.index] or 0, range = range, centres = centres,
    i = 0, d = {}, x1 = math.huge, x2 = -math.huge, y1 = math.huge, y2 = -math.huge}
end

-- Chunks whose centre is within range (plus half a chunk) of a radar, with the nearest distance.
local function add_centre_to_coverage(b, centre)
  local x, y, reach = centre[1], centre[2], b.range + 16
  local reach2 = reach * reach
  local d = b.d
  local cx1, cx2 = floor((x - reach) / 32), floor((x + reach) / 32)
  local cy1, cy2 = floor((y - reach) / 32), floor((y + reach) / 32)
  for cy = cy1, cy2 do
    local dy = cy * 32 + 16 - y
    local dy2 = dy * dy
    if dy2 <= reach2 then
      for cx = cx1, cx2 do
        local dx = cx * 32 + 16 - x
        local r2 = dx * dx + dy2
        if r2 <= reach2 then
          local k = chunk_key(cx, cy)
          local old = d[k]
          if not old or r2 < old then d[k] = r2 end
        end
      end
    end
  end
  if cx1 < b.x1 then b.x1 = cx1 end
  if cx2 > b.x2 then b.x2 = cx2 end
  if cy1 < b.y1 then b.y1 = cy1 end
  if cy2 > b.y2 then b.y2 = cy2 end
end

local function finish_coverage(site)
  local b = site.building
  site.building = nil
  local d, spans, chunks = b.d, {}, 0
  for k, r2 in pairs(d) do d[k] = sqrt(r2); chunks = chunks + 1 end
  for cy = b.y1, b.y2 do
    local start
    for cx = b.x1, b.x2 + 1 do
      if d[chunk_key(cx, cy)] then
        start = start or cx
      elseif start then
        spans[#spans + 1] = {cy, start, cx - 1}
        start = nil
      end
    end
  end
  site.coverage = {version = b.version, range = b.range, d = d, spans = spans, chunks = chunks, centres = b.centres}
end

local function step_coverage(site)
  local b = site.building
  for _ = 1, CENTRES_PER_TICK do
    b.i = b.i + 1
    local centre = b.centres[b.i]
    if not centre then return finish_coverage(site) end
    add_centre_to_coverage(b, centre)
  end
end

-- Scanning -------------------------------------------------------------------------------------
local function begin_scan(site)
  local force = site.force
  site.scan = {span = 0, count = 0, top = {}, charted = {},
    forces = T.target_forces(force), types = T.target_types()}
end

-- Keep the KEEP best candidates, at most one per strike spot. A candidate within reach of a better
-- one is dropped; worse ones within its reach make way for it.
local function offer(sc, cand, r2)
  local top = sc.top
  local n = #top
  if n >= KEEP and cand.score >= top[n].score then return end
  local x, y = cand.x, cand.y
  for i = n, 1, -1 do
    local q = top[i]
    local dx, dy = q.x - x, q.y - y
    if dx * dx + dy * dy < r2 then
      if q.score <= cand.score then return end
      table.remove(top, i)
    end
  end
  n = #top
  local i = (n >= KEEP) and n or n + 1
  while i > 1 and top[i - 1].score > cand.score do top[i] = top[i - 1]; i = i - 1 end
  top[i] = cand
end

local PRIORITY = C.PRIORITY
local MAX_PRIORITY = 0
for _, v in pairs(PRIORITY) do if v > MAX_PRIORITY then MAX_PRIORITY = v end end

-- Look at the entities found in one area. dist(p, key, cx, cy) gives the distance used for ordering,
-- or nil to skip an entity (one that belongs to another area).
local function consider(site, sc, entities, dist)
  local force, surface, charted = site.force, site.surface, sc.charted
  local top = sc.top
  local r = Config.get().blast_radius * 0.75
  local r2 = r * r
  for i = 1, #entities do
    local e = entities[i]
    local p = e.position
    local cx, cy = floor(p.x / 32), floor(p.y / 32)
    local k = chunk_key(cx, cy)
    local d = dist(p, k, cx, cy)
    local ok = false
    if d then
      ok = charted[k]
      if ok == nil then
        ok = force.is_chunk_charted(surface, {cx, cy})
        charted[k] = ok
      end
    end
    if ok then
      sc.count = sc.count + 1
      -- Only look closer at an entity that could still make the list.
      if #top < KEEP or d - MAX_PRIORITY < top[#top].score then
        local score = d - (PRIORITY[e.type] or 0)
        if #top < KEEP or score < top[#top].score then
          offer(sc, {entity = e, x = p.x, y = p.y, score = score}, r2)
        end
      end
    end
  end
end

local function finish_scan(site)
  local sc = site.scan
  site.scan = nil
  -- Order the shortlist by the exact distance to the nearest radar.
  local centres = site.coverage and site.coverage.centres
  local list = {}
  for _, cand in ipairs(sc.top) do
    local e = cand.entity
    if e.valid then
      if centres then
        local best = math.huge
        for _, c in ipairs(centres) do
          local dx, dy = c[1] - cand.x, c[2] - cand.y
          local r2 = dx * dx + dy * dy
          if r2 < best then best = r2 end
        end
        cand.score = sqrt(best) - (PRIORITY[e.type] or 0)
      end
      list[#list + 1] = cand
    end
  end
  table.sort(list, function(a, b) return a.score < b.score end)
  local queue = {}
  for i = 1, math.min(#list, C.QUEUE_SIZE) do
    local cand = list[i]
    queue[i] = {entity = cand.entity, id = cand.entity.unit_number, position = {x = cand.x, y = cand.y}}
  end
  site.count = sc.count
  site.queue = queue
  site.scanned = true
  site.next_scan = game.tick + C.SCAN_INTERVAL
  T.update_markers(site)
end

-- A few dozen chunks per call, so big bases spread the work over ticks.
local function scan_step(site)
  local sc = site.scan
  if #sc.forces == 0 then return finish_scan(site) end
  local surface = site.surface
  local cov = site.coverage
  if not cov then
    -- Range 0: the whole charted planet, ordered by distance from the spawn point.
    local o = site.force.get_spawn_position(surface)
    local ox, oy = o.x, o.y
    consider(site, sc, surface.find_entities_filtered{force = sc.forces, type = sc.types}, function(p)
      local dx, dy = p.x - ox, p.y - oy
      return sqrt(dx * dx + dy * dy)
    end)
    return finish_scan(site)
  end
  local d = cov.d
  local budget = CHUNKS_PER_TICK
  local spans = cov.spans
  while budget > 0 do
    sc.span = sc.span + 1
    local s = spans[sc.span]
    if not s then return finish_scan(site) end
    local cy, x1, x2 = s[1], s[2], s[3]
    -- An entity on a chunk border is found by both areas: it belongs to the one with its centre.
    local function dist(_, k, ex, ey)
      if ey ~= cy or ex < x1 or ex > x2 then return nil end
      return d[k]
    end
    consider(site, sc, surface.find_entities_filtered{area = {{x1 * 32, cy * 32}, {(x2 + 1) * 32, (cy + 1) * 32}},
      force = sc.forces, type = sc.types}, dist)
    budget = budget - (x2 - x1 + 1)
  end
end

-- Whether the site needs its coverage (re)built before the next scan.
local function coverage_stale(site, range)
  local cov = site.coverage
  if range == 0 then return false end
  return not cov or cov.range ~= range or cov.version ~= (storage.centre_version[site.surface.index] or 0)
end

function T.tick(tick)
  for key, site in pairs(storage.sites) do
    if not (site.surface.valid and site.force.valid) then
      T.clear(site)
      storage.sites[key] = nil
    elseif site.active_until < tick then
      if site.scanned or next(site.markers) or site.coverage then T.clear(site) end
    elseif site.building then
      step_coverage(site)
    elseif site.scan then
      scan_step(site)
    elseif tick >= site.next_scan then
      local range = Config.get().range
      if coverage_stale(site, range) then
        begin_coverage(site, range)
      else
        if range == 0 then site.coverage = nil end
        begin_scan(site)
      end
    end
  end
end

-- Claiming targets -----------------------------------------------------------------------------
-- The first queued target no other cannon has locked on to.
function T.peek(site)
  for _, q in ipairs(site.queue) do
    if q.entity.valid and not site.reserved[q.id] then return q end
  end
end

-- Scan again soon when fewer than two targets are left to claim.
local function check_low(site)
  local free = 0
  for _, q in ipairs(site.queue) do
    if q.entity.valid and not site.reserved[q.id] then
      free = free + 1
      if free >= 2 then return end
    end
  end
  local soon = game.tick + C.RESCAN_DELAY
  if site.next_scan > soon then site.next_scan = soon end
end

function T.claim(site, cannon_id)
  local q = T.peek(site)
  if not q then return nil end
  site.reserved[q.id] = cannon_id
  local m = site.markers[q.id]
  if m then destroy_marker(m); site.markers[q.id] = nil end
  T.update_markers(site)
  check_low(site)
  return q.entity, q.id
end

function T.release(site, id)
  if site.reserved[id] then
    site.reserved[id] = nil
    -- Drop dead targets from the queue; a survivor (a tough worm) stays queued for the next shot.
    for i = #site.queue, 1, -1 do
      if not site.queue[i].entity.valid then table.remove(site.queue, i) end
    end
    T.update_markers(site)
    check_low(site)
  end
end

return T
