--!strict
-- Vice City Casino — Security, CCTV, Disableable Alarm, Safe/Vault Heist & Armored Truck Route
-- (`scripts/leonida_casino_heist.luau`)
--
-- Mirrors GTA VI's authentic robbery architecture (ZERO teleports, 100% physical world!):
--   * 6 Live Sweeping & Shootable CCTV Cameras (`prop_am_cctv_camera_01a/02a`) with real yaw sweep & sight cone
--   * Security Operations Room (`int = 509953` NW Wing) with CCTV Control Desk, Dual Monitors, Silent Alarm
--     Box & Fuse Box -> disable ALL cameras + silent alarm for 6 minutes via 4-channel signal bypass!
--   * Reinforced Manager's Safe (`$180K-$450K`) -> tactile 3-pin brass combination dial crack!
--   * Armored Casino Cash Vault (`$1.8M-$4.8M`) -> high-security keypad bypass + physical vault door swing +
--     walk-in cash straps/cassettes/gold piles + 75s getaway grace timer + hard 5-star security escalation!
--   * Cashier Cage (`$25K-$95K`) & Casino ATMs (`$14K-$38K`) stealable via natural aiming/intimidation or prompt!
--   * 7 Armed Casino Security & Vault Heavy Guards (body armor + rifles) escalating hard on alarm/combat!
--   * Live Scheduled Armored Truck (`stockade`) Convoy linking Lombank Bayside <-> Fleeca Downtown <->
--     Vice City Casino NW Vault Bay (90s dock unload dwell + interceptable anywhere on route for `$280K-$750K`!)

local UI = require("ui_kit")
local NpcDirector = require("npc_director")
local ViseHelpers = require("vise_helpers")
local Talk = require("leonida_npc_talk")
local G = require("leonida_ui")
local I18n = require("leonida_i18n")
local Cat = require("leonida_casino_catalog")
local State = require("leonida_casino_state")

local ok_gui, GameUI = pcall(function()
	return require("game_ui")
end)

local NO_ENTITY = string.rep("\0", 16)
local WALLET = 0x96F2DE61
local WEAPON_UNARMED = 0xA2719263 -- joaat("WEAPON_UNARMED")
local SCEN_GUARD = 0x240964F6     -- stand_armscrossed

local function ncall(name: string, sig: string, ...: any): any
	local ok, r = pcall(vise.native.call, name, sig, ...)
	return if ok then r else nil
end

local function ncall3(name: string, sig: string, ...: any): (number?, number?, number?)
	local ok, x, y, z = pcall(vise.native.call, name, sig, ...)
	if ok and type(x) == "number" and type(y) == "number" and type(z) == "number" then return x, y, z end
	return nil, nil, nil
end

local function exists(h: any): boolean
	return type(h) == "string" and #h == 16 and h ~= NO_ENTITY and ncall("ENTITY::DOES_ENTITY_EXIST", "h->b", h) == true
end

local function dist2d(x1: number, y1: number, x2: number, y2: number): number
	local dx, dy = x1 - x2, y1 - y2
	return math.sqrt(dx * dx + dy * dy)
end

local function dist3d(x1: number, y1: number, z1: number, x2: number, y2: number, z2: number): number
	local dx, dy, dz = x1 - x2, y1 - y2, z1 - z2
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local function play_snd(name: string)
	if UI.hooks and UI.hooks.sound then pcall(UI.hooks.sound, name) end
end

local function hint(title: string, body: string, sec: number?)
	if ok_gui and type(GameUI) == "table" and type(GameUI.hint) == "function" then
		pcall(GameUI.hint, title, body, sec or 5)
	end
end

local function award_cash(amount: number)
	local a = math.floor(amount)
	if a > 0 then
		ncall("VISE::_ADD_CASH", "u32,i64->i64", WALLET, a)
	end
end

local function local_ground_z(x: number, y: number, ref_z: number): number
	local oz, on = buffer.create(16), buffer.create(16)
	for _, dz in ipairs({ 1.6, 0.8 }) do
		if ncall("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", x, y, ref_z + dz, oz, on) == true then
			local gz = buffer.readf32(oz, 0)
			if gz == gz and math.abs(gz - ref_z) <= 2.2 then return gz end
		end
	end
	return ref_z
end

local function ped_has_weapon_drawn(ped: string): boolean
	local wbuf = buffer.create(8)
	if ncall("WEAPON::GET_CURRENT_PED_WEAPON", "h,buf,i32,b->b", ped, wbuf, 0, false) == true then
		local wh = buffer.readu32(wbuf, 0)
		return wh ~= 0 and wh ~= WEAPON_UNARMED
	end
	return false
end

local function angle_diff_rad(a: number, b: number): number
	local d = (a - b) % (math.pi * 2.0)
	if d > math.pi then d -= math.pi * 2.0 end
	if d < -math.pi then d += math.pi * 2.0 end
	return math.abs(d)
end

-- ============================================================================
-- Security Wing Physical Props, Shootable CCTV Cameras & Vault Door State
-- ============================================================================
type SecPropSpec = {
	tag: string,
	model: string,
	x: number, y: number, z: number, h: number,
	ground_snap: boolean,
	destructible: boolean,
}

type PendingSecProp = {
	req_id: number,
	spec: SecPropSpec,
	age: number,
}

type CameraRt = {
	id: string,
	label: string,
	x: number, y: number, z: number,
	base_h: number,
	cur_h: number,
	range: number,
	fov_rad: number,
	phase: number,
	handle: string?,
	destroyed: boolean,
}

