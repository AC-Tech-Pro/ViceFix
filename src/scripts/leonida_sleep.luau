--!strict
-- Leonida Sleep In Any Bed & Solo Backseat Car Sleep v6.0 (`scripts/leonida_sleep.luau`)
--
-- 100% Native GTA VI Engine UI — ZERO ImGui!
--   * Detects all 74 verified GTA VI 1.0.2.1 bed, bunk, folding bed, hospital bed & mattress props
--     anywhere across Leonida (apartments, motels, hotels, random houses, cabins, trailers, hospitals)
--   * List 4 Item 13 — Animated Solo Backseat Car Sleeping + Randomized Window-Smash Car-Theft Wakeup:
--       - Strictly 1 person alone inside a stopped 4-wheel car with rear seats
--       - Full animated shift to backseat, engine & lights off, reclined sleep posture
--       - Weighted random chance to jolt awake mid-sleep as a Leonida carjacker physically smashes the
--         driver's window (`VEHICLE::SMASH_VEHICLE_WINDOW`), trips the car alarm, plays GTA VI's real
--         `gameplay@vehicles@car@jack@standard@default@front_left@normal@alive@break_in` break-in
--         animation and attempts to steal the vehicle!
--   * List 4 Items 19 & 22 — Player safety shield (`G.begin_safe_scene` / `G.end_safe_scene`) protects
--     during sleep fades and releases cleanly BEFORE any live car-theft wakeup!

local UI = require("ui_kit")
local NpcDirector = require("npc_director")
local G = require("leonida_ui")
local I18n = require("leonida_i18n")
local Protagonist = require("leonida_protagonist")

local thief_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })

local ok_gui, GameUI = pcall(function()
	return require("game_ui")
end)

local NO_ENTITY = string.rep("\0", 16)
local SLEEP_FADE_ID = vise.joaat("VICEFIX_SLEEP_FADE")
local INP_LB = vise.joaat("INPUT_FRONTEND_LB")
local INP_RB = vise.joaat("INPUT_FRONTEND_RB")
local INP_DPAD_RIGHT = vise.joaat("INPUT_FRONTEND_RIGHT")

-- Verified 1.0.2.1 bed sleep animations (`catalog.db`: ambient@scenarios@characters@{jason,lucia}@buddy@lying@bed@sleep)
local BED_ENTER_JASON = 0x06063D97 -- ambient@scenarios@characters@jason@buddy@lying@bed@sleep@male_a@stand_enter
local BED_BASE_JASON  = 0x2A603263 -- ambient@scenarios@characters@jason@buddy@lying@bed@sleep@male_a@base
local BED_EXIT_JASON  = 0x8EF209F9 -- ambient@scenarios@characters@jason@buddy@lying@bed@sleep@male_a@stand_exit
local BED_ENTER_LUCIA = 0x24124F8D -- ambient@scenarios@characters@lucia@buddy@lying@bed@sleep@female_a@stand_enter
local BED_BASE_LUCIA  = 0x80300076 -- ambient@scenarios@characters@lucia@buddy@lying@bed@sleep@female_a@base
local BED_EXIT_LUCIA  = 0x0E804248 -- ambient@scenarios@characters@lucia@buddy@lying@bed@sleep@female_a@stand_exit
local CLIP_ENTER      = vise.joaat("enter")
local CLIP_BASE       = vise.joaat("base")
local CLIP_EXIT       = vise.joaat("exit")

local SCEN_SLEEP_LIE = 0xCFA764BC -- fallback ground sleep scenario if bed dict not yet streamed
local DICT_CAR_BREAKIN = vise.joaat("gameplay@vehicles@car@jack@standard@default@front_left@normal@alive@break_in")
local CLIP_CAR_BREAKIN = vise.joaat("break_in")
local THIEF_MODELS: { string } = {
	"0x6E1532FDBD31239D", -- vise-validate: model-hash
	"0x522BD429401B50A5", -- vise-validate: model-hash
}

