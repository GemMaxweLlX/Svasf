-- Island orders (extended mode, with Intermodal Containers and Cargo Ships). Runs in data-updates.
-- After the technology, settlements on other islands of Nauvis order containers of goods, one order at a time, and pay
-- with containers of raw resources that have to be shipped home (scripts/island-orders.lua). Fills the middle of the
-- game on Nauvis and shows how contracts work before the interstellar ones.

if settings.startup["ff-classic-mode"].value then return end
if not data.raw.item["ic-container"] then return end

local chest = data.raw.container["wooden-chest"]
if not chest then return end
local TINT = {r = 0.75, g = 1, b = 0.55, a = 1}

local function tinted(prototype)
  local icons = table.deepcopy(prototype.icons or {{icon = prototype.icon, icon_size = prototype.icon_size or 64}})
  for _, icon in pairs(icons) do icon.tint = TINT end
  return icons
end

local post = table.deepcopy(chest)
post.name = "ff-island-post"
post.localised_name = {"entity-name.ff-island-post"}
post.localised_description = {"entity-description.ff-island-post"}
post.icons = tinted(chest)
post.icon = nil
post.minable = nil
post.inventory_size = 32
post.max_health = 500
post.flags = {"placeable-neutral", "not-blueprintable", "not-deconstructable", "not-upgradable", "not-flammable"}
post.collision_box = {{-0.9, -0.9}, {0.9, 0.9}}
post.selection_box = {{-1, -1}, {1, 1}}
post.map_color = {0.6, 1, 0.4}
post.next_upgrade = nil
post.fast_replaceable_group = nil
post.surface_conditions = nil
local function scale(t)
  if type(t) ~= "table" then return end
  if t.filename or t.filenames then
    t.scale = (t.scale or 1) * 2
    if t.shift then t.shift = {(t.shift[1] or t.shift.x) * 2, (t.shift[2] or t.shift.y) * 2} end
    if not t.draw_as_shadow then t.tint = TINT end
  end
  for _, v in pairs(t) do scale(v) end
end
scale(post.picture)

local prerequisites = {}
for _, name in pairs{"ff-transport-science-pack", "ic-containerization-1", "cargo_ships"} do
  if data.raw.technology[name] then prerequisites[#prerequisites + 1] = name end
end
local ingredients = {{"automation-science-pack", 1}, {"logistic-science-pack", 1}}
if data.raw.tool["ff-transport-science-pack"] then ingredients[#ingredients + 1] = {"ff-transport-science-pack", 1} end

data:extend{
  post,
  {
    type = "technology",
    name = "ff-island-orders",
    localised_name = {"technology-name.ff-island-orders"},
    localised_description = {"technology-description.ff-island-orders"},
    icons = {{icon = "__base__/graphics/technology/logistics-2.png", icon_size = 256, tint = TINT}},
    effects = {{type = "nothing", effect_description = {"technology-description.ff-island-orders-effect"}}},
    prerequisites = prerequisites,
    unit = {count = 150, ingredients = ingredients, time = 30},
  },
}
