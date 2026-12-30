--!strict
-- Leonida Street Substances, World Drug-Bag Stashing, Animated Consumption,
-- Tolerance, Full Addiction & 1-Week Abstinence Withdrawal (`scripts/leonida_drugs.luau`)
--
-- List 5 Drug System — 100% Native World Immersion (Zero Invented Overlays!):
--   * Buy & resell with real story buyers (live-adopted Tyrone Russo & Dook) + 3 regional plugs
--     with distinct inventory and prices (resale always pays strictly less than buy price).
--   * Focus ANY real in-world GTA VI drug bag (`prop_am_com_drugs_*`) with LT/RMB to pinch small
--     doses into your Personal Stash (playing Rockstar's `drugs@to_pocket` animation and reducing
--     that bag's remaining fill & payout proportionally!).
--   * Sell carried "Personal Stash" doses at any drug buyer/drop-off to remove them from your stash
--     and get paid proportionally.
--   * Fully animated in-world usage (`cocaine_bump`, `smoke@cigarette`, `take@pills`, `drink`)
--     with real Rockstar drug props and timecycle feedback + clean cinematic fallback.
--   * Rapid-use tolerance (diminishing buff + harsher health penalty against spamming).
--   * Daily-resetting addiction meter (when not fully addicted); reaching 100 triggers per-character
--     Addiction (Jason or Lucia independently!) requiring 1 full in-game week (168h) clean to clear,
--     with Abstinence Withdrawal penalties (slower energy recovery + 10% lower max health).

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

-- Verified GTA VI 1.0.2.1 drug animations
local DICT_COKE_BUMP    = vise.joaat("scripted@non_interactive_events@drugs@cocaine_bump")
local DICT_POCKET_M     = vise.joaat("gameplay@sports@fishing@shore@unhook@item@drugs@to_pocket")
local DICT_POCKET_F     = vise.joaat("gameplay@sports@fishing@shore_female@unhook@item@drugs@to_pocket")
local DICT_PILLS_M      = vise.joaat("ambient@iteminteraction@take@pills@male@slow@rh")
local DICT_PILLS_F      = vise.joaat("ambient@iteminteraction@scenarios@lean@rail@front@take@pills@righthand@storyped@female")
local DICT_SMOKE_M      = vise.joaat("ambient@iteminteraction@scenarios@lean@rail@front@smoke@cigarette@righthand@storyped@male")
local DICT_SMOKE_F      = vise.joaat("ambient@iteminteraction@scenarios@lean@rail@front@smoke@cigarette@righthand@storyped@female")
local CLIP_BASE         = vise.joaat("base")
local CLIP_TAKE_PILLS   = vise.joaat("take_pills")

-- Personal Stash Quick-Access Control (`INPUT_QUICK_USE_ITEM` = 0xC1989F95 or `K` / D-Pad Down+LB? Uses native `GameUI.menu`!)
local INP_STASH_KEY     = 0x4B -- 'K' on KBM (never conflicts with GTA VI movement/combat/phone/pause)
local INP_PAD_LB        = vise.joaat("INPUT_FRONTEND_LB")
local INP_PAD_DPAD_DOWN = 0x05CA7C52 -- INPUT_FRONTEND_DOWN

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

local function get_clock_abs_hours(): number
	local dom = ncall("CLOCK::GET_CLOCK_DAY_OF_MONTH", "->i32") or 1
	local hr = ncall("CLOCK::GET_CLOCK_HOURS", "->i32") or 12
	local mn = ncall("CLOCK::GET_CLOCK_MINUTES", "->i32") or 0
	return (dom * 24) + hr + (mn / 60.0)
end

-- ---------------------------------------------------------------------------
-- Per-Protagonist Persistent State (Jason & Lucia tracked independently!)
-- ---------------------------------------------------------------------------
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
				dst.last_day = tonumber(s.last_day) or -1
				dst.base_max_hp = tonumber(s.base_max_hp) or 200
			end
		end
	end
end

local function save_state()
	pcall(vise.storage.set, "drugs_v1", state)
end

local function total_stash_count(who: string): number
	local n = 0
	for _, c in pairs(state[who].stash) do
		if type(c) == "number" and c > 0 then n += math.floor(c) end
	end
	return n
end

-- ---------------------------------------------------------------------------
-- Active Drug High & Consumption Cinematic State
-- ---------------------------------------------------------------------------
type ActiveHigh = {
	who: "jason" | "lucia",
	drug: Cat.DrugDef,
	remaining_s: number,
	eff_scale: number,  -- Diminishing return factor (1.0 -> 0.72 -> 0.45 -> 0.25)
	toll_scale: number, -- Escalating penalty factor (1.0 -> 1.45 -> 2.0 -> 2.6)
	temp_hp_applied: number,
}
local active_high: ActiveHigh? = nil

type UseCin = {
	who: "jason" | "lucia",
	drug: Cat.DrugDef,
	timer: number,
	phase: string, -- "anim" | "kick"
	cam: number?,
	prop: string?,
	dict: number?,
}
local active_use: UseCin? = nil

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

local function apply_health_delta(ped: string, delta: number, min_floor: number)
	if not exists(ped) or delta == 0 then return end
	local hp = ncall("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped) or 150
	local mx = ncall("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", ped) or 200
	local nhp = math.clamp(math.floor(hp + delta + 0.5), min_floor, mx)
	ncall("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,i32->", ped, nhp, NO_ENTITY, 0)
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
		ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", u.prop, false)
		ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", u.prop, 0.0, 0.0, -350.0, false, false, false, 0)
		ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", u.prop)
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

	cs.stash[drug_id] = qty - 1
	if cs.stash[drug_id] <= 0 then cs.stash[drug_id] = nil end

	-- Rapid-use diminishing returns + escalating health penalty (prevents abuse/spam!)
	local bc = cs.binge_count
	local eff_scale = if bc <= 0 then 1.0 elseif bc == 1 then 0.72 elseif bc == 2 then 0.45 else 0.25
	local toll_scale = if bc <= 0 then 1.0 elseif bc == 1 then 1.45 elseif bc == 2 then 2.0 else 2.65
	cs.binge_count = math.min(6, bc + 1)
	cs.binge_decay_t = 240.0 -- 4 real-time minutes before binge stack starts decaying

	-- Addiction progression (daily reset when < 100; hitting 100 triggers 1-week addiction!)
	local add_delta = drug.addiction_gain * (1.0 + bc * 0.25)
	cs.addiction = math.min(100.0, cs.addiction + add_delta)
	if cs.addicted then
		cs.clean_hours = 0.0 -- Relapse resets 7-day clean recovery!
		notice("Relapse", "Using again eased the shakes briefly, but reset your 7-day clean recovery.")
	elseif cs.addiction >= 100.0 then
		cs.addicted = true
		cs.clean_hours = 0.0
		local cname = if who == "lucia" then "Lucia" else "Jason"
		notice("DEPENDENCY DEVELOPED", cname .. " is now addicted. Stay clean for 1 full in-game week to recover — abstinence reduces max health by 10% and slows energy recovery.")
	end
	save_state()

	-- Trigger authentic Rockstar in-world animation + prop + cinematic fallback framing
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	local ph = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0.0
	local dict: number? = nil
	if drug.anim_kind == "snort" then
		dict = DICT_COKE_BUMP
	elseif drug.anim_kind == "smoke" then
		dict = if who == "lucia" then DICT_SMOKE_F else DICT_SMOKE_M
	else
		dict = if who == "lucia" then DICT_PILLS_F else DICT_PILLS_M
	end
	if dict ~= nil then ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", dict) end

	local prop: string? = nil
	if px and py and pz then
		ncall("STREAMING::REQUEST_MODEL", "u64->", drug.prop_hash)
		local o = ncall("OBJECT::CREATE_OBJECT_NO_OFFSET", "u64,v3,b,b,b->h", drug.prop_hash, px, py, pz + 1.02, false, false, false)
		if exists(o) then
			prop = o :: string
			ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", o, true, true)
		end
	end

	-- Close-up cinematic camera framing so usage always looks intentional & clear
	local cam: number? = nil
	if px and py and pz and ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) ~= true then
		if G.ui_acquire("drug_use", "cinematic") then
			G.begin_safe_scene("drug_use", "scene")
			local rad = ph
			local fx, fy = -math.sin(rad), math.cos(rad)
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

	-- Activate drug effect immediately (scaled by tolerance!)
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
		timer = 0.0,
		phase = "anim",
		cam = cam,
		prop = prop,
		dict = dict,
	}
	play_snd("select")
	local tol_tag = if bc >= 2 then " (High Tolerance — reduced effect, harsher toll)" elseif bc == 1 then " (Tolerance building)" else ""
	notice(drug.street_name, drug.desc .. tol_tag)
