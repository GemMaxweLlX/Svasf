-- Shores of Caledus: its own sea and continent generator. Freight Forwarding already shapes Nauvis (islands, deep
-- water that ships need, offshore oil, seamounts), and the two fight there: Caledus turns FF's deep sea into
-- landfillable water and keeps offshore oil only on the vanilla deepwater tile, which it replaces on Nauvis - so
-- Nauvis would get no oil at all. With FF, Caledus is turned off on Nauvis and leaves FF's offshore oil alone.
-- Its seas on other planets (Gleba, Lignumis, Velora, Tellus, Corrundum) stay available.
-- FF loads after Caledus ("(?) shores-of-caledus" in info.json), so these overrides win.

if not mods["shores-of-caledus"] then return end

local function force_bool(name, value)
  local setting = data.raw["bool-setting"][name]
  if setting then
    setting.forced_value = value
    setting.default_value = value
    setting.hidden = true
  end
end

force_bool("seas-on-nauvis", false)
force_bool("remove-offshore-oil-nauvis", false)
force_bool("offshore-oil-deepwater-only", false)
