--!strict
-- Leonida Physical Tiered Dealerships, Brokerages & Real Storage v4.0 (`scripts/leonida_dealers.luau`)
--
-- v4.0 Native Rockstar Visual & UX Overhaul:
--   * Authentic GTA VI Focus-On-NPC Interaction (`LT` / `L2` / `Right-Click`) — ZERO floating walk-up boxes!
--   * Vehicle Showrooms follow GTA VI's native Pay 'n' Spray / Mod Shop schema:
--       - Smooth dark-slate left curtain fading cleanly into the unobstructed sunlit 3D showcase vehicle
--       - Condensed uppercase showroom title + slanted parallelogram top tabs (`[L1/Q] ... [R1/E]`)
--       - Hairline-divided catalog rows with white-to-transparent sweep highlight + thin scrollbar + `1 / N` counter
--       - Top-right native shadowed BuckMe / Cash balance + bottom-right outlined Rockstar button hints
--       - Compact bottom-right GTA VI info_box showcase card with hardware-drawn photo & flat bordered stat bars
--   * Real Estate Brokerages follow GTA VI's native Settings magenta-plum + palms schema with open editorial detail
--   * Strictly class-tiered dealerships, physical vehicle storage persistence, native GTA VI voices first!

local UI = require("ui_kit")
local Input = UI.input
local World = require("world_helpers")
local NpcDirector = require("npc_director")
local Catalog = require("leonida_catalog")
local Storage = require("leonida_storage")
local Icons = require("leonida_icons")
local Talk = require("leonida_npc_talk")
local Dialogue = require("leonida_dialogue")
local Focus = require("leonida_npc_focus")
local Cinematics = require("leonida_cinematics")
local G = require("leonida_ui")

local ok_gui, GameUI = pcall(function()
	return require("game_ui")
end)

Input.bind("back", { "CONTROL", "LCONTROL", "RCONTROL" }, { "B" }, "Ctrl", "B")
Input.bind("up", { "UP", "W" }, { "DPAD_UP" }, "W/Up", "D-Pad")
Input.bind("down", { "DOWN", "S" }, { "DPAD_DOWN" }, "S/Dn", "D-Pad")
Input.bind("left", { "LEFT", "A" }, { "DPAD_LEFT" }, "A/Lt", "D-Pad")
Input.bind("right", { "RIGHT", "D" }, { "DPAD_RIGHT" }, "D/Rt", "D-Pad")
Input.bind("accept", { "RETURN", "SPACE" }, { "A" }, "Enter", "A")
Input.bind("alt", { "T" }, { "X" }, "T", "X")
Input.bind("extra", { "F" }, { "Y" }, "F", "Y")
Input.bind("tab_left", { "Q" }, { "LB" }, "Q", "LB")
Input.bind("tab_right", { "E" }, { "RB" }, "E", "RB")

local WALLET = 0x96F2DE61
local BUCKME = 0x545AA73A
local SET_HUD_ENABLED = "0xE51744387071BD00"
local INPUT_REVEAL_HUD = vise.joaat("INPUT_REVEAL_HUD")
local INPUT_EXPAND_RADAR = vise.joaat("INPUT_EXPAND_RADAR")
local CAMERA_TYPE = vise.joaat("DEFAULT_SCRIPTED_CAMERA")
local ROT_ZYX = 2
local NO_ENTITY = string.rep("\0", 16)

local function ncall(name: string, sig: string, ...: any): any
	local ok, r = pcall(vise.native.call, name, sig, ...)
	return if ok then r else nil
end

local function set_game_hud(visible: boolean)
	ncall("MAP::_SET_SHOW_MINIMAP_OVERRIDE", "b->", visible)
	ncall(SET_HUD_ENABLED, "b->", visible)
end

local function ncall3(name: string, sig: string, ...: any): (number?, number?, number?)
	local ok, x, y, z = pcall(vise.native.call, name, sig, ...)
	if ok and type(x) == "number" and type(y) == "number" and type(z) == "number" then return x, y, z end
	return nil, nil, nil
end

local function is_entity(h: any): boolean
	return type(h) == "string" and #h == 16 and h ~= NO_ENTITY
end

local function exists(h: any): boolean
	return is_entity(h) and ncall("ENTITY::DOES_ENTITY_EXIST", "h->b", h) == true
end

local function hex_handle(h: string): string
	local t: { string } = {}
	for i = 1, 16 do t[i] = string.format("%02x", string.byte(h, i)) end
	return table.concat(t)
end

local function dist2d(x1: number, y1: number, x2: number, y2: number): number
	local dx, dy = x1 - x2, y1 - y2
	return math.sqrt(dx * dx + dy * dy)
end

local function play_snd(name: string)
	if UI.hooks.sound then pcall(UI.hooks.sound, name) end
end

local function hint(title: string, body: string, sec: number?)
	if ok_gui and type(GameUI) == "table" and type(GameUI.hint) == "function" then
		pcall(GameUI.hint, title, body, sec or 6)
	end
end

local function water_z(x: number, y: number, near_z: number): number?
	local out = buffer.create(16)
	if ncall("WATER::GET_WATER_HEIGHT", "v3,buf->b", x, y, near_z + 5.0, out) == true then
		local z = buffer.readf32(out, 0)
		if z == z and math.abs(z - near_z) < 60 then return z end
	end
	return nil
end

local function ground_z(x: number, y: number, start_z: number): number?
	local oz, on = buffer.create(16), buffer.create(16)
	if ncall("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", x, y, start_z, oz, on) == true then
		local z = buffer.readf32(oz, 0)
		if z == z then return z end
	end
	return nil
end

-- Local-only ground Z probe (NEVER probes sky/roof heights above ref_z + 1.6m!)
local function local_ground_z(x: number, y: number, ref_z: number): number?
	for _, dz in ipairs({ 1.6, 0.8 }) do
		local gz = ground_z(x, y, ref_z + dz)
		if gz ~= nil and math.abs(gz - ref_z) <= 2.2 then
			return gz
		end
	end
	return nil
end

local function get_balance(bucket: number): number
	local v = ncall("VISE::_ADD_CASH", "u32,i64->i64", bucket, 0)
	return if type(v) == "number" and v == v then math.max(0, math.floor(v)) else 0
end

local function charge_money(bucket: number, amount: number): boolean
	if amount <= 0 then return true end
	local before = get_balance(bucket)
	if before < amount then return false end
	local after = ncall("VISE::_ADD_CASH", "u32,i64->i64", bucket, -amount)
	if type(after) == "number" and after <= before - amount + 1 then return true end
	return get_balance(bucket) <= before - amount + 1
end

local function credit_money(bucket: number, amount: number)
	if amount <= 0 then return end
	ncall("VISE::_ADD_CASH", "u32,i64->i64", bucket, math.floor(amount))
end

-- Persistent Config (synced with F11 & Pause > Mods)
local cfg = {
	price_multiplier = 1.0,
	show_blips = true,
	camera_orbit = true,
	npc_voices = true,
	voice_mode = "native_first",
}

