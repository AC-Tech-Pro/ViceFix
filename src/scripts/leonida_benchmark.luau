--!strict
-- ViceFix Standardized 4-Scene Graphics Benchmark (`scripts/leonida_benchmark.luau`)
--
-- Triggered from `Pause > Settings > Graphics & Display > Run Standardized Benchmark` (`vicefix:bench_start`).
-- Drives 4 strictly standardized, deterministic GTA VI camera sweeps with identical lighting,
-- weather, wind, suppressed random ambient traffic/peds, and a fixed showcase cast of vehicles
-- so every benchmark run is strictly apples-to-apples across settings and ports:
--   Pass 1: Ocean Beach & Vice Strip (Midday Clear — sunlit GI, ocean water, coastal architecture)
--   Pass 2: Downtown Vice City Neon (Midnight Rain — wet RT reflections, neon emissives, headlights)
--   Pass 3: Bayside Causeway & Skyline (Golden Sunset — long-distance streaming, clouds, water)
--   Pass 4: Southpoint Marsh & Canopy (Morning Fog — dense foliage LOD, volumetric fog, terrain)
--
-- Frame times are measured on the DX12 render thread inside `mod_manager_bridge.asi`
-- (`vicefix_benchmark.hpp`), saved to the last-10-runs history (`scripts/.data/benchmarks/history.json`),
-- and presented in the full visual Benchmark Infographic (with one-click Desktop PNG export!).

local UI = require("ui_kit")
local Draw: any = UI.draw
local World = require("world_helpers")
local G = require("leonida_ui")
local I18n = require("leonida_i18n")

local NO_ENTITY = string.rep("\0", 16)
local SET_HUD_ENABLED = "0xE51744387071BD00"
local CAMERA_TYPE = vise.joaat("DEFAULT_SCRIPTED_CAMERA")
local ROT_ZYX = 2
local INP_PAUSE = vise.joaat("INPUT_FRONTEND_PAUSE")
local INP_PAUSE_ALT = vise.joaat("INPUT_FRONTEND_PAUSE_ALTERNATE")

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

local function play_snd(name: string)
	if UI.hooks and UI.hooks.sound then pcall(UI.hooks.sound, name) end
end

type FixedProp = {
	model: string,
	x: number, y: number, z: number, h: number,
	lights: boolean?,
}

type BenchPass = {
	name: string,
	subtitle: string,
	weather: string,
	hour: number,
	minute: number,
	dur: number,
	settle: number,
	c0: { number },
	c1: { number },
	t0: { number },
	t1: { number },
	fov: number,
	fixed_vehicles: { FixedProp },
}

