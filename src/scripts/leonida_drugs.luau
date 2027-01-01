--!strict
-- Leonida Street Substances, World Drug-Bag Stashing, Animated Consumption,
-- Tolerance, Full Addiction & 1-Week Abstinence Withdrawal (`scripts/leonida_drugs.luau`)
--
-- List 5 Drug System — 100% Native World Immersion (Zero Invented Overlays!):
--   * Buy & resell with real story buyers (live-adopted Tyrone Russo, Dook, cartel & street buyers)
--     + 3 regional plugs honoring real `active_hours` schedules (resale ALWAYS strictly below buy price!).
--   * Focus ANY real in-world GTA VI drug bag (`prop_am_com_drugs_*`) with LT/RMB to pinch small
--     doses into your Personal Stash (playing Rockstar's `drugs@to_pocket` animation AND scaling
--     the bag's real in-game loot payout via `ENTITY::_GET_LEFTOVER_LOOT_CASH_AMOUNT` /
--     `ENTITY::_SET_LOOT_CASH_AMOUNT` proportionally — zero infinite-payout exploit!).
--   * Registers usable Personal Stash doses in VISE's native wheel item catalog (`vise.item.register_wheel_item`
--     + `VISE::_GIVE_ITEM_TO_PED`) alongside rock-solid 2-arg `GameUI.menu` Stash access (`[K]` / `LB+Down`).
--   * Fully animated in-world usage (`cocaine_bump`, `smoke@cigarette`, `take@pills`, AND genuine
--     `ambient@iteminteraction@drink@coffeetogocup@...` + `prop_am_drinkable_lean_cup_01a` for Lean!)
--     with async tracked hand-attached props (`PED::GET_PED_BONE_INDEX(ped, 57005)`).
--   * Verified 1.0.2.1 native signatures (`SET_ENTITY_HEALTH` 5-arg, `GET_PLAYER_WANTED_LEVEL` handle,
--     `PLAYER::_CHANGE_PED_SPECIAL_ABILITY_METER` 5-arg), monotonic year-aware clock (no 48h sleep freeze!),
--     and full restoration of base max HP & `1.0x` stamina recovery upon 1-week clean recovery!

local UI = require("ui_kit")
local World = require("world_helpers")
local NpcDirector = require("npc_director")
local Talk = require("leonida_npc_talk")
local Focus = require("leonida_npc_focus")
local G = require("leonida_ui")
local Discovery = require("leonida_discovery")
local Cat = require("leonida_drugs_catalog")

local ok_gui, GameUI = pcall(function()
	return require("game_ui")
end)

local NO_ENTITY = string.rep("\0", 16)
local WALLET = 0x96F2DE61
local BUCKME = 0x545AA73A
local LUCIA_HASH = "0x0D55AC9A19F4487A" -- vise-validate: model-hash
local CAMERA_TYPE = vise.joaat("DEFAULT_SCRIPTED_CAMERA")
local ROT_ZYX = 2
local BONE_R_HAND = 57005

-- Verified GTA VI 1.0.2.1 drug animations (including dedicated double-cup drinking anim for Lean!)
local DICT_COKE_BUMP    = vise.joaat("scripted@non_interactive_events@drugs@cocaine_bump")
local DICT_POCKET_M     = vise.joaat("gameplay@sports@fishing@shore@unhook@item@drugs@to_pocket")
local DICT_POCKET_F     = vise.joaat("gameplay@sports@fishing@shore_female@unhook@item@drugs@to_pocket")
local DICT_PILLS_M      = vise.joaat("ambient@iteminteraction@take@pills@male@slow@rh")
local DICT_PILLS_F      = vise.joaat("ambient@iteminteraction@scenarios@lean@rail@front@take@pills@righthand@storyped@female")
local DICT_SMOKE_M      = vise.joaat("ambient@iteminteraction@scenarios@lean@rail@front@smoke@cigarette@righthand@storyped@male")
local DICT_SMOKE_F      = vise.joaat("ambient@iteminteraction@scenarios@lean@rail@front@smoke@cigarette@righthand@storyped@female")
local DICT_DRINK_M      = vise.joaat("ambient@iteminteraction@drink@coffeetogocup@righthand@male@storyped@mid")
local DICT_DRINK_F      = vise.joaat("ambient@iteminteraction@drink@coffeetogocup@righthand@female@storyped@mid")
local CLIP_BASE         = vise.joaat("base")
local CLIP_TAKE_PILLS   = vise.joaat("take_pills")
local SCEN_DRINK_CUP    = 0x68AA60CB -- verified 1.0.2.1 drink scenario fallback

-- Verified street loiter scenario (uses `Talk.SCENARIOS.LEAN_PHONE` if present, else verified `ARMS_CROSSED`!)
local SCEN_PLUG_IDLE: number = (Talk.SCENARIOS and (Talk.SCENARIOS :: any).LEAN_PHONE) or Talk.SCENARIOS.ARMS_CROSSED

-- Personal Stash Quick-Access (`[K]` via `vise.input.is_key_down`, or `LB + D-Pad Down`)
local INP_STASH_KEY     = 0x4B -- 'K' on KBM
local INP_PAD_LB        = vise.joaat("INPUT_FRONTEND_LB")
local INP_PAD_DPAD_DOWN = 0x05CA7C52 -- INPUT_FRONTEND_DOWN (Jobs fixed to true INPUT_FRONTEND_UP — zero collision!)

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

local function dist3(x1: number, y1: number, z1: number, x2: number, y2: number, z2: number): number
	local dx, dy, dz = x1 - x2, y1 - y2, z1 - z2
	return math.sqrt(dx * dx + dy * dy + dz * dz)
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

local function pay_player(amount: number)
	if amount <= 0 then return end
	ncall("VISE::_ADD_CASH", "u32,i64->i64", WALLET, amount)
end

local function notice(title: string, body: string)
	if ok_gui and type(GameUI) == "table" and type(GameUI.notice) == "function" then
		pcall(GameUI.notice, "tip", title, body, { seconds = 5 })
	end
end

local function play_snd(name: string)
	if UI.hooks and UI.hooks.sound then pcall(UI.hooks.sound, name) end
end

local function delete_ent_safe(h: string?)
	if h == nil or not exists(h) then return end
	ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
	ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false)
	ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", h, 0.0, 0.0, -380.0, false, false, false, 0.0)
	ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", h)
end

-- Monotonic year-aware absolute hours & day index (ZERO 48h sleep freeze or year-wrap bug!)
local function get_clock_abs_day(): number
	local yr = ncall("CLOCK::GET_CLOCK_YEAR", "->i32") or 2026
	local mo = ncall("CLOCK::GET_CLOCK_MONTH", "->i32") or 1
	local dom = ncall("CLOCK::GET_CLOCK_DAY_OF_MONTH", "->i32") or 1
	return (yr * 372) + (mo * 31) + dom
end

local function get_clock_abs_hours(): number
	local day = get_clock_abs_day()
	local hr = ncall("CLOCK::GET_CLOCK_HOURS", "->i32") or 12
	local mn = ncall("CLOCK::GET_CLOCK_MINUTES", "->i32") or 0
	return (day * 24.0) + hr + (mn / 60.0)
end

local function is_dealer_active_now(dl: Cat.DealerSite): boolean
	local hr = ncall("CLOCK::GET_CLOCK_HOURS", "->i32") or 12
	local s = dl.active_hours[1]
	local e = dl.active_hours[2]
	if s <= e then
		return hr >= s and hr < e
	else
		return hr >= s or hr < e
	end
