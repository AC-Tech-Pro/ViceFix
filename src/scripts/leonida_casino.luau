--!strict
-- Vice City Casino — Enclosed 7-Room Walk-In Interior & 100% Diegetic 3D In-World Games
-- (`scripts/leonida_casino.luau`)
--
-- Official GTA VI Expansion Architecture — ZERO 2D Popups, ZERO Teleports, 100% Physical World!
--   * Streams our complete enclosed 53.1m x 30.5m 7-room luxury Art Deco interior directly inside
--     Rockstar's real Vice City Casino building (`nm_38_casino`, entered naturally through BOTH
--     opened West Porte-Cochere doors — ZERO teleports!):
--       - Room 1: Grand Sunburst Marble Entry Foyer (Hostess Podium, 2 Bank of Liberty ATMs)
--       - Room 2: Grand Main Gaming Hall (10 Bespoke 3D Slot Machines with 30 physical spinning
--         3D reel drums, 2 Blackjack Tables, 2 Spinning-Wheel Roulette Tables, 1 Walled Craps Table
--         with 2 tumbling 3D ruby dice, 1 Punto Banco Baccarat Table, 2 Texas Hold'em Poker Tables)
--       - Room 3: Luxury Built-In Cocktail Bar & Wagered 8-Ball Pool Parlor (real `prop_am_pool_table_01a`
--         + ALL 16 real GTA VI 3D pool balls + animated 3D pool cue!)
--       - Room 4: Sovereign Billionaires' VIP Salon (VIP Mini-Bar, High-Limit Blackjack/Roulette/Baccarat,
--         High-Roller Poker, AND The Sovereign Billionaires' Poker Table with $100M+ bets & 5 Named Billionaires!)
--       - Room 5: Armored Barred Cashier Cage (2 Bank Tellers, chip exchange synced with BuckMe/Wallet, robbable!)
--       - Room 6: Back-of-House Restricted Wing (handled by `leonida_casino_heist.luau`: Security Ops,
--         Manager's Reinforced Safe, Vault Antechamber & Armored Steel Vault Chamber!)
--   * UNIVERSAL `LT` / `RMB` FOCUS INTERACTION on EVERY 3D table, slot machine, pool table, bar,
--     cashier window, ATM, and staff NPC — ZERO overlapping menus, ZERO 2D game modals!
--   * LIVE 3D IN-WORLD GAME ANIMATOR (`vicefix:casino_scene`): physically deals & flips real 3D
--     playing cards (`vf_cas_card_*`), stacks 3D chips (`vf_cas_chip_*`) & `vf_cas_dealer_btn`,
--     tilts 3D hole cards + dips RDR2 camera on `[LB/TAB]` Card Peek, spins 3D Roulette rotors +
--     orbits 3D ivory balls, spins 3D Slot machine reel drums, tumbles 3D ruby Craps dice face-up
--     on exact rolled pips, and drives all 16 real GTA VI 3D pool balls + cue on the felt!

local UI = require("ui_kit")
local NpcDirector = require("npc_director")
local Icons = require("leonida_icons")
local Talk = require("leonida_npc_talk")
local Focus = require("leonida_npc_focus")
local G = require("leonida_ui")
local I18n = require("leonida_i18n")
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

local function hint(title: string, body: string, sec: number?)
	if ok_gui and type(GameUI) == "table" and type(GameUI.hint) == "function" then
		pcall(GameUI.hint, title, body, sec or 5)
	end
end

local function get_balance(bucket: number): number
	local v = ncall("VISE::_ADD_CASH", "u32,i64->i64", bucket, 0)
	return if type(v) == "number" and v == v then math.max(0, math.floor(v)) else 0
end

local function total_player_funds(): number
	return get_balance(BUCKME) + get_balance(WALLET)
end

local function charge_funds(amount: number): boolean
	local a = math.floor(amount)
	if a <= 0 then return true end
	local bm = get_balance(BUCKME)
	local wl = get_balance(WALLET)
	if bm >= a then
		ncall("VISE::_ADD_CASH", "u32,i64->i64", BUCKME, -a)
		return true
	elseif wl >= a then
		ncall("VISE::_ADD_CASH", "u32,i64->i64", WALLET, -a)
		return true
	elseif (bm + wl) >= a then
		if bm > 0 then ncall("VISE::_ADD_CASH", "u32,i64->i64", BUCKME, -bm) end
		ncall("VISE::_ADD_CASH", "u32,i64->i64", WALLET, -(a - bm))
		return true
	end
	return false
end

local function credit_funds(amount: number, to_wallet: boolean?)
	local a = math.floor(amount)
	if a <= 0 then return end
	ncall("VISE::_ADD_CASH", "u32,i64->i64", if to_wallet == true then WALLET else BUCKME, a)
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

-- Exact Euler (pitch, roll) in radians to orient `vf_cas_die` with pip `face` (1..6) pointing straight UP (+Z)!
-- Matches `gen_meshes.py`: 1=+Z, 6=-Z, 3=+X, 4=-X, 2=+Y, 5=-Y
local DIE_FACE_ROT: { [number]: { number } } = {
	[1] = {  0.0,         0.0 },
	[2] = { -1.5707963,   0.0 },
	[3] = {  0.0,        -1.5707963 },
	[4] = {  0.0,         1.5707963 },
	[5] = {  1.5707963,   0.0 },
	[6] = {  3.1415926,   0.0 },
}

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
	reel_ents: { string }, -- 3 physical spinning 3D reel drums on each slot machine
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
	-- Dealer stands on +Y local side of table facing -Y (wh + pi)
	local dx, dy = Cat.table_local_to_world(wx, wy, wz, wh, 0.0, 1.15, 0.0)
	local tr: TableRuntime = {
		def = td,
		x = wx, y = wy, z = wz, h = wh,
		dealer_x = dx, dealer_y = dy, dealer_h = (wh + math.pi) % (math.pi * 2.0),
		table_ent = nil,
		rotor_ent = nil,
		ball_ent = nil,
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

-- Precompute World Coordinates for Room Lights
type LightWorld = { x: number, y: number, z: number, r: number, g: number, b: number, range: number, intensity: number }
local LIGHTS_W: { LightWorld } = {}
for _, l in ipairs(Cat.LIGHTS) do
	local lx, ly, lz = Cat.local_to_world(l.lx, l.ly, l.dz, 0.0)
	table.insert(LIGHTS_W, { x = lx, y = ly, z = lz, r = l.r, g = l.g, b = l.b, range = l.range, intensity = l.intensity })
end

-- ============================================================================
-- Priority Prop Streamer (Architecture Collisions & Shell FIRST -> Tables -> Moving Pieces!)
-- ============================================================================
type PropSpec = {
	tag: string,
	model: string,
	x: number, y: number, z: number, h: number,
	priority: number, -- 1 = arch collision/floor, 2 = arch visual, 3 = tables & moving pieces, 4 = decor
	table_id: string?,
	sub_kind: string?, -- "table" | "rotor" | "ball" | "reel_1..3" | "die_1..2" | "pool_ball_0..15" | "pool_cue"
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

local function build_blueprint()
	local A = Cat.ANCHOR
	local C = Cat.CUSTOM
	local P = Cat.MODELS.props

	-- PRIORITY 1: All 23 compact centered solid box-collision slabs at their EXACT centers!
	for i, cdef in ipairs(C.arch_col) do
		local wx, wy, wz, wh = Cat.local_to_world(cdef.lx, cdef.ly, cdef.dz, 0.0)
		add_prop("arch_col_" .. tostring(i), cdef.m, wx, wy, wz, wh, 1)
	end
	-- PRIORITY 2: All 9 luxury 7-room enclosed architectural visual meshes at EXACT anchor!
	for i, m in ipairs(C.arch_vis) do
		add_prop("arch_vis_" .. tostring(i), m, A.ox, A.oy, A.oz, A.BLDG_H, 2)
	end

	-- PRIORITY 3: All 24 Bespoke 3D Gaming Tables, 10 Slot Cabinets + 30 Reel Drums,
	-- Spinning Roulette Rotors + Balls, Craps Ruby Dice, and 16-Ball 3D Pool Table!
	for _, tr in ipairs(TABLES_RT) do
		local td = tr.def
		if td.game == "slots" then
			add_prop(td.id .. "_cab", C.slot_cab, tr.x, tr.y, tr.z, tr.h, 3, td.id, "table")
			add_prop(td.id .. "_col", C.col_slot, tr.x, tr.y, tr.z + 0.925, tr.h, 3)
			-- 3 Physical Rotating 3D Cylindrical Reel Drums nestled cleanly inside the cabinet reel bay (y=-0.10, z=1.18)!
			for r_i, rx in ipairs({ -0.17, 0.0, 0.17 }) do
				local rwx, rwy, rwz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, rx, -0.10, 1.18)
				add_prop(td.id .. "_reel_" .. tostring(r_i), C.slot_reel, rwx, rwy, rwz, tr.h, 3, td.id, "reel", r_i)
			end
			local sx, sy, sz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 0.0, -0.92, 0.0)
			add_prop(td.id .. "_stool", P.stool_gold, sx, sy, sz, tr.h, 4)
		elseif td.game == "pool" then
			add_prop(td.id .. "_tbl", P.pool_table, tr.x, tr.y, tr.z, tr.h, 3, td.id, "table")
			add_prop(td.id .. "_pend", P.pendant_pool, tr.x, tr.y, tr.z + 3.45, tr.h, 4)
			local tgx, tgy, tgz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 1.05, 0.45, 0.86)
			add_prop(td.id .. "_tri", P.pool_triangle, tgx, tgy, tgz, tr.h, 4)
			local cuex, cuey, cuez = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, -0.85, 0.0, 0.90)
			add_prop(td.id .. "_cue", P.pool_cue, cuex, cuey, cuez, tr.h, 3, td.id, "pool_cue")
			-- ALL 16 REAL GTA VI 3D POOL BALLS racked live on the green baize (`z = 0.855`)!
			-- Initial rack matching PoolEngine::rack_balls()!
			local rack_ids = { 1, 9, 2, 3, 8, 10, 11, 4, 12, 5, 6, 13, 14, 7, 15 }
			-- Cue ball at head spot (x=-0.48, y=0.0)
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
			-- Lounge sofa facing Pool Table
			local sfx, sfy, sfz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 3.3, 0.0, 0.0)
			add_prop(td.id .. "_sofa", P.sofa_vip_l, sfx, sfy, sfz, tr.h + 1.5708, 4)
		else
			-- Bespoke 3D Gaming Tables (`vf_cas_tbl_*`) + Solid Collision Box!
			local tbl_m = if td.game == "poker" then (if td.tier == "billionaire" then C.tbl_poker_vip else C.tbl_poker)
				elseif td.game == "blackjack" then C.tbl_blackjack
				elseif td.game == "roulette" then C.tbl_roulette
				elseif td.game == "craps" then C.tbl_craps
				else C.tbl_baccarat
			local col_m = if td.game == "poker" then C.col_tbl_poker else C.col_tbl_game
			add_prop(td.id .. "_tbl", tbl_m, tr.x, tr.y, tr.z, tr.h, 3, td.id, "table")
			add_prop(td.id .. "_col", col_m, tr.x, tr.y, tr.z + 0.400, tr.h, 3)

			if td.game == "roulette" then
				-- Physical Spinning 3D Roulette Wheel Rotor & Orbiting 3D Ivory Ball cleanly above bowl rim at local X=-0.84!
				local rx, ry, rz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, -0.84, 0.0, 0.892)
				add_prop(td.id .. "_rotor", C.roulette_rotor, rx, ry, rz, tr.h, 3, td.id, "rotor")
				local bx, by, bz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, -0.58, 0.0, 0.935)
				add_prop(td.id .. "_ball", C.roulette_ball, bx, by, bz, tr.h, 3, td.id, "ball")
			elseif td.game == "craps" then
				-- 2 Physical 3D Ruby Casino Dice resting on the green Craps baize!
				local d1x, d1y, d1z = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, -0.14, 0.04, 0.818)
				local d2x, d2y, d2z = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h,  0.14, -0.05, 0.818)
				add_prop(td.id .. "_die_1", C.die, d1x, d1y, d1z, tr.h, 3, td.id, "die", 1)
				add_prop(td.id .. "_die_2", C.die, d2x, d2y, d2z, tr.h + 0.5, 3, td.id, "die", 2)
			end

			-- Ornate / Leather Casino Chairs cleanly seated around player arc (-Y side facing +Y!)
			local chair_m = if td.tier == "billionaire" or td.tier == "vip" then P.chair_ornate_b
				elseif td.game == "poker" then P.chair_leather
				else P.chair_ornate
			if td.game == "poker" then
				local rx_rad = if td.tier == "billionaire" then 1.88 else 1.62
				local ry_rad = if td.tier == "billionaire" then 1.24 else 1.08
				-- 6 seats: Seat 0 = Player (0, -ry), Seats 1..5 = Rivals around oval!
				local seat_angs = { -1.5708, -2.35, -2.95, 2.55, 0.60, -0.78 }
				for si, ang in ipairs(seat_angs) do
					local cx, cy, cz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, math.cos(ang) * rx_rad, math.sin(ang) * ry_rad, 0.0)
					local ch = math.atan2(-(tr.x - cx), tr.y - cy)
					add_prop(td.id .. "_ch_" .. tostring(si), chair_m, cx, cy, cz, ch, 4)
				end
			elseif td.game ~= "craps" then
				for si, ox in ipairs({ -0.72, 0.0, 0.72 }) do
					local cx, cy, cz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, ox, -1.05, 0.0)
					add_prop(td.id .. "_ch_" .. tostring(si), chair_m, cx, cy, cz, tr.h, 4)
				end
			end
		end
	end

	-- PRIORITY 4: Interior Luxury Decor, Crystal Chandeliers, Bar Stools, Bottles, ATMs, Velvet Ropes!
	local function add_local(tag: string, model: string, lx: number, ly: number, dz: number, rel_h: number)
		local wx, wy, wz, wh = Cat.local_to_world(lx, ly, dz, rel_h)
		add_prop(tag, model, wx, wy, wz, wh, 4)
	end

	-- Room 1: Grand Entry Foyer (Hostess Podium, Velvet Stanchions, Sculpture, 2 Indoor ATMs!)
	add_local("foyer_podium", P.table_console, 5.6, -1.8, 0.0, 1.5708)
	add_local("foyer_menu",   P.menu_stand,    4.4, -0.5, 0.0, 1.5708)
	add_local("foyer_sculp",  P.sculpture_a,   8.2, -5.8, 0.0, 0.0)
	add_local("foyer_lamp_1", P.floor_lamp,    3.6, -7.2, 0.0, 0.0)
	add_local("foyer_lamp_2", P.floor_lamp,    9.5,  1.8, 0.0, 0.0)
	for _, atm in ipairs(Cat.SECURITY.atms) do
		local ax, ay, az, ah = Cat.local_to_world(atm.lx, atm.ly, 0.0, atm.rel_h)
		add_prop(atm.id, P.atm_int_bank, ax, ay, az, ah, 3)
	end

	-- Room 5: Cashier Cage Interior Fixtures (Bank Display & Cash Cart behind bars)
	add_local("cage_disp", P.bank_display, 3.6, 5.8, 0.0, 3.14159)
	add_local("cage_cart", P.cash_cart,    8.2, 7.6, 0.0, 1.5708)
	add_local("cage_rope", P.rope_velvet,  3.2, 2.2, 0.0, 0.0)
	add_local("cage_rope2",P.rope_velvet,  8.6, 2.2, 0.0, 0.0)

	-- Room 3: Built-In Luxury Cocktail Bar Stools, Spirits, Neon & Champagne!
	for i, bx in ipairs({ 15.2, 16.8, 18.4, 20.0, 21.6, 23.0 }) do
		add_local("bar_stool_" .. tostring(i), P.stool_bar, bx, 5.35, 0.0, 0.0)
	end
	add_local("bar_spirits_1", P.bar_spirits_a, 16.5, 9.8, 0.0, 3.14159)
	add_local("bar_spirits_2", P.bar_spirits_b, 21.5, 9.8, 0.0, 3.14159)
	add_local("bar_ice",       P.bar_ice,       19.0, 8.2, 0.0, 3.14159)
	add_local("bar_neon",      P.neon_cocktail, 19.0, 10.6, 2.9, 3.14159)
	add_local("bar_champ_1",   P.bottle_champagne, 17.5, 6.6, 1.15, 0.0)
	add_local("bar_glass_1",   P.glass_champagne,  17.9, 6.5, 1.15, 0.0)
	add_local("bar_glass_2",   P.glass_cocktail,   20.4, 6.5, 1.15, 0.0)
	-- Stocked backlit back-bar liquor bottles along the North tiered credenza shelves!
	for bi, blx in ipairs({ 15.2, 16.4, 17.8, 19.2, 20.6, 22.0 }) do
		add_local("bar_shlf_a_" .. tostring(bi), if bi % 2 == 0 then P.bottle_champagne else P.bottle_gin, blx, 10.45, 1.64, 0.0)
		add_local("bar_shlf_b_" .. tostring(bi), if bi % 2 == 0 then P.bottle_gin else P.bottle_champagne, blx + 0.35, 10.45, 2.24, 0.0)
	end

	-- Room 4: Velvet-Roped Sovereign VIP Archway & Private Mini-Bar
	add_local("vip_rope_1", P.rope_gold, 38.9, -5.0, 0.0, 1.5708)
	add_local("vip_rope_2", P.rope_gold, 38.9,  0.0, 0.0, 1.5708)
	add_local("vip_stool1", P.stool_bar, 43.2,  7.2, 0.0, 0.0)
	add_local("vip_stool2", P.stool_bar, 45.6,  7.2, 0.0, 0.0)
	add_local("vip_champ",  P.bottle_champagne, 44.5, 8.2, 1.13, 0.0)
	add_local("vip_sofa",   P.sofa_vip_l, 51.8, -2.5, 0.0, 1.5708)

	-- Grand Crystal Chandeliers hanging cleanly from the 6.80m Coffered Ceiling!
	for i, ch in ipairs({
		{ 6.0, -3.0 }, { 20.5, -2.5 }, { 31.5, -2.5 }, { 47.0, -2.5 },
	}) do
		add_local("chnd_" .. tostring(i), P.chandelier, ch[1], ch[2], 5.65, 0.0)
	end
