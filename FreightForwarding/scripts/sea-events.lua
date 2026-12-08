-- Sea events on Nauvis (not in classic mode: they need the prototypes of prototypes/sea-events.lua).
-- Events only start while there are ships on the sea of Nauvis, so they never bother the island stage of a game.
--   Storm:          now and then (not every night) after a warning; for a few minutes ships go slower and moving ships
--                   can be hit by waves, unless a powered lighthouse is near (the sea analogue of Fulgora's
--                   lightning rods). Setting ff-sea-storms.
--   Tailwind:       for a few minutes ships on Nauvis burn no fuel. Setting ff-sea-bonus-events.
--   Drifting cargo: a crate with useful goods washes up by a shore not far from a ship, with a map tag; it sinks
--                   after a while. Setting ff-sea-bonus-events.

local SURFACE = "nauvis"
local LIGHTHOUSE = "ff-lighthouse"
local LIGHTHOUSE_RADIUS = 48  -- keep in step with prototypes/sea-events.lua
local CRATE = "ff-drifting-cargo"

local MINUTE = 60 * 60
local STORM_GAP = {20, 50}       -- minutes between storms
local STORM_WARNING = 1          -- minutes of warning
local STORM_LENGTH = {3, 5}      -- minutes
local STORM_SPEED = 0.6          -- share of top speed
local WAVE_CHANCE = 0.05         -- per moving ship carriage and second
local WAVE_DAMAGE = 40
local WIND_GAP = {30, 60}
local WIND_LENGTH = {3, 4}
local CRATE_GAP = {30, 60}
local CRATE_LIFETIME = 45
local RETRY = 5                  -- minutes, when an event is due but no ship is at sea

local LOOT = {
  {"iron-plate", 100, 200}, {"copper-plate", 100, 200}, {"steel-plate", 30, 60}, {"plastic-bar", 30, 60},
  {"electronic-circuit", 40, 80}, {"advanced-circuit", 10, 30}, {"engine-unit", 5, 15}, {"solid-fuel", 30, 60},
  {"lead-plate", 50, 100}, {"stone-brick", 100, 200}, {"concrete", 100, 200}, {"repair-pack", 10, 20},
}

local function minutes(range) return math.random(range[1] * MINUTE, range[2] * MINUTE) end

local function state()
  local s = storage.ff_sea_events
  if not s then
    s = {storm = "calm", storm_at = game.tick + minutes(STORM_GAP), storm_end = 0,
         wind_at = game.tick + minutes(WIND_GAP), wind_end = 0,
         crate_at = game.tick + minutes(CRATE_GAP), crates = {}}
    storage.ff_sea_events = s
  end
  return s
end

local ship_names
local function is_ship(name)
  if not ship_names then
    ship_names = {}
    for _, entry in pairs(prototypes.mod_data) do
      if entry.data_type == "cargo-ships.ship-definition" then
        for _, n in pairs{entry.data.name, entry.data.engine} do
          if n then ship_names[n] = true end
        end
      end
    end
  end
  return ship_names[name]
end

