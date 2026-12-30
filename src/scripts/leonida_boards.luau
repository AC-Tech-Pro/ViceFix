--!strict
-- Leonida Physics Surfing & Skateboarding System (`scripts/leonida_boards.luau`)
--
-- List 5 Surfing & Skateboarding — 100% Native Physical World Immersion:
--   * Buy/sell surfboards & skateboards at dedicated coastal surf/skate shops AND dynamically at
--     EVERY shop rendering a surfboard or skateboard prop anywhere on the map!
--   * Store boards in Home Board Deposit racks, physically carry your surfboard/skateboard out the
--     door under your arm, mount surfboards on TOP of any vehicle roof (`LT`/`RMB` Focus on car!),
--     drive to the beach, unload from roof, and paddle right into the ocean!
--   * Real RAGE9 Ocean Wave Surfing (`WATER::GET_WATER_HEIGHT` + `GET_WATER_HEIGHT_NO_WAVES` +
--     `_OVERRIDE_OCEAN_BEAUFORT_SCALE`): prone paddle-out, wave face detection, timed Pop-Up,
--     rail carving, speed pumping, balance bar challenge, cutbacks, aerial lip snaps, and wipeouts!
--   * Challenging Street Skateboarding (*Skate*-inspired): manual push, carving, charge-release
--     ollie, Kickflip / Heelflip / 360 Shuvit / Varial Flip air tricks, rail/curb grinds, manuals,
--     and realistic bails on bad landings!
--   * Per-character (Jason & Lucia) persistent Surf Proficiency & Skate Proficiency (`0..100`)
--     displayed via a sleek animated native-style proficiency bar whenever you score XP!

local UI = require("ui_kit")
local World = require("world_helpers")
local NpcDirector = require("npc_director")
local Talk = require("leonida_npc_talk")
local Focus = require("leonida_npc_focus")
local G = require("leonida_ui")
local Discovery = require("leonida_discovery")
local Cat = require("leonida_boards_catalog")

local ok_gui, GameUI = pcall(function()
	return require("game_ui")
end)

local NO_ENTITY = string.rep("\0", 16)
local WALLET = 0x96F2DE61
local BUCKME = 0x545AA73A
local LUCIA_HASH = "0x0D55AC9A19F4487A" -- vise-validate: model-hash
local CAMERA_TYPE = vise.joaat("DEFAULT_SCRIPTED_CAMERA")
local ROT_ZYX = 2

-- Native Controls (KBM + Xbox + DualSense)
local INP_SPRINT  = vise.joaat("INPUT_SPRINT")
local INP_JUMP    = vise.joaat("INPUT_JUMP")
local INP_MOVE_UD = vise.joaat("INPUT_MOVE_UD")
local INP_MOVE_LR = vise.joaat("INPUT_MOVE_LR")
local INP_VEH_EXIT= vise.joaat("INPUT_VEH_EXIT")
local INP_ATTACK  = vise.joaat("INPUT_ATTACK")
local INP_AIM     = vise.joaat("INPUT_AIM")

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
	for _, dz in ipairs({ 2.5, 1.0, 6.0 }) do
		if ncall("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", x, y, ref_z + dz, oz, on) == true then
			local z = buffer.readf32(oz, 0)
			if z == z and math.abs(z - ref_z) <= 8.0 then return z end
		end
	end
	return nil
end

local function get_water_h(x: number, y: number, z: number): (boolean, number, number)
	local b1, b2 = buffer.create(8), buffer.create(8)
	local ok1 = ncall("WATER::GET_WATER_HEIGHT", "v3,buf->b", x, y, z, b1) == true
	local ok2 = ncall("WATER::GET_WATER_HEIGHT_NO_WAVES", "v3,buf->b", x, y, z, b2) == true
	if ok1 then
		local wh = buffer.readf32(b1, 0)
		local calm = if ok2 then buffer.readf32(b2, 0) else wh
		return true, wh, calm
	end
	return false, -999.0, -999.0
end