end

-- ============================================================================
-- Native VISE Wheel Item Integration (`vise.item.register_wheel_item` + active-use hook + inventory removal!)
-- ============================================================================
local UNARMED_HASH = vise.joaat("WEAPON_UNARMED")
local WHEEL_TEMPLATE_CANDIDATES = {
	vise.joaat("weaponspec_consumable_cigarette_default"),
	vise.joaat("weaponspec_item_cigarette_default"),
	vise.joaat("weaponspec_consumable_cigar_default"),
	vise.joaat("weaponspec_consumable_pills_default"),
	vise.joaat("weaponspec_tool_flashlight_default"),
}
local wheel_items_registered = false
local wheel_item_hashes: { [string]: number } = {}
local wheel_hash_to_drug: { [number]: string } = {}
local wheel_reconciled_who: string? = nil
local wheel_reconciled_ped: string? = nil

local function try_register_wheel_doses()
	if wheel_items_registered then return end
	local item_api = (vise :: any).item
	if type(item_api) ~= "table" or type(item_api.is_available) ~= "function" or type(item_api.register_wheel_item) ~= "function" then
		return
	end
	local ok_av, avail = pcall(item_api.is_available)
	if not (ok_av and avail == true) then return end
	wheel_items_registered = true
	for _, d in ipairs(Cat.DRUGS) do
		local id_name = "ITEM_VF_DOSE_" .. string.upper(d.id)
		local ih = vise.joaat(id_name)
		local ok_r = false
		if type(item_api.is_registered) == "function" then
			local ok_chk, already = pcall(item_api.is_registered, id_name)
			if ok_chk and already == true then ok_r = true end
		end
		if not ok_r then
			-- Prefer genuine consumable/non-camera wheel template if present in live 1.0.2.1 wheel catalog
			for _, tmpl in ipairs(WHEEL_TEMPLATE_CANDIDATES) do
				local call_ok, reg_ok = pcall(item_api.register_wheel_item, {
					item_id = ih,
					name = d.street_name,
					template_id = tmpl,
				})
				if call_ok and reg_ok == true then
					ok_r = true
					break
				end
			end
		end
		if not ok_r then
			local call_ok, reg_ok = pcall(item_api.register_wheel_item, { item_id = ih, name = d.street_name })
			ok_r = (call_ok and reg_ok == true)
		end
		if ok_r then
			wheel_item_hashes[d.id] = ih
			wheel_hash_to_drug[ih] = d.id
		end
	end
end

local function remove_wheel_item(ped: string, drug_id: string)
	local ih = wheel_item_hashes[drug_id]
	if ih == nil or not exists(ped) then return end
	local inv_id = ncall("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED", "h->i32", ped)
	if type(inv_id) ~= "number" or inv_id == 0 or inv_id == -1 then return end
	local root_guid = buffer.create(32)
	local item_guid = buffer.create(32)
	ncall("INVENTORY::_INVENTORY_GET_CHARACTER_ROOT_GUID", "i32,buf->", inv_id, root_guid)
	local found = ncall("INVENTORY::INVENTORY_GET_GUID_FROM_ITEMID", "i32,buf,u32,u32,buf->b", inv_id, root_guid, ih, 0, item_guid)
	if found == true then
		ncall("INVENTORY::_REMOVE_INVENTORY_ITEM_BY_GUID", "i32,buf->b", inv_id, item_guid)
	end
end

local function sync_wheel_dose(ped: string, drug_id: string, delta: number, new_total: number?)
	try_register_wheel_doses()
	local ih = wheel_item_hashes[drug_id]
	if ih == nil or not exists(ped) then return end
	if delta > 0 then
		ncall("VISE::_GIVE_ITEM_TO_PED", "h,u32,i32->i32", ped, ih, delta)
	elseif delta < 0 then
		-- Remove stale wheel entry cleanly whenever consumed or sold; re-add exact remaining doses if > 0!
		remove_wheel_item(ped, drug_id)
		local rem = new_total or 0
		if rem > 0 then
			ncall("VISE::_GIVE_ITEM_TO_PED", "h,u32,i32->i32", ped, ih, rem)
		end
	end
end

-- ============================================================================
-- Non-Blocking Async VISE Tracked Object Spawn Queue (Hand-Attached Drug Props!)
-- ============================================================================
type PropSpawnJob = {
	model: string,
	x: number, y: number, z: number,
	t: number,
	req: number?,
	on_ready: (string) -> (),
}
local prop_queue: { PropSpawnJob } = {}

local function spawn_prop_async(model: string, x: number, y: number, z: number, on_ready: (string) -> ())
	ncall("STREAMING::REQUEST_MODEL", "u64,b->", model, false)
	table.insert(prop_queue, { model = model, x = x, y = y, z = z, t = 0.0, req = nil, on_ready = on_ready })
end

local function tick_prop_queue(dt: number)
	local i = 1
	while i <= #prop_queue do
		local j = prop_queue[i]
		j.t += dt
		local done = false
		if j.req == nil then
			if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", j.model) == true then
				local r = ncall("VISE::_CREATE_OBJECT_TRACKED", "u64,v3,b->u32", j.model, j.x, j.y, j.z, false)
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.model)
				if type(r) == "number" and r ~= 0 then j.req = r else done = true end
			elseif j.t >= 4.0 then
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.model)
				done = true
			end
		else
			local ok_r, res_code, ent = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", j.req)
			if ok_r and res_code == 2 and exists(ent) then
				ncall("VISE::_CREATE_RELEASE", "u32->b", j.req)
				ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ent, true, true)
				ncall("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", ent, false, false, false)
				pcall(j.on_ready, ent :: string)
				done = true
			elseif (ok_r and (res_code == 0 or res_code == 3)) or j.t >= 5.0 then
				ncall("VISE::_CREATE_RELEASE", "u32->b", j.req)
				done = true
			end
		end
		if done then table.remove(prop_queue, i) else i += 1 end
	end
end

-- ============================================================================
-- Per-Protagonist Persistent State (Jason & Lucia tracked independently!)
-- ============================================================================
type CharDrugState = {
	stash: { [string]: number }, -- drug_id -> small usable doses
	addiction: number,           -- 0..100
	addicted: boolean,           -- true once addiction hits 100 -> needs 168 in-game hours clean!
	clean_hours: number,         -- hours elapsed clean while addicted (0..168)
	binge_count: number,         -- rapid-use stack (decays over time)
	binge_decay_t: number,
	last_clock_h: number,
	last_day: number,
	base_max_hp: number,
	withdrawal_applied: boolean, -- tracks debuff cleanup on recovery!
}

local function default_char_state(): CharDrugState
	return {
		stash = {},
		addiction = 0.0,
		addicted = false,
		clean_hours = 0.0,
		binge_count = 0,
		binge_decay_t = 0.0,
		last_clock_h = -1.0,
		last_day = -1,
		base_max_hp = 200,
		withdrawal_applied = false,
	}
end

local state: { [string]: CharDrugState } = {
	jason = default_char_state(),
	lucia = default_char_state(),
}

