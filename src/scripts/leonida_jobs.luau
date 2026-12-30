--!strict
-- Leonida Interactive Jobs & Careers Engine (`scripts/leonida_jobs.luau`)
--
-- 10 Deep, Physical, In-World Professions — ZERO Invented HUD Overlays!
--   1. Vice City Taxi Driver       2. RydeMe Rideshare (In-Game Uber + Premier + Surge!)
--   3. Food Delivery Courier       4. Store Cashier & Clerk (+ Dynamic Shoplifters!)
--   5. Hospital Doctor (ER Triage) 6. EMS Ambulance First Responder (911 + Field CPR!)
--   7. VCPD Police Officer         8. Tow & Roadside Recovery (Buddy's Auto Scrap!)
--   9. Armored Vault Cash Courier 10. Ocean Beach Lifeguard & VIP Bay Charter
--
-- 100% Native GTA VI Interaction:
--   * Clock in via `LT`/`RMB` Focus on living `NpcDirector` dispatchers at verified Rockstar landmarks,
--     OR press `[J]` / `LB + D-Pad Up` to open the native `GameUI.menu` Leonida Dispatch & RydeMe hub!
--   * Async `VISE::_CREATE_PED_TRACKED` / `VISE::_CREATE_VEHICLE_TRACKED` spawning (zero frame hitches!).

local JobsCat = require("leonida_jobs_catalog")
local UI = require("ui_kit")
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
local LUCIA_HASH = "0x0D55AC9A19F4487A" -- vise-validate: model-hash

local KEY_J = 0x4A
local INPUT_COVER = 0xD8F73058 -- LB / L1
local INPUT_DPAD_UP = 0x05CA7C52
local STORAGE_KEY = "leonida_jobs_v1"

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

local function local_ground_z(x: number, y: number, ref_z: number): number
	local oz, on = buffer.create(16), buffer.create(16)
	for _, dz in ipairs({ 2.5, 6.0, 1.0 }) do
		if ncall("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", x, y, ref_z + dz, oz, on) == true then
			local z = buffer.readf32(oz, 0)
			if z == z and math.abs(z - ref_z) <= 12.0 then return z end
		end
	end
	return ref_z
end

local function entity_model_str(h: string?): string
	if not exists(h) then return "" end
	return string.upper(tostring(ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", h) or ""))
end

local function who_is_player(): string
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if entity_model_str(ped) == string.upper(LUCIA_HASH) then return "lucia" end
	return "jason"
end

local function play_snd(name: string)
	if UI.hooks and UI.hooks.sound then pcall(UI.hooks.sound, string.lower(name)) end
end

local function notice(title: string, body: string)
	if ok_gui and type(GameUI) == "table" and type(GameUI.notice) == "function" then
		pcall(GameUI.notice, "tip", title, body, { seconds = 5 })
	end
end

local function send_sms(sender: string, msg: string)
	if ok_gui and type(GameUI) == "table" and type(GameUI.phone) == "table" and type(GameUI.phone.send_message) == "function" then
		pcall(GameUI.phone.send_message, sender, msg)
	end
	notice(sender, msg)
end

local function credit_pay(amount: number, reason: string)
	if amount <= 0 then return end
	local ok_b = pcall(vise.native.call, "VISE::_ADD_CASH", "u32,i64->i64", BUCKME, math.floor(amount))
	if not ok_b then
		pcall(vise.native.call, "VISE::_ADD_CASH", "u32,i64->i64", WALLET, math.floor(amount))
	end
	play_snd("select")
	notice("BuckMe Direct Deposit", string.format("+$%d — %s", math.floor(amount), reason))
end

local function set_gps(x: number, y: number, _z: number)
	ncall("HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32->", x, y)
end

local function delete_entity_safe(h: string?)
	if not exists(h) then return end
	local e = h :: string
	ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", e, true, true)
	ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", e, false)
	ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", e, 0.0, 0.0, -420.0, false, false, false, 0)
	ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", e)
end

-- ============================================================================
-- Non-Blocking Async VISE Ped & Vehicle Spawn Queue (100% safe on 1.0.2.1!)
-- ============================================================================
type SpawnJob = {
	kind: string, -- "ped" | "veh"
	model: string,
	x: number, y: number, z: number, h: number,
	t: number,
	req: number?,
	on_ready: (string) -> (),
}

local spawn_queue: { SpawnJob } = {}

local function queue_spawn(kind: string, model: string, x: number, y: number, z: number, h: number, on_ready: (string) -> ())
	ncall("STREAMING::REQUEST_MODEL", "u64,b->", model, false)
	table.insert(spawn_queue, {
		kind = kind, model = model, x = x, y = y, z = z, h = h, t = 0.0, req = nil, on_ready = on_ready,
	})
end

local function tick_spawn_queue(dt: number)
	local i = 1
	while i <= #spawn_queue do
		local j = spawn_queue[i]
		j.t += dt
		local remove_it = false
		if j.req == nil then
			if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", j.model) == true then
				local gz = if j.kind == "veh" and j.z < 1.0 then j.z else local_ground_z(j.x, j.y, j.z)
				local r: any = nil
				if j.kind == "ped" then
					r = ncall("VISE::_CREATE_PED_TRACKED", "u64,v3,f32->u32", j.model, j.x, j.y, gz, j.h)
				else
					r = ncall("VISE::_CREATE_VEHICLE_TRACKED", "u64,v3,f32->u32", j.model, j.x, j.y, gz + 0.35, j.h)
				end
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.model)
				if type(r) == "number" and r ~= 0 then
					j.req = r
				else
					remove_it = true
				end
			elseif j.t >= 4.0 then
				remove_it = true
			end
		else
			local ok_r, res_code, ent = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", j.req)
			if ok_r and res_code == 2 and exists(ent) then
				ncall("VISE::_CREATE_RELEASE", "u32->b", j.req)
				ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ent, true, true)
				if j.kind == "veh" then
					ncall("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", ent, true, 0, true)
				end
				pcall(j.on_ready, ent :: string)
				remove_it = true
			elseif j.t >= 5.0 then
				ncall("VISE::_CREATE_RELEASE", "u32->b", j.req)
				remove_it = true
			end
		end
		if remove_it then
			table.remove(spawn_queue, i)
		else
			i += 1
		end
	end
end

-- ============================================================================
-- Persistent Per-Protagonist Career State (`vise.storage`)
-- ============================================================================
type CareerStats = {
	xp: { [string]: number },
	completed: { [string]: number },
	earned: { [string]: number },
	rydeme_rating: number,
	rydeme_trips: number,
}

type SaveData = { jason: CareerStats, lucia: CareerStats }

local function fresh_career(): CareerStats
	return { xp = {}, completed = {}, earned = {}, rydeme_rating = 4.75, rydeme_trips = 0 }
end

local state: SaveData = { jason = fresh_career(), lucia = fresh_career() }

local function save_state()
	pcall(vise.storage.set, STORAGE_KEY, state)
end

do
	local ok, data = pcall(vise.storage.get, STORAGE_KEY)
	if ok and type(data) == "table" then
		if type(data.jason) == "table" then state.jason = data.jason end
		if type(data.lucia) == "table" then state.lucia = data.lucia end
	end
end

local function cur_career(): CareerStats
	return if who_is_player() == "lucia" then state.lucia else state.jason
end

local function award_job(job_id: string, base: number, bonus: number, label: string): number
	local job = JobsCat.get_job(job_id)
	local c = cur_career()
	local xp = c.xp[job_id] or 0
	local mult = 1.0
	if job ~= nil then
		local _, m = JobsCat.get_rank(job, xp)
		mult = m
		c.xp[job_id] = xp + job.xp_per_task
	end
	local total = math.floor((base + bonus) * mult)
	c.completed[job_id] = (c.completed[job_id] or 0) + 1
	c.earned[job_id] = (c.earned[job_id] or 0) + total
	save_state()
	credit_pay(total, label)
	return total
end

-- ============================================================================
-- Active Shift State & Workplace Hub Director (`NpcDirector`)
-- ============================================================================
local npc_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })
local hub_spawned: { [string]: boolean } = {}
local hub_handles: { [string]: string } = {}
local hub_vehs: { [string]: string? } = {}
local hub_veh_pending: { [string]: boolean } = {}
local hub_by_id: { [string]: JobsCat.JobHub } = {}