-- 4 standardized GTA VI 1.0.2.1 benchmark scenes with fixed lighting, weather, camera path,
-- suppressed random traffic/peds, and deterministic showcase vehicles for identical asset counts.
local PASSES: { BenchPass } = {
	{
		name = "Ocean Beach & Vice Strip",
		subtitle = "Midday Clear  ·  Coastal GI & Water",
		weather = "EXTRASUNNY",
		hour = 12, minute = 30,
		dur = 14.0, settle = 1.8,
		c0 = { 2085.0, 1475.0, 26.0 },
		c1 = { 2015.0, 1695.0, 36.0 },
		t0 = { 1965.0, 1560.0, 10.0 },
		t1 = { 1965.0, 1615.0, 14.0 },
		fov = 52.0,
		fixed_vehicles = {
			{ model = "0x9132B1FA6B156C7C", x = 1978.0, y = 1542.0, z = 4.6, h = 15.0 },  -- vise-validate: model-hash
			{ model = "0x53A3F4AE497E0C3B", x = 1984.0, y = 1568.0, z = 4.6, h = 195.0 }, -- vise-validate: model-hash
			{ model = "0xFC18EF4CCE88602D", x = 1976.0, y = 1598.0, z = 4.6, h = 15.0 },  -- vise-validate: model-hash
		},
	},
	{
		name = "Downtown Vice City Neon",
		subtitle = "Midnight Rain  ·  Wet RT Reflections & Lights",
		weather = "RAIN",
		hour = 23, minute = 30,
		dur = 14.0, settle = 1.8,
		c0 = { -18.0, -1045.0, 22.0 },
		c1 = { -142.0, -865.0, 32.0 },
		t0 = { -74.0, -954.0, 24.0 },
		t1 = { -74.0, -954.0, 30.0 },
		fov = 52.0,
		fixed_vehicles = {
			{ model = "0x98616824B640027A", x = -58.0, y = -978.0, z = 12.2, h = 325.0, lights = true }, -- vise-validate: model-hash
			{ model = "0xE2DB600C92AC9F01", x = -76.0, y = -956.0, z = 12.2, h = 145.0, lights = true }, -- vise-validate: model-hash
			{ model = "0xB6D4DCD1E5ACCBE0", x = -92.0, y = -930.0, z = 12.2, h = 325.0, lights = true }, -- vise-validate: model-hash
		},
	},
	{
		name = "Bayside Causeway & Skyline",
		subtitle = "Golden Sunset  ·  Streaming LOD & Clouds",
		weather = "CLOUDS",
		hour = 18, minute = 45,
		dur = 14.0, settle = 1.8,
		c0 = { -95.0, 305.0, 34.0 },
		c1 = { -285.0, 565.0, 48.0 },
		t0 = { -165.0, 415.0, 22.0 },
		t1 = { -145.0, 425.0, 28.0 },
		fov = 54.0,
		fixed_vehicles = {
			{ model = "0xC5DFEB180225A12A", x = -168.0, y = 398.0, z = 8.5, h = 30.0, lights = true },  -- vise-validate: model-hash
			{ model = "0xF061C09618DF81F2", x = -182.0, y = 428.0, z = 8.5, h = 210.0, lights = true }, -- vise-validate: model-hash
		},
	},
	{
		name = "Southpoint Marsh & Canopy",
		subtitle = "Morning Fog  ·  Foliage LOD & Volumetrics",
		weather = "FOGGY",
		hour = 7, minute = 30,
		dur = 14.0, settle = 1.8,
		c0 = { -2695.0, -4165.0, 20.0 },
		c1 = { -2865.0, -4335.0, 32.0 },
		t0 = { -2780.0, -4255.0, 4.0 },
		t1 = { -2775.0, -4245.0, 6.0 },
		fov = 52.0,
		fixed_vehicles = {
			{ model = "0x10880FEC5B245C35", x = -2772.0, y = -4242.0, z = 3.2, h = 45.0, lights = true },  -- vise-validate: model-hash
			{ model = "0xD97CB42A0C5CC67D", x = -2786.0, y = -4260.0, z = 3.2, h = 225.0, lights = true }, -- vise-validate: model-hash
		},
	},
}

local state: {
	phase: string, -- "settle" | "run" | "waiting_result"
	pass_idx: number,
	timer: number,
	cam: number?,
	spawned: { string },
	requested_models: { string },
	props_spawned: boolean,
	saved_x: number, saved_y: number, saved_z: number, saved_h: number,
	saved_hour: number, saved_min: number,
	live_fps: number,
	live_avg_fps: number,
	live_ms: number,
	live_frames: number,
	cancel_grace: number,
}? = nil

local function suppress_random_ambient_this_frame()
	ncall("VEHICLE::SET_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", 0.0)
	ncall("VEHICLE::SET_RANDOM_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", 0.0)
	ncall("VEHICLE::SET_PARKED_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", 0.0)
	ncall("VEHICLE::_SET_VEHICLE_DENSITY_MULTIPLIER_ON_ROADS_THIS_FRAME", "f32->", 0.0)
	ncall("PED::SET_PED_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", 0.0)
	ncall("PED::SET_SCENARIO_PED_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", 0.0)
	ncall("PED::_SET_WANDERING_PED_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", 0.0)
end

local function clear_scene_spawned(st: any)
	if type(st.spawned) == "table" then
		for _, h in ipairs(st.spawned) do
			if exists(h) then
				ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
				ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false)
				ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", h, 0.0, 0.0, -400.0, false, false, false, 0)
				ncall("VEHICLE::DELETE_VEHICLE", "h*->", h)
			end
		end
	end
	st.spawned = {}
	if type(st.requested_models) == "table" then
		for _, mh in ipairs(st.requested_models) do
			ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", mh)
		end
	end
	st.requested_models = {}
	st.props_spawned = false
end

local function request_pass_models(st: any, p: BenchPass)
	for _, fp in ipairs(p.fixed_vehicles) do
		ncall("STREAMING::REQUEST_MODEL", "u64,b->", fp.model, false)
		table.insert(st.requested_models, fp.model)
	end
end