do
	local saved = vise.storage.get("drugs_v1")
	if type(saved) == "table" then
		for _, who in ipairs({ "jason", "lucia" }) do
			local s = saved[who]
			if type(s) == "table" then
				local dst = state[who]
				if type(s.stash) == "table" then dst.stash = s.stash end
				dst.addiction = tonumber(s.addiction) or 0.0
				dst.addicted = s.addicted == true
				dst.clean_hours = tonumber(s.clean_hours) or 0.0
				dst.binge_count = tonumber(s.binge_count) or 0
				local ld = tonumber(s.last_day) or -1
				-- Migrate legacy day-of-month (1..31) cleanly so monotonic clock starts fresh
				dst.last_day = if ld > 0 and ld < 10000 then -1 else ld
				local lch = tonumber(s.last_clock_h) or -1.0
				dst.last_clock_h = if lch > 0 and lch < 100000 then -1.0 else lch
				dst.base_max_hp = math.max(200, tonumber(s.base_max_hp) or 200)
				dst.withdrawal_applied = (s.withdrawal_applied == true) or dst.addicted
			end
		end
	end
end

local function save_state()
	pcall(vise.storage.set, "drugs_v1", state)
end

local function total_stash_count(who: string): number
	local cs = state[who]
	if cs == nil then return 0 end
	local n = 0
	for _, c in pairs(cs.stash) do
		if type(c) == "number" and c > 0 then n += math.floor(c) end
	end
	return n
end

local function reconcile_wheel_with_stash(ped: string, who: "jason" | "lucia")
	try_register_wheel_doses()
	if not wheel_items_registered or not exists(ped) then return end
	local cs = state[who]
	if cs == nil or type(cs.stash) ~= "table" then return end
	for _, d in ipairs(Cat.DRUGS) do
		local q = cs.stash[d.id] or 0
		remove_wheel_item(ped, d.id)
		if q > 0 then
			local ih = wheel_item_hashes[d.id]
			if ih ~= nil then ncall("VISE::_GIVE_ITEM_TO_PED", "h,u32,i32->i32", ped, ih, q) end
		end
	end
	wheel_reconciled_who = who
	wheel_reconciled_ped = ped
end

-- ============================================================================
-- Active Drug High & Animated Hand-Prop Consumption State
-- ============================================================================
type ActiveHigh = {
	who: "jason" | "lucia",
	drug: Cat.DrugDef,
	remaining_s: number,
	eff_scale: number,  -- Diminishing return factor (1.0 -> 0.72 -> 0.45 -> 0.25)
	toll_scale: number, -- Escalating penalty factor (1.0 -> 1.45 -> 2.0 -> 2.65)
	temp_hp_applied: number,
}
local active_high: ActiveHigh? = nil

type UseCin = {
	who: "jason" | "lucia",
	drug: Cat.DrugDef,
	gen: number,
	timer: number,
	phase: string, -- "anim" | "kick"
	cam: number?,
	prop: string?,
	dict: number?,
}
local active_use: UseCin? = nil
local use_seq = 0

local function play_scripted_anim(ent: string, dict_hash: number, clip_hash: number, dur_ms: number)
	if not exists(ent) then return end
	local params = buffer.create(0x90)
	buffer.writeu32(params, 0x08, dict_hash)
	buffer.writeu32(params, 0x0C, clip_hash)
	buffer.writef32(params, 0x10, 0.0)
	buffer.writef32(params, 0x14, 1.0)
	buffer.writef32(params, 0x18, 1.0)
	buffer.writef32(params, 0x20, 0.20)
	buffer.writef32(params, 0x24, 0.25)
	buffer.writei32(params, 0x28, dur_ms)
	buffer.writef32(params, 0x50, -1.0)
	buffer.writeu8(params, 0x88, 0)
	ncall("TASK::PLAY_ENTITY_SCRIPTED_ANIM", "h,sbuf->", ent, params)
end

-- Verified 5-arg GTA VI 1.0.2.1 `ENTITY::SET_ENTITY_HEALTH` (`"h,i32,h,b,b->"`)!
local function apply_health_delta(ped: string, delta: number, min_floor: number)
	if not exists(ped) or delta == 0 then return end
	local hp = ncall("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped) or 150
	local mx = ncall("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", ped) or 200
	local nhp = math.clamp(math.floor(hp + delta + 0.5), min_floor, mx)
	ncall("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", ped, nhp, NO_ENTITY, false, false)
end

local function clear_active_high(apply_comedown: boolean)
	local ah = active_high
	if ah == nil then return end
	active_high = nil
	ncall("GRAPHICS::SET_TRANSITION_OUT_OF_TIMECYCLE_MODIFIER", "f32->", 3.0)
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) then
		ncall("PED::_RESET_PED_DRUNKNESS", "h->", ped)
		ncall("PED::_SET_STAMINA_RECHARGE_MULTIPLIER", "h,f32->", ped, 1.0)
		ncall("PED::_CLEAR_PED_MOVE_RATE_OVERRIDE", "h->", ped)
		ncall("PLAYER::_SET_AI_PLAYER_DEFENSE_MODIFIER_AGAINST_AI", "i32,f32->", 0, 1.0)
		if apply_comedown then
			local crash = math.floor(ah.drug.comedown_hp * ah.toll_scale - ah.temp_hp_applied)
			if crash < 0 then
				apply_health_delta(ped :: string, crash, 105)
				notice(ah.drug.name .. " Wearing Off", "The rush fades — you feel the crash hit your stamina and health.")
			end
		end
	end
end

local function finish_use_cin()
	local u = active_use
	if u == nil then return end
	active_use = nil
	if u.cam ~= nil then
		ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, true, 420, true, false, 0)
		ncall("CAMERA::DESTROY_CAM", "i32,b->", u.cam, false)
	end
	if u.prop ~= nil and exists(u.prop) then
		ncall("ENTITY::DETACH_ENTITY", "h,b,b->", u.prop, false, false)
		delete_ent_safe(u.prop)
	end
	if u.dict ~= nil then ncall("STREAMING::REMOVE_ANIM_DICT", "u32->", u.dict) end
	G.end_safe_scene("drug_use")
	G.ui_release("drug_use")
end

