-- Startup settings shape the cannon prototype; map settings can be changed in a running game.
data:extend({
  {type = "int-setting", name = "ol-shot-energy", setting_type = "startup",
    default_value = 500, minimum_value = 10, maximum_value = 100000, order = "a[energy]"},
  {type = "int-setting", name = "ol-charge-rate", setting_type = "startup",
    default_value = 10, minimum_value = 1, maximum_value = 10000, order = "b[rate]"},

  {type = "int-setting", name = "ol-damage", setting_type = "runtime-global",
    default_value = 2500, minimum_value = 1, maximum_value = 1000000, order = "a[damage]"},
  {type = "double-setting", name = "ol-blast-radius", setting_type = "runtime-global",
    default_value = 8, minimum_value = 1, maximum_value = 32, order = "b[radius]"},
  {type = "int-setting", name = "ol-range", setting_type = "runtime-global",
    default_value = 448, minimum_value = 0, maximum_value = 100000, order = "c[range]"},
  {type = "bool-setting", name = "ol-target-units", setting_type = "runtime-global",
    default_value = true, order = "d[units]"},
  {type = "bool-setting", name = "ol-target-demolishers", setting_type = "runtime-global",
    default_value = false, order = "e[demolishers]"},
})
