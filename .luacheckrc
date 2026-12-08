-- luacheck configuration for both mods and the tools. Run from the repository root: luacheck .
-- It is tuned to catch what breaks a mod (undefined or leaked globals, syntax errors), not style.
std = "lua52"
max_line_length = false
codes = true
ignore = {
  "21.",  -- unused variables and arguments: common in event handlers and prototype tables
  "4..",  -- shadowing
  "5..",  -- empty blocks used as comments
  "6..",  -- whitespace
}
exclude_files = { "dist/", ".git/" }

-- Globals that Factorio provides
read_globals = {
  "mods", "script", "defines", "prototypes", "remote", "commands", "rendering", "helpers", "rcon",
  "serpent", "log", "localised_print", "table_size", "util", "feature_flags",
  table = { fields = { "deepcopy", "compare" } },
  math = { fields = { "pow" } },
  string = { fields = { "split" } },
  -- vanilla data-stage helpers
  "circuit_connector_definitions", "pipecoverspictures", "accumulator_reflection", "pipepictures",
  "resource_autoplace__patch_metasets",
  -- other mods' public tables
  "bobmods", "KR",
}

-- Globals that are changed on purpose
globals = {
  "data",                                 -- the prototype database
  "settings",                             -- settings stage: other mods' settings are adjusted
  "storage",                              -- the save's storage
  "game",                                 -- runtime objects are changed through it (forces, surfaces...)
  "intermodal_containers",                -- IC's public interface for other mods
  "ff_resource_autoplace__patch_metasets",
}

files["tools/mock-data-stage/"] = { globals = { "mods", "util", "defines", "log", "serpent", "table", "table_size",
  "require", "circuit_connector_definitions", "pipecoverspictures", "accumulator_reflection",
  "resource_autoplace__patch_metasets", "field_defaults" } }
files["FreightForwarding/compatibility/krastorio2/data.lua"] = { globals = { "KR" } }