local function consume_stash_dose(drug_id: string)
	local drug = Cat.BY_ID[drug_id]
	if drug == nil or active_use ~= nil then return end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local who = current_protagonist()
	local cs = state[who]
	local qty = cs.stash[drug_id] or 0
	if qty <= 0 then
		notice("Personal Stash Empty", "No " .. drug.street_name .. " left in your stash.")
		return
	end

	local new_qty = qty - 1
	if new_qty <= 0 then cs.stash[drug_id] = nil else cs.stash[drug_id] = new_qty end
	sync_wheel_dose(ped :: string, drug_id, -1, math.max(0, new_qty))

	local bc = cs.binge_count
	local eff_scale = if bc <= 0 then 1.0 elseif bc == 1 then 0.72 elseif bc == 2 then 0.45 else 0.25
	local toll_scale = if bc <= 0 then 1.0 elseif bc == 1 then 1.45 elseif bc == 2 then 2.0 else 2.65
	cs.binge_count = math.min(6, bc + 1)
	cs.binge_decay_t = 240.0

	local add_delta = drug.addiction_gain * (1.0 + bc * 0.25)
	cs.addiction = math.min(100.0, cs.addiction + add_delta)
	if cs.addicted then
		cs.clean_hours = 0.0
		notice("Relapse", "Using again eased the shakes briefly, but reset your 7-day clean recovery.")
	elseif cs.addiction >= 100.0 then
		cs.addicted = true
		cs.clean_hours = 0.0
		local cname = if who == "lucia" then "Lucia" else "Jason"
		notice("DEPENDENCY DEVELOPED", cname .. " is now addicted. Stay clean for 1 full in-game week (168h) to recover — abstinence reduces max health by 10% and slows stamina recovery.")
	end
	save_state()

	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	local ph = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0.0
	local dict: number? = nil
	if drug.anim_kind == "snort" then
		dict = DICT_COKE_BUMP
	elseif drug.anim_kind == "smoke" then
		dict = if who == "lucia" then DICT_SMOKE_F else DICT_SMOKE_M
	elseif drug.anim_kind == "drink" then
		-- Dedicated Lean double-cup drinking animation!
		dict = if who == "lucia" then DICT_DRINK_F else DICT_DRINK_M
	else
		dict = if who == "lucia" then DICT_PILLS_F else DICT_PILLS_M
	end
	if dict ~= nil then ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", dict) end

	use_seq += 1
	local my_gen = use_seq

	-- Close-up cinematic camera framing (strictly radians!)
	local cam: number? = nil
	if px and py and pz and ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) ~= true then
		if G.ui_acquire("drug_use", "cinematic") then
			G.begin_safe_scene("drug_use", "scene")
			local fx, fy = -math.sin(ph), math.cos(ph)
			local cx = px + fx * 1.65 - fy * 0.55
			local cy = py + fy * 1.65 + fx * 0.55
			local cz = pz + 1.52
			local dx, dy, dz = px - cx, py - cy, (pz + 1.38) - cz
			local horiz = math.max(0.05, math.sqrt(dx * dx + dy * dy))
			local pitch, yaw = math.atan2(dz, horiz), math.atan2(-dx, dy)
			local c = ncall("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
				CAMERA_TYPE, cx, cy, cz, pitch, 0.0, yaw, 40.0, true, ROT_ZYX)
			if type(c) == "number" and c ~= 0 then
				cam = c
				ncall("CAMERA::SET_CAM_ACTIVE", "i32,b->", c, true)
				ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 360, true, false, 0)
			end
		end
	end

	-- Activate drug effect immediately (with working 5-arg SET_ENTITY_HEALTH!)
	if active_high ~= nil then clear_active_high(false) end
	local imm_hp = math.floor(drug.immediate_hp * (if drug.immediate_hp < 0 then toll_scale else eff_scale))
	local temp_bonus = math.floor(drug.temp_hp_bonus * eff_scale)
	if imm_hp ~= 0 then apply_health_delta(ped :: string, imm_hp, 108) end
	if temp_bonus > 0 then apply_health_delta(ped :: string, temp_bonus, 108) end

	ncall("GRAPHICS::SET_TRANSITION_TIMECYCLE_MODIFIER", "s,f32->", drug.timecycle, 2.2)
	ncall("GRAPHICS::SET_TIMECYCLE_MODIFIER_STRENGTH", "f32->", 0.48 * eff_scale + 0.18)
	if drug.drunk_level > 0 then
		ncall("PED::_ADD_PED_DRUNKNESS", "h,f32->", ped, drug.drunk_level * toll_scale)
	end

	active_high = {
		who = who,
		drug = drug,
		remaining_s = drug.duration_s * (0.65 + 0.35 * eff_scale),
		eff_scale = eff_scale,
		toll_scale = toll_scale,
		temp_hp_applied = temp_bonus,
	}

	active_use = {
		who = who,
		drug = drug,
		gen = my_gen,
		timer = 0.0,
		phase = "anim",
		cam = cam,
		prop = nil,
		dict = dict,
	}

	-- Async tracked drug prop attached cleanly to the protagonist's right hand (`SKEL_R_Hand = 57005`)!
	if px and py and pz then
		spawn_prop_async(drug.prop_hash, px, py, pz + 1.0, function(o: string)
			if active_use == nil or active_use.gen ~= my_gen or not exists(ped) then delete_ent_safe(o); return end
			active_use.prop = o
			local bone = ncall("PED::GET_PED_BONE_INDEX", "h,i32->i32", ped, BONE_R_HAND)
			if type(bone) ~= "number" or bone < 0 then bone = 0 end
			local ox, oy, oz = 0.08, 0.02, -0.02
			if drug.anim_kind == "drink" then ox, oy, oz = 0.10, 0.03, -0.03 end
			ncall("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->",
				o, ped, bone, ox, oy, oz, 0.0, 0.0, 0.0, false, false, false, false, 2)
		end)
	end

	play_snd("select")
	local tol_tag = if bc >= 2 then " (High Tolerance — reduced effect, harsher toll)" elseif bc == 1 then " (Tolerance building)" else ""
	notice(drug.street_name, drug.desc .. tol_tag)
end

-- ============================================================================
-- Safe Native 2-Arg `GameUI.menu` Interfaces (<= 12 rows, ZERO UI Deadlocks!)
-- ============================================================================
local active_menu_kind: string? = nil -- "stash" | "dealer"

local function open_menu_safe(owner: string, kind: string, rows: { any }, on_select: (number) -> ()): boolean
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return false end
	if G.is_other_ui_active(owner) or #rows == 0 then return false end
	if #rows > 12 then
		local t: { any } = {}
		for i = 1, 12 do t[i] = rows[i] end
		rows = t
	end
	if ncall("CAMERA::IS_CINEMATIC_IDLE_CAM_RENDERING", "->b") == true then
		ncall("CAMERA::_TRIGGER_CINEMATIC_CAM_EXIT", "->")
	end
	if not G.ui_acquire(owner, "menu") then return false end
	active_menu_kind = kind
	local ok_call, ok_open = pcall(GameUI.menu, rows, {
		highlight = 1,
		stay_open = false,
		on_select = function(idx: number)
			active_menu_kind = nil
			G.ui_release(owner)
			on_select(idx)
		end,
		on_cancel = function()
			active_menu_kind = nil
			G.ui_release(owner)
			play_snd("back")
		end,
	})
	if not (ok_call and ok_open == true) then
		active_menu_kind = nil
		G.ui_release(owner)
		return false
	end
	play_snd("select")
	return true
end

local function open_personal_stash_menu()
	local who = current_protagonist()
	local cs = state[who]
	local cname = if who == "lucia" then "Lucia" else "Jason"

	local status_str = if cs.addicted
		then string.format("%s · ADDICTED (Clean %.0f/168h — Withdrawal)", cname, cs.clean_hours)
		else string.format("%s · Tol %d · Dep %.0f%% (Resets Daily)", cname, cs.binge_count, cs.addiction)

	local choices: { any } = {
		{ text = status_str, enabled = false },
	}
	local entries: { { kind: string, drug_id: string } } = {
		{ kind = "noop", drug_id = "" },
	}
	for _, d in ipairs(Cat.DRUGS) do
		local q = cs.stash[d.id] or 0
		if q > 0 then
			table.insert(choices, string.format("Use %s  (%d doses)", d.street_name, q))
			table.insert(entries, { kind = "use", drug_id = d.id })
		end
	end
	if #entries == 1 then
		table.insert(choices, "Stash Empty — Buy from Plugs or LT-Focus any Drug Bag")
		table.insert(entries, { kind = "noop", drug_id = "" })
	end

	open_menu_safe("drug_stash", "stash", choices, function(idx: number)
		local ent = entries[idx]
		if ent ~= nil and ent.kind == "use" then
			consume_stash_dose(ent.drug_id)
		end
	end)
end

