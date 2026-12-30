--!strict
-- Leonida Gym Anabolics (4/4 -> 5/5 Strength & Resistance + 5/5 Jason Physique) &
-- Pharmacy Adderall (4/4 -> 5/5 Focus) + First-Time Discovery Host (`scripts/leonida_enhancements.luau`)
--
-- List 4 Items 2, 19, 22, 28:
--   * ZERO invented gameplay UI! 100% native GTA VI `LT`/`RMB` Focus on living Gym Insiders and
--     real in-world Convenience Store / Pharmacy Clerks + full scripted cinematics & Rockstar props.
--   * 10 verified real GTA VI gyms (from `americascommon/gym_gameshapes/all.zmt.xml`).
--   * Both Lucia and Jason can purchase Strength Anabolics (once Strength reaches 4/4 -> 5/5) and
--     Resistance Anabolics (once Resistance/Grit reaches 4/4 -> 5/5).
--   * Creates a genuine 5/5 Anabolic Peak Physique tier for Jason (`ENTITY::_SET_ENTITY_BODY_STATE_HASH`
--     + muscular gait + permanent over-cap strength/stamina/resistance buffs, persisted per protagonist).
--   * Everywhere GTA VI sells medicine (live-scanned Rockstar medicine shelves/bottles + real
--     convenience store clerks across Leonida + verified pharmacy counters), once Focus reaches 4/4,
--     both Lucia and Jason can purchase Adderall -> animated pill-taking cinematic upgrading Focus to 5/5!
--   * Also ticks `leonida_discovery.luau` cleanly every frame so First-Time Discovery slow-mo cards work
--     globally across ViceFix!

local UI = require("ui_kit")
local World = require("world_helpers")
local NpcDirector = require("npc_director")
local Talk = require("leonida_npc_talk")
local Focus = require("leonida_npc_focus")
local G = require("leonida_ui")
local Discovery = require("leonida_discovery")

local ok_gui, GameUI = pcall(function()
	return require("game_ui")
end)

local NO_ENTITY = string.rep("\0", 16)
local WALLET = 0x96F2DE61
local BUCKME = 0x545AA73A
local CAMERA_TYPE = vise.joaat("DEFAULT_SCRIPTED_CAMERA")
local ROT_ZYX = 2

local JASON_HASH = "0xC2EF4E3028B7EF11" -- vise-validate: model-hash
local LUCIA_HASH = "0x0D55AC9A19F4487A" -- vise-validate: model-hash

-- Verified GTA VI 1.0.2.1 gym insider & pharmacist ped models
local MODEL_GYM_MALE   = "0x522BD429401B50A5" -- vise-validate: model-hash (a_m_x_aa_fitness_sport_xxl_mid_00)
local MODEL_GYM_FEMALE = "0x0D4889A68A1D79FB" -- vise-validate: model-hash (a_f_x_aa_fitness_sport_xxl_mid_00)
local MODEL_CLERK_M    = "0x89CE90F5A669ABBC" -- vise-validate: model-hash (s_m_x_aa_shopkeeperconveniencestorefranchise_00)
local MODEL_CLERK_F    = "0xE20B19E5DA026C07" -- vise-validate: model-hash (s_f_x_aa_shopkeeperconveniencestorefranchise_00)

-- Verified GTA VI 1.0.2.1 steroid / syringe / medicine bottle props
local PROP_STEROID_BAG  = "0x4BE895B7477AA36D" -- vise-validate: model-hash (prop_am_com_drugs_steroids_bagged_01a)
local PROP_STEROID_VIAL = "0x54A852B661A0D315" -- vise-validate: model-hash (prop_am_steroidvial_branding_roll_01a)
local PROP_SYRINGE      = "0x509E858FB43CB953" -- vise-validate: model-hash (prop_am_syringe_01a)
local PROP_MED_BOTTLE   = "0x17FC9271F5D5978C" -- vise-validate: model-hash (prop_am_medicine_bottle_08a)

-- Verified GTA VI 1.0.2.1 medicine counter & shelf props (used to detect EVERY medicine shop dynamically!)
local MEDICINE_PROP_HASHES: { string } = {
	"0xF24F4169DAE3D15C", -- vise-validate: model-hash (prop_am_medicine_bottle_01a)
	"0xC448C5E702A0BD52", -- vise-validate: model-hash (prop_am_medicine_bottle_02a)
	"0x768E0179F18476A7", -- vise-validate: model-hash (prop_am_medicine_bottle_03a)
	"0x29AD91BF6D754B20", -- vise-validate: model-hash (prop_am_medicine_bottle_04a)
	"0x17FC9271F5D5978C", -- vise-validate: model-hash (prop_am_medicine_bottle_08a)
	"0x128594027321E3D8", -- vise-validate: model-hash (prop_am_medicine_bottle_abyzmol_01a)
	"0x47F7211BC5A0B267", -- vise-validate: model-hash (prop_am_medicine_bottle_palpirin_01a)
	"0x6227957A273C4403", -- vise-validate: model-hash (prop_am_medicine_pack_01a)
	"0x562E521565511FEB", -- vise-validate: model-hash (prop_am_medicine_pack_02a)
	"0xC96A27748A25CD8D", -- vise-validate: model-hash (prop_am_medicine_pack_03a)
	"0xCC617DB9B5C97D45", -- vise-validate: model-hash (prop_am_medicine_row_01a)
	"0x30415466DF7C2062", -- vise-validate: model-hash (prop_am_medicine_row_02a)
	"0x421E8486DF269E00", -- vise-validate: model-hash (prop_am_medicine_row_03a)
	"0x18E1F5D1DF89F49B", -- vise-validate: model-hash (prop_am_medicine_row_04a)
	"0x43250C8F5DC77817", -- vise-validate: model-hash (sn34_hsp1b_pharmacy_desk)
}