end
build_blueprint()

-- Sort blueprint by priority so solid floor/wall collision & architecture ALWAYS stream first!
table.sort(PROP_BLUEPRINT, function(a, b) return a.priority < b.priority end)

-- Exterior Signature Valet Supercar parked cleanly outside West Porte-Cochere
local VALET_CAR = { model = Cat.MODELS.vehicles.emerus, x = -175.5, y = 3112.0, z = 2.94, h = 4.38 }

-- ============================================================================
-- Runtime World Streaming State
-- ============================================================================
local casino_streamed = false
local arch_floor_ready = false
local boot_grace_t = 0.0
local prop_spawned_idx: { [number]: boolean } = {}
local prop_req_cd: { [number]: number } = {}
local prop_watchdog_t = 0.0
local spawned_props: { string } = {}
local prop_by_tag: { [string]: string } = {}
local pending_props: { PendingProp } = {}
local prop_done_logged = false
local valet_veh: string? = nil
local valet_req_id = 0

local npc_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })
type NpcQueueItem = {
	model: string, x: number, y: number, z: number, h: number,
	scen: number, tag: string, on_ready: (string) -> (),
}
local npc_queue: { NpcQueueItem } = {}
local npc_queue_cursor = 1
local npc_spawn_cd = 0.0
local npcs_queued = false
local staff_handles: { [string]: string } = {}
local rival_handles: { [string]: string } = {}
local casino_blip: any = nil
local alarm_hot = false
local focus_registered = false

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