local function open_dealer_menu(mode: "buy" | "sell", dname: string, dped: string?, price_mult: number, sell_mult: number, stock: { string })
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	-- Verified 1.0.2.1 `"h->i32"` signature passing player ped handle!
	if (ncall("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", ped) or 0) > 0 then
		Talk.speak(dped, dname, "street_auto", "bye", "You can't do business with cops on your tail. Shake the heat first.", 3800)
		return
	end

	local who = current_protagonist()
	local cs = state[who]
	local choices: { any } = {}
	local entries: { { kind: string, drug_id: string, price: number } } = {}

	if mode == "buy" then
		for _, did in ipairs(stock) do
			local d = Cat.BY_ID[did]
			if d ~= nil then
				local p = Cat.buy_price(d, price_mult)
				local cur = cs.stash[did] or 0
				table.insert(choices, string.format("Buy %s — $%d  (%d/%d)", d.street_name, p, cur, d.max_carry))
				table.insert(entries, { kind = "buy", drug_id = did, price = p })
			end
		end
	else
		local grand = 0
		for _, d in ipairs(Cat.DRUGS) do
			local q = cs.stash[d.id] or 0
			if q > 0 then
				local sp = Cat.sell_price(d, sell_mult)
				grand += sp * q
				table.insert(choices, string.format("Sell %s (%d) — +$%d", d.street_name, q, sp * q))
				table.insert(entries, { kind = "sell_one", drug_id = d.id, price = sp * q })
			end
		end
		if #choices > 1 then
			table.insert(choices, 1, string.format("Sell Entire Personal Stash — +$%d", grand))
			table.insert(entries, 1, { kind = "sell_all", drug_id = "*", price = grand })
		elseif #choices == 0 then
			table.insert(choices, "No Personal Stash Doses Carried")
			table.insert(entries, { kind = "noop", drug_id = "", price = 0 })
		end
	end

	open_menu_safe("drug_dealer", "dealer", choices, function(idx: number)
		local ent = entries[idx]
		if ent == nil then return end
		local w = current_protagonist()
		local st = state[w]
		if st == nil then return end
		local cur_ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
		if ent.kind == "buy" then
			local d = Cat.BY_ID[ent.drug_id]
			if d == nil then return end
			local cur = st.stash[d.id] or 0
			if cur >= d.max_carry then
				Talk.speak(dped, dname, "street_auto", "bye", "Your pockets are already full of " .. d.name .. ".", 3200)
				return
			end
			if not charge_player(ent.price) then
				Talk.speak(dped, dname, "street_auto", "bye", "Need $" .. tostring(ent.price) .. " cash or BuckMe for that.", 3200)
				play_snd("back")
				return
			end
			st.stash[d.id] = cur + 1
			save_state()
			if exists(cur_ped) then sync_wheel_dose(cur_ped :: string, d.id, 1, cur + 1) end
			play_snd("select")
			Talk.speak(dped, dname, "street_auto", "buy", "There you go — " .. d.street_name .. ". Don't overdo it back-to-back.", 3500)
			notice("Added to Personal Stash", d.street_name .. " (" .. tostring(st.stash[d.id]) .. "/" .. tostring(d.max_carry) .. ") — Use from Weapon Wheel or [K] / LB+Down.")
		elseif ent.kind == "sell_one" then
			local q = st.stash[ent.drug_id] or 0
			if q > 0 then
				st.stash[ent.drug_id] = nil
				save_state()
				if exists(cur_ped) then sync_wheel_dose(cur_ped :: string, ent.drug_id, -q, 0) end
				pay_player(ent.price)
				play_snd("select")
				Talk.speak(dped, dname, "street_auto", "buy", "I'll take it off your hands — street buyback rate, $" .. tostring(ent.price) .. " cash.", 3600)
			end
		elseif ent.kind == "sell_all" then
			local sold_any = false
			for k, v in pairs(st.stash) do
				if type(v) == "number" and v > 0 then
					st.stash[k] = nil
					if exists(cur_ped) then sync_wheel_dose(cur_ped :: string, k, -v, 0) end
					sold_any = true
				end
			end
			if sold_any then
				save_state()
				pay_player(ent.price)
				play_snd("select")
				Talk.speak(dped, dname, "street_auto", "buy", "Cleaned out your whole pocket stash — $" .. tostring(ent.price) .. " cash.", 3600)
			end
		end
	end)
end

-- ============================================================================
-- Live In-World Drug Bag Scanning (`LT`/`RMB` Focus -> Pinch + Scale Real Loot!)
-- ============================================================================
local bag_remaining: { [string]: number } = {}    -- entity handle -> doses remaining (5..0)
local bag_initial_loot: { [string]: number } = {} -- entity handle -> original engine loot cash value
local active_bag_focus_id: string? = nil
local active_bag_handle: string? = nil
local pinch_anim_pending: { dict: number, t: number }? = nil

local function pinch_world_drug_bag(bag_ent: string, drug: Cat.DrugDef)
	if not exists(bag_ent) then return end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local who = current_protagonist()
	local cs = state[who]
	local cur = cs.stash[drug.id] or 0
	if cur >= drug.max_carry then
		notice("Personal Stash Full", "Already carrying max " .. drug.name .. " doses (" .. tostring(drug.max_carry) .. ").")
		return
	end

	-- Snapshot real engine loot cash value on first pinch (or grounded catalog base value)
	if bag_initial_loot[bag_ent] == nil then
		local eng_val = ncall("ENTITY::_GET_LEFTOVER_LOOT_CASH_AMOUNT", "h->i32", bag_ent)
		if type(eng_val) == "number" and eng_val > 0 then
			bag_initial_loot[bag_ent] = eng_val
		else
			bag_initial_loot[bag_ent] = Cat.BAG_BASE_LOOT_VALUE[drug.id] or 1000
		end
	end

	local rem = bag_remaining[bag_ent] or 5
	if rem <= 0 then return end
	rem -= 1
	bag_remaining[bag_ent] = rem
	cs.stash[drug.id] = cur + 1
	save_state()
	sync_wheel_dose(ped :: string, drug.id, 1, cur + 1)

	-- FIX EXPLOIT (`L5-24`): Scale the bag's REAL in-game engine loot payout proportionally via `ENTITY::_SET_LOOT_CASH_AMOUNT`!
	local scaled_loot = math.max(0, math.floor(bag_initial_loot[bag_ent] * (rem / 5.0) + 0.5))
	ncall("ENTITY::_SET_LOOT_CASH_AMOUNT", "h,i32->", bag_ent, scaled_loot)

	local dict = if who == "lucia" then DICT_POCKET_F else DICT_POCKET_M
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", dict)
	if ncall("STREAMING::HAS_ANIM_DICT_LOADED", "u32->b", dict) == true then
		play_scripted_anim(ped :: string, dict, CLIP_BASE, 1400)
	else
		pinch_anim_pending = { dict = dict, t = 0.0 }
	end
	play_snd("select")

	local pct = math.floor((rem / 5.0) * 100)
	if rem <= 0 then
		delete_ent_safe(bag_ent)
		bag_remaining[bag_ent] = nil
		bag_initial_loot[bag_ent] = nil
		if active_bag_focus_id ~= nil then
			Focus.unregister(active_bag_focus_id)
			active_bag_focus_id = nil
			active_bag_handle = nil
		end
		notice("Bag Emptied into Stash", "Pocketed the last dose of " .. drug.street_name .. " — bag is now empty.")
	else
		notice("Pinched Personal Dose",
			string.format("+1 %s in Personal Stash · Bag now %d%% full (loot value reduced to $%d).", drug.street_name, pct, scaled_loot))
	end
