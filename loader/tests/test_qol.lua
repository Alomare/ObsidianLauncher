-- The bundled Obsidian Patches mod (id obsidian.qol), run from bundled/obsidian.qol/main.lua as a client mod.
local E = require "fake_engine"
local T = {}
local function test(name, fn) T[#T + 1] = { name, fn } end

local IDS = { "skip_intro", "skip_login", "skip_war_briefs", "skip_planet_scanning", "solo_pause", "widescreen", "aim_cursor", "toggle_map", "recoil_fix", "dive_sprint_fix", "rumbler_echo_fix", "borderless_fix" }

-- off: option ids switched off in settings.txt; every other option keeps the default (on).
-- expedite: the mission end choice, off when not given.
local function engine(off, expedite)
	local options, lines = {}, {}
	for _, id in ipairs(IDS) do options[#options + 1] = { id = id, type = "toggle", default = true } end
	options[#options + 1] = { id = "expedite_mission_end", type = "choice", default = "off", choices = { "off", "faster", "instant" } }
	for _, id in ipairs(off or {}) do lines[#lines + 1] = "option\tobsidian.qol\t" .. id .. "\ttoggle\t0\n" end
	if expedite then lines[#lines + 1] = "option\tobsidian.qol\texpedite_mission_end\tchoice\t" .. expedite .. "\n" end
	local e = E.new({
		deploy = E.deploy({ mods = { E.mod("obsidian.qol", { options = options }) } }),
		mods = { ["obsidian/mods/obsidian.qol/main"] = E.read("bundled/obsidian.qol/main.lua") },
		settings = table.concat(lines),
	})
	e:boot()
	e:start_frames()
	return e
end

local function load_states(e)
	local seen = {}
	rawset(_G, "StateMainMenu", {
		NETWORK_SETUP_LOGIN = 3,
		update = function(self, dt) seen.updates = (seen.updates or 0) + 1 end,
	})
	rawset(_G, "StateMenu", { on_enter = function(self, params) seen.recap = params and params.show_recap end })
	e.opts.modules["lua/states/state_main_menu"] = true
	rawget(_G, "require")("lua/states/state_main_menu")
	return seen
end

local function main_menu(showing, step)
	local sm = { prepared = nil }
	function sm:is_prepared(name) return self.prepared == name end
	function sm:is_preparing() return false end
	function sm:is_any_preparing() return false end
	function sm:unprepare() self.prepared = nil end
	function sm:prepare(name) self.prepared = name end
	return setmetatable({ showing_menu = showing, network_setup_state = step, state_machine = sm }, { __index = rawget(_G, "StateMainMenu") })
end

-- The login click lands once the menu takes input (ready), as a player's click would.
local function clicking_menu(ready)
	rawset(_G, "KEYBOARD_MOUSE_PAD_NUMBER", 7)
	local menu = main_menu(false, 1)
	menu.ready = ready
	function menu:handle_input(input, inputs)
		self.inputs_seen = (self.inputs_seen or 0) + 1
		if self.ready and input.select then
			self.showing_menu = true
			self.main_pad = inputs[1].pad_number
		end
	end
	return menu
end

local function update(menu) rawget(_G, "StateMainMenu").update(menu, 0.016) end

test("skip_intro_sets_skip_splash", function()
	local e = engine()
	E.eq(rawget(_G, "ARGUMENTS").skip_splash, true, "ARGUMENTS")
	rawset(_G, "Boot", { arguments = {} })
	e:frames(1)
	E.eq(rawget(_G, "Boot").arguments.skip_splash, true, "Boot.arguments")
end)

test("skip_login_clicks_then_goes_online_once", function()
	local e = engine()
	local seen = load_states(e)
	local menu = clicking_menu(false)
	update(menu)
	E.eq(menu.showing_menu, false, "logo still showing")
	menu.ready = true
	update(menu)
	E.eq(menu.showing_menu, true, "menu took the click")
	E.eq(menu.main_pad, 7, "keyboard and mouse")
	local count = menu.inputs_seen
	update(menu)
	E.eq(menu.inputs_seen, count, "no more clicks once the menu shows")
	menu.network_setup_state = 3
	update(menu)
	E.eq(seen.updates, 4, "original update once per frame")
	E.eq(menu.wants_exit, true, "wants_exit")
	E.eq(menu.wanted_state, "menu", "wanted_state")
	E.eq(menu.backend_type, "STEAM", "backend_type")
	E.eq(menu.state_machine.prepared, "menu", "prepared state")
	E.eq(rawget(_G, "ARGUMENTS").autohost, nil, "autohost never set")
	local again = main_menu(true, 3)
	update(again)
	E.eq(again.wants_exit, nil, "second visit to the main menu")
	E.has(e:log("obsidianqol"), "skip login: going online to the ship")
end)

test("skip_login_leaves_the_press_to_the_player_with_a_gamepad", function()
	local e = engine()
	load_states(e)
	local menu = clicking_menu(true)
	rawset(_G, "InputUtility", { get_active_inputs = function() return { { pad_number = 7 }, { pad_number = 1 } } end })
	update(menu)
	update(menu)
	rawset(_G, "InputUtility", nil)
	E.eq(menu.inputs_seen, nil, "no click for the player")
	E.eq(menu.showing_menu, false, "the title screen waits for a press")
	E.eq(E.count(e:log("obsidianqol"), "skip login: a gamepad is connected"), 1, "logged once")
	-- The player presses on the gamepad: the game makes it player 1, and the login still goes online.
	menu.showing_menu, menu.main_pad = true, 1
	menu.network_setup_state = 3
	update(menu)
	E.eq(menu.backend_type, "STEAM", "online to the ship")
	E.eq(menu.main_pad, 1, "the gamepad stays player 1")
end)

test("skip_login_clicks_with_keyboard_and_mouse_alone", function()
	local e = engine()
	load_states(e)
	local menu = clicking_menu(true)
	rawset(_G, "InputUtility", { get_active_inputs = function() return { { pad_number = 7 } } end })
	update(menu)
	rawset(_G, "InputUtility", nil)
	E.eq(menu.main_pad, 7, "keyboard and mouse")
end)

test("skip_login_waits_for_the_login_step", function()
	local e = engine()
	load_states(e)
	local early = main_menu(true, 1)
	update(early)
	E.eq(early.wants_exit, nil, "before the login step")
	early.network_setup_state = 3
	update(early)
	E.eq(early.backend_type, "STEAM", "once the login step comes")
end)

test("skip_login_error_is_logged_and_left_to_the_player", function()
	local e = engine()
	local seen = load_states(e)
	local menu = clicking_menu(true)
	function menu:handle_input() error("boom") end
	update(menu)
	update(menu)
	E.eq(seen.updates, 2, "original update once per frame")
	E.eq(E.count(e:log("obsidianqol"), "skip login: click failed"), 1, "logged once")
end)

test("skip_war_briefs_skips_the_recap", function()
	local e = engine()
	local seen = load_states(e)
	rawget(_G, "StateMenu").on_enter({}, { show_recap = true })
	E.eq(seen.recap, false)
end)

-- The war seen last, as the save keeps it, and the season the campaign is in now.
local function war(seen_season, season)
	rawset(_G, "SaveManager", { get = function(_, key) if key == "last_shown_recap_status" then return { { season = seen_season } } end end })
	rawset(_G, "CampaignManager", { get_current_season = function() return season end })
end

test("skip_war_briefs_leaves_the_login_recap_of_a_wars_end", function()
	local e = engine()
	local seen = load_states(e)
	war(2, 3)
	rawget(_G, "StateMenu").on_enter({}, { show_recap = true })
	E.eq(seen.recap, true, "the war seen last ended since")
	E.has(e:log("obsidianqol"), "skip war briefs: the war's end is left to play")
	war(3, 3)
	rawget(_G, "StateMenu").on_enter({}, { show_recap = true })
	E.eq(seen.recap, false, "the same war")
	war(0, 3)
	rawget(_G, "StateMenu").on_enter({}, { show_recap = true })
	E.eq(seen.recap, false, "season 0, which the recap screen also ignores")
end)

-- The galaxy map's recap screen, as the game defines it when the campaign menu loads. params.events
-- gives the screen something to play; params.war_over makes it the war's end; params.from_backend
-- leaves the snapshots to come later. go_to_recap is what the open map calls when the war moves.
-- A new screen is one more object of the same hooked class.
local function load_recap(e)
	local recap = {}
	function recap.on_enter(self, params)
		self.params, self.wants_exit, self.snapshots = params, false, {}
		if params.war_over then self.season_end_params = { season = 3 } end
		if params.events then self.snapshots = { "event" } elseif not params.from_backend then self.wants_exit = true end
	end
	function recap.recieve_snapshots(self) self.snapshots = { "event" } end
	local campaign = { recap = setmetatable({}, { __index = recap }) }
	function campaign.go_to_recap(self) self.recap:on_enter({ next_state = "region", events = true }) end
	rawset(_G, "MenuScreenCampaignRecap", recap)
	rawset(_G, "MenuScreenCampaign", campaign)
	e.opts.modules["lua/menu/menu_screen_campaign"] = true
	rawget(_G, "require")("lua/menu/menu_screen_campaign")
	local function screen() return setmetatable({}, { __index = recap }) end
	return screen(), campaign, screen
end

test("skip_war_briefs_leaves_the_galaxy_maps_brief_at_once", function()
	local e = engine()
	local screen = load_recap(e)
	screen:on_enter({ next_state = "start", events = true })
	E.eq(screen.wants_exit, true, "the brief of what changed")
	E.has(e:log("obsidianqol"), "skip war briefs: brief skipped")
end)

test("skip_war_briefs_skips_the_brief_the_open_map_plays_when_the_war_moves", function()
	local e = engine()
	local _, campaign = load_recap(e)
	campaign:go_to_recap()
	E.eq(campaign.recap.wants_exit, true, "a sector taken while the map is open")
	campaign:go_to_recap()
	E.eq(E.count(e:log("obsidianqol"), "skip war briefs: brief skipped"), 2, "each time")
end)

test("skip_war_briefs_plays_the_wars_end_and_the_debug_menus_recap", function()
	local e = engine()
	local _, _, screen = load_recap(e)
	local over = screen()
	over:on_enter({ next_state = "start", events = true, war_over = true })
	E.eq(over.wants_exit, false, "a war seen last in an earlier season goes on to the season end")
	local ending = screen()
	ending:on_enter({ season_end = true, show_recap = true, events = true })
	E.eq(ending.wants_exit, false, "the season end on the ship")
	local debug = screen()
	debug:on_enter({ debug_recap = true, events = true })
	E.eq(debug.wants_exit, false, "the debug menu")
	local next_one = screen()
	next_one:on_enter({ next_state = "start", events = true })
	E.eq(next_one.wants_exit, true, "the next brief is skipped")
end)

test("skip_war_briefs_waits_for_the_snapshots_from_the_backend", function()
	local e = engine()
	local screen = load_recap(e)
	screen:on_enter({ from_backend = true })
	E.eq(screen.wants_exit, false, "nothing to decide yet")
	screen:recieve_snapshots({}, { 1 })
	E.eq(screen.wants_exit, true)
end)

-- The ship's own briefs: the title of an event that ended, the level flow each war event queues, and
-- the sector notice of the mission screen. Defined as the game has them, then a module loads.
local function load_ship(e)
	rawset(_G, "GalacticEventManager", { add_ended_event = function(self, event) self.ended_events[#self.ended_events + 1] = event end })
	rawset(_G, "StateMenu", { on_campaign_event = function(self, event, news, enemy)
		if enemy then self.queued_level_events[#self.queued_level_events + 1] = { event = event, enemy_event = event .. "_" .. enemy } end
	end })
	local dialog = { active = false }
	function dialog:on_enter(params) self.active, self.callback_params = true, params.callback_params end
	function dialog:on_exit() self.active = false end
	rawset(_G, "MenuScreenCampaignMission", { on_enter = function(self, params)
		if params.front_moved then self.confirmation_dialog:on_enter({ callback_params = "region_change", simple_confirmation = true }) end
	end })
	e.opts.modules["lua/menu/menu_screen_campaign_mission"] = true
	rawget(_G, "require")("lua/menu/menu_screen_campaign_mission")
	return {
		events = setmetatable({ ended_events = {} }, { __index = rawget(_G, "GalacticEventManager") }),
		ship = setmetatable({ queued_level_events = {} }, { __index = rawget(_G, "StateMenu") }),
		mission = setmetatable({ confirmation_dialog = dialog }, { __index = rawget(_G, "MenuScreenCampaignMission") }),
	}
end

test("skip_war_briefs_skips_the_ships_briefs", function()
	local e = engine()
	local s = load_ship(e)
	s.events:add_ended_event({ event_type = "attack", status = "success" })
	E.eq(#s.events.ended_events, 0, "the title of an event that ended")
	s.ship:on_campaign_event("on_region_liberated", true, "bugs", "region_01")
	s.ship:on_campaign_event("on_defend_event_started", true, "cyborgs", "region_02")
	E.eq(#s.ship.queued_level_events, 0, "the announcement of each war event")
	s.ship:on_campaign_event("on_campaign_won", true, "bugs")
	E.eq(#s.ship.queued_level_events, 1, "the war's end")
	s.mission:on_enter({ front_moved = true }, "recap")
	E.eq(s.mission.confirmation_dialog.active, false, "the sector notice")
	E.has(e:log("obsidianqol"), "skip war briefs: sector notice skipped")
end)

test("skip_war_briefs_off_leaves_the_ships_briefs", function()
	local e = engine({ "skip_war_briefs" })
	local s = load_ship(e)
	s.events:add_ended_event({ event_type = "attack", status = "success" })
	s.ship:on_campaign_event("on_region_liberated", true, "bugs", "region_01")
	s.mission:on_enter({ front_moved = true }, "recap")
	E.eq(#s.events.ended_events, 1, "title")
	E.eq(#s.ship.queued_level_events, 1, "announcement")
	E.eq(s.mission.confirmation_dialog.active, true, "sector notice")
end)

-- A mission alone or with others: the game state's component manager, the lobby and the pause menu.
local function mission(e, members)
	local cm = { component_name_to_index = { navmesh_mover = 1, enemy = 2, hud_thing = 3 }, active_components = { 1, 2, 3 } }
	function cm:pause_component(name)
		local index = self.component_name_to_index[name]
		for i, x in ipairs(self.active_components) do
			if x == index then table.remove(self.active_components, i) return end
		end
	end
	function cm:resume_component(name) table.insert(self.active_components, self.component_name_to_index[name]) end
	local game = { component_manager = cm }
	rawset(_G, "Boot", { state_machine = { get_current_state = function() return game end, get_current_state_name = function() return "game" end } })
	local lobby = { lobby = {}, list = members }
	function lobby:members() return self.list end
	rawset(_G, "NetworkGlobal", { lobby = lobby })
	local sent = {}
	rawset(_G, "EntityAux", { queue_command_master = function(unit, component, command, data) sent[#sent + 1] = data end })
	rawset(_G, "MenuScreenMain", { set_active_pause = function() end })
	e.opts.modules["lua/menu/menu_screen_main"] = true
	rawget(_G, "require")("lua/menu/menu_screen_main")
	local function running(name)
		for _, x in ipairs(cm.active_components) do
			if x == cm.component_name_to_index[name] then return true end
		end
		return false
	end
	return running, lobby, sent, cm
end

test("solo_pause_freezes_a_mission_alone_and_goes_on_when_someone_joins", function()
	local e = engine()
	local running, lobby, sent = mission(e, { "me" })
	local menu = rawget(_G, "MenuScreenMain")
	menu.set_active_pause({}, true)
	E.eq(rawget(_G, "PAUSED"), true, "the scripts' clock")
	E.eq(running("enemy") or running("navmesh_mover"), false, "enemies and movement wait")
	E.eq(running("hud_thing"), true, "the rest runs")
	local data = { damage = 5 }
	rawget(_G, "EntityAux").queue_command_master("unit", "enemy", "damage_taken", data)
	E.eq(sent[1] ~= data and sent[1].damage == 5, true, "a waiting enemy's command keeps a copy")
	lobby.list = { "me", "friend" }
	e:frames(1)
	E.eq(rawget(_G, "PAUSED"), false, "someone joined")
	E.eq(running("enemy") and running("navmesh_mover"), true)
	E.has(e:log("obsidianqol"), "solo pause: someone joined")
end)

test("solo_pause_ends_with_the_menu_and_stays_off_with_company", function()
	local e = engine()
	local running, lobby = mission(e, { "me" })
	local menu = rawget(_G, "MenuScreenMain")
	menu.set_active_pause({}, true)
	menu.set_active_pause({}, false)
	E.eq(rawget(_G, "PAUSED"), false)
	E.eq(running("enemy"), true)
	lobby.list = { "me", "friend" }
	menu.set_active_pause({}, true)
	E.eq(rawget(_G, "PAUSED"), false, "with another player the game goes on, as it always did")
	E.eq(running("enemy"), true)
end)

test("solo_pause_leaves_a_freeze_it_didnt_make", function()
	local e = engine()
	local running, _, _, cm = mission(e, { "me" })
	cm:pause_component("enemy")
	local menu = rawget(_G, "MenuScreenMain")
	menu.set_active_pause({}, true)
	menu.set_active_pause({}, false)
	E.eq(running("enemy"), false, "another mod's freeze stays")
	E.eq(running("navmesh_mover"), true)
end)

test("skip_planet_scanning_shortens_every_step", function()
	local e = engine()
	rawset(_G, "CampaignSettings", { planet_scanning_states = { { name = "wait", time = 1 }, { name = "first_scan", time = 0.75 } } })
	e:frames(1)
	for _, step in ipairs(rawget(_G, "CampaignSettings").planet_scanning_states) do E.eq(step.time, 0.01, step.name) end
	rawset(_G, "CampaignSettings", { planet_scanning_states = { { name = "wait", time = 1 } } })
	e:frames(1)
	E.eq(rawget(_G, "CampaignSettings").planet_scanning_states[1].time, 0.01, "a replaced table")
end)

test("widescreen_lifts_the_aspect_ratio_limit", function()
	rawset(_G, "GameSettings", { max_aspect_ratio = 16 / 9 })
	engine()
	E.eq(rawget(_G, "GameSettings").max_aspect_ratio, 10)
end)

-- A small StateMissionEnd: change_state and update as the game has them, sub-states with step
-- lists like the result screens, and one local and one remote player.
local function mission_end(e)
	local entered = {}
	local function screen(name, steps)
		local s = { name = name }
		function s.on_enter(self)
			entered[#entered + 1] = name
			if steps then
				local list = {}
				for i, t in ipairs(steps) do list[i] = { name = "step" .. i, time = t } end
				self.sub_state_states, self.sub_state_state = list, 1
			end
		end
		function s.update(self, dt) self.seen_dt = dt end
		rawset(_G, name, s)
		return s
	end
	rawset(_G, "StateMissionEnd", {
		change_state = function(self, sub)
			self.current_state = sub
			sub.on_enter(self)
		end,
		update = function(self, dt) self.current_state.update(self, dt) end,
	})
	screen("MissionEndStateWaitingForData")
	screen("MissionEndStateMissionResult", { 0.5, 2, 1.5 })
	screen("MissionEndStateMissionScore")
	screen("MissionEndStatePrePlanetPause")
	screen("MissionEndStateDone")
	e.opts.modules["lua/states/state_mission_end"] = true
	rawget(_G, "require")("lua/states/state_mission_end")
	local function player(owned)
		local go = { flags = {} }
		function go:owned() return owned end
		function go:set(k, v) self.flags[k] = v end
		return { player_go = go }
	end
	local state = setmetatable({ players = { player(true), player(false) } }, { __index = rawget(_G, "StateMissionEnd") })
	return state, entered
end

local function go(state, name) state:change_state(rawget(_G, name)) end

test("expedite_instant_goes_from_waiting_to_done", function()
	local e = engine(nil, "instant")
	local state, entered = mission_end(e)
	go(state, "MissionEndStateWaitingForData")
	go(state, "MissionEndStateMissionResult")
	E.eq(table.concat(entered, " "), "MissionEndStateWaitingForData MissionEndStateDone")
	local mine, theirs = state.players[1].player_go.flags, state.players[2].player_go.flags
	E.eq(mine.is_ready, true, "ready on Done")
	E.eq(mine.is_ready_planet, true, "ready for a host still on the planet pause")
	E.eq(mine.is_ready_genocide, true, "ready for a host still on the genocide results")
	E.eq(theirs.is_ready, nil, "other players press their own")
	E.has(e:log("obsidianqol"), "expedite mission end: results skipped")
end)

test("expedite_instant_leaves_done_the_planet_stamp_point", function()
	local e = engine(nil, "instant")
	local state = mission_end(e)
	local V = {}
	V.__index = V
	local function v3(x, y, z) return setmetatable({ x = x, y = y, z = z }, V) end
	V.__add = function(a, b) return v3(a.x + b.x, a.y + b.y, a.z + b.z) end
	V.__sub = function(a, b) return v3(a.x - b.x, a.y - b.y, a.z - b.z) end
	V.__mul = function(a, s) return v3(a.x * s, a.y * s, a.z * s) end
	local saved = {}
	local fakes = {
		Vector3 = setmetatable({ normalize = function(a)
			local l = math.sqrt(a.x * a.x + a.y * a.y + a.z * a.z)
			return v3(a.x / l, a.y / l, a.z / l)
		end }, { __call = function(_, x, y, z) return v3(x, y, z) end }),
		Vector3Aux = { box = function(t, p) t.x, t.y, t.z = p.x, p.y, p.z return t end },
		CampaignSettings = { camera = { mission_end = { position = { 0, 0, 0 }, target = { 0, 10, 0 } } } },
		Application = { resolution = function() return 1920, 1080 end },
	}
	for k, f in pairs(fakes) do saved[k] = rawget(_G, k) rawset(_G, k, f) end
	state.world_proxy = { viewport = function() return { world_to_viewport = function(_, p) return v3(800, 0, 400) end } end }
	state.gui_manager = { get_scale = function() return 2, 2 end }
	go(state, "MissionEndStateWaitingForData")
	go(state, "MissionEndStateMissionScore")
	local box = state.planet_completed_unit_screen_position
	E.eq(box and box.x, 400, "the screen point PlanetCompleted would have set")
	E.eq(box and box.y, 200)
	state.planet_completed_unit_screen_position = nil
	state.world_proxy = nil
	go(state, "MissionEndStateMissionResult")
	box = state.planet_completed_unit_screen_position
	E.eq(box and box.x, 960, "the middle of the screen when that fails")
	for k in pairs(fakes) do rawset(_G, k, saved[k]) end
end)

test("expedite_instant_leaves_done_the_star_count", function()
	-- Done draws the mission stars (StateMissionEnd.draw_title) from total_stars, which only the
	-- skipped MissionScore on_enter sets: without it a completed mission ends in an error every frame.
	local e = engine(nil, "instant")
	local state = mission_end(e)
	go(state, "MissionEndStateWaitingForData")
	go(state, "MissionEndStateMissionResult")
	E.eq(state.total_stars, 3, "objectives, extraction and deaths")
	state.total_stars = 2
	go(state, "MissionEndStateDone")
	E.eq(state.total_stars, 2, "a count the game set is kept")
end)

test("expedite_faster_fits_the_steps_in_a_second", function()
	local e = engine(nil, "faster")
	local state = mission_end(e)
	go(state, "MissionEndStateMissionResult")
	state:update(0.1)
	E.eq(state.seen_dt, 0.4, "4 s of steps in 1 s")
	go(state, "MissionEndStateWaitingForData")
	state:update(0.1)
	E.eq(state.seen_dt, 0.1, "waiting for data keeps the real time")
end)

test("expedite_faster_speeds_up_a_long_screen_and_presses_after_a_second", function()
	local e = engine(nil, "faster")
	local state = mission_end(e)
	go(state, "MissionEndStateMissionScore")
	state:update(0.5)
	E.eq(state.seen_dt, 1, "twice as fast without a step list")
	state:update(0.6)
	local after = state.seen_dt
	state:update(0.1)
	E.eq(state.seen_dt > after / 0.6 * 0.1, true, "faster after a second")
	go(state, "MissionEndStatePrePlanetPause")
	state:update(0.5)
	E.eq(state.players[1].player_go.flags.is_ready_planet, nil, "not before a second")
	state:update(0.6)
	E.eq(state.players[1].player_go.flags.is_ready_planet, true, "pressed after a second")
	E.eq(state.players[1].player_go.flags.is_ready, nil, "only for this screen")
	go(state, "MissionEndStateDone")
	state:update(0.5)
	E.eq(state.seen_dt, 0.5, "Done keeps the real time")
end)

-- The game's input code and cursor, and a save with the crosshair option off.
local function cursor_game(e)
	local saved = { crosshair_always_visible = false }
	local seen = {}
	rawset(_G, "SaveManager", { get = function(_, key) return saved[key] end })
	rawset(_G, "CursorManager", { set_cursor = function(_, name) seen.cursor = name end })
	rawset(_G, "InputComponent", { update_masters = function()
		seen.option = rawget(_G, "SaveManager"):get("crosshair_always_visible")
		rawget(_G, "CursorManager"):set_cursor("hud/cursors/game_inactive")
	end })
	e.opts.modules["lua/components/input_component"] = true
	rawget(_G, "require")("lua/components/input_component")
	return seen
end

test("aim_cursor_keeps_the_aiming_cursor_for_the_input_code_alone", function()
	local e = engine()
	local seen = cursor_game(e)
	rawget(_G, "InputComponent").update_masters()
	E.eq(seen.option, true, "the input code sees the crosshair option on")
	E.eq(seen.cursor, "hud/cursors/game", "the aiming cursor, not the dimmed one")
	E.eq(rawget(_G, "SaveManager"):get("crosshair_always_visible"), false, "the option in the menu stays as set")
	rawget(_G, "CursorManager"):set_cursor("hud/cursors/game_inactive")
	E.eq(seen.cursor, "hud/cursors/game_inactive", "anyone else gets the cursor they asked for")
end)

test("aim_cursor_stops_answering_when_the_input_code_fails", function()
	local e = engine()
	rawset(_G, "SaveManager", { get = function() return false end })
	rawset(_G, "InputComponent", { update_masters = function() error("broken") end })
	e.opts.modules["lua/components/input_component"] = true
	rawget(_G, "require")("lua/components/input_component")
	pcall(rawget(_G, "InputComponent").update_masters)
	E.eq(rawget(_G, "SaveManager"):get("crosshair_always_visible"), false)
end)

-- The player's bindings, with the map held.
local function bindings_game(e)
	local map = { func = "filter", key = "FilterSticky", output_name = "map_pressed", input = { button = "map_button", start_sticky = false } }
	local other = { func = "filter", key = "FilterSticky", output_name = "sprint_pressed", input = { button = "sprint_button", start_sticky = false } }
	local bindings = { { func = "button", output_name = "map_button" }, map, other }
	rawset(_G, "InputRebinder", { get_or_default = function() return bindings end })
	e.opts.modules["lua/utility/input_rebinder"] = true
	rawget(_G, "require")("lua/utility/input_rebinder")
	return map, other
end

local function sticky(list, name)
	for _, binding in ipairs(list) do
		if binding.output_name == name then return binding.input.start_sticky end
	end
end

test("toggle_map_makes_the_map_binding_sticky_on_a_copy", function()
	local e = engine()
	local map, other = bindings_game(e)
	local rebinder = rawget(_G, "InputRebinder")
	local list = rebinder:get_or_default("keyboard_mouse")
	E.eq(sticky(list, "map_pressed"), true, "the input code gets a toggle")
	E.eq(sticky(list, "sprint_pressed"), false, "only the map's")
	E.eq(map.input.start_sticky, false, "the player's saved binding stays")
	E.eq(other.input.start_sticky, false)
	E.eq(#list, 3)
end)

-- A Helldiver whose animation state is nine numbers, the recoil layer sixth, here in the launcher kind
-- (13); another unit that isn't a Helldiver; and EquipmentComponent.update_slaves as the game has it,
-- noting what the recoil layer held each time it plays on_wielded.
local function recoil_game()
	local g = { unit = { alive = true, pose = { 1, 2, 3, 4, 5, 13, 9, 0, 4 } }, other = { alive = true, pose = { 1, 2, 3, 4, 5, 13 } }, set = 0, wielded = {} }
	rawset(_G, "Unit", {
		alive = function(u) return u.alive end,
		animation_get_state = function(u) return unpack(u.pose) end,
		animation_set_state = function(u, ...)
			u.pose = { ... }
			g.set = g.set + 1
		end,
	})
	rawset(_G, "EntityAux", { has_component = function(u, name) return name == "character" and u ~= g.other end })
	rawset(_G, "EquipmentComponent", { update_slaves = function(self, slaves)
		for weapon, ctx in pairs(slaves) do
			local s = ctx.state
			if s.wielded ~= s.was_wielded then
				s.was_wielded = s.wielded
				if s.wielded then g.wielded[#g.wielded + 1] = { weapon, s.wielder.pose[6] } end
			end
		end
	end })
	return g
end

-- The equipment slaves the game passes: one weapon, wielded now or before.
local function slaves(weapon, wielder, wielded, was)
	return { [weapon] = { state = { wielded = wielded, was_wielded = was, wielder = wielder } } }
end

local function take_in_hand(list) rawget(_G, "EquipmentComponent").update_slaves({}, list) end

test("recoil_fix_puts_the_recoil_layer_at_the_start_before_a_weapon_is_taken_in_hand", function()
	local g = recoil_game()
	local e = engine()
	take_in_hand(slaves("rifle", g.unit, true, false))
	E.eq(g.wielded[1][2], 3, "the start, when the weapon sets the layer up")
	E.eq(g.set, 1)
	E.eq(table.concat(g.unit.pose, ","), "1,2,3,4,5,3,9,0,4", "every other layer as it was")
	E.has(e:log("obsidianqol"), "recoil fix: weapon layer back from state 13")
	-- A weapon set up for the first time has no was_wielded yet.
	g.unit.pose[6] = 5
	take_in_hand(slaves("pistol", g.unit, true, nil))
	E.eq(g.wielded[2][2], 3, "a new weapon")
	E.eq(g.set, 2)
end)

test("recoil_fix_leaves_the_layer_when_nothing_is_taken_in_hand", function()
	local g = recoil_game()
	engine()
	g.unit.pose[6] = 3
	take_in_hand(slaves("rifle", g.unit, true, false))
	E.eq(g.set, 0, "already at the start")
	g.unit.pose[6] = 4
	take_in_hand(slaves("pistol", g.unit, true, true))
	take_in_hand(slaves("pistol", g.unit, false, true))
	take_in_hand(slaves("cannon", g.other, true, false))
	g.unit.alive = false
	take_in_hand(slaves("rifle", g.unit, true, false))
	E.eq(g.set, 0, "kept in hand, put away, not a Helldiver, gone")
	E.eq(g.unit.pose[6], 4)
	E.eq(g.other.pose[6], 13)
	E.eq(#g.wielded, 3, "the game still sets the weapons up")
end)

test("recoil_fix_lets_the_weapon_be_taken_in_hand_after_an_error", function()
	local g = recoil_game()
	local e = engine()
	rawget(_G, "Unit").animation_get_state = function() error("broken") end
	take_in_hand(slaves("rifle", g.unit, true, false))
	E.eq(#g.wielded, 1)
	E.has(e:log("obsidianqol"), "recoil fix:")
end)

test("recoil_fix_off_leaves_the_layer", function()
	local g = recoil_game()
	engine({ "recoil_fix" })
	take_in_hand(slaves("rifle", g.unit, true, false))
	E.eq(g.set, 0)
	E.eq(g.wielded[1][2], 13)
end)

-- The character states, and the animation events a unit gets.
local function sprint_game()
	local g = { unit = {}, events = {} }
	rawset(_G, "Unit", {
		animation_event = function(u, name) g.events[#g.events + 1] = name end,
		has_animation_event = function() return true end,
	})
	for _, n in ipairs({ "CharacterStateIdle", "CharacterStateWalk", "CharacterStateFire", "CharacterStateWalkFire",
		"CharacterStateSwitchWeapon", "CharacterStateReload", "CharacterStateDodge" }) do rawset(_G, n, { name = n }) end
	rawset(_G, "CharacterStateSprint", { on_enter = function() end })
	return g
end

test("dive_sprint_fix_frees_the_upper_body_when_a_sprint_starts_from_a_held_pose", function()
	local g = sprint_game()
	engine()
	local sprint = rawget(_G, "CharacterStateSprint")
	for _, from in ipairs({ "CharacterStateIdle", "CharacterStateFire", "CharacterStateWalkFire", "CharacterStateSwitchWeapon" }) do
		sprint.on_enter(g.unit, {}, rawget(_G, from))
	end
	E.eq(table.concat(g.events, ","), "no_animation,no_animation,no_animation,no_animation", "standing (after a dive), firing, a weapon switch")
	-- A walk frees the layer itself; a reload and anything else are left alone.
	sprint.on_enter(g.unit, {}, rawget(_G, "CharacterStateWalk"))
	sprint.on_enter(g.unit, {}, rawget(_G, "CharacterStateReload"))
	sprint.on_enter(g.unit, {}, nil)
	E.eq(#g.events, 4)
end)

test("dive_sprint_fix_off_sends_nothing", function()
	local g = sprint_game()
	engine({ "dive_sprint_fix" })
	rawget(_G, "CharacterStateSprint").on_enter(g.unit, {}, rawget(_G, "CharacterStateIdle"))
	E.eq(#g.events, 0)
end)

-- The Rumbler: LauncherComponent.command_slave as the game has it, counting the firing_single it keeps.
local function rumbler_game()
	local g = { kept = 0 }
	rawset(_G, "LauncherComponent", { command_slave = function(_, unit, ctx, message)
		if message == "firing_single" then g.kept = g.kept + 1 end
	end })
	return g
end

test("rumbler_echo_fix_keeps_one_firing_single_per_burst", function()
	local g = rumbler_game()
	local e = engine()
	local send = function(unit, message) rawget(_G, "LauncherComponent").command_slave({}, unit, {}, message or "firing_single") end
	-- A burst: three shells 0.1 s apart.
	send("rumbler") e:frames(6) send("rumbler") e:frames(6) send("rumbler")
	E.eq(g.kept, 1, "the first shell plays, the other two would only echo a second later")
	send("rumbler", "reload")
	E.eq(g.kept, 1, "other commands pass")
	e:frames(40)
	send("rumbler")
	E.eq(g.kept, 2, "the next burst plays")
	send("other rumbler")
	E.eq(g.kept, 3, "another weapon's burst plays")
end)

test("rumbler_echo_fix_off_keeps_every_firing_single", function()
	local g = rumbler_game()
	engine({ "rumbler_echo_fix" })
	for _ = 1, 3 do rawget(_G, "LauncherComponent").command_slave({}, "rumbler", {}, "firing_single") end
	E.eq(g.kept, 3)
end)

-- Borderless fullscreen: a stand-in for LuaJIT's FFI and user32, with the game's window in front
-- (style 94880000, WS_BORDER set) on a 2752 x 1152 monitor. Answers the record of what was set.
local function borderless_game(front_pid)
	local g = { style = bit.tobit(0x94880000), pos = nil, set_style = nil }
	local user32 = {
		GetForegroundWindow = function() return "hwnd" end,
		GetWindowThreadProcessId = function(_, pid) pid[0] = front_pid or 7 return 1 end,
		GetWindowLongW = function() return g.style end,
		SetWindowLongW = function(_, _, v) g.set_style = v g.style = v return 0 end,
		MonitorFromWindow = function() return "monitor" end,
		GetMonitorInfoW = function(_, mi) mi.rcMonitor = { left = 0, top = 0, right = 2752, bottom = 1152 } return 1 end,
		SetWindowPos = function(_, _, x, y, cx, cy) g.pos = { x, y, cx, cy } return 1 end,
	}
	g.ffi = {
		os = "Windows", cdef = function() end, load = function() return user32 end,
		new = function(t) if t:find("%[") then return {} end return {} end, sizeof = function() return 40 end,
		cast = function(_, v) return v end, C = { GetCurrentProcessId = function() return 7 end },
	}
	g.real = package.loaded.ffi
	package.loaded.ffi = g.ffi
	rawset(_G, "Application", { user_setting = function(k) return k == "borderless_fullscreen" end })
	rawset(_G, "Window", { is_fullscreen = function() return false end })
	return g
end

test("borderless_fix_takes_the_frame_off_the_game_window_and_fits_it_to_the_monitor", function()
	local g = borderless_game()
	local ok, err = pcall(function()
		local e = engine()
		rawset(_G, "Application", { user_setting = function(k) return k == "borderless_fullscreen" end })
		e:frames(2)
		E.eq(g.set_style, bit.tobit(0x94080000), "WS_BORDER cleared, the rest kept")
		E.eq(table.concat(g.pos, ","), "0,0,2752,1152", "the whole monitor")
		E.has(e:log("obsidianqol"), "borderless fix: frame taken off the window, now 2752x1152")
		g.pos = nil
		e:frames(120)
		E.eq(g.pos, nil, "no frame left: nothing more to do")
	end)
	package.loaded.ffi = g.real
	if not ok then error(err, 0) end
end)

test("borderless_fix_leaves_other_windows_and_modes_alone", function()
	local real = package.loaded.ffi
	local g = borderless_game(99)
	g.real = real
	local ok, err = pcall(function()
		local e = engine()
		rawset(_G, "Application", { user_setting = function(k) return k == "borderless_fullscreen" end })
		e:frames(2)
		E.eq(g.set_style, nil, "another program's window in front")
		g = borderless_game()
		g.real = real
		e = engine({ "borderless_fix" })
		rawset(_G, "Application", { user_setting = function(k) return k == "borderless_fullscreen" end })
		e:frames(2)
		E.eq(g.set_style, nil, "the option off")
		e = engine()
		rawset(_G, "Application", { user_setting = function() return false end })
		e:frames(2)
		E.eq(g.set_style, nil, "not borderless")
	end)
	package.loaded.ffi = g.real
	if not ok then error(err, 0) end
end)

test("borderless_fix_asks_the_engine_about_fullscreen_only_for_a_window_with_a_frame", function()
	local g = borderless_game()
	local ok, err = pcall(function()
		local e = engine()
		rawset(_G, "Application", { user_setting = function(k) return k == "borderless_fullscreen" end })
		local asked, full = 0, true
		rawset(_G, "Window", { is_fullscreen = function() asked = asked + 1 return full end })
		e:frames(2)
		E.eq(asked, 1)
		E.eq(g.set_style, nil, "real fullscreen is left alone")
		full = false
		e:frames(60)
		E.eq(g.set_style, bit.tobit(0x94080000), "the frame goes in borderless")
		local before = asked
		e:frames(600)
		E.eq(asked, before, "the call waits for the renderer, a whole frame at a capped rate")
	end)
	package.loaded.ffi = g.real
	if not ok then error(err, 0) end
end)

test("options_off_change_nothing", function()
	rawset(_G, "GameSettings", { max_aspect_ratio = 16 / 9 })
	local e = engine(IDS)
	local seen = load_states(e)
	rawset(_G, "CampaignSettings", { planet_scanning_states = { { name = "wait", time = 1 } } })
	e:frames(1)
	E.eq(rawget(_G, "ARGUMENTS").skip_splash, nil, "intro")
	local menu = clicking_menu(true)
	update(menu)
	E.eq(menu.showing_menu, false, "login")
	rawget(_G, "StateMenu").on_enter({}, { show_recap = true })
	E.eq(seen.recap, true, "war briefs")
	E.eq(rawget(_G, "CampaignSettings").planet_scanning_states[1].time, 1, "planet scanning")
	E.eq(rawget(_G, "GameSettings").max_aspect_ratio, 16 / 9, "widescreen")
	local running = mission(e, { "me" })
	rawget(_G, "MenuScreenMain").set_active_pause({}, true)
	E.eq(rawget(_G, "PAUSED"), nil, "solo pause")
	E.eq(running("enemy"), true)
	local seen = cursor_game(e)
	rawget(_G, "InputComponent").update_masters()
	E.eq(seen.option, false, "aim cursor")
	E.eq(seen.cursor, "hud/cursors/game_inactive")
	bindings_game(e)
	E.eq(sticky(rawget(_G, "InputRebinder"):get_or_default("keyboard_mouse"), "map_pressed"), false, "toggle map")
end)


-- Widescreen fixes: corner elements of the 16:9 layout reach the real corners of a wider screen.
local function wide_screen(width, widescreen_on)
	local options = { { id = "widescreen", type = "toggle", default = true } }
	local e = E.new({
		deploy = E.deploy({ mods = { E.mod("obsidian.qol", { options = options }) } }),
		mods = { ["obsidian/mods/obsidian.qol/main"] = E.read("bundled/obsidian.qol/main.lua") },
		settings = widescreen_on == false and "option\tobsidian.qol\twidescreen\ttoggle\t0\n" or nil,
	})
	e:boot()
	e:start_frames()
	rawget(_G, "Application").resolution = function() return width, 1080 end
	local seen = {}
	rawset(_G, "MissionManager", { draw_objective_list = function(_, gui) seen.objectives = gui.resolution_offset_x return "drawn" end })
	rawset(_G, "Hud", { draw_dialogue = function(self, a1, a2, a3, a4, a5, a6, a7, a8)
		seen.dialogue = { (a7 or self.hd_gui).resolution_offset_x, (a8 or self.hd_gui_dialogue).resolution_offset_x }
	end })
	e.opts.modules["lua/hud/hud"] = true
	rawget(_G, "require")("lua/hud/hud")
	return seen
end

test("widescreen_moves_the_objectives_halfway_right_and_dialogue_left_and_puts_the_offset_back", function()
	local seen = wide_screen(2560)
	local gui = { resolution_offset_x = 320 }
	E.eq(rawget(_G, "MissionManager").draw_objective_list({}, gui, 0.016), "drawn", "answers pass through")
	E.eq(seen.objectives, 480, "halfway to the right edge")
	E.eq(gui.resolution_offset_x, 320, "put back")
	local hud = { hd_gui = { resolution_offset_x = 320 }, hd_gui_dialogue = { resolution_offset_x = 320 } }
	rawget(_G, "Hud").draw_dialogue(hud, nil, {})
	E.eq(seen.dialogue[1], 0, "to the left edge")
	E.eq(seen.dialogue[2], 0)
	E.eq(hud.hd_gui.resolution_offset_x, 320)
end)

test("widescreen_leaves_16_9_and_the_option_off_alone", function()
	local seen = wide_screen(1920)
	rawget(_G, "MissionManager").draw_objective_list({}, { resolution_offset_x = 0 }, 0.016)
	E.eq(seen.objectives, 0)
	seen = wide_screen(2560, false)
	rawget(_G, "MissionManager").draw_objective_list({}, { resolution_offset_x = 320 }, 0.016)
	E.eq(seen.objectives, 320)
end)

-- The galaxy map: a GuiManager centring a 1280-wide layout on a 2560-wide screen (640 each side).
local function galaxy_map()
	wide_screen(2560)
	local GM = {}
	GM.__index = GM
	function GM:get_scale() return 1, 1 end
	function GM:calculate_pos(pos, size) return { x = pos.x + 640, y = pos.y }, size, 1 end
	local gm = setmetatable({ rect = { w = 2560, h = 1080 }, gui_settings = { design_width = 1280 }, ui_scale_user = 1 }, GM)
	local drawn = {}
	rawset(_G, "MenuScreenCampaignMission", { show_mission_info = function(_, g)
		drawn.left = g:calculate_pos({ x = 100, y = 0 }, { x = 200, y = 10 }).x
		drawn.title = g:calculate_pos({ x = 500, y = 0 }, { x = 300, y = 10 }).x
		drawn.right = g:calculate_pos({ x = 900, y = 0 }, { x = 300, y = 10 }).x
	end })
	rawset(_G, "MenuScreenCampaignPlanet", { show_planet_info = function() end })
	rawset(_G, "MenuScreenCampaign", { draw_scanlines = function(_, _, _, g) drawn.scan = { g.gui_settings.design_width, g:calculate_pos({ x = 0, y = 0 }).x } end })
	-- Hooks on classes defined after boot go in at the next require.
	rawget(_G, "require")("lua/hud/hud")
	return gm, drawn
end

test("widescreen_moves_the_galaxy_map_panels_to_their_sides_and_leaves_the_middle", function()
	local gm, drawn = galaxy_map()
	rawget(_G, "MenuScreenCampaignMission").show_mission_info({}, gm)
	E.eq(drawn.left, 100, "the reward block at the left edge")
	E.eq(drawn.title, 1140, "a centred title stays")
	E.eq(drawn.right, 2180, "the mission panel at the right edge")
	E.eq(rawget(gm, "calculate_pos"), nil, "the panel's own maths back")
	rawget(_G, "MenuScreenCampaign").draw_scanlines({}, 0.016, 0, gm)
	E.eq(drawn.scan[1], 2560, "the overlay as wide as the screen while it draws")
	E.eq(gm.gui_settings.design_width, 1280, "and back")
end)

return T
