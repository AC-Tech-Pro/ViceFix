--!strict
-- Vice City Casino — 100% Native GTA VI Bank-Grade Security, Violent Armed Guards,
-- Sweeping/Shootable CCTV, Manager Safe, Armored Steel Vault & Armored Truck Convoy
-- (`scripts/leonida_casino_heist.luau`)
--
-- Official GTA VI Native Robbery Architecture — ZERO Invented UI / ZERO Synthetic Toasts!
--   * ZERO custom banners or HUD popups telling the player "CCTV is filming", "Working...",
--     "Alarm Active", or "Loot Grabbed" — uses ONLY GTA VI's real native world systems:
--       - Real native bank safety rules: drawing/showing ANY weapon inside the Casino,
--         aiming at staff, firing a shot, trespassing into Back-of-House in front of guards,
--         or robbing any target IMMEDIATELY makes armed Casino Security & Vault Heavy Guards
--         violently engage with deadly force (NEVER cowering or fleeing!).
--       - Real physical Cashier Cage holdup (aim a weapon at the tellers OR interact at the
--         window via `LT` Focus -> tellers raise hands, cash bundles drop onto the counter!).
--       - Real sweeping & shootable CCTV cameras (`prop_am_cctv_camera_01a/02a`) that silently
--         trip `SCRIPT::_TRIGGER_ROBBERY_SITE_ALARM` + native VCPD wanted stars unless shot
--         out or cut at the physical Security Ops Fuse Box (`prop_am_fuse_box_01a`).
--       - Real reinforced Manager Safe (`prop_am_rob_safe_reinforced_large_01a` +
--         `SCRIPT::_SET_ROBBERY_SAFE_STATE`), bespoke hinged 3D Armored Steel Vault Door
--         (`vf_cas_vault_door` physically swinging 105 deg!), native lootable cash bundles
--         (`ENTITY::_REGISTER_LOOTABLE_ENTITY`, `ENTITY::_SET_LOOT_CASH_AMOUNT`,
--         `TASK::_STUFF_ROBBERY_ITEM_FROM_OBJECT`), and Scheduled Armored Truck (`stockade`)
--         convoy route with violent SWAT escorts!

local UI = require("ui_kit")
local NpcDirector = require("npc_director")
local ViseHelpers = require("vise_helpers")
local Talk = require("leonida_npc_talk")
local Focus = require("leonida_npc_focus")
local Cat = require("leonida_casino_catalog")
local State = require("leonida_casino_state")

local NO_ENTITY = string.rep("\0", 16)
local WALLET = 0x96F2DE61
local SCEN_GUARD = 0x240964F6  -- stand_armscrossed
local SCEN_TAMPER = 0xEA981D61 -- stand_atm / panel tamper work!
local CASINO_SEC_REL = vise.joaat("REL_VICE_CASINO_SEC")
local COP_REL = vise.joaat("COP")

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

local function play_snd(name: string)
	if UI.hooks and UI.hooks.sound then pcall(UI.hooks.sound, name) end
end

local function award_cash(amount: number)
	local a = math.floor(amount)
	if a > 0 then
		-- Native GTA VI WALLET deposit triggers the game's own top-right `+$` cash display!
		ncall("VISE::_ADD_CASH", "u32,i64->i64", WALLET, a)
	end
end

local function ped_has_weapon_drawn(ped: string): boolean
	-- Binary-verified 1.0.2.1: checks actual drawn weapon entity (identical to C++ FocusCoordinator!)
	local went = ncall("WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX", "h,i32->h", ped, 0)
	return exists(went)
end

local function angle_diff_rad(a: number, b: number): number
	local d = (a - b) % (math.pi * 2.0)
	if d > math.pi then d -= math.pi * 2.0 end
	if d < -math.pi then d += math.pi * 2.0 end
	return math.abs(d)
end

-- Configure any Casino Security / Vault Heavy / Armored Truck SWAT ped to behave
-- identically to GTA VI's fearless lethal bank security (NEVER cowering or fleeing!).
local sec_rel_initialized = false

local function ensure_security_rel_group(player_ped: string?, hostile: boolean)
	if not sec_rel_initialized then
		local out_buf = buffer.create(8)
		ncall("PED::ADD_RELATIONSHIP_GROUP", "u32,buf->b", CASINO_SEC_REL, out_buf)
		ncall("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", 0, CASINO_SEC_REL, CASINO_SEC_REL)
		ncall("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", 0, CASINO_SEC_REL, COP_REL)
		ncall("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", 0, COP_REL, CASINO_SEC_REL)
		sec_rel_initialized = true
	end
	if player_ped ~= nil and exists(player_ped) then
		local p_rel = ncall("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", player_ped)
		if type(p_rel) == "number" and p_rel ~= 0 then
			local rel_val = if hostile then 5 else 3 -- 5 = HATE, 3 = NEUTRAL
			ncall("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", rel_val, CASINO_SEC_REL, p_rel)
			ncall("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", rel_val, p_rel, CASINO_SEC_REL)
		end
	end
end

local function configure_lethal_guard(ped: string, armor: number, accuracy: number)
	ensure_security_rel_group(nil, false)
	ncall("PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", ped, CASINO_SEC_REL)
	ncall("PED::_FORCE_SET_PED_ARMOUR_ON_BODY_PART", "h,f32,i32,b->", ped, armor, 0, true)
	ncall("PED::SET_PED_ACCURACY", "h,i32->", ped, accuracy)
	-- Verified GTA VI 1.0.2.1 RAGE9 combat attributes: ALWAYS fight, NEVER cower or flee!
	ncall("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", ped, 7, true)
	ncall("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", ped, 16, true)
	ncall("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", ped, 43, true)
	ncall("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", ped, 8, false)
	ncall("PED::SET_PED_FLEE_ATTRIBUTES", "h,i32,b->", ped, 0, false)
	ncall("PED::SET_PED_COMBAT_ABILITY", "h,i32->", ped, 2)
	ncall("PED::SET_PED_COMBAT_MOVEMENT", "h,i32->", ped, 2)
	ncall("PED::SET_PED_COMBAT_RANGE", "h,i32->", ped, 2)
	ncall("PED::SET_PED_ALERTNESS", "h,i32->", ped, 3)