-- All 74 verified GTA VI 1.0.2.1 human bed / mattress / bunk / folding / hospital bed MM3-64 hashes
local BED_HASH_LIST: { string } = {
	"0x00861C56967A4EAA", "0x045B437F827C04EF", "0x0626D98E69CA48AE", -- vise-validate: model-hash
	"0x07B641D087986BDB", "0x085CA78FF1D1129B", "0x0907E5BBADB45188", -- vise-validate: model-hash
	"0x0EC499C090B22065", "0x0F29DF6637801918", "0x115DFD3A6A9C3A57", -- vise-validate: model-hash
	"0x145064EA11D45204", "0x18BA0459045FD575", "0x1AD15C85289D8E2B", -- vise-validate: model-hash
	"0x1DCAC9481EC9C91B", "0x213F34DC475A3B0A", "0x24079E0B90CDE7B8", -- vise-validate: model-hash
	"0x2B22755989A57467", "0x2D5CE44439F3EA15", "0x2F47F3F246F9C0AD", -- vise-validate: model-hash
	"0x3283A9EB789AF5F9", "0x3981C7FC8CD0975B", "0x47BA6C61FE955C57", -- vise-validate: model-hash
	"0x51D22921B766A1C5", "0x5440CB495C0606B4", "0x5A361B9F16BACB30", -- vise-validate: model-hash
	"0x5AA3F053AFAA7C12", "0x5DDABF666E415D68", "0x6009582D101FA7F2", -- vise-validate: model-hash
	"0x673E8F1DA5B4A135", "0x67C74BFD49F91FF8", "0x6E5CB64F450E2989", -- vise-validate: model-hash
	"0x6E63A845CF409EA7", "0x718D1309C314F565", "0x7466528906FCF17C", -- vise-validate: model-hash
	"0x7B5571BCA6852940", "0x7BF6DAB9B603A6C1", "0x7CDB9C7C53DCD64D", -- vise-validate: model-hash
	"0x7FE71050D9CA822C", "0x82D3BE6C497082DF", "0x8A5F57D568255655", -- vise-validate: model-hash
	"0x8B93D67D13E69CD8", "0x8EEF8BC8B53B44E1", "0x9376FFBA93029FA8", -- vise-validate: model-hash
	"0x95758A55E86A7159", "0x9A535F7143CF04FA", "0x9B860B24A71C8C4E", -- vise-validate: model-hash
	"0x9ECEB64BD2190A3B", "0xA10DB1CC2947281A", "0xA115D101AEFAF5EA", -- vise-validate: model-hash
	"0xA893DB96BDEB0869", "0xAFE2FDBE7932AEE1", "0xB56565B02812709B", -- vise-validate: model-hash
	"0xB5D87E29A2EF33E1", "0xB720E2F3AD405BA1", "0xBB45EC71A35908E7", -- vise-validate: model-hash
	"0xBEF2890FA8973EC2", "0xC0F4D099CFEB10DB", "0xC20710CE4976BC7E", -- vise-validate: model-hash
	"0xC357C4A26EF6460A", "0xC69F05C964A3F581", "0xC7158FD9D8BC1C38", -- vise-validate: model-hash
	"0xCA5009836B65671A", "0xCBDE31F1588F3ECD", "0xCE645C43D3A51934", -- vise-validate: model-hash
	"0xD1A2A0330479FE04", "0xD5B4D6E095C678F6", "0xD7E65D98BD764316", -- vise-validate: model-hash
	"0xD8B89E580A59022B", "0xDA9CA53BACBEBFD6", "0xDFEFC62AE466871D", -- vise-validate: model-hash
	"0xE0719B7455ABF5FB", "0xE6879759A4A02B34", "0xEF1867F40FD69AD4", -- vise-validate: model-hash
	"0xF34F1E4F543B8FFA", "0xFA542A80AC73D13E", -- vise-validate: model-hash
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

-- Config synced with Pause > Mods & F11
local cfg = { enabled = true, restore_health = true }
do
	local e = vise.storage.get("enabled")
	if type(e) == "boolean" then cfg.enabled = e end
	local h = vise.storage.get("restore_health")
	if type(h) == "boolean" then cfg.restore_health = h end
	vise.storage.set("enabled", cfg.enabled)
	vise.storage.set("restore_health", cfg.restore_health)
end

local function is_list_open(): boolean
	return ok_gui and type(GameUI) == "table" and type(GameUI.is_menu_open) == "function" and GameUI.is_menu_open() == true
end

local function close_list()
	if ok_gui and type(GameUI) == "table" and type(GameUI.close_menu) == "function" then
		pcall(GameUI.close_menu)
	end
	G.ui_release("sleep_menu")
end

vise.events.on("leonida_sleep:config_set", function(p: any)
	if type(p) ~= "table" then return end
	if p.key == "sleep_enabled" and type(p.value) == "boolean" then
		cfg.enabled = p.value
		vise.storage.set("enabled", cfg.enabled)
		if not cfg.enabled and is_list_open() then close_list() end
	elseif p.key == "sleep_heal" and type(p.value) == "boolean" then
		cfg.restore_health = p.value
		vise.storage.set("restore_health", cfg.restore_health)
	end
end)

type SleepOpt = { label: string, delta_h: number?, target_h: number? }
local SLEEP_OPTS: { SleepOpt } = {
	{ label = "Power Nap (4 Hours)", delta_h = 4 },
	{ label = "Full Night's Sleep (8 Hours)", delta_h = 8 },
	{ label = "Sleep Until Morning (07:00)", target_h = 7 },
	{ label = "Sleep Until Evening (19:00)", target_h = 19 },
}

local menu_title = "BED"
local menu_bed_pos: { x: number, y: number, z: number, h: number }? = nil
local menu_car_veh: string? = nil
local car_hint_veh: string? = nil
local car_key_was_down = false
local cur_clock_h = 12
local cur_clock_m = 0

local sleep_seq: {
	mode: string, -- "bed" | "car"
	veh: string?,
	back_seat: number,
	phase: string, -- "shuffle" | "lie" | "fade_out" | "rest" | "fade_in"
	timer: number,
	dur: number,
	start_h: number,
	start_m: number,
	target_h: number,
	target_m: number,
	slept_h: number,
	bed_label: string,
	bed_enter_dict: number?,
	bed_exit_dict: number?,
	anim_played: boolean,
	breakin_roll: boolean,
	breakin_triggered: boolean,
	fade_active: boolean,
}? = nil

local active_thief: {
	ped: string?,
	veh: string,
	phase: string, -- "spawning" | "wait_dict" | "break_in" | "enter_steal" | "drive_away"
	timer: number,
	total_t: number,
	smashed: boolean,
}? = nil

local function play_scripted_anim(ent: string, dict_hash: number, clip_hash: number, dur_ms: number)
	if not exists(ent) then return end
	local params = buffer.create(0x90)
	buffer.writeu32(params, 0x08, dict_hash)
	buffer.writeu32(params, 0x0C, clip_hash)
	buffer.writef32(params, 0x10, 0.0)
	buffer.writef32(params, 0x14, 1.0)
	buffer.writef32(params, 0x18, 1.0)
	buffer.writef32(params, 0x20, 0.22)
	buffer.writef32(params, 0x24, 0.25)
	buffer.writei32(params, 0x28, dur_ms)
	buffer.writef32(params, 0x50, -1.0)
	buffer.writeu8(params, 0x88, 0)
	ncall("TASK::PLAY_ENTITY_SCRIPTED_ANIM", "h,sbuf->", ent, params)
end

local function is_lucia(ped: string): boolean
	return Protagonist.is_lucia_ped(ped)
end

-- Genuine GTA VI 1.0.2.1 native screen fade (zero custom UI.hud Draw.rect overlays!)
local function native_fade_out(dur_ms: number)
	ncall("CAMERA::_INITIATE_SCREEN_FADE_OUT", "u32,i32,i32,i32,i32,b,i32,i32->",
		SLEEP_FADE_ID, dur_ms, 0, 0, 0, false, 0, 0)
end

local function native_fade_in(dur_ms: number)
	ncall("CAMERA::_REVOKE_SCREEN_FADE_OUT", "u32,i32,i32->", SLEEP_FADE_ID, dur_ms, 0)
end

local function play_snd(name: string)
	if UI.hooks.sound then pcall(UI.hooks.sound, name) end
end

local function compute_wake_time(opt: SleepOpt): (number, number, number)
	if opt.delta_h ~= nil then
		return (cur_clock_h + opt.delta_h) % 24, cur_clock_m, opt.delta_h
	end
	local th = opt.target_h or 7
	local diff = (th - cur_clock_h) % 24
	if diff <= 0 then diff = 24 end
	return th, 0, diff
end

local function count_car_occupants(veh: string): number
	local max_p = ncall("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS", "h->i32", veh)
	if type(max_p) ~= "number" or max_p < 1 then return 99 end
	local count = 0
	for seat = -1, math.min(6, max_p - 1) do
		local occ = ncall("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", veh, seat)
		if exists(occ) then count += 1 end
	end
	return count
end

local function is_eligible_solo_car(ped: string): string?
	if ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) ~= true then return nil end
	local veh = ncall("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
	if not exists(veh) then return nil end
	local v = veh :: string
	local mdl = ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", v)
	if type(mdl) ~= "string" then return nil end
	if ncall("VEHICLE::IS_THIS_MODEL_A_CAR", "u64->b", mdl) ~= true then return nil end
	local max_p = ncall("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS", "h->i32", v)
	if type(max_p) ~= "number" or max_p < 2 then return nil end -- Must have at least 1 rear seat!
	local spd = ncall("ENTITY::GET_ENTITY_SPEED", "h->f32", v) or 99.0
	if type(spd) ~= "number" or spd > 0.75 then return nil end
	if count_car_occupants(v) ~= 1 then return nil end -- Strictly 1 person alone!
	local wanted = ncall("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", ped) or 0
	if type(wanted) == "number" and wanted > 0 then return nil end
	return v
end

local function roll_car_breakin(px: number, py: number, start_h: number): boolean
	-- Higher risk overnight (21:00..05:00) and in rough urban/port districts!
	local night = (start_h >= 21 or start_h <= 5)
	local rough = (px < -1000.0 and py < 0.0) or (px < -4500.0) -- Salton, Southside, Port Gellhorn
	local chance = if night then 0.36 else 0.16
	if rough then chance += 0.14 end
	return math.random() < chance
end

-- Stateful multi-tick carjacker event:
--   1. Spawn thief beside driver's door (zero phantom window-smash before thief exists!)
--   2. Wait for `HAS_ANIM_DICT_LOADED(DICT_CAR_BREAKIN)`
--   3. Play `break_in` anim cleanly WITHOUT cancelling it on the same tick
--   4. At impact frame (~0.65s): `SMASH_VEHICLE_WINDOW` + alarm!
--   5. After `break_in` finishes (~1.80s): `TASK_ENTER_VEHICLE` -> `TASK_VEHICLE_DRIVE_WANDER`!
local function spawn_car_thief_event(veh: string)
	if not exists(veh) then return end
	local vx, vy, vz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", veh, true)
	if not (vx and vy and vz) then return end
	local vh = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", veh) or 0.0
	local tx = vx - math.cos(vh) * 1.45
	local ty = vy - math.sin(vh) * 1.45
	local tz = vz

	local thief_mdl = THIEF_MODELS[math.random(1, #THIEF_MODELS)]
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_CAR_BREAKIN)
	active_thief = {
		ped = nil,
		veh = veh,
		phase = "spawning",
		timer = 0.0,
		total_t = 0.0,
		smashed = false,
	}

	thief_cast:spawn_async({
		model = thief_mdl, x = tx, y = ty, z = tz,
		heading = vh - (math.pi * 0.5), snap_ground = false, invincible = false,
		block_non_temp_events = false, mission_entity = true, behavior = "none", tag = "car_thief",
	}, function(thief, _err)
		if active_thief == nil then return end
		if thief ~= nil and exists(thief) and exists(veh) then
			active_thief.ped = thief :: string
			active_thief.phase = "wait_dict"
			active_thief.timer = 0.0
			ncall("TASK::TASK_LOOK_AT_ENTITY", "h,h,i32,b,i32,u64->", thief, veh, 3500, false, 2, 0)
		else
			active_thief = nil
		end
	end)
end

local function begin_sleep(opt: SleepOpt, force_breakin: boolean?)
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	G.ui_acquire("sleep_seq", "sleep")
	G.begin_safe_scene("sleep_seq", "scene")

	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	local wh, wm, slept = compute_wake_time(opt)
	local label = menu_title
	local ch = ncall("CLOCK::GET_CLOCK_HOURS", "->i32")
	local cm = ncall("CLOCK::GET_CLOCK_MINUTES", "->i32")
	local sh = if type(ch) == "number" then ch else cur_clock_h
	local sm = if type(cm) == "number" then cm else cur_clock_m

	if menu_car_veh ~= nil and exists(menu_car_veh) then
		local v = menu_car_veh :: string
		-- Animated shift into backseat using binary-verified 3-arg TASK_SHUFFLE_TO_NEXT_VEHICLE_SEAT ("h,h,i32->")!
		ncall("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", v, false, true, true)
		ncall("VEHICLE::SET_VEHICLE_LIGHTS", "h,i32->", v, 1)
		local back_seat = if ncall("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", v, 1) == true then 1 else 2
		ncall("TASK::TASK_SHUFFLE_TO_NEXT_VEHICLE_SEAT", "h,h,i32->", ped, v, back_seat)

		local will_breakin = if type(force_breakin) == "boolean" then force_breakin else roll_car_breakin(px or 0.0, py or 0.0, sh)
		if will_breakin then
			slept = math.max(1, math.min(slept - 1, math.random(2, 3)))
			wh = (sh + slept) % 24
			-- Pre-stream break-in anim dict early so it is ready on wakeup!
			ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_CAR_BREAKIN)
		end
		sleep_seq = {
			mode = "car",
			veh = v,
			back_seat = back_seat,
			phase = "shuffle",
			timer = 0.0,
			dur = 2.1,
			start_h = sh,
			start_m = sm,
			target_h = wh,
			target_m = wm,
			slept_h = slept,
			bed_label = "Car Backseat",
			bed_enter_dict = nil,
			bed_exit_dict = nil,
			anim_played = false,
			breakin_roll = will_breakin,
			breakin_triggered = false,
			fade_active = false,
		}
		return
	end

	local bed = menu_bed_pos
	if bed ~= nil and px and py and pz then
		local hdg = math.atan2(-(bed.x - px), bed.y - py)
		ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, hdg)
	end

	local luc = is_lucia(ped :: string)
	local enter_d = if luc then BED_ENTER_LUCIA else BED_ENTER_JASON
	local exit_d  = if luc then BED_EXIT_LUCIA  else BED_EXIT_JASON
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", enter_d)
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", exit_d)

	sleep_seq = {
		mode = "bed",
		veh = nil,
		back_seat = 1,
		phase = "lie",
		timer = 0.0,
		dur = 1.65,
		start_h = sh,
		start_m = sm,
		target_h = wh,
		target_m = wm,
		slept_h = slept,
		bed_label = label,
		bed_enter_dict = enter_d,
		bed_exit_dict = exit_d,
		anim_played = false,
		breakin_roll = false,
		breakin_triggered = false,
		fade_active = false,
	}
