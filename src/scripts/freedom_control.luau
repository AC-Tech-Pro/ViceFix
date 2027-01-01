--!strict
-- Freedom & Profile Control (VISE Luau)
-- Unified in-game menu & live Professional Criminal Profile lock paired with classic_mode_vise.asi.
-- Open VISE Menu (F4 or Insert) > Extensions & Custom Menus > Freedom & Profile to toggle anything live.

local GET_SCORE = "0xDBC5FD94E329B1B7"
local SET_SCORE = "0x4FA3A918D3A62600"
local GET_BREAKS = "0x8E7E5529D775CC9F"
local SET_BREAKS = "0xB99BA0E3611EFFBB"
local GET_LEVEL = "0x6FD083FFCF8D1155"

local TARGET_SCORE = 4.0
local TARGET_BREAKS = 0
local LEVEL_NAMES: { [number]: string } = {
	[7] = "Professional",
	[5] = "Hardened",
	[4] = "Violent",
	[2] = "Psycho",
}

local function log(msg: string)
	vise.log("freedom_control: " .. msg)
end

local function call_native(hash: string, sig: string, ...: any): (boolean, any)
	local ok, res = pcall(vise.native.call, hash, sig, ...)
	if not ok then
		return false, nil
	end
	return true, res
end

local function load_bool(key: string, default_val: boolean): (boolean, boolean)
	local ok, v = pcall(vise.storage.get, key)
	if ok and type(v) == "boolean" then
		return v, true
	end
	return default_val, false
end

local function save_bool(key: string, val: boolean)
	pcall(vise.storage.set, key, val)
end

local v_lock, has_lock = load_bool("lock_profile_professional", true)
local v_combat, has_combat = load_bool("free_combat", true)
local v_ess, has_ess = load_bool("kill_essential", true)
local v_allies, has_allies = load_bool("kill_allies", true)
local v_mission, has_mission = load_bool("mission_exception", true)
local v_steal, has_steal = load_bool("steal_any_car", false)
local v_karma, has_karma = load_bool("free_karma", false)

local state = {
	lock_profile_professional = v_lock,
	free_combat = v_combat,
	kill_essential = v_ess,
	kill_allies = v_allies,
	mission_exception = v_mission,
	steal_any_car = v_steal,
	free_karma = v_karma,
}

-- Only seed missing storage keys on startup so offline classic_mode_vise.ini edits aren't clobbered.
if not has_lock then save_bool("lock_profile_professional", state.lock_profile_professional) end
if not has_combat then save_bool("free_combat", state.free_combat) end
if not has_ess then save_bool("kill_essential", state.kill_essential) end
if not has_allies then save_bool("kill_allies", state.kill_allies) end
if not has_mission then save_bool("mission_exception", state.mission_exception) end
if not has_steal then save_bool("steal_any_car", state.steal_any_car) end
if not has_karma then save_bool("free_karma", state.free_karma) end

type CharRec = { name: string, hash: number, last_log: number }
local chars: { CharRec } = {
	{ name = "Jason", hash = vise.joaat("jason"), last_log = -999 },
	{ name = "Lucia", hash = vise.joaat("lucia"), last_log = -999 },
}

local clock = 0
local menu_sync_s = 0
local want_status = false
local online_mode = "story"

-- Live sync events from Pause > Mods & mod_manager_bridge.asi
vise.events.on("vicefix:online_mode", function(p: any)
	if type(p) == "table" and type(p.mode) == "string" then
		online_mode = p.mode
	end
end)

vise.events.on("freedom:sync", function(p: any)
	if type(p) ~= "table" or type(p.key) ~= "string" or type(p.value) ~= "boolean" then return end
	local k, v = p.key, p.value
	local st: any = state
	if st[k] ~= nil then
		st[k] = v
		save_bool(k, v)
		log("Pause > Mods sync: " .. k .. " = " .. tostring(v))
	end
end)

vise.events.on("freedom:show_status", function()
	want_status = true
end)

local ok_gui, GameUI = pcall(function()
	return require("game_ui")
end)

local function notice(title: string, body: string, seconds: number?)
	local dur = seconds or 7
	if ok_gui and type(GameUI) == "table" and type(GameUI.hint) == "function" then
		local ok, id = pcall(GameUI.hint, title, body, dur)
		if ok and type(id) == "number" then
			return
		end
	end
	local gameui = (vise :: any).gameui
	if gameui ~= nil and type(gameui.notice) == "function" then
		pcall(gameui.notice, "tip", "", title .. ": " .. body, nil, dur)
	end
end

local function hold_professional(c: CharRec)
	local ok, s = call_native(GET_SCORE, "u32->f32", c.hash)
	if not ok or type(s) ~= "number" or s ~= s then
		return
	end
	-- Keep Professional (>= 4.0) without pulling higher positive values downward.
	if s < TARGET_SCORE - 0.001 then
		call_native(SET_SCORE, "u32,f32->", c.hash, TARGET_SCORE)
		if s ~= 0 and clock - c.last_log >= 2.0 then
			c.last_log = clock
			log(string.format("%s score %.1f -> held at %.1f (Professional)", c.name, s, TARGET_SCORE))
		end
	end
	local okb, b = call_native(GET_BREAKS, "u32->i32", c.hash)
	if okb and type(b) == "number" and b ~= TARGET_BREAKS then
		call_native(SET_BREAKS, "u32,i32->", c.hash, TARGET_BREAKS)
		log(string.format("%s breaking points %d -> held at 0", c.name, b))
	end