end

local function engage_guard_violently(gped: string, player_ped: string)
	if not (exists(gped) and exists(player_ped)) then return end
	if ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", gped, false) == true then return end
	ncall("TASK::TASK_SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", gped, false)
	ncall("PED::SET_PED_FLEE_ATTRIBUTES", "h,i32,b->", gped, 0, false)
	ncall("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", gped, 7, true)
	ncall("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", gped, 16, true)
	ncall("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", gped, 43, true)
	ncall("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", gped, 8, false)
	ncall("TASK::CLEAR_PED_TASKS", "h->", gped)
	ncall("PED::SET_PED_KEEP_TASK", "h,b->", gped, true)
	NpcDirector.set_combat_target(gped, player_ped, { combat_flags = 0, threat_response = 16 })
end

-- ============================================================================
-- Enclosed Back-of-House Security, Manager Safe & Armored Steel Vault Blueprint
-- ============================================================================
type SecPropSpec = {
	tag: string,
	model: string,
	x: number, y: number, z: number, h: number,
	destructible: boolean,
}
type PendingSecProp = { idx: number, req_id: number, spec: SecPropSpec, age: number }
type CameraRt = {
	id: string, label: string, x: number, y: number, z: number,
	base_h: number, cur_h: number, range: number, fov_rad: number,
	phase: number, handle: string?, destroyed: boolean,
}

local SEC_PROPS: { SecPropSpec } = {}
local CAMERAS_RT: { CameraRt } = {}

local function add_sec_local(tag: string, model: string, lx: number, ly: number, dz: number, rel_h: number, destr: boolean?)
	local wx, wy, wz, wh = Cat.local_to_world(lx, ly, dz, rel_h)
	table.insert(SEC_PROPS, {
		tag = tag, model = model, x = wx, y = wy, z = wz, h = wh % (math.pi * 2.0),
		destructible = destr == true,
	})
end

local function build_security_blueprint()
	local P = Cat.MODELS.props
	local S = Cat.SECURITY

	-- Room 6A: Back-of-House Security Operations Room
	local sd = S.security_room.desk
	add_sec_local("sec_desk",    P.desk_exec,     sd.lx, sd.ly, 0.0, sd.rel_h, false)
	add_sec_local("sec_ctrl",    P.cctv_control,  sd.lx - 0.55, sd.ly, 0.78, sd.rel_h, false)
	add_sec_local("sec_mon_1",   P.cctv_monitor,  sd.lx + 0.10, sd.ly, 0.78, sd.rel_h, false)
	add_sec_local("sec_mon_2",   P.cctv_monitor,  sd.lx + 0.65, sd.ly, 0.78, sd.rel_h, false)
	add_sec_local("sec_alarm",   P.alarm_silent,  S.security_room.alarm_box.lx, S.security_room.alarm_box.ly, 1.35, 0.0, false)
	add_sec_local("sec_sounder", P.alarm_sounder, S.security_room.alarm_box.lx, S.security_room.alarm_box.ly, 2.35, 0.0, false)
	add_sec_local("sec_fuse",    P.fuse_box,      S.security_room.fuse_box.lx,  S.security_room.fuse_box.ly,  1.25, 0.0, false)

	-- Room 6B: Manager's Executive Office & Reinforced Bank Safe (`prop_am_rob_safe_reinforced_large_01a`)
	add_sec_local("mgr_desk",    P.desk_exec,     18.2, -16.8, 0.0, 0.0, false)
	add_sec_local("mgr_safe",    P.safe_large,    S.manager_safe.lx, S.manager_safe.ly, 0.0, S.manager_safe.rel_h, false)
	add_sec_local("mgr_display", P.bank_display,  24.2, -18.6, 0.0, 0.0, false)

	-- Room 6C & 6D: Bespoke Hinged 3D Armored Steel Vault Door (`vf_cas_vault_door`) & Vault Chamber
	local vt = S.vault
	add_sec_local("vault_door",    P.vault_door,    vt.door_lx, vt.door_ly, 0.0, vt.door_rel_h, false)
	add_sec_local("vault_keypad",  P.keypad,        vt.keypad_lx, vt.keypad_ly, 1.30, vt.keypad_rel_h, false)
	add_sec_local("vault_trol_1",  P.vault_trolley, 42.5, -15.6, 0.0, 1.5708, false)
	add_sec_local("vault_trol_2",  P.vault_trolley, 46.8, -14.0, 0.0, 3.14159, false)
	add_sec_local("vault_trol_3",  P.vault_trolley, 46.8, -17.2, 0.0, 0.0, false)
	add_sec_local("vault_pile_bg", P.cash_stack_2,  44.5, -15.6, 0.0, 0.0, false)
	add_sec_local("vault_duffel",  P.duffle_bag,    40.2, -17.6, 0.0, 0.5, false)

	-- 6 Live Sweeping & Shootable Interior CCTV Cameras
	for i, c in ipairs(S.cameras) do
		local wx, wy, wz, wh = Cat.local_to_world(c.lx, c.ly, c.dz, c.rel_h)
		local m = if (i % 2 == 0) then P.cctv_cam_b else P.cctv_cam_a
		table.insert(SEC_PROPS, {
			tag = "cctv_" .. c.id, model = m, x = wx, y = wy, z = wz, h = wh, destructible = true,
		})
		table.insert(CAMERAS_RT, {
			id = c.id, label = c.label, x = wx, y = wy, z = wz,
			base_h = wh, cur_h = wh, range = c.range, fov_rad = math.rad(c.fov_deg * 0.5),
			phase = i * 1.15, handle = nil, destroyed = false,
		})
	end
end
build_security_blueprint()

