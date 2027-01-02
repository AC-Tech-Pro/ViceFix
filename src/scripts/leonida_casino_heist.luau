--!strict
-- Vice City Casino — 100% Native GTA VI Bank-Grade Security, Violent Killable Armed Guards,
-- LOS-Gated Sweeping/Shootable CCTV, Cashier Cage, ATMs, Security Ops & Manager Safe
-- (`scripts/leonida_casino_heist.luau`)
--
-- Official GTA VI Native Robbery Architecture — ZERO Invented UI / ZERO Synthetic Toasts / EX-12 Compliant!
--   * ZERO custom banners or HUD popups ("CCTV is filming", "Alarm Active", "Loot Grabbed") —
--     uses ONLY GTA VI's real native world systems:
--       - Real native bank safety rules: drawing/showing ANY weapon inside the Casino in line of
--         sight of a guard, aiming at Cashier Cage staff, firing a shot, trespassing into Back-of-House
--         in guard LOS, or robbing any target IMMEDIATELY makes armed killable Casino Security &
--         Bank Guards violently engage with deadly force (NEVER invincible, NEVER cowering/fleeing!).
--       - Real physical Cashier Cage holdup (aim a weapon at the tellers OR interact via `LT` Focus
--         -> tellers raise hands, cash bundles drop onto the counter!).
--       - Real sweeping, LOS-gated (`ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY`) & shootable CCTV
--         cameras (`prop_am_cctv_camera_01a/02a`) that trip `SCRIPT::_TRIGGER_ROBBERY_SITE_ALARM`,
--         audible alarm klaxon + red strobes on `sec_sounder`, and native VCPD wanted stars unless
--         shot out or cut at the physical Security Ops Fuse Box (`prop_am_fuse_box_01a`).
--       - Real grounded Security Ops & Manager's Executive Office desks (`prop_am_desk_office_12a`),
--         Reinforced Manager Safe (`prop_am_rob_safe_reinforced_large_01a` + `SCRIPT::_SET_ROBBERY_SAFE_STATE`),
--         2 Stealable Foyer ATMs, physical cash bundles with a single wallet writer, and 2 actively
--         patrolling armed security shifts (`guard_patrol_main`, `guard_patrol_boh`)!
--   * EX-12 Compliance: Unintegrated Vault Chamber and disconnected synthetic `stockade` truck loop
--     cleanly removed because GTA VI 1.0.2.1's native `armoredcarrobbery` routes are compiled fixed
--     Downtown/Bayside layouts >2.1km south of `nm_38_casino`.

local UI = require("ui_kit")
local G = require("leonida_ui")
local NpcDirector = require("npc_director")
local ViseHelpers = require("vise_helpers")
local Focus = require("leonida_npc_focus")
local I18n = require("leonida_i18n")
local Cat = require("leonida_casino_catalog")
local State = require("leonida_casino_state")

local NO_ENTITY = string.rep("\0", 16)
local WALLET = 0x96F2DE61
local SCEN_GUARD = 0x240964F6  -- stand_armscrossed
local SCEN_TAMPER = 0xEA981D61 -- stand_atm / panel tamper work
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

local function tr_cas(key: string): string
	local lang = I18n.get_lang()
	local s = Cat.tr(key, lang)
	if lang == "ru" or lang == "ko" or lang == "ja" or lang == "zh" or lang == "pl" or lang == "tr" then
		if vise and (vise :: any).gameui and (vise :: any).gameui.need_text then
			pcall((vise :: any).gameui.need_text, s)
		end
	end
	return s
end

-- Authentic GTA VI 1.0.2.1 Native Guard Ambient Speech (`AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE`, `CA-10`, `NR-05`)
local guard_speech_cd = 0.0
local function play_guard_native_speech(ped: string?, role_key: string): boolean
	if not exists(ped) or guard_speech_cd > 0.0 then return false end
	local ctxs = Cat.SPEECH_CTXS[role_key]
	if ctxs == nil then return false end
	for _, ctx_h in ipairs(ctxs) do
		local sbuf = buffer.create(72)
		buffer.writeu32(sbuf, 0x10, ctx_h)
		buffer.writeu32(sbuf, 0x18, 0xFFFFFFFF)
		buffer.writeu32(sbuf, 0x1C, 0xA7D938A5)
		buffer.writeu32(sbuf, 0x24, 4)
		buffer.writeu32(sbuf, 0x28, 2)
		buffer.writeu32(sbuf, 0x40, 2)
		buffer.writeu32(sbuf, 0x44, 0x00010101)
		if ncall("AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE", "h,sbuf->b", ped, sbuf) == true then
			guard_speech_cd = 3.2
			return true
		end
	end
	return false
end

local function wallet(delta: number): number?
	local balance = ncall("VISE::_ADD_CASH", "u32,i64->i64", WALLET, delta)
	return if type(balance) == "number" and balance >= 0 then balance else nil
end

local function checking(): number?
	return ncall("VISE::_ADD_CASH", "u32,i64->i64", 0x545AA73A, 0)
end

local function ped_has_weapon_drawn(ped: string): boolean
	local went = ncall("WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX", "h,i32->h", ped, 0)
	return exists(went)
end

local function angle_diff_rad(a: number, b: number): number
	local d = (a - b) % (math.pi * 2.0)
	if d > math.pi then d -= math.pi * 2.0 end
	if d < -math.pi then d += math.pi * 2.0 end
	return math.abs(d)
end

-- Binary-verified 1.0.2.1 line-of-sight check (ZERO X-ray wall-hack detection!)
local function has_clear_los(observer: string, target: string): boolean
	return ncall("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,b,b->b", observer, target, false, true) == true
end

-- ============================================================================
-- Fearless, KILLABLE Lethal Casino Security & Bank Guard Configuration (`CA-15`)
-- NEVER calls `Talk.setup_living_npc` (which sets invincibility)!
-- ============================================================================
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

-- Encode 16-byte entity handle as `{ lo, hi }` hex strings for JSON event bus (`[P1-3]`)
local function handle_to_hex_pair(h: string): (string, string)
	local b = buffer.fromstring(h)
	local a0 = buffer.readu32(b, 0)
	local a1 = buffer.readu32(b, 4)
	local b0 = buffer.readu32(b, 8)
	local b1 = buffer.readu32(b, 12)
	return string.format("%08X%08X", a1, a0), string.format("%08X%08X", b1, b0)
end

local function configure_lethal_guard(ped: string, armor: number, accuracy: number)
	ensure_security_rel_group(nil, false)
	-- P0 FIX (`CA-15`): Guards MUST be genuinely killable in gunfights!
	ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, false)
	ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, false)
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
	ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", gped, false)
	ncall("TASK::TASK_SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", gped, false)
	ncall("PED::SET_PED_FLEE_ATTRIBUTES", "h,i32,b->", gped, 0, false)
	ncall("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", gped, 7, true)
	ncall("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", gped, 16, true)
	ncall("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", gped, 43, true)
	ncall("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", gped, 8, false)
	ncall("TASK::CLEAR_PED_TASKS", "h->", gped)
	ncall("PED::SET_PED_KEEP_TASK", "h,b->", gped, true)
	play_guard_native_speech(gped, "guard_combat")
	NpcDirector.set_combat_target(gped, player_ped, { combat_flags = 0, threat_response = 16 })