local function current_protagonist(): ("jason" | "lucia")
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) then
		local m = string.upper(tostring(ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", ped) or ""))
		if m == string.upper(LUCIA_HASH) then return "lucia" end
	end
	return "jason"
end

local function get_money(bucket: number): number
	local v = ncall("VISE::_ADD_CASH", "u32,i64->i64", bucket, 0)
	return if type(v) == "number" and v == v then math.max(0, math.floor(v)) else 0
end

local function charge_player(amount: number): boolean
	if amount <= 0 then return true end
	if get_money(WALLET) >= amount then ncall("VISE::_ADD_CASH", "u32,i64->i64", WALLET, -amount); return true end
	if get_money(BUCKME) >= amount then ncall("VISE::_ADD_CASH", "u32,i64->i64", BUCKME, -amount); return true end
	return false
end

local function pay_player(amount: number)
	if amount > 0 then ncall("VISE::_ADD_CASH", "u32,i64->i64", WALLET, amount) end
end

local function notice(title: string, body: string)
	if ok_gui and type(GameUI) == "table" and type(GameUI.notice) == "function" then
		pcall(GameUI.notice, "tip", title, body, { seconds = 4 })
	end
end

local function play_snd(name: string)
	if UI.hooks and UI.hooks.sound then pcall(UI.hooks.sound, name) end
end

local function delete_ent_safe(h: string?)
	if h == nil or not exists(h) then return end
	ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
	ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false)
	ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", h, 0.0, 0.0, -400.0, false, false, false, 0)
	ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", h)
end

-- ---------------------------------------------------------------------------
-- Persistent Ownership, Home Deposit & Per-Character Proficiency (`vise.storage`)
-- ---------------------------------------------------------------------------
type BoardStore = {
	owned: { [string]: boolean },
	surf_prof: { jason: number, lucia: number },
	skate_prof: { jason: number, lucia: number },
}

local store: BoardStore = {
	owned = {},
	surf_prof = { jason = 0.0, lucia = 0.0 },
	skate_prof = { jason = 0.0, lucia = 0.0 },
}

do
	local saved = vise.storage.get("boards_v1")
	if type(saved) == "table" then
		if type(saved.owned) == "table" then store.owned = saved.owned end
		if type(saved.surf_prof) == "table" then
			store.surf_prof.jason = tonumber(saved.surf_prof.jason) or 0.0
			store.surf_prof.lucia = tonumber(saved.surf_prof.lucia) or 0.0
		end
		if type(saved.skate_prof) == "table" then
			store.skate_prof.jason = tonumber(saved.skate_prof.jason) or 0.0
			store.skate_prof.lucia = tonumber(saved.skate_prof.lucia) or 0.0
		end
	end
end

local function save_store()
	pcall(vise.storage.set, "boards_v1", store)
end

-- Animated Proficiency Bar State (only renders briefly when earning Surf/Skate XP — native dark glass!)
local prof_bar = {
	active = false,
	label = "",
	rank_name = "",
	prev_val = 0.0,
	cur_val = 0.0,
	disp_val = 0.0,
	timer = 0.0,
	trick_line = "",
}

local function award_proficiency(kind: "surf" | "skate", delta: number, trick_text: string)
	if delta <= 0 then return end
	local who = current_protagonist()
	local tbl = if kind == "surf" then store.surf_prof else store.skate_prof
	local before = tbl[who]
	local after = math.min(100.0, before + delta)
	tbl[who] = after
	save_store()
	local lvl, rname = Cat.proficiency_rank(after)
	local cname = if who == "lucia" then "LUCIA" else "JASON"
	prof_bar.active = true
	prof_bar.label = string.format("%s  ·  %s PROFICIENCY  (LV %d)", cname, if kind == "surf" then "SURFING" else "SKATEBOARDING", lvl)
	prof_bar.rank_name = rname
	prof_bar.prev_val = before
	prof_bar.cur_val = after
	prof_bar.disp_val = before
	prof_bar.timer = 4.6
	prof_bar.trick_line = trick_text
end

-- ---------------------------------------------------------------------------
-- Physical Board Transport: Carry Under Arm + Vehicle Roof Rack + Active Ride
-- ---------------------------------------------------------------------------
local carried_board_id: string? = nil
local carried_ent: string? = nil
local roof_veh: string? = nil
local roof_board_id: string? = nil
local roof_ent: string? = nil

-- Active Surfing Session
local surf = {
	active = false,
	board_id = nil :: string?,
	ent = nil :: string?,
	phase = "paddle", -- "paddle" | "riding" | "wipeout"
	speed = 0.0,
	heading = 0.0,
	balance = 0.0,     -- -1.0 .. +1.0 (fall off if |balance| > 1.0!)
	wave_score = 0.0,
	ride_time = 0.0,
	cam = nil :: number?,
	beaufort_set = false,
	prev_exit = false,
}

-- Active Skateboarding Session
local skate = {
	active = false,
	board_id = nil :: string?,
	ent = nil :: string?,
	speed = 0.0,
	heading = 0.0,
	vz = 0.0,
	z_off = 0.0,
	airborne = false,
	grinding = false,
	grind_t = 0.0,
	ollie_charge = 0.0,
	flip_pitch = 0.0,
	flip_roll = 0.0,
	trick_name = "",
	combo_xp = 0.0,
	cam = nil :: number?,
	prev_sprint = false,
	prev_jump = false,
	prev_exit = false,
}

local function spawn_board_prop(board_id: string, x: number, y: number, z: number): string?
	local bd = Cat.BY_ID[board_id]
	if bd == nil then return nil end
	ncall("STREAMING::REQUEST_MODEL", "u64,b->", bd.model, false)
	local o = ncall("OBJECT::CREATE_OBJECT_NO_OFFSET", "u64,v3,b,b,b->h", bd.model, x, y, z, false, false, false)
	if exists(o) then
		ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", o, true, true)
		ncall("ENTITY::SET_ENTITY_COLLISION", "h,b,b->", o, false, false)
		return o :: string
	end
	return nil
end

local function drop_carried_board()
	delete_ent_safe(carried_ent)
	carried_ent = nil
	carried_board_id = nil
end

local function carry_board(board_id: string)
	local bd = Cat.BY_ID[board_id]
	if bd == nil then return end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	drop_carried_board()
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	if not (px and py and pz) then return end
	local o = spawn_board_prop(board_id, px, py, pz + 0.8)
	if o ~= nil then
		carried_ent = o
		carried_board_id = board_id
		-- Tuck board physically under the character's right arm!
		local ox, oy, oz = if bd.kind == "surf" then 0.36 else 0.32, 0.05, 0.05
		local rx, ry, rz = if bd.kind == "surf" then 78.0 else 84.0, 12.0, 0.0
		ncall("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32,b->",
			o, ped, 0, ox, oy, oz, rx, ry, rz, false, false, false, false, 2, true)
		play_snd("select")
		notice("Carrying " .. bd.name,
			if bd.kind == "surf"
				then "Focus any vehicle (LT/RMB) to strap to roof, or walk into the ocean to paddle out!"
				else "Press [Space / X] or focus ground to drop and skate anywhere on pavement!")
	end
end

local function mount_board_on_vehicle_roof(veh: string)
	if carried_board_id == nil or not exists(veh) then return end
	local bd = Cat.BY_ID[carried_board_id]
	if bd == nil then return end
	if roof_ent ~= nil then delete_ent_safe(roof_ent); roof_ent = nil end
	local vx, vy, vz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", veh, true)
	if not (vx and vy and vz) then return end
	local o = spawn_board_prop(carried_board_id, vx, vy, vz + 1.65)
	if o ~= nil then
		roof_ent = o
		roof_veh = veh
		roof_board_id = carried_board_id
		-- Secure flat on top of vehicle roof centerline!
		ncall("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32,b->",
			o, veh, 0, 0.0, -0.05, 1.05, 0.0, 0.0, 90.0, false, false, false, false, 2, true)
		drop_carried_board()
		play_snd("select")
		notice("Board Strapped to Roof", bd.name .. " mounted securely on top of your vehicle. Drive to the beach!")
	end
end

local function unload_board_from_roof()
	if roof_board_id == nil then return end
	local bid = roof_board_id
	delete_ent_safe(roof_ent)
	roof_ent = nil
	roof_veh = nil
	roof_board_id = nil
	carry_board(bid)
end

-- ---------------------------------------------------------------------------
-- Surfing Lifecycle & RAGE9 Ocean Wave Physics
-- ---------------------------------------------------------------------------
local function stop_surfing(wipeout: boolean)
	if not surf.active then return end
	local bid = surf.board_id
	surf.active = false
	if surf.beaufort_set then
		ncall("WATER::_OVERRIDE_OCEAN_BEAUFORT_SCALE", "i32,b->", 2, false)
		surf.beaufort_set = false
	end
	if surf.cam ~= nil then
		ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, true, 380, true, false, 0)
		ncall("CAMERA::DESTROY_CAM", "i32,b->", surf.cam, false)
		surf.cam = nil
	end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) then
		ncall("ENTITY::DETACH_ENTITY", "h,b,b->", ped, true, true)
		ncall("ENTITY::SET_ENTITY_COLLISION", "h,b,b->", ped, true, true)
		if wipeout then
			ncall("PED::_REQUEST_RAGDOLL_FOR_PED", "h,i32,i32,i32,b,b,b->", ped, 1400, 1400, 0, false, false, false)
			notice("WIPEOUT!", "Lost balance on the face — paddle back out and watch the rail tilt!")
		elseif surf.wave_score >= 4.0 then
			award_proficiency("surf", math.min(9.0, surf.wave_score * 0.45),
				string.format("Clean Wave Ride (%.1fs) · +%.1f%%", surf.ride_time, math.min(9.0, surf.wave_score * 0.45)))
		end
	end
	delete_ent_safe(surf.ent); surf.ent = nil
	surf.board_id = nil
	if not wipeout and bid ~= nil then carry_board(bid) end