-- ============================================================================
-- Native GTA VI Physical Lootable Cash Bundles (`ENTITY::_REGISTER_LOOTABLE_ENTITY` + `_STUFF_ROBBERY_ITEM_FROM_OBJECT`)
-- ============================================================================
type LootBundle = {
	id: string,
	label: string,
	category: string,
	model: string,
	x: number, y: number, z: number, h: number,
	amount: number,
	handle: string?,
	req_id: number,
	looted: boolean,
}
local loot_bundles: { [string]: LootBundle } = {}

local function despawn_loot_bundle(lb: LootBundle)
	Focus.unregister("heist_loot_" .. lb.id)
	if lb.req_id > 0 then
		ncall("VISE::_CREATE_RELEASE", "u32->b", lb.req_id)
		ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", lb.model)
		lb.req_id = 0
	end
	if exists(lb.handle) then
		ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", lb.handle)
	end
	lb.handle = nil
end

local function clear_all_loot()
	for _, lb in pairs(loot_bundles) do despawn_loot_bundle(lb) end
	table.clear(loot_bundles)
end

-- Physical In-World Action Progress (Pure physical animation — ZERO popup narrator!)
type PhysicalWork = {
	kind: string,
	duration: number,
	elapsed: number,
	on_done: () -> (),
}
local active_work: PhysicalWork? = nil

local function start_physical_work(kind: string, duration: number, face_x: number, face_y: number, on_done: () -> ())
	if active_work ~= nil then return end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) then
		local px, py = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
		if px and py then
			local fh = math.atan2(-(face_x - px), face_y - py)
			ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, fh)
			ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->",
				ped, SCEN_TAMPER, math.floor(duration * 1000) + 400, true, 0, fh, false)
		end
	end
	active_work = { kind = kind, duration = duration, elapsed = 0.0, on_done = on_done }
	play_snd("select")
end

local function grab_loot_bundle(lb: LootBundle)
	if lb.looted then return end
	lb.looted = true
	Focus.unregister("heist_loot_" .. lb.id)
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) and exists(lb.handle) then
		pcall(vise.native.call, "TASK::_STUFF_ROBBERY_ITEM_FROM_OBJECT", "h,h->", ped, lb.handle)
	end
	award_cash(lb.amount)
	State.record_heist_loot(lb.amount, lb.category)
	play_snd("select")
	if lb.category == "vault" then
		pcall(vise.events.emit, "vicefix:ach_unlock", { id = 110 })
	end
	if exists(lb.handle) then
		ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", lb.handle)
		lb.handle = nil
	end
end

local function spawn_loot_bundle(id: string, label: string, category: string, model: string, x: number, y: number, z: number, h: number, amount: number)
	if loot_bundles[id] ~= nil then despawn_loot_bundle(loot_bundles[id]) end
	local lb: LootBundle = {
		id = id, label = label, category = category, model = model,
		x = x, y = y, z = z, h = h, amount = amount,
		handle = nil, req_id = 0, looted = false,
	}
	loot_bundles[id] = lb
	Focus.register({
		id = "heist_loot_" .. id,
		pos = { x = x, y = y, z = z },
		name = label,
		role = "Cash",
		max_dist = 3.0,
		min_dot = 0.68,
		z_offset = 0.45,
		is_object = true,
		allow_armed = true,
		actions = function()
			if lb.looted then return {} end
			return {
				{ label = "Take " .. label, on_press = function() grab_loot_bundle(lb) end },
			}
		end,
	})
end

local function tick_loot_bundles()
	for _, lb in pairs(loot_bundles) do
		if not lb.looted and not exists(lb.handle) then
			if lb.req_id > 0 then
				local ok, st, h = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", lb.req_id)
				if ok and st == 2 and exists(h) then
					local hs = h :: string
					ncall("VISE::_CREATE_RELEASE", "u32->b", lb.req_id)
					ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", lb.model)
					lb.req_id = 0
					lb.handle = hs
					ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", hs, lb.x, lb.y, lb.z, false, false, false, 0)
					ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", hs, lb.h)
					ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", hs, true)
					pcall(vise.native.call, "ENTITY::_REGISTER_LOOTABLE_ENTITY", "h->", hs)
					pcall(vise.native.call, "ENTITY::_SET_LOOT_CASH_AMOUNT", "h,i32->", hs, lb.amount)
					Focus.prepare_object(hs, 3.0)
				elseif ok and (st == 0 or st == 3) then
					ncall("VISE::_CREATE_RELEASE", "u32->b", lb.req_id)
					lb.req_id = 0
				end
			else
				if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", lb.model) == true then
					local req = ncall("VISE::_CREATE_OBJECT_TRACKED", "u64,v3,b->u32", lb.model, lb.x, lb.y, lb.z, false)
					if type(req) == "number" and req > 0 then lb.req_id = req end
				else
					ncall("STREAMING::REQUEST_MODEL", "u64->", lb.model)
				end
			end
		end
	end
end

-- ============================================================================
-- Runtime Bank-Grade Security, Violent Guard Squad, Alarm & Vault State
-- ============================================================================
local sec_streamed = false
local sec_boot_grace_t = 0.0
local sec_spawned_idx: { [number]: boolean } = {}
local sec_req_cd: { [number]: number } = {}
local sec_pending: { PendingSecProp } = {}
local sec_handles: { [string]: string } = {}
local sec_watchdog_t = 0.0
local sec_focus_registered = false

local guard_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })
local guard_handles: { [string]: string } = {}
local guards_spawned = false
local guards_hostile = false
local combat_enforce_t = 0.0

local alarm_active = false
local alarm_grace_left = 0.0
local alarm_wanted_applied = false
local alarm_cooldown_reset_t = 0.0
local cctv_alert_meter = 0.0
local weapon_sight_meter = 0.0
local cage_holdup_done = false

local vault_door_open = false
local vault_door_anim = 0.0
local safe_cracked = false
local floor_ready = false
local floor_wait_t = 0.0

vise.events.on("vicefix:casino_arch_ready", function()
	floor_ready = true
end)

