--!strict
-- ViceFix Dev-Only Background Lab Agent (`_vicefix_lab_agent.luau`)
--
-- Installed into runner `scripts/` ONLY during automated ViceFix Lab verification runs
-- (stored cleanly under `tools/lab/` in repo; NEVER deployed to player builds).
-- Responds in ~16ms (1 game tick) over `vise.events` (`vicefix:lab_action` -> `vicefix:lab_reply`)
-- for deterministic, zero-focus-steal world staging, inspection, teleportation, environment setup,
-- camera framing, stat overrides, vehicle spawning, and cleanup!

local S = require("leonida_storage")
local G = require("leonida_ui")
local Cleanup = require("leonida_cleanup")

local CAMERA_TYPE = vise.joaat("DEFAULT_SCRIPTED_CAMERA")
local ROT_ZYX = 2

local lab_cam: number? = nil
local lab_vehicles: { string } = {}
local lab_props: { string } = {}
local pending_actions: { any } = {}
local pending_prop_job: {
	req_id: string,
	model: any,
	x: number, y: number, z: number, h: number,
	t: number,
	req_handle: number?,
}? = nil
local pending_veh_job: {
	req_id: string,
	model: any,
	x: number, y: number, z: number, h: number,
	seat_player: boolean,
	t: number,
	req_handle: number?,
}? = nil
local pending_tp_job: {
	req_id: string,
	x: number, y: number, z: number, h: number?,
	exact: boolean?,
	t: number,
}? = nil
local pending_coop_req_id: string? = nil
local pending_safehouse_req_id: string? = nil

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
	if type(h) ~= "string" or #h ~= 16 then return false end
	return ncall("ENTITY::DOES_ENTITY_EXIST", "h->b", h) == true
end

local function reply(req_id: string, tbl: { [string]: any })
	tbl.req_id = req_id
	pcall(vise.events.emit, "vicefix:lab_reply", tbl)
end

local function point_rot(cx: number, cy: number, cz: number, tx: number, ty: number, tz: number): (number, number)
	local dx, dy, dz = tx - cx, ty - cy, tz - cz
	local horiz = math.max(0.05, math.sqrt(dx * dx + dy * dy))
	return math.atan2(dz, horiz), math.atan2(-dx, dy)
end

local function hex_handle(h: string): string
	local parts = table.create(16)
	for i = 1, 16 do
		parts[i] = string.format("%02x", string.byte(h, i))
	end
	return table.concat(parts)
end

local function cleanup_all()
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) then
		ncall("PLAYER::CLEAR_PLAYER_WANTED_LEVEL", "h->", ped)
	end
	if lab_cam ~= nil then
		ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, false, 0, true, false, 0)
		ncall("CAMERA::DESTROY_CAM", "i32,b->", lab_cam, false)
		lab_cam = nil
	end
	for _, vh in ipairs(lab_vehicles) do
		Cleanup.delete_vehicle(vh)
	end
	table.clear(lab_vehicles)
	for _, ph in ipairs(lab_props) do
		Cleanup.delete_object(ph)
	end
	table.clear(lab_props)
end

-- Independent audit of native close events. The lab never writes the
-- casino's storage. The runner compares this ledger to the sandbox save.
local casino_receipts: { any } = {}
vise.events.on("vicefix:casino_result", function(r: any)
	if type(r) ~= "table" or r.session_closed ~= true then return end
	table.insert(casino_receipts, {
		id = r.table_id, delta = r.chip_delta, wager = r.total_wagered,
		hands = r.poker_hands_played, wins = r.poker_hands_won, pool = r.pool_won,
		jackpot = r.jackpot_pool,
	})
end)