-- Verified GTA VI 1.0.2.1 pill-taking & handoff animation dictionaries
local DICT_PILLS_MALE   = vise.joaat("ambient@iteminteraction@take@pills@male@slow@rh")
local DICT_PILLS_FEMALE = vise.joaat("ambient@iteminteraction@scenarios@lean@rail@front@take@pills@righthand@storyped@female")
local CLIP_PILLS_TAKE   = vise.joaat("take_pills")
local CLIP_PILLS_ALT    = vise.joaat("base")

-- Verified GTA VI 1.0.2.1 `pedattributes.zmt` enum IDs:
--   0 = Health, 1 = Stamina, 2 = Focus/Special, 19 = STRENGTH (0..100), 20 = GRIT/RESISTANCE (0..100), 21 = FOCUS (0..100)
local ATTR_HEALTH     = 0
local ATTR_STAMINA    = 1
local ATTR_SPECIAL    = 2
local ATTR_STRENGTH   = 19
local ATTR_RESISTANCE = 20
local ATTR_FOCUS      = 21

-- Pricing
local PRICE_ANABOLICS_STR = 4500
local PRICE_ANABOLICS_RES = 4500
local PRICE_ADDERALL      = 2800
local PRICE_VYVANSE       = 2800

-- 10 verified real GTA VI Gyms (from `americascommon/gym_gameshapes/all.zmt.xml`)
type GymDef = {
	id: string, name: string, npc_name: string, model: string,
	x: number, y: number, z: number, h: number,
}
local GYMS: { GymDef } = {
	{ id = "gym_muscle_beach", name = "Muscle Beach Outdoor Gym", npc_name = "Coach Dante", model = MODEL_GYM_MALE,   x = 2009.20, y = 410.19,   z = 4.09,  h = 2.40 },
	{ id = "gym_ocean_beach",  name = "Ocean Beach Fitness",      npc_name = "Marcus Vega", model = MODEL_GYM_MALE,   x = 1907.78, y = 1595.55,  z = 13.94, h = 4.20 },
	{ id = "gym_vice_north",   name = "Vice Beach Athletic",      npc_name = "Coach Rico",  model = MODEL_GYM_MALE,   x = 1434.99, y = 1752.75,  z = 13.47, h = 1.60 },
	{ id = "gym_north_beach",  name = "North Beach Iron",         npc_name = "Sasha",       model = MODEL_GYM_FEMALE, x = 1460.50, y = 2650.57,  z = 23.75, h = 0.85 },
	{ id = "gym_south_beach",  name = "South Beach Gym",          npc_name = "Devon",       model = MODEL_GYM_MALE,   x = 1607.56, y = 390.04,   z = 4.81,  h = 5.40 },
	{ id = "gym_little_cuba",  name = "Little Cuba Ironworks",    npc_name = "Mateo",       model = MODEL_GYM_MALE,   x = -825.50, y = -558.02,  z = 1.97,  h = 3.10 },
	{ id = "gym_downtown",     name = "Ajax Downtown Gym",        npc_name = "Ray",         model = MODEL_GYM_MALE,   x = -1053.78, y = -1269.62, z = 41.00, h = 4.35 },
	{ id = "gym_north_canal",  name = "North Canal Fitness",      npc_name = "Toby",        model = MODEL_GYM_MALE,   x = -357.79, y = 1511.14,  z = 3.42,  h = 2.75 },
	{ id = "gym_key_lento",    name = "Key Lento Fitness",        npc_name = "Beto",        model = MODEL_GYM_MALE,   x = -2356.59, y = -5517.95, z = 4.94,  h = 1.20 },
	{ id = "gym_gellhorn",     name = "Port Gellhorn Gym",        npc_name = "Kev",         model = MODEL_GYM_MALE,   x = -5326.79, y = 3472.22,  z = 65.84, h = 3.80 },
}

-- Verified major GTA VI Convenience Stores & Medicine Counters (from `script.rpf/parseddata_final.rpf/convenience_*`)
-- PLUS dynamic detection works at ALL 71+ convenience stores, drugstores & hospital pharmacies across the map!
type MedShopDef = {
	id: string, name: string, x: number, y: number, z: number, h: number,
}
local MED_SHOPS: { MedShopDef } = {
	{ id = "med_sb_33",  name = "Ocean Beach Pharmacy & Mart", x = 1800.35,  y = 43.30,    z = 2.50,  h = 1.50 },
	{ id = "med_dn_11",  name = "Downtown Medicine & Mart",    x = -899.48,  y = 103.69,   z = 10.98, h = -1.76 },
	{ id = "med_nm_08",  name = "North Midtown Convenience",   x = -422.46,  y = 1631.33,  z = 2.98,  h = -2.67 },
	{ id = "med_ky_46",  name = "Key Lento Drug & Mart",       x = -2804.72, y = -6301.05, z = 3.42,  h = 0.80 },
	{ id = "med_tw4_31", name = "Capri Pharmacy & Supplies",   x = -6536.29, y = -183.78,  z = 8.43,  h = 2.10 },
}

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

