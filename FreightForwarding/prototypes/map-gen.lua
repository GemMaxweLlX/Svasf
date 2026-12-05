-- Island terrain ("x-continents" elevation).
-- Originally taken from the IslandStart mod by Yehn (itself based on vanilla 1.1 elevation), modified by Xorimuth.
-- Ported to Factorio 2.x string noise expressions: the maths is the same as the 1.1 Lua noise tree,
-- just written out as text. Map gen variables that no longer exist in 2.x (water_level,
-- wlc_elevation_offset, ...) are recreated below from the "water" autoplace control.

local N = require("__FreightForwarding__.resource-autoplace.noise-util")
local num, p, call, clamp, min, max = N.num, N.p, N.call, N.clamp, N.min, N.max

local function basis(x, y, seed1, input_scale, output_scale)
  return call("basis_noise", {
    x = x, y = y,
    seed0 = "map_seed", seed1 = seed1,
    input_scale = input_scale, output_scale = output_scale,
  })
end

--- Sum of basis noise octaves with an optionally variable persistence.
--- Same construction as 1.1 `simple_variable_persistence_multioctave_noise`.
---@param persistence string|number expression, may vary over the map
local function simple_variable_persistence_multioctave_noise(params)
  local octave_count = params.octave_count or 1
  local octave0_output_scale = params.octave0_output_scale or 1
  local octave0_input_scale = params.octave0_input_scale or 1
  local persistence = params.persistence or 0.5

  local largest_octave_scale = 2 ^ octave_count
  local inscale = octave0_input_scale / largest_octave_scale
  local outscale = octave0_output_scale * largest_octave_scale
  local terms = {}
  for oct = 1, octave_count do
    local amplitude
    if oct == 1 then
      amplitude = num(outscale)
    else
      amplitude = num(outscale) .. " * " .. p(persistence) .. " ^ " .. num(oct - 1)
    end
    terms[oct] = basis(params.x, params.y, params.seed1, inscale, 1) .. " * " .. p(amplitude)
    inscale = inscale * 2
  end
  return p(table.concat(terms, " + "))
end

--- Same as 1.1 `simple_amplitude_corrected_multioctave_noise` (persistence must be a number here).
local function simple_amplitude_corrected_multioctave_noise(params)
  local amplitude = params.amplitude or 1
  local persistence = params.persistence or 0.5
  local octave_count = params.octave_count or 1
  local multiplier = (1 - persistence) / (2 ^ octave_count) / (1 - persistence ^ octave_count)
  return simple_variable_persistence_multioctave_noise{
    x = params.x, y = params.y,
    seed1 = params.seed1,
    octave_count = octave_count,
    octave0_input_scale = params.octave0_input_scale,
    octave0_output_scale = multiplier * amplitude,
    persistence = persistence,
  }
end