local function release_piece(p: ActivePiece)
	if p.req_id > 0 then
		ncall("VISE::_CREATE_RELEASE", "u32->b", p.req_id)
		ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", p.model)
		p.req_id = 0
	end
	if exists(p.handle) then
		ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", p.handle)
	end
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
		ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", cur.handle, x, y, z, false, false, false, 0)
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
					ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", hs, p.x, p.y, p.z, false, false, false, 0)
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
-- Active Seated 3D Game Session & Smooth RDR2-Style Cinematic Camera!
-- ============================================================================
type ActiveSession = {
	game: string,
	table_rt: TableRuntime,
	cam: number?,
	peek_blend: number, -- 0..1 smooth RDR2 hole-card peek dip!
	want_peek: boolean,
	pool_aim_ang: number,
	pool_cue_x: number,
	pool_cue_y: number,
}
local active_session: ActiveSession? = nil

local function destroy_session_cam(cam: number?, blend_ms: number)
	if cam ~= nil then
		ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, blend_ms > 0, blend_ms, true, false, 0)
		ncall("CAMERA::DESTROY_CAM", "i32,b->", cam, false)
	end
end

local function end_table_session()
	local s = active_session
	if s == nil then return end
	active_session = nil
	clear_active_pieces()
	destroy_session_cam(s.cam, 450)
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) then
		ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, false)
		ncall("TASK::CLEAR_PED_TASKS", "h->", ped)
	end
	G.ui_release("casino_game")
end

-- Compute RDR2-style over-the-shoulder / tabletop 3D camera framing the actual 3D cards, wheel, reels, dice & balls!
local function update_session_camera(s: ActiveSession, dt: number)
	if s.cam == nil then return end
	local tr = s.table_rt
	local g = s.game

	if g == "poker" then
		local tgt_p = if s.want_peek then 1.0 else 0.0
		s.peek_blend += (tgt_p - s.peek_blend) * math.min(1.0, dt * 8.5)
		-- Clean RDR2 over-the-table framing (unobstructed felt, hole cards, community board & Billionaires) -> smooth dip on [SHIFT/LB] Peek!
		local oy = -1.36 + s.peek_blend * 0.54
		local oz =  1.68 - s.peek_blend * 0.36
		local ty =  0.14 - s.peek_blend * 0.66
		local tz =  0.86 + s.peek_blend * 0.04
		local cx, cy, cz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 0.0, oy, oz)
		local tx, tyw, tzw = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 0.0, ty, tz)
		local pitch, yaw = point_rot(cx, cy, cz, tx, tyw, tzw)
		ncall("CAMERA::SET_CAM_COORD", "i32,v3,b->", s.cam, cx, cy, cz, false)
		ncall("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", s.cam, pitch, 0.0, yaw, ROT_ZYX, false)
	elseif g == "pool" then
		-- Smooth over-the-cue aiming camera orbiting behind the real 3D cue ball on `prop_am_pool_table_01a`!
		local lx = (s.pool_cue_x - 1.0) * 0.96
		local ly = (0.5 - s.pool_cue_y) * 0.96
		local bx, by, bz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, lx, ly, 0.86)
		local w_ang = tr.h + s.pool_aim_ang
		local dx = math.cos(w_ang)
		local dy = math.sin(w_ang)
		local cx = bx - dx * 1.48
		local cy = by - dy * 1.48
		local cz = tr.z + 1.72
		local tx = bx + dx * 0.65
		local tyw = by + dy * 0.65
		local pitch, yaw = point_rot(cx, cy, cz, tx, tyw, bz)
		ncall("CAMERA::SET_CAM_COORD", "i32,v3,b->", s.cam, cx, cy, cz, false)
		ncall("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", s.cam, pitch, 0.0, yaw, ROT_ZYX, false)
	end
end