end

local function start_surfing(board_id: string)
	if surf.active or skate.active then return end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	local ph = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0.0
	if not (px and py and pz) then return end

	drop_carried_board()
	local o = spawn_board_prop(board_id, px, py, pz)
	if o == nil then return end

	ncall("WATER::_OVERRIDE_OCEAN_BEAUFORT_SCALE", "i32,b->", 5, true)
	ncall("ENTITY::SET_ENTITY_COLLISION", "h,b,b->", ped, false, false)
	ncall("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32,b->",
		ped, o, 0, 0.0, 0.0, 0.92, 0.0, 0.0, 0.0, false, false, false, false, 2, true)

	local cam = ncall("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
		CAMERA_TYPE, px, py - 5.0, pz + 2.2, -10.0, 0.0, ph, 58.0, true, ROT_ZYX)
	if type(cam) == "number" and cam ~= 0 then
		ncall("CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, true)
		ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 360, true, false, 0)
	else
		cam = nil
	end

	surf.active = true
	surf.board_id = board_id
	surf.ent = o
	surf.phase = "paddle"
	surf.speed = 2.5
	surf.heading = ph
	surf.balance = 0.0
	surf.wave_score = 0.0
	surf.ride_time = 0.0
	surf.cam = cam
	surf.beaufort_set = true
	surf.prev_exit = true
	play_snd("select")
	notice("Paddling Out", "Paddle with [W/Shift] · Press [Space / X] on a rising swell to POP UP and carve! · [F / Y] exit.")
end