local function find_spawned_veh_near(x: number, y: number, z: number): string?
	local best: string? = nil
	local best_d2 = 9.0 * 9.0
	for _, vh in ipairs(World.get_all_vehicles()) do
		if exists(vh) then
			local vx, vy, vz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", vh, true)
			if vx and vy and vz and math.abs(vz - z) < 5.0 then
				local dx, dy = vx - x, vy - y
				local d2 = dx * dx + dy * dy
				if d2 < best_d2 then best_d2 = d2; best = vh end
			end
		end
	end
	return best
end

local function try_spawn_fixed_cast(st: any, p: BenchPass)
	if st.props_spawned then return end
	for _, fp in ipairs(p.fixed_vehicles) do
		if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", fp.model) ~= true then
			return
		end
	end
	st.props_spawned = true
	for _, fp in ipairs(p.fixed_vehicles) do
		if ncall("VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", fp.model, fp.x, fp.y, fp.z + 0.35, fp.h) == 1 then
			local veh = find_spawned_veh_near(fp.x, fp.y, fp.z)
			if veh ~= nil then
				ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", veh, true, true)
				ncall("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", veh, true, 0, true)
				ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", veh, true)
				ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", veh, true)
				if fp.lights then
					ncall("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", veh, true, true, true)
					ncall("VEHICLE::SET_VEHICLE_LIGHTS", "h,i32->", veh, 2)
				end
				table.insert(st.spawned, veh)
			end
		end
	end
end

local function apply_scene_env(p: BenchPass)
	ncall("CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", p.hour, p.minute, 0, true)
	ncall("CLOCK::PAUSE_CLOCK", "b->", true)
	local wh = vise.joaat(p.weather)
	ncall("MISC::SET_WEATHER_TYPE", "u32,b,b,b,f32,b,b->", wh, true, true, false, 0.0, false, false)
	ncall("MISC::_SET_WEATHER_TYPE_FROZEN", "b->", true)
	ncall("MISC::SET_WIND_SPEED", "f32->", 0.0)
end

local function restore_world_and_player(st: any)
	clear_scene_spawned(st)
	if st.cam ~= nil then
		ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, false, 0, true, false, 0)
		ncall("CAMERA::DESTROY_CAM", "i32,b->", st.cam, false)
		st.cam = nil
	end
	ncall("STREAMING::CLEAR_FOCUS", "->")
	ncall("MISC::CLEAR_OVERRIDE_WEATHER", "->")
	ncall("MISC::CLEAR_WEATHER_TYPE_PERSIST", "->")
	ncall("MISC::_SET_WEATHER_TYPE_FROZEN", "b->", false)
	ncall("CLOCK::PAUSE_CLOCK", "b->", false)
	ncall("CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", st.saved_hour, st.saved_min, 0, false)
	ncall("MAP::_SET_SHOW_MINIMAP_OVERRIDE", "b->", true)
	ncall(SET_HUD_ENABLED, "b->", true)
	G.end_safe_scene("benchmark")

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) then
		ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, false)
		ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, false)
		ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, true)
		ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->",
			ped, st.saved_x, st.saved_y, st.saved_z + 0.15, false, false, false, 0)
		ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, st.saved_h)
	end
end

local function position_for_pass(st: any, p: BenchPass, frac: number)
	local t = math.clamp(frac, 0.0, 1.0)
	local cx = p.c0[1] + (p.c1[1] - p.c0[1]) * t
	local cy = p.c0[2] + (p.c1[2] - p.c0[2]) * t
	local cz = p.c0[3] + (p.c1[3] - p.c0[3]) * t
	local tx = p.t0[1] + (p.t1[1] - p.t0[1]) * t
	local ty = p.t0[2] + (p.t1[2] - p.t0[2]) * t
	local tz = p.t0[3] + (p.t1[3] - p.t0[3]) * t

	local vx = (p.c1[1] - p.c0[1]) / math.max(1.0, p.dur)
	local vy = (p.c1[2] - p.c0[2]) / math.max(1.0, p.dur)
	local vz = (p.c1[3] - p.c0[3]) / math.max(1.0, p.dur)
	ncall("STREAMING::SET_FOCUS_POS_AND_VEL", "v3,v3->", cx, cy, cz, vx, vy, vz)

	local pitch, yaw = point_rot(cx, cy, cz, tx, ty, tz)
	if st.cam ~= nil then
		ncall("CAMERA::SET_CAM_COORD", "i32,v3,b->", st.cam, cx, cy, cz, false)
		ncall("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", st.cam, pitch, 0.0, yaw, ROT_ZYX, false)
		ncall("CAMERA::SET_CAM_FOV", "i32,f32->", st.cam, p.fov)
	end