local function ship_trains(surface)
  local result = {}
  for _, train in pairs(game.train_manager.get_trains{surface = surface}) do
    local carriages = train.carriages
    if carriages[1] and is_ship(carriages[1].name) then result[#result + 1] = train end
  end
  return result
end

local function cap_speed(train, factor)
  local limit = train.max_forward_speed * factor
  if train.speed > limit then train.speed = limit
  elseif train.speed < -limit then train.speed = -limit end
end

local function sheltered(surface, position)
  for _, lighthouse in pairs(surface.find_entities_filtered{name = LIGHTHOUSE, position = position,
                                                            radius = LIGHTHOUSE_RADIUS}) do
    if lighthouse.energy > 0 then return true end
  end
  return false
end

local function tell(surface, message)
  for _, player in pairs(game.connected_players) do
    if player.surface == surface then player.print(message) end
  end
end

---------------------------------------------------------------------------------------------------
-- Storm

local function storms_on() return prototypes.entity[LIGHTHOUSE] and settings.global["ff-sea-storms"].value end

local function storm_schedule(surface, s)
  local tick = game.tick
  if s.storm == "calm" then
    if not storms_on() then return end
    if tick >= s.storm_at - STORM_WARNING * MINUTE then
      if #ship_trains(surface) == 0 then
        s.storm_at = tick + RETRY * MINUTE + STORM_WARNING * MINUTE
        return
      end
      s.storm = "warning"
      tell(surface, {"ff-sea.storm-warning"})
    end
  elseif s.storm == "warning" then
    if tick >= s.storm_at then
      s.storm = "storm"
      s.storm_end = tick + minutes(STORM_LENGTH)
      s.wind_end = 0
      tell(surface, {"ff-sea.storm-start"})
    end
  elseif s.storm == "storm" then
    if tick >= s.storm_end or not storms_on() then
      s.storm = "calm"
      s.storm_at = tick + minutes(STORM_GAP)
      tell(surface, {"ff-sea.storm-end"})
    end
  end
end

local function storm_speed(surface, s)
  if s.storm ~= "storm" then return end
  for _, train in pairs(ship_trains(surface)) do
    local front = train.front_stock
    if train.speed ~= 0 and front and not sheltered(surface, front.position) then cap_speed(train, STORM_SPEED) end
  end
end

local function storm_waves(surface, s)
  if s.storm ~= "storm" then return end
  for _, train in pairs(ship_trains(surface)) do
    if train.speed ~= 0 then
      for _, carriage in pairs(train.carriages) do
        if carriage.valid and math.random() < WAVE_CHANCE and not sheltered(surface, carriage.position) then
          carriage.damage(WAVE_DAMAGE, "neutral", "physical")
        end
      end
    end
  end
end

---------------------------------------------------------------------------------------------------
-- Tailwind

local function bonus_on() return settings.global["ff-sea-bonus-events"].value end

local function wind_schedule(surface, s)
  local tick = game.tick
  if s.wind_end > 0 then
    if tick >= s.wind_end then
      s.wind_end = 0
      s.wind_at = tick + minutes(WIND_GAP)
      tell(surface, {"ff-sea.wind-end"})
    end
  elseif tick >= s.wind_at and bonus_on() then
    if s.storm ~= "calm" or #ship_trains(surface) == 0 then
      s.wind_at = tick + RETRY * MINUTE
      return
    end
    s.wind_end = tick + minutes(WIND_LENGTH)
    tell(surface, {"ff-sea.wind-start"})
  end
end

local function wind_fuel(surface, s)
  if s.wind_end == 0 then return end
  for _, train in pairs(ship_trains(surface)) do
    for _, carriage in pairs(train.carriages) do
      local burner = carriage.burner
      local burning = burner and burner.currently_burning
      if burning then
        local name = burning.name
        local item = type(name) == "string" and prototypes.item[name] or name
        if item and item.fuel_value and item.fuel_value > 0 then burner.remaining_burning_fuel = item.fuel_value end
      end
    end
  end
end

---------------------------------------------------------------------------------------------------
-- Drifting cargo

local function find_shore(surface, force, center)
  local angle = math.random() * 2 * math.pi
  local distance = math.random(64, 192)
  local x, y = center.x + math.cos(angle) * distance, center.y + math.sin(angle) * distance
  if not force.is_chunk_charted(surface, {math.floor(x / 32), math.floor(y / 32)}) then return nil end
  local names = {}
  for _, name in pairs{"water", "water-green"} do
    if prototypes.tile[name] then names[#names + 1] = name end
  end
  local water = surface.find_tiles_filtered{area = {{x - 24, y - 24}, {x + 24, y + 24}}, name = names, limit = 600}
  for _ = 1, math.min(#water, 40) do
    local tile = water[math.random(#water)]
    local p = tile.position
    if surface.count_tiles_filtered{position = {p.x + 0.5, p.y + 0.5}, radius = 2.5, collision_mask = "ground_tile",
                                    limit = 1} > 0 then
      return {p.x + 0.5, p.y + 0.5}
    end
  end
  return nil
end

local function spawn_crate(surface, s)
  local trains = ship_trains(surface)
  if #trains == 0 then return false end
  local train = trains[math.random(#trains)]
  local front = train.front_stock
  if not front then return false end
  local force = front.force
  local position
  for _ = 1, 5 do
    position = find_shore(surface, force, front.position)
    if position then break end
  end
  if not position then return false end
  local crate = surface.create_entity{name = CRATE, position = position, force = "neutral"}
  if not crate then return false end
  local inventory = crate.get_inventory(defines.inventory.chest)
  local loot = {}
  for _, entry in pairs(LOOT) do
    if prototypes.item[entry[1]] then loot[#loot + 1] = entry end
  end
  for _ = 1, 3 do
    if #loot == 0 then break end
    local entry = table.remove(loot, math.random(#loot))
    inventory.insert{name = entry[1], count = math.random(entry[2], entry[3])}
  end
  local tag = force.add_chart_tag(surface, {position = position, icon = {type = "item", name = "wooden-chest"},
                                            text = ""})
  s.crates[#s.crates + 1] = {entity = crate, tag = tag, expires = game.tick + CRATE_LIFETIME * MINUTE}
  force.print({"ff-sea.cargo-adrift", CRATE_LIFETIME, string.format("[gps=%d,%d,%s]", position[1], position[2],
                                                                     surface.name)})
  return true
end

local function crate_schedule(surface, s)
  local tick = game.tick
  if tick >= s.crate_at and bonus_on() and prototypes.entity[CRATE] then
    s.crate_at = tick + (spawn_crate(surface, s) and minutes(CRATE_GAP) or RETRY * MINUTE)
  end
  for i = #s.crates, 1, -1 do
    local record = s.crates[i]
    local crate = record.entity
    local gone = not crate.valid
    if not gone and (tick >= record.expires or crate.get_inventory(defines.inventory.chest).is_empty()) then
      crate.destroy()
      gone = true
    end
    if gone then
      if record.tag and record.tag.valid then record.tag.destroy() end
      table.remove(s.crates, i)
    end
  end
end

---------------------------------------------------------------------------------------------------

local function active()
  return prototypes.entity[LIGHTHOUSE] or prototypes.entity[CRATE]
end

---@type ScriptLib
local SeaEvents = {}

SeaEvents.on_nth_tick = {
  [10] = function()
    if not storage.ff_sea_events then return end
    local surface = game.surfaces[SURFACE]
    if surface then storm_speed(surface, storage.ff_sea_events) end
  end,
  [60] = function()
    if not active() then return end
    local surface = game.surfaces[SURFACE]
    if not surface then return end
    local s = state()
    storm_schedule(surface, s)
    storm_waves(surface, s)
    wind_schedule(surface, s)
    wind_fuel(surface, s)
    crate_schedule(surface, s)
  end,
}

SeaEvents.add_commands = function()
  commands.add_command("ff-sea-event", {"ff-sea.command-help"}, function(command)
    local player = command.player_index and game.get_player(command.player_index)
    if player and not player.admin then return end
    local surface = game.surfaces[SURFACE]
    if not (surface and active()) then return end
    local s = state()
    local tick = game.tick
    if command.parameter == "storm" then
      s.storm = "warning"
      s.storm_at = tick + 60
      tell(surface, {"ff-sea.storm-warning"})
    elseif command.parameter == "wind" then
      s.wind_at = tick
    elseif command.parameter == "cargo" then
      s.crate_at = tick
    end
  end)
end

return SeaEvents
