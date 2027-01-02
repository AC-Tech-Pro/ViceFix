--!strict
-- Vice City Casino — Enclosed Multi-Room Walk-In Interior & 100% Diegetic 3D In-World Games
-- (`scripts/leonida_casino.luau`)
--
-- Official GTA VI Expansion Architecture — ZERO Invented HUD, ZERO Teleports, 100% Physical World!
--   * Streams our complete enclosed luxury Art Deco interior directly inside Rockstar's real
--     Vice City Casino building (`nm_38_casino`, entered naturally through BOTH opened West
--     Porte-Cochere doors — ZERO teleports, solid collisions on every wall, divider, bar & pillar!):
--       - Room 1: Grand Sunburst Marble Entry Foyer (Hostess Podium, 2 Bank of Liberty ATMs)
--       - Room 2: Grand Main Gaming Hall (10 Bespoke 3D Slot Machines including 5-Reel Leonida Gold,
--         2 Blackjack Tables, European & 38-Pocket American 00 Roulette, Walled Craps with 2 tumbling
--         3D ruby dice + ON/OFF Puck, 8-Deck Punto Banco Baccarat, 2 Texas Hold'em Poker Tables)
--       - Room 3: Luxury Built-In Cocktail Bar (all 6 drinks + bartender pour anims) & Wagered 8-Ball
--         Pool Parlor (`prop_am_pool_table_03a` + ALL 16 real GTA VI 3D pool balls + cue + Ball-In-Hand)
--       - Room 4: Sovereign Billionaires' VIP Salon (VIP Bouncer Gate, VIP Mini-Bar, High-Limit
--         Blackjack/Roulette/Baccarat, High-Roller Poker, & Sovereign Billionaires' Poker $100M+!)
--       - Room 5: Armored Barred Cashier Cage (2 Bank Tellers, chip exchange synced with BuckMe/Wallet)
--       - Room 6: Back-of-House Restricted Wing (handled by `leonida_casino_heist.luau`: Security Ops
--         & Manager's Executive Office with Reinforced Safe — EX-12 compliant!)
--   * UNIVERSAL `LT` / `RMB` FOCUS INTERACTION on EVERY 3D table, slot machine, pool table, bar,
--     cashier window, ATM, VIP bouncer, and staff NPC — ZERO overlapping menus, ZERO 2D game modals,
--     ZERO invented toast narrators!

local UI = require("ui_kit")
local NpcDirector = require("npc_director")
local Icons = require("leonida_icons")
local Talk = require("leonida_npc_talk")
local Focus = require("leonida_npc_focus")
local G = require("leonida_ui")
local I18n = require("leonida_i18n")
local Discovery = require("leonida_discovery")
local Cat = require("leonida_casino_catalog")
local State = require("leonida_casino_state")

local ok_gui, GameUI = pcall(function()
	return require("game_ui")
end)

local NO_ENTITY = string.rep("\0", 16)
local BUCKME = 0x545AA73A
local WALLET = 0x96F2DE61
local CAMERA_TYPE = vise.joaat("DEFAULT_SCRIPTED_CAMERA")
local ROT_ZYX = 2

-- Verified GTA VI 1.0.2.1 scenario JOAAT32 hashes
local SCEN_SIT_TABLE    = 0x6A1EDA34 -- itemuse_sit_chair_attable_feettogether_handsontable
local SCEN_SIT_BARSTOOL = 0x7886A39B -- itemuse_sit_barstool_atbar
local SCEN_DRINK_BOTTLE = 0x68AA60CB
local SCEN_CHEER        = 0x739EC644
local SCEN_ARMS_CROSSED = 0x240964F6
local SCEN_COUNTER      = 0x42F05C9B
local SCEN_TABLET       = 0x671519D0
local SCEN_WAIT         = 0xC6315488

-- RPF-verified GTA VI 1.0.2.1 bartender & drink scripted animation dicts & exact clip names!
local DICT_BAR_POUR_M = vise.joaat("scripted@businesses@bar@bartender@keep_busy@generic_actions_m@pos")
local DICT_BAR_POUR_F = vise.joaat("scripted@businesses@bar@bartender@keep_busy@generic_actions_f@pos")
local DICT_DRINK_M    = vise.joaat("ambient@iteminteraction@drink@coffeetogocup@righthand@male@storyped@mid")
local DICT_DRINK_F    = vise.joaat("ambient@iteminteraction@drink@coffeetogocup@righthand@female@storyped@mid")
local CLIP_BAR_POS_M  = vise.joaat("pos_check_machine_ped_00")
local CLIP_BAR_POS_F  = vise.joaat("pos_two_handed_intreraction_ped_00")
local CLIP_DRINK_CHUG = vise.joaat("chug_a")
local GESTURE_TALK    = vise.joaat("GENERIC_TALK")
local GESTURE_SHOP    = vise.joaat("SHOP_TALK")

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

local function play_snd(name: string)
	if UI.hooks and UI.hooks.sound then pcall(UI.hooks.sound, name) end
end

local function tr_cas(key: string): string
	local lang = I18n.get_lang()
	local s = Cat.tr(key, lang)
	if lang == "ru" or lang == "ko" or lang == "ja" or lang == "zh" or lang == "pl" or lang == "tr" then
		if vise and (vise :: any).gameui and (vise :: any).gameui.need_text then
			pcall((vise :: any).gameui.need_text, s)
		end
	end
	return s
end

-- Authentic GTA VI 1.0.2.1 Native Ambient Speech (`AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE`, `CA-10`, `NR-05`)
-- Exact 72-byte parameter struct verified via Capstone (`0x04BF3050`) & `mod_manager_bridge.cpp:1563-1575`!
local function play_native_ambient_speech(ped: string?, role_key: string): boolean
	if not exists(ped) then return false end
	local ctxs = Cat.SPEECH_CTXS[role_key]
	if ctxs == nil then return false end
	ncall("AUDIO::STOP_CURRENT_PLAYING_AMBIENT_SPEECH", "h->", ped)
	for _, ctx_h in ipairs(ctxs) do
		local sbuf = buffer.create(72)
		buffer.writeu32(sbuf, 0x10, ctx_h)
		buffer.writeu32(sbuf, 0x18, 0xFFFFFFFF)
		buffer.writeu32(sbuf, 0x1C, 0xA7D938A5)
		buffer.writeu32(sbuf, 0x24, 4)
		buffer.writeu32(sbuf, 0x28, 2)
		buffer.writeu32(sbuf, 0x40, 2)
		buffer.writeu32(sbuf, 0x44, 0x00010101)
		if ncall("AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE", "h,sbuf->b", ped, sbuf) == true then
			ncall("PED::_PED_APPLY_SPEECH_GESTURES", "h,u32->", ped, GESTURE_TALK)
			return true
		end
	end
	return false
end

-- Native-first spoken line with viseme lip-sync & subtitle; uses `"hotel_luxury"` WAV strictly as last resort!
local function casino_speak(ped: string?, speaker: string, role_key: string, fallback_line_id: string, text: string, dur_ms: number)
	local player_ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) and exists(player_ped) then
		ncall("TASK::TASK_LOOK_AT_ENTITY", "h,h,i32,b,i32,u64->", ped, player_ped, dur_ms, false, 2, 0)
	end
	if play_native_ambient_speech(ped, role_key) then
		local sub = (vise :: any).subtitle
		if type(sub) == "table" and type(sub.show) == "function" then
			pcall(sub.show, speaker .. ": " .. text, dur_ms)
		end
		return
	end
	Talk.speak(ped, speaker, "hotel_luxury", fallback_line_id, text, dur_ms)
end

-- Suppress vanilla `nm_38_casino` fake-interior foyer reception booth & hotel lounge (`CA-01`) via binary-verified
-- `ENTITY::CREATE_MODEL_HIDE("v3,f32,u64,b,b->", ..., false, false)` (NEVER pair with `_EXCLUDING_SCRIPT_OBJECTS(..., true)`
-- whose bit-2 flag blocks duplicate registration & skips `CBuilding` spatial scan in `0x2761C20`!).
local foyer_hides_applied = false
local foyer_hides_near_refreshed = false
local function apply_vanilla_foyer_hides(enable: boolean, force_refresh: boolean?)
	if Cat.PIER then return end
	if foyer_hides_applied == enable and not force_refresh then return end
	foyer_hides_applied = enable
	if not enable then foyer_hides_near_refreshed = false end
	for _, mh in ipairs(Cat.VANILLA_FOYER_HIDES) do
		if enable then
			if force_refresh then
				ncall("ENTITY::REMOVE_MODEL_HIDE", "v3,f32,u64,b->", mh.x, mh.y, mh.z, mh.r, mh.model, false)
			end
			ncall("ENTITY::CREATE_MODEL_HIDE", "v3,f32,u64,b,b->", mh.x, mh.y, mh.z, mh.r, mh.model, false, false)
		else
			ncall("ENTITY::REMOVE_MODEL_HIDE", "v3,f32,u64,b->", mh.x, mh.y, mh.z, mh.r, mh.model, false)
		end
	end
end

local function exit_idle_cam_once()
	if ncall("CAMERA::IS_CINEMATIC_IDLE_CAM_RENDERING", "->b") == true then
		ncall("CAMERA::_TRIGGER_CINEMATIC_CAM_EXIT", "->")
	end
end

local function play_scripted_anim(ent: string?, dict_hash: number, clip_hash: number, dur_ms: number, loop_flag: boolean?)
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
	buffer.writeu8(params, 0x88, if loop_flag then 1 else 0)
	ncall("TASK::PLAY_ENTITY_SCRIPTED_ANIM", "h,sbuf->", ent, params)
end

local function get_balance(bucket: number): number
	local v = ncall("VISE::_ADD_CASH", "u32,i64->i64", bucket, 0)
	return if type(v) == "number" and v == v then math.max(0, math.floor(v)) else 0
end

local function total_player_funds(): number
	return get_balance(BUCKME) + get_balance(WALLET)
end

local function change_cash(bucket: number, amount: number): boolean
	if amount == 0 then return true end
	local before = ncall("VISE::_ADD_CASH", "u32,i64->i64", bucket, 0)
	if type(before) ~= "number" or before < 0 or before + amount < 0 then return false end
	local after = ncall("VISE::_ADD_CASH", "u32,i64->i64", bucket, amount)
	if after == before + amount then return true end
	-- Check the actual balance if a native returned no value or capped a credit.
	local observed = ncall("VISE::_ADD_CASH", "u32,i64->i64", bucket, 0)
	if observed == before + amount then return true end
	if type(observed) == "number" and observed >= 0 and observed ~= before
		and math.abs(observed - before) < math.abs(amount)
		and (observed - before) * amount > 0 then
		ncall("VISE::_ADD_CASH", "u32,i64->i64", bucket, before - observed)
	end
	return false
end

-- Prefer a single funding source. If either a split debit or the chip
-- write fails, refund each part to its original account.
local function charge_funds(amount: number, commit: (() -> ())?): boolean
	local a = math.floor(amount)
	if a <= 0 then return false end
	local bm = get_balance(BUCKME)
	local wl = get_balance(WALLET)
	if bm + wl < a then return false end
	local bank = if bm >= a then a elseif wl >= a then 0 else bm
	local wallet = a - bank
	if not change_cash(BUCKME, -bank) then return false end
	local debited = change_cash(WALLET, -wallet)
	if debited and (not commit or pcall(commit)) then return true end
	local wallet_ok = not debited or change_cash(WALLET, wallet)
	local bank_ok = change_cash(BUCKME, bank)
	if not wallet_ok or not bank_ok then
		vise.log("[ViceCityCasino] Cash refund failed. Check both account balances.")
	end
	return false
end

local function buy_chips(amount: number): number?
	local stack: number? = nil
	if charge_funds(amount, function()
		stack = State.add_chips(amount, 0)
	end) then return stack end
	return nil
end

local function cash_out_chips(): number?
	local ok, amount = pcall(State.take_stack)
	if not ok then return nil end
	if amount == 0 or change_cash(BUCKME, amount) then return amount end
	if not pcall(State.add_chips, amount, 0) then
		vise.log("[ViceCityCasino] Could not restore chips after a failed bank transfer.")
	end
	return nil
end

local function point_rot(cx: number, cy: number, cz: number, tx: number, ty: number, tz: number): (number, number)
	local dx, dy, dz = tx - cx, ty - cy, tz - cz
	local horiz = math.max(0.05, math.sqrt(dx * dx + dy * dy))
	return math.atan2(dz, horiz), math.atan2(-dx, dy)
end

local function chip_model_for_amount(amt: number): string
	local C = Cat.CUSTOM
	if amt >= 10000000 then return C.chip_sovereign end
	if amt >= 1000000  then return C.chip_platinum end
	if amt >= 10000    then return C.chip_gold end
	if amt >= 500      then return C.chip_purple end
	if amt >= 100      then return C.chip_black end
	if amt >= 25       then return C.chip_green end
	return C.chip_red
end

local function chip_stack_count(amt: number): number
	if amt >= 25000000 then return 3 end
	if amt >= 100000   then return 2 end
	return 1
end

-- Exact Euler (pitch, roll) in radians to orient `vf_cas_die` with pip `face` (1..6) pointing straight UP (+Z)!
local DIE_FACE_ROT: { [number]: { number } } = {
	[1] = {  0.0,         0.0 },
	[2] = {  1.5707963,   0.0 },
	[3] = {  0.0,        -1.5707963 },
	[4] = {  0.0,         1.5707963 },
	[5] = { -1.5707963,   0.0 },
	[6] = {  3.1415926,   0.0 },
}

-- The first flight and progressively smaller rebounds total 1.15 s.
-- Two separate lanes keep the dice clear of the chips and each other.
local DIE_FLIGHTS = {
	{ 0.54, 0.29, 0.16, 0.10, 0.06 },
	{ 0.49, 0.30, 0.19, 0.11, 0.06 },
}
local function dice_pose(i: number, side: number, prev: number, face: number, t: number)
	local u = math.clamp(t / 1.15, 0, 1)
	local travel = u * (2 - u)
	local lane = if i == 1 then 1 else -1
	local x = side * (1.157 - lane * 0.017) * (2 * travel - 1)
	local y = lane * (0.062 + 0.025 * math.sin(u * math.pi))
	local a, b = DIE_FACE_ROT[prev], DIE_FACE_ROT[face]
	local pitch = a[1] + (b[1] - a[1] + lane * 2 * math.pi) * travel
	local roll = a[2] + (b[2] - a[2] + side * (3 + i) * 2 * math.pi) * travel
	local yaw = lane * (0.32 + 2 * math.pi * travel)
	local arc = 0
	local elapsed = u * 1.15
	for _, flight in ipairs(DIE_FLIGHTS[i]) do
		if elapsed <= flight then
			arc = 4.905 * elapsed * (flight - elapsed)
			break
		end
		elapsed -= flight
	end
	-- The lowest corner of the 32 mm cube touches the felt at impact.
	local support = math.abs(math.sin(roll)) + math.abs(math.cos(roll)) *
		(math.abs(math.sin(pitch)) + math.abs(math.cos(pitch)))
	return x, y, 0.800 + 0.016 * support + arc, pitch, roll, yaw
end

-- Park the puck on the narrow strip directly above the printed point.
-- Atlas crop (0.01,0.51)..(0.49,0.94) spans 2.52 x 1.08 m.
local CRAPS_POINT_POS: { [number]: { number } } = {}
for idx, number in ipairs({ 4, 5, 6, 8, 9, 10 }) do
	CRAPS_POINT_POS[number] = { ((76 + (idx-1)*71) - 256) * 2.52 / 491.52, 0.493 }
end

local CRAPS_BET_POS: { { number } } = {
	{ -0.54, -0.409 }, -- Pass
	{ -0.925, -0.247 }, -- Don't Pass
	{ -0.525, -0.065 }, -- Field
	{ -0.077, 0.321 },  -- Place 6
	{  0.285, 0.321 },  -- Place 8
	{ -0.948, 0.14 },   -- Any 7
	{  0.948, 0.14 },   -- Any Craps
}

-- Model dimensions are 86 x 120 x 2.5 mm. Each double-sided card
-- leaves the stack back up and turns about its long axis on the felt.
local function baccarat_card_pose(bank: boolean, index: number, count: number, player_count: number, t: number)
	local order = if index < 3 then (index - 1)*2 + (if bank then 1 else 0)
		else (if bank and player_count == 3 then 5 else 4)
	local u = math.clamp((t - 0.16 - order * 0.44) / 0.42, 0, 1)
	local slide = 1 - (1-u)^3
	local flip = math.clamp((u - 0.36) / 0.64, 0, 1)
	local roll = math.pi * (1 - flip*flip*(3-2*flip))
	local dir = if bank then 1 else -1
	local centre = if bank then 0.364 else -0.342
	local offset = if count == 2 then (index - 1.5)*0.118 else (if index == 3 then 0.137 else -0.128 + (index-1)*0.119)
	local x = 0.595 + (centre + dir*offset - 0.595)*slide
	local y = 0.250 - 0.284*slide
	local lift = 0.043*math.sin(roll) + 0.0025*math.max(0,-math.cos(roll))
	local z = 0.838 + lift + (1-slide)*(6-order)*0.0026 + 0.024*math.sin(math.pi*u)
	local yaw = -0.22 * (1-slide) + (if index == 3 then dir*math.pi/2 else 0)*slide
	return x, y, z, dir*roll, yaw
end

-- Decode `{ lo, hi }` 16-hex-char pair back into raw 16-byte entity handle (`[P1-3]`)
local function hex_pair_to_handle(lo: any, hi: any): string?
	if type(lo) ~= "string" or type(hi) ~= "string" or #lo ~= 16 or #hi ~= 16 then return nil end
	local a1 = tonumber(string.sub(lo, 1, 8), 16)
	local a0 = tonumber(string.sub(lo, 9, 16), 16)
	local b1 = tonumber(string.sub(hi, 1, 8), 16)
	local b0 = tonumber(string.sub(hi, 9, 16), 16)
	if not (a0 and a1 and b0 and b1) then return nil end
	local b = buffer.create(16)
	buffer.writeu32(b, 0, a0)
	buffer.writeu32(b, 4, a1)
	buffer.writeu32(b, 8, b0)
	buffer.writeu32(b, 12, b1)
	return buffer.tostring(b)
end

-- ============================================================================
-- Precomputed World Coordinates for All 24 Playable Tables & Stations
-- ============================================================================
type TableRuntime = {
	def: Cat.TableDef,
	x: number, y: number, z: number, h: number,
	dealer_x: number, dealer_y: number, dealer_h: number,
	table_ent: string?,
	rotor_ent: string?,
	ball_ent: string?,
	puck_ent: string?,     -- Craps ON/OFF physical 3D puck!
	lever_ent: string?,    -- Animated 3D pull-lever arm on each slot machine (`CA-06`)!
	reel_ents: { string }, -- 3 or 5 physical spinning 3D reel drums on each slot machine
	die_ents: { string },  -- 2 physical 3D ruby dice on Craps table
	pool_balls: { [number]: string }, -- 0..15 real GTA VI 3D pool balls
	pool_cue: string?,
	dealer_ped: string?,
	rival_peds: { [string]: string },
	idle_wheel_ang: number,
}

local TABLES_RT: { TableRuntime } = {}
local TABLES_BY_ID: { [string]: TableRuntime } = {}

for _, td in ipairs(Cat.TABLES) do
	local wx, wy, wz, wh = Cat.local_to_world(td.lx, td.ly, 0.0, td.rel_h)
	local reach = if td.game == "craps" then 1.39 else 1.15
	local dx, dy = Cat.table_local_to_world(wx, wy, wz, wh, 0.0, reach, 0.0)
	local tr: TableRuntime = {
		def = td,
		x = wx, y = wy, z = wz, h = wh,
		dealer_x = dx, dealer_y = dy, dealer_h = (wh + math.pi) % (math.pi * 2.0),
		table_ent = nil,
		rotor_ent = nil,
		ball_ent = nil,
		puck_ent = nil,
		lever_ent = nil,
		reel_ents = {},
		die_ents = {},
		pool_balls = {},
		pool_cue = nil,
		dealer_ped = nil,
		rival_peds = {},
		idle_wheel_ang = math.random() * 6.28,
	}
	table.insert(TABLES_RT, tr)
	TABLES_BY_ID[td.id] = tr
end

type LightWorld = { x: number, y: number, z: number, r: number, g: number, b: number, range: number, intensity: number }
local LIGHTS_W: { LightWorld } = {}
type Marquee = { table_rt: TableRuntime, left: LightWorld, right: LightWorld, phase: number }
local MARQUEES: { Marquee } = {}
-- Local, neutral task lighting keeps the suits and chips legible without
-- washing out the amber chandelier pools or leaking across room dividers.
for _, tr in ipairs(TABLES_RT) do
	if tr.def.game == "slots" then
		-- Light the upper glass from the lip of the cabinet. Short throws
		-- prevent a whole bank of machines from bleaching the centre aisle.
		local x, y, z = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 0, -0.71, 1.8)
		local cool = tr.def.theme == "diamond_vault"
		local gold = tr.def.theme == "leonida_gold"
		table.insert(LIGHTS_W, { x = x, y = y, z = z,
			r = if cool then 165 else 255, g = if cool then 229 else 219,
			b = if cool then 255 else 160, range = 1.5, intensity = 110.0 })
		-- Recessed lamps bounce off the brass rails. Opposite sides
		-- cross-fade to keep the white reel faces at a steady exposure.
		local function rail(side: number): LightWorld
			local rx, ry, rz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h,
				side * (if gold then 0.40 else 0.30), -0.51, 1.40)
			return { x = rx, y = ry, z = rz, r = if cool then 70 else 255,
				g = if cool then 205 elseif gold then 175 else 63,
				b = if cool then 255 elseif gold then 55 else 81, range = 0.73, intensity = 82.0 }
		end
		table.insert(MARQUEES, { table_rt = tr, left = rail(-1), right = rail(1), phase = tr.def.ly * 0.58 })
	elseif tr.def.game == "pool" then
		for _, dx in ipairs({-0.66, 0.66}) do
			local x, y, z = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, dx, 0, 2.75)
			table.insert(LIGHTS_W, { x = x, y = y, z = z,
				r = 230, g = 245, b = 255, range = 3.6, intensity = 11.0 })
		end
	else
		table.insert(LIGHTS_W, { x = tr.x, y = tr.y, z = tr.z + 2.85,
			r = 255, g = 239, b = 220, range = 4.8, intensity = 17.5 })
	end