local function load_cfg()
	local pm = vise.storage.get("price_multiplier")
	if type(pm) == "number" and pm >= 0.25 and pm <= 5.0 then cfg.price_multiplier = pm end
	local sb = vise.storage.get("show_blips")
	if type(sb) == "boolean" then cfg.show_blips = sb end
	local co = vise.storage.get("camera_orbit")
	if type(co) == "boolean" then cfg.camera_orbit = co end
	local nv = vise.storage.get("npc_voices")
	if type(nv) == "boolean" then cfg.npc_voices = nv end
	local vm = vise.storage.get("voice_mode")
	if type(vm) == "string" and vm ~= "" then
		cfg.voice_mode = vm
	elseif not cfg.npc_voices then
		cfg.voice_mode = "muted"
	end
	Talk.set_voice_mode(cfg.voice_mode)
	vise.storage.set("price_multiplier", cfg.price_multiplier)
	vise.storage.set("show_blips", cfg.show_blips)
	vise.storage.set("camera_orbit", cfg.camera_orbit)
	vise.storage.set("npc_voices", cfg.npc_voices)
	vise.storage.set("voice_mode", cfg.voice_mode)
end
load_cfg()

local function eff_price(base: number): number
	return math.floor(base * cfg.price_multiplier + 0.5)
end

local function broadcast_cfg()
	pcall(vise.events.emit, "leonida:dealers_cfg", { cfg = cfg, stored_count = #Storage.get_vehicles() })
end

-- Spawning & Instant Banish/Delete Cleaner
local helper_ok = false
local banished: { [string]: boolean } = {}
vise.events.on("boat_dealer:helper", function(ready: any) helper_ok = ready == true end)

local function banish_and_delete(h: string?)
	if not exists(h) then return end
	local hs = h :: string
	banished[hs] = true
	ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", hs, false)
	ncall("VEHICLE::SET_BOAT_ANCHOR", "h,b->", hs, false)
	ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", hs, false)
	ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", hs, -3900.0, -7200.0, -45.0, false, false, false, 0)
	if helper_ok then vise.events.emit("boat_dealer:delete", hex_handle(hs)) end
	ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", hs)
	local b = buffer.create(16)
	buffer.writestring(b, 0, hs, 16)
	ncall("ENTITY::SET_VEHICLE_AS_NO_LONGER_NEEDED", "buf->", b)
end

local function find_veh_pool(x: number, y: number, z: number, model: string): string?
	local target = string.upper(model)
	local best: string? = nil
	local best_d2 = 50.0 * 50.0
	for _, h in ipairs(World.get_all_vehicles()) do
		if exists(h) and not banished[h] then
			local m = ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
			if type(m) == "string" and string.upper(m) == target then
				local vx, vy, vz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
				if vx and vy and vz then
					local dx, dy, dz = vx - x, vy - y, vz - z
					local d2 = dx * dx + dy * dy + dz * dz
					if d2 < best_d2 then best_d2 = d2; best = h end
				end
			end
		end
	end
	return best
end

local function dims_of(model: string): (number, number, number)
	local lo, hi = buffer.create(16), buffer.create(16)
	ncall("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", model, lo, hi)
	local w = math.abs(buffer.readf32(hi, 0) - buffer.readf32(lo, 0))
	local l = math.abs(buffer.readf32(hi, 4) - buffer.readf32(lo, 4))
	local h = math.abs(buffer.readf32(hi, 8) - buffer.readf32(lo, 8))
	if w ~= w or w < 0.5 or w > 120 then w = 3.0 end
	if l ~= l or l < 0.5 or l > 120 then l = 6.0 end
	if h ~= h or h < 0.5 or h > 40 then h = 2.0 end
	return l, w, h
end

type SpawnJob = {
	spec: Catalog.VehicleSpec, x: number, y: number, z: number, h: number,
	phase: string, waited: number, asked: number,
	on_done: (string) -> (), on_fail: (string) -> (),
}
local spawn_job: SpawnJob? = nil

local function cancel_spawn()
	if spawn_job ~= nil then
		ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", spawn_job.spec.model)
		spawn_job = nil
	end
	G.end_safe_scene("dealer_spawn")
end

local function start_spawn(spec: Catalog.VehicleSpec, x: number, y: number, z: number, h: number, on_done: (string) -> (), on_fail: (string) -> ())
	cancel_spawn()
	G.begin_safe_scene("dealer_spawn", "spawn")
	spawn_job = {
		spec = spec, x = x, y = y, z = z, h = h,
		phase = "load", waited = 0, asked = 0,
		on_done = on_done, on_fail = on_fail,
	}
	ncall("STREAMING::REQUEST_MODEL", "u64->", spec.model)
end

local function tick_spawn(dt: number)
	local j = spawn_job
	if j == nil then return end
	j.waited += dt
	if j.phase == "load" then
		if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", j.spec.model) == true then
			local z = j.z
			if j.spec.kind == "boat" then
				z = (water_z(j.x, j.y, j.z) or j.z) + 0.45
			else
				local gz = ground_z(j.x, j.y, j.z + 2.4)
				if gz ~= nil and math.abs(gz - j.z) <= 3.0 then z = gz + 0.40 end
			end
			if ncall("VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", j.spec.model, j.x, j.y, z, j.h) == 1 then
				j.phase = "find"
				j.waited = 0
			else
				local fn = j.on_fail; cancel_spawn(); fn("Spawn slot busy")
			end
		elseif j.waited > 6.5 then
			local fn = j.on_fail; cancel_spawn(); fn("Model stream timeout")
		elseif j.waited - j.asked >= 1.0 then
			j.asked = j.waited
			ncall("STREAMING::REQUEST_MODEL", "u64->", j.spec.model)
		end
	elseif j.phase == "find" then
		local h = find_veh_pool(j.x, j.y, j.z, j.spec.model)
		if h ~= nil then
			local fn, spec = j.on_done, j.spec
			cancel_spawn()
			ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
			ncall("VEHICLE::SET_VEHICLE_DIRT_LEVEL", "h,f32->", h, 0.0)
			if spec.kind ~= "boat" then
				ncall("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", h, true, 0, true)
			end
			fn(h)
		elseif j.waited > 3.5 then
			local fn = j.on_fail; cancel_spawn(); fn("Spawned vehicle not located")
		end
	end
end

-- Map Blips (Custom 128x128 GTA VI Icons) & Living Showroom NPCs
local world_blips: { any } = {}
local fac_blips: { any } = {}
local blips_built = false
local npc_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })
local npc_spawned: { [string]: boolean } = {}
local npc_handles: { [string]: string } = {}
local npc_wait_t: { [string]: number } = {}
local test_veh: string? = nil
local test_timer = 0.0
local test_return: { x: number, y: number, z: number }? = nil

local function clear_world_blips()
	for _, b in ipairs(world_blips) do Icons.remove_blip(b) end
	for _, b in ipairs(fac_blips) do Icons.remove_blip(b) end
	table.clear(world_blips)
	table.clear(fac_blips)
	blips_built = false
end

local function ensure_world_blips()
	if not cfg.show_blips then
		if blips_built then clear_world_blips() end
		return
	end
	if blips_built then return end
	for _, sr in ipairs(Catalog.SHOWROOMS) do
		local b = Icons.add_blip(sr.icon, sr.seller.x, sr.seller.y, sr.seller.z, sr.short)
		if b ~= nil then table.insert(world_blips, b) end
	end
	for _, f in ipairs(Storage.get_owned_facilities()) do
		if f.kind ~= "holding" then
			local b = Icons.add_blip(f.icon, f.x, f.y, f.z, "Storage: " .. f.name)
			if b ~= nil then table.insert(fac_blips, b) end
		end
	end
	blips_built = true
end

local function refresh_facility_blips()
	if not cfg.show_blips then return end
	for _, b in ipairs(fac_blips) do Icons.remove_blip(b) end
	table.clear(fac_blips)
	for _, f in ipairs(Storage.get_owned_facilities()) do
		if f.kind ~= "holding" then
			local b = Icons.add_blip(f.icon, f.x, f.y, f.z, "Storage: " .. f.name)
			if b ~= nil then table.insert(fac_blips, b) end
		end
	end
