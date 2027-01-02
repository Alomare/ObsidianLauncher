-- The on-screen keyboard for a gamepad (Obsidian API lib/keyboard.lua, as api.ui.keyboard).
local G = require "fake_game"
local T = {}
local function test(name, fn) T[#T + 1] = { name, fn } end

local PAD, KEYS = 2, 1
local function start(opts)
	local e = G.start({ "obsidian.api" }, {})
	e:core().current = e:core().mods_by_id["obsidian.api"]
	rawset(_G, "KEYBOARD_MOUSE_PAD_NUMBER", KEYS)
	opts = opts or {}
	opts.pad = opts.pad or PAD
	local ui = rawget(_G, "obsidian").import("obsidian.api").ui
	local kb, why = ui.keyboard(opts)
	local W = { kb = kb, why = why, ui = ui }
	-- Goes to a key and presses it: by what it types, or "clear", "cancel", "confirm".
	function W.press(...)
		local r
		for _, id in ipairs({ ... }) do
			assert(kb:go_to(id), "no key " .. id)
			r = kb:input({ select = true })
		end
		return r
	end
	return W
end

test("a player on mouse and keyboard has none", function()
	local W = start({ pad = KEYS })
	assert(W.kb == nil and W.why == "keyboard")
end)

test("names are typed with a capital at the start of each word", function()
	local W = start({ text = "" })
	W.press("b", "u", "g", " ", "h", "u", "n", "t", "-", "9")
	assert(W.kb.text == "Bug Hunt-9", W.kb.text)
end)

test("caps lock is a key and a button, and stays on", function()
	local W = start({ text = "a" })
	assert(W.kb:input({ triangle = true }) == "moved") W.press("b", "c", " ", "d", "e")
	assert(W.kb.text == "aBC DE", W.kb.text)
	assert(W.press("caps") == "moved") W.press("f", " ", "g", "h")
	assert(W.kb.text == "aBC DEf Gh", W.kb.text)
end)

test("a button and a key take a whole letter away, and the clear key all of them", function()
	local W = start({ text = "Aç" })
	assert(W.kb:input({ square = true }) == "typed" and W.kb.text == "A")
	W.kb:input({ square = true }) assert(W.kb:input({ square = true }) == "full" and W.kb.text == "")
	W.press("a", "b") assert(W.press("erase") == "typed" and W.kb.text == "A")
	W.press("b") assert(W.press("clear") == "typed" and W.kb.text == "")
end)

test("no longer than it may be, counted in letters", function()
	local W = start({ text = "çç", max = 3 })
	assert(W.press("x") == "typed" and W.press("x") == "full" and W.kb.text == "ççx", W.kb.text)
end)

test("the last keys and the back button end it", function()
	local W = start({ text = "Bug" })
	assert(W.press("confirm") == "confirm" and W.press("cancel") == "cancel" and W.kb:input({ back = true }) == "cancel")
	assert(W.kb:input({}) == nil and W.kb.text == "Bug")
end)

test("the arrows go around, and come back to the column they left", function()
	local kb = start().kb
	kb:go_to("1") kb:input({ left = true }) assert(kb:at() == "0", kb:at())
	kb:input({ up = true }) assert(kb:at() == "confirm", kb:at())
	kb:go_to("t") kb:input({ down = true }) kb:input({ down = true }) assert(kb:at() == "b", kb:at())
	kb:input({ down = true }) assert(kb:at() == " ", kb:at())
	assert(kb:input({ up = true }) == "moved" and kb:at() == "b", "from a wide key, where it came from: " .. kb:at())
	kb:input({ down = true }) kb:input({ down = true }) assert(kb:at() == "clear", kb:at())
end)

test("every row fills the same width, the keys are inside what draw answers, and those with a button show its symbol", function()
	local W = start({ text = "a" })
	local boxes = {}
	rawset(_G, "FontSettings", { fonts = { body_large = { class = "f", font_size = 20 } } })
	local shown = {}
	rawset(_G, "LocalizationManager", { get_modified_string = function(_, name, set) return name .. set end })
	local gui = {
		draw_rect = function(_, p, s) boxes[#boxes + 1] = { p.x - s.x / 2, p.y - s.y / 2, s.x, s.y } end,
		draw_texture = function(_, _, p, s) boxes[#boxes + 1] = { p.x, p.y, s.x, s.y } end,
		draw_text = function(_, s) shown[s] = true end,
		get_text_bounds = function(_, s) return #s * 10, 10 end,
	}
	local h = W.kb:draw(gui, 40, 400, 500, 10, 0.016)
	assert(h == W.ui.keyboard_height(500))
	local right = 0
	for _, b in ipairs(boxes) do
		assert(b[1] >= 39.9 and b[1] + b[3] <= 540.1 and b[2] >= 400 - h - 0.1 and b[2] + b[4] <= 400.1, "a box at " .. table.concat(b, " "))
		right = math.max(right, b[1] + b[3])
	end
	assert(right > 530)
	for _, name in ipairs({ "#triangle", "#square", "#circle" }) do assert(shown[name .. "pad" .. PAD], name) end
end)

test("bad options are refused", function()
	local W = start()
	assert(select(2, W.ui.keyboard({ text = 5, pad = PAD })) == "bad_type")
	assert(select(2, W.ui.keyboard({ max = 0, pad = PAD })) == "out_of_range")
	assert(select(2, W.ui.keyboard("x")) == "bad_type")
end)

return T