end
for _, l in ipairs(Cat.LIGHTS) do
	local lx, ly, lz = Cat.local_to_world(l.lx, l.ly, l.dz, 0.0)
	table.insert(LIGHTS_W, { x = lx, y = ly, z = lz, r = l.r, g = l.g, b = l.b, range = l.range, intensity = if l.range >= 12 then l.intensity * 1.9 else l.intensity })
end

-- ============================================================================
-- Priority Prop Streamer (Architecture Collisions & Pillars FIRST -> Shell -> Tables -> Decor)
-- ============================================================================
type PropSpec = {
	tag: string,
	model: string,
	x: number, y: number, z: number, h: number,
	priority: number,
	table_id: string?,
	sub_kind: string?, -- "table" | "rotor" | "ball" | "craps_puck" | "reel" | "lever" | "die" | "pool_ball" | "pool_cue"
	sub_idx: number?,
}

type PendingProp = {
	idx: number,
	req_id: number,
	spec: PropSpec,
	age: number,
}

local PROP_BLUEPRINT: { PropSpec } = {}

local function add_prop(
	tag: string, model: string, x: number, y: number, z: number, h: number,
	priority: number, table_id: string?, sub_kind: string?, sub_idx: number?
)
	table.insert(PROP_BLUEPRINT, {
		tag = tag, model = model, x = x, y = y, z = z, h = h % (math.pi * 2.0),
		priority = priority, table_id = table_id, sub_kind = sub_kind, sub_idx = sub_idx,
	})
end

-- Angles run clockwise from the player. Four- and five-handed games
-- occupy both sides of the oval. The dealer works the open north edge.
local function poker_seats(td: Cat.TableDef): { number }
	local count = if td.opponents then #td.opponents else 0
	if count == 3 then return { -math.pi/2, -2.82, 2.44, 0.0 } end
	if count == 4 then return { -math.pi/2, -2.70, 2.47, 0.67, -0.44 } end
	return { -math.pi/2, -2.40, -3.12, 2.34, 0.63, -0.45 }
end

local MAIN_STOOLS = { 15.6, 17.8, 20.0, 22.2 }
local VIP_STOOLS = { 43.2, 45.6 }

local function build_blueprint()
	local A = Cat.ANCHOR
	local C = Cat.CUSTOM
	local P = Cat.MODELS.props

	-- PRIORITY 1: All 31 compact centered solid box-collision slabs + all 14 Pillar collisions!
	for i, cdef in ipairs(C.arch_col) do
		local wx, wy, wz, wh = Cat.local_to_world(cdef.lx, cdef.ly, cdef.dz, 0.0)
		add_prop("arch_col_" .. tostring(i), cdef.m, wx, wy, wz, wh, 1)
	end
	for i, pil in ipairs(C.pillars) do
		local wx, wy, wz, wh = Cat.local_to_world(pil.lx, pil.ly, 3.400, 0.0)
		add_prop("pillar_col_" .. tostring(i), C.col_pillar, wx, wy, wz, wh, 1)
	end

	-- PRIORITY 2: All 9 luxury multi-room enclosed architectural visual meshes at EXACT anchor!
	for i, m in ipairs(C.arch_vis) do
		add_prop("arch_vis_" .. tostring(i), m, A.ox, A.oy, A.oz, A.BLDG_H, 2)
	end

	-- PRIORITY 3: All 24 Bespoke 3D Gaming Tables, 10 Slot Cabinets (3-Reel & 5-Reel!),
	-- European + 38-Pocket American 00 Roulette Rotors & Balls, Craps Dice + ON/OFF Puck, & 16-Ball Pool!
	for _, tr in ipairs(TABLES_RT) do
		local td = tr.def
		if td.game == "slots" then
			local is_5reel = (td.theme == "leonida_gold")
			local is_vip_slot = (td.theme == "diamond_vault")
			local cab_m = if is_5reel then C.slot_cab_5reel elseif is_vip_slot then C.slot_cab_vip else C.slot_cab
			local col_m = if is_5reel then C.col_slot_5reel else C.col_slot
			add_prop(td.id .. "_cab", cab_m, tr.x, tr.y, tr.z, tr.h, 3, td.id, "table")
			add_prop(td.id .. "_col", col_m, tr.x, tr.y, tr.z + 0.925, tr.h, 3)

			-- 5 Physical Rotating 3D Reels on Leonida Gold, 3 Physical Rotating 3D Reels on Sunset/Diamond Vault!
			local reel_xs = if is_5reel then { -0.30, -0.15, 0.0, 0.15, 0.30 } else { -0.17, 0.0, 0.17 }
			for r_i, rx in ipairs(reel_xs) do
				local rwx, rwy, rwz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, rx, -0.10, 1.18)
				add_prop(td.id .. "_reel_" .. tostring(r_i), C.slot_reel, rwx, rwy, rwz, tr.h, 3, td.id, "reel", r_i)
			end
			-- Separate Animated 3D Slot Machine Lever Arm mounted cleanly at right-side hinge boss (`CA-06`)!
			local lvx = if is_5reel then 0.545 else 0.445
			local lwx, lwy, lwz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, lvx, -0.295, 0.966)
			add_prop(td.id .. "_lever", C.slot_lever, lwx, lwy, lwz, tr.h, 3, td.id, "lever")
			local sx, sy, sz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 0.0, -0.92, 0.0)
			add_prop(td.id .. "_stool", P.stool_gold, sx, sy, sz, tr.h, 4)

		elseif td.game == "pool" then
			add_prop(td.id .. "_tbl", P.pool_table, tr.x, tr.y, tr.z, tr.h, 3, td.id, "table")
			local tgx, tgy, tgz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 1.05, 0.45, 0.86)
			add_prop(td.id .. "_tri", P.pool_triangle, tgx, tgy, tgz, tr.h, 4)
			local cuex, cuey, cuez = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, -0.85, 0.0, 0.90)
			add_prop(td.id .. "_cue", P.pool_cue, cuex, cuey, cuez, tr.h, 3, td.id, "pool_cue")

			local rack_ids = { 1, 9, 2, 3, 8, 10, 11, 4, 12, 5, 6, 13, 14, 7, 15 }
			local cbx, cby, cbz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, -0.48, 0.0, 0.858)
			add_prop(td.id .. "_ball_0", Cat.POOL_BALLS[0], cbx, cby, cbz, tr.h, 3, td.id, "pool_ball", 0)
			local ridx = 1
			for row = 0, 4 do
				for col = 0, row do
					local bid = rack_ids[ridx]
					ridx += 1
					local lx = 0.42 + row * 0.056
					local ly = (col - row * 0.5) * 0.065
					local bx, by, bz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, lx, ly, 0.858)
					add_prop(td.id .. "_ball_" .. tostring(bid), Cat.POOL_BALLS[bid], bx, by, bz, tr.h, 3, td.id, "pool_ball", bid)
				end
			end
			-- Place Pool Parlor lounge sofa well behind the standing sharks (zero NPC clipping!)
			local sfx, sfy, sfz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 4.05, 0.0, 0.0)
			add_prop(td.id .. "_sofa", P.sofa_vip_l, sfx, sfy, sfz, tr.h + 1.5708, 4)

		else
			local is_us_roul = (td.game == "roulette" and td.theme == "american")
			local tbl_m = if td.game == "poker" then (if td.tier == "billionaire" then C.tbl_poker_vip else C.tbl_poker)
				elseif td.game == "blackjack" then C.tbl_blackjack
				elseif td.game == "roulette" then (if is_us_roul then C.tbl_roulette_us else C.tbl_roulette)
				elseif td.game == "craps" then C.tbl_craps
				else C.tbl_baccarat
			local col_m = if td.game == "poker" then (if td.tier == "billionaire" then C.col_tbl_poker_vip else C.col_tbl_poker)
				else C.col_tbl_game
			add_prop(td.id .. "_tbl", tbl_m, tr.x, tr.y, tr.z, tr.h, 3, td.id, "table")
			add_prop(td.id .. "_col", col_m, tr.x, tr.y, tr.z + 0.420, tr.h, 3)

			if td.game == "roulette" then
				local rx, ry, rz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, -0.84, 0.0, 0.892)
				add_prop(td.id .. "_rotor", if is_us_roul then C.roulette_rotor_us else C.roulette_rotor, rx, ry, rz, tr.h, 3, td.id, "rotor")
				local bx, by, bz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, -0.58, 0.0, 0.962)
				add_prop(td.id .. "_ball", C.roulette_ball, bx, by, bz, tr.h, 3, td.id, "ball")
			elseif td.game == "craps" then
				for i = 1, 2 do
					local dx, dy, dz, _, _, yaw = dice_pose(i, -1, 1, 1, 0)
					local wx, wy, wz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, dx, dy, dz)
					add_prop(td.id .. "_die_" .. i, C.die, wx, wy, wz, tr.h + yaw, 3, td.id, "die", i)
				end
				local pkx, pky, pkz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, -1.17, 0.36, 0.808)
				add_prop(td.id .. "_puck", C.craps_puck, pkx, pky, pkz, tr.h, 3, td.id, "craps_puck")
			end

			-- Spawn ALL gaming chairs at Priority 3 right with their tables so seated NPCs & player NEVER sit in thin air!
			local chair_m = if td.tier == "billionaire" or td.tier == "vip" then P.chair_ornate_b
				elseif td.game == "poker" then P.chair_leather
				else P.chair_ornate
			if td.game == "poker" then
				local rx_rad = if td.tier == "billionaire" then 1.78 else 1.62
				local ry_rad = if td.tier == "billionaire" then 1.16 else 1.08
				local seat_angs = poker_seats(td)
				for si, ang in ipairs(seat_angs) do
					local cx, cy, cz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, math.cos(ang) * rx_rad, math.sin(ang) * ry_rad, 0.0)
					-- These dining props face local -Y. Seated peds face +Y.
					local ch = math.atan2(-(tr.x - cx), tr.y - cy) + math.pi
					add_prop(td.id .. "_ch_" .. tostring(si), chair_m, cx, cy, cz, ch, 3)
				end
			elseif td.game ~= "craps" then
				-- Center seat (player seat!) + twin flanking seats so player ALWAYS sits on a real physical chair!
				local cx0, cy0, cz0 = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 0.0, -1.08, 0.0)
				add_prop(td.id .. "_ch_center", chair_m, cx0, cy0, cz0, tr.h + math.pi, 3)
				for si, ox in ipairs({ -0.74, 0.74 }) do
					local cx, cy, cz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, ox, -1.08, 0.0)
					add_prop(td.id .. "_ch_" .. tostring(si), chair_m, cx, cy, cz, tr.h + math.pi, 3)
				end
			end
		end
	end

	-- PRIORITY 4: Luxury Interior Decor, Crystal Chandeliers, Bar Stools, Bottles, ATMs, Velvet Ropes!
	local function add_local(tag: string, model: string, lx: number, ly: number, dz: number, rel_h: number, prio: number?)
		local wx, wy, wz, wh = Cat.local_to_world(lx, ly, dz, rel_h)
		add_prop(tag, model, wx, wy, wz, wh, prio or 4)
	end

	-- Room 1: Grand Entry Foyer (flanking the unobstructed central "VICE CITY CASINO" marble medallion at 6.8,-1.6!)
	add_local("foyer_podium",  P.table_louisxv, 3.85, -5.85, 0.0, 1.5708)
	add_local("foyer_vase_1",  P.art_vase,      3.85, -5.85, 0.78, 0.0)
	add_local("foyer_menu",    P.menu_stand,    4.10, -2.10, 0.0, 1.5708)
	if Cat.PIER then
		add_local("pier_palm_s",   C.deco_torchiere, -1.6, -9.2, 0.0, 0.0)
		add_local("pier_palm_n",   C.deco_torchiere, -1.6,  4.4, 0.0, 3.14159)
		add_local("pier_rope_s",   P.rope_gold,      -2.2, -5.0, 0.0, 0.0)
		add_local("pier_rope_n",   P.rope_gold,      -2.2,  0.8, 0.0, 0.0)
	end
	add_local("foyer_sculp",   P.sculpture_a,    8.2,  -5.8, 0.0, 0.0)
	add_local("foyer_palm_1",  C.deco_torchiere, 10.6, -7.8, 0.0, 0.0)
	add_local("foyer_palm_2",  C.deco_torchiere, 10.6,  3.2, 0.0, 3.14159)
	-- Keep the staff entrance and both ATM approaches clear of the lounge.
	add_local("foyer_sofa_1",  P.sofa_vip_l,   10.45, -9.85, 0.0, 1.5708)
	add_local("foyer_ctbl_1",  P.coffee_tbl_a,  9.10, -9.85, 0.0, 1.5708)
	for _, atm in ipairs(Cat.SECURITY.atms) do
		local ax, ay, az, ah = Cat.local_to_world(atm.lx, atm.ly, 0.0, atm.rel_h)
		add_prop(atm.id, P.atm_int_bank, ax, ay, az, ah, 3)
	end

	-- Room 5: Cashier Cage Interior Fixtures (bill counter, banded cash bundles, teller display & velvet ropes!)
	add_local("cage_disp",     P.bank_display, 3.6, 5.8, 0.0, 3.14159)
	add_local("cage_cart",     P.cash_cart,    8.2, 7.6, 0.0, 1.5708)
	add_local("cage_counter",  P.cash_counter, 4.7, 3.72, 1.12, 3.14159)
	add_local("cage_cash_1",   P.cash_bundle,  6.8, 3.72, 1.12, 0.25)
	add_local("cage_rope",     P.rope_velvet,  3.2, 2.2, 0.0, 0.0)
	add_local("cage_rope2",    P.rope_velvet,  8.6, 2.2, 0.0, 0.0)

	-- Room 3: Built-In Luxury Cocktail Bar Stools (Priority 3!), Spirits, Neon, Champagne Cooler & Whiskey
	for i, bx in ipairs(MAIN_STOOLS) do
		add_local("bar_stool_" .. tostring(i), P.stool_gold, bx, 5.35, 0.0, 0.0, 3)
	end
	add_local("bar_spirits_1", P.bar_spirits_a,    16.5, 10.1, 1.02, 3.14159)
	add_local("bar_spirits_2", P.bar_spirits_b,    21.5, 10.1, 1.02, 3.14159)
	for i, bx in ipairs({ 15.5, 17.2, 20.8, 22.5 }) do
		add_local("shelf_low_" .. tostring(i), P.bar_spirits_b, bx, 10.42, 1.63, math.pi)
		add_local("shelf_high_" .. tostring(i), P.bar_spirits_a, bx, 10.42, 2.23, math.pi)
	end
	add_local("bar_neon",      P.neon_cocktail,    19.0, 10.08, 3.1, 0.0)
	add_local("bar_cooler_1",  P.champagne_cooler, 16.4, 6.6,  1.15, 0.0)
	add_local("bar_whiskey_1", P.whiskey_macbeth,  21.65, 6.6,  1.15, 0.0)
	add_local("bar_glass_1",   P.glass_champagne,  21.4, 6.5,  1.15, 0.0)

	-- Room 4: Velvet-Roped Sovereign VIP Archway, Private Mini-Bar & Unobstructed NE Billionaires' Lounge
	add_local("vip_rope_1",   P.rope_gold,        38.9, -5.0, 0.0, 1.5708)
	add_local("vip_rope_2",   P.rope_gold,        38.9,  0.0, 0.0, 1.5708)
	add_local("vip_palm_1",   C.deco_torchiere,   40.6, -6.2, 0.0, 0.0)
	add_local("vip_palm_2",   C.deco_torchiere,   40.6,  1.2, 0.0, 3.14159)
	for i, bx in ipairs(VIP_STOOLS) do
		add_local("vip_stool" .. tostring(i), P.stool_gold, bx, 7.2, 0.0, 0.0, 3)
	end
	add_local("vip_cooler",   P.champagne_cooler, 44.5,  8.2, 1.13, 0.0)
	-- Placed cleanly in the open North-East VIP Salon corner (zero overlap with poker_billionaire chairs!)
	add_local("vip_sofa",     P.sofa_vip_l,       51.2,  9.2, 0.0, 3.14159)
	add_local("vip_ctbl",     P.coffee_tbl_b,     51.2,  7.7, 0.0, 0.0)

	-- Grand Crystal Chandeliers hanging cleanly from the 6.80m Coffered Ceiling (5 signature fixtures!)
	for i, ch in ipairs({
		{ 6.0, -3.0, P.chandelier },
		{ 20.5, -2.5, P.chandelier },
		{ 26.0, -2.5, P.chandelier },
		{ 31.5, -2.5, P.chandelier },
		{ 47.0, -2.5, P.chandelier },
	}) do
		add_local("chnd_" .. tostring(i), ch[3], ch[1], ch[2], 5.65, 0.0)
	end
end
build_blueprint()
table.sort(PROP_BLUEPRINT, function(a, b) return a.priority < b.priority end)

local VALET_CAR = { model = Cat.MODELS.vehicles.emerus, x = -175.5, y = 3112.0, z = 2.94, h = 4.38 }

-- ============================================================================
-- Runtime World Streaming State & Living Multi-Step NPC Routines
-- ============================================================================
local casino_streamed = false
local arch_floor_ready = false
local boot_grace_t = 0.0
local prop_spawned_idx: { [number]: boolean } = {}
local prop_req_cd: { [number]: number } = {}
local prop_watchdog_t = 0.0
local prop_by_tag: { [string]: string } = {}
local pending_props: { PendingProp } = {}
local prop_done_logged = false
local valet_veh: string? = nil
local valet_req_id = 0

local npc_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })
type NpcQueueItem = {
	model: string, x: number, y: number, z: number, h: number,
	scen: number, tag: string, chair_tag: string?, on_ready: (string) -> (),
}
type StationStaffInfo = {
	ped: string, x: number, y: number, z: number, h: number, scen: number,
}
type LivingWalker = {
	def: Cat.LivingRouteDef,
	ped: string?,
	wp_idx: number,
	phase: string, -- "walk" | "dwell"
	timer: number,
	reissue_t: number,
}