local function tick_surfing(ped: string, step: number)
	if not surf.active or surf.ent == nil or not exists(surf.ent) then
		if surf.active then stop_surfing(false) end
		return
	end
	local bd = if surf.board_id ~= nil then Cat.BY_ID[surf.board_id] else nil
	if bd == nil then stop_surfing(false); return end

	local who = current_protagonist()
	local prof = store.surf_prof[who] / 100.0 -- 0..1
	local ud = -(ncall("PAD::GET_CONTROL_NORMAL", "i32,u32->f32", 0, INP_MOVE_UD) or 0.0)
	local lr = -(ncall("PAD::GET_CONTROL_NORMAL", "i32,u32->f32", 0, INP_MOVE_LR) or 0.0)
	local sprint = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_SPRINT) == true
	local jump   = ncall("PAD::IS_CONTROL_JUST_PRESSED", "i32,u32->b", 0, INP_JUMP) == true
	local exit_k = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_VEH_EXIT) == true
	if exit_k and not surf.prev_exit then stop_surfing(false); return end
	surf.prev_exit = exit_k

	local bx, by, bz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", surf.ent, true)
	if not (bx and by and bz) then return end

	local has_w, wh, calm = get_water_h(bx, by, bz + 4.0)
	if not has_w then stop_surfing(false); return end

	-- Sample 3D wave slope forward and sideways from GTA VI's real ocean!
	local rad = math.rad(surf.heading)
	local fx, fy = -math.sin(rad), math.cos(rad)
	local rx, ry = math.cos(rad), math.sin(rad)
	local _, wh_f = get_water_h(bx + fx * 1.4, by + fy * 1.4, bz + 4.0)
	local _, wh_r = get_water_h(bx + rx * 0.9, by + ry * 0.9, bz + 4.0)
	local wave_amp = math.max(0.0, wh - calm)
	local slope_fwd = math.clamp((wh - wh_f) / 1.4, -0.5, 0.5)
	local slope_lat = math.clamp((wh_r - wh) / 0.9, -0.5, 0.5)

	if surf.phase == "paddle" then
		local pad_spd = (2.8 + (if sprint then 2.4 else 0.0)) * (0.9 + prof * 0.25)
		surf.speed = surf.speed + (pad_spd * math.max(0.0, ud) - surf.speed) * math.min(1.0, step * 3.5)
		surf.heading = (surf.heading + lr * 72.0 * step) % 360.0
		-- Catch wave / Pop-up!
		if jump and (wave_amp > 0.06 or surf.speed > 3.2) then
			surf.phase = "riding"
			surf.speed = math.max(8.5, surf.speed + 5.5 + bd.speed * 0.45)
			surf.balance = 0.0
			play_snd("select")
			notice("UP ON THE WAVE!", "Carve with Left/Right · Pump forward · Press [Space / X] on a peak for Cutback / Air!")
		end
	else
		-- Challenging Wave-Riding Physics: wave face pushes you, rail carving shifts balance!
		surf.ride_time += step
		local wave_push = math.max(0.0, slope_fwd) * 18.0 + wave_amp * 6.5 + (if ud > 0.2 then 2.6 else 0.0)
		local drag = 1.65 + math.abs(lr) * 1.15
		local max_v = 10.5 + bd.speed * 0.85 + prof * 4.2
		surf.speed = math.clamp(surf.speed + (wave_push - drag) * step, 2.0, max_v)
		local carve_rate = (54.0 + bd.agility * 5.2 + prof * 22.0)
		surf.heading = (surf.heading + lr * carve_rate * step) % 360.0

		-- Dynamic rail balance challenge (proficiency & board stability widen tolerance!)
		local perturb = (slope_lat * 1.45 - lr * 0.55) * (1.28 - bd.stability * 0.055 - prof * 0.35)
		surf.balance = surf.balance + perturb * step
		surf.balance = surf.balance * math.max(0.0, 1.0 - step * (0.65 + prof * 0.55))
		if math.abs(surf.balance) > 1.05 then
			stop_surfing(true)
			return
		end

		-- Cutback / Lip Snap aerial maneuver!
		if jump and surf.speed > 7.5 then
			surf.wave_score += 5.5
			award_proficiency("surf", 2.4 + prof * 0.8, "Lip Snap Cutback!")
			play_snd("select")
		else
			surf.wave_score += step * (0.7 + math.abs(lr) * 0.8)
		end

		if surf.speed <= 2.3 and surf.ride_time > 3.0 then
			surf.phase = "paddle"
			if surf.wave_score >= 3.5 then
				award_proficiency("surf", math.min(8.0, surf.wave_score * 0.4),
					string.format("Wave Complete (%.1fs)", surf.ride_time))
				surf.wave_score = 0.0
				surf.ride_time = 0.0
			end
		end
	end

	local nx, ny = bx + fx * surf.speed * step, by + fy * surf.speed * step
	local _, nwh = get_water_h(nx, ny, bz + 4.0)
	local pitch_deg = math.clamp(math.deg(math.atan2(wh_f - wh, 1.4)), -24.0, 24.0)
	local roll_deg  = math.clamp(surf.balance * 28.0 + lr * 18.0, -35.0, 35.0)
	ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b->", surf.ent, nx, ny, nwh + 0.06, false, false, false)
	ncall("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", surf.ent, pitch_deg, roll_deg, surf.heading, 2, true)

	if surf.cam ~= nil then
		local cx, cy, cz = nx - fx * 5.2 + rx * 0.8, ny - fy * 5.2 + ry * 0.8, nwh + 2.35
		ncall("CAMERA::SET_CAM_COORD", "i32,v3->", surf.cam, cx, cy, cz)
		ncall("CAMERA::POINT_CAM_AT_COORD", "i32,v3->", surf.cam, nx + fx * 2.5, ny + fy * 2.5, nwh + 1.0)
	end
end

-- ---------------------------------------------------------------------------
-- Skateboarding Lifecycle & *Skate*-Inspired Trick / Grind Physics
-- ---------------------------------------------------------------------------
local function stop_skateboarding(bail: boolean)
	if not skate.active then return end
	local bid = skate.board_id
	skate.active = false
	if skate.cam ~= nil then
		ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, true, 320, true, false, 0)
		ncall("CAMERA::DESTROY_CAM", "i32,b->", skate.cam, false)
		skate.cam = nil
	end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) then
		ncall("ENTITY::DETACH_ENTITY", "h,b,b->", ped, true, true)
		ncall("ENTITY::SET_ENTITY_COLLISION", "h,b,b->", ped, true, true)
		if bail then
			ncall("PED::_REQUEST_RAGDOLL_FOR_PED", "h,i32,i32,i32,b,b,b->", ped, 1200, 1200, 0, false, false, false)
			notice("BAIL!", "Clipped the landing — watch your board rotation before touching down!")
		end
	end
	delete_ent_safe(skate.ent); skate.ent = nil
	skate.board_id = nil
	if not bail and bid ~= nil then carry_board(bid) end