end

-- ---------------------------------------------------------------------------
-- Native `GameUI.menu` Interfaces (Personal Stash + Dealer Buy/Sell)
-- ---------------------------------------------------------------------------
local active_menu_kind: string? = nil -- "stash" | "dealer"
local active_dealer_ctx: { name: string, ped: string?, price_mult: number, sell_mult: number, stock: { string } }? = nil
local menu_entries: { { kind: string, drug_id: string, price: number } } = {}

local function open_personal_stash_menu()
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	if G.is_other_ui_active("drug_stash") then return end
	local who = current_protagonist()
	local cs = state[who]
	local cname = if who == "lucia" then "Lucia" else "Jason"

	local choices: { string } = {}
	menu_entries = {}
	for _, d in ipairs(Cat.DRUGS) do
		local q = cs.stash[d.id] or 0
		if q > 0 then
			table.insert(choices, string.format("%s  (%d doses)  — Use Now", d.street_name, q))
			table.insert(menu_entries, { kind = "use", drug_id = d.id, price = 0 })
		end
	end
	if #choices == 0 then
		table.insert(choices, "Stash Empty — Buy from Tyrone/Dook/Plugs or LT-Focus any drug bag")
		table.insert(menu_entries, { kind = "noop", drug_id = "", price = 0 })
	end

	local status_str = if cs.addicted
		then string.format("%s  ·  ADDICTED (Clean %.0f / 168h — Withdrawal Active)", cname, cs.clean_hours)
		else string.format("%s  ·  Tolerance %d  ·  Dependency %.0f%% (Resets Daily)", cname, cs.binge_count, cs.addiction)

	if not G.ui_acquire("drug_stash", "menu") then return end
	active_menu_kind = "stash"
	local ok_m = pcall(GameUI.menu, "PERSONAL STASH  —  " .. status_str, choices, function(idx: number?)
		active_menu_kind = nil
		G.ui_release("drug_stash")
		if type(idx) == "number" and idx >= 1 and idx <= #menu_entries then
			local ent = menu_entries[idx]
			if ent.kind == "use" then
				consume_stash_dose(ent.drug_id)
			end
		end
	end)
	if not ok_m then
		active_menu_kind = nil
		G.ui_release("drug_stash")
	end