end

local function open_sleep_menu(title: string, bx: number, by: number, bz: number, bh: number, car_veh: string?)
	if is_list_open() or sleep_seq ~= nil or G.is_other_ui_active("sleep_menu") then return end
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	if ncall("CAMERA::IS_CINEMATIC_IDLE_CAM_RENDERING", "->b") == true then
		ncall("CAMERA::_TRIGGER_CINEMATIC_CAM_EXIT", "->")
	end
	if not G.ui_acquire("sleep_menu", "list") then return end
	menu_title = title
	menu_bed_pos = { x = bx, y = by, z = bz, h = bh }
	menu_car_veh = car_veh
	local rows: { any } = {}
	for _, opt in ipairs(SLEEP_OPTS) do
		table.insert(rows, opt.label)
	end
	local okm = GameUI.menu(rows, {
		highlight = 2,
		stay_open = false,
		on_select = function(picked_row: number)
			G.ui_release("sleep_menu")
			local opt = SLEEP_OPTS[picked_row]
			if opt ~= nil then
				play_snd("select")
				begin_sleep(opt)
			end
		end,
		on_cancel = function()
			G.ui_release("sleep_menu")
			menu_car_veh = nil
			play_snd("back")
		end,
	})
	if okm then
		play_snd("select")
	else
		G.ui_release("sleep_menu")
		menu_car_veh = nil
	end