local npc_queue: { NpcQueueItem } = {}
local npc_queue_cursor = 1
local npc_spawn_cd = 0.0
local npcs_queued = false
local staff_handles: { [string]: string } = {}
local stationed_staff: { StationStaffInfo } = {}
local rival_handles: { string } = {}
local living_walkers: { LivingWalker } = {}
local vip_bouncer_ped: string? = nil
local staff_maintain_t = 0.0
local casino_blip: any = nil
local alarm_hot = false
local robbery_ready = { cage = false, atm = false }
vise.events.on("vicefix:casino_target_state", function(ev: any)
	if type(ev) ~= "table" then return end
	robbery_ready.cage = ev.cage == true
	robbery_ready.atm = ev.atm == true
end)
local focus_registered = false
local casino_discovery_fired = false

-- ============================================================================
-- Live 3D In-World Game Piece Pool (Cards, Chips & Dealer Puck for Active Table!)
-- ============================================================================
type ActivePiece = {
	key: string,
	model: string,
	handle: string?,
	req_id: number,
	x: number, y: number, z: number,
	pitch: number, roll: number, yaw: number,
}
local active_pieces: { [string]: ActivePiece } = {}

local function hex_handle(h: string): string
	local parts = table.create(16)
	for i = 1, 16 do
		parts[i] = string.format("%02x", string.byte(h, i))
	end
	return table.concat(parts)
end

-- Real RAGE9 object deletion + CScriptEntityExtension pool reclamation (`OBJECT::DELETE_OBJECT` + `boat_dealer:delete`).
-- Note: `ENTITY::_DELETE_ENTITY_DEFERRED` checks a Rockstar internal script allowlist (`0x2F5AB40`) and no-ops from VISE!
local function delete_object_clean(h: string?)
	if not exists(h) then return end
	local hs = h :: string
	ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", hs, 0.0, 0.0, -500.0, false, false, false, 0.0)
	local b = buffer.create(16)
	buffer.writestring(b, 0, hs, 16)
	ncall("OBJECT::DELETE_OBJECT", "buf->", b)
	if exists(hs) then
		pcall(vise.events.emit, "boat_dealer:delete", hex_handle(hs))
	end
end

local function release_piece(p: ActivePiece)
	if p.req_id > 0 then
		ncall("VISE::_CREATE_RELEASE", "u32->b", p.req_id)
		ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", p.model)
		p.req_id = 0
	end
	delete_object_clean(p.handle)
	p.handle = nil
end

local function clear_active_pieces()
	for _, p in pairs(active_pieces) do
		release_piece(p)
	end
	table.clear(active_pieces)
end

local function set_active_piece(key: string, model: string, x: number, y: number, z: number, pitch: number, roll: number, yaw: number)
	local cur = active_pieces[key]
	if cur ~= nil and cur.model ~= model then
		release_piece(cur)
		cur = nil
	end
	if cur == nil then
		cur = { key = key, model = model, handle = nil, req_id = 0, x = x, y = y, z = z, pitch = pitch, roll = roll, yaw = yaw }
		active_pieces[key] = cur
	else
		cur.x, cur.y, cur.z = x, y, z
		cur.pitch, cur.roll, cur.yaw = pitch, roll, yaw
	end
	if exists(cur.handle) then
		ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", cur.handle, x, y, z, false, false, false, 0.0)
		ncall("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", cur.handle, pitch, roll, yaw, ROT_ZYX, true)
	end
end

local function prune_pieces_except(keep: { [string]: boolean })
	for k, p in pairs(active_pieces) do
		if not keep[k] then
			release_piece(p)
			active_pieces[k] = nil
		end
	end
end

local function tick_active_pieces()
	for _, p in pairs(active_pieces) do
		if not exists(p.handle) then
			if p.req_id > 0 then
				local ok, st, h = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", p.req_id)
				if ok and st == 2 and exists(h) then
					local hs = h :: string
					ncall("VISE::_CREATE_RELEASE", "u32->b", p.req_id)
					ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", p.model)
					p.req_id = 0
					p.handle = hs
					ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", hs, true)
					ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", hs, true)
					ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", hs, p.x, p.y, p.z, false, false, false, 0.0)
					ncall("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", hs, p.pitch, p.roll, p.yaw, ROT_ZYX, true)
				elseif ok and (st == 0 or st == 3) then
					ncall("VISE::_CREATE_RELEASE", "u32->b", p.req_id)
					ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", p.model)
					p.req_id = 0
				end
			else
				if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", p.model) == true then
					local req = ncall("VISE::_CREATE_OBJECT_TRACKED", "u64,v3,b->u32", p.model, p.x, p.y, p.z, false)
					if type(req) == "number" and req > 0 then
						p.req_id = req
					end
				else
					ncall("STREAMING::REQUEST_MODEL", "u64->", p.model)
				end
			end
		end
	end
end

-- ============================================================================
-- Non-Blocking Physical Walk-And-Sit State Machine (ZERO Teleports — CA-02/NR-02!)
-- ============================================================================
type PendingSit = {
	kind: string, -- "table" | "barstool"
	target_x: number, target_y: number, target_z: number,
	face_x: number, face_y: number, face_z: number,
	face_h: number,
	elapsed: number,
	reissue_t: number,
	table_rt: TableRuntime?,
	scen_hash: number?,
	stool_tag: string?,
}
local pending_sit: PendingSit? = nil
type BarOrder = {
	ped: string, bartender: string, key: string, drink: number,
	x: number, y: number, z: number, elapsed: number, served: boolean,
}
local bar_order: BarOrder? = nil

-- ============================================================================
-- Active Seated 3D Game Session & Smooth RDR2-Style Cinematic Camera!
-- ============================================================================
type ActiveSession = {
	game: string,
	table_rt: TableRuntime,
	cam: number?,
	peek_blend: number,
	want_peek: boolean,
	dice_side: number,
	baccarat_dealing: boolean,
	result_light: { number }?,
	orbit_yaw: number,
	orbit_pitch: number,
	tgt_orbit_yaw: number,
	tgt_orbit_pitch: number,
	pool_aim_ang: number,
	pool_cue_x: number,
	pool_cue_y: number,
	pool_bih: boolean,
	pool_sim_id: number,
	pool_strike_sent: boolean,
	pool_half_x: number,
	pool_half_y: number,
	pool_opp_id: string,
	pool_ball_rot: { [number]: { number } },
	hover_light: { number }?, -- Diegetic subtle golden pinpoint glow on Roulette/Craps hovered bet zone
	session_wagered: number,
	session_poker_wins: number,
	last_poker_phase: number,
	last_scene_t: number,
	reels_moving: boolean,
	payline_time: number,
}
local active_session: ActiveSession? = nil
-- A forced exit can tear down the camera before the native result arrives.
local result_table: string? = nil
local result_game: string? = nil

local function destroy_session_cam(cam: number?, blend_ms: number)
	if cam ~= nil then
		ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, blend_ms > 0, blend_ms, true, false, 0)
		ncall("CAMERA::DESTROY_CAM", "i32,b->", cam, false)
	end
end

local function end_table_session()
	local s = active_session
	if s == nil then
		G.ui_release("casino_game")
		return
	end
	active_session = nil
	if s.pool_sim_id > 0 then
		ncall("MISC::_SET_POOL_TABLE_CUE_ACTIVE", "u32,b->", s.pool_sim_id, false)
		ncall("MISC::_STOP_SIMULATING_POOL_TABLE", "u32->", s.pool_sim_id)
		s.pool_sim_id = 0
	end
	clear_active_pieces()
	destroy_session_cam(s.cam, 450)
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) then
		ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, false)
		ncall("TASK::CLEAR_PED_TASKS", "h->", ped)
	end
	G.ui_release("casino_game")
end

-- RDR2-style tabletop / over-the-shoulder 3D camera with Free Orbit (Poker) & Consistent Non-Mirrored Pool Aim!
local function update_session_camera(s: ActiveSession, dt: number)
	if s.cam == nil then return end
	local tr = s.table_rt
	local g = s.game

	if g == "poker" then
		local tgt_p = if s.want_peek then 1.0 else 0.0
		s.peek_blend += (tgt_p - s.peek_blend) * math.min(1.0, dt * 8.5)
		s.orbit_yaw += (s.tgt_orbit_yaw - s.orbit_yaw) * math.min(1.0, dt * 7.5)
		s.orbit_pitch += (s.tgt_orbit_pitch - s.orbit_pitch) * math.min(1.0, dt * 7.5)

		-- Stay inside the chair arc even at full stick deflection. In a
		-- peek, line the optical axis up with the lifted face of each card.
		local vip = tr.def.tier == "billionaire"
		local p = s.peek_blend
		local base_dist = (if vip then 1.04 else 0.91) - p * 0.21
		local base_z = 1.87 - p * 0.58 + s.orbit_pitch * 0.54 * (1 - p)
		local ang = -math.pi/2 + s.orbit_yaw * (1 - p)
		local ox = math.cos(ang) * base_dist
		local oy = math.sin(ang) * base_dist
		local ty = 0.04 - p * (if vip then 0.60 else 0.48)
		local tz = 0.89 + p * 0.016
		-- The seated player's jacket and watch can cross the lens as
		-- the scenario shifts. Keep the near plane just in front of them,
		-- drawing it back with the camera for the lifted hole cards.
		local near = 0.77 - 0.59*p + math.min(0, s.orbit_pitch * 0.54) * (1-p)
		ncall("CAMERA::SET_CAM_NEAR_CLIP", "i32,f32->", s.cam, near)
		ncall("CAMERA::SET_CAM_FOV", "i32,f32->", s.cam, 53.0 - p * 17.0)
		local cx, cy, cz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, ox, oy, base_z)
		local tx, tyw, tzw = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 0.0, ty, tz)
		local pitch, yaw = point_rot(cx, cy, cz, tx, tyw, tzw)
		ncall("CAMERA::SET_CAM_COORD", "i32,v3,b->", s.cam, cx, cy, cz, false)
		ncall("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", s.cam, pitch, 0.0, yaw, ROT_ZYX, false)

	elseif g == "craps" then
		-- Use the same hold-to-look action as poker. Return to the wide
		-- view on release or before tracking the next throw.
		local p = s.peek_blend
		local x = 1.157 * s.dice_side
		local lx, ly, lz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, x, -0.08, 1.26)
		ncall("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->",
			lx, ly, lz, 255, 241, 206, 0.74, 110.0)
		if not s.want_peek and p == 0 then return end
		local goal = if s.want_peek then 1 else 0
		p += (goal - p) * (1 - math.exp(-8 * dt))
		if math.abs(p - goal) < 0.001 then p = goal end
		s.peek_blend = p
		p = p * p * (3 - 2 * p)
		local cx, cy, cz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h,
			x * p, -0.83 + 0.61 * p, 2.20 - 0.88 * p)
		local tx, tyw, tz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, x * p, -0.06 * (1-p), 0.82)
		local pitch, yaw = point_rot(cx, cy, cz, tx, tyw, tz)
		ncall("CAMERA::SET_CAM_FOV", "i32,f32->", s.cam, 48 - 20 * p)
		ncall("CAMERA::SET_CAM_COORD", "i32,v3,b->", s.cam, cx, cy, cz, false)
		ncall("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", s.cam, pitch, 0.0, yaw, ROT_ZYX, false)

	elseif g == "pool" then
		-- FIXED CA-08 MIRRORED Y-AXIS BUG: +ly = (by_n - 0.5) * (pool_half_y * 2) matches C++ aim_angle 1:1!
		local lx = (s.pool_cue_x - 1.0) * s.pool_half_x
		local ly = (s.pool_cue_y - 0.5) * (s.pool_half_y * 2.0)
		local bx, by, bz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, lx, ly, 0.86)
		local w_ang = tr.h + s.pool_aim_ang
		local dx = math.cos(w_ang)
		local dy = math.sin(w_ang)
		local back_d = if s.pool_bih then 0.72 else 1.48
		local cam_z = if s.pool_bih then (tr.z + 2.38) else (tr.z + 1.72)
		local cx = bx - dx * back_d
		local cy = by - dy * back_d
		local tx = if s.pool_bih then tr.x else (bx + dx * 0.65)
		local tyw = if s.pool_bih then tr.y else (by + dy * 0.65)
		local pitch, yaw = point_rot(cx, cy, cam_z, tx, tyw, bz)
		ncall("CAMERA::SET_CAM_COORD", "i32,v3,b->", s.cam, cx, cy, cam_z, false)
		ncall("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", s.cam, pitch, 0.0, yaw, ROT_ZYX, false)
	end
end

-- Helper: Trigger live dealer deal/sweep/spin hand animation + speech gesture on table state changes (`CA-10`)
local dealer_anim_cd: { [string]: number } = {}
local function trigger_dealer_gesture(tr: TableRuntime)
	if tr.dealer_ped ~= nil and exists(tr.dealer_ped) then
		local now = State.now()
		local prev = dealer_anim_cd[tr.def.id] or 0.0
		if (now - prev) >= 1.6 then
			dealer_anim_cd[tr.def.id] = now
			local is_f = (tr.def.dealer_model == Cat.MODELS.peds.dealer_f)
			local ddict = if is_f then DICT_BAR_POUR_F else DICT_BAR_POUR_M
			local dclip = if is_f then CLIP_BAR_POS_F else CLIP_BAR_POS_M
			play_scripted_anim(tr.dealer_ped, ddict, dclip, 1450, false)
			ncall("PED::_PED_APPLY_SPEECH_GESTURES", "h,u32->", tr.dealer_ped, GESTURE_SHOP)
		end
		if exists(tr.table_ent) then
			ncall("TASK::TASK_LOOK_AT_ENTITY", "h,h,i32,b,i32,u64->", tr.dealer_ped, tr.table_ent, 1800, false, 2, 0)
		end
	end
end

-- Helper: Map Roulette cursor index (`0..36`, `37..45`, `46="00"`) to exact felt local `(fx, fy)` (`CA-06`)
local function roulette_cursor_felt_pos(cur: number, american: boolean): (number, number)
	-- Project printed cell centres through the actual felt crop. Outside
	-- bets are ordered by the engine as Red, Black, Even, Odd, Low, High.
	local grid = if american then 558 else 556
	local u, v = 0, 0
	if cur == 0 or cur == 46 then
		u = grid - (if american then 20 else 19)
		v = if not american then 164 elseif cur == 0 then 116 else 212
	elseif cur >= 1 and cur <= 36 then
		u = grid + math.floor((cur - 1) / 3) * 32 + 16
		v = 228 - ((cur - 1) % 3) * 64
	elseif cur >= 43 then
		u, v = grid + 64 + (cur - 43) * 128, 283
	else
		local boxes = { 2, 3, 1, 4, 0, 5 }
		u, v = grid + 32 + (boxes[cur - 36] or 0) * 64, 332
	end
	return -0.35 + (u / 1024 - 0.51) * 1.57 / 0.48, 0.52 - (v / 1024 - 0.01) * 1.04 / 0.44
end

