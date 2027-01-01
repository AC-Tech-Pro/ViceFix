--!strict
-- Leonida Post-Purchase & Adoption Cinematics (`scripts/lib/leonida_cinematics.luau`)
--
-- Smooth Rockstar-style scripted camera & animation handoffs after:
--   1. Vehicle Purchase: hero tracking camera watching player walk up & climb into driver's seat / helm / cockpit
--   2. Pet Adoption: warm low-angle camera playing GTA VI's native Jason/Lucia animal petting animation
--   3. Hotel Check-In: smooth desk-to-door/elevator reveal (ZERO teleports!) leaving player walking in physically
--   4. Property / Storage Purchase: architectural crane sweep leaving player physically at the doorstep/pier

local Cinematics = {}
local G = require("leonida_ui")

local NO_ENTITY = string.rep("\0", 16)
local CAMERA_TYPE = vise.joaat("DEFAULT_SCRIPTED_CAMERA")
local ROT_ZYX = 2
local JASON_HASH = "0xC2EF4E3028B7EF11" -- vise-validate: model-hash
local LUCIA_HASH = "0x0D55AC9A19F4487A" -- vise-validate: model-hash

local PAT_DICT_JASON = vise.joaat("gameplay@gestures@animal_interaction@jason@standing@patting@1h")
local PAT_DICT_LUCIA = vise.joaat("gameplay@gestures@animal_interaction@lucia@standing@patting@1h")
local PAT_CLIP_PLAYER = vise.joaat("pat_a")
local PAT_CLIP_ANIMAL = vise.joaat("pat_a_animal")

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

local function point_rot(cx: number, cy: number, cz: number, tx: number, ty: number, tz: number): (number, number)
	local dx, dy, dz = tx - cx, ty - cy, tz - cz
	local horiz = math.max(0.05, math.sqrt(dx * dx + dy * dy))
	local pitch = math.atan2(dz, horiz)
	local yaw = math.atan2(-dx, dy)
	return pitch, yaw
end

-- Build binary-verified 1.0.2.1 0x90-byte `ScriptedAnimParams` for `TASK::PLAY_ENTITY_SCRIPTED_ANIM` (`h,sbuf->`)
local function play_scripted_anim(ent: string, dict_hash: number, clip_hash: number, dur_ms: number)
	if not exists(ent) then return end
	local params = buffer.create(0x90)
	buffer.writeu32(params, 0x08, dict_hash)
	buffer.writeu32(params, 0x0C, clip_hash)
	buffer.writef32(params, 0x10, 0.0)   -- startPhase
	buffer.writef32(params, 0x14, 1.0)   -- playbackRate
	buffer.writef32(params, 0x18, 1.0)   -- weight
	buffer.writeu32(params, 0x1C, 0)     -- filterHash
	buffer.writef32(params, 0x20, 0.25)  -- blendInDuration (s)
	buffer.writef32(params, 0x24, 0.30)  -- blendOutDuration (s)
	buffer.writei32(params, 0x28, dur_ms)
	buffer.writef32(params, 0x50, -1.0)  -- blendInOverride = -1.0 (use +0x20)
	buffer.writeu8(params, 0x88, 0)      -- bUseClipSet = 0 (anim dict mode)
	ncall("TASK::PLAY_ENTITY_SCRIPTED_ANIM", "h,sbuf->", ent, params)
end

type ActiveCin = {
	kind: string, -- "vehicle" | "pet" | "hotel" | "property"
	cam: number?,
	timer: number,
	max_dur: number,
	veh: string?,
	pet: string?,
	anim_dict: number?,
	anim_started: boolean,
	is_domestic: boolean,
	seated_at: number?,
	cx0: number, cy0: number, cz0: number,
	cx1: number, cy1: number, cz1: number,
	tx0: number, ty0: number, tz0: number,
	tx1: number, ty1: number, tz1: number,
	fov: number,
	on_done: (() -> ())?,
}

local active: ActiveCin? = nil

function Cinematics.is_active(): boolean
	return active ~= nil
end

local function destroy_cam(cam: number?, blend_ms: number)
	if cam ~= nil then
		ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, blend_ms > 0, blend_ms, true, false, 0)
		ncall("CAMERA::DESTROY_CAM", "i32,b->", cam, false)
	end
end