end

-- ============================================================================
-- Enclosed Back-of-House Security Ops (Room 6A) & Manager Safe Office (Room 6B)
-- ============================================================================
type SecPropSpec = {
	tag: string,
	model: string,
	x: number, y: number, z: number, h: number,
	destructible: boolean,
	door_id: string?,
	door_side: string?, -- "L" | "R"
}
type PendingSecProp = { idx: number, req_id: number, spec: SecPropSpec, age: number }
type SecurityDoorRt = {
	id: string,
	name_key: string,
	mid_x: number, mid_y: number, mid_z: number,
	base_h: number,
	norm_x: number, norm_y: number, -- doorway surface normal for push-side direction!
	left_ent: string?,
	right_ent: string?,
	locked: boolean,
	cur_open: number,    -- radians [-1.52..+1.52] (0 = closed flush in jamb!)
	target_open: number,
	guard_pass_t: number,
}
type CameraRt = {
	id: string, label: string, x: number, y: number, z: number,
	base_h: number, cur_h: number, range: number, fov_rad: number,
	phase: number, handle: string?, destroyed: boolean,
}
type GuardPatrolRt = {
	id: string,
	ped: string?,
	waypoints: { { lx: number, ly: number, rel_h: number, dwell: number } },
	wp_idx: number,
	phase: string, -- "walk" | "dwell"
	timer: number,
	reissue_t: number,
}

local SEC_PROPS: { SecPropSpec } = {}
local SECURITY_DOORS: { SecurityDoorRt } = {}
local SECURITY_DOORS_BY_ID: { [string]: SecurityDoorRt } = {}
local CAMERAS_RT: { CameraRt } = {}
local GUARD_PATROLS: { GuardPatrolRt } = {}
local has_security_keycard = false

local function add_sec_local(tag: string, model: string, lx: number, ly: number, dz: number, rel_h: number, destr: boolean?)
	local wx, wy, wz, wh = Cat.local_to_world(lx, ly, dz, rel_h)
	table.insert(SEC_PROPS, {
		tag = tag, model = model, x = wx, y = wy, z = wz, h = wh % (math.pi * 2.0),
		destructible = destr == true, door_id = nil, door_side = nil,
	})
end

local function build_security_blueprint()
	local P = Cat.MODELS.props
	local S = Cat.SECURITY

	-- Room 6A: Back-of-House Security Operations Room (Grounded desk, CCTV monitor bank, twin server racks, filing cabinet & ceiling light!)
	local sd = S.security_room.desk
	add_sec_local("sec_desk",    P.desk_exec,         sd.lx, sd.ly, 0.0, sd.rel_h, false)
	add_sec_local("sec_chair",   P.chair_office,      sd.lx, sd.ly - 0.85, 0.0, sd.rel_h, false)
	add_sec_local("sec_ctrl",    P.cctv_control,      sd.lx - 0.55, sd.ly, 0.78, sd.rel_h, false)
	add_sec_local("sec_mon_1",   P.cctv_monitor,      sd.lx + 0.08, sd.ly, 0.78, sd.rel_h, false)
	add_sec_local("sec_mon_2",   P.cctv_mon_b,        sd.lx + 0.62, sd.ly, 0.78, sd.rel_h, false)
	add_sec_local("sec_mon_3",   P.cctv_mon_c,        sd.lx - 0.12, sd.ly + 0.18, 0.78, sd.rel_h, false)
	add_sec_local("sec_srv_1",   P.server_rack_a,      3.1, -18.5, 0.0, 0.0, false)
	add_sec_local("sec_srv_2",   P.server_rack_b,      4.4, -18.5, 0.0, 0.0, false)
	add_sec_local("sec_cab_1",   P.filing_cab_a,       3.1, -13.6, 0.0, 1.5708, false)
	add_sec_local("sec_ceil",    P.chandelier_flush,   8.5, -15.6, 4.10, 0.0, false)
	add_sec_local("sec_alarm",   P.alarm_silent,      S.security_room.alarm_box.lx, S.security_room.alarm_box.ly, 1.35, 0.0, false)
	add_sec_local("sec_sounder", P.alarm_sounder,     S.security_room.alarm_box.lx, S.security_room.alarm_box.ly, 2.35, 0.0, false)
	add_sec_local("sec_fuse",    P.fuse_box,          S.security_room.fuse_box.lx,  S.security_room.fuse_box.ly,  1.25, 0.0, false)

	-- Room 6B: Manager's Executive Office & Reinforced Bank Safe (`prop_am_rob_safe_reinforced_large_01a`)
	-- Signature executive suite furnishings kept lean within RAGE9's global CScriptEntityExtension pool!
	add_sec_local("mgr_desk",    P.desk_exec,         18.2, -16.8, 0.0, 0.0, false)
	add_sec_local("mgr_blotter", P.desk_blotter,      18.2, -16.8, 0.78, 0.0, false)
	add_sec_local("mgr_clutter", P.desk_clutter,      17.55, -16.75, 0.78, 0.0, false)
	add_sec_local("mgr_counter", P.cash_counter,      18.80, -16.72, 0.78, 0.35, false)
	add_sec_local("mgr_cash",    P.cash_bundle,       18.45, -16.95, 0.78, 0.15, false)
	add_sec_local("mgr_chair",   P.chair_office,      18.2, -17.65, 0.0, 0.0, false)
	add_sec_local("mgr_vis_1",   P.chair_leather,     18.2, -15.4, 0.0, 3.14159, false)
	add_sec_local("mgr_whisky",  P.whiskey_macbeth,   17.7, -16.95, 0.78, 0.0, false)
	add_sec_local("mgr_safe",    P.safe_large,        S.manager_safe.lx, S.manager_safe.ly, 0.0, S.manager_safe.rel_h, false)
	add_sec_local("mgr_cab_1",   P.filing_cab_a,      23.6, -18.7, 0.0, 0.0, false)
	add_sec_local("mgr_display", P.bank_display,      25.4, -17.6, 0.0, 1.5708, false)
	add_sec_local("mgr_sofa",    P.sofa_vip_l,        24.8, -13.6, 0.0, 1.5708, false)
	add_sec_local("mgr_ctbl",    P.coffee_tbl_a,      23.2, -13.6, 0.0, 1.5708, false)
	add_sec_local("mgr_palm",    Cat.CUSTOM.deco_torchiere, 16.1, -18.5, 0.0, 0.0, false)
	add_sec_local("mgr_ceil",    P.chandelier_flush,  20.5, -15.6, 4.10, 0.0, false)

	-- 4 Physical Swinging/Lockable Security & Cashier Staff Double Doors (`CA-02`, `CA-13` — ZERO open naked holes!)
	for _, dd in ipairs(S.doors) do
		local lx, ly, lz, lh = Cat.local_to_world(dd.lx_l, dd.ly_l, 0.0, dd.rel_h)
		local rx, ry, rz, rh = Cat.local_to_world(dd.lx_r, dd.ly_r, 0.0, dd.rel_h)
		local mx, my, mz, mh = Cat.local_to_world(dd.mid_lx, dd.mid_ly, 0.0, dd.rel_h)
		local dr: SecurityDoorRt = {
			id = dd.id, name_key = dd.name_key,
			mid_x = mx, mid_y = my, mid_z = mz,
			base_h = mh % (math.pi * 2.0),
			norm_x = -math.sin(mh), norm_y = math.cos(mh),
			left_ent = nil, right_ent = nil,
			locked = true, cur_open = 0.0, target_open = 0.0, guard_pass_t = 0.0,
		}
		table.insert(SECURITY_DOORS, dr)
		SECURITY_DOORS_BY_ID[dd.id] = dr
		table.insert(SEC_PROPS, {
			tag = "door_" .. dd.id .. "_l", model = dd.model_l,
			x = lx, y = ly, z = lz, h = lh % (math.pi * 2.0),
			destructible = false, door_id = dd.id, door_side = "L",
		})
		table.insert(SEC_PROPS, {
			tag = "door_" .. dd.id .. "_r", model = dd.model_r,
			x = rx, y = ry, z = rz, h = rh % (math.pi * 2.0),
			destructible = false, door_id = dd.id, door_side = "R",
		})
	end

	-- 6 Live Sweeping, LOS-Gated & Shootable Interior CCTV Cameras
	for i, c in ipairs(S.cameras) do
		local wx, wy, wz, wh = Cat.local_to_world(c.lx, c.ly, c.dz, c.rel_h)
		local m = if (i % 2 == 0) then P.cctv_cam_b else P.cctv_cam_a
		table.insert(SEC_PROPS, {
			tag = "cctv_" .. c.id, model = m, x = wx, y = wy, z = wz, h = wh, destructible = true,
			door_id = nil, door_side = nil,
		})
		table.insert(CAMERAS_RT, {
			id = c.id, label = c.label, x = wx, y = wy, z = wz,
			base_h = wh, cur_h = wh, range = c.range, fov_rad = math.rad(c.fov_deg * 0.5),
			phase = i * 1.15, handle = nil, destroyed = false,
		})
	end