-- ============================================================================
-- LIVE 3D WORLD SCENE SYNCHRONIZER (Responds to C++ `vicefix:casino_scene`!)
-- ============================================================================
vise.events.on("vicefix:casino_scene", function(sc: any)
	local s = active_session
	if s == nil or type(sc) ~= "table" then return end
	local tr = s.table_rt
	local g = sc.game
	if sc.table_id ~= tr.def.id or g ~= s.game then return end

	-- Track exact true wagered volume & poker wins continuously (guaranteed accurate even before bridge C++ patch!)
	if type(sc.wagered) == "number" and sc.wagered > s.session_wagered then
		s.session_wagered = math.floor(sc.wagered)
	end

	if g == "poker" then
		s.want_peek = (sc.peek == true)
		s.tgt_orbit_yaw = tonumber(sc.oyaw) or 0.0
		s.tgt_orbit_pitch = tonumber(sc.opit) or 0.0
		if type(sc.poker_wins) == "number" and sc.poker_wins > s.session_poker_wins then
			s.session_poker_wins = math.floor(sc.poker_wins)
		end

		local ph = tonumber(sc.phase) or 0
		if ph ~= s.last_poker_phase then
			s.last_poker_phase = ph
			trigger_dealer_gesture(tr)
			-- Persist persistent rival bankrolls at Showdown (6) / HandEnd (7)!
			if (ph == 6 or ph == 7) and type(sc.seats) == "table" then
				for _, st in ipairs(sc.seats) do
					if type(st.id) == "string" and st.id ~= "" and st.id ~= "player" and type(st.stack) == "number" then
						if not pcall(State.set_rival_bankroll, st.id, st.stack) then
							vise.log("[ViceCityCasino] Could not save rival stack.")
						end
					end
				end
			end
		end

		local is_vip = (tr.def.tier == "billionaire")
		local felt_z = 0.854
		local deal_t = math.clamp(tonumber(sc.deal) or 1.0, 0.0, 1.0)
		local keep: { [string]: boolean } = {}

		-- 1. Physical 3D Community Board Cards: ONLY animate newly dealt street cards (`[P1-2]`)!
		--    Flop (ph=3) slides 1..3; Turn (ph=4) slides 4 only; River (ph=5) slides 5 only!
		if type(sc.board) == "table" then
			for i, code in ipairs(sc.board) do
				local m = Cat.CARDS[tostring(code)] or Cat.CARDS["back"]
				local tgt_ox = (i - 3) * 0.135
				local tgt_oy = 0.05
				local is_new = (ph == 3 and i <= 3) or (ph == 4 and i == 4) or (ph == 5 and i == 5)
				local ct = if not is_new then 1.0 elseif ph == 3 then math.clamp((deal_t - (i-1)*0.22)/0.56, 0, 1) else deal_t
				if ct <= 0 then continue end
				local c_arc = if is_new then (math.sin(ct * math.pi) * 0.14) else 0.0
				local ox = tgt_ox * ct
				local oy = 0.44 + (tgt_oy - 0.44) * ct
				local wx, wy, wz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, ox, oy, felt_z + c_arc)
				local k = "board_" .. tostring(i)
				keep[k] = true
				set_active_piece(k, m, wx, wy, wz, 0.0, 0.0, tr.h)
			end
		end

		-- 2. Central 3D Pot Chip Stack(s) scaled by pot size (1..3 towers!)
		local pot = tonumber(sc.pot) or 0
		-- Chips still in front of a player cannot also be in the middle.
		for _, seat in ipairs(sc.seats or {}) do
			pot -= tonumber(seat.bet) or 0
		end
		if pot > 0 then
			local cm = chip_model_for_amount(pot)
			local cnt = chip_stack_count(pot)
			local pot_offs = { { -0.055, 0.205 }, { 0.055, 0.205 }, { 0.0, 0.285 } }
			for ci = 1, cnt do
				local po = pot_offs[ci]
				local px1, py1, pz1 = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, po[1], po[2], felt_z)
				local pk = "pot_" .. tostring(ci)
				keep[pk] = true
				set_active_piece(pk, cm, px1, py1, pz1, 0.0, 0.0, tr.h + ci * 0.35)
			end
		end

		-- 3. Physical 3D Hole Cards, Scaled Seat Stacks, Per-Seat Street Bets & Dealer Button!
		local rx_c = if is_vip then 1.05 else 0.86
		local ry_c = if is_vip then 0.56 else 0.44
		local seat_angs = poker_seats(tr.def)
		local d_idx = (tonumber(sc.dealer) or 0) + 1
		if seat_angs[d_idx] ~= nil then
			local da = seat_angs[d_idx]
			local dbx, dby, dbz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, math.cos(da) * rx_c + math.sin(da)*0.17, math.sin(da) * ry_c - math.cos(da)*0.17, felt_z)
			keep["dealer_btn"] = true
			set_active_piece("dealer_btn", Cat.CUSTOM.dealer_btn, dbx, dby, dbz, 0.0, 0.0, tr.h)
		end

		if type(sc.seats) == "table" then
			for _, st in ipairs(sc.seats) do
				local si = (tonumber(st.i) or 0) + 1
				local ang = seat_angs[si]
				if ang ~= nil then
					local cx0 = math.cos(ang) * rx_c
					local cy0 = math.sin(ang) * ry_c
					local face_yaw = (tr.h + ang + 1.5708) % (math.pi * 2.0)

					if st.fold ~= true then
						-- Each pass starts left of the button. Slide along the seat's
						-- own tangent so the two cards never stack at the end seats.
						local n = #sc.seats
						local order = (si - d_idx - 1) % n
						local elapsed = deal_t * ((2*n - 1)*0.16 + 0.38)
						local peek = si == 1 and sc.peek == true
						for pass = 0, 1 do
							local t = if ph == 1 then math.clamp((elapsed - (order + pass*n)*0.16)/0.38, 0, 1) else 1
							if t <= 0 then continue end
							local side = pass*2 - 1
							local x = (cx0 - math.sin(ang)*side*0.054) * t
							local y = 0.44 + (cy0 + math.cos(ang)*side*0.054 - 0.44) * t
							local z = felt_z + (if peek then 0.052 else math.sin(t*math.pi)*0.135)
							local wx, wy, wz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, x, y, z)
							local key = "s" .. tostring(si) .. "_c" .. tostring(pass)
							local model = Cat.CARDS[if pass == 0 then st.c0 else st.c1] or Cat.CARDS["back"]
							keep[key] = true
							set_active_piece(key, model, wx, wy, wz, if peek then 0.60 else 0, 0, face_yaw + side*0.08)
						end
					end

					-- Scaled seat chip stack (1..2 stacks side-by-side for high-roller / billionaire stacks!)
					local stack_amt = tonumber(st.stack) or 0
					if stack_amt > 0 then
						local chm = chip_model_for_amount(stack_amt)
						local sx, sy, sz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, cx0 - math.sin(ang)*0.18, cy0 + math.cos(ang)*0.18, felt_z)
						local kc = "s" .. tostring(si) .. "_stk"
						keep[kc] = true
						set_active_piece(kc, chm, sx, sy, sz, 0.0, 0.0, tr.h)
						if stack_amt >= 1000000 then
							local sx2, sy2, sz2 = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, cx0 - math.sin(ang)*0.26, cy0 + math.cos(ang)*0.26, felt_z)
							local kc2 = "s" .. tostring(si) .. "_stk2"
							keep[kc2] = true
							set_active_piece(kc2, chm, sx2, sy2, sz2, 0.0, 0.0, tr.h + 0.6)
						end
					end

					-- Physical per-seat street bet chips pushed forward toward center pot!
					local sbet = tonumber(st.bet) or 0
					if sbet > 0 then
						local bchm = chip_model_for_amount(sbet)
						local bx, by, bz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, cx0 * 0.64, cy0 * 0.56, felt_z)
						local kb = "s" .. tostring(si) .. "_bet"
						keep[kb] = true
						set_active_piece(kb, bchm, bx, by, bz, 0.0, 0.0, tr.h)
					end
				end
			end
		end
		prune_pieces_except(keep)

	elseif g == "blackjack" then
		local ph_bj = tonumber(sc.phase) or 0
		if ph_bj ~= s.last_poker_phase then
			s.last_poker_phase = ph_bj
			trigger_dealer_gesture(tr)
		end
		local felt_z = 0.830
		local keep: { [string]: boolean } = {}
		if type(sc.dealer) == "table" then
			for i, code in ipairs(sc.dealer) do
				local m = Cat.CARDS[tostring(code)] or Cat.CARDS["back"]
				local wx, wy, wz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, (i - 1.5) * 0.115, 0.22, felt_z)
				local k = "bj_d_" .. tostring(i)
				keep[k] = true
				set_active_piece(k, m, wx, wy, wz, 0.0, 0.0, tr.h)
			end
		end
		-- Render ALL Blackjack hands (including Split Hand #2 side-by-side!) + per-hand 3D bet stacks!
		if type(sc.hands) == "table" and #sc.hands > 0 then
			local nh = #sc.hands
			for hi, hnd in ipairs(sc.hands) do
				local h_xoff = if nh == 1 then 0.0 else (if hi == 1 then -0.34 else 0.34)
				local cards = hnd.cards
				if type(cards) == "table" then
					for ci, code in ipairs(cards) do
						local m = Cat.CARDS[tostring(code)] or Cat.CARDS["back"]
						local wx, wy, wz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, h_xoff + (ci - 1.5) * 0.105, -0.22, felt_z)
						local k = "bj_h" .. tostring(hi) .. "_" .. tostring(ci)
						keep[k] = true
						set_active_piece(k, m, wx, wy, wz, 0.0, 0.0, tr.h)
					end
				end
				local hbet = tonumber(hnd.bet) or tonumber(sc.bet) or 0
				if hbet > 0 then
					local cx, cy, cz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, h_xoff, -0.39, felt_z)
					local kb = "bj_bet_" .. tostring(hi)
					keep[kb] = true
					set_active_piece(kb, chip_model_for_amount(hbet), cx, cy, cz, 0.0, 0.0, tr.h)
				end
			end
		else
			local bet = tonumber(sc.bet) or 0
			if bet > 0 then
				local cx, cy, cz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 0.0, -0.39, felt_z)
				keep["bj_bet_1"] = true
				set_active_piece("bj_bet_1", chip_model_for_amount(bet), cx, cy, cz, 0.0, 0.0, tr.h)
			end
		end
		-- Insurance side-bet 3D chip stack!
		local ins_bet = tonumber(sc.ins_bet) or 0
		if ins_bet > 0 then
			local ix, iy, iz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 0.0, -0.02, felt_z)
			keep["bj_ins"] = true
			set_active_piece("bj_ins", chip_model_for_amount(ins_bet), ix, iy, iz, 0.0, 0.0, tr.h)
		end
		prune_pieces_except(keep)

	elseif g == "baccarat" then
		local dealing = sc.deal == true
		if dealing and not s.baccarat_dealing then trigger_dealer_gesture(tr) end
		s.baccarat_dealing = dealing
		local time = if dealing then (tonumber(sc.t) or 0) else 4
		local felt_z = 0.840
		local keep: { [string]: boolean } = {}
		for side = 1, 2 do
			local bank = side == 2
			local cards = if bank then sc.b else sc.p
			if type(cards) ~= "table" then continue end
			for i, code in ipairs(cards) do
				local m = Cat.CARDS[tostring(code)] or Cat.CARDS["back"]
				local x, y, z, roll, yaw = baccarat_card_pose(bank, i, #cards, #sc.p, time)
				local wx, wy, wz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, x, y, z)
				local k = (if bank then "bc_b_" else "bc_p_") .. tostring(i)
				keep[k] = true
				set_active_piece(k, m, wx, wy, wz, 0.0, roll, tr.h + yaw)
			end
		end
		-- A warm pool of light stays on the winning printed box until
		-- the next deal, even when the player's bet was on the other side.
		s.result_light = nil
		if not dealing and (sc.winner == "T" or sc.winner == "P" or sc.winner == "B") then
			local x = if sc.winner == "T" then 0 elseif sc.winner == "P" then -0.42 else 0.42
			local wx, wy, wz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, x, -0.26, 1.17)
			s.result_light = { wx, wy, wz }
		end
		-- Physical 3D chip stacks on Player, Banker & Tie betting boxes!
		local bp = tonumber(sc.bp) or 0
		local bb = tonumber(sc.bb) or 0
		local bt = tonumber(sc.bt) or 0
		if bp > 0 then
			local cx, cy, cz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, -0.42, -0.32, felt_z)
			keep["bc_chip_p"] = true
			set_active_piece("bc_chip_p", chip_model_for_amount(bp), cx, cy, cz, 0.0, 0.0, tr.h)
		end
		if bb > 0 then
			local cx, cy, cz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 0.42, -0.32, felt_z)
			keep["bc_chip_b"] = true
			set_active_piece("bc_chip_b", chip_model_for_amount(bb), cx, cy, cz, 0.0, 0.0, tr.h)
		end
		if bt > 0 then
			local cx, cy, cz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 0.0, -0.32, felt_z)
			keep["bc_chip_t"] = true
			set_active_piece("bc_chip_t", chip_model_for_amount(bt), cx, cy, cz, 0.0, 0.0, tr.h)
		end
		prune_pieces_except(keep)

	elseif g == "roulette" then
		local r_spin = if sc.spin == true then 1 else 0
		if r_spin ~= s.last_poker_phase then
			s.last_poker_phase = r_spin
			if r_spin == 1 then trigger_dealer_gesture(tr) end
		end
		-- Keep the landed pocket visible on the matching printed number
		-- until betting resumes. US 00 is pocket 37 and cursor 46.
		local number = tonumber(sc.num) or -1
		s.result_light = nil
		if r_spin == 0 and number >= 0 and (tonumber(sc.bet) or 0) == 0 then
			local fx, fy = roulette_cursor_felt_pos(if number == 37 then 46 else number, sc.am == true)
			local x, y, z = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, fx, fy, 0.963)
			s.result_light = { x, y, z, 0.158, 92.0 }
		end
		local wa = tonumber(sc.wa) or 0.0
		local ba = tonumber(sc.ba) or 0.0
		local br = tonumber(sc.br) or 0.85
		if exists(tr.rotor_ent) then
			ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", tr.rotor_ent, (tr.h + wa) % (math.pi * 2.0))
		end
		if exists(tr.ball_ent) then
			-- Drop from the outer track onto the coloured pocket, inside the numeral.
			local rad = 0.238 + math.clamp((br - 0.68) / 0.32, 0, 1) * 0.108
			local ox = -0.84 + math.cos(ba) * rad
			local oy = math.sin(ba) * rad
			-- Rotor base .892 + face .055 + ivory ball radius .014.
			local oz = 0.962 + math.max(0.0, br - 0.72) * 0.08
			local bx, by, bz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, ox, oy, oz)
			ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", tr.ball_ent, bx, by, bz, false, false, false, 0.0)
		end
		-- Render ALL placed multi-bets on exact Roulette felt spots (including American `00` = 37!)
		local keep: { [string]: boolean } = {}
		if type(sc.bets) == "table" and #sc.bets > 0 then
			for bi, bd in ipairs(sc.bets) do
				if type(bd) == "table" then
					local bkind = tonumber(bd[1]) or 0
					local bnum = tonumber(bd[2]) or 0
					local bamt = tonumber(bd[3]) or 0
					if bamt > 0 then
						local cur_equiv = if bkind == 0 then (if bnum == 37 then 46 else bnum) else (36 + bkind)
						local fx_b, fy_b = roulette_cursor_felt_pos(cur_equiv, sc.am == true)
						local cx, cy, cz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, fx_b, fy_b, 0.835)
						local kb = "roul_b_" .. tostring(bi)
						keep[kb] = true
						set_active_piece(kb, chip_model_for_amount(bamt), cx, cy, cz, 0.0, 0.0, tr.h)
					end
				end
			end
		end
		-- Diegetic 3D glowing gold/crimson hover marker ring at `sc.cur` when placing bets (`CA-06` — ZERO HUD!)
		if sc.spin ~= true and type(sc.cur) == "number" then
			local hx, hy = roulette_cursor_felt_pos(math.floor(sc.cur), sc.am == true)
			local t_now = State.now()
			local bob = math.sin(t_now * 4.5) * 0.005
			local wx, wy, wz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, hx, hy, 0.839 + bob)
			keep["roul_hover"] = true
			set_active_piece("roul_hover", Cat.CUSTOM.hover_marker, wx, wy, wz, 0.0, 0.0, (tr.h + t_now * 1.4) % (math.pi * 2.0))
			s.hover_light = { wx, wy, wz + 0.14 }
		else
			s.hover_light = nil
		end
		prune_pieces_except(keep)

	elseif g == "slots" then
		s.hover_light = nil
		if sc.spin == true then
			s.payline_time = 0
		elseif s.reels_moving and (tonumber(sc.win) or 0) > 0 then
			s.payline_time = 1.6
		end
		s.reels_moving = sc.spin == true
		-- Physically rotate ALL 3 or 5 cylindrical 3D slot reel drums inside the cabinet window!
		local nr = math.clamp(math.floor(tonumber(sc.nr) or #tr.reel_ents), 1, 5)
		local angs = {
			tonumber(sc.a0) or 0.0,
			tonumber(sc.a1) or 0.0,
			tonumber(sc.a2) or 0.0,
			tonumber(sc.a3) or 0.0,
			tonumber(sc.a4) or 0.0,
		}
		for i = 1, nr do
			local r_ent = tr.reel_ents[i]
			if exists(r_ent) then
				local rad = math.rad(angs[i])
				ncall("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", r_ent, rad, 0.0, tr.h, ROT_ZYX, true)
			end
		end
		-- Animate physical 3D Slot Machine Lever Arm using `sc.lever` (`CA-06`)!
		if exists(tr.lever_ent) then
			local lv = math.clamp(tonumber(sc.lever) or 0.0, 0.0, 1.0)
			local pull_rad = math.sin(lv * math.pi) * 1.18
			ncall("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", tr.lever_ent, pull_rad, 0.0, tr.h, ROT_ZYX, true)
		end

	elseif g == "craps" then
		local rolling = (sc.roll == true)
		local rt = tonumber(sc.t) or 0.0
		local pt = math.floor(tonumber(sc.pt) or 0)
		local side = if sc.side == 1 then 1 else -1
		s.want_peek = not rolling and sc.peek == true
		if not rolling then s.dice_side = side end
		for i = 1, 2 do
			local die = tr.die_ents[i]
			if not exists(die) then continue end
			local face = math.clamp(math.floor(tonumber(sc["d" .. i]) or 1), 1, 6)
			local prev = math.clamp(math.floor(tonumber(sc["from" .. i]) or face), 1, 6)
			local x, y, z, pitch, roll, yaw = dice_pose(i, side, prev, face, if rolling then rt else 1.15)
			local wx, wy, wz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, x, y, z)
			ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", die, wx, wy, wz, false, false, false, 0.0)
			ncall("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", die, pitch, roll, tr.h + yaw, ROT_ZYX, true)
		end

		-- Physical 3D Craps ON/OFF Puck (`white ON` over Point number; `black OFF` in corner!)
		if exists(tr.puck_ent) then
			local ppos = CRAPS_POINT_POS[pt]
			if ppos ~= nil then
				local px, py, pz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, ppos[1], ppos[2], 0.808)
				ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", tr.puck_ent, px, py, pz, false, false, false, 0.0)
				ncall("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", tr.puck_ent, 0.0, 0.0, tr.h, ROT_ZYX, true)
			else
				local px, py, pz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, -1.17, 0.36, 0.808)
				ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", tr.puck_ent, px, py, pz, false, false, false, 0.0)
				ncall("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", tr.puck_ent, 3.1415926, 0.0, tr.h, ROT_ZYX, true)
			end
		end

		-- Render 3D chip stacks on all 7 active Craps felt bet spots + glowing hover marker at `sc.cur` (`CA-06`)!
		local keep: { [string]: boolean } = {}
		if type(sc.bets) == "table" then
			for bi = 1, 7 do
				local bamt = tonumber(sc.bets[bi]) or 0
				if bamt > 0 and CRAPS_BET_POS[bi] ~= nil then
					local bp = CRAPS_BET_POS[bi]
					local cx, cy, cz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, bp[1], bp[2], 0.815)
					local kb = "craps_b_" .. tostring(bi)
					keep[kb] = true
					set_active_piece(kb, chip_model_for_amount(bamt), cx, cy, cz, 0.0, 0.0, tr.h)
				end
			end
		end
		if not rolling and type(sc.cur) == "number" then
			local cidx = math.clamp(math.floor(sc.cur) + 1, 1, 7)
			local bp = CRAPS_BET_POS[cidx]
			if bp ~= nil then
				local t_now = State.now()
				local bob = math.sin(t_now * 4.5) * 0.005
				local wx, wy, wz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, bp[1], bp[2], 0.822 + bob)
				keep["craps_hover"] = true
				set_active_piece("craps_hover", Cat.CUSTOM.hover_marker, wx, wy, wz, 0.0, 0.0, (tr.h + t_now * 1.4) % (math.pi * 2.0))
				s.hover_light = { wx, wy, wz + 0.14 }
			end
		else
			s.hover_light = nil
		end
		prune_pieces_except(keep)

	elseif g == "pool" then
		-- Drive ALL 16 real GTA VI 3D pool balls (distance-integrated rolling + smooth pocket drop!) +
		-- live-safe native sim sync + 100% diegetic 3D felt aim sightline, ghost ball & power pips (`CA-08`, `NR-04`)!
		local ang = tonumber(sc.ang) or 0.0
		local pwr = tonumber(sc.pwr) or 0.5
		local spin_y = tonumber(sc.spin) or 0.0
		local phase = tonumber(sc.phase) or 0
		local strike = tonumber(sc.strike) or 0.0
		s.pool_aim_ang = ang
		s.pool_bih = (sc.bih == true)

		if s.pool_sim_id > 0 then
			local aiming_now = (phase == 1 and sc.turn == true and not s.pool_bih)
			local world_ang = (tr.h + ang) % (math.pi * 2.0)
			ncall("MISC::_SET_POOL_TABLE_CUE_ACTIVE", "u32,b->", s.pool_sim_id, aiming_now)
			ncall("MISC::_SET_POOL_AIMING_ENABLED", "u32,b->", s.pool_sim_id, aiming_now)
			ncall("MISC::_SET_POOL_CUE_HEADING", "u32,f32->", s.pool_sim_id, world_ang)
			if aiming_now then
				s.pool_strike_sent = false
				ncall("MISC::_SET_POOL_CUE_STRIKE_OFFSET", "i32,v2->", s.pool_sim_id, 0.0, spin_y * 0.65)
			elseif phase == 2 and strike > 0.70 and not s.pool_strike_sent then
				-- Couple shot strike directly into GTA VI's native Pool Table Physics Simulation (`CA-08`)!
				s.pool_strike_sent = true
				local wdx = math.cos(world_ang)
				local wdy = math.sin(world_ang)
				ncall("MISC::_HIT_POOL_CUE_BALL", "i32,f32,f32,v2,v3->", s.pool_sim_id, pwr, 0.0, 0.0, spin_y * 0.65, wdx, wdy, 0.0)
			elseif phase ~= 2 then
				s.pool_strike_sent = false
			end
		end

		local now_t = State.now()
		local dt_sc = math.clamp(now_t - s.last_scene_t, 0.016, 0.12)
		s.last_scene_t = now_t

		if type(sc.balls) == "table" then
			for i = 0, 15 do
				local bd = sc.balls[i + 1]
				local bent = tr.pool_balls[i]
				if type(bd) == "table" and exists(bent) then
					local bx_n = tonumber(bd[1]) or 1.0
					local by_n = tonumber(bd[2]) or 0.5
					local pock = (tonumber(bd[3]) or 0) ~= 0
					local bvx = tonumber(bd[4]) or 0.0
					local bvy = tonumber(bd[5]) or 0.0
					local pdrop = tonumber(bd[6]) or (if pock then 1.0 else 0.0)
					local pkx = tonumber(bd[7]) or bx_n
					local pky = tonumber(bd[8]) or by_n
					if i == 0 then
						s.pool_cue_x = bx_n
						s.pool_cue_y = by_n
					end
					if pock then
						if pdrop < 0.99 then
							-- Smooth physical pocket-drop animation into exact pocket mouth!
							local ix = bx_n + (pkx - bx_n) * math.min(1.0, pdrop * 2.2)
							local iy = by_n + (pky - by_n) * math.min(1.0, pdrop * 2.2)
							local lx = (ix - 1.0) * s.pool_half_x
							local ly = (iy - 0.5) * (s.pool_half_y * 2.0)
							local drop_z = 0.858 - (pdrop * pdrop) * 0.16
							local wx, wy, wz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, lx, ly, drop_z)
							ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", bent, wx, wy, wz, false, false, false, 0.0)
							ncall("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", bent, pdrop * 4.2, pdrop * 2.8, tr.h, ROT_ZYX, true)
						else
							local rx, ry, rz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, -0.82 + i * 0.05, 0.0, 0.52)
							ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", bent, rx, ry, rz, false, false, false, 0.0)
						end
					else
						local lx = (bx_n - 1.0) * s.pool_half_x
						local ly = (by_n - 0.5) * (s.pool_half_y * 2.0)
						local wx, wy, wz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, lx, ly, 0.858)
						ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", bent, wx, wy, wz, false, false, false, 0.0)
						-- True distance-integrated 3D ball rolling rotation (`omega = v / R`, `R = 0.0285m`)!
						local brot = s.pool_ball_rot[i]
						if brot == nil then brot = { 0.0, 0.0 }; s.pool_ball_rot[i] = brot end
						if math.abs(bvx) > 0.004 or math.abs(bvy) > 0.004 then
							local inv_r = 1.0 / 0.0285
							brot[1] = (brot[1] + (bvy * s.pool_half_y * 2.0) * dt_sc * inv_r) % (math.pi * 2.0)
							brot[2] = (brot[2] - (bvx * s.pool_half_x) * dt_sc * inv_r) % (math.pi * 2.0)
							ncall("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", bent, brot[1], brot[2], tr.h, ROT_ZYX, true)
						end
					end
				end
			end
		end

		-- Diegetic 3D Felt Sightline, Ghost-Ball Impact Ring, Target Deflection Path & Cue Power Pips (ZERO 2D HUD!)
		local keep: { [string]: boolean } = {}
		if phase == 1 and sc.turn == true and not s.pool_bih and type(sc.aim) == "table" then
			local gx_n = tonumber(sc.aim[1]) or s.pool_cue_x
			local gy_n = tonumber(sc.aim[2]) or s.pool_cue_y
			local hit_id = tonumber(sc.aim[3]) or -1
			local ox_n = tonumber(sc.aim[4]) or gx_n
			local oy_n = tonumber(sc.aim[5]) or gy_n
			local tx_n = tonumber(sc.aim[6]) or gx_n
			local ty_n = tonumber(sc.aim[7]) or gy_n

			local function felt_pt(nx: number, ny: number, zoff: number): (number, number, number)
				local flx = (nx - 1.0) * s.pool_half_x
				local fly = (ny - 0.5) * (s.pool_half_y * 2.0)
				return Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, flx, fly, zoff)
			end

			-- 1. Ghost-ball impact ring right on the green baize
			local gwx, gwy, gwz = felt_pt(gx_n, gy_n, 0.854)
			keep["pool_ghost"] = true
			set_active_piece("pool_ghost", Cat.CUSTOM.aim_ghost, gwx, gwy, gwz, 0.0, 0.0, (tr.h + now_t * 1.2) % (math.pi * 2.0))
			s.hover_light = { gwx, gwy, gwz + 0.12 }

			-- 2. 5 golden cue-ball sightline guide beads from cue ball -> ghost impact
			for di = 1, 5 do
				local frac = di / 6.0
				local dx_n = s.pool_cue_x + (gx_n - s.pool_cue_x) * frac
				local dy_n = s.pool_cue_y + (gy_n - s.pool_cue_y) * frac
				local dwx, dwy, dwz = felt_pt(dx_n, dy_n, 0.855)
				local dk = "pool_dot_" .. tostring(di)
				keep[dk] = true
				set_active_piece(dk, Cat.CUSTOM.aim_dot, dwx, dwy, dwz, 0.0, 0.0, tr.h)
			end

			-- 3. 3 emerald predicted object-ball deflection (or cushion bank) guide beads
			local tgt_m = if hit_id > 0 then Cat.CUSTOM.aim_dot_tgt else Cat.CUSTOM.aim_dot
			for ti = 1, 3 do
				local frac = ti / 3.0
				local px_n = ox_n + (tx_n - ox_n) * frac
				local py_n = oy_n + (ty_n - oy_n) * frac
				local twx, twy, twz = felt_pt(px_n, py_n, 0.855)
				local tk = "pool_tgt_" .. tostring(ti)
				keep[tk] = true
				set_active_piece(tk, tgt_m, twx, twy, twz, 0.0, 0.0, tr.h)
			end

			-- 4. 5 physical 3D cue power pips aligned beside the cue shaft behind the cue ball (0%..100%)
			local lit_pips = math.clamp(math.floor(pwr * 5.0 + 0.5), 1, 5)
			local clx = (s.pool_cue_x - 1.0) * s.pool_half_x
			local cly = (s.pool_cue_y - 0.5) * (s.pool_half_y * 2.0)
			local ca, sa = math.cos(ang), math.sin(ang)
			for pi = 1, lit_pips do
				local back_off = 0.14 + pi * 0.07
				local side_off = 0.075
				local plx = clx - ca * back_off - sa * side_off
				local ply = cly - sa * back_off + ca * side_off
				local pwx, pwy, pwz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, plx, ply, 0.885)
				local pk = "pool_pwr_" .. tostring(pi)
				keep[pk] = true
				set_active_piece(pk, if pi <= 3 then Cat.CUSTOM.aim_dot_tgt else Cat.CUSTOM.power_pip, pwx, pwy, pwz, 0.0, 0.0, (tr.h + ang) % (math.pi * 2.0))
			end
		else
			s.hover_light = nil
		end
		prune_pieces_except(keep)

		if exists(tr.pool_cue) then
			local clx = (s.pool_cue_x - 1.0) * s.pool_half_x
			local cly = (s.pool_cue_y - 0.5) * (s.pool_half_y * 2.0)
			-- Forward cue strike thrust + subtle physical cue tip height shift for Topspin/Backspin English!
			local pull = if s.pool_bih then 1.45
				elseif strike > 0.01 then (0.50 + strike * (0.14 + pwr * 0.34))
				elseif phase == 1 then (0.60 + pwr * 0.36)
				else 1.25
			local qlx = clx - math.cos(ang) * pull
			local qly = cly - math.sin(ang) * pull
			local cue_z = 0.925 + spin_y * 0.014
			local qx, qy, qz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, qlx, qly, cue_z)
			ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", tr.pool_cue, qx, qy, qz, false, false, false, 0.0)
			ncall("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", tr.pool_cue, 1.50, 0.0, (tr.h + ang + 1.5708) % (math.pi * 2.0), ROT_ZYX, true)
		end
	end