local function local_ground_z(x: number, y: number, ref_z: number): number?
	local oz, on = buffer.create(16), buffer.create(16)
	for _, dz in ipairs({ 1.6, 0.8 }) do
		if ncall("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", x, y, ref_z + dz, oz, on) == true then
			local z = buffer.readf32(oz, 0)
			if z == z and math.abs(z - ref_z) <= 2.4 then return z end
		end
	end
	return nil
end

local function point_rot(cx: number, cy: number, cz: number, tx: number, ty: number, tz: number): (number, number)
	local dx, dy, dz = tx - cx, ty - cy, tz - cz
	local horiz = math.max(0.05, math.sqrt(dx * dx + dy * dy))
	return math.atan2(dz, horiz), math.atan2(-dx, dy)
end

local function play_snd(name: string)
	if UI.hooks and UI.hooks.sound then pcall(UI.hooks.sound, name) end
end

local function notice(title: string, body: string)
	if ok_gui and type(GameUI) == "table" and type(GameUI.notice) == "function" then
		pcall(GameUI.notice, "tip", title, body, { seconds = 5 })
	elseif ok_gui and type(GameUI) == "table" and type(GameUI.hint) == "function" then
		pcall(GameUI.hint, title, body, 5)
	end
end

local function get_money(bucket: number): number
	local v = ncall("VISE::_ADD_CASH", "u32,i64->i64", bucket, 0)
	return if type(v) == "number" and v == v then math.max(0, math.floor(v)) else 0
end

local function charge_player(amount: number): boolean
	if amount <= 0 then return true end
	if get_money(WALLET) >= amount then
		ncall("VISE::_ADD_CASH", "u32,i64->i64", WALLET, -amount)
		return true
	end
	if get_money(BUCKME) >= amount then
		ncall("VISE::_ADD_CASH", "u32,i64->i64", BUCKME, -amount)
		return true
	end
	return false
end