local SEC_PROPS: { SecPropSpec } = {}
local CAMERAS_RT: { CameraRt } = {}

local function build_security_blueprint()
	local P = Cat.MODELS.props
	local S = Cat.SECURITY
	local sr = S.security_room
	local ap = sr.alarm_panel
	local fb = sr.fuse_box
	local sf = S.manager_safe
	local vt = S.vault

	local function add(tag: string, model: string, x: number, y: number, z: number, h: number, gsnap: boolean, destr: boolean?)
		table.insert(SEC_PROPS, {
			tag = tag, model = model, x = x, y = y, z = z, h = h % (math.pi * 2.0),
			ground_snap = gsnap, destructible = (destr == true),
		})
	end

	-- Security Operations Desk, Dual CCTV Monitors, Silent Alarm Panel & Fuse Box (NW Wing)
	add("sec_desk",     P.cctv_control,  sr.x, sr.y, sr.z, sr.h, true, false)
	add("sec_mon_1",    P.cctv_monitor,  sr.x - 0.35, sr.y + 0.10, sr.z + 0.88, sr.h, false, false)
	add("sec_mon_2",    P.cctv_monitor,  sr.x + 0.42, sr.y - 0.12, sr.z + 0.88, sr.h, false, false)
	add("sec_alarm",    P.alarm_silent,  ap.x, ap.y, ap.z + 1.25, ap.h, false, false)
	add("sec_sounder",  P.alarm_sounder, ap.x, ap.y, ap.z + 2.35, ap.h, false, false)
	add("sec_fuse",     P.fuse_box,      fb.x, fb.y, fb.z + 1.20, fb.h, false, false)

	-- Reinforced Manager's Safe + Cash Bundles
	add("mgr_safe",     P.safe_large,    sf.x, sf.y, sf.z, sf.h, true, false)
	add("mgr_cash",     P.cash_strap,    sf.x + 0.55, sf.y - 0.25, sf.z + 0.85, sf.h, false, false)

	-- Armored Casino Cash Vault Keypad, Reinforced Safe & Staged Vault Cash Cart (clean flat paved bay — ZERO planter/dumpster clipping!)
	add("vault_keypad", P.keypad,        vt.keypad_x, vt.keypad_y, vt.keypad_z + 1.28, vt.h, false, false)
	local vfx, vfy = -math.sin(vt.h), math.cos(vt.h)
	local vrx, vry = math.cos(vt.h), math.sin(vt.h)
	add("vault_safe",   P.safe_large,    vt.x, vt.y, vt.z, vt.h, true, false)
	add("vault_cart",   P.cash_cart,     vt.x + vrx * 2.0, vt.y + vry * 2.0, vt.z, vt.h, true, false)
	add("vault_cass_1", P.cash_cassette, vt.x + vrx * 1.75, vt.y + vry * 1.75, vt.z + 0.88, vt.h, false, false)
	add("vault_cass_2", P.cash_cassette, vt.x + vrx * 2.25, vt.y + vry * 2.25, vt.z + 0.88, vt.h, false, false)
	add("vault_duffel", P.duffle_bag,    vt.x - vrx * 1.4, vt.y - vry * 1.4, vt.z, vt.h, true, false)
	add("vault_gold",   P.gold_coin,     vt.x + vrx * 2.0, vt.y + vry * 2.0, vt.z + 0.88, vt.h, false, false)
	add("vault_pile",   P.cash_pile_big, vt.x + vfx * 1.1 - vrx * 0.8, vt.y + vfy * 1.1 - vry * 0.8, vt.z, vt.h, true, false)

	-- 6 Live Sweeping & Shootable CCTV Cameras
	for i, c in ipairs(S.cameras) do
		local m = if (i % 2 == 0) then P.cctv_cam_b else P.cctv_cam_a
		add("cctv_" .. c.id, m, c.x, c.y, c.z, c.heading, false, true)
		table.insert(CAMERAS_RT, {
			id = c.id, label = c.label,
			x = c.x, y = c.y, z = c.z,
			base_h = c.heading, cur_h = c.heading,
			range = c.range, fov_rad = math.rad(c.fov_deg * 0.5),
			phase = i * 1.15, handle = nil, destroyed = false,
		})
	end
end
build_security_blueprint()

-- ============================================================================
-- Runtime Security, Alarm, Guard Squad & Vault Breach State
-- ============================================================================
local sec_streamed = false
local sec_spawned_idx: { [number]: boolean } = {}
local sec_req_age: { [number]: number } = {}
local sec_pending: { PendingSecProp } = {}
local sec_handles: { [string]: string } = {}

local guard_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })
local guard_handles: { [string]: string } = {}
local guards_spawned = false
local guards_hostile = false

local alarm_active = false
local alarm_grace_left = 0.0
local alarm_wanted_applied = false
local alarm_cooldown_reset_t = 0.0
local cctv_alert_meter = 0.0
local cctv_warn_cd = 0.0

local vault_door_open = false
local vault_door_anim = 0.0 -- 0..1 smooth slide/swing open
local vault_loot_ready = false
local active_heist_mini = false

local heist_prompt: any = nil
local heist_prompt_key = ""

local function clear_heist_prompt()
	if heist_prompt ~= nil then
		pcall(function() heist_prompt:remove() end)
		heist_prompt = nil
		heist_prompt_key = ""
	end
end