end)

-- ============================================================================
-- Complete Walk-To-Seat & Launch 100% Diegetic 3D In-World Casino Game!
-- ============================================================================
local function launch_seated_game(tr: TableRuntime)
	if active_session ~= nil or alarm_hot then
		G.ui_release("casino_game")
		return
	end
	local td = tr.def
	local st = State.load()

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	-- Do not debit a seat request. Recheck the live balance only after
	-- arriving, while this session owns the interaction lock.
	if not exists(ped) or not exists(tr.table_ent) then
		G.ui_release("casino_game")
		return
	end
	local diff = (td.min_buyin or td.min_bet) - st.chips
	if diff > 0 then
		local stack = buy_chips(diff)
		if not stack then
			G.ui_release("casino_game")
			return
		end
		st.chips = stack
	end
	do
		ncall("TASK::TASK_TURN_PED_TO_FACE_COORD", "h,v3,i32->", ped, tr.x, tr.y, tr.z + 0.85, 700)
		if td.game == "poker" or td.game == "blackjack" or td.game == "roulette" or td.game == "baccarat" then
			-- Seat the player solidly ON the physical chair cushion (suppress chair depenetration — ZERO air-sitting!)
			local seat_tag = if td.game == "poker" then (td.id .. "_ch_1") else (td.id .. "_ch_center")
			local ch_ent = prop_by_tag[seat_tag]
			if ch_ent ~= nil and exists(ch_ent) then
				ncall("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", ped, ch_ent, false)
				ncall("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", ch_ent, ped, false)
				local chx, chy, chz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ch_ent, false)
				if chx and chy and chz then
					local fh = math.atan2(-(tr.x - chx), tr.y - chy)
					ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, chx, chy, chz + 0.44, false, false, false, 0.0)
					ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, fh)
					ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->",
						ped, SCEN_SIT_TABLE, -1, true, 0, fh, false)
				end
			else
				local px, py = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
				local fh = if px and py then math.atan2(-(tr.x - px), tr.y - py) else tr.h
				ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->",
					ped, SCEN_SIT_TABLE, -1, true, 0, fh, false)
			end
		end
		ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true)
	end

	exit_idle_cam_once()

	-- Tailored unobstructed diegetic 3D tabletop camera!
	local cam_ox, cam_oy, cam_oz = 0.0, -0.96, 1.84
	local tgt_ox, tgt_oy, tgt_oz = 0.0,  0.08, 0.85
	if td.game == "poker" then
		cam_ox, cam_oy, cam_oz = 0.0, if td.tier == "billionaire" then -1.04 else -0.91, 1.87
		tgt_ox, tgt_oy, tgt_oz = 0.0,  0.04, 0.89
	elseif td.game == "slots" then
		-- Frame the whole upper glass, lever, and button deck at the stool.
		cam_ox, cam_oy, cam_oz = 0.0, -0.92, 1.434
		tgt_ox, tgt_oy, tgt_oz = 0.0, -0.30, 1.434
	elseif td.game == "roulette" then
		cam_ox, cam_oy, cam_oz = 0.0, -0.86, 2.24
		tgt_ox, tgt_oy, tgt_oz = 0.0,  0.01, 0.86
	elseif td.game == "craps" then
		cam_ox, cam_oy, cam_oz = 0.0, -0.83, 2.20
		tgt_ox, tgt_oy, tgt_oz = 0.0, -0.06, 0.82
	elseif td.game == "pool" then
		cam_ox, cam_oy, cam_oz = -1.75, 0.0, 1.72
		tgt_ox, tgt_oy, tgt_oz =  0.20, 0.0, 0.86
	end
	local cx, cy, cz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, cam_ox, cam_oy, cam_oz)
	local tx, ty, tz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, tgt_ox, tgt_oy, tgt_oz)
	local pitch, yaw = point_rot(cx, cy, cz, tx, ty, tz)
	local cam = ncall("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
		CAMERA_TYPE, cx, cy, cz, pitch, 0.0, yaw, if td.game == "slots" then 87.0 else 48.0, true, ROT_ZYX)
	if type(cam) == "number" and cam ~= 0 then
		if td.game == "poker" then ncall("CAMERA::SET_CAM_NEAR_CLIP", "i32,f32->", cam, 0.77) end
		ncall("CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, true)
		ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 480, true, false, 0)
	else
		cam = nil
	end

	-- Native GTA VI 1.0.2.1 Pool Simulation Binding + Exact Pocket Bound Calibration (`CA-08`)!
	local pool_sim_id = 0
	local pool_hx, pool_hy = 0.96, 0.48
	if td.game == "pool" and exists(tr.table_ent) then
		local sid = ncall("MISC::_START_POOL_TABLE_SIMULATION", "->u32")
		if type(sid) == "number" and sid > 0 then
			pool_sim_id = sid
			ncall("MISC::_SET_POOL_TABLE_OBJECT", "h,u32->", tr.table_ent, sid)
			for bi = 0, 15 do
				local be = tr.pool_balls[bi]
				if exists(be) then
					ncall("MISC::_SET_POOL_TABLE_BALL_OBJECT", "h,i32,u32->", be, bi, sid)
				end
			end
			-- Query corner pockets 0..5 from native table geometry to calibrate felt half-extents!
			local pbuf = buffer.create(16)
			local max_dx, max_dy = 0.0, 0.0
			local c_h, s_h = math.cos(tr.h), math.sin(tr.h)
			for pidx = 0, 5 do
				if ncall("MISC::_GET_POCKET_POSITION_ON_POOL_TABLE", "u32,i32,buf->b", sid, pidx, pbuf) == true then
					local pwx = buffer.readf32(pbuf, 0)
					local pwy = buffer.readf32(pbuf, 4)
					if pwx == pwx and pwy == pwy then
						local rx = pwx - tr.x
						local ry = pwy - tr.y
						local loc_x = math.abs(rx * c_h + ry * s_h)
						local loc_y = math.abs(-rx * s_h + ry * c_h)
						if loc_x > max_dx and loc_x < 1.5 then max_dx = loc_x end
						if loc_y > max_dy and loc_y < 1.0 then max_dy = loc_y end
					end
				end
			end
			if max_dx >= 0.72 and max_dy >= 0.34 then
				pool_hx = max_dx * 0.95
				pool_hy = max_dy * 0.95
			end
		end
	end

	-- Pick matching Pool Shark opponent (`shark_rico` or `shark_elena` — BOTH physically present!)
	local opps_payload: { any } = {}
	local pool_opp_id = "shark_rico"
	local pool_opp_name = "Rico 'Eight-Ball' Navarro"
	local pool_opp_skill = 0.78
	if td.opponents ~= nil then
		for _, oid in ipairs(td.opponents) do
			local od = Cat.get_opponent(oid)
			if od ~= nil then
				if td.game == "pool" then
					if math.random() < 0.45 and oid == "shark_elena" then
						pool_opp_id = od.id
						pool_opp_name = od.name
						pool_opp_skill = 0.88
					end
				else
					local rstack = st.rival_bankrolls[od.id] or od.bankroll
					if rstack < (td.big_blind or 100) * 10 then rstack = od.bankroll end
					table.insert(opps_payload, {
						id = od.id, name = od.name, title = od.title, stack = rstack,
						aggression = od.aggression, bluff_rate = od.bluff_rate, tightness = od.tightness,
						tell = od.tell, quip_win = od.quip_win, quip_lose = od.quip_lose, quip_bluff = od.quip_bluff,
					})
				end
			end
		end
	end

	active_session = {
		game = td.game,
		table_rt = tr,
		cam = cam,
		peek_blend = 0.0,
		want_peek = false,
		dice_side = -1,
		baccarat_dealing = false,
		orbit_yaw = 0.0,
		orbit_pitch = 0.0,
		tgt_orbit_yaw = 0.0,
		tgt_orbit_pitch = 0.0,
		pool_aim_ang = 0.0,
		pool_cue_x = 0.50,
		pool_cue_y = 0.50,
		pool_bih = false,
		pool_sim_id = pool_sim_id,
		pool_strike_sent = false,
		pool_half_x = pool_hx,
		pool_half_y = pool_hy,
		pool_opp_id = pool_opp_id,
		pool_ball_rot = {},
		hover_light = nil,
		session_wagered = 0,
		session_poker_wins = 0,
		last_poker_phase = -1,
		last_scene_t = State.now(),
		reels_moving = false,
		payline_time = 0,
	}

	-- Let native speech own its own subtitles. The hotel greeting pack and
	-- combat taunts are unrelated to table play.
	if td.game == "pool" then
		local opp = tr.rival_peds[pool_opp_id] or tr.dealer_ped
		if exists(opp) then
			local x, y, z = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 1.85, 0.0, 0.0)
			ncall("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", opp, x, y, z, 1.1, NO_ENTITY, false, 0, -1.0)
			play_native_ambient_speech(opp, "patron_chat")
		end
	else
		play_native_ambient_speech(tr.dealer_ped, "dealer_greet")
	end

	local pname = if Talk.get_protagonist() == "lucia" then "Lucia" else "Jason"
	local buyin_chips = if td.game == "poker" then math.min(st.chips, td.max_buyin or st.chips) else st.chips

	result_table, result_game = td.id, td.game
	local sent, accepted = pcall(vise.events.emit, "vicefix:casino_open", {
		game = td.game, table_id = td.id, label = td.label, tier = td.tier,
		min_bet = td.min_bet, max_bet = td.max_bet,
		sb = td.small_blind or 50, bb = td.big_blind or 100,
		min_buyin = td.min_buyin or td.min_bet, max_buyin = td.max_buyin or td.max_bet,
		chips = buyin_chips, jackpot = st.jackpot_pool,
		theme = td.theme or "sunset777", variant = td.theme or "european",
		player_name = pname, opp_name = pool_opp_name, opp_skill = pool_opp_skill,
		opponents = opps_payload,
	})
	if not sent or accepted == false then
		result_table, result_game = nil, nil
		end_table_session()
		play_snd("back")
		return
	end
	play_snd("select")
end

local function open_table_game(tr: TableRuntime)
	if not G.is_story_mode() then return end
	if active_session ~= nil or pending_sit ~= nil or alarm_hot then return end
	if G.is_other_ui_active("casino_game") then return end

	local td = tr.def
	local st = State.load()

	-- VIP Salon Gate enforcement (`CA-07`): requires Gold/Platinum/Sovereign status or $25K VIP Salon Pass!
	if td.zone == "vip_salon" and not State.has_vip_access() then
		local spk = vip_bouncer_ped or tr.dealer_ped
		casino_speak(spk, "Sovereign VIP Host", "bouncer_deny", "greet",
			"Sovereign VIP Salon is reserved for Gold members ($50K chips) or VIP Pass holders. Speak to the bouncer at the velvet rope for a $25,000 pass.", 4800)
		play_snd("back")
		return
	end

	local need_min = td.min_buyin or td.min_bet
	if not exists(tr.table_ent) or st.chips + total_player_funds() < need_min then
		play_native_ambient_speech(tr.dealer_ped or staff_handles["cashier_1"], "bouncer_deny")
		play_snd("back")
		return
	end

	if not G.ui_acquire("casino_game", "casino") then return end

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	local seat_dy = if td.game == "poker" then (if td.tier == "billionaire" then -1.52 else -1.36)
		elseif td.game == "slots" then -1.06
		elseif td.game == "pool" then -1.45
		else -1.18
	local sx, sy, sz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 0.0, seat_dy, 0.0)
	local fh = math.atan2(-(tr.x - sx), tr.y - sy)

	if exists(ped) then
		local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
		if px and py and pz and math.abs(pz - sz) < 1.65 and dist2d(px, py, sx, sy) <= 0.90 then
			launch_seated_game(tr)
			return
		end
		-- Physical walk-to-seat (`CA-02`, `NR-02` — ZERO teleport!)
		ncall("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", ped, sx, sy, sz, 1.35, NO_ENTITY, false, 0, -1.0)
		pending_sit = {
			kind = "table",
			target_x = sx, target_y = sy, target_z = sz,
			face_x = tr.x, face_y = tr.y, face_z = tr.z + 0.85,
			face_h = fh,
			elapsed = 0.0,
			reissue_t = 0.85,
			table_rt = tr,
			scen_hash = nil,
		}
		play_snd("select")
	else
		G.ui_release("casino_game")
	end
end

local function tick_pending_sit(dt: number)
	local ps = pending_sit
	if ps == nil then return end
	if alarm_hot then
		pending_sit = nil
		if ps.kind == "table" then G.ui_release("casino_game") end
		return
	end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then
		pending_sit = nil
		if ps.kind == "table" then G.ui_release("casino_game") end
		return
	end

	ps.elapsed += dt
	ps.reissue_t -= dt
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	local arrived = px and py and pz and math.abs(pz - ps.target_z) < 1.65
		and dist2d(px, py, ps.target_x, ps.target_y) <= 0.65
	if not arrived and ps.elapsed >= 4.0 then
		pending_sit = nil
		if ps.kind == "table" then G.ui_release("casino_game") end
		play_snd("back")
		return
	end
	if arrived then
		pending_sit = nil
		if ps.kind == "table" and ps.table_rt ~= nil then
			launch_seated_game(ps.table_rt)
		elseif ps.kind == "barstool" then
			local st_ent = if ps.stool_tag then prop_by_tag[ps.stool_tag] else nil
			if st_ent ~= nil and exists(st_ent) then
				ncall("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", ped, st_ent, false)
				ncall("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", st_ent, ped, false)
			end
			ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, ps.target_x, ps.target_y, ps.target_z + 0.08, false, false, false, 0.0)
			ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, ps.face_h)
			ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->",
				ped, ps.scen_hash or SCEN_SIT_BARSTOOL, -1, true, 0, ps.face_h, false)
		end
	elseif ps.reissue_t <= 0.0 then
		ps.reissue_t = 0.85
		ncall("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", ped, ps.target_x, ps.target_y, ps.target_z, 1.35, NO_ENTITY, false, 0, -1.0)
	end
end

-- ============================================================================
-- Cashier Cage, Luxury Cocktail Bar (All 6 Drinks!), VIP Gate & ATM Diegetic Actions
-- ============================================================================
local function quick_buy_chips(amt: number)
	if alarm_hot then return end
	local teller = staff_handles["cashier_1"]
	local nb = buy_chips(amt)
	if nb then
		casino_speak(teller, "Casino Cashier", "dealer_pay", "rent",
			"Here are " .. State.fmt_money(amt) .. " in Vice City Casino chips. Your stack is now " .. State.fmt_money(nb) .. ".", 4000)
		play_snd("select")
	else
		casino_speak(teller, "Casino Cashier", "dealer_greet", "greet",
			"You currently have " .. State.fmt_money(total_player_funds()) .. " available between BuckMe and Wallet.", 3600)
		play_snd("back")
	end
end