end

local function start_skateboarding(board_id: string)
	if skate.active or surf.active then return end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	local ph = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0.0
	if not (px and py and pz) then return end

	drop_carried_board()
	local gz = local_ground_z(px, py, pz) or pz
	local o = spawn_board_prop(board_id, px, py, gz + 0.08)
	if o == nil then return end

	ncall("ENTITY::SET_ENTITY_COLLISION", "h,b,b->", ped, false, false)
	ncall("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32,b->",
		ped, o, 0, 0.0, 0.0, 0.96, 0.0, 0.0, 0.0, false, false, false, false, 2, true)

	local cam = ncall("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
		CAMERA_TYPE, px, py - 3.6, gz + 1.85, -10.0, 0.0, ph, 56.0, true, ROT_ZYX)
	if type(cam) == "number" and cam ~= 0 then
		ncall("CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, true)
		ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 300, true, false, 0)
	else
		cam = nil
	end

	skate.active = true
	skate.board_id = board_id
	skate.ent = o
	skate.speed = 3.5
	skate.heading = ph
	skate.vz = 0.0
	skate.z_off = 0.0
	skate.airborne = false
	skate.grinding = false
	skate.ollie_charge = 0.0
	skate.flip_pitch = 0.0
	skate.flip_roll = 0.0
	skate.trick_name = ""
	skate.combo_xp = 0.0
	skate.cam = cam
	skate.prev_exit = true
	play_snd("select")
	notice("Skating", "Tap [Shift/A] push · Hold & release [Space/X] Ollie · Flick [LMB/RMB/A/D] mid-air for Kickflip/Heelflip/360 Shuvit · [F/Y] pick up.")
end

local function tick_skateboarding(ped: string, step: number)
	if not skate.active or skate.ent == nil or not exists(skate.ent) then
		if skate.active then stop_skateboarding(false) end
		return
	end
	local bd = if skate.board_id ~= nil then Cat.BY_ID[skate.board_id] else nil
	if bd == nil then stop_skateboarding(false); return end

	local who = current_protagonist()
	local prof = store.skate_prof[who] / 100.0
	local ud = -(ncall("PAD::GET_CONTROL_NORMAL", "i32,u32->f32", 0, INP_MOVE_UD) or 0.0)
	local lr = -(ncall("PAD::GET_CONTROL_NORMAL", "i32,u32->f32", 0, INP_MOVE_LR) or 0.0)
	local sprint = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_SPRINT) == true
	local jump   = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_JUMP) == true
	local atk    = ncall("PAD::IS_CONTROL_JUST_PRESSED", "i32,u32->b", 0, INP_ATTACK) == true
	local aim    = ncall("PAD::IS_CONTROL_JUST_PRESSED", "i32,u32->b", 0, INP_AIM) == true
	local exit_k = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_VEH_EXIT) == true
	if exit_k and not skate.prev_exit then stop_skateboarding(false); return end
	skate.prev_exit = exit_k

	local max_v = 11.5 + bd.speed * 0.72 + prof * 3.8
	if not skate.airborne then
		-- Rhythmic pushing boosts momentum smoothly
		if sprint and not skate.prev_sprint then
			skate.speed = math.min(max_v, skate.speed + 3.2 + bd.agility * 0.14)
		elseif ud < -0.25 then
			skate.speed = math.max(0.0, skate.speed - 9.5 * step) -- foot brake
		else
			skate.speed = math.max(0.0, skate.speed - 0.85 * step)
		end
		skate.heading = (skate.heading + lr * (78.0 + bd.agility * 4.5) * step) % 360.0

		-- Charge & release Ollie!
		if jump then
			skate.ollie_charge = math.min(1.0, skate.ollie_charge + step * 2.2)
		elseif skate.prev_jump and skate.ollie_charge > 0.05 then
			skate.airborne = true
			skate.vz = 4.6 + skate.ollie_charge * (2.2 + prof * 1.4)
			skate.z_off = 0.05
			skate.ollie_charge = 0.0
			skate.trick_name = "Ollie"
			skate.combo_xp = 1.2
			play_snd("select")
		end
	else
		-- Mid-air *Skate*-style flip tricks!
		if atk then
			skate.flip_roll += 360.0
			skate.trick_name = if lr < -0.2 then "Heelflip" else "Kickflip"
			skate.combo_xp = math.max(skate.combo_xp, 3.0)
		elseif aim then
			skate.flip_pitch += 360.0
			skate.trick_name = if math.abs(lr) > 0.25 then "360 Varial Flip" else "360 Pop Shuvit"
			skate.combo_xp = math.max(skate.combo_xp, 3.8)
		end
		local spin_speed = 480.0 + bd.agility * 30.0 + prof * 180.0
		if skate.flip_roll > 0 then skate.flip_roll = math.max(0.0, skate.flip_roll - spin_speed * step) end
		if skate.flip_pitch > 0 then skate.flip_pitch = math.max(0.0, skate.flip_pitch - spin_speed * step) end

		skate.z_off += skate.vz * step
		skate.vz -= 15.5 * step
		if skate.z_off <= 0.0 then
			skate.z_off = 0.0
			skate.vz = 0.0
			skate.airborne = false
			-- Check clean landing vs bail (if board still mid-flip!)
			if skate.flip_roll > 55.0 or skate.flip_pitch > 55.0 then
				stop_skateboarding(true)
				return
			end
			skate.flip_roll = 0.0
			skate.flip_pitch = 0.0
			if skate.combo_xp > 0 then
				award_proficiency("skate", skate.combo_xp, "Stomped " .. skate.trick_name .. "!")
				skate.combo_xp = 0.0
			end
		end
	end
	skate.prev_sprint = sprint
	skate.prev_jump = jump

	local bx, by, bz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", skate.ent, true)
	if bx and by and bz then
		local rad = math.rad(skate.heading)
		local fx, fy = -math.sin(rad), math.cos(rad)
		local nx, ny = bx + fx * skate.speed * step, by + fy * skate.speed * step
		local gz = local_ground_z(nx, ny, bz) or bz
		-- Subtle curb/ledge step detection -> automatic 50-50 Grind bonus!
		local step_diff = gz - (bz - skate.z_off)
		if skate.airborne and step_diff > 0.15 and step_diff < 0.75 and skate.vz < 0.5 then
			skate.grinding = true
			skate.grind_t += step
			skate.combo_xp += step * 2.5
			skate.trick_name = "50-50 Curb Grind"
		else
			skate.grinding = false
		end

		ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b->", skate.ent, nx, ny, gz + 0.08 + skate.z_off, false, false, false)
		ncall("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", skate.ent, skate.flip_pitch, skate.flip_roll, skate.heading, 2, true)

		if skate.cam ~= nil then
			local cx, cy, cz = nx - fx * 3.8, ny - fy * 3.8, gz + 1.85 + skate.z_off * 0.4
			ncall("CAMERA::SET_CAM_COORD", "i32,v3->", skate.cam, cx, cy, cz)
			ncall("CAMERA::POINT_CAM_AT_COORD", "i32,v3->", skate.cam, nx + fx * 2.0, ny + fy * 2.0, gz + 1.05)
		end
	end
