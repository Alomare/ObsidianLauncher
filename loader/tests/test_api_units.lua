-- Units a mod ships as networked ones (Obsidian API lib/units.lua), and the custom items that use them: weapons
-- (lib/arms.lua), perks (lib/feats.lua), stratagem levels (lib/custom.lua), armour that goes by the helmet (lib/wear.lua).
local E = require "fake_engine"
local G = require "fake_game"
local T = {}
local function test(name, fn) T[#T + 1] = { name, fn } end

local function start(opts)
	local e, game, ui = G.start({ "obsidian.api" }, opts)
	e:core().current = e:core().mods_by_id["obsidian.api"]
	return rawget(_G, "obsidian").import("obsidian.api"), game, e, ui
end

local STRANGER = { my_id = "me", members = { "me", "stranger" }, data = {} }

-- The game reading its four generated tables, as its states do.
local function read_tables(e)
	local t = {
		settings_paths = { "equipment/rifle", "equipment/crate" },
		units_with_settings = { ["equipment/rifle"] = "equipment/rifle", ["equipment/rifle_pickup"] = "equipment/rifle" },
		unit_paths = { "equipment/rifle", "equipment/rifle_pickup", ["equipment/rifle"] = 1, ["equipment/rifle_pickup"] = 2 },
		unit_path_to_network_object = { ["equipment/rifle"] = { dynamic = "firearm" }, ["equipment/rifle_pickup"] = { dynamic = "pickup" } },
	}
	for name, value in pairs(t) do e.opts.modules["lua/generated/" .. name] = value end
	for name in pairs(t) do rawget(_G, "require")("lua/generated/" .. name) end
	return t
end

test("the_units_of_mods_get_the_same_numbers_whatever_the_order", function()
	local api, _, e = start()
	E.eq(api.units.define({ path = "mods/z", base = "equipment/rifle", settings = "mods/z" }), true)
	E.eq(api.units.define({ { path = "mods/c", base = "equipment/rifle_pickup", settings = "mods/z" }, { path = "mods/a", base = "equipment/rifle" } }), true)
	local t = read_tables(e)
	E.eq(table.concat(t.unit_paths, " "), "equipment/rifle equipment/rifle_pickup mods/a mods/c mods/z")
	E.eq(t.unit_paths["mods/a"], 3)
	E.eq(t.unit_paths["mods/z"], 5)
	E.eq(table.concat(t.settings_paths, " "), "equipment/rifle equipment/crate mods/z", "a settings file once")
	E.eq(t.units_with_settings["mods/c"], "mods/z")
	E.eq(t.units_with_settings["mods/a"], "equipment/rifle", "the base's settings")
	E.eq(t.unit_path_to_network_object["mods/c"].dynamic, "pickup")
	E.eq(t.unit_path_to_network_object["mods/c"] ~= t.unit_path_to_network_object["equipment/rifle_pickup"], true, "a copy")
	E.eq(api.units.is_custom("mods/a"), true)
	E.eq(api.units.is_custom("equipment/rifle"), false)
end)

test("a_unit_made_after_the_game_read_its_lists_goes_at_the_end", function()
	local api, _, e = start()
	local t = read_tables(e)
	E.eq(api.units.define({ path = "mods/a", base = "equipment/rifle" }), true)
	E.eq(t.unit_paths["mods/a"], 3)
	E.eq(select(2, api.units.define({ path = "mods/b", base = "equipment/nothing" })), "not_available")
end)

test("a_unit_definition_is_checked_and_a_bad_list_adds_nothing", function()
	local api = start()
	local function why(def) return select(2, api.units.define(def)) end
	E.eq(why({}), "bad_type")
	E.eq(why({ path = "mods/a" }), "bad_type")
	E.eq(why({ path = "mods/a", base = "equipment/rifle", settings = 5 }), "bad_type")
	local _, reason, at = api.units.define({ { path = "mods/a", base = "equipment/rifle" }, { path = "mods/a", base = "equipment/rifle" } })
	E.eq(reason .. " " .. at, "taken mods/a")
	E.eq(#api.units.list(), 0)
	api.units.define({ path = "mods/a", base = "equipment/rifle" })
	E.eq(why({ path = "mods/a", base = "equipment/rifle" }), "taken")
	E.eq(why({ path = "mods/b", base = "mods/a" }), "not_available", "a base is one of the game's")
end)

-- A weapon of the mod's own unit, and what the game spawns for it.
local function arm(opts)
	local api, game, e = start(opts)
	local spawned = {}
	rawset(_G, "GameObject", { set = function() end, get = function() end })
	rawget(_G, "Unit").get_data = function(u, key) return key == "unit_path" and u.path or nil end
	rawset(_G, "EntitySpawner", { create_entity = function(_, u) return u end })
	local L = rawget(_G, "LoadoutSettings")
	L.get_item = function(kind, name)
		for _, i in ipairs(L[kind]) do
			if i.name == name then return i end
		end
	end
	rawset(_G, "InventoryComponent", { set_loadout = function(_, _, _, _, loadout)
		local u = { alive = true, master = {}, slave = {}, path = L.get_item("primary_weapon", loadout.primary_weapon).unit_path }
		rawget(_G, "EntitySpawner").create_entity({}, u)
		spawned[#spawned + 1] = u
	end })
	e.opts.modules["x"] = true
	rawget(_G, "require")("x")
	api.units.define({ path = "mods/lasgun", base = "equipment/rifle", settings = "mods/lasgun" })
	return api, game, e, spawned
end
local LASGUN = { name = "test_lasgun", base = "weapon_rifle", title = "Lasgun", unit = "mods/lasgun", upgrades = {
	{ name = "blade", title = { en = "Bayonet", es = "Bayoneta" }, icon = "weapon_upgrade_icon_melee" },
	{ name = "charge", title = "Charge", description = "Run.", icon = "weapon_upgrade_icon_melee", cost = 2, requires = "blade" } } }

test("a_weapon_can_be_a_unit_of_the_mods", function()
	local api, _, _, spawned = arm()
	local made = api.weapons.define(LASGUN)
	local L = rawget(_G, "LoadoutSettings")
	local entry = L.primary_weapon[made.index]
	E.eq(entry.unit_path, "mods/lasgun", "what the menus show")
	E.eq(#entry.upgrades, 2)
	E.eq(entry.upgrades[2].dependencies[1].item_name .. " " .. entry.upgrades[2].dependencies[1].upgrade_name, "test_lasgun test_lasgun_blade")
	E.eq(entry.upgrades[2].cost, 2)
	E.eq(rawget(_G, "LocalizationManager"):string(entry.upgrades[1].upgrade_name), "Bayonet")
	E.eq(rawget(_G, "LocalizationManager"):string(entry.upgrades[2].upgrade_description), "Run.")
	E.eq(#L.primary_weapon[1].upgrades, 2, "the base is left alone")
	rawget(_G, "InventoryComponent").set_loadout({}, {}, {}, nil, { primary_weapon = "test_lasgun" })
	E.eq(spawned[1].path, "mods/lasgun")
	E.eq(api.weapons.of(spawned[1]), "test_lasgun")
end)

test("where_others_dont_have_it_the_base_is_spawned", function()
	local api, _, e, spawned = arm({ lobby = STRANGER })
	api.weapons.define(LASGUN)
	e:frames(31)
	rawget(_G, "InventoryComponent").set_loadout({}, {}, {}, nil, { primary_weapon = "test_lasgun" })
	E.eq(spawned[1].path, "equipment/rifle")
	E.eq(api.weapons.of(spawned[1]), "test_lasgun", "still the custom weapon, to this machine")
end)

test("a_weapons_unit_and_upgrades_are_checked", function()
	local api = arm()
	local function why(over)
		local def = { name = "test_a", base = "weapon_rifle", title = "x" }
		for k, v in pairs(over) do def[k] = v end
		return select(2, api.weapons.define(def))
	end
	E.eq(why({ unit = "mods/unknown" }), "not_available", "made known first")
	E.eq(why({ unit = "mods/lasgun", model = "mods/lasgun" }), "bad_type", "one or the other")
	E.eq(why({ upgrades = LASGUN.upgrades }), "bad_type", "the base's settings know nothing of them")
	E.eq(why({ unit = "mods/lasgun", upgrades = { LASGUN.upgrades[2] } }), "bad_type", "it needs one that isn't there")
	E.eq(why({ unit = "mods/lasgun", upgrades = { { name = "a", title = "A" } } }), "bad_type", "no icon")
end)

test("a_perk_gives_a_sidearm_and_a_grenade", function()
	local api, game = arm()
	local queued = {}
	rawget(_G, "EntityAux").queue_command_master = function(unit, comp, name, data) queued[#queued + 1] = name .. " " .. tostring(type(data) == "table" and data.weapon_path or data) end
	api.weapons.define({ name = "test_pistol", base = "weapon_pistol", title = "Pistol" })
	api.units.define({ path = "mods/mine", base = "equipment/grenade" })
	api.perks.define({ name = "test_perk", base = "perk_cardio", title = "Perk", sidearm = "test_pistol", grenade = "mods/mine" })
	local setup = rawget(_G, "PerkSettings").test_perk.setup_master
	local loadout = { sidearm_weapon = "weapon_other" }
	setup(game.me, {}, {}, loadout)
	E.eq(loadout.sidearm_weapon, "test_pistol")
	E.eq(table.concat(queued, ", "), "set_grenade_path mods/mine")
	setup(game.me, {}, {}, nil)
	E.eq(queued[2], "set_weapon equipment/pistol", "a perk given in the mission")
	E.eq(api.perks.get("test_perk").sidearm, "test_pistol")
	E.eq(select(2, api.perks.define({ name = "test_b", base = "perk_cardio", title = "x", sidearm = 5 })), "bad_type")
end)

test("a_perks_gifts_stay_home_where_others_dont_have_them", function()
	local api, game, e = arm({ lobby = STRANGER })
	api.perks.define({ name = "test_perk", base = "perk_cardio", title = "Perk", sidearm = "weapon_pistol" })
	e:frames(31)
	local loadout = { sidearm_weapon = "weapon_other" }
	rawget(_G, "PerkSettings").test_perk.setup_master(game.me, {}, {}, loadout)
	E.eq(loadout.sidearm_weapon, "weapon_other")
end)

test("each_level_of_a_stratagem_can_call_down_a_unit_of_its_own", function()
	local api = arm()
	api.units.define({ { path = "mods/crate", base = "equipment/crate" }, { path = "mods/crate_mk2", base = "equipment/crate" } })
	local made = api.stratagems.define({ name = "test_belt", base = "stratagem_resupply", title = "Belt", unit = "mods/crate",
		upgrades = { { unit = "mods/crate_mk2" }, { cost = 3 } } })
	local entry = rawget(_G, "LoadoutSettings").stratagems[made.id]
	E.eq(entry.unit, "mods/crate")
	E.eq(entry.upgrades[1].unit, "mods/crate_mk2")
	E.eq(entry.upgrades[2].unit, nil)
	E.eq(select(2, api.stratagems.define({ name = "test_b", base = "stratagem_resupply", title = "x", upgrades = { { unit = 5 } } })), "bad_type")
end)

test("a_shop_can_close_what_a_mod_gives_for_free", function()
	local api = arm()
	api.weapons.define({ name = "test_gun", base = "weapon_rifle", title = "Gun", unlock = "free" })
	api.stratagems.define({ name = "test_drop", base = "stratagem_resupply", title = "Drop", unlock = "free" })
	E.eq(api.weapons.is_unlocked("test_gun"), true)
	E.eq(api.weapons.set_unlock("test_gun", "manual"), true)
	E.eq(api.stratagems.set_unlock("test_drop", "manual"), true)
	E.eq(api.weapons.is_unlocked("test_gun"), false)
	E.eq(api.stratagems.is_unlocked("test_drop"), false)
	api.weapons.unlock("test_gun")
	E.eq(api.weapons.is_unlocked("test_gun"), true)
	E.eq(select(2, api.weapons.set_unlock("weapon_rifle", "manual")), "not_available", "only custom ones")
	E.eq(select(2, api.weapons.set_unlock("test_gun", "sometime")), "bad_type")
	E.eq(select(2, api.weapons.set_unlock("test_gun")), "bad_type")
end)

test("an_armours_model_goes_by_the_helmet", function()
	local api, _, e = start()
	local C = rawget(_G, "CustomizationSettings")
	C.gender[1].name = "male"
	C.body[1].male, C.body[1].female = { unit_path = "body_a" }, { unit_path = "body_a" }
	local drawn = {}
	-- The game draws the body anew only when its number changes.
	rawset(_G, "CustomizationComponent", { update_unit = function(_, state)
		if state.body ~= state.last_body then
			state.last_body = state.body
			drawn[#drawn + 1] = C.body[state.body][C.gender[state.gender].name].unit_path
		end
	end })
	e.opts.modules["x"] = true
	rawget(_G, "require")("x")
	local mask = api.cosmetics.define({ name = "test_mask", base = "cus_helmet_a", title = "Mask" })
	local coat = api.cosmetics.define({ name = "test_coat", base = "cus_body_a", title = "Coat", model = "coat", with_helmet = { test_mask = { male = "coat_hose" } } })
	local unit, state = { alive = true }, { helmet = 1, body = coat.index, cape = 1, gender = 1 }
	local function draw() rawget(_G, "CustomizationComponent").update_unit({}, state, unit) end
	draw()
	draw()
	state.helmet = mask.index
	draw()
	draw()
	state.helmet = 1
	draw()
	E.eq(table.concat(drawn, " "), "coat coat_hose coat")
	E.eq(C.body[coat.index].male.unit_path, "coat", "the entry is as it was")
	E.eq(select(2, api.cosmetics.define({ name = "test_b", base = "cus_helmet_a", title = "x", with_helmet = {} })), "bad_type", "armour only")
end)

return T
