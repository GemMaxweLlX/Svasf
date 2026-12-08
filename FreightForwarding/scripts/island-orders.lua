-- Island orders (prototypes/island-orders.lua). Once a force has researched the technology, a settlement appears on
-- land on another island of Nauvis, with a map tag and a chat message. It orders containers of a good the force can
-- already pack and pays with containers of a raw resource, worth half as much again, once the whole order is in its
-- chest. The payment waits in the chest until it is taken; the settlement leaves when the chest is empty. One order
-- at a time per force; every fulfilled order makes the next one a bit bigger and further away. An order not delivered
-- before its deadline is cancelled and whatever was delivered is left on the ground.

local POST = "ff-island-post"
local SURFACE = "nauvis"

local UPDATE = 600                      -- every 10 seconds: new orders
local FIRST_DELAY = 2 * 60 * 60         -- the first order comes 2 minutes after the research
local PAUSE = 5 * 60 * 60               -- between orders
local PAUSE_FAILED = 10 * 60 * 60       -- after a cancelled order
local LEAVE_DELAY = 60 * 60             -- the emptied settlement leaves after a minute
local REWARD = 1.5                      -- the payment is worth this much more than the order
local MAX_ORDER = 8                     -- containers
local MAX_PAY = 24                      -- containers, the settlement's chest has 32 slots
local ORDER_VALUE = 5000                -- the first order, in ore (a container of iron plates is 2400)

-- Goods a settlement orders (value per item, ore = 1) and raw resources it pays with. Only those that have a
-- container are used; an order needs the force to have the packing recipe.
local WANTS = {
  {"iron-plate", 1.2}, {"copper-plate", 1.2}, {"stone-brick", 2.4}, {"steel-plate", 6}, {"copper-cable", 0.7},
  {"iron-gear-wheel", 2.5}, {"electronic-circuit", 4}, {"plastic-bar", 3}, {"sulfur", 2}, {"solid-fuel", 3},
  {"concrete", 2}, {"lead-plate", 1.5}, {"titanium-plate", 3}, {"advanced-circuit", 12},
}
local PAYS = {
  {"iron-ore", 1}, {"copper-ore", 1}, {"stone", 1}, {"coal", 1}, {"wood", 1}, {"uranium-ore", 3},
  {"lead-ore", 1.2}, {"titanium-ore", 1.5},
}