end

local function show_status()
	local parts: { string } = {}
	for _, c in chars do
		local ok, s = call_native(GET_SCORE, "u32->f32", c.hash)
		local okb, b = call_native(GET_BREAKS, "u32->i32", c.hash)
		local okl, l = call_native(GET_LEVEL, "u32->i32", c.hash)
		if ok and type(s) == "number" then
			local tier = if okb and type(b) == "number" and b >= 3
				then "Irredeemable"
				elseif okl and type(l) == "number" and LEVEL_NAMES[l] ~= nil then LEVEL_NAMES[l]
				else "?"
			table.insert(parts, string.format("%s: %s (%.1f)", c.name, tier, s))
		end
	end
	local gameui = (vise :: any).gameui
	local on_mission = false
	if gameui ~= nil and type(gameui.mission_flag) == "function" then
		local okm, mf = pcall(gameui.mission_flag)
		if okm and mf == true then
			on_mission = true
		end
	end
	table.insert(
		parts,
		string.format(
			"Lock:%s Weapons:%s ShootAll:%s (%s)",
			if state.lock_profile_professional then "ON" else "OFF",
			if state.free_combat then "ON" else "OFF",
			if state.kill_essential then "ON" else "OFF",
			if on_mission then "Mission Protected" else "Free Roam"
		)
	)
	local body = table.concat(parts, " | ")
	log(body)
	notice("Freedom & Profile", body, 7)
end

-- Register unified menu inside VISE Menu (F4 or Insert > Extensions & Custom Menus)
local bridge: any = nil
local ok_lib, MenuBridge = pcall(function()
	return require("menu_bridge")
end)
if ok_lib and type(MenuBridge) == "table" then
	local ok_menu, err = pcall(function()
		bridge = MenuBridge.new()
		local page = bridge:add_menu(
			"freedom_control",
			"Freedom & Profile",
			"Lock Criminal Profile to Professional, use weapons anywhere indoors, and shoot anyone outside missions."
		)
		page:add_toggle(
			"lock_profile_professional",
			"Lock Criminal Profile (Professional)",
			"Keeps Jason & Lucia locked at Professional (>= 4.0) with no honor drops. Leaves Relationship untouched.",
			state.lock_profile_professional,
			function(v: boolean)
				state.lock_profile_professional = v
				save_bool("lock_profile_professional", v)
				log("lock_profile_professional = " .. tostring(v))
			end
		)
		page:add_toggle(
			"free_combat",
			"Draw & Use Weapons Anywhere",
			"Allows drawing, aiming and firing any weapon anywhere (indoors, safehouses, clubs, shops, calm zones).",
			state.free_combat,
			function(v: boolean)
				state.free_combat = v
				save_bool("free_combat", v)
				log("free_combat = " .. tostring(v))
			end
		)
		page:add_toggle(
			"shoot_anyone",
			"Shoot Anybody (All NPCs)",
			"Removes invincibility and friendly-fire locks on all NPCs in free roam.",
			state.kill_essential,
			function(v: boolean)
				state.kill_essential = v
				state.kill_allies = v
				save_bool("kill_essential", v)
				save_bool("kill_allies", v)
				log("shoot_anyone = " .. tostring(v))
			end
		)
		page:add_toggle(
			"mission_exception",
			"Protect NPCs During Missions",
			"Automatically pauses Shoot Anybody while a mission is active so missions don't break.",
			state.mission_exception,
			function(v: boolean)
				state.mission_exception = v
				save_bool("mission_exception", v)
				log("mission_exception = " .. tostring(v))
			end
		)
		page:add_toggle(
			"steal_any_car",
			"Steal Any Car (Neighborhood)",
			"Optional: allows breaking into locked/neighborhood cars. Off = vanilla car theft rules.",
			state.steal_any_car,
			function(v: boolean)
				state.steal_any_car = v
				save_bool("steal_any_car", v)
				log("steal_any_car = " .. tostring(v))
			end
		)
		page:add_action(
			"status",
			"Show Live Status",
			"Displays Jason & Lucia's Criminal Profile and active Freedom/Mission state on the HUD.",
			function()
				want_status = true
			end
		)
		bridge:sync(true)
	end)
	if not ok_menu then
		bridge = nil
		log("menu_bridge init failed: " .. tostring(err))
	end
end

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 1 then dt else 1 / 60
	clock += step
	if bridge ~= nil then
		pcall(function()
			bridge:poll()
			menu_sync_s += step
			if bridge:is_dirty() and menu_sync_s >= 0.25 then
				menu_sync_s = 0
				bridge:sync(false)
			end
		end)
	end
	if not vise.native.available() then
		return
	end
	if want_status then
		want_status = false
		show_status()
	end
	if state.lock_profile_professional and online_mode == "story" then
		for _, c in chars do
			hold_professional(c)
		end
	end
end)