local function current_protagonist(): ("jason" | "lucia")
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) then
		local m = tostring(ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", ped) or "")
		if string.upper(m) == string.upper(LUCIA_HASH) then return "lucia" end
	end
	return "jason"
end

-- ---------------------------------------------------------------------------
-- Persistent Per-Protagonist 5/5 Enhancement State (`vise.storage`)
-- ---------------------------------------------------------------------------
type CharState = {
	strength_5: boolean,
	resistance_5: boolean,
	focus_5: boolean,
}
local state: { [string]: CharState } = {
	jason = { strength_5 = false, resistance_5 = false, focus_5 = false },
	lucia = { strength_5 = false, resistance_5 = false, focus_5 = false },
}

do
	local saved = vise.storage.get("enhancements_v1")
	if type(saved) == "table" then
		for _, who in ipairs({ "jason", "lucia" }) do
			if type(saved[who]) == "table" then
				state[who].strength_5 = saved[who].strength_5 == true
				state[who].resistance_5 = saved[who].resistance_5 == true
				state[who].focus_5 = saved[who].focus_5 == true
			end
		end
	end
end

local function save_state()
	pcall(vise.storage.set, "enhancements_v1", state)
end

-- Read live GTA VI 4/4 natural stat eligibility using real `ATTRIBUTE::GET_ATTRIBUTE_RANK`
local function read_attr_tier4(ped: string, primary_id: number, fallback_id: number): number
	local r1 = ncall("ATTRIBUTE::GET_ATTRIBUTE_RANK", "h,i32->i32", ped, primary_id)
	local r2 = ncall("ATTRIBUTE::GET_ATTRIBUTE_RANK", "h,i32->i32", ped, fallback_id)
	local best_tier = 0
	for _, r in ipairs({ r1, r2 }) do
		if type(r) == "number" then
			if r >= 75 then
				best_tier = math.max(best_tier, 4) -- 0..100 table (`0x5004A98C`): 75..100 = Tier 4/4
			elseif r >= 4 and r <= 12 then
				best_tier = math.max(best_tier, 4) -- 0..4 / 0..9 rank table: >= 4 = Tier 4/4
			elseif r >= 50 then
				best_tier = math.max(best_tier, 3)
			elseif r >= 25 then
				best_tier = math.max(best_tier, 2)
			elseif r > 0 then
				best_tier = math.max(best_tier, math.min(3, r))
			end
		end
	end
	return best_tier
end

local function is_strength_4(ped: string): boolean
	return read_attr_tier4(ped, ATTR_STRENGTH, ATTR_STAMINA) >= 4
end

local function is_resistance_4(ped: string): boolean
	return read_attr_tier4(ped, ATTR_RESISTANCE, ATTR_HEALTH) >= 4
end

local function is_focus_4(ped: string): boolean
	return read_attr_tier4(ped, ATTR_FOCUS, ATTR_SPECIAL) >= 4
end

-- ---------------------------------------------------------------------------
-- Apply Permanent 5/5 Buffs & Custom 5/5 Jason Anabolic Physique Tier
-- ---------------------------------------------------------------------------
local last_applied_ped = ""
local last_applied_sig = ""
local focus_tick_acc = 0.0

local function apply_5_of_5_effects(ped: string, who: "jason" | "lucia", force: boolean)
	if not exists(ped) or not G.is_story_mode() then return end
	local st = state[who]
	local sig = who .. ":" .. (if st.strength_5 then "1" else "0") .. (if st.resistance_5 then "1" else "0") .. (if st.focus_5 then "1" else "0")
	if not force and last_applied_ped == ped and last_applied_sig == sig then return end
	last_applied_ped = ped
	last_applied_sig = sig

	if st.strength_5 then
		ncall("ATTRIBUTE::SET_ATTRIBUTE_BASE_RANK", "h,i32,i32->", ped, ATTR_STRENGTH, 100)
		ncall("ATTRIBUTE::SET_ATTRIBUTE_BASE_RANK", "h,i32,i32->", ped, ATTR_STAMINA, 10)
		ncall("PED::_SET_STAMINA_RECHARGE_MULTIPLIER", "h,f32->", ped, 1.55)
		ncall("PED::_SET_STAMINA_DEPLETION_MULTIPLIER", "h,f32->", ped, 0.68)
		ncall("PLAYER::_SET_PLAYER_STAMINA_BOOST_ACTIVE", "i32,b->", 0, true)

		-- Custom 5/5 Jason Physique Tier: peak muscular Rockstar body state + muscle gait
		if who == "jason" then
			ncall("ENTITY::_SET_ENTITY_BODY_STATE_HASH", "h,u32->", ped, vise.joaat("heavy_muscular"))
			ncall("ENTITY::_SET_ENTITY_BODY_STATE_HASH", "h,u32->", ped, vise.joaat("ripped_shredded"))
		else
			-- Lucia 5/5 athletic muscular tone
			ncall("ENTITY::_SET_ENTITY_BODY_STATE_HASH", "h,u32->", ped, vise.joaat("muscular"))
		end
	end

	if st.resistance_5 then
		ncall("ATTRIBUTE::SET_ATTRIBUTE_BASE_RANK", "h,i32,i32->", ped, ATTR_RESISTANCE, 100)
		ncall("ATTRIBUTE::SET_ATTRIBUTE_BASE_RANK", "h,i32,i32->", ped, ATTR_HEALTH, 10)
		local cur_max = ncall("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", ped) or 200
		if type(cur_max) == "number" and cur_max < 260 then
			ncall("ENTITY::SET_ENTITY_MAX_HEALTH", "h,i32->", ped, 260)
			ncall("PED::SET_PED_MAX_HEALTH", "h,i32->", ped, 260)
		end
		ncall("PED::_SET_MAX_HEALTH_RECHARGE_PERCENT", "h,f32->", ped, 0.78)
		ncall("PLAYER::_SET_AI_PLAYER_DEFENSE_MODIFIER_AGAINST_AI", "i32,f32->", 0, 1.35)
		ncall("PLAYER::_SET_PLAYER_STAMINA_BOOST_ACTIVE", "i32,b->", 0, true)
	end

	if st.focus_5 then
		ncall("ATTRIBUTE::SET_ATTRIBUTE_BASE_RANK", "h,i32,i32->", ped, ATTR_FOCUS, 100)
		ncall("ATTRIBUTE::SET_ATTRIBUTE_BASE_RANK", "h,i32,i32->", ped, ATTR_SPECIAL, 10)
		ncall("PLAYER::_SET_PLAYER_SPECIAL_ABILITY_BOOST_ACTIVE", "i32,b->", 0, true)
		ncall("PLAYER::_SET_PLAYER_SPECIAL_ABILITY_PARAMS", "i32,f32,f32,f32->", 0, 1.45, 0.65, 1.50)
	end
end

-- ---------------------------------------------------------------------------
-- Full In-World Cinematic Engine (Gym Anabolics + Pharmacy Adderall!)
-- ---------------------------------------------------------------------------
type EnhanceCin = {
	kind: string, -- "anabolics_str" | "anabolics_res" | "adderall"
	who: "jason" | "lucia",
	npc: string?,
	npc_name: string,
	cam: number?,
	props: { string },
	anim_dict: number?,
	phase: string, -- "setup" | "handoff" | "take" | "surge"
	timer: number,
	target_pos: { x: number, y: number, z: number },
}
local active_cin: EnhanceCin? = nil

local function play_scripted_anim(ent: string, dict_hash: number, clip_hash: number, dur_ms: number)
	if not exists(ent) then return end
	local params = buffer.create(0x90)
	buffer.writeu32(params, 0x08, dict_hash)
	buffer.writeu32(params, 0x0C, clip_hash)
	buffer.writef32(params, 0x10, 0.0)
	buffer.writef32(params, 0x14, 1.0)
	buffer.writef32(params, 0x18, 1.0)
	buffer.writef32(params, 0x20, 0.22)
	buffer.writef32(params, 0x24, 0.28)
	buffer.writei32(params, 0x28, dur_ms)
	buffer.writef32(params, 0x50, -1.0)
	buffer.writeu8(params, 0x88, 0)
	ncall("TASK::PLAY_ENTITY_SCRIPTED_ANIM", "h,sbuf->", ent, params)
end

local function spawn_cin_prop(model_hash: string, x: number, y: number, z: number): string?
	ncall("STREAMING::REQUEST_MODEL", "u64->", model_hash)
	local obj = ncall("OBJECT::CREATE_OBJECT_NO_OFFSET", "u64,v3,b,b,b->h", model_hash, x, y, z, false, false, false)
	if exists(obj) then
		ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", obj, true, true)
		return obj :: string
	end
	return nil
end

local function finish_cinematic()
	local c = active_cin
	if c == nil then return end
	active_cin = nil
	if c.cam ~= nil then
		ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, true, 550, true, false, 0)
		ncall("CAMERA::DESTROY_CAM", "i32,b->", c.cam, false)
	end
	for _, pr in ipairs(c.props) do
		if exists(pr) then
			ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", pr, false)
			ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", pr, 0.0, 0.0, -350.0, false, false, false, 0)
			ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", pr)
		end
	end
	if c.anim_dict ~= nil then
		ncall("STREAMING::REMOVE_ANIM_DICT", "u32->", c.anim_dict)
	end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) then
		ncall("TASK::CLEAR_PED_TASKS", "h->", ped)
		apply_5_of_5_effects(ped, c.who, true)
		G.start_bar_refill(nil, true, 1.35)
		if c.kind == "adderall" or c.kind == "vyvanse" then
			ncall("PLAYER::_SET_PLAYER_SPECIAL_ABILITY_METER", "i32,f32->", 0, 100.0)
		end
	end
	G.end_safe_scene("enhance_cin")
	G.ui_release("enhance_cin")