end
build_security_blueprint()

-- Precomputed Emergency Alarm Strobe Light Positions (`sec_sounder`, Entry Foyer, Main Hall)
local ALARM_STROBES: { { number } } = {}
do
	local sx, sy, sz = Cat.local_to_world(Cat.SECURITY.security_room.alarm_box.lx, Cat.SECURITY.security_room.alarm_box.ly, 2.35, 0.0)
	local fx, fy, fz = Cat.local_to_world(6.0, -2.5, 4.6, 0.0)
	local mx, my, mz = Cat.local_to_world(26.0, -2.5, 4.6, 0.0)
	ALARM_STROBES = { { sx, sy, sz }, { fx, fy, fz }, { mx, my, mz } }
end

-- ============================================================================
-- Physical cash bundles. Native Focus owns the action, the heist owns the payout.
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
	paid: boolean,
	pending_age: number,
}
local loot_bundles: { [string]: LootBundle } = {}

local function hex_handle(h: string): string
	local parts = table.create(16)
	for i = 1, 16 do
		parts[i] = string.format("%02x", string.byte(h, i))
	end
	return table.concat(parts)
end

local function delete_object_clean(h: string?)
	if not exists(h) then return end
	local hs = h :: string
	ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", hs, 0.0, 0.0, -500.0, false, false, false, 0.0)
	local b = buffer.create(16)
	buffer.writestring(b, 0, hs, 16)
	ncall("OBJECT::DELETE_OBJECT", "buf->", b)
	if exists(hs) then
		pcall(vise.events.emit, "boat_dealer:delete", hex_handle(hs))
	end
end

local function despawn_loot_bundle(lb: LootBundle)
	Focus.unregister("heist_loot_" .. lb.id)
	if lb.req_id > 0 then
		ncall("VISE::_CREATE_RELEASE", "u32->b", lb.req_id)
		ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", lb.model)
		lb.req_id = 0
	end
	delete_object_clean(lb.handle)
	lb.handle = nil
end

local function clear_all_loot()
	for _, lb in pairs(loot_bundles) do despawn_loot_bundle(lb) end
	table.clear(loot_bundles)
end

-- Physical In-World Action Progress (Pure physical animation — ZERO popup narrator!)
type PhysicalWork = {
	kind: string,
	ped: string,
	x: number, y: number, z: number,
	duration: number,
	elapsed: number,
	on_done: () -> (),
}
local active_work: PhysicalWork? = nil

local function player_in_reach(ped: string, x: number, y: number, z: number, radius: number): boolean
	if not exists(ped) or ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", ped, false) == true
		or ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) == true then return false end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	if not (px and py and pz) then return false end
	return math.abs(pz - z) < 2.25 and dist2d(px, py, x, y) <= radius
end

local function start_physical_work(kind: string, duration: number, face_x: number, face_y: number, on_done: () -> ())
	if active_work ~= nil then return end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not player_in_reach(ped, face_x, face_y, Cat.ANCHOR.oz, 3.4) then return end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	if not (px and py and pz) then return end
	local fh = math.atan2(-(face_x - px), face_y - py)
	ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, fh)
	ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->",
		ped, SCEN_TAMPER, math.floor(duration * 1000) + 400, true, 0, fh, false)
	active_work = { kind = kind, ped = ped, x = px, y = py, z = pz,
		duration = duration, elapsed = 0.0, on_done = on_done }
	play_snd("select")
end

local function advance_physical_work(dt: number, ped: string)
	local work = active_work
	if work == nil then return end
	if work.ped ~= ped or not player_in_reach(ped, work.x, work.y, work.z, 1.4)
		or ncall("PED::IS_PED_SHOOTING", "h->b", ped) == true then
		active_work = nil
		return
	end
	if dt > 0 and dt < 2 then work.elapsed += dt end
	if work.elapsed < work.duration then return end
	active_work = nil
	ncall("TASK::CLEAR_PED_TASKS", "h->", ped)
	local ok, err = pcall(work.on_done)
	if not ok then vise.log("[Casino] " .. work.kind .. " failed: " .. tostring(err)) end
end

-- A native success can be provisional. In particular, an empty wallet can
-- settle at 20,000 after reporting the full credit on the pickup frame.
type Pickup = {
	stack: LootBundle, ped: string, before: number, bank: number?, observed: number?,
	additional: boolean, wait_s: number, reconciled: boolean,
}
local pending_pickup: Pickup? = nil

local function finish_pickup(p: Pickup, result: string)
	pending_pickup = nil
	local lb = p.stack
	if result == "retry" then
		lb.looted = false
		return
	end
	despawn_loot_bundle(lb)
	if result ~= "paid" then
		vise.log("[Casino] Wallet could not be reconciled. Locking pickup " .. lb.id)
		return
	end
	lb.paid = true
	play_snd("select")
	if not p.additional then
		pcall(vise.events.emit, "vicefix:ach_unlock", { id = 110 })
	end