end

local function scan_world_drug_bags(px: number, py: number, pz: number)
	local best_ent: string? = nil
	local best_drug: Cat.DrugDef? = nil
	local best_d = 3.2

	for bh, drug in pairs(Cat.BAG_HASH_TO_DRUG) do
		for _, is_m in ipairs({ false, true }) do
			local obj = ncall("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", px, py, pz, 3.2, bh, 0, is_m)
			if exists(obj) then
				local ox, oy, oz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", obj, true)
				if ox and oy and oz then
					local d = dist3(px, py, pz, ox, oy, oz)
					if d < best_d then
						best_d = d
						best_ent = obj :: string
						best_drug = drug
					end
				end
			end
		end
	end

	if best_ent ~= nil and best_drug ~= nil then
		if active_bag_handle ~= best_ent then
			-- Pre-stream pocket animation dict the instant a drug bag enters Focus so the very first pinch animates!
			ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_POCKET_M)
			ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_POCKET_F)
			if active_bag_focus_id ~= nil then Focus.unregister(active_bag_focus_id) end
			active_bag_focus_id = "drug_world_bag"
			active_bag_handle = best_ent
			local drug_ref = best_drug
			local bag_ref = best_ent
			Focus.register({
				id = "drug_world_bag",
				entity = bag_ref,
				is_object = true,
				name = drug_ref.name .. " Bag",
				role = "Narcotics Package",
				max_dist = 3.5,
				actions = function(): { Focus.FocusAction }
					local rem = bag_remaining[bag_ref] or 5
					local pct = math.floor((rem / 5.0) * 100)
					return {
						{
							label = string.format("Pinch Personal Dose (%d%% left)", pct),
							on_press = function()
								pinch_world_drug_bag(bag_ref, drug_ref)
							end,
						},
					}
				end,
			})
			Discovery.trigger({
				id = "vicefix_drug_bag_pinch",
				kicker = "FIRST DISCOVERY  ·  PERSONAL STASH",
				title = "PINCH DOSES FROM DRUG BAGS",
				body = "Focus any narcotics bag with LT / RMB to pocket small usable doses into your Personal Stash. Each dose lowers the bag's remaining weight and resale value proportionally. Open your stash anytime with [K] or LB + D-Pad Down.",
				footer = "IN-WORLD ANIMATED USAGE  ·  TOLERANCE & ADDICTION",
				look_at = { x = px, y = py, z = pz },
			})
		end
	else
		if active_bag_focus_id ~= nil then
			Focus.unregister(active_bag_focus_id)
			active_bag_focus_id = nil
			active_bag_handle = nil
		end
	end
end

-- ============================================================================
-- Living Street Plugs (`active_hours` enforced!) & Expanded Street Buyer Adoption
-- ============================================================================
local npc_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })
local plug_spawned: { [string]: boolean } = {}
local plug_handles: { [string]: string } = {}
local story_buyer_focus_id: string? = nil
local story_buyer_ped: string? = nil
local con_deal_zone_focus_id: string? = nil
local con_deal_zone_key: string? = nil

local function register_dealer_focus(fid: string, dname: string, role: string, ped: string, price_mult: number, sell_mult: number, stock: { string }, greet_j: string, greet_l: string)
	if not exists(ped) then return end
	Focus.register({
		id = fid,
		entity = ped,
		name = dname,
		role = role,
		max_dist = 6.5,
		actions = function(): { Focus.FocusAction }
			local who = current_protagonist()
			local carried = total_stash_count(who)
			local acts: { Focus.FocusAction } = {
				{
					label = "Talk",
					on_press = function()
						Talk.speak(ped, dname, "street_auto", "greet", if who == "lucia" then greet_l else greet_j, 4200)
					end,
				},
				{
					label = "Buy Personal Doses",
					on_press = function()
						open_dealer_menu("buy", dname, ped, price_mult, sell_mult, stock)
					end,
				},
			}
			if carried > 0 then
				table.insert(acts, {
					label = string.format("Sell Personal Stash (%d)", carried),
					on_press = function()
						open_dealer_menu("sell", dname, ped, price_mult, sell_mult, stock)
					end,
				})
			end
			return acts
		end,
	})
end