local function make_guards_hostile(player_ped: string)
	if not exists(player_ped) then return end
	ensure_security_rel_group(player_ped, true)
	if not guards_hostile then
		guards_hostile = true
		combat_enforce_t = 0.0
	end
	for _, gped in pairs(guard_handles) do
		engage_guard_violently(gped, player_ped)
	end
end

local function trigger_casino_alarm(star_target: number, player_ped: string?)
	local ped = player_ped or ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not alarm_active then
		alarm_active = true
		alarm_grace_left = 12.0
		alarm_wanted_applied = false
		alarm_cooldown_reset_t = 95.0
		pcall(vise.native.call, "SCRIPT::_TRIGGER_ROBBERY_SITE_ALARM", "->")
		pcall(vise.events.emit, "vicefix:casino_alarm_state", { active = true })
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

local function trigger_silent_breach_response(star_target: number, player_ped: string?)
	-- Alarm fuse box was cut: delays VCPD police callout window,
	-- BUT nearby armed security & Vault Heavy Guards STILL fight violently on sight!
	local ped = player_ped or ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not alarm_active then
		alarm_active = true
		alarm_grace_left = Cat.SECURITY.vault.grace_window_sec
		alarm_wanted_applied = false
		alarm_cooldown_reset_t = 120.0
		pcall(vise.events.emit, "vicefix:casino_alarm_state", { active = true, silent = true, star_target = star_target })
	end
	if exists(ped) then
		make_guards_hostile(ped :: string)
	end
end

local function trigger_cage_robbery(player_ped: string)
	if cage_holdup_done or State.cooldown_remaining("cage") > 0 then return end
	cage_holdup_done = true
	local P = Cat.MODELS.props
	local S = Cat.SECURITY
	local tot = math.random(S.cashier_cage.loot_min, S.cashier_cage.loot_max)
	local l1x, l1y, l1z, l1h = Cat.local_to_world(4.8, 3.25, 1.14, 0.0)
	local l2x, l2y, l2z, l2h = Cat.local_to_world(6.8, 3.25, 1.14, 0.0)
	spawn_loot_bundle("cage_1", "Cashier Cash Stack", "cage", P.cash_stack_1, l1x, l1y, l1z, l1h, math.floor(tot * 0.5))
	spawn_loot_bundle("cage_2", "Cashier Reserve Strap", "cage", P.cash_stack_2, l2x, l2y, l2z, l2h, math.floor(tot * 0.5))
	if State.is_alarm_disabled() then
		trigger_silent_breach_response(4, player_ped)
	else
		trigger_casino_alarm(4, player_ped)
	end
end

-- ============================================================================
-- Universal `LT` Focus Registration for Physical Heist Targets (Fuse, Safe, Vault!)
-- ============================================================================
local function register_heist_focus()
	if sec_focus_registered then return end
	sec_focus_registered = true
	local S = Cat.SECURITY
	local P = Cat.MODELS.props

	-- 1. Security Ops Fuse Box (`Room 6A`)
	local fbx, fby, fbz = Cat.local_to_world(S.security_room.fuse_box.lx, S.security_room.fuse_box.ly, 0.0, 0.0)
	Focus.register({
		id = "heist_alarm_fuse",
		pos = { x = fbx, y = fby, z = fbz },
		name = "Security Fuse Box",
		role = "Electrical Panel",
		max_dist = 3.4, min_dot = 0.70, z_offset = 1.25,
		is_object = true, allow_armed = true,
		actions = function()
			local off = State.is_alarm_disabled()
			return {
				{
					label = if off then "Security Feed Cut" else "Cut Alarm & Camera Feed",
					enabled = not off and active_work == nil,
					on_press = function()
						start_physical_work("alarm", 3.0, fbx, fby, function()
							State.disable_security(360.0)
							cctv_alert_meter = 0.0
							play_snd("select")
						end)
					end,
				},
			}
		end,
	})

	-- 2. Manager's Executive Office Reinforced Safe (`Room 6B`)
	local sfx, sfy, sfz = Cat.local_to_world(S.manager_safe.lx, S.manager_safe.ly, 0.0, 0.0)
	Focus.register({
		id = "heist_mgr_safe",
		pos = { x = sfx, y = sfy, z = sfz },
		name = "Reinforced Safe",
		role = "Safe",
		max_dist = 3.4, min_dot = 0.72, z_offset = 1.0,
		is_object = true, allow_armed = true,
		actions = function()
			local cd = State.cooldown_remaining("safe")
			return {
				{
					label = if safe_cracked or cd > 0 then "Safe Open" else "Crack Safe",
					enabled = (not safe_cracked) and cd <= 0 and active_work == nil,
					on_press = function()
						start_physical_work("safe", 4.0, sfx, sfy, function()
							safe_cracked = true
							if exists(sec_handles["mgr_safe"]) then
								pcall(vise.native.call, "SCRIPT::_SET_ROBBERY_SAFE_STATE", "h,i32->", sec_handles["mgr_safe"], 2)
							end
							local tot = math.random(S.manager_safe.loot_min, S.manager_safe.loot_max)
							local each = math.floor(tot / 3)
							local stack_ms = { P.cash_stack_1, P.cash_stack_2, P.cash_stack_3 }
							for i = 1, 3 do
								local lx, ly, lz, lh = Cat.local_to_world(S.manager_safe.lx - 0.5 + (i - 1) * 0.45, S.manager_safe.ly + 0.85, 0.05, 0.0)
								spawn_loot_bundle("safe_" .. tostring(i), "Safe Cash", "safe", stack_ms[i], lx, ly, lz, lh, each)
							end
							play_snd("select")
							local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
							if State.is_alarm_disabled() then
								trigger_silent_breach_response(4, ped)
							else
								trigger_casino_alarm(4, ped)
							end
						end)
					end,
				},
			}
		end,
	})

	-- 3. Armored Steel Vault Keypad (`Room 6C` -> Swings Open `vf_cas_vault_door` 105 deg!)
	local kpx, kpy, kpz = Cat.local_to_world(S.vault.keypad_lx, S.vault.keypad_ly, 0.0, 0.0)
	Focus.register({
		id = "heist_vault_keypad",
		pos = { x = kpx, y = kpy, z = kpz },
		name = "Vault Keypad",
		role = "Armored Vault",
		max_dist = 3.5, min_dot = 0.70, z_offset = 1.25,
		is_object = true, allow_armed = true,
		actions = function()
			local cd = State.cooldown_remaining("vault")
			return {
				{
					label = if vault_door_open then "Vault Open" elseif cd > 0 then "Vault Sealed" else "Breach Armored Vault",
					enabled = (not vault_door_open) and cd <= 0 and active_work == nil,
					on_press = function()
						local ped0 = ncall("PLAYER::PLAYER_PED_ID", "->h")
						-- Vault guards stationed right outside the door immediately open fire if still alive!
						if exists(ped0) then make_guards_hostile(ped0 :: string) end
						start_physical_work("vault", 4.8, kpx, kpy, function()
							vault_door_open = true
							local tot = math.random(S.vault.loot_min, S.vault.loot_max)
							local spots = {
								{ "vault_1", "Vault Cash Stack",   P.cash_stack_1,  42.5, -15.6, 0.85, 0.22 },
								{ "vault_2", "Vault Cash Stack",   P.cash_stack_2,  46.8, -14.0, 0.85, 0.20 },
								{ "vault_3", "Vault Cash Stack",   P.cash_stack_3,  46.8, -17.2, 0.85, 0.20 },
								{ "vault_4", "Cash Cassette",      P.cash_cassette, 40.5, -14.2, 0.05, 0.14 },
								{ "vault_5", "Gold Bullion",       P.gold_coin,     49.8, -15.6, 0.05, 0.14 },
								{ "vault_6", "Reserve Cash Bag",   P.cash_strap,    44.5, -15.6, 0.08, 0.10 },
							}
							for _, sp in ipairs(spots) do
								local lx, ly, lz, lh = Cat.local_to_world(sp[4], sp[5], sp[6], 0.0)
								spawn_loot_bundle(sp[1], sp[2], "vault", sp[3], lx, ly, lz, lh, math.floor(tot * sp[7]))
							end
							play_snd("select")
							local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
							if State.is_alarm_disabled() then
								trigger_silent_breach_response(5, ped)
							else
								trigger_casino_alarm(5, ped)
							end
						end)
					end,
				},
			}
		end,
	})