local function open_cashier_exchange_list()
	if alarm_hot or G.is_other_ui_active("casino_menu") or active_session ~= nil then return end
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	if not G.ui_acquire("casino_menu", "list") then return end
	exit_idle_cam_once()

	local st = State.load()
	local teller = staff_handles["cashier_1"]
	local labels: { any } = {
		"Buy $10,000 in Chips  (Stack: " .. State.fmt_money(st.chips) .. ")",
		"Buy $100,000 in Chips",
		"Buy $1,000,000 in Chips  (VIP)",
		"Buy $10,000,000 in Chips  (Billionaires' Table)",
		"Buy $100,000,000 in Chips  (Sovereign Whale)",
		"Cash Out All Chips (" .. State.fmt_money(st.chips) .. ")",
	}
	local ok_call, ok_open = pcall(GameUI.menu, labels, {
		highlight = 1, stay_open = false,
		on_select = function(idx: number)
			G.ui_release("casino_menu")
			if idx == 1 then quick_buy_chips(10000)
			elseif idx == 2 then quick_buy_chips(100000)
			elseif idx == 3 then quick_buy_chips(1000000)
			elseif idx == 4 then quick_buy_chips(10000000)
			elseif idx == 5 then quick_buy_chips(100000000)
			elseif idx == 6 then
				if alarm_hot or active_session then return end
				local cur = cash_out_chips()
				if cur == nil then
					play_snd("back")
				elseif cur > 0 then
					casino_speak(teller, "Casino Cashier", "dealer_pay", "rent",
						"Wired your entire " .. State.fmt_money(cur) .. " stack straight to BuckMe.", 4000)
					play_snd("select")
				else
					casino_speak(teller, "Casino Cashier", "dealer_greet", "greet",
						"No chips on account right now.", 3000)
					play_snd("back")
				end
			end
		end,
		on_cancel = function() G.ui_release("casino_menu"); play_snd("back") end,
	})
	if ok_call and ok_open == true then
		play_snd("select")
	else
		G.ui_release("casino_menu")
	end
end

local function bar_staff_ready(key: string): boolean
	local bartender = staff_handles[key]
	return not alarm_hot and bar_order == nil and active_session == nil and pending_sit == nil
		and exists(bartender) and ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", bartender, false) ~= true
end

local function can_receive_drink(order: BarOrder): boolean
	local ped = order.ped
	if alarm_hot or active_session or pending_sit or not casino_streamed then return false end
	if staff_handles[order.key] ~= order.bartender or not exists(order.bartender)
		or ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", order.bartender, false) == true then return false end
	if not exists(ped) or ped ~= ncall("PLAYER::PLAYER_PED_ID", "->h")
		or ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", ped, false) == true
		or ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) == true
		or exists(ncall("WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX", "h,i32->h", ped, 0)) then return false end
	local x, y, z = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	if not (x and y and z) or math.abs(z - order.z) > 1.8 or dist2d(x, y, order.x, order.y) > 4.4 then return false end
	local bx, by, bz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", order.bartender, true)
	if not (bx and by and bz) then return false end
	return math.abs(bz - order.z) < 1.8 and dist2d(bx, by, order.x, order.y) <= 2.8
end

local function decline_order(bartender: string, price: number)
	casino_speak(bartender, "Casino Bartender", "bartender", "greet",
		"Tab is " .. State.fmt_money(price) .. ". Try the ATM or cashier.", 3600)
	play_snd("back")
end

-- Reserve only the bartender. Walking away during the pour is free.
local function order_bar_drink(bartender_key: string, drink_idx: number)
	if not bar_staff_ready(bartender_key) then return end
	local dr = Cat.BAR.drinks[drink_idx]
	if not dr then return end
	local vip = bartender_key == "bartender_vip"
	local bar = if vip then Cat.BAR.vip else Cat.BAR.main
	local x, y, z = Cat.local_to_world(bar.lx, bar.ly, 0, 0)
	local bartender = staff_handles[bartender_key]
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	local order: BarOrder = { ped = ped, bartender = bartender, key = bartender_key, drink = drink_idx,
		x = x, y = y, z = z, elapsed = 0, served = false }
	if not can_receive_drink(order) then return end
	if total_player_funds() < dr.price then return decline_order(bartender, dr.price) end
	bar_order = order
	local dict = if vip then DICT_BAR_POUR_F else DICT_BAR_POUR_M
	local clip = if vip then CLIP_BAR_POS_F else CLIP_BAR_POS_M
	ncall("TASK::TASK_TURN_PED_TO_FACE_COORD", "h,v3,i32->", ped, x, y, z + 1.2, 650)
	play_scripted_anim(bartender, dict, clip, 3200, false)
	ncall("PED::_PED_APPLY_SPEECH_GESTURES", "h,u32->", bartender, GESTURE_SHOP)
end

local function tick_bar_order(dt: number)
	local order = bar_order
	if not order then return end
	order.elapsed += dt
	if order.served then
		if order.elapsed >= 4.4 then bar_order = nil end
		return
	end
	if not can_receive_drink(order) then bar_order = nil; return end
	if order.elapsed < 3.2 then return end
	local dr, bartender, ped = Cat.BAR.drinks[order.drink], order.bartender, order.ped
	order.served, order.elapsed = true, 0
	if not charge_funds(dr.price) then
		bar_order = nil
		return decline_order(bartender, dr.price)
	end
	local ddict = if Talk.get_protagonist() == "lucia" then DICT_DRINK_F else DICT_DRINK_M
	if ncall("STREAMING::HAS_ANIM_DICT_LOADED", "u32->b", ddict) == true then
		play_scripted_anim(ped, ddict, CLIP_DRINK_CHUG, 4200, false)
	else
		ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->",
			ped, SCEN_DRINK_BOTTLE, 4400, true, 0, -1.0, false)
	end
	ncall("PED::_ADD_PED_DRUNKNESS", "h,f32->", ped, dr.drunk_add)
	G.start_bar_refill(dr.heal, true, 1.35)
	play_snd("select")
	if dr.id == "billionaire" then
		play_native_ambient_speech(bartender, "bartender")
		Talk.play_conversation(bartender, "VIP Sommelier", "hotel_luxury", {
			{ line_id = "rent", text = "Popping the 1974 Sovereign Champagne! " .. dr.desc, dur_ms = 4000 },
			{
				speaker = "player", line_id = "reply", text = "Cheers to Vice City.",
				jason_text = "Now that tastes like a win. Pour another glass.",
				lucia_text = "Vintage 1974 — smooth as silk. Worth every dollar.",
				dur_ms = 3200,
			},
		})
	else
		casino_speak(bartender, "Casino Bartender", "bartender", "rent",
			"One " .. dr.name .. ", poured fresh. " .. dr.desc, 4200)
	end
end

local function open_bar_drinks_menu(bartender_key: string)
	if not bar_staff_ready(bartender_key) or G.is_other_ui_active("casino_menu") then return end
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	if not G.ui_acquire("casino_menu", "list") then return end
	exit_idle_cam_once()

	local labels: { any } = {}
	for _, dr in ipairs(Cat.BAR.drinks) do
		table.insert(labels, dr.name .. "  (" .. State.fmt_money(dr.price) .. ")")
	end
	local ok_call, ok_open = pcall(GameUI.menu, labels, {
		highlight = 1, stay_open = false,
		on_select = function(idx: number)
			G.ui_release("casino_menu")
			order_bar_drink(bartender_key, idx)
		end,
		on_cancel = function() G.ui_release("casino_menu"); play_snd("back") end,
	})
	if ok_call and ok_open == true then
		play_snd("select")
	else
		G.ui_release("casino_menu")
	end
end

local function sit_at_barstool(stools: { number }, prefix: string, ly: number, bar_ly: number)
	if alarm_hot or active_session ~= nil or pending_sit ~= nil then return end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local px, py = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	if not px or not py then return end
	local nearest: number? = nil
	local nearest_tag: string? = nil
	local distance = math.huge
	for i, x in ipairs(stools) do
		local tag = prefix .. tostring(i)
		if not exists(prop_by_tag[tag]) then continue end
		local wx, wy = Cat.local_to_world(x, ly, 0.0, 0.0)
		local d = dist2d(px, py, wx, wy)
		if d < distance then nearest = x; nearest_tag = tag; distance = d end
	end
	if nearest == nil then return end
	local sx, sy, sz, sh = Cat.local_to_world(nearest, ly, 0.0, 0.0)
	local fx, fy, fz = Cat.local_to_world(nearest, bar_ly, 1.15, 0.0)
	if distance <= 0.65 then
		local st_ent = if nearest_tag then prop_by_tag[nearest_tag] else nil
		if st_ent ~= nil and exists(st_ent) then
			ncall("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", ped, st_ent, false)
			ncall("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", st_ent, ped, false)
		end
		ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, sx, sy, sz + 0.08, false, false, false, 0.0)
		ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, sh)
		ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->",
			ped, SCEN_SIT_BARSTOOL, -1, true, 0, sh, false)
	else
		-- Physical walk to barstool (ZERO teleport — CA-02/NR-02!)
		ncall("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", ped, sx, sy, sz, 1.30, NO_ENTITY, false, 0, -1.0)
		pending_sit = {
			kind = "barstool",
			target_x = sx, target_y = sy, target_z = sz,
			face_x = fx, face_y = fy, face_z = fz,
			face_h = sh,
			elapsed = 0.0,
			reissue_t = 0.85,
			table_rt = nil,
			scen_hash = SCEN_SIT_BARSTOOL,
			stool_tag = nearest_tag,
		}
	end
	play_snd("select")
end

-- ============================================================================
-- Universal `LT` / `RMB` Focus Registration for EVERY Table, Bar, Cage, VIP Gate & ATM!
-- ============================================================================
local function table_play_verb(td: Cat.TableDef): string
	if td.game == "poker" then return I18n.t("casino_play_poker")
	elseif td.game == "blackjack" then return I18n.t("casino_play_bj")
	elseif td.game == "roulette" then return I18n.t("casino_play_roulette")
	elseif td.game == "slots" then return I18n.t("casino_play_slots")
	elseif td.game == "craps" then return I18n.t("casino_play_craps")
	elseif td.game == "baccarat" then return I18n.t("casino_play_baccarat")
	elseif td.game == "pool" then return I18n.t("casino_play_pool")
	end
	return td.label
end

local function register_all_casino_focus()
	if focus_registered then return end
	focus_registered = true

	-- 1. All 24 Playable 3D Gaming Tables, Slot Machines & 8-Ball Pool Table (12-Language Localized!)
	for _, tr in ipairs(TABLES_RT) do
		local td = tr.def
		local z_off = if td.game == "slots" then 1.25 else 0.88
		Focus.register({
			id = "casino_tbl_" .. td.id,
			entity = tr.table_ent,
			pos = { x = tr.x, y = tr.y, z = tr.z },
			name = td.label,
			role = if td.zone == "vip_salon" then tr_cas("role_vip") else I18n.t("casino_name"),
			max_dist = if td.game == "slots" then 1.85 else 2.45,
			min_dot = 0.74,
			z_offset = z_off,
			is_object = true,
			actions = function()
				return {
					{ label = table_play_verb(td), enabled = G.is_story_mode() and exists(tr.table_ent) and (not alarm_hot) and (pending_sit == nil), on_press = function() open_table_game(tr) end },
				}
			end,
		})
	end

	-- 2. Armored Cashier Cage Service Window (12-Language Localized; Buy/Cashout gated on `not alarm_hot` OR Rob Cage!)
	local cg = Cat.SECURITY.cashier_cage
	local cgx, cgy, cgz = Cat.local_to_world(cg.lx, cg.ly, 0.0, cg.rel_h)
	Focus.register({
		id = "casino_cashier_cage",
		pos = { x = cgx, y = cgy, z = cgz },
		name = I18n.t("casino_cashier"),
		role = tr_cas("role_chip_exchange"),
		max_dist = 4.0,
		min_dot = 0.72,
		z_offset = 1.25,
		is_object = true,
		allow_armed = true,
		actions = function()
			return {
				{ label = tr_cas("cashier_exchange"), enabled = not alarm_hot, on_press = open_cashier_exchange_list },
				{ label = tr_cas("cashier_quick_100k"), enabled = not alarm_hot, on_press = function() quick_buy_chips(100000) end },
				{ label = tr_cas("cashier_rob"), enabled = robbery_ready.cage and active_session == nil and pending_sit == nil, on_press = function()
					pcall(vise.events.emit, "vicefix:casino_heist_trigger", { target = "cage" })
				end },
			}
		end,
	})

	-- 3. Both Luxury Cocktail Bars (Main Hall Bar & VIP Mini-Bar — ALL 6 Drinks, 12-Language Localized!)
	local mbx, mby, mbz = Cat.local_to_world(Cat.BAR.main.lx, Cat.BAR.main.ly, 0.0, 0.0)
	Focus.register({
		id = "casino_bar_main",
		pos = { x = mbx, y = mby, z = mbz },
		name = I18n.t("casino_bar"),
		role = tr_cas("role_luxury_bar"),
		max_dist = 4.4,
		min_dot = 0.70,
		z_offset = 1.15,
		is_object = true,
		actions = function()
			local available = bar_staff_ready("bartender_main")
			return {
				{ label = tr_cas("bar_menu"), enabled = available, on_press = function() open_bar_drinks_menu("bartender_main") end },
				{ label = tr_cas("bar_vice_sunset"), enabled = available, on_press = function() order_bar_drink("bartender_main", 1) end },
				{ label = tr_cas("bar_sit"), enabled = not alarm_hot and bar_order == nil, on_press = function() sit_at_barstool(MAIN_STOOLS, "bar_stool_", 5.35, 6.6) end },
			}
		end,
	})

	local vbx, vby, vbz = Cat.local_to_world(Cat.BAR.vip.lx, Cat.BAR.vip.ly, 0.0, 0.0)
	Focus.register({
		id = "casino_bar_vip",
		pos = { x = vbx, y = vby, z = vbz },
		name = tr_cas("vip_bar_name"),
		role = tr_cas("role_vip"),
		max_dist = 4.0,
		min_dot = 0.72,
		z_offset = 1.15,
		is_object = true,
		actions = function()
			local available = bar_staff_ready("bartender_vip")
			return {
				{ label = tr_cas("vip_bar_menu"), enabled = available, on_press = function() open_bar_drinks_menu("bartender_vip") end },
				{ label = tr_cas("vip_champagne"), enabled = available, on_press = function() order_bar_drink("bartender_vip", 6) end },
				{ label = tr_cas("bar_sit"), enabled = not alarm_hot and bar_order == nil, on_press = function() sit_at_barstool(VIP_STOOLS, "vip_stool", 7.2, 8.2) end },
			}
		end,
	})

	-- 4. Sovereign VIP Salon Archway Bouncer Gate (`CA-07` — bound to `guard_vip_door` ped, 12-Language Localized!)
	local bnx, bny, bnz = Cat.local_to_world(38.6, -5.6, 0.0, 1.5708)
	Focus.register({
		id = "casino_vip_bouncer",
		entity = vip_bouncer_ped,
		pos = { x = bnx, y = bny, z = bnz },
		name = tr_cas("vip_bouncer_name"),
		role = tr_cas("role_vip"),
		max_dist = 4.2,
		min_dot = 0.72,
		z_offset = 1.10,
		actions = function()
			local has_vip = State.has_vip_access()
			if has_vip then
				return {
					{
						label = tr_cas("vip_status"),
						enabled = not alarm_hot,
						on_press = function()
							local st = State.load()
							play_native_ambient_speech(vip_bouncer_ped, "bouncer_ok")
							Talk.play_conversation(vip_bouncer_ped, "VIP Bouncer", "hotel_luxury", {
								{ line_id = "greet", text = "Right this way — " .. string.upper(st.vip_tier) .. " status cleared. The Billionaires' Table is live.", dur_ms = 3800 },
								{
									speaker = "player", line_id = "reply", text = "Appreciate it.",
									jason_text = "Thanks, big guy. Keep the riffraff out.",
									lucia_text = "Always good to be on the list.",
									dur_ms = 2800,
								},
							})
						end,
					},
				}
			end
			return {
				{
					label = tr_cas("vip_buy_pass"),
					enabled = not alarm_hot,
					on_press = function()
						if alarm_hot or State.has_vip_access() then return end
						if charge_funds(25000, function() State.set_vip_pass(true) end) then
							play_native_ambient_speech(vip_bouncer_ped, "bouncer_ok")
							Talk.play_conversation(vip_bouncer_ped, "VIP Bouncer", "hotel_luxury", {
								{ line_id = "rent", text = "You're on the Sovereign list permanently. Step past the gold ropes.", dur_ms = 3800 },
								{
									speaker = "player", line_id = "reply", text = "Let's see the high rollers.",
									jason_text = "Twenty-five grand just to walk past a rope? Better be worth it.",
									lucia_text = "Watch me make that twenty-five grand back on the first hand.",
									dur_ms = 3400,
								},
							})
							play_snd("select")
						else
							casino_speak(vip_bouncer_ped, "VIP Bouncer", "bouncer_deny", "greet",
								"VIP Salon Pass is $25,000 — or hold $50,000 in Casino chips to qualify automatically.", 4200)
							play_snd("back")
						end
					end,
				},
			}
		end,
	})

	-- 5. Both Indoor Bank of Liberty ATMs in Grand Entry Foyer (12-Language Localized, ZERO toast narrator!)
	for i, atm in ipairs(Cat.SECURITY.atms) do
		local ax, ay, az = Cat.local_to_world(atm.lx, atm.ly, 0.0, atm.rel_h)
		Focus.register({
			id = "casino_" .. atm.id,
			entity = prop_by_tag[atm.id],
			pos = { x = ax, y = ay, z = az },
			name = I18n.t("casino_atm") .. " #" .. tostring(i),
			role = "Bank of Liberty",
			max_dist = 3.2,
			min_dot = 0.74,
			z_offset = 1.25,
			is_object = true,
			allow_armed = true,
			actions = function()
				return {
					{ label = tr_cas("atm_balance"), enabled = not alarm_hot, on_press = function()
						local st = State.load()
						local sub = (vise :: any).subtitle
						local msg = "Bank of Liberty — BuckMe: " .. State.fmt_money(get_balance(BUCKME))
							.. " | Wallet: " .. State.fmt_money(get_balance(WALLET))
							.. " | Casino Chips: " .. State.fmt_money(st.chips)
						if type(sub) == "table" and type(sub.show) == "function" then
							pcall(sub.show, msg, 5500)
						end
						play_snd("select")
					end },
					{ label = tr_cas("atm_buy_25k"), enabled = not alarm_hot, on_press = function() quick_buy_chips(25000) end },
					{ label = tr_cas("atm_pry"), enabled = robbery_ready.atm and active_session == nil and pending_sit == nil, on_press = function()
						pcall(vise.events.emit, "vicefix:casino_heist_trigger", { target = "atm", atm_id = atm.id })
					end },
				}
			end,
		})
	end
end

-- ============================================================================
-- Living Casino Staff, Dealers, Named Billionaires, Pit Bosses, Cocktail Servers & Patrons
-- ============================================================================
local function enqueue_npc(model: string, lx: number, ly: number, rel_h: number, scen: number, tag: string, on_ready: (string) -> ())
	local wx, wy, wz, wh = Cat.local_to_world(lx, ly, 0.0, rel_h)
	table.insert(npc_queue, {
		model = model, x = wx, y = wy, z = wz, h = wh,
		scen = scen, tag = tag, on_ready = on_ready,
	})
end