local function container_values(list)
  local result = {}
  for _, entry in pairs(list) do
    local item = "ic-container-" .. entry[1]
    local unload = prototypes.recipe["ic-unload-" .. entry[1]]
    if prototypes.item[item] and unload then
      local per = 0
      for _, product in pairs(unload.products) do
        if product.name == entry[1] then per = product.amount or product.amount_max or 0 end
      end
      if per > 0 then result[#result + 1] = {good = entry[1], item = item, value = entry[2] * per} end
    end
  end
  return result
end

local cache
local function goods()
  cache = cache or {wants = container_values(WANTS), pays = container_values(PAYS)}
  return cache
end

local function rng()
  storage.ff_island_rng = storage.ff_island_rng or game.create_random_generator(5150)
  return storage.ff_island_rng
end

local function state(force)
  storage.ff_island_orders = storage.ff_island_orders or {}
  local s = storage.ff_island_orders[force.index]
  if not s then
    s = {done = 0, next_at = game.tick + FIRST_DELAY}
    storage.ff_island_orders[force.index] = s
  end
  return s
end

local function gps(position, surface)
  return string.format("[gps=%d,%d,%s]", math.floor(position.x), math.floor(position.y), surface.name)
end

local function format_time(ticks)
  local seconds = math.max(0, math.ceil(ticks / 60))
  return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

--- Land at the order's distance from the spawn point, preferring charted chunks
local function find_spot(force, surface, min, max)
  local origin = force.get_spawn_position(surface)
  local charted, generated = {}, {}
  for chunk in surface.get_chunks() do
    local x, y = chunk.x * 32 + 16 - origin.x, chunk.y * 32 + 16 - origin.y
    local d = math.sqrt(x * x + y * y)
    if d >= min and d <= max and surface.is_chunk_generated(chunk) then
      if force.is_chunk_charted(surface, chunk) then charted[#charted + 1] = chunk else generated[#generated + 1] = chunk end
    end
  end
  for _, pool in pairs{charted, generated} do
    for _ = 1, math.min(#pool, 40) do
      local chunk = pool[rng()(1, #pool)]
      local center = {chunk.x * 32 + 16, chunk.y * 32 + 16}
      local position = surface.find_non_colliding_position(POST, center, 16, 1, true)
      -- the settlement wants a coast: some water within 24 tiles, so it can be reached by ship
      if position and surface.count_tiles_filtered{position = position, radius = 24, collision_mask = "water_tile", limit = 1} > 0 then
        return position
      end
    end
  end
  local angle = rng()() * 2 * math.pi
  local d = (min + max) / 2
  surface.request_to_generate_chunks({origin.x + math.cos(angle) * d, origin.y + math.sin(angle) * d}, 1)
end

local function remove_post(s)
  if s.tag and s.tag.valid then s.tag.destroy() end
  if s.label and s.label.valid then s.label.destroy() end
  if s.post and s.post.valid then s.post.destroy() end
  s.post, s.tag, s.label, s.order, s.stage, s.leave_at = nil, nil, nil, nil, nil, nil
end

local function set_label(s, text, color)
  if not (s.post and s.post.valid) then return end
  if s.label and s.label.valid then
    s.label.text = text
    s.label.color = color
  else
    s.label = rendering.draw_text{text = text, surface = s.post.surface, target = {entity = s.post, offset = {0, -2.2}},
                                  color = color, scale = 1.4, alignment = "center", use_rich_text = true}
  end
end

local function spill_contents(post)
  local inventory = post.get_inventory(defines.inventory.chest)
  for _, stack in pairs(inventory.get_contents()) do
    post.surface.spill_item_stack{position = post.position, stack = {name = stack.name, count = stack.count, quality = stack.quality}}
  end
  inventory.clear()
end

--- A new order: a good the force can pack, paid with a different raw resource
local function make_order(force, s)
  local list = goods()
  local wants = {}
  for _, entry in pairs(list.wants) do
    local recipe = force.recipes["ic-load-" .. entry.good]
    if recipe and recipe.enabled then wants[#wants + 1] = entry end
  end
  if #wants == 0 or #list.pays == 0 then return end
  local want = wants[rng()(1, #wants)]
  local pays = {}
  for _, entry in pairs(list.pays) do
    if entry.good ~= want.good then pays[#pays + 1] = entry end
  end
  if #pays == 0 then return end
  local pay = pays[rng()(1, #pays)]
  -- the order is worth about ORDER_VALUE (ore = 1), more with every fulfilled order
  local value = ORDER_VALUE * math.min(1 + 0.5 * s.done, 8)
  local count = math.max(1, math.min(MAX_ORDER, math.floor(value / want.value + 0.5)))
  local pay_count = math.max(1, math.min(MAX_PAY, math.floor(count * want.value * REWARD / pay.value + 0.5)))
  local distance = math.min(400 + 100 * s.done, 1500)
  return {want = want.item, count = count, pay = pay.item, pay_count = pay_count, min = distance, max = distance + 800}
end

local function start_order(force, s)
  local surface = game.surfaces[SURFACE]
  if not surface then return end
  s.pending = s.pending or make_order(force, s)
  local order = s.pending
  if not order then return end
  local position = find_spot(force, surface, order.min, order.max)
  if not position then return end  -- chunks are being generated: try again on the next update
  local post = surface.create_entity{name = POST, position = position, force = force}
  if not post then return end
  local origin = force.get_spawn_position(surface)
  local dx, dy = position.x - origin.x, position.y - origin.y
  -- 20 minutes, plus a minute for every 100 tiles of distance, for every container ordered
  order.deadline = game.tick + (20 + order.count * math.sqrt(dx * dx + dy * dy) / 100) * 60 * 60
  s.pending = nil
  s.order, s.post, s.stage = order, post, "waiting"
  s.tag = force.add_chart_tag(surface, {position = position, icon = {type = "item", name = order.want},
                                        text = "× " .. order.count})
  force.print({"ff-island-order.new", order.count, order.want, order.pay_count, order.pay,
               format_time(order.deadline - game.tick), gps(position, surface)})
end

--- Every second: delivery, payment, deadline and leaving
local function tick_posts()
  if not storage.ff_island_orders then return end
  for force_index, s in pairs(storage.ff_island_orders) do
    local force = game.forces[force_index]
    if not (force and force.valid) then
      remove_post(s)
      storage.ff_island_orders[force_index] = nil
      goto next_force
    end
    if s.order and not (s.post and s.post.valid) then  -- destroyed
      local paid = s.stage == "paid"
      remove_post(s)
      if not paid then force.print({"ff-island-order.destroyed"}) end
      s.next_at = game.tick + (paid and PAUSE or PAUSE_FAILED)
      goto next_force
    end
    if s.stage == "waiting" then
      local order, post = s.order, s.post
      local inventory = post.get_inventory(defines.inventory.chest)
      local have = inventory.get_item_count(order.want)
      if have >= order.count then
        inventory.remove{name = order.want, count = order.count}
        spill_contents(post)  -- whatever else was put in is left on the ground
        local paid = inventory.insert{name = order.pay, count = order.pay_count}
        if paid < order.pay_count then
          post.surface.spill_item_stack{position = post.position, stack = {name = order.pay, count = order.pay_count - paid}}
        end
        s.stage = "paid"
        s.done = s.done + 1
        force.print({"ff-island-order.delivered", order.pay_count, order.pay, gps(post.position, post.surface)})
        if s.tag and s.tag.valid then s.tag.icon = {type = "item", name = order.pay} end
      elseif game.tick >= order.deadline then
        local position, surface = post.position, post.surface
        spill_contents(post)
        remove_post(s)
        force.print({"ff-island-order.expired", gps(position, surface)})
        s.next_at = game.tick + PAUSE_FAILED
      else
        set_label(s, {"ff-island-order.want", math.min(have, order.count), order.count, order.want,
                      format_time(order.deadline - game.tick)}, {0.75, 1, 0.55})
      end
    end
    if s.stage == "paid" then
      local inventory = s.post.get_inventory(defines.inventory.chest)
      if inventory.is_empty() then
        s.leave_at = s.leave_at or game.tick + LEAVE_DELAY
        if game.tick >= s.leave_at then
          remove_post(s)
          s.next_at = game.tick + PAUSE
        else
          set_label(s, {"ff-island-order.leaving"}, {0.8, 0.8, 0.8})
        end
      else
        s.leave_at = nil
        set_label(s, {"ff-island-order.paid", s.order.pay, inventory.get_item_count(s.order.pay)}, {1, 0.85, 0.3})
      end
    end
    ::next_force::
  end
end

local function update()
  for _, force in pairs(game.forces) do
    local tech = force.technologies["ff-island-orders"]
    if tech and tech.researched and (#force.players > 0 or force.name == "player") then
      local s = state(force)
      if not s.order and game.tick >= (s.next_at or 0) then start_order(force, s) end
    end
  end
end

---@type ScriptLib
local IslandOrders = {}

IslandOrders.on_nth_tick = {
  [UPDATE] = update,
  [60] = tick_posts,
}

IslandOrders.events = {
  [defines.events.on_research_finished] = function(event)
    if event.research.name == "ff-island-orders" then
      local s = state(event.research.force)
      s.next_at = math.min(s.next_at or 0, game.tick + FIRST_DELAY)
    end
  end,
}

IslandOrders.on_configuration_changed = function()
  cache = nil
end

IslandOrders.add_remote_interface = function()
  remote.add_interface("ff-island-orders", {
    -- start an order now (testing)
    now = function(force_index)
      local force = game.forces[force_index or 1]
      local s = state(force)
      if s.order then remove_post(s) end
      s.next_at = 0
      start_order(force, s)
      return s.post
    end,
    state = function(force_index) return storage.ff_island_orders and storage.ff_island_orders[force_index or 1] end,
    tick = tick_posts,
  })
end

return IslandOrders