-- ============================================================================
-- LIVE 3D WORLD SCENE SYNCHRONIZER (Responds to C++ `vicefix:casino_scene`!)
-- ============================================================================
vise.events.on("vicefix:casino_scene", function(sc: any)
	local s = active_session
	if s == nil or type(sc) ~= "table" then return end
	local tr = s.table_rt
	local g = sc.game

	if g == "poker" then
		s.want_peek = (sc.peek == true)
		local is_vip = (tr.def.tier == "billionaire")
		local felt_z = 0.854
		local keep: { [string]: boolean } = {}

		-- 1. Physical 3D Community Board Cards (up to 5 centered across the felt!)
		if type(sc.board) == "table" then
			for i, code in ipairs(sc.board) do
				local m = Cat.CARDS[tostring(code)] or Cat.CARDS["back"]
				local ox = (i - 3) * 0.135
				local wx, wy, wz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, ox, 0.05, felt_z)
				local k = "board_" .. tostring(i)
				keep[k] = true
				set_active_piece(k, m, wx, wy, wz, 0.0, 0.0, tr.h)
			end
		end

		-- 2. Central 3D Pot Chip Stack(s)!
		local pot = tonumber(sc.pot) or 0
		if pot > 0 then
			local cm = chip_model_for_amount(pot)
			local px1, py1, pz1 = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, -0.06, 0.25, felt_z)
			keep["pot_1"] = true
			set_active_piece("pot_1", cm, px1, py1, pz1, 0.0, 0.0, tr.h)
			if pot >= 10000 then
				local px2, py2, pz2 = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 0.06, 0.25, felt_z)
				keep["pot_2"] = true
				set_active_piece("pot_2", cm, px2, py2, pz2, 0.0, 0.0, tr.h + 0.4)
			end
		end

		-- 3. Physical 3D Hole Cards, Per-Seat Chip Stacks & Dealer Button around the oval!
		local rx_c = if is_vip then 1.05 else 0.86
		local ry_c = if is_vip then 0.56 else 0.44
		local seat_angs = { -1.5708, -2.35, -2.95, 2.55, 0.60, -0.78 }
		local d_idx = (tonumber(sc.dealer) or 0) + 1
		if seat_angs[d_idx] ~= nil then
			local da = seat_angs[d_idx]
			local dbx, dby, dbz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, math.cos(da) * (rx_c - 0.16), math.sin(da) * (ry_c - 0.12), felt_z)
			keep["dealer_btn"] = true
			set_active_piece("dealer_btn", Cat.CUSTOM.dealer_btn, dbx, dby, dbz, 0.0, 0.0, tr.h)
		end

		if type(sc.seats) == "table" then
			for _, st in ipairs(sc.seats) do
				local si = (tonumber(st.i) or 0) + 1
				local ang = seat_angs[si]
				if ang ~= nil and st.fold ~= true then
					local cx0 = math.cos(ang) * rx_c
					local cy0 = math.sin(ang) * ry_c
					local face_yaw = (tr.h + ang + 1.5708) % (math.pi * 2.0)
					-- RDR2 Peek: physically tilt Jason/Lucia's 2 3D hole cards upright (+38 deg) toward the dipping camera!
					local is_me_peek = (si == 1 and sc.peek == true)
					local pitch = if is_me_peek then 0.68 else 0.0
					local card_z = if is_me_peek then (felt_z + 0.048) else felt_z
					local m0 = Cat.CARDS[tostring(st.c0 or "back")] or Cat.CARDS["back"]
					local m1 = Cat.CARDS[tostring(st.c1 or "back")] or Cat.CARDS["back"]
					local tx0, ty0, tz0 = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, cx0 - 0.055, cy0, card_z)
					local tx1, ty1, tz1 = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, cx0 + 0.055, cy0, card_z)
					local k0, k1 = "s" .. tostring(si) .. "_c0", "s" .. tostring(si) .. "_c1"
					keep[k0] = true; keep[k1] = true
					set_active_piece(k0, m0, tx0, ty0, tz0, pitch, 0.0, face_yaw - 0.08)
					set_active_piece(k1, m1, tx1, ty1, tz1, pitch, 0.0, face_yaw + 0.08)

					-- Seat chip stack right beside their cards!
					local stack_amt = tonumber(st.stack) or 0
					if stack_amt > 0 then
						local chm = chip_model_for_amount(stack_amt)
						local sx, sy, sz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, cx0 + 0.19, cy0 + 0.03, felt_z)
						local kc = "s" .. tostring(si) .. "_stk"
						keep[kc] = true
						set_active_piece(kc, chm, sx, sy, sz, 0.0, 0.0, tr.h)
					end
				end
			end
		end
		prune_pieces_except(keep)

	elseif g == "blackjack" then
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
		if type(sc.player) == "table" then
			for i, code in ipairs(sc.player) do
				local m = Cat.CARDS[tostring(code)] or Cat.CARDS["back"]
				local wx, wy, wz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, (i - 1.5) * 0.115, -0.22, felt_z)
				local k = "bj_p_" .. tostring(i)
				keep[k] = true
				set_active_piece(k, m, wx, wy, wz, 0.0, 0.0, tr.h)
			end
		end
		local bet = tonumber(sc.bet) or 0
		if bet > 0 then
			local cm = chip_model_for_amount(bet)
			local cx, cy, cz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 0.0, -0.39, felt_z)
			keep["bj_bet"] = true
			set_active_piece("bj_bet", cm, cx, cy, cz, 0.0, 0.0, tr.h)
		end
		prune_pieces_except(keep)

	elseif g == "baccarat" then
		local felt_z = 0.840
		local keep: { [string]: boolean } = {}
		if type(sc.p) == "table" then
			for i, code in ipairs(sc.p) do
				local m = Cat.CARDS[tostring(code)] or Cat.CARDS["back"]
				local wx, wy, wz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, -0.45 + (i - 1) * 0.12, -0.06, felt_z)
				local k = "bc_p_" .. tostring(i)
				keep[k] = true
				set_active_piece(k, m, wx, wy, wz, 0.0, 0.0, tr.h)
			end
		end
		if type(sc.b) == "table" then
			for i, code in ipairs(sc.b) do
				local m = Cat.CARDS[tostring(code)] or Cat.CARDS["back"]
				local wx, wy, wz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 0.25 + (i - 1) * 0.12, -0.06, felt_z)
				local k = "bc_b_" .. tostring(i)
				keep[k] = true
				set_active_piece(k, m, wx, wy, wz, 0.0, 0.0, tr.h)
			end
		end
		prune_pieces_except(keep)

	elseif g == "roulette" then
		local wa = tonumber(sc.wa) or 0.0
		local ba = tonumber(sc.ba) or 0.0
		local br = tonumber(sc.br) or 0.85
		if exists(tr.rotor_ent) then
			ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", tr.rotor_ent, (tr.h + wa) % (math.pi * 2.0))
		end
		if exists(tr.ball_ent) then
			local rad = 0.18 + br * 0.18
			local ox = -0.84 + math.cos(ba) * rad
			local oy = math.sin(ba) * rad
			local oz = 0.924 + math.max(0.0, br - 0.72) * 0.08
			local bx, by, bz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, ox, oy, oz)
			ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", tr.ball_ent, bx, by, bz, false, false, false, 0)
		end
		-- Physical 3D chip stack placed on selected roulette felt zone!
		local bet = tonumber(sc.bet) or 0
		local keep: { [string]: boolean } = {}
		if bet > 0 then
			local cur = tonumber(sc.cur) or 37
			local fx_bet = if cur <= 36 then (-0.15 + ((cur % 12) / 12.0) * 1.15) else (0.10 + ((cur - 37) % 6) * 0.18)
			local fy_bet = if cur <= 36 then (-0.18 + (cur % 3) * 0.16) else -0.34
			local cx, cy, cz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, fx_bet, fy_bet, 0.830)
			keep["roul_chip"] = true
			set_active_piece("roul_chip", chip_model_for_amount(bet), cx, cy, cz, 0.0, 0.0, tr.h)
		end
		prune_pieces_except(keep)

	elseif g == "slots" then
		-- Physically rotate all 3 cylindrical 3D slot reel drums inside the cabinet window!
		local angs = { tonumber(sc.a0) or 0.0, tonumber(sc.a1) or 0.0, tonumber(sc.a2) or 0.0 }
		for i = 1, 3 do
			local r_ent = tr.reel_ents[i]
			if exists(r_ent) then
				local rad = math.rad(angs[i])
				ncall("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", r_ent, rad, 0.0, tr.h, ROT_ZYX, true)
			end
		end

	elseif g == "craps" then
		-- Physically toss & tumble the 2 3D ruby dice across the green baize and land exact face UP!
		local rolling = (sc.roll == true)
		local rt = tonumber(sc.t) or 0.0
		local d1 = math.clamp(math.floor(tonumber(sc.d1) or 1), 1, 6)
		local d2 = math.clamp(math.floor(tonumber(sc.d2) or 1), 1, 6)
		local die1, die2 = tr.die_ents[1], tr.die_ents[2]
		if rolling then
			local u = math.min(1.0, rt / 1.15)
			local arc = math.abs(math.sin(u * math.pi * 2.5)) * (1.0 - u) * 0.24
			local x1 = -0.75 + u * 1.18
			local y1 = -0.18 + math.sin(u * 5.0) * 0.22
			local x2 = -0.68 + u * 1.32
			local y2 =  0.16 - math.cos(u * 5.5) * 0.18
			if exists(die1) then
				local wx, wy, wz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, x1, y1, 0.818 + arc)
				ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", die1, wx, wy, wz, false, false, false, 0)
				ncall("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", die1, rt * 14.0, rt * 11.0, tr.h + rt * 9.0, ROT_ZYX, true)
			end
			if exists(die2) then
				local wx, wy, wz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, x2, y2, 0.818 + arc * 0.85)
				ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", die2, wx, wy, wz, false, false, false, 0)
				ncall("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", die2, -rt * 13.0, rt * 15.0, tr.h - rt * 8.0, ROT_ZYX, true)
			end
		else
			local r1 = DIE_FACE_ROT[d1]
			local r2 = DIE_FACE_ROT[d2]
			if exists(die1) then
				local wx, wy, wz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 0.35, 0.08, 0.818)
				ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", die1, wx, wy, wz, false, false, false, 0)
				ncall("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", die1, r1[1], r1[2], tr.h + 0.25, ROT_ZYX, true)
			end
			if exists(die2) then
				local wx, wy, wz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 0.54, -0.07, 0.818)
				ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", die2, wx, wy, wz, false, false, false, 0)
				ncall("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", die2, r2[1], r2[2], tr.h - 0.35, ROT_ZYX, true)
			end
		end

	elseif g == "pool" then
		-- Drive ALL 16 real GTA VI 3D pool balls + real 3D cue stick on `prop_am_pool_table_01a`!
		local ang = tonumber(sc.ang) or 0.0
		local pwr = tonumber(sc.pwr) or 0.5
		local phase = tonumber(sc.phase) or 0
		s.pool_aim_ang = ang
		if type(sc.balls) == "table" then
			for i = 0, 15 do
				local bd = sc.balls[i + 1]
				local bent = tr.pool_balls[i]
				if type(bd) == "table" and exists(bent) then
					local bx_n = tonumber(bd[1]) or 1.0
					local by_n = tonumber(bd[2]) or 0.5
					local pock = (tonumber(bd[3]) or 0) ~= 0
					if i == 0 then
						s.pool_cue_x = bx_n
						s.pool_cue_y = by_n
					end
					if pock then
						-- Tuck pocketed ball cleanly inside the under-table ball return tray!
						local rx, ry, rz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, -0.82 + i * 0.05, 0.0, 0.52)
						ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", bent, rx, ry, rz, false, false, false, 0)
					else
						local lx = (bx_n - 1.0) * 0.96
						local ly = (0.5 - by_n) * 0.96
						local wx, wy, wz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, lx, ly, 0.858)
						ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", bent, wx, wy, wz, false, false, false, 0)
					end
				end
			end
		end
		if exists(tr.pool_cue) then
			local clx = (s.pool_cue_x - 1.0) * 0.96
			local cly = (0.5 - s.pool_cue_y) * 0.96
			local pull = if phase == 1 then (0.58 + pwr * 0.34) else 1.25
			local qlx = clx - math.cos(ang) * pull
			local qly = cly - math.sin(ang) * pull
			local qx, qy, qz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, qlx, qly, 0.925)
			ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", tr.pool_cue, qx, qy, qz, false, false, false, 0)
			-- Pitch 1.50 rad lays `prop_am_pool_cue_01a` cleanly horizontal aimed along the shot line!
			ncall("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", tr.pool_cue, 1.50, 0.0, (tr.h + ang + 1.5708) % (math.pi * 2.0), ROT_ZYX, true)
		end
	end