local function scan_story_drug_buyers(px: number, py: number, pz: number)
	local pl = ncall("PLAYER::PLAYER_PED_ID", "->h")
	local found_ped: string? = nil
	local found_info: any = nil
	local best_d = 12.0

	for _, p in ipairs(World.get_all_peds()) do
		if exists(p) and p ~= pl and ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", p, false) ~= true then
			local is_ours = false
			for _, h in pairs(plug_handles) do if h == p then is_ours = true; break end end
			if not is_ours then
				local mdl = string.upper(tostring(ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", p) or ""))
				local info = Cat.STORY_BUYER_MODELS[mdl]
				if info ~= nil then
					local nx, ny, nz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", p, true)
					if nx and ny and nz then
						local d = dist3(px, py, pz, nx, ny, nz)
						if d < best_d then best_d = d; found_ped = p; found_info = info end
					end
				end
			end
		end
	end

	if found_ped ~= nil and found_info ~= nil then
		if story_buyer_ped ~= found_ped then
			if story_buyer_focus_id ~= nil then Focus.unregister(story_buyer_focus_id) end
			story_buyer_focus_id = "drug_story_buyer"
			story_buyer_ped = found_ped
			register_dealer_focus("drug_story_buyer", found_info.name, "Narcotics Contact", found_ped,
				found_info.price_mult, 0.66, found_info.stock,
				"Got fresh personal weight right here if you're buying, or unload your pocket stash.",
				"Fresh bags right here if you need personal doses, or sell back your pocket stash.")
		end
	elseif story_buyer_focus_id ~= nil then
		Focus.unregister(story_buyer_focus_id)
		story_buyer_focus_id = nil
		story_buyer_ped = nil
	end
end

-- Native GTA VI `con_deal` / `dealer_summon` resale & vehicle-trunk drop-off zone hook!
-- Whenever the player carries Personal Stash doses inside Tyrone's Suburbs North apartment zone
-- or any of the 9 native `dealer_summon` drop-off zones, LT-Focus registers `"Sell Personal Stash"`
-- directly on the player's nearby vehicle trunk (mirroring vanilla `con_deal` trunk sales) OR on the drop-off zone!
local function scan_con_deal_resale_zones(px: number, py: number, pz: number, who: "jason" | "lucia")
	local carried = total_stash_count(who)
	if carried <= 0 then
		if con_deal_zone_focus_id ~= nil then
			Focus.unregister(con_deal_zone_focus_id)
			con_deal_zone_focus_id = nil
			con_deal_zone_key = nil
		end
		return
	end

	local active_zone: Cat.ConDealZone? = nil
	for _, z in ipairs(Cat.CON_DEAL_ZONES) do
		local dx, dy = px - z.x, py - z.y
		if (dx * dx + dy * dy) <= (z.radius * z.radius) then
			active_zone = z
			break
		end
	end

	if active_zone == nil then
		if con_deal_zone_focus_id ~= nil then
			Focus.unregister(con_deal_zone_focus_id)
			con_deal_zone_focus_id = nil
			con_deal_zone_key = nil
		end
		return
	end

	-- Prefer anchoring Focus directly onto a nearby vehicle trunk (authentic `con_deal` trunk resale!)
	local trunk_veh: string? = nil
	if active_zone.allow_trunk then
		local best_d = 9.0
		for _, vh in ipairs(World.get_all_vehicles()) do
			if exists(vh) then
				local vx, vy, vz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", vh, true)
				if vx and vy and vz then
					local d = dist3(px, py, pz, vx, vy, vz)
					if d < best_d then
						best_d = d
						trunk_veh = vh
					end
				end
			end
		end
	end

	local key = active_zone.id .. ":" .. (trunk_veh or "zone")
	if con_deal_zone_key ~= key then
		if con_deal_zone_focus_id ~= nil then Focus.unregister(con_deal_zone_focus_id) end
		con_deal_zone_focus_id = "drug_con_deal_zone"
		con_deal_zone_key = key
		local zref = active_zone
		if trunk_veh ~= nil then
			Focus.register({
				id = "drug_con_deal_zone",
				entity = trunk_veh,
				is_object = true,
				name = zref.buyer_name,
				role = zref.name,
				max_dist = 7.0,
				actions = function(): { Focus.FocusAction }
					local w = current_protagonist()
					local cnt = total_stash_count(w)
					if cnt <= 0 then return {} end
					return { {
						label = string.format("Sell Personal Stash (%d)", cnt),
						on_press = function()
							open_dealer_menu("sell", zref.buyer_name, nil, 1.0, zref.sell_mult, zref.stock)
						end,
					} }
				end,
			})
		else
			local gz = local_ground_z(zref.x, zref.y, pz) or zref.z
			Focus.register({
				id = "drug_con_deal_zone",
				pos = { x = zref.x, y = zref.y, z = gz + 0.8 },
				name = zref.buyer_name,
				role = zref.name,
				max_dist = 14.0,
				actions = function(): { Focus.FocusAction }
					local w = current_protagonist()
					local cnt = total_stash_count(w)
					if cnt <= 0 then return {} end
					return { {
						label = string.format("Sell Personal Stash (%d)", cnt),
						on_press = function()
							open_dealer_menu("sell", zref.buyer_name, nil, 1.0, zref.sell_mult, zref.stock)
						end,
					} }
				end,
			})
		end
	end
end

-- ============================================================================
-- Monotonic-Hour Addiction Clock & Leak-Free Withdrawal Recovery (`L5-26`)
-- ============================================================================
local function tick_addiction_and_withdrawal(ped: string, who: "jason" | "lucia", step: number)
	local cs = state[who]

	if cs.binge_count > 0 then
		cs.binge_decay_t -= step
		if cs.binge_decay_t <= 0 then
			cs.binge_count -= 1
			cs.binge_decay_t = 180.0
			save_state()
		end
	end

	local abs_day = get_clock_abs_day()
	local abs_h = get_clock_abs_hours()
	if cs.last_day < 0 or cs.last_clock_h < 0 then
		cs.last_day = abs_day
		cs.last_clock_h = abs_h
	else
		local dh = abs_h - cs.last_clock_h
		-- Handle monotonic advancement with NO 48h sleep-freeze cap!
		if dh > 0.02 then
			cs.last_clock_h = abs_h
			if cs.addicted then
				cs.clean_hours = math.min(168.0, cs.clean_hours + dh)
				cs.addiction = math.max(0.0, 100.0 * (1.0 - (cs.clean_hours / 168.0)))
				if cs.clean_hours >= 168.0 then
					cs.addicted = false
					cs.addiction = 0.0
					cs.clean_hours = 0.0
					local cname = if who == "lucia" then "Lucia" else "Jason"
					notice("CLEAN RECOVERY COMPLETE", cname .. " made it a full week clean — max health and stamina recovery are back to 100%!")
				end
				save_state()
			elseif abs_day ~= cs.last_day then
				cs.last_day = abs_day
				if cs.addiction > 0 then
					cs.addiction = 0.0
					save_state()
				end
			end
		elseif dh < -1.0 then
			-- Save-reload or backwards clock jump: resync cleanly instead of stalling!
			cs.last_clock_h = abs_h
			cs.last_day = abs_day
		end
	end

	local is_high_now = (active_high ~= nil and active_high.who == who)
	local cur_max = ncall("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", ped) or 200
	if not cs.addicted then
		-- FIX PERMANENT DEBUFF LEAK: restore full `base_max_hp` & `1.0x` stamina recovery upon recovery!
		if cs.withdrawal_applied or cur_max < cs.base_max_hp then
			local want_max = math.max(200, cs.base_max_hp)
			if cur_max < want_max then
				ncall("ENTITY::SET_ENTITY_MAX_HEALTH", "h,i32->", ped, want_max)
				ncall("PED::SET_PED_MAX_HEALTH", "h,i32->", ped, want_max)
			end
			if not is_high_now then
				ncall("PED::_SET_STAMINA_RECHARGE_MULTIPLIER", "h,f32->", ped, 1.0)
			end
			cs.withdrawal_applied = false
			save_state()
		elseif cur_max >= 200 then
			cs.base_max_hp = cur_max
		end
	else
		cs.withdrawal_applied = true
		local target_max = if is_high_now then cs.base_max_hp else math.max(150, math.floor(cs.base_max_hp * 0.90 + 0.5))
		if math.abs(cur_max - target_max) >= 2 then
			ncall("ENTITY::SET_ENTITY_MAX_HEALTH", "h,i32->", ped, target_max)
			ncall("PED::SET_PED_MAX_HEALTH", "h,i32->", ped, target_max)
		end
		if not is_high_now then
			ncall("PED::_SET_STAMINA_RECHARGE_MULTIPLIER", "h,f32->", ped, 0.55)
		end
	end
end

-- ============================================================================
-- Main Tick Loop (with Clean Online Safe / SixM Story-Mode Edge Teardown!)
-- ============================================================================
local scan_t = 0.0
local high_fx_t = 0.0
local prev_k_down = false
local prev_pad_stash = false
local story_was_active = false

local function teardown_story_world()
	if active_menu_kind == "stash" then G.ui_release("drug_stash")
	elseif active_menu_kind == "dealer" then G.ui_release("drug_dealer") end
	active_menu_kind = nil
	finish_use_cin()
	clear_active_high(false)
	for did, h in pairs(plug_handles) do
		delete_ent_safe(h)
		plug_handles[did] = nil
		plug_spawned[did] = nil
	end
	active_bag_focus_id = nil
	active_bag_handle = nil
	story_buyer_focus_id = nil
	story_buyer_ped = nil
	con_deal_zone_focus_id = nil
	con_deal_zone_key = nil
	Focus.clear_all()
	pcall(function() npc_cast:cleanup() end)
end

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	if not vise.native.available() then return end

	if ok_gui and type(GameUI) == "table" and type(GameUI.update) == "function" then
		pcall(GameUI.update)
	end
	tick_prop_queue(step)
	Talk.tick(step)
	npc_cast:tick(step)
	Focus.tick(step, (active_use ~= nil) or (active_menu_kind ~= nil))

	if not G.is_story_mode() then
		if story_was_active then
			story_was_active = false
			teardown_story_world()
		end
		return
	end
	story_was_active = true

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local who = current_protagonist()
	try_register_wheel_doses()
	if wheel_items_registered and (wheel_reconciled_who ~= who or wheel_reconciled_ped ~= ped) then
		reconcile_wheel_with_stash(ped :: string, who)
	end

	-- Complete deferred first-pinch pocket animation once anim dict finishes streaming
	if pinch_anim_pending ~= nil then
		pinch_anim_pending.t += step
		if ncall("STREAMING::HAS_ANIM_DICT_LOADED", "u32->b", pinch_anim_pending.dict) == true then
			play_scripted_anim(ped :: string, pinch_anim_pending.dict, CLIP_BASE, 1400)
			pinch_anim_pending = nil
		elseif pinch_anim_pending.t > 1.8 then
			pinch_anim_pending = nil
		end
	end

	-- Native Weapon/Item Wheel Active-Use Hook (`L5-23`): selecting any registered ViceFix substance consumes it!
	if active_use == nil and wheel_items_registered then
		local sel = ncall("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", ped)
		if type(sel) == "number" then
			local picked_drug = wheel_hash_to_drug[sel]
			if picked_drug ~= nil then
				-- Immediately holster back to unarmed (verified 7-arg 1.0.2.1 SET_CURRENT_PED_WEAPON) so tool camera never opens!
				ncall("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", ped, UNARMED_HASH, true, 0, false, false, 0)
				local cur_st = state[who]
				if cur_st ~= nil and (cur_st.stash[picked_drug] or 0) > 0 then
					consume_stash_dose(picked_drug)
					return
				else
					remove_wheel_item(ped :: string, picked_drug)
				end
			end
		end
	end

	-- Advance consumption animation/cinematic (supports snort, smoke, pill, AND Lean cup drink!)
	if active_use ~= nil then
		local u = active_use
		G.ui_heartbeat("drug_use")
		G.tick_safe_scene()
		u.timer += step
		if u.phase == "anim" and u.timer >= 0.35 then
			u.phase = "kick"
			if u.dict ~= nil and ncall("STREAMING::HAS_ANIM_DICT_LOADED", "u32->b", u.dict) == true then
				local clip = if u.drug.anim_kind == "pill" then CLIP_TAKE_PILLS else CLIP_BASE
				play_scripted_anim(ped :: string, u.dict, clip, 2100)
			elseif u.drug.anim_kind == "drink" then
				local hdg = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0.0
				ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", ped, SCEN_DRINK_CUP, 2100, true, 0, hdg, false)
			end
		elseif u.timer >= 2.65 then
			finish_use_cin()
		end
		return
	end

	-- Tick active high effects (with verified 5-arg `_CHANGE_PED_SPECIAL_ABILITY_METER`!)
	if active_high ~= nil then
		local ah = active_high
		ah.remaining_s -= step
		high_fx_t += step
		if high_fx_t >= 0.45 then
			high_fx_t = 0.0
			local s_mult = 1.0 + (ah.drug.stamina_mult - 1.0) * ah.eff_scale
			local m_mult = math.clamp(1.0 + (ah.drug.move_mult - 1.0) * ah.eff_scale, 0.72, 1.30)
			local d_mult = 1.0 + (ah.drug.defense_mult - 1.0) * ah.eff_scale
			ncall("PED::_SET_STAMINA_RECHARGE_MULTIPLIER", "h,f32->", ped, s_mult)
			ncall("PED::SET_PED_MOVE_RATE_OVERRIDE", "h,f32->", ped, m_mult)
			ncall("PLAYER::_SET_AI_PLAYER_DEFENSE_MODIFIER_AGAINST_AI", "i32,f32->", 0, d_mult)
			if ah.drug.focus_rate ~= 0 then
				ncall("PLAYER::_CHANGE_PED_SPECIAL_ABILITY_METER", "h,i32,f32,i32,i32->", ped, 0, ah.drug.focus_rate * 0.45 * ah.eff_scale, 0, 0)
			end
		end
		if ah.remaining_s <= 0 or ah.who ~= who then
			clear_active_high(ah.who == who)
		end
	end

	tick_addiction_and_withdrawal(ped :: string, who, step)

	-- Quick-open Personal Stash native menu (`[K]` via `vise.input.is_key_down`, or `LB + D-Pad Down`)
	if not G.is_other_ui_active("drug_stash") and active_menu_kind == nil then
		local k_down = vise.input ~= nil and vise.input.is_key_down ~= nil and vise.input.is_key_down(INP_STASH_KEY) == true
		local pad_combo = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_PAD_LB) == true
			and ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_PAD_DPAD_DOWN) == true
		if (k_down and not prev_k_down) or (pad_combo and not prev_pad_stash) then
			if total_stash_count(who) > 0 or state[who].addicted or state[who].addiction > 0 then
				open_personal_stash_menu()
			end
		end
		prev_k_down = k_down
		prev_pad_stash = pad_combo
	end

	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	if not (px and py and pz) then return end

	scan_t -= step
	if scan_t <= 0 then
		scan_t = 0.70

		-- 1. Live scan real world drug bags (`prop_am_com_drugs_*`) for LT-Focus pinching!
		scan_world_drug_bags(px, py, pz)

		-- 2. Adopt real Rockstar story buyers & street/cartel buyers wherever present!
		scan_story_drug_buyers(px, py, pz)

		-- 2b. Register `"Sell Personal Stash"` at native `con_deal` / `dealer_summon` zones & vehicle trunks!
		scan_con_deal_resale_zones(px, py, pz, who)

		-- 3. Stream living regional street plugs strictly honoring `active_hours` schedules!
		for _, dl in ipairs(Cat.DEALERS) do
			local d = dist3(px, py, pz, dl.x, dl.y, dl.z)
			local on_shift = is_dealer_active_now(dl)
			if not on_shift then
				if plug_handles[dl.id] ~= nil then
					Focus.unregister("drug_" .. dl.id)
					delete_ent_safe(plug_handles[dl.id])
					plug_handles[dl.id] = nil
					plug_spawned[dl.id] = false
				end
			elseif d < 58.0 and not plug_spawned[dl.id] then
				local gz = local_ground_z(dl.x, dl.y, dl.z) or dl.z
				plug_spawned[dl.id] = true
				npc_cast:spawn_async({
					model = dl.model, x = dl.x, y = dl.y, z = gz,
					heading = dl.h, snap_ground = false, invincible = true,
					block_non_temp_events = true, mission_entity = true, behavior = "none", tag = dl.id,
				}, function(np, _err)
					if np ~= nil and exists(np) then
						plug_handles[dl.id] = np
						Talk.setup_living_npc(np, SCEN_PLUG_IDLE, dl.h)
						register_dealer_focus("drug_" .. dl.id, dl.name, dl.neighborhood, np,
							dl.price_mult, dl.sell_mult, dl.stock, dl.greet_jason, dl.greet_lucia)
					else
						plug_spawned[dl.id] = false
					end
				end)
			elseif d < 55.0 and plug_handles[dl.id] ~= nil and exists(plug_handles[dl.id]) then
				local gz = local_ground_z(dl.x, dl.y, dl.z) or dl.z
				Talk.maintain_living_npc(plug_handles[dl.id], dl.x, dl.y, gz, dl.h, SCEN_PLUG_IDLE)
			end
		end
	end
end)

vise.on_unload(function(reason: string)
	if reason == "shutdown" then return end
	if active_menu_kind == "stash" then G.ui_release("drug_stash")
	elseif active_menu_kind == "dealer" then G.ui_release("drug_dealer") end
	active_menu_kind = nil
	pcall(finish_use_cin)
	pcall(function() clear_active_high(false) end)
	pcall(Focus.clear_all)
	pcall(function() npc_cast:cleanup() end)
end)