function Cinematics.stop()
	local c = active
	if c == nil then return end
	active = nil
	G.end_safe_scene("cinematic")
	G.ui_release("cinematic")
	destroy_cam(c.cam, 550)
	ncall("STREAMING::LOAD_SCENE_STOP", "->")
	ncall("STREAMING::CLEAR_FOCUS", "->")
	if c.anim_dict ~= nil then
		ncall("STREAMING::REMOVE_ANIM_DICT", "u32->", c.anim_dict)
	end
	if c.on_done ~= nil then
		pcall(c.on_done)
	end
end

local function create_hero_cam(cx: number, cy: number, cz: number, tx: number, ty: number, tz: number, fov: number): number?
	local pitch, yaw = point_rot(cx, cy, cz, tx, ty, tz)
	local cam = ncall("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
		CAMERA_TYPE, cx, cy, cz, pitch, 0.0, yaw, fov, true, ROT_ZYX)
	if type(cam) == "number" and cam ~= 0 then
		G.ui_acquire("cinematic", "cinematic")
		G.begin_safe_scene("cinematic", "scene")
		ncall("CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, true)
		ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 450, true, false, 0)
		return cam
	end
	return nil
end

-- 1. Vehicle Purchase Cinematic: 100% walk-in continuity (ZERO teleports!).
--    If player is close to the delivered vehicle, naturally walks them in via TASK_ENTER_VEHICLE;
--    for boats or distant tarmac bays, plays a clean hero reveal orbit leaving player physically on-site.
function Cinematics.play_vehicle_purchase(veh: string, kind: string, on_done: (() -> ())?)
	Cinematics.stop()
	if not exists(veh) then
		if on_done then pcall(on_done) end
		return
	end
	local player = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(player) then
		if on_done then pcall(on_done) end
		return
	end

	local vx, vy, vz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", veh, true)
	local vh = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", veh) or 0.0
	if not (vx and vy and vz) then
		if on_done then pcall(on_done) end
		return
	end

	local fx, fy = -math.sin(vh), math.cos(vh)
	local rx, ry = math.cos(vh), math.sin(vh)
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", player, true)
	local dist_to_veh = if (px and py and pz) then math.sqrt((vx - px) * (vx - px) + (vy - py) * (vy - py)) else 999.0

	-- Zero teleportation: if delivered right beside the player on land, walk cleanly into the driver's seat!
	if kind ~= "boat" and dist_to_veh <= 18.0 then
		ncall("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", player, veh, -1, -1, 1.35, 1)
	elseif kind == "boat" and dist_to_veh <= 16.0 then
		-- Walk smoothly to look out over the newly moored vessel without warping onto water
		ncall("TASK::TASK_LOOK_AT_ENTITY", "h,h,i32,b,i32,u64->", player, veh, 3200, false, 2, 0)
	end

	local dist = if kind == "plane" then 11.5 elseif kind == "heli" then 9.0 elseif kind == "boat" then 9.5 else 6.2
	local lift = if kind == "plane" or kind == "heli" then 3.2 else 2.1
	local cx0 = vx + fx * dist * 0.85 - rx * dist * 0.65
	local cy0 = vy + fy * dist * 0.85 - ry * dist * 0.65
	local cz0 = vz + lift
	local cx1 = vx + fx * dist * 0.55 - rx * dist * 0.90
	local cy1 = vy + fy * dist * 0.55 - ry * dist * 0.90
	local cz1 = vz + lift + 0.45

	local cam = create_hero_cam(cx0, cy0, cz0, vx, vy, vz + 0.8, 46.0)
	active = {
		kind = "vehicle",
		cam = cam,
		timer = 0.0,
		max_dur = if (kind == "boat" or dist_to_veh > 18.0) then 2.8 else 4.2,
		veh = veh,
		anim_started = true,
		is_domestic = false,
		cx0 = cx0, cy0 = cy0, cz0 = cz0,
		cx1 = cx1, cy1 = cy1, cz1 = cz1,
		tx0 = vx, ty0 = vy, tz0 = vz + 0.8,
		tx1 = vx, ty1 = vy, tz1 = vz + 0.9,
		fov = 46.0,
		on_done = on_done,
	}
end