local function queue_all_casino_npcs()
	if npcs_queued then return end
	npcs_queued = true
	table.clear(npc_queue)
	table.clear(stationed_staff)
	table.clear(living_walkers)
	npc_queue_cursor = 1
	local PEDS = Cat.MODELS.peds

	-- 1. Entry Foyer Hostess (Two-way Jason/Lucia welcome — cleanly 1.30m behind console table!)
	enqueue_npc(PEDS.hostess_f, 6.55, -1.8, 1.5708, SCEN_TABLET, "cas_hostess", function(ped)
		staff_handles["hostess"] = ped
		local wx, wy, wz, wh = Cat.local_to_world(6.55, -1.8, 0.0, 1.5708)
		table.insert(stationed_staff, { ped = ped, x = wx, y = wy, z = wz, h = wh, scen = SCEN_TABLET })
		Focus.register({
			id = "casino_hostess", entity = ped, name = "Elena — Casino Hostess", role = "Concierge", max_dist = 4.5,
			actions = function()
				return {
					{ label = tr_cas("hostess_ask"), enabled = not alarm_hot, on_press = function()
						play_native_ambient_speech(ped, "dealer_greet")
						Talk.play_conversation(ped, "Elena — Casino Hostess", "hotel_luxury", {
							{
								line_id = "greet",
								text = "Welcome to Vice City Casino! Cashier Cage is to your left, ten 3-reel and 5-reel slots plus table games straight ahead, 8-Ball Pool by the Cocktail Bar, and the Sovereign Billionaires' Salon past the gold archway.",
								dur_ms = 5600,
							},
							{
								speaker = "player", line_id = "reply", text = "Looks like a serious setup.",
								jason_text = "Whole floor's humming tonight. Think I'll try my luck at the tables.",
								lucia_text = "Clean layout, high limits — I like how this place runs.",
								dur_ms = 3400,
							},
						})
					end },
				}
			end,
		})
	end)

	-- 2. Cashier Cage Tellers
	enqueue_npc(PEDS.teller_f, 5.7, 4.6, 3.14159, SCEN_COUNTER, "cas_teller_1", function(ped)
		staff_handles["cashier_1"] = ped
		local wx, wy, wz, wh = Cat.local_to_world(5.7, 4.6, 0.0, 3.14159)
		table.insert(stationed_staff, { ped = ped, x = wx, y = wy, z = wz, h = wh, scen = SCEN_COUNTER })
	end)
	enqueue_npc(PEDS.teller_m, 7.6, 4.6, 3.14159, SCEN_COUNTER, "cas_teller_2", function(ped)
		staff_handles["cashier_2"] = ped
		local wx, wy, wz, wh = Cat.local_to_world(7.6, 4.6, 0.0, 3.14159)
		table.insert(stationed_staff, { ped = ped, x = wx, y = wy, z = wz, h = wh, scen = SCEN_COUNTER })
	end)

	-- 3. Luxury Cocktail Bar & VIP Mini-Bar Bartenders
	enqueue_npc(PEDS.bartender_m, 19.0, 8.2, 3.14159, SCEN_COUNTER, "cas_bar_main", function(ped)
		staff_handles["bartender_main"] = ped
		local wx, wy, wz, wh = Cat.local_to_world(19.0, 8.2, 0.0, 3.14159)
		table.insert(stationed_staff, { ped = ped, x = wx, y = wy, z = wz, h = wh, scen = SCEN_COUNTER })
	end)
	enqueue_npc(PEDS.bartender_f, 44.5, 9.4, 3.14159, SCEN_COUNTER, "cas_bar_vip", function(ped)
		staff_handles["bartender_vip"] = ped
		local wx, wy, wz, wh = Cat.local_to_world(44.5, 9.4, 0.0, 3.14159)
		table.insert(stationed_staff, { ped = ped, x = wx, y = wy, z = wz, h = wh, scen = SCEN_COUNTER })
	end)

	-- 4. Table Dealers + Seated Poker Billionaires & Rivals + BOTH Pool Sharks (matching models!)
	for _, tr in ipairs(TABLES_RT) do
		local td = tr.def
		if td.game == "pool" then
			-- Spawn BOTH Rico (by table) AND Elena (by Pool Parlor lounge) so selected opponent ALWAYS matches!
			local rico = Cat.get_opponent("shark_rico")
			if rico ~= nil then
				local rx, ry, rz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 1.85, 0.0, 0.0)
				table.insert(npc_queue, {
					model = rico.ped_model, x = rx, y = ry, z = rz, h = (tr.h + 1.5708) % (math.pi * 2.0),
					scen = SCEN_ARMS_CROSSED, tag = "cas_pool_rico",
					on_ready = function(ped)
						tr.dealer_ped = ped
						tr.rival_peds["shark_rico"] = ped
						table.insert(rival_handles, ped)
					end,
				})
			end
			local elena = Cat.get_opponent("shark_elena")
			if elena ~= nil then
				local ex, ey, ez = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 1.75, 1.35, 0.0)
				table.insert(npc_queue, {
					model = elena.ped_model, x = ex, y = ey, z = ez, h = (tr.h + 2.25) % (math.pi * 2.0),
					scen = SCEN_WAIT, tag = "cas_pool_elena",
					on_ready = function(ped)
						tr.rival_peds["shark_elena"] = ped
						table.insert(rival_handles, ped)
					end,
				})
			end
		elseif td.dealer_model ~= nil then
			table.insert(npc_queue, {
				model = td.dealer_model, x = tr.dealer_x, y = tr.dealer_y, z = tr.z, h = tr.dealer_h,
				scen = SCEN_COUNTER, tag = "cas_dlr_" .. td.id,
				on_ready = function(ped) tr.dealer_ped = ped end,
			})
		end

		if td.game == "poker" and td.opponents ~= nil then
			local is_vip = (td.tier == "billionaire")
			local rx_rad = if is_vip then 1.78 else 1.62
			local ry_rad = if is_vip then 1.16 else 1.08
			local rival_angs = poker_seats(td)
			for oi, oid in ipairs(td.opponents) do
				local od = Cat.get_opponent(oid)
				local ang = rival_angs[oi + 1]
				if od ~= nil and ang ~= nil then
					local rx, ry, rz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, math.cos(ang) * rx_rad, math.sin(ang) * ry_rad, 0.0)
					local rh = math.atan2(-(tr.x - rx), tr.y - ry)
					table.insert(npc_queue, {
						model = od.ped_model, x = rx, y = ry, z = rz, h = rh,
						scen = SCEN_SIT_TABLE, tag = "cas_riv_" .. td.id .. "_" .. od.id,
						chair_tag = td.id .. "_ch_" .. tostring(oi + 1),
						on_ready = function(ped)
							tr.rival_peds[od.id] = ped
							table.insert(rival_handles, ped)
						end,
					})
				end
			end
		end
	end

	-- 5. Living Patrolling Pit Bosses, Roving Cocktail Servers & Walking Casino Patrons (`CA-10`!)
	for _, rdef in ipairs(Cat.LIVING_ROUTES) do
		local wp1 = rdef.waypoints[1]
		if wp1 ~= nil then
			local walker: LivingWalker = {
				def = rdef, ped = nil, wp_idx = 1, phase = "dwell", timer = wp1.dwell * 0.5, reissue_t = 0.0,
			}
			table.insert(living_walkers, walker)
			enqueue_npc(rdef.model, wp1.lx, wp1.ly, wp1.rel_h, wp1.scen, "cas_live_" .. rdef.id, function(ped)
				walker.ped = ped
			end)
		end
	end
end

local function tick_npc_queue(dt: number)
	if alarm_hot or not casino_streamed or not arch_floor_ready then return end
	if not npcs_queued then queue_all_casino_npcs() end
	if npc_queue_cursor > #npc_queue then return end

	npc_spawn_cd -= dt
	if npc_spawn_cd > 0.0 then return end
	npc_spawn_cd = 0.20

	local item = npc_queue[npc_queue_cursor]
	npc_queue_cursor += 1

	-- NEVER spawn a seated poker rival before their physical chair exists underneath them (ZERO air-sitting!)
	if item.scen == SCEN_SIT_TABLE and item.chair_tag ~= nil then
		local ch_ready = prop_by_tag[item.chair_tag]
		if ch_ready == nil or not exists(ch_ready) then
			if #npc_queue < 220 then
				table.insert(npc_queue, item)
			end
			return
		end
	end

	npc_cast:spawn_async({
		model = item.model,
		x = item.x, y = item.y, z = item.z + 0.05,
		heading = item.h,
		snap_ground = false,
		invincible = true,
		block_non_temp_events = true,
		mission_entity = true,
		behavior = "none",
		tag = item.tag,
	}, function(ped)
		if ped ~= nil and exists(ped) then
			-- A request can finish after an alarm or an unload. Do not put
			-- a fresh invincible patron into the evacuation.
			if not casino_streamed or alarm_hot then
				npc_cast:delete(ped)
				if casino_streamed then table.insert(npc_queue, item) end
				return
			end
			if item.scen == SCEN_SIT_TABLE then
				-- Suppress ped-vs-chair collision depenetration & freeze flush inside chair cushion (never pop onto backrest!)
				if item.chair_tag ~= nil then
					local ch_ent = prop_by_tag[item.chair_tag]
					if ch_ent ~= nil and exists(ch_ent) then
						ncall("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", ped, ch_ent, false)
						ncall("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", ch_ent, ped, false)
					end
				end
				ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, item.x, item.y, item.z + 0.44, false, false, false, 0.0)
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, item.h)
				Talk.setup_living_npc(ped, item.scen, item.h)
				ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true)
			else
				ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, item.x, item.y, item.z + 1.0, false, false, false, 0.0)
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, item.h)
				Talk.setup_living_npc(ped, item.scen, item.h)
			end
			item.on_ready(ped)
		end
	end)
end

-- Drive Pit Bosses, Roving Cocktail Servers & Walking Patrons through authentic multi-step routines!
local function tick_living_casino_npcs(dt: number)
	if alarm_hot or not casino_streamed then return end

	staff_maintain_t += dt
	if staff_maintain_t >= 2.5 then
		staff_maintain_t = 0.0
		for _, ss in ipairs(stationed_staff) do
			if (not bar_order or bar_order.bartender ~= ss.ped) and exists(ss.ped) then
				Talk.maintain_living_npc(ss.ped, ss.x, ss.y, ss.z, ss.h, ss.scen, nil)
			end
		end
	end

	for _, w in ipairs(living_walkers) do
		local ped = w.ped
		if ped ~= nil and exists(ped) and ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", ped, false) ~= true then
			local wp = w.def.waypoints[w.wp_idx]
			if wp ~= nil then
				local wx, wy, wz, wh = Cat.local_to_world(wp.lx, wp.ly, 0.0, wp.rel_h)
				if w.phase == "dwell" then
					w.timer -= dt
					if w.timer <= 0.0 then
						w.wp_idx = (w.wp_idx % #w.def.waypoints) + 1
						local nxt = w.def.waypoints[w.wp_idx]
						local nx, ny, nz = Cat.local_to_world(nxt.lx, nxt.ly, 0.0, nxt.rel_h)
						ncall("TASK::CLEAR_PED_TASKS", "h->", ped)
						ncall("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", ped, nx, ny, nz, 1.05, NO_ENTITY, false, 0, -1.0)
						w.phase = "walk"
						w.timer = 22.0
						w.reissue_t = 3.5
					end
				else
					w.timer -= dt
					w.reissue_t -= dt
					local px, py = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
					if px and py and dist2d(px, py, wx, wy) <= 0.95 then
						w.phase = "dwell"
						w.timer = wp.dwell
						ncall("TASK::CLEAR_PED_TASKS", "h->", ped)
						ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->",
							ped, wp.scen, -1, false, 0, wh, false)
					elseif w.timer <= 0.0 then
						-- A blocked route is not an arrival. Skip this stop without
						-- performing the destination scenario in the aisle.
						ncall("TASK::CLEAR_PED_TASKS", "h->", ped)
						w.phase = "dwell"
						w.timer = 0.6
					elseif w.reissue_t <= 0.0 then
						w.reissue_t = 3.5
						ncall("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", ped, wx, wy, wz, 1.05, NO_ENTITY, false, 0, -1.0)
					end
				end
			end
		end
	end
end

-- ============================================================================
-- Prop & Valet Supercar Streamer Tick
-- ============================================================================
local function bind_spawned_prop(sp: PropSpec, h: string)
	prop_by_tag[sp.tag] = h
	if sp.tag == "arch_col_1" then
		arch_floor_ready = true
		pcall(vise.events.emit, "vicefix:casino_arch_ready", { ready = true })
	elseif string.sub(sp.tag, 1, 10) == "atm_foyer_" then
		Focus.set_entity("casino_" .. sp.tag, h)
	end
	if sp.table_id ~= nil then
		local tr = TABLES_BY_ID[sp.table_id]
		if tr ~= nil then
			if sp.sub_kind == "table" then
				tr.table_ent = h
				Focus.set_entity("casino_tbl_" .. tr.def.id, h)
			elseif sp.sub_kind == "rotor" then
				tr.rotor_ent = h
			elseif sp.sub_kind == "ball" then
				tr.ball_ent = h
			elseif sp.sub_kind == "craps_puck" then
				tr.puck_ent = h
				ncall("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", h, 3.1415926, 0.0, tr.h, ROT_ZYX, true)
			elseif sp.sub_kind == "reel" and sp.sub_idx ~= nil then
				tr.reel_ents[sp.sub_idx] = h
			elseif sp.sub_kind == "lever" then
				tr.lever_ent = h
			elseif sp.sub_kind == "die" and sp.sub_idx ~= nil then
				tr.die_ents[sp.sub_idx] = h
			elseif sp.sub_kind == "pool_ball" and sp.sub_idx ~= nil then
				tr.pool_balls[sp.sub_idx] = h
			elseif sp.sub_kind == "pool_cue" then
				tr.pool_cue = h
			end
		end
	end
end

-- RAGE has a shared script-entity pool across all venues. Keep the
-- architectural shell stable. Stream detail only around the player and
-- retain a wider exit margin so a step backwards never churns the rack.
local function prop_in_range(sp: PropSpec, px: number, py: number, loaded: boolean): boolean
	if sp.priority <= 2 then return true end
	local r = 37.0
	if sp.sub_kind == "reel" then
		r = 12.0
	elseif sp.sub_kind == "lever" then
		r = 9.0
	elseif sp.sub_kind == "pool_ball" or sp.sub_kind == "pool_cue" then
		r = 9.0
	elseif sp.sub_kind == "ball" or sp.sub_kind == "die" or sp.sub_kind == "craps_puck" then
		r = 11.0
	elseif sp.priority == 4 then
		r = if string.find(sp.tag, "pend", 1, true) then 40.0 else 24.0
	end
	if loaded then r += if sp.sub_kind == "reel" then 2.25 else 5.0 end
	return (sp.x-px)^2 + (sp.y-py)^2 < r*r
end

local function unbind_detail(sp: PropSpec)
	local tr = if sp.table_id then TABLES_BY_ID[sp.table_id] else nil
	if not tr then return end
	if sp.sub_kind == "table" then
		tr.table_ent = nil
	elseif sp.sub_kind == "rotor" then tr.rotor_ent = nil
	elseif sp.sub_kind == "ball" then tr.ball_ent = nil
	elseif sp.sub_kind == "lever" then tr.lever_ent = nil
	elseif sp.sub_kind == "pool_cue" then tr.pool_cue = nil
	elseif sp.sub_kind == "craps_puck" then tr.puck_ent = nil
	elseif sp.sub_kind == "reel" and sp.sub_idx then tr.reel_ents[sp.sub_idx] = nil
	elseif sp.sub_kind == "pool_ball" and sp.sub_idx then tr.pool_balls[sp.sub_idx] = nil
	elseif sp.sub_kind == "die" and sp.sub_idx then tr.die_ents[sp.sub_idx] = nil end
end

local function tick_prop_streamer(dt: number, px: number, py: number)
	for i = #pending_props, 1, -1 do
		local job = pending_props[i]
		job.age += dt
		local ok, st, h = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", job.req_id)
		if ok and st == 2 and exists(h) then
			local hs = h :: string
			ncall("VISE::_CREATE_RELEASE", "u32->b", job.req_id)
			ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", job.spec.model)
			if casino_streamed then
				ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", hs, job.spec.x, job.spec.y, job.spec.z, false, false, false, 0.0)
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", hs, job.spec.h)
				ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", hs, true)
				ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", hs, true)
				bind_spawned_prop(job.spec, hs)
			else
				delete_object_clean(hs)
			end
			table.remove(pending_props, i)
		elseif (ok and (st == 0 or st == 3)) or job.age > 7.0 then
			ncall("VISE::_CREATE_RELEASE", "u32->b", job.req_id)
			ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", job.spec.model)
			prop_spawned_idx[job.idx] = nil
			prop_req_cd[job.idx] = 0.45
			table.remove(pending_props, i)
		end
	end

	prop_watchdog_t += dt
	if casino_streamed and prop_watchdog_t >= 1.0 then
		prop_watchdog_t = 0.0
		local in_flight: { [number]: boolean } = {}
		for _, job in ipairs(pending_props) do in_flight[job.idx] = true end
		for idx, sp in ipairs(PROP_BLUEPRINT) do
			if prop_spawned_idx[idx] and not in_flight[idx] then
				local h = prop_by_tag[sp.tag]
				if not exists(h) or not prop_in_range(sp, px, py, true) then
					unbind_detail(sp)
					delete_object_clean(h)
					prop_by_tag[sp.tag] = nil
					prop_spawned_idx[idx] = nil
					prop_req_cd[idx] = 0.0
					prop_done_logged = false
					if sp.tag == "arch_col_1" then arch_floor_ready = false end
				end
			end
		end
	end

	if casino_streamed and #pending_props < 16 then
		local spawned_now = 0
		local requested_now = 0
		local remaining = 0
		for idx, sp in ipairs(PROP_BLUEPRINT) do
			if not prop_spawned_idx[idx] and prop_in_range(sp, px, py, false) then
				remaining += 1
				if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", sp.model) == true then
					if #pending_props < 16 and spawned_now < 10 then
						local req = ncall("VISE::_CREATE_OBJECT_TRACKED", "u64,v3,b->u32", sp.model, sp.x, sp.y, sp.z, false)
						if type(req) == "number" and req > 0 then
							prop_spawned_idx[idx] = true
							table.insert(pending_props, { idx = idx, req_id = req, spec = sp, age = 0.0 })
							spawned_now += 1
						end
					end
				elseif requested_now < 20 then
					local cd = (prop_req_cd[idx] or 0.0) - dt
					if cd <= 0.0 then
						ncall("STREAMING::REQUEST_MODEL", "u64->", sp.model)
						prop_req_cd[idx] = 1.2
						requested_now += 1
					else
						prop_req_cd[idx] = cd
					end
				end
			end
		end
		if remaining == 0 and #pending_props == 0 and not prop_done_logged then
			prop_done_logged = true
			local count = 0
			for _ in pairs(prop_by_tag) do count += 1 end
			vise.log("[ViceCityCasino] Nearby objects ready (" .. tostring(count) .. ")")
		end
	end

	-- Exterior Signature Valet Supercar (clean leak-free streaming!)
	if casino_streamed and not Cat.PIER and not exists(valet_veh) then
		if valet_req_id > 0 then
			local ok, st, vh = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", valet_req_id)
			if ok and st == 2 and exists(vh) then
				local vs = vh :: string
				ncall("VISE::_CREATE_RELEASE", "u32->b", valet_req_id)
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", VALET_CAR.model)
				valet_req_id = 0
				valet_veh = vs
				ncall("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", vs, false, 0, false)
				ncall("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", vs, 2)
			elseif ok and (st == 0 or st == 3) then
				ncall("VISE::_CREATE_RELEASE", "u32->b", valet_req_id)
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", VALET_CAR.model)
				valet_req_id = 0
			end
		elseif ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", VALET_CAR.model) == true then
			local req = ncall("VISE::_CREATE_VEHICLE_TRACKED", "u64,v3,f32->u32", VALET_CAR.model, VALET_CAR.x, VALET_CAR.y, VALET_CAR.z, VALET_CAR.h)
			if type(req) == "number" and req > 0 then valet_req_id = req end
		else
			ncall("STREAMING::REQUEST_MODEL", "u64->", VALET_CAR.model)
		end
	end
end

