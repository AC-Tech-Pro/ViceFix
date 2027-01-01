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
--     OR press `[J]` / `LB + D-Pad Up` (true `INPUT_FRONTEND_UP`) to open the paginated native 2-arg
--     `GameUI.menu` Leonida Dispatch & RydeMe hub (<= 12 rows per page!), OR clock in naturally when
--     entering a Taxi, Ambulance, Police Cruiser, Tow Truck, or Stockade!
--   * Async `VISE::_CREATE_PED_TRACKED` / `_CREATE_VEHICLE_TRACKED` / `_CREATE_OBJECT_TRACKED` spawning,
--     verified 1.0.2.1 native signatures, real `PLAY_ENTITY_SCRIPTED_ANIM` / scenario work animations,
--     optional shift uniform grant (`WardrobeShop` / `VISE::_WARDROBE_*`), and `GameUI.phone.message` SMS!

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

local ok_ws, WardrobeShop = pcall(function()
	return require("wardrobe_shop")
end)

local NO_ENTITY = string.rep("\0", 16)
local WALLET = 0x96F2DE61
local BUCKME = 0x545AA73A
local LUCIA_HASH = "0x0D55AC9A19F4487A" -- vise-validate: model-hash
local BONE_R_HAND = 57005

-- Verified GTA VI 1.0.2.1 job animations & scenarios
local DICT_CPR_REVIVE  = vise.joaat("gameplay@interaction_ped@revive@buddy")
local DICT_MED_BAG     = vise.joaat("gameplay@interaction_prop@common@grip@custom@sml_bag_medical_01a")
local CLIP_BASE        = vise.joaat("base")
local CLIP_REVIVE      = vise.joaat("revive")
local SCEN_WORK_PANEL  = 0xEA981D61 -- stand_atm / register / diagnostic panel

local KEY_J = 0x4A
local INPUT_COVER = vise.joaat("INPUT_FRONTEND_LB")
local INPUT_DPAD_UP = vise.joaat("INPUT_FRONTEND_UP") -- True D-Pad Up (no collision with Drugs 0x05CA7C52!)
local STORAGE_KEY = "leonida_jobs_v1"

-- Service vehicle models enabling natural in-vehicle clock-in!
local SERVICE_VEH_TO_JOB: { [string]: { job_id: string, label: string } } = {
	[string.upper(JobsCat.MODELS.VEH_TAXI)]       = { job_id = "taxi",            label = "Vice City Taxi" },
	[string.upper(JobsCat.MODELS.VEH_TAXI_ALT)]   = { job_id = "taxi",            label = "Vice City Taxi" },
	[string.upper(JobsCat.MODELS.VEH_AMBULANCE)]  = { job_id = "ambulance",       label = "EMS Ambulance" },
	[string.upper(JobsCat.MODELS.VEH_POLICE)]     = { job_id = "police",          label = "VCPD Cruiser" },
	[string.upper(JobsCat.MODELS.VEH_POLICE_ALT)] = { job_id = "police",          label = "VCPD Cruiser" },
	[string.upper(JobsCat.MODELS.VEH_TOWTRUCK)]   = { job_id = "tow",             label = "Tow Truck" },
	[string.upper(JobsCat.MODELS.VEH_STOCKADE)]   = { job_id = "armored_courier", label = "Armored Stockade" },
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

-- Real 3D Phone SMS via `GameUI.phone.message`!
local function send_sms(sender: string, msg: string)
	if ok_gui and type(GameUI) == "table" and type(GameUI.phone) == "table" and type(GameUI.phone.message) == "function" then
		pcall(GameUI.phone.message, {
			sender = sender,
			conversation = sender,
			from = sender,
			title = sender,
			body = msg,
			text = msg,
		})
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
	ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", e, 0.0, 0.0, -420.0, false, false, false, 0.0)
	ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", e)
end

local function play_scripted_anim(ent: string, dict_hash: number, clip_hash: number, dur_ms: number)
	if not exists(ent) then return end
	if ncall("STREAMING::HAS_ANIM_DICT_LOADED", "u32->b", dict_hash) ~= true then
		ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", dict_hash)
		return
	end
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

local function play_work_scenario(ped: string, scen_hash: number, dur_ms: number)
	if not exists(ped) then return end
	local hdg = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0.0
	ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", ped, scen_hash, dur_ms, true, 0, hdg, false)
end

-- Pre-register distinct shift uniform gear at startup via VISE WardrobeShop + live GTA VI catalog scan,
-- snapshot the protagonist's pre-shift outfit, and restore cleanly on `end_shift()`!
local uniforms_registered = false
local pending_uniform_job: string? = nil
local pending_uniform_t = 0.0
local active_uniform_hash: number? = nil
local saved_outfit_collection: number? = nil
local outfit_restore_job: { ped: string, coll: number, req: string?, t: number }? = nil

local function discover_distinct_templates(): { [number]: number }
	-- Scan GTA VI's live item database via VISE::_ITEM_INFO_COUNT/_HASH_AT + _WARDROBE_SLOT_OF
	-- to collect distinct valid wearable templates across different wardrobe slots!
	local picked: { [number]: number } = {}
	local by_slot: { [number]: { number } } = {}
	local slot_order: { number } = {}
	local cnt = ncall("VISE::_ITEM_INFO_COUNT", "->i32")
	if type(cnt) == "number" and cnt > 0 then
		local lim = math.min(cnt, 2500)
		for i = 0, lim - 1 do
			local h = ncall("VISE::_ITEM_INFO_HASH_AT", "i32->u32", i)
			if type(h) == "number" and h > 0 then
				local sl = ncall("VISE::_WARDROBE_SLOT_OF", "u64->u32", h)
				if type(sl) == "number" and sl > 0 then
					if by_slot[sl] == nil then
						by_slot[sl] = {}
						table.insert(slot_order, sl)
					end
					if #by_slot[sl] < 4 then
						table.insert(by_slot[sl], h)
					end
					if #slot_order >= 12 then break end
				end
			end
		end
	end
	local flat: { number } = {}
	for pass = 1, 3 do
		for _, sl in ipairs(slot_order) do
			local arr = by_slot[sl]
			if arr ~= nil and arr[pass] ~= nil then
				table.insert(flat, arr[pass])
			end
		end
	end
	for idx = 1, 10 do
		if flat[idx] ~= nil then picked[idx] = flat[idx] end
	end
	return picked
end

local function ensure_uniforms_registered()
	if uniforms_registered then return end
	if not (ok_ws and type(WardrobeShop) == "table" and type(WardrobeShop.register_item) == "function") then return end
	if type(WardrobeShop.available) == "function" then
		local ok_av, av = pcall(WardrobeShop.available)
		if not (ok_av and av == true) then return end
	end
	uniforms_registered = true
	local discovered = discover_distinct_templates()
	for _, u in pairs(JobsCat.UNIFORM_ITEMS) do
		local tmpl = discovered[u.slot_index] or u.template
		pcall(WardrobeShop.register_item, {
			id = u.id,
			name = u.name,
			template = tmpl,
			section = u.section or "Leonida Workwear",
			price = 0,
			protagonist = "both",
			description = "Issued shift uniform gear for " .. u.name,
			label = u.name,
		})
	end
end

local function snapshot_current_outfit(ped: string)
	if saved_outfit_collection ~= nil then
		ncall("MISC::_RELEASE_OUTFIT_COLLECTION", "u32->", saved_outfit_collection)
		saved_outfit_collection = nil
	end
	local c = ncall("MISC::_REQUEST_OUTFIT_COLLECTION", "->u32")
	if type(c) == "number" and c ~= 0 then
		local ok_cp = ncall("MISC::_COPY_PED_OUTFIT_TO_COLLECTION", "h,u32->b", ped, c)
		if ok_cp == true then
			saved_outfit_collection = c
		else
			ncall("MISC::_RELEASE_OUTFIT_COLLECTION", "u32->", c)
		end
	end
end

local function try_equip_shift_uniform_now(job_id: string): boolean
	ensure_uniforms_registered()
	local u = JobsCat.UNIFORM_ITEMS[job_id]
	if u == nil then return true end
	if not (ok_ws and type(WardrobeShop) == "table" and type(WardrobeShop.equip_item) == "function") then return true end
	-- Wait until WardrobeShop finishes live item registration (zero same-tick race!)
	local ready = false
	if type(WardrobeShop.list_items) == "function" then
		local ok_l, items = pcall(WardrobeShop.list_items)
		if ok_l and type(items) == "table" then
			for _, it in ipairs(items) do
				if type(it) == "table" and it.id == u.id then
					ready = (it.live == true)
					break
				end
			end
		end
	else
		ready = true
	end
	if not ready then return false end

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) and saved_outfit_collection == nil then
		snapshot_current_outfit(ped :: string)
	end
	local ok_eq, dressed, rec = pcall(WardrobeShop.equip_item, u.id)
	if ok_eq and dressed == true then
		if type(rec) == "table" and type(rec.hash) == "number" then
			active_uniform_hash = rec.hash
		else
			active_uniform_hash = vise.joaat(u.id)
		end
		return true
	end
	return false
