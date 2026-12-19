-- Startup settings shape the cannon prototype; map settings can be changed in a running game.
data:extend({
  {type = "double-setting", name = "ol-shot-energy", setting_type = "startup",
    default_value = 50, minimum_value = 1, maximum_value = 100000, order = "a[energy]"},
  {type = "double-setting", name = "ol-charge-rate", setting_type = "startup",
    default_value = 5, minimum_value = 0.1, maximum_value = 10000, order = "b[rate]"},

  {type = "double-setting", name = "ol-lock-time", setting_type = "runtime-global",
    default_value = 2, minimum_value = 0.5, maximum_value = 60, order = "a[lock]"},
  {type = "int-setting", name = "ol-damage", setting_type = "runtime-global",
    default_value = 2500, minimum_value = 1, maximum_value = 1000000, order = "a[lock]-b[damage]"},
  {type = "double-setting", name = "ol-blast-radius", setting_type = "runtime-global",
    default_value = 8, minimum_value = 1, maximum_value = 32, order = "b[radius]"},
  {type = "int-setting", name = "ol-range", setting_type = "runtime-global",
    default_value = 448, minimum_value = 0, maximum_value = 100000, order = "c[range]"},
  {type = "bool-setting", name = "ol-target-units", setting_type = "runtime-global",
    default_value = true, order = "d[units]"},
  {type = "bool-setting", name = "ol-target-demolishers", setting_type = "runtime-global",
    default_value = false, order = "e[demolishers]"},
})