end

local function open_dealer_menu(mode: "buy" | "sell", dname: string, dped: string?, price_mult: number, sell_mult: number, stock: { string })
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	if G.is_other_ui_active("drug_dealer") then return end
	-- Respect Rockstar's wanted/combat lock (just like `con_deal.zldbmt`!)
	if (ncall("PLAYER::GET_PLAYER_WANTED_LEVEL", "i32->i32", 0) or 0) > 0 then
		Talk.speak(dped, dname, "street_auto", "bye", "You can't do business with cops on your tail. Shake the heat first.", 3800)
		return
	end

	local who = current_protagonist()
	local cs = state[who]
	local choices: { string } = {}
	menu_entries = {}

	if mode == "buy" then
		for _, did in ipairs(stock) do
			local d = Cat.BY_ID[did]
			if d ~= nil then
				local p = Cat.buy_price(d, price_mult)
				local cur = cs.stash[did] or 0
				table.insert(choices, string.format("%s  —  $%d  (Carrying %d/%d)", d.street_name, p, cur, d.max_carry))
				table.insert(menu_entries, { kind = "buy", drug_id = did, price = p })
			end
		end
	else
		local grand = 0
		for _, d in ipairs(Cat.DRUGS) do
			local q = cs.stash[d.id] or 0
			if q > 0 then
				local sp = Cat.sell_price(d, sell_mult)
				grand += sp * q
				table.insert(choices, string.format("Sell %s (%d doses)  —  +$%d", d.street_name, q, sp * q))
				table.insert(menu_entries, { kind = "sell_one", drug_id = d.id, price = sp * q })
			end
		end
		if #choices > 1 then
			table.insert(choices, 1, string.format("Sell Entire Personal Stash  —  +$%d", grand))
			table.insert(menu_entries, 1, { kind = "sell_all", drug_id = "*", price = grand })
		elseif #choices == 0 then
			table.insert(choices, "No Personal Stash Doses Carried")
			table.insert(menu_entries, { kind = "noop", drug_id = "", price = 0 })
		end
	end

	if not G.ui_acquire("drug_dealer", "menu") then return end
	active_menu_kind = "dealer"
	active_dealer_ctx = { name = dname, ped = dped, price_mult = price_mult, sell_mult = sell_mult, stock = stock }
	local title = if mode == "buy" then (dname .. "  —  BUY PERSONAL DOSES") else (dname .. "  —  SELL PERSONAL STASH")
	local ok_m = pcall(GameUI.menu, title, choices, function(idx: number?)
		active_menu_kind = nil
		local ctx = active_dealer_ctx
		active_dealer_ctx = nil
		G.ui_release("drug_dealer")
		if type(idx) ~= "number" or idx < 1 or idx > #menu_entries or ctx == nil then return end
		local ent = menu_entries[idx]
		local w = current_protagonist()
		local st = state[w]
		if ent.kind == "buy" then
			local d = Cat.BY_ID[ent.drug_id]
			if d == nil then return end
			local cur = st.stash[d.id] or 0
			if cur >= d.max_carry then
				Talk.speak(ctx.ped, ctx.name, "street_auto", "bye", "Your pockets are already full of " .. d.name .. ".", 3200)
				return
			end
			if not charge_player(ent.price) then
				Talk.speak(ctx.ped, ctx.name, "street_auto", "bye", "Need $" .. tostring(ent.price) .. " cash or BuckMe for that.", 3200)
				play_snd("back")
				return
			end
			st.stash[d.id] = cur + 1
			save_state()
			play_snd("select")
			Talk.speak(ctx.ped, ctx.name, "street_auto", "buy", "There you go — " .. d.street_name .. ". Don't overdo it back-to-back.", 3500)
			notice("Added to Personal Stash", d.street_name .. " (" .. tostring(st.stash[d.id]) .. "/" .. tostring(d.max_carry) .. ") — Press [K] or LB+Down anytime to use.")
		elseif ent.kind == "sell_one" then
			local q = st.stash[ent.drug_id] or 0
			if q > 0 then
				st.stash[ent.drug_id] = nil
				save_state()
				pay_player(ent.price)
				play_snd("select")
				Talk.speak(ctx.ped, ctx.name, "street_auto", "buy", "I'll take it off your hands — street buyback rate, $" .. tostring(ent.price) .. " cash.", 3600)
			end
		elseif ent.kind == "sell_all" then
			local sold_any = false
			for k, v in pairs(st.stash) do
				if type(v) == "number" and v > 0 then st.stash[k] = nil; sold_any = true end
			end
			if sold_any then
				save_state()
				pay_player(ent.price)
				play_snd("select")
				Talk.speak(ctx.ped, ctx.name, "street_auto", "buy", "Cleaned out your whole pocket stash — $" .. tostring(ent.price) .. " cash.", 3600)
			end
		end
	end)
	if not ok_m then
		active_menu_kind = nil
		active_dealer_ctx = nil
		G.ui_release("drug_dealer")
	end