local function make_guards_hostile(player_ped: string)
	if guards_hostile then return end
	guards_hostile = true
	for _, gped in pairs(guard_handles) do
		if exists(gped) and ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", gped, false) ~= true then
			ncall("TASK::TASK_SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", gped, false)
			ncall("TASK::CLEAR_PED_TASKS", "h->", gped)
			NpcDirector.set_combat_target(gped, player_ped, { combat_flags = 0, threat_response = 16 })
		end
	end
end

local function trigger_casino_alarm(reason: string, star_target: number, player_ped: string?)
	local ped = player_ped or ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not alarm_active then
		alarm_active = true
		alarm_grace_left = 18.0 -- rapid alarm response when tripped loud!
		alarm_wanted_applied = false
		alarm_cooldown_reset_t = 95.0
		-- Invoke GTA VI's native robbery site alarm hook cleanly (guarded)
		pcall(vise.native.call, "SCRIPT::_TRIGGER_ROBBERY_SITE_ALARM", "->")
		pcall(vise.events.emit, "vicefix:casino_alarm_state", { active = true, reason = reason })
		hint("CASINO SECURITY ALARM!", reason .. " — Armed security is converging and VCPD SWAT is inbound!", 7)
		play_snd("back")
	end
	if exists(ped) then
		make_guards_hostile(ped :: string)
		local okw, cur_w = ViseHelpers.get_wanted_level(ped :: string)
		local want = math.max(star_target, if okw then cur_w else 0)
		if want > 0 then
			ViseHelpers.set_wanted_level(ped :: string, want)
			alarm_wanted_applied = true
		end
	end
end

local function start_silent_getaway_grace(reason: string, star_target: number)
	if alarm_active then return end
	alarm_active = true
	alarm_grace_left = Cat.SECURITY.vault.grace_window_sec -- Full 75s GTA VI stealth grace window!
	alarm_wanted_applied = false
	alarm_cooldown_reset_t = 120.0
	pcall(vise.events.emit, "vicefix:casino_alarm_state", { active = true, reason = reason, silent = true, star_target = star_target })
	hint("SILENT BREACH — 75s WINDOW", reason .. " — Alarm bypassed! Clear the Casino before VCPD discovers the vault!", 7)
end

-- ============================================================================
-- Launch Tactile C++ Heist Minigames (Safe-Crack Dial & Security/Vault Bypass)
-- ============================================================================
local function open_heist_minigame(mode: number, target_id: string, title: string)
	if active_heist_mini or G.is_other_ui_active("casino_heist") then return end
	if not G.ui_acquire("casino_heist", "heist") then return end
	clear_heist_prompt()
	active_heist_mini = true
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) then
		ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true)
	end
	pcall(vise.events.emit, "vicefix:casino_open", {
		game = "heist",
		heist_mode = mode,
		heist_target = target_id,
		heist_title = title,
	})
	play_snd("select")
end

-- Handle C++ Heist Minigame Completion (`safe`, `alarm`, `vault`, `atm`)
vise.events.on("vicefix:casino_result", function(res: any)
	if type(res) ~= "table" or res.game ~= "heist" then return end
	active_heist_mini = false
	G.ui_release("casino_heist")

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) then
		ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, false)
	end

	local target = if type(res.heist_target) == "string" then res.heist_target else ""
	local ok = (res.heist_success == true)
	local tripped = (res.heist_alarm == true)

	if target == "alarm" then
		if ok then
			State.disable_security(360.0) -- 6 full minutes of dark cameras & silent alarm!
			cctv_alert_meter = 0.0
			hint("SECURITY NETWORK DISABLED", "All 6 CCTV cameras and the Silent Alarm are offline for 6 minutes!", 7)
			play_snd("select")
		elseif tripped then
			trigger_casino_alarm("Failed Security Terminal bypass!", 4, ped)
		end
	elseif target == "safe" then
		if ok then
			local sf = Cat.SECURITY.manager_safe
			local loot = math.random(sf.loot_min, sf.loot_max)
			award_cash(loot)
			State.record_heist_loot(loot, "safe")
			pcall(vise.events.emit, "vicefix:casino_milestone", { id = 110 })
			hint("REINFORCED SAFE CRACKED!", "Stole " .. State.fmt_money(loot) .. " in unmarked bills from the Manager's Safe!", 7)
			play_snd("select")
			if not State.is_alarm_disabled() then
				trigger_casino_alarm("Manager's Safe tamper sensor tripped!", 4, ped)
			end
		elseif tripped then
			trigger_casino_alarm("Safe tumbler snapped — silent tamper alarm!", 4, ped)
		end
	elseif target == "vault" then
		if ok then
			vault_door_open = true
			vault_loot_ready = true
			hint("ARMORED VAULT BREACHED!", "Vault door is opening — walk inside to grab the cash straps and gold!", 7)
			play_snd("select")
			if State.is_alarm_disabled() then
				start_silent_getaway_grace("Casino Armored Vault breached", 5)
			else
				trigger_casino_alarm("ARMORED VAULT BREACH!", 5, ped)
			end
		elseif tripped then
			trigger_casino_alarm("Armored Vault keypad lockout!", 5, ped)
		end
	elseif target == "atm" then
		if ok then
			local loot = math.random(14000, 38000)
			award_cash(loot)
			State.record_heist_loot(loot, "atm")
			hint("CASINO ATM BREACHED!", "Pulled " .. State.fmt_money(loot) .. " from the cash cassette!", 6)
			play_snd("select")
			if not State.is_alarm_disabled() then
				trigger_casino_alarm("Casino ATM tamper alarm!", 3, ped)
			end
		elseif tripped then
			trigger_casino_alarm("ATM security trace triggered!", 3, ped)
		end
	end