end

-- ---------------------------------------------------------------------------
-- Native Shop & Home Board Deposit Menus
-- ---------------------------------------------------------------------------
local function open_board_shop_menu(shop_name: string, kind: "surf" | "skate" | "both", keeper_ped: string?)
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	if G.is_other_ui_active("board_shop") then return end

	local choices: { string } = {}
	local entries: { { act: string, board: Cat.BoardDef } } = {}
	for _, b in ipairs(Cat.BOARDS) do
		if kind == "both" or b.kind == kind then
			local own = store.owned[b.id] == true
			if own then
				table.insert(choices, string.format("%s [OWNED] — Take Now  (Sell for $%d via Home Rack)", b.name, b.sell_price))
				table.insert(entries, { act = "equip", board = b })
				table.insert(choices, string.format("Sell %s  (+$%d)", b.name, b.sell_price))
				table.insert(entries, { act = "sell", board = b })
			else
				table.insert(choices, string.format("Buy %s — $%d  [SPD %d STAB %d AGL %d]", b.name, b.price, b.speed, b.stability, b.agility))
				table.insert(entries, { act = "buy", board = b })
			end
		end
	end

	if not G.ui_acquire("board_shop", "menu") then return end
	local ok_m = pcall(GameUI.menu, shop_name, choices, function(idx: number?)
		G.ui_release("board_shop")
		if type(idx) ~= "number" or idx < 1 or idx > #entries then return end
		local ent = entries[idx]
		local b = ent.board
		if ent.act == "buy" then
			if not charge_player(b.price) then
				Talk.speak(keeper_ped, "Board Shop", "local_realty", "bye", "Need $" .. tostring(b.price) .. " for that board.", 3400)
				play_snd("back")
				return
			end
			store.owned[b.id] = true
			save_store()
			carry_board(b.id)
			Talk.speak(keeper_ped, "Board Shop", "local_realty", "buy", "Sweet choice — strapped fresh wax and ready. Mount it on your car roof or store it at home anytime.", 4200)
		elseif ent.act == "equip" then
			carry_board(b.id)
		elseif ent.act == "sell" then
			store.owned[b.id] = nil
			if carried_board_id == b.id then drop_carried_board() end
			save_store()
			pay_player(b.sell_price)
			play_snd("select")
			notice("Board Sold", string.format("Sold %s for +$%d.", b.name, b.sell_price))
		end
	end)
	if not ok_m then G.ui_release("board_shop") end
end

local function open_home_deposit_menu(rack_name: string)
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	if G.is_other_ui_active("board_deposit") then return end

	local choices: { string } = {}
	local entries: { { act: string, id: string } } = {}
	if carried_board_id ~= nil then
		local cb = Cat.BY_ID[carried_board_id]
		table.insert(choices, "Store Carried Board (" .. (cb and cb.name or carried_board_id) .. ") in Deposit")
		table.insert(entries, { act = "store", id = carried_board_id })
	end
	for _, b in ipairs(Cat.BOARDS) do
		if store.owned[b.id] and carried_board_id ~= b.id then
			table.insert(choices, string.format("Carry Out %s (%s)", b.name, if b.kind == "surf" then "Surfboard" else "Skateboard"))
			table.insert(entries, { act = "take", id = b.id })
		end
	end
	if #choices == 0 then
		table.insert(choices, "Board Deposit Empty — Buy boards at any Surf or Skate shop")
		table.insert(entries, { act = "noop", id = "" })
	end

	if not G.ui_acquire("board_deposit", "menu") then return end
	local ok_m = pcall(GameUI.menu, rack_name, choices, function(idx: number?)
		G.ui_release("board_deposit")
		if type(idx) ~= "number" or idx < 1 or idx > #entries then return end
		local e = entries[idx]
		if e.act == "store" then
			drop_carried_board()
			play_snd("select")
			notice("Board Stored", "Safely racked in your home deposit.")
		elseif e.act == "take" then
			carry_board(e.id)
		end
	end)
	if not ok_m then G.ui_release("board_deposit") end