end)

-- ============================================================================
-- Sit Down & Launch Any 100% Diegetic 3D In-World Casino Game!
-- ============================================================================
local function open_table_game(tr: TableRuntime)
	if active_session ~= nil or alarm_hot then return end
	if G.is_other_ui_active("casino_game") then return end

	local st = State.load()
	local td = tr.def
	local need_min = td.min_buyin or td.min_bet
	if st.chips < need_min then
		local diff = need_min - st.chips
		if total_player_funds() >= diff then
			-- Seamless auto chip buy-in right at the table if player holds BuckMe/Wallet funds!
			if charge_funds(diff) then
				State.add_chips(diff, 0)
				st = State.load()
				hint(td.label, "Exchanged " .. State.fmt_money(diff) .. " into Casino chips at the table.", 4)
			end
		else
			hint(td.label, "Minimum buy-in is " .. State.fmt_money(need_min) .. " in chips. Exchange funds at the Cashier Cage.", 5)
			play_snd("back")
			return
		end
	end

	if not G.ui_acquire("casino_game", "casino") then return end

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) then
		-- Position Jason/Lucia cleanly at the station facing the 3D table (zero camera torso clip & zero drink-glass [F] conflict!)
		local seat_dy = if td.game == "poker" then (if td.tier == "billionaire" then -1.52 else -1.36)
			elseif td.game == "slots" then -1.18
			elseif td.game == "pool" then -1.50
			else -1.24
		local sx, sy, sz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 0.0, seat_dy, 0.0)
		local face_h = math.atan2(-(tr.x - sx), tr.y - sy)
		ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, sx, sy, sz + 1.0, false, false, false, 0)
		ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, face_h)
		ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true)
	end

	if ncall("CAMERA::IS_CINEMATIC_IDLE_CAM_RENDERING", "->b") == true then
		ncall("CAMERA::_TRIGGER_CINEMATIC_CAM_EXIT", "->")
	end

	-- Tailored diegetic 3D camera cleanly forward of chair backs & player body framing felt, cards, wheel, reel drums, dice & 16 pool balls!
	local cam_ox, cam_oy, cam_oz = 0.0, -0.96, 1.84
	local tgt_ox, tgt_oy, tgt_oz = 0.0,  0.08, 0.85
	if td.game == "poker" then
		cam_ox, cam_oy, cam_oz = 0.0, -1.36, 1.68
		tgt_ox, tgt_oy, tgt_oz = 0.0,  0.14, 0.86
	elseif td.game == "slots" then
		cam_ox, cam_oy, cam_oz = 0.0, -0.74, 1.30
		tgt_ox, tgt_oy, tgt_oz = 0.0, -0.06, 1.22
	elseif td.game == "roulette" then
		cam_ox, cam_oy, cam_oz = -0.18, -0.98, 1.90
		tgt_ox, tgt_oy, tgt_oz = -0.26,  0.04, 0.86
	elseif td.game == "craps" then
		cam_ox, cam_oy, cam_oz = 0.0, -1.16, 1.84
		tgt_ox, tgt_oy, tgt_oz = 0.0,  0.02, 0.82
	elseif td.game == "pool" then
		cam_ox, cam_oy, cam_oz = -1.75, 0.0, 1.72
		tgt_ox, tgt_oy, tgt_oz =  0.20, 0.0, 0.86
	end
	local cx, cy, cz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, cam_ox, cam_oy, cam_oz)
	local tx, ty, tz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, tgt_ox, tgt_oy, tgt_oz)
	local pitch, yaw = point_rot(cx, cy, cz, tx, ty, tz)
	local cam = ncall("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
		CAMERA_TYPE, cx, cy, cz, pitch, 0.0, yaw, 48.0, true, ROT_ZYX)
	if type(cam) == "number" and cam ~= 0 then
		ncall("CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, true)
		ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 480, true, false, 0)
	else
		cam = nil
	end

	active_session = {
		game = td.game,
		table_rt = tr,
		cam = cam,
		peek_blend = 0.0,
		want_peek = false,
		pool_aim_ang = 0.0,
		pool_cue_x = 0.50,
		pool_cue_y = 0.50,
	}

	local opps_payload: { any } = {}
	local pool_opp_name = "Rico 'Eight-Ball' Navarro"
	local pool_opp_skill = 0.78
	if td.opponents ~= nil then
		for _, oid in ipairs(td.opponents) do
			local od = Cat.get_opponent(oid)
			if od ~= nil then
				if td.game == "pool" then
					if math.random() < 0.45 and oid == "shark_elena" then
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

	if tr.dealer_ped ~= nil and exists(tr.dealer_ped) then
		local greet_line = if td.tier == "billionaire"
			then "Welcome to the Sovereign Table. Blinds are half a million and one million — gentlemen, ladies, let's play."
			elseif td.game == "poker" then "Seat's open. No-Limit Texas Hold'em — cards are in the air."
			elseif td.game == "pool" then "Rack 'em up! Set your wager and break."
			else "Place your bets — welcome to " .. td.label .. "."
		Talk.speak(tr.dealer_ped, if td.game == "pool" then pool_opp_name else "Dealer", "hotel_luxury", "greet", greet_line, 3600)
	end

	local pname = if Talk.get_protagonist() == "lucia" then "Lucia" else "Jason"
	local buyin_chips = if td.game == "poker" then math.min(st.chips, td.max_buyin or st.chips) else st.chips

	pcall(vise.events.emit, "vicefix:casino_open", {
		game = td.game, table_id = td.id, label = td.label, tier = td.tier,
		min_bet = td.min_bet, max_bet = td.max_bet,
		sb = td.small_blind or 50, bb = td.big_blind or 100,
		min_buyin = td.min_buyin or td.min_bet, max_buyin = td.max_buyin or td.max_bet,
		chips = buyin_chips, jackpot = st.jackpot_pool,
		theme = td.theme or "sunset777", variant = td.theme or "european",
		player_name = pname, opp_name = pool_opp_name, opp_skill = pool_opp_skill,
		opponents = opps_payload,
	})
	play_snd("select")
