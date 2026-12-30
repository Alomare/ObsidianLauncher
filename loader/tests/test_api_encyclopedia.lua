-- Encyclopedia entries of mods (Obsidian API lib/encyclopedia.lua): where they stand in the game's list, when they are
-- known, and that the game's save has nothing of them.
local E = require "fake_engine"
local G = require "fake_game"
local T = {}
local function test(name, fn) T[#T + 1] = { name, fn } end

-- The game's list and the methods of its screen that matter here, as menu_screen_encyclopedia.lua has them.
local function start(opts)
	local e, game, ui = G.start({ "obsidian.api" }, opts)
	e:core().current = e:core().mods_by_id["obsidian.api"]
	local save = { bugs = { new = false } }
	rawset(_G, "EncyclopediaSettings", { information = {
		{ name = "enc_tactical", layout = "horizontal", entries = { { name = "enc_tactical_prone" } } },
		{ name = "enc_bug", unlock_key = "bugs", layout = "horizontal", entries = { { name = "enc_bug_scout" }, { name = "enc_bug_tank", unlock_key = "bug_tank" }, { name = "enc_bug_boss_2", unlock_key = "bug_boss" } } },
	} })
	rawset(_G, "ProgressionSettings", rawget(_G, "ProgressionSettings") or {})
	local S = {}
	rawset(_G, "MenuScreenEncyclopedia", S)
	function S:on_enter() self.current_menu = rawget(_G, "EncyclopediaSettings").information end
	function S:is_unlocked(entry)
		if rawget(_G, "ProgressionSettings").unlock_all then return true, false end
		if entry.unlock_key and not save[entry.unlock_key] then return nil end
		local new
		for _, one in ipairs(entry.entries or {}) do
			if save[one.unlock_key] and save[one.unlock_key].new then new = true end
		end
		return true, new
	end
	function S:mark_viewed(entry) save.viewed = (save.viewed or 0) + 1 end
	e.opts.modules["x"] = true
	rawget(_G, "require")("x")
	local screen = setmetatable({}, { __index = function(_, k) return S[k] end })
	local W = { screen = screen, save = save, ui = ui, e = e }
	function W.group(name)
		screen:on_enter()
		for _, g in ipairs(screen.current_menu) do if g.name == name then return g end end
	end
	-- The words the game would draw; a text of the game reads as the text's name.
	function W.words(key)
		e:frames(1)
		return (rawget(_G, "LocalizationManager"):string(key):gsub("^LOC:", ""))
	end
	function W.names(group)
		local out = {}
		for i, x in ipairs(group.entries) do out[i] = W.words(x.name) end
		return table.concat(out, " ")
	end
	return rawget(_G, "obsidian").import("obsidian.api").encyclopedia, W
end

test("an_entry_stands_in_a_group_of_the_game_with_its_words_and_facts", function()
	local enc, W = start({ language = "fr" })
	local made = enc.define({ name = "test_beast", group = "bugs", title = { en = "Beast", fr = "Bête" }, description = "It bites.",
		facts = { danger = "high", armor = "none", weapons = { en = "Horns", fr = "Cornes" }, resilience = "Endless", { "Habitat", { en = "Caves", fr = "Grottes" } } } })
	E.eq(made.name, "test_beast")
	local bugs = W.group("enc_bug")
	W.group("enc_bug")
	E.eq(#bugs.entries, 4, "once, however often the screen opens")
	local x = bugs.entries[4]
	E.eq(W.words(x.name), "Bête") E.eq(W.words(x.description), "It bites.")
	E.eq(x.layout, "vertical") E.eq(x.image, "", "the game's empty picture") E.eq(x.image_size[1], 256) E.eq(x.image_size[2], 360)
	E.eq(#x.attributes, 5)
	E.eq(x.attributes[1][1], "attr_danger") E.eq(x.attributes[1][2], "attr_high")
	E.eq(x.attributes[2][1], "attr_weapons") E.eq(W.words(x.attributes[2][2]), "Cornes")
	E.eq(x.attributes[3][1], "attr_resilience") E.eq(W.words(x.attributes[3][2]), "Endless")
	E.eq(x.attributes[4][1], "attr_armor") E.eq(x.attributes[4][2], "attr_none_armor")
	E.eq(W.words(x.attributes[5][1]), "Habitat") E.eq(W.words(x.attributes[5][2]), "Grottes")
end)

test("an_entry_goes_before_or_after_another_by_either_name", function()
	local enc, W = start()
	enc.define({ name = "test_a", group = "bugs", title = "A", description = "a", before = "enc_bug_boss_2" })
	enc.define({ name = "test_b", group = "enc_bug", title = "B", description = "b", after = "test_a" })
	enc.define({ name = "test_c", group = "bugs", title = "C", description = "c", before = "enc_bug_gone" })
	E.eq(W.names(W.group("enc_bug")), "enc_bug_scout enc_bug_tank A B enc_bug_boss_2 C")
end)

test("a_page_without_a_group_is_a_group_for_others", function()
	local enc, W = start()
	enc.define({ name = "test_in", group = "test_page", title = "Inside", description = "in" })
	enc.define({ name = "test_page", title = "Page", description = "A page.", after = "enc_tactical" })
	W.screen:on_enter()
	local list = W.screen.current_menu
	E.eq(#list, 3) E.eq(W.words(list[2].name), "Page")
	E.eq(list[2].layout, "horizontal") E.eq(list[2].image_size[1], 600) E.eq(list[2].image_size[2], 200)
	E.eq(W.names(list[2]), "Inside")
	local alone = enc.define({ name = "test_alone", title = "Alone", description = "x" })
	W.screen:on_enter()
	E.eq(list[4].entries, nil, "a page with nothing inside doesn't open")
end)

test("a_locked_entry_is_unknown_until_discovered_and_new_until_looked_at", function()
	local enc, W = start()
	enc.define({ name = "test_beast", group = "bugs", title = "Beast", description = "x", locked = true })
	enc.define({ name = "test_open", group = "bugs", title = "Open", description = "x" })
	local bugs = W.group("enc_bug")
	local beast, open = bugs.entries[4], bugs.entries[5]
	E.eq((W.screen:is_unlocked(beast)), nil) E.eq(enc.known("test_beast"), false)
	E.eq((W.screen:is_unlocked(open)), true) E.eq(enc.known("test_open"), true)
	E.eq((W.screen:is_unlocked(bugs.entries[3])), nil, "the game's stay the game's")
	E.eq(select(2, W.screen:is_unlocked(bugs)), nil)
	E.eq(enc.discover("test_beast"), true)
	E.eq(enc.known("test_beast"), true)
	local known, new = W.screen:is_unlocked(beast)
	E.eq(known, true) E.eq(new, true)
	E.eq(select(2, W.screen:is_unlocked(bugs)), true, "the group shows it too")
	W.screen:mark_viewed(beast)
	E.eq(W.save.viewed, nil, "the game's save isn't written") E.eq(W.save.test_beast, nil)
	known, new = W.screen:is_unlocked(beast)
	E.eq(known, true) E.eq(not new, true)
	E.eq(enc.discover("test_beast"), true)
	E.eq(not select(2, W.screen:is_unlocked(beast)), true, "found again")
	E.eq(not select(2, W.screen:is_unlocked(bugs)), true)
	W.screen:mark_viewed(bugs)
	E.eq(W.save.viewed, 1)
	E.eq(select(2, enc.discover("test_nobody")), "unknown")
end)

test("what_was_discovered_is_kept_with_the_library", function()
	local enc, W = start()
	enc.define({ name = "test_beast", group = "bugs", title = "Beast", description = "x", locked = true })
	W.e:frames(2)
	E.eq(rawget(_G, "obsidian").save_data.get("encyclopedia"), nil)
	enc.discover("test_beast")
	W.e:frames(2)
	E.eq(rawget(_G, "obsidian").save_data.get("encyclopedia"), "test_beast=new")
	W.screen:mark_viewed(W.group("enc_bug").entries[4])
	W.e:frames(2)
	E.eq(rawget(_G, "obsidian").save_data.get("encyclopedia"), "test_beast=seen")
end)

test("an_entry_discovered_in_an_earlier_launch_is_known", function()
	local new = E.new
	E.new = function(o)
		local e = new(o)
		local f = assert(io.open(e.saves_dir .. "/helldivers_official.obsidian", "wb"))
		f:write("obsidian.api\tencyclopedia\ts\ttest_beast=seen;test_gone=new\n")
		f:close()
		return e
	end
	local enc, W = start()
	enc.define({ name = "test_beast", group = "bugs", title = "Beast", description = "x", locked = true })
	local known, new = W.screen:is_unlocked(W.group("enc_bug").entries[4])
	E.eq(known, true) E.eq(not new, true)
end)

test("with_everything_unlocked_an_entry_is_known", function()
	local enc, W = start()
	enc.define({ name = "test_beast", group = "bugs", title = "Beast", description = "x", locked = true })
	rawget(_G, "ProgressionSettings").unlock_all = true
	local known, new = W.screen:is_unlocked(W.group("enc_bug").entries[4])
	E.eq(known, true) E.eq(not new, true)
	E.eq(enc.known("test_beast"), true)
end)

test("a_picture_comes_from_a_material_of_the_mod", function()
	local enc, W = start({ font_files = { "m/pictures" } })
	enc.define({ name = "test_a", group = "bugs", title = "A", description = "a", picture = "test_a_picture", picture_material = "m/pictures" })
	enc.define({ name = "test_b", group = "bugs", title = "B", description = "b", picture = "test_b_picture", picture_material = "m/gone" })
	enc.define({ name = "test_c", group = "bugs", title = "C", description = "c", picture = "encyclopedia_enemy_bug_tank" })
	local bugs = W.group("enc_bug")
	E.eq(bugs.entries[4].image, "test_a_picture")
	E.eq(bugs.entries[5].image, "", "a material the deploy doesn't have would crash the menu")
	E.eq(bugs.entries[6].image, "encyclopedia_enemy_bug_tank", "one of the game's")
end)

test("a_material_that_comes_while_on_the_ship_waits_for_the_next_time", function()
	local enc, W = start({ font_files = { "m/pictures", "m/early" }, state = "menu" })
	local on_ship = true
	rawget(_G, "obsidian").import("obsidian.api").game.on_ship = function() return on_ship end
	enc.define({ name = "test_a", group = "bugs", title = "A", description = "a", picture = "test_a_picture", picture_material = "m/pictures" })
	W.e:frames(2)
	E.eq(W.group("enc_bug").entries[4].image, "", "the gui on the screen doesn't list it")
	on_ship = false
	W.e:frames(2)
	on_ship = true
	E.eq(W.group("enc_bug").entries[4].image, "test_a_picture")
end)

test("the_menus_gui_lists_the_material", function()
	local enc, W = start({ font_files = { "m/pictures" } })
	local got
	rawset(_G, "World", { create_screen_gui = function(_, ...) got = { ... } return {} end })
	W.e.opts.modules["y"] = true
	rawget(_G, "require")("y")
	enc.define({ name = "test_a", group = "bugs", title = "A", description = "a", picture = "test_a_picture", picture_material = "m/pictures" })
	rawget(_G, "World").create_screen_gui({}, "material", "menu/menu", "immediate")
	E.eq(table.concat(got, " "), "material menu/menu material m/pictures immediate")
end)

test("an_entry_definition_is_checked", function()
	local enc = start()
	local function why(def) local ok, w = enc.define(def) E.eq(ok, nil) return w end
	E.eq(why("x"), "bad_type")
	E.eq(why({ name = "a b", title = "x", description = "x" }), "bad_name")
	E.eq(why({ name = "test_a", description = "x" }), "bad_type")
	E.eq(why({ name = "test_a", title = "x" }), "bad_type")
	E.eq(why({ name = "test_a", title = "x", description = "x", group = 5 }), "bad_type")
	E.eq(why({ name = "test_a", title = "x", description = "x", picture = 5 }), "bad_type")
	E.eq(why({ name = "test_a", title = "x", description = "x", picture_material = "m/a" }), "bad_type")
	E.eq(why({ name = "test_a", title = "x", description = "x", facts = { danger = 5 } }), "bad_type")
	E.eq(why({ name = "test_a", title = "x", description = "x", facts = { { "Habitat" } } }), "bad_type")
	E.eq(why({ name = "test_a", title = "x", description = "x", facts = { speed = "high" } }), "unknown")
	enc.define({ name = "test_a", title = "x", description = "x" })
	E.eq(why({ name = "test_a", title = "x", description = "x" }), "taken")
	E.eq(#enc.list(), 1) E.eq(enc.list()[1].name, "test_a") E.eq(enc.list()[1].known, true)
end)

test("a_list_the_game_changed_is_left_as_it_is", function()
	local enc, W = start()
	enc.define({ name = "test_a", group = "bugs", title = "A", description = "a" })
	rawset(_G, "EncyclopediaSettings", { information = { { name = "other" } } })
	W.screen:on_enter()
	E.eq(#W.screen.current_menu, 1)
	rawset(_G, "EncyclopediaSettings", nil)
	E.eq(enc.discover("test_a"), true)
end)

test("a_client_mod_may_use_it_in_any_lobby", function()
	local enc, W = start({ scope = "client", lobby = { my_id = "me", members = { "me", "stranger" }, data = {} } })
	W.e:frames(31)
	E.eq(enc.define({ name = "test_a", group = "bugs", title = "A", description = "a", locked = true }).name, "test_a")
	E.eq(enc.discover("test_a"), true)
	E.eq(#W.group("enc_bug").entries, 4)
end)

return T