end

-- 3D Showcase Camera, Flagship Floor Displays & Live Vehicle Preview
local cur_sr: Catalog.ShowroomSpec? = nil
local is_open = false
local cam_id: number? = nil
local cam_angle = 0.0
local prev_veh: string? = nil
local prev_model_id: string? = nil
local prev_want_spec: Catalog.VehicleSpec? = nil
local prev_debounce = 0.0
local prev_dims = { l = 6.0, w = 3.0, h = 2.0 }
local prop_stream_id: string? = nil
local prop_stream_want: string? = nil
local prop_stream_debounce = 0.0
local prop_cam_angle = 0.0
local display_veh: string? = nil
local display_sr_id: string? = nil
local display_pending_sr: string? = nil
local open_anim = 0.0

-- Venue contextual booth kit mapping (R8: grounded world desks/pavilions for every showroom!)
local SHOWROOM_KITS: { [string]: string } = {
	vice_dock_yachts     = "exec_pavilion",
	key_lento_boatworks  = "pit_booth",
	autograph_exec_air   = "open_desk",
	southpoint_bush_air  = "pit_booth",
	sunrise_luxury_autos = "open_desk",
	salton_street_autos  = "open_desk",
	gellhorn_motorsports = "pit_booth",
	vice_premier_realty  = "exec_pavilion",
	south_leonida_realty = "exec_pavilion",
}

local function sweep_pad(x: number, y: number, z: number, keep_h: string?, keep_model: string?)
	local km = if keep_model ~= nil then string.upper(keep_model) else nil
	for _, h in ipairs(World.get_all_vehicles()) do
		if exists(h) and not banished[h] and h ~= keep_h and h ~= test_veh then
			local vx, vy, vz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
			if vx and vy and vz then
				local d2 = (vx - x) * (vx - x) + (vy - y) * (vy - y) + (vz - z) * (vz - z)
				if d2 < 9.5 * 9.5 then
					local drv = ncall("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", h, -1)
					if not exists(drv) then
						local m = ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
						if km == nil or type(m) ~= "string" or string.upper(m) ~= km then
							banish_and_delete(h)
						end
					end
				end
			end
		end
	end
end

local function clear_display_veh()
	if display_veh ~= nil then banish_and_delete(display_veh); display_veh = nil end
	display_sr_id = nil
	display_pending_sr = nil
end

local function clear_property_stream()
	if prop_stream_id ~= nil or prop_stream_want ~= nil then
		ncall("STREAMING::LOAD_SCENE_STOP", "->")
		ncall("STREAMING::CLEAR_FOCUS", "->")
		prop_stream_id = nil
		prop_stream_want = nil
		prop_stream_debounce = 0.0
	end
end

local function close_cam()
	clear_property_stream()
	if cam_id ~= nil then
		ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, true, 350, true, false, 0)
		ncall("CAMERA::SET_CAM_ACTIVE", "i32,b->", cam_id, false)
		ncall("CAMERA::DESTROY_CAM", "i32,b->", cam_id, false)
		cam_id = nil
	end
end

-- Live 3D Remote Property Streaming Camera (R3: VRAM-safe debounced streaming + unobstructed architectural framing!)
local function update_property_showcase_cam(dt: number, prop: Catalog.PropertySpec?)
	if prop == nil then close_cam(); return end
	if prop_stream_want ~= prop.id then
		prop_stream_want = prop.id
		-- Immediate stream on first open; gentle 0.38s debounce while rapidly scrolling to prevent VRAM spikes
		prop_stream_debounce = if prop_stream_id == nil then 0.0 else 0.38
		prop_cam_angle = 0.0
	end
	if prop_stream_id ~= prop.id then
		prop_stream_debounce -= dt
		if prop_stream_debounce <= 0 then
			ncall("STREAMING::LOAD_SCENE_STOP", "->")
			ncall("STREAMING::SET_FOCUS_POS_AND_VEL", "v3,v3->", prop.x, prop.y, prop.z + 2.0, 0.0, 0.0, 0.0)
			ncall("STREAMING::LOAD_SCENE_START_SPHERE", "v3,f32,i32->b", prop.x, prop.y, prop.z + 2.0, 36.0, 0)
			prop_stream_id = prop.id
		end
	end
	prop_cam_angle = if cfg.camera_orbit then (prop_cam_angle + dt * 0.14) else 0.0
	local is_mansion = (prop.cat == "mansions" or prop.price >= 250000)
	local away = if is_mansion then 18.5 else 14.5
	local lift = if is_mansion then 7.2 else 5.2
	local a = 0.85 + 0.35 * math.sin(prop_cam_angle)
	local cx = prop.x + math.cos(a) * away
	local cy = prop.y + math.sin(a) * away
	local cz = prop.z + lift
	local tx, ty, tz = prop.x, prop.y, prop.z + (if is_mansion then 2.8 else 2.0)
	local dx, dy, dz = tx - cx, ty - cy, tz - cz
	local pitch = math.atan2(dz, math.max(0.1, math.sqrt(dx * dx + dy * dy)))
	local yaw = math.atan2(-dx, dy)
	if cam_id == nil then
		local c = ncall("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
			CAMERA_TYPE, cx, cy, cz, pitch, 0, yaw, 48.0, true, ROT_ZYX)
		if type(c) == "number" and c ~= 0 then
			cam_id = c
			ncall("CAMERA::SET_CAM_ACTIVE", "i32,b->", c, true)
			ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, false, 0, true, false, 0)
		end
	else
		ncall("CAMERA::SET_CAM_COORD", "i32,v3,b->", cam_id, cx, cy, cz, false)
		ncall("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", cam_id, pitch, 0, yaw, ROT_ZYX, false)
	end
end

local function clear_preview()
	cancel_spawn()
	if prev_veh ~= nil then banish_and_delete(prev_veh); prev_veh = nil end
	prev_model_id = nil
	prev_want_spec = nil
	prev_debounce = 0.0
	if cur_sr ~= nil and (cur_sr :: Catalog.ShowroomSpec).kind ~= "realty" then
		local sr = cur_sr :: Catalog.ShowroomSpec
		sweep_pad(sr.preview.x, sr.preview.y, sr.preview.z, nil, nil)
		if sr.deliver_heli ~= nil then
			sweep_pad(sr.deliver_heli.x, sr.deliver_heli.y, sr.deliver_heli.z, nil, nil)
		end
	end
end

