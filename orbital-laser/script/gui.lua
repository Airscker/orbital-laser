-- A panel beside the cannon's own (accumulator) window: where it is, charge, targets, the next
-- target with a live camera, the per-planet switches and the circuit condition.
local C = require("script.constants")
local T = require("script.targets")
local K = require("script.cannon")
local Gui = {}

local SPRITE = {
  [defines.entity_status_diode.green] = "utility/status_working",
  [defines.entity_status_diode.yellow] = "utility/status_yellow",
  [defines.entity_status_diode.red] = "utility/status_not_working",
}

local function root(player) return player.gui.relative.ol_panel end

function Gui.destroy(player)
  local f = root(player)
  if f then f.destroy() end
  storage.open[player.index] = nil
end

local function row(tbl, key, caption)
  tbl.add{type = "label", caption = caption, style = "bold_label"}
  local flow = tbl.add{type = "flow", name = key .. "_row", direction = "horizontal"}
  flow.style.vertical_align = "center"
  return flow
end

function Gui.open(player, entity)
  Gui.destroy(player)
  local c = storage.cannons[entity.unit_number]
  if not c then return end
  local frame = player.gui.relative.add{type = "frame", name = "ol_panel", direction = "vertical",
    caption = {"ol-gui.title"},
    anchor = {gui = defines.relative_gui_type.accumulator_gui, position = defines.relative_gui_position.right,
      names = {C.NAME}}}
  local inner = frame.add{type = "frame", name = "panel_inner", style = "inside_shallow_frame_with_padding", direction = "vertical"}
  inner.style.width = 340
  local status = inner.add{type = "flow", name = "status_row", direction = "horizontal"}
  status.style.vertical_align = "center"
  status.add{type = "sprite", name = "status_icon", sprite = "utility/status_working"}
  local caption = status.add{type = "label", name = "status_text"}
  caption.style.single_line = false
  caption.style.maximal_width = 290
  inner.add{type = "line"}

  local tbl = inner.add{type = "table", name = "fact_table", column_count = 2}
  tbl.style.horizontal_spacing = 12
  tbl.style.vertical_spacing = 4
  row(tbl, "orbit", {"ol-gui.orbit"}).add{type = "label", name = "fact_value"}
  local charge = row(tbl, "charge", {"ol-gui.charge"})
  local bar = charge.add{type = "progressbar", name = "charge_bar", value = 0}
  bar.style.width = 120
  charge.add{type = "label", name = "fact_value"}
  row(tbl, "targets", {"ol-gui.targets"}).add{type = "label", name = "fact_value"}
  local nxt = row(tbl, "next", {"ol-gui.next"}).add{type = "label", name = "fact_value"}
  nxt.style.single_line = false
  nxt.style.maximal_width = 200
  row(tbl, "record", {"ol-gui.record"}).add{type = "label", name = "fact_value"}

  local cam_frame = inner.add{type = "frame", name = "camera_frame", style = "deep_frame_in_shallow_frame"}
  cam_frame.style.top_margin = 6
  local cam = cam_frame.add{type = "camera", name = "target_camera", position = {0, 0}, zoom = 0.35}
  cam.style.width = 316
  cam.style.height = 180

  inner.add{type = "line"}
  inner.add{type = "label", caption = {"ol-gui.planets"}, style = "bold_label", tooltip = {"ol-gui.planets-tooltip"}}
  local planets = inner.add{type = "table", name = "planet_table", column_count = 3}
  local names = {}
  for name, planet in pairs(game.planets) do
    if not planet.prototype.hidden then names[#names + 1] = name end
  end
  table.sort(names, function(a, b) return game.planets[a].prototype.order < game.planets[b].prototype.order end)
  for _, name in ipairs(names) do
    planets.add{type = "checkbox", name = "planet_" .. name, state = K.planet_enabled(entity.force, name),
      caption = {"", "[planet=" .. name .. "] ", {"space-location-name." .. name}},
      tooltip = {"ol-gui.planet-tooltip", {"space-location-name." .. name}}, tags = {ol_planet = name}}
  end

  inner.add{type = "line"}
  local circuit = inner.add{type = "flow", name = "circuit_row", direction = "horizontal"}
  circuit.style.vertical_align = "center"
  circuit.add{type = "label", caption = {"ol-gui.circuit"}, tooltip = {"ol-gui.circuit-tooltip"}}
  circuit.add{type = "choose-elem-button", name = "signal_button", elem_type = "signal", signal = c.signal,
    tags = {ol_signal = true}, style = "slot_button_in_shallow_frame"}
  circuit.add{type = "label", caption = "> 0"}

  storage.open[player.index] = entity.unit_number
  Gui.refresh(player)
end

local function target_text(e)
  local p = e.position
  return {"", "[entity=" .. e.name .. "] ", e.localised_name,
    string.format(" [gps=%d,%d,%s]", math.floor(p.x), math.floor(p.y), e.surface.name)}
end

function Gui.refresh(player)
  local frame = root(player)
  local id = storage.open[player.index]
  local c = id and storage.cannons[id]
  if not (frame and c and c.entity.valid) then return end
  local inner = frame.panel_inner
  inner.status_row.status_icon.sprite = SPRITE[c.entity.custom_status and c.entity.custom_status.diode] or "utility/status_yellow"
  inner.status_row.status_text.caption = K.status_caption(c)
  local facts = inner.fact_table
  local where = c.status
  if c.planet and (where ~= "transit" and where ~= "not-platform") then
    facts.orbit_row.fact_value.caption = {"", "[planet=" .. c.planet .. "] ", {"space-location-name." .. c.planet}}
  else
    facts.orbit_row.fact_value.caption = {"ol-gui.orbit-" .. (where == "not-platform" and "none" or "transit")}
  end
  facts.charge_row.charge_bar.value = c.charge or 0
  local e = c.entity
  facts.charge_row.fact_value.caption = string.format("%d%%  %.0f / %.0f MJ", math.floor((c.charge or 0) * 100),
    e.energy / 1e6, e.electric_buffer_size / 1e6)
  local site = c.site
  facts.targets_row.fact_value.caption = site and (site.scanned and tostring(site.count) or "…") or "–"

  local next_target = (c.target and c.target.valid and c.target) or (site and T.peek(site) and T.peek(site).entity)
  local cam = inner.camera_frame.target_camera
  if next_target then
    facts.next_row.fact_value.caption = target_text(next_target)
    cam.surface_index = next_target.surface.index
    cam.position = next_target.position
    inner.camera_frame.visible = true
  else
    facts.next_row.fact_value.caption = "–"
    inner.camera_frame.visible = false
  end
  facts.record_row.fact_value.caption = {"ol-gui.record-value", c.shots, c.kills}
end

function Gui.refresh_all()
  for index in pairs(storage.open) do
    local player = game.get_player(index)
    if player and player.valid then Gui.refresh(player) else storage.open[index] = nil end
  end
end

function Gui.on_checked(event)
  local el = event.element
  local planet = el.tags and el.tags.ol_planet
  if not planet then return end
  local player = game.get_player(event.player_index)
  local fi = player.force.index
  storage.disabled[fi] = storage.disabled[fi] or {}
  storage.disabled[fi][planet] = (not el.state) or nil
  for _, c in pairs(storage.cannons) do
    if c.entity.valid and c.entity.force.index == fi then K.update(c, game.tick) end
  end
  Gui.refresh(player)
end

function Gui.on_elem_changed(event)
  local el = event.element
  if not (el.tags and el.tags.ol_signal) then return end
  local player = game.get_player(event.player_index)
  local c = storage.cannons[storage.open[player.index] or 0]
  if not c then return end
  c.signal = el.elem_value
  K.update(c, game.tick)
  Gui.refresh(player)
end

return Gui