local function despawn_casino_world()
	if not casino_streamed then return end
	casino_streamed = false
	bar_order = nil
	arch_floor_ready = false
	npcs_queued = false
	focus_registered = false
	apply_vanilla_foyer_hides(false)
	if pending_sit ~= nil then
		if pending_sit.kind == "table" then G.ui_release("casino_game") end
		pending_sit = nil
	end
	clear_active_pieces()
	Focus.clear_all()
	for _, job in ipairs(pending_props) do
		ncall("VISE::_CREATE_RELEASE", "u32->b", job.req_id)
		ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", job.spec.model)
	end
	table.clear(pending_props)
	for _, h in pairs(prop_by_tag) do
		delete_object_clean(h)
	end
	table.clear(prop_by_tag)
	table.clear(prop_spawned_idx)
	table.clear(prop_req_cd)
	prop_done_logged = false
	if valet_req_id > 0 then
		ncall("VISE::_CREATE_RELEASE", "u32->b", valet_req_id)
		ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", VALET_CAR.model)
		valet_req_id = 0
	end
	if exists(valet_veh) then
		local vs = valet_veh :: string
		ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", vs, 0.0, 0.0, -500.0, false, false, false, 0.0)
		pcall(vise.events.emit, "boat_dealer:delete", hex_handle(vs))
	end
	valet_veh = nil
	for _, tr in ipairs(TABLES_RT) do
		tr.table_ent = nil; tr.rotor_ent = nil; tr.ball_ent = nil; tr.puck_ent = nil; tr.lever_ent = nil
		table.clear(tr.reel_ents); table.clear(tr.die_ents); table.clear(tr.pool_balls)
		tr.pool_cue = nil; tr.dealer_ped = nil; table.clear(tr.rival_peds)
	end
	table.clear(staff_handles)
	table.clear(stationed_staff)
	table.clear(rival_handles)
	table.clear(living_walkers)
	vip_bouncer_ped = nil
	pcall(function() npc_cast:cleanup() end)
end

-- ============================================================================
-- C++ Bridge & Heist Event Listeners (Deadlock-Proof Settlement, Tells & Alarm!)
-- ============================================================================
vise.events.on("vicefix:casino_vip_bouncer_ready", function(ev: any)
	if type(ev) ~= "table" then return end
	local h = hex_pair_to_handle(ev.lo, ev.hi)
	if h == nil and exists(ev.ped) then h = ev.ped :: string end
	if h ~= nil and exists(h) then
		vip_bouncer_ped = h
		Focus.set_entity("casino_vip_bouncer", h)
	end
end)

vise.events.on("vicefix:casino_result", function(res: any)
	if type(res) ~= "table" or res.session_closed ~= true or result_table == nil
		or res.table_id ~= result_table or res.game ~= result_game then return end
	result_table, result_game = nil, nil
	local s_snap = active_session
	local ok_err, err_msg = pcall(function()
		local delta = tonumber(res.chip_delta) or 0
		local wagered = tonumber(res.total_wagered) or (if s_snap ~= nil then s_snap.session_wagered else 0)
		local hands = tonumber(res.poker_hands_played) or 0
		local pwins = tonumber(res.poker_hands_won) or (if s_snap ~= nil then s_snap.session_poker_wins else 0)
		local slot_pool = if res.game == "slots" then tonumber(res.jackpot_pool) else nil
		State.settle(delta, wagered, hands, pwins, res.pool_won == true, slot_pool)

		-- Diegetic spoken dealer/opponent wrap-up via native GTA VI ambient speech FIRST (`CA-10`)!
		local spk_ped = if s_snap ~= nil then (if s_snap.game == "pool" then (s_snap.table_rt.rival_peds[s_snap.pool_opp_id] or s_snap.table_rt.dealer_ped) else s_snap.table_rt.dealer_ped) else nil
		if res.hit_jackpot == true then
			casino_speak(spk_ped, "Casino Floor Host", "patron_win", "rent",
				"MEGA VICE JACKPOT! " .. State.fmt_money(math.max(0, delta)) .. " in chips credited straight to your stack!", 5200)
		elseif res.poker_billionaire_win == true then
			casino_speak(spk_ped, "Sovereign Croupier", "dealer_pay", "rent",
				"Remarkable session — " .. State.fmt_money(math.max(0, delta)) .. " taken off the Sovereign Table.", 4800)
		elseif delta > 0 and exists(spk_ped) then
			casino_speak(spk_ped, "Dealer", "dealer_pay", "rent",
				"Coloring up — +" .. State.fmt_money(delta) .. " in chips. Pleasure having you at the table.", 3800)
		end
	end)
	if not ok_err then
		vise.log("[ViceCityCasino] casino_result error: " .. tostring(err_msg))
	end
	-- A delayed result must not release an unrelated interaction lock.
	if s_snap ~= nil and active_session == s_snap then end_table_session() end
end)

vise.events.on("vicefix:casino_npc_event", function(ev: any)
	if type(ev) ~= "table" then return end
	local kind = if type(ev.kind) == "string" then ev.kind else ""
	local line = if type(ev.line) == "string" then ev.line else ""
	local sid = if type(ev.seat_id) == "string" then ev.seat_id else ""

	local ped = if active_session ~= nil then active_session.table_rt.rival_peds[sid] else nil
	if ped == nil and active_session ~= nil then
		if active_session.game == "pool" then
			ped = active_session.table_rt.rival_peds[active_session.pool_opp_id] or active_session.table_rt.dealer_ped
		else
			ped = active_session.table_rt.dealer_ped
		end
	end

	-- Physical RDR2-style rival tell animation/gesture (observable right on the 3D ped, ZERO HUD text!)
	if kind == "npc_tell" then
		if exists(ped) and active_session ~= nil then
			local tr = active_session.table_rt
			ncall("PED::_PED_APPLY_SPEECH_GESTURES", "h,u32->", ped, GESTURE_TALK)
			if exists(tr.table_ent) then
				ncall("TASK::TASK_LOOK_AT_ENTITY", "h,h,i32,b,i32,u64->", ped, tr.table_ent, 2200, false, 2, 0)
			end
		end
		return
	end

	if line == "" or not exists(ped) or kind == "dealer_speak" then return end
	local mood = ev.mood
	if mood == "cheer" or mood == "celebrate" or mood == "win" then
		play_native_ambient_speech(ped, if kind == "hand_won" then "dealer_pay" else "patron_win")
	elseif mood == "groan" or mood == "lose" then
		play_native_ambient_speech(ped, "patron_lose")
	else
		ncall("PED::_PED_APPLY_SPEECH_GESTURES", "h,u32->", ped, GESTURE_TALK)
	end
end)

vise.events.on("vicefix:casino_alarm_state", function(ev: any)
	if type(ev) ~= "table" then return end
	alarm_hot = (ev.active == true)
	if alarm_hot then
		bar_order = nil
		if pending_sit ~= nil then
			if pending_sit.kind == "table" then G.ui_release("casino_game") end
			pending_sit = nil
		end
		if active_session ~= nil then
			pcall(vise.events.emit, "vicefix:casino_close", {})
			end_table_session()
		end
		-- Native GTA VI bank-robbery civilian reaction (NO god-mode mannequins during shootouts!)
		local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
		if exists(ped) then
			for tag, sped in pairs(staff_handles) do
				if exists(sped) then
					ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", sped, false)
					ncall("TASK::TASK_SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", sped, false)
					ncall("TASK::CLEAR_PED_TASKS", "h->", sped)
					if tag == "cashier_1" or tag == "cashier_2" then
						ncall("TASK::TASK_HANDS_UP", "h,i32,h,i32,b->", sped, 18000, ped, -1, false)
					else
						ncall("TASK::TASK_COWER", "h,i32->", sped, 18000)
					end
				end
			end
			for _, tr in ipairs(TABLES_RT) do
				if tr.dealer_ped ~= nil and exists(tr.dealer_ped) then
					ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", tr.dealer_ped, false)
					ncall("TASK::TASK_SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", tr.dealer_ped, false)
					ncall("TASK::CLEAR_PED_TASKS", "h->", tr.dealer_ped)
					ncall("TASK::TASK_COWER", "h,i32->", tr.dealer_ped, 18000)
				end
			end
			for _, rped in pairs(rival_handles) do
				if exists(rped) then
					ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", rped, false)
					ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", rped, false)
					ncall("TASK::TASK_SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", rped, false)
					ncall("TASK::CLEAR_PED_TASKS", "h->", rped)
					ncall("TASK::TASK_FLEE_PED", "h,h,i32,u64->", rped, ped, 0, 0)
				end
			end
			for _, w in ipairs(living_walkers) do
				if exists(w.ped) then
					ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", w.ped, false)
					ncall("TASK::TASK_SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", w.ped, false)
					ncall("TASK::CLEAR_PED_TASKS", "h->", w.ped)
					ncall("TASK::TASK_FLEE_PED", "h,h,i32,u64->", w.ped, ped, 0, 0)
				end
			end
		end
	end
end)

-- ============================================================================
-- Main Tick: Blip, State Clock, GameUI.update, Discovery, Streaming & Living Floor
-- ============================================================================
local function ensure_casino_blip()
	if casino_blip ~= nil then return end
	local a = Cat.ANCHOR
	local ok, b = pcall(function()
		return Icons.create_blip(a.BLIP_X, a.BLIP_Y, a.BLIP_Z, "casino", I18n.t("casino_name"))
	end)
	if ok and b ~= nil then casino_blip = b end
end

local weapon_panic_cd = 0.0
local ambient_chatter_t = 12.0

local function trigger_civilian_weapon_panic(player_ped: string, px: number, py: number)
	-- Immediate civilian reaction + authentic GTA VI native panic screams when player draws a weapon (`[P1-6]`, `CA-10`)!
	local panicked = false
	local screamed = false
	for _, sped in pairs(staff_handles) do
		if exists(sped) then
			local sx, sy = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", sped, true)
			if sx and sy and dist2d(px, py, sx, sy) <= 12.0 then
				ncall("TASK::TASK_SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", sped, false)
				ncall("TASK::CLEAR_PED_TASKS", "h->", sped)
				ncall("TASK::TASK_COWER", "h,i32->", sped, 12000)
				if not screamed then screamed = play_native_ambient_speech(sped, "panic_scream") end
				panicked = true
			end
		end
	end
	for _, w in ipairs(living_walkers) do
		if exists(w.ped) then
			local wx, wy = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", w.ped, true)
			if wx and wy and dist2d(px, py, wx, wy) <= 12.0 then
				ncall("TASK::TASK_SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", w.ped, false)
				ncall("TASK::CLEAR_PED_TASKS", "h->", w.ped)
				ncall("TASK::TASK_FLEE_PED", "h,h,i32,u64->", w.ped, player_ped, 0, 0)
				if not screamed then screamed = play_native_ambient_speech(w.ped, "panic_scream") end
				panicked = true
			end
		end
	end
	for _, rped in pairs(rival_handles) do
		if exists(rped) then
			local rx, ry = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", rped, true)
			if rx and ry and dist2d(px, py, rx, ry) <= 12.0 then
				ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", rped, false)
				ncall("TASK::TASK_SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", rped, false)
				ncall("TASK::CLEAR_PED_TASKS", "h->", rped)
				ncall("TASK::TASK_FLEE_PED", "h,h,i32,u64->", rped, player_ped, 0, 0)
				if not screamed then screamed = play_native_ambient_speech(rped, "panic_scream") end
				panicked = true
			end
		end
	end
	if panicked then
		pcall(vise.events.emit, "vicefix:casino_weapon_panic", { x = px, y = py })
	end
end

vise.on_tick(function(dt: number)
	-- P0: Advance shared Casino clock, 12-language i18n, GameUI native menus, Discovery cinematic, & Talk/Focus!
	State.tick_clock(dt)
	I18n.refresh(dt)
	if ok_gui and type(GameUI) == "table" and type(GameUI.update) == "function" then
		pcall(GameUI.update)
	end
	Discovery.tick(dt)
	ensure_casino_blip()
	npc_cast:tick(dt)
	if bar_order and not exists(bar_order.ped) then bar_order = nil end
	Talk.tick(dt)
	Focus.tick(dt, active_session ~= nil or pending_sit ~= nil or G.is_other_ui_active("casino_focus"))

	if boot_grace_t < 6.0 then
		boot_grace_t += dt
		return
	end

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	if not (px and py and pz) then return end

	if not G.is_story_mode() then
		if active_session then
			pcall(vise.events.emit, "vicefix:casino_close", {})
			end_table_session()
		end
		despawn_casino_world()
		return
	end

	local d_cas = dist2d(px, py, Cat.ANCHOR.ox + 22.0, Cat.ANCHOR.oy - 8.0)
	if not casino_streamed and d_cas <= Cat.ANCHOR.STREAM_RADIUS then
		casino_streamed = true
		apply_vanilla_foyer_hides(true)
		register_all_casino_focus()
		-- Preload bartender & protagonist drink anim dicts cleanly on approach (`[P1-9]`)!
		ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_BAR_POUR_M)
		ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_BAR_POUR_F)
		ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_DRINK_M)
		ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_DRINK_F)
	elseif casino_streamed and d_cas >= Cat.ANCHOR.DESPAWN_RADIUS and active_session == nil then
		despawn_casino_world()
		return
	end

	if not casino_streamed then return end

	-- Re-apply vanilla Foyer fakeint model hides once player crosses inside `lodDist=45m` so late-streamed prefabs disappear immediately!
	if not foyer_hides_near_refreshed and d_cas <= 42.0 then
		foyer_hides_near_refreshed = true
		apply_vanilla_foyer_hides(true, true)
	end

	-- Organic native GTA VI ambient floor chatter (living patrons/pit bosses speak with lip-sync, ZERO subtitle spam!)
	if not alarm_hot and active_session == nil and d_cas < 48.0 then
		ambient_chatter_t -= dt
		if ambient_chatter_t <= 0.0 then
			ambient_chatter_t = 15.0 + math.random() * 8.0
			for _, w in ipairs(living_walkers) do
				if exists(w.ped) then
					local wx, wy = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", w.ped, true)
					if wx and wy and dist2d(px, py, wx, wy) <= 8.5 then
						if ncall("AUDIO::IS_AMBIENT_SPEECH_PLAYING", "h->b", w.ped) ~= true then
							play_native_ambient_speech(w.ped, "patron_chat")
						end
						break
					end
				end
			end
		end
	end

	-- Civilian weapon-brandish panic inside gaming floor even before guards spot player (`[P1-6]`)!
	if weapon_panic_cd > 0.0 then weapon_panic_cd -= dt end
	if not alarm_hot and weapon_panic_cd <= 0.0 and active_session == nil then
		local went = ncall("WEAPON::GET_CURRENT_PED_WEAPON_ENTITY_INDEX", "h,i32->h", ped, 0)
		if exists(went) then
			local a = Cat.ANCHOR
			local dx_a, dy_a = px - a.ox, py - a.oy
			local lx = dx_a * a.ex + dy_a * a.ey
			local ly = dx_a * a.nx + dy_a * a.ny
			if lx >= 2.5 and lx <= 52.5 and ly >= -11.5 and ly <= 10.5 and math.abs(pz - a.oz) < 3.0 then
				weapon_panic_cd = 3.5
				trigger_civilian_weapon_panic(ped, px, py)
			end
		end
	end

	-- Trigger Rockstar-style First-Time Discovery Card upon first physical walk-in!
	if not casino_discovery_fired and arch_floor_ready and active_session == nil and not alarm_hot then
		local a = Cat.ANCHOR
		local dx_a, dy_a = px - a.ox, py - a.oy
		local lx = dx_a * a.ex + dy_a * a.ey
		local ly = dx_a * a.nx + dy_a * a.ny
		if lx >= 3.2 and lx <= 52.0 and ly >= -11.5 and ly <= 10.5 and math.abs(pz - a.oz) < 3.0 then
			casino_discovery_fired = true
			local look_x, look_y, look_z = Cat.local_to_world(26.0, -2.5, 1.4, 0.0)
			Discovery.trigger({
				id = "vice_city_casino",
				kicker = "VICE CITY LANDMARK",
				title = I18n.t("casino_name"),
				body = "Walk-in luxury gaming floor featuring Texas Hold'em Poker, Blackjack, European & American 00 Roulette, 3-Reel & 5-Reel Slots, Craps, 8-Deck Baccarat, Wagered 8-Ball Pool, Luxury Cocktail Bars, and the Sovereign Billionaires' Salon.",
				footer = "Hold LT / RMB on any table, slot machine, bar, cashier window, or VIP bouncer to interact.",
				look_at = { x = look_x, y = look_y, z = look_z },
			})
		end
	end

	tick_prop_streamer(dt, px, py)
	tick_npc_queue(dt)
	tick_living_casino_npcs(dt)
	tick_pending_sit(dt)
	tick_bar_order(dt)
	tick_active_pieces()

	-- Warm Golden Chandelier & Room Lighting inside our enclosed Casino
	if d_cas < 72.0 then
		if Cat.PIER then
			local sx, sy, sz = Cat.local_to_world(-2.85, -2, 5.8, 0)
			ncall("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", sx, sy, sz, 255, 206, 128, 14.5, 18.0)
			for _, lane in ipairs({-7, 2.8}) do
				local wx, wy, wz = Cat.local_to_world(-2.65, lane, 2.85, 0)
				ncall("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", wx, wy, wz, 255, 192, 114, 11.5, 14.0)
			end
		end
		local clock = State.now()
		for _, cab in ipairs(MARQUEES) do
			local tr = cab.table_rt
			if (px-tr.x)^2 + (py-tr.y)^2 > 16^2 or not exists(tr.table_ent) then continue end
			local owner = active_session and active_session.table_rt == tr
			local wave = if alarm_hot then 0 else math.sin(clock * 1.65 + cab.phase)
			local boost = if owner and active_session.reels_moving then 18 else 0
			for side = 1, 2 do
				local lamp = if side == 1 then cab.left else cab.right
				local bias = if side == 1 then wave else -wave
				ncall("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->",
					lamp.x, lamp.y, lamp.z, lamp.r, lamp.g, lamp.b, lamp.range,
					lamp.intensity * (1 + 0.29 * bias) + boost)
			end
		end
		if active_session and active_session.game ~= "pool" then
			local tr = active_session.table_rt
			if active_session.game == "slots" then
				local x, y, z = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 0, -0.49, 1.18)
				ncall("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->",
					x, y, z, 255, 241, 222, 0.62, 75.0)
			else
				-- The recessed wheel and the numbered grid need separate
				-- lights or the spindle throws the pocket ring into shadow.
				local wheel = active_session.game == "roulette"
				if wheel then
					local x, y, z = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, -0.85, 0, 1.62)
					ncall("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->",
						x, y, z, 255, 221, 173, 1.5, 235.0)
				end
				local x, y, z = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, if wheel then 0.4 else 0, -0.12, 1.66)
				ncall("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->",
					x, y, z, 255, 241, 222, 2.1, 300.0)
			end
		end
		for _, lt in ipairs(LIGHTS_W) do
			if (px-lt.x)^2 + (py-lt.y)^2 > (lt.range + 18)^2 then continue end
			ncall("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->",
				lt.x, lt.y, lt.z, lt.r, lt.g, lt.b, lt.range, lt.intensity)
		end
	end

	-- Gentle ambient spin on idle Roulette wheels so the floor looks alive as you walk past!
	for _, tr in ipairs(TABLES_RT) do
		if tr.def.game == "roulette" and exists(tr.rotor_ent) then
			if active_session == nil or active_session.table_rt ~= tr then
				tr.idle_wheel_ang = (tr.idle_wheel_ang + dt * 0.42) % (math.pi * 2.0)
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", tr.rotor_ent, (tr.h + tr.idle_wheel_ang) % (math.pi * 2.0))
			end
		end
	end

	if active_session ~= nil then
		update_session_camera(active_session, dt)
		local lit = active_session.result_light
		if lit then
			ncall("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->",
				lit[1], lit[2], lit[3], 255, 185, 75, lit[4] or 0.53, lit[5] or 144.0)
		end
		-- One slow sweep across the actual payline after the reels settle.
		-- Repeated scene updates cannot restart the effect.
		if active_session.payline_time > 0 then
			local t = active_session.payline_time
			active_session.payline_time = math.max(0, t - dt)
			local tr = active_session.table_rt
			local u = 1 - t / 1.6
			local x, y, z = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, (u - 0.5) * 0.7, -0.50, 1.18)
			ncall("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->",
				x, y, z, 255, 202, 98, 0.70, 86.0 * math.sin(u * math.pi))
		end
		-- Diegetic subtle warm golden pinpoint gleam above hovered Roulette/Craps felt spot or Pool ghost ball!
		local hl = active_session.hover_light
		if hl ~= nil then
			ncall("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->",
				hl[1], hl[2], hl[3], 255, 208, 86, 0.30, 28.0)
		end
	end
end)

vise.on_unload(function()
	if active_session ~= nil then
		pcall(vise.events.emit, "vicefix:casino_close", {})
		end_table_session()
	end
	despawn_casino_world()
	if casino_blip ~= nil then
		pcall(Icons.remove_blip, casino_blip)
		casino_blip = nil
	end
end)