end

local function advance_pickup(dt: number, closing: boolean?)
	local p = pending_pickup
	if p == nil then return end
	p.wait_s -= dt
	if p.wait_s > 0 and not closing then return end
	if ncall("PLAYER::PLAYER_PED_ID", "->h") ~= p.ped then return finish_pickup(p, "unknown") end
	local amount = p.stack.amount
	local after = wallet(0)
	if after == p.before then return finish_pickup(p, "retry") end
	if not after or after < p.before or after > p.before + amount then return finish_pickup(p, "unknown") end
	if after == 20000 and p.before == 0 and amount > after and not p.reconciled
		and p.bank ~= nil and checking() == p.bank and not closing then
		-- Only complete the known first-cash adjustment, once. Never repeat
		-- the original credit or guess a missing balance after an error.
		p.reconciled = true
		p.wait_s = 0.14
		wallet(amount - after)
		return
	end
	if after == p.before + amount then
		if pcall(State.record_heist_loot, amount, p.stack.category, p.additional) then
			return finish_pickup(p, "paid")
		end
	elseif after ~= p.observed and not (after == 20000 and p.before == 0 and p.bank ~= nil and checking() == p.bank) then
		return finish_pickup(p, "unknown")
	end
	-- Roll back a known partial credit or failed save before allowing retry.
	wallet(p.before - after)
	finish_pickup(p, if wallet(0) == p.before then "retry" else "unknown")
end

local function grab_loot_bundle(lb: LootBundle)
	if pending_pickup or active_work or lb.looted or loot_bundles[lb.id] ~= lb or not exists(lb.handle) then return end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not player_in_reach(ped, lb.x, lb.y, lb.z, 3.0) then return end
	local before = wallet(0)
	if not before or lb.amount <= 0 then return end
	local additional = false
	for _, other in pairs(loot_bundles) do
		if other.category == lb.category and other.paid then additional = true; break end
	end
	lb.looted = true
	local bank = if before == 0 then checking() else nil
	local observed = wallet(lb.amount)
	pending_pickup = { stack = lb, ped = ped, before = before, bank = bank, observed = observed,
		additional = additional, wait_s = 0.14, reconciled = false }
	pcall(vise.native.call, "TASK::_STUFF_ROBBERY_ITEM_FROM_OBJECT", "h,h->", ped, lb.handle)
end

local function spawn_loot_bundle(id: string, label: string, category: string, model: string, x: number, y: number, z: number, h: number, amount: number)
	if loot_bundles[id] ~= nil then despawn_loot_bundle(loot_bundles[id]) end
	loot_bundles[id] = {
		id = id, label = label, category = category, model = model,
		x = x, y = y, z = z, h = h, amount = amount,
		handle = nil, req_id = 0, looted = false, paid = false, pending_age = 0,
	}
end

local function register_loot(lb: LootBundle)
	Focus.register({
		id = "heist_loot_" .. lb.id, entity = lb.handle,
		pos = { x = lb.x, y = lb.y, z = lb.z },
		name = lb.label, role = "Cash", max_dist = 3.0, min_dot = 0.68,
		z_offset = 0.45, is_object = true, allow_armed = true,
		actions = function()
			if lb.looted or not exists(lb.handle) then return {} end
			return {
				{ label = tr_cas("loot_take"), on_press = function() grab_loot_bundle(lb) end },
			}
		end,
	})
end

local function tick_loot_bundles(dt: number)
	for _, lb in pairs(loot_bundles) do
		if not lb.looted and not exists(lb.handle) then
			if lb.handle ~= nil then despawn_loot_bundle(lb) end
			if lb.req_id > 0 then
				lb.pending_age += dt
				local ok, st, h = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", lb.req_id)
				if ok and st == 2 and exists(h) then
					local hs = h :: string
					ncall("VISE::_CREATE_RELEASE", "u32->b", lb.req_id)
					ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", lb.model)
					lb.req_id = 0
					lb.handle = hs
					ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", hs, lb.x, lb.y, lb.z, false, false, false, 0.0)
					ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", hs, lb.h)
					ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", hs, true)
					-- A second native Cash prompt can consume the same physical stack.
					-- Keep the object and the pickup animation, with one interaction owner.
					register_loot(lb)
				elseif (ok and (st == 0 or st == 3)) or lb.pending_age > 7.0 then
					ncall("VISE::_CREATE_RELEASE", "u32->b", lb.req_id)
					ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", lb.model)
					lb.req_id = 0
				end
			else
				if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", lb.model) == true then
					local req = ncall("VISE::_CREATE_OBJECT_TRACKED", "u64,v3,b->u32", lb.model, lb.x, lb.y, lb.z, false)
					if type(req) == "number" and req > 0 then lb.req_id = req; lb.pending_age = 0 end
				else
					ncall("STREAMING::REQUEST_MODEL", "u64->", lb.model)
				end
			end
		end
	end
end

-- ============================================================================
-- Runtime Native Robbery Site, Violent Guard Squad & Real Audible Alarm State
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

local native_robbery_site_id = 0
local alarm_active = false
local alarm_grace_left = 0.0
local alarm_wanted_applied = false
local alarm_pending_stars = 3
local alarm_sirens_on = false
local alarm_cooldown_reset_t = 0.0
local alarm_strobe_phase = 0.0
local cctv_alert_meter = 0.0
local weapon_sight_meter = 0.0
local cage_holdup_done = false
local safe_cracked = false

-- Service counters live in a separate VM. Mirror availability only when
-- it changes. Recheck distance and state here on every incoming request.
local last_cage_ready: boolean? = nil
local last_atm_ready: boolean? = nil
local function sync_robbery_actions()
	local free = sec_streamed and active_work == nil
	local cage = free and not cage_holdup_done and State.cooldown_remaining("cage") <= 0
	local cassette = loot_bundles.atm_cass
	local atm = free and (cassette == nil or cassette.paid) and State.cooldown_remaining("atm") <= 0
	if cage == last_cage_ready and atm == last_atm_ready then return end
	local ok = pcall(vise.events.emit, "vicefix:casino_target_state", { cage = cage, atm = atm })
	if ok then last_cage_ready, last_atm_ready = cage, atm end
end
local floor_ready = false
local floor_wait_t = 0.0

vise.events.on("vicefix:casino_arch_ready", function()
	floor_ready = true
end)

local function set_native_alarm_sirens(on: boolean)
	if alarm_sirens_on == on then return end
	alarm_sirens_on = on
	-- Binary-verified 1.0.2.1 (`+0x4BF34E0`, `"b->"`): real GTA VI police/building siren ambience (ZERO fake UI clicks!)
	ncall("AUDIO::DISTANT_COP_CAR_SIRENS", "b->", on)
end