-- How strongly the "Water coverage" slider shifts elevation (IslandStart's wlc multiplier)
local IS_wlc_mult = 1.75

data:extend{
  -- Replacement for 1.1's `finite_water_level`: 10 * log2(water coverage), 0 at 100%.
  {
    type = "noise-expression",
    name = "ff_water_level",
    expression = "10 * log2(max(var('control:water:size'), 1/1024))",
  },
  -- Vanilla-1.1-like starting lake, so the player has water close to spawn.
  {
    type = "noise-expression",
    name = "ff_starting_lake_elevation",
    local_expressions = {
      starting_lake_distance = call("distance_from_nearest_point", {
        x = "x", y = "y", points = "starting_lake_positions", maximum_distance = 1024,
      }),
      minimal_starting_lake_bottom = "starting_lake_distance / 4 - 7 + " .. basis("x", "y", 123, 1/8, 1.5),
      -- 1.1 multioctave_noise with persistence 0.75, 5 octaves, octave0_input_scale 1/8
      starting_lake_noise = call("quick_multioctave_noise", {
        x = "x", y = "y",
        seed0 = "map_seed", seed1 = 14,
        input_scale = (1/8) * (1/2) ^ 4,
        output_scale = 2 ^ 4,
        octaves = 5,
        octave_output_scale_multiplier = 0.75,
        octave_input_scale_multiplier = 2,
      }),
    },
    expression = min(
      "minimal_starting_lake_bottom",
      min(
        "-1 + starting_lake_distance / 16 + starting_lake_noise / 16",
        max(2, "2 + starting_lake_distance / 16 + starting_lake_noise / 2")
      )
    ),
  },
}

-- Map generator sliders (Nauvis map settings, "Terrain"): islands (frequency: more, smaller islands; size: bigger
-- islands), sea lanes (frequency: denser network; size: wider lanes; none: off) and starting island (size).
local EXTENDED = not settings.startup["ff-classic-mode"].value
local controls = {
  {name = "ff-islands", order = "c-a"},
  {name = "ff-start-island", order = "c-c"},
}
if EXTENDED then controls[#controls + 1] = {name = "ff-sea-lanes", order = "c-b"} end
for _, control in pairs(controls) do
  data:extend{{
    type = "autoplace-control",
    name = control.name,
    category = "terrain",
    richness = false,
    can_be_disabled = control.name == "ff-sea-lanes",
    order = control.order,
  }}
end
local nauvis_planet = data.raw.planet and data.raw.planet["nauvis"]
if nauvis_planet and nauvis_planet.map_gen_settings then
  local planet_controls = nauvis_planet.map_gen_settings.autoplace_controls or {}
  nauvis_planet.map_gen_settings.autoplace_controls = planet_controls
  for _, control in pairs(controls) do planet_controls[control.name] = {} end
end

local terrain_octaves = 10
local roughness_persistence = 0.7
local blotchiness = 2.75
local starting_plateau_octaves = 6

-- opts: bias (higher, closer to 0: lower water level, bigger islands), starting_plateau_bias, island_scale (starting
-- island size), empty_radius (no other islands within this radius of spawn), lakes_scale (higher: more, smaller islands)
-- lane_grid: size of the sea lane cells (tiles); lane_guard: no lanes within this radius of spawn (the starting
-- island stays whole)
local function continents(name, opts)
  local bias = opts.bias
  local starting_plateau_bias = opts.starting_plateau_bias
  local island_scale = opts.island_scale
  local empty_radius = opts.empty_radius
  local extra = {}
  local final = min("water_corrected", "ff_starting_lake_elevation")
  if EXTENDED then
    -- Sea lanes: the island terrain is lowered along the edges of big Voronoi cells, so every part of the sea is
    -- connected by deep water lanes and ships can reach every coast. The edge field of voronoi_pyramid_noise is 0 on
    -- a cell edge and grows towards the centre; within `lane_w` of an edge the terrain is cut down to deep water.
    extra.lane_edge = "voronoi_pyramid_noise{x = x, y = y, seed0 = map_seed, seed1 = 4242, grid_size = "
      .. num(opts.lane_grid) .. " / max(var('control:ff-sea-lanes:frequency'), 1/6), distance_type = 'euclidean', jitter = 1}"
    extra.lane_w = "max(0.03 * var('control:ff-sea-lanes:size'), 0.000001)"
    extra.lane_off = "(1 - min(1, var('control:ff-sea-lanes:size') * 1000)) * 1000"
    extra.lane_guard = "(1 - " .. clamp("(distance - " .. num(opts.lane_guard) .. " * start_scale) / 300", 0, 1) .. ") * 1000"
    extra.lane_cut = "lane_edge / lane_w * 30 - 25 + lane_off + lane_guard"
    final = min(final, "lane_cut")
  end
  local result = {
    -- Similar to vanilla 1.1, but with a big starting island and smaller islands around it.
    -- Name kept from 1.x so existing map exchange strings / presets keep working.
    type = "noise-expression",
    name = name,
    intended_property = "elevation",
    local_expressions = {
      -- Move the point where 'fractal similarity' is obvious off into the boonies
      xs = "x + 20000",
      xb = "x / " .. num(blotchiness),
      yb = "y / " .. num(blotchiness),
      roughness = simple_amplitude_corrected_multioctave_noise{
        x = "xs", y = "y", seed1 = 1,
        octave_count = terrain_octaves - 2,
        amplitude = 1/2,
        octave0_input_scale = (1/2) * 1.8,
        persistence = roughness_persistence,
      },
      persistence = clamp("roughness + 0.3", 0.1, 0.9),
      roughness_start = simple_amplitude_corrected_multioctave_noise{
        x = "xb", y = "yb", seed1 = 1,
        octave_count = terrain_octaves - 2,
        amplitude = 1/2,
        octave0_input_scale = 1/2,
        persistence = roughness_persistence,
      },
      persistence_start = clamp("roughness_start + 0.35", 0.45, 0.7),
      islands_frequency = "max(var('control:ff-islands:frequency'), 1/6)",
      islands_bias = "10 * log2(max(var('control:ff-islands:size'), 1/64))",
      lx = "xs * islands_frequency",
      ly = "y * islands_frequency",
      lakes = simple_variable_persistence_multioctave_noise{
        x = "lx", y = "ly", seed1 = 1,
        octave_count = terrain_octaves,
        octave0_input_scale = opts.lakes_scale,  -- Higher number means more islands
        octave0_output_scale = 1/8,
        persistence = "persistence",
      },
      starting_plateau_basis = simple_variable_persistence_multioctave_noise{
        x = "xb", y = "yb", seed1 = 2,
        octave_count = starting_plateau_octaves,
        octave0_input_scale = 1/2,
        octave0_output_scale = 1/12,
        persistence = "persistence_start",
      },
      start_scale = "max(var('control:ff-start-island:size'), 1/6)",
      starting_plateau = "starting_plateau_basis + " .. num(starting_plateau_bias)
        .. " + ff_water_level * " .. num(IS_wlc_mult)
        .. " - distance / (" .. num(island_scale * 15) .. " * start_scale)",
      -- 0 near spawn so that generated continents don't merge with the starting island
      avoid_starting_island = clamp("(distance - " .. num(empty_radius) .. ") / " .. num(empty_radius + 400), 0, 1) .. " ^ 3",
      island_elevation = max(
        "((lakes + islands_bias + " .. num(bias + 80) .. ") * avoid_starting_island - 80) / 8",
        "starting_plateau"
      ),
      -- Water coverage slider: more water lowers everything except the starting plateau
      -- (which was raised by the same amount above).
      water_corrected = "island_elevation - ff_water_level * " .. num(IS_wlc_mult),
    },
    expression = final,
  }
  for k, v in pairs(extra) do result.local_expressions[k] = v end
  return result
end

data:extend{
  continents("x-continents", {bias = -60, starting_plateau_bias = 20, island_scale = 2.1, empty_radius = 850, lakes_scale = 1,
                              lane_grid = 1600, lane_guard = 750}),
  -- Archipelago (scenario and map preset): a small starting island and many small islands close by
  continents("ff-archipelago", {bias = -56, starting_plateau_bias = 8, island_scale = 0.6, empty_radius = 100, lakes_scale = 3,
                                lane_grid = 700, lane_guard = 220}),
  {
    -- Cliffs follow FF's elevation instead of vanilla's (used through the map gen preset / planet settings).
    type = "noise-expression",
    name = "ff_cliff_elevation",
    expression = "elevation",
  },
}

-- Tile placement: same shape as 1.1 `make_water_autoplace_settings(max_elevation, influence)`
data:extend{
  {
    type = "noise-function",
    name = "ff_water_autoplace",
    parameters = {"max_elevation", "influence"},
    expression = "influence * min(max_elevation - elevation, 1)",
  },
}
