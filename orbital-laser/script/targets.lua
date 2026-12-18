-- Target finding, one "site" per (force, planet surface).
--
-- While at least one cannon of a force is above a planet, the site is scanned every few seconds:
-- enemy creatures within range of the force's radars and cargo landing pads, in charted chunks,
-- nearest first (nests and worms ahead of wandering units at a similar distance). The best few
-- distinct strike spots form the queue, and each queued target gets a marker on the map and in the
-- world. When no cannon is above the planet any more, the site is cleared with its markers.
local C = require("script.constants")
local T = {}

local function blast_radius() return settings.global["ol-blast-radius"].value end

-- Creature types the cannon locks on to.
function T.target_types()
  local types = {"unit-spawner", "turret"}
  if settings.global["ol-target-units"].value then
    types[#types + 1] = "unit"
    types[#types + 1] = "spider-unit"
  end
  if settings.global["ol-target-demolishers"].value then types[#types + 1] = "segmented-unit" end
  return types
end

-- Creature types the blast hurts. Units are always hurt (they guard their nests); demolishers only
-- when they may be targeted.
function T.damage_types()
  local types = {"unit-spawner", "turret", "unit", "spider-unit"}
  if settings.global["ol-target-demolishers"].value then types[#types + 1] = "segmented-unit" end
  return types
end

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

-- Markers --------------------------------------------------------------------------------------
local function destroy_marker(m)
  for _, obj in pairs(m) do if obj.valid then obj.destroy() end end
end

local function queued_marker(site, entity)
  local d = blast_radius() * 2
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
      m.label.text = "[img=ol-marker-queued]" .. n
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
end

-- Scanning -------------------------------------------------------------------------------------
local function begin_scan(site)
  local force, surface = site.force, site.surface
  local range = settings.global["ol-range"].value
  local centres = {}
  if range > 0 then
    for _, e in pairs(surface.find_entities_filtered{force = force, type = {"radar", "cargo-landing-pad"}}) do
      centres[#centres + 1] = e.position
    end
  end
  if #centres == 0 then centres[1] = force.get_spawn_position(surface) end
  site.scan = {centres = centres, i = 0, range = range, found = {},
    forces = T.target_forces(force), types = T.target_types()}
end

local function finish_scan(site)
  local sc = site.scan
  site.scan = nil
  local force, surface = site.force, site.surface
  local list, charted = {}, {}
  for id, f in pairs(sc.found) do
    local e = f.entity
    if e.valid then
      local p = e.position
      local cx, cy = math.floor(p.x / 32), math.floor(p.y / 32)
      local ck = cx * 1000003 + cy
      local ok = charted[ck]
      if ok == nil then
        ok = force.is_chunk_charted(surface, {cx, cy})
        charted[ck] = ok
      end
      if ok then list[#list + 1] = {entity = e, id = id, position = p, score = f.d - (C.PRIORITY[e.type] or 0)} end
    end
  end
  table.sort(list, function(a, b) return a.score < b.score end)
  site.count = #list
  -- Distinct strike spots: skip a candidate that an earlier pick's blast would already cover.
  local r = blast_radius() * 0.75
  local r2 = r * r
  local queue = {}
  for _, cand in ipairs(list) do
    local p, near = cand.position, false
    for _, q in ipairs(queue) do
      local dx, dy = q.position.x - p.x, q.position.y - p.y
      if dx * dx + dy * dy < r2 then near = true break end
    end
    if not near then
      queue[#queue + 1] = cand
      if #queue >= C.QUEUE_SIZE then break end
    end
  end
  site.queue = queue
  site.scanned = true
  site.next_scan = game.tick + C.SCAN_INTERVAL
  T.update_markers(site)
end

local function add(found, e, centre)
  local id = e.unit_number
  if not id then return end
  local p = e.position
  local dx, dy = p.x - centre.x, p.y - centre.y
  local d = math.sqrt(dx * dx + dy * dy)
  local f = found[id]
  if f then
    if d < f.d then f.d = d end
  else
    found[id] = {entity = e, d = d}
  end
end

-- One radar (or the whole planet, with range 0) per call, so big bases spread the work over ticks.
local function scan_step(site)
  local sc = site.scan
  if #sc.forces == 0 then return finish_scan(site) end
  if sc.range == 0 then
    local origin = sc.centres[1]
    for _, e in pairs(site.surface.find_entities_filtered{force = sc.forces, type = sc.types}) do add(sc.found, e, origin) end
    return finish_scan(site)
  end
  sc.i = sc.i + 1
  local c = sc.centres[sc.i]
  if not c then return finish_scan(site) end
  for _, e in pairs(site.surface.find_entities_filtered{position = c, radius = sc.range, force = sc.forces, type = sc.types}) do
    add(sc.found, e, c)
  end
end

function T.tick(tick)
  for key, site in pairs(storage.sites) do
    if not (site.surface.valid and site.force.valid) then
      T.clear(site)
      storage.sites[key] = nil
    elseif site.active_until < tick then
      if site.scanned or next(site.markers) then T.clear(site) end
    elseif site.scan then
      scan_step(site)
    elseif tick >= site.next_scan then
      begin_scan(site)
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

function T.claim(site, cannon_id)
  local q = T.peek(site)
  if not q then return nil end
  site.reserved[q.id] = cannon_id
  local m = site.markers[q.id]
  if m then destroy_marker(m); site.markers[q.id] = nil end
  T.update_markers(site)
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
  end
end

return T