local function probe_native_robbery_site()
	local a = Cat.ANCHOR
	-- Strictly bind ONLY if a native robbery site actually exists within `nm_38_casino` (`<= 50m`, never 800m away!)
	local sid = ncall("SCRIPT::_GET_NEAREST_ROBBERY_SITE", "v3,f32,b,b->u32", a.ox + 22.0, a.oy - 8.0, a.oz, 50.0, false, false)
	if type(sid) == "number" and sid > 0 then
		native_robbery_site_id = sid
	else
		native_robbery_site_id = 0
	end
end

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
		alarm_grace_left = 10.0
		alarm_pending_stars = math.clamp(math.floor(star_target), 2, 5)
		alarm_wanted_applied = false
		alarm_cooldown_reset_t = 95.0
		if native_robbery_site_id > 0 and exists(ped) then
			ncall("SCRIPT::_TRIGGER_ROBBERY_SITE_ALARM", "u32,h->", native_robbery_site_id, ped)
		end
		if not State.is_alarm_disabled() then
			set_native_alarm_sirens(true)
		end
		pcall(vise.events.emit, "vicefix:casino_alarm_state", { active = true })
	end
	alarm_pending_stars = math.max(alarm_pending_stars, star_target)
	alarm_grace_left = 0.0
	if exists(ped) then
		make_guards_hostile(ped :: string)
		local okw, cur_w = ViseHelpers.get_wanted_level(ped :: string)
		local want = math.max(alarm_pending_stars, if okw then cur_w else 0)
		if want > 0 then
			ViseHelpers.set_wanted_level(ped :: string, want)
			alarm_wanted_applied = true
		end
	end
end

local function trigger_silent_breach_response(star_target: number, player_ped: string?)
	-- Fuse box was cut: silences alarm sounder and delays VCPD police callout window,
	-- scaling delayed wanted level realistically (`star_target`, e.g. 3 for ATM / 4 for Safe/Cage)!
	local ped = player_ped or ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not alarm_active then
		alarm_active = true
		alarm_grace_left = Cat.SECURITY.manager_safe.grace_window_sec
		alarm_pending_stars = math.clamp(math.floor(star_target), 2, 5)
		alarm_wanted_applied = false
		alarm_cooldown_reset_t = 120.0
		pcall(vise.events.emit, "vicefix:casino_alarm_state", { active = true, silent = true, star_target = star_target })
	else
		local severity = math.clamp(math.floor(star_target), 2, 5)
		if severity > alarm_pending_stars then
			alarm_pending_stars = severity
			-- A more serious second breach after dispatch escalates immediately.
			alarm_wanted_applied = false
		end
	end
	if exists(ped) then
		make_guards_hostile(ped :: string)
	end
end

-- Civilian panic inside the gaming floor alerts nearby security guards immediately (`[P1-6]`)!
vise.events.on("vicefix:casino_weapon_panic", function()
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) and not guards_hostile then
		if State.is_alarm_disabled() then
			trigger_silent_breach_response(3, ped :: string)
		else
			trigger_casino_alarm(3, ped :: string)
		end
	end
end)

local function trigger_cage_robbery(player_ped: string)
	if cage_holdup_done or State.cooldown_remaining("cage") > 0 then return end
	cage_holdup_done = true
	local P = Cat.MODELS.props
	local S = Cat.SECURITY
	local tot = math.random(S.cashier_cage.loot_min, S.cashier_cage.loot_max)
	local l1x, l1y, l1z, l1h = Cat.local_to_world(4.8, 3.47, 1.14, 0.0)
	local l2x, l2y, l2z, l2h = Cat.local_to_world(6.8, 3.47, 1.14, 0.0)
	spawn_loot_bundle("cage_1", "Cashier Cash Stack", "cage", P.cash_stack_1, l1x, l1y, l1z, l1h, math.floor(tot * 0.5))
	spawn_loot_bundle("cage_2", "Cashier Reserve Strap", "cage", P.cash_stack_2, l2x, l2y, l2z, l2h, tot - math.floor(tot * 0.5))
	if State.is_alarm_disabled() then
		trigger_silent_breach_response(4, player_ped)
	else
		trigger_casino_alarm(4, player_ped)
	end
end

-- ============================================================================
-- Physical Security Door Unlocking & Smooth Hinged Swing Mechanics (`CA-02`, `CA-13`)
-- ============================================================================
local function unlock_security_door(dr: SecurityDoorRt, swing_open_dir: number?)
	dr.locked = false
	if type(swing_open_dir) == "number" and swing_open_dir ~= 0 then
		dr.target_open = if swing_open_dir > 0 then 1.48 else -1.48
	end
	play_snd("select")
end

local function unlock_all_security_doors()
	for _, dr in ipairs(SECURITY_DOORS) do
		dr.locked = false
	end
end