end

-- ============================================================================
-- Cashier Cage & Foyer ATM Native Physical Robbery Triggers (from `leonida_casino.luau`)
-- ============================================================================
vise.events.on("vicefix:casino_heist_trigger", function(ev: any)
	if type(ev) ~= "table" then return end
	local P = Cat.MODELS.props
	local S = Cat.SECURITY
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if ev.target == "cage" then
		if exists(ped) then trigger_cage_robbery(ped :: string) end
	elseif ev.target == "atm" then
		if State.cooldown_remaining("atm") > 0 then return end
		local atm = S.atms[1]
		for _, a in ipairs(S.atms) do
			if a.id == ev.atm_id then atm = a; break end
		end
		local ax, ay, az, ah = Cat.local_to_world(atm.lx, atm.ly + 0.65, 0.05, atm.rel_h)
		if exists(ped) then make_guards_hostile(ped :: string) end
		start_physical_work("atm", 3.0, ax, ay, function()
			local loot = math.random(atm.loot_min, atm.loot_max)
			spawn_loot_bundle("atm_cass", "ATM Cash Cassette", "atm", P.cash_cassette, ax, ay, az, ah, loot)
			local p2 = ncall("PLAYER::PLAYER_PED_ID", "->h")
			if State.is_alarm_disabled() then
				trigger_silent_breach_response(3, p2)
			else
				trigger_casino_alarm(3, p2)
			end
		end)
	end
end)

-- ============================================================================
-- Scheduled Armored Truck (`stockade`) Vault Convoy Route
-- ============================================================================
local ROUTE = Cat.SECURITY.armored_truck_route
local truck_veh: string? = nil
local truck_req_id = 0
local truck_driver: string? = nil
local truck_escorts: { string } = {}
local truck_stop_idx = 1
local truck_dwell_t = 0.0
local truck_state = "docked" -- "docked" | "driving" | "ambushed" | "looted"
local truck_drive_reissue_t = 0.0
local truck_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })

local function despawn_armored_truck()
	Focus.unregister("heist_armored_truck")
	if truck_req_id > 0 then
		ncall("VISE::_CREATE_RELEASE", "u32->b", truck_req_id)
		ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", Cat.MODELS.vehicles.armored_truck)
		truck_req_id = 0
	end
	if exists(truck_veh) then ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", truck_veh) end
	truck_veh = nil; truck_driver = nil; table.clear(truck_escorts)
	pcall(function() truck_cast:cleanup() end)
end

local function make_truck_crew_hostile(player_ped: string)
	if truck_state == "ambushed" then return end
	truck_state = "ambushed"
	ensure_security_rel_group(player_ped, true)
	for _, ep in ipairs(truck_escorts) do
		engage_guard_violently(ep, player_ped)
	end
	if exists(truck_driver) then
		engage_guard_violently(truck_driver :: string, player_ped)
	end
end

local function spawn_armored_truck_crew(veh: string, stop: any)
	local PEDS = Cat.MODELS.peds
	truck_cast:spawn_async({
		model = PEDS.truck_driver, x = stop.x, y = stop.y, z = stop.z + 1.0, heading = stop.h,
		snap_ground = false, invincible = false, block_non_temp_events = true,
		mission_entity = true, behavior = "none", tag = "casino_truck_drv",
		loadout = NpcDirector.LOADOUTS.POLICE_OFFICER,
	}, function(ped)
		if ped ~= nil and exists(ped) and exists(veh) then
			truck_driver = ped
			ncall("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, veh, -1)
			configure_lethal_guard(ped, 100.0, 80)
		end
	end)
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
				configure_lethal_guard(ped, 100.0, 86)
				Talk.setup_living_npc(ped, SCEN_GUARD, stop.h + math.pi)
			end
		end)
	end