local function update_showcase_cam(dt: number, sr: Catalog.ShowroomSpec, spec: Catalog.VehicleSpec?)
	if sr.kind == "realty" or spec == nil then close_cam(); return end
	local sp = if spec.kind == "heli" and sr.deliver_heli ~= nil then sr.deliver_heli else sr.preview
	local vx, vy, vz, vh = sp.x, sp.y, sp.z, sp.h
	if prev_veh ~= nil and exists(prev_veh) then
		local ex, ey, ez = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", prev_veh, true)
		local eh = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", prev_veh)
		if ex and ey and ez then vx, vy, vz = ex, ey, ez end
		if type(eh) == "number" then vh = eh end
	end
	cam_angle = if cfg.camera_orbit then (cam_angle + dt * 0.24) else 0.0
	local span = math.max(prev_dims.l, prev_dims.w)
	local away = if spec.kind == "car"
		then math.clamp(span * 1.02 + 2.2, 4.2, 12.8)
		else math.clamp(span * 1.24 + 3.4, 5.0, 74.0)
	local a = vh + 0.58 + 0.38 * math.sin(cam_angle)
	local cx = vx - math.sin(a) * away
	local cy = vy + math.cos(a) * away
	local lift = if spec.kind == "car" then (prev_dims.h * 0.44 + away * 0.16) else (prev_dims.h * 0.52 + away * 0.22)
	local cz = vz + lift
	local tx, ty, tz = vx, vy, vz + prev_dims.h * 0.34
	local dx, dy, dz = tx - cx, ty - cy, tz - cz
	local pitch = math.atan2(dz, math.sqrt(dx * dx + dy * dy))
	local yaw = math.atan2(-dx, dy)
	if cam_id == nil then
		local c = ncall("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
			CAMERA_TYPE, cx, cy, cz, pitch, 0, yaw, 42.0, true, ROT_ZYX)
		if type(c) == "number" and c ~= 0 then
			cam_id = c
			ncall("CAMERA::SET_CAM_ACTIVE", "i32,b->", c, true)
			ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 450, true, false, 0)
		end
	else
		ncall("CAMERA::SET_CAM_COORD", "i32,v3,b->", cam_id, cx, cy, cz, false)
		ncall("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", cam_id, pitch, 0, yaw, ROT_ZYX, false)
	end
	local hour = ncall("CLOCK::GET_CLOCK_HOURS", "->i32")
	if type(hour) == "number" and (hour < 7 or hour >= 19) then
		local r = math.clamp(away * 0.55, 3.8, 16.0)
		local rng = r * 2.8
		for i = 0, 3 do
			local la = vh + math.rad(45 + 90 * i)
			ncall("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->",
				vx + math.cos(la) * r, vy + math.sin(la) * r, vz + prev_dims.h + 1.6, 255, 244, 229, rng, 11000.0)
		end
	end
end

local function ensure_preview(dt: number, sr: Catalog.ShowroomSpec, spec: Catalog.VehicleSpec?)
	if sr.kind == "realty" or spec == nil then clear_preview(); return end
	local sp = if spec.kind == "heli" and sr.deliver_heli ~= nil then sr.deliver_heli else sr.preview
	if prev_veh ~= nil and exists(prev_veh) then
		sweep_pad(sp.x, sp.y, sp.z, prev_veh, spec.model)
	end
	if prev_model_id == spec.id then return end
	if prev_want_spec == nil or (prev_want_spec :: Catalog.VehicleSpec).id ~= spec.id then
		clear_display_veh()
		cancel_spawn()
		if prev_veh ~= nil then banish_and_delete(prev_veh); prev_veh = nil end
		sweep_pad(sp.x, sp.y, sp.z, nil, nil)
		prev_want_spec = spec
		prev_debounce = if prev_model_id == nil then 0.0 else 0.24
		local l, w, h = dims_of(spec.model)
		prev_dims = { l = l, w = w, h = h }
	end
	if prev_debounce > 0 then prev_debounce -= dt; return end
	prev_model_id = spec.id
	sweep_pad(sp.x, sp.y, sp.z, nil, nil)
	local target_id = spec.id
	start_spawn(spec, sp.x, sp.y, sp.z, sp.h, function(veh: string)
		if not is_open or prev_model_id ~= target_id then banish_and_delete(veh); return end
		sweep_pad(sp.x, sp.y, sp.z, veh, spec.model)
		prev_veh = veh
		ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", veh, true)
		if spec.kind == "boat" then
			ncall("VEHICLE::SET_BOAT_ANCHOR", "h,b->", veh, true)
		else
			ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", veh, true)
		end
	end, function(_why: string) end)
end

-- Showroom State
local tab_idx = 1
local sel_idx = 1
local scroll_idx = 1
local pay_buckme = true
local confirm_sell_uid: string? = nil
local toast_msg = ""
local toast_ttl = 0.0
local cached_bm, cached_wc = 0, 0

local function set_toast(msg: string)
	toast_msg = msg
	toast_ttl = 5.5
end

local inp = G.new_input()
local screen_obj: any = nil

local hover_row_idx = -1
local hover_tab_idx = -1

local function close_shop(speak_bye: boolean?)
	if not is_open then return end
	local sr = cur_sr
	is_open = false
	G.close_doc("leonida_dealers")
	G.set_pause_blur(false)
	G.request_mouse("leonida_dealers", false)
	clear_preview()
	close_cam()
	set_game_hud(true)
	if screen_obj then UI.unfocus(screen_obj) end
	if speak_bye and sr ~= nil then
		Talk.speak(npc_handles[sr.id], sr.npc_name, sr.voice_pack, "bye", "Stop by anytime.", 2400)
	end
	cur_sr = nil
	confirm_sell_uid = nil
	play_snd("back")
end

local function enter_showroom(sr: Catalog.ShowroomSpec, start_tab: number?, speak_greet: boolean?)
	if is_open or Cinematics.is_active() or G.is_other_ui_active("leonida_dealers") then return end
	if not G.ui_acquire("leonida_dealers", "menu") then return end
	clear_display_veh()
	cur_sr = sr
	tab_idx = start_tab or 1
	sel_idx, scroll_idx = 1, 1
	hover_row_idx, hover_tab_idx = -1, -1
	confirm_sell_uid = nil
	open_anim = 1.0
	toast_msg = ""
	toast_ttl = 0.0
	cached_bm = get_balance(BUCKME)
	cached_wc = get_balance(WALLET)
	is_open = true
	if screen_obj ~= nil then
		screen_obj.blur = false -- Live 3D camera renders unobstructed for Vehicles AND Properties (R3)!
	end
	G.request_mouse("leonida_dealers", true)
	G.settle_input(inp)
	set_game_hud(false)
	UI.focus(screen_obj)
	if speak_greet ~= false then
		Talk.speak(npc_handles[sr.id], sr.npc_name, sr.voice_pack, "greet", sr.greeting, 4800)
	end
	play_snd("select")
end

-- Register Dealership / Brokerage NPC with Single Native GTA VI Focus UI (R1 + R2)
local function register_dealer_focus(sr: Catalog.ShowroomSpec, ped: string)
	Focus.register({
		id = "dealer_" .. sr.id,
		entity = ped,
		name = sr.npc_name,
		role = sr.short,
		max_dist = 4.5,
		is_animal = false,
		-- R1: Strictly 1 primary browse action + 1 rich multi-beat storytelling conversation!
		actions = function()
			return {
				{
					label = if sr.kind == "realty" then "Browse Properties & Storage" else ("Browse " .. sr.short),
					on_press = function() enter_showroom(sr, 1, true) end,
				},
				{
					label = "Talk to " .. sr.npc_name,
					on_press = function()
						local ch = ncall("CLOCK::GET_CLOCK_HOURS", "->i32") or 12
						local rain = (ncall("MISC::GET_RAIN_LEVEL", "->f32") or 0) > 0.15
						local cu = Storage.capacity_summary("car")
						local bu = Storage.capacity_summary("boat")
						local au = Storage.capacity_summary("aircraft")
						local story = Dialogue.next_story(sr.id, {
							protagonist = Talk.get_protagonist(),
							hour = ch, raining = rain,
							owned_cars = cu, owned_boats = bu, owned_air = au,
						})
						Talk.play_conversation(npc_handles[sr.id], sr.npc_name, sr.voice_pack, story)
					end,
				},
			}
		end,
	})
end

