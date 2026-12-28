--!strict
-- ViceFix Locked 4-Scene Graphics Benchmark (`scripts/leonida_benchmark.luau`)
--
-- Triggered from `Pause > Graphics > Run Graphics Benchmark` (`vicefix:bench_start`).
-- Drives 4 deterministic, locked 15-second GTA VI camera sweeps covering every GPU/CPU bottleneck:
--   Pass 1: Ocean Beach & Vice Strip (Midday Clear — sunlit GI, ocean water, crowds, palms)
--   Pass 2: Downtown Vice City Neon (Midnight Rain — wet RT reflections, neon emissives, local lights)
--   Pass 3: Bayside Bay & Skyline (Golden Sunset — long-distance streaming, volumetric clouds, water)
--   Pass 4: Southpoint Marsh & Canopy (Morning Fog — dense foliage/grass LOD, volumetric fog, water)
--
-- Real microsecond DX12 render-thread frame deltas are measured in `mod_manager_bridge.asi`
-- (`vicefix_benchmark.hpp`), saved to `scripts/.data/benchmarks/`, and rendered in a 1:1 native
-- GTA VI Results Sheet (`G.submit_doc("leonida_benchmark", ...)`).

local UI = require("ui_kit")
local Draw: any = UI.draw
local G = require("leonida_ui")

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
}

-- 4 verified GTA VI 1.0.2.1 open-sky aerial camera paths (zero building/terrain clipping)
local PASSES: { BenchPass } = {
	{
		name = "Ocean Beach & Vice Strip",
		subtitle = "Midday Clear  ·  Coastal GI & Water",
		weather = "EXTRASUNNY",
		hour = 12, minute = 30,
		dur = 14.5, settle = 1.6,
		c0 = { 2085.0, 1475.0, 26.0 },
		c1 = { 2015.0, 1695.0, 36.0 },
		t0 = { 1965.0, 1560.0, 10.0 },
		t1 = { 1965.0, 1615.0, 14.0 },
		fov = 52.0,
	},
	{
		name = "Downtown Vice City Neon",
		subtitle = "Midnight Rain  ·  Wet RT Reflections & Lights",
		weather = "RAIN",
		hour = 23, minute = 30,
		dur = 14.5, settle = 1.6,
		c0 = { -18.0, -1045.0, 22.0 },
		c1 = { -142.0, -865.0, 32.0 },
		t0 = { -74.0, -954.0, 24.0 },
		t1 = { -74.0, -954.0, 30.0 },
		fov = 52.0,
	},
	{
		name = "Bayside Causeway & Skyline",
		subtitle = "Golden Sunset  ·  Streaming LOD & Clouds",
		weather = "CLOUDS",
		hour = 18, minute = 45,
		dur = 14.5, settle = 1.6,
		c0 = { -95.0, 305.0, 34.0 },
		c1 = { -285.0, 565.0, 48.0 },
		t0 = { -165.0, 415.0, 22.0 },
		t1 = { -145.0, 425.0, 28.0 },
		fov = 54.0,
	},
	{
		name = "Southpoint Marsh & Canopy",
		subtitle = "Morning Fog  ·  Foliage LOD & Volumetrics",
		weather = "FOGGY",
		hour = 7, minute = 30,
		dur = 14.5, settle = 1.6,
		c0 = { -2695.0, -4165.0, 20.0 },
		c1 = { -2865.0, -4335.0, 32.0 },
		t0 = { -2780.0, -4255.0, 4.0 },
		t1 = { -2775.0, -4245.0, 6.0 },
		fov = 52.0,
	},
}

-- Active benchmark state
local state: {
	phase: string, -- "settle" | "run" | "waiting_result"
	pass_idx: number,
	timer: number,
	cam: number?,
	saved_x: number, saved_y: number, saved_z: number, saved_h: number,
	saved_hour: number, saved_min: number,
	live_fps: number,
	live_avg_fps: number,
	live_ms: number,
	live_frames: number,
	cancel_grace: number,
}? = nil

-- Results sheet state
local results_open = false
local results_data: any = nil
local results_sel = 1
local results_inp = G.new_input()

local function apply_scene_env(p: BenchPass)
	ncall("CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", p.hour, p.minute, 0, true)
	ncall("CLOCK::PAUSE_CLOCK", "b->", true)
	local wh = vise.joaat(p.weather)
	ncall("MISC::SET_WEATHER_TYPE", "u32,b,b,b,f32,b,b->", wh, true, true, false, 0.0, false, false)
	ncall("MISC::_SET_WEATHER_TYPE_FROZEN", "b->", true)
end

local function restore_world_and_player(st: any)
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

local function close_results_sheet()
	if not results_open then return end
	results_open = false
	G.close_doc("leonida_benchmark")
	G.request_mouse("leonida_benchmark", false)
	G.set_pause_blur(false)
	G.ui_release("leonida_benchmark")
	play_snd("back")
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
	st.pass_idx = idx
	st.phase = "settle"
	st.timer = 0.0
	local p = PASSES[idx]
	apply_scene_env(p)

	-- Move frozen invisible player safely above the scene so traffic/peds/world stream around the benchmark zone
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) then
		ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->",
			ped, p.c0[1], p.c0[2], p.c0[3] + 24.0, false, false, false, 0)
		ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true)
		ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true)
		ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, false)
	end
	position_for_pass(st, p, 0.0)
	pcall(vise.events.emit, "vicefix:bench_cmd", { op = "pass", pass = idx, name = p.name })
