-- Obsidian API against a fake game that fails the way the real one does.
local E = require "fake_engine"
local G = require "fake_game"
local T = {}
local function test(name, fn) T[#T + 1] = { name, fn } end

local function start(opts)
	local e, game, ui = G.start({ "obsidian.api" }, opts)
	e:core().current = e:core().mods_by_id["obsidian.api"]
	return rawget(_G, "obsidian").import("obsidian.api"), game, e, ui
end

local function no_tampering(game)
	E.eq(#game.tampered, 0, "protected values written directly: " .. table.concat(game.tampered, ","))
end

test("every_module_loads_and_the_api_is_exported", function()
	local api = start()
	for _, name in ipairs({ "game", "effects", "edits", "console", "catalog", "world", "player", "gear", "stratagems", "enemies", "mission", "progress", "events", "combat", "vehicles", "lobby", "ui", "audio", "map", "bots", "music" }) do
		E.eq(type(api[name]), "table", name)
	end
end)

test("local_player_is_found_by_ownership_not_position", function()
	local api, game = start()
	E.eq(api.game.my_unit(), game.me)
	E.eq(api.game.is_host(), true)
end)

test("a_command_outside_the_known_list_is_refused_before_the_game_can_assert", function()
	local api, game = start()
	E.eq(api.game.command(game.me, "health", "not_a_command"), false)
	E.eq(api.game.command(game.me, "nonsense", "reset"), false)
	E.eq(#game.commands, 0)
end)

test("a_command_on_a_unit_without_the_component_is_refused", function()
	local api, game = start()
	E.eq(api.game.command(game.weapon, "health", "reset"), false)
end)

test("god_mode_uses_the_games_flags_and_comes_back_after_a_respawn", function()
	local api, game, e = start()
	api.effects.set("god", true)
	E.eq(game.components.health.player_invincibility, true)
	E.eq(game.components.status.status_immune, true)
	E.eq(G.command(game, "health", "set_invincible").data, true)
	game.commands = {}
	game.state.players[1].player_go.avatar_unit = game.enemies[1]
	game.enemies[1].master.health = game.enemies[1].master.health
	e:frames(1)
	game.state.players[1].player_go.avatar_unit = game.me
	e:frames(1)
	E.eq(G.command(game, "health", "set_invincible").data, true, "applied to the new avatar")
	api.effects.set("god", false)
	E.eq(game.components.health.player_invincibility, false)
	no_tampering(game)
end)

test("god_mode_gets_a_downed_player_up", function()
	local api, game, e = start()
	api.effects.set("god", true)
	game.commands = {}
	game.me.slave.health.is_downed = true
	e:frames(1)
	E.eq(G.command(game, "health", "reset") ~= nil, true)
end)

test("no_status_and_god_share_a_flag_without_clearing_each_other", function()
	local api, game = start()
	api.effects.set("god", true)
	api.effects.set("no_status", true)
	api.effects.set("god", false)
	E.eq(game.components.status.status_immune, true, "no_status still on")
	api.effects.set("no_status", false)
	E.eq(game.components.status.status_immune, false)
end)

test("a_session_that_stops_being_cleared_takes_every_change_away_and_gives_it_back", function()
	local lobby = { my_id = "me", members = { "me" }, data = {} }
	local api, game, e = start({ lobby = lobby })
	api.effects.set("infinite_ammo", true)
	E.eq(api.edits.set_unit("equipment/rifle", "weapon_info.power", 500), true)
	e:frames(31)
	lobby.members = { "me", "stranger" }
	e:frames(31)
	E.eq(game.components.firearm.infinite_ammo, false, "effect off")
	E.eq(game.rifle.weapon_info.power, 75, "edit undone")
	local ok, why = api.edits.set_unit("equipment/rifle", "weapon_info.power", 900)
	E.eq(ok, false, "nothing new while not cleared")
	E.eq(why, "not_cleared")
	E.eq(api.console.run("anything"), false)
	lobby.members = { "me" }
	e:frames(31)
	e:frames(2)
	E.eq(game.components.firearm.infinite_ammo, true, "effect back")
	E.eq(game.rifle.weapon_info.power, 500, "edit back")
end)

test("in_a_lobby_that_isnt_cleared_settings_and_shots_keep_going_and_shared_work_waits", function()
	local lobby = { my_id = "me", members = { "me" }, data = {} }
	local api, game, e = start({ lobby = lobby })
	api.effects.set("infinite_ammo", true)
	e:frames(31)
	lobby.members = { "me", "stranger" }
	e:frames(31)
	E.eq(game.components.firearm.infinite_ammo, false, "effects pause")

	-- The pause menu's Mod Settings keeps saving another mod's change.
	local core = e:core()
	local own = core.current
	core.current = { id = "dev.hud", mod = { options = {} } }
	local page = api.mod_settings.page("Better HUD")
	page:number("scale", { label = "Scale", min = 0.5, max = 2, step = 0.5, default = 1 })
	E.eq(page:set("scale", 1.5), true)
	core.current = own
	e:frames(1)
	E.eq(rawget(_G, "obsidian").storage.get("mod_settings/dev.hud/scale"), 1.5, "saved from the frame")

	-- A shot finishes and gives the screen back.
	local capture, finished = api.capture, false
	capture.pending = { opts = {}, frames = 2, done = function() finished = true end, run = function(fn, ...) return pcall(fn, ...) end }
	capture.hold_screen(true, {})
	e:frames(3)
	E.eq(finished, true, "the shot finished")
	E.eq(capture.busy(), false)
	E.eq(capture.hidden, false, "the screen came back")

	-- Work that can change the shared game waits for a cleared session, effects included.
	local ran = false
	api.game.after(1, function() ran = true end)
	e:frames(31)
	E.eq(ran, false)
	E.eq(game.components.firearm.infinite_ammo, false)
	lobby.members = { "me" }
	e:frames(33)
	E.eq(ran, true)
	E.eq(game.components.firearm.infinite_ammo, true)
end)

test("an_edit_reaches_upgraded_weapons_and_undoes_exactly", function()
	local api, game = start()
	local base, upgraded = game.rifle.weapon_info, game.rifle_upgraded.weapon_info
	E.eq(api.edits.set_unit("equipment/rifle", "weapon_info.power", 200), true)
	E.eq(base.power, 200)
	E.eq(upgraded.power, 200, "the upgrade's own clone")
	E.eq(upgraded.magazine_capacity, 45, "what the upgrade sets stays")
	E.eq(game.rifle.weapon_info, base, "same table: live entities hold it")
	E.eq(game.rifle_upgraded.weapon_info, upgraded)
	E.eq(api.edits.count(), 1)
	api.edits.revert_all()
	E.eq(base.power, 75)
	E.eq(upgraded.power, 75)
	E.eq(api.edits.count(), 0)
end)

test("an_edit_leaves_a_mods_variant_past_the_game_levels_alone", function()
	local api, game = start()
	-- The rifle's one bitmask upgrade gives the game masks 1 and 2; 8 is a mod's own.
	local own = { weapon_info = { power = 9, firerate = 99, magazine_capacity = 3, attributes = { custom = true } } }
	local variants = rawget(_G, "LuaSettingsManager").unit_path_to_modified_settings["equipment/rifle"]
	variants[8] = own
	E.eq(api.edits.set_unit("equipment/rifle", "weapon_info.power", 200), true)
	E.eq(game.rifle_upgraded.weapon_info.power, 200, "the game's own clone follows")
	E.eq(own.weapon_info.power, 9, "the mod's stays")
	E.eq(own.weapon_info.attributes.custom, true)
	E.eq(own.melee_info, nil, "nothing of the base merged in")
	api.edits.revert_all()
	E.eq(own.weapon_info.power, 9)
	variants[8] = nil
end)

test("an_edit_is_recorded_with_the_mod_that_made_it", function()
	local api = start()
	api.edits.set_unit("equipment/rifle", "weapon_info.power", 200, { target = "Rifle" })
	local list = api.edits.list()
	E.eq(list[1].owner, "obsidian.api")
	E.eq(list[1].target, "Rifle")
end)

test("changing_a_field_twice_keeps_one_record_and_the_first_original", function()
	local api, game = start()
	api.edits.set_unit("equipment/rifle", "weapon_info.power", 200)
	api.edits.set_unit("equipment/rifle", "weapon_info.power", 300)
	E.eq(api.edits.count(), 1)
	api.edits.revert_all()
	E.eq(game.rifle.weapon_info.power, 75)
end)

test("reverting_one_edit_leaves_the_others", function()
	local api, game = start()
	api.edits.set_unit("equipment/rifle", "weapon_info.power", 200)
	api.edits.set_unit("equipment/rifle", "weapon_info.firerate", 900)
	api.edits.revert_where("equipment/rifle", "weapon_info.power")
	E.eq(game.rifle.weapon_info.power, 75)
	E.eq(game.rifle.weapon_info.firerate, 900)
end)

test("edits_are_checked", function()
	local api = start()
	local set = function(...) return select(2, api.edits.set_unit("equipment/rifle", ...)) end
	E.eq(set("weapon_info.power", "strong"), "bad_type")
	E.eq(set("weapon_info.power", 0 / 0), "bad_value")
	E.eq(set("weapon_info.power", 1 / 0), "bad_value")
	E.eq(set("weapon_info.power", 99999, { max = 20000 }), "out_of_range")
	E.eq(set("weapon_info.nothing", 1), "no_field")
	E.eq(set("missing.table.field", 1), "no_field")
	E.eq(api.edits.count(), 0)
end)

test("protected_keys_cant_be_edited_whatever_table_they_are_in", function()
	local api = start()
	for _, key in ipairs({ "hitpoints_real", "rounds", "num_mags", "cooldown_timer", "uses_left", "num_grenades", "defend_timer", "extra_lives" }) do
		local t = { [key] = 1 }
		local ok, why = api.edits.set_table("t", t, key, 2)
		E.eq(ok, false, key)
		E.eq(why, "protected", key)
		E.eq(t[key], 1, key)
	end
end)

test("paid_content_switches_cant_be_edited", function()
	local api = start()
	local dlc = rawget(_G, "DlcSettings")
	dlc.unlock_all = false
	local ok, why = api.edits.set_table("t", dlc, "unlock_all", true)
	E.eq(ok, false)
	E.eq(why, "protected")
	local progression = rawget(_G, "ProgressionSettings")
	progression.unlock_all = false
	E.eq(api.edits.set_table("t", progression, "unlock_all", true), false)
end)

test("the_console_collects_what_the_game_registers_and_refuses_what_it_must", function()
	local api, game = start()
	local debug_table = { console = "the dummy" }
	rawset(_G, "Debug", debug_table)
	rawget(_G, "Application").build = function() return "release" end
	api.console.installed = false
	E.eq(api.console.install(), true)
	debug_table.console:register_plugin("state_game", {
		time_scale = function(args) rawset(_G, "SCALE", args[2]) return { error = false, message = "ok" } end,
		push_planet = function() rawset(_G, "PUSHED", true) end,
		boom = function() error("broken") end,
	})
	E.eq(api.console.run("time_scale 2"), true)
	E.eq(rawget(_G, "SCALE"), "2")
	local ok, why = api.console.run("push_planet 0 1")
	E.eq(ok, false)
	E.eq(why, "denied")
	E.eq(rawget(_G, "PUSHED"), nil, "a command that reaches the backend never runs")
	E.eq(api.console.run("no_such_command"), false)
	E.eq(api.console.run("boom"), false, "a failing command is an answer, not a crash")
	local names = table.concat(api.console.commands(), " ")
	E.has(names, "time_scale")
	E.lacks(names, "push_planet")
	debug_table.console:clear()
	E.eq(#api.console.commands(), 0, "a new state starts clean")
	debug_table.console:do_multiple_commands_string("x,y")
	E.eq(debug_table.console:no_such_method(), nil, "the rest of the console stays a dummy")
end)

test("the_console_leaves_a_real_debug_module_alone", function()
	local api = start()
	local debug_table = { console = "real" }
	rawset(_G, "Debug", debug_table)
	rawget(_G, "Application").build = function() return "dev" end
	api.console.installed = false
	api.console.install()
	E.eq(debug_table.console, "real")
end)

test("every_command_that_reaches_the_backend_or_wipes_a_save_is_denied", function()
	local api = start()
	for _, name in ipairs({ "push_planet", "push_defend_event", "push_attack_event", "push_bogus_statistics", "clear_save_and_tus",
		"clear_achievemenets", "unlock_all", "unlock_dlc", "season_end", "console_command" }) do
		E.eq(api.console.denied(name), true, name)
	end
	E.eq(api.console.denied("upgrade_all"), false, "the player's own progression is theirs")
end)

test("paid_items_a_player_doesnt_own_are_left_out_of_every_list", function()
	local api = start()
	for _, item in ipairs(api.catalog.primaries()) do E.eq(item.name ~= "weapon_dlc", true) end
	for _, item in ipairs(api.catalog.stratagems()) do E.eq(item.name ~= "stratagem_dlc", true) end
	E.eq(api.catalog.stratagem("stratagem_dlc"), nil)
	for _, item in ipairs(api.catalog.cosmetics("helmet")) do E.eq(item.name ~= "cus_helmet_dlc", true) end
end)

test("support_weapons_are_found_through_their_crate", function()
	local api = start()
	local list = api.catalog.support_weapons()
	E.eq(#list, 2)
	E.eq(list[1].unit_path, "equipment/mg")
end)

test("the_mortar_and_the_other_anti_tank_weapons_are_support_weapons", function()
	local api = start()
	E.eq(api.catalog.support_weapons()[2].name, "stratagem_mortar", "its subtypes are weapon and anti_tank")
end)

test("a_weapon_comes_with_the_upgrades_the_player_owns", function()
	local api, game = start()
	E.eq(api.gear.give_weapon("primary_weapon", "equipment/rifle"), true)
	E.eq(G.command(game, "inventory", "set_weapon").data.upgrade_value, 5)
	game.commands = {}
	E.eq(api.gear.give_weapon("support_weapon", "equipment/mg"), true)
	E.eq(G.command(game, "inventory", "set_weapon").data.upgrade_value, 2, "kept under the stratagem's name")
	game.commands = {}
	E.eq(api.gear.give_weapon("support_weapon", "equipment/mortar"), true)
	E.eq(G.command(game, "inventory", "set_weapon").data.upgrade_value, 0, "none owned")
end)

test("a_weapon_can_ask_for_its_upgrades_and_the_game_range_is_kept", function()
	local api, game = start()
	E.eq(api.gear.give_weapon("primary_weapon", "equipment/rifle", 3), true)
	E.eq(G.command(game, "inventory", "set_weapon").data.upgrade_value, 3)
	game.commands = {}
	for _, bad in ipairs({ -1, 16, 1.5, 0 / 0, "all" }) do
		local ok, why = api.gear.give_weapon("primary_weapon", "equipment/rifle", bad)
		E.eq(ok, false)
		E.eq(why, "out_of_range")
	end
	E.eq(#game.commands, 0, "the upgradeable component would have asserted")
end)

test("a_perk_swap_takes_the_old_one_off_and_sets_up_the_new_one", function()
	local api, game = start()
	local inv = game.me.master.inventory
	E.eq(api.gear.give_perk("perk_lasersight"), true)
	E.eq(table.concat(game.perk_calls, ","), "cardio remove_master,laser setup_master,laser setup_slave")
	E.eq(inv.perk, 2)
	E.eq(inv.dirty, true, "peers hear of it")
	E.eq(G.command(game, "inventory", "set_perk"), nil, "the command skips all of that")
	game.perk_calls = {}
	E.eq(api.gear.give_perk("perk_cardio"), true)
	E.eq(table.concat(game.perk_calls, ","), "laser remove_slave,cardio setup_master")
end)

test("a_perk_can_be_given_when_the_player_has_none", function()
	local api, game = start()
	game.me.master.inventory.perk = 0
	E.eq(api.gear.give_perk("perk_cardio"), true)
	E.eq(table.concat(game.perk_calls, ","), "cardio setup_master")
end)

test("laser_sight_stays_out_of_coop_where_peers_would_run_it_with_no_setup", function()
	local api, game = start()
	rawget(_G, "NetworkGlobal").lobby.members = function() return { "me", "friend" } end
	local ok, why = api.gear.give_perk("perk_lasersight")
	E.eq(ok, false)
	E.eq(why, "alone_only")
	E.eq(#game.perk_calls, 0)
	E.eq(api.gear.give_perk("perk_cardio"), true, "other perks have no such code")
end)

test("a_perk_that_doesnt_exist_is_refused", function()
	local api = start()
	local ok, why = api.gear.give_perk("perk_nothing")
	E.eq(ok, false)
	E.eq(why, "not_available")
end)

test("a_stratagem_edit_holds_at_every_upgrade_level_and_undoes_as_one", function()
	local api = start()
	local s = api.catalog.stratagem("stratagem_resupply")
	E.eq(api.stratagems.edit("stratagem_resupply", "cooldown_time", 30), true)
	E.eq(s.cooldown_time, 30)
	E.eq(s.upgrades[1].cooldown_time, 30, "level 1 sets its own")
	E.eq(s.upgrades[2].cooldown_time, nil, "level 2 doesn't, and inherits")
	E.eq(s.upgrades[3].cooldown_time, 30)
	E.eq(api.edits.count(), 1, "one change on the list")
	api.edits.revert_all()
	E.eq(s.cooldown_time, 120)
	E.eq(s.upgrades[1].cooldown_time, 90)
	E.eq(s.upgrades[3].cooldown_time, 60)
end)

test("a_stratagem_edit_is_checked_and_paid_stratagems_are_out", function()
	local api = start()
	local ok, why = api.stratagems.edit("stratagem_resupply", "cooldown_time", 5000)
	E.eq(ok, false)
	E.eq(why, "out_of_range")
	E.eq(select(2, api.stratagems.edit("stratagem_dlc", "cooldown_time", 5)), "not_available")
end)

test("the_enemy_cap_lifts_both_limits_and_gives_both_back", function()
	local api, game, e = start()
	local em = game.state.encounter_manager
	em.max_num_enemies = 8
	api.effects.set("enemy_cap", 24)
	E.eq(rawget(_G, "GameSettings").MAX_NUM_ALLOWED_ENEMIES, 24)
	E.eq(em.max_num_enemies, 24, "the limit waves stop at")
	em.max_num_enemies = 10
	e:frames(1)
	E.eq(em.max_num_enemies, 24, "held against the mission's start writing it")
	api.effects.set("enemy_cap", false)
	E.eq(rawget(_G, "GameSettings").MAX_NUM_ALLOWED_ENEMIES, 16)
	E.eq(em.max_num_enemies, 8)
end)

test("auto_gives_the_mission_its_own_light_back", function()
	local api, game = start()
	api.effects.set("time_of_day", "night")
	E.eq(game.shading_setting, "night")
	api.effects.set("time_of_day", false)
	E.eq(game.shading_setting, "dusk")
end)

test("finishing_objectives_lets_a_player_out_of_a_terminal", function()
	local api, game = start()
	api.mission.finish_objectives()
	E.eq(G.command(game, "character", "exit_interact_objective"), nil, "nobody is in one")
	game.me.master.character.current_interact_objective_unit = "terminal"
	api.mission.finish_objectives()
	E.eq(G.command(game, "character", "exit_interact_objective").unit, game.me)
end)

test("the_consoles_spawn_enemy_runs_only_alone", function()
	local api = start()
	local debug_table = { console = "the dummy" }
	rawset(_G, "Debug", debug_table)
	rawget(_G, "Application").build = function() return "release" end
	api.console.installed = false
	api.console.install()
	debug_table.console:register_plugin("enemy_spawner", { spawn_enemy = function() rawset(_G, "SPAWNED", true) end })
	rawget(_G, "NetworkGlobal").lobby.members = function() return { "me", "friend" } end
	local ok, why = api.console.run("spawn_enemy characters/bug_scout/bug_scout")
	E.eq(ok, false)
	E.eq(why, "alone_only")
	E.eq(rawget(_G, "SPAWNED"), nil, "a peer without the package couldn't mirror it")
	rawget(_G, "NetworkGlobal").lobby.members = function() return { "me" } end
	E.eq(api.console.run("spawn_enemy characters/bug_scout/bug_scout"), true)
	E.eq(rawget(_G, "SPAWNED"), true)
end)

test("a_display_name_falls_back_to_something_readable", function()
	local api = start()
	E.eq(api.catalog.text("weapon_rifle"), "Rifle")
	E.eq(api.catalog.text("weapon_pulse_laser"), "Pulse laser", "a missing key")
end)

test("names_in_cyrillic_and_chinese_come_as_the_game_writes_them", function()
	local api = start()
	local lm = rawget(_G, "LocalizationManager")
	lm.string = function() return "\208\159\209\131\208\187\209\143" end
	E.eq(api.catalog.text("weapon_rifle"), "\208\159\209\131\208\187\209\143", "the chat font draws what the menu font lacks")
	lm.string = function() return "\230\173\165\230\158\170" end
	E.eq(api.catalog.text("weapon_rifle"), "\230\173\165\230\158\170")
end)

test("refill_treats_beam_weapons_as_heat", function()
	local api, game = start()
	E.eq(api.gear.refill(), true)
	E.eq(game.commands[1].command, "set_ammo")
	E.eq(game.commands[1].data.num_mags, 1000000)
	no_tampering(game)
end)

test("instant_reload_goes_through_the_games_setter", function()
	local api, game, e = start()
	api.effects.set("instant_reload", true)
	e:frames(1)
	E.eq(game.weapon.master.firearm.reload_time, 0.01)
	E.eq(game.protected[1], "reload_time")
	no_tampering(game)
end)

test("stratagem_uses_are_restored_through_the_games_setter", function()
	local api, game = start()
	E.eq(api.stratagems.refill_uses(), true)
	E.eq(game.me.master.inventory.stratagems[1].uses_left, 4)
	no_tampering(game)
end)

test("cooldowns_are_reset_by_command_never_by_a_write", function()
	local api, game = start()
	E.eq(api.stratagems.reset_cooldowns(), true)
	E.eq(G.command(game, "inventory", "set_stratagem_info").data.cooldown_timer, 0)
	E.eq(G.command(game, "inventory", "broadcast_stratagem_cooldown") ~= nil, true)
	E.eq(game.me.master.inventory.stratagems[1].cooldown_timer, 30)
	no_tampering(game)
end)

test("any_arrow_calls_the_chosen_stratagem_only_when_on", function()
	local api = start()
	local find = rawget(_G, "LoadoutSettings").find_stratagem
	rawget(_G, "require")("lua/network/network_global")
	E.eq(api.stratagems.find(find, { "up" }), "from the arrows", "off")
	api.stratagems.select(2)
	api.effects.set("any_arrow", true)
	E.eq(api.stratagems.find(find, { "up" }), 2)
	E.eq(api.stratagems.find(find, {}), "from the arrows", "no arrow yet")
end)

test("a_stratagem_drops_with_no_flare_except_reinforce", function()
	local api, game = start()
	E.eq(api.stratagems.drop("stratagem_resupply", api.world.cursor()), true)
	E.eq(game.pods ~= nil, true)
	local ok, why = api.stratagems.drop("stratagem_reinforce", api.world.cursor())
	E.eq(ok, false)
	E.eq(why, "needs_flare")
	local ok2, why2 = api.stratagems.drop("stratagem_dlc", api.world.cursor())
	E.eq(ok2, false, "paid content")
	E.eq(why2, "not_available")
end)

test("a_plain_position_reaches_the_game_as_a_vector", function()
	local api, game = start()
	E.eq(api.stratagems.drop("stratagem_resupply", { x = 3, y = 4 }), true)
	E.eq(getmetatable(game.pods[2]), G.vector, "a pod sent to a plain table closed the game")
	E.eq(game.pods[2].x, 3)
	E.eq(game.pods[2].z, 0)
	game.pods = nil
	E.eq(select(2, api.stratagems.drop("stratagem_resupply", { 1, 2, 3 })), "no_position")
	E.eq(game.pods, nil)
	E.eq(api.enemies.spawn_entity("gameobjects/crate_pack", { x = 5, y = 6, z = 7 }), true)
	E.eq(getmetatable(game.spawn_pos), G.vector)
	E.eq(game.spawn_pos.z, 7)
	E.eq(select(2, api.enemies.spawn_entity("gameobjects/crate_pack", {})), "no_position")
end)

test("lives_change_only_through_the_games_setter", function()
	local api, game = start()
	api.player.set_lives(5)
	E.eq(game.lives, 5)
	E.eq(game.record.extra_lives, 1, "the value itself is the game's to write")
	no_tampering(game)
end)

test("respawn_needs_a_dead_player", function()
	local api, game = start()
	local ok, why = api.player.respawn()
	E.eq(ok, false)
	E.eq(why, "alive")
	game.me.slave.health.is_dead = true
	E.eq(api.player.respawn(), true)
	E.eq(game.record.spawn_timer, 0.01, "never zero")
end)

test("auto_respawn_starts_the_countdown_once_per_death", function()
	local api, game, e = start()
	local record, health = game.record, game.me.slave.health
	record.spawn_timer, record.extra_lives = 0, 0
	api.effects.set("auto_respawn", true)
	e:frames(1)
	E.eq(record.spawn_timer, 0, "alive")
	health.is_dead = true
	e:frames(1)
	E.eq(record.spawn_timer, 3, "dead, with no lives left")
	record.spawn_timer = 0
	e:frames(3)
	E.eq(record.spawn_timer, 0, "not again while the drop is on its way")
	health.is_dead = false
	e:frames(1)
	health.is_dead = true
	record.spawn_timer = 7
	e:frames(1)
	E.eq(record.spawn_timer, 7, "a respawn the game started is left alone")
	health.is_dead = false
	e:frames(1)
	api.effects.set("auto_respawn", 1.5)
	health.is_dead, record.spawn_timer = true, 0
	e:frames(1)
	E.eq(record.spawn_timer, 1.5, "the seconds given")
end)

test("auto_respawn_waits_for_the_first_drop_and_stops_after_extraction", function()
	local api, game, e = start()
	local record = game.record
	record.spawn_timer = 0
	record.player_go.avatar_unit = nil
	api.effects.set("auto_respawn", true)
	e:frames(2)
	E.eq(record.spawn_timer, 0, "no avatar yet: the drop hasn't happened")
	record.player_go.avatar_unit = game.me
	e:frames(1)
	record.player_go.has_extracted = true
	game.me.slave.health.is_dead = true
	e:frames(1)
	E.eq(record.spawn_timer, 0, "extracted")
end)

test("helping_a_teammate_goes_to_its_owner", function()
	local api, game = start()
	local other = game.enemies[2]
	local go = { avatar_unit = other }
	function go:owned() return false end
	function go:exists() return true end
	function go:get(k) return self[k] end
	function go:has(k) return self[k] ~= nil end
	game.state.players[2] = { player_go = go, pad_number = 1 }
	E.eq(api.player.heal_everyone(), true)
	E.eq(game.rpc[1][2], "rpc_heal_request")
	E.eq(G.command(game, "health", "reset").unit, game.me, "this player is healed by command")
end)

test("teleport_finds_the_objective_and_the_extraction", function()
	local api, game = start()
	E.eq(api.player.teleport_objective(), true)
	E.eq(G.command(game, "mover", "position_teleport").data.x, 9)
	game.commands = {}
	E.eq(api.player.teleport_extraction(), true)
	E.eq(G.command(game, "mover", "position_teleport").data.x, 7)
end)

test("teleport_refuses_in_a_seat", function()
	local api, game = start()
	game.me.master.mover = nil
	local ok, why = api.player.teleport_cursor()
	E.eq(ok, false)
	E.eq(why, "seated")
end)

test("an_enemy_whose_package_isnt_loaded_never_spawns", function()
	local api, game = start()
	E.eq(api.enemies.spawn("bug_scout", 1), true, "bugs are loaded")
	E.eq(game.spawned[1], "characters/bug_scout/bug_scout")
	local ok, why = api.enemies.spawn("cyborg_soldier", 1)
	E.eq(ok, false)
	E.eq(why, "not_loaded")
	E.eq(#game.spawned, 1)
end)

test("large_spawns_go_in_batches_the_spawner_can_place", function()
	local api, game = start()
	E.eq(api.enemies.spawn("bug_scout", 23), true)
	E.eq(table.concat(game.spawned, ","), "10,10,3")
end)

test("enemies_spawn_at_a_position_given", function()
	local api, game = start()
	E.eq(api.enemies.spawn("bug_scout", 3, { x = 5, y = 6, z = 1 }), true)
	local V = rawget(_G, "Vector3")
	E.eq(game.spawned_at.x, 5)
	E.eq(game.spawned_at.y, 6)
	E.eq(api.enemies.spawn("bug_scout", 3, V(7, 8, 0)), true, "or a vector")
	E.eq(game.spawned_at.x, 7)
	-- The game's type() names its vectors.
	local real_type = type
	rawset(_G, "type", function(v) if real_type(v) == "table" and v.x and v.y and v.z then return "vector3" end return real_type(v) end)
	local ok = api.enemies.spawn("bug_scout", 3, V(9, 8, 0))
	rawset(_G, "type", real_type)
	E.eq(ok, true, "a vector the game's type() calls vector3")
	E.eq(game.spawned_at.x, 9)
	E.eq(select(2, api.enemies.spawn("bug_scout", 3, "sideways")), "bad_type")
end)

test("a_position_in_the_level_has_a_place_on_the_screen", function()
	local api = start()
	local V = rawget(_G, "Vector3")
	rawget(_G, "CameraManager").world_to_screen = function(_, p) return V(p.x * 10, p.y * 10, p.z) end
	rawget(_G, "Application").resolution = function() return 1920, 1080 end
	local x, y, on = api.world.to_screen({ x = 10, y = 20, z = 5 })
	E.eq(x, 100) E.eq(y, 200) E.eq(on, true)
	E.eq(select(3, api.world.to_screen({ x = 500, y = 20, z = 5 })), false, "past the right edge")
	E.eq(select(3, api.world.to_screen({ x = 10, y = 20, z = -5 })), false, "behind the camera")
end)

test("a_value_shared_through_the_lobby_reaches_the_others", function()
	local api = start()
	local lobby = rawget(_G, "NetworkGlobal").lobby
	local data = { friend = {} }
	lobby.members = function() return { "me", "friend" } end
	lobby.set_member_data = function(_, key, value) data.me = data.me or {} data.me[key] = value end
	lobby.member_data = function(_, peer, key) return (data[peer] or {})[key] end
	E.eq(api.lobby.share("run", "5;1"), true)
	local key
	for k in pairs(data.me) do key = k end
	E.eq(key, "mod:obsidian.api:run", "under the mod's id and the name")
	data.friend[key] = "7;2"
	local shared = api.lobby.shared("run")
	E.eq(shared.friend, "7;2")
	E.eq(shared.me, nil, "not this machine's own")
	E.eq(select(2, api.lobby.share("run", string.rep("x", 201))), "out_of_range")
	E.eq(select(2, api.lobby.share("", "x")), "bad_type")
end)

test("groups_are_for_the_host", function()
	local api = start({ host = false })
	local ok, why = api.enemies.spawn("bug_scout", 5)
	E.eq(ok, false)
	E.eq(why, "host_only")
	E.eq(api.enemies.spawn("bug_scout", 1), true, "a single spawn is a request to the host")
end)

test("a_kill_goes_to_the_owner_and_credits_the_player", function()
	local api, game = start()
	E.eq(api.enemies.kill_all(), true)
	local kill = G.command(game, "health", "set_hitpoints")
	E.eq(kill.data.new_hitpoints, -10, "the unit's own constitution")
	E.eq(kill.data.owner_unit, game.me)
	E.eq(game.rpc[1][2], "rpc_set_hitpoints_request", "the other peer's enemy")
end)

test("no_spawns_holds_and_lets_go", function()
	local api, game, e = start()
	api.effects.set("no_spawns", true)
	E.eq(game.encounters_off, true)
	E.eq(game.patrols_off, true)
	game.encounters_off = false
	for _ = 1, 70 do e:frames(1) end
	E.eq(game.encounters_off, true, "held against the game turning it back on")
	api.effects.set("no_spawns", false)
	E.eq(game.encounters_off, false)
end)

test("blind_enemies_get_their_settings_back", function()
	local api = start()
	local scout = rawget(_G, "LuaSettingsManager"):get_settings_by_settings_path("characters/bug_scout/bug_scout")
	local threat = scout.enemy_info.threat_calculation
	api.effects.set("blind", true)
	E.eq(scout.enemy_info.threat_calculation(), -2)
	E.eq(scout.enemy_info.aggro_range, 1, "never 0: it is a divisor")
	api.effects.set("blind", false)
	E.eq(scout.enemy_info.threat_calculation, threat)
	E.eq(scout.enemy_info.aggro_range, 80)
end)

test("one_failing_objective_doesnt_stop_the_others", function()
	local api, game = start()
	E.eq(api.mission.finish_objectives(), true)
	E.eq(game.objective_runs[1], "objective_interact_object")
end)

test("objectives_and_the_end_of_a_mission_are_the_hosts", function()
	local api, game = start({ host = false })
	for _, fn in ipairs({ "finish_objectives", "win", "abort", "spawn_samples" }) do
		local ok, why = api.mission[fn]()
		E.eq(ok, false, fn)
		E.eq(why, "host_only", fn)
	end
	E.eq(game.completed, nil)
end)

test("winning_marks_the_player_extracted_first", function()
	local api, game = start()
	E.eq(api.mission.win(), true)
	E.eq(game.completed, true)
	E.eq(game.extraction_done, true)
	E.eq(game.record.player_go.has_extracted, true)
end)

test("a_refused_action_leaves_the_mission_alone", function()
	local api, game = start({ host = false })
	E.eq(api.mission.win(), false)
	E.eq(game.completed, nil)
end)

test("practice_starts_only_from_the_ship_and_pays_nothing", function()
	local api, game, e, ui = start()
	local ok, why = api.mission.practice({ time = 1, environment = 1, enemy = 1, kind = 1, difficulty = 5 })
	E.eq(ok, false)
	E.eq(why, "not_on_ship")
	ui.state = "menu"
	rawset(math, "create_weak_unique_identifier", function() return "id" end)
	E.eq(api.mission.practice({ time = 2, environment = 3, enemy = 2, kind = 1, difficulty = 7 }), true)
	E.eq(game.changed[2].is_training, true)
	E.eq(game.changed[2].mission_seed, 777)
	E.eq(game.seed_parts[1], 1, "time, zero based")
	E.eq(game.seed_parts[3], 2, "environment")
	E.eq(game.seed_parts[7], 7, "difficulty")
	local layout = game.seed_parts[8]
	E.eq(layout % 10000000, 0, "the layout sits above the seven digits of parts, where the game keeps it")
	E.eq(layout >= 0 and layout <= 214 * 10000000, true)
end)

-- The mission end and the ship as far as a drop needs them: the end marks the planet's mission done in
-- place, queues war and leaderboard reports and pays XP, like the game's.
local function drop_states(e, game)
	local seen = {}
	local save = rawget(_G, "SaveManager")
	rawset(_G, "StateMissionEnd", {
		on_enter = function(self, params)
			seen.planet, seen.last = save:get("current_planet"), params.is_last_mission
			local p = save:get("available_planets")[1].planets[1]
			p.missions[1].completed = true
			if save:get("current_planet") then save:get("current_planet").missions[1].completed = true end
			save:set("completed_planets", { { enemy = 1 } })
			save:user_set("player_xp", save:user_get("player_xp") + 900)
			save:user_set("research_samples", 60)
			save:user_set("boss_influence", { 9 })
			save:user_set("leaderboard_stats", { { score = 1 } })
		end,
		save_stats = function(self)
			seen.stats_planet = self.current_planet
			save:set("mission_stats", { kills = 3 })
		end,
	})
	rawset(_G, "StateMenu", { on_enter = function() seen.ship_planet = save:get("current_planet") end })
	for _, m in ipairs({ "lua/states/state_mission_end", "lua/states/state_menu" }) do
		e.opts.modules[m] = true
		rawget(_G, "require")(m)
	end
	local planet = { name = "Planet", missions = { { completed = false } }, selected_mission_index = 1 }
	game.save.common.current_planet = planet
	game.save.common.available_planets = { { planets = { planet } } }
	game.save.common.dropzone_position = { 1, 2 }
	game.save.user.boss_influence = { 5 }
	return seen
end

test("a_drop_pays_like_a_mission_and_leaves_the_campaign_alone", function()
	local api, game, e, ui = start()
	local seen = drop_states(e, game)
	local common, user = game.save.common, game.save.user
	E.eq(api.mission.drop({ time = 2, environment = 3, enemy = 2, kind = 1, difficulty = 15 }), false, "only from the ship")
	ui.state = "menu"
	rawset(math, "create_weak_unique_identifier", function() return "id" end)
	E.eq(api.mission.drop({ time = 2, environment = 3, enemy = 2, kind = 1, difficulty = 15 }), true)
	local params = game.changed[2]
	E.eq(params.is_training, false, "a real mission, which pays")
	E.eq(params.initial_host, "me")
	E.eq(params.is_last_mission, false)
	E.eq(common.dropzone_position, nil, "no campaign drop zone on this map")

	local state = setmetatable({ mission_seed = params.mission_seed, current_planet = common.current_planet }, { __index = rawget(_G, "StateMissionEnd") })
	state:on_enter({ mission_seed = params.mission_seed, is_last_mission = true })
	E.eq(seen.planet, nil, "the mission end sees no planet")
	E.eq(seen.last, false)
	state:save_stats()
	E.eq(seen.stats_planet, nil, "no planet to add the stats to")
	E.eq(common.available_planets[1].planets[1].missions[1].completed, false, "changed in place, put back")
	E.eq(common.current_planet.name, "Planet")
	E.eq(common.current_planet.missions[1].completed, false)
	E.eq(common.completed_planets, nil, "no war report")
	E.eq(common.mission_stats, nil)
	E.eq(user.leaderboard_stats, nil, "no leaderboard row")
	E.eq(user.boss_influence[1], 5)
	E.eq(user.player_xp, 1900, "the XP counts")
	E.eq(user.research_samples, 60, "and the samples")

	rawget(_G, "StateMenu").on_enter({})
	E.eq(seen.ship_planet.name, "Planet")
	E.eq(common.dropzone_position[2], 2, "the campaign's drop zone is back on the ship")

	-- A campaign mission after it is the game's own again.
	local next_seed = params.mission_seed + 1
	local campaign = setmetatable({ mission_seed = next_seed, current_planet = common.current_planet }, { __index = rawget(_G, "StateMissionEnd") })
	campaign:on_enter({ mission_seed = next_seed })
	E.eq(seen.planet.name, "Planet")
	E.eq(common.current_planet.missions[1].completed, true)
end)

test("practice_still_pays_nothing_and_keeps_no_copies", function()
	local api, game, e, ui = start()
	local seen = drop_states(e, game)
	ui.state = "menu"
	rawset(math, "create_weak_unique_identifier", function() return "id" end)
	E.eq(api.mission.practice({ time = 2, environment = 3, enemy = 2, kind = 1, difficulty = 7 }), true)
	local seed = game.changed[2].mission_seed
	local state = setmetatable({ mission_seed = seed }, { __index = rawget(_G, "StateMissionEnd") })
	state:on_enter({ mission_seed = seed })
	E.eq(seen.planet.name, "Planet", "training is the game's own")
end)

test("a_seed_takes_a_look_and_a_layout", function()
	local api, game = start()
	local base = { time = 4, environment = 1, enemy = 1, kind = 1, difficulty = 9 }
	local function with(extra)
		local c = {}
		for k, v in pairs(base) do c[k] = v end
		for k, v in pairs(extra) do c[k] = v end
		return c
	end
	E.eq(api.mission.seed(with({ look = 2, layout = 215 })), 777)
	E.eq(game.seed_parts[4], 1, "the second terrain set")
	E.eq(game.seed_parts[8], 214 * 10000000, "the last layout")
	api.mission.seed(with({ look = 4, layout = 1 }))
	E.eq(game.seed_parts[2], 3, "the bug world's light")
	E.eq(game.seed_parts[4], 3, "and terrain")
	E.eq(game.seed_parts[8], 0, "the first layout")
	local ok, why = api.mission.seed(with({ look = 5 }))
	E.eq(ok, false)
	E.eq(why, "look_not_here", "the cyborg world is snow only")
	E.eq(select(2, api.mission.seed(with({ environment = 5, look = 3 }))), "look_not_here", "city has two terrain sets")
	E.eq(select(2, api.mission.seed(with({ layout = 216 }))), "bad_choice")
	E.eq(select(2, api.mission.seed(with({ difficulty = 0 }))), "bad_choice")
	E.eq(select(2, api.mission.seed(with({ look = 7 }))), "bad_choice")
end)

local LOCKED = { locked = { "weapon_rifle", "perk_cardio", "stratagem_machinegun", "stratagem_exosuit", "stratagem_jumppack", "cus_helmet_a" } }

-- The rifle is the fake game's default weapon, so it has to stop being that to be locked.
local function start_locked()
	local api, game, e, ui = start(LOCKED)
	rawget(_G, "LoadoutSettings").default_loadout.primary_weapon = "weapon_other"
	game.save.user.player_xp = game.save.user.player_xp + 1
	return api, game, e, ui
end

local function has(list, name)
	for _, item in ipairs(list) do
		if item.name == name then return true end
	end
	return false
end

test("what_a_player_hasnt_unlocked_can_still_be_called", function()
	local api, game = start_locked()
	E.eq(api.catalog.unlocked("stratagem_machinegun"), false, "the rule is about ownership, not progress")
	E.eq(has(api.catalog.primaries(), "weapon_rifle"), true, "a weapon")
	E.eq(has(api.catalog.perks(), "perk_cardio"), true, "a perk")
	E.eq(has(api.catalog.support_weapons(), "stratagem_machinegun"), true, "the weapon in its crate")
	E.eq(has(api.catalog.vehicles(), "stratagem_exosuit"), true, "a vehicle")
	E.eq(has(api.catalog.cosmetics("helmet"), "cus_helmet_a"), true, "a helmet")
	E.eq(api.gear.give_weapon("primary_weapon", "equipment/rifle"), true)
	E.eq(api.gear.give_perk("perk_cardio"), true)
	E.eq(api.stratagems.give("stratagem_machinegun"), true)
	E.eq(api.stratagems.call("stratagem_machinegun", api.world.cursor()), true)
end)

test("dlc_goes_by_ownership", function()
	local api = start()
	E.eq(has(api.catalog.primaries(), "weapon_dlc"), false, "not owned")
	E.eq(select(2, api.gear.give_weapon("primary_weapon", "equipment/dlc")), "not_available")
	E.eq(select(2, api.stratagems.give("stratagem_dlc")), "not_available")
	E.eq(select(2, api.stratagems.call("stratagem_dlc", api.world.cursor())), "not_available")
	rawget(_G, "DlcSettings").can_use = function(name) return name == "weapon_dlc" end
	E.eq(has(api.catalog.primaries(), "weapon_dlc"), false, "the answer is kept for a few seconds")
	api.catalog.forget()
	E.eq(has(api.catalog.primaries(), "weapon_dlc"), true, "owned, whatever the progress")
	E.eq(api.gear.give_weapon("primary_weapon", "equipment/dlc"), true)
end)

test("a_path_nothing_lists_can_still_be_given", function()
	local api = start()
	E.eq(api.catalog.unowned_path("equipment/made_by_a_mod"), false)
	E.eq(api.gear.give_weapon("primary_weapon", "equipment/made_by_a_mod", 0), true, "the API keeps that power")
end)

test("every_player_keeps_what_they_start_with", function()
	local api, game = start({ locked = { "stratagem_reinforce", "weapon_pistol", "perk_lasersight" } })
	E.eq(api.catalog.unlocked("stratagem_reinforce"), true, "always carried")
	E.eq(api.catalog.unlocked("weapon_pistol"), true, "the default sidearm")
	E.eq(api.catalog.unlocked("perk_lasersight"), true, "the default perk")
end)

test("a_rank_or_a_reward_unlocks_an_item_as_soon_as_it_comes", function()
	local api, game = start_locked()
	E.eq(api.catalog.unlocked("late_item"), false, "a rank not reached")
	game.save.user.player_xp = 5000
	E.eq(api.catalog.unlocked("late_item"), true, "reached")
	E.eq(api.catalog.unlocked("weapon_rifle"), false)
	local rewards = game.save.user.item_unlocks
	rewards[#rewards + 1] = "weapon_rifle"
	E.eq(api.catalog.unlocked("weapon_rifle"), true, "earned")
end)

test("a_paid_pack_the_player_owns_counts", function()
	local api = start()
	rawget(_G, "DlcSettings").can_use = function(name) return name == "weapon_dlc" end
	E.eq(api.catalog.unlocked("weapon_dlc"), true)
	E.eq(api.catalog.unlocked("stratagem_dlc"), false)
end)

test("there_is_no_way_to_change_xp", function()
	local api, game = start()
	for name in pairs(api.progress) do E.lacks(string.lower(name), "xp", "progress." .. name) end
	api.progress.rank()
	E.eq(game.save.user.player_xp, 1000)
end)

test("unlocking_items_merges_and_skips_paid_content", function()
	local api, game, e, ui = start()
	ui.state = "menu"
	game.state.active_screens = {}
	E.eq(api.progress.unlock_items(), true)
	local all = " " .. table.concat(game.save.user.item_unlocks, " ") .. " "
	E.has(all, " owned_item ", "kept what was there")
	E.has(all, " reward_item ")
	E.has(all, " rank_item ")
	E.has(all, " cus_helmet_a ")
	E.lacks(all, "weapon_dlc")
	E.lacks(all, "cus_helmet_dlc")
	E.lacks(all, " boost ", "a repeatable reward, not an item")
	E.lacks(all, "cus_cape_tutorial")
	E.eq(game.save.user.player_xp, 1000, "XP untouched")
	E.eq(game.saved > 0, true, "saved")
end)

test("save_edits_wait_for_the_ships_screens_to_close", function()
	local api, game, e, ui = start()
	ui.state = "menu"
	game.state.active_screens = { { name = "menu_screen_armory" } }
	local ok, why = api.progress.set_samples(100)
	E.eq(ok, false)
	E.eq(why, "close_screen")
	E.eq(game.save.user.research_samples, 50)
	local ok2, why2 = api.progress.upgrade_all()
	E.eq(ok2, false)
	E.eq(why2, "close_screen")
end)

test("samples_stop_at_the_games_cap", function()
	local api, game, e, ui = start()
	ui.state = "menu"
	game.state.active_screens = {}
	api.progress.set_samples(999999)
	E.eq(game.save.user.research_samples, 3168)
end)

test("steam_achievements_are_the_players", function()
	local api, game, e = start()
	e.opts.modules["x"] = true
	rawget(_G, "require")("x")
	rawget(_G, "UserManager").unlock_trophy(rawget(_G, "UserManager"), "trophy_gold_all_upgrades")
	E.eq(game.trophy, "trophy_gold_all_upgrades")
end)

test("a_shake_is_dropped_only_when_asked", function()
	local api, game, e = start()
	e.opts.modules["x"] = true
	rawget(_G, "require")("x")
	rawget(_G, "CameraManager").add_shake(rawget(_G, "CameraManager"))
	E.eq(game.shakes, 1)
	api.effects.set("no_camera_shake", true)
	rawget(_G, "CameraManager").add_shake(rawget(_G, "CameraManager"))
	E.eq(game.shakes, 1)
end)

local function hooked(e)
	e.opts.modules["x"] = true
	rawget(_G, "require")("x")
end

local function subscribe(e, api, name, fn)
	e:core().current = e:core().mods_by_id["obsidian.api"]
	return api.events.on(name, fn)
end

test("a_mod_hears_a_game_event_with_what_the_game_sends", function()
	local api, game, e = start()
	local heard
	E.eq(api.events.on("on_enemy_killed", function(...) heard = { ... } end), true)
	e:frames(1)
	game.state.event_delegate:trigger("on_enemy_killed", "bug", "bullet", "player")
	E.eq(table.concat(heard, ","), "bug,bullet,player")
end)

test("nothing_joins_the_games_delegate_until_a_mod_asks", function()
	local api, game, e = start()
	e:frames(1)
	E.eq(next(game.state.event_delegate.events), nil)
end)

test("every_new_state_gets_a_listener_and_no_delegate_gets_two", function()
	local api, game, e = start()
	local count = 0
	api.events.on("on_player_death", function() count = count + 1 end)
	e:frames(3)
	game.state.event_delegate = G.delegate()
	e:frames(3)
	game.state.event_delegate:trigger("on_player_death", "unit")
	E.eq(count, 1, "heard once, on the new delegate")
	E.lacks(e:log("obsidianapi"), "already registered", "the game's assert")
end)

test("a_failing_callback_stops_neither_the_game_nor_the_others", function()
	local api, game, e = start()
	local reached = false
	api.events.on("on_objective_completed", function() error("broken mod") end)
	api.events.on("on_objective_completed", function() reached = true end)
	e:frames(1)
	game.state.event_delegate:trigger("on_objective_completed")
	E.eq(reached, true)
end)

test("events_stop_when_the_session_stops_being_cleared", function()
	local lobby = { my_id = "me", members = { "me" }, data = {} }
	local api, game, e = start({ lobby = lobby })
	local count = 0
	api.events.on("on_enemy_spawned", function() count = count + 1 end)
	e:frames(2)
	game.state.event_delegate:trigger("on_enemy_spawned", "bug", "name")
	E.eq(count, 1)
	lobby.members = { "me", "stranger" }
	e:frames(31)
	game.state.event_delegate:trigger("on_enemy_spawned", "bug", "name")
	E.eq(count, 1, "a session listener waits for a cleared lobby")
end)

test("a_client_mod_hears_events_where_the_api_waits_for_a_cleared_lobby", function()
	local lobby = { my_id = "me", members = { "me" }, data = {} }
	local api, game, e = start({ lobby = lobby })
	-- The API runs for session mods here; one listener comes from a client mod (Custom Crosshair, say).
	e:core().current = { id = "test.client", mod = { id = "test.client", scope = "client" } }
	local heard, waited = 0, 0
	api.events.on("on_enemy_killed", function() heard = heard + 1 end)
	e:core().current = e:core().mods_by_id["obsidian.api"]
	api.events.on("on_enemy_killed", function() waited = waited + 1 end)
	lobby.members = { "me", "stranger" }
	e:frames(31)
	E.eq(rawget(_G, "obsidian").session.cleared(), false)
	-- A new mission in the lobby that isn't cleared: a new delegate to join.
	game.state.event_delegate = G.delegate()
	e:frames(2)
	game.state.event_delegate:trigger("on_enemy_killed", "bug", "bullet", "player")
	E.eq(heard, 1, "the client mod hears it")
	E.eq(waited, 0, "the session listener waits")
end)

test("as_a_client_mod_it_refuses_what_changes_the_game", function()
	local api = start({ scope = "client" })
	for name, call in pairs({
		heal = function() return api.player.heal() end,
		kill = function() return api.enemies.kill_near(20) end,
		effect = function() return api.effects.set("god", true) end,
		edit = function() return api.edits.set_unit("equipment/wep_assaultrifle_01", "weapon_info.power", 150) end,
		command = function() return api.game.command({}, "health", "reset") end,
		console = function() return api.console.run("help") end,
		ping = function() return api.ui.ping(nil) end,
	}) do
		local ok, why = call()
		E.eq(ok, false, name)
		E.eq(why, "needs_session", name)
	end
end)

test("as_a_client_mod_it_still_reads_and_shows", function()
	local api = start({ scope = "client" })
	E.eq(type(api.catalog.stratagems()), "table")
	E.eq(api.game.in_mission(), true)
	E.eq(type(api.mission.objectives()), "table")
	E.eq(type(api.lobby.players()), "table")
	E.eq(api.ui.hint("words"), true)
	E.eq(api.events.on("on_avatar_extract", function() end), true)
end)

test("as_a_client_mod_it_leaves_the_game_alone", function()
	local _, _, e = start({ scope = "client" })
	E.eq(e:log():find("hook installed: HealthComponent", 1, true), nil)
	E.eq(e:log():find("hook installed: UserManager.unlock_trophy by obsidian.api", 1, true), nil)
end)

test("as_a_client_mod_it_hears_events_in_any_lobby", function()
	local api, game, e = start({ scope = "client", lobby = { my_id = "me", members = { "me", "stranger" }, data = {} } })
	local count = 0
	api.events.on("on_avatar_extract", function() count = count + 1 end)
	e:frames(31)
	E.eq(rawget(_G, "obsidian").session.cleared(), false)
	game.state.event_delegate:trigger("on_avatar_extract", "unit", "shuttle")
	E.eq(count, 1)
end)

test("a_guarded_function_waits_for_a_cleared_session", function()
	local api, _, e = start({ lobby = { my_id = "me", members = { "me", "stranger" }, data = {} } })
	e:frames(31)
	E.eq(rawget(_G, "obsidian").session.cleared(), false)
	local ok, why = api.player.heal()
	E.eq(ok, false)
	E.eq(why, "not_cleared")
	E.eq(type(api.catalog.stratagems()), "table")
end)

test("every_function_it_lists_as_free_exists", function()
	local _, _, e = start()
	E.eq(e:log():find("guard:", 1, true), nil, e:log())
end)

test("a_mod_that_was_switched_off_hears_nothing", function()
	local api, game, e = start()
	local count = 0
	api.events.on("on_avatar_extract", function() count = count + 1 end)
	e:frames(1)
	e:core().mods_by_id["obsidian.api"].off = true
	game.state.event_delegate:trigger("on_avatar_extract", "unit", "shuttle")
	E.eq(count, 0)
end)

test("a_callback_runs_as_the_mod_that_asked", function()
	local api, game, e = start()
	local who
	api.events.on("on_avatar_extract", function() who = rawget(_G, "obsidian").caller() end)
	e:core().current = nil
	e:frames(1)
	game.state.event_delegate:trigger("on_avatar_extract", "unit", "shuttle")
	E.eq(who, "obsidian.api")
end)

test("an_event_can_be_left_and_a_callback_can_leave_during_its_event", function()
	local api, game, e = start()
	local count = 0
	local function once()
		count = count + 1
		api.events.off("on_stratagem_activated", once)
	end
	api.events.on("on_stratagem_activated", once)
	e:frames(1)
	game.state.event_delegate:trigger("on_stratagem_activated", "peer", {}, "pos", "unit")
	game.state.event_delegate:trigger("on_stratagem_activated", "peer", {}, "pos", "unit")
	E.eq(count, 1)
end)

test("an_event_the_game_doesnt_have_is_refused", function()
	local api = start()
	local ok, why = api.events.on("on_nothing", function() end)
	E.eq(ok, false)
	E.eq(why, "unknown_event")
	E.eq(select(2, api.events.on("on_enemy_killed", "not a function")), "bad_type")
end)

test("damage_scales_by_who_takes_it_and_keeps_all_three_answers", function()
	local api, game, e = start()
	hooked(e)
	local calc = rawget(_G, "HealthComponent").calculate_damage
	E.eq(api.combat.scale({ players = 0.5, enemies = 2 }), true)
	local damage, zone, kills = calc(game.me, 10)
	E.eq(damage, 5)
	E.eq(zone, 1)
	E.eq(kills, false)
	E.eq((calc(game.enemies[1], 10)), 20)
	E.eq((calc(game.convoy, 10)), 10, "not a player, not an enemy")
	no_tampering(game)
end)

test("a_scaled_hit_says_truly_whether_it_kills", function()
	local api, game, e = start()
	hooked(e)
	local calc = rawget(_G, "HealthComponent").calculate_damage
	api.combat.scale({ enemies = 3 })
	E.eq(select(3, calc(game.enemies[1], 20)), true, "60 is past 30 hitpoints and 10 constitution")
	E.eq(select(3, calc(game.enemies[1], 5)), false)
end)

test("a_huge_scale_stops_just_past_dead", function()
	local api, game, e = start()
	hooked(e)
	api.combat.scale({ enemies = 100 })
	E.eq((rawget(_G, "HealthComponent").calculate_damage(game.enemies[1], 20000)), 20000, "the game's own answer stands")
	E.eq((rawget(_G, "HealthComponent").calculate_damage(game.enemies[1], 100)), 100 * 1 < 41 and 41 or 100)
	E.eq((rawget(_G, "HealthComponent").calculate_damage(game.enemies[1], 5)), 41, "hitpoints 30, constitution 10 below zero")
end)

test("shields_scale_too", function()
	local api, game, e = start()
	hooked(e)
	local calc = rawget(_G, "ShieldComponent").calculate_damage
	api.combat.scale({ enemies = 2 })
	local damage, broken = calc(game.enemies[1], 15)
	E.eq(damage, 30)
	E.eq(broken, true)
end)

test("a_scale_of_one_or_false_clears_a_side_and_bad_numbers_change_nothing", function()
	local api, game, e = start()
	hooked(e)
	api.combat.scale({ players = 2, enemies = 2 })
	E.eq(api.combat.scale({ players = 1 }), true)
	E.eq(api.effects.is_on("damage_to_players"), false)
	E.eq(api.effects.get("damage_to_enemies"), 2, "left out, left alone")
	E.eq(api.combat.scale({ enemies = false }), true)
	E.eq(api.effects.is_on("damage_to_enemies"), false)
	for _, bad in ipairs({ -1, 101, 0 / 0, "x" }) do
		local ok, why = api.combat.scale({ players = bad })
		E.eq(ok, false)
		E.eq(why, "out_of_range")
	end
end)

test("no_damage_at_all_is_a_scale_too", function()
	local api, game, e = start()
	hooked(e)
	api.combat.scale({ players = 0 })
	E.eq((rawget(_G, "HealthComponent").calculate_damage(game.me, 10)), 0)
end)

test("damage_factors_of_mods_multiply_and_leave_shields_and_enemies_alone", function()
	local api, game, e = start()
	hooked(e)
	local calc = rawget(_G, "HealthComponent").calculate_damage
	local function half(unit) return unit == game.me and 0.5 end
	E.eq(api.player.scale_damage(half), true)
	api.player.scale_damage(function() return 0.8 end)
	api.player.scale_damage(function() return "x" end)
	api.player.scale_damage(function() error("broken") end)
	E.eq((calc(game.me, 10)), 4)
	api.combat.scale({ players = 2 })
	E.eq((calc(game.me, 10)), 8, "with the scale for everyone")
	E.eq((calc(game.enemies[1], 10)), 10)
	api.player.unscale(half)
	E.eq((calc(game.me, 5)), 8)
	E.eq(select(2, api.player.scale_damage(1)), "bad_type")
	no_tampering(game)
end)

test("speed_factors_sit_on_top_of_any_speed_only_while_the_game_reads_it", function()
	local api, game, e = start()
	hooked(e)
	local mover = game.me.master.mover
	local move = function() rawget(_G, "MoverComponent").update_masters({}, {}, 0.016) return game.moved end
	E.eq(move(), nil, "nothing to say")
	local function fast() return 1.5 end
	api.player.scale_speed(fast)
	E.eq(move(), 1.5)
	E.eq(mover.velocity_scale, nil, "given back")
	mover.velocity_scale = 2
	E.eq(move(), 3, "on top of another mod's")
	E.eq(mover.velocity_scale, 2)
	api.player.unscale(fast)
	E.eq(move(), 2)
end)

test("the_session_gate_takes_the_scale_off", function()
	local lobby = { my_id = "me", members = { "me" }, data = {} }
	local api, game, e = start({ lobby = lobby })
	hooked(e)
	api.combat.scale({ enemies = 2 })
	lobby.members = { "me", "stranger" }
	e:frames(31)
	E.eq((rawget(_G, "HealthComponent").calculate_damage(game.enemies[1], 10)), 10)
end)

-- HealthComponent's two commands that work out a hit, as far as on_hit and on_fatal use them: each
-- asks calculate_damage first, then takes the health off, the master's count through the setter.
local function fake_hits(game)
	local H = rawget(_G, "HealthComponent")
	local function take(unit, data)
		local damage = H.calculate_damage(unit, data.power)
		local s = unit.slave.health
		s.hitpoints = s.hitpoints - damage
		if s.hitpoints_real then game.components.health:set_protected(s, "hitpoints_real", s.hitpoints_real - damage) end
	end
	H.command_master = function(_, unit, _, name, data) if name == "do_damage" then take(unit, data) end end
	H.filter_slave_command = function(_, unit, _, name, data) if name == "do_damage" then take(unit, data) end end
	return H
end

test("hits_scale_by_who_lands_them_and_only_while_the_hit_is_worked_out", function()
	local api, game, e = start()
	local H = fake_hits(game)
	local S = rawget(_G, "ShieldComponent")
	local shield
	S.command_master = function(_, unit, _, name, data) if name == "do_damage" then shield = S.calculate_damage(unit, data.power) end end
	hooked(e)
	local asked = {}
	local function more(owner, victim)
		asked[#asked + 1] = victim
		return owner == game.me and victim == game.enemies[1] and 1.5 or nil
	end
	E.eq(api.combat.scale_hits(more), true)
	api.combat.scale_hits(function() return 2 end)
	local s = game.enemies[1].slave.health
	local function hit(command, owner, unit)
		local before = unit.slave.health.hitpoints
		H[command]({}, unit, {}, "do_damage", { power = 2, owner_unit = owner })
		return before - unit.slave.health.hitpoints
	end
	E.eq(hit("command_master", game.me, game.enemies[1]), 6)
	E.eq(hit("filter_slave_command", game.me, game.enemies[1]), 6, "an enemy of another machine")
	E.eq(hit("command_master", game.enemies[2], game.enemies[1]), 4, "someone else's hit")
	E.eq(hit("command_master", nil, game.enemies[1]), 2, "a hit by nobody")
	S.command_master({}, game.enemies[1], {}, "do_damage", { power = 2, owner_unit = game.me })
	E.eq(shield, 6, "the shield too")
	E.eq((H.calculate_damage(game.enemies[1], 2)), 2, "outside a hit nobody lands it")
	api.combat.unscale_hits(more)
	E.eq(hit("command_master", game.me, game.enemies[1]), 4)
	E.eq(select(2, api.combat.scale_hits(1)), "bad_type")
end)

test("on_hit_hears_this_machines_hits_on_any_machines_enemies", function()
	local api, game, e = start()
	local H = fake_hits(game)
	hooked(e)
	local heard = {}
	E.eq(api.combat.on_hit(function(victim, hit) heard[#heard + 1] = { victim, hit.damage, hit.slot, hit.owner_unit } end), true)
	local mine, theirs = game.enemies[1], game.enemies[2]
	H:command_master(mine, nil, "do_damage", { power = 12, owner_unit = game.me, attacker_unit = game.weapon })
	H:filter_slave_command(theirs, nil, "do_damage", { power = 7, owner_unit = game.me, attacker_unit = game.weapon })
	H:command_master(mine, nil, "do_damage", { power = 3, owner_unit = game.me, attacker_unit = game.arm })
	E.eq(#heard, 3)
	E.eq(heard[1][1] == mine and heard[1][2] == 12 and heard[1][3] == "primary_weapon" and heard[1][4] == game.me, true)
	E.eq(heard[2][1] == theirs and heard[2][2] == 7, true, "an enemy another machine runs")
	E.eq(heard[3][3], nil, "not a weapon the player holds")
	-- Another player's hit, one that costs nothing, a heal and a sum asked for outside a hit.
	H:filter_slave_command(mine, nil, "do_damage", { power = 5, owner_unit = theirs, attacker_unit = game.weapon })
	H:command_master(mine, nil, "do_damage", { power = 0, owner_unit = game.me })
	H:command_master(mine, nil, "do_heal", 10)
	H.calculate_damage(mine, 4)
	E.eq(#heard, 3)
	E.eq(mine.slave.health.hitpoints, 30 - 12 - 3 - 5, "every hit still lands")
end)

test("on_hit_stops_with_off_hit_and_a_failing_listener_hurts_nothing", function()
	local api, game, e = start()
	local H = fake_hits(game)
	hooked(e)
	local count = 0
	local function fn() count = count + 1 end
	api.combat.on_hit(function() error("broken listener") end)
	api.combat.on_hit(fn)
	H:command_master(game.enemies[1], nil, "do_damage", { power = 5, owner_unit = game.me, attacker_unit = game.weapon })
	E.eq(count, 1, "the next listener still runs")
	E.eq(game.enemies[1].slave.health.hitpoints, 25)
	E.eq(api.combat.off_hit(fn), true)
	H:command_master(game.enemies[1], nil, "do_damage", { power = 5, owner_unit = game.me, attacker_unit = game.weapon })
	E.eq(count, 1)
	E.eq(api.combat.on_hit("not a function"), false)
end)

test("on_fatal_can_spare_a_player_once_per_hit_with_one_hitpoint", function()
	local api, game, e = start()
	local H = fake_hits(game)
	hooked(e)
	local asked, spare = {}, true
	api.combat.on_fatal(function(unit, damage) asked[#asked + 1] = damage return spare end)
	local health = game.me.slave.health
	H:command_master(game.me, nil, "do_damage", { power = 40, owner_unit = game.enemies[1] })
	E.eq(#asked, 0, "not a killing hit")
	H:command_master(game.me, nil, "do_damage", { power = 500, owner_unit = game.enemies[1] })
	E.eq(asked[1], 500)
	E.eq(health.hitpoints_real, 1, "60 left, cut to 59")
	-- A volley in one frame: hitpoints lags the master's own count, which is the one asked.
	health.hitpoints = 60
	H:command_master(game.me, nil, "do_damage", { power = 30, owner_unit = game.enemies[1] })
	E.eq(asked[2], 30, "1 left by the master's count")
	E.eq(health.hitpoints_real, 1)
	spare = false
	H:command_master(game.me, nil, "do_damage", { power = 30, owner_unit = game.enemies[1] })
	E.eq(health.hitpoints_real, -29, "not spared")
	-- Only a player of this machine, and only where this machine runs them.
	H:command_master(game.enemies[1], nil, "do_damage", { power = 500, owner_unit = game.me })
	H:filter_slave_command(game.me, nil, "do_damage", { power = 500, owner_unit = game.enemies[1] })
	E.eq(#asked, 3)
end)

test("a_client_mod_hears_hits_where_session_mods_are_off_and_nobody_is_spared_there", function()
	local lobby = { my_id = "me", members = { "me" }, data = {} }
	local api, game, e = start({ lobby = lobby })
	local H = fake_hits(game)
	hooked(e)
	local core = e:core()
	local own = core.current
	core.current = { id = "dev.hud", state = {}, mod = { options = {}, scope = "client" } }
	local heard = {}
	E.eq(api.combat.on_hit(function(_, hit) heard[#heard + 1] = hit end), true, "open to a client mod")
	core.current = own
	local asked = 0
	api.combat.on_fatal(function() asked = asked + 1 return true end)
	lobby.members = { "me", "stranger" }
	e:frames(31)
	H:command_master(game.enemies[1], nil, "do_damage", { power = 5, owner_unit = game.me, attacker_unit = game.weapon })
	E.eq(#heard, 1, "hearing a hit changes nothing")
	H:command_master(game.me, nil, "do_damage", { power = 500, owner_unit = game.enemies[1] })
	E.eq(asked, 0, "sparing a player changes the game")
end)

test("a_downed_player_spared_stays_as_they_were", function()
	local api, game, e = start()
	local H = fake_hits(game)
	hooked(e)
	api.combat.on_fatal(function() return true end)
	local health = game.me.slave.health
	health.constitution, health.hitpoints = -50, -10
	game.components.health:set_protected(health, "hitpoints_real", -10)
	H:command_master(game.me, nil, "do_damage", { power = 100, owner_unit = game.enemies[1] })
	E.eq(health.hitpoints_real, -10)
end)

local function drive(game, vehicle)
	game.me.master.character.current_seat_unit = vehicle or game.mech
end

test("vehicle_speed_uses_the_movers_multiplier_never_the_guarded_speed", function()
	local api, game, e = start()
	drive(game)
	api.effects.set("vehicle_speed", 2)
	e:frames(1)
	E.eq(game.mech.master.mover.velocity_scale, 2)
	api.effects.set("vehicle_speed", 3)
	E.eq(game.mech.master.mover.velocity_scale, 3, "a new value at once")
	api.effects.set("vehicle_speed", false)
	E.eq(game.mech.master.mover.velocity_scale, nil)
	no_tampering(game)
end)

test("vehicle_effects_let_go_of_a_vehicle_the_player_leaves", function()
	local api, game, e = start()
	drive(game)
	api.effects.set("vehicle_speed", 2)
	api.effects.set("vehicle_god", true)
	e:frames(1)
	E.eq(G.command(game, "health", "set_invincible").data, true)
	game.commands = {}
	game.me.master.character.current_seat_unit = nil
	e:frames(1)
	E.eq(game.mech.master.mover.velocity_scale, nil)
	E.eq(G.command(game, "health", "set_invincible").data, false)
	game.commands = {}
	drive(game, game.apc)
	e:frames(1)
	E.eq(game.apc.master.mover.velocity_scale, 2, "the next vehicle gets it")
	E.eq(G.command(game, "health", "set_invincible").unit, game.apc)
end)

test("vehicle_effects_wait_until_the_vehicle_is_this_players", function()
	local api, game, e = start()
	local mover = game.mech.master.mover
	game.mech.master.vehicle = nil
	game.mech.master.mover = nil
	game.mech.master.health = nil
	drive(game)
	api.effects.set("vehicle_god", true)
	api.effects.set("vehicle_speed", 2)
	e:frames(2)
	E.eq(#game.commands, 0, "a passenger, or a vehicle still migrating")
	E.eq(mover.velocity_scale, nil)
end)

test("a_walker_turns_quicker_with_a_smaller_blend_and_wheels_with_more_degrees", function()
	local api, game, e = start()
	drive(game)
	api.effects.set("vehicle_turn", 2)
	e:frames(1)
	E.eq(game.mech.master.vehicle.rotation_speed, 0.25)
	game.mech.master.vehicle.rotation_speed = 1
	e:frames(1)
	E.eq(game.mech.master.vehicle.rotation_speed, 1, "a state that stands still stays still")
	game.mech.master.vehicle.rotation_speed = 0.5
	drive(game, game.apc)
	e:frames(1)
	E.eq(game.apc.master.vehicle.rotation_speed, 110)
	api.effects.set("vehicle_turn", false)
	E.eq(game.apc.master.vehicle.rotation_speed, 55)
end)

test("vehicle_armor_reaches_both_copies_and_the_settings_bring_it_back", function()
	local api, game, e = start()
	drive(game, game.apc)
	api.effects.set("vehicle_armor", 5000)
	e:frames(1)
	E.eq(G.command(game, "health", "armor").data.armor_max, 5000)
	E.eq(game.slave_commands[1].data.armor_min, 5000, "the damage sums read the slave")
	game.commands, game.slave_commands = {}, {}
	api.effects.set("vehicle_armor", false)
	E.eq(G.command(game, "health", "armor").data.armor_min, 20)
	E.eq(game.slave_commands[1].data.armor_max, 2000)
	no_tampering(game)
end)

test("rockets_stay_full_by_the_games_own_refill", function()
	local api, game, e = start()
	drive(game)
	api.effects.set("vehicle_rockets", true)
	e:frames(1)
	E.eq(G.command(game, "exosuit_inventory", "set_full_ammo").unit, game.mech)
	game.commands = {}
	game.in_setter = true
	game.mech.master.exosuit_inventory.num_grenades = 8
	game.in_setter = false
	e:frames(1)
	E.eq(G.command(game, "exosuit_inventory", "set_full_ammo"), nil, "already full")
	no_tampering(game)
end)

test("a_vehicle_refill_reaches_guns_that_are_units_of_their_own", function()
	local api, game = start()
	drive(game)
	E.eq(api.gear.refill_vehicle(), true)
	local reached = false
	for _, c in ipairs(game.commands) do
		if c.unit == game.arm and c.command == "set_ammo" then reached = true end
	end
	E.eq(reached, true, "the arms of the second exosuit")
end)

test("the_vehicle_under_the_player_is_known_and_driving_needs_it_to_be_theirs", function()
	local api, game = start()
	E.eq(api.vehicles.current(), nil)
	E.eq(api.vehicles.driving(), false)
	drive(game)
	E.eq(api.vehicles.current(), game.mech)
	E.eq(api.vehicles.driving(), true)
	game.mech.master.vehicle = nil
	E.eq(api.vehicles.driving(), false, "still migrating, or a passenger")
end)

test("stratagems_can_be_listed_by_subtype_and_waves_by_faction", function()
	local api = start()
	E.eq(#api.catalog.by_subtype("turret"), 2)
	E.eq(api.catalog.by_subtype("mine")[1].unit_path, "gameobjects/minedrop_01")
	E.eq(#api.catalog.by_subtype("support"), 1, "the paid pack stays out")
	E.eq(#api.catalog.waves("bugs"), 2)
	E.eq(#api.catalog.waves(nil), 0, "a client has no mission faction")
end)

test("a_failed_timed_drop_doesnt_try_again_every_frame", function()
	local api, game, e = start()
	local tries = 0
	rawget(_G, "SpatialSpawnUtlity").generate_points_in_donut = function()
		tries = tries + 1
		error("no point found")
	end
	api.mission.mutator("orbital_support")
	for _ = 1, 1300 do e:frames(1) end
	E.eq(tries, 1, "one try in 20 s")
end)

test("the_vehicle_list_leaves_out_the_mannable_turret", function()
	local api = start()
	local list = api.catalog.vehicles()
	E.eq(#list, 1)
	E.eq(list[1].name, "stratagem_exosuit")
end)

test("vehicles_and_strikes_have_their_editor_families", function()
	local api, game = start()
	local families = table.concat(api.catalog.families_of(game.mech_settings), " ")
	E.has(families, "vehicle")
	E.has(families, "toughness")
	local lsm = rawget(_G, "LuaSettingsManager")
	E.has(table.concat(api.catalog.families_of(lsm:get_settings_by_unit_path("gameobjects/airstrike_01")), " "), "airstrike")
	E.has(table.concat(api.catalog.families_of(lsm:get_settings_by_unit_path("gameobjects/minedrop_01")), " "), "mine")
	E.has(table.concat(api.catalog.families_of(game.pack), " "), "backpack")
	E.lacks(table.concat(api.catalog.families_of(lsm:get_settings_by_unit_path("gameobjects/sentry")), " "), "firearm", "one damage row")
end)

test("the_edits_of_the_new_families_reach_their_tables", function()
	local api, game = start()
	E.eq(api.edits.set_unit("gameobjects/mech", "vehicle_info.move_speed", 8, { min = 0.5, max = 30 }), true)
	E.eq(game.mech_settings.vehicle_info.move_speed, 8)
	E.eq(select(2, api.edits.set_unit("gameobjects/mech", "vehicle_info.wanted_move_speed", 8, { new = true })), "protected")
end)

test("a_backpack_comes_from_the_catalog_with_its_own_uses", function()
	local api, game = start()
	E.eq(api.gear.give_backpack("equipment/pack"), true)
	local c = G.command(game, "inventory", "set_backpack")
	E.eq(c.data.backpack_path, "equipment/pack")
	E.eq(c.data.num_uses, 60)
	E.eq(c.data.upgrade_value, 0)
	game.commands = {}
	E.eq(api.gear.give_backpack("equipment/pack", 1), true)
	E.eq(G.command(game, "inventory", "set_backpack").data.num_uses, 90, "the upgrade's own number")
end)

test("drones_ride_outside_the_backpack_slot_with_only_the_drones_seen_and_go_with_their_player", function()
	local api, game, e = start()
	E.eq(select(2, api.gear.add_drone("equipment/pack")), "not_available", "a pack with no drones")
	game.pack.drone_station_info = { docking_node = "j_attach" }
	game.pack.pickup_info.child_unit_paths = { "equipment/drone" }
	E.eq(select(2, api.gear.add_drone("equipment/rifle")), "not_available")
	E.eq(select(2, api.gear.add_drone("equipment/pack_dlc")), "not_available", "paid")
	E.eq(select(2, api.gear.add_drone("equipment/pack", nil, 99)), "out_of_range")
	local st = api.game.state()
	local spawned, gone = {}, {}
	st.entity_spawner.spawn_entity = function(_, path, _, _, _, setup)
		local parts = path == "equipment/pack" and { equipment = {}, drone_station = {} } or {}
		local u = { alive = true, owned = true, master = parts, slave = parts }
		spawned[#spawned + 1] = { path = path, setup = setup, unit = u }
		return u
	end
	st.entity_spawner.despawn_entity = function(_, u) gone[#gone + 1] = u u.alive = false end
	local units = rawget(_G, "Unit")
	units.set_unit_visibility = function(u, on) u.visible = on end

	local dog = api.gear.add_drone("equipment/pack")
	E.eq(dog:alive(), true)
	local station = spawned[1].unit
	E.eq(spawned[1].setup.wielder_unit, game.me)
	E.eq(spawned[1].setup.upgrade_value, 0)
	E.eq(spawned[2].path, "equipment/drone")
	E.eq(spawned[2].setup.station_unit, station, "the drone flies around its station")
	E.eq(G.command(game, "equipment", "wielder").data, game.me, "the station rides on the player")
	E.eq(G.command(game, "equipment", "wield").unit, station)
	E.eq(G.command(game, "inventory", "set_backpack"), nil, "the backpack slot is left alone")

	-- Every game hides a station that isn't its player's backpack.
	local em = st.entity_manager
	local has, slaves = em.has_entities, em.get_slave_entities
	em.has_entities = function(self, name) return name == "equipment" or has(self, name) end
	em.get_slave_entities = function(self, name)
		if name == "equipment" then return { [station] = { state = { wielder = game.me } } } end
		return slaves(self, name)
	end
	e:frames(1)
	E.eq(station.visible, false)
	game.me.master.inventory.backpack = station
	e:frames(1)
	E.eq(station.visible, true, "seen again as the player's own pack")
	game.me.master.inventory.backpack = nil

	-- Docked in a vehicle, out again after.
	local seat = {}
	rawset(_G, "CharacterStateSeated", seat)
	station.master.drone_station.drone_unit = spawned[2].unit
	game.me.master.character.current_state = seat
	e:frames(1)
	E.eq(G.command(game, "drone_station", "set_force_dock").data, true)
	game.commands = {}
	game.me.master.character.current_state = nil
	e:frames(1)
	E.eq(G.command(game, "drone_station", "set_force_dock").data, false)

	game.me.master.health.is_dead = true
	e:frames(1)
	E.eq(gone[1], station, "the station goes, and its drones with it")
	E.eq(#gone, 1, "the game takes the drone away itself")
	E.eq(dog:alive(), false)
	E.eq(select(2, api.gear.add_drone("equipment/pack")), "no_avatar")
	em.has_entities, em.get_slave_entities = has, slaves
end)

test("a_perk_goes_on_top_of_the_main_one_and_comes_off", function()
	local api, game = start()
	game.perk_calls = {}
	rawget(_G, "PerkSettings").perk_extra = { setup_master = function() game.perk_calls[#game.perk_calls + 1] = "extra setup" end,
		remove_master = function() game.perk_calls[#game.perk_calls + 1] = "extra remove" end }
	rawget(_G, "PerkSettings").perk_each_frame = { update_master = function() end }
	E.eq(api.gear.add_perk("perk_extra"), true)
	E.eq(game.perk_calls[1], "extra setup")
	E.eq(game.me.master.inventory.perk, 1, "the main perk stays")
	E.eq(api.gear.extra_perks()[1], "perk_extra")
	E.eq(api.gear.add_perk("perk_extra"), true)
	E.eq(#game.perk_calls, 1, "already on: its setup runs once")
	E.eq(api.gear.add_perk("perk_cardio"), true)
	E.eq(#api.gear.extra_perks(), 1, "the main perk isn't added again")
	E.eq(select(2, api.gear.add_perk("perk_each_frame")), "not_available", "the game would run its frames for no one")
	E.eq(select(2, api.gear.add_perk("perk_lasersight")), "not_available")
	E.eq(select(2, api.gear.add_perk("perk_none")), "not_available")
	E.eq(api.gear.remove_extra_perk("perk_extra"), true)
	E.eq(game.perk_calls[2], "extra remove")
	E.eq(#api.gear.extra_perks(), 0)
	E.eq(api.gear.remove_extra_perk("perk_extra"), true)
	E.eq(#game.perk_calls, 2, "already off: nothing more to undo")
end)

test("a_path_outside_the_catalog_never_reaches_set_backpack", function()
	local api, game = start()
	local ok, why = api.gear.give_backpack("equipment/rifle")
	E.eq(ok, false, "the game would read pickup_info outside any pcall")
	E.eq(why, "not_available")
	E.eq(select(2, api.gear.give_backpack("equipment/pack_dlc")), "not_available", "paid")
	E.eq(select(2, api.gear.give_backpack("equipment/pack", 99)), "out_of_range")
	E.eq(#game.commands, 0)
end)

test("the_backpack_list_has_each_pack_once_and_no_paid_ones", function()
	local api = start()
	local list = api.catalog.backpacks()
	E.eq(#list, 1, "two in one crate")
	E.eq(list[1].name, "pickup_jumppack")
	E.eq(list[1].stratagem, "stratagem_jumppack")
end)

test("a_perk_can_be_taken_away", function()
	local api, game = start()
	E.eq(api.gear.remove_perk(), true)
	E.eq(game.me.master.inventory.perk, 0)
	E.eq(game.perk_calls[1], "cardio remove_master")
	E.eq(game.me.master.inventory.dirty, true)
end)

test("the_highest_upgrade_of_a_unit_stays_in_the_games_range", function()
	local api = start()
	E.eq(api.catalog.max_upgrade("equipment/rifle"), 1, "one bit")
	E.eq(api.catalog.max_upgrade("gameobjects/mech"), 0)
	E.eq(api.catalog.max_upgrade("equipment/nothing"), 0)
end)

test("a_called_stratagem_is_a_real_flare_at_the_players_level", function()
	local api, game = start()
	game.me.master.inventory.item_upgrades.stratagem_resupply = 2
	local pos = api.world.cursor()
	E.eq(api.stratagems.call("stratagem_resupply", pos, 15), true)
	E.eq(game.spawned[1], "gameobjects/flare_01")
	E.eq(game.spawn_pos.x, pos.x)
	E.eq(game.spawn_pos.y, pos.y)
	E.eq(game.spawn_setup.has_been_thrown, true)
	E.eq(game.spawn_setup.stratagem_id, 1)
	E.eq(game.spawn_setup.extra_activation_time, 15)
	E.eq(game.spawn_setup.owner_unit, game.me)
	E.eq(game.spawn_setup.upgrade_value, 2)
	local direction = G.command(game, "stratagem", "set_thrown_direction")
	E.eq(direction.unit, game.flare)
	E.eq(type(direction.data), "table", "a vector in a command has to be boxed")
	E.eq(game.pods, nil, "the flare calls the pod, not this")
	E.eq(api.stratagems.call("stratagem_resupply", { x = 3, y = 4 }, 15), true)
	E.eq(getmetatable(game.spawn_pos), G.vector, "a plain position reaches the game as a vector")
	E.eq(game.spawn_pos.z, 0)
	no_tampering(game)
end)

test("a_stratagem_can_be_called_for_another_player_on_this_machine", function()
	local api, game = start()
	local second = { alive = true, owned = true, master = { inventory = { item_upgrades = { stratagem_resupply = 3 } } }, slave = {} }
	E.eq(api.stratagems.call("stratagem_resupply", api.world.cursor(), 0, second), true)
	E.eq(game.spawn_setup.owner_unit, second, "their call-in, so their kills")
	E.eq(game.spawn_setup.upgrade_value, 3, "at their own level")
end)

test("reinforce_works_through_a_flare", function()
	local api, game = start()
	E.eq(api.stratagems.call("stratagem_reinforce", api.world.cursor()), true)
	E.eq(game.spawn_setup.stratagem_id, 4)
end)

test("a_call_is_checked", function()
	local api, game = start()
	E.eq(select(2, api.stratagems.call("stratagem_dlc", api.world.cursor())), "not_available")
	E.eq(select(2, api.stratagems.call("stratagem_resupply", nil)), "no_position")
	for _, bad in ipairs({ -1, 601, 0 / 0, "soon" }) do
		E.eq(select(2, api.stratagems.call("stratagem_resupply", api.world.cursor(), bad)), "out_of_range")
	end
	E.eq(#game.spawned, 0)
end)

test("a_call_and_a_spawn_need_a_mission", function()
	local api, game, e, ui = start()
	local pos = api.world.cursor()
	ui.state = "menu"
	E.eq(select(2, api.stratagems.call("stratagem_resupply", pos)), "not_in_mission", "the ship has a spawner too")
	E.eq(select(2, api.enemies.spawn_entity("gameobjects/supplycrate_ammunition", pos)), "not_in_mission")
	E.eq(#game.spawned, 0)
end)

test("a_crate_and_its_pickups_spawn_by_path_and_the_lists_leave_paid_ones_out", function()
	local api, game = start()
	local crates, pickups = {}, {}
	for _, item in ipairs(api.catalog.crates()) do crates[item.unit_path] = true end
	for _, item in ipairs(api.catalog.pickups()) do pickups[item.unit_path] = true end
	E.eq(crates["gameobjects/crate_pack"], true)
	E.eq(pickups["equipment/pack_pickup"], true)
	E.eq(crates["gameobjects/crate_pack_dlc"], nil, "paid")
	E.eq(pickups["equipment/pack_dlc_pickup"], nil, "paid")
	E.eq(api.enemies.spawn_entity("gameobjects/crate_pack", api.world.cursor()), true)
	E.eq(game.spawned[1], "gameobjects/crate_pack")
end)

test("jammers_answer_no_only_while_the_effect_is_on", function()
	local api, game, e = start()
	hooked(e)
	local area = rawget(_G, "StratagemsDisabledAreaComponent")
	E.eq(area.is_unit_inside_any_area(game.me, "manager"), true)
	api.effects.set("ignore_jammers", true)
	E.eq(area.is_unit_inside_any_area(game.me, "manager"), false)
	api.effects.set("ignore_jammers", false)
	E.eq(area.is_unit_inside_any_area(game.me, "manager"), true)
end)

test("a_status_travels_on_a_hit_of_no_power_from_any_peer", function()
	local api, game = start()
	local other = game.enemies[2]
	E.eq(api.enemies.apply_status(other, "flashbang_stun"), true)
	local c = game.commands[1]
	E.eq(c.unit, other, "a unit this peer doesn't own: add_status would fail on it")
	E.eq(c.interface, "damageable")
	E.eq(c.command, "do_damage")
	E.eq(c.data.power, 0)
	E.eq(c.data.hit_status_effects[1], "flashbang_stun")
	E.eq(c.data.owner_unit, game.me)
end)

test("a_status_is_checked", function()
	local api, game = start()
	E.eq(select(2, api.enemies.apply_status(game.enemies[1], "no_such_status")), "unknown_status")
	E.eq(select(2, api.enemies.apply_status(game.me, "flashbang_stun")), "no_enemy")
	game.enemies[1].slave.health.is_dead = true
	E.eq(select(2, api.enemies.apply_status(game.enemies[1], "flashbang_stun")), "no_enemy")
	E.eq(#game.commands, 0)
end)

test("a_stun_reaches_only_the_enemies_in_range", function()
	local api, game = start()
	E.eq(api.enemies.stun_near(20), true)
	E.eq(#game.commands, 1)
	E.eq(game.commands[1].unit, game.enemies[1])
end)

test("one_enemy_can_be_read_found_and_killed", function()
	local api, game = start()
	local near, distance = api.enemies.nearest()
	E.eq(near, game.enemies[1])
	E.eq(distance > 0 and distance < 3, true)
	E.eq((api.enemies.nearest({ x = 99, y = 0, z = 0 })), game.enemies[2])
	local info = api.enemies.info(near)
	E.eq(info.key, "bug_scout")
	E.eq(info.faction, "bugs")
	E.eq(info.hitpoints, 30)
	E.eq(info.owned, true)
	E.eq(api.enemies.info(game.me), nil)
	E.eq(api.enemies.kill(near), true)
	E.eq(G.command(game, "health", "set_hitpoints").data.owner_unit, game.me, "the player gets the kill")
	E.eq(select(2, api.enemies.kill(game.me)), "no_enemy")
end)

test("pressure_sets_the_managers_and_gives_their_numbers_back", function()
	local api, game = start()
	local em, pm = game.state.encounter_manager, game.state.patrol_manager
	E.eq(api.enemies.set_pressure({ cap = 24, difficulty = 15, patrols = 20, interval = 2 }), true)
	E.eq(em.max_num_enemies, 24)
	E.eq(em.mission_difficulty, 15)
	E.eq(pm.max_num_patrols, 20)
	E.eq(pm.patrol_spawn_interval, 2)
	E.eq(api.enemies.set_pressure({ difficulty = false, patrols = false, interval = false }), true)
	E.eq(em.mission_difficulty, 5)
	E.eq(pm.max_num_patrols, 6)
	E.eq(pm.patrol_spawn_interval, 8)
	E.eq(em.max_num_enemies, 24, "left out, left alone")
end)

test("pressure_is_the_hosts_and_a_bad_number_changes_nothing", function()
	local api, game = start({ host = false })
	E.eq(select(2, api.enemies.set_pressure({ cap = 24 })), "host_only")
	local api2 = api
	rawget(_G, "NetworkGlobal").lobby.is_host = function() return true end
	E.eq(select(2, api2.enemies.set_pressure({ cap = 33 })), "out_of_range", "32 at most until a live run says more")
	E.eq(select(2, api2.enemies.set_pressure({ difficulty = 5, interval = 0 / 0 })), "out_of_range")
	E.eq(game.state.encounter_manager.mission_difficulty, 5)
	E.eq(api2.effects.is_on("enemy_difficulty"), false)
end)

test("pressure_goes_away_with_the_session_and_comes_back", function()
	local lobby = { my_id = "me", members = { "me" }, data = {} }
	local api, game, e = start({ lobby = lobby })
	api.enemies.set_pressure({ difficulty = 15 })
	e:frames(2)
	lobby.members = { "me", "stranger" }
	e:frames(31)
	E.eq(game.state.encounter_manager.mission_difficulty, 5)
	lobby.members = { "me" }
	e:frames(32)
	E.eq(game.state.encounter_manager.mission_difficulty, 15)
end)

test("a_named_wave_spawns_each_of_its_groups", function()
	local api, game = start()
	E.eq(table.concat(api.enemies.waves(), ","), "bug_wave_scouts,bug_wave_strange")
	E.eq(api.enemies.force_wave("bug_wave_scouts", api.world.cursor()), true)
	E.eq(table.concat(game.spawned, ","), "2,2")
	E.eq(game.group_cost, 2)
end)

test("a_wave_needs_its_units_loaded_and_the_host", function()
	local api, game = start()
	E.eq(select(2, api.enemies.force_wave("bug_wave_strange")), "not_loaded")
	E.eq(select(2, api.enemies.force_wave("bug_wave_none")), "unknown_wave")
	E.eq(#game.spawned, 0)
	local api2 = start({ host = false })
	E.eq(select(2, api2.enemies.force_wave("bug_wave_scouts")), "host_only")
end)

test("the_objective_list_has_state_and_progress", function()
	local api = start()
	local list = api.mission.objectives()
	E.eq(#list, 2)
	E.eq(list[1].name, "objective_a")
	E.eq(list[1].state, "pending")
	E.eq(list[1].done, 1)
	E.eq(list[1].total, 3)
	E.eq(list[1].position.x, 9)
	E.eq(list[2].total, nil)
end)

test("the_objective_list_is_empty_off_a_mission", function()
	local api, game, e, ui = start()
	ui.state = "menu"
	E.eq(#api.mission.objectives(), 0)
end)

test("protected_objectives_cant_die_and_go_back_to_what_the_game_wants", function()
	local api, game, e = start()
	api.effects.set("protect_objectives", true)
	local units = {}
	for _, c in ipairs(game.commands) do
		if c.command == "set_invincible" then units[c.unit] = c.data end
	end
	E.eq(units[game.convoy], true)
	E.eq(units[game.escorted], true)
	game.commands = {}
	game.convoy.master.health.invincible = false
	for _ = 1, 70 do e:frames(1) end
	E.eq(G.command(game, "health", "set_invincible").unit, game.convoy, "the game turns it back off as a convoy starts")
	game.commands = {}
	game.masters.npc_escort[game.escorted].state.in_goal = true
	api.effects.set("protect_objectives", false)
	units = {}
	for _, c in ipairs(game.commands) do units[c.unit] = c.data end
	E.eq(units[game.convoy], false, "a running convoy is mortal")
	E.eq(units[game.escorted], true, "one who got there stays safe")
end)

test("a_mutator_waits_for_the_level_to_be_built", function()
	local api, game, e = start()
	local record = game.state.players[1].player_go
	local avatar = record.avatar_unit
	record.avatar_unit = nil
	E.eq(api.mission.mutator("super_boots"), true)
	e:frames(1)
	E.eq(game.state.generated_level.provinggrounds_params, nil, "level generation reads the field")
	record.avatar_unit = avatar
	e:frames(1)
	E.eq(game.state.generated_level.provinggrounds_params.sub_modifier, "super_boots")
	api.mission.mutator(nil)
	E.eq(game.state.generated_level.provinggrounds_params, nil)
	E.eq(api.effects.is_on("mutator"), false)
end)

test("a_real_proving_ground_keeps_its_own_modifier", function()
	local api, game, e = start()
	local own = { sub_modifier = "marksman", sub_challenge = "x" }
	game.state.generated_level.provinggrounds_params = own
	api.mission.mutator("super_boots")
	e:frames(1)
	E.eq(game.state.generated_level.provinggrounds_params, own)
	E.eq(own.sub_modifier, "marksman")
	api.mission.mutator(nil)
	E.eq(game.state.generated_level.provinggrounds_params, own)
end)

test("changing_mutator_drops_the_old_one", function()
	local api, game, e = start()
	api.mission.mutator("super_boots")
	e:frames(1)
	api.mission.mutator("orbital_support")
	e:frames(1)
	E.eq(game.state.generated_level.provinggrounds_params, nil, "a timer, not a field")
end)

test("the_timed_mutators_drop_real_flares_on_their_interval", function()
	local api, game, e = start()
	api.mission.mutator("orbital_bombardments")
	for _ = 1, 900 do e:frames(1) end
	E.eq(#game.spawned, 0, "not yet at 14 s")
	for _ = 1, 40 do e:frames(1) end
	E.eq(game.spawned[1], "gameobjects/flare_01")
	E.eq(game.spawn_setup.owner_unit, nil, "nobody's, as in the proving grounds")
	E.eq(game.spawn_setup.stratagem_id, 9, "the strike")
	E.eq(game.spawn_setup.extra_activation_time, 3, "a warning")
end)

test("a_mutator_the_study_left_out_is_refused", function()
	local api = start()
	E.eq(select(2, api.mission.mutator("emp")), "unknown_mutator")
	E.eq(select(2, api.mission.mutator("marksman")), "unknown_mutator")
end)

test("a_hint_shows_the_mods_words_through_the_games_own_formatter", function()
	local api, game, e = start({ hints = false })
	e:frames(1)
	E.eq(api.ui.hint("Hold the line: 100%", 3), true)
	local hint = rawget(_G, "HintSettings")[game.hint.name]
	E.eq(rawget(_G, "LocalizationManager"):string(hint.text), "Hold the line: 100%", "with hints turned off, and a % stays as written")
	E.eq(game.hint.seconds, 3)
end)

test("a_hint_goes_through_the_loaders_limit_on_what_a_mod_has_waiting", function()
	local api, game = start()
	game.state.hint_manager.queued_hints = {}
	local add = game.state.hint_manager.add_hint
	game.state.hint_manager.add_hint = function(self, name, ...)
		self.queued_hints[#self.queued_hints + 1] = { text = name }
		return add(self, name, ...)
	end
	for i = 1, 3 do E.eq(api.ui.hint("line " .. i), true) end
	E.eq(select(2, api.ui.hint("line 4")), "queue_full")
end)

test("on_an_older_loader_a_hint_uses_the_games_formatter", function()
	local api, game, e = start({ hints = false })
	e:core().capabilities.notify = nil
	E.eq(api.ui.hint("Hold the line: 100%", 3), true)
	E.eq(game.hint.text, "Hold the line: 100%", "and a % doesn't break the swap")
end)

test("a_menu_opens_by_name_for_the_main_player", function()
	local api, game = start()
	local shown = {}
	game.state.screens = { armory = {}, loadout = {} }
	game.state.active_screens = {}
	function game.state.show_menu(_, name, params) shown = { name = name, params = params } game.state.active_screens[1] = name end
	local popped = 0
	function game.state.pop_menu() popped = popped + 1 end
	E.eq(api.ui.open("armory"), true)
	E.eq(shown.name, "armory")
	E.eq(shown.params.user_pad_number ~= nil, true, "a menu reads who opened it")
	E.eq(select(2, api.ui.open("nothing")), "unknown")
	E.eq(select(2, api.ui.open("loadout", { seed = "x" })), "bad_type")
	E.eq(api.ui.open("loadout", { seed = 51000003 }), true)
	E.eq(game.state.mission_seed, 51000003, "the briefing and Loadout read it from the state")
	E.eq(table.concat(api.ui.menus(), " "), "armory loadout")
	E.eq(api.ui.close(), true)
	E.eq(popped, 1)
	game.state.active_screens = {}
	E.eq(select(2, api.ui.close()), "out_of_range")
	game.state.screens, game.state.show_menu, game.state.pop_menu, game.state.active_screens = nil, nil, nil, nil
	E.eq(select(2, api.ui.open("armory")), "not_on_ship")
end)

test("a_hint_name_shows_the_game_text", function()
	local api, game = start()
	E.eq(api.ui.hint("hint_alarm"), true)
	E.eq(game.hint.text, "text of hint_alarm")
	E.eq(game.hint.seconds, 7)
end)

test("a_hint_is_checked", function()
	local api, game, e, ui = start()
	E.eq(select(2, api.ui.hint("")), "bad_type")
	E.eq(select(2, api.ui.hint(5)), "bad_type")
	E.eq(select(2, api.ui.hint("words", 0)), "out_of_range")
	E.eq(select(2, api.ui.hint("words", "long")), "out_of_range", "the game compares it with a number in its update")
	game.state.hint_manager = nil
	E.eq(select(2, api.ui.hint("words")), "not_in_mission")
end)

test("a_ping_lands_in_the_maps_units_and_can_be_cleared", function()
	local api, game = start()
	local center = rawget(_G, "Vector3")(96, 96, 0)
	E.eq(api.ui.ping(center), true)
	local ping = game.record.player_go.map_ping
	E.eq(math.abs(ping[1]) < 0.001 and math.abs(ping[2]) < 0.001, true, "the middle of the level is the middle of the map")
	api.ui.ping(rawget(_G, "Vector3")(196, 96, 0))
	ping = game.record.player_go.map_ping
	local expected = 100 * math.cos(math.rad(45)) * 350 / (10 * 48) * 2
	E.eq(math.abs(ping[1] - expected) < 0.001, true, "turned 45 degrees and scaled to the map")
	api.ui.ping(nil)
	E.eq(game.record.player_go.map_ping[1], -1000)
end)

test("a_ping_stays_in_the_fields_range", function()
	local api, game = start()
	api.ui.ping(rawget(_G, "Vector3")(1000000, 96, 0))
	E.eq(game.record.player_go.map_ping[1] < 1000, true)
end)

test("a_ping_needs_a_mission", function()
	local api, game, e, ui = start()
	ui.state = "menu"
	E.eq(select(2, api.ui.ping(rawget(_G, "Vector3")(1, 1, 0))), "not_in_mission")
end)

test("the_player_list_reads_names_ping_and_host", function()
	local api, game = start()
	local other = { avatar_unit = game.enemies[2], name = "Friend" }
	function other:owned() return false end
	function other:owner() return "friend" end
	function other:exists() return true end
	function other:get(k) return self[k] end
	function other:has(k) return self[k] ~= nil end
	game.state.players[2] = { player_go = other, pad_number = 1 }
	rawget(_G, "NetworkGlobal").lobby.members = function() return { "me", "friend", "lost" } end
	local list = api.lobby.players()
	E.eq(#list, 3)
	E.eq(list[1].me, true)
	E.eq(list[1].host, true)
	E.eq(list[1].name, "Tester")
	E.eq(list[2].name, "Friend")
	E.eq(list[2].ping, 42)
	E.eq(list[2].host, false)
	E.eq(list[3].name, nil, "no mission record yet")
	E.eq(list[3].ping, nil, "the engine has no answer")
end)

test("the_player_list_works_with_no_lobby", function()
	local api = start()
	rawget(_G, "NetworkGlobal").lobby = nil
	local list = api.lobby.players()
	E.eq(#list, 1)
	E.eq(list[1].host, true)
end)

test("every_new_effect_has_a_way_off", function()
	local api = start()
	for _, id in ipairs({ "damage_to_players", "damage_to_enemies", "vehicle_speed", "vehicle_turn", "vehicle_armor", "vehicle_god", "vehicle_rockets",
		"ignore_jammers", "enemy_cap", "enemy_difficulty", "patrol_count", "patrol_interval", "protect_objectives", "mutator", "time_of_day" }) do
		E.eq(type(api.effects.defs[id].remove), "function", id)
	end
end)

test("nothing_new_writes_a_protected_key", function()
	local api, game, e = start()
	hooked(e)
	drive(game)
	for _, id in ipairs({ "vehicle_speed", "vehicle_turn", "vehicle_armor", "vehicle_god", "vehicle_rockets", "enemy_cap", "protect_objectives" }) do
		api.effects.set(id, 2)
	end
	for _ = 1, 70 do e:frames(1) end
	api.gear.give_perk("perk_lasersight")
	api.stratagems.call("stratagem_resupply", api.world.cursor())
	api.enemies.stun_near(200)
	api.effects.clear()
	e:frames(1)
	no_tampering(game)
end)

local function commands_of(game, name)
	local out = {}
	for _, c in ipairs(game.commands) do
		if c.command == name then out[#out + 1] = c end
	end
	return out
end

test("armor_reaches_both_copies_and_what_was_there_comes_back", function()
	local api, game = start()
	api.effects.set("armor", 200)
	E.eq(G.command(game, "health", "armor").data.armor_max, 200)
	E.eq(game.slave_commands[1].data.armor_min, 200, "the damage sums read the slave")
	game.commands, game.slave_commands = {}, {}
	api.effects.set("armor", false)
	E.eq(G.command(game, "health", "armor").data.armor_min, 15)
	E.eq(game.slave_commands[1].data.armor_max, 35)
	no_tampering(game)
end)

test("a_value_on_a_field_gives_back_what_a_perk_set", function()
	local api, game = start()
	game.me.master.character.throw_range_multiplier = 1.5
	api.effects.set("throw_range", 3)
	E.eq(G.command(game, "character", "set_throw_range_multiplier").data, 3)
	game.commands = {}
	api.effects.set("throw_range", false)
	E.eq(G.command(game, "character", "set_throw_range_multiplier").data, 1.5)
	game.commands = {}
	api.effects.set("sprint_speed", 12)
	api.effects.set("acceleration", 60)
	api.effects.set("deceleration", 60)
	E.eq(G.command(game, "character", "move_speed_sprint_max").data, 12)
	E.eq(G.command(game, "mover", "acceleration").data, 60)
	game.commands = {}
	api.effects.set("acceleration", false)
	E.eq(G.command(game, "mover", "acceleration").data, 20)
end)

test("the_switches_go_both_ways", function()
	local api, game = start()
	api.effects.set("ignore_slow", true)
	api.effects.set("no_screen_leash", true)
	E.eq(G.command(game, "mover", "ignore_slow").data, true)
	E.eq(G.command(game, "mover", "keep_inside_screen").data, false)
	game.commands = {}
	api.effects.set("ignore_slow", false)
	api.effects.set("no_screen_leash", false)
	E.eq(G.command(game, "mover", "ignore_slow").data, false)
	E.eq(G.command(game, "mover", "keep_inside_screen").data, true)
end)

test("a_hidden_model_stays_hidden_after_a_seat_shows_it", function()
	local api, game, e = start()
	api.effects.set("hide_model", true)
	E.eq(G.command(game, "customization", "set_visible").data, false)
	game.me.master.customization.visible = false
	e:frames(1)
	game.commands = {}
	e:frames(1)
	E.eq(G.command(game, "customization", "set_visible"), nil, "already hidden")
	game.me.master.customization.visible = true
	e:frames(1)
	E.eq(G.command(game, "customization", "set_visible").data, false)
	game.commands = {}
	api.effects.set("hide_model", false)
	E.eq(G.command(game, "customization", "set_visible").data, true)
end)

test("the_heavy_armor_look_waits_for_a_mission_where_its_model_is_loaded", function()
	local api, game, e = start()
	-- On the ship: the model isn't loaded, and spawning it takes the game down.
	E.eq(api.effects.set("heavy_armor_look", true), true)
	E.eq(G.command(game, "customization", "enable_heavy_armor"), nil)
	e:frames(1)
	E.eq(G.command(game, "customization", "enable_heavy_armor"), nil)
	-- The mission's body, with mission_common loaded.
	game.packages["resource_packages/mission_common"] = true
	game.state.players[1].player_go.avatar_unit = game.enemies[1]
	e:frames(1)
	game.state.players[1].player_go.avatar_unit = game.me
	e:frames(1)
	E.eq(G.command(game, "customization", "enable_heavy_armor") ~= nil, true)
end)

test("the_heavy_armor_look_leaves_the_perks_own_alone", function()
	local api, game = start()
	game.packages["resource_packages/mission_common"] = true
	api.effects.set("heavy_armor_look", true)
	E.eq(G.command(game, "customization", "enable_heavy_armor") ~= nil, true)
	game.commands = {}
	api.effects.set("heavy_armor_look", false)
	E.eq(G.command(game, "customization", "disable_heavy_armor") ~= nil, true)
	game.commands = {}
	game.me.master.customization.heavy_armor = 2
	api.effects.set("heavy_armor_look", true)
	api.effects.set("heavy_armor_look", false)
	E.eq(G.command(game, "customization", "disable_heavy_armor"), nil, "the perk gave it")
end)

test("the_outline_is_boxed_and_goes_back_to_the_players_color", function()
	local api, game = start()
	game.record.player_go.index = 1
	E.eq(api.player.set_outline(1, 2, 3), true)
	local c = G.command(game, "customization", "set_silhouette_color").data
	E.eq(c.y, 1, "boxed as the game's colors are")
	E.eq(c.w, 3)
	game.commands = {}
	E.eq(api.player.set_outline(nil), true)
	E.eq(G.command(game, "customization", "set_silhouette_color").data.y, 10)
	E.eq(select(2, api.player.set_outline(300, 0, 0)), "out_of_range")
	E.eq(select(2, api.player.set_outline(1, 2)), "out_of_range")
end)

test("a_status_comes_off_by_template_or_element_and_a_wrong_name_never_reaches_the_game", function()
	local api, game = start()
	E.eq(api.player.clear_status("heavy_burn"), true)
	E.eq(G.command(game, "status", "remove_status").data, "heavy_burn")
	E.eq(api.player.clear_status("fire"), true)
	E.eq(G.command(game, "status", "remove_statuses_by_element").data, "fire")
	game.commands = {}
	E.eq(select(2, api.player.clear_status("nothing")), "unknown_status", "the game indexes its table with it, outside any pcall")
	E.eq(#game.commands, 0)
end)

test("an_immunity_has_a_way_off_the_game_lacks", function()
	local api, game = start()
	E.eq(api.player.immune("fire"), true)
	E.eq(G.command(game, "status", "add_immunity_element").data, "fire")
	game.me.master.status.immunities_elements.fire = true
	E.eq(api.player.immune("fire", false), true)
	E.eq(game.me.master.status.immunities_elements.fire, nil)
	E.eq(api.player.immune("flashbang_stun"), true)
	E.eq(G.command(game, "status", "add_immunity_status").data, "flashbang_stun")
	E.eq(select(2, api.player.immune("nothing")), "unknown_status")
end)

test("the_small_player_actions_are_checked", function()
	local api, game = start()
	E.eq(api.player.knockdown(), true)
	E.eq(api.player.drop_carried(), true)
	E.eq(G.command(game, "character", "do_knockdown") ~= nil, true)
	E.eq(G.command(game, "character", "drop_carry") ~= nil, true)
	E.eq(api.player.heal_by(25), true)
	E.eq(G.command(game, "health", "do_heal").data, 25)
	E.eq(api.player.set_health(50), true)
	E.eq(G.command(game, "health", "set_hitpoints").data, 50)
	for _, bad in ipairs({ 0, -5, "x", 0 / 0 }) do
		E.eq(select(2, api.player.heal_by(bad)), "out_of_range")
		E.eq(select(2, api.player.set_health(bad)), "out_of_range")
	end
	no_tampering(game)
end)

test("near_lists_enemies_by_distance", function()
	local api, game = start()
	local list = api.enemies.near(500)
	E.eq(list[1], game.enemies[1])
	E.eq(list[2], game.enemies[2])
	E.eq(#api.enemies.near(20), 1)
	E.eq(api.enemies.near(5, { x = 100, y = 0, z = 0 })[1], game.enemies[2])
end)

test("a_chain_jumps_from_enemy_to_enemy_in_range", function()
	local api, game = start()
	local list = api.enemies.chain({ x = 0, y = 0, z = 0 }, 3, 5, 200)
	E.eq(#list, 2, "the first within 5 m, then on to the next")
	E.eq(list[1], game.enemies[1])
	E.eq(list[2], game.enemies[2])
	E.eq(#api.enemies.chain({ x = 0, y = 0, z = 0 }, 3, 5, 50), 1, "the second is 97 m on")
	E.eq(#api.enemies.chain({ x = 0, y = 0, z = 0 }, 1, 5, 200), 1, "no more than asked")
	E.eq(#api.enemies.chain({ x = 0, y = 0, z = 0 }, 3, 2, 200), 0, "none near the start")
	E.eq(#api.enemies.chain(nil, 3, 5, 5), 0)
end)

-- A World that records particles, with the variable ids the game would give.
local function particle_world(game)
	local log = { made = {}, set = {}, linked = {}, stopped = {} }
	rawset(_G, "World", {
		find_particles_variable = function(_, name, var) return name .. ":" .. var end,
		create_particles = function(world, name, pos)
			log.made[#log.made + 1] = { world = world, name = name, pos = pos }
			return #log.made
		end,
		set_particles_variable = function(_, id, var, v) log.set[#log.set + 1] = { id = id, var = var, v = v } end,
		link_particles = function(_, id, unit, node, pose, policy) log.linked[#log.linked + 1] = { id = id, unit = unit, node = node, policy = policy } end,
		stop_spawning_particles = function(_, id) log.stopped[#log.stopped + 1] = id end,
	})
	rawset(_G, "Matrix4x4", { identity = function() return "identity" end })
	local U = rawget(_G, "Unit")
	U.has_node = function(_, name) return name == "boss" end
	U.node = function(_, name) return name == "boss" and 7 or 0 end
	return log
end

test("an_arc_draws_a_bolt_between_each_pair_of_points", function()
	local api, game = start()
	local log = particle_world(game)
	E.eq(api.world.arc({ { x = 0, y = 0, z = 1 }, { x = 3, y = 0, z = 1 }, { x = 3, y = 4, z = 1 } }), true)
	E.eq(#log.made, 2, "one bolt for each jump")
	E.eq(log.made[1].name, "effects/generated/wep_arclightning")
	E.eq(log.made[1].world, "world")
	E.eq(log.set[2].var, "effects/generated/wep_arclightning:end")
	E.eq(log.set[2].v.x, 3)
	E.eq(log.set[3].v.x, 1, "the default thickness")
	E.eq(log.set[5].v.y, 4, "the second bolt ends at the third point")
	E.eq(api.world.arc({ { x = 0, y = 0 }, { x = 1, y = 1 } }, { effect = "tesla", size = 2 }), true)
	E.eq(log.made[3].name, "effects/generated/tesla_lightning")
	E.eq(select(2, api.world.arc({ { x = 0, y = 0 } })), "bad_value")
	E.eq(select(2, api.world.arc({ { x = 0, y = 0 }, { x = 0 / 0, y = 1 } })), "bad_type")
	E.eq(select(2, api.world.arc({ { x = 0, y = 0 }, { x = 1, y = 1 } }, { effect = "shock" })), "unknown_effect", "not a bolt")
	E.eq(select(2, api.world.arc({ { x = 0, y = 0 }, { x = 1, y = 1 } }, { size = 9 })), "out_of_range")
	E.eq(#log.made, 3)
end)

test("an_effect_follows_a_unit_until_taken_off", function()
	local api, game = start()
	local log = particle_world(game)
	local handle = api.world.attach_effect(game.me, "shock")
	E.eq(type(handle), "number")
	E.eq(log.made[1].name, "effects/generated/status_lightning_player")
	E.eq(log.linked[1].unit, game.me)
	E.eq(log.linked[1].node, 7, "on the body's centre")
	E.eq(log.linked[1].policy, "destroy", "gone with the unit")
	E.eq(select(2, api.world.attach_effect(game.me, "arc")), "unknown_effect", "bolts don't run")
	E.eq(select(2, api.world.attach_effect(game.me, "shock", "head")), "no_node")
	E.eq(api.world.detach_effect(handle), true)
	E.eq(log.stopped[1], 1)
	E.eq(select(2, api.world.detach_effect(handle)), "no_target")
	-- A unit that died took the effect with it: only forgotten.
	local second = api.world.attach_effect(game.me, "shock")
	game.me.alive = false
	E.eq(api.world.detach_effect(second), true)
	E.eq(#log.stopped, 1)
end)

test("effects_take_the_games_status_looks", function()
	local api, game = start()
	local log = particle_world(game)
	E.eq(type(api.world.attach_effect(game.me, "fire")), "number")
	E.eq(log.made[1].name, "effects/generated/status_fire")
	E.eq(type(api.world.attach_effect(game.me, "poison")), "number")
	E.eq(log.made[2].name, "effects/generated/status_poison")
	E.eq(type(api.world.attach_effect(game.me, "confuse")), "number")
	E.eq(type(api.world.attach_effect(game.me, "stun")), "number")
	E.eq(select(2, api.world.attach_effect(game.me, "lava")), "unknown_effect")
end)

-- A teammate's player in the game's list, played on the machine "friend", with the player object's index.
local function teammate(game, index)
	local other = game.enemies[2]
	local go = { avatar_unit = other, index = index }
	function go:owned() return false end
	function go:owner() return "friend" end
	function go:exists() return true end
	function go:get(k) return self[k] end
	function go:has(k) return self[k] ~= nil end
	game.state.players[#game.state.players + 1] = { player_go = go, pad_number = 1 }
	return other
end

local function lobby_of(friend_data)
	local lobby = rawget(_G, "NetworkGlobal").lobby
	local data = { me = {}, friend = friend_data or {} }
	lobby.members = function() return { "me", "friend" } end
	lobby.set_member_data = function(_, key, value) data.me[key] = value end
	lobby.member_data = function(_, peer, key) return (data[peer] or {})[key] end
	return data
end

local DAMAGE_KEY = "obsidian.api:player_damage"

test("damage_to_this_machines_player_lands_here", function()
	local api, game = start()
	game.commands = {}
	E.eq(api.player.damage(game.me, 15, { through_armor = true, owner = game.enemies[1] }), true)
	local hit = game.commands[1]
	E.eq(hit.unit, game.me)
	E.eq(hit.interface, "damageable")
	E.eq(hit.command, "do_damage")
	E.eq(hit.data.power, 15)
	E.eq(hit.data.armorignore, true)
	E.eq(hit.data.owner_unit, game.enemies[1], "from the enemy named")
	E.eq(select(2, api.player.damage(game.me, -1)), "out_of_range")
	E.eq(select(2, api.player.damage(game.me, 5, { statuses = { "nonsense" } })), "unknown_status")
	E.eq(select(2, api.player.damage(game.enemies[1], 5)), "no_target", "only players")
end)

test("damage_to_a_teammate_goes_to_their_machine", function()
	local api, game, e = start()
	local data = lobby_of()
	local other = teammate(game, 3)
	e:frames(1)
	E.eq(data.me[DAMAGE_KEY], "12345;", "a mission starts with an empty list")
	game.commands = {}
	E.eq(api.player.damage(other, 20, { through_armor = true, statuses = { "heavy_burn" } }), true)
	E.eq(#game.commands, 0, "nothing lands on this machine")
	E.eq(data.me[DAMAGE_KEY], "12345;1@3@20.0@a@heavy_burn", "the mission, the number, the player's index, the power, the flags and statuses")
	for i = 2, 6 do api.player.damage(other, i) end
	local count = select(2, data.me[DAMAGE_KEY]:gsub("@", "")) / 4
	E.eq(count, 4, "the last four kept")
end)

test("a_teammates_request_lands_on_this_machines_player_once", function()
	local api, game, e = start()
	local friend = {}
	lobby_of(friend)
	game.record.player_go.index = 2
	friend[DAMAGE_KEY] = "12345;4@2@30.0@@"
	game.commands = {}
	e:frames(10)
	E.eq(#game.commands, 0, "the first look only notes where the requests are")
	friend[DAMAGE_KEY] = "12345;4@2@30.0@@|5@2@12.5@a@heavy_burn|6@9@50.0@@"
	e:frames(10)
	E.eq(#game.commands, 1, "only the new one for this machine's player")
	local hit = game.commands[1]
	E.eq(hit.unit, game.me)
	E.eq(hit.data.power, 12.5)
	E.eq(hit.data.armorignore, true)
	E.eq(hit.data.hit_status_effects[1], "heavy_burn")
	e:frames(10)
	E.eq(#game.commands, 1, "landed once")
	friend[DAMAGE_KEY] = "999;7@2@30.0@@"
	e:frames(10)
	E.eq(#game.commands, 1, "another mission's requests never land")
end)

-- An item with an explosion of its own, and a manager that hits the player and an enemy as it goes off.
local function blasting(game)
	local lsm = rawget(_G, "LuaSettingsManager")
	local get = lsm.get_settings_by_unit_path
	lsm.get_settings_by_unit_path = function(self, p)
		if p == "equipment/wep_plasma_01" then return { explosive_info = { blast_power = 75, blast_radius = 2, center_power = 0, effect = "effects/generated/wep_plasma_explosion_01" } } end
		return get(self, p)
	end
	local seen = {}
	game.state.explosion_manager.do_explosion = function(_, unit, pos, info, attacker, owner)
		seen[#seen + 1] = { pos = pos, info = info, owner = owner }
		local aux = rawget(_G, "EntityAux")
		aux.queue_command_interface(game.me, "damageable", "do_damage", { power = info.blast_power })
		aux.queue_command_interface(game.enemies[1], "damageable", "do_damage", { power = info.blast_power })
	end
	return seen
end

local function damage_to(game, unit)
	local n = 0
	for _, c in ipairs(game.commands) do
		if c.unit == unit and c.command == "do_damage" then n = n + 1 end
	end
	return n
end

test("a_blast_goes_off_as_the_items_own_and_can_spare_helldivers", function()
	local api, game = start()
	local seen = blasting(game)
	E.eq(api.world.blast({ x = 1, y = 2, z = 0 }, "equipment/wep_plasma_01"), true)
	E.eq(seen[1].info.blast_power, 75)
	E.eq(seen[1].info.effect, "effects/generated/wep_plasma_explosion_01", "the item's own look")
	E.eq(seen[1].owner, game.me, "the player's")
	E.eq(damage_to(game, game.me), 1, "an explosion hurts players, as the game's do")
	E.eq(api.world.blast({ x = 1, y = 2, z = 0 }, "equipment/wep_plasma_01", { scale = 2, spare_players = true }), true)
	E.eq(seen[2].info.blast_power, 150)
	E.eq(damage_to(game, game.me), 1, "spared this time")
	E.eq(damage_to(game, game.enemies[1]), 2, "the enemy still takes both")
	E.eq(rawget(_G, "EntityAux").queue_command_interface ~= nil, true, "the command is back afterwards")
	E.eq(select(2, api.world.blast({ x = 0, y = 0 }, "characters/bug_scout/bug_scout")), "bad_value", "only items")
	E.eq(select(2, api.world.blast({ x = 0, y = 0 }, "equipment/rifle")), "no_explosion")
	E.eq(select(2, api.world.blast({ x = 0, y = 0 }, "equipment/wep_plasma_01", { scale = 50 })), "out_of_range")
end)

test("a_shot_lands_on_the_nearest_hit_and_can_pass_through_helldivers", function()
	local api, game = start()
	local seen = blasting(game)
	local v3 = rawget(_G, "Vector3")
	v3.length = v3.length or function(v) return math.sqrt(v.x * v.x + v.y * v.y + (v.z or 0) ^ 2) end
	local enemy = game.enemies[1]
	rawset(_G, "Actor", { unit = function(a) return a end })
	rawget(_G, "PhysicsWorld").immediate_raycast = function(_, from, dir, range, mode, _, filter)
		E.eq(mode, "all")
		E.eq(filter, "damage_ray")
		return { { v3(3, 0, 0), 3, nil, enemy }, { v3(1, 1, 0), 1.4, nil, game.me } }
	end
	local ok, landed, unit = api.world.shoot({ x = 0, y = 0, z = 0 }, { x = 10, y = 0, z = 0 }, { power = 120 })
	E.eq(ok, true)
	E.eq(unit, game.me, "the nearest, a player too without spare_players")
	E.eq(damage_to(game, game.me), 0, "power only ever reaches enemies")
	ok, landed, unit = api.world.shoot({ x = 0, y = 0, z = 0 }, { x = 10, y = 0, z = 0 }, { power = 120, spare_players = true, explosion = "equipment/wep_plasma_01" })
	E.eq(unit, enemy, "through the player")
	E.eq(landed.x, 3)
	E.eq(damage_to(game, enemy), 2, "the shot, then the plasma's blast")
	E.eq(damage_to(game, game.me), 0, "and the blast spared the player")
	E.eq(seen[1].pos ~= nil, true)
	rawget(_G, "PhysicsWorld").immediate_raycast = function() return {} end
	E.eq(select(2, api.world.shoot({ x = 0, y = 0 }, { x = 5, y = 0 })), "no_target")
	E.eq(select(2, api.world.shoot({ x = 0, y = 0 }, { x = 5, y = 0 }, { range = 500 })), "out_of_range")
end)

-- A spawner that answers a missile with the homing and explosive components, this machine's, as the game's does.
local function launching(game)
	local lsm = rawget(_G, "LuaSettingsManager")
	local get = lsm.get_settings_by_unit_path
	lsm.get_settings_by_unit_path = function(self, p)
		if p == "gameobjects/gameobject_airsupport_missile" then return { homing_info = { start_velocity = 15, start_velocity_random_amount = 0 } } end
		return get(self, p)
	end
	rawget(_G, "Quaternion").look = function(dir, up) return { look = dir, up = up } end
	local fired = {}
	game.state.entity_spawner.spawn_entity = function(_, path, pos, rotation, _, setup)
		local missile = { alive = true, owned = true, master = { homing = {}, explosive = {} }, slave = {}, pos = pos }
		fired[#fired + 1] = { path = path, pos = pos, rotation = rotation, setup = setup, unit = missile }
		return missile
	end
	return fired
end

local function commands_on(game, unit)
	local out = {}
	for _, c in ipairs(game.commands) do
		if c.unit == unit then out[#out + 1] = c end
	end
	return out
end

test("a_projectile_flies_as_the_games_own_missile_with_the_thrower_as_owner", function()
	local api, game = start()
	local fired = launching(game)
	local friend = { alive = true, master = {}, slave = {} }
	local unit = api.world.projectile("air_support_missile", { x = 1, y = 2, z = 30 }, { direction = { x = 0, y = 0, z = -2 }, speed = 20, owner = friend })
	E.eq(unit, fired[1].unit, "answers the missile")
	E.eq(fired[1].path, "gameobjects/gameobject_airsupport_missile")
	E.eq(fired[1].pos.z, 30, "a real vector at the start")
	E.eq(fired[1].setup.owner_unit, friend, "the kills count for the owner given")
	E.eq(fired[1].rotation.look.z, 1, "faces against the flight, as the launchers do")
	E.eq(fired[1].rotation.up.y, 1, "straight down has the world's forward for up")
	local sent = commands_on(game, unit)
	E.eq(#sent, 2, "two commands, both ones the components know")
	E.eq(sent[1].component .. " " .. sent[1].command, "homing set_velocity")
	E.eq(sent[1].data.z, -20, "the direction, made a unit long, times the speed")
	E.eq(sent[1].data.x, 0)
	E.eq(sent[2].component .. " " .. sent[2].command, "explosive arm")
	-- Left out: straight down at the missile's own launch speed, as this player's.
	unit = api.world.projectile("air_support_missile", { x = 0, y = 0, z = 25 })
	E.eq(fired[2].setup.owner_unit, game.me, "this player's by default")
	E.eq(commands_on(game, unit)[1].data.z, -15, "the settings' start speed")
	-- false, or a unit that's gone, is nobody's.
	api.world.projectile("air_support_missile", { x = 0, y = 0, z = 25 }, { owner = false })
	E.eq(fired[3].setup.owner_unit, nil, "nobody's")
	api.world.projectile("air_support_missile", { x = 0, y = 0, z = 25 }, { owner = { alive = false } })
	E.eq(fired[4].setup.owner_unit, nil, "a dead thrower's is nobody's")
	-- A sideways direction keeps the usual up.
	api.world.projectile("launcher_missile", { x = 0, y = 0, z = 1 }, { direction = { x = 1, y = 0, z = 0 } })
	E.eq(fired[5].path, "gameobjects/gameobject_homing_missile_01")
	E.eq(fired[5].rotation.up.z, 1)
	E.eq(type(api.world.PROJECTILES), "table", "the list is there for mods to read")
end)

test("a_projectile_can_be_handed_a_target_only_if_the_target_is_alive", function()
	local api, game = start()
	launching(game)
	local enemy = { alive = true, master = { health = {} }, slave = { health = { is_dead = false } } }
	local unit = api.world.projectile("air_support_missile", { x = 0, y = 0, z = 25 }, { target = enemy })
	local sent = commands_on(game, unit)
	E.eq(#sent, 3, "velocity, target, arm")
	E.eq(sent[2].component .. " " .. sent[2].command, "homing set_target_unit")
	E.eq(sent[2].data, enemy)
	-- Gone, dead, or without health: the missile looks for one itself.
	for _, bad in ipairs({ { alive = false, master = {}, slave = {} }, { alive = true, master = { health = {} }, slave = { health = { is_dead = true } } }, { alive = true, master = {}, slave = {} } }) do
		unit = api.world.projectile("air_support_missile", { x = 0, y = 0, z = 25 }, { target = bad })
		E.eq(#commands_on(game, unit), 2, "no target command")
	end
end)

test("a_projectile_refuses_what_could_stop_the_game", function()
	local api, game = start()
	local fired = launching(game)
	E.eq(select(2, api.world.projectile("gameobjects/gameobject_airsupport_missile", { x = 0, y = 0, z = 0 })), "bad_value", "names, not any path")
	E.eq(select(2, api.world.projectile("nuke", { x = 0, y = 0, z = 0 })), "bad_value")
	E.eq(select(2, api.world.projectile(5, { x = 0, y = 0, z = 0 })), "bad_type")
	E.eq(select(2, api.world.projectile("air_support_missile", nil)), "bad_type")
	E.eq(select(2, api.world.projectile("air_support_missile", { x = 0, y = 0 }, { direction = { x = 0, y = 0, z = 0 } })), "bad_value", "no direction")
	E.eq(select(2, api.world.projectile("air_support_missile", { x = 0, y = 0 }, { direction = { x = 0 / 0, y = 0, z = 1 } })), "bad_type")
	E.eq(select(2, api.world.projectile("air_support_missile", { x = 0, y = 0 }, { speed = 0 })), "out_of_range")
	E.eq(select(2, api.world.projectile("air_support_missile", { x = 0, y = 0 }, { speed = 500 })), "out_of_range")
	E.eq(#fired, 0, "nothing spawned")
	-- A spawn that gives nothing back sends no command.
	game.state.entity_spawner.spawn_entity = function() return nil end
	E.eq(select(2, api.world.projectile("air_support_missile", { x = 0, y = 0, z = 0 })), "not_available")
	-- A unit without the components gets no command for them.
	local bare = { alive = true, owned = true, master = {}, slave = {} }
	game.state.entity_spawner.spawn_entity = function() return bare end
	E.eq(api.world.projectile("air_support_missile", { x = 0, y = 0, z = 0 }), bare)
	E.eq(#commands_on(game, bare), 0)
	game.state.entity_spawner = nil
	E.eq(select(2, api.world.projectile("air_support_missile", { x = 0, y = 0, z = 0 })), "not_in_mission")
end)

test("a_projectile_needs_a_session_mod_and_a_cleared_lobby", function()
	local client = start({ scope = "client" })
	local ok, why = client.world.projectile("air_support_missile", { x = 0, y = 0, z = 25 })
	E.eq(ok, false)
	E.eq(why, "needs_session")
	local api, game, e = start({ lobby = { my_id = "me", members = { "me", "stranger" }, data = {} } })
	local fired = launching(game)
	e:frames(31)
	ok, why = api.world.projectile("air_support_missile", { x = 0, y = 0, z = 25 })
	E.eq(why, "not_cleared")
	E.eq(#fired, 0)
end)

test("a_hit_from_a_mod_goes_as_a_weapons_does", function()
	local api, game = start()
	local other = game.enemies[2]
	E.eq(api.enemies.damage(other, 500, { "flashbang_stun" }), true)
	local c = game.commands[1]
	E.eq(c.unit, other, "any enemy, from any peer")
	E.eq(c.interface, "damageable")
	E.eq(c.data.power, 500)
	E.eq(c.data.owner_unit, game.me)
	E.eq(c.data.hit_status_effects[1], "flashbang_stun")
	game.commands = {}
	E.eq(api.enemies.damage(other, 10), true)
	E.eq(game.commands[1].data.hit_status_effects, nil)
	game.commands = {}
	E.eq(select(2, api.enemies.damage(other, -1)), "out_of_range")
	E.eq(select(2, api.enemies.damage(other, 1, { "nope" })), "unknown_status")
	E.eq(select(2, api.enemies.damage(game.me, 1)), "no_enemy")
	E.eq(#game.commands, 0)
end)

test("hitpoints_of_one_enemy_go_through_its_owner", function()
	local api, game = start()
	E.eq(api.enemies.set_hitpoints(game.enemies[1], 5), true)
	E.eq(G.command(game, "health", "set_hitpoints").data, 5)
	E.eq(api.enemies.set_hitpoints(game.enemies[2], 7), true)
	local rpc = game.rpc[1]
	E.eq(rpc[2], "rpc_set_hitpoints_request")
	E.eq(rpc[6], 7)
	E.eq(select(2, api.enemies.set_hitpoints(game.enemies[1], 0)), "out_of_range")
	no_tampering(game)
end)

test("one_enemy_can_be_despawned", function()
	local api, game = start()
	E.eq(api.enemies.despawn(game.enemies[1]), true)
	E.eq(G.command(game, "enemy", "remove_from_group") ~= nil, true)
	E.eq(api.enemies.despawn(game.enemies[2]), true)
	E.eq(game.rpc[1][2], "rpc_despawn_enemy_unit")
	E.eq(select(2, api.enemies.despawn(game.me)), "no_enemy")
end)

test("a_faction_loads_for_a_solo_player_and_goes_at_the_end_of_the_mission", function()
	local api, game, e, ui = start()
	E.eq(api.enemies.load_faction("cyborgs"), true)
	E.eq(game.packages["resource_packages/race_cyborgs"], true)
	E.eq(game.flushed, true, "ready at once, for a spawn on the next line")
	e:frames(5)
	E.eq(game.packages["resource_packages/race_cyborgs"], true, "kept through the mission")
	ui.state = "mission_end"
	e:frames(1)
	E.eq(game.packages["resource_packages/race_cyborgs"], nil, "the game wouldn't release it")
	E.eq(game.packages["resource_packages/race_bugs"], true, "and its own is its own")
end)

test("loading_a_faction_the_game_already_has_takes_nothing_away_later", function()
	local api, game, e, ui = start()
	E.eq(api.enemies.load_faction("bugs"), true)
	ui.state = "mission_end"
	e:frames(1)
	E.eq(game.packages["resource_packages/race_bugs"], true)
end)

test("a_faction_needs_a_lone_player_a_mission_and_a_real_name", function()
	local lobby = { my_id = "me", members = { "me", "friend" }, data = {} }
	local api, game = start({ lobby = lobby })
	E.eq(select(2, api.enemies.load_faction("cyborgs")), "alone_only", "every peer would need the package")
	lobby.members = { "me" }
	E.eq(select(2, api.enemies.load_faction("robots")), "unknown_faction")
	E.eq(game.packages["resource_packages/race_cyborgs"], nil)
	local api2, game2, e2, ui2 = start()
	ui2.state = "menu"
	E.eq(select(2, api2.enemies.load_faction("cyborgs")), "not_in_mission")
end)

test("the_field_of_view_is_checked_and_comes_back", function()
	local api = start()
	local cam = rawget(_G, "CameraManager")
	E.eq(api.world.camera.fov(90), true)
	E.eq(math.abs(cam.fov - math.rad(90)) < 0.001, true)
	E.eq(api.world.camera.fov(nil), true)
	E.eq(math.abs(cam.fov - math.rad(60)) < 0.001, true)
	for _, bad in ipairs({ 5, 121, 0 / 0, "wide" }) do E.eq(select(2, api.world.camera.fov(bad)), "out_of_range") end
end)

test("the_spin_goes_back_to_what_a_mission_starts_with", function()
	local api, game = start()
	api.world.camera.spin(30)
	E.eq(game.camera[4], 30)
	api.world.camera.spin(nil)
	E.eq(game.camera[4], -45)
end)

test("the_spin_leaves_the_ship_alone", function()
	local api, game, e, ui = start()
	ui.state = "menu"
	game.camera = nil
	api.world.camera.spin(30)
	E.eq(game.camera, nil)
end)

local function teammate(game)
	local go = { avatar_unit = game.enemies[2], name = "Friend" }
	function go:owned() return false end
	function go:owner() return "friend" end
	function go:exists() return true end
	function go:get(k) return self[k] end
	function go:has(k) return self[k] ~= nil end
	game.state.players[2] = { player_go = go, pad_number = 1 }
	return game.enemies[2]
end

test("spectating_swaps_the_cameras_target_and_holds_past_a_respawn", function()
	local api, game, e = start()
	local cam = rawget(_G, "CameraManager")
	cam.targets[game.me] = {}
	local friend = teammate(game)
	E.eq(api.world.camera.spectate(friend), true)
	E.eq(cam.targets[friend] ~= nil, true)
	E.eq(cam.targets[game.me], nil)
	cam.targets[game.me] = {}
	e:frames(1)
	E.eq(cam.targets[game.me], nil, "the game adds a new avatar back")
	E.eq(api.world.camera.spectate(nil), true)
	E.eq(cam.targets[friend], nil)
	E.eq(cam.targets[game.me] ~= nil, true)
end)

test("only_a_players_avatar_can_be_spectated", function()
	local api, game = start()
	E.eq(select(2, api.world.camera.spectate(game.enemies[1])), "no_avatar")
end)

test("a_spectated_player_who_is_gone_gives_the_camera_back", function()
	local api, game, e = start()
	local cam = rawget(_G, "CameraManager")
	local friend = teammate(game)
	api.world.camera.spectate(friend)
	friend.alive = false
	cam.targets = {}
	e:frames(1)
	E.eq(cam.targets[game.me] ~= nil, true)
end)

test("photo_mode_freezes_the_camera_and_clears_the_screen", function()
	local api, game = start()
	local cam = rawget(_G, "CameraManager")
	E.eq(api.world.camera.photo(true), true)
	E.eq(cam.state, "fully_static")
	E.eq(api.effects.is_on("hide_hud"), true)
	E.eq(game.state.hint_manager.active, false)
	E.eq(game.state.mission_manager.display_objectives, false)
	E.eq(api.world.camera.place({ x = 1, y = 2 }, "that way"), true)
	E.eq(cam.at.x, 1)
	E.eq(select(2, api.world.camera.place("here")), "bad_type")
	E.eq(api.world.camera.photo(false), true)
	E.eq(cam.state, "follow")
	E.eq(api.effects.is_on("hide_hud"), false)
	E.eq(game.state.hint_manager.active, true)
	E.eq(game.state.mission_manager.display_objectives, true)
	E.eq(select(2, api.world.camera.place("here")), "not_photo_mode")
end)

test("photo_mode_leaves_a_hidden_hud_hidden", function()
	local api = start()
	api.effects.set("hide_hud", true)
	api.world.camera.photo(true)
	api.world.camera.photo(false)
	E.eq(api.effects.is_on("hide_hud"), true)
end)

test("photo_mode_needs_a_mission_or_the_ship", function()
	local api, game, e, ui = start()
	ui.state = "main_menu"
	E.eq(select(2, api.world.camera.photo(true)), "not_in_mission")
end)

test("a_shading_value_goes_on_by_name_and_kind_and_comes_off", function()
	local api, game = start()
	E.eq(api.world.shading("fog_color", "vector3", { 0.5, 0.4, 0.3 }), true)
	E.eq(game.shadings.fog_color.kind, "vector3")
	E.eq(game.shadings.fog_color.value[3], 0.3)
	E.eq(api.world.shading("exposure", "scalar", 2), true)
	E.eq(game.shadings.exposure.value, 2)
	E.eq(api.world.shading("fog_color", "vector3"), true)
	E.eq(game.shadings.fog_color, nil)
end)

test("a_shading_value_comes_back_in_a_new_mission", function()
	local api, game, e = start()
	api.world.shading("sun_color", "vector3", { 8, 1, 1 })
	game.shadings = nil
	game.state.players[1].player_go.avatar_unit = game.enemies[1]
	e:frames(1)
	E.eq(game.shadings.sun_color.value[1], 8)
end)

test("the_engine_gets_no_shading_name_or_value_it_wouldnt_take", function()
	local api, game = start()
	E.eq(select(2, api.world.shading("made_up", "scalar", 1)), "unknown_shading")
	E.eq(select(2, api.world.shading("fog_color", "scalar", 1)), "bad_type", "the viewport would hand it over as the wrong type")
	E.eq(select(2, api.world.shading("fog_color", "vector3", { 1, 2 })), "bad_value", "a list of 2 fails an assert in the frame")
	E.eq(select(2, api.world.shading("fog_color", "vector3", { 1, 2, 0 / 0 })), "bad_value")
	E.eq(select(2, api.world.shading("exposure", "scalar", 1 / 0)), "bad_value")
	E.eq(game.shadings, nil)
end)

test("lightning_needs_a_forest_that_has_it", function()
	local api, game = start()
	E.eq(select(2, api.world.flash()), "wrong_environment", "a desert")
	game.state.generated_level.environment_name = "forest"
	E.eq(api.world.flash(), true)
	E.eq(game.flash.shading_environment, "lightning")
	E.eq(game.flash.target_value, 1)
	E.eq(type(game.flash.fade_out_time), "number", "the game ignores an event without its three times")
	game.state.generated_level.enemy = "illuminates"
	E.eq(select(2, api.world.flash()), "wrong_environment", "their forest has no such setting")
	game.state.generated_level.enemy = "bugs"
	E.eq(select(2, api.world.flash(0)), "out_of_range")
end)

test("a_bus_volume_holds_against_the_mix_states_and_comes_back", function()
	local api, game, e = start()
	E.eq(api.audio.bus("combat_enemy", -30), true)
	e:frames(1)
	E.eq(game.buses.combat_enemy, -30)
	game.buses.combat_enemy = -4
	e:frames(1)
	E.eq(game.buses.combat_enemy, -30, "a state blend wrote it")
	E.eq(api.audio.bus("combat_enemy", false), true)
	E.eq(game.buses.combat_enemy, -4, "what the mix wants")
end)

test("a_master_bus_comes_back_through_the_options", function()
	local api, game, e = start()
	api.audio.bus("sfx_master", -60)
	e:frames(1)
	E.eq(api.audio.bus("sfx_master", nil), true)
	E.eq(game.volumes_set, 1)
end)

test("zero_is_a_volume_not_off", function()
	local api, game, e = start()
	api.audio.bus("vo", 0)
	e:frames(1)
	E.eq(game.buses.vo, 0)
	E.eq(api.effects.is_on("bus_vo"), true)
end)

test("a_bus_is_checked", function()
	local api, game = start()
	E.eq(select(2, api.audio.bus("nothing", 0)), "unknown_bus")
	E.eq(select(2, api.audio.bus("master", 0)), "unknown_bus", "it has no value to give back")
	E.eq(select(2, api.audio.bus("vo", 50)), "out_of_range")
	E.eq(select(2, api.audio.bus("vo", 0 / 0)), "out_of_range")
end)

test("a_sound_plays_only_if_the_game_has_it", function()
	local api, game = start()
	E.eq(api.audio.play("ui_select"), true)
	E.eq(game.played[1].name, "ui_select")
	E.eq(game.played[1].pos, nil)
	E.eq(api.audio.play("ui_select", { x = 3, y = 0 }), true)
	E.eq(game.played[2].pos.x, 3)
	E.eq(select(2, api.audio.play("ui_select", "there")), "bad_type")
	E.eq(select(2, api.audio.play("made_up")), "unknown_event")
	E.eq(select(2, api.audio.play(5)), "unknown_event")
	E.eq(#game.played, 2)
end)

test("a_sting_goes_through_the_games_cooldown", function()
	local api, game = start()
	E.eq(api.audio.stinger("music_objective_found"), true)
	E.eq(game.stinger, "music_objective_found")
	E.eq(select(2, api.audio.stinger("made_up")), "unknown_event")
	game.state.audio_state_machine = nil
	E.eq(select(2, api.audio.stinger("music_objective_found")), "not_in_mission")
end)

test("the_session_gate_takes_the_view_and_the_sound_off_and_gives_them_back", function()
	local lobby = { my_id = "me", members = { "me" }, data = {} }
	local api, game, e = start({ lobby = lobby })
	api.world.camera.fov(100)
	api.audio.bus("combat_enemy", -30)
	api.world.shading("exposure", "scalar", 2)
	e:frames(31)
	lobby.members = { "me", "stranger" }
	e:frames(31)
	local cam = rawget(_G, "CameraManager")
	E.eq(math.abs(cam.fov - math.rad(60)) < 0.001, true)
	E.eq(game.buses.combat_enemy, -4)
	E.eq(game.shadings.exposure, nil)
	lobby.members = { "me" }
	e:frames(33)
	E.eq(math.abs(cam.fov - math.rad(100)) < 0.001, true)
	E.eq(game.shadings.exposure.value, 2)
end)

local function on_ship(ui, game)
	ui.state = "menu"
	game.state.active_screens = {}
end

test("a_loadout_goes_in_the_save_and_the_first_preset", function()
	local api, game, e, ui = start()
	on_ship(ui, game)
	E.eq(api.progress.set_loadout({ primary_weapon = "weapon_other", stratagems = { [1] = "s1", [4] = "s4" } }), true)
	local l = game.save.user.loadout
	E.eq(l.primary_weapon, "weapon_other")
	E.eq(l.perk, "perk_cardio", "left out, left alone")
	E.eq(l.stratagems[5], "s1", "after the four fixed slots")
	E.eq(l.stratagems[8], "s4")
	E.eq(l.stratagems[1], "a")
	E.eq(game.save.user.loadouts[1].primary_weapon, "weapon_other", "the Loadout screen starts from it")
	E.eq(game.save.user.loadouts[2].perk, "other")
	E.eq(game.saved, 1, "written out")
	E.eq(api.progress.loadout().primary_weapon, "weapon_other")
end)

test("a_paid_item_doesnt_get_into_a_loadout", function()
	local api, game, e, ui = start()
	on_ship(ui, game)
	E.eq(api.progress.set_loadout({ primary_weapon = "weapon_dlc" }), true)
	E.eq(game.save.user.loadout.primary_weapon, "weapon_rifle")
end)

test("a_loadout_is_changed_only_with_the_screens_closed", function()
	local api, game, e, ui = start()
	E.eq(select(2, api.progress.set_loadout({})), "not_on_ship")
	on_ship(ui, game)
	game.state.active_screens = { {} }
	E.eq(select(2, api.progress.set_loadout({})), "close_screen", "it would write its own copy back")
	game.state.active_screens = {}
	E.eq(select(2, api.progress.set_loadout("rifle")), "bad_type")
	E.eq(select(2, api.progress.set_loadout({ stratagems = { [5] = "s" } })), "out_of_range")
	E.eq(select(2, api.progress.set_loadout({ stratagems = { x = "s" } })), "out_of_range")
	E.eq(game.save.user.loadout.stratagems[5], "e", "nothing written")
end)

test("a_copy_of_the_loadout_doesnt_reach_the_save", function()
	local api, game = start()
	api.progress.loadout().perk = "changed"
	api.progress.upgrades().a = 9
	E.eq(game.save.user.loadout.perk, "perk_cardio")
	E.eq(game.save.user.item_upgrades.a, 1)
end)

test("one_item_can_be_upgraded_in_the_games_range", function()
	local api, game, e, ui = start()
	on_ship(ui, game)
	E.eq(api.progress.upgrade_limit("weapon_rifle"), 3, "two bits")
	E.eq(api.progress.upgrade_limit("stratagem_resupply"), 3, "three levels")
	E.eq(api.progress.upgrade_limit("stratagem_machinegun"), nil)
	E.eq(api.progress.set_upgrade("weapon_rifle", 3), true)
	E.eq(game.save.user.item_upgrades.weapon_rifle, 3)
	E.eq(game.save.user.item_upgrades.a, 1, "merged")
	E.eq(api.progress.upgrades().weapon_rifle, 3)
	E.eq(select(2, api.progress.set_upgrade("weapon_rifle", 4)), "out_of_range")
	E.eq(select(2, api.progress.set_upgrade("weapon_rifle", 0.5)), "out_of_range")
	E.eq(select(2, api.progress.set_upgrade("weapon_dlc", 1)), "not_available", "paid")
	E.eq(select(2, api.progress.set_upgrade("no_item", 1)), "not_available")
	game.state.active_screens = { {} }
	E.eq(select(2, api.progress.set_upgrade("weapon_rifle", 1)), "close_screen")
end)

test("every_new_event_reaches_a_listener", function()
	local api, game, e = start()
	local heard = {}
	for _, name in ipairs(api.events.NAMES) do
		E.eq(api.events.on(name, function(...) heard[name] = select("#", ...) end), true)
	end
	e:frames(1)
	for _, name in ipairs({ "on_killed", "on_dead", "on_health_downed", "on_damage_taken", "on_health_received", "on_stratagem_pre_activated",
		"on_stratagem_used", "on_stratagem_wielded", "on_extract_shuttle_landed", "on_add_to_stat", "on_pause", "on_mission_end" }) do
		game.state.event_delegate:trigger(name, game.me, 2)
		E.eq(heard[name], 2, name)
	end
end)

test("the_game_cheat_detector_stays_out_of_reach", function()
	local api = start()
	E.eq(select(2, api.events.on("on_fusk_detected", function() end)), "unknown_event")
end)

test("every_effect_of_this_release_has_a_way_off", function()
	local api = start()
	api.audio.bus("vo", 0)
	api.world.shading("exposure", "scalar", 1)
	api.player.immune("fire")
	for _, id in ipairs({ "armor", "sprint_speed", "throw_range", "acceleration", "deceleration", "ignore_slow", "no_screen_leash", "hide_model",
		"heavy_armor_look", "outline_color", "camera_fov", "camera_spin", "camera_spectate", "photo_mode", "bus_vo", "shading_exposure", "immune_fire" }) do
		E.eq(type(api.effects.defs[id].remove), "function", id)
	end
end)

test("nothing_of_this_release_writes_a_protected_key", function()
	local api, game, e = start()
	api.effects.set("armor", 100)
	api.effects.set("sprint_speed", 10)
	api.effects.set("throw_range", 2)
	api.effects.set("acceleration", 50)
	api.player.heal_by(5)
	api.player.set_health(50)
	api.enemies.set_hitpoints(game.enemies[1], 5)
	api.enemies.damage(game.enemies[1], 5)
	for _ = 1, 5 do e:frames(1) end
	api.effects.clear()
	no_tampering(game)
end)

test("a_component_this_state_never_registered_reads_as_empty", function()
	local api, game = start({ state = "menu" })
	local function refused() error("attempt to index a nil value") end
	game.state.entity_manager = { has_entities = function() return false end, get_master_entities = refused, get_slave_entities = refused }
	game.state.mission_manager = nil
	E.eq(next(api.game.masters("objective_extract_lz")), nil)
	E.eq(next(api.game.slaves("objective_extract_lz")), nil)
	E.eq(api.enemies.count(), 0, "the count on the Enemies page, on the ship")
	E.eq(api.player.teleport_extraction(), false, "says why, with nothing to go to")
end)

test("the_safe_limit_counts_corpses_and_the_queue", function()
	local api, game = start()
	local base = api.enemies.carried()
	E.eq(base, api.enemies.count(), "only living enemies so far")
	game.enemies[1].slave.health.is_dead = true
	E.eq(api.enemies.carried(), base, "a corpse is still on the map")
	E.eq(api.enemies.count(), base - 1)
	game.state.encounter_manager.num_queued_enemies = 5
	game.state.patrol_manager.num_queued_enemies = 3
	E.eq(api.enemies.carried(), base + 8)
	E.eq(api.enemies.room(), api.enemies.MAX_SAFE - base - 8)
	game.state.encounter_manager.num_queued_enemies = 1000
	E.eq(api.enemies.room(), 0, "never below nothing")
end)

test("the_limit_is_for_the_trainer_and_spawn_keeps_its_power", function()
	local api, game = start()
	game.state.encounter_manager.num_queued_enemies = 1000
	E.eq(api.enemies.spawn("bug_scout", 5), true)
end)

test("one_table_edit_can_be_told_apart_and_undone", function()
	local api = start()
	local t = { a = 1, b = 2 }
	E.eq(api.edits.table_changed(t, "a"), false)
	api.edits.set_table("thing", t, "a", 5)
	api.edits.set_table("thing", t, "b", 6)
	E.eq(api.edits.table_changed(t, "a"), true)
	E.eq(api.edits.revert_table(t, "a"), true)
	E.eq(t.a, 1)
	E.eq(t.b, 6, "the other edit stays")
	E.eq(api.edits.table_changed(t, "a"), false)
	E.eq(api.edits.revert_table(t, "a"), false, "nothing left to undo")
end)

test("what_frozen_enemies_are_sent_keeps_its_values_after_the_game_reuses_the_table", function()
	local api, game = start()
	local entity_aux = rawget(_G, "EntityAux")
	local real = entity_aux.queue_command_master
	api.effects.set("freeze", true)
	local unit = { owned = true, master = {}, slave = {} }
	local temp = { damage = 12, owner_unit = "me" }
	local before = #game.commands
	entity_aux.queue_command_master(unit, "enemy", "damage_taken", temp)
	local queued = game.commands[before + 1]
	temp.damage = nil -- the game's TempTableFactory takes it back at the frame's end
	E.eq(queued.data.damage, 12, "the frozen enemy reads its own copy")
	api.effects.set("freeze", false)
	E.eq(entity_aux.queue_command_master, real, "the game's function is back once they move again")
end)

test("tuning_a_weapon_leaves_others_of_its_type_alone_and_comes_off_again", function()
	local api, game = start()
	local shared = { firerate = 600, power = 100, reload_duration = 2, magazine_capacity = 30, attributes = { armorpiercing = false } }
	local function weapon() return { state = { weapon_info = shared, round_delay = 0.1, reload_duration = 2, magazine_capacity = 30, turn_speed_aim = 1 } } end
	local mine, theirs, slave = weapon(), weapon(), weapon()
	local remade = 0
	local component = { set_protected = function(_, state, key, value) state[key] = value end, remake_raycast = function() remade = remade + 1 end }
	local unit, other = "gun", "their gun"
	local aux = rawget(_G, "EntityAux")
	local real = { get_component = aux.get_component }
	aux.get_component = function(name) return name == "firearm" and component or real.get_component(name) end
	local st = api.game.state()
	local em = st.entity_manager
	local has, masters, slaves = em.has_entities, em.get_master_entities, em.get_slave_entities
	em.has_entities = function(self, name) return name == "firearm" or has(self, name) end
	em.get_master_entities = function(self, name) if name == "firearm" then return { [unit] = mine, [other] = theirs } end return masters(self, name) end
	em.get_slave_entities = function(self, name) if name == "firearm" then return { [unit] = slave } end return slaves(self, name) end

	E.eq(api.gear.tune(unit, "firearm", { firerate = 2, magazine_capacity = 1.5, armorpiercing = true, turn_speed_aim = 1.2 }), true)
	E.eq(mine.state.weapon_info.firerate, 1200)
	E.eq(mine.state.round_delay, 0.05)
	E.eq(mine.state.magazine_capacity, 45)
	E.eq(mine.state.turn_speed_aim, 1.2, "a field only the state holds")
	E.eq(mine.state.weapon_info.attributes.armorpiercing, true)
	E.eq(slave.state.weapon_info.firerate, 1200, "the copy the shots read")
	E.eq(remade, 1, "the hit test takes the new settings")
	E.eq(shared.firerate, 600, "the type's settings are untouched")
	E.eq(shared.attributes.armorpiercing, false)
	E.eq(theirs.state.weapon_info, shared, "another player's weapon is untouched")
	E.eq(mine.state.tuned_base, shared)
	api.gear.tune(unit, "firearm", { power = 1.5 })
	E.eq(mine.state.weapon_info.firerate, 600, "each call replaces the last")
	E.eq(mine.state.weapon_info.power, 150)
	E.eq(mine.state.round_delay, 0.1)
	E.eq(mine.state.turn_speed_aim, 1, "back to the game's default")
	E.eq(select(2, api.gear.tune("nope", "firearm", {})), "unknown")
	E.eq(select(2, api.gear.tune(unit, "firearm", 3)), "bad_type")
	aux.get_component = real.get_component
	em.has_entities, em.get_master_entities, em.get_slave_entities = has, masters, slaves
end)

test("a_weapons_melee_is_tuned_alone_from_its_melee_settings", function()
	local api = start()
	local shared = { power = 50, duration = 0.33, center_distance = 1, radius = 1 }
	local mine, theirs, slave = { state = { melee_info = shared } }, { state = { melee_info = shared } }, { state = { melee_info = shared, melee_time = -1 } }
	local component = { set_protected = function(_, state, key, value) state[key] = value end }
	local unit, other = "gun", "their gun"
	local aux = rawget(_G, "EntityAux")
	local real = aux.get_component
	aux.get_component = function(name) return name == "melee" and component or real(name) end
	local em = api.game.state().entity_manager
	local has, masters, slaves = em.has_entities, em.get_master_entities, em.get_slave_entities
	em.has_entities = function(self, name) return name == "melee" or has(self, name) end
	em.get_master_entities = function(self, name) if name == "melee" then return { [unit] = mine, [other] = theirs } end return masters(self, name) end
	em.get_slave_entities = function(self, name) if name == "melee" then return { [unit] = slave } end return slaves(self, name) end

	E.eq(api.gear.tune(unit, "melee", { power = 1.2, duration = 1 / 1.25, delay = 0.5 }), true)
	E.eq(mine.state.melee_info.power, 60)
	E.eq(math.floor(slave.state.melee_info.duration * 1000 + 0.5), 264, "the copy the hit and the swing's length read")
	E.eq(slave.state.melee_info.delay, nil, "a field its settings leave out stays out")
	E.eq(slave.state.melee_info.attributes, nil, "melee settings have no attributes")
	E.eq(shared.power, 50, "the type's settings are untouched")
	E.eq(theirs.state.melee_info, shared, "another player's weapon is untouched")
	api.gear.tune(unit, "melee", {})
	E.eq(mine.state.melee_info.power, 50, "{} takes it off")
	aux.get_component = real
	em.has_entities, em.get_master_entities, em.get_slave_entities = has, masters, slaves
end)

test("a_screen_of_the_game_shows_a_mods_words_only_while_it_runs", function()
	local api = start()
	local lm = rawget(_G, "LocalizationManager")
	local real = lm.string
	local seen = api.ui.with_texts({ menu_campaign = "SURVIVORS" }, function(extra)
		return lm:string("menu_campaign") .. "|" .. lm:string("weapon_rifle") .. "|" .. extra
	end, "x")
	E.eq(seen, "SURVIVORS|Rifle|x", "the mod's word, the game's others, and fn's arguments")
	E.eq(lm.string, real, "the game's function is back")
	E.eq(lm:string("menu_campaign"), "LOC:menu_campaign")
	local ok, err = pcall(api.ui.with_texts, { a = "b" }, function() error("boom", 0) end)
	E.eq(ok, false)
	E.eq(err, "boom", "an error comes through")
	E.eq(lm.string, real, "and the function is back after it too")
end)

test("speech_shows_a_mods_words_over_a_helldiver_as_the_games_quick_messages_do", function()
	local api, game = start()
	local st = api.game.state()
	local em = st.entity_manager
	local has, slaves = em.has_entities, em.get_slave_entities
	local mine, theirs = { state = {} }, { state = {} }
	local other = {}
	em.has_entities = function(self, name) return name == "customization" or has(self, name) end
	em.get_slave_entities = function(self, name)
		if name == "customization" then return { [game.me] = mine, [other] = theirs } end
		return slaves(self, name)
	end
	local lm = rawget(_G, "LocalizationManager")
	local drawn = {}
	rawset(_G, "CustomizationComponent", { draw_ui = function(self, ctx)
		local ev = ctx.state.current_communication_event
		drawn[#drawn + 1] = ev and lm:string(ev.event_info.text) or "-"
	end })
	E.eq(api.ui.speech(game.me, "Out of stims!", 2), true)
	E.eq(mine.state.current_communication_event.duration, 2)
	E.eq(mine.state.current_communication_event.time, 0, "starts as the game starts one")
	E.eq(api.ui.speech(other, "Other words"), true)
	E.eq(theirs.state.current_communication_event.duration, 3, "the game's 3 seconds when left out")
	CustomizationComponent.draw_ui(nil, mine)
	CustomizationComponent.draw_ui(nil, theirs)
	E.eq(drawn[1], "Out of stims!", "the words while the game draws them")
	E.eq(drawn[2], "Other words", "each player's own words")
	E.eq(lm:string(mine.state.current_communication_event.event_info.text):sub(1, 4), "LOC:", "the key shows nothing outside the drawing")
	E.eq(select(2, api.ui.speech({}, "x")), "no_avatar")
	E.eq(select(2, api.ui.speech(game.me, "")), "bad_type")
	E.eq(select(2, api.ui.speech(game.me, "x", 0)), "out_of_range")
	em.has_entities, em.get_slave_entities = has, slaves
	rawset(_G, "CustomizationComponent", nil)
end)

test("a_prop_is_a_unit_on_this_machine_that_moves_grows_and_goes", function()
	local api = start()
	local units, destroyed = {}, 0
	rawset(_G, "World", {
		spawn_unit = function(world, name, pos)
			if name == "missing" then error("unit not found") end
			local u = { world = world, name = name, pos = pos }
			units[#units + 1] = u
			return u
		end,
		destroy_unit = function(_, u) u.alive = false destroyed = destroyed + 1 end,
	})
	local unit = rawget(_G, "Unit")
	unit.teleport_local_position = function(u, _, pos) u.pos = pos end
	unit.set_local_scale = function(u, _, v) u.scale = v.x end
	local p = api.world.prop("gameobjects_spec/gameobject_bug_research_object", { x = 1, y = 2 }, { scale = 1.5 })
	E.eq(units[1].world, "world", "in the mission's world")
	E.eq(units[1].pos.z, 0)
	E.eq(units[1].scale, 1.5)
	E.eq(p:move({ x = 4, y = 5, z = 1 }), true)
	E.eq(units[1].pos.x, 4)
	E.eq(p:scale(2), true)
	E.eq(units[1].scale, 2)
	unit.flow_event = function(u, event) u.flowed = event end
	E.eq(p:flow("on_picked_up"), true)
	E.eq(units[1].flowed, "on_picked_up")
	p:remove()
	E.eq(destroyed, 1)
	E.eq(p:alive(), false)
	E.eq(p:move({ x = 0, y = 0 }), false, "a removed prop does nothing")
	p:remove()
	E.eq(destroyed, 1, "removed once")
	E.eq(select(2, api.world.prop("missing", { x = 0, y = 0 })), "unknown")
	E.eq(select(2, api.world.prop("x", "here")), "bad_type")
	E.eq(select(2, api.world.prop(nil, { x = 0, y = 0 })), "bad_type")
end)

-- The map: its units both ways, the view, pings, opening it from code, and markers.
local function map_world()
	local map_state = {}
	-- As the game's: it leaves when the map input is off or exit_map is set.
	map_state.update = function(unit, ctx)
		if not ctx.state.input.map or ctx.state.exit_map then
			map_state.on_exit(unit, ctx)
			ctx.state.current_state = nil
			ctx.state.exit_map = nil
		end
	end
	map_state.on_exit = function() end
	rawset(_G, "CharacterStateMap", map_state)
	rawset(_G, "CharacterStateMachine", { change_state = function(_, ctx, s) ctx.state.current_state = s end })
	rawset(_G, "Hud", { draw_map = function(_, _, _, _, gui) gui.drawn = (gui.drawn or 0) + 1 end })
	rawset(_G, "Vector2", function(x, y) return { x = x, y = y } end)
	rawset(_G, "Color", function(a, r, g, b) return { a, r, g, b } end)
	-- The loader installs a waiting hook when the game next requires a module.
	rawget(_G, "require")("lua/network/network_global")
end

test("the_map_converts_both_ways_and_its_view_follows_zoom_and_pan", function()
	local api, game = start()
	local V = rawget(_G, "Vector3")
	local x, y = api.map.to_map(V(150, 120, 0))
	local back = api.map.to_world(x, y)
	E.eq(math.abs(back.x - 150) < 1e-6 and math.abs(back.y - 120) < 1e-6, true, "there and back")
	E.eq(math.abs(api.map.to_world(0, 0).x - 96) < 1e-6, true, "the middle of the map is the middle of the level")
	game.state.hud.hud_info = { { map_zoom = 1, map_offset = { x = 0, y = 0 }, map_pan_vel = { x = 3, y = 3 } } }
	E.eq(api.map.zoom(), 1)
	E.eq(api.map.set_zoom(2), true)
	E.eq(api.map.zoom(), 2)
	E.eq(select(2, api.map.set_zoom(9)), "out_of_range")
	E.eq(select(2, api.map.set_zoom("far")), "bad_type")
	E.eq(api.map.look_at(V(150, 120, 0)), true)
	local view = api.map.view()
	E.eq(math.abs(view.x - 150) < 1e-6 and math.abs(view.y - 120) < 1e-6, true, "the crosshair is on the point at any zoom")
	E.eq(game.state.hud.hud_info[1].map_pan_vel.x, 0, "a pan in flight stops")
	E.eq(api.map.cursor, api.map.view)
end)

test("every_players_ping_reads_back_as_a_world_position", function()
	local api = start()
	local V = rawget(_G, "Vector3")
	E.eq(#api.map.pings(), 0, "no ping is the field's default")
	api.ui.ping(V(150, 120, 0))
	local pings = api.map.pings()
	E.eq(#pings, 1)
	E.eq(math.abs(pings[1].position.x - 150) < 1e-6 and math.abs(pings[1].position.y - 120) < 1e-6, true)
	E.eq(pings[1].owned, true)
	api.ui.ping(nil)
	E.eq(#api.map.pings(), 0)
end)

test("opening_the_map_holds_its_input_until_the_player_takes_over", function()
	local api, game = start()
	map_world()
	local ctx = { state = game.me.master.character }
	game.masters.character = { [game.me] = ctx }
	ctx.state.input = { map = false }
	-- The pad manager's live table for this player.
	local pad = { map_pressed = false }
	game.me.master.input = { input_data = pad }
	local map_state = rawget(_G, "CharacterStateMap")
	E.eq(api.map.is_open(), false)
	E.eq(api.map.open(), true)
	E.eq(api.map.is_open(), true)
	map_state.update(game.me, ctx)
	E.eq(api.map.is_open(), true, "held open with the key up")
	-- The player holds the map key: the map is theirs, and letting go closes it.
	pad.map_pressed = true
	map_state.update(game.me, ctx)
	E.eq(api.map.is_open(), true)
	pad.map_pressed = false
	ctx.state.input.map = false
	map_state.update(game.me, ctx)
	E.eq(api.map.is_open(), false)
	-- Closed from code, nothing forced is left behind for the idle state to open it again on.
	api.map.open()
	map_state.update(game.me, ctx)
	E.eq(ctx.state.input.map, true)
	E.eq(api.map.close(), true)
	E.eq(ctx.state.exit_map, true)
	map_state.update(game.me, ctx)
	E.eq(api.map.is_open(), false, "close() leaves the next frame")
	E.eq(ctx.state.input.map, false)
	game.state.players[1].player_go.avatar_unit = nil
	E.eq(select(2, api.map.open()), "no_avatar")
	game.state.players[1].player_go.avatar_unit = game.me
	game.me.master.input = nil
end)

test("a_marker_draws_after_the_map_in_its_units_and_tells_the_clip_its_icon_once", function()
	local api, game, e, ui = start()
	map_world()
	local V = rawget(_G, "Vector3")
	local gui = { images = {}, clippable = {} }
	function gui:image(icon, pos, size, color) self.images[#self.images + 1] = { icon = icon, pos = pos, size = size, color = color } end
	function gui:add_clippable_materials(m) self.clippable[m] = (self.clippable[m] or 0) + 1 end
	local info, hud = { map_zoom = 2 }, { generated_level = game.state.generated_level }
	local draw = rawget(_G, "Hud").draw_map
	local m = api.map.marker(V(96, 96, 0), { size = 10, color = { 255, 1, 2, 3 } })
	draw(hud, 0.016, 0, info, gui)
	E.eq(gui.drawn, 1, "the game's map is drawn")
	E.eq(gui.images[1].icon, "icon_map_pickup_generic")
	E.eq(math.abs(gui.images[1].pos.x + 5) < 1e-6, true, "the middle of the level, less half the size")
	E.eq(gui.images[1].color[2], 1)
	E.eq(gui.clippable.icon_map_pickup_generic, 1)
	draw(hud, 0.016, 0, info, gui)
	E.eq(gui.clippable.icon_map_pickup_generic, 1, "once per gui")
	m:move(V(196, 96, 0))
	gui.images = {}
	draw(hud, 0.016, 0, info, gui)
	local expected = 100 * math.cos(math.rad(45)) * 350 / (10 * 48) * 2 * 2 - 5
	E.eq(math.abs(gui.images[1].pos.x - expected) < 1e-6, true, "scaled by the zoom")
	-- One that follows a unit, and stops when it's gone.
	local follower = api.map.marker(nil, { unit = game.me, icon = "map_marker_ping" })
	gui.images = {}
	draw(hud, 0.016, 0, info, gui)
	E.eq(#gui.images, 2)
	E.eq(gui.clippable.map_marker_ping, 1)
	game.me.alive = false
	gui.images = {}
	draw(hud, 0.016, 0, info, gui)
	E.eq(#gui.images, 1)
	game.me.alive = true
	follower:remove()
	-- A broken marker costs the markers, not the map.
	m:set({ color = 5 })
	gui.drawn = 0
	draw(hud, 0.016, 0, info, gui)
	E.eq(gui.drawn, 1)
	E.has(e:log("obsidianapi"), "map markers:")
	m:remove()
	gui.images = {}
	draw(hud, 0.016, 0, info, gui)
	E.eq(#gui.images, 0)
	E.eq(select(2, api.map.marker(nil)), "bad_type")
	E.eq(select(2, api.map.marker(V(1, 1, 0), { size = -1 })), "out_of_range")
	-- A marker belongs to its mission.
	api.map.marker(V(96, 96, 0))
	local was = ui.state_object
	ui.state_object = { players = {} }
	gui.images = {}
	draw(hud, 0.016, 0, info, gui)
	E.eq(#gui.images, 0)
	ui.state_object = was
end)

-- Bots: three free records past the player's, pad 1 held by a real controller, and units that land
-- when the test says.
local function bot_world(game, e)
	rawset(_G, "KEYBOARD_MOUSE_PAD_NUMBER", 0)
	rawset(_G, "Pads", { 1, 2, 3, 4 })
	rawset(_G, "PadManager", { is_pad_active = function(_, pad) return pad == 1 end })
	rawset(_G, "ControllerSettings", { pad = {
		{ func = "axis", output_name = "move" }, { func = "axis", output_name = "aim" }, { func = "button", output_name = "fire_button" },
		{ func = "button", output_name = "throw" }, { func = "pressed", output_name = "reload_pressed" }, { func = "button", output_name = "sprint_button" },
		{ func = "filter", key = "FilterSticky", output_name = "sprint_pressed" }, { func = "pressed", output_name = "melee" },
		{ func = "pressed", output_name = "switch_weapon_down" }, { func = "filter", key = "FilterVirtualAxis", output_name = "look" },
		{ func = "pressed", output_name = "interact" },
	} })
	local st = game.state
	local function go_for()
		local go = { made = false }
		function go:exists() return self.made end
		function go:owned() return self.made end
		function go:get(k) return self[k] end
		function go:set(k, v) self[k] = v end
		function go:has(k) return self[k] ~= nil end
		function go:create() self.made = true end
		function go:destroy() self.made = false self.avatar_unit = nil end
		return go
	end
	for i = 2, 4 do st.players[i] = { player_go = go_for(), pad_number = 0 } end
	st.rpc_add_local_player_accepted = function(self, peer, pad, index)
		local r = self.players[index]
		r.player_go:set("name", rawget(_G, "UserManager"):get_name(pad))
		r.player_go:create()
		r.pad_number = pad
		game.joined = { peer = peer, pad = pad, index = index }
	end
	st.dropped_pads = {}
	st.despawn_player = function(self, pad)
		for _, r in ipairs(self.players) do
			if r.pad_number == pad and r.player_go:owned() then
				r.player_go:destroy()
				r.pad_number = 0
				self.dropped_pads[pad] = true
			end
		end
	end
	local function body(pos, pad)
		return { alive = true, owned = true, pos = pos or { x = 1, y = 1, z = 0 },
			master = { input = { pad_number = pad, has_focus = false }, character = {}, inventory = {}, customization = {} }, slave = {} }
	end
	game.land = function(index, pos)
		local u = body(pos, st.players[index].pad_number)
		st.players[index].player_go:set("avatar_unit", u)
		return u
	end
	st.spawn_manager = { queue_spawn = function(_, path, pos, _, listener, data)
		game.queued = { path = path, pos = pos, data = data }
		local u = body({ x = pos.x, y = pos.y, z = 0 }, nil)
		game.bare = u
		listener:on_entity_spawned(u)
	end }
	rawget(_G, "CameraManager").follow_spin = 0
	-- The game's input component, which reads its players' input once a frame.
	rawset(_G, "InputComponent", { update_masters = function() end })
	-- An early Hud with an update, which the real script writes over when it loads.
	rawset(_G, "Hud", rawget(_G, "Hud") or { draw_map = function() end })
	rawget(_G, "Hud").update = function() end
	rawget(_G, "require")("lua/network/network_global")
	rawget(_G, "Hud").update = function() end
	e.opts.modules["lua/hud/hud"] = true
	rawget(_G, "require")("lua/hud/hud")
	game.step = function(n)
		for _ = 1, n do
			e:frames(1)
			rawget(_G, "InputComponent").update_masters({}, 0.016)
		end
	end
	return st
end

test("a_bot_joins_as_a_local_player_on_a_free_pad_with_input_of_the_games_types", function()
	local api, game, e = start()
	local st = bot_world(game, e)
	local bot = api.bots.add({ name = "Dummy" })
	E.eq(bot.kind, "player")
	E.eq(game.joined.pad, 2, "pad 0 is the keyboard and pad 1 a controller someone holds")
	E.eq(game.joined.index, 2)
	E.eq(game.joined.peer, "me")
	E.eq(st.players[2].player_go.name, "Dummy")
	E.eq(rawget(_G, "UserManager"):get_name(2), "Tester", "the name is lent only while it joins")
	E.eq(bot:alive(), false, "still in its hellpod")
	local u = game.land(2)
	E.eq(bot:unit(), u)
	bot:move({ x = 1, y = 0 }):fire(true)
	game.step(1)
	local input = u.master.input
	E.eq(input.has_focus, true)
	local t = input.input_data
	E.eq(t.is_active, true)
	E.eq(t.fire_button, 1)
	E.eq(t.throw, 0, "a button is a number")
	E.eq(t.reload_pressed, false, "a press is a boolean")
	E.eq(t.sprint_pressed, false, "so is a filter")
	E.eq(type(t.look), "table", "a virtual axis is a vector")
	E.eq(t.fire_button_primary_vehicle, 0, "a seat reads these")
	E.eq(t.move.x, 1)
	E.eq(t.aim.x, 0)
	bot:reload()
	game.step(1)
	E.eq(t.reload_pressed, true)
	game.step(1)
	E.eq(t.reload_pressed, true, "held two frames")
	game.step(1)
	E.eq(t.reload_pressed, false)
	bot:throw()
	game.step(1)
	E.eq(t.throw, 1)
	game.step(10)
	E.eq(t.throw, 0, "and let go")
	-- The camera turns the sticks: a world direction is turned back for the stick.
	rawget(_G, "CameraManager").follow_spin = math.pi / 2
	bot:move({ x = 0, y = 1 })
	game.step(1)
	E.eq(math.abs(t.move.x - 1) < 1e-6 and math.abs(t.move.y) < 1e-6, true)
	rawget(_G, "CameraManager").follow_spin = 0
	E.eq(select(2, api.bots.add({ name = 5 })), "bad_type")
	E.eq(select(2, api.bots.add({ name = string.rep("x", 33) })), "bad_type")
end)

test("a_bot_fights_and_follows_by_itself", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add()
	E.eq(bot.name, "Bot 1")
	local u = game.land(2, { x = 20, y = 1, z = 0 })
	bot:follow(nil, 6)
	game.step(1)
	local t = u.master.input.input_data
	E.eq(t.move.x, -1, "walks to the player")
	u.pos = { x = 4, y = 1, z = 0 }
	game.step(1)
	E.eq(t.move.x, 0, "and stops near")
	bot:fight(25)
	game.step(1)
	E.eq(t.fire_button, 0, "not before the aim settles")
	game.step(10)
	E.eq(t.fire_button, 1)
	E.eq(math.abs(t.aim.x - (-1 / math.sqrt(2))) < 1e-6, true, "aims at the nearest enemy")
	bot:fight(false)
	game.step(1)
	E.eq(t.fire_button, 0)
end)

test("past_the_records_a_bot_is_a_bare_helldiver_and_bots_go_before_the_mission_ends", function()
	local api, game, e = start()
	local st = bot_world(game, e)
	local a, _, c = api.bots.add(), api.bots.add(), api.bots.add()
	E.eq(c.kind, "player")
	E.eq(game.joined.pad, 4)
	E.eq(select(2, api.bots.add({ bare = false })), "no_slot")
	local bare = api.bots.add({ name = "Dummy" })
	E.eq(bare.kind, "bare")
	E.eq(game.queued.path, "characters/helldiver_private_01/helldiver_private_01")
	E.eq(game.queued.pos.x, 4, "beside the player")
	E.eq(G.command(game, "inventory", "loadout").data.pad_number, 0, "in the main player's loadout")
	E.eq(bare:unit(), game.bare)
	game.step(1)
	-- Every pad of the game is taken: a pad number it doesn't have would fail in its filter code.
	E.eq(game.bare.master.input.pad_number, nil, "no pad, so it stands still")
	E.eq(game.bare.master.input.input_data, nil)
	E.eq(#api.bots.all(), 4)
	E.eq(a:remove(), true)
	E.eq(st.players[2].player_go:exists(), false)
	E.eq(st.dropped_pads[2], nil, "a pad never plugged in isn't waited for")
	E.eq(#api.bots.all(), 3)
	local still = game.bare
	local driven = api.bots.add({ bare = true })
	game.step(1)
	E.eq(game.bare.master.input.pad_number, 2, "the pad a bot left")
	E.eq(game.bare.master.input.input_data.is_active, true)
	E.eq(select(2, api.bots.add({ bare = false })), "no_slot", "a record, but its pad is the bare bot's")
	E.eq(driven.kind, "bare")
	still.alive = false
	E.eq(bare:alive(), false)
	st.game_state = "game_over"
	game.step(1)
	E.eq(#api.bots.all(), 0)
	E.eq(st.players[3].player_go:exists(), false, "gone before the results")
	st.game_state = nil
end)

test("a_bare_bot_wears_its_name_as_a_player_does_and_it_needs_the_input_hook_to_move", function()
	local api, game, e = start()
	local st = bot_world(game, e)
	for _ = 1, 3 do api.bots.add() end
	local bare = api.bots.add({ name = "Dummy" })
	E.eq(bare.kind, "bare")
	local texts = {}
	local gui = { screen_resolution = { width = 1920, height = 1080 }, ui_scale = 1 }
	function gui:set_current_font(f) self.font = f end
	function gui:set_ignore_position_scale() end
	function gui:text(text, pos) texts[#texts + 1] = { text = text, pos = pos, font = self.font } end
	local hud = { hd_gui = gui, plugins_enabled = true, gui_metrics_cacher = { get_text_extents = function() return 60, 20 end } }
	rawget(_G, "CameraManager").get_viewport = function() return { world_to_viewport = function(_, p) return { x = p.x * 10, y = 7, z = p.y * 10 } end } end
	rawget(_G, "Hud").update(hud, 0.016)
	E.eq(#texts, 1, "the players with a record have the game's")
	E.eq(texts[1].text, "Dummy")
	E.eq(texts[1].font, "body")
	E.eq(texts[1].pos.x, 40 + -30 + 6, "centred and a little above, as the HUD puts a name")
	E.eq(texts[1].pos.y, 40 + -10 - 21, "the screen's height is the projection's z; its y is the depth")
	-- With the HUD's plugins off (hide_hud, a mod's full-screen menu), the names go with the game's.
	hud.plugins_enabled = false
	texts = {}
	rawget(_G, "Hud").update(hud, 0.016)
	E.eq(#texts, 0, "hidden with the HUD")
	hud.plugins_enabled = true
	-- Off the screen, no name.
	game.bare.pos = { x = -5, y = 1, z = 0 }
	texts = {}
	rawget(_G, "Hud").update(hud, 0.016)
	E.eq(#texts, 0)
	-- Input is handed over only when the input component reads it: vectors from the frame callback
	-- would be a frame old.
	local first = api.bots.all()[1]
	local u = game.land(2)
	first:move({ x = 1, y = 0 })
	e:frames(1)
	E.eq(u.master.input.input_data, nil, "not from the frame callback")
	game.step(1)
	E.eq(u.master.input.input_data.move.x, 1)
	api.bots.remove_all()
end)

test("only_the_host_in_a_mission_makes_bots", function()
	local api, game, e = start({ host = false })
	bot_world(game, e)
	E.eq(select(2, api.bots.add()), "host_only")
	local api2, game2, e2, ui2 = start()
	bot_world(game2, e2)
	ui2.state = "menu"
	E.eq(select(2, api2.bots.add()), "not_in_mission")
end)

-- The soundtrack: the ship and the main menu swap their one music id, a mission's machine is muted.
local function ship(game, ui)
	local st = { music_timpani_world = "music world" }
	st.menu_music_id = rawget(_G, "TimpaniWorld").trigger_event("music world", "music_bridge")
	ui.state, ui.state_object = "menu", st
	return st
end

local function mission_machine(game)
	local T = rawget(_G, "TimpaniWorld")
	local machine = game.state.audio_state_machine
	machine.timpani_world = "sound world"
	machine.music_threat = T.trigger_event("sound world", "music_threat")
	T.set_parameter("sound world", machine.music_threat, "volume", 1)
	return machine
end

test("a_held_track_takes_the_ships_slot_and_the_ship_gets_its_own_back", function()
	local api, game, e, ui = start()
	local st = ship(game, ui)
	local bridge = st.menu_music_id
	E.eq(api.music.now().place, "ship")
	E.eq(api.music.play("music_credits"), true)
	E.eq(game.playing[bridge], nil, "the bridge music stopped")
	E.eq(game.played[st.menu_music_id].name, "music_credits", "the ship's own fades work on it")
	E.eq(api.music.now().track, "music_credits")
	E.eq(api.music.release(), true)
	E.eq(game.played[st.menu_music_id].name, "music_bridge")
	E.eq(game.playing[st.menu_music_id], true)
	E.eq(api.music.now().held, false)
end)

test("a_held_track_loops_and_comes_back_when_the_screen_swaps_its_own_in", function()
	local api, game, e, ui = start()
	local st = ship(game, ui)
	api.music.play("music_credits")
	local first = st.menu_music_id
	game.playing[first] = nil
	e:frames(1)
	E.eq(game.played[st.menu_music_id].name, "music_credits")
	E.eq(st.menu_music_id ~= first, true, "started again")
	-- As the credits screen does: it stops everything and starts its own.
	st.menu_music_id = rawget(_G, "TimpaniWorld").trigger_event("music world", "music_theme")
	local theirs = st.menu_music_id
	e:frames(1)
	E.eq(game.playing[theirs], nil)
	E.eq(game.played[st.menu_music_id].name, "music_credits")
end)

test("silence_leaves_a_stopped_id_in_the_slot", function()
	local api, game, e, ui = start()
	local st = ship(game, ui)
	local bridge = st.menu_music_id
	E.eq(api.music.stop(), true)
	E.eq(st.menu_music_id, bridge, "the ship sets its volume each frame and never checks for nil")
	E.eq(game.playing[bridge], nil)
	e:frames(3)
	E.eq(st.menu_music_id, bridge)
	E.eq(api.music.now().held, true)
	E.eq(api.music.now().track, nil)
	api.music.release()
	E.eq(game.played[st.menu_music_id].name, "music_bridge")
end)

test("in_a_mission_the_machines_music_goes_quiet_beside_the_held_track", function()
	local api, game, e = start()
	local machine = mission_machine(game)
	E.eq(api.music.now().place, "mission")
	E.eq(api.music.play("music_theme"), true)
	E.eq(game.params[machine.music_threat].volume, 0)
	local mine
	for id, p in pairs(game.played) do
		if p.name == "music_theme" and game.playing[id] then mine = id end
	end
	E.eq(mine ~= nil, true, "the held track plays in the mission's world")
	E.eq(game.params[mine].volume, 1)
	-- The machine starts its action music: quiet from the first frame, through the hook.
	rawset(_G, "AudioStateMachine", { on_enter_state = function(self, name)
		self.music_action = rawget(_G, "TimpaniWorld").trigger_event("sound world", "music_action_bugs")
		rawget(_G, "TimpaniWorld").set_parameter("sound world", self.music_action, "volume", 1)
	end })
	rawget(_G, "require")("lua/network/network_global")
	rawget(_G, "AudioStateMachine").on_enter_state(machine, "action")
	E.eq(game.params[machine.music_action].volume, 0)
	api.music.release()
	E.eq(game.playing[mine], nil)
	E.eq(game.params[machine.music_threat].volume, 1)
	E.eq(game.params[machine.music_action].volume, 1)
end)

test("a_pause_is_real_where_music_has_its_own_world_and_silence_elsewhere", function()
	local api, game, e, ui = start()
	local machine = mission_machine(game)
	api.music.pause()
	E.eq(game.params[machine.music_threat].volume, 0)
	game.params[machine.music_threat].volume = 0.7
	e:frames(1)
	E.eq(game.params[machine.music_threat].volume, 0, "held against the machine's fade")
	E.eq(api.music.now().paused, true)
	-- The pause goes with the player to the ship, where its world pauses.
	ship(game, ui)
	e:frames(1)
	E.eq(game.paused_worlds["music world"], true)
	api.music.resume()
	E.eq(game.paused_worlds["music world"], nil)
end)

test("a_hold_follows_to_the_next_screen", function()
	local api, game, e, ui = start()
	local st = ship(game, ui)
	api.music.play("music_theme")
	ui.state, ui.state_object = "game", game.state
	local machine = mission_machine(game)
	e:frames(1)
	E.eq(game.params[machine.music_threat].volume, 0)
	local found = false
	for id, p in pairs(game.played) do
		if p.name == "music_theme" and p.world == "sound world" and game.playing[id] then found = true end
	end
	E.eq(found, true)
end)

test("only_a_track_the_screen_has_plays", function()
	local api, game, e, ui = start()
	E.eq(select(2, api.music.play("music_bridge")), "no_music", "no music in this state")
	ship(game, ui)
	local list = api.music.tracks()
	E.eq(#list, 3)
	E.eq(list[1], "music_theme")
	E.eq(select(2, api.music.play("music_threat")), "unknown_event")
	E.eq(select(2, api.music.play(5)), "unknown_event")
	E.eq(api.music.volume(-12), true)
	e:frames(1)
	E.eq(game.buses.music_master, -12)
end)

test("a_client_mod_holds_its_own_music", function()
	local api, game, e, ui = start({ scope = "client" })
	ship(game, ui)
	E.eq(api.music.play("music_credits"), true)
	E.eq(api.music.pause(), true)
end)

test("a_bot_goes_to_a_point_and_stops_there_and_faces_where_its_told", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add()
	local u = game.land(2, { x = 1, y = 1, z = 0 })
	bot:go_to(rawget(_G, "Vector3")(11, 1, 0))
	game.step(1)
	local t = u.master.input.input_data
	E.eq(t.move.x, 1, "walks there")
	u.pos = { x = 10, y = 1, z = 0 }
	game.step(1)
	E.eq(t.move.x, 0, "and stops within 1.5 metres")
	u.pos = { x = 1, y = 1, z = 0 }
	game.step(1)
	E.eq(t.move.x, 0, "arrived once, it stays")
	bot:aim_at({ x = 1, y = 9 })
	game.step(1)
	E.eq(t.aim.y, 1)
	bot:follow(nil, 6)
	bot:go_to({ x = 30, y = 1 })
	game.step(1)
	E.eq(t.move.x, 1, "go_to takes over from follow")
	bot:hold()
	game.step(1)
	E.eq(t.move.x, 0)
end)

test("a_bot_is_given_gear_and_help_as_the_player_is", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add()
	E.eq(select(2, bot:give_weapon("primary_weapon", "equipment/wep_assaultrifle_01")), "no_avatar", "still in its hellpod")
	local u = game.land(2)
	game.commands = {}
	E.eq(bot:give_weapon("primary_weapon", "equipment/wep_assaultrifle_01", 2), true)
	local c = G.command(game, "inventory", "set_weapon")
	E.eq(c.unit, u, "to the bot, not the player")
	E.eq(c.data.upgrade_value, 2)
	u.master.health, u.master.status = {}, {}
	E.eq(bot:heal(), true)
	E.eq(G.command(game, "health", "reset").unit, u)
	E.eq(bot:refill() ~= nil, true)
	E.eq(type(bot:weapons()), "table")
	no_tampering(game)
end)

test("a_downed_bot_holds_interact_until_it_gets_up_lies_still_and_leaves_no_press_behind", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add()
	local u = game.land(2, { x = 1, y = -8, z = 0 })
	game.step(1)
	local t = u.master.input.input_data
	E.eq(t.interact_button, 0, "a number the keyboard maps, at rest")
	u.slave.health = { is_downed = true, is_dead = false, hitpoints = 0, max_hitpoints = 100 }
	E.eq(bot:downed(), true)
	bot:follow(nil, 2):aim_at({ x = 1, y = 9 }):fire(true)
	for _ = 1, 12 do
		game.step(1)
		E.eq(t.interact_button, 1, "held, as the keyboard's E")
		E.eq(t.interact, false, "and nothing pressed besides: the held key is what the downed states count")
		E.eq(t.move.y, 0, "lies still: a crawl carries the body away from a helper")
		E.eq(t.aim.y, 0, "and doesn't aim: aiming leaves the states that read interact")
		E.eq(t.fire_button, 0)
	end
	u.slave.health.is_downed = false
	game.step(1)
	E.eq(t.interact_button, 0, "up: let go")
	E.eq(t.interact, false, "with no press left over: the game reads one as interact on every frame")
	E.eq(t.aim.y, 1, "and back to its orders")
	E.eq(t.move.y, 1, "walking again")
	E.eq(t.fire_button, 1, "fire held before comes back")
	u.slave.health.is_downed = true
	bot:auto_get_up(false)
	game.step(1)
	E.eq(t.interact_button, 0, "left down for a teammate")
	E.eq(t.fire_button, 1, "fights from the ground")
	E.eq(t.move.y, 0)
	u.pos = { x = 1, y = 0, z = 0 }
	game.step(1)
	E.eq(t.fire_button, 0, "a teammate close enough to help: it lies still for them")
	E.eq(t.aim.y, 0)
	u.slave.health.is_downed = false
end)

test("a_bot_helps_a_downed_helldiver_up_by_walking_to_them_and_pressing_interact", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add()
	local u = game.land(2, { x = 10, y = 1, z = 0 })
	game.step(1)
	local t = u.master.input.input_data
	E.eq(select(2, bot:revive()), "no_one_downed", "no one is down")
	E.eq(select(2, bot:revive(u)), "self")
	E.eq(select(2, bot:revive(game.me)), "not_downed")
	local h = game.me.slave.health
	h.is_downed = true
	local ended
	E.eq(bot:revive(nil, function(ok, why) ended = { ok, why } end), true, "the nearest downed Helldiver")
	E.eq(bot:helping(), "revive")
	game.step(1)
	E.eq(t.move.x, -1, "walks to the body")
	E.eq(t.interact, false)
	u.pos = { x = 1.6, y = 1, z = 0 }
	game.step(1)
	E.eq(t.move.x, 0, "stops beside it")
	E.eq(t.aim.x, -1, "turns to it")
	E.eq(t.interact, true, "and presses interact")
	game.step(3)
	E.eq(t.interact, false, "once")
	h.is_downed = false
	game.step(1)
	E.eq(ended[1], true, "up")
	E.eq(bot:helping(), false)
	-- Presses that never help them up give up.
	h.is_downed = true
	bot:revive(game.me, function(ok, why) ended = { ok, why } end)
	game.step(450)
	E.eq(ended[2], "no_help_up")
	-- Downed itself, it can't.
	u.slave.health = { is_downed = true, is_dead = false }
	E.eq(select(2, bot:revive(game.me)), "downed")
	u.slave.health = nil
	-- On its own: the nearest downed Helldiver within the radius, between other orders.
	bot:follow(nil, 6):auto_revive(15)
	game.step(25)
	E.eq(bot:helping(), "revive")
	E.eq(bot:auto_helping(), 15)
	h.is_downed = false
	game.step(1)
	E.eq(bot:helping(), false)
	bot:auto_revive(false)
	h.is_downed = true
	game.step(30)
	E.eq(bot:helping(), false)
	h.is_downed = false
end)

test("a_bot_heals_a_hurt_helldiver_with_the_rep80_and_takes_back_its_weapon", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add()
	local u = game.land(2, { x = 20, y = 1, z = 0 })
	game.step(1)
	local t = u.master.input.input_data
	local rifle = { alive = true, owned = true, master = { firearm = {} }, slave = {} }
	local inv = u.master.inventory
	inv.primary_weapon, inv.current_weapon = rifle, rifle
	local h = game.me.slave.health
	h.max_hitpoints, h.hitpoints = 100, 50
	E.eq(select(2, bot:heal_target()), "no_heal_tool")
	local beam = { rounds = 300, num_mags = 1, weapon_info = { range = 12 } }
	local tool = { alive = true, owned = true, master = { healbeam = beam }, slave = {} }
	inv.support_weapon = tool
	h.hitpoints = 100
	E.eq(select(2, bot:heal_target()), "no_one_hurt", "everyone at full health")
	h.hitpoints = 50
	local ended
	E.eq(bot:heal_target(nil, function(ok, why) ended = { ok, why } end), true)
	E.eq(bot:helping(), "heal")
	game.commands = {}
	game.step(1)
	E.eq(G.command(game, "inventory", "wield"), nil, "out of range, it keeps what it holds")
	E.eq(t.move.x, -1, "and walks within range")
	u.pos = { x = 11, y = 1, z = 0 }
	game.step(1)
	local c = G.command(game, "inventory", "wield")
	E.eq(c and c.data.weapon, "support_weapon", "in range, takes the REP-80 out")
	E.eq(c.data.force, true)
	E.eq(t.move.x, 0, "standing")
	inv.current_weapon = tool
	game.step(1)
	E.eq(t.move.x, -1, "walks closer")
	E.eq(t.aim.x, -1, "facing the target")
	E.eq(t.fire_button, 1, "within the beam's range")
	u.pos = { x = 7, y = 1, z = 0 }
	game.step(1)
	E.eq(t.move.x, 0, "close enough")
	E.eq(t.fire_button, 1, "holds fire")
	beam.rounds = 0
	game.step(1)
	E.eq(t.fire_button, 0)
	E.eq(t.reload_pressed, true, "an empty REP-80 reloads")
	beam.rounds = 300
	game.commands = {}
	h.hitpoints = 100
	game.step(1)
	E.eq(ended[1], true, "full health")
	E.eq(G.command(game, "inventory", "wield").data.weapon, "primary_weapon", "back to the rifle")
	inv.current_weapon = rifle
	-- A target that goes down needs a help up first.
	h.hitpoints = 40
	bot:heal_target(game.me, function(ok, why) ended = { ok, why } end)
	h.is_downed = true
	game.step(1)
	E.eq(ended[2], "downed")
	h.is_downed = false
	-- On its own, under 80% health.
	bot:auto_heal(20)
	h.hitpoints = 90
	game.step(25)
	E.eq(bot:helping(), false, "barely hurt")
	h.hitpoints = 60
	game.step(25)
	E.eq(bot:helping(), "heal")
	E.eq(bot:stop_helping(), true)
	bot:remove()
end)

test("of_the_bots_that_help_by_themselves_only_the_nearest_free_one_goes", function()
	local api, game, e = start()
	bot_world(game, e)
	local near, far = api.bots.add(), api.bots.add()
	game.land(2, { x = 5, y = 1, z = 0 })
	game.land(3, { x = 12, y = 1, z = 0 })
	near:auto_revive(15)
	far:auto_revive(15)
	game.step(1)
	local h = game.me.slave.health
	h.is_downed = true
	game.step(25)
	E.eq(near:helping(), "revive", "the nearest goes")
	E.eq(far:helping(), false, "the other keeps its orders")
	E.eq(select(2, far:revive()), "already_helped", "and an order to help the nearest finds them helped")
	E.eq(far:revive(game.me), true, "an order naming them is still followed")
	h.is_downed = false
	game.step(1)
	E.eq(near:helping(), false)
	E.eq(far:helping(), false)
	-- A downed bot with another on the way lies still for it.
	far:stop_helping()
	near.get_up = true
	local body = near:unit()
	body.slave.health = { is_downed = true, is_dead = false, hitpoints = 0, max_hitpoints = 100 }
	far:revive(body)
	game.land(3, { x = 6, y = 1, z = 0 })
	game.step(1)
	E.eq(body.master.input.input_data.interact_button, 0, "a bot helping it up stands close: it waits for the help")
	body.slave.health = nil
end)

test("a_bot_presses_interact_on_the_body_only_and_waits_out_its_pickup_cooldown", function()
	local api, game, e = start()
	bot_world(game, e)
	local calls = {}
	rawset(_G, "CharacterComponent", { handle_interact = function(_, unit) calls[#calls + 1] = unit end })
	rawget(_G, "require")("lua/network/network_global")
	local CC = rawget(_G, "CharacterComponent")
	local bot = api.bots.add()
	local u = game.land(2, { x = 5, y = 1, z = 0 })
	game.step(1)
	local item = { alive = true, owned = true, master = {}, slave = {} }
	u.master.interactor = { interactable_unit = item, interactable_component = "weapon_pickup" }
	CC.handle_interact(CC, u, {})
	E.eq(#calls, 1, "a pickup goes ahead")
	E.eq(bot:next_pickup() > 19, true, "and starts the cooldown")
	CC.handle_interact(CC, u, {})
	E.eq(#calls, 1, "another one waits: it would take back what the first dropped")
	CC.handle_interact(CC, game.me, {})
	CC.handle_interact(CC, game.me, {})
	E.eq(#calls, 3, "a player is never stopped")
	u.master.interactor.interactable_component = "ammo_pickup"
	CC.handle_interact(CC, u, {})
	E.eq(#calls, 4, "ammo swaps nothing")
	u.master.interactor.interactable_component = "weapon_pickup"
	game.step(1300)
	E.eq(bot:next_pickup(), 0)
	CC.handle_interact(CC, u, {})
	E.eq(#calls, 5, "after the cooldown it may")
	bot:pickup_cooldown(0)
	CC.handle_interact(CC, u, {})
	E.eq(#calls, 6, "no cooldown at 0")
	-- Helping someone up, the press goes to the body and nothing else.
	game.me.slave.health.is_downed = true
	local ended
	bot:revive(game.me, function(ok, why) ended = why end)
	CC.handle_interact(CC, u, {})
	E.eq(#calls, 6, "not the item by the body")
	u.pos = { x = 1.6, y = 1, z = 0 }
	local t = u.master.input.input_data
	game.step(1)
	E.eq(t.interact, false, "the interactor has the item: no press")
	E.eq(t.move.x < 0, true, "a step toward the body")
	u.master.interactor.interactable_unit = game.me
	game.step(1)
	E.eq(t.interact, true, "the interactor has the body: the press")
	CC.handle_interact(CC, u, {})
	E.eq(#calls, 7)
	u.master.interactor.interactable_unit = item
	bot:revive(game.me, function(ok, why) ended = why end)
	game.step(250)
	E.eq(ended, "no_help_up", "the item stays picked: given up")
	game.me.slave.health.is_downed = false
end)

test("a_bot_changes_weapons_only_standing_calm", function()
	local api, game, e = start()
	bot_world(game, e)
	local S = {}
	for _, n in ipairs({ "CharacterStateIdle", "CharacterStateKnockedDown", "CharacterStateSeated" }) do
		S[n] = { name = n }
		rawset(_G, n, S[n])
	end
	local bot = api.bots.add()
	local u = game.land(2, { x = 8, y = 1, z = 0 })
	game.step(1)
	local rifle = { alive = true, owned = true, master = { firearm = {} }, slave = {} }
	local beam = { rounds = 300, num_mags = 1, weapon_info = { range = 12 } }
	local tool = { alive = true, owned = true, master = { healbeam = beam }, slave = {} }
	local inv = u.master.inventory
	inv.primary_weapon, inv.support_weapon, inv.current_weapon = rifle, tool, rifle
	local cs = u.master.character
	cs.current_state = S.CharacterStateKnockedDown
	local h = game.me.slave.health
	h.max_hitpoints, h.hitpoints = 100, 50
	bot:heal_target(game.me)
	game.commands = {}
	game.step(5)
	E.eq(G.command(game, "inventory", "wield"), nil, "knocked down: no weapon comes out")
	cs.current_state = S.CharacterStateIdle
	game.step(1)
	E.eq(G.command(game, "inventory", "wield").data.weapon, "support_weapon", "standing: the REP-80")
	inv.current_weapon = tool
	cs.current_state = S.CharacterStateKnockedDown
	game.commands = {}
	h.hitpoints = 100
	game.step(5)
	E.eq(bot:helping(), false, "healed")
	E.eq(G.command(game, "inventory", "wield"), nil, "the rifle waits for the bot to stand")
	cs.current_state = S.CharacterStateIdle
	game.step(1)
	E.eq(G.command(game, "inventory", "wield").data.weapon, "primary_weapon", "and comes back then")
	-- A bot in a seat helps no one by itself.
	cs.current_state = S.CharacterStateSeated
	bot:auto_revive(15)
	h.is_downed = true
	game.step(25)
	E.eq(bot:helping(), false)
	cs.current_state = S.CharacterStateIdle
	game.step(25)
	E.eq(bot:helping(), "revive")
	h.is_downed = false
end)

test("a_fighting_bot_holds_fire_while_a_helldiver_is_in_the_line_of_fire", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add()
	local u = game.land(2, { x = 5, y = 1, z = 0 })
	game.enemies[1].pos = { x = -5, y = 1, z = 0 }
	bot:fight(25)
	game.step(1)
	local t = u.master.input.input_data
	E.eq(t.aim.x, -1, "aims at the enemy")
	E.eq(t.fire_button, 0, "with the player in between")
	game.me.pos = { x = 1, y = 5, z = 0 }
	game.step(10)
	E.eq(t.fire_button, 1, "fires once the line is clear")
end)

test("a_bot_walking_into_a_wall_steps_aside_and_goes_on", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add()
	local u = game.land(2, { x = 5, y = 1, z = 0 })
	bot:go_to({ x = 30, y = 1 })
	game.step(1)
	local t = u.master.input.input_data
	E.eq(t.move.x, 1)
	local aside = false
	for _ = 1, 80 do
		game.step(1)
		if math.abs(t.move.y) > 0.9 then aside = true end
	end
	E.eq(aside, true, "stuck for a second: a step aside")
	game.step(40)
	E.eq(t.move.x, 1, "then on toward the point")
end)

test("no_press_or_held_button_of_an_order_outlives_it", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add()
	local u = game.land(2, { x = 10, y = 1, z = 0 })
	game.step(1)
	local t = u.master.input.input_data
	bot:interact()
	game.step(1)
	E.eq(t.interact, true)
	game.step(2)
	E.eq(t.interact, false, "a press lasts its frames")
	local settings = rawget(_G, "LoadoutSettings")
	settings.stratagems[1].combo = { "down", "up" }
	u.master.inventory.stratagems = { { id = 1, cooldown_timer = 0 } }
	local ended
	E.eq(bot:use_stratagem(settings.stratagems[1].name, { x = 0, y = 0 }, function(_, why) ended = why end), true)
	game.step(1)
	E.eq(t.stratagems_button, 1, "held to open the menu")
	game.step(80)
	E.eq(ended, "interrupted", "a menu that never opens")
	E.eq(t.stratagems_button, 0, "the button let go")
	E.eq(t.stratagems_pressed, false)
end)

test("a_spared_blast_drops_the_hits_its_overlap_answers_later", function()
	local api, game = start()
	blasting(game)
	local answers = {}
	rawget(_G, "PhysicsWorld").overlap = function(_, answer) answers[#answers + 1] = answer end
	game.state.explosion_manager.do_explosion = function()
		-- The game's way: the hits go out from the overlap's answer, on a later physics step.
		rawget(_G, "PhysicsWorld").overlap(nil, function()
			local aux = rawget(_G, "EntityAux")
			aux.queue_command_interface(game.me, "damageable", "do_damage", { power = 75 })
			aux.queue_command_interface(game.enemies[1], "damageable", "do_damage", { power = 75 })
		end)
	end
	E.eq(api.world.blast({ x = 1, y = 2, z = 0 }, "equipment/wep_plasma_01", { spare_players = true }), true)
	E.eq(#answers, 1)
	answers[1]()
	E.eq(damage_to(game, game.me), 0, "the player is spared when the answer comes")
	E.eq(damage_to(game, game.enemies[1]), 1, "the enemy is hit")
	E.eq(api.world.blast({ x = 1, y = 2, z = 0 }, "equipment/wep_plasma_01"), true)
	answers[2]()
	E.eq(damage_to(game, game.me), 1, "without spare_players the player is hit")
end)

test("a_bot_reloads_an_empty_magazine_and_an_overheated_laser_by_itself", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add()
	local u = game.land(2, { x = 5, y = 1, z = 0 })
	local weapon = { alive = true, owned = true, master = { weapon = { reloadable = true, rounds = 3, num_mags = 2 } }, slave = {} }
	u.master.inventory.current_weapon = weapon
	rawget(_G, "EntityAux").state_master_interface = function(unit, i) return i == "weapon" and unit.master.weapon or nil end
	bot:fire(true)
	game.step(1)
	local t = u.master.input.input_data
	E.eq(t.reload_pressed, false, "rounds left")
	E.eq(t.fire_button, 1)
	weapon.master.weapon.rounds = 0
	game.step(2)
	E.eq(t.reload_pressed, true, "an empty magazine reloads")
	E.eq(t.fire_button, 0, "with the trigger let go")
	weapon.master.weapon.rounds, weapon.master.weapon.num_mags = 0, 0
	game.step(80)
	E.eq(t.fire_button, 1, "nothing left to load: back to firing")
	E.eq(t.reload_pressed, false)
	-- A laser: heat from 0 to 1, reloadable only at full heat with a radiator left.
	weapon.master.weapon = { heat = 0.6, reloadable = false, num_mags = 2 }
	game.step(80)
	E.eq(t.reload_pressed, false, "warm, not overheated")
	weapon.master.weapon.heat, weapon.master.weapon.reloadable = 1, true
	game.step(2)
	E.eq(t.reload_pressed, true, "an overheated laser swaps its radiator")
	weapon.master.weapon.is_reloading = true
	game.step(80)
	E.eq(t.reload_pressed, false, "not twice")
	weapon.master.weapon.is_reloading = false
	bot:auto_reload(false)
	game.step(80)
	E.eq(t.reload_pressed, false, "left to the orders")
	bot:auto_reload(true)
	game.step(2)
	E.eq(t.reload_pressed, true, "and back")
end)

test("a_bot_throws_a_grenade_at_a_point_with_the_charge_for_the_distance", function()
	local api, game, e = start()
	bot_world(game, e)
	local S = {}
	for _, n in ipairs({ "CharacterStateIdle", "CharacterStateThrow" }) do
		S[n] = { name = n }
		rawset(_G, n, S[n])
	end
	local bot = api.bots.add()
	local u = game.land(2, { x = 1, y = 1, z = 0 })
	game.step(1)
	local t = u.master.input.input_data
	local cs, inv = u.master.character, u.master.inventory
	cs.current_state = S.CharacterStateIdle
	inv.num_grenades = 0
	E.eq(select(2, bot:throw_at({ x = 1, y = 11 })), "no_grenades")
	inv.num_grenades = 2
	local done
	bot:fight(25)
	E.eq(bot:throw_at({ x = 1, y = 11 }, function(ok, why) done = { ok, why } end), true)
	E.eq(bot:throwing(), true)
	E.eq(bot:using_stratagem(), false, "a throw isn't a stratagem call")
	E.eq(select(2, bot:throw_at({ x = 1, y = 11 })), "busy")
	game.step(1)
	E.eq(t.aim.y, 1, "faces the point")
	E.eq(t.fire_button, 0, "the trigger let go")
	game.step(1)
	E.eq(t.throw, 1, "the button held")
	cs.current_state, cs.grenade_charge, cs.has_thrown = S.CharacterStateThrow, 0.5, false
	game.step(1)
	E.eq(t.throw, 1, "charging: 10 m wants 1.5, more than full")
	cs.grenade_charge = 1
	game.step(1)
	E.eq(t.throw, 0, "let go at full charge")
	cs.has_thrown, cs.throw_done = true, true
	game.step(1)
	E.eq(t.fire_button, 0, "still in the throw: no trigger, or the state never ends")
	cs.current_state = S.CharacterStateIdle
	game.step(1)
	E.eq(done[1], true, "thrown")
	E.eq(bot:throwing(), false)
	-- The plain throw lets go of the trigger too.
	cs.current_state = S.CharacterStateIdle
	bot:throw()
	game.step(1)
	E.eq(t.throw, 1)
	E.eq(t.fire_button, 0, "no fire while throwing")
end)

-- The game's side of a stratagem call, as CharacterStateStratagems and CharacterStateStratagemsThrow
-- run it: the menu while the button is held, one arrow a frame into the queue, the stratagem the queue
-- makes, then a charge while the throw is held and the throw on release.
local function stratagem_world(api, game, e, u)
	local S = {}
	for _, n in ipairs({ "CharacterStateIdle", "CharacterStateStratagems", "CharacterStateStratagemsThrow" }) do
		S[n] = { name = n }
		rawset(_G, n, S[n])
	end
	local settings = rawget(_G, "LoadoutSettings")
	settings.stratagems[1].combo = { "down", "down", "up", "right" }
	settings.stratagems[2].combo = { "down", "left", "down", "up", "right" }
	u.master.inventory.stratagems = { { id = 1, cooldown_timer = 0 }, { id = 2, cooldown_timer = 0, uses_left = 1 } }
	local cs = u.master.character
	cs.current_state, cs.stratagems_queue = S.CharacterStateIdle, {}
	local function match(queue)
		for _, s in ipairs(settings.stratagems) do
			if s.combo and #s.combo == #queue then
				local same = true
				for i = 1, #queue do
					if s.combo[i] ~= queue[i] then same = false end
				end
				if same then return s.id end
			end
		end
	end
	game.thrown = {}
	local function character()
		local t = u.master.input.input_data
		if not t then return end
		if cs.current_state == S.CharacterStateIdle then
			if t.stratagems_pressed then
				cs.current_state = S.CharacterStateStratagems
				cs.stratagems_disabled = game.jammed
				for i = #cs.stratagems_queue, 1, -1 do cs.stratagems_queue[i] = nil end
			end
		elseif cs.current_state == S.CharacterStateStratagems then
			for _, d in ipairs({ "down", "right", "up", "left" }) do
				if t["stratagem_" .. d] and not cs.stratagems_disabled then
					cs.stratagems_queue[#cs.stratagems_queue + 1] = d
					-- An arrow the game counted twice.
					if game.doubled == d then
						cs.stratagems_queue[#cs.stratagems_queue + 1] = d
						game.doubled = nil
					end
				end
			end
			local id = api.stratagems.find(match, cs.stratagems_queue)
			local entry
			for _, s in ipairs(u.master.inventory.stratagems) do
				if s.id == id then entry = s end
			end
			if entry and entry.cooldown_timer <= 0 then
				cs.current_stratagem = id
				cs.current_state = S.CharacterStateStratagemsThrow
				cs.has_thrown, cs.throw_started, cs.throw_done, cs.throw_timer, cs.grenade_charge = false, false, false, 0, 0
			elseif not t.stratagems_pressed then
				cs.current_state = S.CharacterStateIdle
			end
		elseif cs.current_state == S.CharacterStateStratagemsThrow then
			if cs.throw_done and t.throw == 0 and t.fire_button == 0 then
				cs.current_state = S.CharacterStateIdle
				return
			end
			if cs.throw_started then
				cs.throw_timer = cs.throw_timer + 0.016
			elseif t.melee then
				game.cancelled = true
				cs.current_state = S.CharacterStateIdle
				return
			end
			if cs.has_thrown then
				cs.throw_done = true
			elseif t.throw > 0.1 or t.fire_button > 0.05 then
				cs.grenade_charge = math.min(cs.throw_timer, 1)
				cs.throw_started = true
			elseif cs.throw_started then
				cs.has_thrown = true
				game.thrown[#game.thrown + 1] = { id = cs.current_stratagem, charge = cs.grenade_charge, aim = { x = t.aim.x, y = t.aim.y } }
			end
		end
	end
	game.step = function(n)
		for _ = 1, n do
			e:frames(1)
			rawget(_G, "InputComponent").update_masters({}, 0.016)
			character()
		end
	end
	return S, cs
end

test("a_bot_calls_a_stratagem_with_the_button_held_the_code_entered_and_a_throw", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add()
	E.eq(select(2, bot:use_stratagem("stratagem_resupply", { x = 1, y = 7 })), "no_avatar")
	local u = game.land(2)
	local S, cs = stratagem_world(api, game, e, u)
	local held = bot:stratagems()
	E.eq(#held, 2)
	E.eq(held[1].name, "stratagem_resupply")
	E.eq(held[1].ready, true)
	E.eq(held[2].uses_left, 1)
	E.eq(select(2, bot:use_stratagem("stratagem_mortar", { x = 1, y = 7 })), "not_held")
	E.eq(select(2, bot:use_stratagem("stratagem_nothing", { x = 1, y = 7 })), "not_available")
	E.eq(select(2, bot:use_stratagem("stratagem_resupply")), "no_position")
	-- The player's any-arrow shortcut is the player's: the bot's code still makes its own stratagem.
	api.stratagems.select(2)
	api.effects.set("any_arrow", true)
	bot:fight(25)
	local done
	E.eq(bot:use_stratagem("stratagem_resupply", { x = 1, y = 7 }, function(ok, why) done = { ok, why } end), true)
	E.eq(select(2, bot:use_stratagem("stratagem_resupply", { x = 1, y = 7 })), "busy")
	E.eq((bot:using_stratagem()), "stratagem_resupply")
	game.step(1)
	E.eq(cs.current_state, S.CharacterStateStratagems, "the held button opens the menu")
	local t = u.master.input.input_data
	local pressed = 0
	for _ = 1, 60 do
		E.eq(t.fire_button, 0, "no shooting while entering")
		E.eq(t.stratagems_button, 1, "the button stays held")
		game.step(1)
		for _, d in ipairs({ "up", "down", "left", "right" }) do
			if t["stratagem_" .. d] then pressed = pressed + 1 end
		end
		if cs.current_state ~= S.CharacterStateStratagems then break end
	end
	E.eq(pressed, 4, "one press an arrow")
	E.eq(cs.current_state, S.CharacterStateStratagemsThrow, "the code calls it")
	E.eq(cs.current_stratagem, 1)
	game.step(120)
	E.eq(#game.thrown, 1)
	-- 6 metres away: the charge a mouse player aiming there gets, 6 * 6 * 0.015.
	E.eq(math.abs(game.thrown[1].charge - 0.54) < 0.04, true, "as far as the point: " .. game.thrown[1].charge)
	E.eq(game.thrown[1].aim.y, 1, "toward it")
	E.eq(done[1], true)
	E.eq(bot:using_stratagem(), false)
	E.eq(cs.current_state, S.CharacterStateIdle)
	game.step(1)
	E.eq(bot:fighting(), 25, "the orders are kept")
	u.master.inventory.stratagems[1].cooldown_timer = 30
	E.eq(select(2, bot:use_stratagem("stratagem_resupply", { x = 1, y = 7 })), "cooling_down")
end)

test("a_bot_enters_the_code_again_when_an_arrow_counts_twice_and_hears_how_a_call_ended", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add()
	local u = game.land(2)
	local S, cs = stratagem_world(api, game, e, u)
	local done
	local function on_done(ok, why) done = { ok, why } end
	game.doubled = "left"
	E.eq(bot:use_stratagem("stratagem_machinegun", { x = 4, y = 1 }, on_done), true)
	game.step(200)
	E.eq(#game.thrown, 1, "thrown on the second try")
	E.eq(game.thrown[1].id, 2)
	E.eq(game.thrown[1].aim.x, 1)
	E.eq(done[1], true)
	-- A no-stratagem zone: the arrows do nothing, and the call gives up at once.
	game.jammed = true
	E.eq(bot:use_stratagem("stratagem_resupply", { x = 4, y = 1 }, on_done), true)
	game.step(10)
	E.eq(done[2], "jammed")
	E.eq(cs.current_state, S.CharacterStateIdle, "the button let go")
	game.jammed = nil
	-- Cancelled with the beacon in hand: a melee press puts it back.
	E.eq(bot:use_stratagem("stratagem_resupply", { x = 4, y = 1 }, on_done), true)
	for _ = 1, 60 do
		if cs.current_state == S.CharacterStateStratagemsThrow then break end
		game.step(1)
	end
	E.eq(bot:cancel_stratagem(), true)
	game.step(3)
	E.eq(done[2], "cancelled")
	E.eq(game.cancelled, true)
	E.eq(#game.thrown, 1, "nothing more thrown")
	-- A bot that goes down with no body mid-call hears it too.
	E.eq(bot:use_stratagem("stratagem_resupply", { x = 4, y = 1 }, on_done), true)
	game.step(1)
	u.alive = false
	game.state.players[2].player_go.avatar_unit = nil
	game.step(1)
	E.eq(done[2], "no_avatar")
	E.eq(bot:using_stratagem(), false)
end)

-- Custom stratagems: a copy of a base in the game's list, with its own words, and the base on the wire.
local function wire_world(game)
	game.sent = {}
	rawset(_G, "NetworkRouter", {
		write_message_params = function(_, name, ...) game.sent[#game.sent + 1] = { name = name, args = { ... } } end,
		transmit_to = function(self, peer, name, ...)
			game.sent_to = peer
			self:write_message_params(name, ...)
		end,
		transmit_to_all_others = function(self, name, ...) self:write_message_params(name, ...) end,
		transmit_to_all = function(self, name, ...) self:write_message_params(name, ...) end,
	})
	local fields = {}
	rawset(_G, "GameObject", {
		set = function(self, field, value) fields[field] = value end,
		get = function(self, field) return fields[field] end,
	})
	rawget(_G, "LoadoutSettings").get_upgraded_stratagem = function(id) return rawget(_G, "LoadoutSettings").stratagems[id] end
	return fields
end

local PITCHFORK = { name = "test_pitchfork", base = "stratagem_machinegun", title = { en = "Pitchfork", fr = "Fourche" },
	description = "Three barrels.", code = { "down", "left", "up" }, icon = "stratagem_lasercannon", stats = { cooldown_time = 30 },
	upgrades = { { title = "Pitchfork Light", description = "Move while firing.", cost = 3, stats = { cooldown_time = 20 } } } }

test("a_custom_stratagem_is_a_copy_of_its_base_with_its_own_words", function()
	local api, game = start()
	wire_world(game)
	local s = rawget(_G, "LoadoutSettings")
	local count = #s.stratagems
	local made = api.stratagems.define(PITCHFORK)
	E.eq(made.id, count + 1)
	local e = s.stratagems[made.id]
	E.eq(e.id, made.id)
	E.eq(e.name, "test_pitchfork")
	E.eq(e.unit, "gameobjects/crate", "the base's")
	E.eq(e.icon, "stratagem_lasercannon")
	E.eq(e.combo[2], "left")
	E.eq(e.cooldown_time, 30)
	E.eq(e.stratagem_subtypes[1], "support_weapon")
	E.eq(e.upgrades[1].cooldown_time, 20)
	E.eq(e.upgrades[1].cost, 3)
	E.eq(s.stratagems[2].cooldown_time, 0, "the base is left alone")
	local lm = rawget(_G, "LocalizationManager")
	E.eq(lm:string("test_pitchfork"), "Pitchfork")
	E.eq(lm:string(e.description), "Three barrels.")
	E.eq(lm:string(e.upgrades[1].upgrade_name), "Pitchfork Light")
	lm.current_language = "fr"
	E.eq(lm:string("test_pitchfork"), "Fourche")
	E.eq(api.catalog.text("test_pitchfork"), "Fourche")
	E.eq(lm:string("weapon_rifle"), "Rifle", "other texts are the game's")
	E.eq(api.stratagems.custom()[1].base, "stratagem_machinegun")
	E.eq(api.catalog.stratagem("test_pitchfork") ~= nil, true, "listed with the rest")
end)

test("a_custom_stratagem_without_upgrades_takes_the_bases_renamed", function()
	local api, game = start()
	wire_world(game)
	local made = api.stratagems.define({ name = "test_supply", base = "stratagem_resupply", title = "Big Supply" })
	local e = rawget(_G, "LoadoutSettings").stratagems[made.id]
	E.eq(#e.upgrades, 3)
	E.eq(e.upgrades[1].cooldown_time, 90)
	E.eq(rawget(_G, "LocalizationManager"):string(e.upgrades[2].upgrade_name), "Big Supply Mk3")
	E.eq(e.combo, nil, "the base's code, which this one has none of")
end)

test("a_custom_stratagem_unlocks_by_its_own_rule_or_its_base", function()
	local api, game, e = start_locked()
	wire_world(game)
	local P = rawget(_G, "ProgressionSettings")
	-- The game's answer by its rank lists: none of these is on one.
	P.can_use = function() return false end
	hooked(e)
	-- The machine gun is locked in this save.
	api.stratagems.define({ name = "test_base", base = "stratagem_machinegun", title = "Base" })
	api.stratagems.define({ name = "test_free", base = "stratagem_machinegun", title = "Free", unlock = "free" })
	api.stratagems.define({ name = "test_rank", base = "stratagem_machinegun", title = "Rank", unlock = { rank = 2 } })
	api.stratagems.define({ name = "test_manual", base = "stratagem_machinegun", title = "Manual", unlock = "manual" })
	E.eq(api.catalog.unlocked("test_base"), false, "as the base")
	E.eq(api.catalog.unlocked("test_free"), true)
	E.eq(api.catalog.unlocked("test_rank"), false, "rank 1")
	E.eq(api.catalog.unlocked("test_manual"), false)
	E.eq(P.can_use("test_free", "stratagems", 0), true, "the Loadout screen's question")
	E.eq(P.can_use("test_rank", "stratagems", 4999), false)
	E.eq(P.can_use("test_rank", "stratagems", 5000), true, "rank 2's XP")
	game.save.user.player_xp = 5000
	E.eq(api.catalog.unlocked("test_rank"), true)
	E.eq(api.stratagems.unlock("test_manual"), true)
	E.eq(api.stratagems.is_unlocked("test_manual"), true)
	E.eq(P.can_use("test_manual", "stratagems", 0), true)
	E.eq(api.stratagems.unlock("stratagem_resupply"), false, "only a custom one")
	E.eq(select(2, api.stratagems.define({ name = "test_bad", base = "stratagem_machinegun", title = "x", unlock = { rank = 0 } })), "bad_type")
	E.eq(select(2, api.stratagems.define({ name = "test_bad", base = "stratagem_machinegun", title = "x", unlock = "sometime" })), "bad_type")
end)

test("an_unlock_from_a_mod_is_kept_by_the_library_and_never_in_the_save", function()
	local api, game, e = start_locked()
	wire_world(game)
	hooked(e)
	api.stratagems.define({ name = "test_manual", base = "stratagem_machinegun", title = "Manual", unlock = "manual" })
	local core = e:core()
	local own = core.current
	core.current = { id = "dev.remix", mod = { options = {} } }
	E.eq(api.stratagems.unlock("test_manual"), true)
	core.current = own
	local store = rawget(_G, "obsidian").save_data
	E.eq(store.get("stratagem_unlocks"), nil, "not yet: the running mod's save data isn't the library's")
	e:frames(1)
	E.eq(store.get("stratagem_unlocks"), "test_manual", "kept from the library's frame")
	for _, name in ipairs(game.save.user.item_unlocks) do E.eq(name ~= "test_manual", true, "the save is left alone") end
	E.eq(api.stratagems.lock("test_manual"), true)
	E.eq(store.get("stratagem_unlocks"), "", "the library's own call is kept at once")
	E.eq(api.catalog.unlocked("test_manual"), false)
end)

test("a_definition_is_checked", function()
	local api, game = start()
	wire_world(game)
	E.eq(select(2, api.stratagems.define({ name = "stratagem_resupply", base = "stratagem_resupply", title = "x" })), "taken")
	E.eq(select(2, api.stratagems.define({ name = "test_a", base = "stratagem_nothing", title = "x" })), "not_available")
	E.eq(select(2, api.stratagems.define({ name = "test a", base = "stratagem_resupply", title = "x" })), "bad_name")
	E.eq(select(2, api.stratagems.define({ name = "test_a", base = "stratagem_resupply" })), "bad_type", "no title")
	E.eq(select(2, api.stratagems.define({ name = "test_a", base = "stratagem_resupply", title = "x", code = { "up", "sideways" } })), "bad_code")
	E.eq(select(2, api.stratagems.define({ name = "test_a", base = "stratagem_resupply", title = "x", stats = { cooldown_time = "slow" } })), "bad_type")
	E.eq(select(2, api.stratagems.define({ name = "test_a", base = "stratagem_resupply", title = "x", stats = { unit = "gameobjects/other" } })), "bad_type", "unit has its own field")
	E.eq(select(2, api.stratagems.define({ name = "test_a", base = "stratagem_resupply", title = "x", type = "weird" })), "bad_type")
	E.eq(api.stratagems.define({ name = "test_a", base = "stratagem_resupply", title = "x" }) ~= nil, true)
	E.eq(select(2, api.stratagems.define({ name = "test_a", base = "stratagem_resupply", title = "x" })), "taken", "once")
end)

-- Before the game has its stratagem list, as in a mod's main chunk.
local function no_list_yet()
	local s = rawget(_G, "LoadoutSettings")
	local list = s.stratagems
	s.stratagems = nil
	return function() s.stratagems = list end, list
end

test("a_stratagem_defined_before_the_game_has_its_list_is_made_before_the_loadout_is_read", function()
	local api, game, e = start()
	wire_world(game)
	local ready, list = no_list_yet()
	local made = api.stratagems.define(PITCHFORK)
	E.eq(made.pending, true)
	E.eq(made.name, "test_pitchfork")
	E.eq(made.id, nil)
	E.eq(select(2, api.stratagems.define(PITCHFORK)), "taken", "once, while it waits")
	E.eq(select(2, api.stratagems.define({ name = "test_a", base = "stratagem_resupply" })), "bad_type", "checked at once")
	E.eq(api.stratagems.custom()[1], nil, "not made yet")
	ready()
	hooked(e)
	rawget(_G, "Boot").ensure_loadout(1, {})
	local c = api.stratagems.custom()[1]
	E.eq(c.name, "test_pitchfork")
	E.eq(list[c.id].icon, "stratagem_lasercannon")
	E.eq(rawget(_G, "LocalizationManager"):string("test_pitchfork"), "Pitchfork")
	E.eq(#api.stratagems.custom(), 1, "made once")
end)

test("a_pending_stratagem_is_made_on_a_frame_when_nothing_reads_the_loadout", function()
	local api, game, e = start()
	wire_world(game)
	local ready = no_list_yet()
	api.stratagems.define(PITCHFORK)
	api.stratagems.define({ name = "test_gone", base = "stratagem_nothing", title = "x" })
	e:frames(1)
	E.eq(api.stratagems.custom()[1], nil, "still no list")
	ready()
	e:frames(1)
	E.eq(api.stratagems.custom()[1].name, "test_pitchfork")
	E.eq(#api.stratagems.custom(), 1, "a base the game hasn't got is logged, not made")
end)

local function joined(list)
	local out = {}
	for i, item in ipairs(list) do out[i] = item.name end
	return table.concat(out, ",")
end

test("a_custom_stratagems_own_icon_comes_with_its_material_on_every_gui_that_lists_hud_hud", function()
	local api, game, e, ui = start({ font_files = { "m/icons" } })
	wire_world(game)
	local made = api.stratagems.define({ name = "test_tower", base = "stratagem_resupply", title = "Tower", icon = "test_tower_icon", icon_material = "m/icons" })
	E.eq(rawget(_G, "LoadoutSettings").stratagems[made.id].icon, "test_tower_icon")
	hooked(e)
	local world = rawget(_G, "World")
	world.create_screen_gui("w", "immediate", "material", "menu/menu", "material", "hud/hud", "material", "fonts/fonts")
	E.eq(table.concat(ui.gui_args, " ", 2), "immediate material menu/menu material hud/hud material m/icons material fonts/fonts")
	world.create_screen_gui("w", "material", "hud/hud", "material", "m/icons", "immediate")
	E.eq(table.concat(ui.gui_args, " ", 2), "material hud/hud material m/icons immediate", "listed once")
	world.create_screen_gui("w", "material", "foundation/gui/gui", "immediate")
	E.eq(table.concat(ui.gui_args, " ", 2), "material foundation/gui/gui immediate", "a gui without the game's icons is left alone")
	E.eq(select(2, api.stratagems.define({ name = "test_x", base = "stratagem_resupply", title = "x", icon_material = "m/icons" })), "bad_type", "a material needs its icon's name")
end)

test("a_custom_stratagem_whose_material_isnt_deployed_takes_its_bases_icon", function()
	local api, game, e, ui = start()
	wire_world(game)
	local made = api.stratagems.define({ name = "test_tower", base = "stratagem_resupply", title = "Tower", icon = "test_tower_icon", icon_material = "m/icons" })
	E.eq(rawget(_G, "LoadoutSettings").stratagems[made.id].icon, api.catalog.stratagem("stratagem_resupply").icon)
	hooked(e)
	rawget(_G, "World").create_screen_gui("w", "material", "hud/hud", "immediate")
	E.eq(table.concat(ui.gui_args, " ", 2), "material hud/hud immediate", "nothing to add")
end)

test("the_arsenal_and_the_loadout_list_a_custom_stratagem_right_after_its_base", function()
	local api, game, e = start()
	wire_world(game)
	api.stratagems.define({ name = "test_a", base = "stratagem_resupply", title = "A" })
	api.stratagems.define({ name = "test_b", base = "stratagem_resupply", title = "B" })
	api.stratagems.define({ name = "test_c", base = "stratagem_machinegun", title = "C" })
	local function items(...)
		local out = {}
		for i, name in ipairs({ ... }) do out[i] = { name = name } end
		return out
	end
	local function groups(...)
		local out = {}
		for i, name in ipairs({ ... }) do out[i] = { name = name, item_index = 1, items = { { name = name } } } end
		return out
	end
	rawset(_G, "MenuScreenArmoryUnlocks", { on_enter = function(self)
		self.available_items = { stratagems = { groups = {
			{ name = "supply", items = items("stratagem_resupply", "stratagem_machinegun", "test_a", "test_b") },
			{ name = "locked", items = items("stratagem_mortar", "test_c") },
		} } }
	end })
	rawset(_G, "MenuScreenLoadout", { setup_loadout = function(self, slot)
		self.parent.players[slot].available_items = { stratagems = { groups = groups("stratagem_resupply", "stratagem_mortar", "test_a", "test_c", "test_b") } }
	end })
	hooked(e)
	local arsenal = {}
	rawget(_G, "MenuScreenArmoryUnlocks").on_enter(arsenal, {})
	local g = arsenal.available_items.stratagems.groups
	E.eq(joined(g[1].items), "stratagem_resupply,test_a,test_b,stratagem_machinegun")
	E.eq(joined(g[2].items), "stratagem_mortar,test_c", "its base is in another group")
	local loadout = { parent = { players = { {}, {} } } }
	rawget(_G, "MenuScreenLoadout").setup_loadout(loadout, 2)
	E.eq(joined(loadout.parent.players[2].available_items.stratagems.groups), "stratagem_resupply,test_a,test_b,stratagem_mortar,test_c", "a base not offered leaves it be")
end)

test("on_the_wire_a_custom_stratagem_is_its_base", function()
	local api, game = start()
	local fields = wire_world(game)
	local made = api.stratagems.define(PITCHFORK)
	local router = rawget(_G, "NetworkRouter")
	router:transmit_to("friend", "rpc_activate_stratagem", "pos", made.id, 0, "unit")
	E.eq(game.sent[1].args[2], 2, "the machine gun's id")
	router:transmit_to("me", "rpc_activate_stratagem", "pos", made.id, 0, "unit")
	E.eq(game.sent[2].args[2], made.id, "this machine keeps the real one")
	router:transmit_to_all("rpc_stratagem_info", "unit", 1, made.id, 0, 0)
	E.eq(game.sent[3].args[3], 2, "to the others")
	E.eq(game.sent[4].args[3], made.id, "and to itself")
	router:transmit_to("friend", "rpc_activate_stratagem", "pos", 5, 0, "unit")
	E.eq(game.sent[5].args[2], 5, "a stratagem of the game's goes as it is")
	local go = rawget(_G, "GameObject")
	go.set({}, "stratagem3_index", made.id)
	E.eq(fields.stratagem3_index, 2)
	local mine = {}
	go.set(mine, "stratagem4_index", made.id)
	E.eq(go.get(mine, "stratagem4_index"), made.id, "its own reads get the real one")
	go.set(mine, "stratagem4_index", 2)
	E.eq(go.get(mine, "stratagem4_index"), 2, "and the base when it's the base")
	go.set(mine, "hitpoints", made.id)
	E.eq(fields.hitpoints, made.id, "other fields are left alone")
end)

test("a_custom_stratagem_runs_its_mods_function_when_called_down", function()
	local spawned = 0
	rawset(_G, "StratagemComponent", { spawn_stratagem_hellpod = function() spawned = spawned + 1 end })
	local api, game = start()
	wire_world(game)
	rawget(_G, "require")("lua/network/network_global")
	local seen
	local def = {}
	for k, v in pairs(PITCHFORK) do def[k] = v end
	def.on_activate = function(ctx)
		seen = ctx
		return ctx.upgrade ~= 1
	end
	local made = api.stratagems.define(def)
	local c = rawget(_G, "StratagemComponent")
	c.spawn_stratagem_hellpod(c, "me", { x = 1, y = 2, z = 3 }, nil, made.id, 0, "thrower")
	E.eq(seen.name, "test_pitchfork")
	E.eq(seen.position.y, 2)
	E.eq(seen.owner, "thrower")
	E.eq(spawned, 1, "the base's drop too")
	c.spawn_stratagem_hellpod(c, "me", { x = 1, y = 2, z = 3 }, nil, made.id, 1, "thrower")
	E.eq(spawned, 1, "false drops nothing")
	c.spawn_stratagem_hellpod(c, "me", { x = 1, y = 2, z = 3 }, nil, 2, 0, "thrower")
	E.eq(spawned, 2)
end)

test("a_custom_stratagem_follows_its_base_for_packs_and_ranks", function()
	local api, game = start()
	wire_world(game)
	api.stratagems.define({ name = "test_paid", base = "stratagem_dlc", title = "Paid" })
	rawget(_G, "require")("lua/network/network_global")
	E.eq(api.catalog.usable("test_paid"), false, "a paid base stays paid")
	api.stratagems.define({ name = "test_free", base = "stratagem_resupply", title = "Free" })
	local progression = rawget(_G, "ProgressionSettings")
	progression.can_use = function(name) return name == "stratagem_resupply" end
	rawget(_G, "require")("lua/network/network_global")
	E.eq(progression.can_use("test_free", "stratagems", 0), true)
	E.eq(api.catalog.unlocked("test_free"), api.catalog.unlocked("stratagem_resupply"), "unlocked with its base")
	E.eq(api.catalog.unlocked("test_paid"), false)
end)

test("in_a_lobby_that_isnt_cleared_a_custom_stratagem_is_its_base", function()
	local lobby = { my_id = "me", members = { "me" }, data = {} }
	local api, game, e = start({ lobby = lobby })
	wire_world(game)
	local made = api.stratagems.define(PITCHFORK)
	local s = rawget(_G, "LoadoutSettings")
	E.eq(s.get_upgraded_stratagem(made.id, 0).name, "test_pitchfork")
	e:frames(31)
	lobby.members = { "me", "stranger" }
	e:frames(31)
	E.eq(s.get_upgraded_stratagem(made.id, 0).name, "stratagem_machinegun")
end)

test("a_client_mod_cant_make_one", function()
	local api = start({ scope = "client" })
	E.eq(select(2, api.stratagems.define(PITCHFORK)), "needs_session")
end)

-- Another mod calling: obsidian.module looks in the mod that's running, so the API mustn't load its own
-- files during a call (found live: a bot's gear looked for lib/gear.lua in the caller).
test("calls_from_another_mod_find_the_apis_own_files", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add()
	local u = game.land(2)
	u.master.health, u.master.status = {}, {}
	api.stratagems.define({ name = "test_other", base = "stratagem_resupply", title = "Other" })
	local core = e:core()
	core.current = { id = "someone.else", mod = { scope = "session" }, errors = 0 }
	local ok, err = pcall(function()
		E.eq(bot:give_weapon("primary_weapon", "equipment/wep_assaultrifle_01"), true)
		E.eq(bot:heal(), true)
		E.eq(type(bot:weapons()), "table")
		E.eq(api.catalog.unlocked("test_other"), api.catalog.unlocked("stratagem_resupply"))
	end)
	core.current = core.mods_by_id["obsidian.api"]
	E.eq(ok, true, tostring(err))
end)

-- The pause menu and the game's Settings screen, as far as Mod Settings uses them.
local function fake_menus()
	local lm = rawget(_G, "LocalizationManager")
	local Base = { was_option_selected = function(_, input) return input.select == true end }
	local Options = setmetatable({}, { __call = function(cls, parent) return setmetatable({ parent = parent }, { __index = cls }) end })
	function Options.update(self)
		self.title, self.drawn = lm:string("menu_options_title"), {}
		for i, o in ipairs(self.options) do
			local v = o.options and o.options[o.options.selected_index]
			self.drawn[i] = lm:string(o.name) .. (v and (" = " .. (o.ignore_loc_option_names and v.name or lm:string(v.name))) or "")
		end
	end
	function Options.handle_input(self, input)
		local row = self.options[self.selected_option]
		if input.down then self.selected_option = self.selected_option % #self.options + 1 end
		if input.right and row.options then row.options.selected_index = row.options.selected_index % #row.options + 1 end
		if Base.was_option_selected(self, input) and row.on_pressed then row.on_pressed() end
		if input.back then self.parent:pop_menu() end
	end
	function Options.play_sound_accept() end
	local Main = {}
	function Main.on_enter(self)
		self.options = { { name = "menu_keybindings" }, { name = "menu_settings" }, { name = "menu_exit_to_menu" } }
		self.selected_option, self.states, self.state_stack = 1, self.states or {}, {}
	end
	function Main.update(self)
		self.drawn = {}
		for i, o in ipairs(self.options) do self.drawn[i] = lm:string(o.name) end
		local top = self.state_stack[#self.state_stack]
		if top then top:update(0, 0) end
	end
	function Main.handle_input(self, input)
		local top = self.state_stack[#self.state_stack]
		if top then return top:handle_input(input) end
		if Base.was_option_selected(self, input) then self.chose = self.options[self.selected_option].name end
	end
	function Main.push_menu(self, name, args)
		local s = assert(self.states[name], name)
		self.state_stack[#self.state_stack + 1] = s
		s:on_enter(args)
	end
	function Main.pop_menu(self)
		local gone = table.remove(self.state_stack)
		local top = self.state_stack[#self.state_stack]
		if top then top:on_enter(gone) end
	end
	function Main.play_sound_accept() end
	rawset(_G, "MenuScreenBase", Base)
	rawset(_G, "MenuScreenOptions", Options)
	rawset(_G, "MenuScreenMain", Main)
	return Main
end

test("mod_settings_opens_from_the_pause_menu_and_keeps_its_values", function()
	local api, _, e = start()
	local Main = fake_menus()
	-- Hooks on classes defined after boot go in at the next require.
	rawget(_G, "require")("lua/network/network_global")
	local core = e:core()
	local own = core.current
	-- Another mod's page, made from its own code.
	core.current = { id = "dev.hud", mod = { options = {} } }
	local changes = {}
	local page = api.mod_settings.page("Better HUD")
	E.eq(page:toggle("ammo", { label = "Ammo counter", default = true, on_change = function(v) changes[#changes + 1] = v end }), true)
	page:choice("size", { label = "Bar size", choices = { { id = "small", label = "Small" }, { id = "large", label = "Large" } }, default = "large" })
	page:number("scale", { label = "Scale", min = 0.5, max = 2, step = 0.5, default = 1 })
	E.eq(page:set("scale", 1.5), true)
	E.eq(page:set("scale", 9), false, "out of range")
	core.current = own
	e:frames(1)
	E.eq(rawget(_G, "obsidian").storage.get("mod_settings/dev.hud/scale"), 1.5, "a mod's own change is kept from the frame")

	local main = setmetatable({}, { __index = Main })
	main:on_enter()
	E.eq(main.options[3].name, "obsidian_mod_settings", "under the game's Settings")
	main:update()
	E.eq(main.drawn[3], "MODS", "in capitals, as the game's rows")
	E.eq(main.drawn[4], "LOC:menu_exit_to_menu", "the game's own words stay")
	main.selected_option = 3
	main:handle_input({ select = true })
	E.eq(main.chose, nil, "the pause menu didn't act on it")
	main:update()
	local list = main.state_stack[1]
	E.eq(list.title, "MODS")
	E.eq(list.drawn[1], "BETTER HUD")
	main:handle_input({ select = true })
	main:update()
	local screen = main.state_stack[2]
	E.eq(screen.title, "BETTER HUD")
	E.eq(screen.drawn[1], "AMMO COUNTER = LOC:options_yes")
	E.eq(screen.drawn[2], "BAR SIZE = LARGE")
	E.eq(screen.drawn[3], "SCALE = 1.5")
	main:handle_input({ right = true })
	E.eq(page:get("ammo"), false)
	E.eq(changes[1], false)
	E.eq(rawget(_G, "obsidian").storage.get("mod_settings/dev.hud/ammo"), false, "a change in the menu is kept at once")
	main:handle_input({ back = true })
	E.eq(#main.state_stack, 1, "back to the list")
	-- With no rows anywhere, the pause menu has no Mod Settings.
	page.rows = {}
	main:on_enter()
	E.eq(#main.options, 3)
end)

-- Groups open pages of their own, and a list longer than the screen holds goes on numbered screens
-- with a PAGE row on top.
test("mod_settings_groups_and_long_pages", function()
	local api, _, e = start()
	local Main = fake_menus()
	rawget(_G, "require")("lua/network/network_global")
	local core = e:core()
	local own = core.current
	core.current = { id = "dev.cam", mod = { options = {} } }
	local page = api.mod_settings.page("Camera")
	page:toggle("top", { label = "Top" })
	local view = page:group("View")
	E.eq(page:group("View"), view, "the same group again")
	local seen = {}
	view:toggle("shake", { label = "Shake", on_change = function(v) seen[#seen + 1] = v end })
	local long = page:group("Long")
	for i = 1, 25 do long:number("n" .. i, { label = "N" .. i, min = 0, max = 2, default = 0 }) end
	E.eq(page:set("shake", true), true, "the page reaches the rows of its groups")
	E.eq(page:get("shake"), true)
	core.current = own
	e:frames(1)
	E.eq(rawget(_G, "obsidian").storage.get("mod_settings/dev.cam/shake"), true, "kept under the mod, as other rows")

	local main = setmetatable({}, { __index = Main })
	main:on_enter()
	main.selected_option = 3
	main:handle_input({ select = true })
	main:handle_input({ select = true })
	main:update()
	local screen = main.state_stack[2]
	E.eq(screen.drawn[1], "TOP = LOC:options_no")
	E.eq(screen.drawn[2], "VIEW", "a group is a row with no value")
	main:handle_input({ down = true })
	main:handle_input({ select = true })
	main:update()
	local group = main.state_stack[3]
	E.eq(group.title, "VIEW")
	E.eq(group.drawn[1], "SHAKE = LOC:options_yes")
	main:handle_input({ right = true })
	E.eq(page:get("shake"), false)
	E.eq(seen[#seen], false)
	main:handle_input({ back = true })
	main:update()
	E.eq(screen.title, "CAMERA", "back on the page")
	E.eq(screen.selected_option, 2, "on the group's row")
	main:handle_input({ down = true })
	main:handle_input({ select = true })
	main:update()
	E.eq(#group.drawn, 12, "11 rows and the PAGE row")
	E.eq(group.drawn[1], "PAGE = 1 / 3")
	E.eq(group.drawn[2], "N1 = 0")
	main:handle_input({ right = true })
	main:update()
	E.eq(group.drawn[1], "PAGE = 2 / 3")
	E.eq(group.drawn[2], "N12 = 0")
	E.eq(group.selected_option, 1, "still on the PAGE row")
	main:handle_input({ down = true })
	main:handle_input({ right = true })
	E.eq(page:get("n12"), 1, "a row of the second screen")
	E.eq(page:get("n1"), 0)
	main:handle_input({ up = true })
	group.selected_option = 1
	main:handle_input({ right = true })
	main:update()
	E.eq(group.drawn[1], "PAGE = 3 / 3")
	E.eq(#group.drawn, 4, "the last three rows")
	local ok = pcall(view.group, view, "Deeper")
	E.eq(ok, false, "a group holds no groups")
end)

-- A row bound to one of the mod's obsidian.json options starts from the value set in Obsidian, and a
-- change is kept as the pending option Obsidian takes; that pending value wins until it's taken.
-- Words by language follow the game's language ("bp" is pt-BR), in capitals with the accents.
test("mod_settings_rows_bound_to_options_start_from_obsidian_and_keep_changes_for_it", function()
	local api, _, e = start()
	local Main = fake_menus()
	rawget(_G, "require")("lua/network/network_global")
	local core = e:core()
	local own = core.current
	local options = { { id = "pause", type = "toggle", default = true }, { id = "speed", type = "choice", default = "off", choices = { "off", "fast" } } }
	local qol = { id = "dev.qol", mod = { options = options } }
	core.current = qol
	e.loaded["obsidian/loader/settings"].values["dev.qol"] = { speed = "fast" }
	E.eq(api.mod_settings.BINDS, true)
	local page = api.mod_settings.page({ en = "Quality", ["pt-BR"] = "Qualidade" })
	local pause = { option = true, label = { en = "Pause", fr = "Pause", ["pt-BR"] = "Pausa" } }
	E.eq(page:toggle("pause", pause), true, "the option's default")
	E.eq(page:choice("speed", { option = true, label = "Speed", choices = { { id = "off", label = { en = "Off", ["pt-BR"] = "Desligado" } }, { id = "fast", label = { en = "Fast", ["pt-BR"] = "Rápido" } } } }), "fast", "the value set in Obsidian")
	E.eq(page:set("pause", false), true)
	core.current = own
	e:frames(1)
	local storage = rawget(_G, "obsidian").storage
	E.eq(storage.get("option/dev.qol/pause"), false, "kept for Obsidian to take")
	E.eq(storage.get("mod_settings/dev.qol/pause"), nil, "not as an in-game setting")

	local lm = rawget(_G, "LocalizationManager")
	local was = lm.current_language
	lm.current_language = "bp"
	local main = setmetatable({}, { __index = Main })
	main:on_enter()
	main.selected_option = 3
	main:handle_input({ select = true })
	main:update()
	E.eq(main.state_stack[1].drawn[1], "QUALIDADE")
	main:handle_input({ select = true })
	main:update()
	local screen = main.state_stack[2]
	E.eq(screen.drawn[1], "PAUSA = LOC:options_no")
	E.eq(screen.drawn[2], "SPEED = RÁPIDO")
	main:handle_input({ right = true })
	lm.current_language = was
	E.eq(storage.get("option/dev.qol/pause"), true, "a change in the menu is kept at once")
	core.current = qol
	E.eq(page:toggle("pause", pause), true, "made again, the row starts from the pending value")
	core.current = own
end)

-- Obsidian Patches' page mirrors obsidian.json: every option but the two that act only at launch, each
-- bound to the option with the same id, with the same English label, in the same order and groups.
test("obsidian_patches_page_mirrors_the_options_of_obsidian_json", function()
	local e = G.start({ "obsidian.api", "obsidian.qol" }, { scope = "client" })
	e:core().current = e:core().mods_by_id["obsidian.api"]
	local page = rawget(_G, "obsidian").import("obsidian.api").mod_settings.pages["obsidian.qol"]
	E.eq(page ~= nil, true, "Patches made the page")
	local json = E.read("bundled/obsidian.qol/obsidian.json")
	local group_label = {}
	for id, label in json:match('"option_groups": %[(.-)%]'):gmatch('{ "id": "([%w_]+)", "label": { "en": "([^"]+)"') do
		group_label[id] = label
	end
	local want_groups, want = {}, {}
	for id, group, label in json:gmatch('{ "id": "([%w_]+)", "type": "%w+", "default": [^,]+, "group": "([%w_]+)",.-\n%s+"label": { "en": "([^"]+)"') do
		if id ~= "skip_intro" and id ~= "skip_login" then
			local g = group_label[group]
			if want_groups[#want_groups] ~= g then want_groups[#want_groups + 1] = g end
			want[#want + 1] = id .. "=" .. label
		end
	end
	E.eq(#want, 21, "every option of obsidian.json but two")
	local groups, rows = {}, {}
	for _, row in ipairs(page.rows) do
		E.eq(row.kind, "group", "every row in a group")
		groups[#groups + 1] = row.label.en
		for _, r in ipairs(row.group.rows) do
			E.eq(r.option, true, r.id)
			rows[#rows + 1] = r.id .. "=" .. r.label.en
		end
	end
	E.eq(table.concat(groups, ","), table.concat(want_groups, ","))
	E.eq(table.concat(groups, ","), "Skips,Quality of Life,Window Fixes,Gameplay Fixes,Accessibility")
	E.eq(table.concat(rows, "|"), table.concat(want, "|"))
	E.eq(page.title, "Obsidian Patches", "the name in full")
	E.eq(page.rows[1].group.rows[3].kind, "choice", "Expedite mission end")
	E.eq(type(page.rows[2].group.rows[1].label), "table", "words by language")
	E.eq(page:get("edge_sprint"), false, "accessibility options start off")
	E.eq(page:get("all_local_players"), false)
end)

-- API 1.36.0: weapons by slot, one weapon on one target, fight's choices, launcher reloads and seats.

test("a_bot_takes_out_the_weapon_of_a_slot_and_a_switch_is_one_tap", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add()
	E.eq(select(2, bot:wield("support")), "no_avatar")
	local u = game.land(2, { x = 5, y = 1, z = 0 })
	game.step(1)
	local t = u.master.input.input_data
	local inv = u.master.inventory
	local rifle = { alive = true, owned = true, master = { firearm = {} }, slave = {} }
	local mg = { alive = true, owned = true, master = { firearm = {} }, slave = {} }
	inv.primary_weapon, inv.current_weapon = rifle, rifle
	E.eq(bot:wielding(), "primary_weapon")
	E.eq(select(2, bot:wield("knife")), "bad_slot")
	E.eq(select(2, bot:wield("support")), "no_weapon")
	inv.support_weapon = mg
	game.commands = {}
	E.eq(bot:wield("support"), true)
	game.step(1)
	local c = G.command(game, "inventory", "wield")
	E.eq(c and c.data.weapon, "support_weapon", "the machine gun comes out")
	E.eq(c.data.force, true)
	inv.current_weapon = mg
	E.eq(bot:wielding(), "support_weapon")
	-- The pad's switch button: the press and the release in one frame, which the game reads as a tap,
	-- never as the button held (that one swaps the sidearm and the support weapon).
	bot:switch()
	game.step(1)
	E.eq(t.switch_weapon_down, true)
	E.eq(t.switch_weapon_up, true, "released in the same frame")
	game.step(1)
	E.eq(t.switch_weapon_down, false, "one frame only")
	E.eq(t.switch_weapon_up, false)
end)

test("a_bot_fires_one_weapon_at_one_target_and_takes_back_the_one_from_before", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add()
	local enemy = game.enemies[1]
	E.eq(select(2, bot:use_weapon("support", enemy)), "no_avatar")
	local u = game.land(2, { x = 3, y = 5, z = 0 })
	game.step(1)
	local t = u.master.input.input_data
	local inv = u.master.inventory
	local function gun(ws) return { alive = true, owned = true, master = { weapon = ws }, slave = {} } end
	local rifle = gun({ reloadable = true, rounds = 30, num_mags = 3 })
	local eat = gun({ reloadable = true, rounds = 1, num_mags = 0, fully_automatic = false })
	inv.primary_weapon, inv.current_weapon = rifle, rifle
	rawget(_G, "EntityAux").state_master_interface = function(unit, i) return i == "weapon" and unit.master.weapon or nil end
	E.eq(select(2, bot:use_weapon("knife", enemy)), "bad_slot")
	E.eq(select(2, bot:use_weapon("support", enemy)), "no_weapon")
	inv.support_weapon = eat
	E.eq(select(2, bot:use_weapon("support", nil)), "no_target")
	local done
	E.eq(bot:use_weapon("support", enemy, function(ok, why) done = { ok, why } end), true)
	E.eq(select(2, bot:use_weapon("support", enemy)), "busy")
	E.eq(bot:using_weapon(), "support_weapon")
	E.eq(select(2, bot:using_weapon()), enemy)
	game.commands = {}
	game.step(1)
	local c = G.command(game, "inventory", "wield")
	E.eq(c and c.data.weapon, "support_weapon", "the launcher comes out")
	E.eq(t.fire_button, 0, "no trigger before it's in hand")
	inv.current_weapon = eat
	game.step(1)
	E.eq(t.aim.y, -1, "faces the target")
	E.eq(t.fire_button, 1, "and pulls the trigger")
	E.eq(t.move.x, 0, "standing still")
	-- The rocket is out and the EAT leaves the slot.
	inv.support_weapon, inv.current_weapon = nil, nil
	game.step(1)
	E.eq(done and done[1], true)
	E.eq(done[2], "spent")
	E.eq(bot:using_weapon(), false)
	game.commands = {}
	game.step(1)
	c = G.command(game, "inventory", "wield")
	E.eq(c and c.data.weapon, "primary_weapon", "back to the rifle")
	-- cancel_weapon ends one early, and the rifle comes back as well.
	inv.current_weapon, inv.support_weapon = rifle, eat
	E.eq(bot:cancel_weapon(), false, "nothing to cancel")
	bot:use_weapon("support", enemy, function(ok, why) done = { ok, why } end)
	E.eq(bot:cancel_weapon(), true)
	game.step(1)
	E.eq(done[1], false)
	E.eq(done[2], "cancelled")
end)

test("a_launcher_its_backpack_reloads_is_reloaded_before_it_goes_back", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add()
	local enemy = game.enemies[1]
	local u = game.land(2, { x = 3, y = 5, z = 0 })
	game.step(1)
	local inv = u.master.inventory
	local function gun(ws) return { alive = true, owned = true, master = { weapon = ws }, slave = {} } end
	local rifle = gun({ reloadable = true, rounds = 30, num_mags = 3 })
	local tube_ws = { reloadable = true, rounds = 1, num_mags = 0, assisted_reload = true, backpack_for_reload = "pack", fully_automatic = false }
	local tube = gun(tube_ws)
	inv.primary_weapon, inv.support_weapon, inv.current_weapon = rifle, tube, tube
	rawget(_G, "EntityAux").state_master_interface = function(unit, i) return i == "weapon" and unit.master.weapon or nil end
	local done
	E.eq(bot:use_weapon("support", enemy, function(ok, why) done = { ok, why } end), true)
	game.step(1)
	E.eq(u.master.input.input_data.fire_button, 1)
	tube_ws.rounds = 0 -- fired
	local reloaded = false
	for _ = 1, 5 do
		game.step(1)
		if u.master.input.input_data.reload_pressed == true then reloaded = true end
	end
	E.eq(reloaded, true, "reloads from the backpack")
	E.eq(done, nil, "and doesn't go back empty")
	tube_ws.is_reloading = true
	game.step(10)
	E.eq(done, nil, "nor halfway through the reload")
	tube_ws.is_reloading, tube_ws.rounds = false, 1
	game.step(1)
	E.eq(done and done[1], true)
	E.eq(done[2], "shots")
end)

test("fight_keeps_a_chosen_weapon_out_and_shoots_only_the_enemies_a_mod_picks", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add()
	local u = game.land(2, { x = 4, y = 1, z = 0 })
	game.step(1)
	local t = u.master.input.input_data
	local inv = u.master.inventory
	local rifle = { alive = true, owned = true, master = { firearm = {} }, slave = {} }
	local pistol = { alive = true, owned = true, master = { firearm = {} }, slave = {} }
	inv.primary_weapon, inv.sidearm_weapon, inv.current_weapon = rifle, pistol, rifle
	local asked = {}
	bot:fight(25, { weapon = "sidearm", only = function(enemy) asked[#asked + 1] = enemy return false end })
	game.commands = {}
	game.step(1)
	local c = G.command(game, "inventory", "wield")
	E.eq(c and c.data.weapon, "sidearm_weapon", "the pistol comes out")
	E.eq(t.fire_button, 0, "no enemy picked")
	E.eq(asked[1], game.enemies[1], "only is asked about the enemies in reach")
	E.eq(#bot:enemies_in_sight(25), 1)
	E.eq(#bot:enemies_in_sight(25, function() return false end), 0)
	E.eq(bot:sees(game.enemies[1]), true)
	bot:fight(25, { only = function(enemy) return enemy == game.enemies[1] end })
	local shots = 0
	for _ = 1, 20 do
		game.step(1)
		if t.fire_button == 1 then shots = shots + 1 end
	end
	E.eq(shots > 0, true, "fires at the one it picks")
	-- An error in only picks nothing, and is logged once.
	bot:fight(25, { only = function() error("oops") end })
	game.step(20)
	E.eq(t.fire_button, 0)
end)

test("a_bot_reloads_a_launcher_only_from_the_backpack_it_wears", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add()
	local u = game.land(2, { x = 5, y = 1, z = 0 })
	local ws = { reloadable = true, assisted_reload = true, rounds = 0, num_mags = 0 }
	local launcher = { alive = true, owned = true, master = { weapon = ws }, slave = {} }
	u.master.inventory.current_weapon = launcher
	rawget(_G, "EntityAux").state_master_interface = function(unit, i) return i == "weapon" and unit.master.weapon or nil end
	game.step(2)
	local t = u.master.input.input_data
	E.eq(t.reload_pressed, false, "no backpack: the reload is a teammate's")
	ws.backpack_for_reload = { alive = true }
	game.step(2)
	E.eq(t.reload_pressed, true, "its own backpack loads it")
	E.eq(t.fire_button, 0)
end)

test("enemy_info_gives_the_armor_and_the_large_mark", function()
	local api, game = start()
	game.enemies[1].settings = { health_info = { armor_min = 30, armor_max = 60, large = true } }
	local info = api.enemies.info(game.enemies[1])
	E.eq(info.armor_min, 30)
	E.eq(info.armor_max, 60)
	E.eq(info.large, true)
	E.eq(api.enemies.info(game.enemies[2]).large, false)
end)

test("a_bot_walks_to_a_seat_door_gets_in_gets_out_and_rides_along", function()
	local api, game, e = start()
	bot_world(game, e)
	local apc = game.apc
	apc.pos = { x = 10, y = 1, z = 0 }
	apc.settings.vehicle_info = { vehicle_type = "apc" }
	apc.settings.seat_info = { { name = "driver", actor = "a_driver" }, { name = "gunner", actor = "a_gunner" } }
	apc.slave.seat = { seated_units = {}, weapon_index_to_seat = {}, seat_weapon_units = {} }
	rawget(_G, "Unit").actor = function(_, name) return "actor:" .. name end
	local bot = api.bots.add()
	E.eq(select(2, bot:enter_vehicle(apc)), "no_avatar")
	local u = game.land(2, { x = 1, y = 5, z = 0 })
	u.master.interactor = {}
	game.step(1)
	local t = u.master.input.input_data
	E.eq(api.vehicles.kind(apc), "apc")
	local seats = api.vehicles.seats(apc)
	E.eq(#seats, 2)
	E.eq(seats[1].drives, true)
	E.eq(seats[2].free, true)
	E.eq(select(2, bot:enter_vehicle(game.enemies[1])), "no_vehicle")
	E.eq(select(2, bot:enter_vehicle(apc, 3)), "no_seat")
	local done
	E.eq(bot:enter_vehicle(apc, function(ok, why) done = { ok, why } end), true)
	E.eq(select(2, bot:boarding()), 2, "a seat that doesn't steer first")
	game.commands = {}
	game.step(1)
	E.eq(t.move.x > 0, true, "walks to the door")
	E.eq(G.command(game, "interactor", "force_interaction"), nil, "not from afar")
	u.pos = { x = 9, y = 1, z = 0 }
	game.step(1)
	local c = G.command(game, "interactor", "force_interaction")
	E.eq(c and c.data.interactable_unit, apc, "at the door it asks for the seat")
	E.eq(c.data.interactable_component, "seat")
	E.eq(c.data.interactable_actor, "actor:a_gunner")
	local cs = u.master.character
	cs.current_seat_unit, cs.current_seat_index = apc, 2
	apc.slave.seat.seated_units[2] = u
	game.step(1)
	E.eq(done and done[1], true, "seated")
	E.eq(bot:seat(), apc)
	E.eq(select(2, bot:seat()), 2)
	E.eq(bot:boarding(), false)
	E.eq(select(2, bot:enter_vehicle(apc)), "seated")
	E.eq(api.vehicles.seat_of(u), apc)
	-- Out: interact, as a player gets out.
	E.eq(bot:leave_vehicle(), true)
	game.step(1)
	E.eq(t.interact, true, "interact pressed to get out")
	cs.current_seat_unit, cs.current_seat_index = nil, nil
	apc.slave.seat.seated_units[2] = nil
	game.step(1)
	E.eq(select(2, bot:leave_vehicle()), "not_seated")
	-- Riding along: the player sits in the driver's seat, and the bot takes the free one.
	bot:ride_along(true)
	game.me.master.character.current_seat_unit, game.me.master.character.current_seat_index = apc, 1
	apc.slave.seat.seated_units[1] = game.me
	game.step(1)
	local v, index = bot:boarding()
	E.eq(v, apc, "rides along")
	E.eq(index, 2)
	bot:ride_along(false)
end)

test("bots_stand_at_rest_while_session_mods_are_off_and_take_their_orders_again_once_cleared", function()
	local lobby = { my_id = "me", members = { "me" }, data = {} }
	local api, game, e = start({ lobby = lobby })
	bot_world(game, e)
	local bot = api.bots.add()
	local u = game.land(2)
	bot:move({ x = 1, y = 0 }):fire(true)
	game.step(1)
	E.eq(u.master.input.input_data.fire_button, 1)
	lobby.members = { "me", "stranger" }
	game.step(31)
	local t = u.master.input.input_data
	E.eq(t.is_active, false, "the game resets the character and skips it")
	E.eq(t.fire_button, 0)
	E.eq(t.move, nil, "no engine vector left to go stale")
	game.step(5)
	E.eq(u.master.input.input_data, t, "nothing drives it meanwhile")
	lobby.members = { "me" }
	game.step(31)
	t = u.master.input.input_data
	E.eq(t.is_active, true)
	E.eq(t.fire_button, 1, "the orders it had")
	E.eq(t.move.x, 1)
end)

test("a_bot_in_a_mech_can_spare_helldivers_and_still_hurt_enemies", function()
	local lobby = { my_id = "me", members = { "me" }, data = {} }
	local api, game, e = start({ lobby = lobby })
	local H = fake_hits(game)
	hooked(e)
	bot_world(game, e)
	local bot = api.bots.add()
	local u = game.land(2)
	local cs = u.master.character
	local function hit(victim, power, master)
		local before = victim.slave.health.hitpoints
		local fn = master == false and H.filter_slave_command or H.command_master
		fn(H, victim, nil, "do_damage", { power = power, owner_unit = u, attacker_unit = game.mech })
		return before - victim.slave.health.hitpoints
	end
	cs.current_seat_unit, cs.current_seat_index = game.mech, 1
	game.step(1)
	E.eq(hit(game.me, 10), 10, "the game's own way by default")
	E.eq(bot:mech_friendly_fire(false), bot)
	E.eq(hit(game.me, 10), 0, "a player this machine runs")
	E.eq(hit(game.me, 10, false), 0, "one another machine runs: that machine takes the lower sum")
	E.eq(hit(game.enemies[1], 5), 5, "enemies take the hit")
	E.eq(hit(game.me, 0), 0)
	-- Out of the mech: a shell still in the air for 2 seconds, then the bot's own shots hurt again.
	cs.current_seat_unit, cs.current_seat_index = nil, nil
	game.step(60)
	E.eq(hit(game.me, 10), 0)
	game.step(120)
	E.eq(hit(game.me, 10), 10)
	-- Only while session mods are cleared.
	cs.current_seat_unit, cs.current_seat_index = game.mech, 1
	game.step(1)
	E.eq(hit(game.me, 10), 0)
	lobby.members = { "me", "stranger" }
	game.step(31)
	E.eq(hit(game.me, 10), 10, "sparing a player changes the game")
	lobby.members = { "me" }
	game.step(31)
	E.eq(bot:mech_friendly_fire(true), bot)
	E.eq(hit(game.me, 10), 10)
end)

-- A unit with a turn about z: forward is (-sin, cos), as the fake Quaternion.rotate turns (0, 1).
local function with_turns()
	local units, quat = rawget(_G, "Unit"), rawget(_G, "Quaternion")
	units.world_rotation = function(u) return u.rot or 0 end
	units.node = function() return 1 end
	quat.forward = function(r) return rawget(_G, "Vector3")(-math.sin(r), math.cos(r), 0) end
end

test("hurts_weighs_a_weapons_power_against_armor_square_glancing_and_on_the_weak_spot", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add()
	E.eq(select(2, bot:hurts(game.enemies[1])), "no_avatar")
	local u = game.land(2)
	local function weapon() return { alive = true, master = {}, slave = {} } end
	local rifle, eat, tube, recoilless, piercer = weapon(), weapon(), weapon(), weapon(), weapon()
	game.masters.firearm = {
		[rifle] = { state = { weapon_info = { power = 75, attributes = {} } } },
		[eat] = { state = { weapon_info = { power = 2800, attributes = {} } } },
		[recoilless] = { state = { weapon_info = { power = 3000, attributes = { ignore_armor = true } } } },
		[piercer] = { state = { weapon_info = { power = 75, attributes = { armorpiercing = true } } } },
	}
	game.masters.launcher = { [tube] = { state = { weapon_info = { power = 1, projectile = "gameobjects/rocket" } } } }
	eat.settings = { explosive_info = { center_power = 0, blast_power = 150 } }
	local lsm = rawget(_G, "LuaSettingsManager")
	local real = lsm.get_settings_by_unit_path
	lsm.get_settings_by_unit_path = function(self, p)
		if p == "gameobjects/rocket" then return { explosive_info = { center_power = 600, blast_power = 250, armorpiercing = true } } end
		return real(self, p)
	end
	local inv = u.master.inventory
	inv.primary_weapon, inv.support_weapon, inv.sidearm_weapon, inv.current_weapon = rifle, eat, tube, rifle
	local health = { armor_min = 1000, armor_max = 1500, hitpoints = 2000, damage_zones = { { armor_min = 45, armor_max = 45 }, { armor_min = 5, disabled = true } } }
	local tank = { alive = true, master = { health = health }, slave = { health = health } }
	local function three(...) return table.concat({ ... }, " ") end
	E.eq(three(bot:hurts(tank, "primary")), "0 0 30", "the rifle only through the weak spot")
	E.eq(three(bot:hurts(tank)), "0 0 30", "the weapon in hand")
	E.eq(three(bot:hurts(tank, "support")), "1800 1300 2860", "the blast lands square, after the hit")
	E.eq(three(bot:hurts(tank, "sidearm")), "0 0 570", "a launcher counts its rocket, piercing")
	E.eq(three(api.gear.hurts(recoilless, tank)), "3000 3000 3000", "armor ignored")
	local soft = { alive = true, master = { health = { armor_min = 20, armor_max = 40 } }, slave = {} }
	E.eq(three(api.gear.hurts(rifle, soft)), "55 35 55")
	E.eq(three(api.gear.hurts(piercer, soft)), "70 50 70", "piercing takes 15 off")
	E.eq(select(2, bot:hurts(tank, "melee")), "bad_slot")
	inv.sidearm_weapon = nil
	E.eq(select(2, bot:hurts(tank, "sidearm")), "no_weapon")
	E.eq(select(2, bot:hurts({ alive = true, master = {}, slave = {} }, "primary")), "no_target")
end)

test("a_bot_in_a_mech_paces_its_rockets_fires_them_facing_and_at_the_enemies_picked", function()
	local api, game, e = start()
	bot_world(game, e)
	with_turns()
	local bot = api.bots.add()
	local u = game.land(2, { x = 4, y = 1, z = 0 })
	local mech = game.mech
	mech.settings.vehicle_info.has_grenade_launcher = true
	mech.settings.seat_info = { { name = "pilot", actor = "a_pilot" } }
	mech.rot = 3 * math.pi / 4
	local cs = u.master.character
	cs.current_seat_unit, cs.current_seat_index = mech, 1
	local t
	local function presses(frames)
		local n, was = 0, false
		for _ = 1, frames do
			game.step(1)
			t = u.master.input.input_data
			local on = t.throw == 1
			if on and not was then n = n + 1 end
			was = on
		end
		return n
	end
	bot:fight(25, { secondary = true })
	E.eq(presses(150), 3, "one rocket each second, not the whole rack")
	bot:fight(25, { secondary = { every = 0 } })
	game.step(2)
	E.eq(u.master.input.input_data.throw, 1, "held when asked to")
	mech.rot = 0
	game.step(1)
	E.eq(u.master.input.input_data.throw, 0, "not while the mech faces away")
	mech.rot = 3 * math.pi / 4
	bot:fight(25, { secondary = { every = 0, only = function() return false end } })
	game.step(1)
	E.eq(u.master.input.input_data.throw, 0, "only the enemies picked")
	-- A gun on the mech for the rest, rockets for what the gun is no use against.
	mech.master.firearm = {}
	bot:fight(25, { only = function() return false end, secondary = { every = 0, only = function() return true end } })
	bot.in_seat = nil
	game.step(1)
	t = u.master.input.input_data
	E.eq(t.throw, 1)
	E.eq(t.fire_button, 0, "the gun leaves it alone")
	bot:fight(false)
	bot:throw()
	game.step(3)
	E.eq(u.master.input.input_data.throw, 0, "a grenade asked for in a seat is dropped")
end)

test("charging_reads_an_enemys_aim_before_the_shot_and_a_bot_gets_out_of_the_line", function()
	local api, game, e = start()
	bot_world(game, e)
	with_turns()
	local hunter = game.enemies[1]
	hunter.rot = math.pi / 2
	hunter.settings = { enemy_info = {
		shoot_events = { { disable_fire = true, time = 0 }, { time = 3 }, { disable_fire = true, time = 0.1 }, { disable_fire = true, time = 2 } },
		shoot_effect = { particle = "effects/illuminate_hunter_beam" } } }
	E.eq(api.enemies.charging(hunter), nil, "not shooting")
	local shot = { has_started = true, is_firing = false, current_event_index = 1, current_event_timer = 1 }
	hunter.slave.enemy.shoot_event = shot
	local c = api.enemies.charging(hunter)
	E.eq(c.time, 2)
	E.eq(c.effect, "effects/illuminate_hunter_beam")
	E.eq(c.from.x, 3)
	E.eq(math.abs(c.to.x - (3 - 100)) < 1e-6 and math.abs(c.to.y) < 1e-6, true, "the full length along its front")
	hunter.slave.enemy.particle_end_position = { x = -20, y = 0, z = 0 }
	E.eq(api.enemies.charging(hunter).to.x, -20, "or what the line hits")
	local pad = rawget(_G, "ControllerSettings").pad
	pad[#pad + 1] = { func = "pressed", output_name = "dodge_pressed" }
	local bot = api.bots.add()
	local u = game.land(2, { x = -5, y = 0.5, z = 0 })
	E.eq(bot:avoid_shots(true), bot)
	game.step(1)
	local t = u.master.input.input_data
	E.eq(t.move.x, 0)
	E.eq(t.move.y, 1, "straight out to the side it stands on")
	E.eq(bot:avoiding(), true)
	E.eq(t.dodge_pressed == true, false, "no dive while there's time")
	shot.current_event_timer = 2.8
	local dove = 0
	for _ = 1, 10 do
		game.step(1)
		if u.master.input.input_data.dodge_pressed == true then dove = dove + 1 end
	end
	E.eq(dove, 2, "one dive just before the shot, a press held two frames")
	shot.is_firing = true
	E.eq(api.enemies.charging(hunter), nil, "firing")
	game.step(7)
	E.eq(bot:avoiding(), false)
	E.eq(u.master.input.input_data.move.y, 0, "back to its orders")
	shot.is_firing, shot.current_event_index = false, 3
	E.eq(api.enemies.charging(hunter), nil, "after the first shot")
	-- Out of the line, nothing to do.
	shot.current_event_index, shot.current_event_timer = 1, 0
	u.pos = { x = -5, y = 6, z = 0 }
	game.step(7)
	E.eq(bot:avoiding(), false)
	bot:avoid_shots(false)
end)

test("a_fighting_bot_fires_only_facing_the_target_and_a_mech_lines_up_its_arm", function()
	local api, game, e = start()
	bot_world(game, e)
	with_turns()
	local bot = api.bots.add()
	local u = game.land(2, { x = 4, y = 1, z = 0 })
	u.rot = 0 -- facing +y; the enemy is at (3, 0), down and to the left
	bot:fight(25)
	game.step(15)
	local t = u.master.input.input_data
	E.eq(t.fire_button, 0, "still turning")
	u.rot = 3 * math.pi / 4
	game.step(2)
	E.eq(t.fire_button, 1, "faces it now")
	-- In the exosuit: the gun sits 1 metre to the right of the middle and fires straight ahead.
	local mech = game.mech
	mech.pos, mech.rot = { x = 0, y = 0, z = 0 }, 0
	mech.settings.seat_info = { { name = "pilot", actor = "a_pilot" } }
	mech.master.firearm = {}
	game.masters.firearm = { [mech] = { state = { ray_source_offset = { x = 1, y = 0, z = 0 }, attach_node = 0 } } }
	u.pos = { x = 0, y = 0, z = 0 }
	game.enemies[1].pos = { x = 0, y = 10, z = 0 }
	game.me.pos = { x = 6, y = -6, z = 0 } -- out of the line of fire
	local cs = u.master.character
	cs.current_seat_unit, cs.current_seat_index = mech, 1
	bot.in_seat = nil
	game.step(1)
	t = u.master.input.input_data
	E.eq(t.fire_button, 0, "facing the enemy, the arm misses to the right")
	E.eq(t.aim.x < -0.05, true, "so it turns left a little")
	mech.rot = math.atan2(1, 10)
	game.step(1)
	E.eq(u.master.input.input_data.fire_button, 1, "the arm's line runs through it")
end)

test("a_driving_bot_eases_off_and_stops_near_a_point_instead_of_circling", function()
	local api, game, e = start()
	bot_world(game, e)
	with_turns()
	local bot = api.bots.add()
	local u = game.land(2, { x = 0, y = 0, z = 0 })
	local apc = game.apc
	apc.pos, apc.rot = { x = 0, y = 0, z = 0 }, 0
	apc.settings.vehicle_info = { vehicle_type = "apc" }
	apc.settings.seat_info = { { name = "driver", actor = "a_driver" } }
	apc.slave.seat = { seated_units = { u }, weapon_index_to_seat = {}, seat_weapon_units = {} }
	local cs = u.master.character
	cs.current_seat_unit, cs.current_seat_index = apc, 1
	bot:go_to({ x = 0, y = 30 })
	game.step(1)
	local t = u.master.input.input_data
	E.eq(t.fire_button, 1, "full throttle far off")
	bot:go_to({ x = 0, y = 6 })
	game.step(1)
	E.eq(t.fire_button > 0.3 and t.fire_button < 1, true, "easing off near it")
	bot:go_to({ x = 0, y = 3 })
	game.step(1)
	E.eq(t.fire_button, 0, "close enough")
	bot:go_to({ x = 0, y = -6 })
	game.step(1)
	E.eq(t.fire_button, 0, "just behind: taken as reached, no circle")
end)

test("the_nearest_free_bot_visits_a_unit_and_stands_still_while_it_is_wanted", function()
	local api, game, e = start()
	bot_world(game, e)
	local idle = { name = "CharacterStateIdle" }
	rawset(_G, "CharacterStateIdle", idle)
	local far, near = api.bots.add(), api.bots.add()
	local fu, nu = game.land(2, { x = 9, y = 0, z = 0 }), game.land(3, { x = 5, y = 0, z = 0 })
	fu.master.character.current_state, nu.master.character.current_state = idle, idle
	local place = { alive = true, owned = true, pos = { x = 0, y = 0, z = 0 }, master = {}, slave = {} }
	E.eq(api.bots.nearest(place.pos, 3), nil, "no one that close")
	E.eq(api.bots.nearest(place.pos, 20), near)
	E.eq(api.bots.nearest(place.pos, 20, function(b) return b ~= near end), far)
	local stay, came, done = true, 0, nil
	E.eq(near:visit(place, { reach = 1.5, arrive = function() came = came + 1 end, stay = function() return stay end },
		function(ok, why) done = { ok, why } end), true)
	E.eq(api.bots.nearest(place.pos, 20), far, "one on a visit isn't free")
	game.step(1)
	local t = nu.master.input.input_data
	E.eq(t.move.x < 0, true, "on the way")
	E.eq(came, 0)
	nu.pos = { x = 1, y = 0, z = 0 }
	near:reload()
	game.step(2)
	t = nu.master.input.input_data
	E.eq(came, 1)
	E.eq(select(2, near:visiting()), true)
	E.eq(t.move.x == 0 and t.aim.x == 0 and not t.reload_pressed, true, "still")
	stay = false
	game.step(1)
	E.eq(done[2], "done")
	E.eq(near:visiting(), false)
	E.eq(near:visit(place, { arrive = function() return false end }, function(ok, why) done = { ok, why } end), true)
	game.step(1)
	E.eq(done[2], "refused")
end)

test("a_bot_whose_own_reload_is_offered_takes_out_the_primary_to_pick_a_thing_up", function()
	local api, game, e = start()
	bot_world(game, e)
	local idle = { name = "CharacterStateIdle" }
	rawset(_G, "CharacterStateIdle", idle)
	rawset(_G, "CharacterStateInteract", { name = "CharacterStateInteract" })
	local bot = api.bots.add()
	local u = game.land(2, { x = 0, y = 0, z = 0 })
	u.master.character.current_state = idle
	local rifle = { alive = true, master = {}, slave = {} }
	local tube = { alive = true, master = {}, slave = {} }
	local inv = u.master.inventory
	inv.primary_weapon, inv.support_weapon, inv.current_weapon = rifle, tube, tube
	local eat = { alive = true, owned = true, pos = { x = 0.5, y = 0, z = 0 }, master = {}, slave = {} }
	u.master.interactor = { interactable_unit = u }
	E.eq(bot:use(eat), true)
	game.commands = {}
	game.step(2)
	local c = G.command(game, "inventory", "wield")
	E.eq(c and c.data.weapon, "primary_weapon", "the rifle comes out, so the game offers the thing")
	E.eq(bot:using(), eat, "still on the way to it")
end)

test("a_body_in_the_way_doesnt_block_a_shot_and_frozen_enemies_still_die", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add()
	local u = game.land(2, { x = 0, y = 0, z = 0 })
	local target = game.enemies[1]
	local body = { alive = true, master = {}, slave = { health = { is_dead = true } } }
	local wall = { alive = true, master = {}, slave = {} }
	local in_the_way = body
	rawset(_G, "Actor", { unit = function(a) return a end })
	local v3 = rawget(_G, "Vector3")
	v3.length = v3.length or function(v) return math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z) end
	rawget(_G, "PhysicsWorld").immediate_raycast = function()
		return { { nil, 1, nil, in_the_way }, { nil, 3, nil, target } }
	end
	game.state.world_proxy = { get_physics_world = function() return "pw" end }
	E.eq(bot:sees(target), true, "a dead body is no cover")
	in_the_way = wall
	E.eq(bot:sees(target), false, "a wall is")
	-- Frozen: the dead run their own update, the living don't.
	local ran = {}
	local dead_ctx = { state = { health_state = { is_dead = true } } }
	local live_ctx = { state = { health_state = { is_dead = false } } }
	local comp = {
		entity_manager = {
			has_entities = function() return true end,
			get_master_entities = function() return { dead = dead_ctx, live = live_ctx } end,
			get_slave_entities = function() return { dead = dead_ctx, live = live_ctx } end,
		},
		update_masters = function(_, m) for k in pairs(m) do ran[#ran + 1] = "m:" .. k end end,
		write_game_objects = function() end,
		update_slaves = function(_, s) for k in pairs(s) do ran[#ran + 1] = "s:" .. k end end,
	}
	local aux = rawget(_G, "EntityAux")
	local real = aux.get_component
	aux.get_component = function(name) if name == "enemy" then return comp end return real(name) end
	api.effects.set("freeze", true)
	e:frames(1)
	table.sort(ran)
	E.eq(table.concat(ran, ","), "m:dead,s:dead")
	api.effects.set("freeze", false)
	ran = {}
	e:frames(1)
	E.eq(#ran, 0, "unfrozen, the game's own update does it")
end)

-- API 1.37.0: using things, carrying, voice lines and the jump pack.

local function char_states(names)
	local S = {}
	for _, n in ipairs(names) do
		S[n] = { name = n }
		rawset(_G, n, S[n])
	end
	return S
end

test("a_bot_uses_a_thing_once_the_game_offers_it_and_usables_lists_them", function()
	local api, game, e = start()
	bot_world(game, e)
	local S = char_states({ "CharacterStateIdle", "CharacterStateInteract" })
	local sample = { alive = true, owned = true, pos = { x = 10, y = 1, z = 0 }, master = {}, slave = {} }
	local box = { alive = true, owned = true, pos = { x = 40, y = 1, z = 0 }, master = {}, slave = {} }
	game.slaves.research_sample_pickup = { [sample] = { state = { enabled = true } } }
	game.slaves.ammo_pickup = { [box] = { state = { enabled = false } } }
	local near = api.bots.usables({ x = 1, y = 1 }, 15)
	E.eq(#near, 1, "within the radius")
	E.eq(near[1].unit, sample)
	E.eq(near[1].kind, "research_sample_pickup")
	E.eq(near[1].enabled, true)
	local all = api.bots.usables({ x = 1, y = 1 }, 100)
	E.eq(#all, 2)
	E.eq(all[2].enabled, false, "the game lets no one use it now")
	E.eq(#api.bots.usables({ x = 1, y = 1 }, 100, { "ammo_pickup" }), 1, "only the kinds asked for")
	local bot = api.bots.add()
	E.eq(select(2, bot:use(sample)), "no_avatar")
	local u = game.land(2, { x = 1, y = 1, z = 0 })
	u.master.interactor = {}
	local cs = u.master.character
	cs.current_state = S.CharacterStateIdle
	game.step(1)
	local t = u.master.input.input_data
	E.eq(select(2, bot:use(nil)), "no_target")
	local done
	E.eq(bot:use(sample, function(ok, why) done = { ok, why } end), true)
	E.eq(bot:using(), sample)
	game.step(1)
	E.eq(t.move.x, 1, "walks to it")
	E.eq(t.interact, false)
	u.pos = { x = 9.5, y = 1, z = 0 }
	game.step(1)
	E.eq(t.move.x, 0.6, "within reach, a step onto it while the game offers nothing")
	E.eq(t.interact, false, "no press before the game offers it")
	u.master.interactor.interactable_unit = sample
	game.step(1)
	E.eq(t.interact, true, "pressed once offered")
	E.eq(t.aim.x, 1, "facing it")
	cs.current_state = S.CharacterStateInteract
	game.step(1)
	E.eq(done and done[1], true)
	E.eq(done[2], "used")
	E.eq(bot:using(), false)
	-- A thing the game never offers this bot: an ammo box with the bot's ammo full.
	cs.current_state = S.CharacterStateIdle
	u.master.interactor.interactable_unit = nil
	box.pos = { x = 10, y = 1, z = 0 }
	bot:use(box, { reach = 1 }, function(ok, why) done = { ok, why } end)
	game.step(160)
	E.eq(done[1], false)
	E.eq(done[2], "not_offered")
	-- A thing that goes before the bot gets there.
	box.pos = { x = 40, y = 1, z = 0 }
	bot:use(box, function(ok, why) done = { ok, why } end)
	box.alive = false
	game.step(1)
	E.eq(done[2], "gone")
	E.eq(bot:cancel_use(), false, "nothing to cancel")
end)

test("a_bot_in_a_mech_keeps_its_rockets_for_armor_and_never_holds_them_for_a_grenade", function()
	local api, game, e = start()
	bot_world(game, e)
	with_turns()
	local S = char_states({ "CharacterStateIdle", "CharacterStateThrow" })
	local bot = api.bots.add()
	local u = game.land(2, { x = 4, y = 1, z = 0 })
	local cs = u.master.character
	cs.current_state = S.CharacterStateIdle
	u.master.inventory.num_grenades = 2
	local mech = game.mech
	mech.settings.vehicle_info.has_grenade_launcher = true
	mech.settings.seat_info = { { name = "pilot", actor = "a_pilot" } }
	mech.rot = 3 * math.pi / 4
	-- A grenade order from before the bot got in: dropped, the rockets untouched.
	local done
	E.eq(bot:throw_at({ x = 4, y = 11 }, function(ok, why) done = { ok, why } end), true)
	cs.current_seat_unit, cs.current_seat_index = mech, 1
	local held = 0
	for _ = 1, 60 do
		game.step(1)
		if u.master.input.input_data.throw == 1 then held = held + 1 end
	end
	E.eq(held, 0, "no throw held in the seat")
	E.eq(done and done[2], "interrupted")
	E.eq(select(2, bot:throw_at({ x = 4, y = 11 })), "seated")
	local armored = false
	bot.armored = function() return armored end
	bot:fight(25, { secondary = { every = 0, only = "armored" } })
	game.step(2)
	E.eq(u.master.input.input_data.throw, 0, "not at what the gun gets through")
	armored = true
	game.step(2)
	E.eq(u.master.input.input_data.throw, 1, "at armor")
	bot:fight(false)
end)

test("a_bot_using_a_thing_presses_only_on_it", function()
	local api, game, e = start()
	bot_world(game, e)
	local calls = {}
	rawset(_G, "CharacterComponent", { handle_interact = function(_, unit) calls[#calls + 1] = unit end })
	rawget(_G, "require")("lua/network/network_global")
	local CC = rawget(_G, "CharacterComponent")
	local bot = api.bots.add()
	local u = game.land(2, { x = 1, y = 1, z = 0 })
	game.step(1)
	local sample = { alive = true, owned = true, pos = { x = 2, y = 1, z = 0 }, master = {}, slave = {} }
	local other = { alive = true, owned = true, pos = { x = 2, y = 1, z = 0 }, master = {}, slave = {} }
	u.master.interactor = { interactable_unit = other, interactable_component = "weapon_pickup" }
	CC.handle_interact(CC, u, {})
	E.eq(#calls, 1, "a pickup goes ahead and starts the cooldown")
	bot:use(sample)
	u.master.interactor = { interactable_unit = sample, interactable_component = "weapon_pickup" }
	CC.handle_interact(CC, u, {})
	E.eq(#calls, 2, "the pickup it was sent to goes ahead of the cooldown")
	u.master.interactor = { interactable_unit = other, interactable_component = "ammo_pickup" }
	CC.handle_interact(CC, u, {})
	E.eq(#calls, 2, "a press on something else is held back")
end)

test("a_bot_says_a_voice_line_and_drops_what_it_carries", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add()
	E.eq(select(2, bot:say("yes")), "no_avatar")
	local u = game.land(2, { x = 1, y = 1, z = 0 })
	u.owned = true
	E.eq(select(2, bot:say("hello")), "bad_word")
	game.commands = {}
	E.eq(bot:say("stay"), true)
	local c = G.command(game, "customization", "communication_event")
	E.eq(c and c.data.event, "stay")
	E.eq(c.unit, u)
	E.eq(bot:carrying(), nil)
	E.eq(select(2, bot:drop()), "not_carrying")
	local drive = { alive = true }
	u.master.character.current_carry_unit = drive
	E.eq(bot:carrying(), drive)
	game.commands = {}
	E.eq(bot:drop(), true)
	E.eq(G.command(game, "character", "drop_carry").unit, u)
end)

test("a_bot_jumps_with_a_jump_pack_along_a_direction", function()
	local api, game, e = start()
	bot_world(game, e)
	local S = char_states({ "CharacterStateIdle", "CharacterStateJump" })
	local bot = api.bots.add()
	local u = game.land(2, { x = 1, y = 1, z = 0 })
	local cs, inv = u.master.character, u.master.inventory
	cs.current_state = S.CharacterStateIdle
	game.step(1)
	local t = u.master.input.input_data
	E.eq(select(2, bot:jump({ x = 1, y = 0 })), "no_jump_pack")
	local fuel = { num_uses = 0 }
	local pack = { alive = true, owned = true, master = { ammo_backpack = fuel }, slave = {}, settings = { backpack_info = { enables_jump = true } } }
	inv.backpack = pack
	E.eq(select(2, bot:jump({ x = 1, y = 0 })), "no_fuel")
	fuel.num_uses = 60
	E.eq(select(2, bot:jump({ x = 0, y = 0 })), "bad_direction")
	local done
	E.eq(bot:jump({ x = 0, y = 3 }, function(ok, why) done = { ok, why } end), true)
	E.eq(bot:jumping(), true)
	E.eq(select(2, bot:jump({ x = 1, y = 0 })), "jumping")
	game.step(1)
	E.eq(t.dodge_pressed, true, "dodge with a jump pack is a jump")
	E.eq(t.move.y, 1, "along the way asked")
	cs.current_state = S.CharacterStateJump
	game.step(3)
	E.eq(done, nil, "in the air")
	cs.current_state = S.CharacterStateIdle
	game.step(1)
	E.eq(done and done[1], true)
	E.eq(done[2], "landed")
	E.eq(bot:jumping(), false)
	-- The game refuses a jump with no room ahead: the state never comes.
	bot:jump({ x = 1, y = 0 }, function(ok, why) done = { ok, why } end)
	game.step(80)
	E.eq(done[1], false)
	E.eq(done[2], "refused")
end)

-- API Next: terminals, deliveries, team ammo, reinforcing, the shuttle, satchels, hazards, hold areas.

test("a_bot_works_a_terminal_one_arrow_a_frame_and_one_press_a_frame", function()
	local api, game, e = start()
	bot_world(game, e)
	local S = char_states({ "CharacterStateIdle", "CharacterStateInteractObjective" })
	rawget(_G, "ControllerSettings").pad[#rawget(_G, "ControllerSettings").pad + 1] = { func = "pressed", output_name = "stratagem_up" }
	for _, d in ipairs({ "down", "left", "right" }) do
		rawget(_G, "ControllerSettings").pad[#rawget(_G, "ControllerSettings").pad + 1] = { func = "pressed", output_name = "stratagem_" .. d }
	end
	local bot = api.bots.add()
	local u = game.land(2, { x = 1, y = 1, z = 0 })
	local cs = u.master.character
	cs.current_state = S.CharacterStateIdle
	u.master.interactor = {}
	local term = { alive = true, owned = true, pos = { x = 1.5, y = 1, z = 0 }, master = {}, slave = { objective_interact_object = {} } }
	local st = { mission_state = "pending", enabled = true, event_duration = 0, progress = 0, current_stage_index = 1,
		current_stage = { interact_type = "combo", combo = { "up", "left", "up" } } }
	game.step(1)
	E.eq(select(2, bot:operate(term)), "not_owned", "another machine runs it")
	game.masters.objective_interact_object = { [term] = { state = st } }
	E.eq(select(2, bot:operate({ alive = true, pos = { x = 0, y = 0, z = 0 }, master = {}, slave = {} })), "no_target")
	local done
	E.eq(bot:operate(term, { arrow_gap = 0 }, function(ok, why) done = { ok, why } end), true)
	local t = u.master.input.input_data
	game.step(1)
	E.eq(t.interact, false, "no press before the game offers it")
	u.master.interactor.interactable_unit = term
	game.step(1)
	E.eq(t.interact, true, "the first press")
	cs.current_state = S.CharacterStateInteractObjective
	cs.current_interact_objective_unit = term
	st.interacting_unit = u
	game.step(1)
	E.eq(t.stratagem_up, true, "the first arrow")
	E.eq(t.interact, false)
	game.step(1)
	E.eq(t.stratagem_up, false, "one frame, then it waits for the game to count it")
	E.eq(t.stratagem_left, false)
	st.progress = 1
	game.step(1)
	E.eq(t.stratagem_left, true, "the next arrow once the first counted")
	game.step(1)
	E.eq(t.stratagem_left, false)
	-- An arrow counted wrong: the code back at its start, and entered again.
	st.progress = 0
	game.step(1)
	E.eq(t.stratagem_up, true, "from the start")
	E.eq(select(3, bot:operating()), "combo")
	-- A mash stage: one press a frame, at the rate asked.
	st.current_stage_index, st.progress = 2, 0
	st.current_stage = { interact_type = "buttonmash", target_interacts = 6 }
	local presses = 0
	for _ = 1, 60 do
		game.step(1)
		if t.interact then presses = presses + 1 end
		E.eq(t.move.x, 0, "the sticks stay at rest")
	end
	E.eq(presses >= 6 and presses <= 10, true, "about 8 a second: " .. presses)
	-- An event between stages: the bot stands by.
	st.event_duration = 3
	game.step(10)
	E.eq(t.interact, false)
	st.event_duration = 0
	game.commands = {}
	st.mission_state = "complete"
	game.step(1)
	E.eq(done and done[1], true)
	E.eq(done[2], "complete")
	E.eq(G.command(game, "character", "exit_interact_objective").unit, u, "steps out at the end")
	-- Someone else at it.
	st.mission_state = "pending"
	cs.current_state = S.CharacterStateIdle
	cs.current_interact_objective_unit = nil
	st.interacting_unit = game.me
	bot:operate(term, function(ok, why) done = { ok, why } end)
	game.step(1)
	E.eq(done[2], "busy")
end)

test("a_wrong_arrow_count_stops_operate_and_a_carry_stage_asks_for_deliver", function()
	local api, game, e = start()
	bot_world(game, e)
	local S = char_states({ "CharacterStateIdle", "CharacterStateInteractObjective" })
	local pad = rawget(_G, "ControllerSettings").pad
	for _, d in ipairs({ "up", "down", "left", "right" }) do pad[#pad + 1] = { func = "pressed", output_name = "stratagem_" .. d } end
	local bot = api.bots.add()
	local u = game.land(2, { x = 1, y = 1, z = 0 })
	local cs = u.master.character
	local term = { alive = true, owned = true, pos = { x = 1.5, y = 1, z = 0 }, master = {}, slave = { extract_beacon = {} } }
	local st = { enabled = true, progress = 0, combo = { "down", "down", "up" }, interacting_unit = u }
	game.masters.extract_beacon = { [term] = { state = st } }
	cs.current_state, cs.current_interact_objective_unit = S.CharacterStateInteractObjective, term
	local done
	bot:operate(term, { tries = 2, arrow_gap = 0 }, function(ok, why) done = { ok, why } end)
	game.step(1)
	st.progress = 2
	game.step(2)
	st.progress = 0
	game.step(2)
	st.progress = 2
	game.step(2)
	st.progress = 0
	game.step(2)
	E.eq(done and done[2], "wrong_code")
	-- The beacon is done once its code is in.
	st.progress, st.activated = 3, true
	E.eq(select(2, bot:operate(term)), "complete")
	-- A terminal stage that asks for carried things.
	local t2 = { alive = true, owned = true, pos = { x = 1.5, y = 1, z = 0 }, master = {}, slave = { objective_interact_object = {} } }
	game.masters.objective_interact_object = { [t2] = { state = { mission_state = "pending", enabled = true, event_duration = 0, progress = 0,
		current_stage_index = 3, current_stage = { interact_type = "carry_units" }, interacting_unit = u } } }
	cs.current_interact_objective_unit = t2
	bot:operate(t2, function(ok, why) done = { ok, why } end)
	game.step(1)
	E.eq(done[2], "needs_carry")
end)

test("a_forced_use_tells_the_interactor_the_thing_and_an_actor_of_its_own", function()
	local api, game, e = start()
	bot_world(game, e)
	local S = char_states({ "CharacterStateIdle", "CharacterStateInteract" })
	local units = rawget(_G, "Unit")
	units.num_actors = function(x) return x.actors and #x.actors or 0 end
	units.actor = function(x, i) return x.actors[i + 1] end
	local bot = api.bots.add()
	local u = game.land(2, { x = 1, y = 1, z = 0 })
	u.master.character.current_state = S.CharacterStateIdle
	u.master.interactor = {}
	local box = { alive = true, owned = true, pos = { x = 1.6, y = 1, z = 0 }, master = {}, slave = { ammo_pickup = {} }, actors = { "box actor" } }
	game.commands = {}
	bot:use(box, { force = true })
	game.step(2)
	local c = G.command(game, "interactor", "force_interaction")
	E.eq(c and c.data.interactable_unit, box, "no wait for the game to offer it")
	E.eq(c.data.interactable_component, "ammo_pickup")
	E.eq(c.data.interactable_actor, "box actor")
	local done
	local bare = { alive = true, owned = true, pos = { x = 1.6, y = 1, z = 0 }, master = {}, slave = { ammo_pickup = {} }, actors = {} }
	bot:use(bare, { force = true }, function(ok, why) done = { ok, why } end)
	game.step(2)
	E.eq(done and done[2], "not_usable", "a thing with no actor")
end)

test("a_bot_loads_a_teammates_launcher_and_takes_ammo_by_the_games_own_rule", function()
	local api, game, e = start()
	bot_world(game, e)
	local S = char_states({ "CharacterStateIdle", "CharacterStateInteract" })
	local bot = api.bots.add()
	local u = game.land(2, { x = 1, y = 1, z = 0 })
	u.master.character.current_state = S.CharacterStateIdle
	u.master.interactor = {}
	local answer = nil
	local mate = { alive = true, owned = true, pos = { x = 2, y = 1, z = 0 }, master = { inventory = {} }, slave = {} }
	mate.slave.interactable_character = { can_interact = function(who) E.eq(who, u) return answer end, interact_info_name = "x" }
	E.eq(select(2, bot:load(game.me)), "no_target", "no interactable on that unit")
	E.eq(select(2, bot:load(mate)), "not_loadable")
	answer = "assisted_reload"
	E.eq(bot:load(mate), true)
	E.eq(mate.slave.interactable_character.interact_info_name, "x", "the prompt is left as it was")
	E.eq(bot:using(), mate)
	bot:cancel_use()
	-- Ammo: a teammate's ammo backpack, by the same rule, and the bot's own only with the weapon empty.
	local lsm = rawget(_G, "LuaSettingsManager")
	local real = lsm.get_settings_by_unit
	local pack = { alive = true, owned = true, master = {}, slave = {} }
	lsm.get_settings_by_unit = function(self, x) if x == pack then return { backpack_info = { self_service = true } } end return real(self, x) end
	E.eq(select(2, bot:take_ammo(mate)), "no_ammo_pack")
	mate.master.inventory.backpack = pack
	E.eq(select(2, bot:take_ammo(mate)), "not_needed", "the game wouldn't refill this bot")
	answer = "self_service_reload"
	E.eq(bot:take_ammo(mate), true)
	bot:cancel_use()
	u.slave.interactable_character = { can_interact = function() return nil end }
	u.master.inventory.backpack = pack
	E.eq(select(2, bot:take_ammo()), "not_needed", "a weapon with a magazine left")
	lsm.get_settings_by_unit = real
end)

test("a_bot_delivers_a_carried_thing_to_the_nearest_drop_off", function()
	local api, game, e = start()
	bot_world(game, e)
	local S = char_states({ "CharacterStateIdle", "CharacterStateCarry" })
	local units = rawget(_G, "Unit")
	units.node = function() return 2 end
	local bot = api.bots.add()
	local u = game.land(2, { x = 1, y = 1, z = 0 })
	local cs = u.master.character
	cs.current_state = S.CharacterStateIdle
	u.master.interactor = {}
	local drive = { alive = true, owned = true, pos = { x = 2, y = 1, z = 0 }, master = {}, slave = { objective_carry_object = {} } }
	local cst = { mission_state = "pending" }
	game.masters.objective_carry_object = { [drive] = { state = cst } }
	game.slaves.objective_carry_object = { [drive] = { state = cst } }
	local spot = { alive = true, owned = true, pos = { x = 21, y = 1, z = 0 }, master = {}, slave = {} }
	game.slaves.droppoint = { [spot] = { state = {}, settings = { droppoint_info = { droppoint_joints = { "j1" } } } } }
	local offs = api.mission.drop_offs(drive)
	E.eq(#offs, 1)
	E.eq(offs[1].kind, "droppoint")
	E.eq(offs[1].position.x, 21)
	E.eq(select(2, bot:deliver(spot)), "no_target", "not a thing to carry")
	local done
	E.eq(bot:deliver(drive, function(ok, why) done = { ok, why } end), true)
	E.eq(select(2, bot:delivering()), "pick")
	u.master.interactor.interactable_unit = drive
	game.step(3)
	E.eq(u.master.input.input_data.interact, true, "picks it up")
	cs.current_state, cs.current_carry_unit = S.CharacterStateCarry, drive
	cst.carrier = u
	game.step(2)
	E.eq(select(2, bot:delivering()), "walk")
	E.eq(u.master.input.input_data.move.x, 1, "walks it to the drop point")
	u.pos = { x = 20.5, y = 1, z = 0 }
	game.commands = {}
	game.step(1)
	E.eq(G.command(game, "character", "drop_carry").unit, u, "puts it down there")
	cs.current_state, cs.current_carry_unit, cst.carrier = S.CharacterStateIdle, nil, nil
	game.step(5)
	E.eq(done, nil, "waits for the game to count it")
	cst.mission_state = "complete"
	game.step(1)
	E.eq(done and done[1], true)
	E.eq(done[2], "delivered")
	-- Down too far from where the game counts it.
	cst.mission_state = "pending"
	cs.current_state, cs.current_carry_unit = S.CharacterStateCarry, drive
	bot:deliver(drive, { x = 20.5, y = 1 }, function(ok, why) done = { ok, why } end)
	game.step(2)
	cs.current_state, cs.current_carry_unit = S.CharacterStateIdle, nil
	game.step(200)
	E.eq(done[2], "not_delivered")
end)

test("extraction_reads_the_beacon_and_shuttle_and_a_bot_boards_at_the_door", function()
	local api, game, e = start()
	bot_world(game, e)
	E.eq(api.mission.extraction(), nil, "nothing called yet")
	local bot = api.bots.add()
	local u = game.land(2, { x = 1, y = 1, z = 0 })
	E.eq(select(2, bot:board()), "no_shuttle")
	local beacon = { alive = true, owned = true, pos = { x = 5, y = 5, z = 0 }, master = {}, slave = {} }
	game.slaves.extract_beacon = { [beacon] = { state = {} } }
	game.masters.extract_beacon = { [beacon] = { state = { enabled = true, activated = true, progress = 6, combo = { 1, 2, 3, 4, 5, 6 }, extraction_timer = 42 } } }
	local lz = { alive = true, owned = true, pos = { x = 30, y = 5, z = 0 }, master = {}, slave = {} }
	local lst = { shuttle_state = 4, active_lz = lz, shuttle_position = { x = 30, y = 5, z = 0 }, avatars_in_dropship = 0 }
	game.slaves.objective_extract_lz = { [lz] = { state = lst } }
	local ex = api.mission.extraction()
	E.eq(ex.beacon.activated, true)
	E.eq(ex.beacon.code_length, 6)
	E.eq(ex.beacon.countdown, 42)
	E.eq(ex.shuttle.state, 4)
	E.eq(ex.shuttle.landed, false)
	E.eq(ex.shuttle.position.x, 30)
	local done
	E.eq(bot:board(function(ok, why) done = { ok, why } end), true)
	game.step(1)
	E.eq(u.master.input.input_data.move.x > 0.9, true, "walks to the landing zone")
	u.pos = { x = 30, y = 4, z = 0 }
	game.step(1)
	E.eq(u.master.input.input_data.move.y < 0, true, "steps off the spot it comes down on")
	lst.shuttle_state, lst.abandon_timer = 6, 20
	E.eq(api.mission.extraction().shuttle.time_left, 20)
	local comp = { extracted_units = {} }
	local aux = rawget(_G, "EntityAux")
	local real = aux.get_component
	aux.get_component = function(name) if name == "objective_extract_lz" then return comp end return real(name) end
	comp.extracted_units[u] = true
	game.step(1)
	E.eq(done and done[1], true)
	E.eq(done[2], "aboard")
	E.eq(api.mission.aboard(u), true)
	comp.extracted_units[u] = nil
	bot:board(function(ok, why) done = { ok, why } end)
	lst.shuttle_state = 7
	game.step(1)
	E.eq(done[2], "left")
	aux.get_component = real
end)

test("a_bot_boards_the_landed_shuttle_from_a_few_metres_through_the_games_own_boarding", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add()
	local u = game.land(2, { x = 1, y = 1, z = 0 })
	local shuttle = { alive = true }
	local lz = { alive = true, owned = true, pos = { x = 30, y = 5, z = 0 }, master = {}, slave = {} }
	local lst = { shuttle_state = 6, shuttle = shuttle, active_lz = lz, shuttle_position = { x = 30, y = 5, z = 0 }, avatars_in_dropship = 0 }
	local ctx = { state = lst }
	game.slaves.objective_extract_lz = { [lz] = ctx }
	local got
	local comp = { extracted_units = {} }
	function comp.overlap_callback_extract_players(self, args, actors)
		got = { args = args, actor = actors[1] }
		self.extracted_units[actors[1].of] = true
	end
	local aux = rawget(_G, "EntityAux")
	local real = aux.get_component
	aux.get_component = function(name) if name == "objective_extract_lz" then return comp end return real(name) end
	local units = rawget(_G, "Unit")
	units.num_actors = function() return 1 end
	units.actor = function(unit, i) return { of = unit, index = i } end
	local door = api.mission.extraction().shuttle.door
	E.eq(select(2, api.mission.board(u)), "too_far")
	local done
	E.eq(bot:board(function(ok, why) done = { ok, why } end), true)
	u.pos = { x = door.x + 3, y = door.y, z = 0 }
	game.step(1)
	E.eq(done and done[1], true, "aboard from 3 metres")
	E.eq(got.args[1], lz)
	E.eq(got.args[2], ctx, "the landing zone and its state, as the game passes them")
	E.eq(got.actor.index, 0)
	E.eq(select(2, api.mission.board(u)), "aboard")
	lst.shuttle_state = 5
	comp.extracted_units[u] = nil
	E.eq(select(2, api.mission.board(u)), "no_shuttle", "not before it lands")
	aux.get_component = real
end)

test("a_bot_reinforces_only_with_someone_to_bring_back", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add()
	game.land(2, { x = 1, y = 1, z = 0 })
	E.eq(#api.bots.dead(), 0)
	E.eq(select(2, bot:reinforce()), "no_one_dead")
	local second = api.bots.add({ name = "Second" })
	E.eq(second.kind, "player")
	local dead = api.bots.dead()
	E.eq(#dead, 1, "a record with no body that hasn't left counts, as the game counts it")
	E.eq(dead[1].bot, second)
	E.eq(dead[1].name, "Second")
	-- With someone to bring back, it's the reinforce stratagem's call.
	local ok, why = bot:reinforce({ x = 3, y = 3 })
	E.eq(ok == true or why == "not_held", true, tostring(why))
end)

test("a_bot_sets_off_its_satchel_charges_with_the_satchel_in_hand", function()
	local api, game, e = start()
	bot_world(game, e)
	local S = char_states({ "CharacterStateIdle" })
	local bot = api.bots.add()
	local u = game.land(2, { x = 1, y = 1, z = 0 })
	u.master.character.current_state = S.CharacterStateIdle
	local inv = u.master.inventory
	local rifle = { alive = true, master = {}, slave = {} }
	inv.primary_weapon, inv.current_weapon = rifle, rifle
	E.eq(select(2, bot:detonate()), "no_satchel")
	E.eq(bot:charges_out(), nil)
	local tw = { child_units = {} }
	local satchel = { alive = true, master = { throwable_weapon = tw }, slave = {} }
	inv.support_weapon = satchel
	E.eq(select(2, bot:detonate()), "none_out")
	tw.child_units = { "a", "b" }
	E.eq(bot:charges_out(), 2)
	game.commands = {}
	E.eq(bot:detonate(), true)
	game.step(1)
	E.eq(G.command(game, "inventory", "wield").data.weapon, "support_weapon", "the satchel comes out first")
	inv.current_weapon = satchel
	local pressed = 0
	for _ = 1, 40 do
		game.step(1)
		if u.master.input.input_data.reload_pressed then pressed = pressed + 1 end
	end
	E.eq(pressed, 1, "one frame of reload")
end)

test("hazards_list_mines_fires_and_armed_hellbombs_and_areas_list_hold_zones", function()
	local api, game = start()
	local mine = { alive = true, owned = true, pos = { x = 3, y = 1, z = 0 }, master = {}, slave = {} }
	local fire = { alive = true, owned = true, pos = { x = 6, y = 1, z = 0 }, master = {}, slave = {} }
	local bomb = { alive = true, owned = true, pos = { x = 9, y = 1, z = 0 }, master = {}, slave = {} }
	local far = { alive = true, owned = true, pos = { x = 90, y = 1, z = 0 }, master = {}, slave = {} }
	game.slaves.mine = { [mine] = { state = { armed = true }, settings = { explosive_info = { blast_radius = 5 } } },
		[far] = { state = {}, settings = { explosive_info = { blast_radius = 5 } } } }
	game.slaves.spawn_area_effect = { [fire] = { state = { explosive_info = { blast_radius = 3 }, time_until_end = 12, field_active = true } } }
	game.slaves.hellbomb = { [bomb] = { state = { is_armed = true, detonation_timer = 4 } } }
	local h = api.bots.hazards({ x = 1, y = 1 }, 30)
	E.eq(#h, 3)
	E.eq(h[1].kind, "mine")
	E.eq(h[1].radius, 5)
	E.eq(h[1].active, true)
	E.eq(h[2].kind, "fire")
	E.eq(h[2].time_left, 12)
	E.eq(h[3].kind, "hellbomb")
	E.eq(h[3].time_left, 4)
	E.eq(#api.bots.hazards({ x = 1, y = 1 }, 30, { "fire" }), 1)
	local hold = { alive = true, owned = true, pos = { x = 40, y = 1, z = 0 }, master = {}, slave = {} }
	local st = { mission_state = "pending", percent_done = 0.25, num_characters_in_radius = 1, num_characters = 3, current_stage = { hold_radius = 8 } }
	game.slaves.objective_hold_object = { [hold] = { state = st } }
	game.masters.objective_hold_object = { [hold] = { state = st } }
	local a = api.mission.areas()
	E.eq(#a, 1)
	E.eq(a[1].kind, "hold")
	E.eq(a[1].radius, 8)
	E.eq(a[1].done, 0.25)
	E.eq(a[1].inside, 1)
end)

test("use_weapon_can_walk_on_the_orders_and_rest_the_weapon_afterwards", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add()
	local enemy = game.enemies[1]
	local u = game.land(2, { x = 3, y = 5, z = 0 })
	game.step(1)
	local t = u.master.input.input_data
	local inv = u.master.inventory
	local function gun(ws) return { alive = true, owned = true, master = { weapon = ws }, slave = {} } end
	local rifle = gun({ reloadable = true, rounds = 30, num_mags = 3 })
	local tube = gun({ reloadable = true, rounds = 1, num_mags = 2, fully_automatic = false })
	inv.primary_weapon, inv.support_weapon, inv.current_weapon = rifle, tube, tube
	rawget(_G, "EntityAux").state_master_interface = function(unit, i) return i == "weapon" and unit.master.weapon or nil end
	bot:go_to({ x = 30, y = 5 })
	local done
	E.eq(bot:use_weapon("support", enemy, { move = true, rest = 5 }, function(ok, why) done = { ok, why } end), true)
	game.step(1)
	E.eq(t.move.x, 1, "walks on while it aims")
	E.eq(t.fire_button, 1)
	E.eq(t.aim.y, -1)
	tube.master.weapon.is_reloading = true
	game.step(1)
	E.eq(t.aim.x == 0 and t.aim.y == 0, true, "faces the walk through a reload")
	tube.master.weapon.is_reloading, tube.master.weapon.rounds = false, 0
	tube.master.weapon.is_reloading = false
	game.commands = {}
	tube.master.weapon.rounds = 0
	game.step(1)
	tube.master.weapon.rounds = 1
	bot:cancel_weapon()
	game.step(1)
	E.eq(done and done[2], "cancelled")
	E.eq(bot:resting("support") > 4, true, "it fired, so it rests")
	E.eq(select(2, bot:use_weapon("support", enemy)), "resting")
	game.commands = {}
	game.step(1)
	local c = G.command(game, "inventory", "wield")
	E.eq(c and c.data.weapon, "primary_weapon", "put away even though it was out before")
	-- fight's weapon waits out the rest.
	inv.current_weapon = rifle
	bot:fight(25, { weapon = "support" })
	game.commands = {}
	game.step(30)
	E.eq(G.command(game, "inventory", "wield"), nil, "not taken out while it rests")
	game.step(320)
	E.eq(bot:resting("support"), false)
	E.eq(G.command(game, "inventory", "wield").data.weapon, "support_weapon", "back once rested")
	E.eq(bot:resting("knife"), false)
end)

test("a_bot_out_of_the_camera_stays_out_and_comes_back_on_true", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add({ free_camera = true })
	E.eq(bot:in_camera(), false)
	local u = game.land(2, { x = 1, y = 1, z = 0 })
	u.master.camera_target = { active = true }
	u.master.mover = { keep_inside_screen = true }
	game.commands = {}
	game.step(1)
	E.eq(G.command(game, "camera_target", "deactivate").unit, u, "out of the framing")
	local c = G.command(game, "mover", "keep_inside_screen")
	E.eq(c and c.data, false, "and off the leash")
	u.master.camera_target.active, u.master.mover.keep_inside_screen = false, false
	game.commands = {}
	game.step(5)
	E.eq(#game.commands, 0, "nothing more while it stays out")
	-- A seat or a reinforcement switches the target on again; the bot goes out once more.
	u.master.camera_target.active = true
	game.step(1)
	E.eq(G.command(game, "camera_target", "deactivate") ~= nil, true)
	u.master.camera_target.active = false
	game.commands = {}
	E.eq(bot:camera(true), bot)
	E.eq(bot:in_camera(), true)
	E.eq(G.command(game, "camera_target", "activate").unit, u)
	E.eq(G.command(game, "mover", "keep_inside_screen").data, true)
end)

test("operate_tells_the_interactor_the_terminal_when_the_game_offers_nothing", function()
	local api, game, e = start()
	bot_world(game, e)
	local S = char_states({ "CharacterStateIdle", "CharacterStateInteractObjective" })
	local units = rawget(_G, "Unit")
	units.num_actors = function(x) return x.actors and #x.actors or 0 end
	units.actor = function(x, i) return x.actors[i + 1] end
	local bot = api.bots.add()
	local u = game.land(2, { x = 1, y = 1, z = 0 })
	u.master.character.current_state = S.CharacterStateIdle
	u.master.interactor = {}
	local term = { alive = true, owned = true, pos = { x = 1.5, y = 1, z = 0 }, master = {}, slave = { objective_interact_object = {} }, actors = { "panel" } }
	game.masters.objective_interact_object = { [term] = { state = { mission_state = "pending", enabled = true, event_duration = 0, progress = 0,
		current_stage_index = 1, current_stage = { interact_type = "buttonmash", target_interacts = 3 } } } }
	bot:operate(term)
	game.commands = {}
	game.step(60)
	E.eq(G.command(game, "interactor", "force_interaction"), nil, "a moment for the game to offer it")
	game.step(100)
	local c = G.command(game, "interactor", "force_interaction")
	E.eq(c and c.data.interactable_unit, term, "then the interactor is told")
	E.eq(c.data.interactable_component, "objective_interact_object")
	E.eq(c.data.interactable_actor, "panel")
end)

-- Hiding the game's stratagems.
local function hide_world(e)
	local s = rawget(_G, "LoadoutSettings")
	s.default_loadout.stratagems = { "stratagem_reinforce", "stratagem_resupply", "stratagem_mortar" }
	s.default_loadouts = { { stratagems = { "stratagem_reinforce", "stratagem_resupply" } }, { stratagems = { "stratagem_mortar" } } }
	local function item(name) return { name = name } end
	local function group(...)
		local items = {}
		for i, name in ipairs({ ... }) do items[i] = item(name) end
		return { name = "g", items = items }
	end
	rawset(_G, "MenuScreenArmoryUnlocks", { on_enter = function(self)
		self.available_items = { stratagems = { groups = { group("stratagem_resupply", "stratagem_mortar"), group("stratagem_resupply"), group("stratagem_jumppack") } } }
	end })
	local seen
	rawset(_G, "MenuScreenLoadout", { setup_loadout = function(self, slot)
		seen = rawget(_G, "SaveManager"):user_get("loadouts")
		self.parent.players[slot].available_items = { stratagems = { groups = {
			{ name = "stratagem_resupply", item_index = 1, items = { item("stratagem_resupply") } },
			{ name = "stratagem_mortar", item_index = 1, items = { item("stratagem_mortar") } },
			{ name = "stratagem_jumppack", item_index = 1, items = { item("stratagem_jumppack") } } } } }
	end })
	rawset(_G, "InventoryComponent", { set_loadout = function(self, unit, state) state.stratagems = { { id = 1 }, { id = 5 }, { id = 6 } } end })
	hooked(e)
	return function() return seen end
end

test("a_hidden_stratagem_leaves_the_arsenal_and_the_loadout_screen_and_comes_back", function()
	local api, game, e = start()
	wire_world(game)
	hide_world(e)
	E.eq(api.stratagems.is_hidden("stratagem_resupply"), false)
	E.eq(api.stratagems.hide("stratagem_resupply"), true)
	E.eq(api.stratagems.is_hidden("stratagem_resupply"), true)
	local arsenal = {}
	rawget(_G, "MenuScreenArmoryUnlocks").on_enter(arsenal, {})
	local g = arsenal.available_items.stratagems.groups
	E.eq(#g, 2, "a group left empty goes")
	E.eq(joined(g[1].items), "stratagem_mortar")
	E.eq(joined(g[2].items), "stratagem_jumppack")
	local screen = { parent = { players = { {}, {} } } }
	rawget(_G, "MenuScreenLoadout").setup_loadout(screen, 2)
	local groups = screen.parent.players[2].available_items.stratagems.groups
	E.eq(#groups, 2)
	E.eq(groups[1].name, "stratagem_mortar")
	local inv = {}
	rawget(_G, "InventoryComponent").set_loadout({}, "unit", inv)
	E.eq(#inv.stratagems, 2, "not in the mission inventory")
	E.eq(inv.stratagems[1].id, 5)
	E.eq(api.stratagems.unhide("stratagem_resupply"), true)
	E.eq(api.stratagems.is_hidden("stratagem_resupply"), false)
	rawget(_G, "MenuScreenArmoryUnlocks").on_enter(arsenal, {})
	E.eq(#arsenal.available_items.stratagems.groups, 3)
end)

test("a_hidden_stratagem_is_replaced_in_the_default_loadouts_and_unhide_puts_it_back", function()
	local api, game, e = start()
	wire_world(game)
	hide_world(e)
	local s = rawget(_G, "LoadoutSettings")
	E.eq(api.stratagems.hide("stratagem_resupply", { replace = "stratagem_jumppack" }), true)
	E.eq(table.concat(s.default_loadout.stratagems, ","), "stratagem_reinforce,stratagem_jumppack,stratagem_mortar")
	E.eq(table.concat(s.default_loadouts[1].stratagems, ","), "stratagem_reinforce,stratagem_jumppack")
	E.eq(table.concat(s.default_loadouts[2].stratagems, ","), "stratagem_mortar", "a loadout without it is left alone")
	api.stratagems.unhide("stratagem_resupply")
	E.eq(table.concat(s.default_loadout.stratagems, ","), "stratagem_reinforce,stratagem_resupply,stratagem_mortar")
	E.eq(table.concat(s.default_loadouts[1].stratagems, ","), "stratagem_reinforce,stratagem_resupply")
	-- No replacement given: another one the loadout doesn't hold.
	E.eq(api.stratagems.hide("stratagem_resupply"), true)
	local list = s.default_loadout.stratagems
	E.eq(#list, 3)
	E.eq(list[1], "stratagem_reinforce")
	E.eq(list[3], "stratagem_mortar")
	E.eq(list[2] ~= "stratagem_resupply" and list[2] ~= "stratagem_reinforce" and list[2] ~= "stratagem_mortar", true, "a new one: " .. tostring(list[2]))
	api.stratagems.unhide("stratagem_resupply")
	E.eq(list[2], "stratagem_resupply")
end)

test("a_saved_loadout_that_holds_a_hidden_stratagem_swaps_that_entry_only", function()
	local api, game, e = start()
	wire_world(game)
	local seen = hide_world(e)
	game.save.user.loadouts = { { perk = "p", stratagems = { "stratagem_reinforce", "stratagem_resupply", "stratagem_mortar" } } }
	game.save.user.loadout = { stratagems = { "stratagem_resupply" } }
	E.eq(api.stratagems.hide("stratagem_resupply", { replace = "stratagem_jumppack" }), true)
	rawget(_G, "MenuScreenLoadout").setup_loadout({ parent = { players = { { pad_number = 1 } } } }, 1)
	E.eq(table.concat(seen()[1].stratagems, ","), "stratagem_reinforce,stratagem_jumppack,stratagem_mortar", "before the screen checks it")
	E.eq(seen()[1].perk, "p", "the rest is kept")
	local out = rawget(_G, "Boot").ensure_loadout(1, { stratagems = { "stratagem_resupply", "stratagem_mortar" } })
	E.eq(out.stratagems[1], "stratagem_jumppack")
end)

-- A low-rank player whose loadout holds every stratagem they have: nothing can take the hidden one's
-- place. Taking it out moved the later picks up and left the last slot empty, which other players
-- saw as a missing 4th stratagem.
test("a_hidden_stratagem_with_no_replacement_keeps_its_slot", function()
	local api, game, e = start()
	wire_world(game)
	local seen = hide_world(e)
	local s = rawget(_G, "LoadoutSettings")
	local list = { "stratagem_reinforce", "stratagem_resupply" }
	for _, item in ipairs(s.stratagems) do
		local n = item.name
		if n ~= "stratagem_resupply" and n ~= "stratagem_reinforce" and api.catalog.unlocked(n) then list[#list + 1] = n end
	end
	local want = table.concat(list, ",")
	game.save.user.loadouts = { { stratagems = list } }
	E.eq(api.stratagems.hide("stratagem_resupply"), true)
	rawget(_G, "MenuScreenLoadout").setup_loadout({ parent = { players = { { pad_number = 1 } } } }, 1)
	E.eq(table.concat(seen()[1].stratagems, ","), want, "every pick keeps its slot")
	local out = rawget(_G, "Boot").ensure_loadout(1, { stratagems = { "stratagem_resupply", list[3] } })
	E.eq(#out.stratagems, 2, "nothing taken out")
	local defaults = table.concat(s.default_loadouts[1].stratagems, ",")
	E.eq(#s.default_loadouts[1].stratagems, 2, "the default loadouts keep their length: " .. defaults)
	api.stratagems.unhide("stratagem_resupply")
end)

test("hiding_is_checked_and_a_client_mod_cant", function()
	local api, game, e = start()
	wire_world(game)
	hide_world(e)
	E.eq(select(2, api.stratagems.hide("stratagem_nothing")), "not_available")
	E.eq(select(2, api.stratagems.hide("stratagem_resupply", { replace = "stratagem_nothing" })), "not_available")
	E.eq(select(2, api.stratagems.hide("stratagem_reinforce")), "static")
	E.eq(select(2, api.stratagems.hide(5)), "bad_type")
	local client = start({ scope = "client" })
	E.eq(select(2, client.stratagems.hide("stratagem_resupply")), "needs_session")
	E.eq(select(2, client.stratagems.unhide("stratagem_resupply")), "needs_session")
end)

test("a_session_that_stops_being_cleared_gives_hidden_stratagems_back_and_takes_them_again", function()
	local lobby = { my_id = "me", members = { "me" }, data = {} }
	local api, game, e = start({ lobby = lobby })
	wire_world(game)
	hide_world(e)
	local s = rawget(_G, "LoadoutSettings")
	api.stratagems.hide("stratagem_resupply", { replace = "stratagem_jumppack" })
	e:frames(31)
	lobby.members = { "me", "stranger" }
	e:frames(31)
	E.eq(s.default_loadout.stratagems[2], "stratagem_resupply", "default back")
	local arsenal = {}
	rawget(_G, "MenuScreenArmoryUnlocks").on_enter(arsenal, {})
	E.eq(#arsenal.available_items.stratagems.groups, 3, "listed again")
	E.eq(select(2, api.stratagems.hide("stratagem_mortar")), "not_cleared")
	lobby.members = { "me" }
	e:frames(31)
	e:frames(2)
	E.eq(s.default_loadout.stratagems[2], "stratagem_jumppack")
end)

-- Carried stratagems, shared cooldowns and codes two stratagems have.
local function carry_world(game, e)
	wire_world(game)
	local s = rawget(_G, "LoadoutSettings")
	s.stratagems[1].combo = { "down", "down", "up", "right" }
	s.get_upgraded_stratagem = function(id, n)
		local base = s.stratagems[id]
		if not n or n == 0 then return base end
		local out = {}
		for k, v in pairs(base) do out[k] = v end
		for i = 1, n do
			for k, v in pairs(base.upgrades[i] or {}) do out[k] = v end
		end
		out.level = n
		return out
	end
	-- As the game's: the slots a loadout names, then the commands that copy entries to other machines
	-- and start a cooldown.
	rawset(_G, "InventoryComponent", {
		set_loadout = function(self, unit, ctx, from)
			ctx.state.stratagems = { { id = 4, cooldown_timer = 0 }, { id = 1, cooldown_timer = 0 }, { id = 5, cooldown_timer = 0 } }
			ctx.state.item_upgrades = { stratagem_resupply = 2 }
		end,
		command_slave = function(self, unit, ctx, name, data)
			if name ~= "stratagem_cooldown" then return end
			local list = ctx.state.stratagems
			list[data.index] = list[data.index] or {}
			local entry = list[data.index]
			entry.id, entry.cooldown_timer, entry.upgrade_value = data.stratagem_id, data.cooldown_timer, data.upgrade_value
			entry.loadout_info = s.get_upgraded_stratagem(data.stratagem_id, data.upgrade_value)
		end,
		command_master = function(self, unit, ctx, name, data)
			if name == "stratagems" then
				for i, from in ipairs(data) do
					ctx.state.stratagems[i] = ctx.state.stratagems[i] or {}
					for k, v in pairs(from) do ctx.state.stratagems[i][k] = v end
				end
				return
			end
			if name ~= "throw_stratagem" then return end
			for _, entry in ipairs(ctx.state.stratagems) do
				if entry.id == data then entry.cooldown_timer = s.stratagems[data].cooldown_time end
			end
		end,
	})
	rawset(_G, "ProvinggroundsConditions", { remove_blacklisted_strats = function(list) return list end })
	hooked(e)
	return s
end

local SQUAD = { name = "test_squad", base = "stratagem_resupply", title = "Squad Supply", type = "special", unlock = "manual" }

test("a_carried_stratagem_goes_right_after_the_always_present_ones_at_the_level_of_its_base", function()
	local api, game, e = start()
	carry_world(game, e)
	local made = api.stratagems.define(SQUAD)
	E.eq(api.stratagems.is_carried("test_squad"), false)
	E.eq(api.stratagems.carry("test_squad", { upgrade = "base" }), true)
	E.eq(api.stratagems.is_carried("test_squad"), true)
	local IC = rawget(_G, "InventoryComponent")
	local ctx = { state = {} }
	IC.set_loadout({}, "unit", ctx, { pad_number = 0 })
	local list = ctx.state.stratagems
	E.eq(#list, 4, "one more")
	E.eq(list[1].id, 4, "Reinforce, always present")
	E.eq(list[2].id, made.id, "beside it, so the HUD lists them together")
	E.eq(list[3].id, 1, "then the loadout's slots")
	E.eq(list[4].id, 5)
	E.eq(list[2].cooldown_timer, 0)
	E.eq(list[2].upgrade_value, 2, "the Mk3 the player bought of the base")
	E.eq(list[2].loadout_info.level, 2)
	E.eq(ctx.state.item_upgrades.test_squad, 2, "where the call-in reads it")
	-- The tutorial's and the game's fixed loadouts get nothing.
	local fixed = { state = {} }
	IC.set_loadout({}, "unit", fixed, nil, { stratagems = {} })
	E.eq(#fixed.state.stratagems, 3)
	-- A level of its own, within the stratagem's.
	api.stratagems.carry("test_squad", { upgrade = 9 })
	IC.set_loadout({}, "unit", ctx, { pad_number = 0 })
	E.eq(ctx.state.stratagems[2].upgrade_value, 3)
	api.stratagems.carry("test_squad")
	IC.set_loadout({}, "unit", ctx, { pad_number = 0 })
	E.eq(ctx.state.stratagems[2].upgrade_value, 0, "the player's own purchase: none")
	E.eq(api.stratagems.uncarry("test_squad"), true)
	IC.set_loadout({}, "unit", ctx, { pad_number = 0 })
	E.eq(#ctx.state.stratagems, 3)
	E.eq(api.stratagems.uncarry("test_squad"), true, "twice is fine")
end)

test("a_carried_stratagem_the_loadout_holds_isnt_added_twice_and_a_hidden_one_goes_first", function()
	local api, game, e = start()
	carry_world(game, e)
	local made = api.stratagems.define(SQUAD)
	E.eq(api.stratagems.carry("stratagem_mortar"), true, "one of the game's")
	E.eq(api.stratagems.hide("stratagem_resupply"), true)
	E.eq(api.stratagems.carry("test_squad", { upgrade = "base" }), true)
	local ctx = { state = {} }
	rawget(_G, "InventoryComponent").set_loadout({}, "unit", ctx, { pad_number = 0 })
	local list = ctx.state.stratagems
	E.eq(#list, 3, "Resupply out, the mortar once, the carried one in")
	E.eq(list[1].id, 4)
	E.eq(list[2].id, made.id)
	E.eq(list[3].id, 5)
end)

test("a_respawn_copying_an_old_list_without_the_carried_entry_keeps_every_entry_in_place", function()
	local api, game, e = start()
	carry_world(game, e)
	local made = api.stratagems.define(SQUAD)
	api.stratagems.carry("test_squad")
	local IC = rawget(_G, "InventoryComponent")
	local ctx = { state = {} }
	IC.set_loadout({}, "unit", ctx, { pad_number = 0 })
	-- The player spawned before it was carried: the old list hasn't got it.
	local old = { { id = 4, cooldown_timer = 0 }, { id = 1, cooldown_timer = 50 }, { id = 5, cooldown_timer = 20 } }
	IC.command_master({}, "unit", ctx, "stratagems", old)
	local list = ctx.state.stratagems
	E.eq(#list, 4)
	E.eq(list[2].id, made.id, "kept")
	E.eq(list[3].id, 1) E.eq(list[3].cooldown_timer, 50, "each old time on the right entry")
	E.eq(list[4].id, 5) E.eq(list[4].cooldown_timer, 20)
	E.eq(#old, 3, "the dead player's list is left alone")
	-- An old list with it is copied as it is.
	IC.set_loadout({}, "unit", ctx, { pad_number = 0 })
	IC.command_master({}, "unit", ctx, "stratagems", { { id = 4, cooldown_timer = 0 }, { id = made.id, cooldown_timer = 30 }, { id = 1, cooldown_timer = 0 }, { id = 5, cooldown_timer = 0 } })
	E.eq(ctx.state.stratagems[2].cooldown_timer, 30)
	E.eq(#ctx.state.stratagems, 4)
end)

test("carrying_is_checked_and_a_client_mod_cant", function()
	local api, game, e = start()
	carry_world(game, e)
	E.eq(select(2, api.stratagems.carry("stratagem_nothing")), "not_available")
	E.eq(select(2, api.stratagems.carry("stratagem_reinforce")), "static")
	E.eq(select(2, api.stratagems.carry("stratagem_mortar", { upgrade = "mk2" })), "bad_type")
	E.eq(select(2, api.stratagems.carry(5)), "bad_type")
	E.eq(select(2, api.stratagems.share_cooldown("stratagem_nothing")), "not_available")
	local client = start({ scope = "client" })
	E.eq(select(2, client.stratagems.carry("stratagem_resupply")), "needs_session")
	E.eq(select(2, client.stratagems.share_cooldown("stratagem_resupply")), "needs_session")
end)

test("a_stratagem_still_pending_can_be_carried", function()
	local api, game, e = start()
	wire_world(game)
	local ready = no_list_yet()
	E.eq(api.stratagems.define(SQUAD).pending, true)
	E.eq(api.stratagems.carry("test_squad", { upgrade = "base" }), true, "nothing to check it against yet")
	E.eq(api.stratagems.share_cooldown("test_squad"), true)
	ready()
	e:frames(1)
	E.eq(api.stratagems.is_carried("test_squad"), true)
end)

test("a_carried_custom_stratagem_leaves_the_menus_and_saved_loadouts", function()
	local api, game, e = start()
	rawset(_G, "MenuScreenArmoryUnlocks", { on_enter = function(self)
		self.available_items = { stratagems = { groups = { { name = "g", items = { { name = "stratagem_resupply" }, { name = "test_squad" } } } } } }
	end })
	local seen
	rawset(_G, "MenuScreenLoadout", { setup_loadout = function(self, slot)
		seen = rawget(_G, "SaveManager"):user_get("loadouts")
	end })
	carry_world(game, e)
	api.stratagems.define(SQUAD)
	game.save.user.loadouts = { { stratagems = { "stratagem_reinforce", "test_squad", "stratagem_mortar" } } }
	local arsenal = {}
	rawget(_G, "MenuScreenArmoryUnlocks").on_enter(arsenal, {})
	E.eq(#arsenal.available_items.stratagems.groups[1].items, 2, "listed while not carried")
	E.eq(api.stratagems.carry("test_squad"), true)
	rawget(_G, "MenuScreenArmoryUnlocks").on_enter(arsenal, {})
	local items = arsenal.available_items.stratagems.groups[1].items
	E.eq(#items, 1)
	E.eq(items[1].name, "stratagem_resupply")
	rawget(_G, "MenuScreenLoadout").setup_loadout({ parent = { players = { { pad_number = 1 } } } }, 1)
	local saved = seen[1].stratagems
	E.eq(saved[1], "stratagem_reinforce")
	E.eq(saved[2] ~= "test_squad", true, "another one in that slot: " .. tostring(saved[2]))
	E.eq(saved[3], "stratagem_mortar")
end)

test("another_players_carried_entry_shows_as_the_custom_stratagem", function()
	local api, game, e = start()
	carry_world(game, e)
	local made = api.stratagems.define(SQUAD)
	api.stratagems.carry("test_squad", { upgrade = "base" })
	local IC = rawget(_G, "InventoryComponent")
	local slave = { state = { stratagems = {} } }
	local function rpc(index, id, time)
		IC.command_slave({}, "remote", slave, "stratagem_cooldown", { index = index, stratagem_id = id, upgrade_value = 0, cooldown_timer = time or 0 })
	end
	local list = slave.state.stratagems
	-- Reinforce, the carried one (which arrives as the base), a mortar, then the standard Resupply in a slot.
	rpc(1, 4) rpc(2, 1)
	E.eq(list[2].id, made.id, "known as soon as it comes")
	E.eq(list[2].loadout_info.name, "test_squad", "the custom icon and words")
	rpc(3, 5) rpc(4, 1)
	E.eq(list[4].id, 1, "the slot's Resupply")
	E.eq(list[4].loadout_info.name, "stratagem_resupply")
	E.eq(list[2].id, made.id)
	rpc(4, 1, 30)
	E.eq(list[4].id, 1, "a later message keeps them apart")
	rpc(2, 1, 30)
	E.eq(list[2].id, made.id)
	api.stratagems.uncarry("test_squad")
	rpc(2, 1, 20)
	E.eq(list[2].id, 1, "the base again once nothing is carried")
end)

test("the_proving_grounds_draw_no_hidden_carried_or_locked_stratagem", function()
	local api, game, e = start()
	carry_world(game, e)
	api.stratagems.define(SQUAD)
	api.stratagems.define({ name = "test_locked", base = "stratagem_mortar", title = "Locked", unlock = "manual" })
	api.stratagems.define({ name = "test_open", base = "stratagem_mortar", title = "Open", unlock = "free" })
	api.stratagems.hide("stratagem_resupply")
	api.stratagems.carry("test_squad")
	local pool = rawget(_G, "ProvinggroundsConditions").remove_blacklisted_strats({ "stratagem_resupply", "test_squad", "test_locked", "test_open", "stratagem_mortar" })
	E.eq(table.concat(pool, ","), "test_open,stratagem_mortar")
end)

test("a_code_two_stratagems_have_calls_the_one_the_player_holds", function()
	local api, game, e = start()
	carry_world(game, e)
	local made = api.stratagems.define(SQUAD)
	E.eq(made ~= nil, true, "the base's code is no reason to refuse one")
	local queue = { "down", "down", "up", "right" }
	game.masters.character = { [game.me] = { state = { stratagems_queue = queue } } }
	local inv = game.me.master.inventory
	local function first() return 1 end
	inv.stratagems = { { id = 4, cooldown_timer = 0 }, { id = made.id, cooldown_timer = 0 } }
	E.eq(api.stratagems.find(first, queue), made.id, "the game's first is Resupply, which the player hasn't got")
	inv.stratagems = { { id = 1, cooldown_timer = 0 }, { id = made.id, cooldown_timer = 0 } }
	E.eq(api.stratagems.find(first, queue), 1, "both held and ready: the game's answer")
	inv.stratagems = { { id = 1, cooldown_timer = 50 }, { id = made.id, cooldown_timer = 0 } }
	E.eq(api.stratagems.find(first, queue), made.id, "the one that's ready")
	E.eq(api.stratagems.find(first, { "down", "down", "up", "right" }), 1, "another player's queue: the game's answer")
	inv.stratagems = { { id = 1, cooldown_timer = 0 } }
	E.eq(api.stratagems.find(function() return 5 end, { "up" }), 5, "a code only one has")
end)

-- A unit of this machine with one entry, as the inventory's master state.
local function local_player(game, id, time)
	local u = { alive = true, owned = true, master = { inventory = { stratagems = { { id = id, cooldown_timer = time or 0 } } } }, slave = {} }
	game.masters.inventory = game.masters.inventory or {}
	game.masters.inventory[u] = { state = u.master.inventory }
	return u
end

local function commands_for(game, u, command)
	local out = {}
	for _, c in ipairs(game.commands) do
		if c.unit == u and c.component == "inventory" and c.command == command then out[#out + 1] = c end
	end
	return out
end

test("a_throw_here_sets_the_squad_cooldown_on_every_player_of_this_machine", function()
	local api, game, e = start()
	carry_world(game, e)
	local made = api.stratagems.define(SQUAD)
	E.eq(api.stratagems.share_cooldown("test_squad"), true)
	E.eq(api.stratagems.is_shared("test_squad"), true)
	local p1, p2 = local_player(game, made.id), local_player(game, made.id)
	local other = local_player(game, 5)
	e:frames(1)
	game.commands = {}
	rawget(_G, "InventoryComponent").command_master({}, p1, game.masters.inventory[p1], "throw_stratagem", made.id)
	E.eq(p1.master.inventory.stratagems[1].cooldown_timer, 120)
	e:frames(1)
	local set = commands_for(game, p2, "set_stratagem_info")
	E.eq(#set, 1, "the other player here")
	E.eq(set[1].data.id, made.id)
	E.eq(set[1].data.cooldown_timer, 120)
	E.eq(#commands_for(game, p2, "broadcast_stratagem_cooldown"), 1, "and the other machines hear it")
	E.eq(#commands_for(game, p1, "set_stratagem_info"), 0, "the thrower has it already")
	E.eq(#commands_for(game, other, "set_stratagem_info"), 0, "a player without it")
	no_tampering(game)
	api.stratagems.unshare_cooldown("test_squad")
	E.eq(api.stratagems.is_shared("test_squad"), false)
	game.commands = {}
	rawget(_G, "InventoryComponent").command_master({}, p2, game.masters.inventory[p2], "throw_stratagem", made.id)
	e:frames(1)
	E.eq(#commands_for(game, p1, "set_stratagem_info"), 0, "each player's own again")
end)

test("a_throw_on_another_machine_reaches_this_machines_players_once", function()
	local api, game, e = start()
	carry_world(game, e)
	local made = api.stratagems.define(SQUAD)
	api.stratagems.share_cooldown("test_squad")
	local me = local_player(game, made.id)
	-- This player has been here a while, so only a throw changes the time.
	e:frames(400)
	local remote = { alive = true, owned = false, master = {}, slave = { inventory = { stratagems = { { id = made.id, cooldown_timer = 0 } } } } }
	game.slaves.inventory = { [remote] = { state = remote.slave.inventory } }
	local theirs = remote.slave.inventory.stratagems[1]
	e:frames(2)
	theirs.cooldown_timer = 118
	e:frames(2)
	E.eq(#commands_for(game, me, "set_stratagem_info"), 0, "a new entry may be a respawn copying old times in")
	theirs.cooldown_timer = 0
	e:frames(260)
	theirs.cooldown_timer = 119.5
	e:frames(2)
	local set = commands_for(game, me, "set_stratagem_info")
	E.eq(#set, 1)
	E.eq(set[1].data.cooldown_timer, 119.5)
	E.eq(#commands_for(game, me, "broadcast_stratagem_cooldown"), 1)
	-- The game runs it: this player's entry is long now, and another machine's catch-up sends nothing back.
	me.master.inventory.stratagems[1].cooldown_timer = 119
	local friend = { alive = true, owned = false, master = {}, slave = { inventory = { stratagems = { { id = made.id, cooldown_timer = 0 } } } } }
	game.slaves.inventory[friend] = { state = friend.slave.inventory }
	e:frames(260)
	game.commands = {}
	friend.slave.inventory.stratagems[1].cooldown_timer = 118.5
	e:frames(2)
	E.eq(#commands_for(game, me, "set_stratagem_info"), 0, "no echo")
	-- A cooldown running down is no throw.
	theirs.cooldown_timer = 60
	e:frames(2)
	E.eq(#commands_for(game, me, "set_stratagem_info"), 0)
end)

test("a_lobby_that_isnt_cleared_carries_and_shares_nothing", function()
	local lobby = { my_id = "me", members = { "me" }, data = {} }
	local api, game, e = start({ lobby = lobby })
	carry_world(game, e)
	local made = api.stratagems.define(SQUAD)
	api.stratagems.carry("test_squad")
	api.stratagems.share_cooldown("test_squad")
	local p1, p2 = local_player(game, made.id), local_player(game, made.id)
	e:frames(31)
	lobby.members = { "me", "stranger" }
	e:frames(31)
	local ctx = { state = {} }
	rawget(_G, "InventoryComponent").set_loadout({}, "unit", ctx, { pad_number = 0 })
	E.eq(#ctx.state.stratagems, 3)
	game.commands = {}
	rawget(_G, "InventoryComponent").command_master({}, p1, game.masters.inventory[p1], "throw_stratagem", made.id)
	e:frames(2)
	E.eq(#commands_for(game, p2, "set_stratagem_info"), 0)
	E.eq(select(2, api.stratagems.carry("stratagem_mortar")), "not_cleared")
end)

test("the_loadout_screen_offers_no_hidden_or_carried_stratagem_in_the_lists_it_reads", function()
	local api, game, e = start()
	-- As the game's: each player's lists go in option_menus[slot], not on the player's record.
	rawset(_G, "MenuScreenLoadout", { setup_loadout = function(self, slot)
		self.option_menus[slot] = { available_items = { stratagems = { groups = {
			{ name = "stratagem_resupply", item_index = 1, items = { { name = "stratagem_resupply" } } },
			{ name = "test_squad", item_index = 1, items = { { name = "test_squad" } } },
			{ name = "stratagem_mortar", item_index = 1, items = { { name = "stratagem_mortar" } } } } } } }
	end })
	carry_world(game, e)
	api.stratagems.define(SQUAD)
	api.stratagems.hide("stratagem_resupply")
	api.stratagems.carry("test_squad")
	local screen = { option_menus = {}, parent = { players = { { pad_number = 0 }, { pad_number = 1 } } } }
	rawget(_G, "MenuScreenLoadout").setup_loadout(screen, 2)
	local groups = screen.option_menus[2].available_items.stratagems.groups
	E.eq(#groups, 1)
	E.eq(groups[1].name, "stratagem_mortar")
	E.eq(screen.parent.players[2].available_items, nil, "the player's record is left alone")
end)

test("a_player_joining_during_a_mission_takes_the_squads_remaining_cooldown", function()
	local api, game, e = start()
	carry_world(game, e)
	local made = api.stratagems.define(SQUAD)
	api.stratagems.share_cooldown("test_squad")
	local p1 = local_player(game, made.id, 0)
	e:frames(400)
	-- p1 threw a while ago and is half done.
	p1.master.inventory.stratagems[1].cooldown_timer = 60
	e:frames(2)
	game.commands = {}
	-- A second player on this machine joins with it ready.
	local p2 = local_player(game, made.id, 0)
	e:frames(1)
	local set = commands_for(game, p2, "set_stratagem_info")
	E.eq(#set, 1, "at once")
	E.eq(set[1].data.cooldown_timer, 60)
	E.eq(#commands_for(game, p2, "broadcast_stratagem_cooldown"), 1)
	E.eq(#commands_for(game, p1, "set_stratagem_info"), 0)
	e:frames(1)
	E.eq(#commands_for(game, p2, "set_stratagem_info"), 1, "once, while the game takes the command")
	-- After a while a new entry's time is the owner's: only a throw changes it.
	p2.master.inventory.stratagems[1].cooldown_timer = 0
	e:frames(400)
	E.eq(#commands_for(game, p2, "set_stratagem_info"), 1)
	no_tampering(game)
end)

test("a_player_joining_another_machine_takes_the_time_this_machines_players_show_there", function()
	local api, game, e = start()
	carry_world(game, e)
	local made = api.stratagems.define(SQUAD)
	api.stratagems.share_cooldown("test_squad")
	-- This machine has just joined: the player here is new, and so are the others as it sees them.
	local me = local_player(game, made.id, 0)
	local remote = { alive = true, owned = false, master = {}, slave = { inventory = { stratagems = { { id = made.id, cooldown_timer = 95 } } } } }
	game.slaves.inventory = { [remote] = { state = remote.slave.inventory } }
	e:frames(1)
	local set = commands_for(game, me, "set_stratagem_info")
	E.eq(#set, 1, "no wait for a throw")
	E.eq(set[1].data.cooldown_timer, 95)
end)

test("a_new_entry_already_as_long_as_the_squads_is_left_alone", function()
	local api, game, e = start()
	carry_world(game, e)
	local made = api.stratagems.define(SQUAD)
	api.stratagems.share_cooldown("test_squad")
	local remote = { alive = true, owned = false, master = {}, slave = { inventory = { stratagems = { { id = made.id, cooldown_timer = 95 } } } } }
	game.slaves.inventory = { [remote] = { state = remote.slave.inventory } }
	local me = local_player(game, made.id, 94)
	e:frames(3)
	E.eq(#commands_for(game, me, "set_stratagem_info"), 0)
	local fresh = local_player(game, made.id, 0)
	remote.slave.inventory.stratagems[1].cooldown_timer = 0
	e:frames(1)
	E.eq(commands_for(game, fresh, "set_stratagem_info")[1].data.cooldown_timer, 94, "the longest known: this machine's own player")
end)

-- Guests and the parts a squad of them needs (Obsidian API 1.41.0).
-- What a player who runs Obsidian and agrees to mods shares, so the session stays cleared.
local CONSENT = "1;aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa;1"
local function body_health(u, hp)
	local h = { hitpoints = hp or 100, max_hitpoints = 100, constitution = -100, is_dead = false, is_downed = false }
	u.master.health, u.slave.health = h, h
	return h
end

test("a_client_makes_bare_bots_and_free_pads_counts_what_is_left", function()
	local api, game, e = start({ host = false })
	bot_world(game, e)
	E.eq(select(2, api.bots.add()), "host_only", "a player bot still joins through the host")
	E.eq(api.bots.free_pads(), 3, "pads 2 to 4: 0 is the keyboard and 1 a controller")
	local a = api.bots.add({ bare = true, name = "A" })
	E.eq(a.kind, "bare")
	E.eq(api.bots.free_pads(), 2)
	local g = api.bots.add({ guest = true, require_pad = true })
	E.eq(g.kind, "bare", "a guest is a bare bot")
	E.eq(g:guest(), true)
	E.eq(a:guest(), false)
	E.eq(api.bots.add({ bare = true, require_pad = true }).kind, "bare")
	E.eq(api.bots.free_pads(), 0)
	E.eq(select(2, api.bots.add({ bare = true, require_pad = true })), "no_pad")
	E.eq(#api.bots.all(), 3, "nothing added for the refusal")
	E.eq(select(2, api.bots.add({ bare = true, on_death = 5 })), "bad_type")
	api.bots.remove_all()
	local ui = game.ui
	ui.state = "menu"
	E.eq(api.bots.free_pads(), 0, "off a mission")
end)

test("a_bot_wears_a_look_takes_a_health_and_its_corpse_is_told_once_and_decays", function()
	local api, game, e = start()
	local st = bot_world(game, e)
	local decays = {}
	st.decay_manager = { decay = function(_, u, delay, duration) decays[#decays + 1] = { unit = u, delay = delay, duration = duration } end }
	rawset(_G, "CustomizationSettings", { helmet = { {}, {}, {}, {} }, body = { {}, {}, {}, {} }, cape = { {}, {} }, gender = { {}, {} } })
	E.eq(select(2, api.bots.add({ bare = true, look = { helmet = 9 } })), "bad_value", "past the list")
	E.eq(select(2, api.bots.add({ bare = true, look = { body = 1.5 } })), "bad_value")
	local told = 0
	local bot = api.bots.add({ bare = true, name = "SEAF 1", look = { helmet = 4, body = 4, cape = 2, gender = 1, color = { x = 1, y = 2, z = 3, w = 4 } },
		on_death = function(b) told = told + 1 E.eq(b.name, "SEAF 1") end })
	local u = game.bare
	local h = body_health(u)
	local dress = G.command(game, "customization", "set_customization")
	E.eq(dress.unit, u)
	E.eq(dress.data.helmet, 4) E.eq(dress.data.body, 4) E.eq(dress.data.cape, 2) E.eq(dress.data.gender, 1)
	local colors = commands_of(game, "set_silhouette_color")
	E.eq(colors[#colors].data.z, 3, "the outline asked for, after the game's own")
	E.eq(bot:set_look({ cape = 1 }), true)
	local again = commands_of(game, "set_customization")
	E.eq(again[#again].data.cape, 1)
	E.eq(again[#again].data.helmet, nil, "a field left out stays")
	E.eq(select(2, bot:set_look({ gender = 3 })), "bad_value")
	E.eq(bot:set_health(0.4), true)
	local hp = commands_of(game, "set_hitpoints")
	E.eq(hp[#hp].data, 40)
	E.eq(select(2, bot:set_health(0)), "out_of_range")
	E.eq(select(2, bot:set_health(1.5)), "out_of_range")
	E.eq(bot:alive(), true) E.eq(bot:dead(), false)
	game.step(1)
	E.eq(told, 0)
	h.is_dead = true
	E.eq(bot:alive(), false, "a corpse isn't alive")
	E.eq(bot:dead(), true)
	E.eq(select(2, bot:set_health(0.5)), "no_avatar", "a corpse")
	game.step(3)
	E.eq(told, 1, "once")
	local before = #commands_of(game, "set_hitpoints")
	E.eq(bot:remove({ decay = 5 }), true)
	E.eq(#decays, 1) E.eq(decays[1].unit, u) E.eq(decays[1].delay, 5)
	E.eq(#commands_of(game, "set_hitpoints"), before, "a corpse needs no kill")
	E.eq(#api.bots.all(), 0)
	-- A living bot goes the way the game drops a player: decay, then killed.
	local live = api.bots.add({ bare = true })
	local lu = game.bare
	body_health(lu)
	game.step(1)
	live:remove({ decay = 2 })
	E.eq(decays[2].unit, lu)
	local kill = commands_of(game, "set_hitpoints")
	E.eq(kill[#kill].unit, lu)
	E.eq(kill[#kill].data <= -100, true)
	E.eq(lu.master.input.input_data.is_active, false, "the input at rest")
	-- Without decay, the body goes at once as before.
	local plain = api.bots.add({ bare = true })
	plain:remove()
	E.eq(#decays, 2)
	no_tampering(game)
end)

test("guests_are_shared_drawn_on_other_machines_and_left_out_of_the_lost_mission_check", function()
	local api, game, e = start()
	local st = bot_world(game, e)
	local bots = api.bots
	local text = bots.encode_guests(12345, { { id = 7, name = "SEAF 1" }, { id = 8, name = "x;y|z" } })
	E.eq(text, "1|12345|7:SEAF 1;8:xyz")
	local back = bots.decode_guests(text, 12345)
	E.eq(#back, 2) E.eq(back[1].id, 7) E.eq(back[1].name, "SEAF 1")
	E.eq(#bots.decode_guests(text, 999), 0, "another mission")
	E.eq(#bots.decode_guests("junk", 12345), 0)
	E.eq(#bots.decode_guests(nil, 12345), 0)
	-- Ids as the game gives them, the same on every machine.
	local remote = { alive = true, owned = false, pos = { x = 2, y = 1, z = 0 }, master = {}, slave = {} }
	body_health(remote)
	local ids = {}
	st.entity_storage = {
		go_id = function(_, u) return ids[u] end,
		unit = function(_, id) for u, i in pairs(ids) do if i == id then return u end end end,
	}
	ids[remote] = 9
	local lobby = rawget(_G, "NetworkGlobal").lobby
	local written, theirs = {}, { ["mod:obsidian.api:guests"] = "1|12345|9:Remote" }
	lobby.members = function() return { "me", "friend" } end
	lobby.set_member_data = function(_, k, v) written[k] = v end
	-- The friend runs Obsidian and agrees to mods, so the session stays cleared.
	theirs.obsidian = CONSENT
	lobby.member_data = function(_, peer, k) if peer == "friend" then return theirs[k] end end
	local g = bots.add({ guest = true, name = "SEAF 1" })
	ids[game.bare] = 7
	body_health(game.bare)
	e:frames(1)
	E.eq(written["mod:obsidian.api:guests"], "1|12345|7:SEAF 1")
	local list = bots.guests()
	E.eq(#list, 2)
	E.eq(list[1].mine, true) E.eq(list[1].unit, game.bare)
	E.eq(list[2].mine, false) E.eq(list[2].unit, remote) E.eq(list[2].name, "Remote") E.eq(list[2].peer, "friend")
	-- Names over both, the other machine's from the lobby.
	local texts = {}
	local gui = { screen_resolution = { width = 1920, height = 1080 }, ui_scale = 1 }
	function gui:set_current_font() end
	function gui:set_ignore_position_scale() end
	function gui:text(t) texts[#texts + 1] = t end
	local hud = { hd_gui = gui, plugins_enabled = true, gui_metrics_cacher = { get_text_extents = function() return 60, 20 end } }
	rawget(_G, "CameraManager").get_viewport = function() return { world_to_viewport = function(_, p) return { x = p.x * 10, y = 7, z = p.y * 10 } end } end
	rawget(_G, "Hud").update(hud, 0.016)
	table.sort(texts)
	E.eq(table.concat(texts, ","), "Remote,SEAF 1")
	-- The host's check: guests left out of the characters it reads in its first step.
	local human = game.me
	local seen = nil
	e.opts.modules["x"] = true
	rawset(_G, "StateGame", { update_host = function(self)
		seen = {}
		for u in pairs(self.entity_manager:get_slave_entities("character")) do seen[#seen + 1] = u end
		return "done"
	end })
	rawget(_G, "require")("x")
	local manager = {}
	function manager:get_slave_entities(name)
		if name == "character" then return { [human] = {}, [game.bare] = {}, [remote] = {} } end
		return {}
	end
	local host = { entity_manager = setmetatable({}, { __index = manager }), update_host_current_step = 0 }
	E.eq(rawget(_G, "StateGame").update_host(host, 0.016), "done")
	E.eq(#seen, 1, "only the player")
	E.eq(seen[1], human)
	E.eq(rawget(host.entity_manager, "get_slave_entities"), nil, "the manager as it was")
	host.update_host_current_step = 1
	rawget(_G, "StateGame").update_host(host, 0.016)
	E.eq(#seen, 3, "the other steps read it all")
	-- Leaving: the shared value empties.
	g:remove()
	theirs["mod:obsidian.api:guests"] = "1|111|9:Remote"
	e:frames(70)
	E.eq(written["mod:obsidian.api:guests"], "")
	E.eq(#bots.guests(), 0, "a value from another mission is ignored")
	bots.remove_all()
end)

test("a_guest_never_works_an_objective_and_boards_only_after_a_player", function()
	local api, game, e = start()
	bot_world(game, e)
	for _ = 1, 3 do api.bots.add() end
	local g = api.bots.add({ guest = true })
	local u = game.bare
	local thing = { alive = true, master = {}, slave = {} }
	u.master.interactor = { interactable_unit = thing, interactable_component = "objective_interact_object" }
	E.eq(api.bots.allow_interact(u), false)
	for _, comp in ipairs({ "hellbomb", "extract_beacon", "hidden_sweep_object", "npc_escort", "objective_carry_object" }) do
		u.master.interactor.interactable_component = comp
		E.eq(api.bots.allow_interact(u), false, comp)
	end
	u.master.interactor.interactable_component = "research_sample_pickup"
	E.eq(api.bots.allow_interact(u), true)
	u.master.interactor.interactable_component = "interactable_character"
	E.eq(api.bots.allow_interact(u), true, "a help up")
	-- A bot that isn't a guest keeps every use.
	local plain = api.bots.all()[1]
	local pu = game.land(2)
	pu.master.interactor = { interactable_unit = thing, interactable_component = "objective_interact_object" }
	E.eq(api.bots.allow_interact(pu), true)
	E.eq(plain:guest(), false)
	E.eq(api.bots.player_aboard(), false)
	E.eq(select(2, g:board()), "not_ready")
	game.record.player_go.has_extracted = true
	E.eq(api.bots.player_aboard(), true)
	E.eq(select(2, g:board()), "no_shuttle", "past the guest rule")
	api.bots.remove_all()
end)

test("follow_takes_a_function_and_humans_are_the_players_without_this_machines_bots", function()
	local api, game, e = start()
	bot_world(game, e)
	local pb = api.bots.add()
	local pu = game.land(2, { x = 30, y = 1, z = 0 })
	body_health(pu)
	local humans = api.bots.humans()
	E.eq(#humans, 1, "the player, not the player bot")
	E.eq(humans[1], game.me)
	game.me.slave.health.is_dead = true
	E.eq(#api.bots.humans(), 0, "a dead one isn't listed")
	game.me.slave.health.is_dead = false
	local bot = api.bots.add({ bare = true })
	local u = game.bare
	u.pos = { x = 1, y = 1, z = 0 }
	local leader = { alive = true, pos = { x = 20, y = 1, z = 0 }, master = {}, slave = {} }
	local asked = 0
	local pick = leader
	bot:follow(function(b) asked = asked + 1 E.eq(b, bot) return pick end, 6)
	game.step(1)
	E.eq(u.master.input.input_data.move.x, 1, "walks to what the function answers")
	E.eq(asked, 1)
	game.step(5)
	E.eq(asked, 1, "asked again only every half second")
	pick = nil
	game.step(40)
	E.eq(asked > 1, true)
	E.eq(u.master.input.input_data.move.x, 0, "stands still with no one to follow")
	bot:follow(function() error("broken") end)
	game.step(2)
	E.eq(u.master.input.input_data.move.x, 0, "a failing function follows no one")
	api.bots.remove_all()
	E.eq(pb.removed, true)
end)

test("auto_pickup_takes_the_nearest_thing_wanted_and_bots_help_up_other_machines_bots", function()
	local api, game, e = start()
	bot_world(game, e)
	local a = api.bots.add({ bare = true })
	local ua = game.bare
	body_health(ua)
	ua.pos = { x = 0, y = 0, z = 0 }
	local b = api.bots.add({ bare = true })
	local ub = game.bare
	body_health(ub)
	ub.pos = { x = 0, y = 1, z = 0 }
	local function thing(x) return { alive = true, owned = false, pos = { x = x, y = 0, z = 0 }, master = {}, slave = {} } end
	local near, far, ammo = thing(3), thing(6), thing(2)
	game.slaves.research_sample_pickup = { [near] = { state = { enabled = true } }, [far] = { state = { enabled = true } } }
	game.slaves.ammo_pickup = { [ammo] = { state = { enabled = true } } }
	local wanted = {}
	E.eq(a:auto_pickup({ want = function(item) wanted[#wanted + 1] = item.kind return item.kind ~= "ammo_pickup" end }), a)
	b:auto_pickup({ kinds = { "research_sample_pickup", "objective_carry_object" } })
	game.step(1)
	E.eq(a:using(), near, "the nearest one it wants")
	E.eq(b:using(), far, "never the one another bot is on the way to")
	E.eq(wanted[1], "ammo_pickup", "want is asked, nearest first")
	a:auto_pickup(false)
	a:cancel_use()
	game.step(80)
	E.eq(a:using(), false, "off")
	b:cancel_use()
	api.bots.remove_all()
	-- A bare bot of another machine, downed: a bot that helps up goes to it.
	local helper = api.bots.add({ bare = true })
	body_health(game.bare)
	local theirs = { alive = true, owned = false, pos = { x = 4, y = 1, z = 0 }, master = {}, slave = {} }
	body_health(theirs).is_downed = true
	game.slaves.character = { [theirs] = { state = {} } }
	helper:auto_revive(15)
	game.step(30)
	local kind, unit = helper:helping()
	E.eq(kind, "revive")
	E.eq(unit, theirs)
	api.bots.remove_all()
end)

test("attacking_reads_a_close_attack_on_every_machine_and_a_bot_steps_out_of_it", function()
	local api, game, e = start()
	bot_world(game, e)
	e.opts.modules["x"] = true
	rawset(_G, "EntityStateMachine", { animation_event = function() end })
	rawset(_G, "EnemyComponent", { rpc_animation_event = function() end })
	rawget(_G, "require")("x")
	local bug = game.enemies[1]
	bug.settings = { melee_info = { delay = 0.4, duration = 0.5, radius = 1, center_distance = 1 }, enemy_info = { attack_range = 1.5, jump_range_max = 9, jump_charge_time = 0.6, jump_duration = 0.4 } }
	E.eq(api.enemies.attacking(bug), nil, "nothing started")
	rawget(_G, "EntityStateMachine").animation_event(bug, "attack")
	local atk = api.enemies.attacking(bug)
	E.eq(atk.kind, "melee")
	E.eq(atk.time, 0.4)
	E.eq(atk.reach, 2.5, "the attack range and a metre past it")
	E.eq(atk.from.x, 3)
	E.eq(atk.target, nil, "unknown here")
	e:frames(60)
	E.eq(api.enemies.attacking(bug), nil, "over")
	-- Another machine's enemy: the event comes by rpc.
	rawget(_G, "EnemyComponent").rpc_animation_event({}, "peer", bug, "jump_charge")
	local leap = api.enemies.attacking(bug)
	E.eq(leap.kind, "lunge") E.eq(leap.reach, 9) E.eq(math.abs(leap.time - 1) < 1e-9, true)
	rawget(_G, "EnemyComponent").rpc_animation_event({}, "peer", bug, "charge")
	E.eq(api.enemies.attacking(bug).kind, "charge")
	rawget(_G, "EntityStateMachine").animation_event(bug, "charge_abort")
	E.eq(api.enemies.attacking(bug), nil, "called off")
	-- The owner knows the target and the clock of the blow.
	local pad = rawget(_G, "ControllerSettings").pad
	pad[#pad + 1] = { func = "pressed", output_name = "dodge_pressed" }
	local bot = api.bots.add({ bare = true })
	local u = game.bare
	body_health(u)
	u.pos = { x = 1.5, y = 0, z = 0 }
	bug.master.melee = { melee_delay_timer = 0.3, target_unit = u }
	atk = api.enemies.attacking(bug)
	E.eq(atk.target, u) E.eq(atk.time, 0.3)
	bot:avoid_shots(true)
	game.step(2)
	E.eq(bot:avoiding(), false, "close attacks only when asked")
	bot:avoid_shots(true, { melee = true })
	local dove = 0
	for _ = 1, 3 do
		game.step(1)
		if u.master.input.input_data.dodge_pressed == true then dove = dove + 1 end
	end
	E.eq(bot:avoiding(), true)
	E.eq(u.master.input.input_data.move.x, -1, "straight back, away from the bite")
	E.eq(dove, 2, "one dive with the blow due, a press held two frames")
	bug.master.melee.target_unit = game.me
	game.step(8)
	E.eq(bot:avoiding(), false, "aimed at someone else")
	bug.master.melee = nil
	api.bots.remove_all()
end)

test("the_lobby_tells_who_left_and_keeps_what_they_shared", function()
	local api, game, e = start()
	E.eq(#api.lobby.departed({ "a", "b", "c" }, { "a", "c" }), 1)
	E.eq(api.lobby.departed({ "a", "b" }, { "b", "a", "d" })[1], nil)
	local lobby = rawget(_G, "NetworkGlobal").lobby
	local here = { "me", "friend" }
	local data = { friend = "hello" }
	lobby.members = function() return here end
	lobby.member_data = function(_, peer, key)
		if key == "obsidian" and peer == "friend" then return CONSENT end
		if key == "mod:obsidian.api:seaf" then return data[peer] end
	end
	local left = {}
	E.eq(api.lobby.on_leave(function(peer) left[#left + 1] = peer end), true)
	E.eq(select(2, api.lobby.on_leave(5)), "bad_type")
	E.eq(api.lobby.last_shared("seaf", "friend"), nil, "nothing read yet")
	E.eq(api.lobby.shared("seaf").friend, "hello")
	E.eq(api.lobby.last_shared("seaf", "friend"), "hello")
	e:frames(70)
	data.friend = "changed"
	e:frames(70)
	E.eq(api.lobby.last_shared("seaf", "friend"), "changed", "read again each second")
	here = { "me" }
	data.friend = nil
	e:frames(70)
	E.eq(#left, 1)
	E.eq(left[1], "friend")
	E.eq(api.lobby.last_shared("seaf", "friend"), "changed", "kept after the peer left")
	E.eq(api.lobby.shared("seaf").friend, nil)
	e:frames(140)
	E.eq(#left, 1, "told once")
	-- A new mission forgets the values.
	game.ui.state_object = {}
	E.eq(api.lobby.last_shared("seaf", "friend"), nil)
end)

-- Weapons, range and placement (Obsidian API 1.41.1).
test("a_bare_bot_takes_the_games_default_loadout_when_asked", function()
	local api, game, e = start()
	bot_world(game, e)
	api.bots.add({ bare = true, loadout = "default" })
	local l = commands_of(game, "loadout")
	E.eq(l[#l].data.pad_number, nil, "no pad: the game reads no save and gives its default loadout")
	E.eq(l[#l].data.loadout_prefix, "loadout_")
	api.bots.add({ bare = true })
	l = commands_of(game, "loadout")
	E.eq(l[#l].data.pad_number, 0, "the main player's by default")
	E.eq(select(2, api.bots.add({ bare = true, loadout = "mine" })), "bad_type")
	api.bots.remove_all()
end)

-- A bot on a record with a rifle (30 metres), a pistol (no range in its settings: 20) and a machine gun
-- (30), the pistol in hand, as a set_weapon leaves the last weapon given.
local function armed_bot(api, game, e)
	bot_world(game, e)
	local bot = api.bots.add()
	local u = game.land(2, { x = 25, y = 0, z = 0 })
	local function weapon() return { alive = true, master = {}, slave = {} } end
	local rifle, pistol, mg = weapon(), weapon(), weapon()
	game.masters.firearm = {
		[rifle] = { state = { range = 30, weapon_info = { power = 75, range = 30, attributes = {} } } },
		[pistol] = { state = { range = 20, weapon_info = { power = 60, attributes = {} } } },
		[mg] = { state = { range = 30, weapon_info = { power = 300, range = 30, attributes = {} } } },
	}
	local inv = u.master.inventory
	inv.primary_weapon, inv.sidearm_weapon, inv.support_weapon, inv.current_weapon = rifle, pistol, mg, pistol
	local ammo = { [rifle] = { rounds = 30, num_mags = 4 }, [pistol] = { rounds = 12, num_mags = 2 }, [mg] = { rounds = 100, num_mags = 1 } }
	rawget(_G, "EntityAux").state_master_interface = function(w) return ammo[w] end
	return bot, u, { rifle = rifle, pistol = pistol, mg = mg, ammo = ammo, inv = inv }
end

test("a_bot_knows_an_armored_enemy", function()
	local api, game, e = start()
	local bot = armed_bot(api, game, e)
	E.eq(bot:armored(nil), false)
	E.eq(type(bot:armored(game.enemies[1])), "boolean")
end)

test("a_bot_that_fails_stands_still_and_the_others_go_on", function()
	local api, game, e = start()
	local bot, u = armed_bot(api, game, e)
	local second = api.bots.add()
	local u2 = game.land(3, { x = 30, y = 0, z = 0 })
	bot.presses, second.dest = nil, nil
	game.step(3)
	E.eq(u.master.input.input_data.is_active, false)
	E.eq(u2.master.input.input_data.is_active, true)
end)

test("fight_keeps_to_the_range_of_the_weapon_in_hand_and_lets_the_aim_go", function()
	local api, game, e = start()
	local bot, u, w = armed_bot(api, game, e)
	E.eq(bot:weapon_range(), 20, "the pistol, with the default of the game")
	E.eq(bot:weapon_range("primary"), 30)
	E.eq(select(2, bot:weapon_range("melee")), "bad_slot")
	game.masters.launcher = { [w.mg] = { state = {} } }
	game.masters.firearm[w.mg] = nil
	E.eq(select(2, bot:weapon_range("support")), "no_limit", "a launcher")
	game.masters.launcher = nil
	game.masters.firearm[w.mg] = { state = { range = 30, weapon_info = { power = 300, attributes = {} } } }
	-- The bug at x = 3 is 22 metres off: past the pistol.
	bot:fight(25)
	game.step(15)
	local t = u.master.input.input_data
	E.eq(t.fire_button, 0, "out of the pistol's reach")
	E.eq(t.aim.x, 0, "and not aimed at")
	w.inv.current_weapon = w.rifle
	game.step(15)
	E.eq(u.master.input.input_data.fire_button, 1, "the rifle reaches")
	E.eq(u.master.input.input_data.aim.x < 0, true, "aimed at the bug")
	-- The bug runs off past the range: dropped, and the aim let go.
	game.enemies[1].pos = { x = -40, y = 0, z = 0 }
	game.step(20)
	t = u.master.input.input_data
	E.eq(t.fire_button, 0)
	E.eq(t.aim.x, 0, "no aim held after the target is gone")
	-- Back in range, then dead: dropped at once.
	game.enemies[1].pos = { x = 3, y = 0, z = 0 }
	game.step(20)
	E.eq(u.master.input.input_data.aim.x < 0, true)
	game.enemies[1].slave.health.is_dead = true
	game.step(20)
	E.eq(u.master.input.input_data.aim.x, 0, "a dead one is let go")
	E.eq(u.master.input.input_data.fire_button, 0)
	game.enemies[1].slave.health.is_dead = false
	-- Behind a wall: faced a moment, then let go.
	local wall = { alive = true, master = {}, slave = {} }
	rawset(_G, "Actor", { unit = function(a) return a end })
	rawget(_G, "Vector3").length = function(v) return math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z) end
	rawget(_G, "PhysicsWorld").immediate_raycast = function() return { { nil, 1, nil, wall } } end
	game.step(20)
	E.eq(u.master.input.input_data.fire_button, 0, "no shot into the wall")
	game.step(80)
	E.eq(u.master.input.input_data.aim.x, 0, "out of sight for a while: let go")
	bot:fight(false)
end)

test("fight_throws_a_satchel_charged_to_the_targets_distance_one_at_a_time", function()
	local api, game, e = start()
	local bot, u, w = armed_bot(api, game, e)
	local S = char_states({ "CharacterStateIdle", "CharacterStateThrow" })
	local cs = u.master.character
	cs.current_state = S.CharacterStateIdle
	local tw = { child_units = {}, num_mags = 3 }
	local satchel = { alive = true, master = { throwable_weapon = tw }, slave = {} }
	w.inv.support_weapon, w.inv.current_weapon = satchel, satchel
	game.enemies[1].pos = { x = 33, y = 0, z = 0 }
	bot:fight(25, { satchel = { every = 2 } })
	local t
	local pressed = false
	for _ = 1, 40 do
		game.step(1)
		t = u.master.input.input_data
		if t.fire_button == 1 then pressed = true break end
	end
	E.eq(pressed, true, "the throw starts")
	-- 8 metres want a charge of 0.96: the trigger stays down until then.
	cs.current_state, cs.grenade_charge, cs.has_thrown = S.CharacterStateThrow, 0.2, false
	game.step(5)
	E.eq(u.master.input.input_data.fire_button, 1, "charging")
	cs.grenade_charge = 0.97
	game.step(1)
	E.eq(u.master.input.input_data.fire_button, 0, "let go at the distance")
	cs.has_thrown, cs.throw_done = true, true
	tw.child_units = { "one" }
	game.step(1)
	cs.current_state = S.CharacterStateIdle
	local again = 0
	for _ = 1, 150 do
		game.step(1)
		if u.master.input.input_data.fire_button == 1 then again = again + 1 end
	end
	E.eq(again, 0, "one out waits for detonate")
	tw.child_units = {}
	game.enemies[1].pos = { x = 28, y = 0, z = 0 }
	for _ = 1, 150 do
		game.step(1)
		if u.master.input.input_data.fire_button == 1 then again = again + 1 end
	end
	E.eq(again, 0, "never at a target 3 metres off")
	bot:fight(false)
	-- The direct order: the satchel comes out, then a charged throw at the point.
	w.inv.current_weapon = w.rifle
	game.commands = {}
	E.eq(bot:throw_satchel({ x = 25, y = 10 }), true)
	game.step(1)
	E.eq(G.command(game, "inventory", "wield").data.weapon, "support_weapon")
	w.inv.current_weapon = satchel
	game.step(30)
	E.eq(u.master.input.input_data.fire_button, 1, "held for the charge")
	E.eq(u.master.input.input_data.throw, 0)
end)

test("fight_with_the_best_weapon_takes_the_primary_the_support_where_it_hurts_more_and_the_sidearm_last", function()
	local api, game, e = start()
	local bot, u, w = armed_bot(api, game, e)
	local bug = game.enemies[1]
	bug.slave.health.armor_min, bug.slave.health.armor_max = 20, 40
	bug.master.health = bug.slave.health
	-- The machine gun hurts the bug far more than the rifle: it comes out.
	bot:fight(25, { weapon = "best" })
	game.step(40)
	local wields = commands_of(game, "wield")
	E.eq(wields[#wields].data.weapon, "support_weapon")
	-- With an empty machine gun, the rifle.
	w.ammo[w.mg] = { rounds = 0, num_mags = 0 }
	game.step(80)
	wields = commands_of(game, "wield")
	E.eq(wields[#wields].data.weapon, "primary_weapon")
	-- The rifle empty too, with no magazine left: the pistol.
	w.ammo[w.rifle] = { rounds = 0, num_mags = 0 }
	w.inv.current_weapon = w.rifle
	u.pos = { x = 10, y = 0, z = 0 }
	game.step(80)
	wields = commands_of(game, "wield")
	E.eq(wields[#wields].data.weapon, "sidearm_weapon")
	bot:fight(false)
end)

test("a_custom_stratagem_sits_with_its_own_type_or_where_after_says", function()
	local api, game, e = start()
	wire_world(game)
	local ls = rawget(_G, "LoadoutSettings")
	local types = { stratagem_resupply = "supply", stratagem_machinegun = "supply", stratagem_mortar = "defensive", stratagem_reinforce = "special" }
	for _, s in ipairs(ls.stratagems) do s.stratagem_type = types[s.name] or "offensive" end
	local before = {}
	for i, s in ipairs(ls.stratagems) do before[i] = s.name end
	E.eq(select(2, api.stratagems.define({ name = "test_bad", base = "stratagem_mortar", title = "B", after = 5 })), "bad_type")
	local blue = api.stratagems.define({ name = "test_blue", base = "stratagem_mortar", title = "Blue", type = "supply" })
	local placed = api.stratagems.define({ name = "test_after", base = "stratagem_mortar", title = "After", type = "supply", after = "stratagem_resupply" })
	local green = api.stratagems.define({ name = "test_green", base = "stratagem_mortar", title = "Green" })
	for i, name in ipairs(before) do E.eq(ls.stratagems[i].name, name, "the game's ids stay") end
	E.eq(blue.id, #before + 1, "a new id after them")
	E.eq(ls.stratagems[blue.id].stratagem_type, "supply")
	local function groups(...)
		local out = {}
		for i, name in ipairs({ ... }) do out[i] = { name = name, item_index = 1, items = { { name = name } } } end
		return out
	end
	rawset(_G, "MenuScreenLoadout", { setup_loadout = function(self, slot)
		self.parent.players[slot].available_items = { stratagems = { groups = groups("stratagem_resupply", "stratagem_machinegun", "stratagem_mortar",
			"stratagem_airstrike", "test_blue", "test_after", "test_green") } }
	end })
	rawset(_G, "MenuScreenArmoryUnlocks", { on_enter = function(self)
		self.available_items = { stratagems = { groups = {
			{ name = "supply", items = { { name = "stratagem_resupply" }, { name = "stratagem_machinegun" }, { name = "test_blue" }, { name = "test_after" } } },
			{ name = "defensive", items = { { name = "stratagem_mortar" }, { name = "stratagem_turret" }, { name = "test_green" } } },
		} } }
	end })
	hooked(e)
	local loadout = { parent = { players = { {}, {} } } }
	rawget(_G, "MenuScreenLoadout").setup_loadout(loadout, 2)
	E.eq(joined(loadout.parent.players[2].available_items.stratagems.groups),
		"stratagem_resupply,test_after,stratagem_machinegun,test_blue,stratagem_mortar,test_green,stratagem_airstrike",
		"after the last supply stratagem of the game, after the one named, and beside a base of its own type")
	local arsenal = {}
	rawget(_G, "MenuScreenArmoryUnlocks").on_enter(arsenal, {})
	local g = arsenal.available_items.stratagems.groups
	E.eq(joined(g[1].items), "stratagem_resupply,test_after,stratagem_machinegun,test_blue")
	E.eq(joined(g[2].items), "stratagem_mortar,test_green,stratagem_turret")
	E.eq(green.id, #before + 3)
end)

-- Pathing, the fight rules and the tentacles (1.45.0).

test("brain_saves_support_weapons_for_what_deserves_them", function()
	local api = start()
	local b = api.brain
	local function slots(heavy, blast)
		return { primary_weapon = { ready = true, reach = 30, hurt = 75 },
			support_weapon = { ready = true, reach = 30, hurt = 300, heavy = heavy, blast = blast, min_range = blast and blast + 1.5 or nil },
			sidearm_weapon = { ready = true, reach = 20, hurt = 40 } }
	end
	E.eq(b.pick_weapon(slots(), { d = 10, group = 1 }), "primary_weapon", "a lone small enemy: the rifle, though the support hurts more")
	E.eq(b.pick_weapon(slots(), { d = 10, group = 1, armored = true }), "support_weapon", "armored")
	E.eq(b.pick_weapon(slots(), { d = 10, group = 3 }), "support_weapon", "a group, for a sustained weapon")
	E.eq(b.pick_weapon(slots(true), { d = 10, group = 3 }), "primary_weapon", "a heavy weapon is not spent on a small group")
	E.eq(b.pick_weapon(slots(true), { d = 10, group = 1 }), "primary_weapon", "nor on one small enemy")
	E.eq(b.pick_weapon(slots(true), { d = 10, group = 1, large = true }), "support_weapon", "a large enemy deserves it")
	E.eq(b.pick_weapon(slots(true), { d = 10, group = 5 }), "support_weapon", "a big group too")
	E.eq(b.pick_weapon(slots(true, 3), { d = 10, group = 1, large = true, friend_near = true }), "primary_weapon", "not with a friend in the blast")
	E.eq(b.pick_weapon(slots(true, 3), { d = 3, group = 1, large = true }), "primary_weapon", "not this close with a blast")
	local empty = slots()
	empty.primary_weapon.ready = false
	E.eq(b.pick_weapon(empty, { d = 25, group = 1 }), "support_weapon", "the rifle empty: a sustained support weapon carries on")
	local empty_heavy = slots(true)
	empty_heavy.primary_weapon.ready = false
	E.eq(b.pick_weapon(empty_heavy, { d = 25, group = 1 }), "sidearm_weapon", "not a heavy one: the sidearm doesn't reach but is what is left")
	E.eq(b.pick_weapon(slots(), { d = 45, group = 1 }), "primary_weapon", "nothing reaches: the primary to wait with")
end)

test("brain_commits_to_a_target_aims_by_spread_and_clears_friends", function()
	local api = start()
	local b = api.brain
	E.eq(b.keeps(nil), false)
	E.eq(b.keeps({ d = 10 }, 30, 0, { d = 9 }), true, "not for one a little nearer")
	E.eq(b.keeps({ d = 10 }, 30, 2, nil), false, "gone unseen")
	E.eq(b.keeps({ d = 35 }, 30, 0, nil), false, "out of reach")
	E.eq(b.keeps({ d = 18 }, 30, 0, { d = 4 }), false, "something on top of the bot")
	E.eq(b.keeps({ d = 18 }, 30, 0, { d = 16, large = true }), true, "a large one a bit nearer isn't enough to switch")
	E.eq(b.keeps({ d = 18 }, 30, 0, { d = 6, large = true, attacking = true }), false, "much the better target")
	E.eq(b.aim_window(100, 0), b.MIN_WINDOW, "a straight weapon needs the barrel on a far target")
	E.eq(b.aim_window(5, 40) <= b.MAX_WINDOW, true)
	E.eq(b.aim_window(10, 10) > b.aim_window(10, 0), true, "spread widens the window")
	local me, there = { x = 0, y = 0 }, { x = 10, y = 0 }
	E.eq(b.line_clear(me, there, { { x = 5, y = 3 } }, 1.2), true)
	E.eq(b.line_clear(me, there, { { x = 5, y = 0.5 } }, 1.2), false, "in the line")
	E.eq(b.line_clear(me, there, { { x = -3, y = 0 } }, 1.2), true, "behind the shooter")
	E.eq(b.blast_clear(me, there, 3, { { x = 20, y = 0 } }, 1), true)
	E.eq(b.blast_clear(me, there, 3, { { x = 12, y = 1 } }, 1), false, "a friend in the blast")
	E.eq(b.blast_clear(me, { x = 3, y = 0 }, 3, {}, 1), false, "the shooter in the blast")
	E.eq(b.blast_clear(me, there, nil, { { x = 10, y = 0 } }), true, "no blast")
	local px, py = b.separate({ x = 0, y = 0 }, { { x = 1, y = 0 } }, 2.5)
	E.eq(px < 0, true, "pushed away") E.eq(py, 0)
end)

test("brain_moves_with_hysteresis_and_varied_spots", function()
	local api = start()
	local b = api.brain
	local going, speed = b.arrive(2, false)
	E.eq(going, false, "standing, close: stays")
	going, speed = b.arrive(5, false)
	E.eq(going, true) E.eq(speed, 1)
	going = b.arrive(2, true)
	E.eq(going, true, "walking goes on to the spot")
	going = b.arrive(1, true)
	E.eq(going, false, "there")
	E.eq(b.sprints(20, false, 5, false), true, "far behind")
	E.eq(b.sprints(10, true, 5, false), true, "keeps on until close")
	E.eq(b.sprints(7, true, 5, false), false, "caught up")
	E.eq(b.sprints(10, false, 5, false), false, "not started this close")
	E.eq(b.sprints(20, true, 0.2, false), false, "no breath left")
	E.eq(b.sprints(20, false, 5, true), false, "standing to fight")
	E.eq(b.sprints(30, false, 5, true), true, "too far even so")
	local a, c = b.slot(1, 6), b.slot(2, 6)
	E.eq(a.side ~= c.side or a.back ~= c.back, true, "two bots, two spots")
	local s = {}
	local fwd = b.fight_step(s, 2, 30, 0.1, 0.5)
	E.eq(fwd, -1, "too close: back off")
	fwd = b.fight_step(s, 40, 30, 0.1, 0.5)
	E.eq(fwd, 1, "into reach")
	E.eq(select(2, b.fight_step(s, 10, 30, 0.1, 0.5, true)), 0, "a weapon fired from a stand: stands")
	-- A strafe, then a pause.
	local moved, stood = false, false
	for _ = 1, 60 do
		local _, side = b.fight_step(s, 10, 30, 0.1, 0.3)
		if side ~= 0 then moved = true else stood = true end
	end
	E.eq(moved, true) E.eq(stood, true)
end)

test("brain_grenades_keep_friends_out_of_the_blast_and_smoke_covers", function()
	local api = start()
	local b = api.brain
	local function facts(over)
		local f = { count = 2, cooldown = 0, shooter = { x = 0, y = 0 }, point = { x = 10, y = 0 }, d = 10, group = 3, blast = 3.5, friends = {} }
		for k, v in pairs(over or {}) do f[k] = v end
		return f
	end
	local spot = b.grenade("frag", facts())
	E.eq(spot.x, 10)
	E.eq(b.grenade("frag", facts({ count = 0 })), nil, "none left")
	E.eq(b.grenade("frag", facts({ cooldown = 3 })), nil, "waiting")
	E.eq(b.grenade("frag", facts({ d = 5, point = { x = 5, y = 0 } })), nil, "too close")
	E.eq(b.grenade("frag", facts({ group = 1 })), nil, "not on a lone small enemy")
	E.eq(b.grenade("frag", facts({ group = 1, big = true })) ~= nil, true, "a big one is worth it")
	E.eq(b.grenade("frag", facts({ friends = { { x = 11, y = 1 } } })), nil, "a friend at the target")
	E.eq(b.grenade("frag", facts({ friends = { { x = 5, y = 0 } } })), nil, "a friend where a short throw lands")
	E.eq(b.grenade("smoke", facts()), nil, "no smoke before shots come in")
	local cover = b.grenade("smoke", facts({ under_fire = true, enemies = 3 }))
	E.eq(cover.x, 6, "between the bot and them")
end)

test("nav_grid_search_goes_around_what_is_blocked", function()
	local api = start()
	local function wall(x, y) return x == 5 and y > -4 and y < 4 end
	local path = api.nav.search_grid(0, 0, 10, 0, wall)
	E.eq(path[#path].x, 10)
	local around = false
	for _, c in ipairs(path) do
		E.eq(wall(c.x, c.y), false)
		if math.abs(c.y) >= 4 then around = true end
	end
	E.eq(around, true)
	E.eq(api.nav.search_grid(0, 0, 10, 0, function(x) return x == 5 end, 500), nil, "no way through a wall with no end, within the limit")
end)

local function ground_rays(pit, wall)
	local actor = { alive = true }
	rawset(_G, "Actor", { unit = function() return actor end })
	rawget(_G, "Unit").has_data = function() return true end
	local v3 = rawget(_G, "Vector3")
	rawget(_G, "PhysicsWorld").immediate_raycast = function(_, from, dir, range)
		if dir.z < -0.5 then
			if pit(from.x, from.y) then return false end
			return true, v3(from.x, from.y, 0), 3, v3(0, 0, 1), actor
		end
		for t = 0, range, 0.25 do
			if wall and wall(from.x + dir.x * t, from.y + dir.y * t) then return true, v3(from.x, from.y, 0), t, v3(0, 0, 1), actor end
		end
		return false
	end
end

test("nav_walkable_path_and_a_step_guard_keep_off_a_pit_and_walls", function()
	local api, game, e = start()
	bot_world(game, e)
	local function pit(x, y) return x >= 4 and x <= 7 and y > -6 and y < 6 end
	ground_rays(pit)
	E.eq((api.nav.walkable({ x = 0, y = 0, z = 0 })), true)
	E.eq(select(2, api.nav.walkable({ x = 5, y = 0, z = 0 })), "pit", "no ground: lava or a drop")
	E.eq(select(2, api.nav.walk_clear({ x = 0, y = 0, z = 0 }, { x = 10, y = 0, z = 0 })), "pit")
	E.eq((api.nav.walk_clear({ x = 0, y = 8, z = 0 }, { x = 10, y = 8, z = 0 })), true)
	local path, status = api.nav.path({ x = 0, y = 0, z = 0 }, { x = 12, y = 0, z = 0 })
	E.eq(status, "full")
	local around = false
	for _, q in ipairs(path) do
		E.eq(pit(q.x, q.y), false, "the route stays off the pit")
		if math.abs(q.y) >= 6 then around = true end
	end
	E.eq(around, true, "round the end of it")
	-- A wall is rounded too.
	ground_rays(function() return false end, function(x, y) return x >= 4.4 and x <= 4.6 and math.abs(y) < 5 end)
	local routed = api.nav.path({ x = 0, y = 0.5, z = 0 }, { x = 8, y = 0.5, z = 0 })
	E.eq(type(routed), "table")
	-- Too far for one search, and nothing to cast with.
	E.eq(select(2, api.nav.path({ x = 0, y = 0 }, { x = 200, y = 0 })), "far")
end)

test("a_navigating_bot_walks_around_a_pit_and_never_onto_it", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add({ bare = true })
	local u = game.bare
	body_health(u)
	u.pos = { x = 2, y = 0, z = 0 }
	local function pit(x, y) return x >= 4 and x <= 7 and y > -6 and y < 6 end
	ground_rays(pit)
	E.eq(bot:navigating(), false)
	E.eq(bot:navigate(true), bot)
	E.eq(bot:navigating(), true)
	-- Headed straight at the pit from next to it: turned aside.
	u.pos = { x = 3, y = 0, z = 0 }
	bot:move({ x = 1, y = 0 })
	game.step(3)
	local mv = u.master.input.input_data.move
	E.eq(mv.x < 0.99, true, "not straight on")
	E.eq(math.abs(mv.y) > 0.1, true, "aside")
	-- A go_to finds the way around.
	u.pos = { x = 0, y = 0, z = 0 }
	bot:hold()
	bot:go_to({ x = 12, y = 0 })
	local turned = false
	for _ = 1, 90 do
		game.step(1)
		local q = u.master.input.input_data.move
		if math.abs(q.y) > 0.3 then turned = true end
		E.eq(pit(u.pos.x, u.pos.y), false)
	end
	E.eq(turned, true, "the search found the way round")
	bot:navigate(false)
	E.eq(bot:navigating(), false)
end)

test("bare_bots_are_out_of_the_camera_by_default_and_movement_smooths_and_spaces_them", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add({ bare = true })
	local u = game.bare
	body_health(u)
	u.master.camera_target = { active = true }
	u.master.mover = { keep_inside_screen = true }
	game.step(1)
	local camera = commands_of(game, "deactivate")
	E.eq(#camera > 0, true, "off the camera target")
	E.eq(#commands_of(game, "keep_inside_screen") > 0, true, "off the leash")
	E.eq(bot:in_camera(), false)
	-- Moving smoothly: the stick doesn't jump to the new way in one frame.
	E.eq(bot:movement({ seed = 3 }), bot)
	bot:move({ x = 1, y = 0 })
	game.step(1)
	local first = u.master.input.input_data.move.x
	E.eq(first > 0 and first < 1, true, "eased, not snapped")
	game.step(60)
	E.eq(u.master.input.input_data.move.x > 0.9, true, "and gets there")
	E.eq(bot:movement(false), bot)
end)

test("tentacles_count_as_hazards_and_a_bot_gets_out_of_their_reach", function()
	local api, game, e = start()
	bot_world(game, e)
	local pad = rawget(_G, "ControllerSettings").pad
	pad[#pad + 1] = { func = "pressed", output_name = "dodge_pressed" }
	local tent = { alive = true, owned = true, pos = { x = 0, y = 0, z = 0 }, master = {}, slave = {} }
	game.slaves.melee_turret = { [tent] = { state = { health_state = { is_dead = false } } } }
	local found = api.enemies.tentacles({ x = 1, y = 0 }, 30)
	E.eq(#found, 1) E.eq(found[1].unit, tent) E.eq(found[1].reach, 5)
	local h = api.bots.hazards({ x = 1, y = 0 }, 30)
	E.eq(h[1].kind, "tentacle") E.eq(h[1].radius, 5)
	local bot = api.bots.add({ bare = true })
	local u = game.bare
	body_health(u)
	u.pos = { x = 3, y = 0, z = 0 }
	bot:avoid_shots(true, { melee = true })
	local dove = 0
	for _ = 1, 8 do
		game.step(1)
		if u.master.input.input_data.dodge_pressed == true then dove = dove + 1 end
	end
	E.eq(bot:avoiding(), true)
	E.eq(u.master.input.input_data.move.x, 1, "straight away from it")
	E.eq(dove, 2, "one dive, held two frames")
	-- A dead one no longer counts.
	game.slaves.melee_turret[tent].state.health_state.is_dead = true
	E.eq(#api.enemies.tentacles({ x = 1, y = 0 }, 30), 0)
end)

test("fight_threat_saves_the_support_weapon_and_holds_a_blast_that_would_catch_a_friend", function()
	local api, game, e = start()
	local bot, u, w = armed_bot(api, game, e)
	w.inv.current_weapon = w.rifle
	local ls = rawget(_G, "LoadoutSettings")
	ls.get_upgraded_settings = function(unit)
		if unit == w.mg then return { explosive_info = { blast_power = 200, blast_radius = 3 } } end
		return {}
	end
	-- One small bug at 22 metres: the rifle stays out and fires.
	local bug = game.enemies[1]
	bug.slave.health.armor_min, bug.slave.health.armor_max = 0, 0
	bug.master.health = bug.slave.health
	bug.pos = { x = 12, y = 0, z = 0 }
	bot:fight(25, { weapon = "threat" })
	local fired = false
	for _ = 1, 40 do
		game.step(1)
		if u.master.input.input_data.fire_button == 1 then fired = true end
	end
	E.eq(fired, true, "fires with the rifle")
	local wields = commands_of(game, "wield")
	E.eq(wields[#wields] and wields[#wields].data.weapon or "primary_weapon", "primary_weapon")
	-- An armored one, away from the player standing by, the support weapon out...
	bug.pos = { x = 12, y = 0, z = 0 }
	bug.slave.health.armor_min, bug.slave.health.armor_max = 60, 80
	game.step(1)
	bot:fight(25, { weapon = "threat" })
	game.step(40)
	wields = commands_of(game, "wield")
	E.eq(wields[#wields].data.weapon, "support_weapon", "this one deserves it")
	-- ...with the bot aimed: a friend beside the bug holds the blast weapon's fire.
	w.inv.current_weapon = w.mg
	bot:fight(25, { weapon = "threat" })
	game.step(30)
	E.eq(u.master.input.input_data.fire_button, 1, "fires it while the blast is clear")
	local friend = { alive = true, owned = true, pos = { x = 13, y = 1, z = 0 }, master = {}, slave = { health = {} } }
	game.slaves.character = { [friend] = { state = {} } }
	game.step(5)
	E.eq(u.master.input.input_data.fire_button, 0, "a friend in the blast: no shot")
	bot:fight(false)
end)

test("auto_grenades_throws_at_a_big_enemy_and_holds_with_a_friend_in_the_blast", function()
	local api, game, e = start()
	local bot, u, w = armed_bot(api, game, e)
	w.inv.current_weapon, w.inv.num_grenades = w.rifle, 2
	local bug = game.enemies[1]
	bug.pos = { x = 15, y = 0, z = 0 }
	bug.slave.health.hitpoints = 2000
	bug.master.health = bug.slave.health
	local friend = { alive = true, owned = true, pos = { x = 16, y = 1, z = 0 }, master = {}, slave = { health = {} } }
	game.slaves.character = { [friend] = { state = {} } }
	bot:fight(25, { weapon = "threat" })
	E.eq(bot:auto_grenades(true), bot)
	game.step(60)
	E.eq(bot:throwing(), false, "a friend beside the target: no grenade")
	game.slaves.character = {}
	local thrown = false
	for _ = 1, 60 do
		game.step(1)
		if bot:throwing() then thrown = true end
	end
	E.eq(thrown, true, "the blast clear: one goes")
	E.eq(u.master.input.input_data.fire_button, 0, "holding fire while it throws")
	bot:auto_grenades(false)
	bot:fight(false)
end)

test("brain_engages_threats_only_and_bursts", function()
	local api = start()
	local b = api.brain
	E.eq(b.engages({ d = 10 }), true)
	E.eq(b.engages({ d = 24 }), false, "a far enemy that hasn't noticed anyone")
	E.eq(b.engages({ d = 24, aware = true }), true, "already after the squad")
	E.eq(b.engages({ d = 24, large = true }), true, "a large one is worth it further out")
	local s = {}
	local on, off = 0, 0
	for _ = 1, 100 do
		if b.burst(s, 0.05) then on = on + 1 else off = off + 1 end
	end
	E.eq(on > 30 and off > 30, true, "on and off in turn")
end)

test("nav_keeps_a_body_off_the_rim_stands_with_no_route_and_flags_a_detour", function()
	local api, game, e = start()
	bot_world(game, e)
	local function pit(x, y) return x >= 4 and x <= 7 and y > -6 and y < 6 end
	ground_rays(pit)
	local path = api.nav.path({ x = 0, y = 0, z = 0 }, { x = 12, y = 0, z = 0 })
	for _, q in ipairs(path) do
		local rim = pit(q.x + 1, q.y) or pit(q.x - 1, q.y) or pit(q.x, q.y + 1) or pit(q.x, q.y - 1)
		E.eq(rim, false, "a body-width off the rim, with room to keep it")
	end
	-- A straight walk that shaves the rim is refused.
	E.eq((api.nav.walk_clear({ x = 0, y = 6.5, z = 0 }, { x = 12, y = 6.5, z = 0 })), false)
	E.eq((api.nav.walk_clear({ x = 0, y = 8, z = 0 }, { x = 12, y = 8, z = 0 })), true)
	-- A goal a long way round flags the detour; a route state finds it within some frames.
	local s = api.nav.new_route()
	for _ = 1, 40 do
		api.nav.frame(0.016)
		api.nav.route(s, { x = 3, y = 0, z = 0 }, 8, 0, 0.016)
	end
	E.eq(api.nav.detouring(s), true)
	-- An island with no way off: no route across, and the guard won't take the step.
	ground_rays(function(x, y) return math.abs(x) > 3 or math.abs(y) > 3 end)
	local s2 = api.nav.new_route()
	local gx = api.nav.route(s2, { x = 0, y = 0, z = 0 }, 20, 0, 0.016)
	E.eq(gx == nil or gx <= 3.5, true, "stands, or stays on the ground it has")
	E.eq(api.nav.safe_heading({ x = 2.8, y = 0, z = 0 }, 1, 0, 2) == 1, false, "no straight step east at the very rim")
end)

test("the_step_guard_is_last_and_a_fall_goes_back_to_solid_ground", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add({ bare = true })
	local u = game.bare
	body_health(u)
	u.master.mover = { velocity = { x = 7, y = 0, z = 0 } }
	local function pit(x, y) return x >= 4 and y > -30 and y < 30 end
	ground_rays(pit)
	rawget(_G, "Unit").mover = function() return {} end
	rawget(_G, "Unit").mover_fits_at = function() return true end
	bot:navigate(true):movement({ seed = 2 })
	-- At sprint speed the guard looks further: 3 metres short of the rim is too close heading straight at it.
	u.pos = { x = 1.2, y = 0, z = 0 }
	bot:move({ x = 1, y = 0 })
	game.step(2)
	local mv = u.master.input.input_data.move
	E.eq(mv.x < 0.5, true, "turned or stopped, not eased on toward the rim")
	-- Knocked over the rim: back to the last solid spot.
	bot:hold()
	u.pos = { x = 0, y = 0, z = 0 }
	game.step(30)
	u.pos = { x = 5, y = 0, z = -0.9 }
	game.step(1)
	u.pos = { x = 5, y = 0, z = -1 }
	game.step(1)
	local sent = commands_of(game, "position_teleport")
	E.eq(#sent, 1, "one rescue")
	E.eq(sent[1].data.x, 0)
	bot:navigate(false)
end)

test("a_bare_bot_out_of_view_gets_the_games_arrow_and_no_card", function()
	local api, game, e = start()
	bot_world(game, e)
	rawset(_G, "Vector2", function(x, y) return { x = x, y = y } end)
	local bot = api.bots.add({ bare = true, name = "Lost" })
	local u = game.bare
	body_health(u)
	local arrows, texts = {}, {}
	local gui = { screen_resolution = { width = 1920, height = 1080 }, ui_scale = 1 }
	function gui:set_current_font() end
	function gui:set_ignore_position_scale() end
	function gui:set_ignore_size_scale() end
	function gui:text(text) texts[#texts + 1] = text end
	function gui:rotated_image(name, pos) arrows[#arrows + 1] = { name = name, pos = pos } end
	local hud = { hd_gui = gui, plugins_enabled = true, gui_metrics_cacher = { get_text_extents = function() return 60, 20 end } }
	rawget(_G, "CameraManager").get_viewport = function() return { world_to_viewport = function(_, p) return { x = p.x * 10, y = 7, z = p.y * 10 } end } end
	u.pos = { x = -50, y = 1, z = 0 }
	rawget(_G, "Hud").update(hud, 0.016)
	E.eq(#arrows, 1)
	E.eq(arrows[1].name, "icon_outofscreen_player_01")
	E.eq(arrows[1].pos.x >= 96, true, "held inside the screen's edge, as the game holds it")
	E.eq(texts[1], "Lost")
	-- In view: the name, no arrow.
	u.pos = { x = 4, y = 4, z = 0 }
	arrows, texts = {}, {}
	rawget(_G, "Hud").update(hud, 0.016)
	E.eq(#arrows, 0) E.eq(texts[1], "Lost")
end)

test("add_ammo_goes_through_the_games_set_ammo", function()
	local api, game, e = start()
	local bot, u, w = armed_bot(api, game, e)
	local sent = {}
	local aux = rawget(_G, "EntityAux")
	aux.has_interface = function() return true end
	aux.queue_command_master_interface = function(weapon, iface, cmd, data) sent[#sent + 1] = { weapon = weapon, iface = iface, cmd = cmd, data = data } end
	E.eq(bot:add_ammo("primary", 2), true)
	E.eq(sent[1].weapon, w.rifle) E.eq(sent[1].iface, "weapon") E.eq(sent[1].cmd, "set_ammo")
	E.eq(sent[1].data.num_mags, 6, "added to the four it had") E.eq(sent[1].data.num_rounds, nil)
	E.eq(bot:add_ammo("support", nil, 1), true)
	E.eq(sent[2].data.num_rounds, 101)
	E.eq(select(2, bot:add_ammo("nope", 1)), "bad_slot")
end)

test("a_threat_fight_holds_fire_on_far_quiet_enemies_and_bursts_the_rifle", function()
	local api, game, e = start()
	local bot, u, w = armed_bot(api, game, e)
	w.inv.current_weapon = w.rifle
	rawget(_G, "EntityAux").state_master_interface = function(unit) return w.ammo[unit] end
	local bug = game.enemies[1]
	bot:fight(25, { weapon = "threat" })
	-- 22 metres off and not after anyone: left alone.
	game.step(40)
	E.eq(u.master.input.input_data.fire_button, 0, "no shot at a far quiet enemy")
	bug.pos = { x = 12, y = 0, z = 0 }
	local on, off = 0, 0
	for _ = 1, 150 do
		game.step(1)
		if u.master.input.input_data.fire_button == 1 then on = on + 1 else off = off + 1 end
	end
	E.eq(on > 20 and off > 20, true, "short bursts")
	-- The target falls: the trigger comes off at once.
	game.enemies[1].slave.health.is_dead = true
	game.step(1)
	E.eq(u.master.input.input_data.fire_button, 0, "stops with the target")
	bot:fight(false)
end)

-- API 1.48.0: the first shot with the aim up, delivering beside a collection point, pickups, aiming on the move, nil results.

test("a_bot_holds_the_aim_up_before_firing_a_heavy_weapon", function()
	local api, game, e = start()
	local bot, u, w = armed_bot(api, game, e)
	local S = char_states({ "CharacterStateIdle", "CharacterStateAim", "CharacterStateAimFire" })
	local cs = u.master.character
	cs.current_state = S.CharacterStateAim
	w.inv.current_weapon = w.mg
	w.ammo[w.mg].move_speed_aim = 0
	w.ammo[w.mg].attach_node = 7
	u.pos = { x = 10, y = 0, z = 0 }
	local barrel_down = true
	local real_forward = rawget(_G, "Quaternion").forward
	rawget(_G, "Unit").world_rotation = function(_, node) return node == 7 and "barrel" or "flat" end
	rawget(_G, "Quaternion").forward = function(rot)
		if rot == "flat" then return { x = -1, y = 0, z = 0 } end
		if rot == "barrel" then return { x = -1, y = 0, z = barrel_down and -0.9 or 0 } end
		return real_forward(rot)
	end
	bot:fight(25)
	game.step(25)
	E.eq(u.master.input.input_data.fire_button, 0, "the weapon is still coming up")
	game.step(25)
	E.eq(u.master.input.input_data.fire_button, 0, "held long enough, but the barrel is still down")
	barrel_down = false
	game.step(5)
	E.eq(u.master.input.input_data.fire_button, 1, "fires once level")
	-- The rifle comes out: the hold starts over, and a lighter weapon waits less.
	w.inv.current_weapon = w.rifle
	game.step(2)
	E.eq(u.master.input.input_data.fire_button, 0, "a new weapon is brought up first")
	game.step(25)
	E.eq(u.master.input.input_data.fire_button, 1)
end)

test("a_bot_that_is_never_seen_aiming_still_shoots_in_the_end", function()
	local api, game, e = start()
	local bot, u = armed_bot(api, game, e)
	local S = char_states({ "CharacterStateIdle", "CharacterStateAim" })
	u.master.character.current_state = S.CharacterStateIdle
	u.pos = { x = 10, y = 0, z = 0 }
	bot:fight(25)
	game.step(20)
	E.eq(u.master.input.input_data.fire_button, 0)
	game.step(120)
	E.eq(u.master.input.input_data.fire_button, 1, "after the limit")
end)

local function carrying_bot(api, game, e, to_x)
	bot_world(game, e)
	local S = char_states({ "CharacterStateIdle", "CharacterStateCarry" })
	rawget(_G, "Unit").node = function() return 2 end
	local bot = api.bots.add()
	local u = game.land(2, { x = 1, y = 1, z = 0 })
	local cs = u.master.character
	u.master.interactor = {}
	local drive = { alive = true, owned = true, pos = { x = 2, y = 1, z = 0 }, master = {}, slave = { objective_carry_object = {} } }
	local cst = { mission_state = "pending" }
	game.masters.objective_carry_object = { [drive] = { state = cst } }
	game.slaves.objective_carry_object = { [drive] = { state = cst } }
	local spot = { alive = true, owned = true, pos = { x = to_x, y = 1, z = 0 }, master = {}, slave = {} }
	game.slaves.droppoint = { [spot] = { state = {}, settings = { droppoint_info = { droppoint_joints = { "j1" } } } } }
	cs.current_state, cs.current_carry_unit = S.CharacterStateCarry, drive
	cst.carrier = u
	return bot, u, cst, drive
end

test("a_bot_stuck_in_front_of_a_collection_point_puts_the_thing_down_where_the_game_counts_it", function()
	local api, game, e = start()
	local bot, u, cst, drive = carrying_bot(api, game, e, 21)
	local done
	E.eq(bot:deliver(drive, function(ok, why) done = { ok, why } end), true)
	game.step(2)
	u.pos = { x = 17, y = 1, z = 0 }
	game.commands = {}
	game.step(90)
	E.eq(G.command(game, "character", "drop_carry"), nil, "too far for the game, and still has to walk")
	E.eq(u.master.input.input_data.move.x, 1, "keeps going")
	-- Stood in front of the structure, within what the game counts: the walk can't get closer.
	u.pos = { x = 18.5, y = 1, z = 0 }
	cst.near_drop_off = true
	game.commands = {}
	game.step(60)
	E.eq(G.command(game, "character", "drop_carry").unit, u, "put down where it stands")
	E.eq(done, nil, "waits for the game to count it")
	cst.mission_state = "complete"
	game.step(2)
	E.eq(done[2], "delivered")
end)

local function ground_world(game, lobby_is_host)
	local gun = { alive = true, owned = true, pos = { x = 5, y = 0, z = 0 }, master = {}, slave = {} }
	game.slaves.weapon_pickup = { [gun] = { state = { enabled = true }, settings = { pickup_info = { weapon_path = "equipment/wep_rpg_01" } } } }
	game.masters.weapon_pickup = { [gun] = { state = { hide_time = 0 } } }
	local gone = {}
	game.state.entity_spawner.despawn_entity = function(_, u) gone[#gone + 1] = u end
	game.state.entity_storage = { go_id = function() return 77 end, unit = function(_, id) return id == 77 and gun or nil end }
	game.state.mission_seed = 1234
	if lobby_is_host ~= nil then
		rawget(_G, "NetworkGlobal").lobby.is_host = function() return lobby_is_host end
	end
	return gun, gone
end

test("a_pickup_is_listed_and_goes_for_every_machine_when_its_owner_removes_it", function()
	local api, game = start()
	local gun, gone = ground_world(game)
	local list = api.world.pickups({ x = 0, y = 0 }, 30)
	E.eq(#list, 1)
	E.eq(list[1].unit, gun)
	E.eq(list[1].kind, "weapon_pickup")
	E.eq(list[1].owned, true)
	E.eq(list[1].opening, false)
	E.eq(list[1].weapon, "equipment/wep_rpg_01")
	E.eq(list[1].position.x, 5)
	E.eq(#api.world.pickups({ x = 100, y = 0 }, 5), 0, "out of the radius")
	E.eq(#api.world.pickups(nil, nil, { "ammo_pickup" }), 0, "only the kinds asked for")
	game.masters.weapon_pickup[gun].state.hide_time = 2
	E.eq(api.world.pickups()[1].opening, true, "still in the crate")
	E.eq(api.world.remove_pickup(gun), true)
	E.eq(gone[1], gun, "the game's destruction, so the object goes on every machine")
	E.eq(select(2, api.world.remove_pickup({ alive = false })), "gone")
	E.eq(select(2, api.world.remove_pickup({ alive = true })), "not_a_pickup")
end)

test("a_client_can_only_remove_what_it_owns_and_the_host_asks_the_owner", function()
	local host_lobby = { my_id = "me", members = { "me", "p2" }, data = {}, extra = {} }
	local api, game = start({ lobby = host_lobby })
	local gun, gone = ground_world(game, true)
	gun.owned = false
	E.eq(select(2, api.world.remove_pickup(gun)), "asked", "the host asks the owner")
	E.eq(#gone, 0, "never destroys what another machine holds")
	E.eq(host_lobby.published["obsidian.api:remove_pickup"], "1234;1@77")
end)

test("a_client_removes_what_the_host_asks_for_and_only_what_it_owns", function()
	local client_lobby = { my_id = "me", members = { "me", "friend" }, data = {}, extra = { friend = {} } }
	local capi, cgame, ce = start({ lobby = client_lobby, host = false })
	local world = ce.loaded["obsidian/mods/obsidian.api/lib/world"]
	local function looks(n) for _ = 1, n do world.tick() end end
	local cgun, cgone = ground_world(cgame, false)
	cgun.owned = false
	E.eq(select(2, capi.world.remove_pickup(cgun)), "not_owner", "another client's: refused")
	cgun.owned = true
	-- A request from before this machine started looking is not acted on, a new one is.
	client_lobby.extra.friend["obsidian.api:remove_pickup"] = "1234;1@77"
	looks(30)
	E.eq(#cgone, 0, "an old request")
	client_lobby.extra.friend["obsidian.api:remove_pickup"] = "1234;1@77|2@77"
	looks(30)
	E.eq(cgone[1], cgun, "the owner removes what the host asked for")
end)

test("the_aiming_and_reloading_speed_effects_write_the_weapon_and_give_it_back", function()
	local api, game, e = start()
	local weapon = { alive = true, master = {}, slave = {} }
	local ws = { move_speed_aim = 0, move_speed_reload = 0.5 }
	game.me.master.inventory.current_weapon = weapon
	rawget(_G, "EntityAux").state_interface = function() return ws end
	E.eq(api.effects.set("aim_move_speed", 1.5), true)
	e:frames(2)
	E.eq(ws.move_speed_aim, 1.5, "a rooted weapon walks")
	ws.move_speed_aim = 0
	e:frames(1)
	E.eq(ws.move_speed_aim, 1.5, "kept up: a reload of the settings writes it back")
	api.effects.set("reload_move_speed", 1)
	e:frames(1)
	E.eq(ws.move_speed_reload, 1)
	api.effects.set("aim_move_speed", false)
	api.effects.set("reload_move_speed", false)
	E.eq(ws.move_speed_aim, 0, "the weapon's own back")
	E.eq(ws.move_speed_reload, 0.5)
end)

test("hooks_keep_every_result_a_game_function_gives_nil_ones_too", function()
	local api, game, e = start()
	local answers = { {}, nil, nil }
	rawset(_G, "ProvinggroundsConditions", { remove_blacklisted_strats = function() return answers[1], answers[2], answers[3] end })
	rawset(_G, "Hud", rawget(_G, "Hud") or {})
	rawget(_G, "Hud").draw_map = function() return nil end
	hooked(e)
	local pc = rawget(_G, "ProvinggroundsConditions")
	E.eq(select("#", pc.remove_blacklisted_strats({})), 3, "two trailing nils still answered")
	local a, b, c = pc.remove_blacklisted_strats({})
	E.eq(type(a), "table")
	E.eq(b, nil)
	E.eq(c, nil)
	E.eq(select("#", rawget(_G, "Hud").draw_map({}, 0, 0, {}, {})), 1, "a single nil result is still a result")
end)

test("without_save_data_the_unlocks_stay_in_the_loaders_storage_and_a_sandbox_is_not_needed", function()
	local opts = { locked = LOCKED.locked, loaded = { ["obsidian/loader/save_data"] = { api = function() return nil end, setup = function() end } } }
	local api, game, e = start(opts)
	rawget(_G, "LoadoutSettings").default_loadout.primary_weapon = "weapon_other"
	game.save.user.player_xp = game.save.user.player_xp + 1
	wire_world(game)
	hooked(e)
	E.eq(rawget(_G, "obsidian").save_data, nil, "a loader from before save_data")
	api.stratagems.define({ name = "test_manual", base = "stratagem_machinegun", title = "Manual", unlock = "manual" })
	E.eq(api.stratagems.unlock("test_manual"), true)
	e:frames(1)
	E.eq(rawget(_G, "obsidian").storage.get("stratagem_unlocks"), "test_manual")
	E.eq(api.catalog.unlocked("test_manual"), true)
end)

-- The Third Person Camera mod: a level camera at (0, 0, 20) looking along +y, with a projection that
-- mirrors a point behind it, as a real one does.
local function level_camera()
	local V = rawget(_G, "Vector3")
	return { get_camera = function() return "camera" end,
		screen_to_world = function() return V(0, 10, 20) end,
		world_to_viewport = function(_, p)
			local d = p.y ~= 0 and p.y or 0.001
			return { x = 960 + p.x / d * 500, y = d, z = 540 + (p.z - 20) / d * 500 }
		end }
end

test("a_bot_behind_a_level_camera_gets_the_arrow_on_its_side_and_no_mirrored_name", function()
	local api, game, e = start()
	bot_world(game, e)
	rawset(_G, "Vector2", function(x, y) return { x = x, y = y } end)
	api.bots.add({ bare = true, name = "Back" })
	local u = game.bare
	body_health(u)
	local arrows, texts = {}, {}
	local gui = { screen_resolution = { width = 1920, height = 1080 }, ui_scale = 1 }
	function gui:set_current_font() end
	function gui:set_ignore_position_scale() end
	function gui:set_ignore_size_scale() end
	function gui:text(text, pos) texts[#texts + 1] = { text = text, pos = pos } end
	function gui:rotated_image(name, pos) arrows[#arrows + 1] = { name = name, pos = pos } end
	local hud = { hd_gui = gui, plugins_enabled = true, gui_metrics_cacher = { get_text_extents = function() return 60, 20 end } }
	local view = level_camera()
	rawget(_G, "CameraManager").get_viewport = function() return view end
	u.pos = { x = 2, y = 10, z = 20 }
	rawget(_G, "Hud").update(hud, 0.016)
	E.eq(#arrows, 0, "in front: the name only")
	E.eq(texts[1].pos.x, 1060 - 30 + 6)
	-- Two metres right and ten behind: the projection puts it left of the middle, on the screen.
	u.pos = { x = 2, y = -10, z = 20 }
	arrows, texts = {}, {}
	rawget(_G, "Hud").update(hud, 0.016)
	E.eq(#arrows, 1, "behind: the arrow, not a name over the mirrored spot")
	E.eq(arrows[1].pos.x > 960, true, "on the right, where the bot is")
end)

test("the_third_person_cameras_pad_input_passes_over_the_bots", function()
	local api, game, e = start()
	bot_world(game, e)
	local bot = api.bots.add({ name = "Dummy" })
	local u = game.land(2)
	local cm = rawget(_G, "CameraManager")
	local human, seen, extra = { pos = { x = 0, y = 0, z = 0 } }, {}, {}
	function cm:mod_split_extra() return false end
	function cm:mod_split_input(unit) seen[#seen + 1] = { "split", unit } end
	function cm:mod_note_local(unit) seen[#seen + 1] = { "note", unit } end
	function cm:mod_buttons(unit) seen[#seen + 1] = { "buttons", unit } end
	local own = cm.mod_split_extra
	rawget(_G, "InputComponent").update_masters = function()
		for _, unit in ipairs({ u, human }) do
			cm:mod_buttons(unit)
			cm:mod_note_local(unit)
			extra[#extra + 1] = cm:mod_split_extra(unit)
		end
	end
	e.opts.modules["lua/components/input_component"] = true
	rawget(_G, "require")("lua/components/input_component")
	bot:move({ x = 1, y = 0 })
	game.step(1)
	E.eq(extra[1], true, "the bot skips the mod's part for a pad player")
	E.eq(extra[2], false, "the human doesn't")
	E.eq(#seen, 2)
	E.eq(seen[1][2], human) E.eq(seen[2][2], human)
	E.eq(cm.mod_split_extra, own, "put back after the input")
	E.eq(u.master.input.input_data.move.x, 1, "the bot keeps the stick it was given")
end)

test("the_cursor_in_third_person_is_the_crosshair_past_the_player", function()
	local api, game = start()
	local V = rawget(_G, "Vector3")
	local st = game.state
	local asked, from = nil, nil
	st.viewport.screen_to_world = function(_, x, y) asked = { x, y } return V(0, 1, 20) end
	rawget(_G, "PhysicsWorld").immediate_raycast = function(_, f) from = f return true, V(0, 30, 0) end
	rawget(_G, "Application").resolution = function() return 1920, 1080 end
	game.me.pos = { x = 0.5, y = 5, z = 18 }
	local cm = rawget(_G, "CameraManager")
	cm.mod_cfg = {}
	E.eq(api.world.cursor().y, 30)
	E.eq(asked[1], 960) E.eq(asked[2], 540, "the middle of the screen, where the crosshair is")
	E.eq(from.y, 5.6, "the ray starts past the player's own body")
	cm.mod_cfg = nil
	api.world.cursor()
	E.eq(from.y, 0, "top-down: from the camera, through the mouse")
	E.eq(asked[1] == 960 and asked[2] == 540, false)
end)

test("a_chat_line_goes_out_under_this_players_index", function()
	local api, game = start()
	local sent = nil
	game.state.text_chat = { network_router = { transmit_to_all = function(_, name, index, text) sent = { name, index, text } end },
		get_typing_player = function() return { player_index = 2 } end }
	E.eq(api.ui.chat("Look here"), true)
	E.eq(sent[1], "rpc_text_chat")
	E.eq(sent[2], 2)
	E.eq(sent[3], "Look here")
	E.eq(select(2, api.ui.chat("")), "bad_type")
	E.eq(select(2, api.ui.chat(string.rep("a", 201))), "out_of_range")
	game.state.text_chat = nil
	E.eq(select(2, api.ui.chat("Look here")), "not_available")
end)

test("the_stratagem_of_a_dropped_weapon_or_pack_is_found_by_any_of_its_paths", function()
	local api = start()
	E.eq(api.catalog.stratagem_of("equipment/mg_pickup").name, "stratagem_machinegun")
	E.eq(api.catalog.stratagem_of("equipment/mg").name, "stratagem_machinegun")
	E.eq(api.catalog.stratagem_of("equipment/pack").name, "stratagem_jumppack")
	E.eq(api.catalog.stratagem_of("equipment/pack_dlc").name, "stratagem_pack_dlc", "a teammate's paid pack is named too")
	E.eq(api.catalog.stratagem_of("equipment/rifle"), nil)
	E.eq(api.catalog.stratagem_of(nil), nil)
end)

return T