local npc_tether_t = 0.0
local function tick_showroom_npcs(step: number, px: number, py: number)
	npc_tether_t -= step
	local do_tether = npc_tether_t <= 0
	if do_tether then npc_tether_t = 2.5 end
	for _, sr in ipairs(Catalog.SHOWROOMS) do
		local d = dist2d(px, py, sr.seller.x, sr.seller.y)
		-- R8: Build grounded contextual booth/desk/pavilion props around every outdoor dealer/broker!
		if d < 68.0 then
			Talk.ensure_venue_props("sr_" .. sr.id, SHOWROOM_KITS[sr.id], sr.seller.x, sr.seller.y, sr.seller.z, sr.seller.h)
		elseif d > 110.0 then
			Talk.release_venue_props("sr_" .. sr.id)
		end

		if d < 65.0 and not npc_spawned[sr.id] then
			npc_wait_t[sr.id] = (npc_wait_t[sr.id] or 0.0) + step
			local gz = local_ground_z(sr.seller.x, sr.seller.y, sr.seller.z)
			if gz ~= nil or (d < 40.0 and npc_wait_t[sr.id] >= 1.2) then
				local spawn_z = gz or sr.seller.z
				npc_spawned[sr.id] = true
				npc_cast:spawn_async({
					model = sr.npc_model, x = sr.seller.x, y = sr.seller.y, z = spawn_z,
					heading = sr.seller.h, snap_ground = false, invincible = true,
					block_non_temp_events = true, mission_entity = true, behavior = "none", tag = sr.id,
				}, function(ped, _err)
					if ped ~= nil and exists(ped) then
						npc_handles[sr.id] = ped
						Talk.setup_living_npc(ped, sr.npc_scenario, sr.seller.h)
						ncall("PED::SET_PED_CAN_PLAY_AMBIENT_ANIMS", "h,b->", ped, true)
						ncall("PED::SET_PED_CAN_PLAY_GESTURE_ANIMS", "h,b,i32->", ped, true, 0)
						register_dealer_focus(sr, ped)
					else
						npc_spawned[sr.id] = false
					end
				end)
			end
		elseif d >= 85.0 then
			npc_wait_t[sr.id] = 0.0
		elseif do_tether and d < 60.0 and npc_handles[sr.id] ~= nil then
			local gz = local_ground_z(sr.seller.x, sr.seller.y, sr.seller.z) or sr.seller.z
			Talk.maintain_living_npc(npc_handles[sr.id], sr.seller.x, sr.seller.y, gz, sr.seller.h, sr.npc_scenario)
			register_dealer_focus(sr, npc_handles[sr.id])
		end
	end
end

local function start_test_drive(spec: Catalog.VehicleSpec, sr: Catalog.ShowroomSpec)
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	local rx, ry, rz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	test_return = { x = rx or sr.seller.x, y = ry or sr.seller.y, z = rz or sr.seller.z }
	local sp = if spec.kind == "heli" and sr.deliver_heli ~= nil then sr.deliver_heli else sr.deliver
	Talk.speak(npc_handles[sr.id], sr.npc_name, sr.voice_pack, "test", "Take her out for two minutes - keys are in it!", 3500)
	close_shop(false)
	hint("Test Drive", "Launching 2-minute free test drive: " .. spec.name, 5)
	start_spawn(spec, sp.x, sp.y, sp.z, sp.h, function(veh: string)
		if test_veh ~= nil then banish_and_delete(test_veh) end
		test_veh = veh
		test_timer = 120.0
		local p = ncall("PLAYER::PLAYER_PED_ID", "->h")
		if exists(p) then ncall("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", p, veh, -1) end
		hint("Test Drive Active", spec.name .. " - 2 minutes free!", 6)
	end, function(why: string)
		hint("Test Drive Failed", why, 5)
	end)
end

local function current_list(): ({ any }, string)
	local sr = cur_sr :: Catalog.ShowroomSpec
	local tid = sr.tabs[tab_idx].id
	if tid == "storage" then
		local out: { any } = {}
		for _, rec in ipairs(Storage.get_vehicles()) do
			local v = Catalog.vehicle_by_id(rec.spec_id)
			if v ~= nil then
				local match = (sr.kind == "boats" and v.kind == "boat")
					or (sr.kind == "aircraft" and (v.kind == "plane" or v.kind == "heli"))
					or (sr.kind == "cars" and v.kind == "car")
				if match then
					local fac = Storage.facility_by_id(rec.facility_id)
					local sl = if fac then fac.slots[rec.slot_idx] else nil
					table.insert(out, {
						rec = rec,
						spec = v,
						name = v.name,
						maker = if fac then fac.name else rec.facility_id,
						class_label = if sl then sl.label else ("Slot " .. tostring(rec.slot_idx)),
						price = rec.paid > 0 and rec.paid or v.price,
						atlas = v.atlas,
						tile = v.tile,
						stats = v.stats,
						seats = v.seats,
						len_ft = v.len_ft,
						span_ft = v.span_ft,
						top_str = v.top_str,
						kind = v.kind,
						desc = "Physically stored at " .. (if fac then fac.name else rec.facility_id) .. " (" .. (if sl then sl.label else "Slot") .. "). Set GPS to drive, sail, or fly it out.",
					})
				end
			end
		end
		return out, "storage"
	end
	if sr.kind == "realty" then
		return Catalog.properties_for_showroom(sr, tid), "realty"
	end
	return Catalog.vehicles_for_showroom(sr, tid), "shop"
end

local function item_photo_path(cur: any, mode: string): string
	if mode == "realty" then
		return string.format("real_garages_phone/apps/leonida-realty/pics/realty_%d.jpg", tonumber(cur.tile) or 0)
	end
	return string.format("real_garages_phone/apps/leonida-motors/pics/%s_%d.jpg", tostring(cur.atlas or "cars"), tonumber(cur.tile) or 0)
end

local function handle_primary_action(cur: any, mode: string, sr: Catalog.ShowroomSpec)
	if mode == "realty" then
		local prop = cur :: Catalog.PropertySpec
		local fac = Storage.facility_by_id(prop.id)
		if fac ~= nil and not Storage.owns_facility(fac.id) then
			local price = eff_price(fac.price)
			local bucket = if pay_buckme then BUCKME else WALLET
			if charge_money(bucket, price) then
				Storage.unlock_facility(fac.id)
				refresh_facility_blips()
				Talk.speak(npc_handles[sr.id], sr.npc_name, sr.voice_pack, "buy", "Deed recorded! " .. fac.name .. " is now active in your storage network.", 4200)
				close_shop(false)
				-- R13: Architectural arrival cinematic leaving player physically at their new facility!
				Cinematics.play_property_purchase(fac.x, fac.y, fac.z, 0.0, true, function()
					hint("Facility Purchased", fac.name .. " is now yours — new physical storage slots ready!", 6)
				end)
				play_snd("select")
			else
				set_toast("Need " .. Catalog.fmt_price(price) .. " (" .. G.glyph("extra") .. " switches BuckMe/Cash)")
				play_snd("back")
			end
		else
			ncall("HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32->", prop.x, prop.y)
			Talk.speak(npc_handles[sr.id], sr.npc_name, sr.voice_pack, "gps", "Pinned " .. prop.name .. " on your GPS. Drive out to purchase at the For Sale sign.", 3600)
			set_toast("GPS route set to " .. prop.name .. " (" .. prop.area .. ")")
			play_snd("select")
		end
		return
	end

	if mode == "shop" then
		local spec = cur :: Catalog.VehicleSpec
		local free_slots = Storage.find_free_slots(spec)
		if #free_slots == 0 then
			set_toast(Storage.recommended_facility_hint(spec))
			play_snd("back")
			return
		end
		local chosen = free_slots[1]
		local price = eff_price(spec.price)
		local bucket = if pay_buckme then BUCKME else WALLET
		if charge_money(bucket, price) then
			local rec = Storage.store_new(spec, chosen.facility.id, chosen.slot_idx, price)
			if rec ~= nil then
				local sp = if spec.kind == "heli" and sr.deliver_heli ~= nil then sr.deliver_heli else sr.deliver
				Talk.speak(npc_handles[sr.id], sr.npc_name, sr.voice_pack, "buy", "Keys are yours! Enjoy your new " .. spec.name .. " — registered to " .. chosen.facility.name .. ".", 4800)
				close_shop(false)
				-- R13: Spawn delivered vehicle & play smooth climbing-in cinematic leaving player physically driving it!
				start_spawn(spec, sp.x, sp.y, sp.z, sp.h, function(veh: string)
					Cinematics.play_vehicle_purchase(veh, spec.kind, function()
						hint("Vehicle Purchased", spec.name .. " registered to " .. chosen.facility.name .. " (" .. chosen.slot.label .. ").", 6)
					end)
				end, function(_why: string)
					ncall("HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32->", chosen.slot.x, chosen.slot.y)
					hint("Vehicle Purchased", spec.name .. " parked at " .. chosen.facility.name .. " — GPS set!", 7)
				end)
			end
		else
			set_toast("Insufficient funds — need " .. Catalog.fmt_price(price) .. " (" .. G.glyph("extra") .. " switches account)")
			play_snd("back")
		end
	else
		local rec: Storage.StoredVehicle = cur.rec
		local fac = Storage.facility_by_id(rec.facility_id)
		local sl = if fac then fac.slots[rec.slot_idx] else nil
		if sl ~= nil then
			ncall("HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32->", sl.x, sl.y)
			set_toast("GPS set to " .. cur.name .. " at " .. cur.maker .. " (" .. cur.class_label .. ")")
			play_snd("select")
		end
	end