end

local function equip_shift_uniform(job_id: string)
	if not try_equip_shift_uniform_now(job_id) then
		pending_uniform_job = job_id
		pending_uniform_t = 0.0
	else
		pending_uniform_job = nil
	end
end

local function restore_pre_shift_uniform()
	pending_uniform_job = nil
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) and active_uniform_hash ~= nil then
		local inv_id = ncall("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED", "h->i32", ped)
		if type(inv_id) == "number" and inv_id ~= 0 and inv_id ~= -1 then
			local guid = buffer.create(32)
			buffer.writeu32(guid, 0, 0x80000000)
			buffer.writeu32(guid, 4, 0)
			buffer.writeu32(guid, 8, 0x56495345)
			buffer.writeu32(guid, 12, active_uniform_hash)
			ncall("INVENTORY::_INVENTORY_EQUIP_ITEM_WITH_GUID", "i32,buf,b,u32->i32", inv_id, guid, false, 0)
		end
	end
	active_uniform_hash = nil
	if saved_outfit_collection ~= nil then
		local coll = saved_outfit_collection
		saved_outfit_collection = nil
		if exists(ped) then
			ncall("VISE::_LOAD_OUTFIT_COLLECTION", "u32->b", coll)
			local req = ncall("MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION", "u32->h", coll)
			if exists(req) or (type(req) == "string" and #req == 16 and req ~= NO_ENTITY) then
				outfit_restore_job = { ped = ped :: string, coll = coll, req = req :: string, t = 0.0 }
			else
				ncall("MISC::_RELEASE_OUTFIT_COLLECTION", "u32->", coll)
			end
		else
			ncall("MISC::_RELEASE_OUTFIT_COLLECTION", "u32->", coll)
		end
	end
end

local function tick_uniform_jobs(dt: number)
	if not uniforms_registered then ensure_uniforms_registered() end
	if pending_uniform_job ~= nil then
		pending_uniform_t += dt
		if try_equip_shift_uniform_now(pending_uniform_job) or pending_uniform_t > 6.0 then
			pending_uniform_job = nil
		end
	end
	if outfit_restore_job ~= nil then
		local j = outfit_restore_job
		j.t += dt
		local loaded = j.req ~= nil and (ncall("MISC::_HAS_OUTFIT_REQUEST_LOADED", "h->b", j.req) == true)
		if loaded and exists(j.ped) then
			ncall("INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED", "h,h,b->b", j.ped, j.req, false)
			ncall("MISC::_RELEASE_OUTFIT_COLLECTION", "u32->", j.coll)
			outfit_restore_job = nil
		elseif j.t > 4.0 then
			ncall("MISC::_RELEASE_OUTFIT_COLLECTION", "u32->", j.coll)
			outfit_restore_job = nil
		end
	end
end

-- ============================================================================
-- Non-Blocking Async VISE Ped, Vehicle & Object Spawn Queue (100% safe!)
-- ============================================================================
type SpawnJob = {
	kind: "ped" | "veh" | "obj",
	model: string,
	x: number, y: number, z: number, h: number,
	t: number,
	req: number?,
	on_ready: (string) -> (),
}

local spawn_queue: { SpawnJob } = {}

local function queue_spawn(kind: "ped" | "veh" | "obj", model: string, x: number, y: number, z: number, h: number, on_ready: (string) -> ())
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
				local gz = if (j.kind == "veh" and j.z < 1.0) or j.kind == "obj" then j.z else local_ground_z(j.x, j.y, j.z)
				local r: any = nil
				if j.kind == "ped" then
					r = ncall("VISE::_CREATE_PED_TRACKED", "u64,v3,f32->u32", j.model, j.x, j.y, gz, j.h)
				elseif j.kind == "veh" then
					r = ncall("VISE::_CREATE_VEHICLE_TRACKED", "u64,v3,f32->u32", j.model, j.x, j.y, gz + 0.35, j.h)
				else
					r = ncall("VISE::_CREATE_OBJECT_TRACKED", "u64,v3,b->u32", j.model, j.x, j.y, gz, false)
				end
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.model)
				if type(r) == "number" and r ~= 0 then
					j.req = r
				else
					remove_it = true
				end
			elseif j.t >= 4.5 then
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.model)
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
			elseif (ok_r and (res_code == 0 or res_code == 3)) or j.t >= 5.5 then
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
	carry_prop: string?,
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
	lifeguard_escort: boolean,
	damage_penalties: number,
	last_veh_health: number,
	surge_mult: number,
	is_premier: boolean,
	tasks_done_shift: number,
	shift_earned: number,
}

local active: ActiveShift? = nil
local menu_active = false
local active_menu_owner: string? = nil
local j_held = false
local chord_held = false
local hub_scan_accum = 0.0
local last_service_veh_prompted: string? = nil

local function attach_hand_prop(sh: ActiveShift, model_hash: string, ox: number, oy: number, oz: number)
	delete_entity_safe(sh.carry_prop); sh.carry_prop = nil
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	if not (px and py and pz) then return end
	queue_spawn("obj", model_hash, px, py, pz + 0.8, 0.0, function(pr: string)
		if active ~= sh or not exists(ped) then delete_entity_safe(pr); return end
		sh.carry_prop = pr
		ncall("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", pr, false, false, false)
		local bone = ncall("PED::GET_PED_BONE_INDEX", "h,i32->i32", ped, BONE_R_HAND)
		if type(bone) ~= "number" or bone < 0 then bone = 0 end
		ncall("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->",
			pr, ped, bone, ox, oy, oz, 0.0, 0.0, 0.0, false, false, false, false, 2)
	end)