end

-- ---------------------------------------------------------------------------
-- Dynamic World Scanners: Shops w/ Boards, Vehicle Roof Rack, Home Deposits!
-- ---------------------------------------------------------------------------
local npc_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })
local shop_spawned: { [string]: boolean } = {}
local shop_handles: { [string]: string } = {}
local dyn_shop_active = false
local veh_focus_handle: string? = nil
local deposit_focus_id: string? = nil

local function scan_dynamic_board_props(px: number, py: number, pz: number)
	local found_kind: ("surf" | "skate")? = nil
	for _, h in ipairs(Cat.SURF_SHOP_DETECT_PROPS) do
		local o = ncall("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", px, py, pz, 7.5, h, 0, false)
		if exists(o) and o ~= carried_ent and o ~= roof_ent and o ~= surf.ent then
			found_kind = "surf"; break
		end
	end
	if found_kind == nil then
		for _, h in ipairs(Cat.SKATE_SHOP_DETECT_PROPS) do
			local o = ncall("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", px, py, pz, 7.5, h, 0, false)
			if exists(o) and o ~= carried_ent and o ~= roof_ent and o ~= skate.ent then
				found_kind = "skate"; break
			end
		end
	end
	if found_kind ~= nil then
		if not dyn_shop_active then
			dyn_shop_active = true
			local k = found_kind
			Focus.register({
				id = "board_dyn_shop",
				pos = { x = px, y = py, z = pz },
				name = if k == "surf" then "Surfboard Rack" else "Skateboard Display",
				role = "Board Shop",
				max_dist = 6.0,
				actions = function()
					return { { label = if k == "surf" then "Buy / Sell Surfboards" else "Buy / Sell Skateboards", on_press = function() open_board_shop_menu("Leonida Board Shop", k, nil) end } }
				end,
			})
		end
	elseif dyn_shop_active then
		Focus.unregister("board_dyn_shop")
		dyn_shop_active = false
	end
end