end

-- ============================================================================
-- Cashier Cage, Luxury Cocktail Bar & ATM Diegetic Actions (Via `LT` Focus!)
-- ============================================================================
local function quick_buy_chips(amt: number)
	local teller = staff_handles["cashier_1"]
	if charge_funds(amt) then
		local nb = State.add_chips(amt, 0)
		Talk.speak(teller, "Casino Cashier", "hotel_luxury", "buy",
			"Here are " .. State.fmt_money(amt) .. " in Vice City Casino chips. Your stack is now " .. State.fmt_money(nb) .. ".", 4000)
		play_snd("select")
	else
		Talk.speak(teller, "Casino Cashier", "hotel_luxury", "greet",
			"You have " .. State.fmt_money(total_player_funds()) .. " available.", 3400)
		play_snd("back")
	end
end

local function open_cashier_exchange_list()
	if G.is_other_ui_active("casino_menu") or active_session ~= nil then return end
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	if not G.ui_acquire("casino_menu", "list") then return end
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
	local okm = GameUI.menu(labels, {
		highlight = 1, stay_open = false,
		on_select = function(idx: number)
			G.ui_release("casino_menu")
			if idx == 1 then quick_buy_chips(10000)
			elseif idx == 2 then quick_buy_chips(100000)
			elseif idx == 3 then quick_buy_chips(1000000)
			elseif idx == 4 then quick_buy_chips(10000000)
			elseif idx == 5 then quick_buy_chips(100000000)
			elseif idx == 6 then
				local cur = State.load().chips
				if cur > 0 then
					State.add_chips(-cur, 0)
					credit_funds(cur, false)
					Talk.speak(teller, "Casino Cashier", "hotel_luxury", "buy",
						"Wired your entire " .. State.fmt_money(cur) .. " stack straight to BuckMe.", 4000)
					play_snd("select")
				end
			end
		end,
		on_cancel = function() G.ui_release("casino_menu"); play_snd("back") end,
	})
	if okm then play_snd("select") else G.ui_release("casino_menu") end
end

local function order_bar_drink(bartender_key: string, drink_idx: number)
	local dr = Cat.BAR.drinks[drink_idx] or Cat.BAR.drinks[1]
	local bartender = staff_handles[bartender_key]
	if charge_funds(dr.price) then
		local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
		if exists(ped) then
			ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->",
				ped, SCEN_DRINK_BOTTLE, 4400, true, 0, -1.0, false)
			ncall("PED::_ADD_PED_DRUNKNESS", "h,f32->", ped, dr.drunk_add)
			G.start_bar_refill(dr.heal, true, 1.35)
		end
		Talk.speak(bartender, "Casino Bartender", "hotel_luxury", "buy",
			"One " .. dr.name .. ", poured fresh. " .. dr.desc, 4200)
		play_snd("select")
	else
		Talk.speak(bartender, "Casino Bartender", "hotel_luxury", "greet",
			"Tab is " .. State.fmt_money(dr.price) .. " — grab chips or cash at the ATM.", 3400)
		play_snd("back")
	end
end

local function sit_at_barstool(lx: number, ly: number)
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local sx, sy, sz, sh = Cat.local_to_world(lx, ly, 0.0, 0.0)
	ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, sx, sy, sz + 1.0, false, false, false, 0)
	ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, sh)
	ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->",
		ped, SCEN_SIT_BARSTOOL, 9000, true, 0, sh, false)
end

-- ============================================================================
-- Universal `LT` / `RMB` Focus Registration for EVERY 3D Table, Machine, Bar, Cage & ATM!
-- ============================================================================
local function register_all_casino_focus()
	if focus_registered then return end
	focus_registered = true

	-- 1. All 24 Playable 3D Gaming Tables, Slot Machines & 8-Ball Pool Table
	for _, tr in ipairs(TABLES_RT) do
		local td = tr.def
		local z_off = if td.game == "slots" then 1.25 else 0.88
		local verb = if td.game == "slots" then "Play " .. td.label
			elseif td.game == "pool" then "Play 8-Ball Pool"
			else "Sit Down — " .. td.label
		Focus.register({
			id = "casino_tbl_" .. td.id,
			entity = tr.table_ent,
			pos = { x = tr.x, y = tr.y, z = tr.z },
			name = td.label,
			role = "Casino Table",
			max_dist = if td.game == "slots" then 3.2 else 4.2,
			min_dot = 0.74,
			z_offset = z_off,
			is_object = true,
			actions = function()
				local st = State.load()
				return {
					{ label = verb, enabled = not alarm_hot, on_press = function() open_table_game(tr) end },
					{ label = "Chips: " .. State.fmt_money(st.chips), enabled = false, on_press = function() end },
				}
			end,
		})
	end

	-- 2. Armored Cashier Cage Service Window (Buy/Cashout Chips OR Rob Cage!)
	local cg = Cat.SECURITY.cashier_cage
	local cgx, cgy, cgz = Cat.local_to_world(cg.lx, cg.ly, 0.0, cg.rel_h)
	Focus.register({
		id = "casino_cashier_cage",
		pos = { x = cgx, y = cgy, z = cgz },
		name = "Cashier Cage",
		role = "Chip Exchange",
		max_dist = 4.0,
		min_dot = 0.72,
		z_offset = 1.25,
		is_object = true,
		allow_armed = true,
		actions = function()
			return {
				{ label = "Exchange Chips / Cash Out", on_press = open_cashier_exchange_list },
				{ label = "Quick Buy $100K Chips", on_press = function() quick_buy_chips(100000) end },
				{ label = "Rob Cashier Cage", on_press = function()
					pcall(vise.events.emit, "vicefix:casino_heist_trigger", { target = "cage" })
				end },
			}
		end,
	})

	-- 3. Both Luxury Cocktail Bars (Main Hall Bar & VIP Mini-Bar!)
	local mbx, mby, mbz = Cat.local_to_world(Cat.BAR.main.lx, Cat.BAR.main.ly, 0.0, 0.0)
	Focus.register({
		id = "casino_bar_main",
		pos = { x = mbx, y = mby, z = mbz },
		name = "Vice City Cocktail Bar",
		role = "Luxury Bar",
		max_dist = 4.4,
		min_dot = 0.70,
		z_offset = 1.15,
		is_object = true,
		actions = function()
			return {
				{ label = "Order Vice Sunset Cocktail ($35)", on_press = function() order_bar_drink("bartender_main", 1) end },
				{ label = "Order Dom Sovereign Flute ($600)", on_press = function() order_bar_drink("bartender_main", 4) end },
				{ label = "Sit at Barstool", on_press = function() sit_at_barstool(18.4, 5.35) end },
			}
		end,
	})

	local vbx, vby, vbz = Cat.local_to_world(Cat.BAR.vip.lx, Cat.BAR.vip.ly, 0.0, 0.0)
	Focus.register({
		id = "casino_bar_vip",
		pos = { x = vbx, y = vby, z = vbz },
		name = "Sovereign VIP Bar",
		role = "VIP Sommelier",
		max_dist = 4.0,
		min_dot = 0.72,
		z_offset = 1.15,
		is_object = true,
		actions = function()
			return {
				{ label = "Order 1974 Sovereign Champagne ($5K)", on_press = function() order_bar_drink("bartender_vip", 6) end },
				{ label = "Order Macallan 30-Year ($250)", on_press = function() order_bar_drink("bartender_vip", 3) end },
				{ label = "Sit at VIP Bar", on_press = function() sit_at_barstool(44.4, 7.2) end },
			}
		end,
	})

	-- 4. Both Indoor Bank of Liberty ATMs in Grand Entry Foyer
	for i, atm in ipairs(Cat.SECURITY.atms) do
		local ax, ay, az = Cat.local_to_world(atm.lx, atm.ly, 0.0, atm.rel_h)
		Focus.register({
			id = "casino_" .. atm.id,
			entity = prop_by_tag[atm.id],
			pos = { x = ax, y = ay, z = az },
			name = "Bank of Liberty ATM #" .. tostring(i),
			role = "ATM",
			max_dist = 3.2,
			min_dot = 0.74,
			z_offset = 1.25,
			is_object = true,
			allow_armed = true,
			actions = function()
				return {
					{ label = "Check BuckMe & Chips Balance", on_press = function()
						local st = State.load()
						hint("Bank of Liberty ATM",
							"BuckMe: " .. State.fmt_money(get_balance(BUCKME)) ..
							" | Wallet: " .. State.fmt_money(get_balance(WALLET)) ..
							" | Chips: " .. State.fmt_money(st.chips), 6)
					end },
					{ label = "Buy $25,000 Chips", on_press = function() quick_buy_chips(25000) end },
					{ label = "Pry Open ATM Cassette", on_press = function()
						pcall(vise.events.emit, "vicefix:casino_heist_trigger", { target = "atm", atm_id = atm.id })
					end },
				}
			end,
		})
	end
