-- Weapons in hand (lib/gear.lua, lib/events.lua), props tied to units (lib/world.lua), and icons of a
-- mod's own material on weapons and perks.
local E = require "fake_engine"
local G = require "fake_game"
local T = {}
local function test(name, fn) T[#T + 1] = { name, fn } end

local function start(opts)
	local e, game, ui = G.start({ "obsidian.api" }, opts)
	e:core().current = e:core().mods_by_id["obsidian.api"]
	return rawget(_G, "obsidian").import("obsidian.api"), game, e, ui
end

-- A primary in the main player's hands with ammunition, and what the game was sent.
local function armed(game)
	local inv = game.me.master.inventory
	local gun = inv.primary_weapon or game.weapon
	inv.primary_weapon, inv.current_weapon = gun, gun
	gun.path = "equipment/rifle"
	local ammo, sent = { num_mags = 2, rounds = 5 }, {}
	local aux = rawget(_G, "EntityAux")
	aux.has_interface = function(_, i) return i == "weapon" end
	aux.state_master_interface = function(u) return u == gun and ammo or nil end
	aux.queue_command_master_interface = function(u, _, cmd, data) sent[#sent + 1] = { unit = u, cmd = cmd, data = data } end
	return gun, ammo, sent, inv
end

test("give_magazines_adds_to_the_weapon_in_hand", function()
	local api, game = start()
	local gun, ammo, sent, inv = armed(game)
	E.eq(api.gear.give_magazines(3), true)
	E.eq(sent[1].unit, gun) E.eq(sent[1].cmd, "set_ammo")
	E.eq(sent[1].data.num_mags, 5) E.eq(sent[1].data.num_rounds, nil) E.eq(sent[1].data.infinite_mags, nil)
	ammo.infinite_mags = true
	E.eq(api.gear.give_magazines(1, "primary_weapon"), true)
	E.eq(sent[2].data.infinite_mags, true, "a weapon that never runs out stays so")
	E.eq(select(2, api.gear.give_magazines(1, "pocket")), "bad_type")
	E.eq(select(2, api.gear.give_magazines(0)), "bad_type")
	inv.support_weapon = nil
	E.eq(select(2, api.gear.give_magazines(1, "support_weapon")), "no_weapon")
	inv.current_weapon = nil
	E.eq(select(2, api.gear.give_magazines(1)), "no_weapon")
	E.eq(#sent, 2)
end)

test("a_refill_keeps_infinite_magazines", function()
	local api, game = start()
	local _, ammo, sent = armed(game)
	ammo.infinite_mags = true
	api.gear.refill()
	E.eq(sent[1].data.infinite_mags, true)
end)

test("held_says_the_weapon_its_slot_and_path", function()
	local api, game = start()
	local gun, _, _, inv = armed(game)
	local unit, slot, path = api.gear.held()
	E.eq(unit, gun) E.eq(slot, "primary_weapon") E.eq(path, "equipment/rifle")
	inv.current_weapon = nil
	E.eq(api.gear.held(), nil)
end)

test("a_shot_of_the_weapon_in_hand_is_heard", function()
	local api, game, e = start()
	local gun = armed(game)
	local shots, stats = {}, 0
	E.eq(api.events.on("on_weapon_fired", function(...) shots[#shots + 1] = { ... } end), true)
	api.events.on("on_add_to_stat", function() stats = stats + 1 end)
	e:frames(1)
	local d = game.state.event_delegate
	d:trigger("on_add_to_stat", game.me, "shots", 1)
	d:trigger("on_add_to_stat", game.me, "hits", 1)
	d:trigger("on_add_to_stat", {}, "shots", 1)
	E.eq(#shots, 1, "only shots, only the main player's")
	E.eq(shots[1][1], gun) E.eq(shots[1][2], game.me) E.eq(shots[1][3], "primary_weapon")
	E.eq(stats, 3, "the statistic still reaches who listens to it")
	game.me.master.character = game.me.master.character or {}
	game.me.master.character.current_seat_unit = {}
	d:trigger("on_add_to_stat", game.me, "shots", 1)
	E.eq(#shots, 1, "a vehicle's gun isn't the weapon in hand")
end)

test("a_reload_is_heard_once_as_it_starts", function()
	local api, game, e = start()
	local gun, ammo = armed(game)
	local heard = {}
	local function fn(...) heard[#heard + 1] = { ... } end
	api.events.on("on_reload_started", fn)
	e:frames(2)
	E.eq(#heard, 0)
	ammo.is_reloading = true
	e:frames(3)
	E.eq(#heard, 1)
	E.eq(heard[1][1], gun) E.eq(heard[1][3], "primary_weapon")
	ammo.is_reloading = false
	e:frames(1)
	ammo.is_reloading = true
	e:frames(1)
	E.eq(#heard, 2, "and the next one")
	api.events.off("on_reload_started", fn)
	ammo.is_reloading = false
	e:frames(1)
	ammo.is_reloading = true
	e:frames(1)
	E.eq(#heard, 2)
end)

test("a_prop_tied_to_a_unit_follows_it_and_goes_with_it", function()
	local api, game, e = start()
	local links, destroyed, unlinked = {}, 0, 0
	rawset(_G, "World", {
		spawn_unit = function() return { alive = true } end,
		link_unit = function(_, child, a, parent, node) links[#links + 1] = { child = child, parent = parent, node = node } end,
		unlink_unit = function() unlinked = unlinked + 1 end,
		destroy_unit = function(_, u) u.alive = false destroyed = destroyed + 1 end,
	})
	local U = rawget(_G, "Unit")
	U.has_node = function(_, n) return n == "head" end
	U.node = function() return 7 end
	U.set_local_position = function(u, _, v) u.offset = v end
	U.set_local_rotation = function(u, _, r) u.turn = r end
	U.world_rotation = function() return "rot" end
	U.teleport_local_position = function(u, _, v) u.pos = v end
	rawset(_G, "Quaternion", setmetatable({ multiply = function(a, b) return { a, b } end }, { __call = function(_, axis, angle) return { axis, angle } end }))
	local p = api.world.prop("x/y", { x = 0, y = 0 })
	local bug = game.enemies[1]
	E.eq(p:attach(bug, "head", { offset = { x = 0, y = 0, z = 0.5 } }), true)
	E.eq(links[1].parent, bug) E.eq(links[1].node, 7) E.eq(p.unit.offset.z, 0.5)
	E.eq(select(2, p:attach(bug, "tail")), "no_node")
	E.eq(#links, 1, "still where it was")
	E.eq(select(2, p:attach({ alive = false })), "gone")
	E.eq(p:attach(game.me), true)
	E.eq(unlinked, 1, "let go of the first") E.eq(links[2].node, 0)
	E.eq(p:detach(), true)
	E.eq(p:detach(), false)
	e:frames(1)
	E.eq(p:alive(), true)
	p:attach(bug)
	bug.alive = false
	e:frames(1)
	E.eq(p:alive(), false, "gone with the unit")
	E.eq(destroyed, 1)
	E.eq(select(2, p:attach(game.me)), "gone")
end)

test("a_weapon_and_a_perk_bring_icons_of_their_own_material", function()
	local api, _, e, ui = start({ font_files = { "m/icons" } })
	E.eq(select(2, api.weapons.define({ name = "test_a", base = "weapon_rifle", title = "A", icon_material = "m/icons" })), "bad_type", "with the icon's name")
	E.eq(select(2, api.perks.define({ name = "test_b", base = "perk_cardio", title = "B", icon_material = 5, icon = "b" })), "bad_type")
	local L = rawget(_G, "LoadoutSettings")
	local w = api.weapons.define({ name = "test_a", base = "weapon_rifle", title = "A", icon = "a_icon", icon_material = "m/icons" })
	E.eq(L[w.slot][w.index].icon, "a_icon")
	local lost = api.weapons.define({ name = "test_c", base = "weapon_rifle", title = "C", icon = "c_icon", icon_material = "m/none" })
	E.eq(L[lost.slot][lost.index].icon, L.primary_weapon[1].icon, "not deployed: the base's")
	e.opts.modules["x"] = true
	rawget(_G, "require")("x")
	rawget(_G, "World").create_screen_gui("w", "material", "hud/hud", "immediate")
	E.eq(table.concat(ui.gui_args, " ", 2), "material hud/hud material m/icons immediate")
end)

test("a_stratagem_with_no_limit_of_uses", function()
	local api = start()
	local L = rawget(_G, "LoadoutSettings")
	local limited
	for _, s in ipairs(L.stratagems) do if s.num_uses then limited = s.name end end
	L.stratagems[1].num_uses = L.stratagems[1].num_uses or 3
	limited = limited or L.stratagems[1].name
	local made = api.stratagems.define({ name = "test_free", base = limited, title = "Free", stats = { num_uses = false } })
	E.eq(L.stratagems[made.id].num_uses, nil)
	E.eq(select(2, api.stratagems.define({ name = "test_x", base = limited, title = "X", stats = { cooldown_time = false } })), "bad_type")
end)

test("delayed_steps_of_one_frame_run_in_order", function()
	local api, _, e = start()
	local ran = {}
	api.game.after(1, function() ran[#ran + 1] = "a" api.game.after(1, function() ran[#ran + 1] = "d" end) end)
	api.game.after(1, function() error("broken") end)
	api.game.after(1, function() ran[#ran + 1] = "c" end)
	E.eq(select(2, api.game.after(1)), "bad_type")
	e:frames(1)
	E.eq(table.concat(ran), "ac")
	e:frames(1)
	E.eq(table.concat(ran), "acd")
end)

test("a_part_of_the_frame_that_keeps_failing_leaves_the_library_on", function()
	local api, game, e = start()
	local shots = 0
	-- The entity manager breaks: every part that reads it fails each frame.
	api.effects.set("god", true)
	game.state.players = setmetatable({}, { __index = function() error("broken state") end })
	e:frames(30)
	E.eq(e:core().mods_by_id["obsidian.api"].off or false, false, "still on")
	local _, times = e:log():gsub("broken state", "")
	E.eq(times < 20, true, "said once per part, not every frame: " .. times)
end)

test("an_effect_defined_twice_runs_once", function()
	local api, _, e = start()
	local n = 0
	for _ = 1, 2 do api.effects.define({ id = "test_twice", frame = function() n = n + 1 end }) end
	api.effects.set("test_twice", true)
	e:frames(1)
	E.eq(n, 1)
end)

test("a_place_given_as_a_plain_table_reaches_the_engine_as_a_vector", function()
	local api, game = start()
	local V = rawget(_G, "Vector3")
	local distance = V.distance
	V.distance = function(a, b)
		assert(getmetatable(b) == G.vector, "the engine closes on a plain table")
		return distance(a, b)
	end
	local at = { x = 1, y = 2 }
	E.eq(type(api.enemies.near(500, at)), "table")
	E.eq(#api.enemies.near(500, at) > 0, true)
	E.eq(api.enemies.nearest(at) ~= nil, true)
	E.eq(#api.enemies.near(500, "here"), 0)
	E.eq(api.enemies.nearest(5), nil)
	local U = rawget(_G, "Unit")
	U.mover_fits_at = function(_, _, p) assert(getmetatable(p) == G.vector, "a plain table") return true end
	E.eq(api.player.teleport(at), true)
	E.eq(select(2, api.player.teleport("there")), "no_position")
	E.eq(select(2, api.combat.scale()), "bad_type")
	E.eq(select(2, api.enemies.kill_near()), "bad_type")
end)

return T