end

local function start_enhancement_cinematic(kind: string, npc: string?, npc_name: string)
	if active_cin ~= nil or G.is_other_ui_active("enhance_cin") then return end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	if not (px and py and pz) then return end

	local who = current_protagonist()
	local st = state[who]
	local is_focus_rx = (kind == "adderall" or kind == "vyvanse")
	local rx_name = if kind == "vyvanse" then "Vyvanse" else "Adderall"
	local price = if kind == "adderall" then PRICE_ADDERALL
		elseif kind == "vyvanse" then PRICE_VYVANSE
		elseif kind == "anabolics_res" then PRICE_ANABOLICS_RES
		else PRICE_ANABOLICS_STR

	if not charge_player(price) then
		Talk.speak(npc, npc_name, "street_auto", "bye",
			if is_focus_rx
				then "Cash or BuckMe only — come back when you've got $" .. tostring(price) .. " for the " .. rx_name .. "."
				else "Good gear isn't cheap. Come back when you've got $" .. tostring(price) .. ".",
			3600)
		play_snd("back")
		return
	end

	-- Persist 5/5 upgrade permanently for active protagonist!
	if kind == "anabolics_str" then
		st.strength_5 = true
	elseif kind == "anabolics_res" then
		st.resistance_5 = true
	else
		st.focus_5 = true
	end
	save_state()

	if not G.ui_acquire("enhance_cin", "cinematic") then return end
	G.begin_safe_scene("enhance_cin", "scene")

	local tx, ty, tz = px, py, pz
	if exists(npc) then
		local nx, ny, nz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", npc, true)
		if nx and ny and nz then
			tx, ty, tz = nx, ny, nz
			-- Face each other cleanly
			local h_p = math.atan2(-(nx - px), ny - py)
			local h_n = math.atan2(-(px - nx), py - ny)
			ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, h_p)
			ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", npc, h_n)
		end
	end

	-- Two-shot Rockstar over-the-shoulder framing
	local mx, my, mz = (px + tx) * 0.5, (py + ty) * 0.5, (pz + tz) * 0.5 + 1.28
	local dx, dy = tx - px, ty - py
	local d = math.max(0.8, math.sqrt(dx * dx + dy * dy))
	local ux, uy = dx / d, dy / d
	local cx = mx - uy * 2.15 - ux * 0.45
	local cy = my + ux * 2.15 - uy * 0.45
	local cz = mz + 0.25
	local pitch, yaw = point_rot(cx, cy, cz, mx, my, mz)
	local cam = ncall("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
		CAMERA_TYPE, cx, cy, cz, pitch, 0.0, yaw, 42.0, true, ROT_ZYX)
	if type(cam) == "number" and cam ~= 0 then
		ncall("CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, true)
		ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 480, true, false, 0)
	else
		cam = nil
	end

	local dict = if who == "lucia" then DICT_PILLS_FEMALE else DICT_PILLS_MALE
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", dict)

	local props: { string } = {}
	if is_focus_rx then
		local b = spawn_cin_prop(PROP_MED_BOTTLE, mx, my, pz + 0.95)
		if b ~= nil then table.insert(props, b) end
		Talk.speak(npc, npc_name, "local_realty", "buy",
			if kind == "vyvanse"
				then (if who == "lucia"
					then "Here's your Vyvanse — smooth extended-release focus past 4/4. Keep it quiet and drink water."
					else "Pharmaceutical Vyvanse, straight from the locked cabinet. Takes your clarity cleanly past natural limits.")
				else (if who == "lucia"
					then "Here — pharmaceutical-grade Adderall tabs. Keep it under your hat and stay hydrated."
					else "Top-shelf prescription Adderall. One bottle takes your clarity past anything natural."),
			4200)
	else
		local bag = spawn_cin_prop(PROP_STEROID_BAG, mx, my, pz + 0.95)
		if bag ~= nil then table.insert(props, bag) end
		local vial = spawn_cin_prop(PROP_STEROID_VIAL, mx + 0.12, my, pz + 0.96)
		if vial ~= nil then table.insert(props, vial) end
		local syr = spawn_cin_prop(PROP_SYRINGE, mx - 0.12, my, pz + 0.96)
		if syr ~= nil then table.insert(props, syr) end
		local line = if kind == "anabolics_res"
			then (if who == "lucia"
				then "Bull Gator recovery cycle. You've already maxed your natural grit — this pushes your resistance past the 4/4 ceiling."
				else "Pure Bull Gator stack. You hit 4/4 natural — this cycle takes your conditioning straight to 5/5.")
			else (if who == "lucia"
				then "Clean underground cycle. You maxed out natural at 4/4 — welcome to level 5 power."
				else "Welcome to the 5/5 club, brother. Pure Bull Gator cycle — you're about to pack on serious mass and power.")
		Talk.speak(npc, npc_name, "street_auto", "buy", line, 4600)
	end

	play_snd("select")
	active_cin = {
		kind = kind,
		who = who,
		npc = npc,
		npc_name = npc_name,
		cam = if type(cam) == "number" then cam else nil,
		props = props,
		anim_dict = dict,
		phase = "handoff",
		timer = 0.0,
		target_pos = { x = px, y = py, z = pz },
	}