end

local function tick_armored_truck(dt: number, player_ped: string, px: number, py: number)
	truck_cast:tick(dt)
	local bay = ROUTE.stops[1]
	local d_bay = dist2d(px, py, bay.x, bay.y)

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
				ncall("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", vs, false, 0, false)
				ncall("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", vs, true, true, false)
				ncall("VEHICLE::SET_VEHICLE_LIGHTS", "h,i32->", vs, 2)
				spawn_armored_truck_crew(vs, bay)
				Focus.register({
					id = "heist_armored_truck",
					entity = vs,
					name = "Armored Truck",
					role = "Vault Convoy",
					max_dist = 5.5, min_dot = 0.65, z_offset = 1.2,
					is_object = true, allow_armed = true,
					actions = function()
						return {
							{
								label = "Breach Rear Vault Doors",
								enabled = truck_state ~= "looted" and active_work == nil,
								on_press = function()
									if not exists(truck_veh) then return end
									local vx, vy, vz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", truck_veh, true)
									if not (vx and vy and vz) then return end
									local vh2 = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", truck_veh) or 0.0
									local bx = vx + math.sin(vh2) * 3.8
									local by = vy - math.cos(vh2) * 3.8
									make_truck_crew_hostile(player_ped)
									trigger_casino_alarm(4, player_ped)
									start_physical_work("truck", 3.5, bx, by, function()
										truck_state = "looted"
										local tot = math.random(ROUTE.loot_min, ROUTE.loot_max)
										spawn_loot_bundle("truck_1", "Armored Cash Cassette", "truck", Cat.MODELS.props.cash_cassette, bx - 0.35, by, vz - 0.6, vh2, math.floor(tot * 0.5))
										spawn_loot_bundle("truck_2", "Armored Cash Cassette", "truck", Cat.MODELS.props.cash_cassette, bx + 0.35, by, vz - 0.6, vh2, math.floor(tot * 0.5))
									end)
								end,
							},
						}
					end,
				})
			elseif ok and (st == 0 or st == 3) then
				ncall("VISE::_CREATE_RELEASE", "u32->b", truck_req_id)
				truck_req_id = 0
			end
			return
		end
		if d_bay < 165.0 and State.cooldown_remaining("truck") <= 0.0 then
			local m = Cat.MODELS.vehicles.armored_truck
			if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", m) == true then
				local req = ncall("VISE::_CREATE_VEHICLE_TRACKED", "u64,v3,f32->u32", m, bay.x, bay.y, bay.z, bay.h)
				if type(req) == "number" and req > 0 then truck_req_id = req end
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
	if d_player > 400.0 and d_bay > 240.0 then despawn_armored_truck(); return end

	if truck_state ~= "ambushed" and truck_state ~= "looted" then
		-- Bank-grade convoy rule: shooting OR drawing a weapon right beside the armored truck triggers SWAT!
		if (ncall("PED::IS_PED_SHOOTING", "h->b", player_ped) == true and d_player < 35.0) or
		   (ped_has_weapon_drawn(player_ped) and d_player < 10.0) or
		   ncall("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY", "h,h,i32->b", tv, player_ped, 1) == true then
			make_truck_crew_hostile(player_ped)
			trigger_casino_alarm(4, player_ped)
		end
	end

	if truck_state == "docked" then
		truck_dwell_t -= dt
		if truck_dwell_t <= 0.0 then
			for i, ep in ipairs(truck_escorts) do
				if exists(ep) and ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", ep, false) ~= true then
					ncall("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ep, tv, if i == 1 then 0 else 1)
				end
			end
			truck_stop_idx = 2
			truck_state = "driving"
			truck_drive_reissue_t = 0.0
		end
	elseif truck_state == "driving" then
		local dst = ROUTE.stops[truck_stop_idx]
		if dist2d(tx, ty, dst.x, dst.y) < 16.0 then
			if truck_stop_idx == 1 then
				truck_state = "docked"
				truck_dwell_t = ROUTE.dock_dwell_seconds
			else
				truck_stop_idx = (truck_stop_idx % #ROUTE.stops) + 1
				truck_drive_reissue_t = 0.0
			end
		else
			truck_drive_reissue_t -= dt
			if truck_drive_reissue_t <= 0.0 and exists(truck_driver) then
				truck_drive_reissue_t = 8.0
				ncall("TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,u64,i32,f32,f32->",
					truck_driver, tv, dst.x, dst.y, dst.z, 14.0, 0, Cat.MODELS.vehicles.armored_truck, 786603, 12.0, -1.0)
			end
		end
	end
end

-- ============================================================================
-- Security Wing Prop & Lethal Armed Guard Streaming + Sweeping CCTV & Vault Door Swing
-- ============================================================================
local function spawn_casino_guards()
	if guards_spawned then return end
	guards_spawned = true
	for _, gp in ipairs(Cat.SECURITY.guard_posts) do
		local gx, gy, gz, gh = Cat.local_to_world(gp.lx, gp.ly, 0.0, gp.rel_h)
		guard_cast:spawn_async({
			model = gp.model, x = gx, y = gy, z = gz + 0.05, heading = gh,
			snap_ground = false, invincible = false, block_non_temp_events = true,
			mission_entity = true, behavior = "none", tag = "casino_" .. gp.id,
			loadout = NpcDirector.LOADOUTS.POLICE_OFFICER,
		}, function(ped)
			if ped ~= nil and exists(ped) then
				guard_handles[gp.id] = ped
				ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, gx, gy, gz + 1.0, false, false, false, 0)
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, gh)
				local armor = if gp.role == "vault_heavy" then 100.0 elseif gp.role == "vip_guard" then 85.0 else 65.0
				local acc = if gp.role == "vault_heavy" then 88 elseif gp.role == "vip_guard" then 82 else 78
				configure_lethal_guard(ped, armor, acc)
				Talk.setup_living_npc(ped, SCEN_GUARD, gh)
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
			local hs = h :: string
			ncall("VISE::_CREATE_RELEASE", "u32->b", job.req_id)
			ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", job.spec.model)
			if sec_streamed then
				ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", hs, job.spec.x, job.spec.y, job.spec.z, false, false, false, 0)
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", hs, job.spec.h)
				ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", hs, true)
				ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", hs, not job.spec.destructible)
				sec_handles[job.spec.tag] = hs
				if job.spec.tag == "sec_fuse" then Focus.set_entity("heist_alarm_fuse", hs)
				elseif job.spec.tag == "mgr_safe" then Focus.set_entity("heist_mgr_safe", hs)
				elseif job.spec.tag == "vault_keypad" then Focus.set_entity("heist_vault_keypad", hs)
				end
				if string.sub(job.spec.tag, 1, 5) == "cctv_" then
					local cid = string.sub(job.spec.tag, 6)
					for _, cam in ipairs(CAMERAS_RT) do
						if cam.id == cid then cam.handle = hs; break end
					end
				end
			else
				ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", hs)
			end
			table.remove(sec_pending, i)
		elseif (ok and (st == 0 or st == 3)) or job.age > 6.5 then
			ncall("VISE::_CREATE_RELEASE", "u32->b", job.req_id)
			ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", job.spec.model)
			sec_spawned_idx[job.idx] = nil
			sec_req_cd[job.idx] = 0.45
			table.remove(sec_pending, i)
		end
	end

	-- Self-healing watchdog for non-destructible Back-of-House Security, Manager Safe & Armored Vault Door
	sec_watchdog_t += dt
	if sec_streamed and sec_watchdog_t >= 1.2 then
		sec_watchdog_t = 0.0
		local in_flight: { [number]: boolean } = {}
		for _, job in ipairs(sec_pending) do in_flight[job.idx] = true end
		for idx, sp in ipairs(SEC_PROPS) do
			if sec_spawned_idx[idx] and not in_flight[idx] and not sp.destructible then
				if not exists(sec_handles[sp.tag]) then
					sec_handles[sp.tag] = nil
					sec_spawned_idx[idx] = nil
					sec_req_cd[idx] = 0.0
				end
			end
		end
	end

	if sec_streamed and #sec_pending < 10 then
		local spawned_now = 0
		local requested_now = 0
		for idx, sp in ipairs(SEC_PROPS) do
			if not sec_spawned_idx[idx] then
				if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", sp.model) == true then
					if #sec_pending < 10 and spawned_now < 8 then
						local req = ncall("VISE::_CREATE_OBJECT_TRACKED", "u64,v3,b->u32", sp.model, sp.x, sp.y, sp.z, false)
						if type(req) == "number" and req > 0 then
							sec_spawned_idx[idx] = true
							table.insert(sec_pending, { idx = idx, req_id = req, spec = sp, age = 0.0 })
							spawned_now += 1
						end
					end
				elseif requested_now < 12 then
					local cd = (sec_req_cd[idx] or 0.0) - dt
					if cd <= 0.0 then
						ncall("STREAMING::REQUEST_MODEL", "u64->", sp.model)
						sec_req_cd[idx] = 1.2
						requested_now += 1
					else
						sec_req_cd[idx] = cd
					end
				end
			end
		end
	end

	-- Smooth physical 105-degree hinge swing of our bespoke steel Vault Door (`vf_cas_vault_door`)!
	if vault_door_open and vault_door_anim < 1.0 then
		local vdh = sec_handles["vault_door"]
		if exists(vdh) then
			vault_door_anim = math.min(1.0, vault_door_anim + dt * 0.42)
			local _, _, _, base_h = Cat.local_to_world(Cat.SECURITY.vault.door_lx, Cat.SECURITY.vault.door_ly, 0.0, Cat.SECURITY.vault.door_rel_h)
			ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", vdh, (base_h + vault_door_anim * 1.83) % (math.pi * 2.0))
		end
	end
end

local function tick_bank_security_ai(dt: number, player_ped: string, px: number, py: number, pz: number)
	local cams_offline = State.is_cameras_disabled()
	local armed = ped_has_weapon_drawn(player_ped)
	local shooting = ncall("PED::IS_PED_SHOOTING", "h->b", player_ped) == true

	-- Exact Casino building-local coordinates (lx = East, ly = North)
	local a = Cat.ANCHOR
	local dx_a, dy_a = px - a.ox, py - a.oy
	local local_x = dx_a * a.ex + dy_a * a.ey
	local local_y = dx_a * a.nx + dy_a * a.ny
	local inside_casino = (local_x >= 0.4 and local_x <= 53.8 and local_y >= -19.8 and local_y <= 11.4 and math.abs(pz - a.oz) < 3.4)
	local in_restricted = (inside_casino and local_y < -12.3)

	-- 1. Gunfire inside/beside Casino -> IMMEDIATE bank alarm + violent guards + wanted stars!
	if shooting and dist2d(px, py, a.ox + 22.0, a.oy - 8.0) < 62.0 then
		if State.is_alarm_disabled() then
			trigger_silent_breach_response(4, player_ped)
		else
			trigger_casino_alarm(4, player_ped)
		end
	end

	-- 2. Native GTA VI Bank Holdup at Cashier Cage: aiming/showing a weapon right at the teller window!
	if inside_casino and armed and not cage_holdup_done then
		local cg = Cat.SECURITY.cashier_cage
		if dist2d(local_x, local_y, cg.lx, cg.ly) <= 5.2 then
			trigger_cage_robbery(player_ped)
		end
	end

	-- 3. Native Bank Safety Rule: NO showing weapons inside the Casino & NO trespassing Back-of-House in front of guards!
	if inside_casino and not guards_hostile then
		local guard_sees_crime = false
		for _, gped in pairs(guard_handles) do
			if exists(gped) and ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", gped, false) ~= true then
				local gx, gy = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", gped, true)
				if gx and gy then
					local dg = dist2d(px, py, gx, gy)
					if (armed and dg <= 22.0) or (in_restricted and dg <= 15.0) then
						guard_sees_crime = true
						break
					end
				end
			end
		end
		if guard_sees_crime then
			weapon_sight_meter += dt
			-- Instant lethal violence if armed or caught deep in Back-of-House (>0.45s reaction beat)
			if weapon_sight_meter >= 0.45 then
				weapon_sight_meter = 0.0
				if State.is_alarm_disabled() then
					trigger_silent_breach_response(3, player_ped)
				else
					trigger_casino_alarm(3, player_ped)
				end
			end
		else
			weapon_sight_meter = math.max(0.0, weapon_sight_meter - dt * 1.5)
		end
	end

	-- 4. Silent Physical Sweeping & Shootable CCTV Cameras (ZERO HUD text!)
	local spotted = false
	for _, cam in ipairs(CAMERAS_RT) do
		if not cam.destroyed and exists(cam.handle) then
			if ncall("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ANY_PED", "h->b", cam.handle) == true or
			   (ncall("ENTITY::GET_ENTITY_HEALTH", "h->i32", cam.handle) or 100) <= 0 then
				cam.destroyed = true
			elseif not cams_offline then
				cam.phase += dt * 0.52
				cam.cur_h = (cam.base_h + math.sin(cam.phase) * 0.65) % (math.pi * 2.0)
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", cam.handle, cam.cur_h)
				local dc = dist2d(px, py, cam.x, cam.y)
				if inside_casino and dc <= cam.range and (armed or in_restricted) then
					local ang = math.atan2(-(px - cam.x), py - cam.y)
					if angle_diff_rad(ang, cam.cur_h) <= cam.fov_rad then
						spotted = true
					end
				end
			end
		end
	end

	if spotted then
		cctv_alert_meter += dt
		if cctv_alert_meter >= 1.8 then
			cctv_alert_meter = 0.0
			trigger_casino_alarm(4, player_ped)
		end
	else
		cctv_alert_meter = math.max(0.0, cctv_alert_meter - dt * 0.9)
	end

	-- 5. Keep violent guards locked in lethal combat (never revert to cowering!)
	if guards_hostile then
		combat_enforce_t += dt
		if combat_enforce_t >= 2.5 then
			combat_enforce_t = 0.0
			ensure_security_rel_group(player_ped, true)
			for _, gped in pairs(guard_handles) do
				if exists(gped) and ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", gped, false) ~= true then
					if ncall("PED::IS_PED_IN_COMBAT", "h,h->b", gped, player_ped) ~= true then
						engage_guard_violently(gped, player_ped)
					end
				end
			end
		end
	end

	-- 6. Silent-breach delayed VCPD escalation + natural escape reset
	if alarm_active then
		if not alarm_wanted_applied then
			alarm_grace_left -= dt
			if alarm_grace_left <= 0.0 then
				alarm_wanted_applied = true
				ViseHelpers.set_wanted_level(player_ped, 5)
			end
		end
		alarm_cooldown_reset_t -= dt
		if alarm_cooldown_reset_t <= 0.0 and dist2d(px, py, a.ox + 22.0, a.oy - 8.0) > 120.0 then
			alarm_active = false
			guards_hostile = false
			cage_holdup_done = false
			ensure_security_rel_group(player_ped, false)
			pcall(vise.events.emit, "vicefix:casino_alarm_state", { active = false })
		end
	end
end

local function despawn_security_world()
	if not sec_streamed then return end
	sec_streamed = false
	guards_spawned = false
	guards_hostile = false
	cage_holdup_done = false
	sec_focus_registered = false
	vault_door_open = false
	vault_door_anim = 0.0
	safe_cracked = false
	floor_ready = false
	floor_wait_t = 0.0
	active_work = nil
	clear_all_loot()
	Focus.unregister("heist_alarm_fuse")
	Focus.unregister("heist_mgr_safe")
	Focus.unregister("heist_vault_keypad")
	for _, job in ipairs(sec_pending) do
		ncall("VISE::_CREATE_RELEASE", "u32->b", job.req_id)
		ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", job.spec.model)
	end
	table.clear(sec_pending)
	for _, h in pairs(sec_handles) do
		if exists(h) then ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", h) end
	end
	table.clear(sec_handles)
	table.clear(sec_spawned_idx)
	table.clear(sec_req_cd)
	table.clear(guard_handles)
	for _, cam in ipairs(CAMERAS_RT) do cam.handle = nil; cam.destroyed = false end
	pcall(function() guard_cast:cleanup() end)
end

-- ============================================================================
-- Main Tick
-- ============================================================================
vise.on_tick(function(dt: number)
	guard_cast:tick(dt)
	Focus.tick(dt, active_work ~= nil)

	if sec_boot_grace_t < 6.0 then
		sec_boot_grace_t += dt
		return
	end

	-- Advance any physical safe-crack / fuse-cut / vault-breach animation
	if active_work ~= nil then
		active_work.elapsed += dt
		if active_work.elapsed >= active_work.duration then
			local done_fn = active_work.on_done
			active_work = nil
			local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
			if exists(ped) then ncall("TASK::CLEAR_PED_TASKS", "h->", ped) end
			pcall(done_fn)
		end
	end

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	if not (px and py and pz) then return end

	tick_armored_truck(dt, ped, px, py)
	tick_loot_bundles()

	local d_cas = dist2d(px, py, Cat.ANCHOR.ox + 22.0, Cat.ANCHOR.oy - 8.0)
	if not sec_streamed and d_cas <= Cat.ANCHOR.STREAM_RADIUS then
		sec_streamed = true
		floor_wait_t = 0.0
		register_heist_focus()
	elseif sec_streamed and d_cas >= Cat.ANCHOR.DESPAWN_RADIUS then
		despawn_security_world()
		return
	end

	if not sec_streamed then return end
	if not guards_spawned then
		floor_wait_t += dt
		if floor_ready or floor_wait_t >= 1.5 then
			spawn_casino_guards()
		end
	end
	tick_security_props(dt)
	tick_bank_security_ai(dt, ped, px, py, pz)
end)

vise.on_unload(function()
	despawn_security_world()
	despawn_armored_truck()
end)