end

-- ============================================================================
-- Living Casino Staff, Dealers, Named Billionaires & Patrons (ALL `snap_ground=false`!)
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
	npc_queue_cursor = 1
	local PEDS = Cat.MODELS.peds

	-- 1. Entry Foyer Hostess (greets players walking straight through the West Porte-Cochere doors!)
	enqueue_npc(PEDS.hostess_f, 6.2, -1.8, 1.5708, SCEN_TABLET, "cas_hostess", function(ped)
		staff_handles["hostess"] = ped
		Focus.register({
			id = "casino_hostess", entity = ped, name = "Elena — Casino Hostess", role = "Concierge", max_dist = 4.5,
			actions = function()
				return {
					{ label = "Ask About Casino & VIP Salon", on_press = function()
						Talk.speak(ped, "Casino Hostess", "hotel_luxury", "greet",
							"Welcome inside Vice City Casino! Cashier Cage is to your left, ten slot machines and table games straight ahead, 8-Ball Pool by the Cocktail Bar, and the Sovereign Billionaires' Salon waits through the gold archway.", 5600)
					end },
				}
			end,
		})
	end)

	-- 2. Cashier Cage Tellers inside the barred vault window!
	enqueue_npc(PEDS.teller_f, 5.2, 4.6, 3.14159, SCEN_COUNTER, "cas_teller_1", function(ped)
		staff_handles["cashier_1"] = ped
	end)
	enqueue_npc(PEDS.teller_m, 7.6, 4.6, 3.14159, SCEN_COUNTER, "cas_teller_2", function(ped)
		staff_handles["cashier_2"] = ped
	end)

	-- 3. Luxury Cocktail Bar & VIP Mini-Bar Bartenders
	enqueue_npc(PEDS.bartender_m, 19.0, 8.2, 3.14159, SCEN_COUNTER, "cas_bar_main", function(ped)
		staff_handles["bartender_main"] = ped
	end)
	enqueue_npc(PEDS.bartender_f, 44.5, 9.4, 3.14159, SCEN_COUNTER, "cas_bar_vip", function(ped)
		staff_handles["bartender_vip"] = ped
	end)

	-- 4. Table Dealers + Seated Poker Billionaires & Rivals + Pool Shark!
	for _, tr in ipairs(TABLES_RT) do
		local td = tr.def
		if td.dealer_model ~= nil then
			if td.game == "pool" then
				local rx, ry, rz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, 1.85, 0.0, 0.0)
				table.insert(npc_queue, {
					model = td.dealer_model, x = rx, y = ry, z = rz, h = (tr.h + 1.5708) % (math.pi * 2.0),
					scen = SCEN_ARMS_CROSSED, tag = "cas_pool_shark",
					on_ready = function(ped) tr.dealer_ped = ped end,
				})
			else
				table.insert(npc_queue, {
					model = td.dealer_model, x = tr.dealer_x, y = tr.dealer_y, z = tr.z, h = tr.dealer_h,
					scen = SCEN_COUNTER, tag = "cas_dlr_" .. td.id,
					on_ready = function(ped) tr.dealer_ped = ped end,
				})
			end
		end

		-- Seat ALL Named Billionaires & Poker Rivals physically in their chairs around the 3D oval felt!
		if td.game == "poker" and td.opponents ~= nil then
			local is_vip = (td.tier == "billionaire")
			local rx_rad = if is_vip then 1.88 else 1.62
			local ry_rad = if is_vip then 1.24 else 1.08
			local rival_angs = { -2.35, -2.95, 2.55, 0.60, -0.78 }
			for oi, oid in ipairs(td.opponents) do
				local od = Cat.get_opponent(oid)
				local ang = rival_angs[oi]
				if od ~= nil and ang ~= nil then
					local rx, ry, rz = Cat.table_local_to_world(tr.x, tr.y, tr.z, tr.h, math.cos(ang) * rx_rad, math.sin(ang) * ry_rad, 0.0)
					local rh = math.atan2(-(tr.x - rx), tr.y - ry)
					table.insert(npc_queue, {
						model = od.ped_model, x = rx, y = ry, z = rz, h = rh,
						scen = SCEN_SIT_TABLE, tag = "cas_riv_" .. td.id .. "_" .. od.id,
						on_ready = function(ped)
							tr.rival_peds[od.id] = ped
							rival_handles[od.id] = ped
						end,
					})
				end
			end
		end
	end

	-- 5. Ambient Casino High-Roller Guests enjoying slots, bar & roulette!
	local crowd = {
		{ PEDS.nightlife_f, 12.8, -5.5, -1.5708, SCEN_CHEER },
		{ PEDS.socialite_f, 16.0, -1.5,  1.5708, SCEN_DRINK_BOTTLE },
		{ PEDS.club_eleg_m, 25.5,  2.2,  3.14159, SCEN_DRINK_BOTTLE },
		{ PEDS.club_eleg_f, 30.8,  2.2,  3.14159, SCEN_CHEER },
		{ PEDS.whale_old_f, 43.0,  1.4,  0.0,     SCEN_DRINK_BOTTLE },
		{ PEDS.corp_exec_m, 17.5,  5.2,  0.0,     SCEN_DRINK_BOTTLE },
	}
	for ci, cr in ipairs(crowd) do
		enqueue_npc(cr[1], cr[2], cr[3], cr[4], cr[5], "cas_guest_" .. tostring(ci), function(_) end)
	end
end

local function tick_npc_queue(dt: number)
	if not casino_streamed or not arch_floor_ready then return end
	if not npcs_queued then queue_all_casino_npcs() end
	if npc_queue_cursor > #npc_queue then return end

	npc_spawn_cd -= dt
	if npc_spawn_cd > 0.0 then return end
	npc_spawn_cd = 0.22

	local item = npc_queue[npc_queue_cursor]
	npc_queue_cursor += 1

	npc_cast:spawn_async({
		model = item.model,
		x = item.x, y = item.y, z = item.z + 0.05,
		heading = item.h,
		snap_ground = false, -- CRITICAL: exact interior floor Z (1.94m), never roof-snap!
		invincible = true,
		block_non_temp_events = true,
		mission_entity = true,
		behavior = "none",
		tag = item.tag,
	}, function(ped)
		if ped ~= nil and exists(ped) then
			local z_off = if item.scen == SCEN_SIT_TABLE then 0.52 else 1.0
			ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, item.x, item.y, item.z + z_off, false, false, false, 0)
			ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, item.h)
			Talk.setup_living_npc(ped, item.scen, item.h)
			item.on_ready(ped)
		end
	end)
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
			elseif sp.sub_kind == "reel" and sp.sub_idx ~= nil then
				tr.reel_ents[sp.sub_idx] = h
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