end

-- ---------------------------------------------------------------------------
-- Living Gym Insiders & Dynamic Medicine Shop Clerks (`LT`/`RMB` Focus!)
-- ---------------------------------------------------------------------------
local npc_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })
local gym_spawned: { [string]: boolean } = {}
local gym_handles: { [string]: string } = {}
local gym_focused: { [string]: boolean } = {}

local med_handles: { [string]: string } = {}
local med_spawned: { [string]: boolean } = {}
local dyn_med_id: string? = nil
local dyn_med_ped: string? = nil

local function register_gym_focus(gym: GymDef, ped: string)
	if not exists(ped) then return end
	local fid = "enh_" .. gym.id
	Focus.register({
		id = fid,
		entity = ped,
		name = gym.npc_name,
		role = gym.name,
		max_dist = 7.0,
		actions = function(): { Focus.FocusAction }
			local pl = ncall("PLAYER::PLAYER_PED_ID", "->h")
			local who = current_protagonist()
			local st = state[who]
			local str4 = exists(pl) and is_strength_4(pl :: string)
			local res4 = exists(pl) and is_resistance_4(pl :: string)

			local acts: { Focus.FocusAction } = {
				{
					label = "Talk",
					on_press = function()
						if st.strength_5 and st.resistance_5 then
							Talk.speak(ped, gym.npc_name, "street_auto", "greet",
								if who == "lucia"
									then "Looking lethal at 5/5. Nobody in Vice City can match your output now."
									else "Absolute unit, man. That 5/5 physique turns heads the second you walk in.",
								4200)
						elseif str4 or res4 then
							Talk.speak(ped, gym.npc_name, "street_auto", "greet",
								if who == "lucia"
									then "You've hit the 4/4 natural wall. If you want to break into 5/5, I've got clean underground anabolics right here."
									else "Saw you maxing the rack at 4/4. Ready to go beyond natural? I've got the real Bull Gator gear on me.",
								4600)
						else
							Talk.speak(ped, gym.npc_name, "street_auto", "greet",
								if who == "lucia"
									then "Keep hitting the weights and cardio until you max out at 4/4 — then come see me for the serious stuff."
									else "Put in the work until Strength or Resistance hits 4/4 natural, brother. Then we talk 5/5 gear.",
								4400)
						end
					end,
				},
			}

			if not st.strength_5 then
				table.insert(acts, {
					label = if str4 then string.format("Buy Strength Anabolics ($%d)", PRICE_ANABOLICS_STR) else "Strength Anabolics (Needs 4/4 Strength)",
					enabled = str4,
					on_press = function()
						if not str4 then
							Talk.speak(ped, gym.npc_name, "street_auto", "bye", "Max your natural Strength to 4/4 first — then I'll hook you up with 5/5 gear.", 3800)
							return
						end
						start_enhancement_cinematic("anabolics_str", ped, gym.npc_name)
					end,
				})
			end

			if not st.resistance_5 then
				table.insert(acts, {
					label = if res4 then string.format("Buy Resistance Anabolics ($%d)", PRICE_ANABOLICS_RES) else "Resistance Anabolics (Needs 4/4 Resistance)",
					enabled = res4,
					on_press = function()
						if not res4 then
							Talk.speak(ped, gym.npc_name, "street_auto", "bye", "Get your natural Resistance up to 4/4 first before running a recovery cycle.", 3800)
							return
						end
						start_enhancement_cinematic("anabolics_res", ped, gym.npc_name)
					end,
				})
			end

			return acts
		end,
	})
	gym_focused[gym.id] = true
end