end

-- ---------------------------------------------------------------------------
-- Live In-World Drug Bag Scanning (`LT`/`RMB` Focus -> Pinch to Personal Stash!)
-- ---------------------------------------------------------------------------
local bag_remaining: { [string]: number } = {} -- entity handle -> doses remaining (starts at 5 = 100%)
local active_bag_focus_id: string? = nil
local active_bag_handle: string? = nil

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

	local rem = bag_remaining[bag_ent] or 5
	if rem <= 0 then return end
	rem -= 1
	bag_remaining[bag_ent] = rem
	cs.stash[drug.id] = cur + 1
	save_state()

	-- Play Rockstar's genuine `drugs@to_pocket` animation!
	local dict = if who == "lucia" then DICT_POCKET_F else DICT_POCKET_M
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", dict)
	if ncall("STREAMING::HAS_ANIM_DICT_LOADED", "u32->b", dict) == true then
		play_scripted_anim(ped :: string, dict, CLIP_BASE, 1400)
	end
	play_snd("select")

	local pct = math.floor((rem / 5.0) * 100)
	if rem <= 0 then
		-- Bag completely emptied into Personal Stash!
		ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", bag_ent, true, true)
		ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", bag_ent, false)
		ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", bag_ent, 0.0, 0.0, -380.0, false, false, false, 0)
		ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", bag_ent)
		if active_bag_focus_id ~= nil then
			Focus.unregister(active_bag_focus_id)
			active_bag_focus_id = nil
			active_bag_handle = nil
		end
		notice("Bag Emptied into Stash", "Pocketed the last dose of " .. drug.street_name .. " — bag is now empty.")
	else
		notice("Pinched Personal Dose",
			string.format("+1 %s in Personal Stash · Bag now %d%% full (resale payout reduced proportionally).", drug.street_name, pct))
	end