end

local function start_benchmark()
	if state ~= nil then return end
	if results_open then close_results_sheet() end
	if not G.ui_acquire("benchmark", "benchmark") then return end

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
	vise.log("leonida_benchmark: started 4-scene locked Graphics Benchmark")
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

local function open_results_sheet(res: any)
	results_data = res
	results_sel = 2
	if not G.ui_acquire("leonida_benchmark", "menu") then return end
	results_open = true
	G.settle_input(results_inp)
	G.request_mouse("leonida_benchmark", true)
	G.set_pause_blur(true)
	play_snd("select")
end

local function submit_results_doc()
	local d = results_data
	if type(d) ~= "table" then return end
	local ov = d.overall or {}
	local passes = if type(d.passes) == "table" then d.passes else {}

	local rows: { { [string]: any } } = {
		{ kind = "header", label = "OVERALL PERFORMANCE SUMMARY" },
		{ kind = "action", label = "Average FPS / Frame Time", val_text = string.format("%.1f FPS  (%.2f ms)", tonumber(ov.avg_fps) or 0, tonumber(ov.avg_ms) or 0) },
		{ kind = "action", label = "1% / 0.1% Low FPS", val_text = string.format("%.1f  /  %.1f FPS", tonumber(ov.low1_fps) or 0, tonumber(ov.low01_fps) or 0) },
		{ kind = "action", label = "Min / Max FPS", val_text = string.format("%.1f  /  %.1f FPS", tonumber(ov.min_fps) or 0, tonumber(ov.max_fps) or 0) },
		{ kind = "header", label = "PER-SCENE BREAKDOWN" },
	}
	for i, ps in ipairs(passes) do
		table.insert(rows, {
			kind = "action",
			label = string.format("Pass %d: %s", i, tostring(ps.name or "Scene")),
			val_text = string.format("%.1f AVG  |  %.1f 1%%", tonumber(ps.avg_fps) or 0, tonumber(ps.low1_fps) or 0),
		})
	end
	table.insert(rows, { kind = "header", label = "ACTIONS" })
	table.insert(rows, { kind = "action", label = "Run Benchmark Again", val_text = "START" })
	table.insert(rows, { kind = "action", label = "Close Results", val_text = "CLOSE" })

	local sel = math.clamp(results_sel, 2, #rows)
	if rows[sel] and rows[sel].kind == "header" then sel = 2 end
	results_sel = sel

	local detail_title = "GRAPHICS BENCHMARK COMPLETE"
	local detail_body = string.format(
		"Measured **%.1f FPS average** (%.2f ms) with **%.1f FPS 1%% lows** and **%.1f FPS 0.1%% lows** across %d rendered frames (%.1f seconds total).",
		tonumber(ov.avg_fps) or 0, tonumber(ov.avg_ms) or 0,
		tonumber(ov.low1_fps) or 0, tonumber(ov.low01_fps) or 0,
		tonumber(ov.frames) or 0, tonumber(ov.duration_s) or 0
	)
	local extra_lbl = "ACTIVE CONFIGURATION"
	local extra_txt = tostring(d.settings or d.viewport or "Current Port Video Settings")
	local box_heading = "SAVED REPORT"
	local box_text = if type(d.report_file) == "string" and d.report_file ~= ""
		then ("Saved full JSON telemetry to scripts/.data/benchmarks/" .. d.report_file)
		else "Completed using live DX12 render-thread QPC profiling."

	-- If a scene row is highlighted, show that scene's exact stats on the right panel!
	local pass_row_idx = sel - 5
	if pass_row_idx >= 1 and pass_row_idx <= #passes then
		local ps = passes[pass_row_idx]
		detail_title = string.upper(tostring(ps.name or "SCENE"))
		detail_body = string.format(
			"Pass %d recorded **%.1f FPS average** (%.2f ms/frame) across %d frames in %.1fs. **1%% Low: %.1f FPS**  |  **0.1%% Low: %.1f FPS**  |  Min %.1f / Max %.1f FPS.",
			pass_row_idx, tonumber(ps.avg_fps) or 0, tonumber(ps.avg_ms) or 0,
			tonumber(ps.frames) or 0, tonumber(ps.duration_s) or 0,
			tonumber(ps.low1_fps) or 0, tonumber(ps.low01_fps) or 0,
			tonumber(ps.min_fps) or 0, tonumber(ps.max_fps) or 0
		)
	end

	local selectable_total = 0
	local sel_num = 1
	for idx, r in ipairs(rows) do
		if r.kind ~= "header" then
			selectable_total += 1
			if idx == sel then sel_num = selectable_total end
		end
	end

	G.submit_doc("leonida_benchmark", {
		mode = "settings",
		opaque = true,
		title = "BENCHMARK RESULTS",
		tabs = { "SUMMARY" },
		tab_idx = 0,
		sel_idx = sel - 1,
		scroll_idx = 0,
		sel_num = sel_num,
		total_items = selectable_total,
		input_mode = G.input_mode,
		rows = rows,
		detail = {
			title = detail_title,
			body = detail_body,
			extra_label = extra_lbl,
			extra_text = extra_txt,
			box_heading = box_heading,
			box_text = box_text,
		},
		hints = {
			{ action = "accept", label = "Select" },
			{ action = "back", label = "Close" },
		},
	})
end

-- Events from mod_manager_bridge.asi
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

vise.events.on("vicefix:bench_result", function(p: any)
	if type(p) ~= "table" then return end
	local st = state
	if st ~= nil then
		state = nil
		restore_world_and_player(st)
		G.ui_release("benchmark")
	end
	if p.valid == true then
		open_results_sheet(p)
	end
end)

-- Minimal Rockstar-style telemetry overlay strictly during benchmark run
local _bench_hud = UI.hud(function()
	local st = state
	if st == nil then return end
	local p = PASSES[st.pass_idx]
	if p == nil then return end

	local W = Draw.width()
	local H = Draw.height()
	local u = math.clamp(H / 1080.0, 0.75, 2.0)
	local pad = math.floor(32 * u)
	local bw = math.floor(580 * u)
	local bh = math.floor(104 * u)
	local bx = pad
	local by = pad

	Draw.set_alpha(1.0)
	Draw.rect(bx, by, bw, bh, { 18, 16, 26, 0.78 })
	Draw.rect(bx, by, math.floor(4 * u), bh, { 253, 138, 180, 0.96 })

	local title = string.format("BENCHMARK  ·  PASS %d / %d", st.pass_idx, #PASSES)
	Draw.text(title, bx + math.floor(16 * u), by + math.floor(10 * u), {
		face = "condensed", size = math.floor(19 * u), color = { 253, 138, 180, 1.0 },
	})
	Draw.text(p.name .. "  —  " .. p.subtitle, bx + math.floor(16 * u), by + math.floor(36 * u), {
		face = "plain", size = math.floor(16 * u), color = { 246, 246, 248, 0.96 },
	})

	local stats_line = if st.phase == "settle"
		then "Streaming scene geometry..."
		else string.format("LIVE %.1f FPS (%.2f ms)   |   AVG %.1f FPS   |   ESC / B Cancel",
			st.live_fps, st.live_ms, st.live_avg_fps)
	Draw.text(stats_line, bx + math.floor(16 * u), by + math.floor(64 * u), {
		face = "bold", size = math.floor(16 * u), color = { 220, 224, 232, 0.92 },
	})

	-- Subtle progress bar at bottom of card
	local prog = if st.phase == "settle" then 0.0 else math.clamp(st.timer / p.dur, 0.0, 1.0)
	local bar_y = by + bh - math.floor(6 * u)
	Draw.rect(bx + math.floor(4 * u), bar_y, bw - math.floor(4 * u), math.floor(6 * u), { 255, 255, 255, 0.12 })
	Draw.rect(bx + math.floor(4 * u), bar_y, math.floor((bw - math.floor(4 * u)) * prog), math.floor(6 * u), { 253, 138, 180, 0.95 })
end)

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	if not vise.native.available() then return end

	-- 1. Active benchmark tour loop
	local st = state
	if st ~= nil then
		G.ui_heartbeat("benchmark")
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
			if st.timer > 3.0 then
				-- Failsafe timeout if bridge did not emit result
				cancel_benchmark()
			end
		end
		return
	end

	-- 2. Results sheet navigation
	if results_open then
		G.ui_heartbeat("leonida_benchmark")
		G.poll_input(results_inp, step)
		local passes_cnt = if type(results_data) == "table" and type(results_data.passes) == "table" then #results_data.passes else 4
		local total_rows = 5 + passes_cnt + 3 -- header + 3 stats + header + N passes + header + 2 actions
		local header_rows = { [1] = true, [5] = true, [6 + passes_cnt] = true }

		if results_inp.pressed.up or (G.mouse.wheel > 0) then
			repeat
				results_sel -= 1
				if results_sel < 2 then results_sel = total_rows end
			until not header_rows[results_sel]
			play_snd("nav")
		elseif results_inp.pressed.down or (G.mouse.wheel < 0) then
			repeat
				results_sel += 1
				if results_sel > total_rows then results_sel = 2 end
			until not header_rows[results_sel]
			play_snd("nav")
		elseif results_inp.pressed.back then
			close_results_sheet()
			return
		elseif results_inp.pressed.accept then
			if results_sel == total_rows - 1 then
				close_results_sheet()
				start_benchmark()
				return
			elseif results_sel == total_rows then
				close_results_sheet()
				return
			end
		end
		submit_results_doc()
	end
end)

vise.log("leonida_benchmark: loaded (4-scene locked Graphics Benchmark ready)")