end

local function enter_pass(st: any, idx: number)
	clear_scene_spawned(st)
	st.pass_idx = idx
	st.phase = "settle"
	st.timer = 0.0
	local p = PASSES[idx]
	apply_scene_env(p)

	-- Clear any stray ambient vehicles/peds in the benchmark radius so asset count is 100% standardized!
	ncall("MISC::CLEAR_AREA", "v3,f32,b,b,b,b->", p.t0[1], p.t0[2], p.t0[3], 260.0, true, false, false, false)
	ncall("MISC::CLEAR_AREA_OF_PEDS", "v3,f32,i32->", p.t0[1], p.t0[2], p.t0[3], 260.0, 0)

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) then
		ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->",
			ped, p.c0[1], p.c0[2], p.c0[3] + 24.0, false, false, false, 0)
		ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true)
		ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true)
		ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, false)
	end
	request_pass_models(st, p)
	position_for_pass(st, p, 0.0)
	pcall(vise.events.emit, "vicefix:bench_cmd", { op = "pass", pass = idx, name = p.name, subtitle = p.subtitle })
end

local function start_benchmark()
	if state ~= nil then return end
	if not G.ui_acquire("benchmark", "benchmark") then return end
	G.begin_safe_scene("benchmark", "benchmark")

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then
		G.ui_release("benchmark")
		return
	end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	local ph = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0.0
	local ch = ncall("CLOCK::GET_CLOCK_HOURS", "->i32")
	local cm = ncall("CLOCK::GET_CLOCK_MINUTES", "->i32")

	local p1 = PASSES[1]
	local pitch, yaw = point_rot(p1.c0[1], p1.c0[2], p1.c0[3], p1.t0[1], p1.t0[2], p1.t0[3])
	local cam = ncall("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
		CAMERA_TYPE, p1.c0[1], p1.c0[2], p1.c0[3], pitch, 0.0, yaw, p1.fov, true, ROT_ZYX)
	if type(cam) ~= "number" or cam == 0 then
		G.ui_release("benchmark")
		return
	end
	ncall("CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, true)
	ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, false, 0, true, false, 0)
	ncall("MAP::_SET_SHOW_MINIMAP_OVERRIDE", "b->", false)

	local st = {
		phase = "settle",
		pass_idx = 1,
		timer = 0.0,
		cam = cam :: number,
		spawned = {},
		requested_models = {},
		props_spawned = false,
		saved_x = px or 0.0, saved_y = py or 0.0, saved_z = pz or 10.0, saved_h = ph,
		saved_hour = if type(ch) == "number" then ch else 12,
		saved_min = if type(cm) == "number" then cm else 0,
		live_fps = 0.0,
		live_avg_fps = 0.0,
		live_ms = 0.0,
		live_frames = 0,
		cancel_grace = 0.8,
	}
	state = st
	pcall(vise.events.emit, "vicefix:bench_cmd", { op = "start" })
	enter_pass(st, 1)
	play_snd("select")
	vise.log("leonida_benchmark: started standardized 4-scene Graphics Benchmark")
end

local function cancel_benchmark()
	local st = state
	if st == nil then return end
	state = nil
	pcall(vise.events.emit, "vicefix:bench_cmd", { op = "cancel" })
	restore_world_and_player(st)
	G.ui_release("benchmark")
	play_snd("back")
	vise.log("leonida_benchmark: cancelled by user")
end

vise.events.on("vicefix:bench_start", function(_p: any)
	start_benchmark()
end)

vise.events.on("vicefix:bench_live", function(p: any)
	local st = state
	if st == nil or type(p) ~= "table" then return end
	if type(p.fps) == "number" then st.live_fps = p.fps end
	if type(p.avg_fps) == "number" then st.live_avg_fps = p.avg_fps end
	if type(p.ms) == "number" then st.live_ms = p.ms end
	if type(p.frames) == "number" then st.live_frames = p.frames end
end)

vise.events.on("vicefix:bench_result", function(_p: any)
	local st = state
	if st ~= nil then
		state = nil
		restore_world_and_player(st)
		G.ui_release("benchmark")
	end
end)