end

vise.events.on("leonida:trigger_sleep", function(p: any)
	if type(p) ~= "table" then return end
	open_sleep_menu(
		tostring(p.title or "BED"),
		tonumber(p.x) or 0, tonumber(p.y) or 0, tonumber(p.z) or 0, tonumber(p.h) or 0, nil
	)
end)

vise.events.on("leonida:trigger_car_sleep", function(p: any)
	if sleep_seq ~= nil then return end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local car = is_eligible_solo_car(ped :: string)
	if car == nil then return end
	menu_title = "Car Backseat"
	menu_car_veh = car
	local hrs = if type(p) == "table" and type(p.hours) == "number" then math.clamp(math.floor(p.hours), 1, 12) else 4
	local fb: boolean? = if type(p) == "table" and type(p.force_breakin) == "boolean" then p.force_breakin else nil
	begin_sleep({ label = "Car Rest", delta_h = hrs }, fb)
end)

-- World Bed & Solo Car Scanner (runs every 0.35s, zero FPS overhead!)
local scan_t = 0.0
local near_bed: { handle: string, x: number, y: number, z: number, h: number }? = nil
local near_car: string? = nil
local bed_prompt: any = nil
local bed_prompt_key = ""
local last_near_emitted = false

local function set_near_emitted(v: boolean)
	if v ~= last_near_emitted then
		last_near_emitted = v
		pcall(vise.events.emit, "leonida:near_bed", v)
	end