end)

-- Handle Cashier Cage & ATM Robbery Triggers from `leonida_casino.luau`
vise.events.on("vicefix:casino_heist_trigger", function(ev: any)
	if type(ev) ~= "table" then return end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if ev.target == "cage" then
		local cd = State.cooldown_remaining("cage")
		if cd > 0 then
			hint("Cashier Cage", "Drawers are already emptied — restocking in " .. tostring(math.ceil(cd)) .. "s.", 4)
			return
		end
		local cg = Cat.SECURITY.cashier_cage
		local loot = math.random(cg.loot_min, cg.loot_max)
		award_cash(loot)
		State.record_heist_loot(loot, "cage")
		hint("CASHIER CAGE ROBBED!", "Grabbed " .. State.fmt_money(loot) .. " from the Casino Cashier drawers!", 6)
		play_snd("select")
		if not State.is_alarm_disabled() then
			trigger_casino_alarm("Cashier hit the under-counter panic button!", 4, ped)
		end
	elseif ev.target == "atm" then
		local cd = State.cooldown_remaining("atm")
		if cd > 0 then
			hint("Casino ATM", "ATM cassette already emptied — refilling in " .. tostring(math.ceil(cd)) .. "s.", 4)
			return
		end
		open_heist_minigame(1, "atm", "CASINO ATM SECURITY BYPASS")
	end
end)

-- ============================================================================
-- Scheduled Armored Truck (`stockade`) Vault Convoy Route!
-- Loops live between Vice City Casino NW Vault Bay <-> Lombank Bayside <-> Fleeca Downtown!
-- ============================================================================
local ROUTE = Cat.SECURITY.armored_truck_route
local truck_veh: string? = nil
local truck_req_id: number = 0
local truck_driver: string? = nil
local truck_escorts: { string } = {}
local truck_blip: any = nil
local truck_stop_idx = 1 -- 1 = Vice City Casino Vault Bay
local truck_dwell_t = 0.0
local truck_state = "docked" -- "docked" | "driving" | "ambushed" | "looted"
local truck_drive_reissue_t = 0.0
local truck_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })
local truck_spawned_once = false

local function remove_truck_blip()
	if truck_blip ~= nil then
		pcall(vise.native.call, "MAP::REMOVE_BLIP", "i32->", truck_blip)
		truck_blip = nil
	end
end

local function despawn_armored_truck()
	remove_truck_blip()
	if truck_req_id > 0 then
		ncall("VISE::_CREATE_RELEASE", "u32->b", truck_req_id)
		ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", Cat.MODELS.vehicles.armored_truck)
		truck_req_id = 0
	end
	if exists(truck_veh) then
		ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", truck_veh)
	end
	truck_veh = nil
	truck_driver = nil
	table.clear(truck_escorts)
	pcall(function() truck_cast:cleanup() end)
end