type ActiveShift = {
	job_id: string,
	hub_id: string?,
	phase: string,
	timer: number,
	cooldown: number,
	pickup: JobsCat.DropPoint?,
	dropoff: JobsCat.DropPoint?,
	target_ped: string?,
	target_veh: string?,
	spawning_target: boolean,
	extra_peds: { string },
	work_veh: string?,
	focus_id: string?,
	rider_name: string?,
	order_item: string?,
	med_case: JobsCat.MedicalCase?,
	med_examined: boolean,
	med_mistakes: number,
	is_shoplifter: boolean,
	shoplifter_active: boolean,
	police_call_type: string?,
	armored_stop_idx: number,
	charter_idx: number,
	lifeguard_mode: string?,
	damage_penalties: number,
	last_veh_health: number,
	surge_mult: number,
	is_premier: boolean,
	tasks_done_shift: number,
	shift_earned: number,
}

local active: ActiveShift? = nil
local menu_active = false
local j_held = false
local chord_held = false
local hub_scan_accum = 0.0

local function cleanup_task_entities(sh: ActiveShift)
	if sh.focus_id ~= nil then
		Focus.unregister(sh.focus_id)
		sh.focus_id = nil
	end
	delete_entity_safe(sh.target_ped); sh.target_ped = nil
	delete_entity_safe(sh.target_veh); sh.target_veh = nil
	sh.spawning_target = false
	for _, ep in ipairs(sh.extra_peds) do delete_entity_safe(ep) end
	table.clear(sh.extra_peds)
end

local function end_shift(silent: boolean?)
	local sh = active
	if sh == nil then return end
	cleanup_task_entities(sh)
	if sh.job_id == "police" then
		local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
		if exists(ped) then ncall("PLAYER::SET_POLICE_IGNORE_PLAYER", "h,b->", ped, false) end
	end
	local job = JobsCat.get_job(sh.job_id)
	local earned = sh.shift_earned
	local done = sh.tasks_done_shift
	active = nil
	if not silent then
		play_snd("back")
		notice(
			if job then job.short_title .. " Shift Ended" else "Shift Ended",
			string.format("Completed %d task(s) — Earned $%d this shift.", done, earned)
		)
	end
end