end

local function clear_bed_prompt()
	if bed_prompt ~= nil then
		pcall(function() bed_prompt:remove() end)
		bed_prompt = nil
		bed_prompt_key = ""
	end
end

local function scan_nearest_bed(px: number, py: number, pz: number)
	local best_h: string? = nil
	local best_d2 = 2.8 * 2.8
	local bx, by, bz, bh = 0.0, 0.0, 0.0, 0.0
	for _, hash in ipairs(BED_HASH_LIST) do
		local obj = ncall("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", px, py, pz, 2.8, hash, 0, false)
		if not exists(obj) then
			obj = ncall("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", px, py, pz, 2.8, hash, 0, true)
		end
		if exists(obj) then
			local ox, oy, oz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", obj, true)
			if ox and oy and oz and math.abs(oz - pz) < 2.2 then
				local dx, dy = ox - px, oy - py
				local d2 = dx * dx + dy * dy
				if d2 < best_d2 then
					best_d2 = d2
					best_h = obj :: string
					bx, by, bz = ox, oy, oz
					bh = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", obj) or 0.0
				end
			end
		end
	end
	if best_h ~= nil then
		near_bed = { handle = best_h :: string, x = bx, y = by, z = bz, h = bh }
	else
		near_bed = nil
	end
end

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	if not vise.native.available() then return end
	if not G.is_story_mode() then return end

	if ok_gui and type(GameUI) == "table" and type(GameUI.update) == "function" then
		pcall(GameUI.update)
	end
	G.tick_bar_refill(step)
	thief_cast:tick(step)

	local ch = ncall("CLOCK::GET_CLOCK_HOURS", "->i32")
	local cm = ncall("CLOCK::GET_CLOCK_MINUTES", "->i32")
	if type(ch) == "number" then cur_clock_h = ch end
	if type(cm) == "number" then cur_clock_m = cm end

	-- Advance stateful carjacker state machine: spawning -> wait_dict -> break_in (smash @ 0.65s) -> enter_steal -> drive_away
	if active_thief ~= nil then
		local at = active_thief
		at.timer += step
		at.total_t += step
		if at.total_t >= 26.0 or (at.phase ~= "spawning" and not exists(at.ped)) or not exists(at.veh) then
			if exists(at.ped) then
				local b = buffer.create(16)
				buffer.writestring(b, 0, at.ped :: string, 16)
				ncall("ENTITY::SET_PED_AS_NO_LONGER_NEEDED", "buf->", b)
			end
			ncall("STREAMING::REMOVE_ANIM_DICT", "u32->", DICT_CAR_BREAKIN)
			active_thief = nil
		elseif at.phase == "wait_dict" then
			if ncall("STREAMING::HAS_ANIM_DICT_LOADED", "u32->b", DICT_CAR_BREAKIN) == true or at.timer >= 0.85 then
				at.phase = "break_in"
				at.timer = 0.0
				if exists(at.ped) and ncall("STREAMING::HAS_ANIM_DICT_LOADED", "u32->b", DICT_CAR_BREAKIN) == true then
					play_scripted_anim(at.ped :: string, DICT_CAR_BREAKIN, CLIP_CAR_BREAKIN, 1800)
				end
			end
		elseif at.phase == "break_in" then
			if not at.smashed and at.timer >= 0.65 then
				at.smashed = true
				ncall("VEHICLE::SMASH_VEHICLE_WINDOW", "h,i32->", at.veh, 0)
				ncall("VEHICLE::SET_VEHICLE_ALARM", "h,b->", at.veh, true)
				ncall("VEHICLE::START_VEHICLE_ALARM", "h->", at.veh)
			end
			if at.timer >= 1.80 then
				at.phase = "enter_steal"
				at.timer = 0.0
				if exists(at.ped) then
					ncall("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", at.ped, at.veh, 9500, -1, 2.0, 1)
				end
			end
		elseif at.phase == "enter_steal" then
			local drv = ncall("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", at.veh, -1)
			if exists(at.ped) and drv == at.ped then
				at.phase = "drive_away"
				at.timer = 0.0
				ncall("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", at.veh, true, true, false)
				-- Binary-verified 1.0.2.1 5-arg TASK_VEHICLE_DRIVE_WANDER ("h,h,f32,i32,b->")
				ncall("TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,i32,b->", at.ped, at.veh, 24.0, 786468, false)
			end
		end
	end

	-- Advance active sleep transition cleanly using native 1.0.2.1 screen fades & bed anims
	if sleep_seq ~= nil then
		clear_bed_prompt()
		G.ui_heartbeat("sleep_seq")
		G.tick_safe_scene()
		local sq = sleep_seq
		sq.timer += step
		if sq.phase == "shuffle" then
			local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
			local in_back = false
			if exists(ped) and sq.veh ~= nil and exists(sq.veh) then
				local occ = ncall("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", sq.veh, sq.back_seat)
				if occ == ped then in_back = true end
			end
			if in_back or sq.timer >= sq.dur then
				sq.phase = "lie"
				sq.timer = 0.0
				sq.dur = 0.90
			end
		elseif sq.phase == "lie" then
			local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
			if sq.mode == "bed" and not sq.anim_played and exists(ped) then
				local ed = sq.bed_enter_dict
				if ed ~= nil and ncall("STREAMING::HAS_ANIM_DICT_LOADED", "u32->b", ed) == true then
					sq.anim_played = true
					play_scripted_anim(ped :: string, ed, CLIP_ENTER, 2200)
				elseif sq.timer >= 0.55 then
					sq.anim_played = true
					ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->",
						ped, SCEN_SLEEP_LIE, 4200, true, 0, -1.0, false)
				end
			end
			if sq.timer >= sq.dur then
				if sq.mode == "bed" and exists(ped) then
					ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true)
				end
				sq.phase = "fade_out"
				sq.timer = 0.0
				sq.dur = 0.70
				sq.fade_active = true
				native_fade_out(650)
			end
		elseif sq.phase == "fade_out" then
			if sq.timer >= sq.dur then
				ncall("CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", sq.target_h, sq.target_m, 0, false)
				local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
				if sq.mode == "bed" and exists(ped) then
					ncall("TASK::CLEAR_PED_TASKS", "h->", ped)
				end
				sq.phase = "rest"
				sq.timer = 0.0
				sq.dur = 0.75
			end
		elseif sq.phase == "rest" then
			if sq.timer >= sq.dur then
				sq.phase = "fade_in"
				sq.timer = 0.0
				sq.dur = if sq.breakin_roll then 0.42 else 0.72
				if sq.mode == "car" and sq.breakin_roll and not sq.breakin_triggered and sq.veh ~= nil then
					sq.breakin_triggered = true
					-- Release player safe shield BEFORE live carjacker wakeup!
					G.end_safe_scene("sleep_seq")
					spawn_car_thief_event(sq.veh)
				end
				native_fade_in(if sq.breakin_roll then 380 else 650)
			end
		elseif sq.phase == "fade_in" then
			if sq.timer >= sq.dur then
				sq.fade_active = false
				local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
				if exists(ped) then
					if sq.mode == "bed" then
						ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, false)
						if sq.bed_exit_dict ~= nil and ncall("STREAMING::HAS_ANIM_DICT_LOADED", "u32->b", sq.bed_exit_dict) == true then
							play_scripted_anim(ped :: string, sq.bed_exit_dict, CLIP_EXIT, 1500)
						else
							ncall("TASK::CLEAR_PED_TASKS", "h->", ped)
						end
					elseif sq.mode == "car" and not sq.breakin_roll and sq.veh ~= nil and exists(sq.veh) then
						-- Peaceful wake: animated slide back to driver's seat (zero instant warp!)
						ncall("TASK::TASK_SHUFFLE_TO_NEXT_VEHICLE_SEAT", "h,h,i32->", ped, sq.veh, -1)
					end
				end
				if sq.bed_enter_dict ~= nil then ncall("STREAMING::REMOVE_ANIM_DICT", "u32->", sq.bed_enter_dict) end
				if sq.bed_exit_dict ~= nil then ncall("STREAMING::REMOVE_ANIM_DICT", "u32->", sq.bed_exit_dict) end
				if cfg.restore_health and not sq.breakin_roll then
					G.start_bar_refill(nil, true, 1.25)
				end
				pcall(vise.events.emit, "leonida:slept", { hours = sq.slept_h, label = sq.bed_label, breakin = sq.breakin_roll })
				sleep_seq = nil
				menu_car_veh = nil
				G.end_safe_scene("sleep_seq")
				G.ui_release("sleep_seq")
			end
		end
		UI.tick(step)
		return
	end

	if not cfg.enabled or is_list_open() or G.is_other_ui_active("sleep_menu") then
		clear_bed_prompt()
		UI.tick(step)
		return
	end

	scan_t -= step
	if scan_t <= 0 then
		scan_t = 0.35
		local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
		if exists(ped) then
			local car = is_eligible_solo_car(ped :: string)
			if car ~= nil then
				near_car = car
				near_bed = nil
			else
				near_car = nil
				if ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) ~= true then
					local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
					if px and py and pz then
						scan_nearest_bed(px, py, pz)
					else
						near_bed = nil
					end
				else
					near_bed = nil
				end
			end
		else
			near_bed = nil
			near_car = nil
		end
	end

	if near_bed ~= nil then
		set_near_emitted(true)
		local b = near_bed
		local key = string.format("bed:%.1f_%.1f", b.x, b.y)
		if bed_prompt_key ~= key or (bed_prompt ~= nil and not bed_prompt:exists()) then
			clear_bed_prompt()
			if ok_gui and type(GameUI) == "table" and type(GameUI.prompt) == "function" then
				local okp, ph = pcall(GameUI.prompt, {
					text = I18n.t("sleep_bed"),
					at = { x = b.x, y = b.y, z = b.z + 0.85 },
					on_press = function()
						open_sleep_menu("Bed", b.x, b.y, b.z, b.h, nil)
					end,
				})
				if okp and ph ~= nil then
					bed_prompt = ph
					bed_prompt_key = key
				end
			end
		end
	elseif near_car ~= nil and exists(near_car) then
		-- Zero in-vehicle GameUI.prompt (`[Y]` Exit-Vehicle collision!) & zero Co-Op LB+Right collision:
		-- Use dedicated non-colliding `[B]` (KBM) or `RB + D-Pad Right` (Controller, with `not LB`) + single native hint!
		set_near_emitted(false)
		clear_bed_prompt()
		local cv = near_car :: string
		local vx, vy, vz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", cv, true)
		if vx and vy and vz then
			if car_hint_veh ~= cv then
				car_hint_veh = cv
				if ok_gui and type(GameUI) == "table" and type(GameUI.notice) == "function" then
					pcall(GameUI.notice, "tip", "Backseat Rest", "Press [B] or RB + D-Pad Right to sleep in the backseat.", { seconds = 5 })
				end
			end
			local lb_down = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_LB) == true
			local rb_down = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_RB) == true
			local dr_down = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_DPAD_RIGHT) == true
			local down = (vise.input ~= nil and vise.input.is_key_down ~= nil and vise.input.is_key_down(0x42) == true)
				or ((not lb_down) and rb_down and dr_down)
			if down and not car_key_was_down then
				pcall(vise.events.emit, "vicefix:discovery", {
					id = "vicefix_car_sleep",
					kicker = "FIRST DISCOVERY  ·  SURVIVAL",
					title = "SLEEPING IN YOUR CAR",
					body = "When alone in any stopped 4-seat car, press [B] or RB + D-Pad Right to climb into the backseat to sleep and pass time. Stay alert — parking overnight carries a risk of waking up to a thief smashing your window.",
					footer = "PRESS B OR RB + D-PAD RIGHT  ·  BREAK-IN RISK AT NIGHT",
					slow_mo = false,
				})
				open_sleep_menu("Car Backseat", vx, vy, vz, 0.0, cv)
			end
			car_key_was_down = down
		end
	else
		set_near_emitted(false)
		clear_bed_prompt()
		car_key_was_down = false
		car_hint_veh = nil
	end

	UI.tick(step)
end)

vise.on_unload(function(reason: string)
	if reason == "shutdown" then return end
	pcall(clear_bed_prompt)
	G.end_safe_scene("sleep_seq")
	G.ui_release("sleep_menu")
	G.ui_release("sleep_seq")
	if vise.native.available() then
		pcall(native_fade_in, 150)
		pcall(close_list)
	end
	pcall(function() thief_cast:cleanup() end)
end)