local function tick_prop_streamer(dt: number)
	-- Complete pending async object requests
	for i = #pending_props, 1, -1 do
		local job = pending_props[i]
		job.age += dt
		local ok, st, h = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", job.req_id)
		if ok and st == 2 and exists(h) then
			local hs = h :: string
			ncall("VISE::_CREATE_RELEASE", "u32->b", job.req_id)
			ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", job.spec.model)
			if casino_streamed then
				ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", hs, job.spec.x, job.spec.y, job.spec.z, false, false, false, 0)
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", hs, job.spec.h)
				ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", hs, true)
				ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", hs, true)
				table.insert(spawned_props, hs)
				bind_spawned_prop(job.spec, hs)
			else
				ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", hs)
			end
			table.remove(pending_props, i)
		elseif (ok and (st == 0 or st == 3)) or job.age > 7.0 then
			ncall("VISE::_CREATE_RELEASE", "u32->b", job.req_id)
			ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", job.spec.model)
			-- CRITICAL: Reset spawn flag on transient boot/streaming failure so NO architecture wall/floor/table is ever permanently dropped!
			prop_spawned_idx[job.idx] = nil
			prop_req_cd[job.idx] = 0.45
			table.remove(pending_props, i)
		end
	end

	-- Self-healing watchdog: if a save load, mission cleanup, or engine sweep ever deletes any
	-- streamed Casino architecture slab, wall, floor, or table while player is inside, automatically re-stream it!
	prop_watchdog_t += dt
	if casino_streamed and prop_watchdog_t >= 1.0 then
		prop_watchdog_t = 0.0
		local in_flight: { [number]: boolean } = {}
		for _, job in ipairs(pending_props) do in_flight[job.idx] = true end
		for idx, sp in ipairs(PROP_BLUEPRINT) do
			if prop_spawned_idx[idx] and not in_flight[idx] then
				local h = prop_by_tag[sp.tag]
				if not exists(h) then
					prop_by_tag[sp.tag] = nil
					prop_spawned_idx[idx] = nil
					prop_req_cd[idx] = 0.0
					prop_done_logged = false
					if sp.tag == "arch_col_1" then arch_floor_ready = false end
				end
			end
		end
	end

	-- Stream new props strictly in priority order (Collisions & Enclosed Shell FIRST!)
	-- Never permanently abandon models while boot/VFS/textures are still warming up!
	if casino_streamed and #pending_props < 16 then
		local spawned_now = 0
		local requested_now = 0
		local remaining = 0
		for idx, sp in ipairs(PROP_BLUEPRINT) do
			if not prop_spawned_idx[idx] then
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
			vise.log("[ViceCityCasino] Enclosed 7-room interior fully streamed (" .. tostring(#spawned_props) .. " physical 3D objects!)")
		end
	end

	-- Exterior Signature Valet Supercar
	if casino_streamed and not exists(valet_veh) then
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
	arch_floor_ready = false
	npcs_queued = false
	focus_registered = false
	clear_active_pieces()
	Focus.clear_all()
	for _, job in ipairs(pending_props) do
		ncall("VISE::_CREATE_RELEASE", "u32->b", job.req_id)
		ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", job.spec.model)
	end
	table.clear(pending_props)
	for _, h in ipairs(spawned_props) do
		if exists(h) then ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", h) end
	end
	table.clear(spawned_props)
	table.clear(prop_by_tag)
	table.clear(prop_spawned_idx)
	table.clear(prop_req_cd)
	prop_done_logged = false
	if valet_req_id > 0 then ncall("VISE::_CREATE_RELEASE", "u32->b", valet_req_id); valet_req_id = 0 end
	if exists(valet_veh) then ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", valet_veh) end
	valet_veh = nil
	for _, tr in ipairs(TABLES_RT) do
		tr.table_ent = nil; tr.rotor_ent = nil; tr.ball_ent = nil
		table.clear(tr.reel_ents); table.clear(tr.die_ents); table.clear(tr.pool_balls)
		tr.pool_cue = nil; tr.dealer_ped = nil; table.clear(tr.rival_peds)
	end
	table.clear(staff_handles)
	table.clear(rival_handles)
	pcall(function() npc_cast:cleanup() end)
end

-- ============================================================================
-- C++ Bridge Event Listeners (Session Commit, NPC Reactions & Security Alarm)
-- ============================================================================
vise.events.on("vicefix:casino_result", function(res: any)
	if type(res) ~= "table" then return end
	local delta = tonumber(res.chip_delta) or 0
	if delta ~= 0 then
		State.add_chips(delta, delta)
	end
	if type(res.jackpot_pool) == "number" and res.jackpot_pool >= 1250000 then
		State.set_jackpot(res.jackpot_pool)
	end
	if res.hit_jackpot == true then
		hint("MEGA VICE JACKPOT!!", "You hit the Progressive Jackpot! +" .. State.fmt_money(math.max(0, delta)) .. " chips!", 8)
		pcall(vise.events.emit, "vicefix:ach_unlock", { id = 109 })
	elseif res.poker_billionaire_win == true then
		hint("SOVEREIGN HIGH ROLLER", "You took over $10M off Leonida's billionaires! +" .. State.fmt_money(delta), 7)
		pcall(vise.events.emit, "vicefix:ach_unlock", { id = 109 })
	elseif delta > 0 then
		hint(I18n.t("casino_name"), "Session settled: +" .. State.fmt_money(delta) .. " chips.", 5)
	elseif delta < 0 then
		hint(I18n.t("casino_name"), "Session settled: " .. State.fmt_money(delta) .. " chips.", 4)
	end
	if res.session_closed == true then
		end_table_session()
	end
end)

vise.events.on("vicefix:casino_npc_event", function(ev: any)
	if type(ev) ~= "table" then return end
	local line = if type(ev.line) == "string" then ev.line else ""
	local sid = if type(ev.seat_id) == "string" then ev.seat_id else ""
	if line == "" then return end
	local ped = rival_handles[sid]
	if ped == nil and active_session ~= nil then
		ped = active_session.table_rt.dealer_ped
	end
	if ped ~= nil and exists(ped) then
		local od = Cat.get_opponent(sid)
		local speaker = if od ~= nil then od.name else "Dealer"
		Talk.speak(ped, speaker, "hotel_luxury", "greet", line, 4000)
	end
end)

vise.events.on("vicefix:casino_alarm_state", function(ev: any)
	if type(ev) ~= "table" then return end
	alarm_hot = (ev.active == true)
	if alarm_hot then
		if active_session ~= nil then
			pcall(vise.events.emit, "vicefix:casino_close", {})
			end_table_session()
		end
		-- Native GTA VI bank-robbery civilian reaction: tellers raise hands, dealers & guests cower/flee!
		local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
		if exists(ped) then
			for tag, sped in pairs(staff_handles) do
				if exists(sped) then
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
					ncall("TASK::TASK_SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", tr.dealer_ped, false)
					ncall("TASK::CLEAR_PED_TASKS", "h->", tr.dealer_ped)
					ncall("TASK::TASK_COWER", "h,i32->", tr.dealer_ped, 18000)
				end
			end
			for _, rped in pairs(rival_handles) do
				if exists(rped) then
					ncall("TASK::TASK_SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", rped, false)
					ncall("TASK::CLEAR_PED_TASKS", "h->", rped)
					ncall("TASK::TASK_FLEE_PED", "h,h,i32,u64->", rped, ped, 0, 0)
				end
			end
		end
	end
end)

-- ============================================================================
-- Main Tick: Blip, Enclosed Architecture Streaming, Interior Lighting & Live 3D Idle Motion
-- ============================================================================
local function ensure_casino_blip()
	if casino_blip ~= nil then return end
	local a = Cat.ANCHOR
	local ok, b = pcall(function()
		return Icons.create_blip(a.BLIP_X, a.BLIP_Y, a.BLIP_Z, "casino", I18n.t("casino_name"))
	end)
	if ok and b ~= nil then casino_blip = b end
end

vise.on_tick(function(dt: number)
	ensure_casino_blip()
	npc_cast:tick(dt)
	Talk.tick(dt)
	Focus.tick(dt, active_session ~= nil or G.is_other_ui_active("casino_focus"))

	-- Wait cleanly past initial story save load before streaming interior entities!
	if boot_grace_t < 6.0 then
		boot_grace_t += dt
		return
	end

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	if not (px and py and pz) then return end

	local d_cas = dist2d(px, py, Cat.ANCHOR.ox + 22.0, Cat.ANCHOR.oy - 8.0)
	if not casino_streamed and d_cas <= Cat.ANCHOR.STREAM_RADIUS then
		casino_streamed = true
		register_all_casino_focus()
	elseif casino_streamed and d_cas >= Cat.ANCHOR.DESPAWN_RADIUS and active_session == nil then
		despawn_casino_world()
		return
	end

	if not casino_streamed then return end

	tick_prop_streamer(dt)
	tick_npc_queue(dt)
	tick_active_pieces()

	-- Warm Golden Chandelier & Room Lighting inside our enclosed 7-room Casino!
	if d_cas < 72.0 then
		for _, lt in ipairs(LIGHTS_W) do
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