-- Minimal Rockstar-style live telemetry overlay strictly during the standardized tour
local _bench_hud = UI.hud(function()
	local st = state
	if st == nil then return end
	local p = PASSES[st.pass_idx]
	if p == nil then return end

	local H = Draw.height()
	local u = math.clamp(H / 1080.0, 0.75, 2.0)
	local pad = math.floor(32 * u)
	local bw = math.floor(600 * u)
	local bh = math.floor(106 * u)
	local bx = pad
	local by = pad

	Draw.set_alpha(1.0)
	Draw.rect(bx, by, bw, bh, { 18, 16, 26, 0.80 })
	Draw.rect(bx, by, math.floor(4 * u), bh, { 253, 138, 180, 0.96 })

	local title = string.format(I18n.t("bench_pass"), st.pass_idx, #PASSES)
	Draw.text(title, bx + math.floor(16 * u), by + math.floor(10 * u), {
		face = "condensed", size = math.floor(19 * u), color = { 253, 138, 180, 1.0 },
	})
	Draw.text(p.name .. "  —  " .. p.subtitle, bx + math.floor(16 * u), by + math.floor(36 * u), {
		face = "plain", size = math.floor(16 * u), color = { 246, 246, 248, 0.96 },
	})

	local stats_line = if st.phase == "settle"
		then I18n.t("bench_streaming")
		else string.format(I18n.t("bench_live"), st.live_fps, st.live_ms, st.live_avg_fps)
	Draw.text(stats_line, bx + math.floor(16 * u), by + math.floor(64 * u), {
		face = "bold", size = math.floor(15.5 * u), color = { 220, 224, 232, 0.92 },
	})

	local prog = if st.phase == "settle" then 0.0 else math.clamp(st.timer / p.dur, 0.0, 1.0)
	local bar_y = by + bh - math.floor(6 * u)
	Draw.rect(bx + math.floor(4 * u), bar_y, bw - math.floor(4 * u), math.floor(6 * u), { 255, 255, 255, 0.12 })
	Draw.rect(bx + math.floor(4 * u), bar_y, math.floor((bw - math.floor(4 * u)) * prog), math.floor(6 * u), { 253, 138, 180, 0.95 })
end)

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	if not vise.native.available() then return end

	local st = state
	if st == nil then return end

	G.ui_heartbeat("benchmark")
	G.tick_safe_scene()
	suppress_random_ambient_this_frame()
	ncall("MAP::_SET_SHOW_MINIMAP_OVERRIDE", "b->", false)
	ncall(SET_HUD_ENABLED, "b->", false)
	ncall("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, INP_PAUSE, true)
	ncall("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, INP_PAUSE_ALT, true)
	UI.tick(step)

	if st.cancel_grace > 0 then
		st.cancel_grace = math.max(0, st.cancel_grace - step)
	else
		local cancel_down = false
		if vise.input and vise.input.is_down then
			if pcall(vise.input.is_down, "ESCAPE") and vise.input.is_down("ESCAPE") then cancel_down = true end
			if pcall(vise.input.is_down, "CONTROL") and vise.input.is_down("CONTROL") then cancel_down = true end
		end
		if not cancel_down and vise.input and vise.input.pad_is_down then
			local okb, vb = pcall(vise.input.pad_is_down, "B")
			if okb and vb == true then cancel_down = true end
		end
		if cancel_down then
			cancel_benchmark()
			return
		end
	end

	local p = PASSES[st.pass_idx]
	st.timer += step
	if st.phase == "settle" then
		try_spawn_fixed_cast(st, p)
		position_for_pass(st, p, 0.0)
		if st.timer >= p.settle then
			st.phase = "run"
			st.timer = 0.0
		end
	elseif st.phase == "run" then
		local frac = math.clamp(st.timer / p.dur, 0.0, 1.0)
		position_for_pass(st, p, frac)
		if st.timer >= p.dur then
			if st.pass_idx < #PASSES then
				enter_pass(st, st.pass_idx + 1)
			else
				st.phase = "waiting_result"
				st.timer = 0.0
				pcall(vise.events.emit, "vicefix:bench_cmd", { op = "stop" })
			end
		end
	elseif st.phase == "waiting_result" then
		if st.timer > 3.5 then
			cancel_benchmark()
		end
	end
end)

vise.log("leonida_benchmark: loaded (standardized deterministic 4-scene Graphics Benchmark ready)")