end

local function cleanup_task_entities(sh: ActiveShift)
	if sh.focus_id ~= nil then
		Focus.unregister(sh.focus_id)
		sh.focus_id = nil
	end
	delete_entity_safe(sh.carry_prop); sh.carry_prop = nil
	delete_entity_safe(sh.target_ped); sh.target_ped = nil
	delete_entity_safe(sh.target_veh); sh.target_veh = nil
	sh.spawning_target = false
	sh.lifeguard_escort = false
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
	restore_pre_shift_uniform()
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

local function is_stockade_nearby(px: number, py: number, sh: ActiveShift): boolean
	local pv = get_player_veh()
	if pv ~= nil and entity_model_str(pv) == string.upper(JobsCat.MODELS.VEH_STOCKADE) then return true end
	if exists(sh.work_veh) and entity_model_str(sh.work_veh) == string.upper(JobsCat.MODELS.VEH_STOCKADE) then
		local vx, vy = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", sh.work_veh, true)
		if vx and vy and dist2d(px, py, vx, vy) <= 32.0 then return true end
	end
	local hub_v = hub_vehs["hub_armored_dt"]
	if exists(hub_v) and entity_model_str(hub_v) == string.upper(JobsCat.MODELS.VEH_STOCKADE) then
		local vx, vy = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", hub_v, true)
		if vx and vy and dist2d(px, py, vx, vy) <= 32.0 then return true end
	end
	return false
end

-- Safe 2-arg `GameUI.menu` helper (strict <= 12 rows, zero `G.ui_lock` deadlocks!)
local function open_menu_safe(owner: string, rows: { any }, on_select: (number) -> (), on_cancel: (() -> ())?): boolean
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return false end
	if menu_active or G.is_other_ui_active(owner) or #rows == 0 then return false end
	if #rows > 12 then
		local t: { any } = {}
		for i = 1, 12 do t[i] = rows[i] end
		rows = t
	end
	if ncall("CAMERA::IS_CINEMATIC_IDLE_CAM_RENDERING", "->b") == true then
		ncall("CAMERA::_TRIGGER_CINEMATIC_CAM_EXIT", "->")
	end
	if not G.ui_acquire(owner, "menu") then return false end
	menu_active = true
	active_menu_owner = owner
	local ok_call, ok_open = pcall(GameUI.menu, rows, {
		highlight = 1,
		stay_open = false,
		on_select = function(idx: number)
			menu_active = false
			active_menu_owner = nil
			G.ui_release(owner)
			on_select(idx)
		end,
		on_cancel = function()
			menu_active = false
			active_menu_owner = nil
			G.ui_release(owner)
			play_snd("back")
			if on_cancel ~= nil then on_cancel() end
		end,
	})
	if not (ok_call and ok_open == true) then
		menu_active = false
		active_menu_owner = nil
		G.ui_release(owner)
		return false
	end
	play_snd("select")
	return true
end

-- ============================================================================
-- Task Generators for All 10 Professions (Full Multi-Step Loops!)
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

