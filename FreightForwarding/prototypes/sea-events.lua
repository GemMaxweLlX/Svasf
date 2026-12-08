-- Sea events on Nauvis (all games except classic mode). Runs in data-updates, after sea-infrastructure.
--   * lighthouse: a big lamp on the shore; ships within its range ride out storms (scripts/sea-events.lua)
--   * drifting cargo: a crate washed up near a shore, spawned by scripts/sea-events.lua; open it and take the loot

if settings.startup["ff-classic-mode"].value then return end

local NAUVIS = mods["space-age"] and {{property = "pressure", min = 1000, max = 1000}} or nil

local function tinted(prototype, tint)
  local icons = table.deepcopy(prototype.icons or {{icon = prototype.icon, icon_size = prototype.icon_size or 64}})
  for _, icon in pairs(icons) do icon.tint = tint end
  return icons
end

local function tint_sprites(t, tint)
  if type(t) ~= "table" then return end
  if (t.filename or t.filenames or t.stripes) and not t.draw_as_shadow and not t.draw_as_light then t.tint = tint end
  for _, v in pairs(t) do tint_sprites(v, tint) end
end

local function scale_sprites(t, k)
  if type(t) ~= "table" then return end
  if t.filename or t.filenames or t.stripes then
    t.scale = (t.scale or 1) * k
    if t.shift then t.shift = {(t.shift[1] or t.shift.x) * k, (t.shift[2] or t.shift.y) * k} end
  end
  for _, v in pairs(t) do scale_sprites(v, k) end
end

---------------------------------------------------------------------------------------------------
-- Lighthouse

local LIGHTHOUSE_RADIUS = 48  -- keep in step with scripts/sea-events.lua

local lamp = data.raw.lamp["small-lamp"]
local lamp_item = data.raw.item["small-lamp"]
local ingredients = {
  {type = "item", name = "small-lamp", amount = 4},
  {type = "item", name = "stone-brick", amount = 50},
  {type = "item", name = "steel-plate", amount = 20},
  {type = "item", name = "electronic-circuit", amount = 10},
}
local have_ingredients = true
for _, ingredient in pairs(ingredients) do
  if not data.raw.item[ingredient.name] then have_ingredients = false end
end

if lamp and lamp_item and have_ingredients then
  local tint = {r = 1, g = 0.85, b = 0.55, a = 1}
  local lighthouse = table.deepcopy(lamp)
  lighthouse.name = "ff-lighthouse"
  lighthouse.localised_name = {"entity-name.ff-lighthouse"}
  lighthouse.localised_description = {"entity-description.ff-lighthouse", tostring(LIGHTHOUSE_RADIUS)}
  lighthouse.icons = tinted(lamp, tint)
  lighthouse.icon = nil
  lighthouse.minable = {mining_time = 0.5, result = "ff-lighthouse"}
  lighthouse.max_health = 400
  lighthouse.collision_box = {{-0.8, -0.8}, {0.8, 0.8}}
  lighthouse.selection_box = {{-1, -1}, {1, 1}}
  lighthouse.energy_usage_per_tick = "60kW"
  lighthouse.always_on = true
  lighthouse.light = {intensity = 0.9, size = 64, color = {r = 1, g = 0.95, b = 0.8}}
  lighthouse.light_when_colored = {intensity = 0.9, size = 64}
  lighthouse.next_upgrade = nil
  lighthouse.fast_replaceable_group = nil
  lighthouse.surface_conditions = NAUVIS
  lighthouse.radius_visualisation_specification = {
    sprite = {filename = "__base__/graphics/entity/small-electric-pole/electric-pole-radius-visualization.png",
              width = 12, height = 12},
    distance = LIGHTHOUSE_RADIUS,
    draw_in_cursor = true,
    draw_on_selection = true,
  }
  for _, key in pairs{"picture_off", "picture_on"} do
    scale_sprites(lighthouse[key], 2)
    tint_sprites(lighthouse[key], tint)
  end

  local item = table.deepcopy(lamp_item)
  item.name = "ff-lighthouse"
  item.localised_name = {"entity-name.ff-lighthouse"}
  item.localised_description = {"entity-description.ff-lighthouse", tostring(LIGHTHOUSE_RADIUS)}
  item.icons = tinted(lamp_item, tint)
  item.icon = nil
  item.place_result = "ff-lighthouse"
  item.order = (lamp_item.order or "") .. "-ff"
  item.stack_size = 10

  local prerequisites = {}
  for _, name in pairs{"ff-sea-infrastructure", "cargo_ships", "lamp"} do
    if data.raw.technology[name] then
      prerequisites[1] = name
      break
    end
  end

  data:extend{
    lighthouse,
    item,
    {type = "recipe", name = "ff-lighthouse", enabled = false, energy_required = 10, ingredients = ingredients,
     results = {{type = "item", name = "ff-lighthouse", amount = 1}}},
    {
      type = "technology",
      name = "ff-lighthouse",
      localised_name = {"technology-name.ff-lighthouse"},
      localised_description = {"technology-description.ff-lighthouse"},
      icons = tinted(lamp_item, tint),
      effects = {{type = "unlock-recipe", recipe = "ff-lighthouse"}},
      prerequisites = prerequisites,
      unit = {
        count = 150,
        ingredients = {{"automation-science-pack", 1}, {"logistic-science-pack", 1}, {"chemical-science-pack", 1}},
        time = 30,
      },
    },
  }
end

---------------------------------------------------------------------------------------------------
-- Drifting cargo: a crate in shallow water by the shore. Not built by players: only the script places it.

local chest = data.raw.container["wooden-chest"]
if chest then
  local crate = table.deepcopy(chest)
  crate.name = "ff-drifting-cargo"
  crate.localised_name = {"entity-name.ff-drifting-cargo"}
  crate.localised_description = {"entity-description.ff-drifting-cargo"}
  crate.icons = tinted(chest, {r = 0.6, g = 0.8, b = 1, a = 1})
  crate.icon = nil
  crate.minable = nil
  crate.inventory_size = 8
  crate.flags = {"placeable-neutral", "placeable-off-grid", "not-blueprintable", "not-deconstructable", "not-on-map",
                 "not-repairable", "not-upgradable"}
  crate.collision_mask = {layers = {}}
  crate.next_upgrade = nil
  crate.fast_replaceable_group = nil
  crate.surface_conditions = nil
  crate.hidden_in_factoriopedia = true
  crate.circuit_connector = nil
  crate.circuit_wire_max_distance = 0
  data:extend{crate}
end
