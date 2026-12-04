local E = require "fake_engine"
local T = {}
local function test(name, fn) T[#T + 1] = { name, fn } end

local OPTIONS = {
	{ id = "d", type = "number", default = 5, min = 1, max = 12, step = 0.5 },
	{ id = "sky", type = "choice", default = "day", choices = { "day", "night" } },
	{ id = "cam", type = "toggle", default = false },
}

-- One client mod "a" that stores what it reads in the global GOT.
local function engine(settings, over, source)
	local mod = E.mod("a", { options = OPTIONS, keybinds = { { id = "toggle", default = "f8" } } })
	for k, v in pairs(over or {}) do mod[k] = v end
	local e = E.new({
		deploy = E.deploy({ mods = { mod } }),
		settings = settings,
		mods = { ["obsidian/mods/a/main"] = source or [[
			local s = obsidian.settings
			rawset(_G, "GOT", { d = s.get("d"), sky = s.get("sky"), cam = s.get("cam"), nope = s.get("nope") })
		]] },
	})
	e:boot()
	e:start_frames()
	return e
end

test("missing_settings_file_gives_defaults", function()
	local e = engine(nil)
	local got = rawget(_G, "GOT")
	E.eq(got.d, 5, "d")
	E.eq(got.sky, "day", "sky")
	E.eq(got.cam, false, "cam")
	E.eq(got.nope, nil, "unknown option")
	E.eq(e:core().consent(), false, "consent")
end)

test("settings_file_sets_values_and_consent", function()
	local e = engine("# comment\nconsent\t1\noption\ta\td\tnumber\t7.5\noption\ta\tsky\tchoice\tnight\noption\ta\tcam\ttoggle\t1\n")
	local got = rawget(_G, "GOT")
	E.eq(got.d, 7.5, "d")
	E.eq(got.sky, "night", "sky")
	E.eq(got.cam, true, "cam")
	E.eq(e:core().consent(), true, "consent")
	E.lacks(e:log(), "settings: skipped")
end)

test("bad_line_skipped_and_logged_once", function()
	local e = engine("garbage\noption\ta\nconsent\t1\nconsent\tmaybe\n\n")
	E.eq(e:core().consent(), true, "consent from the good line")
	E.eq(E.count(e:log(), "settings: skipped"), 1, "log lines")
	E.has(e:log(), "settings: skipped 3 bad lines (first: line 1)")
end)

test("a_settings_file_of_a_newer_format_says_to_deploy_and_still_reads_the_rest", function()
	local e = engine("format\t99\nconsent\t1\nfuture_line\tx\n")
	E.eq(e:core().consent(), true, "the lines it knows still count")
	E.has(e:log(), "settings: written by a newer Obsidian (format 99, this loader reads 1)")
	E.has(e:log(), "settings: skipped 1 bad lines")
end)

test("the_current_format_is_quiet", function()
	local e = engine("format\t1\nconsent\t1\n")
	E.lacks(e:log(), "newer Obsidian")
	E.lacks(e:log(), "settings: skipped")
end)

test("out_of_range_number_gives_default", function()
	local e = engine("option\ta\td\tnumber\t99\noption\ta\tsky\tchoice\tdusk\noption\ta\tcam\tnumber\t1\n")
	local got = rawget(_G, "GOT")
	E.eq(got.d, 5, "number above max")
	E.eq(got.sky, "day", "unknown choice")
	E.eq(got.cam, false, "type changed")
	E.has(e:log(), "settings: a.d 99 is not allowed, default used")
end)

test("number_off_step_gives_default", function()
	engine("option\ta\td\tnumber\t2.25\n")
	E.eq(rawget(_G, "GOT").d, 5)
end)

test("text_falls_back_to_english", function()
	rawset(_G, "LocalizationManager", { current_language = "fr" })
	local e = engine(nil, { texts = { en = { hi = "Hello %s", bye = "Bye" }, fr = { hi = "Salut %s" } } }, [[
		rawset(_G, "GOT", { hi = obsidian.text("hi", "x"), bye = obsidian.text("bye"), shared = obsidian.text("mod_failed", "m"), none = obsidian.text("none") })
	]])
	local got = rawget(_G, "GOT")
	E.eq(got.hi, "Salut x", "mod text in French")
	E.eq(got.bye, "Bye", "mod text in English")
	E.eq(got.shared, "Obsidian: m failed to start", "shared catalog in English")
	E.eq(got.none, "none", "missing key")
	E.eq(e:core().text("mod_failed", "m"), "Obsidian: m failed to start")
end)

local KEY_MOD = [[
	rawset(_G, "PRESSES", 0)
	obsidian.keybind("toggle", function() rawset(_G, "PRESSES", rawget(_G, "PRESSES") + 1) end)
]]

test("keybind_fires_once_per_press", function()
	local e = engine("key\ta\ttoggle\tf9\n", nil, KEY_MOD)
	e.held.f8 = true
	e:frames(2)
	E.eq(rawget(_G, "PRESSES"), 0, "default key after a remap")
	e.held.f9 = true
	e:frames(3)
	E.eq(rawget(_G, "PRESSES"), 1, "held for three frames")
	e.held.f9 = nil
	e:frames(1)
	e.held.f9 = true
	e:frames(1)
	E.eq(rawget(_G, "PRESSES"), 2, "second press")
end)

test("keybind_default_key_and_unknown_key", function()
	local e = engine("key\ta\ttoggle\tnumpad_9\n", nil, KEY_MOD)
	e.held.f8 = true
	e:frames(2)
	E.eq(rawget(_G, "PRESSES"), 0, "unknown key binds nothing")
	E.eq(E.count(e:log(), "keybind a.toggle: unknown key numpad_9"), 1, "logged once")
	local e2 = engine(nil, nil, KEY_MOD)
	e2.held.f8 = true
	e2:frames(1)
	E.eq(rawget(_G, "PRESSES"), 1, "default key")
end)

-- The loader's clock, moved by the test: frames 0.1 s apart.
local function timed(settings, source, over)
	local t = 0
	local e = engine(settings, over, source or KEY_MOD)
	e.loaded["obsidian/loader/settings"].now = function() return t end
	local step = function(n) for _ = 1, n or 1 do t = t + 0.1; e:frames(1) end end
	return e, step
end

test("keybind_modes_fire_as_chosen", function()
	-- release: when the key comes up, not when it goes down
	local e, step = timed("mode\ta\ttoggle\trelease\n")
	e.held.f8 = true; step(3)
	E.eq(rawget(_G, "PRESSES"), 0, "release: held")
	e.held.f8 = nil; step()
	E.eq(rawget(_G, "PRESSES"), 1, "release: let go")

	-- tap: a short press only
	e, step = timed("mode\ta\ttoggle\ttap\n")
	e.held.f8 = true; step(2)
	e.held.f8 = nil; step()
	E.eq(rawget(_G, "PRESSES"), 1, "tap: short")
	e.held.f8 = true; step(6)
	e.held.f8 = nil; step()
	E.eq(rawget(_G, "PRESSES"), 1, "tap: too long")

	-- long_press: once, after half a second
	e, step = timed("mode\ta\ttoggle\tlong_press\n")
	e.held.f8 = true; step(4)
	E.eq(rawget(_G, "PRESSES"), 0, "long_press: not yet")
	step(5)
	E.eq(rawget(_G, "PRESSES"), 1, "long_press: once")
	e.held.f8 = nil; step()

	-- double_tap: a second press soon after the first
	e, step = timed("mode\ta\ttoggle\tdouble_tap\n")
	e.held.f8 = true; step(); e.held.f8 = nil; step()
	E.eq(rawget(_G, "PRESSES"), 0, "double_tap: one press")
	e.held.f8 = true; step(); e.held.f8 = nil; step()
	E.eq(rawget(_G, "PRESSES"), 1, "double_tap: two")
	e.held.f8 = true; step(); e.held.f8 = nil; step(5)
	e.held.f8 = true; step(); e.held.f8 = nil; step()
	E.eq(rawget(_G, "PRESSES"), 1, "double_tap: too far apart")

	-- a mode the loader doesn't know is a bad line, and the bind stays on press
	e, step = timed("mode\ta\ttoggle\tmash\n")
	E.has(e:log(), "settings: skipped 1 bad lines")
	e.held.f8 = true; step()
	E.eq(rawget(_G, "PRESSES"), 1, "press")
end)

test("keybind_manifest_mode_is_the_default", function()
	local hold = { keybinds = { { id = "toggle", default = "f8", mode = "long_press" } } }
	-- no mode line: the manifest's long_press
	local e, step = timed(nil, nil, hold)
	e.held.f8 = true; step(4)
	E.eq(rawget(_G, "PRESSES"), 0, "manifest mode: not yet")
	step(2)
	E.eq(rawget(_G, "PRESSES"), 1, "manifest mode: long press")
	e.held.f8 = nil; step()
	-- the player's mode wins
	e, step = timed("mode\ta\ttoggle\tpress\n", nil, hold)
	e.held.f8 = true; step()
	E.eq(rawget(_G, "PRESSES"), 1, "player mode")
	-- a mode the loader doesn't know: press
	e, step = timed(nil, nil, { keybinds = { { id = "toggle", default = "f8", mode = "mash" } } })
	e.held.f8 = true; step()
	E.eq(rawget(_G, "PRESSES"), 1, "unknown manifest mode")
end)

test("keybind_held_follows_the_bind", function()
	local e, step = timed(nil, [[
		rawset(_G, "SEEN", {})
		obsidian.keybind("toggle", function() end, { pad = function() return rawget(_G, "PAD_HELD") end })
		obsidian.on_frame(function() table.insert(rawget(_G, "SEEN"), tostring(obsidian.keybind_held("toggle"))) end)
		rawset(_G, "CAP", obsidian.capabilities.keybind_held)
		rawset(_G, "OTHER", obsidian.keybind_held("nope"))
	]])
	E.eq(rawget(_G, "CAP"), true, "capability")
	E.eq(rawget(_G, "OTHER"), false, "unknown bind")
	step()
	e.held.f8 = true; step(2)
	e.held.f8 = nil; rawset(_G, "PAD_HELD", true); step(2)
	rawset(_G, "PAD_HELD", nil); step(2)
	local seen = table.concat(rawget(_G, "SEEN"), " ")
	E.has(seen, "key", "key held")
	E.has(seen, "pad", "pad held")
	local last = rawget(_G, "SEEN")[#rawget(_G, "SEEN")]
	E.eq(last, "false", "let go")
end)

test("keybind_controller_input_takes_the_same_mode", function()
	local e, step = timed("mode\ta\ttoggle\trelease\n", [[
		rawset(_G, "GOT", {})
		obsidian.keybind("toggle", function(device) table.insert(rawget(_G, "GOT"), device) end, { pad = function() return rawget(_G, "PAD_HELD") end })
		rawset(_G, "MODES", obsidian.capabilities.input_modes)
	]])
	E.eq(rawget(_G, "MODES"), true, "capability")
	rawset(_G, "PAD_HELD", true); step(2)
	E.eq(#rawget(_G, "GOT"), 0, "held")
	rawset(_G, "PAD_HELD", false); step()
	e.held.f8 = true; step(); e.held.f8 = nil; step()
	E.eq(table.concat(rawget(_G, "GOT"), " "), "pad key", "both, by device")
	rawset(_G, "PAD_HELD", nil)
end)

-- A pad and a mouse as the engine has them: button levels by name.
local function fake_device(levels)
	local names = {}
	return {
		button_index = function(name) names[#names + 1] = name; return #names end,
		button = function(i) return levels[names[i]] or 0 end,
	}
end

test("a_controller_input_set_in_the_app_replaces_the_mods_own", function()
	local pad = {}
	rawset(_G, "Pads", { fake_device(pad) })
	local e, step = timed("pad\ta\ttoggle\tleft_shoulder+d_up\n", [[
		rawset(_G, "GOT", {})
		obsidian.keybind("toggle", function(device) table.insert(rawget(_G, "GOT"), device) end, { pad = function() return true end })
		rawset(_G, "PADS", obsidian.capabilities.pad_binds)
	]])
	E.eq(rawget(_G, "PADS"), true, "capability")
	step(2)
	E.eq(#rawget(_G, "GOT"), 0, "the mod's own input is not read")
	pad.left_shoulder = 1; step()
	E.eq(#rawget(_G, "GOT"), 0, "one button of two")
	pad.d_up = 1; step(3)
	E.eq(table.concat(rawget(_G, "GOT"), " "), "pad", "both, once")
	rawset(_G, "Pads", nil)
	-- a bad combination is a bad line
	e = timed("pad\ta\ttoggle\tleft_shoulder+left_shoulder\npad\ta\ttoggle\tlb\n")
	E.has(e:log(), "settings: skipped 2 bad lines")
end)

test("a_key_can_be_a_mouse_button", function()
	local mouse = {}
	rawset(_G, "Mouse", fake_device(mouse))
	local e, step = timed("key\ta\ttoggle\tmouse_middle\n")
	step()
	E.eq(rawget(_G, "PRESSES"), 0, "up")
	mouse.middle = 1; step(3)
	E.eq(rawget(_G, "PRESSES"), 1, "held for three frames")
	mouse.middle = 0; step(); mouse.middle = 1; step()
	E.eq(rawget(_G, "PRESSES"), 2, "second press")
	E.lacks(e:log(), "unknown key")
	rawset(_G, "Mouse", nil)
end)

test("session_mod_keybind_waits_for_a_cleared_session", function()
	local e = engine(nil, { scope = "session" }, KEY_MOD)
	e:core().deploy.has_session = true
	rawset(_G, "NetworkGlobal", { lobby = {
		my_id = "me",
		lobby = {},
		state = function() return "joined" end,
		members = function() return { "me", "p2" } end,
		member_data = function() return nil end,
		set_member_data = function() end,
	} })
	e:frames(31)
	e.held.f8 = true
	e:frames(1)
	E.eq(rawget(_G, "PRESSES"), 0, "not cleared")
end)

test("a_keybind_with_always_fires_in_a_lobby_that_isnt_cleared", function()
	local e = engine(nil, { scope = "session" }, [[
		rawset(_G, "PRESSES", 0)
		obsidian.keybind("toggle", function() rawset(_G, "PRESSES", rawget(_G, "PRESSES") + 1) end, { always = true })
	]])
	e:core().deploy.has_session = true
	rawset(_G, "NetworkGlobal", { lobby = {
		my_id = "me",
		lobby = {},
		state = function() return "joined" end,
		members = function() return { "me", "p2" } end,
		member_data = function() return nil end,
		set_member_data = function() end,
	} })
	e:frames(31)
	E.eq(e:core().session.cleared(), false, "the lobby isn't cleared")
	e.held.f8 = true
	e:frames(1)
	E.eq(rawget(_G, "PRESSES"), 1, "the session gate leaves it alone, as with obsidian.wrap")
end)

return T