-- ============================================================================
-- Universal `LT` Focus Registration for Physical Security Doors, Fuse Box & Manager Safe
-- ============================================================================
local function register_heist_focus()
	if sec_focus_registered then return end
	sec_focus_registered = true
	local S = Cat.SECURITY
	local P = Cat.MODELS.props

	-- 0. All 4 Physical Lockable/Swinging Security & Cashier Cage Staff Double Doors (12-Language Localized!)
	for _, dr in ipairs(SECURITY_DOORS) do
		Focus.register({
			id = "heist_door_" .. dr.id,
			pos = { x = dr.mid_x, y = dr.mid_y, z = dr.mid_z },
			name = tr_cas(dr.name_key),
			role = tr_cas("role_sec_door"),
			max_dist = 3.2, min_dot = 0.68, z_offset = 1.25,
			is_object = true, allow_armed = true,
			actions = function()
				if dr.locked then
					local acts = {}
					if has_security_keycard or State.is_alarm_disabled() then
						table.insert(acts, {
							label = tr_cas("door_keycard"),
							enabled = active_work == nil,
							on_press = function()
								unlock_security_door(dr, -1)
							end,
						})
					end
					table.insert(acts, {
						label = tr_cas("door_hack"),
						enabled = active_work == nil,
						on_press = function()
							start_physical_work("door_hack", 3.2, dr.mid_x, dr.mid_y, function()
								unlock_security_door(dr, -1)
							end)
						end,
					})
					return acts
				end
				if math.abs(dr.target_open) > 0.4 then
					return {
						{ label = tr_cas("door_close"), on_press = function() dr.target_open = 0.0; play_snd("select") end },
					}
				end
				return {
					{ label = tr_cas("door_push"), on_press = function() dr.target_open = -1.48; play_snd("select") end },
				}
			end,
		})
	end

	-- 1. Security Ops Fuse Box (`Room 6A` — cutting releases ALL maglocks + silences alarm & CCTV!)
	local fbx, fby, fbz = Cat.local_to_world(S.security_room.fuse_box.lx, S.security_room.fuse_box.ly, 0.0, 0.0)
	Focus.register({
		id = "heist_alarm_fuse",
		pos = { x = fbx, y = fby, z = fbz },
		name = I18n.t("casino_security"),
		role = tr_cas("role_sec_door"),
		max_dist = 3.4, min_dot = 0.70, z_offset = 1.25,
		is_object = true, allow_armed = true,
		actions = function()
			local off = State.is_alarm_disabled()
			return {
				{
					label = if off then tr_cas("fuse_done") else tr_cas("fuse_cut"),
					enabled = not off and active_work == nil,
					on_press = function()
						start_physical_work("alarm", 3.0, fbx, fby, function()
							State.disable_security(360.0)
							set_native_alarm_sirens(false)
							unlock_all_security_doors()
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
		name = I18n.t("casino_safe"),
		role = tr_cas("role_sec_door"),
		max_dist = 3.4, min_dot = 0.72, z_offset = 1.0,
		is_object = true, allow_armed = true,
		actions = function()
			local cd = State.cooldown_remaining("safe")
			return {
				{
					label = if safe_cracked or cd > 0 then tr_cas("safe_open") else I18n.t("casino_safe"),
					enabled = (not safe_cracked) and cd <= 0 and active_work == nil,
					on_press = function()
						start_physical_work("safe", 4.0, sfx, sfy, function()
							safe_cracked = true
							if exists(sec_handles["mgr_safe"]) then
								ncall("SCRIPT::_SET_ROBBERY_SAFE_STATE", "h,i32->b", sec_handles["mgr_safe"], 2)
							end
							local tot = math.random(S.manager_safe.loot_min, S.manager_safe.loot_max)
							local each = math.floor(tot / 3)
							local stack_ms = { P.cash_stack_1, P.cash_stack_2, P.cash_stack_3 }
							for i = 1, 3 do
								local lx, ly, lz, lh = Cat.local_to_world(S.manager_safe.lx - 0.5 + (i - 1) * 0.45, S.manager_safe.ly + 0.85, 0.05, 0.0)
								spawn_loot_bundle("safe_" .. tostring(i), "Safe Cash Bundle", "safe", stack_ms[i], lx, ly, lz, lh, if i == 3 then tot - 2 * each else each)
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
end

-- ============================================================================
-- Cashier Cage & Foyer ATM Native Physical Robbery Triggers (from `leonida_casino.luau`)
-- ============================================================================
vise.events.on("vicefix:casino_heist_trigger", function(ev: any)
	if type(ev) ~= "table" then return end
	local P = Cat.MODELS.props
	local S = Cat.SECURITY
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not sec_streamed or active_work or pending_pickup or not G.is_story_mode() then return end
	if ev.target == "cage" then
		local cx, cy, cz = Cat.local_to_world(S.cashier_cage.lx, S.cashier_cage.ly, 0, 0)
		if player_in_reach(ped, cx, cy, cz, 4.0) then trigger_cage_robbery(ped) end
	elseif ev.target == "atm" then
		local pending = loot_bundles.atm_cass
		if (pending and not pending.paid) or State.cooldown_remaining("atm") > 0 then return end
		local atm = nil
		for _, a in ipairs(S.atms) do
			if a.id == ev.atm_id then atm = a; break end
		end
		if not atm then return end
		local ax, ay, az, ah = Cat.local_to_world(atm.lx, atm.ly + 0.65, 0.05, atm.rel_h)
		if not player_in_reach(ped, ax, ay, az, 3.2) then return end
		make_guards_hostile(ped)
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
-- Security Wing Prop & Lethal Killable Guard Streaming + Active Shift Patrols!
-- ============================================================================
local function spawn_casino_guards()
	if guards_spawned then return end
	guards_spawned = true
	table.clear(GUARD_PATROLS)

	for _, gp in ipairs(Cat.SECURITY.guard_posts) do
		local gx, gy, gz, gh = Cat.local_to_world(gp.lx, gp.ly, 0.0, gp.rel_h)
		local patrol_rt: GuardPatrolRt? = nil
		if gp.patrol ~= nil and #gp.patrol > 0 then
			patrol_rt = {
				id = gp.id,
				ped = nil,
				waypoints = gp.patrol,
				wp_idx = 1,
				phase = "dwell",
				timer = 4.5,
				reissue_t = 0.0,
			}
			table.insert(GUARD_PATROLS, patrol_rt :: GuardPatrolRt)
		end

		guard_cast:spawn_async({
			model = gp.model, x = gx, y = gy, z = gz + 0.05, heading = gh,
			snap_ground = false, invincible = false, block_non_temp_events = true,
			mission_entity = true, behavior = "none", tag = "casino_" .. gp.id,
			loadout = NpcDirector.LOADOUTS.POLICE_OFFICER,
		}, function(ped)
			if ped ~= nil and exists(ped) then
				guard_handles[gp.id] = ped
				if patrol_rt ~= nil then patrol_rt.ped = ped end
				ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, gx, gy, gz + 1.0, false, false, false, 0.0)
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, gh)
				local armor = if gp.role == "sec_guard" or gp.role == "patrol_boh" then 95.0
					elseif gp.role == "vip_guard" then 85.0
					else 65.0
				local acc = if gp.role == "sec_guard" or gp.role == "patrol_boh" then 86
					elseif gp.role == "vip_guard" then 82
					else 78
				-- NEVER call Talk.setup_living_npc (which forces invincible=true)!
				configure_lethal_guard(ped, armor, acc)
				ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", ped, SCEN_GUARD, -1, false, 0, gh, false)
				if gp.id == "guard_vip_door" then
					local lo_h, hi_h = handle_to_hex_pair(ped)
					pcall(vise.events.emit, "vicefix:casino_vip_bouncer_ready", { lo = lo_h, hi = hi_h })
				end
			end
		end)
	end
end

local function tick_guard_patrols(dt: number)
	if guards_hostile or alarm_active then return end
	for _, pr in ipairs(GUARD_PATROLS) do
		local ped = pr.ped
		if ped ~= nil and exists(ped) and ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", ped, false) ~= true then
			local wp = pr.waypoints[pr.wp_idx]
			if wp ~= nil then
				local wx, wy, wz, wh = Cat.local_to_world(wp.lx, wp.ly, 0.0, wp.rel_h)
				if pr.phase == "dwell" then
					pr.timer -= dt
					if pr.timer <= 0.0 then
						pr.wp_idx = (pr.wp_idx % #pr.waypoints) + 1
						local nxt = pr.waypoints[pr.wp_idx]
						local nx, ny, nz = Cat.local_to_world(nxt.lx, nxt.ly, 0.0, nxt.rel_h)
						ncall("TASK::CLEAR_PED_TASKS", "h->", ped)
						ncall("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", ped, nx, ny, nz, 1.0, NO_ENTITY, false, 0, -1.0)
						pr.phase = "walk"
						pr.timer = 22.0
						pr.reissue_t = 3.5
					end
				else
					pr.timer -= dt
					pr.reissue_t -= dt
					local gx, gy = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
					if (gx and gy and dist2d(gx, gy, wx, wy) <= 0.95) or pr.timer <= 0.0 then
						pr.phase = "dwell"
						pr.timer = wp.dwell
						ncall("TASK::CLEAR_PED_TASKS", "h->", ped)
						ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", ped, SCEN_GUARD, -1, false, 0, wh, false)
					elseif pr.reissue_t <= 0.0 then
						pr.reissue_t = 3.5
						ncall("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", ped, wx, wy, wz, 1.0, NO_ENTITY, false, 0, -1.0)
					end
				end
			end
		end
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
				ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", hs, job.spec.x, job.spec.y, job.spec.z, false, false, false, 0.0)
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", hs, job.spec.h)
				ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", hs, true)
				ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", hs, not job.spec.destructible)
				sec_handles[job.spec.tag] = hs
				if job.spec.tag == "sec_fuse" then Focus.set_entity("heist_alarm_fuse", hs)
				elseif job.spec.tag == "mgr_safe" then Focus.set_entity("heist_mgr_safe", hs)
				end
				if job.spec.door_id ~= nil then
					local dr = SECURITY_DOORS_BY_ID[job.spec.door_id]
					if dr ~= nil then
						-- Allow shooting the lock to breach door (`HAS_ENTITY_BEEN_DAMAGED_BY_ANY_PED`), while frozen upright on hinges!
						ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", hs, false)
						if job.spec.door_side == "L" then
							dr.left_ent = hs
							Focus.set_entity("heist_door_" .. dr.id, hs)
						else
							dr.right_ent = hs
						end
					end
				end
				if string.sub(job.spec.tag, 1, 5) == "cctv_" then
					local cid = string.sub(job.spec.tag, 6)
					for _, cam in ipairs(CAMERAS_RT) do
						if cam.id == cid then cam.handle = hs; break end
					end
				end
			else
				delete_object_clean(hs)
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
end

-- Physical Security Door Hinged Swing, Shoot-To-Breach & Patrolling Guard Auto-Pass (`CA-02`, `CA-13`)
local function tick_security_doors(dt: number, player_ped: string, px: number, py: number, pz: number)
	if guard_speech_cd > 0.0 then guard_speech_cd = math.max(0.0, guard_speech_cd - dt) end

	-- Killing any security guard drops their Casino Security Keycard for silent unlock at all BOH/Cage doors!
	if not has_security_keycard then
		for _, gped in pairs(guard_handles) do
			if exists(gped) and ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", gped, false) == true then
				has_security_keycard = true
				break
			end
		end
	end

	for _, dr in ipairs(SECURITY_DOORS) do
		-- 1. Shoot-the-lock breach detection on either physical door leaf!
		if dr.locked then
			local shot_l = exists(dr.left_ent) and ncall("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ANY_PED", "h->b", dr.left_ent) == true
			local shot_r = exists(dr.right_ent) and ncall("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ANY_PED", "h->b", dr.right_ent) == true
			if shot_l or shot_r then
				-- Swing away from whichever side the player fired from
				local side = (px - dr.mid_x) * dr.norm_x + (py - dr.mid_y) * dr.norm_y
				unlock_security_door(dr, if side >= 0 then -1 else 1)
				if State.is_alarm_disabled() then
					trigger_silent_breach_response(3, player_ped)
				else
					trigger_casino_alarm(3, player_ped)
				end
			end
		end

		-- 2. Allied patrolling security guards temporarily badge through locked BOH doors cleanly
		if dr.guard_pass_t > 0.0 then
			dr.guard_pass_t = math.max(0.0, dr.guard_pass_t - dt)
		end
		if dr.locked then
			for _, gped in pairs(guard_handles) do
				if exists(gped) and ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", gped, false) ~= true then
					local gx, gy = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", gped, true)
					if gx and gy and dist2d(gx, gy, dr.mid_x, dr.mid_y) <= 2.35 then
						dr.guard_pass_t = 1.6
						break
					end
				end
			end
		end

		-- 3. Physical push-through swinging once unlocked (player walks right up and pushes doors smoothly open!)
		local want_ang = dr.target_open
		if dr.locked then
			want_ang = if dr.guard_pass_t > 0.0 then -1.42 else 0.0
		else
			if math.abs(pz - dr.mid_z) < 2.6 and dist2d(px, py, dr.mid_x, dr.mid_y) <= 1.85 then
				local side = (px - dr.mid_x) * dr.norm_x + (py - dr.mid_y) * dr.norm_y
				dr.target_open = if side >= 0 then -1.48 else 1.48
				want_ang = dr.target_open
			end
		end

		local diff = want_ang - dr.cur_open
		if math.abs(diff) > 0.005 then
			local step = math.clamp(diff, -dt * 4.2, dt * 4.2)
			dr.cur_open += step
			-- Left leaf (+X from left jamb) swings by `+cur_open`; Right leaf (-X from right jamb) mirrors by `-cur_open`!
			if exists(dr.left_ent) then
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", dr.left_ent, (dr.base_h + dr.cur_open) % (math.pi * 2.0))
			end
			if exists(dr.right_ent) then
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", dr.right_ent, (dr.base_h - dr.cur_open) % (math.pi * 2.0))
			end
		end
	end
end

local function tick_bank_security_ai(dt: number, player_ped: string, px: number, py: number, pz: number)
	local cams_offline = State.is_cameras_disabled()
	local armed = ped_has_weapon_drawn(player_ped)
	local shooting = ncall("PED::IS_PED_SHOOTING", "h->b", player_ped) == true

	local a = Cat.ANCHOR
	local dx_a, dy_a = px - a.ox, py - a.oy
	local local_x = dx_a * a.ex + dy_a * a.ey
	local local_y = dx_a * a.nx + dy_a * a.ny
	local inside_casino = (local_x >= 0.4 and local_x <= 53.8 and local_y >= -19.8 and local_y <= 11.4 and math.abs(pz - a.oz) < 3.4)
	local in_restricted = (inside_casino and local_y < -12.3 and local_x <= 26.8)

	-- 1. Gunfire inside/beside Casino -> IMMEDIATE bank alarm + violent guards + wanted stars (audible hearing!)
	if shooting and dist2d(px, py, a.ox + 22.0, a.oy - 8.0) < 62.0 then
		if State.is_alarm_disabled() then
			trigger_silent_breach_response(4, player_ped)
		else
			trigger_casino_alarm(4, player_ped)
		end
	end

	-- 2. Native GTA VI Bank Holdup at Cashier Cage: aiming/showing a weapon at the teller window!
	if inside_casino and armed and not cage_holdup_done then
		local cg = Cat.SECURITY.cashier_cage
		if dist2d(local_x, local_y, cg.lx, cg.ly) <= 5.2 then
			trigger_cage_robbery(player_ped)
		end
	end

	-- 3. LOS-GATED Native Bank Safety Rule: Guards MUST actually SEE weapon/trespassing (`HAS_ENTITY_CLEAR_LOS_TO_ENTITY`)!
	if inside_casino and not guards_hostile then
		local guard_sees_crime = false
		for _, gped in pairs(guard_handles) do
			if exists(gped) and ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", gped, false) ~= true then
				local gx, gy = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", gped, true)
				if gx and gy then
					local dg = dist2d(px, py, gx, gy)
					if (armed and dg <= 22.0) or (in_restricted and dg <= 15.0) then
						local gh = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", gped) or 0.0
						local ang = math.atan2(-(px - gx), py - gy)
						local in_cone = (dg <= 4.5) or (angle_diff_rad(ang, gh) <= 1.32)
						if in_cone and has_clear_los(gped, player_ped) then
							play_guard_native_speech(gped, "guard_warn")
							guard_sees_crime = true
							break
						end
					end
				end
			end
		end
		if guard_sees_crime then
			weapon_sight_meter += dt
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

	-- 4. Silent Physical Sweeping, LOS-GATED & Shootable CCTV Cameras (ZERO wall-hack X-ray, ZERO HUD text!)
	local spotted = false
	for _, cam in ipairs(CAMERAS_RT) do
		if not cam.destroyed and exists(cam.handle) then
			local ch = cam.handle :: string
			if ncall("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ANY_PED", "h->b", ch) == true or
			   (ncall("ENTITY::GET_ENTITY_HEALTH", "h->i32", ch) or 100) <= 0 then
				cam.destroyed = true
			elseif not cams_offline then
				cam.phase += dt * 0.52
				cam.cur_h = (cam.base_h + math.sin(cam.phase) * 0.65) % (math.pi * 2.0)
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ch, cam.cur_h)
				local dc = dist2d(px, py, cam.x, cam.y)
				if inside_casino and dc <= cam.range and (armed or in_restricted) then
					local ang = math.atan2(-(px - cam.x), py - cam.y)
					if angle_diff_rad(ang, cam.cur_h) <= cam.fov_rad and has_clear_los(ch, player_ped) then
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

	-- 5. Keep violent guards locked in lethal combat (never cowering, always killable!)
	if guards_hostile then
		combat_enforce_t += dt
		if combat_enforce_t >= 2.5 then
			combat_enforce_t = 0.0
			ensure_security_rel_group(player_ped, true)
			for _, gped in pairs(guard_handles) do
				if exists(gped) and ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", gped, false) ~= true then
					ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", gped, false)
					if ncall("PED::IS_PED_IN_COMBAT", "h,h->b", gped, player_ped) ~= true then
						engage_guard_violently(gped, player_ped)
					end
				end
			end
		end
	end

end

-- Keep escalation and recovery running after the building streams out.
-- The distance to clear an alarm exceeds the room's unload radius.
local function tick_alarm(dt: number, player_ped: string, d_cas_now: number)
	if alarm_active then
		if sec_streamed and not State.is_alarm_disabled() and d_cas_now < 68.0 then
			set_native_alarm_sirens(true)
			alarm_strobe_phase += dt * 7.5
			local pulse = 0.5 + 0.5 * math.sin(alarm_strobe_phase)
			if pulse > 0.35 then
				local inten = 18.0 * pulse
				for _, stp in ipairs(ALARM_STROBES) do
					ncall("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->",
						stp[1], stp[2], stp[3], 255, 22, 22, 16.0, inten)
				end
			end
		else
			set_native_alarm_sirens(false)
		end

		if not alarm_wanted_applied then
			-- Escalate to 5 stars if lethal firefight kills a security guard during silent breach
			local dead_guards = 0
			for _, gped in pairs(guard_handles) do
				if exists(gped) and ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", gped, false) == true then
					dead_guards += 1
				end
			end
			if dead_guards > 0 then
				alarm_pending_stars = math.max(alarm_pending_stars, 5)
			end
			alarm_grace_left -= dt
			if alarm_grace_left <= 0.0 then
				alarm_wanted_applied = true
				local okw, cur_w = ViseHelpers.get_wanted_level(player_ped)
				local want = math.max(alarm_pending_stars, if okw then cur_w else 0)
				ViseHelpers.set_wanted_level(player_ped, want)
			end
		end
		alarm_cooldown_reset_t -= dt
		if alarm_cooldown_reset_t <= 0.0 and d_cas_now > 120.0 then
			alarm_active = false
			guards_hostile = false
			set_native_alarm_sirens(false)
			ensure_security_rel_group(player_ped, false)
			pcall(vise.events.emit, "vicefix:casino_alarm_state", { active = false })
		end
	end
end

local function despawn_security_world()
	if not sec_streamed then return end
	advance_pickup(0, true)
	sec_streamed = false
	sync_robbery_actions()
	guards_spawned = false
	guards_hostile = false
	cage_holdup_done = false
	sec_focus_registered = false
	safe_cracked = false
	set_native_alarm_sirens(false)
	floor_ready = false
	floor_wait_t = 0.0
	native_robbery_site_id = 0
	active_work = nil
	Focus.clear_all()
	has_security_keycard = false
	clear_all_loot()
	for _, dr in ipairs(SECURITY_DOORS) do
		dr.left_ent = nil; dr.right_ent = nil
		dr.locked = true; dr.cur_open = 0.0; dr.target_open = 0.0; dr.guard_pass_t = 0.0
	end
	for _, job in ipairs(sec_pending) do
		ncall("VISE::_CREATE_RELEASE", "u32->b", job.req_id)
		ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", job.spec.model)
	end
	table.clear(sec_pending)
	for _, h in pairs(sec_handles) do
		delete_object_clean(h)
	end
	table.clear(sec_handles)
	table.clear(sec_spawned_idx)
	table.clear(sec_req_cd)
	table.clear(guard_handles)
	table.clear(GUARD_PATROLS)
	for _, cam in ipairs(CAMERAS_RT) do cam.handle = nil; cam.destroyed = false end
	pcall(function() guard_cast:cleanup() end)
end

-- ============================================================================
-- Main Tick
-- ============================================================================
vise.on_tick(function(dt: number)
	-- P0 FIX: Advance shared heist/security clock + 12-language i18n so fuse-box disables & cooldowns advance!
	State.tick_clock(dt)
	I18n.refresh(dt)
	guard_cast:tick(dt)
	if not G.is_story_mode() then
		if alarm_active then
			alarm_active = false
			pcall(vise.events.emit, "vicefix:casino_alarm_state", { active = false })
		end
		despawn_security_world()
		return
	end
	advance_pickup(dt)
	Focus.tick(dt, pending_pickup ~= nil or active_work ~= nil or G.is_other_ui_active("casino_heist"))

	if sec_boot_grace_t < 6.0 then
		sec_boot_grace_t += dt
		return
	end

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	advance_physical_work(dt, ped)
	if not exists(ped) then return end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	if not (px and py and pz) then return end

	tick_loot_bundles(dt)

	local d_cas = dist2d(px, py, Cat.ANCHOR.ox + 22.0, Cat.ANCHOR.oy - 8.0)
	tick_alarm(dt, ped, d_cas)
	if not sec_streamed and d_cas <= Cat.ANCHOR.STREAM_RADIUS then
		sec_streamed = true
		floor_wait_t = 0.0
		probe_native_robbery_site()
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
			if alarm_active then make_guards_hostile(ped) end
		end
	end
	tick_security_props(dt)
	tick_security_doors(dt, ped, px, py, pz)
	tick_guard_patrols(dt)
	tick_bank_security_ai(dt, ped, px, py, pz)
	sync_robbery_actions()
end)

vise.on_unload(function()
	despawn_security_world()
end)