end

local function scan_world_drug_bags(px: number, py: number, pz: number)
	local best_ent: string? = nil
	local best_drug: Cat.DrugDef? = nil
	local best_d = 3.2

	for bh, drug in pairs(Cat.BAG_HASH_TO_DRUG) do
		local obj = ncall("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", px, py, pz, 3.2, bh, 0, false)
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

	if best_ent ~= nil and best_drug ~= nil then
		if active_bag_handle ~= best_ent then
			if active_bag_focus_id ~= nil then Focus.unregister(active_bag_focus_id) end
			active_bag_focus_id = "drug_world_bag"
			active_bag_handle = best_ent
			local drug_ref = best_drug
			local bag_ref = best_ent
			Focus.register({
				id = "drug_world_bag",
				entity = bag_ref,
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

-- ---------------------------------------------------------------------------
-- Living Street Plugs & Live-Adopted Story Buyers (Tyrone / Dook!)
-- ---------------------------------------------------------------------------
local npc_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })
local plug_spawned: { [string]: boolean } = {}
local plug_handles: { [string]: string } = {}
local story_buyer_focus_id: string? = nil
local story_buyer_ped: string? = nil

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
	local best_d = 9.0

	for _, p in ipairs(World.get_all_peds()) do
		if exists(p) and p ~= pl and ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", p, false) ~= true then
			-- Skip our own spawned plug peds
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

-- ---------------------------------------------------------------------------
-- Addiction Clock & Abstinence Withdrawal Simulation
-- ---------------------------------------------------------------------------
local function tick_addiction_and_withdrawal(ped: string, who: "jason" | "lucia", step: number)
	local cs = state[who]

	-- Binge stack decays slowly in real time
	if cs.binge_count > 0 then
		cs.binge_decay_t -= step
		if cs.binge_decay_t <= 0 then
			cs.binge_count -= 1
			cs.binge_decay_t = 180.0
			save_state()
		end
	end

	local dom = ncall("CLOCK::GET_CLOCK_DAY_OF_MONTH", "->i32") or 1
	local abs_h = get_clock_abs_hours()
	if cs.last_day < 0 then
		cs.last_day = dom
		cs.last_clock_h = abs_h
	else
		local dh = abs_h - cs.last_clock_h
		if dh < 0 then dh += 720.0 end -- month wrap
		if dh > 0.02 and dh < 48.0 then
			cs.last_clock_h = abs_h
			if cs.addicted then
				-- Recovering from addiction: 1 full in-game week (168h) clean clears dependency!
				cs.clean_hours = math.min(168.0, cs.clean_hours + dh)
				cs.addiction = math.max(0.0, 100.0 * (1.0 - (cs.clean_hours / 168.0)))
				if cs.clean_hours >= 168.0 then
					cs.addicted = false
					cs.addiction = 0.0
					cs.clean_hours = 0.0
					local cname = if who == "lucia" then "Lucia" else "Jason"
					notice("CLEAN RECOVERY COMPLETE", cname .. " made it a full week clean — addiction and abstinence withdrawal are gone.")
				end
				save_state()
			elseif dom ~= cs.last_day then
				-- Daily reset when NOT fully addicted!
				cs.last_day = dom
				if cs.addiction > 0 then
					cs.addiction = 0.0
					save_state()
				end
			end
		end
	end

	-- Apply Abstinence Withdrawal penalty while addicted & NOT currently high:
	--   * Energy/stamina recovers much slower (`0.55x`)
	--   * Total max health reduced by 10%!
	local is_high_now = (active_high ~= nil and active_high.who == who)
	local cur_max = ncall("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", ped) or 200
	if not cs.addicted then
		if cur_max >= 200 then cs.base_max_hp = cur_max end
	else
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

