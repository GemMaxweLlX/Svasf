local legacy = require "__FreightForwarding__.prototypes.legacy"
local C = require "__FreightForwarding__.prototypes.collision-util"

-- Adjust water autoplace (max_elevation, influence), see ff_water_autoplace in map-gen.lua
-- Vanilla 1.1:  Water: (0, 100), Deepwater: (-2, 200)
local function water_autoplace(max_elevation, influence)
  return { probability_expression = "ff_water_autoplace(" .. max_elevation .. ", " .. influence .. ")" }
end

data.raw["tile"]["water-shallow"].autoplace = water_autoplace(0, 25)
data.raw["tile"]["water"].autoplace = water_autoplace(-2.5, 100)
data.raw["tile"]["deepwater"].autoplace = water_autoplace(-8, 200)

local mud_water = data.raw.tile["water-mud"]
mud_water.walking_speed_modifier = 0.7  -- Default 0.8
mud_water.vehicle_friction_modifier = 32

local shallow_water = data.raw.tile["water-shallow"]
shallow_water.walking_speed_modifier = 0.7  -- Default 0.8
shallow_water.vehicle_friction_modifier = 32  -- Default 1
-- doodad stops decoratives spawning on shallow water
shallow_water.collision_mask = C.mask{ "water_tile", "floor", "resource", "doodad" }

-- Allow player to swim in water
local water = data.raw.tile["water"]
local deep_water = data.raw.tile["deepwater"]
water.walking_speed_modifier = 0.25
deep_water.walking_speed_modifier = 0.25

for _, water_tile in pairs{water, deep_water} do
  C.remove_layer(water_tile, "player")
end

legacy.extend{
  {
    type = "sprite",
    name = "ff-life-ring-front",
    filename = "__FreightForwarding__/graphics/life-ring/life-ring-front.png",
    width = 120,
    height = 81,
  },
  {
    type = "sprite",
    name = "ff-life-ring-back",
    filename = "__FreightForwarding__/graphics/life-ring/life-ring-back.png",
    width = 120,
    height = 81,
  },
  {
    type = "sprite",
    name = "ff-life-ring-front-shadow",
    filename = "__FreightForwarding__/graphics/life-ring/life-ring.png",
    width = 120,
    height = 81,
    draw_as_shadow = true,
  },
  {
    type = "sprite",
    name = "ff-water-legs",
    filename = "__FreightForwarding__/graphics/life-ring/water-legs.png",
    width = 100,
    height = 100,
    tint = {a=0.6, r=0.2,g=0.2,b=0.2},
  },
  {
    type = "explosion",
    name = "ff-life-ring-splash",
    localised_name = {"entity-name.water-splash"},
    icon = "__base__/graphics/icons/fluid/water.png",
    icon_size = 64, icon_mipmaps = 4,
    flags = {"not-on-map", "hidden", "placeable-off-grid"},
    subgroup = "fluid-explosions",
    animations = util.empty_sprite(),
    created_effect =
    {
      type = "direct",
      action_delivery =
      {
        type = "instant",
        target_effects =
        {
          type = "create-particle",
          repeat_count = 3,
          repeat_count_deviation = 2,
          particle_name = "tintable-water-particle",  -- 2.x: "deep-water-particle" was removed
          tint = {0.226, 0.341, 0.337, 0.314},
          offsets =
          {
            { 0, 0 }
          },
          offset_deviation = { { -0.15, -0.15 }, { 0.15, 0.15 } },
          initial_height = 0,
          initial_height_deviation = 0.01,
          initial_vertical_speed = 0.02,
          initial_vertical_speed_deviation = 0.005,
          speed_from_center = 0.01,
          speed_from_center_deviation = 0.003,
          frame_speed = 1,
          frame_speed_deviation = 0,
          tail_length = 9,
          tail_length_deviation = 0,
          tail_width = 1
        }
      }
    }
  },
}

-- Extended mode: deep water is darker on the map, so it is easy to see where only ships can go
if not settings.startup["ff-classic-mode"].value then
  for _, name in pairs{"deepwater", "deepwater-green"} do
    local tile = data.raw.tile[name]
    local c = tile and tile.map_color
    if c then
      local r, g, b = c.r or c[1] or 0, c.g or c[2] or 0, c.b or c[3] or 0
      local k = (r > 1 or g > 1 or b > 1) and 1 or 255  -- colours may be 0..1 or 0..255
      tile.map_color = {r = r * k * 0.5 / 255, g = g * k * 0.5 / 255, b = b * k * 0.65 / 255}
    end
  end
end