end

local function handle_sell_stored(cur: any)
	local rec: Storage.StoredVehicle = cur.rec
	if confirm_sell_uid ~= rec.uid then
		confirm_sell_uid = rec.uid
		local refund = math.floor(cur.price * 0.60)
		set_toast("Press " .. G.glyph("extra") .. " again to sell " .. cur.name .. " for " .. Catalog.fmt_money(refund))
		play_snd("nav")
		return
	end
	local refund = math.floor(cur.price * 0.60)
	credit_money(BUCKME, refund)
	Storage.despawn_uid(rec.uid)
	Storage.remove_vehicle(rec.uid)
	confirm_sell_uid = nil
	set_toast("Sold " .. cur.name .. " — credited " .. Catalog.fmt_money(refund) .. " to BuckMe Checking")
	play_snd("select")
end

-- Native GTA VI TxdStore Submission (Realty Settings Mode & Vehicle Showroom Mode — ZERO ImGui!)
local function submit_dealer_doc(sr: Catalog.ShowroomSpec, list: { any }, mode: string, sel: number, sc: number)
	local is_realty = (sr.kind == "realty")
	local tab_names: { string } = {}
	for _, t in ipairs(sr.tabs) do table.insert(tab_names, t.label) end

	local sec_head = ""
	local sub_banner = ""
	if is_realty then
		sec_head = "BROKER · " .. sr.npc_name .. "   —   " .. sr.tabs[tab_idx].label
	else
		local used_s, tot_s = Storage.capacity_summary(if sr.kind == "boats" then "boat" elseif sr.kind == "aircraft" then "aircraft" else "car")
		sub_banner = string.format("STORAGE CAPACITY  %d / %d SLOTS", used_s, tot_s)
	end

	local doc_rows: { { [string]: any } } = {}
	for _, item in ipairs(list) do
		local owned_here = false
		local p_txt = ""
		local p_col = 0
		if mode == "realty" then
			if Storage.owns_facility(item.id) then
				owned_here = true; p_txt = "OWNED"; p_col = G.rgb_hex(G.GTA.mint)
			else
				p_txt = Catalog.fmt_price(item.price)
			end
		elseif mode == "storage" then
			owned_here = true; p_txt = "STORED"; p_col = G.rgb_hex(G.GTA.mint)
		elseif Storage.owns_model(item.id) then
			owned_here = true; p_txt = "OWNED"; p_col = G.rgb_hex(G.GTA.mint)
		else
			p_txt = Catalog.fmt_price(eff_price(item.price))
		end
		local sub_line = if mode == "realty" then (item.area .. " · " .. item.kind_label) else (item.maker .. " · " .. item.class_label)
		table.insert(doc_rows, {
			kind = "item",
			label = item.name,
			sub = sub_line,
			val_text = p_txt,
			val_col = p_col,
			accent = if owned_here then G.rgb_hex(G.GTA.pink) else 0,
		})
	end

	local cur = list[sel]
	local detail: { [string]: any } = {}
	if cur ~= nil then
		local pic_path = item_photo_path(cur, mode)
		if is_realty then
			local fac = Storage.facility_by_id(cur.id)
			local own_f = fac ~= nil and Storage.owns_facility(cur.id)
			local p_disp = if own_f then "OWNED" elseif fac ~= nil then Catalog.fmt_price(eff_price(fac.price)) else Catalog.fmt_price(cur.price)
			local st = cur.stats
			detail = {
				title = cur.name,
				price_text = p_disp,
				maker_line = cur.area .. "  ·  " .. cur.kind_label,
				box_image = pic_path,
				spec_line1 = cur.specs,
				spec_line2 = if own_f then "OWNED IN YOUR PORTFOLIO" elseif fac ~= nil then "CLOSE DEED DIRECTLY AT DESK" else "LIVE 3D TOUR · SET GPS TO BUY AT FOR SALE SIGN",
				spec_line2_col = if own_f then G.rgb_hex(G.GTA.mint) else G.rgb_hex(G.GTA.pink),
				bars = {
					{ label = "LUXURY", value = st[1], text = tostring(st[1]), color = G.rgb_hex(G.GTA.pink) },
					{ label = "SPACE", value = st[2], text = tostring(st[2]), color = G.rgb_hex(G.GTA.pink) },
					{ label = "LOCATION", value = st[3], text = tostring(st[3]), color = G.rgb_hex(G.GTA.teal) },
					{ label = "SECURITY", value = st[4], text = tostring(st[4]), color = G.rgb_hex(G.GTA.amber) },
				},
			}
		else
			local price_disp = if mode == "storage"
				then ("SELL " .. Catalog.fmt_money(math.floor(cur.price * 0.60)))
				else Catalog.fmt_price(eff_price(cur.price))
			local st = cur.stats
			local l2 = if cur.kind == "plane" or cur.kind == "heli" then "CLIMB" else "ACCEL"
			local l3 = if cur.kind == "plane" or cur.kind == "heli" then "AGILITY" else "HANDLING"
			local l4 = if cur.kind == "boat" then "HULL" else "ARMOR"
			local spec1 = if cur.span_ft ~= nil
				then string.format("SEATS: %d   ·   LEN: %d FT   ·   SPAN: %d FT", cur.seats, cur.len_ft, cur.span_ft)
				else string.format("SEATS: %d   ·   LEN: %d FT   ·   TOP: %s", cur.seats, cur.len_ft, cur.top_str)
			local spec2 = ""
			local spec2_col = G.rgb_hex(G.GTA.mint)
			if mode == "shop" then
				local free = Storage.find_free_slots(cur :: Catalog.VehicleSpec)
				if #free > 0 then
					spec2 = "STORES IN: " .. free[1].facility.name .. " (" .. free[1].slot.label .. ")"
				else
					spec2 = "NO COMPATIBLE FREE SLOT — BUY LARGER STORAGE"
					spec2_col = G.rgb_hex(G.GTA.red)
				end
			else
				spec2 = "LOCATION: " .. cur.maker .. " (" .. cur.class_label .. ")"
			end
			detail = {
				title = cur.name,
				price_text = price_disp,
				maker_line = cur.maker .. "  ·  " .. cur.class_label,
				box_image = pic_path,
				spec_line1 = spec1,
				spec_line2 = spec2,
				spec_line2_col = spec2_col,
				bars = {
					{ label = "SPEED", value = st[1], text = cur.top_str or "", color = G.rgb_hex(G.GTA.pink) },
					{ label = l2, value = st[2], text = tostring(st[2]), color = G.rgb_hex(G.GTA.pink) },
					{ label = l3, value = st[3], text = tostring(st[3]), color = G.rgb_hex(G.GTA.teal) },
					{ label = l4, value = st[4], text = tostring(st[4]), color = G.rgb_hex(G.GTA.amber) },
				},
			}
		end
	end

	local foot_txt = if mode == "realty"
		then "Visit residential For Sale signs or purchase storage facilities directly here."
		elseif mode == "storage" then "Press " .. G.glyph("accept") .. " to pin GPS to the vehicle's physical storage bay."
		else "Purchased vehicles physically park inside your chosen storage bay, slip, or hangar."

	local hints: { { action: string, label: string, disabled: boolean? } } = {}
	if cur ~= nil then
		if mode == "realty" then
			local fac = Storage.facility_by_id(cur.id)
			local own_f = fac ~= nil and Storage.owns_facility(cur.id)
			if fac ~= nil and not own_f then
				table.insert(hints, { action = "accept", label = "Buy Facility" })
				table.insert(hints, { action = "alt", label = "Set GPS" })
				table.insert(hints, { action = "extra", label = if pay_buckme then "Pay Cash" else "Pay BuckMe" })
			else
				table.insert(hints, { action = "accept", label = "Set GPS Route" })
			end
		elseif mode == "shop" then
			local free = Storage.find_free_slots(cur :: Catalog.VehicleSpec)
			table.insert(hints, { action = "accept", label = if #free > 0 then "Buy & Store" else "Need Storage", disabled = (#free == 0) })
			table.insert(hints, { action = "alt", label = "Test Drive" })
			table.insert(hints, { action = "extra", label = if pay_buckme then "Pay Cash" else "Pay BuckMe" })
		else
			table.insert(hints, { action = "accept", label = "GPS to Slot" })
			table.insert(hints, { action = "extra", label = if confirm_sell_uid == cur.rec.uid then "Confirm Sell" else "Sell (60%)" })
		end
	end
	table.insert(hints, { action = "back", label = "Back" })

	G.submit_doc("leonida_dealers", {
		mode = "showroom", -- Always clean Pay 'n' Spray side-menu leaving 70%+ open for live 3D Vehicles & Properties (R3)!
		opaque = false,
		alpha = 1.0,
		title = sr.name,
		tabs = tab_names,
		tab_idx = tab_idx - 1,
		tab_hover = hover_tab_idx,
		section_head = sec_head,
		sub_banner = sub_banner,
		rows = doc_rows,
		sel_idx = math.max(0, sel - 1),
		scroll_idx = math.max(0, sc - 1),
		hover_idx = if hover_row_idx >= 1 then (hover_row_idx - 1) else -1,
		sel_num = if #list > 0 then sel else 0,
		total_items = #list,
		has_balance = true,
		buckme_str = Catalog.fmt_money(cached_bm),
		cash_str = Catalog.fmt_money(cached_wc),
		pay_buckme = pay_buckme,
		toast = if toast_ttl > 0 then toast_msg else "",
		toast_col = G.rgb_hex(G.GTA.mint),
		footnote = foot_txt,
		detail = detail,
		hints = hints,
	})
end

screen_obj = {
	blur = false,
	_closed = function()
		if is_open then close_shop(false) end
	end,
	update = function(_self: any, dt: number): boolean
		if not is_open or cur_sr == nil then return false end
		open_anim = math.min(1.0, open_anim + dt * 5.8)
		G.poll_input(inp, dt)
		local p = inp.pressed
		if toast_ttl > 0 then toast_ttl = math.max(0, toast_ttl - dt) end

		local sr = cur_sr :: Catalog.ShowroomSpec
		local is_realty = (sr.kind == "realty")
		set_game_hud(false)
		ncall("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, INPUT_REVEAL_HUD, false)
		ncall("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, INPUT_EXPAND_RADAR, false)
		cached_bm = get_balance(BUCKME)
		cached_wc = get_balance(WALLET)

		if p.back then close_shop(true); return false end

		local sw, sh = G.viewport()
		local L = G.layout(sw, sh, true, true)

		local tab_names: { string } = {}
		for _, t in ipairs(sr.tabs) do table.insert(tab_names, t.label) end
		local htab, clk_tab = G.hit_tabs(L, tab_names)
		hover_tab_idx = htab
		if clk_tab ~= nil and clk_tab ~= tab_idx then
			tab_idx = clk_tab
			sel_idx, scroll_idx, confirm_sell_uid = 1, 1, nil
			play_snd("tab")
		elseif p.tab_left then
			tab_idx = ((tab_idx - 2) % #sr.tabs) + 1
			sel_idx, scroll_idx, confirm_sell_uid = 1, 1, nil
			play_snd("tab")
		elseif p.tab_right then
			tab_idx = (tab_idx % #sr.tabs) + 1
			sel_idx, scroll_idx, confirm_sell_uid = 1, 1, nil
			play_snd("tab")
		end

		if G.hit_balance(L) then
			pay_buckme = not pay_buckme
			set_toast("Payment Account: " .. (if pay_buckme then "BuckMe Checking" else "Wallet Cash"))
			play_snd("nav")
		end

		local list, mode = current_list()
		local n = #list
		sel_idx = math.clamp(sel_idx, 1, math.max(1, n))

		if G.mouse.wheel ~= 0 and n > 0 then
			sel_idx = math.clamp(sel_idx - G.mouse.wheel, 1, n)
			confirm_sell_uid = nil
			play_snd("nav")
		end

		if p.up and n > 0 then
			sel_idx = if sel_idx > 1 then sel_idx - 1 else n
			confirm_sell_uid = nil
			play_snd("nav")
		elseif p.down and n > 0 then
			sel_idx = if sel_idx < n then sel_idx + 1 else 1
			confirm_sell_uid = nil
			play_snd("nav")
		end

		if sel_idx < scroll_idx then scroll_idx = sel_idx end
		if sel_idx > scroll_idx + L.max_rows - 1 then scroll_idx = sel_idx - L.max_rows + 1 end
		scroll_idx = math.clamp(scroll_idx, 1, math.max(1, n - L.max_rows + 1))

		hover_row_idx = -1
		local shown = math.min(L.max_rows, n - scroll_idx + 1)
		for i = 0, shown - 1 do
			local ridx = scroll_idx + i
			local ry = L.list_y + i * L.row_h
			local hov, clk = G.hit(L.list_x, ry, L.list_w, L.row_h)
			if hov then
				hover_row_idx = ridx
				if G.mouse.moved and sel_idx ~= ridx then
					sel_idx = ridx
					confirm_sell_uid = nil
				end
			end
			if clk then
				if sel_idx == ridx and list[ridx] ~= nil then
					handle_primary_action(list[ridx], mode, sr)
					if not is_open then return false end
					list, mode = current_list()
					break
				else
					sel_idx = ridx
					confirm_sell_uid = nil
					play_snd("nav")
				end
			end
		end

		local cur = list[sel_idx]
		if mode ~= "realty" then
			clear_property_stream()
			local vspec: Catalog.VehicleSpec? = if mode == "storage" and cur ~= nil then cur.spec else cur
			ensure_preview(dt, sr, vspec)
			update_showcase_cam(dt, sr, vspec)
		else
			clear_preview()
			update_property_showcase_cam(dt, cur :: Catalog.PropertySpec?)
		end

		if cur ~= nil then
			if p.extra then
				if mode == "storage" then
					handle_sell_stored(cur)
					list, mode = current_list()
				else
					pay_buckme = not pay_buckme
					set_toast("Payment Account: " .. (if pay_buckme then "BuckMe Checking" else "Wallet Cash"))
					play_snd("nav")
				end
			elseif p.accept then
				handle_primary_action(cur, mode, sr)
				if not is_open then return false end
				list, mode = current_list()
			elseif p.alt then
				if mode == "shop" then
					start_test_drive(cur :: Catalog.VehicleSpec, sr)
					return false
				elseif mode == "storage" then
					handle_sell_stored(cur)
					list, mode = current_list()
				elseif mode == "realty" then
					local prop = cur :: Catalog.PropertySpec
					ncall("HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32->", prop.x, prop.y)
					Talk.speak(npc_handles[sr.id], sr.npc_name, sr.voice_pack, "gps", "GPS set to " .. prop.name .. ".", 3000)
					set_toast("GPS waypoint pinned to " .. prop.name .. " (" .. prop.area .. ")")
					play_snd("select")
				end
			end
		end

		if is_open then
			sel_idx = math.clamp(sel_idx, 1, math.max(1, #list))
			scroll_idx = math.clamp(scroll_idx, 1, math.max(1, #list - L.max_rows + 1))
			submit_dealer_doc(sr, list, mode, sel_idx, scroll_idx)
		end
		return is_open
	end,
	draw = function(_self: any, _dt: number) end,
}

-- Sync config events from Pause > Mods & F11
vise.events.on("leonida:config_set", function(p: any)
	if type(p) ~= "table" then return end
	local k, v = p.key, p.value
	if k == "price_multiplier" and type(v) == "number" then
		cfg.price_multiplier = math.clamp(v, 0.25, 5.0)
		vise.storage.set("price_multiplier", cfg.price_multiplier)
	elseif k == "show_blips" and type(v) == "boolean" then
		cfg.show_blips = v
		vise.storage.set("show_blips", cfg.show_blips)
		ensure_world_blips()
	elseif k == "camera_orbit" and type(v) == "boolean" then
		cfg.camera_orbit = v
		vise.storage.set("camera_orbit", cfg.camera_orbit)
	elseif k == "npc_voices" and type(v) == "boolean" then
		cfg.npc_voices = v
		cfg.voice_mode = if v then "native_first" else "muted"
		Talk.set_voice_mode(cfg.voice_mode)
		vise.storage.set("npc_voices", cfg.npc_voices)
		vise.storage.set("voice_mode", cfg.voice_mode)
	elseif k == "voice_mode" and type(v) == "string" then
		cfg.voice_mode = v
		cfg.npc_voices = (v ~= "muted")
		Talk.set_voice_mode(cfg.voice_mode)
		vise.storage.set("npc_voices", cfg.npc_voices)
		vise.storage.set("voice_mode", cfg.voice_mode)
	end
	broadcast_cfg()
end)

vise.events.on("leonida:request_dealers_cfg", function()
	broadcast_cfg()
end)

vise.events.on("leonida:storage_changed", function()
	refresh_facility_blips()
	broadcast_cfg()
end)

-- Main Tick
local boot_s = 0.0

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	boot_s += step

	if vise.native.available() then
		if ok_gui and type(GameUI) == "table" and type(GameUI.update) == "function" then
			pcall(GameUI.update)
		end
		if not helper_ok and boot_s < 12.0 then
			vise.events.emit("boat_dealer:hello")
		end
		if boot_s > 3.0 then
			Storage.try_load_story()
			ensure_world_blips()
		end

		npc_cast:tick(step)
		tick_spawn(step)
		Talk.tick(step)
		Cinematics.tick(step)
		Talk.update_listener()

		if test_veh ~= nil then
			test_timer -= step
			if test_timer <= 0 or not exists(test_veh) then
				banish_and_delete(test_veh)
				test_veh = nil
				if test_return ~= nil then
					local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
					if exists(ped) then
						ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, test_return.x, test_return.y, test_return.z + 0.5, false, false, false, 0)
					end
					test_return = nil
				end
				hint("Test Drive Ended", "Returned to showroom. Focus on the salesperson to purchase!", 5)
			end
		end

		local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
		if exists(ped) then
			local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
			if px and py and pz then
				Storage.tick_world(step, px, py, is_open)
				if not is_open then
					tick_showroom_npcs(step, px, py)
					-- Flagship parked display vehicle at nearest vehicle showroom
					local disp_sr: Catalog.ShowroomSpec? = nil
					local disp_d = 75.0
					for _, sr in ipairs(Catalog.SHOWROOMS) do
						local d = dist2d(px, py, sr.seller.x, sr.seller.y)
						if sr.display_id ~= nil and d < disp_d then disp_d = d; disp_sr = sr end
					end
					if disp_sr ~= nil and test_veh == nil and spawn_job == nil then
						local dsr = disp_sr :: Catalog.ShowroomSpec
						if display_sr_id ~= dsr.id and display_pending_sr ~= dsr.id then
							clear_display_veh()
							local dspec = Catalog.vehicle_by_id(dsr.display_id :: string)
							if dspec ~= nil then
								display_pending_sr = dsr.id
								local sp = if dspec.kind == "heli" and dsr.deliver_heli ~= nil then dsr.deliver_heli else dsr.preview
								start_spawn(dspec, sp.x, sp.y, sp.z, sp.h, function(veh: string)
									if is_open then banish_and_delete(veh); display_pending_sr = nil; return end
									display_veh = veh
									display_sr_id = dsr.id
									display_pending_sr = nil
									ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", veh, true)
									ncall("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", veh, 2)
									if dspec.kind == "boat" then
										ncall("VEHICLE::SET_BOAT_ANCHOR", "h,b->", veh, true)
									else
										ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", veh, true)
									end
								end, function(_why: string) display_pending_sr = nil end)
							end
						end
					elseif display_sr_id ~= nil then
						local keep = false
						for _, sr in ipairs(Catalog.SHOWROOMS) do
							if sr.id == display_sr_id and dist2d(px, py, sr.seller.x, sr.seller.y) < 115.0 then keep = true; break end
						end
						if not keep then clear_display_veh() end
					end
				end
			end
		end

		Focus.tick(step, is_open or Cinematics.is_active())
	end

	UI.tick(step)
end)

vise.on_unload(function(reason: string)
	if reason == "shutdown" then return end
	pcall(Focus.clear_all)
	pcall(Cinematics.stop)
	pcall(cancel_spawn)
	pcall(close_shop, false)
	for _, sr in ipairs(Catalog.SHOWROOMS) do pcall(Talk.release_venue_props, "sr_" .. sr.id) end
	pcall(clear_display_veh)
	pcall(Storage.cleanup_world)
	pcall(set_game_hud, true)
	pcall(clear_world_blips)
	if test_veh ~= nil then pcall(banish_and_delete, test_veh) end
	pcall(function() npc_cast:cleanup() end)
end)