-- ---------------------------------------------------------------------------
-- Main Tick Loop
-- ---------------------------------------------------------------------------
local scan_t = 0.0
local high_fx_t = 0.0
local prev_k_down = false
local prev_pad_stash = false

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	if not vise.native.available() then return end

	Talk.tick(step)
	npc_cast:tick(step)
	if not G.is_story_mode() then return end

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local who = current_protagonist()

	-- Advance consumption animation/cinematic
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
			end
		elseif u.timer >= 2.65 then
			finish_use_cin()
		end
		return
	end

	-- Tick active high effects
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
				ncall("PLAYER::_CHANGE_PED_SPECIAL_ABILITY_METER", "h,f32->", ped, ah.drug.focus_rate * 0.45 * ah.eff_scale)
			end
		end
		if ah.remaining_s <= 0 or ah.who ~= who then
			clear_active_high(ah.who == who)
		end
	end

	tick_addiction_and_withdrawal(ped :: string, who, step)

	-- Quick-open Personal Stash native menu (`K` on KBM or `LB + D-Pad Down` on controller)
	if not G.is_other_ui_active("drug_stash") and active_menu_kind == nil then
		local k_down = UI.key_down and UI.key_down(INP_STASH_KEY) or false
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

		-- 2. Adopt real Rockstar story buyers (`cs_tyrone_russo`, `cs_dook`) wherever present!
		scan_story_drug_buyers(px, py, pz)

		-- 3. Stream living regional street plugs with realistic active schedules
		for _, dl in ipairs(Cat.DEALERS) do
			local d = dist3(px, py, pz, dl.x, dl.y, dl.z)
			if d < 58.0 and not plug_spawned[dl.id] then
				local gz = local_ground_z(dl.x, dl.y, dl.z) or dl.z
				plug_spawned[dl.id] = true
				npc_cast:spawn_async({
					model = dl.model, x = dl.x, y = dl.y, z = gz,
					heading = dl.h, snap_ground = false, invincible = true,
					block_non_temp_events = true, mission_entity = true, behavior = "none", tag = dl.id,
				}, function(np, _err)
					if np ~= nil and exists(np) then
						plug_handles[dl.id] = np
						Talk.setup_living_npc(np, Talk.SCENARIOS.LEAN_PHONE, dl.h)
						register_dealer_focus("drug_" .. dl.id, dl.name, dl.neighborhood, np,
							dl.price_mult, dl.sell_mult, dl.stock, dl.greet_jason, dl.greet_lucia)
					else
						plug_spawned[dl.id] = false
					end
				end)
			elseif d < 55.0 and plug_handles[dl.id] ~= nil and exists(plug_handles[dl.id]) then
				local gz = local_ground_z(dl.x, dl.y, dl.z) or dl.z
				Talk.maintain_living_npc(plug_handles[dl.id], dl.x, dl.y, gz, dl.h, Talk.SCENARIOS.LEAN_PHONE)
			end
		end
	end
end)

vise.on_unload(function(reason: string)
	if reason == "shutdown" then return end
	pcall(finish_use_cin)
	pcall(function() clear_active_high(false) end)
	pcall(function() npc_cast:cleanup() end)
end)