-- Fixed L5-15 Food Delivery: MUST pick up physical hot-food bag at restaurant FIRST before customer transit!
local function start_food_order(sh: ActiveShift)
	cleanup_task_entities(sh)
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, false)
	if not (px and py and pz) then return end

	local ord = JobsCat.FOOD_ORDERS[math.random(1, #JobsCat.FOOD_ORDERS)]
	-- Pick nearest or nearby restaurant kitchen for genuine pickup step
	local rest = JobsCat.RESTAURANT_PICKUPS[math.random(1, #JobsCat.RESTAURANT_PICKUPS)]
	for _, rp in ipairs(JobsCat.RESTAURANT_PICKUPS) do
		if dist2d(px, py, rp.x, rp.y) < 120.0 then rest = rp; break end
	end
	local dr = pick_far_point(rest.x, rest.y, 280.0, 1500.0)
	sh.order_item = ord.item
	sh.pickup = rest
	sh.dropoff = dr
	sh.rider_name = JobsCat.RIDER_NAMES[math.random(1, #JobsCat.RIDER_NAMES)]
	sh.phase = "restaurant_pickup"
	sh.timer = 180.0
	set_gps(rest.x, rest.y, rest.z)
	send_sms("Leonida Express", string.format("Order ready for pickup at %s: %s for %s (%s). Grab the hot bag first!",
		rest.name, ord.item, sh.rider_name or "Customer", dr.name))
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
		ncall("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->",
			cust, d.x + math.sin(-d.h) * 1.4, d.y + math.cos(-d.h) * 1.4, d.z, 1.0, NO_ENTITY, false, 0, 0.0)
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
								local pl = ncall("PLAYER::PLAYER_PED_ID", "->h")
								if exists(pl) then play_work_scenario(pl :: string, SCEN_WORK_PANEL, 1200) end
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
						label = string.format("Scan & Ring Up %s ($%d)", basket.item, basket.total),
						on_press = function()
							if active ~= sh then return end
							local pl = ncall("PLAYER::PLAYER_PED_ID", "->h")
							if exists(pl) then play_work_scenario(pl :: string, SCEN_WORK_PANEL, 1600) end
							if sh.is_shoplifter then
								sh.shoplifter_active = true
								Talk.speak(cust, "Shoplifter", "street_auto", "greet", "Forget paying — catch me if you can!", 3200)
								ncall("TASK::TASK_FLEE_COORD", "h,v3,f32,i32,b,b->", cust, d.x, d.y, d.z, 90.0, 25000, false, false)
								notice("Shoplifter!", "Chase down the thief and Focus with LT to recover the merchandise!")
								return
							end
							play_snd("select")
							Talk.speak(cust, "Customer", "hotel_motel", "bye", "Appreciate it! Keep the change, have a good shift.", 3200)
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

	-- Carry authentic GTA VI doctor's medical bag (`prop_am_bag_doctors_01a`) during ER triage!
	attach_hand_prop(sh, JobsCat.MODELS.PROP_MED_BAG, 0.08, 0.02, -0.05)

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
								local pl = ncall("PLAYER::PLAYER_PED_ID", "->h")
								if exists(pl) then
									ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_MED_BAG)
									play_work_scenario(pl :: string, Talk.SCENARIOS.CLIPBOARD, 2000)
								end
								play_snd("select")
								Talk.speak(pat, "Patient", "hotel_motel", "greet", sh.med_case.symptom, 4200)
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
								local pl = ncall("PLAYER::PLAYER_PED_ID", "->h")
								if exists(pl) then play_scripted_anim(pl :: string, DICT_CPR_REVIVE, CLIP_REVIVE, 2000) end
								if treat == sh.med_case.correct_treatment then
									Talk.speak(pat, "Patient", "hotel_motel", "bye", "Thank you, Doctor! I already feel way better.", 3400)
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
	sh.timer = 0.0
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_CPR_REVIVE)
	set_gps(pt.x, pt.y, pt.z)
	send_sms("911 EMS Dispatch", string.format("Medical emergency at %s! Activate sirens, perform field CPR, load patient into ambulance, and transport to ER.", pt.name))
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
	sh.timer = 0.0
	set_gps(pt.x, pt.y, pt.z)
	local desc_map: { [string]: string } = {
		stop    = "10-11 Reckless driver flagged near " .. pt.name .. ". Pull over and issue citation or arrest.",
		robbery = "10-31 Armed robbery in progress at " .. pt.name .. "! Proceed Code 3.",
		brawl   = "10-16 Violent street brawl at " .. pt.name .. ". Detain suspect & book at precinct.",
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
	send_sms("Vice Vault Dispatch", string.format("Stop %d/%d: Drive your Stockade armored truck to %s for sealed cash transfer.",
		sh.armored_stop_idx, #JobsCat.ARMORED_STOPS, stop.name))
end

local function start_lifeguard_task(sh: ActiveShift)
	cleanup_task_entities(sh)
	local mode = if math.random(1, 100) <= 60 then "rescue" else "charter"
	sh.lifeguard_mode = mode
	sh.lifeguard_escort = false
	if mode == "rescue" then
		local pt = JobsCat.OCEAN_RESCUE_POINTS[math.random(1, #JobsCat.OCEAN_RESCUE_POINTS)]
		sh.pickup = pt
		sh.dropoff = { name = "Ocean Beach Watch Sand", area = "Ocean Beach", x = 2052.0, y = 440.0, z = 2.4, h = 0.0 }
		sh.phase = "pickup"
		set_gps(pt.x, pt.y, pt.z)
		send_sms("Ocean Beach Watch", string.format("SWIMMER IN DISTRESS at %s! Take the rescue SeaShark or swim out and escort them back to shore!", pt.name))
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

local function start_job(job_id: string, hub_id: string?, wear_uniform: boolean?)
	if active ~= nil then end_shift(true) end
	local job = JobsCat.get_job(job_id)
	if job == nil then return end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end

	local work_veh: string? = nil
	if hub_id ~= nil and exists(hub_vehs[hub_id]) then
		work_veh = hub_vehs[hub_id]
	else
		work_veh = get_player_veh()
	end

	-- Verified 1.0.2.1 `"h->"` handle signature on CLEAR_PLAYER_WANTED_LEVEL!
	if job_id == "police" then
		ncall("PLAYER::SET_POLICE_IGNORE_PLAYER", "h,b->", ped, true)
		ncall("PLAYER::CLEAR_PLAYER_WANTED_LEVEL", "h->", ped)
	end

	if wear_uniform == true then
		equip_shift_uniform(job_id)
	end

	active = {
		job_id = job_id, hub_id = hub_id, phase = "waiting", timer = 0.0, cooldown = 1.6,
		pickup = nil, dropoff = nil, target_ped = nil, target_veh = nil, carry_prop = nil, spawning_target = false,
		extra_peds = {}, work_veh = work_veh, focus_id = nil, rider_name = nil, order_item = nil,
		med_case = nil, med_examined = false, med_mistakes = 0, is_shoplifter = false,
		shoplifter_active = false, police_call_type = nil, armored_stop_idx = 1, charter_idx = 1,
		lifeguard_mode = nil, lifeguard_escort = false, damage_penalties = 0, last_veh_health = 1000.0,
		surge_mult = 1.0, is_premier = false, tasks_done_shift = 0, shift_earned = 0,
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
			body = "Clock in via LT Focus at workplace supervisors across Leonida, enter any service vehicle (Taxi, Ambulance, Police, Tow, Stockade), or press [J] / LB+Up to open the Leonida Dispatch & RydeMe hub.",
			footer = "RANK UP FOR HIGHER PAY MULTIPLIERS",
		})
	end
end

-- ============================================================================
-- Paginated Native 2-Arg `GameUI.menu` Dispatch Hub (STRICTLY <= 12 rows/page!)
-- ============================================================================
local open_dispatch_page: (number) -> ()

open_dispatch_page = function(page: number)
	local c = cur_career()
	local choices: { string } = {}
	local actions: { () -> () } = {}

	if page == 1 then
		-- Page 1: Active Shift Controls + Quick Service Clock-In + Page 1 Jobs (<= 11 rows!)
		if active ~= nil then
			local cur_j = JobsCat.get_job(active.job_id)
			table.insert(choices, string.format("Clock Out: %s  (%d done · $%d)", if cur_j then cur_j.short_title else active.job_id, active.tasks_done_shift, active.shift_earned))
			table.insert(actions, function() end_shift(false) end)
			table.insert(choices, "Request Fresh Dispatch Call")
			table.insert(actions, function()
				if active ~= nil then cleanup_task_entities(active); active.phase = "waiting"; active.cooldown = 1.0 end
			end)
			table.insert(choices, "Equip Shift Uniform Gear")
			table.insert(actions, function()
				if active ~= nil then equip_shift_uniform(active.job_id); notice("Shift Uniform", "Equipped Leonida workwear gear.") end
			end)
		else
			-- In-Vehicle Service Clock-In right at top when seated in Taxi/Ambulance/Police/Tow/Stockade!
			local pv = get_player_veh()
			local svc = if pv ~= nil then SERVICE_VEH_TO_JOB[entity_model_str(pv)] else nil
			if svc ~= nil then
				table.insert(choices, "Clock In Now (" .. svc.label .. " On Duty)")
				table.insert(actions, function() start_job(svc.job_id, nil, false) end)
			end
		end

		table.insert(choices, string.format("Go Online Now: RydeMe Driver (%.2f★)", c.rydeme_rating))
		table.insert(actions, function() start_job("rydeme", "hub_rydeme_ob", false) end)

		for idx = 1, 5 do
			local job = JobsCat.JOBS[idx]
			local xp = c.xp[job.id] or 0
			local done = c.completed[job.id] or 0
			local r_title, mult = JobsCat.get_rank(job, xp)
			local hub_match: JobsCat.JobHub? = nil
			for _, h in ipairs(JobsCat.HUBS) do
				if h.job_id == job.id then hub_match = h; break end
			end
			table.insert(choices, string.format("%s — %s (%.2fx · %d) [GPS]", job.short_title, r_title, mult, done))
			table.insert(actions, function()
				if hub_match ~= nil then
					set_gps(hub_match.x, hub_match.y, hub_match.z)
					notice("GPS Set — " .. hub_match.name, "Head to " .. hub_match.npc_name .. " (" .. hub_match.area .. ") and Focus with LT to clock in.")
				end
			end)
		end

		table.insert(choices, "More Professions (EMS, Police, Tow, Armored, Lifeguard) ->")
		table.insert(actions, function() open_dispatch_page(2) end)
	else
		-- Page 2: Remaining 5 Jobs + Back (6 rows total!)
		for idx = 6, #JobsCat.JOBS do
			local job = JobsCat.JOBS[idx]
			local xp = c.xp[job.id] or 0
			local done = c.completed[job.id] or 0
			local r_title, mult = JobsCat.get_rank(job, xp)
			local hub_match: JobsCat.JobHub? = nil
			for _, h in ipairs(JobsCat.HUBS) do
				if h.job_id == job.id then hub_match = h; break end
			end
			table.insert(choices, string.format("%s — %s (%.2fx · %d) [GPS]", job.short_title, r_title, mult, done))
			table.insert(actions, function()
				if hub_match ~= nil then
					set_gps(hub_match.x, hub_match.y, hub_match.z)
					notice("GPS Set — " .. hub_match.name, "Head to " .. hub_match.npc_name .. " (" .. hub_match.area .. ") and Focus with LT to clock in.")
				end
			end)
		end
		table.insert(choices, "<- Back to Main Dispatch")
		table.insert(actions, function() open_dispatch_page(1) end)
	end

	open_menu_safe("jobs_dispatch", choices, function(idx: number)
		if actions[idx] ~= nil then actions[idx]() end
	end)
end

-- ============================================================================
-- Register All 11 Workplace Hub Supervisors via `NpcDirector` + LT Focus
-- ============================================================================
for _, hdef in ipairs(JobsCat.HUBS) do
	hub_by_id[hdef.id] = hdef
end

local function hub_scenario_for_job(job_id: string): number
	if job_id == "cashier" then return Talk.SCENARIOS.COUNTER
	elseif job_id == "doctor" or job_id == "ambulance" then return Talk.SCENARIOS.TABLET
	elseif job_id == "police" or job_id == "armored_courier" then return Talk.SCENARIOS.ARMS_CROSSED
	else return Talk.SCENARIOS.CLIPBOARD end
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
							Talk.speak(p, hd.npc_name, "hotel_motel", "bye", "Solid shift out there. Your BuckMe pay is cleared — see you next shift.", 3400)
							end_shift(false)
						end,
					},
					{
						label = "Request Fresh Dispatch",
						on_press = function()
							if active ~= nil then
								cleanup_task_entities(active); active.phase = "waiting"; active.cooldown = 1.0
								Talk.speak(p, hd.npc_name, "hotel_motel", "greet", "Copy that, routing a fresh dispatch to your phone right now.", 3200)
							end
						end,
					},
				}
			end
			return {
				{
					label = "Start Shift: " .. jtitle,
					on_press = function()
						Talk.speak(p, hd.npc_name, "hotel_motel", "greet", "Good to see you — keys are ready, keep your phone open for live dispatches.", 3600)
						start_job(hd.job_id, hd.id, false)
					end,
				},
				{
					label = "Start Shift + Uniform Gear",
					on_press = function()
						Talk.speak(p, hd.npc_name, "hotel_motel", "greet", "Grab your shift gear and hit the street — dispatches are live on your phone.", 3600)
						start_job(hd.job_id, hd.id, true)
					end,
				},
				{
					label = "Open Leonida Dispatch Directory",
					on_press = function() open_dispatch_page(1) end,
				},
			}
		end,
	})
end

local function hub_venue_kit_for_hub(hub_id: string): string?
	if hub_id == "hub_taxi_ob" or hub_id == "hub_doctor_hsp" then return "open_desk"
	elseif hub_id == "hub_cashier_med" then return "counter_kiosk"
	elseif hub_id == "hub_lifeguard_ob" or hub_id == "hub_tow_buddys" then return "pit_booth"
	else return nil end
end

local function tick_hubs_and_vehicles(px: number, py: number)
	local pveh = get_player_veh()
	for _, hdef in ipairs(JobsCat.HUBS) do
		local hd = hdef
		local d = dist2d(px, py, hd.x, hd.y)
		local scen = hub_scenario_for_job(hd.job_id)
		local kit = hub_venue_kit_for_hub(hd.id)
		if d < 62.0 then
			local gz = local_ground_z(hd.x, hd.y, hd.z)
			if kit ~= nil then
				Talk.ensure_venue_props("job_" .. hd.id, kit, hd.x, hd.y, gz, hd.h)
			end
			if not hub_spawned[hd.id] then
				hub_spawned[hd.id] = true
				-- Adopt existing ambient clerk/staff inside venues when present (`NR-06`)!
				local adopted = Talk.find_existing_venue_npc("job_" .. hd.id, hd.x, hd.y, gz, 3.8, nil)
				if adopted ~= nil and exists(adopted) then
					hub_handles[hd.id] = adopted
					register_hub_focus(hd, adopted)
				else
					npc_cast:spawn_async({
						model = hd.npc_model, x = hd.x, y = hd.y, z = gz,
						heading = hd.h, snap_ground = false, invincible = true,
						block_non_temp_events = true, mission_entity = true, behavior = "none", tag = hd.id,
					}, function(np, _err)
						if np ~= nil and exists(np) then
							hub_handles[hd.id] = np
							Talk.setup_living_npc(np, scen, hd.h)
							register_hub_focus(hd, np)
						else
							hub_spawned[hd.id] = false
						end
					end)
				end
			elseif d < 58.0 and hub_handles[hd.id] ~= nil and exists(hub_handles[hd.id]) then
				Talk.maintain_living_npc(hub_handles[hd.id], hd.x, hd.y, gz, hd.h, scen)
			end
		elseif d > 105.0 and kit ~= nil then
			Talk.release_venue_props("job_" .. hd.id)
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
-- Active Shift State Machine (All 10 Professions — Verified 1.0.2.1 Signatures!)
-- ============================================================================
local function tick_active_shift(dt: number, ped: string, px: number, py: number, pz: number)
	local sh = active
	if sh == nil then return end

	if sh.phase == "waiting" then
		sh.cooldown -= dt
		if sh.cooldown <= 0.0 then dispatch_next_task(sh) end
		return
	end

	-- 1 & 2. TAXI & RYDEME (Verified 6-arg TASK_ENTER_VEHICLE!)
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
					ncall("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", sh.target_ped, v, 8000, seat, 1.5, 1)
					sh.phase = "boarding"; sh.timer = 0.0
					Talk.speak(sh.target_ped :: string, sh.rider_name or "Passenger", "hotel_motel", "greet",
						"Hey! Thanks for picking me up — heading to " .. (if sh.dropoff then sh.dropoff.name else "town") .. ".", 3200)
				end
			end
		elseif sh.phase == "boarding" and v ~= nil and exists(sh.target_ped) and sh.dropoff ~= nil then
			sh.timer += dt
			local in_v = ncall("PED::IS_PED_IN_VEHICLE", "h,h,b->b", sh.target_ped, v, false) == true
			if in_v or sh.timer > 8.0 then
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
					ncall("TASK::TASK_LEAVE_VEHICLE", "h,h,i32,h,u64,i32->", sh.target_ped, v, 0, NO_ENTITY, 0, 0)
					Talk.speak(sh.target_ped :: string, sh.rider_name or "Passenger", "hotel_motel", "bye",
						if sh.damage_penalties == 0 then "Smoothest ride in Vice City! Five stars and a big tip." else "Made it in one piece, thanks.", 3400)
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

	-- 3. FOOD DELIVERY COURIER (Step 1: Restaurant Pickup + Physical Bag Prop -> Step 2: Customer Dropoff!)
	if sh.job_id == "food_delivery" then
		if sh.phase == "restaurant_pickup" and sh.pickup ~= nil and sh.dropoff ~= nil then
			if dist2d(px, py, sh.pickup.x, sh.pickup.y) < 55.0 and sh.target_ped == nil and sh.carry_prop == nil and not sh.spawning_target then
				sh.spawning_target = true
				local rp = sh.pickup
				-- Avoid duplicating Chef Sofia when pickup is Ocean Beach Cuban Diner: spawn the hot bag right beside her!
				local food_hub = hub_by_id["hub_food_ob"]
				local near_hub_chef = (food_hub ~= nil and dist2d(rp.x, rp.y, food_hub.x, food_hub.y) < 12.0 and exists(hub_handles["hub_food_ob"]))
				if near_hub_chef then
					local chef = hub_handles["hub_food_ob"]
					queue_spawn("obj", JobsCat.MODELS.PROP_FOOD_BAG, rp.x + 1.1, rp.y + 0.6, rp.z + 0.2, rp.h, function(bag: string)
						if active ~= sh then delete_entity_safe(bag); return end
						sh.spawning_target = false; sh.carry_prop = bag
						ncall("OBJECT::PLACE_OBJECT_ON_GROUND_PROPERLY", "h,b,b->b", bag, false, false)
						local fid = "job_food_pickup"
						sh.focus_id = fid
						Focus.register({
							id = fid, entity = bag, is_object = true, name = "Hot Food Order", role = rp.name, max_dist = 5.5,
							actions = function()
								return {
									{
										label = "Pick Up Hot Bag: " .. (sh.order_item or "Food Order"),
										on_press = function()
											if active ~= sh or sh.dropoff == nil then return end
											Talk.speak(chef, "Chef Sofia", "hotel_motel", "greet", "Fresh off the grill — rush it to " .. (sh.rider_name or "the customer") .. "!", 3200)
											Focus.unregister(fid); sh.focus_id = nil
											delete_entity_safe(sh.carry_prop); sh.carry_prop = nil
											attach_hand_prop(sh, JobsCat.MODELS.PROP_FOOD_BAG, 0.10, 0.04, -0.06)
											sh.phase = "transit"
											sh.timer = 150.0
											set_gps(sh.dropoff.x, sh.dropoff.y, sh.dropoff.z)
											notice("Hot Bag Collected", "Deliver " .. (sh.order_item or "order") .. " to " .. sh.dropoff.name .. " while it's hot!")
										end,
									},
								}
							end,
						})
					end)
				else
					queue_spawn("ped", JobsCat.MODELS.PED_FOOD, rp.x + 1.4, rp.y + 0.8, rp.z, rp.h, function(chef: string)
						if active ~= sh then delete_entity_safe(chef); return end
						sh.spawning_target = false; sh.target_ped = chef
						Talk.setup_living_npc(chef, Talk.SCENARIOS.COUNTER, rp.h)
						local fid = "job_food_pickup"
						sh.focus_id = fid
						Focus.register({
							id = fid, entity = chef, name = "Kitchen Staff", role = rp.name, max_dist = 5.5,
							actions = function()
								return {
									{
										label = "Pick Up Hot Bag: " .. (sh.order_item or "Food Order"),
										on_press = function()
											if active ~= sh or sh.dropoff == nil then return end
											Talk.speak(chef, "Kitchen Staff", "hotel_motel", "greet", "Fresh off the grill — rush it to " .. (sh.rider_name or "the customer") .. "!", 3200)
											Focus.unregister(fid); sh.focus_id = nil
											delete_entity_safe(sh.target_ped); sh.target_ped = nil
											attach_hand_prop(sh, JobsCat.MODELS.PROP_FOOD_BAG, 0.10, 0.04, -0.06)
											sh.phase = "transit"
											sh.timer = 150.0
											set_gps(sh.dropoff.x, sh.dropoff.y, sh.dropoff.z)
											notice("Hot Bag Collected", "Deliver " .. (sh.order_item or "order") .. " to " .. sh.dropoff.name .. " while it's hot!")
										end,
									},
								}
							end,
						})
					end)
				end
			end
		elseif sh.phase == "transit" and sh.dropoff ~= nil then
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
										Talk.speak(cp, sh.rider_name or "Customer", "hotel_motel", "bye",
											if hot then "Still piping hot! Best courier in Leonida — solid tip!" else "Finally! Thanks anyway.", 3200)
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
		end
		return
	end

	-- 6. EMS AMBULANCE (CPR Anim -> Wait for `IS_PED_IN_VEHICLE` Boarding -> ER Transit!)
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
										-- Real CPR / revive scripted animation!
										play_scripted_anim(ped, DICT_CPR_REVIVE, CLIP_REVIVE, 2600)
										Focus.unregister(fid); sh.focus_id = nil
										sh.phase = "cpr"
										sh.timer = 2.4
										notice("Performing CPR", "Stabilizing patient on scene...")
									end,
								},
							}
						end,
					})
				end)
			end
		elseif sh.phase == "cpr" and exists(sh.target_ped) then
			sh.timer -= dt
			if sh.timer <= 0 then
				local pat = sh.target_ped :: string
				-- Verified 1.0.2.1 signatures: CLEAR_PED_TASKS_IMMEDIATELY "h,b,b->", SET_ENTITY_HEALTH "h,i32,h,b,b->", TASK_ENTER_VEHICLE 6-arg!
				ncall("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", pat, false, false)
				ncall("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", pat, 200, NO_ENTITY, false, false)
				Talk.speak(pat, "Patient", "hotel_motel", "bye", "Oh thank God... Help me into the ambulance, please!", 3400)
				local amb = if exists(sh.work_veh) then sh.work_veh else get_player_veh()
				if amb ~= nil and exists(amb) then
					ncall("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", pat, amb, 12000, 2, 1.4, 1)
				end
				sh.phase = "boarding"
				sh.timer = 0.0
				notice("Patient Stabilized", "Wait for the patient to board your ambulance before rolling to ER!")
			end
		elseif sh.phase == "boarding" and exists(sh.target_ped) and sh.dropoff ~= nil then
			sh.timer += dt
			local amb = get_player_veh() or sh.work_veh
			local boarded = if amb ~= nil and exists(amb)
				then (ncall("PED::IS_PED_IN_VEHICLE", "h,h,b->b", sh.target_ped, amb, false) == true)
				else false
			if boarded then
				sh.work_veh = amb
				sh.phase = "transit"
				set_gps(sh.dropoff.x, sh.dropoff.y, sh.dropoff.z)
				notice("Patient Aboard Ambulance", "Code 3 to Vice City General Hospital ER Bay!")
			elseif amb ~= nil and exists(amb) and sh.timer >= 3.0 and sh.timer < 3.2 then
				ncall("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", sh.target_ped, amb, 10000, 2, 1.6, 1)
			elseif amb ~= nil and exists(amb) and sh.timer > 10.5 then
				-- Safety fallback only if navmesh blocked beside ambulance
				local vx, vy = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", amb, true)
				local tx, ty = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", sh.target_ped, true)
				if vx and vy and tx and ty and dist2d(vx, vy, tx, ty) < 16.0 then
					ncall("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", sh.target_ped, amb, 2)
				else
					sh.timer = 4.0
					notice("Bring Ambulance Closer", "Pull your ambulance beside the patient so they can board!")
				end
			end
		elseif sh.phase == "transit" and sh.dropoff ~= nil and dist2d(px, py, sh.dropoff.x, sh.dropoff.y) < 18.0 then
			local amb = get_player_veh() or sh.work_veh
			local patient_in = exists(sh.target_ped) and amb ~= nil and exists(amb)
				and (ncall("PED::IS_PED_IN_VEHICLE", "h,h,b->b", sh.target_ped, amb, false) == true)
			if not patient_in and exists(sh.target_ped) then
				local tx, ty = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", sh.target_ped, true)
				patient_in = (tx ~= nil and ty ~= nil and dist2d(tx, ty, sh.dropoff.x, sh.dropoff.y) < 25.0)
			end
			if patient_in then
				local pay = award_job("ambulance", 480, 300, "EMS rescue & ER transport completed!")
				sh.tasks_done_shift += 1; sh.shift_earned += pay
				cleanup_task_entities(sh); sh.phase = "waiting"; sh.cooldown = 5.0
			else
				notice("Patient Not Aboard", "You left the patient behind! Return and load them into your ambulance.")
				sh.phase = "boarding"; sh.timer = 0.0
			end
		end
		return
	end

	-- 7. VCPD POLICE OFFICER (Hands Up + Cuff -> Escort Into Patrol Car -> Drive to VCPD Booking!)
	if sh.job_id == "police" then
		if sh.phase == "pickup" and sh.pickup ~= nil then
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
									label = "Order Hands Up & Cuff Suspect",
									on_press = function()
										if active ~= sh or sh.dropoff == nil then return end
										-- Verified 3-arg CLEAR_PED_TASKS_IMMEDIATELY + 3-arg SET_ENABLE_HANDCUFFS!
										ncall("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", susp, false, false)
										ncall("TASK::TASK_HANDS_UP", "h,i32,h,i32,b->", susp, 6000, ped, -1, false)
										ncall("PED::SET_ENABLE_HANDCUFFS", "h,b,b->", susp, true, false)
										Talk.speak(susp, "Suspect", "street_auto", "bye", "Okay officer, don't shoot! Hands are up!", 3000)
										Focus.unregister(fid); sh.focus_id = nil
										-- Escort cuffed suspect into patrol car backseat!
										sh.phase = "escort"
										sh.timer = 0.0
										notice("Suspect Cuffed", "Walk to your patrol car — suspect is cuffed and following for VCPD Booking!")
									end,
								},
								{
									label = "Issue Citation & Release",
									on_press = function()
										if active ~= sh then return end
										play_work_scenario(ped, Talk.SCENARIOS.CLIPBOARD, 1800)
										Talk.speak(susp, "Driver", "hotel_motel", "bye", "Fine, write the ticket... I'll slow down.", 2800)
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
		elseif sh.phase == "escort" and exists(sh.target_ped) and sh.dropoff ~= nil then
			sh.timer += dt
			local susp = sh.target_ped :: string
			local pv = get_player_veh() or sh.work_veh
			if pv ~= nil and exists(pv) then
				local in_car = ncall("PED::IS_PED_IN_VEHICLE", "h,h,b->b", susp, pv, false) == true
				if in_car then
					sh.work_veh = pv
					sh.phase = "booking"
					set_gps(sh.dropoff.x, sh.dropoff.y, sh.dropoff.z)
					notice("Suspect Secured in Backseat", "Transport suspect to VCPD Downtown Booking!")
				elseif sh.timer >= 2.2 then
					sh.timer = 0.0
					local vx, vy = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", pv, true)
					local sx, sy = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", susp, true)
					if vx and vy and sx and sy and dist2d(vx, vy, sx, sy) < 16.0 then
						ncall("TASK::TASK_ENTER_VEHICLE", "h,h,i32,i32,f32,i32->", susp, pv, 9000, 2, 1.3, 1)
					else
						ncall("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY", "h,h,v3,f32,i32,f32,u64,u64,b,u64,b->",
							susp, ped, 0.0, -1.6, 0.0, 1.5, -1, 1.4, 0, 0, true, 0, false)
					end
				end
			elseif sh.timer >= 2.0 then
				sh.timer = 0.0
				ncall("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY", "h,h,v3,f32,i32,f32,u64,u64,b,u64,b->",
					susp, ped, 0.0, -1.6, 0.0, 1.5, -1, 1.4, 0, 0, true, 0, false)
			end
		elseif sh.phase == "booking" and sh.dropoff ~= nil and dist2d(px, py, sh.dropoff.x, sh.dropoff.y) < 18.0 then
			if not exists(sh.target_ped) or ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", sh.target_ped, false) == true then
				notice("Booking Cancelled", "Suspect did not survive custody — incident logged, awaiting next VCPD callout.")
				cleanup_task_entities(sh); sh.phase = "waiting"; sh.cooldown = 5.0
				return
			end
			local pv = get_player_veh() or sh.work_veh
			local susp_in_car = pv ~= nil and exists(pv)
				and (ncall("PED::IS_PED_IN_VEHICLE", "h,h,b->b", sh.target_ped, pv, false) == true)
			local susp_at_precinct = false
			local sx, sy = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", sh.target_ped, true)
			if sx and sy and dist2d(sx, sy, sh.dropoff.x, sh.dropoff.y) <= 24.0 then
				susp_at_precinct = true
			end
			if not (susp_in_car or susp_at_precinct) then
				notice("Suspect Not Present", "Return for your cuffed suspect and bring them to VCPD Booking!")
				sh.phase = "escort"; sh.timer = 0.0
				if sx and sy then set_gps(sx, sy, pz) end
				return
			end
			if susp_in_car and pv ~= nil then
				ncall("TASK::TASK_LEAVE_VEHICLE", "h,h,i32,h,u64,i32->", sh.target_ped, pv, 0, NO_ENTITY, 0, 0)
			end
			local pay = award_job("police", 560, 380, "VCPD suspect booked at precinct (" .. (sh.police_call_type or "callout") .. ")")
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
										local tow = get_player_veh() or sh.work_veh
										if not exists(tow) then
											notice("Tow Truck Required", "Bring Buddy's Tow Truck beside the stranded vehicle first!")
											return
										end
										local ok_t = pcall(vise.native.call, "VEHICLE::_ATTACH_ENTITY_TO_TOW_TRUCK", "h,h,b,f32,f32,f32->", tow, tv, false, 0.0, 0.0, 0.0)
										if not ok_t then
											ncall("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->", tv, tow, 0, 0.0, -5.8, 0.45, 0.14, 0.0, 0.0, false, false, false, false, 2)
										end
										sh.work_veh = tow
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

	-- 9. ARMORED VAULT CASH COURIER (Stockade check + briefcase prop + verified 6-arg TASK_COMBAT_PED!)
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
								label = if is_final then "Deliver Sealed Vault Manifest" else "Load Sealed Cash Cases into Stockade",
								on_press = function()
									if active ~= sh then return end
									if not is_stockade_nearby(px, py, sh) then
										Talk.speak(guard, "Vault Officer", "hotel_motel", "bye", "Protocol requires the Stockade armored truck parked right here before we open the vault!", 3800)
										notice("Stockade Required", "Park your Stockade armored truck within 30m of the vault stop!")
										return
									end
									play_work_scenario(ped, Talk.SCENARIOS.CLIPBOARD, 1600)
									Talk.speak(guard, "Vault Officer", "hotel_motel", "bye",
										if is_final then "All seals intact! Signing off the armored manifest now." else "Cases loaded in the Stockade — stay sharp on the next leg.", 3500)
									if is_final then
										local pay = award_job("armored_courier", 850, 550, "Full Armored Vault Route Delivered!")
										sh.tasks_done_shift += 1; sh.shift_earned += pay; sh.armored_stop_idx = 1
										cleanup_task_entities(sh); sh.phase = "waiting"; sh.cooldown = 5.0
									else
										attach_hand_prop(sh, JobsCat.MODELS.PROP_BRIEFCASE, 0.08, 0.02, -0.05)
										local leg = award_job("armored_courier", 260, 90, "Vault pickup secured: " .. stop_pt.name)
										sh.shift_earned += leg; sh.armored_stop_idx += 1
										if math.random(1, 100) <= 40 then
											queue_spawn("ped", JobsCat.MODELS.PED_SUSPECT_1, px + 18.0, py + 12.0, pz, 0.0, function(amb: string)
												if active ~= sh then delete_entity_safe(amb); return end
												ncall("WEAPON::_GIVE_WEAPON_COLLECTION_TO_PED", "h,u32,u32->", amb, vise.joaat("WEAPON_PISTOL"), 64)
												-- Verified 6-arg GTA VI 1.0.2.1 TASK_COMBAT_PED!
												ncall("TASK::TASK_COMBAT_PED", "h,h,u32,i32,i32,i32->", amb, ped, 0, 16, 0, 0)
												table.insert(sh.extra_peds, amb)
												notice("Ambush!", "Armed crew trying to hit your Stockade — fight them off or gun it!")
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

	-- 10. OCEAN BEACH LIFEGUARD & VIP BAY CHARTER (Boat boarding OR active swimmer escort to shore!)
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
										label = "Rescue Swimmer & Bring to Shore",
										on_press = function()
											if active ~= sh or sh.dropoff == nil then return end
											Talk.speak(sw, "Swimmer", "hotel_motel", "bye", "Thank you!! The rip current pulled me past the sandbar!", 3200)
											Focus.unregister(fid); sh.focus_id = nil
											local v = get_player_veh()
											if v ~= nil then
												ncall("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", sw, v, 0)
												sh.lifeguard_escort = false
												notice("Swimmer Aboard Craft", "Pilot safely back to Ocean Beach shoreline!")
											else
												-- Swimming rescue: swimmer actively follows lifeguard all the way to shore!
												sh.lifeguard_escort = true
												sh.timer = 0.0
												ncall("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY", "h,h,v3,f32,i32,f32,u64,u64,b,u64,b->",
													sw, ped, 0.0, -1.8, 0.0, 2.2, -1, 1.5, 0, 0, true, 0, false)
												notice("Escorting Swimmer", "Swim back to Ocean Beach Watch Sand — keep the swimmer right beside you!")
											end
											sh.phase = "transit"
											set_gps(sh.dropoff.x, sh.dropoff.y, sh.dropoff.z)
										end,
									},
								}
							end,
						})
					end)
				end
			elseif sh.phase == "transit" and sh.dropoff ~= nil then
				if sh.lifeguard_escort and exists(sh.target_ped) then
					sh.timer += dt
					if sh.timer >= 1.8 then
						sh.timer = 0.0
						ncall("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY", "h,h,v3,f32,i32,f32,u64,u64,b,u64,b->",
							sh.target_ped, ped, 0.0, -1.8, 0.0, 2.4, -1, 1.5, 0, 0, true, 0, false)
					end
				end
				if dist2d(px, py, sh.dropoff.x, sh.dropoff.y) < 28.0 then
					-- Verify swimmer actually made it back to shore (aboard craft or escorted within 24m!)
					local arrived = false
					if exists(sh.target_ped) then
						local sx, sy = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", sh.target_ped, true)
						if sx and sy and dist2d(sx, sy, sh.dropoff.x, sh.dropoff.y) < 36.0 then
							arrived = true
						end
					end
					if arrived then
						local pay = award_job("lifeguard", 460, 290, "Ocean Beach rip-current swimmer rescued!")
						sh.tasks_done_shift += 1; sh.shift_earned += pay
						cleanup_task_entities(sh); sh.phase = "waiting"; sh.cooldown = 4.5
					elseif sh.lifeguard_escort then
						notice("Wait for Swimmer", "Stay close so the swimmer reaches the beach safely with you!")
					end
				end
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

	if ok_gui and type(GameUI) == "table" and type(GameUI.update) == "function" then
		pcall(GameUI.update)
	end
	tick_spawn_queue(step)
	tick_uniform_jobs(step)
	npc_cast:tick(step)
	Focus.tick(step, menu_active)
	Talk.tick(step)

	if not G.is_story_mode() then return end

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, false)
	if not (px and py and pz) then return end

	-- Natural in-vehicle service clock-in notification when boarding a Taxi/Ambulance/Police/Tow/Stockade
	if active == nil then
		local pv = get_player_veh()
		if pv ~= nil then
			if pv ~= last_service_veh_prompted then
				local svc = SERVICE_VEH_TO_JOB[entity_model_str(pv)]
				if svc ~= nil then
					last_service_veh_prompted = pv
					notice(svc.label .. " Ready", "Press [J] or LB + D-Pad Up to clock in directly for " .. svc.label .. " dispatch!")
				end
			end
		else
			last_service_veh_prompted = nil
		end
	end

	-- Verified `vise.input.is_key_down(KEY_J)` + true `LB + INPUT_FRONTEND_UP`!
	if not menu_active and not G.is_other_ui_active("jobs_dispatch") then
		local k_j = vise.input ~= nil and vise.input.is_key_down ~= nil and vise.input.is_key_down(KEY_J) == true
		if k_j and not j_held then open_dispatch_page(1) end
		j_held = k_j

		local lb = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INPUT_COVER) == true
		local dup = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INPUT_DPAD_UP) == true
		local chord = lb and dup
		if chord and not chord_held then open_dispatch_page(1) end
		chord_held = chord
	end

	hub_scan_accum += step
	if hub_scan_accum >= 1.2 then
		hub_scan_accum = 0.0
		tick_hubs_and_vehicles(px, py)
	end

	if active ~= nil then
		tick_active_shift(step, ped :: string, px, py, pz)
	end
end)

vise.on_unload(function(why: string)
	if why == "shutdown" then return end
	end_shift(true)
	if active_menu_owner ~= nil then G.ui_release(active_menu_owner); active_menu_owner = nil end
	menu_active = false
	for hid, v in pairs(hub_vehs) do
		delete_entity_safe(v)
		hub_vehs[hid] = nil
	end
	for _, hdef in ipairs(JobsCat.HUBS) do
		Talk.release_venue_props("job_" .. hdef.id)
	end
	pcall(function() npc_cast:cleanup() end)
	G.ui_release("jobs_dispatch")
	Focus.clear_all()
end)

vise.log("[ViceFix] leonida_jobs.luau loaded — 10 interactive Leonida professions + RydeMe Dispatch online!")
