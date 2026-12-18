data:extend({
  {
    type = "technology",
    name = "ol-orbital-laser",
    icon = "__orbital-laser__/graphics/technology/orbital-laser.png",
    icon_size = 256,
    effects = {{type = "unlock-recipe", recipe = "ol-orbital-laser-cannon"}},
    prerequisites = {"space-platform-thruster", "laser-turret"},
    unit = {
      count = 1000,
      time = 60,
      ingredients = {
        {"automation-science-pack", 1},
        {"logistic-science-pack", 1},
        {"military-science-pack", 1},
        {"chemical-science-pack", 1},
        {"space-science-pack", 1},
      },
    },
  },
})