local function pick_far_point(px: number, py: number, min_d: number, max_d: number): JobsCat.DropPoint
	local cands: { JobsCat.DropPoint } = {}
	for _, pt in ipairs(JobsCat.CITY_POINTS) do
		local d = dist2d(px, py, pt.x, pt.y)
		if d >= min_d and d <= max_d then table.insert(cands, pt) end
	end
	if #cands == 0 then return JobsCat.CITY_POINTS[math.random(1, #JobsCat.CITY_POINTS)] end
	return cands[math.random(1, #cands)]
end

local function random_civ_model(): string
	return JobsCat.CIV_POOL[math.random(1, #JobsCat.CIV_POOL)]
end

local function is_surge_active(): boolean
	local night = ncall("CLOCK::_IS_NIGHT_TIME", "->b") == true
	local rain = ncall("MISC::GET_RAIN_LEVEL", "->f32")
	return night or (type(rain) == "number" and rain > 0.25)
end

local function get_player_veh(): string?
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return nil end
	local v = ncall("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
	return if exists(v) then (v :: string) else nil
end

-- ============================================================================
-- Task Generators for All 10 Professions
-- ============================================================================
local function start_taxi_or_rydeme_fare(sh: ActiveShift)
	cleanup_task_entities(sh)
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, false)
	if not (px and py and pz) then return end

	local pu = pick_far_point(px, py, 160.0, 1400.0)
	local dr = pick_far_point(pu.x, pu.y, 420.0, 2600.0)
	sh.pickup = pu
	sh.dropoff = dr
	sh.rider_name = JobsCat.RIDER_NAMES[math.random(1, #JobsCat.RIDER_NAMES)]
	sh.phase = "pickup"
	sh.damage_penalties = 0
	sh.timer = 0.0
	sh.surge_mult = if sh.job_id == "rydeme" and is_surge_active() then 1.50 else 1.00

	local v = get_player_veh()
	if v ~= nil then
		local h = ncall("VEHICLE::GET_VEHICLE_BODY_HEALTH", "h->f32", v)
		sh.last_veh_health = if type(h) == "number" then h else 1000.0
		local m = entity_model_str(v)
		sh.is_premier = (sh.job_id == "rydeme" and (m == string.upper(JobsCat.MODELS.VEH_RYDEME) or m == string.upper(JobsCat.MODELS.VEH_CIV_SPORT)))
	end

	set_gps(pu.x, pu.y, pu.z)
	if sh.job_id == "rydeme" then
		local tier = if sh.is_premier then "RydeMe PREMIER" else "RydeMe"
		local surge_txt = if sh.surge_mult > 1.0 then " [1.5x SURGE!]" else ""
		send_sms(tier, string.format("%s requested pickup at %s -> %s%s", sh.rider_name or "Rider", pu.name, dr.name, surge_txt))
	else
		send_sms("Vice City Cab Dispatch", string.format("Fare waiting at %s heading to %s.", pu.name, dr.name))
	end
end

local function start_food_order(sh: ActiveShift)
	cleanup_task_entities(sh)
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, false)
	if not (px and py and pz) then return end

	local ord = JobsCat.FOOD_ORDERS[math.random(1, #JobsCat.FOOD_ORDERS)]
	local dr = pick_far_point(px, py, 280.0, 1500.0)
	sh.order_item = ord.item
	sh.dropoff = dr
	sh.rider_name = JobsCat.RIDER_NAMES[math.random(1, #JobsCat.RIDER_NAMES)]
	sh.phase = "transit"
	sh.timer = 150.0
	set_gps(dr.x, dr.y, dr.z)
	send_sms("Leonida Express", string.format("Hot bag ready: %s for %s at %s. Beat the freshness timer!", ord.item, sh.rider_name or "Customer", dr.name))
end

local function start_cashier_customer(sh: ActiveShift)
	cleanup_task_entities(sh)
	local d = if sh.hub_id then hub_by_id[sh.hub_id] else nil
	if d == nil then return end
	local basket = JobsCat.CASHIER_BASKETS[math.random(1, #JobsCat.CASHIER_BASKETS)]
	sh.order_item = basket.item
	sh.is_shoplifter = (math.random(1, 100) <= 22)
	sh.shoplifter_active = false
	sh.phase = "counter"
	sh.spawning_target = true

	local cx = d.x + math.sin(-d.h) * 4.2
	local cy = d.y + math.cos(-d.h) * 4.2
	queue_spawn("ped", random_civ_model(), cx, cy, d.z, d.h + 3.14, function(cust: string)
		if active ~= sh then delete_entity_safe(cust); return end
		sh.spawning_target = false
		sh.target_ped = cust
		ncall("TASK::TASK_FOLLOW_NAV_MESH_TO_COORD", "h,v3,f32,i32,f32,i32,f32->",
			cust, d.x + math.sin(-d.h) * 1.4, d.y + math.cos(-d.h) * 1.4, d.z, 1.0, 10000, 0.35, 0, d.h + 3.14)
		local fid = "job_cashier_cust"
		sh.focus_id = fid
		Focus.register({
			id = fid, entity = cust,
			name = if sh.is_shoplifter then "Nervous Shopper" else "Store Customer",
			role = basket.item, max_dist = 5.0,
			actions = function()
				if sh.shoplifter_active then
					return {
						{
							label = "Confront & Recover Merchandise",
							on_press = function()
								if active ~= sh then return end
								Talk.speak(cust, "Shoplifter", "street_auto", "bye", "Alright, alright! Take the stuff, don't call VCPD!", 3400)
								local pay = award_job("cashier", 175, 350, "Recovered stolen goods — Hero Bonus!")
								sh.tasks_done_shift += 1; sh.shift_earned += pay
								cleanup_task_entities(sh); sh.phase = "waiting"; sh.cooldown = 3.5
							end,
						},
					}
				end
				return {
					{
						label = string.format("Ring Up %s ($%d)", basket.item, basket.total),
						on_press = function()
							if active ~= sh then return end
							if sh.is_shoplifter then
								sh.shoplifter_active = true
								Talk.speak(cust, "Shoplifter", "street_auto", "greet", "Forget paying — catch me if you can!", 3200)
								ncall("TASK::TASK_FLEE_COORD", "h,v3,f32,i32,b,b->", cust, d.x, d.y, d.z, 90.0, 25000, false, false)
								notice("Shoplifter!", "Chase down the thief and Focus with LT to recover the merchandise!")
								return
							end
							play_snd("select")
							Talk.speak(cust, "Customer", "hotel", "bye", "Appreciate it! Keep the change, have a good shift.", 3200)
							local pay = award_job("cashier", 175, math.random(25, 90), "Cashier checkout + tip")
							sh.tasks_done_shift += 1; sh.shift_earned += pay
							cleanup_task_entities(sh); sh.phase = "waiting"; sh.cooldown = 3.2
						end,
					},
				}
			end,
		})
	end)
end

local function start_doctor_patient(sh: ActiveShift)
	cleanup_task_entities(sh)
	local d = if sh.hub_id then hub_by_id[sh.hub_id] else nil
	if d == nil then return end
	local mc = JobsCat.MEDICAL_CASES[math.random(1, #JobsCat.MEDICAL_CASES)]
	sh.med_case = mc
	sh.med_examined = false
	sh.med_mistakes = 0
	sh.phase = "triage"
	sh.spawning_target = true

	queue_spawn("ped", random_civ_model(), d.x + 3.2, d.y - 2.4, d.z, d.h + 1.5, function(pat: string)
		if active ~= sh then delete_entity_safe(pat); return end
		sh.spawning_target = false
		sh.target_ped = pat
		ncall("TASK::TASK_STAND_STILL", "h,i32->", pat, -1)
		local fid = "job_doctor_patient"
		sh.focus_id = fid
		Focus.register({
			id = fid, entity = pat, name = "ER Triage Patient", role = "Needs Clinical Triage", max_dist = 5.5,
			actions = function()
				if not sh.med_examined then
					return {
						{
							label = "Examine Patient & Check Vitals",
							on_press = function()
								if active ~= sh or sh.med_case == nil then return end
								sh.med_examined = true
								play_snd("select")
								Talk.speak(pat, "Patient", "hotel", "greet", sh.med_case.symptom, 4200)
								notice("ER Vitals & Symptoms", sh.med_case.symptom .. " Focus again to administer treatment!")
							end,
						},
					}
				end
				local acts: { Focus.FocusAction } = {}
				if sh.med_case ~= nil then
					for _, opt in ipairs(sh.med_case.options) do
						local treat = opt
						table.insert(acts, {
							label = treat,
							on_press = function()
								if active ~= sh or sh.med_case == nil then return end
								if treat == sh.med_case.correct_treatment then
									Talk.speak(pat, "Patient", "hotel", "bye", "Thank you, Doctor! I already feel way better.", 3400)
									local bonus = if sh.med_mistakes == 0 then 280 else 60
									local pay = award_job("doctor", sh.med_case.pay, bonus, "Treated " .. sh.med_case.diagnosis)
									sh.tasks_done_shift += 1; sh.shift_earned += pay
									cleanup_task_entities(sh); sh.phase = "waiting"; sh.cooldown = 4.0
								else
									sh.med_mistakes += 1
									play_snd("back")
									notice("Wrong Treatment", "That didn't address " .. sh.med_case.diagnosis .. ". Try another clinical option!")
								end
							end,
						})
					end
				end
				return acts
			end,
		})
	end)
	send_sms("Vice City General Triage", "New ER patient waiting in triage bay. Focus with LT to examine vitals.")
end

local function start_ems_callout(sh: ActiveShift)
	cleanup_task_entities(sh)
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, false)
	if not (px and py and pz) then return end
	local pt = pick_far_point(px, py, 260.0, 1450.0)
	sh.pickup = pt
	sh.dropoff = { name = "Vice City General ER", area = "Suburbs North", x = -1100.0, y = 922.0, z = 6.03, h = 0.0 }
	sh.phase = "pickup"
	set_gps(pt.x, pt.y, pt.z)
	send_sms("911 EMS Dispatch", string.format("Medical emergency at %s! Activate sirens, stabilize patient on scene, and transport to ER.", pt.name))
end

local function start_police_callout(sh: ActiveShift)
	cleanup_task_entities(sh)
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, false)
	if not (px and py and pz) then return end
	local pt = pick_far_point(px, py, 250.0, 1450.0)
	local types = { "stop", "robbery", "brawl", "pursuit" }
	sh.police_call_type = types[math.random(1, #types)]
	sh.pickup = pt
	sh.dropoff = { name = "VCPD Downtown Booking", area = "Downtown South", x = -1267.5, y = -1415.0, z = 2.65, h = 1.57 }
	sh.phase = "pickup"
	set_gps(pt.x, pt.y, pt.z)
	local desc_map: { [string]: string } = {
		stop    = "10-11 Reckless driver flagged near " .. pt.name .. ". Pull over and issue citation or arrest.",
		robbery = "10-31 Armed robbery in progress at " .. pt.name .. "! Proceed Code 3.",
		brawl   = "10-16 Violent street brawl at " .. pt.name .. ". Detain suspect.",
		pursuit = "10-80 Stolen car fleeing near " .. pt.name .. "! Intercept suspect vehicle.",
	}
	send_sms("VCPD Central Dispatch", desc_map[sh.police_call_type or "stop"] or "Respond Code 3.")
end

local function start_tow_callout(sh: ActiveShift)
	cleanup_task_entities(sh)
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, false)
	if not (px and py and pz) then return end
	local pt = pick_far_point(px, py, 250.0, 1800.0)
	sh.pickup = pt
	sh.dropoff = { name = "Buddy's Impound Yard", area = "Balsero", x = -2502.4, y = 510.6, z = 2.40, h = 0.0 }
	sh.phase = "pickup"
	set_gps(pt.x, pt.y, pt.z)
	send_sms("Buddy's Tow Dispatch", string.format("Stranded/scofflaw vehicle at %s. Hook it up and haul to Buddy's Yard!", pt.name))
end

local function start_armored_stop(sh: ActiveShift)
	cleanup_task_entities(sh)
	local stop = JobsCat.ARMORED_STOPS[sh.armored_stop_idx]
	if stop == nil then sh.armored_stop_idx = 1; stop = JobsCat.ARMORED_STOPS[1] end
	sh.pickup = stop
	sh.phase = "pickup"
	set_gps(stop.x, stop.y, stop.z)
	send_sms("Vice Vault Dispatch", string.format("Stop %d/%d: Drive Stockade to %s for sealed cash transfer.", sh.armored_stop_idx, #JobsCat.ARMORED_STOPS, stop.name))
end

local function start_lifeguard_task(sh: ActiveShift)
	cleanup_task_entities(sh)
	local mode = if math.random(1, 100) <= 60 then "rescue" else "charter"
	sh.lifeguard_mode = mode
	if mode == "rescue" then
		local pt = JobsCat.OCEAN_RESCUE_POINTS[math.random(1, #JobsCat.OCEAN_RESCUE_POINTS)]
		sh.pickup = pt
		sh.dropoff = { name = "Ocean Beach Watch Sand", area = "Ocean Beach", x = 2052.0, y = 440.0, z = 2.4, h = 0.0 }
		sh.phase = "pickup"
		set_gps(pt.x, pt.y, pt.z)
		send_sms("Ocean Beach Watch", string.format("SWIMMER IN DISTRESS at %s! Take the rescue SeaShark or swim out!", pt.name))
	else
		sh.charter_idx = 1
		local wp = JobsCat.CHARTER_WAYPOINTS[1]
		sh.pickup = wp
		sh.phase = "charter"
		set_gps(wp.x, wp.y, wp.z)
		send_sms("Vice Bay Charters", string.format("VIP Charter aboard! Pilot watercraft through %d Vice Bay buoys starting at %s.", #JobsCat.CHARTER_WAYPOINTS, wp.name))
	end
end

local function dispatch_next_task(sh: ActiveShift)
	if sh.job_id == "taxi" or sh.job_id == "rydeme" then start_taxi_or_rydeme_fare(sh)
	elseif sh.job_id == "food_delivery" then start_food_order(sh)
	elseif sh.job_id == "cashier" then start_cashier_customer(sh)
	elseif sh.job_id == "doctor" then start_doctor_patient(sh)
	elseif sh.job_id == "ambulance" then start_ems_callout(sh)
	elseif sh.job_id == "police" then start_police_callout(sh)
	elseif sh.job_id == "tow" then start_tow_callout(sh)
	elseif sh.job_id == "armored_courier" then start_armored_stop(sh)
	elseif sh.job_id == "lifeguard" then start_lifeguard_task(sh) end
end

local function start_job(job_id: string, hub_id: string?)
	if active ~= nil then end_shift(true) end
	local job = JobsCat.get_job(job_id)
	if job == nil then return end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end

	local work_veh: string? = nil
	if hub_id ~= nil and exists(hub_vehs[hub_id]) then
		work_veh = hub_vehs[hub_id]
	elseif job_id == "rydeme" or job_id == "taxi" then
		work_veh = get_player_veh()
	end

	if job_id == "police" then
		ncall("PLAYER::SET_POLICE_IGNORE_PLAYER", "h,b->", ped, true)
		ncall("PLAYER::CLEAR_PLAYER_WANTED_LEVEL", "i32->", 0)
	end

	active = {
		job_id = job_id, hub_id = hub_id, phase = "waiting", timer = 0.0, cooldown = 1.6,
		pickup = nil, dropoff = nil, target_ped = nil, target_veh = nil, spawning_target = false,
		extra_peds = {}, work_veh = work_veh, focus_id = nil, rider_name = nil, order_item = nil,
		med_case = nil, med_examined = false, med_mistakes = 0, is_shoplifter = false,
		shoplifter_active = false, police_call_type = nil, armored_stop_idx = 1, charter_idx = 1,
		lifeguard_mode = nil, damage_penalties = 0, last_veh_health = 1000.0, surge_mult = 1.0,
		is_premier = false, tasks_done_shift = 0, shift_earned = 0,
	}

	play_snd("select")
	local c = cur_career()
	local r_title = JobsCat.get_rank(job, c.xp[job_id] or 0)
	notice(job.title, "Clocked in as " .. r_title .. "! First dispatch incoming...")
	if not Discovery.has_seen("leonida_jobs_first") then
		Discovery.trigger({
			id = "leonida_jobs_first",
			kicker = "FIRST DISCOVERY  ·  LEONIDA CAREERS",
			title = "10 INTERACTIVE PROFESSIONS",
			body = "Clock in via LT Focus at workplace supervisors across Leonida — or press [J] / LB+Up anytime to go Online on RydeMe or set GPS to Taxi, Food Delivery, Cashier, Hospital Doctor, EMS Ambulance, VCPD, Tow, Armored Courier, and Lifeguard hubs.",
			footer = "RANK UP FOR HIGHER PAY MULTIPLIERS",
		})
	end
end

-- ============================================================================
-- Native `GameUI.menu` Dispatch & RydeMe Hub (`[J]` or `LB + D-Pad Up`)
-- ============================================================================
local function open_dispatch_menu()
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	if menu_active or G.is_other_ui_active("jobs_dispatch") then return end
	if not G.ui_acquire("jobs_dispatch", "menu") then return end

	local c = cur_career()
	local choices: { string } = {}
	local actions: { () -> () } = {}

	if active ~= nil then
		local cur_j = JobsCat.get_job(active.job_id)
		table.insert(choices, string.format("Clock Out: %s  (%d done · $%d)", if cur_j then cur_j.short_title else active.job_id, active.tasks_done_shift, active.shift_earned))
		table.insert(actions, function() end_shift(false) end)
		table.insert(choices, "Request Fresh Dispatch Call")
		table.insert(actions, function()
			if active ~= nil then cleanup_task_entities(active); active.phase = "waiting"; active.cooldown = 1.0 end
		end)
	end

	table.insert(choices, string.format("Go Online Now: RydeMe Driver (%.2f★)", c.rydeme_rating))
	table.insert(actions, function() start_job("rydeme", "hub_rydeme_ob") end)

	for _, job in ipairs(JobsCat.JOBS) do
		local xp = c.xp[job.id] or 0
		local done = c.completed[job.id] or 0
		local r_title, mult = JobsCat.get_rank(job, xp)
		local hub_match: JobsCat.JobHub? = nil
		for _, h in ipairs(JobsCat.HUBS) do
			if h.job_id == job.id then hub_match = h; break end
		end
		table.insert(choices, string.format("%s — %s (%.2fx · %d done) [GPS]", job.short_title, r_title, mult, done))
		table.insert(actions, function()
			if hub_match ~= nil then
				set_gps(hub_match.x, hub_match.y, hub_match.z)
				notice("GPS Set — " .. hub_match.name, "Head to " .. hub_match.npc_name .. " (" .. hub_match.area .. ") and Focus with LT to clock in.")
			end
		end)
	end

	menu_active = true
	local ok_m = pcall(GameUI.menu, "LEONIDA DISPATCH & CAREERS", choices, function(idx: number?)
		menu_active = false
		G.ui_release("jobs_dispatch")
		if type(idx) == "number" and idx >= 1 and idx <= #actions then
			actions[idx]()
		end
	end)
	if not ok_m then
		menu_active = false
		G.ui_release("jobs_dispatch")
	end
end

-- ============================================================================
-- Register All 11 Workplace Hub Supervisors via `NpcDirector` + LT Focus
-- ============================================================================
for _, hdef in ipairs(JobsCat.HUBS) do
	hub_by_id[hdef.id] = hdef
end

local function register_hub_focus(hd: JobsCat.JobHub, p: string)
	local fid = "job_hub_" .. hd.id
	Focus.register({
		id = fid, entity = p, name = hd.npc_name, role = hd.npc_role .. " • " .. hd.name, max_dist = 6.5,
		actions = function()
			local is_here = active ~= nil and active.job_id == hd.job_id
			local job = JobsCat.get_job(hd.job_id)
			local jtitle = if job then job.short_title else hd.job_id
			if is_here then
				return {
					{
						label = "Clock Out (" .. jtitle .. ")",
						on_press = function()
							Talk.speak(p, hd.npc_name, "hotel", "bye", "Solid shift out there. Your BuckMe pay is cleared — see you next shift.", 3400)
							end_shift(false)
						end,
					},
					{
						label = "Request Fresh Dispatch",
						on_press = function()
							if active ~= nil then
								cleanup_task_entities(active); active.phase = "waiting"; active.cooldown = 1.0
								Talk.speak(p, hd.npc_name, "hotel", "greet", "Copy that, routing a fresh dispatch to your phone right now.", 3200)
							end
						end,
					},
				}
			end
			return {
				{
					label = "Start Shift: " .. jtitle,
					on_press = function()
						Talk.speak(p, hd.npc_name, "hotel", "greet", "Good to see you — keys are ready, keep your phone open for live dispatches.", 3600)
						start_job(hd.job_id, hd.id)
					end,
				},
				{
					label = "Open Leonida Dispatch Directory",
					on_press = function() open_dispatch_menu() end,
				},
			}
		end,
	})
end

local function tick_hubs_and_vehicles(px: number, py: number)
	local pveh = get_player_veh()
	for _, hdef in ipairs(JobsCat.HUBS) do
		local hd = hdef
		local d = dist2d(px, py, hd.x, hd.y)
		if d < 62.0 and not hub_spawned[hd.id] then
			hub_spawned[hd.id] = true
			local gz = local_ground_z(hd.x, hd.y, hd.z)
			npc_cast:spawn_async({
				model = hd.npc_model, x = hd.x, y = hd.y, z = gz,
				heading = hd.h, snap_ground = false, invincible = true,
				block_non_temp_events = true, mission_entity = true, behavior = "none", tag = hd.id,
			}, function(np, _err)
				if np ~= nil and exists(np) then
					hub_handles[hd.id] = np
					Talk.setup_living_npc(np, Talk.SCENARIOS.CLIPBOARD, hd.h)
					register_hub_focus(hd, np)
				else
					hub_spawned[hd.id] = false
				end
			end)
		elseif d < 58.0 and hub_handles[hd.id] ~= nil and exists(hub_handles[hd.id]) then
			local gz = local_ground_z(hd.x, hd.y, hd.z)
			Talk.maintain_living_npc(hub_handles[hd.id], hd.x, hd.y, gz, hd.h, Talk.SCENARIOS.CLIPBOARD)
		end

		if hd.veh_model ~= nil and hd.veh_x ~= nil and hd.veh_y ~= nil and hd.veh_z ~= nil then
			local dv = dist2d(px, py, hd.veh_x, hd.veh_y)
			if dv <= 75.0 and dv > 4.5 and not exists(hub_vehs[hd.id]) and not hub_veh_pending[hd.id] then
				hub_veh_pending[hd.id] = true
				local hid = hd.id
				queue_spawn("veh", hd.veh_model, hd.veh_x, hd.veh_y, hd.veh_z, hd.veh_h or 0.0, function(v: string)
					hub_veh_pending[hid] = false
					hub_vehs[hid] = v
				end)
			elseif dv > 155.0 and exists(hub_vehs[hd.id]) and hub_vehs[hd.id] ~= pveh then
				delete_entity_safe(hub_vehs[hd.id])
				hub_vehs[hd.id] = nil
			end
		end
	end
end

-- ============================================================================
-- Active Shift State Machine
-- ============================================================================
local function tick_active_shift(dt: number, ped: string, px: number, py: number, pz: number)
	local sh = active
	if sh == nil then return end

	if sh.phase == "waiting" then
		sh.cooldown -= dt
		if sh.cooldown <= 0.0 then dispatch_next_task(sh) end
		return
	end

	-- 1 & 2. TAXI & RYDEME
	if sh.job_id == "taxi" or sh.job_id == "rydeme" then
		local v = get_player_veh()
		if sh.phase == "pickup" and sh.pickup ~= nil then
			local d = dist2d(px, py, sh.pickup.x, sh.pickup.y)
			if d < 55.0 and sh.target_ped == nil and not sh.spawning_target then
				sh.spawning_target = true
				queue_spawn("ped", random_civ_model(), sh.pickup.x, sh.pickup.y, sh.pickup.z, sh.pickup.h, function(rp: string)
					if active ~= sh then delete_entity_safe(rp); return end
					sh.spawning_target = false; sh.target_ped = rp
					ncall("TASK::TASK_STAND_STILL", "h,i32->", rp, -1)
				end)
			end
			if d < 12.0 and v ~= nil and exists(sh.target_ped) then
				local spd = ncall("ENTITY::GET_ENTITY_SPEED", "h->f32", v) or 0.0
				if spd < 3.5 then
					local seat = if ncall("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", v, 2) == true then 2 elseif ncall("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", v, 1) == true then 1 else 0
					ncall("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32,i32->", sh.target_ped, v, 8000, seat, 1.5, 1, 0)
					sh.phase = "boarding"; sh.timer = 0.0
					Talk.speak(sh.target_ped :: string, sh.rider_name or "Passenger", "hotel", "greet", "Hey! Thanks for picking me up — heading to " .. (if sh.dropoff then sh.dropoff.name else "town") .. ".", 3200)
				end
			end
		elseif sh.phase == "boarding" and v ~= nil and exists(sh.target_ped) and sh.dropoff ~= nil then
			sh.timer += dt
			local in_v = ncall("PED::IS_PED_IN_VEHICLE", "h,h,b->b", sh.target_ped, v, false) == true
			if in_v or sh.timer > 6.5 then
				if not in_v then ncall("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", sh.target_ped, v, 2) end
				sh.phase = "transit"; sh.timer = 0.0
				set_gps(sh.dropoff.x, sh.dropoff.y, sh.dropoff.z)
				notice("Passenger Aboard", "Drive smoothly to " .. sh.dropoff.name .. " for maximum tip!")
			end
		elseif sh.phase == "transit" and sh.dropoff ~= nil then
			if v ~= nil then
				local bh = ncall("VEHICLE::GET_VEHICLE_BODY_HEALTH", "h->f32", v)
				if type(bh) == "number" and bh < sh.last_veh_health - 22.0 then
					sh.damage_penalties += 1; sh.last_veh_health = bh
					if exists(sh.target_ped) then Talk.speak(sh.target_ped :: string, sh.rider_name or "Passenger", "street_auto", "bye", "Whoa! Watch the road, man!", 2400) end
				end
			end
			if dist2d(px, py, sh.dropoff.x, sh.dropoff.y) < 14.0 and v ~= nil and ((ncall("ENTITY::GET_ENTITY_SPEED", "h->f32", v) or 0.0) < 4.0) then
				if exists(sh.target_ped) then
					ncall("TASK::TASK_LEAVE_VEHICLE", "h,h,i32->", sh.target_ped, v, 0)
					Talk.speak(sh.target_ped :: string, sh.rider_name or "Passenger", "hotel", "bye", if sh.damage_penalties == 0 then "Smoothest ride in Vice City! Five stars and a big tip." else "Made it in one piece, thanks.", 3400)
				end
				local base = if sh.job_id == "rydeme" then 290 else 240
				local prem = if sh.is_premier then 1.80 else 1.00
				local smooth = math.max(0, 180 - sh.damage_penalties * 60)
				local pay = award_job(sh.job_id, math.floor(base * sh.surge_mult * prem), smooth, (sh.rider_name or "Rider") .. " drop-off at " .. sh.dropoff.name)
				if sh.job_id == "rydeme" then
					local c = cur_career()
					c.rydeme_trips += 1
					local stars = if sh.damage_penalties == 0 then 5.0 elseif sh.damage_penalties == 1 then 4.5 else 3.8
					c.rydeme_rating = math.min(5.0, math.max(3.5, c.rydeme_rating * 0.85 + stars * 0.15))
					save_state()
				end
				sh.tasks_done_shift += 1; sh.shift_earned += pay
				cleanup_task_entities(sh); sh.phase = "waiting"; sh.cooldown = 4.5
			end
		end
		return
	end

	-- 3. FOOD DELIVERY COURIER
	if sh.job_id == "food_delivery" and sh.phase == "transit" and sh.dropoff ~= nil then
		sh.timer = math.max(0.0, sh.timer - dt)
		if dist2d(px, py, sh.dropoff.x, sh.dropoff.y) < 55.0 and sh.target_ped == nil and not sh.spawning_target then
			sh.spawning_target = true
			queue_spawn("ped", random_civ_model(), sh.dropoff.x, sh.dropoff.y, sh.dropoff.z, sh.dropoff.h, function(cp: string)
				if active ~= sh then delete_entity_safe(cp); return end
				sh.spawning_target = false; sh.target_ped = cp
				ncall("TASK::TASK_STAND_STILL", "h,i32->", cp, -1)
				local fid = "job_food_cust"
				sh.focus_id = fid
				Focus.register({
					id = fid, entity = cp, name = sh.rider_name or "Customer", role = "Order: " .. (sh.order_item or "Hot Food"), max_dist = 5.0,
					actions = function()
						return {
							{
								label = "Hand Over Hot Food Bag",
								on_press = function()
									if active ~= sh then return end
									local hot = sh.timer > 30.0
									Talk.speak(cp, sh.rider_name or "Customer", "hotel", "bye", if hot then "Still piping hot! Best courier in Leonida — solid tip!" else "Finally! Thanks anyway.", 3200)
									local pay = award_job("food_delivery", 210, if hot then math.floor(80 + sh.timer * 0.8) else 25, "Delivered " .. (sh.order_item or "order"))
									sh.tasks_done_shift += 1; sh.shift_earned += pay
									cleanup_task_entities(sh); sh.phase = "waiting"; sh.cooldown = 4.0
								end,
							},
						}
					end,
				})
			end)
		end
		return
	end

	-- 6. EMS AMBULANCE
	if sh.job_id == "ambulance" then
		if sh.phase == "pickup" and sh.pickup ~= nil then
			if dist2d(px, py, sh.pickup.x, sh.pickup.y) < 60.0 and sh.target_ped == nil and not sh.spawning_target then
				sh.spawning_target = true
				queue_spawn("ped", random_civ_model(), sh.pickup.x, sh.pickup.y, sh.pickup.z, sh.pickup.h, function(pat: string)
					if active ~= sh then delete_entity_safe(pat); return end
					sh.spawning_target = false; sh.target_ped = pat
					ncall("PED::_REQUEST_RAGDOLL_FOR_PED", "h,i32,i32,i32,b,b,b->", pat, 20000, 20000, 0, false, false, false)
					local fid = "job_ems_patient"
					sh.focus_id = fid
					Focus.register({
						id = fid, entity = pat, name = "Injured Citizen", role = "911 Medical Emergency", max_dist = 5.5,
						actions = function()
							return {
								{
									label = "Perform Field CPR & Stabilize",
									on_press = function()
										if active ~= sh or sh.dropoff == nil then return end
										ncall("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h->", pat)
										ncall("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,i32->", pat, 200, NO_ENTITY, 0)
										Talk.speak(pat, "Patient", "hotel", "bye", "Oh thank God... Please get me to Vice City General ER!", 3400)
										Focus.unregister(fid); sh.focus_id = nil
										local v = sh.work_veh or get_player_veh()
										if exists(v) then ncall("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32,i32->", pat, v, 10000, 2, 1.5, 1, 0) end
										sh.phase = "transit"
										set_gps(sh.dropoff.x, sh.dropoff.y, sh.dropoff.z)
										notice("Patient Stabilized!", "Transport patient back to Vice City General Hospital ER Bay.")
									end,
								},
							}
						end,
					})
				end)
			end
		elseif sh.phase == "transit" and sh.dropoff ~= nil and dist2d(px, py, sh.dropoff.x, sh.dropoff.y) < 18.0 then
			local pay = award_job("ambulance", 480, 300, "EMS rescue & ER transport completed!")
			sh.tasks_done_shift += 1; sh.shift_earned += pay
			cleanup_task_entities(sh); sh.phase = "waiting"; sh.cooldown = 5.0
		end
		return
	end

	-- 7. VCPD POLICE OFFICER
	if sh.job_id == "police" and sh.phase == "pickup" and sh.pickup ~= nil then
		if dist2d(px, py, sh.pickup.x, sh.pickup.y) < 65.0 and sh.target_ped == nil and not sh.spawning_target then
			sh.spawning_target = true
			local pt = sh.pickup
			queue_spawn("ped", JobsCat.MODELS.PED_SUSPECT_2, pt.x, pt.y, pt.z, pt.h, function(susp: string)
				if active ~= sh then delete_entity_safe(susp); return end
				sh.spawning_target = false; sh.target_ped = susp
				if sh.police_call_type == "robbery" then
					ncall("WEAPON::_GIVE_WEAPON_COLLECTION_TO_PED", "h,u32,u32->", susp, vise.joaat("WEAPON_PISTOL"), 48)
				elseif sh.police_call_type == "pursuit" or sh.police_call_type == "stop" then
					queue_spawn("veh", JobsCat.MODELS.VEH_CIV_SPORT, pt.x + 2.5, pt.y, pt.z, pt.h, function(sv: string)
						if active ~= sh then delete_entity_safe(sv); return end
						sh.target_veh = sv
						ncall("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", susp, sv, -1)
						if sh.police_call_type == "pursuit" then ncall("TASK::TASK_VEHICLE_DRIVE_WANDER", "h,h,f32,i32->", susp, sv, 32.0, 786468) end
					end)
				end
				local fid = "job_vcpd_susp"
				sh.focus_id = fid
				Focus.register({
					id = fid, entity = susp, name = "VCPD Suspect", role = "Callout: " .. string.upper(sh.police_call_type or "STOP"), max_dist = 10.0, allow_armed = true,
					actions = function()
						return {
							{
								label = "Order Hands Up & Arrest",
								on_press = function()
									if active ~= sh then return end
									ncall("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h->", susp)
									ncall("TASK::TASK_HANDS_UP", "h,i32,h,i32,b->", susp, 12000, ped, -1, false)
									ncall("PED::SET_ENABLE_HANDCUFFS", "h,b->", susp, true)
									Talk.speak(susp, "Suspect", "street_auto", "bye", "Okay officer, don't shoot! Hands are up!", 3000)
									local pay = award_job("police", 560, 380, "VCPD suspect arrested (" .. (sh.police_call_type or "callout") .. ")")
									sh.tasks_done_shift += 1; sh.shift_earned += pay
									cleanup_task_entities(sh); sh.phase = "waiting"; sh.cooldown = 5.0
								end,
							},
							{
								label = "Issue Citation & Release",
								on_press = function()
									if active ~= sh then return end
									Talk.speak(susp, "Driver", "hotel", "bye", "Fine, write the ticket... I'll slow down.", 2800)
									local pay = award_job("police", 340, 120, "VCPD citation issued")
									sh.tasks_done_shift += 1; sh.shift_earned += pay
									cleanup_task_entities(sh); sh.phase = "waiting"; sh.cooldown = 4.5
								end,
							},
						}
					end,
				})
			end)
		end
		if exists(sh.target_ped) and ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", sh.target_ped, false) == true then
			local pay = award_job("police", 480, 220, "Armed suspect neutralized — Code 4")
			sh.tasks_done_shift += 1; sh.shift_earned += pay
			cleanup_task_entities(sh); sh.phase = "waiting"; sh.cooldown = 5.0
		end
		return
	end

	-- 8. TOW & ROADSIDE RECOVERY
	if sh.job_id == "tow" then
		if sh.phase == "pickup" and sh.pickup ~= nil then
			if dist2d(px, py, sh.pickup.x, sh.pickup.y) < 65.0 and sh.target_veh == nil and not sh.spawning_target then
				sh.spawning_target = true
				queue_spawn("veh", JobsCat.MODELS.VEH_CIV_SUV, sh.pickup.x, sh.pickup.y, sh.pickup.z, sh.pickup.h, function(tv: string)
					if active ~= sh then delete_entity_safe(tv); return end
					sh.spawning_target = false; sh.target_veh = tv
					local fid = "job_tow_target"
					sh.focus_id = fid
					Focus.register({
						id = fid, entity = tv, is_object = true, name = "Stranded Vehicle", role = "Tow Dispatch Target", max_dist = 9.0,
						actions = function()
							return {
								{
									label = "Hook Vehicle to Tow Boom",
									on_press = function()
										if active ~= sh or sh.dropoff == nil then return end
										local tow = sh.work_veh or get_player_veh()
										if exists(tow) then
											local ok_t = pcall(vise.native.call, "VEHICLE::_ATTACH_ENTITY_TO_TOW_TRUCK", "h,h,b,f32,f32,f32->", tow, tv, false, 0.0, 0.0, 0.0)
											if not ok_t then
												ncall("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32,b->", tv, tow, 0, 0.0, -5.8, 0.45, 8.0, 0.0, 0.0, false, false, false, false, 2, true)
											end
										end
										Focus.unregister(fid); sh.focus_id = nil
										sh.phase = "transit"
										set_gps(sh.dropoff.x, sh.dropoff.y, sh.dropoff.z)
										notice("Vehicle Hooked!", "Haul back to Buddy's Auto Scrap & Impound Yard.")
									end,
								},
							}
						end,
					})
				end)
			end
		elseif sh.phase == "transit" and sh.dropoff ~= nil and dist2d(px, py, sh.dropoff.x, sh.dropoff.y) < 18.0 then
			if exists(sh.target_veh) then
				ncall("ENTITY::DETACH_ENTITY", "h,b,b->", sh.target_veh, true, true)
				local tow = sh.work_veh or get_player_veh()
				if exists(tow) then pcall(vise.native.call, "VEHICLE::DETACH_VEHICLE_FROM_TOW_TRUCK", "h,h->", tow, sh.target_veh) end
			end
			local pay = award_job("tow", 410, 240, "Impound recovery hauled to Buddy's Yard")
			sh.tasks_done_shift += 1; sh.shift_earned += pay
			cleanup_task_entities(sh); sh.phase = "waiting"; sh.cooldown = 4.5
		end
		return
	end

	-- 9. ARMORED VAULT CASH COURIER
	if sh.job_id == "armored_courier" and sh.phase == "pickup" and sh.pickup ~= nil then
		if dist2d(px, py, sh.pickup.x, sh.pickup.y) < 55.0 and sh.target_ped == nil and not sh.spawning_target then
			sh.spawning_target = true
			local stop_pt = sh.pickup
			queue_spawn("ped", JobsCat.MODELS.PED_SEC_BANK_M, stop_pt.x, stop_pt.y, stop_pt.z, stop_pt.h, function(guard: string)
				if active ~= sh then delete_entity_safe(guard); return end
				sh.spawning_target = false; sh.target_ped = guard
				ncall("TASK::TASK_STAND_STILL", "h,i32->", guard, -1)
				local is_final = (sh.armored_stop_idx >= #JobsCat.ARMORED_STOPS)
				local fid = "job_armored_stop"
				sh.focus_id = fid
				Focus.register({
					id = fid, entity = guard, name = "Vault Officer", role = stop_pt.name, max_dist = 6.0,
					actions = function()
						return {
							{
								label = if is_final then "Deliver Sealed Vault Manifest" else "Load Sealed Cash Cases",
								on_press = function()
									if active ~= sh then return end
									Talk.speak(guard, "Vault Officer", "hotel", "bye", if is_final then "All seals intact! Signing off the armored manifest now." else "Cases loaded in the Stockade — stay sharp on the next leg.", 3500)
									if is_final then
										local pay = award_job("armored_courier", 850, 550, "Full Armored Vault Route Delivered!")
										sh.tasks_done_shift += 1; sh.shift_earned += pay; sh.armored_stop_idx = 1
										cleanup_task_entities(sh); sh.phase = "waiting"; sh.cooldown = 5.0
									else
										local leg = award_job("armored_courier", 260, 90, "Vault pickup secured: " .. stop_pt.name)
										sh.shift_earned += leg; sh.armored_stop_idx += 1
										if math.random(1, 100) <= 35 then
											queue_spawn("ped", JobsCat.MODELS.PED_SUSPECT_1, px + 18.0, py + 12.0, pz, 0.0, function(amb: string)
												if active ~= sh then delete_entity_safe(amb); return end
												ncall("WEAPON::_GIVE_WEAPON_COLLECTION_TO_PED", "h,u32,u32->", amb, vise.joaat("WEAPON_PISTOL"), 48)
												ncall("TASK::TASK_COMBAT_PED", "h,h,i32,i32->", amb, ped, 0, 16)
												table.insert(sh.extra_peds, amb)
												notice("Ambush!", "Armed crew spotted trying to hit your Stockade — defend or gun it!")
											end)
										end
										start_armored_stop(sh)
									end
								end,
							},
						}
					end,
				})
			end)
		end
		return
	end

	-- 10. OCEAN BEACH LIFEGUARD & VIP BAY CHARTER
	if sh.job_id == "lifeguard" then
		if sh.lifeguard_mode == "rescue" then
			if sh.phase == "pickup" and sh.pickup ~= nil then
				if dist2d(px, py, sh.pickup.x, sh.pickup.y) < 90.0 and sh.target_ped == nil and not sh.spawning_target then
					sh.spawning_target = true
					queue_spawn("ped", random_civ_model(), sh.pickup.x, sh.pickup.y, 0.4, 0.0, function(sw: string)
						if active ~= sh then delete_entity_safe(sw); return end
						sh.spawning_target = false; sh.target_ped = sw
						local fid = "job_lifeguard_swimmer"
						sh.focus_id = fid
						Focus.register({
							id = fid, entity = sw, name = "Distressed Swimmer", role = "Rip Current Rescue", max_dist = 9.0,
							actions = function()
								return {
									{
										label = "Pull Swimmer Aboard & Bring to Shore",
										on_press = function()
											if active ~= sh or sh.dropoff == nil then return end
											Talk.speak(sw, "Swimmer", "hotel", "bye", "Thank you!! The rip current pulled me past the sandbar!", 3200)
											Focus.unregister(fid); sh.focus_id = nil
											local v = get_player_veh()
											if v ~= nil then ncall("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", sw, v, 0) end
											sh.phase = "transit"
											set_gps(sh.dropoff.x, sh.dropoff.y, sh.dropoff.z)
											notice("Swimmer Aboard!", "Return safely to Ocean Beach shoreline.")
										end,
									},
								}
							end,
						})
					end)
				end
			elseif sh.phase == "transit" and sh.dropoff ~= nil and dist2d(px, py, sh.dropoff.x, sh.dropoff.y) < 28.0 then
				local pay = award_job("lifeguard", 460, 290, "Ocean Beach rip-current swimmer rescued!")
				sh.tasks_done_shift += 1; sh.shift_earned += pay
				cleanup_task_entities(sh); sh.phase = "waiting"; sh.cooldown = 4.5
			end
		elseif sh.lifeguard_mode == "charter" and sh.phase == "charter" and sh.pickup ~= nil and dist2d(px, py, sh.pickup.x, sh.pickup.y) < 32.0 then
			play_snd("select")
			sh.charter_idx += 1
			if sh.charter_idx > #JobsCat.CHARTER_WAYPOINTS then
				local pay = award_job("lifeguard", 520, 310, "Vice Bay VIP Sunset Charter completed!")
				sh.tasks_done_shift += 1; sh.shift_earned += pay
				cleanup_task_entities(sh); sh.phase = "waiting"; sh.cooldown = 4.5
			else
				local wp = JobsCat.CHARTER_WAYPOINTS[sh.charter_idx]
				sh.pickup = wp
				set_gps(wp.x, wp.y, wp.z)
				notice("Charter Buoy Reached", string.format("Next buoy (%d/%d): %s", sh.charter_idx, #JobsCat.CHARTER_WAYPOINTS, wp.name))
			end
		end
	end
end

-- ============================================================================
-- Main Frame Tick & Clean Unload
-- ============================================================================
vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	if not vise.native.available() then return end
	tick_spawn_queue(step)
	npc_cast:tick(step)
	Focus.tick(step, menu_active)
	Talk.tick(step)

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, false)
	if not (px and py and pz) then return end

	if not menu_active and not G.is_other_ui_active("jobs_dispatch") then
		local k_j = UI.key_down and UI.key_down(KEY_J) or false
		if k_j and not j_held then open_dispatch_menu() end
		j_held = k_j

		local lb = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INPUT_COVER) == true
		local dup = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INPUT_DPAD_UP) == true
		local chord = lb and dup
		if chord and not chord_held then open_dispatch_menu() end
		chord_held = chord
	end

	hub_scan_accum += step
	if hub_scan_accum >= 1.2 then
		hub_scan_accum = 0.0
		tick_hubs_and_vehicles(px, py)
	end

	if active ~= nil then
		tick_active_shift(step, ped, px, py, pz)
	end
end)

vise.on_unload(function(why: string)
	if why == "shutdown" then return end
	end_shift(true)
	for hid, v in pairs(hub_vehs) do
		delete_entity_safe(v)
		hub_vehs[hid] = nil
	end
	pcall(function() npc_cast:cleanup() end)
	G.ui_release("jobs_dispatch")
	Focus.clear_all()
end)

vise.log("[ViceFix] leonida_jobs.luau loaded — 10 interactive Leonida professions + RydeMe Dispatch online!")