local function register_pharmacy_focus(fid: string, shop_name: string, clerk_ped: string)
	if not exists(clerk_ped) then return end
	Focus.register({
		id = fid,
		entity = clerk_ped,
		name = "Pharmacist",
		role = shop_name,
		max_dist = 6.5,
		actions = function(): { Focus.FocusAction }
			local pl = ncall("PLAYER::PLAYER_PED_ID", "->h")
			local who = current_protagonist()
			local st = state[who]
			local foc4 = exists(pl) and is_focus_4(pl :: string)

			local acts: { Focus.FocusAction } = {
				{
					label = "Ask About Medicine",
					on_press = function()
						if st.focus_5 then
							Talk.speak(clerk_ped, "Pharmacist", "local_realty", "greet",
								"Your 5/5 focus prescription is already active — mind sharp as glass.", 3600)
						elseif foc4 then
							Talk.speak(clerk_ped, "Pharmacist", "local_realty", "greet",
								if who == "lucia"
									then "Since your natural focus is already at 4/4, I keep pharmaceutical Adderall and Vyvanse behind the counter for $2,800."
									else "You've maxed out natural focus at 4/4. I've got real Adderall or Vyvanse behind the counter if you want level 5.",
								4500)
						else
							Talk.speak(clerk_ped, "Pharmacist", "local_realty", "greet",
								"Over-the-counter painkillers are on the rack. Prescription Adderall and Vyvanse only work safely once your natural Focus hits 4/4.", 4400)
						end
					end,
				},
			}

			if not st.focus_5 then
				table.insert(acts, {
					label = if foc4 then string.format("Buy Adderall ($%d)", PRICE_ADDERALL) else "Buy Adderall (Needs 4/4 Focus)",
					enabled = foc4,
					on_press = function()
						if not foc4 then
							Talk.speak(clerk_ped, "Pharmacist", "local_realty", "bye", "Build your natural Focus to 4/4 first, then come back for Adderall.", 3800)
							return
						end
						start_enhancement_cinematic("adderall", clerk_ped, "Pharmacist")
					end,
				})
				table.insert(acts, {
					label = if foc4 then string.format("Buy Vyvanse ($%d)", PRICE_VYVANSE) else "Buy Vyvanse (Needs 4/4 Focus)",
					enabled = foc4,
					on_press = function()
						if not foc4 then
							Talk.speak(clerk_ped, "Pharmacist", "local_realty", "bye", "Build your natural Focus to 4/4 first, then come back for Vyvanse.", 3800)
							return
						end
						start_enhancement_cinematic("vyvanse", clerk_ped, "Pharmacist")
					end,
				})
			end

			return acts
		end,
	})
end