-- 2. Pet Adoption Cinematic: Jason/Lucia native petting animation beside newly adopted pet!
function Cinematics.play_pet_adoption(pet_ped: string, is_domestic: boolean, on_done: (() -> ())?)
	Cinematics.stop()
	local player = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not (exists(player) and exists(pet_ped)) then
		if on_done then pcall(on_done) end
		return
	end

	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", player, true)
	local ph = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", player) or 0.0
	if not (px and py and pz) then
		if on_done then pcall(on_done) end
		return
	end

	local fx, fy = -math.sin(ph), math.cos(ph)
	local rx, ry = math.cos(ph), math.sin(ph)
	local pet_dist = if is_domestic then 1.12 else 2.25
	local ax, ay = px + fx * pet_dist, py + fy * pet_dist
	ncall("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", pet_ped, false, false)
	ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", pet_ped, ax, ay, pz + 0.15, false, false, false, 0)
	ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", pet_ped, ph + math.pi)
	ncall("TASK::TASK_LOOK_AT_ENTITY", "h,h,i32,b,i32,u64->", pet_ped, player, 4000, false, 2, 0)
	ncall("TASK::TASK_LOOK_AT_ENTITY", "h,h,i32,b,i32,u64->", player, pet_ped, 4000, false, 2, 0)

	local pmod = tostring(ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", player) or "")
	local dict = if string.upper(pmod) == string.upper(LUCIA_HASH) then PAT_DICT_LUCIA else PAT_DICT_JASON
	if string.upper(pmod) == string.upper(JASON_HASH) then dict = PAT_DICT_JASON end
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", dict)

	local mx, my = (px + ax) * 0.5, (py + ay) * 0.5
	local cx0 = mx + rx * 2.35 + fx * 0.65
	local cy0 = my + ry * 2.35 + fy * 0.65
	local cz0 = pz + 0.88
	local cx1 = mx + rx * 2.10 - fx * 0.85
	local cy1 = my + ry * 2.10 - fy * 0.85
	local cz1 = pz + 1.05

	local cam = create_hero_cam(cx0, cy0, cz0, mx, my, pz + 0.45, 42.0)
	active = {
		kind = "pet",
		cam = cam,
		timer = 0.0,
		max_dur = 3.4,
		pet = pet_ped,
		anim_dict = dict,
		anim_started = false,
		is_domestic = is_domestic,
		cx0 = cx0, cy0 = cy0, cz0 = cz0,
		cx1 = cx1, cy1 = cy1, cz1 = cz1,
		tx0 = mx, ty0 = my, tz0 = pz + 0.45,
		tx1 = mx, ty1 = my, tz1 = pz + 0.52,
		fov = 42.0,
		on_done = on_done,
	}
end

-- 3. Hotel Check-In Reveal Cinematic (ZERO teleports — stays safely at player's walkable spot, panning to elevator/door!)
function Cinematics.play_hotel_checkin(desk_x: number, desk_y: number, desk_z: number, target_x: number, target_y: number, target_z: number, on_done: (() -> ())?)
	Cinematics.stop()
	local player = ncall("PLAYER::PLAYER_PED_ID", "->h")
	local px, py, pz = if exists(player) then ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", player, true) else nil, nil, nil
	local bx = px or desk_x
	local by = py or (desk_y - 2.2)
	local bz = pz or desk_z

	local dx, dy = target_x - bx, target_y - by
	local len = math.max(1.0, math.sqrt(dx * dx + dy * dy))
	local ux, uy = dx / len, dy / len

	-- Start at player's guaranteed walkable indoor position (never behind desk walls!) and glide gently toward target
	local glide = math.min(2.2, len * 0.25)
	local cx0 = bx
	local cy0 = by
	local cz0 = bz + 1.62
	local cx1 = bx + ux * glide
	local cy1 = by + uy * glide
	local cz1 = bz + 1.68

	local cam = create_hero_cam(cx0, cy0, cz0, desk_x, desk_y, desk_z + 1.35, 48.0)
	active = {
		kind = "hotel",
		cam = cam,
		timer = 0.0,
		max_dur = 2.6,
		anim_started = true,
		is_domestic = false,
		cx0 = cx0, cy0 = cy0, cz0 = cz0,
		cx1 = cx1, cy1 = cy1, cz1 = cz1,
		tx0 = desk_x, ty0 = desk_y, tz0 = desk_z + 1.35,
		tx1 = target_x, ty1 = target_y, tz1 = target_z + 1.35,
		fov = 48.0,
		on_done = on_done,
	}
end

-- 4. Property / Storage Purchase Cinematic: architectural crane sweep — ZERO cross-map player teleports!
--    Streams the property cleanly via LOAD_SCENE_START_SPHERE (never SET_HD_AREA) and returns camera to player on-site.
function Cinematics.play_property_purchase(x: number, y: number, z: number, heading: number, _arrive_there: boolean, on_done: (() -> ())?)
	Cinematics.stop()
	local fx, fy = -math.sin(heading), math.cos(heading)
	local rx, ry = math.cos(heading), math.sin(heading)

	-- Stream remote property safely without ever teleporting the player or calling SET_HD_AREA
	ncall("STREAMING::SET_FOCUS_POS_AND_VEL", "v3,v3->", x, y, z + 1.5, 0.0, 0.0, 0.0)
	ncall("STREAMING::LOAD_SCENE_START_SPHERE", "v3,f32,i32->b", x, y, z + 1.5, 36.0, 0)

	local cx0 = x + fx * 15.0 + rx * 10.0
	local cy0 = y + fy * 15.0 + ry * 10.0
	local cz0 = z + 9.5
	local cx1 = x + fx * 6.5 - rx * 4.5
	local cy1 = y + fy * 6.5 - ry * 4.5
	local cz1 = z + 2.8

	local cam = create_hero_cam(cx0, cy0, cz0, x, y, z + 2.2, 48.0)
	active = {
		kind = "property",
		cam = cam,
		timer = 0.0,
		max_dur = 3.2,
		anim_started = true,
		is_domestic = false,
		cx0 = cx0, cy0 = cy0, cz0 = cz0,
		cx1 = cx1, cy1 = cy1, cz1 = cz1,
		tx0 = x, ty0 = y, tz0 = z + 2.5,
		tx1 = x, ty1 = y, tz1 = z + 1.2,
		fov = 48.0,
		on_done = on_done,
	}
end

function Cinematics.tick(dt: number)
	local c = active
	if c == nil then return end
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	c.timer += step

	-- Smooth ease-in-out cubic camera motion
	local t = math.clamp(c.timer / math.max(0.5, c.max_dur), 0.0, 1.0)
	local ease = if t < 0.5 then (4 * t * t * t) else (1 - math.pow(-2 * t + 2, 3) / 2)

	if c.cam ~= nil then
		local cx = c.cx0 + (c.cx1 - c.cx0) * ease
		local cy = c.cy0 + (c.cy1 - c.cy0) * ease
		local cz = c.cz0 + (c.cz1 - c.cz0) * ease
		local tx = c.tx0 + (c.tx1 - c.tx0) * ease
		local ty = c.ty0 + (c.ty1 - c.ty0) * ease
		local tz = c.tz0 + (c.tz1 - c.tz0) * ease
		local pitch, yaw = point_rot(cx, cy, cz, tx, ty, tz)
		ncall("CAMERA::SET_CAM_COORD", "i32,v3,b->", c.cam, cx, cy, cz, false)
		ncall("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", c.cam, pitch, 0.0, yaw, ROT_ZYX, false)
	end

	if c.kind == "pet" and not c.anim_started and c.anim_dict ~= nil then
		if ncall("STREAMING::HAS_ANIM_DICT_LOADED", "u32->b", c.anim_dict) == true or c.timer > 0.75 then
			c.anim_started = true
			local player = ncall("PLAYER::PLAYER_PED_ID", "->h")
			if exists(player) then
				play_scripted_anim(player, c.anim_dict, PAT_CLIP_PLAYER, 2600)
			end
			if c.is_domestic and exists(c.pet) then
				play_scripted_anim(c.pet :: string, c.anim_dict, PAT_CLIP_ANIMAL, 2600)
			end
		end
	elseif c.kind == "vehicle" and exists(c.veh) then
		local player = ncall("PLAYER::PLAYER_PED_ID", "->h")
		if exists(player) and ncall("PED::IS_PED_IN_VEHICLE", "h,h,b->b", player, c.veh, false) == true then
			if c.seated_at == nil then
				c.seated_at = c.timer
			elseif c.timer - (c.seated_at :: number) >= 0.75 then
				Cinematics.stop()
				return
			end
		end
	end

	if c.timer >= c.max_dur then
		Cinematics.stop()
	end
end

return Cinematics