local function make_truck_crew_hostile(player_ped: string)
	if truck_state == "ambushed" then return end
	truck_state = "ambushed"
	for _, ep in ipairs(truck_escorts) do
		if exists(ep) and ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", ep, false) ~= true then
			ncall("TASK::TASK_SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ep, false)
			ncall("TASK::CLEAR_PED_TASKS", "h->", ep)
			NpcDirector.set_combat_target(ep, player_ped, { combat_flags = 0, threat_response = 16 })
		end
	end
	if exists(truck_driver) and ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", truck_driver, false) ~= true then
		ncall("TASK::TASK_SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", truck_driver, false)
		NpcDirector.set_combat_target(truck_driver :: string, player_ped, { combat_flags = 0, threat_response = 16 })
	end
end

local function spawn_armored_truck_crew(veh: string, stop: any)
	local PEDS = Cat.MODELS.peds
	-- Driver seated in driver's seat (-1)
	truck_cast:spawn_async({
		model = PEDS.truck_driver, x = stop.x, y = stop.y, z = stop.z + 1.0, heading = stop.h,
		snap_ground = false, invincible = false, block_non_temp_events = true,
		mission_entity = true, behavior = "none", tag = "casino_truck_drv",
		loadout = NpcDirector.LOADOUTS.POLICE_OFFICER,
	}, function(ped)
		if ped ~= nil and exists(ped) and exists(veh) then
			truck_driver = ped
			ncall("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, veh, -1)
			ncall("PED::_FORCE_SET_PED_ARMOUR_ON_BODY_PART", "h,f32,i32,b->", ped, 100.0, 0, true)
			ncall("PED::SET_PED_ACCURACY", "h,i32->", ped, 75)
		end
	end)

	-- 2 Heavily Armored SWAT Cash Escorts (stand beside rear doors while docked, ride in back when moving!)
	local fx, fy = -math.sin(stop.h), math.cos(stop.h)
	local rx, ry = math.cos(stop.h), math.sin(stop.h)
	for i, side in ipairs({ -1.7, 1.7 }) do
		local gx = stop.x - fx * 4.4 + rx * side
		local gy = stop.y - fy * 4.4 + ry * side
		truck_cast:spawn_async({
			model = PEDS.truck_swat, x = gx, y = gy, z = stop.z, heading = stop.h + math.pi,
			snap_ground = true, invincible = false, block_non_temp_events = true,
			mission_entity = true, behavior = "none", tag = "casino_truck_swat_" .. tostring(i),
			loadout = NpcDirector.LOADOUTS.POLICE_OFFICER,
		}, function(ped)
			if ped ~= nil and exists(ped) then
				table.insert(truck_escorts, ped)
				ncall("PED::_FORCE_SET_PED_ARMOUR_ON_BODY_PART", "h,f32,i32,b->", ped, 100.0, 0, true)
				ncall("PED::SET_PED_ACCURACY", "h,i32->", ped, 84)
				Talk.setup_living_npc(ped, SCEN_GUARD, stop.h + math.pi)
			end
		end)
	end
end

local function tick_armored_truck(dt: number, player_ped: string, px: number, py: number)
	truck_cast:tick(dt)
	local bay = ROUTE.stops[1]
	local d_bay = dist2d(px, py, bay.x, bay.y)

	-- Stream the Stockade Armored Convoy into the world whenever player is near the Casino NW Vault Bay!
	if not exists(truck_veh) then
		if truck_req_id > 0 then
			local ok, st, vh = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", truck_req_id)
			if ok and st == 2 and exists(vh) then
				local vs = vh :: string
				ncall("VISE::_CREATE_RELEASE", "u32->b", truck_req_id)
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", Cat.MODELS.vehicles.armored_truck)
				truck_req_id = 0
				truck_veh = vs
				truck_stop_idx = 1
				truck_dwell_t = ROUTE.dock_dwell_seconds
				truck_state = "docked"
				truck_spawned_once = true
				ncall("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", vs, false, 0, false)
				ncall("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", vs, true, true, false)
				ncall("VEHICLE::SET_VEHICLE_LIGHTS", "h,i32->", vs, 2)
				spawn_armored_truck_crew(vs, bay)
			elseif ok and (st == 0 or st == 3) then
				ncall("VISE::_CREATE_RELEASE", "u32->b", truck_req_id)
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", Cat.MODELS.vehicles.armored_truck)
				truck_req_id = 0
			end
			return
		end

		if d_bay < 175.0 and State.cooldown_remaining("truck") <= 0.0 then
			local m = Cat.MODELS.vehicles.armored_truck
			if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", m) == true then
				local req = ncall("VISE::_CREATE_VEHICLE_TRACKED", "u64,v3,f32->u32", m, bay.x, bay.y, bay.z, bay.h)
				if type(req) == "number" and req > 0 then
					truck_req_id = req
				end
			else
				ncall("STREAMING::REQUEST_MODEL", "u64->", m)
			end
		end
		return
	end

	local tv = truck_veh :: string
	local tx, ty, tz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", tv, true)
	if not (tx and ty and tz) then return end
	local d_player = dist2d(px, py, tx, ty)

	-- Despawn cleanly if player goes very far away (> 420m) so entity pool stays spotless
	if d_player > 420.0 and d_bay > 260.0 then
		despawn_armored_truck()
		return
	end

	-- React if player shoots at the armored truck or escorts!
	if truck_state ~= "ambushed" and truck_state ~= "looted" then
		if ncall("PED::IS_PED_SHOOTING", "h->b", player_ped) == true and d_player < 32.0 then
			make_truck_crew_hostile(player_ped)
			trigger_casino_alarm("Armored Cash Convoy under attack!", 4, player_ped)
		end
	end

	-- Convoy route state machine: Docked 90s at Vault Bay -> Drives Casino Blvd -> Lombank -> Fleeca -> Back!
	if truck_state == "docked" then
		truck_dwell_t -= dt
		if truck_dwell_t <= 0.0 then
			-- Board escorts into rear seats (1, 2) and depart on the bank loop!
			for i, ep in ipairs(truck_escorts) do
				if exists(ep) and ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", ep, false) ~= true then
					ncall("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ep, tv, i)
				end
			end
			truck_stop_idx = (truck_stop_idx % #ROUTE.stops) + 1
			truck_state = "driving"
			truck_drive_reissue_t = 0.0
		end
	elseif truck_state == "driving" then
		local dst = ROUTE.stops[truck_stop_idx]
		local d_dst = dist2d(tx, ty, dst.x, dst.y)
		if d_dst < 14.0 then
			if truck_stop_idx == 1 then
				-- Arrived back at Vice City Casino Vault Bay -> 90s unload dwell!
				truck_state = "docked"
				truck_dwell_t = ROUTE.dock_dwell_seconds
			else
				truck_stop_idx = (truck_stop_idx % #ROUTE.stops) + 1
			end
		else
			truck_drive_reissue_t -= dt
			if truck_drive_reissue_t <= 0.0 and exists(truck_driver) then
				truck_drive_reissue_t = 3.0
				ViseHelpers.drive_vehicle_to_coord(tv, dst.x, dst.y, dst.z, 15.0)
			end
		end
	end
end

-- ============================================================================
-- Security Prop & Guard Squad Streaming + Live Sweeping CCTV Detection
-- ============================================================================
local function spawn_casino_guards()
	if guards_spawned then return end
	guards_spawned = true
	for _, gp in ipairs(Cat.SECURITY.guard_posts) do
		guard_cast:spawn_async({
			model = gp.model, x = gp.x, y = gp.y, z = gp.z + 0.05, heading = gp.h,
			snap_ground = false, invincible = false, block_non_temp_events = true,
			mission_entity = true, behavior = "none", tag = "casino_" .. gp.id,
			loadout = NpcDirector.LOADOUTS.POLICE_OFFICER,
		}, function(ped)
			if ped ~= nil and exists(ped) then
				guard_handles[gp.id] = ped
				ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, gp.x, gp.y, gp.z + 1.0, false, false, false, 0)
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, gp.h)
				local armor = if gp.role == "vault_heavy" then 100.0 elseif gp.role == "vip_guard" then 80.0 else 50.0
				ncall("PED::_FORCE_SET_PED_ARMOUR_ON_BODY_PART", "h,f32,i32,b->", ped, armor, 0, true)
				ncall("PED::SET_PED_ACCURACY", "h,i32->", ped, if gp.role == "vault_heavy" then 85 else 72)
				Talk.setup_living_npc(ped, SCEN_GUARD, gp.h)
			end
		end)
	end
end

local function tick_security_props(dt: number)
	for i = #sec_pending, 1, -1 do
		local job = sec_pending[i]
		job.age += dt
		local ok, st, h = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", job.req_id)
		if ok and st == 2 and exists(h) then
			local os = h :: string
			ncall("VISE::_CREATE_RELEASE", "u32->b", job.req_id)
			ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", job.spec.model)
			if sec_streamed then
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", os, job.spec.h)
				if job.spec.ground_snap then
					ncall("OBJECT::PLACE_OBJECT_ON_GROUND_PROPERLY", "h,b,b->b", os, false, false)
				end
				ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", os, true)
				ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", os, not job.spec.destructible)
				sec_handles[job.spec.tag] = os
				-- Link live CCTV handle!
				if string.sub(job.spec.tag, 1, 5) == "cctv_" then
					local cid = string.sub(job.spec.tag, 6)
					for _, cam in ipairs(CAMERAS_RT) do
						if cam.id == cid then cam.handle = os; break end
					end
				end
			else
				ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", os)
			end
			table.remove(sec_pending, i)
		elseif (ok and (st == 0 or st == 3)) or job.age > 6.0 then
			ncall("VISE::_CREATE_RELEASE", "u32->b", job.req_id)
			ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", job.spec.model)
			table.remove(sec_pending, i)
		end
	end

	if sec_streamed and #sec_pending < 8 then
		local spawned_now = 0
		for idx, sp in ipairs(SEC_PROPS) do
			if not sec_spawned_idx[idx] then
				if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", sp.model) == true then
					if #sec_pending < 8 and spawned_now < 6 then
						local pz = if sp.ground_snap then local_ground_z(sp.x, sp.y, sp.z) else sp.z
						local req = ncall("VISE::_CREATE_OBJECT_TRACKED", "u64,v3,b->u32", sp.model, sp.x, sp.y, pz, false)
						sec_spawned_idx[idx] = true
						if type(req) == "number" and req > 0 then
							table.insert(sec_pending, { req_id = req, spec = sp, age = 0.0 })
							spawned_now += 1
						end
					end
				else
					local age = (sec_req_age[idx] or 0.0) + dt
					sec_req_age[idx] = age
					if age <= 0.1 then
						ncall("STREAMING::REQUEST_MODEL", "u64->", sp.model)
					elseif age > 3.5 then
						sec_spawned_idx[idx] = true
					end
				end
			end
		end
	end

	-- Smoothly swing/slide the heavy Armored Vault Door open once breached!
	if vault_door_open and vault_door_anim < 1.0 then
		local vdh = sec_handles["vault_door"]
		if exists(vdh) then
			vault_door_anim = math.min(1.0, vault_door_anim + dt * 0.45)
			local vt = Cat.SECURITY.vault
			ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", vdh, (vt.h + vault_door_anim * 1.75) % (math.pi * 2.0))
		end
	end
end

local function tick_cctv_and_alarm(dt: number, player_ped: string, px: number, py: number, pz: number)
	local cams_offline = State.is_cameras_disabled()
	local armed = ped_has_weapon_drawn(player_ped)
	local aiming = armed and (ncall("PLAYER::IS_PLAYER_FREE_AIMING", "i32->b", 0) == true)
	local shooting = ncall("PED::IS_PED_SHOOTING", "h->b", player_ped) == true
	local d_vault = dist2d(px, py, Cat.SECURITY.vault.x, Cat.SECURITY.vault.y)
	local trespassing_vault = (d_vault < 6.0 and math.abs(pz - Cat.SECURITY.vault.z) < 2.0)

	-- Natural gunfire inside the Casino trips the alarm & brings armed guards immediately!
	if shooting and dist2d(px, py, Cat.ANCHOR.ox, Cat.ANCHOR.oy) < 75.0 then
		if not State.is_alarm_disabled() then
			trigger_casino_alarm("Gunfire inside Vice City Casino!", 4, player_ped)
		else
			make_guards_hostile(player_ped)
		end
	end

	-- Natural aim-to-rob Cashier Cage (matching GTA VI's real store robberies!)
	local cg = Cat.SECURITY.cashier_cage
	if aiming and dist3d(px, py, pz, cg.x, cg.y, cg.z) < 4.5 and State.cooldown_remaining("cage") <= 0.0 then
		pcall(vise.events.emit, "vicefix:casino_heist_trigger", { target = "cage" })
	end

	-- Update all 6 sweeping CCTV cameras + shootable lens damage check!
	local spotted_now = false
	for _, cam in ipairs(CAMERAS_RT) do
		if not cam.destroyed and cam.handle ~= nil and exists(cam.handle) then
			-- Check if player shot out this camera lens!
			local dmg = ncall("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ANY_PED", "h->b", cam.handle) == true
			local hp = ncall("ENTITY::GET_ENTITY_HEALTH", "h->i32", cam.handle)
			if dmg or (type(hp) == "number" and hp < 950) then
				cam.destroyed = true
				ncall("ENTITY::CLEAR_ENTITY_LAST_WEAPON_DAMAGE", "h->", cam.handle)
				hint("CCTV CAMERA DESTROYED", cam.label .. " camera knocked offline!", 4)
				play_snd("select")
			elseif not cams_offline then
				cam.phase += dt * 0.65
				cam.cur_h = (cam.base_h + math.sin(cam.phase) * 0.66) % (math.pi * 2.0)
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", cam.handle, cam.cur_h)

				-- Sight-cone check: public cameras flag active aiming/robbery; Vault camera flags armed trespass!
				local suspicious = if cam.id == "cam_vault" then (trespassing_vault and armed) or aiming else aiming
				if suspicious and not alarm_active then
					local dc = dist2d(px, py, cam.x, cam.y)
					if dc <= cam.range and math.abs(pz - (cam.z - 2.8)) < 3.5 then
						local ang_to_p = math.atan2(-(px - cam.x), py - cam.y) % (math.pi * 2.0)
						if angle_diff_rad(cam.cur_h, ang_to_p) <= cam.fov_rad then
							spotted_now = true
						end
					end
				end
			end
		end
	end

	if spotted_now then
		cctv_alert_meter += dt
		cctv_warn_cd -= dt
		if cctv_warn_cd <= 0.0 then
			cctv_warn_cd = 2.0
			hint("CCTV SPOTTING YOU!", "Holster weapon, shoot the camera lens, or disable Security in the NW Office!", 2)
		end
		if cctv_alert_meter >= 3.5 then
			cctv_alert_meter = 0.0
			trigger_casino_alarm("Spotted by Casino CCTV!", 4, player_ped)
		end
	else
		cctv_alert_meter = math.max(0.0, cctv_alert_meter - dt * 1.2)
	end

	-- Active alarm / 75s silent grace countdown & reset once heat clears
	if alarm_active then
		if not alarm_wanted_applied then
			alarm_grace_left -= dt
			if alarm_grace_left <= 0.0 then
				alarm_wanted_applied = true
				ViseHelpers.set_wanted_level(player_ped, 5)
				hint("VCPD SWAT DISPATCHED!", "Casino Vault breach discovered — 5-Star response active!", 6)
			end
		else
			local okw, cur_w = ViseHelpers.get_wanted_level(player_ped)
			if okw and cur_w == 0 then
				alarm_cooldown_reset_t -= dt
				if alarm_cooldown_reset_t <= 0.0 then
					alarm_active = false
					guards_hostile = false
					pcall(vise.events.emit, "vicefix:casino_alarm_state", { active = false })
				end
			end
		end
	end
end

local function update_heist_prompts(player_ped: string, px: number, py: number, pz: number)
	if active_heist_mini or G.is_other_ui_active("casino_heist") then
		clear_heist_prompt()
		return
	end

	local best_key = ""
	local best_text = ""
	local best_d = 2.6
	local best_x, best_y, best_z = 0.0, 0.0, 0.0
	local best_fn: (() -> ())? = nil

	local S = Cat.SECURITY
	-- 1. Security & Alarm Terminal / Fuse Box (disable CCTV + Silent Alarm!)
	local ds = dist3d(px, py, pz, S.security_room.x, S.security_room.y, S.security_room.z)
	if ds < 2.25 and ds < best_d then
		best_d = ds
		best_key = "heist_sec_term"
		best_text = if State.is_alarm_disabled() then "Security & Alarm Offline" else I18n.t("casino_security")
		best_x, best_y, best_z = S.security_room.x, S.security_room.y, S.security_room.z + 1.15
		best_fn = function()
			if State.is_alarm_disabled() then
				hint("Security Terminal", "CCTV & Silent Alarm are already disabled!", 4)
			else
				open_heist_minigame(1, "alarm", "CASINO SECURITY & ALARM OVERRIDE")
			end
		end
	end

	-- 2. Reinforced Manager's Safe ($180K-$450K)
	local sf = S.manager_safe
	local dsf = dist3d(px, py, pz, sf.x, sf.y, sf.z)
	if dsf < 2.2 and dsf < best_d and State.cooldown_remaining("safe") <= 0.0 then
		best_d = dsf
		best_key = "heist_mgr_safe"
		best_text = I18n.t("casino_safe")
		best_x, best_y, best_z = sf.x, sf.y, sf.z + 1.05
		best_fn = function()
			open_heist_minigame(0, "safe", "REINFORCED MANAGER'S SAFE")
		end
	end

	-- 3. Armored Casino Cash Vault Keypad OR Walk-In Loot Grab ($1.8M-$4.8M)!
	local vt = S.vault
	if not vault_door_open and State.cooldown_remaining("vault") <= 0.0 then
		local dk = dist3d(px, py, pz, vt.keypad_x, vt.keypad_y, vt.keypad_z)
		if dk < 2.2 and dk < best_d then
			best_d = dk
			best_key = "heist_vault_keypad"
			best_text = I18n.t("casino_vault")
			best_x, best_y, best_z = vt.keypad_x, vt.keypad_y, vt.keypad_z + 1.25
			best_fn = function()
				open_heist_minigame(1, "vault", "ARMORED CASINO VAULT BYPASS")
			end
		end
	elseif vault_loot_ready then
		local vfx, vfy = -math.sin(vt.h), math.cos(vt.h)
		local lx, ly, lz = vt.x + vfx * 1.5, vt.y + vfy * 1.5, vt.z
		local dl = dist3d(px, py, pz, lx, ly, lz)
		if dl < 2.6 and dl < best_d then
			best_d = dl
			best_key = "heist_vault_loot"
			best_text = "Grab Vault Cash & Gold ($1.8M–$4.8M)"
			best_x, best_y, best_z = lx, ly, lz + 1.05
			best_fn = function()
				vault_loot_ready = false
				local loot = math.random(vt.loot_min, vt.loot_max)
				award_cash(loot)
				State.record_heist_loot(loot, "vault")
				pcall(vise.events.emit, "vicefix:casino_milestone", { id = 110 })
				hint("BREAKING THE BANK!", "Cleared " .. State.fmt_money(loot) .. " in cash straps & gold from the Vice City Casino Vault!", 8)
				play_snd("select")
			end
		end
	end

	-- 4. Armored Cash Truck (`stockade`) Rear Door Breach ($280K-$750K)!
	if exists(truck_veh) and truck_state ~= "looted" and State.cooldown_remaining("truck") <= 0.0 then
		local tv = truck_veh :: string
		local tx, ty, tz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", tv, true)
		local th = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", tv)
		if tx and ty and tz and type(th) == "number" then
			local tfx, tfy = -math.sin(th), math.cos(th)
			local rx, ry = tx - tfx * 3.8, ty - tfy * 3.8
			local dt_rear = dist3d(px, py, pz, rx, ry, tz)
			if dt_rear < 3.0 and dt_rear < best_d then
				best_d = dt_rear
				best_key = "heist_armored_truck"
				best_text = I18n.t("casino_truck")
				best_x, best_y, best_z = rx, ry, tz + 1.15
				best_fn = function()
					truck_state = "looted"
					ncall("VEHICLE::SET_VEHICLE_DOOR_OPEN", "h,i32,b,b->", tv, 2, false, false)
					ncall("VEHICLE::SET_VEHICLE_DOOR_OPEN", "h,i32,b,b->", tv, 3, false, false)
					local loot = math.random(ROUTE.loot_min, ROUTE.loot_max)
					award_cash(loot)
					State.record_heist_loot(loot, "truck")
					pcall(vise.events.emit, "vicefix:casino_milestone", { id = 110 })
					make_truck_crew_hostile(player_ped)
					ViseHelpers.set_wanted_level(player_ped, 4)
					hint("ARMORED TRUCK ROBBED!", "Grabbed " .. State.fmt_money(loot) .. " in bank cash cassettes from the Stockade!", 7)
					play_snd("select")
				end
			end
		end
	end

	if best_fn ~= nil then
		if heist_prompt_key ~= best_key or (heist_prompt ~= nil and not heist_prompt:exists()) then
			clear_heist_prompt()
			if ok_gui and type(GameUI) == "table" and type(GameUI.prompt) == "function" then
				local okp, ph = pcall(GameUI.prompt, {
					text = best_text,
					at = { x = best_x, y = best_y, z = best_z },
					on_press = best_fn,
				})
				if okp and ph ~= nil then
					heist_prompt = ph
					heist_prompt_key = best_key
				end
			end
		end
	else
		clear_heist_prompt()
	end
end

local function despawn_security_wing()
	sec_streamed = false
	table.clear(sec_spawned_idx)
	table.clear(sec_req_age)
	guards_spawned = false
	guards_hostile = false
	clear_heist_prompt()
	for _, j in ipairs(sec_pending) do
		ncall("VISE::_CREATE_RELEASE", "u32->b", j.req_id)
		ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.spec.model)
	end
	table.clear(sec_pending)
	for _, h in pairs(sec_handles) do
		if exists(h) then ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", h) end
	end
	table.clear(sec_handles)
	for _, cam in ipairs(CAMERAS_RT) do cam.handle = nil end
	table.clear(guard_handles)
	pcall(function() guard_cast:cleanup() end)
end

-- ============================================================================
-- Main Tick Loop
-- ============================================================================
local prompt_t = 0.0

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	if not vise.native.available() then return end

	State.tick_clock(step)
	I18n.refresh(step)
	if ok_gui and type(GameUI) == "table" and type(GameUI.update) == "function" then
		pcall(GameUI.update)
	end
	guard_cast:tick(step)

	if active_heist_mini then
		G.ui_heartbeat("casino_heist")
		return
	end

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	if not (px and py and pz) then return end

	local d_center = dist2d(px, py, Cat.ANCHOR.ox, Cat.ANCHOR.oy)
	if d_center <= Cat.ANCHOR.STREAM_RADIUS then
		if not sec_streamed then
			sec_streamed = true
			table.clear(sec_spawned_idx)
			table.clear(sec_req_age)
			spawn_casino_guards()
		end
		tick_security_props(step)
		tick_cctv_and_alarm(step, ped :: string, px, py, pz)
	elseif d_center > Cat.ANCHOR.DESPAWN_RADIUS and sec_streamed then
		despawn_security_wing()
	end

	-- Tick the live scheduled Armored Cash Convoy (`stockade`)!
	tick_armored_truck(step, ped :: string, px, py)

	prompt_t -= step
	if prompt_t <= 0.0 then
		prompt_t = 0.16
		local in_veh = ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) == true
		if not in_veh then
			update_heist_prompts(ped :: string, px, py, pz)
		else
			clear_heist_prompt()
		end
	end
end)

vise.on_unload(function(reason: string)
	if reason == "shutdown" then return end
	pcall(despawn_security_wing)
	pcall(despawn_armored_truck)
	G.ui_release("casino_heist")
end)

vise.log("leonida_casino_heist: loaded (6 Sweeping CCTV Cameras, Disableable Alarm, Manager Safe, Armored Vault & Scheduled Stockade Route)")