-- Dynamic scanner: detects ANY real GTA VI convenience store / pharmacy selling medicine anywhere on the map!
local function scan_dynamic_medicine_shop(px: number, py: number, pz: number)
	local near_med_prop = false
	for _, h in ipairs(MEDICINE_PROP_HASHES) do
		local obj = ncall("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", px, py, pz, 9.5, h, 0, false)
		if exists(obj) then
			near_med_prop = true
			break
		end
	end
	if not near_med_prop then
		if dyn_med_id ~= nil then
			Focus.unregister(dyn_med_id)
			dyn_med_id = nil
			dyn_med_ped = nil
		end
		return
	end

	-- Adopt the real Rockstar clerk ped inside this medicine shop!
	local best_clerk: string? = nil
	local best_d = 12.0
	local pl = ncall("PLAYER::PLAYER_PED_ID", "->h")
	for _, p in ipairs(World.get_all_peds()) do
		if exists(p) and p ~= pl and ncall("PED::IS_PED_HUMAN", "h->b", p) == true and ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", p, false) ~= true then
			local nx, ny, nz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", p, true)
			if nx and ny and nz and math.abs(nz - pz) < 2.6 then
				local d = dist2d(px, py, nx, ny)
				if d < best_d then
					local mdl = string.upper(tostring(ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", p) or ""))
					if mdl == string.upper(MODEL_CLERK_M) or mdl == string.upper(MODEL_CLERK_F) or d < 5.5 then
						best_d = d
						best_clerk = p
					end
				end
			end
		end
	end

	if best_clerk ~= nil then
		if dyn_med_ped ~= best_clerk then
			if dyn_med_id ~= nil then Focus.unregister(dyn_med_id) end
			dyn_med_id = "enh_dyn_pharmacy"
			dyn_med_ped = best_clerk
			register_pharmacy_focus(dyn_med_id :: string, "Pharmacy & Medicine Counter", best_clerk)
			Discovery.trigger({
				id = "vicefix_pharmacy_adderall",
				kicker = "FIRST DISCOVERY  ·  PHARMACY",
				title = "ADDERALL & VYVANSE (5/5 FOCUS)",
				body = "Anywhere medicine is sold across Leonida, focus on the clerk with LT / RMB. Once your Focus reaches 4/4 naturally, you can buy Adderall or Vyvanse to push Focus permanently to 5/5.",
				footer = "UNLOCKS AT 4/4 FOCUS  ·  $2,800",
				look_at = { x = px, y = py, z = pz },
			})
		end
	end
end

-- ---------------------------------------------------------------------------
-- Main Tick Loop
-- ---------------------------------------------------------------------------
local scan_t = 0.0
local tether_t = 0.0

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	if not vise.native.available() then return end

	if ok_gui and type(GameUI) == "table" and type(GameUI.update) == "function" then
		pcall(GameUI.update)
	end
	G.tick_bar_refill(step)
	Discovery.tick(step)
	Talk.tick(step)
	npc_cast:tick(step)

	if not G.is_story_mode() then
		UI.tick(step)
		return
	end

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then
		UI.tick(step)
		return
	end
	local who = current_protagonist()
	apply_5_of_5_effects(ped :: string, who, false)

	-- Focus 5/5 passive: slower drain + faster natural recharge when active/idle
	if state[who].focus_5 then
		focus_tick_acc += step
		if focus_tick_acc >= 0.45 then
			focus_tick_acc = 0.0
			if ncall("PLAYER::IS_SPECIAL_ABILITY_ACTIVE", "i32->b", 0) == true then
				ncall("PLAYER::_CHANGE_PED_SPECIAL_ABILITY_METER", "h,f32->", ped, 1.35)
			else
				ncall("PLAYER::_CHANGE_PED_SPECIAL_ABILITY_METER", "h,f32->", ped, 0.85)
			end
		end
	end

	-- Advance active Anabolics / Adderall cinematic
	if active_cin ~= nil then
		local c = active_cin
		G.ui_heartbeat("enhance_cin")
		G.tick_safe_scene()
		c.timer += step

		if c.phase == "handoff" and c.timer >= 1.25 then
			c.phase = "take"
			c.timer = 0.0
			if c.anim_dict ~= nil and ncall("STREAMING::HAS_ANIM_DICT_LOADED", "u32->b", c.anim_dict) == true then
				play_scripted_anim(ped :: string, c.anim_dict, CLIP_PILLS_TAKE, 2400)
			else
				ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->",
					ped, 0x68AA60CB, 2400, true, 0, -1.0, false)
			end
		elseif c.phase == "take" and c.timer >= 2.25 then
			c.phase = "surge"
			c.timer = 0.0
			apply_5_of_5_effects(ped :: string, c.who, true)
			play_snd("select")
			if c.kind == "anabolics_str" then
				notice("STRENGTH 5 / 5 UNLOCKED",
					if c.who == "jason"
						then "Jason's 5/5 Anabolic Peak physique is now active — maximum power, muscle mass, and stamina."
						else "Lucia's Strength is now permanently upgraded to 5/5.")
			elseif c.kind == "anabolics_res" then
				notice("RESISTANCE 5 / 5 UNLOCKED", "Max health, damage resistance, and stamina recovery permanently boosted to 5/5.")
			elseif c.kind == "vyvanse" then
				notice("FOCUS 5 / 5 UNLOCKED", "Vyvanse activated — Focus capacity, steady duration, and recharge permanently upgraded to 5/5.")
			else
				notice("FOCUS 5 / 5 UNLOCKED", "Adderall activated — Focus capacity, duration, and recharge permanently upgraded to 5/5.")
			end
		elseif c.phase == "surge" and c.timer >= 1.35 then
			finish_cinematic()
		end

		Focus.tick(step, true)
		UI.tick(step)
		return
	end

	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	if not (px and py and pz) then
		UI.tick(step)
		return
	end

	scan_t -= step
	tether_t -= step
	local do_tether = tether_t <= 0
	if do_tether then tether_t = 3.0 end

	if scan_t <= 0 then
		scan_t = 0.65

		-- 1. Stream & maintain Gym Insiders at all 10 real Rockstar gyms
		for _, gym in ipairs(GYMS) do
			local d = dist2d(px, py, gym.x, gym.y)
			if d < 18.0 and not Discovery.has_seen("vicefix_gym_anabolics") then
				Discovery.trigger({
					id = "vicefix_gym_anabolics",
					kicker = "FIRST DISCOVERY  ·  GYM INSIDER",
					title = "UNDERGROUND ANABOLICS (5/5)",
					body = "Focus on gym insiders with LT / RMB at any gym across Leonida. Once Jason or Lucia reaches 4/4 Strength or 4/4 Resistance naturally, you can buy underground anabolics to push past the limit to 5/5 — unlocking Jason's 5/5 peak physique.",
					footer = "4/4 -> 5/5 STRENGTH & RESISTANCE",
					look_at = { x = gym.x, y = gym.y, z = gym.z },
				})
			end
			if d < 58.0 and not gym_spawned[gym.id] then
				local gz = local_ground_z(gym.x, gym.y, gym.z) or gym.z
				gym_spawned[gym.id] = true
				npc_cast:spawn_async({
					model = gym.model, x = gym.x, y = gym.y, z = gz,
					heading = gym.h, snap_ground = false, invincible = true,
					block_non_temp_events = true, mission_entity = true, behavior = "none", tag = gym.id,
				}, function(np, _err)
					if np ~= nil and exists(np) then
						gym_handles[gym.id] = np
						Talk.setup_living_npc(np, Talk.SCENARIOS.ARMS_CROSSED, gym.h)
						register_gym_focus(gym, np)
					else
						gym_spawned[gym.id] = false
					end
				end)
			elseif d < 55.0 and do_tether and gym_handles[gym.id] ~= nil and exists(gym_handles[gym.id]) then
				local gz = local_ground_z(gym.x, gym.y, gym.z) or gym.z
				Talk.maintain_living_npc(gym_handles[gym.id], gym.x, gym.y, gz, gym.h, Talk.SCENARIOS.ARMS_CROSSED)
				if not gym_focused[gym.id] then register_gym_focus(gym, gym_handles[gym.id]) end
			end
		end

		-- 2. Verified anchor medicine shops (adopt real Rockstar clerk first, fallback only if unstaffed!)
		for _, ms in ipairs(MED_SHOPS) do
			local d = dist2d(px, py, ms.x, ms.y)
			if d < 32.0 and not med_spawned[ms.id] then
				local existing = Talk.find_existing_venue_npc(ms.id, ms.x, ms.y, ms.z, 7.0)
				if existing ~= nil then
					med_spawned[ms.id] = true
					med_handles[ms.id] = existing
					register_pharmacy_focus("enh_" .. ms.id, ms.name, existing)
				end
			end
		end

		-- 3. Universal live scanner for EVERY convenience store / drugstore / pharmacy selling medicine
		scan_dynamic_medicine_shop(px, py, pz)
	end

	Focus.tick(step, active_cin ~= nil or Discovery.is_active())
	UI.tick(step)
end)

vise.on_unload(function(reason: string)
	if reason == "shutdown" then return end
	pcall(finish_cinematic)
	pcall(Discovery.shutdown)
	pcall(Focus.clear_all)
	pcall(function() npc_cast:cleanup() end)
end)