local function handle_action(p: any)
	local req_id = tostring(p.req_id or "")
	local op = tostring(p.op or "inspect")
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")

	if op == "casino_receipts" then
		reply(req_id, { ok = true, receipts = casino_receipts })
		casino_receipts = {}
	elseif op == "inspect" then
		local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
		local ph = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0
		local int_id = ncall("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", ped) or 0
		local hp = ncall("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped) or 0
		local in_veh = ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) == true
		local bm = ncall("VISE::_ADD_CASH", "u32,i64->i64", 0x545AA73A, 0) or 0
		local wl = ncall("VISE::_ADD_CASH", "u32,i64->i64", 0x96F2DE61, 0) or 0
		local pid = ncall("PLAYER::PLAYER_ID", "->i32") or 0
		local ctrl_on = ncall("PLAYER::IS_PLAYER_CONTROL_ON", "i32->b", pid) == true
		local loading_scr = ncall("DLC::GET_IS_LOADING_SCREEN_ACTIVE", "->b") == true
		local faded_in = ncall("CAMERA::IS_SCREEN_FADED_IN", "->b") == true
		local gameplay_cam = ncall("CAMERA::IS_GAMEPLAY_CAM_RENDERING", "->b") == true
		local free_roam = (not loading_scr) and faded_in and gameplay_cam
		local str_v = ncall("ATTRIBUTE::GET_ATTRIBUTE_RANK", "h,i32->i32", ped, 19) or 0
		local res_v = ncall("ATTRIBUTE::GET_ATTRIBUTE_RANK", "h,i32->i32", ped, 20) or 0
		local foc_v = ncall("ATTRIBUTE::GET_ATTRIBUTE_RANK", "h,i32->i32", ped, 21) or 0
		local g = (vise :: any).gameui
		local _, _, cam_yaw = ncall3("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2)
		local phone_open = false
		if type(g) == "table" and type(g.phone) == "table" and type(g.phone.is_open) == "function" then
			local ok_ph, v_ph = pcall(g.phone.is_open)
			if ok_ph then phone_open = (v_ph == true) end
		end
		reply(req_id, {
			ok = true,
			x = px or 0, y = py or 0, z = pz or 0, heading = ph, cam_yaw = cam_yaw,
			interior = int_id, health = hp, in_vehicle = in_veh,
			buckme = bm, wallet = wl, ctrl_on = ctrl_on,
			loading_screen = loading_scr, faded_in = faded_in,
			gameplay_cam = gameplay_cam, free_roam = free_roam,
			phone_open = phone_open,
			ui_locked = G.is_other_ui_active("__lab_probe__"),
			strength = str_v, resistance = res_v, focus = foc_v,
			story_mode = G.is_story_mode(),
		})
	elseif op == "probe_path" then
		-- Diagnose a failed physical crossing. Query static scenery separately
		-- from objects so an open sightline cannot hide a prop in the doorway.
		local flags = if p.layer == "objects" then 16 elseif p.layer == "all" then 511 else 1
		local ray = ncall("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32",
			tonumber(p.x) or 0, tonumber(p.y) or 0, tonumber(p.z) or 0,
			tonumber(p.tx) or 0, tonumber(p.ty) or 0, tonumber(p.tz) or 0, flags, ped, if p.solid == true then 0 else 7)
		if type(ray) ~= "number" or ray == 0 then
			reply(req_id, { ok = false, error = "probe_unavailable" })
			return
		end
		local hit, point, norm, ent = buffer.create(8), buffer.create(16), buffer.create(16), buffer.create(16)
		local status = ncall("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->i32",
			ray, hit, point, norm, ent, false)
		reply(req_id, { ok = status == 2, hit = buffer.readi32(hit, 0) ~= 0,
			x = buffer.readf32(point, 0), y = buffer.readf32(point, 4), z = buffer.readf32(point, 8),
			nx = buffer.readf32(norm, 0), ny = buffer.readf32(norm, 4), nz = buffer.readf32(norm, 8) })
	elseif op == "teleport" then
		local x = tonumber(p.x) or 0
		local y = tonumber(p.y) or 0
		local z = tonumber(p.z) or 5
		local h = tonumber(p.heading)
		if exists(ped) then
			ncall("STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", x, y, z)
			ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true)
			ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, x, y, z, false, false, false, 0.0)
			if h ~= nil then ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, h) end
			ncall("TASK::CLEAR_PED_TASKS", "h->", ped)
			pending_tp_job = { req_id = req_id, x = x, y = y, z = z, h = h, exact = (p.exact == true), t = 0.0 }
		else
			reply(req_id, { ok = false, error = "no_ped" })
		end
	elseif op == "set_env" then
		if exists(ped) then
			ncall("PLAYER::CLEAR_PLAYER_WANTED_LEVEL", "h->", ped)
		end
		local hr = math.clamp(math.floor(tonumber(p.hour) or 13), 0, 23)
		local mn = math.clamp(math.floor(tonumber(p.minute) or 0), 0, 59)
		ncall("CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", hr, mn, 0, false)
		if p.pause_clock ~= nil then
			ncall("CLOCK::PAUSE_CLOCK", "b->", p.pause_clock == true)
		end
		if type(p.weather) == "string" and p.weather ~= "" then
			local wh = vise.joaat(p.weather)
			ncall("MISC::SET_WEATHER_TYPE", "u32,b,b,b,f32,b,b->", wh, true, true, false, 0.0, false, false)
		end
		reply(req_id, { ok = true, hour = hr, minute = mn })
	elseif op == "camera" then
		if p.reset == true then
			if lab_cam ~= nil then
				ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, false, 0, true, false, 0)
				ncall("CAMERA::DESTROY_CAM", "i32,b->", lab_cam, false)
				lab_cam = nil
			end
			reply(req_id, { ok = true, mode = "gameplay" })
		else
			local cx = tonumber(p.cam_x) or 0
			local cy = tonumber(p.cam_y) or 0
			local cz = tonumber(p.cam_z) or 5
			local lx = tonumber(p.look_x) or cx
			local ly = tonumber(p.look_y) or (cy + 2)
			local lz = tonumber(p.look_z) or cz
			local fov = tonumber(p.fov) or 48.0
			local pitch, yaw = point_rot(cx, cy, cz, lx, ly, lz)
			if lab_cam ~= nil then
				ncall("CAMERA::DESTROY_CAM", "i32,b->", lab_cam, false)
				lab_cam = nil
			end
			local c = ncall("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
				CAMERA_TYPE, cx, cy, cz, pitch, 0.0, yaw, fov, true, ROT_ZYX)
			if type(c) == "number" and c ~= 0 then
				lab_cam = c
				ncall("CAMERA::SET_CAM_ACTIVE", "i32,b->", c, true)
				ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, false, 0, true, false, 0)
				reply(req_id, { ok = true, cam = c })
			else
				reply(req_id, { ok = false, error = "create_cam_failed" })
			end
		end
	elseif op == "set_stats" then
		if exists(ped) then
			if type(p.strength) == "number" then ncall("ATTRIBUTE::SET_ATTRIBUTE_BASE_RANK", "h,i32,i32->", ped, 19, math.floor(p.strength)) end
			if type(p.resistance) == "number" then ncall("ATTRIBUTE::SET_ATTRIBUTE_BASE_RANK", "h,i32,i32->", ped, 20, math.floor(p.resistance)) end
			if type(p.focus) == "number" then ncall("ATTRIBUTE::SET_ATTRIBUTE_BASE_RANK", "h,i32,i32->", ped, 21, math.floor(p.focus)) end
		end
		reply(req_id, { ok = true })
	elseif op == "story_progress" then
		local done = (p.final_mission_done == true)
		local best = if type(p.best_ending) == "boolean" then p.best_ending else nil
		local reset = (p.reset == true)
		pcall(vise.events.emit, "vicefix:story_progress", {
			source = "lab_rpc",
			final_mission_done = done,
			best_ending = best,
			reset = reset,
			ach_id = 6,
		})
		pending_safehouse_req_id = req_id
		pcall(vise.events.emit, "vicefix:safehouse_probe", { req_id = req_id })
	elseif op == "emit" then
		local ev_name = tostring(p.event or "")
		if ev_name ~= "" then
			pcall(vise.events.emit, ev_name, p.payload or {})
			reply(req_id, { ok = true, event = ev_name })
		else
			reply(req_id, { ok = false, error = "missing_event" })
		end
	elseif op == "spawn_vehicle" then
		local mdl = tostring(p.model or "0x006FB8715D528CAE") -- vise-validate: model-hash ('19 Bravado Buffalo 4-seat sedan)
		local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
		local ph = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0
		local sx = tonumber(p.x) or (px or 0)
		local sy = tonumber(p.y) or (py or 0)
		local sz = tonumber(p.z) or (pz or 5)
		local sh = tonumber(p.heading) or ph
		ncall("STREAMING::REQUEST_MODEL", "u64,b->", mdl, false)
		pending_veh_job = {
			req_id = req_id, model = mdl, x = sx, y = sy, z = sz, h = sh,
			seat_player = (p.seat_player ~= false), t = 0.0, req_handle = nil,
		}
	elseif op == "spawn_prop" then
		local mdl = tostring(p.model or "")
		local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
		local ph = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0
		local sx = tonumber(p.x) or (px or 0)
		local sy = tonumber(p.y) or (py or 0)
		local sz = tonumber(p.z) or (pz or 5)
		local sh = tonumber(p.heading) or ph
		if mdl == "" then
			reply(req_id, { ok = false, error = "missing_model" })
		else
			ncall("STREAMING::REQUEST_MODEL", "u64,b->", mdl, false)
			pending_prop_job = { req_id = req_id, model = mdl, x = sx, y = sy, z = sz, h = sh, t = 0.0, req_handle = nil }
		end
	elseif op == "coop_selftest" then
		pending_coop_req_id = req_id
		pcall(vise.events.emit, "vicefix_coop:cmd", { op = "loopback_selftest" })
	elseif op == "probe_protagonist" then
		local ok_p, Protag = pcall(require, "leonida_protagonist")
		local ok_j, JobsCat = pcall(require, "leonida_jobs_catalog")
		local cur = if ok_p and type(Protag) == "table" then Protag.current() else "err"
		local is_luc = if ok_p and type(Protag) == "table" then Protag.is_lucia_ped(ped) else false
		local mdl_now = if exists(ped) then tostring(ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", ped) or "") else ""
		local to_check = {
			jason = if ok_p then Protag.JASON_MODEL else "",
			lucia = if ok_p then Protag.LUCIA_MODEL else "",
			vcpd_brigade = if ok_j then JobsCat.MODELS.VEH_POLICE else "",
			vcpd_riot = if ok_j then JobsCat.MODELS.VEH_POLICE_ALT else "",
			rv_moocher = "0x071F190F26C024CC", -- vise-validate: model-hash
			rv_journey = "0x21D5061307A28EDC", -- vise-validate: model-hash
			rv_trotter = "0x2559BA9E0E35B891", -- vise-validate: model-hash
			rv_voyager = "0x2D3AD15FD56BCBC0", -- vise-validate: model-hash
		}
		local valid_map: { [string]: boolean } = {}
		local all_ok = ok_p and ok_j
		for k, mh in pairs(to_check) do
			local ok_m = mh ~= ""
				and ncall("STREAMING::IS_MODEL_IN_CDIMAGE", "u64->b", mh) == true
				and ncall("STREAMING::IS_MODEL_VALID", "u64->b", mh) == true
			valid_map[k] = ok_m
			if not ok_m then all_ok = false end
		end
		reply(req_id, {
			ok = all_ok,
			protagonist = cur,
			is_lucia = is_luc,
			player_model = mdl_now,
			clock_hour = ncall("CLOCK::GET_CLOCK_HOURS", "->i32") or -1,
			models_valid = valid_map,
		})
	elseif op == "probe_models" then
		local models = if type(p.models) == "table" then p.models else {}
		local results: { [string]: boolean } = {}
		local all_ok = true
		for _, m in ipairs(models) do
			local ms = tostring(m)
			local in_cd = ncall("STREAMING::IS_MODEL_IN_CDIMAGE", "u64->b", ms) == true
			local valid_m = ncall("STREAMING::IS_MODEL_VALID", "u64->b", ms) == true
			local ok_m = in_cd and valid_m
			results[ms] = ok_m
			if not ok_m then all_ok = false end
		end
		reply(req_id, { ok = all_ok, models = results })
	elseif op == "clear_tasks" then
		if exists(ped) then
			ncall("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", ped, false, true)
		end
		reply(req_id, { ok = true })
	elseif op == "cleanup" then
		cleanup_all()
		reply(req_id, { ok = true })
	else
		reply(req_id, { ok = false, error = "unknown_op:" .. op })
	end
end

vise.events.on("vicefix:lab_action", function(p: any)
	if type(p) ~= "table" then return end
	table.insert(pending_actions, p)
end)

vise.events.on("vicefix_coop:selftest_res", function(res: any)
	if pending_coop_req_id == nil then return end
	local rid = pending_coop_req_id
	pending_coop_req_id = nil
	if type(res) == "table" then
		reply(rid, { ok = res.ok == true, rtt_ms = res.rtt_ms, detail = res.detail })
	else
		reply(rid, { ok = false, error = "bad_selftest_payload" })
	end
end)

vise.events.on("vicefix:safehouse_probe_res", function(res: any)
	if pending_safehouse_req_id == nil then return end
	local rid = pending_safehouse_req_id
	pending_safehouse_req_id = nil
	if type(res) == "table" then
		reply(rid, {
			ok = true,
			best_ending_unlocked = res.best_ending_unlocked == true,
			final_mission_done = res.final_mission_done == true,
			best_ending_live = res.best_ending_live == true,
			best_ending_saved = res.best_ending_saved == true,
			rel_broken = res.rel_broken == true,
			player_model = tostring(res.player_model or ""),
		})
	else
		reply(rid, { ok = false, error = "bad_safehouse_probe" })
	end
end)

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	if #pending_actions > 0 then
		local batch = pending_actions
		pending_actions = {}
		for _, p in ipairs(batch) do
			local ok, err = pcall(handle_action, p)
			if not ok then
				reply(tostring(p.req_id or ""), { ok = false, error = tostring(err) })
			end
		end
	end

	if pending_tp_job ~= nil then
		local tp = pending_tp_job
		tp.t += step
		local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
		ncall("STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", tp.x, tp.y, tp.z)
		if tp.t >= 0.65 then
			local out_z = tp.z
			if exists(ped) then
				if not tp.exact then
					local bz = buffer.create(8)
					local bn = buffer.create(16)
					local got_g = ncall("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", tp.x, tp.y, tp.z + 4.0, bz, bn) == true
					if got_g then
						local gz = buffer.readf32(bz, 0)
						if gz > -50.0 and gz < 500.0 and math.abs(gz - tp.z) < 12.0 then
							out_z = gz + 0.35
						end
					end
				end
				ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, tp.x, tp.y, out_z, false, false, false, 0.0)
				if tp.h ~= nil then ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, tp.h) end
				ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, false)
			end
			pending_tp_job = nil
			local nx, ny, nz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
			reply(tp.req_id, { ok = true, x = nx or tp.x, y = ny or tp.y, z = nz or out_z })
		end
	end

	if pending_veh_job ~= nil then
		local j = pending_veh_job
		j.t += step
		if j.req_handle == nil then
			if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", j.model) == true then
				local req = ncall("VISE::_CREATE_VEHICLE_TRACKED", "u64,v3,f32->u32", j.model, j.x, j.y, j.z + 0.35, j.h)
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.model)
				if type(req) == "number" and req ~= 0 then
					j.req_handle = req
				else
					pending_veh_job = nil
					reply(j.req_id, { ok = false, error = "create_vehicle_tracked_failed" })
				end
			elseif j.t >= 4.0 then
				pending_veh_job = nil
				reply(j.req_id, { ok = false, error = "vehicle_model_timeout" })
			end
		else
			local ok_r, res_code, veh = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", j.req_handle)
			if ok_r and res_code == 2 and exists(veh) then
				ncall("VISE::_CREATE_RELEASE", "u32->b", j.req_handle)
				pending_veh_job = nil
				table.insert(lab_vehicles, veh :: string)
				ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", veh, true, true)
				ncall("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", veh, true, 0, true)
				if j.seat_player then
					local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
					if exists(ped) then
						ncall("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", ped, veh, -1)
					end
				end
				local seats = ncall("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS", "h->i32", veh) or 0
				reply(j.req_id, { ok = true, seated = j.seat_player, max_passengers = seats })
			elseif j.t >= 4.5 then
				ncall("VISE::_CREATE_RELEASE", "u32->", j.req_handle)
				pending_veh_job = nil
				reply(j.req_id, { ok = false, error = "vehicle_spawn_timeout" })
			end
		end
	end

	if pending_prop_job ~= nil then
		local j = pending_prop_job
		j.t += step
		if j.req_handle == nil then
			if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", j.model) == true then
				local req = ncall("VISE::_CREATE_OBJECT_TRACKED", "u64,v3,b->u32", j.model, j.x, j.y, j.z, false)
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.model)
				if type(req) == "number" and req ~= 0 then
					j.req_handle = req
				else
					pending_prop_job = nil
					reply(j.req_id, { ok = false, error = "create_object_tracked_failed" })
				end
			elseif j.t >= 4.0 then
				pending_prop_job = nil
				reply(j.req_id, { ok = false, error = "prop_model_timeout" })
			end
		else
			local ok_r, res_code, obj = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", j.req_handle)
			if ok_r and res_code == 2 and exists(obj) then
				ncall("VISE::_CREATE_RELEASE", "u32->b", j.req_handle)
				pending_prop_job = nil
				table.insert(lab_props, obj :: string)
				ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", obj, true)
				ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", obj, j.x, j.y, j.z, false, false, false, 0.0)
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", obj, j.h)
				reply(j.req_id, { ok = true, model = j.model, x = j.x, y = j.y, z = j.z })
			elseif j.t >= 4.5 then
				ncall("VISE::_CREATE_RELEASE", "u32->", j.req_handle)
				pending_prop_job = nil
				reply(j.req_id, { ok = false, error = "prop_spawn_timeout" })
			end
		end
	end
end)

vise.on_unload(function(_why: string)
	pcall(cleanup_all)
end)

vise.log("[ViceFix LabAgent] Ready — listening for vicefix:lab_action RPCs")
