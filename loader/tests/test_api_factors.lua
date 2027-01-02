-- Obsidian API: the factors mods put on a Helldiver (api.player.scale_damage with the hit, scale_slow, add_regen,
-- scale_stamina, scale_detection, api.gear.scale_reload and scale_swap, api.stratagems.scale_cooldown), and api.player.bubble.
local E = require "fake_engine"
local G = require "fake_game"
local T = {}
local function test(name, fn) T[#T + 1] = { name, fn } end

-- What the game's own functions do, as far as the factors use them.
local function start(before)
	local e, game = G.start({ "obsidian.api" })
	rawget(_G, "Unit").world_rotation = function() return "rotation" end
	if before then before(game) end
	e.opts.modules["x"] = true
	rawget(_G, "require")("x")
	e:core().current = e:core().mods_by_id["obsidian.api"]
	return rawget(_G, "obsidian").import("obsidian.api"), game, e
end

local function hit_with(game, data)
	data.power = 10
	rawget(_G, "HealthComponent").command_master({}, game.me, {}, "do_damage", data)
end
local function hits(game)
	rawget(_G, "HealthComponent").command_master = function(_, u, _, name, data)
		if name == "do_damage" then game.cost = rawget(_G, "HealthComponent").calculate_damage(u, data.power) end
	end
end

test("a_damage_factor_is_told_what_hits", function()
	local api, game = start(function(game)
		hits(game)
		rawget(_G, "StatusTemplateSettings").poison_slow = { amount = 0.6, element = "poison", status_name = "slow" }
	end)
	local flamer = { alive = true, master = { flameweapon = {} }, slave = {}, pos = { x = 1, y = 1, z = 0 } }
	local gun = { alive = true, master = {}, slave = {}, pos = { x = 1, y = 1, z = 0 } }
	local told
	api.player.scale_damage(function(unit, hit) told = hit return hit and hit.kind == "melee" and 0.5 or 1 end)
	hit_with(game, { damage_type = "melee", owner_unit = game.enemies[1], attacker_unit = game.enemies[1] })
	E.eq(game.cost, 5)
	E.eq(told.owner_unit, game.enemies[1])
	E.eq(told.kind, "melee")
	hit_with(game, { ignore_shields = false, attacker_unit = gun, hit_status_effects = { "flashbang_stun", "poison_slow" } })
	E.eq(told.kind, "explosion")
	E.eq(told.element, "poison")
	E.eq(told.owner_unit, nil, "a hit by nobody")
	hit_with(game, { attacker_unit = flamer, hit_status_effects = { "heavy_burn" } })
	E.eq(told.kind, "flame")
	E.eq(told.element, "fire")
	hit_with(game, { attacker_unit = gun })
	E.eq(told.kind, nil)
	E.eq(told.element, nil)
	E.eq(game.cost, 10)
	rawget(_G, "HealthComponent").calculate_damage(game.me, 10)
	E.eq(told, nil, "a sum asked for outside a hit")
end)

-- Helldivers face along y here.
test("a_damage_factor_is_told_where_a_hit_comes_from", function()
	local api, game = start(hits)
	local at = game.me.pos
	local function gun(x, y) return { alive = true, master = {}, slave = {}, pos = { x = at.x + x, y = at.y + y, z = 9 } } end
	local told
	api.player.scale_damage(function(_, hit) told = hit end)
	local function angle(data) hit_with(game, data) return told.angle and math.floor(told.angle + 0.5) end
	E.eq(angle({ attacker_unit = gun(0, 5) }), 0)
	E.eq(angle({ attacker_unit = gun(0, -5) }), 180)
	E.eq(angle({ attacker_unit = gun(5, 0) }), 90)
	E.eq(angle({ attacker_unit = gun(-5, 0) }), 90, "either side")
	E.eq(angle({ attacker_unit = gun(0, -5), angle_hit = 1 }), 180, "who shoots, not where the body is touched")
	local gone = gun(0, 5)
	gone.alive = false
	E.eq(angle({ attacker_unit = gone, owner_unit = gun(0, -5) }), 180)
	E.eq(angle({ attacker_unit = gun(0, 5), ignore_shields = false, angle_hit = -math.pi }), 180, "the blast, not who threw it")
	E.eq(angle({ angle_hit = math.pi * 1.5 }), 90)
	E.eq(angle({ angle_hit = 0 }), nil, "the game fills in 0 when it has none")
	E.eq(angle({ attacker_unit = gun(0, 0) }), nil)
	E.eq(angle({ attacker_unit = gun(0, -5), element = "fire" }), nil, "a burn has no side")
end)

test("a_burn_or_poison_tick_says_its_element", function()
	local queued
	local api, game, e = start(function()
		rawset(_G, "StatusSettings", { burn = {}, damage = {}, slow = {} })
		for _, name in ipairs({ "burn", "damage" }) do
			rawget(_G, "StatusSettings")[name].update_master = function(unit)
				rawget(_G, "EntityAux").queue_command_master(unit, "health", "do_damage", { power = 4 })
			end
		end
		rawget(_G, "StatusSettings").slow.activate_master = function() end
	end)
	e.opts.modules["lua/settings/status_settings"] = true
	rawget(_G, "require")("lua/settings/status_settings")
	local S, queue = rawget(_G, "StatusSettings"), rawget(_G, "EntityAux").queue_command_master
	S.damage.update_master(game.me, {}, {}, { element = "poison" }, 0.1)
	E.eq(G.command(game, "health", "do_damage").data.element, nil, "nobody asks")
	local told
	api.player.scale_damage(function(_, hit) told = hit end)
	game.commands = {}
	S.damage.update_master(game.me, {}, {}, { element = "poison" }, 0.1)
	local data = G.command(game, "health", "do_damage").data
	E.eq(data.element, "poison")
	E.eq(rawget(_G, "EntityAux").queue_command_master, queue, "given back")
	hits(game)
	queued = data
	E.eq(queued.power, 4)
end)

test("a_slow_is_scaled_by_its_element_without_touching_the_games_settings", function()
	local got
	local api, game, e = start(function()
		rawset(_G, "StatusSettings", { burn = { update_master = function() end }, damage = { update_master = function() end },
			slow = { activate_master = function(_, _, _, _, template) got = { template.amount, template.duration } end } })
	end)
	e.opts.modules["lua/settings/status_settings"] = true
	rawget(_G, "require")("lua/settings/status_settings")
	local template = { amount = 0.6, duration = 4, element = "poison", status_name = "slow" }
	local function put(unit) rawget(_G, "StatusSettings").slow.activate_master(unit, {}, {}, {}, template) end
	E.eq(api.player.scale_slow(function(unit, element) return unit == game.me and element == "poison" and 0.5 or nil end), true)
	put(game.me)
	E.eq(got[1], 0.3)
	E.eq(got[2], 4)
	E.eq(template.amount, 0.6)
	put(game.enemies[1])
	E.eq(got[1], 0.6, "only Helldivers")
	template.element = "environment"
	put(game.me)
	E.eq(got[1], 0.6)
	local named
	api.player.scale_slow(function(_, _, status) named = status end)
	rawget(_G, "StatusSettings").slow.activate_master(game.me, {}, { template_name = "carry_burden" }, {}, template)
	E.eq(named, "carry_burden")
end)

test("a_slow_that_lasts_follows_the_answer", function()
	local slow
	local api, game, e = start(function()
		rawset(_G, "StatusSettings", { burn = { update_master = function() end }, damage = { update_master = function() end },
			slow = { activate_master = function(_, _, effect, _, template) effect.amount, effect.element, effect.active = template.amount, template.element, true end, update_master = function() end } })
		rawget(_G, "EntityAux").queue_command_master_interface = function(_, _, command, v) slow[#slow + 1] = command .. " " .. v end
	end)
	e.opts.modules["lua/settings/status_settings"] = true
	rawget(_G, "require")("lua/settings/status_settings")
	local S = rawget(_G, "StatusSettings").slow
	local f = nil
	slow = {}
	api.player.scale_slow(function(_, element) return element == "environment" and f or nil end)
	local effect = { template_name = "difficult_snow" }
	S.activate_master(game.me, {}, effect, {}, { amount = 0.5, element = "environment" })
	S.update_master(game.me, {}, {}, effect, 0.1)
	E.eq(#slow, 0)
	f = 0.5
	S.update_master(game.me, {}, {}, effect, 0.1)
	S.update_master(game.me, {}, {}, effect, 0.1)
	E.eq(table.concat(slow, ","), "set_slow 0.75", "once")
	E.eq(effect.amount, 0.25)
	f, effect.active = nil, false
	S.update_master(game.me, {}, {}, effect, 0.1)
	E.eq(effect.amount, 0.5)
	E.eq(#slow, 1, "a stronger slow is on")
end)

test("a_factor_survives_a_bad_moment", function()
	local decay
	local api, game = start(function(game)
		rawget(_G, "HealthComponent").update_masters = function() decay = game.me.master.health.hitpoints_decay end
		game.me.master.health.hitpoints_decay = 0
	end)
	local bad, asked = true, 0
	api.player.add_regen(function() asked = asked + 1 if bad then error("gone") end return 1 end)
	local H = rawget(_G, "HealthComponent")
	H.update_masters({}, {}, 0.1)
	E.eq(decay, 0)
	bad = false
	H.update_masters({}, {}, 0.1)
	E.eq(decay, -1)
	bad = true
	for _ = 1, 40 do H.update_masters({}, {}, 0.1) end
	asked, bad = 0, false
	H.update_masters({}, {}, 0.1)
	E.eq(asked, 0, "one that keeps failing is left out")
end)

test("regen_of_mods_adds_up_on_top_of_the_games_only_while_it_heals", function()
	local decay
	local api, game = start(function(game)
		rawget(_G, "HealthComponent").update_masters = function() decay = game.me.master.health.hitpoints_decay end
		game.me.master.health.hitpoints_decay = -2
	end)
	local H = rawget(_G, "HealthComponent")
	local function one(unit) return unit == game.me and 1 end
	E.eq(api.player.add_regen(one), true)
	api.player.add_regen(function() return 3 end)
	api.player.add_regen(function() return "x" end)
	H.update_masters({}, {}, 0.1)
	E.eq(decay, -6)
	E.eq(game.me.master.health.hitpoints_decay, -2, "given back")
	api.player.unscale(one)
	H.update_masters({}, {}, 0.1)
	E.eq(decay, -5)
end)

test("sprinting_uses_up_less_stamina", function()
	local api, game = start(function()
		rawset(_G, "CharacterSubstateSprint", { update_sprint = function(_, c, dt)
			if not c.state.infinite_stamina then c.state.sprint_stamina = math.max(0.01, c.state.sprint_stamina - dt) end
		end })
	end)
	local s = { sprint_stamina = 5 }
	local function sprint(unit, dt) rawget(_G, "CharacterSubstateSprint").update_sprint(unit, { state = s }, dt) return math.floor(s.sprint_stamina * 1000 + 0.5) / 1000 end
	local function less(unit) return unit == game.me and 0.7 or nil end
	E.eq(api.player.scale_stamina(less), true)
	E.eq(sprint(game.me, 1), 4.3)
	E.eq(sprint(game.enemies[1], 1), 3.3)
	s.infinite_stamina = true
	E.eq(sprint(game.me, 1), 3.3)
	s.infinite_stamina = nil
	E.eq(sprint(game.me, 100) > 0, true, "never below what the game leaves")
	s.sprint_stamina = 5
	api.player.unscale(less)
	E.eq(sprint(game.me, 1), 4)
end)

test("the_range_an_enemy_raises_the_alarm_at_is_scaled_by_its_target", function()
	local range
	local api, game = start(function() rawset(_G, "EnemyUtility", { check_alert = function(_, r) range = r return true end }) end)
	local check = rawget(_G, "EnemyUtility").check_alert
	api.player.scale_detection(function(unit) return unit == game.me and 0.75 or nil end)
	check = rawget(_G, "EnemyUtility").check_alert
	E.eq(check({ closest_target_unit = game.me }, 20, false), true)
	E.eq(range, 15)
	check({ closest_target_unit = game.enemies[1] }, 20)
	E.eq(range, 20)
	check({}, 20)
	E.eq(range, 20)
end)

local function reloads(game)
	for _, name in ipairs({ "FirearmComponent", "FlameweaponComponent", "LauncherComponent" }) do
		rawset(_G, name, { command_master = function(_, _, context, command)
			local s = context.state
			if command == "reload" then
				s.reload_time = s.rounds == 0 and s.weapon_info.reload_duration or s.weapon_info.reload_duration_fast
				s.reload_duration = s.reload_time
			end
		end })
	end
	local function beam(_, _, context, command) if command == "reload" then context.state.reload_time = context.state.reload_duration end end
	rawset(_G, "BeamweaponComponent", { command_master = beam, command_slave = beam })
	game.weapon.master.equipment = {}
	game.weapon.slave.equipment = { wielder = game.me }
end

test("a_reload_is_faster_by_who_reloads_and_with_which_weapon", function()
	local api, game = start(reloads)
	local info = { reload_duration = 3, reload_duration_fast = 1.5 }
	local s = { rounds = 0, weapon_info = info }
	local asked
	api.gear.scale_reload(function(owner, slot, weapon) asked = { owner, slot, weapon } return slot == "primary_weapon" and 1.5 or 1 end)
	rawget(_G, "FirearmComponent").command_master({}, game.weapon, { state = s }, "reload")
	E.eq(s.reload_time, 2)
	E.eq(asked[1], game.me)
	E.eq(asked[3], game.weapon)
	E.eq(s.weapon_info, info, "given back")
	E.eq(info.reload_duration, 3)
	s.rounds = 4
	rawget(_G, "LauncherComponent").command_master({}, game.weapon, { state = s }, "reload")
	E.eq(s.reload_time, 1)
	asked = nil
	rawget(_G, "FirearmComponent").command_master({}, game.weapon, { state = s }, "firing_auto", true)
	E.eq(asked, nil, "only reloads ask")
	game.me.master.inventory.primary_weapon = nil
	game.me.master.inventory.sidearm_weapon = game.weapon
	rawget(_G, "FirearmComponent").command_master({}, game.weapon, { state = s }, "reload")
	E.eq(s.reload_time, 1.5)
	E.eq(asked[2], "sidearm_weapon")
end)

test("a_beam_weapons_reload_keeps_its_length_from_one_to_the_next", function()
	local api, game = start(reloads)
	local s, fast = { reload_duration = 3 }, 1.5
	api.gear.scale_reload(function() return fast end)
	local B = rawget(_G, "BeamweaponComponent")
	for _ = 1, 3 do
		B.command_master({}, game.weapon, { state = s }, "reload")
		E.eq(s.reload_time, 2)
	end
	fast = 1
	B.command_master({}, game.weapon, { state = s }, "reload")
	E.eq(s.reload_time, 3)
	s.reload_duration, fast = 6, 1.5
	B.command_slave({}, game.weapon, { state = s }, "reload")
	E.eq(s.reload_time, 4, "another mod's length counts")
end)

test("a_change_of_weapon_and_a_stratagems_cooldown_scale_by_helldiver", function()
	local api, game = start(function()
		rawset(_G, "InventoryComponent", { command_master = function(_, _, context, command)
			local s = context.state
			if command == "wield" and s.switch_weapon_time <= 0 then s.switch_weapon_time = 0.5 end
			if command == "throw_stratagem" then s.cooldown = 100 * s.stratagem_cooldown_multiplier end
		end })
	end)
	local s = { switch_weapon_time = 0, stratagem_cooldown_multiplier = 0.6 }
	local I = rawget(_G, "InventoryComponent")
	api.gear.scale_swap(function(unit) return unit == game.me and 1.25 or nil end)
	I.command_master({}, game.me, { state = s }, "wield", {})
	E.eq(s.switch_weapon_time, 0.4)
	I.command_master({}, game.me, { state = s }, "wield", {})
	E.eq(s.switch_weapon_time, 0.4, "a change still going on is left alone")
	local asked
	api.stratagems.scale_cooldown(function(unit, stratagem) asked = stratagem.name return 0.5 end)
	I.command_master({}, game.me, { state = s }, "throw_stratagem", 2)
	E.eq(s.cooldown, 30)
	E.eq(asked, "stratagem_machinegun")
	E.eq(s.stratagem_cooldown_multiplier, 0.6)
end)

test("a_bubble_shields_for_a_while_and_gives_the_shield_back", function()
	local api, game, e = start()
	local s = game.me.master.shield
	s.shield_activated, s.max_shieldpoints, s.shieldpoints, s.shield_regen, s.shield_regen_delay, s.armor_min, s.armor_max = true, 80, 50, 10, 3, 1, 2
	E.eq(api.player.bubble(1000, 3), true)
	local info = G.command(game, "shield", "set_shield_info").data
	E.eq(info.shield, 1000)
	E.eq(info.shield_regen, 0)
	E.eq(G.command(game, "shield", "set_shieldpoints").data, 1000)
	E.eq(G.command(game, "shield", "set_shield_activated").data, true)
	s.max_shieldpoints, s.shieldpoints, s.shield_regen = 1000, 400, 0
	game.commands = {}
	e:frames(60)
	E.eq(#game.commands, 0)
	e:frames(200)
	info = G.command(game, "shield", "set_shield_info").data
	E.eq(info.shield, 80)
	E.eq(info.shield_regen, 10)
	E.eq(G.command(game, "shield", "set_shieldpoints").data, 50)
	E.eq(G.command(game, "shield", "set_shield_activated").data, true)
	game.commands = {}
	e:frames(200)
	E.eq(#game.commands, 0, "once")
	E.eq(select(2, api.player.bubble("x", 3)), "bad_type")
	E.eq(select(2, api.player.bubble(40000, 3)), "out_of_range")
end)

test("a_shield_the_game_turns_off_during_a_bubble_stays_off", function()
	local api, game, e = start()
	local s = game.me.master.shield
	s.shield_activated, s.max_shieldpoints, s.shieldpoints, s.shield_regen = true, 80, 50, 10
	api.player.bubble(1000, 1)
	-- The shield pack is dropped.
	s.max_shieldpoints, s.shield_regen, s.shield_activated = 1000, 0, false
	game.commands = {}
	e:frames(200)
	E.eq(G.command(game, "shield", "set_shield_info").data.shield, 80)
	E.eq(G.command(game, "shield", "set_shield_activated").data, false)
end)

test("a_shield_put_on_during_a_bubble_stays", function()
	local api, game, e = start()
	local s = game.me.master.shield
	s.max_shieldpoints, s.shield_activated = 0, false
	api.player.bubble(1000, 1)
	s.max_shieldpoints = 200
	game.commands = {}
	e:frames(200)
	E.eq(G.command(game, "shield", "set_shield_info"), nil)
end)

test("the_vehicle_a_helldiver_drives_and_who_drives_one", function()
	local api, game = start(function(game) game.apc.settings.vehicle_info = {} end)
	local character, seat = game.me.master.character, game.apc.slave.seat
	E.eq(api.vehicles.driven(game.me), nil)
	character.current_seat_unit, character.current_seat_index, seat.seated_units = game.apc, 2, { [2] = game.me }
	E.eq(api.vehicles.driven(game.me), nil, "a passenger")
	E.eq(api.vehicles.driver_of(game.apc), nil)
	character.current_seat_index, seat.seated_units = 1, { game.me }
	E.eq(api.vehicles.driven(game.me), game.apc)
	E.eq(api.vehicles.driver_of(game.apc), game.me)
	E.eq(api.vehicles.driver_of(game.me), nil)
end)

test("a_picture_lies_flat_on_the_ground", function()
	local api, game = start()
	local st = api.game.state()
	st.world_proxy = st.world_proxy or {}
	st.world_proxy.get_world = function() return "world" end
	local made, drawn = {}, {}
	rawget(_G, "World").create_world_gui = function(...) made[#made + 1] = { ... } return "gui" end
	rawget(_G, "Gui").bitmap_3d_uv = function(...) drawn[#drawn + 1] = { ... } end
	rawset(_G, "Matrix4x4", { identity = function() return "one" end, from_quaternion_position = function(q, at) return { q = q, at = at } end })
	rawget(_G, "Quaternion").axis_angle = function(axis, angle) return { axis = axis, angle = angle } end
	E.eq(api.world.ground("mymod/marks", "mymod_ring", { x = 1, y = 2, z = 3 }, 4), true)
	E.eq(api.world.ground("mymod/marks", "mymod_ring", { x = 1, y = 2, z = 3 }, 4, { color = { 1, 0.5, 0 }, alpha = 0.5 }), true)
	E.eq(#made, 1, "one gui a material")
	E.eq(made[1][7], "mymod/marks")
	E.eq(#drawn, 2)
	E.eq(drawn[1][2], "mymod_ring")
	E.eq(drawn[1][5].at.x, 1)
	E.eq(drawn[1][5].at.z > 3, true)
	E.eq(drawn[1][6].x, -4)
	E.eq(drawn[1][8].x, 8)
	E.eq(select(2, api.world.ground("mymod/marks", nil, { x = 1, y = 2, z = 3 }, 4)), "bad_type")
	E.eq(select(2, api.world.ground("mymod/marks", "mymod_ring", { x = 1, y = 2, z = 3 }, 0)), "out_of_range")
end)

return T