-- ---------------------------------------------------------------------------
-- Main Tick Loop
-- ---------------------------------------------------------------------------
local scan_t = 0.0
local prev_drop_jump = false

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	if not vise.native.available() then return end

	Talk.tick(step)
	npc_cast:tick(step)
	if not G.is_story_mode() then return end

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end

	-- Render sleek animated proficiency bar ONLY during active XP surge (fades out cleanly!)
	if prof_bar.active then
		prof_bar.timer -= step
		prof_bar.disp_val = prof_bar.disp_val + (prof_bar.cur_val - prof_bar.disp_val) * math.min(1.0, step * 5.0)
		local sw, sh = G.screen_size()
		local u = sh / 1080.0
		local bw, bh = 380 * u, 56 * u
		local bx, by = (sw - bw) * 0.5, sh - 122 * u
		local a = math.clamp(prof_bar.timer / 0.6, 0.0, 1.0)
		UI.rect(bx, by, bw, bh, 18, 18, 28, math.floor(215 * a))
		UI.rect(bx, by, bw, 3 * u, 240, 108, 168, math.floor(245 * a))
		UI.text(bx + 14 * u, by + 9 * u, prof_bar.label .. "  ·  " .. prof_bar.rank_name, 14 * u, 242, 240, 245, math.floor(245 * a))
		UI.rect(bx + 14 * u, by + 32 * u, bw - 28 * u, 8 * u, 48, 48, 64, math.floor(220 * a))
		UI.rect(bx + 14 * u, by + 32 * u, (bw - 28 * u) * (prof_bar.disp_val / 100.0), 8 * u, 244, 123, 32, math.floor(245 * a))
		UI.text(bx + 14 * u, by + 42 * u, prof_bar.trick_line, 12 * u, 215, 195, 220, math.floor(225 * a))
		if prof_bar.timer <= 0 then prof_bar.active = false end
	end

	if surf.active then tick_surfing(ped :: string, step); return end
	if skate.active then tick_skateboarding(ped :: string, step); return end

	-- Carrying board triggers: auto-surf when wading into ocean; quick-drop skateboard on pavement!
	if carried_board_id ~= nil then
		local bd = Cat.BY_ID[carried_board_id]
		local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
		if bd ~= nil and px and py and pz and ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) ~= true then
			if bd.kind == "surf" then
				local has_w, wh = get_water_h(px, py, pz + 2.0)
				if has_w and (wh - pz) > 0.35 then
					start_surfing(carried_board_id)
					return
				end
			else
				local jmp = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_JUMP) == true
				if jmp and not prev_drop_jump then
					start_skateboarding(carried_board_id)
					prev_drop_jump = true
					return
				end
				prev_drop_jump = jmp
			end
		end
	end

	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	if not (px and py and pz) then return end

	scan_t -= step
	if scan_t <= 0 then
		scan_t = 0.70

		-- 1. Dedicated Coastal Surf & Skate Shops
		for _, sh in ipairs(Cat.SHOPS) do
			local d = dist2d(px, py, sh.x, sh.y)
			if d < 20.0 and not Discovery.has_seen("vicefix_surf_skate") and ncall("CAMERA::IS_GAMEPLAY_CAM_RENDERING", "->b") == true then
				Discovery.trigger({
					id = "vicefix_surf_skate",
					kicker = "FIRST DISCOVERY  ·  SURF & SKATE",
					title = "SURFING & SKATEBOARDING",
					body = "Buy boards at any shop with surfboards or skateboards on display, store them in your Home Board Deposit, strap your surfboard onto your car roof (LT / RMB on vehicle), and level up Jason and Lucia's Surfing & Skateboarding proficiency!",
					footer = "ROOF RACKS  ·  OCEAN WAVES  ·  STREET TRICKS",
					look_at = { x = sh.x, y = sh.y, z = sh.z },
				})
			end
			if d < 58.0 and not shop_spawned[sh.id] then
				local gz = local_ground_z(sh.x, sh.y, sh.z) or sh.z
				shop_spawned[sh.id] = true
				npc_cast:spawn_async({
					model = sh.model, x = sh.x, y = sh.y, z = gz,
					heading = sh.h, snap_ground = false, invincible = true,
					block_non_temp_events = true, mission_entity = true, behavior = "none", tag = sh.id,
				}, function(np, _err)
					if np ~= nil and exists(np) then
						shop_handles[sh.id] = np
						Talk.setup_living_npc(np, Talk.SCENARIOS.ARMS_CROSSED, sh.h)
						Focus.register({
							id = "board_" .. sh.id, entity = np, name = sh.keeper, role = sh.name, max_dist = 6.5,
							actions = function()
								return {
									{ label = "Talk", on_press = function() Talk.speak(np, sh.keeper, "local_realty", "greet", "Swell's clean out on Vice Beach and the curbs downtown are waxed. Need a fresh board?", 4000) end },
									{ label = "Buy / Sell Boards", on_press = function() open_board_shop_menu(sh.name, sh.kind, np) end },
								}
							end,
						})
					else
						shop_spawned[sh.id] = false
					end
				end)
			elseif d < 55.0 and shop_handles[sh.id] ~= nil and exists(shop_handles[sh.id]) then
				local gz = local_ground_z(sh.x, sh.y, sh.z) or sh.z
				Talk.maintain_living_npc(shop_handles[sh.id], sh.x, sh.y, gz, sh.h, Talk.SCENARIOS.ARMS_CROSSED)
			end
		end

		-- 2. Dynamic scanner for ANY shop on the map displaying surfboards/skateboards!
		scan_dynamic_board_props(px, py, pz)

		-- 3. Home Board Deposit Racks (LT/RMB near any safehouse!)
		local near_dep: any = nil
		for _, dp in ipairs(Cat.HOME_DEPOSITS) do
			if dist2d(px, py, dp.x, dp.y) < 7.5 then near_dep = dp; break end
		end
		if near_dep ~= nil then
			if deposit_focus_id ~= near_dep.id then
				if deposit_focus_id ~= nil then Focus.unregister("board_home_dep") end
				deposit_focus_id = near_dep.id
				Focus.register({
					id = "board_home_dep", pos = { x = near_dep.x, y = near_dep.y, z = near_dep.z },
					name = near_dep.name, role = "Home Board Deposit", max_dist = 6.0,
					actions = function()
						return { { label = "Open Home Board Deposit", on_press = function() open_home_deposit_menu(near_dep.name) end } }
					end,
				})
			end
		elseif deposit_focus_id ~= nil then
			Focus.unregister("board_home_dep")
			deposit_focus_id = nil
		end

		-- 4. Vehicle Roof-Rack Focus (Strap carried board to car roof / Unload from roof!)
		if (carried_board_id ~= nil or roof_veh ~= nil) and ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) ~= true then
			local best_v: string? = nil
			local best_d = 4.6
			for _, vh in ipairs(World.get_all_vehicles()) do
				if exists(vh) then
					local vx, vy, vz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", vh, true)
					if vx and vy and vz and math.abs(vz - pz) < 3.0 then
						local d = dist2d(px, py, vx, vy)
						if d < best_d then best_d = d; best_v = vh end
					end
				end
			end
			if best_v ~= nil and veh_focus_handle ~= best_v then
				Focus.unregister("board_veh_roof")
				veh_focus_handle = best_v
				local vref = best_v
				Focus.register({
					id = "board_veh_roof", entity = vref, name = "Vehicle Roof Rack", role = "Board Transport", max_dist = 4.8,
					actions = function(): { Focus.FocusAction }
						local acts: { Focus.FocusAction } = {}
						if carried_board_id ~= nil then
							table.insert(acts, { label = "Strap Board to Vehicle Roof", on_press = function() mount_board_on_vehicle_roof(vref) end })
						end
						if roof_veh == vref and roof_board_id ~= nil then
							table.insert(acts, { label = "Take Board Off Roof", on_press = function() unload_board_from_roof() end })
						end
						return acts
					end,
				})
			elseif best_v == nil and veh_focus_handle ~= nil then
				Focus.unregister("board_veh_roof")
				veh_focus_handle = nil
			end
		elseif veh_focus_handle ~= nil then
			Focus.unregister("board_veh_roof")
			veh_focus_handle = nil
		end
	end
end)

vise.on_unload(function(reason: string)
	if reason == "shutdown" then return end
	pcall(function() stop_surfing(false) end)
	pcall(function() stop_skateboarding(false) end)
	pcall(drop_carried_board)
	pcall(function() delete_ent_safe(roof_ent); roof_ent = nil end)
	pcall(function() npc_cast:cleanup() end)
end)
