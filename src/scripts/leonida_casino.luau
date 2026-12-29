--!strict
-- Vice City Casino — Complete Luxury Walk-In Casino & Gaming Floor (`scripts/leonida_casino.luau`)
--
-- Official GTA VI Expansion Architecture — ZERO Classic Mod Menus, ZERO Teleports!
--   * Built right onto GTA VI's real Vice City Casino (`(-107.50, 3136.70, 3.00)`):
--       - Zone A: West Welcome Porte-Cochere (Hostess, Valet, Exotic Arrival Cars, 2 ATMs)
--       - Zone B: Ground Covered Main Concourse (`z = 2.92m`) — 8 Playable Slot Machines,
--         Blackjack (Public & Executive), European Roulette, Vice City Craps, Punto Banco Baccarat,
--         Texas Hold'em Poker Pit (Public & Executive), Ground Cocktail Bar, and Wagered 8-Ball Pool Parlor!
--       - Zone C: Upper Covered VIP Promenade (`z = 8.17m`, walk up Rockstar's stairs — ZERO teleports!) —
--         Stocked Built-In Luxury Bar, Velvet-Roped High-Limit Salon (VIP Blackjack, Roulette, Baccarat,
--         High-Roller Poker), AND The Sovereign Billionaires' Poker Table ($500K/$1M blinds, $10M-$250M buy-in
--         against 5 Named Leonida Billionaires with $390M-$950M real bankrolls!)
--       - Zone D: Cashier Cage (Buy/Cashout Chips synced 1:1 with GTA VI BuckMe/Wallet, VIP Tier, or Rob Cage)
--   * Tight <= 2.2m native `GameUI.prompt` / `GameUI.menu` + native Focus (`LT`/`RMB`) on staff
--   * Seamless live 3D table camera handoff into our 60 FPS transparent diegetic C++ game engines
--     (`mod_manager_bridge.asi`) so real seated dealers, billionaires, cards & architecture shine behind the UI!
--   * Clean SixM separation: pure catalog (`lib/leonida_casino_catalog.luau`) + authoritative state
--     (`lib/leonida_casino_state.luau`) + client presentation here.

local UI = require("ui_kit")
local NpcDirector = require("npc_director")
local World = require("world_helpers")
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
local SCEN_DRINK_BOTTLE = 0x68AA60CB
local SCEN_CHEER = 0x739EC644
local SCEN_ARMS_CROSSED = 0x240964F6
local SCEN_COUNTER = 0x42F05C9B
local SCEN_TABLET = 0x671519D0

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

local function dist3d(x1: number, y1: number, z1: number, x2: number, y2: number, z2: number): number
	local dx, dy, dz = x1 - x2, y1 - y2, z1 - z2
	return math.sqrt(dx * dx + dy * dy + dz * dz)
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
	local bucket = if to_wallet == true then WALLET else BUCKME
	ncall("VISE::_ADD_CASH", "u32,i64->i64", bucket, a)
end

local function local_ground_z(x: number, y: number, ref_z: number): number
	local oz, on = buffer.create(16), buffer.create(16)
	for _, dz in ipairs({ 1.6, 0.8 }) do
		if ncall("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", x, y, ref_z + dz, oz, on) == true then
			local gz = buffer.readf32(oz, 0)
			if gz == gz and math.abs(gz - ref_z) <= 2.2 then return gz end
		end
	end
	return ref_z
end

local function point_rot(cx: number, cy: number, cz: number, tx: number, ty: number, tz: number): (number, number)
	local dx, dy, dz = tx - cx, ty - cy, tz - cz
	local horiz = math.max(0.05, math.sqrt(dx * dx + dy * dy))
	return math.atan2(dz, horiz), math.atan2(-dx, dy)
end

-- ============================================================================
-- Precomputed World-Space Table & Service Coordinates (Zero Per-Tick Recompute)
-- ============================================================================
type TableRuntime = {
	def: Cat.TableDef,
	x: number, y: number, z: number, h: number,
	dealer_x: number, dealer_y: number, dealer_h: number,
	dealer_ped: string?,
	rival_peds: { [string]: string },
}

local TABLES_RT: { TableRuntime } = {}
for _, td in ipairs(Cat.TABLES) do
	local wx, wy, wz, wh = Cat.local_to_world(td.u, td.v, td.z, Cat.ANCHOR.H_SOUTH + td.dh)
	local fx, fy = -math.sin(wh), math.cos(wh)
	table.insert(TABLES_RT, {
		def = td,
		x = wx, y = wy, z = wz, h = wh,
		dealer_x = wx - fx * 1.18,
		dealer_y = wy - fy * 1.18,
		dealer_h = wh,
		dealer_ped = nil,
		rival_peds = {},
	})
end

local BAR_LOWER_X, BAR_LOWER_Y, BAR_LOWER_Z, BAR_LOWER_H =
	Cat.local_to_world(Cat.BAR.lower.u, Cat.BAR.lower.v, Cat.BAR.lower.z, Cat.ANCHOR.H_SOUTH + Cat.BAR.lower.dh)
local BAR_UPPER = Cat.BAR.upper
local CAGE = Cat.SECURITY.cashier_cage

-- ============================================================================
-- Throttled Async Physical Prop & Exotic Valet Car Streamer
-- ============================================================================
type PropSpec = {
	model: string,
	x: number, y: number, z: number, h: number,
	ground_snap: boolean,
}

type PendingProp = {
	req_id: number,
	spec: PropSpec,
	age: number,
}

type PendingVeh = {
	req_id: number,
	model: string,
	x: number, y: number, z: number, h: number,
	age: number,
}

local PROP_BLUEPRINT: { PropSpec } = {}
local function add_prop(model: string, x: number, y: number, z: number, h: number, ground_snap: boolean?)
	table.insert(PROP_BLUEPRINT, {
		model = model, x = x, y = y, z = z, h = h % (math.pi * 2.0),
		ground_snap = if ground_snap == nil then true else ground_snap,
	})
end

local function build_casino_prop_blueprint()
	local P = Cat.MODELS.props
	local H_S = Cat.ANCHOR.H_SOUTH
	local H_W = Cat.ANCHOR.H_WEST

	-- 1. Zone A: West Welcome Porte-Cochere (Hostess Booth, Velvet Ropes, Sculptures, Floor Lamps, 2 ATMs)
	add_prop(P.hostess_podium, -150.2, 3111.5, 2.94, H_W, true)
	add_prop(P.menu_stand,     -151.0, 3113.8, 2.94, H_W, true)
	add_prop(P.rope_gold,      -152.0, 3115.6, 2.94, H_S, true)
	add_prop(P.rope_gold,      -152.0, 3107.4, 2.94, H_S, true)
	add_prop(P.floor_lamp,     -149.4, 3115.0, 2.94, H_W, true)
	add_prop(P.floor_lamp,     -149.4, 3108.0, 2.94, H_W, true)
	add_prop(P.sculpture_a,    -148.2, 3111.5, 2.94, H_W, true)
	add_prop(P.neon_open,      -148.0, 3111.5, 5.20, H_W, false)
	for _, atm in ipairs(Cat.SECURITY.atms) do
		add_prop(P.atm_bank, atm.x, atm.y, atm.z, atm.h, true)
	end

	-- 2. Zone D: Cashier Cage (West Arcade Entrance)
	local cfx, cfy = -math.sin(CAGE.h), math.cos(CAGE.h)
	local crx, cry = math.cos(CAGE.h), math.sin(CAGE.h)
	add_prop(P.counter_cage, CAGE.x, CAGE.y, CAGE.z, CAGE.h, true)
	add_prop(P.bank_display, CAGE.x - cfx * 0.4 + crx * 1.4, CAGE.y - cfy * 0.4 + cry * 1.4, CAGE.z, CAGE.h, true)
	add_prop(P.rope_velvet,  CAGE.x + cfx * 1.5 - crx * 1.4, CAGE.y + cfy * 1.5 - cry * 1.4, CAGE.z, CAGE.h, true)
	add_prop(P.rope_velvet,  CAGE.x + cfx * 1.5 + crx * 1.4, CAGE.y + cfy * 1.5 + cry * 1.4, CAGE.z, CAGE.h, true)
	add_prop(P.cash_cart,    CAGE.x - cfx * 1.8 - crx * 0.8, CAGE.y - cfy * 1.8 - cry * 0.8, CAGE.z, CAGE.h + 1.57, true)

	-- 3. All 21 Gaming Tables, 8 Slot Cabinets & Wagered 8-Ball Pool Parlor!
	for idx, tr in ipairs(TABLES_RT) do
		local td = tr.def
		local fx, fy = -math.sin(tr.h), math.cos(tr.h)
		local rx, ry = math.cos(tr.h), math.sin(tr.h)

		if td.game == "slots" then
			local cab = if td.theme == "diamond_vault" then P.slot_kiosk
				elseif (idx % 2 == 0) then P.slot_cabinet_a
				else P.slot_cabinet_b
			add_prop(cab, tr.x, tr.y, tr.z, tr.h, true)
			add_prop(P.stool_gold, tr.x + fx * 0.95, tr.y + fy * 0.95, tr.z, tr.h + math.pi, true)
		elseif td.game == "pool" then
			add_prop(P.pool_table,    tr.x, tr.y, tr.z, tr.h, true)
			add_prop(P.pendant_pool,  tr.x, tr.y, tr.z + 2.45, tr.h, false)
			add_prop(P.pool_triangle, tr.x + rx * 0.55, tr.y + ry * 0.55, tr.z + 0.84, tr.h, false)
			add_prop(P.pool_cue,      tr.x - rx * 0.65, tr.y - ry * 0.65, tr.z + 0.85, tr.h + 0.4, false)
			add_prop(P.floor_lamp,    tr.x + fx * 2.4 - rx * 1.8, tr.y + fy * 2.4 - ry * 1.8, tr.z, tr.h, true)
			add_prop(P.sofa_vip_l,    tr.x - fx * 2.7, tr.y - fy * 2.7, tr.z, tr.h, true)
		else
			-- Luxury Gaming Tables (Blackjack, Roulette, Craps, Baccarat, Poker!)
			local tbl_model = if td.tier == "billionaire" or td.tier == "vip" then P.table_vip
				elseif td.game == "craps" then P.table_long
				elseif td.game == "poker" then P.table_oval
				elseif td.game == "roulette" then P.table_round
				else P.table_oval
			add_prop(tbl_model, tr.x, tr.y, tr.z, tr.h, true)

			-- Tabletop cards, champagne glasses & luxury lamps
			local card_m = if td.game == "poker" then P.cards_a elseif td.game == "baccarat" then P.cards_c else P.cards_b
			add_prop(card_m, tr.x + fx * 0.15, tr.y + fy * 0.15, tr.z + 0.78, tr.h, false)
			add_prop(P.table_lamp, tr.x - rx * 0.58, tr.y - ry * 0.58, tr.z + 0.78, tr.h, false)
			if td.tier == "vip" or td.tier == "billionaire" then
				add_prop(P.glass_champagne, tr.x + rx * 0.52, tr.y + ry * 0.52, tr.z + 0.78, tr.h, false)
				add_prop(P.chandelier, tr.x, tr.y, tr.z + 3.10, tr.h, false)
			end

			-- Ornate / leather chairs cleanly spaced along the player arc (zero overlapping armchairs!)
			local chair_m = if td.tier == "billionaire" or td.tier == "vip" then P.chair_ornate_b
				elseif td.game == "poker" then P.chair_leather
				else P.chair_ornate
			local chair_angles = if td.game == "poker" then { -1.05, -0.35, 0.35, 1.05 }
				elseif td.game == "craps" then { -0.78, 0.78 }
				else { -0.82, 0.0, 0.82 }
			local rad = if td.game == "poker" then 1.68 else 1.48
			for _, ang in ipairs(chair_angles) do
				local ca = tr.h + ang
				local cx = tr.x + (-math.sin(ca)) * rad
				local cy = tr.y + (math.cos(ca)) * rad
				add_prop(chair_m, cx, cy, tr.z, ca + math.pi, true)
			end
		end
	end

	-- 4. Velvet VIP Rope Dividers & Lounge Decor on Upper Promenade (z = 8.17m, cleanly inside flat deck!)
	local vr1x, vr1y, vr1z, vr1h = Cat.local_to_world(-45.5, 6.2, 8.17, H_S)
	local vr2x, vr2y, vr2z, vr2h = Cat.local_to_world(-38.0, 6.2, 8.17, H_S)
	local vr3x, vr3y, vr3z, vr3h = Cat.local_to_world(-17.5, 6.2, 8.17, H_S)
	local ls1x, ls1y, ls1z, ls1h = Cat.local_to_world(-46.8, 5.2, 8.17, H_S + 1.5708)
	add_prop(P.rope_gold,   vr1x, vr1y, vr1z, vr1h, true)
	add_prop(P.rope_gold,   vr2x, vr2y, vr2z, vr2h, true)
	add_prop(P.rope_gold,   vr3x, vr3y, vr3z, vr3h, true)
	add_prop(P.sofa_vip_l,  ls1x, ls1y, ls1z, ls1h, true)

	-- 5. Upper Built-In Rockstar Luxury Bar (`BAR_UPPER`) + Ground Terrace Cocktail Bar (`BAR_LOWER`)
	local ufx, ufy = -math.sin(BAR_UPPER.h), math.cos(BAR_UPPER.h)
	local urx, ury = math.cos(BAR_UPPER.h), math.sin(BAR_UPPER.h)
	add_prop(P.bar_spirits_a,   BAR_UPPER.x - ufx * 0.6 - urx * 1.1, BAR_UPPER.y - ufy * 0.6 - ury * 1.1, BAR_UPPER.z, BAR_UPPER.h, true)
	add_prop(P.bar_spirits_b,   BAR_UPPER.x - ufx * 0.6 + urx * 1.1, BAR_UPPER.y - ufy * 0.6 + ury * 1.1, BAR_UPPER.z, BAR_UPPER.h, true)
	add_prop(P.bar_ice,         BAR_UPPER.x - ufx * 0.3,             BAR_UPPER.y - ufy * 0.3,             BAR_UPPER.z, BAR_UPPER.h, true)
	add_prop(P.neon_cocktail,   BAR_UPPER.x - ufx * 0.9,             BAR_UPPER.y - ufy * 0.9,             BAR_UPPER.z + 2.2, BAR_UPPER.h, false)
	add_prop(P.bottle_gin,      BAR_UPPER.x + ufx * 0.25 - urx * 0.5, BAR_UPPER.y + ufy * 0.25 - ury * 0.5, BAR_UPPER.z + 1.05, BAR_UPPER.h, false)
	add_prop(P.glass_champagne, BAR_UPPER.x + ufx * 0.25 + urx * 0.4, BAR_UPPER.y + ufy * 0.25 + ury * 0.4, BAR_UPPER.z + 1.05, BAR_UPPER.h, false)
	for _, s_off in ipairs({ -1.3, -0.45, 0.45, 1.3 }) do
		add_prop(P.stool_bar, BAR_UPPER.x + ufx * 1.25 + urx * s_off, BAR_UPPER.y + ufy * 1.25 + ury * s_off, BAR_UPPER.z, BAR_UPPER.h + math.pi, true)
	end

	local lfx, lfy = -math.sin(BAR_LOWER_H), math.cos(BAR_LOWER_H)
	local lrx, lry = math.cos(BAR_LOWER_H), math.sin(BAR_LOWER_H)
	add_prop(P.counter_bar,   BAR_LOWER_X, BAR_LOWER_Y, BAR_LOWER_Z, BAR_LOWER_H, true)
	add_prop(P.bar_spirits_a, BAR_LOWER_X - lfx * 0.85, BAR_LOWER_Y - lfy * 0.85, BAR_LOWER_Z, BAR_LOWER_H, true)
	add_prop(P.glass_cocktail,BAR_LOWER_X + lfx * 0.15, BAR_LOWER_Y + lfy * 0.15, BAR_LOWER_Z + 0.96, BAR_LOWER_H, false)
	add_prop(P.stool_bar,     BAR_LOWER_X + lfx * 1.15 - lrx * 0.8, BAR_LOWER_Y + lfy * 1.15 - lry * 0.8, BAR_LOWER_Z, BAR_LOWER_H + math.pi, true)
	add_prop(P.stool_bar,     BAR_LOWER_X + lfx * 1.15 + lrx * 0.8, BAR_LOWER_Y + lfy * 1.15 + lry * 0.8, BAR_LOWER_Z, BAR_LOWER_H + math.pi, true)
end
build_casino_prop_blueprint()

-- Single signature Valet supercar in wide open clear turnaround (checked clear of ambient vehicles!)
local VALET_CARS = {
	{ model = Cat.MODELS.vehicles.emerus, x = -175.5, y = 3112.0, z = 2.94, h = 4.38 },
}

-- ============================================================================
-- Living Casino Staff, Dealers, Billionaires & Crowd State (Throttled Queue!)
-- ============================================================================
type NpcQueueItem = {
	model: string,
	x: number, y: number, z: number, h: number,
	scen: number,
	tag: string,
	invincible: boolean,
	block_events: boolean,
	on_ready: (string) -> (),
}

local casino_streamed = false
local prop_spawned_idx: { [number]: boolean } = {}
local prop_req_age: { [number]: number } = {}
local prop_done_logged = false
local spawned_props: { string } = {}
local pending_props: { PendingProp } = {}
local spawned_vehs: { string } = {}
local pending_vehs: { PendingVeh } = {}
local vehs_requested = false

local npc_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })
local npc_queue: { NpcQueueItem } = {}
local npc_queue_cursor = 1
local npc_spawn_cd = 0.0
local npc_active_count = 0
local npc_done_logged = false
local staff_handles: { [string]: string } = {}
local rival_handles: { [string]: string } = {} -- opponent_id -> ped handle
local crowd_handles: { string } = {}
local npcs_requested = false
local casino_blip: any = nil
local alarm_hot = false

-- Active Minigame Session + Live 3D Table Camera State
type ActiveSession = {
	game: string,
	table_rt: TableRuntime?,
	cam: number?,
	prev_px: number, prev_py: number, prev_pz: number,
}
local active_session: ActiveSession? = nil

-- Native Proximity Prompt State
local near_prompt: any = nil
local near_prompt_key = ""

local function clear_near_prompt()
	if near_prompt ~= nil then
		pcall(function() near_prompt:remove() end)
		near_prompt = nil
		near_prompt_key = ""
	end
end

local function is_list_open(): boolean
	return ok_gui and type(GameUI) == "table" and type(GameUI.is_menu_open) == "function" and GameUI.is_menu_open() == true
end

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
	destroy_session_cam(s.cam, 450)
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) then
		ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, false)
		ncall("TASK::CLEAR_PED_TASKS", "h->", ped)
	end
	G.ui_release("casino_game")
end

-- ============================================================================
-- Launch Any Playable Casino Game with Smooth 3D Table Camera Handoff!
-- ============================================================================
local function open_table_game(tr: TableRuntime)
	if active_session ~= nil or alarm_hot then
		if alarm_hot then
			hint(I18n.t("casino_name"), "Tables are locked down while the Casino Security Alarm is active!", 4)
		end
		return
	end
	if G.is_other_ui_active("casino_game") then return end

	local st = State.load()
	local td = tr.def
	local need_min = td.min_buyin or td.min_bet
	if st.chips < need_min then
		-- Seamless player-friendly quick chip top-up right at the table if they have BuckMe/Wallet cash!
		local diff = need_min - st.chips
		if total_player_funds() >= diff then
			if ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function" and G.ui_acquire("casino_menu", "list") then
				local opts = {
					"Buy " .. State.fmt_money(diff) .. " in Chips & Sit Down",
					"Visit Cashier Cage Instead",
				}
				GameUI.menu(opts, {
					highlight = 1,
					stay_open = false,
					on_select = function(idx: number)
						G.ui_release("casino_menu")
						if idx == 1 and charge_funds(diff) then
							State.add_chips(diff, 0)
							play_snd("select")
							open_table_game(tr)
						end
					end,
					on_cancel = function() G.ui_release("casino_menu") end,
				})
				return
			end
		end
		hint(td.label, "Minimum stake is " .. State.fmt_money(need_min) .. " in chips. Exchange funds at the Cashier Cage.", 5)
		play_snd("back")
		return
	end

	if not G.ui_acquire("casino_game", "casino") then return end
	clear_near_prompt()

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	local px, py, pz = tr.x, tr.y, tr.z
	if exists(ped) then
		local cx0, cy0, cz0 = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
		if cx0 and cy0 and cz0 then px, py, pz = cx0, cy0, cz0 end
		-- Face the table cleanly without teleporting away!
		local face_h = math.atan2(-(tr.x - px), tr.y - py)
		ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, face_h)
		ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true)
	end

	-- Exit idle cam once if active so camera handoff is rock-steady
	if ncall("CAMERA::IS_CINEMATIC_IDLE_CAM_RENDERING", "->b") == true then
		ncall("CAMERA::_TRIGGER_CINEMATIC_CAM_EXIT", "->")
	end

	-- Smooth live 3D camera framing the actual table, seated dealer, and billionaire opponents!
	local fx, fy = -math.sin(tr.h), math.cos(tr.h)
	local cam_dist = if td.game == "slots" then 1.9 elseif td.game == "pool" then 3.1 else 2.75
	local cam_h = if td.game == "pool" then 2.35 elseif td.game == "slots" then 1.55 else 1.85
	local cam_x = tr.x + fx * cam_dist
	local cam_y = tr.y + fy * cam_dist
	local cam_z = tr.z + cam_h
	local tgt_z = if td.game == "slots" then tr.z + 1.25 else tr.z + 0.92
	local pitch, yaw = point_rot(cam_x, cam_y, cam_z, tr.x, tr.y, tgt_z)
	local cam = ncall("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
		CAMERA_TYPE, cam_x, cam_y, cam_z, pitch, 0.0, yaw, 50.0, true, ROT_ZYX)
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
		prev_px = px, prev_py = py, prev_pz = pz,
	}

	-- Assemble opponent roster for Poker or Pool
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
						id = od.id,
						name = od.name,
						title = od.title,
						stack = rstack,
						aggression = od.aggression,
						bluff_rate = od.bluff_rate,
						tightness = od.tightness,
						tell = od.tell,
						quip_win = od.quip_win,
						quip_lose = od.quip_lose,
						quip_bluff = od.quip_bluff,
					})
				end
			end
		end
	end

	-- Dealer welcoming voice line!
	if tr.dealer_ped ~= nil and exists(tr.dealer_ped) then
		local greet_line = if td.tier == "billionaire"
			then "Welcome to the Sovereign Table. Blinds are half a million and one million — gentlemen, ladies, let's play."
			elseif td.game == "poker" then "Seat's open. No-Limit Texas Hold'em — good luck at the felt."
			elseif td.game == "pool" then "Rack 'em up! Pick your stake and break."
			else "Place your bets, welcome to " .. td.label .. "."
		Talk.speak(tr.dealer_ped, if td.game == "pool" then pool_opp_name else "Dealer", "hotel_luxury", "greet", greet_line, 3600)
	end

	local pname = if Talk.get_protagonist() == "lucia" then "Lucia" else "Jason"
	local buyin_chips = if td.game == "poker"
		then math.min(st.chips, td.max_buyin or st.chips)
		else st.chips

	pcall(vise.events.emit, "vicefix:casino_open", {
		game = td.game,
		table_id = td.id,
		label = td.label,
		tier = td.tier,
		min_bet = td.min_bet,
		max_bet = td.max_bet,
		sb = td.small_blind or 50,
		bb = td.big_blind or 100,
		min_buyin = td.min_buyin or td.min_bet,
		max_buyin = td.max_buyin or td.max_bet,
		chips = buyin_chips,
		jackpot = st.jackpot_pool,
		theme = td.theme or "sunset777",
		variant = td.theme or "european",
		player_name = pname,
		opp_name = pool_opp_name,
		opp_skill = pool_opp_skill,
		opponents = opps_payload,
	})
	play_snd("select")
end

-- ============================================================================
-- Cashier Cage Menu (1:1 Native GameUI.menu — Chips, VIP Tier & Rob Cage!)
-- ============================================================================
local function open_cashier_menu()
	if G.is_other_ui_active("casino_menu") or active_session ~= nil then return end
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	if not G.ui_acquire("casino_menu", "list") then return end
	clear_near_prompt()

	local st = State.load()
	local funds = total_player_funds()
	local teller = staff_handles["cashier_1"]

	local labels: { any } = {
		"Buy $1,000 in Chips  (Chips: " .. State.fmt_money(st.chips) .. ")",
		"Buy $10,000 in Chips",
		"Buy $100,000 in Chips",
		"Buy $1,000,000 in Chips  (VIP)",
		"Buy $10,000,000 in Chips  (Sovereign Billionaire Table)",
		"Buy $50,000,000 in Chips  (Sovereign Whale)",
		"Cash Out $100,000 to BuckMe",
		"Cash Out All Chips (" .. State.fmt_money(st.chips) .. ")",
		"Check VIP Status & Progressive Jackpot (" .. State.fmt_money(st.jackpot_pool) .. ")",
		"Rob Cashier Cage Drawers",
	}

	local function buy_amt(amt: number)
		if charge_funds(amt) then
			local nb = State.add_chips(amt, 0)
			Talk.speak(teller, "Casino Cashier", "hotel_luxury", "buy",
				"Here are " .. State.fmt_money(amt) .. " in Vice City Casino chips. Your stack is now " .. State.fmt_money(nb) .. ".", 4000)
			play_snd("select")
		else
			Talk.speak(teller, "Casino Cashier", "hotel_luxury", "greet",
				"You have " .. State.fmt_money(funds) .. " available — pick a smaller chip denomination.", 3600)
			play_snd("back")
		end
	end

	local okm = GameUI.menu(labels, {
		highlight = 1,
		stay_open = false,
		on_select = function(idx: number)
			G.ui_release("casino_menu")
			if idx == 1 then buy_amt(1000)
			elseif idx == 2 then buy_amt(10000)
			elseif idx == 3 then buy_amt(100000)
			elseif idx == 4 then buy_amt(1000000)
			elseif idx == 5 then buy_amt(10000000)
			elseif idx == 6 then buy_amt(50000000)
			elseif idx == 7 then
				local cur = State.load().chips
				local out_a = math.min(cur, 100000)
				if out_a > 0 then
					State.add_chips(-out_a, 0)
					credit_funds(out_a, false)
					Talk.speak(teller, "Casino Cashier", "hotel_luxury", "buy",
						"Wired " .. State.fmt_money(out_a) .. " straight to your BuckMe account.", 3800)
					play_snd("select")
				else
					hint("Cashier Cage", "No chips to cash out.", 3)
				end
			elseif idx == 8 then
				local cur = State.load().chips
				if cur > 0 then
					State.add_chips(-cur, 0)
					credit_funds(cur, false)
					Talk.speak(teller, "Casino Cashier", "hotel_luxury", "buy",
						"Cashed out your entire " .. State.fmt_money(cur) .. " stack to BuckMe. Congratulations!", 4200)
					play_snd("select")
				else
					hint("Cashier Cage", "Your chip balance is $0.", 3)
				end
			elseif idx == 9 then
				local s2 = State.load()
				hint("Vice City Casino VIP Ledger",
					"Tier: " .. string.upper(s2.vip_tier) ..
					"  |  Chips: " .. State.fmt_money(s2.chips) ..
					"  |  Progressive Jackpot: " .. State.fmt_money(s2.jackpot_pool), 6)
			elseif idx == 10 then
				pcall(vise.events.emit, "vicefix:casino_heist_trigger", { target = "cage" })
			end
		end,
		on_cancel = function()
			G.ui_release("casino_menu")
			play_snd("back")
		end,
	})
	if okm then play_snd("select") else G.ui_release("casino_menu") end
end

-- ============================================================================
-- Luxury Casino Bar Menu (Real GTA VI Drinking Animation + Drunkness!)
-- ============================================================================
local function open_bar_menu(bartender_key: string)
	if G.is_other_ui_active("casino_menu") or active_session ~= nil then return end
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	if not G.ui_acquire("casino_menu", "list") then return end
	clear_near_prompt()

	local labels: { any } = {}
	for _, d in ipairs(Cat.BAR.drinks) do
		table.insert(labels, d.name .. "  (" .. State.fmt_money(d.price) .. ")")
	end

	local bartender = staff_handles[bartender_key]
	local okm = GameUI.menu(labels, {
		highlight = 1,
		stay_open = false,
		on_select = function(idx: number)
			G.ui_release("casino_menu")
			local dr = Cat.BAR.drinks[idx]
			if dr == nil then return end
			if charge_funds(dr.price) then
				local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
				if exists(ped) then
					ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->",
						ped, SCEN_DRINK_BOTTLE, 4200, true, 0, -1.0, false)
					ncall("PED::_ADD_PED_DRUNKNESS", "h,f32->", ped, dr.drunk_add)
					G.start_bar_refill(dr.heal, true, 1.35)
				end
				Talk.speak(bartender, "Casino Bartender", "hotel_luxury", "buy",
					"One " .. dr.name .. ", chilled to perfection. " .. dr.desc, 4200)
				play_snd("select")
			else
				Talk.speak(bartender, "Casino Bartender", "hotel_luxury", "greet",
					"Tab's " .. State.fmt_money(dr.price) .. " — grab cash from the ATM or Cashier Cage.", 3500)
				play_snd("back")
			end
		end,
		on_cancel = function()
			G.ui_release("casino_menu")
			play_snd("back")
		end,
	})
	if okm then play_snd("select") else G.ui_release("casino_menu") end
end

-- ============================================================================
-- Casino ATM Menu (Balance, Quick Chip Top-Up, OR ATM Robbery!)
-- ============================================================================
local function open_atm_menu(atm_id: string)
	if G.is_other_ui_active("casino_menu") or active_session ~= nil then return end
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	if not G.ui_acquire("casino_menu", "list") then return end
	clear_near_prompt()

	local bm = get_balance(BUCKME)
	local wl = get_balance(WALLET)
	local ch = State.load().chips
	local labels: { any } = {
		"Account Summary  (BuckMe: " .. State.fmt_money(bm) .. " | Wallet: " .. State.fmt_money(wl) .. ")",
		"Withdraw $5,000 BuckMe -> Casino Chips",
		"Withdraw $50,000 BuckMe -> Casino Chips",
		"Withdraw $500,000 BuckMe -> Casino Chips",
		"Deposit All Chips (" .. State.fmt_money(ch) .. ") -> BuckMe",
		"Pry & Breach ATM Cash Cassette",
	}

	local okm = GameUI.menu(labels, {
		highlight = 1,
		stay_open = false,
		on_select = function(idx: number)
			G.ui_release("casino_menu")
			if idx == 1 then
				hint("Bank of Liberty ATM", "BuckMe: " .. State.fmt_money(bm) .. "  |  Wallet: " .. State.fmt_money(wl) .. "  |  Chips: " .. State.fmt_money(ch), 6)
			elseif idx == 2 or idx == 3 or idx == 4 then
				local amt = if idx == 2 then 5000 elseif idx == 3 then 50000 else 500000
				if charge_funds(amt) then
					State.add_chips(amt, 0)
					hint("Bank of Liberty ATM", "Loaded " .. State.fmt_money(amt) .. " onto your Vice City Casino Chip Card.", 4)
					play_snd("select")
				else
					hint("Bank of Liberty ATM", "Insufficient funds for " .. State.fmt_money(amt) .. " transfer.", 4)
					play_snd("back")
				end
			elseif idx == 5 then
				local cur = State.load().chips
				if cur > 0 then
					State.add_chips(-cur, 0)
					credit_funds(cur, false)
					hint("Bank of Liberty ATM", "Deposited " .. State.fmt_money(cur) .. " into BuckMe.", 4)
					play_snd("select")
				end
			elseif idx == 6 then
				pcall(vise.events.emit, "vicefix:casino_heist_trigger", { target = "atm", atm_id = atm_id })
			end
		end,
		on_cancel = function()
			G.ui_release("casino_menu")
			play_snd("back")
		end,
	})
	if okm then play_snd("select") else G.ui_release("casino_menu") end
end

-- ============================================================================
-- C++ Casino Events: Live NPC Reactions & Session Settlement!
-- ============================================================================
vise.events.on("vicefix:casino_npc_event", function(ev: any)
	if type(ev) ~= "table" then return end
	local seat_id = if type(ev.seat_id) == "string" then ev.seat_id else ""
	local line = if type(ev.line) == "string" then ev.line else ""
	local mood = if type(ev.mood) == "string" then ev.mood else "greet"
	if line == "" then return end

	local ped = rival_handles[seat_id]
	local speaker = "High Roller"
	local od = Cat.get_opponent(seat_id)
	if od ~= nil then speaker = od.name end
	if ped == nil and active_session ~= nil and active_session.table_rt ~= nil then
		ped = active_session.table_rt.dealer_ped
	end
	if ped ~= nil and exists(ped) then
		local lid = if mood == "cheer" then "buy" elseif mood == "bluff" then "test" else "greet"
		Talk.speak(ped, speaker, "hotel_luxury", lid, line, 3600)
		if mood == "cheer" then
			ncall("PED::_PED_APPLY_SPEECH_GESTURES", "h,u32->", ped, vise.joaat("GENERIC_YES"))
		end
	end
end)

vise.events.on("vicefix:casino_result", function(res: any)
	if type(res) ~= "table" then return end
	if res.game == "heist" then return end -- handled by leonida_casino_heist.luau

	local delta = if type(res.chip_delta) == "number" then math.floor(res.chip_delta) else 0
	local abs_wager = math.max(math.abs(delta), 100)
	if delta ~= 0 then
		State.add_chips(delta, abs_wager)
	end
	if type(res.jackpot_pool) == "number" and res.jackpot_pool >= 1250000 then
		local st = State.load()
		st.jackpot_pool = math.floor(res.jackpot_pool)
		State.save()
	end
	if res.hit_jackpot == true then
		pcall(vise.events.emit, "vicefix:casino_milestone", { id = 109 })
		hint("VICE PROGRESSIVE JACKPOT!", "You hit Triple 777 at Vice City Casino! Cash out at the Cashier Cage!", 7)
	elseif res.poker_billionaire_win == true then
		State.record_poker_win()
		pcall(vise.events.emit, "vicefix:casino_milestone", { id = 109 })
		hint("SOVEREIGN HIGH ROLLER", "You walked away from the Billionaires' Poker Table up " .. State.fmt_money(delta) .. "!", 7)
	elseif res.pool_won == true then
		State.record_pool_win()
	end

	end_table_session()
end)

vise.events.on("vicefix:casino_alarm_state", function(p: any)
	if type(p) ~= "table" then return end
	alarm_hot = (p.active == true)
	if alarm_hot then
		if active_session ~= nil then
			pcall(vise.events.emit, "vicefix:casino_close", {})
			end_table_session()
		end
		-- Living crowd panics & ducks when the Casino Alarm wails!
		for _, cp in ipairs(crowd_handles) do
			if exists(cp) then
				NpcDirector.set_flee_from_player(cp)
			end
		end
	end
end)

-- ============================================================================
-- Streaming In & Out of Physical Props, Valet Cars, Staff, Billionaires & Crowd
-- ============================================================================
local function enqueue_npc(item: NpcQueueItem)
	table.insert(npc_queue, item)
end

local function tick_npc_queue(dt: number)
	if not casino_streamed then return end
	if npc_queue_cursor > #npc_queue then
		if not npc_done_logged and npc_cast:pending_count() == 0 and #npc_queue > 0 then
			npc_done_logged = true
			vise.log("[ViceCityCasino] Living cast ready: " .. tostring(npc_active_count) .. " / " .. tostring(#npc_queue) .. " NPCs active.")
		end
		return
	end
	npc_spawn_cd -= dt
	if npc_spawn_cd > 0.0 or npc_cast:pending_count() >= 3 then return end

	local item = npc_queue[npc_queue_cursor]
	npc_queue_cursor += 1
	npc_spawn_cd = 0.14
	-- IMPORTANT: `snap_ground = false` + exact verified floor `z + 0.05` prevents GTA VI from
	-- snapping covered-arcade & upper-promenade NPCs up onto the casino roof!
	npc_cast:spawn_async({
		model = item.model, x = item.x, y = item.y, z = item.z + 0.05, heading = item.h,
		snap_ground = false, invincible = item.invincible, block_non_temp_events = item.block_events,
		mission_entity = true, behavior = "none", tag = item.tag,
	}, function(ped)
		if ped ~= nil and exists(ped) then
			npc_active_count += 1
			ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, item.x, item.y, item.z + 1.0, false, false, false, 0)
			ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, item.h)
			Talk.setup_living_npc(ped, item.scen, item.h)
			item.on_ready(ped)
		end
	end)
end

local function spawn_casino_staff_and_crowd()
	if npcs_requested then return end
	npcs_requested = true
	table.clear(npc_queue)
	npc_queue_cursor = 1
	npc_spawn_cd = 0.0
	npc_active_count = 0
	local PEDS = Cat.MODELS.peds
	local H_W = Cat.ANCHOR.H_WEST

	local function add_staff(key: string, model: string, x: number, y: number, z: number, h: number, scen: number,
	                         focus_name: string?, focus_role: string?, focus_actions: (() -> { Focus.FocusAction })?)
		enqueue_npc({
			model = model, x = x, y = y, z = z, h = h, scen = scen,
			tag = "casino_staff_" .. key, invincible = true, block_events = true,
			on_ready = function(ped: string)
				staff_handles[key] = ped
				if focus_name ~= nil and focus_actions ~= nil then
					Focus.register({
						id = "casino_focus_" .. key,
						entity = ped,
						name = focus_name,
						role = focus_role or I18n.t("casino_name"),
						max_dist = 4.2,
						is_animal = false,
						actions = focus_actions,
					})
				end
			end,
		})
	end

	-- Hostess Camila & Valet Mateo at West Welcome Porte-Cochere
	add_staff("hostess", PEDS.hostess_f, -149.4, 3111.5, 2.94, H_W, SCEN_TABLET,
		"Camila", "Vice City Casino Hostess", function()
			return {
				{
					label = "Casino Floor Guide",
					on_press = function()
						local st = State.load()
						Talk.speak(staff_handles["hostess"], "Camila", "hotel_luxury", "greet",
							"Welcome to Vice City Casino! Slots, Blackjack, Roulette, Craps, Baccarat, Poker & 8-Ball Pool line the covered colonnade. Take the stairs up for the VIP Bar and the Sovereign Billionaires' Poker Salon! Jackpot sits at " .. State.fmt_money(st.jackpot_pool) .. ".", 6800)
					end,
				},
				{
					label = "VIP Tier & Chips",
					on_press = function()
						local st = State.load()
						Talk.speak(staff_handles["hostess"], "Camila", "hotel_luxury", "buy",
							"You're registered as " .. string.upper(st.vip_tier) .. " status with " .. State.fmt_money(st.chips) .. " in chips. The Cashier Cage is just south of the doors.", 4800)
					end,
				},
			}
		end)

	add_staff("valet", PEDS.valet_m, -155.8, 3112.2, 2.94, H_W, SCEN_ARMS_CROSSED,
		"Mateo", "Casino Valet", function()
			return {
				{
					label = "Valet Wash & Repair Nearest Car ($150)",
					on_press = function()
						local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
						local lv = if exists(ped) then ncall("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, true) else nil
						if exists(lv) and charge_funds(150) then
							ncall("VEHICLE::SET_VEHICLE_FIXED", "h->", lv)
							ncall("VEHICLE::SET_VEHICLE_DIRT_LEVEL", "h,f32->", lv, 0.0)
							Talk.speak(staff_handles["valet"], "Mateo", "hotel_luxury", "buy",
								"Good as showroom new. Enjoy the tables tonight!", 3600)
							play_snd("select")
						else
							Talk.speak(staff_handles["valet"], "Mateo", "hotel_luxury", "greet",
								"Pull your ride up to the porte-cochere anytime — $150 for full wax and mechanical detail.", 4000)
						end
					end,
				},
			}
		end)

	-- Cashier Cage Formal Tellers (2 staff behind counter!)
	local cfx, cfy = -math.sin(CAGE.h), math.cos(CAGE.h)
	local crx, cry = math.cos(CAGE.h), math.sin(CAGE.h)
	add_staff("cashier_1", PEDS.teller_f, CAGE.x - cfx * 0.85 - crx * 0.5, CAGE.y - cfy * 0.85 - cry * 0.5, CAGE.z, CAGE.h, SCEN_COUNTER,
		"Elena", "Cashier Cage", function()
			return {
				{ label = I18n.t("casino_cashier"), on_press = function() open_cashier_menu() end },
				{ label = "Rob Cashier Cage", on_press = function() pcall(vise.events.emit, "vicefix:casino_heist_trigger", { target = "cage" }) end },
			}
		end)
	add_staff("cashier_2", PEDS.teller_m, CAGE.x - cfx * 0.85 + crx * 0.8, CAGE.y - cfy * 0.85 + cry * 0.8, CAGE.z, CAGE.h, SCEN_COUNTER)

	-- Upper Built-In Bar & Lower Terrace Bar Formal Bartenders!
	local ufx, ufy = -math.sin(BAR_UPPER.h), math.cos(BAR_UPPER.h)
	add_staff("bar_upper", PEDS.bartender_f, BAR_UPPER.x - ufx * 0.65, BAR_UPPER.y - ufy * 0.65, BAR_UPPER.z, BAR_UPPER.h, SCEN_COUNTER,
		"Sofia", "VIP Lounge Bartender", function()
			return {
				{ label = I18n.t("casino_bar"), on_press = function() open_bar_menu("bar_upper") end },
			}
		end)
	local lfx, lfy = -math.sin(BAR_LOWER_H), math.cos(BAR_LOWER_H)
	add_staff("bar_lower", PEDS.bartender_m, BAR_LOWER_X - lfx * 0.80, BAR_LOWER_Y - lfy * 0.80, BAR_LOWER_Z, BAR_LOWER_H, SCEN_COUNTER,
		"Marco", "Casino Bar", function()
			return {
				{ label = I18n.t("casino_bar"), on_press = function() open_bar_menu("bar_lower") end },
			}
		end)

	-- Dealers & Seated Billionaires / High-Rollers / Pool Sharks at Every Gaming Table (queued smoothly!)
	for _, tr in ipairs(TABLES_RT) do
		local td = tr.def
		if td.dealer_model ~= nil then
			local cap_tr = tr
			enqueue_npc({
				model = td.dealer_model, x = tr.dealer_x, y = tr.dealer_y, z = tr.z, h = tr.dealer_h,
				scen = SCEN_COUNTER, tag = "casino_dealer_" .. td.id, invincible = true, block_events = true,
				on_ready = function(ped: string)
					cap_tr.dealer_ped = ped
				end,
			})
		end

		if td.opponents ~= nil then
			local n_opp = #td.opponents
			for i, oid in ipairs(td.opponents) do
				if rival_handles[oid] == nil then
					local od = Cat.get_opponent(oid)
					if od ~= nil then
						-- Position Poker/Billionaire rivals cleanly along the far/flank arc facing YOU across the felt
						-- (zero backs blocking the table camera and zero overlap with player-side chairs!)
						local base_arc = if td.game == "poker" then (tr.h + math.pi) else tr.h
						local spread = if td.game == "poker" then 0.54 else 0.72
						local ang = base_arc + ((i - (n_opp + 1) * 0.5) * spread)
						local rad = if td.game == "pool" then 2.10 else 1.85
						local ox = tr.x + (-math.sin(ang)) * rad
						local oy = tr.y + (math.cos(ang)) * rad
						local oh = (ang + math.pi) % (math.pi * 2.0)
						rival_handles[oid] = NO_ENTITY
						local cap_oid, cap_tr = oid, tr
						enqueue_npc({
							model = od.ped_model, x = ox, y = oy, z = tr.z, h = oh,
							scen = if td.tier == "billionaire" then SCEN_ARMS_CROSSED else SCEN_CHEER,
							tag = "casino_rival_" .. oid, invincible = true, block_events = true,
							on_ready = function(ped: string)
								rival_handles[cap_oid] = ped
								cap_tr.rival_peds[cap_oid] = ped
							end,
						})
					end
				end
			end
		end
	end

	-- Living Ambient Casino Crowd (betting, cheering, watching slots & enjoying the bars!)
	local CROWD_SPOTS = {
		{ u = -33.0, v = 4.2,  z = 2.92, dh = math.pi, model = PEDS.nightlife_f,  scen = SCEN_CHEER },
		{ u = -28.5, v = 4.2,  z = 2.92, dh = math.pi, model = PEDS.club_eleg_m,  scen = SCEN_ARMS_CROSSED },
		{ u = -21.8, v = 4.2,  z = 2.92, dh = math.pi, model = PEDS.socialite_f,  scen = SCEN_CHEER },
		{ u = -10.5, v = 7.2,  z = 2.92, dh = math.pi, model = PEDS.art_tycoon_m, scen = SCEN_CHEER },
		{ u = 2.5,   v = 7.2,  z = 2.92, dh = math.pi, model = PEDS.whale_old_f,  scen = SCEN_CHEER },
		{ u = 10.2,  v = 7.2,  z = 2.92, dh = math.pi, model = PEDS.club_eleg_f,  scen = SCEN_CHEER },
		{ u = 17.5,  v = 7.2,  z = 2.92, dh = math.pi, model = PEDS.nightlife_m,  scen = SCEN_ARMS_CROSSED },
		{ u = 35.5,  v = 7.2,  z = 2.92, dh = 3.0,     model = PEDS.socialite_f,  scen = SCEN_CHEER },
		{ u = -34.0, v = 6.9,  z = 8.17, dh = math.pi, model = PEDS.art_tycoon_f, scen = SCEN_ARMS_CROSSED },
		{ u = -21.0, v = 6.9,  z = 8.17, dh = math.pi, model = PEDS.whale_old_m,  scen = SCEN_CHEER },
	}
	for ci, cs in ipairs(CROWD_SPOTS) do
		local cx, cy, cz, ch = Cat.local_to_world(cs.u, cs.v, cs.z, Cat.ANCHOR.H_SOUTH + cs.dh)
		enqueue_npc({
			model = cs.model, x = cx, y = cy, z = cz, h = ch,
			scen = cs.scen, tag = "casino_crowd_" .. tostring(ci), invincible = false, block_events = false,
			on_ready = function(ped: string)
				table.insert(crowd_handles, ped)
			end,
		})
	end
end

local function tick_prop_and_veh_streaming(dt: number)
	-- Poll pending async prop creations
	for i = #pending_props, 1, -1 do
		local job = pending_props[i]
		job.age += dt
		local ok, st, handle = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", job.req_id)
		if ok and st == 2 and exists(handle) then
			local os = handle :: string
			ncall("VISE::_CREATE_RELEASE", "u32->b", job.req_id)
			ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", job.spec.model)
			if casino_streamed then
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", os, job.spec.h)
				if job.spec.ground_snap then
					ncall("OBJECT::PLACE_OBJECT_ON_GROUND_PROPERLY", "h,b,b->b", os, false, false)
				end
				ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", os, true)
				ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", os, true)
				table.insert(spawned_props, os)
			else
				ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", os)
			end
			table.remove(pending_props, i)
		elseif (ok and (st == 0 or st == 3)) or job.age > 6.0 then
			ncall("VISE::_CREATE_RELEASE", "u32->b", job.req_id)
			ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", job.spec.model)
			table.remove(pending_props, i)
		end
	end

	-- Non-blocking parallel blueprint streamer (ZERO head-of-line blocking! Timeout 3.5s per model!)
	if casino_streamed and #pending_props < 12 then
		local remaining = 0
		local spawned_this_tick = 0
		for idx, sp in ipairs(PROP_BLUEPRINT) do
			if not prop_spawned_idx[idx] then
				remaining += 1
				if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", sp.model) == true then
					if #pending_props < 12 and spawned_this_tick < 8 then
						local pz = if sp.ground_snap then local_ground_z(sp.x, sp.y, sp.z) else sp.z
						local req = ncall("VISE::_CREATE_OBJECT_TRACKED", "u64,v3,b->u32", sp.model, sp.x, sp.y, pz, false)
						prop_spawned_idx[idx] = true
						if type(req) == "number" and req > 0 then
							table.insert(pending_props, { req_id = req, spec = sp, age = 0.0 })
							spawned_this_tick += 1
						end
					end
				else
					local age = (prop_req_age[idx] or 0.0) + dt
					prop_req_age[idx] = age
					if age <= 0.1 then
						ncall("STREAMING::REQUEST_MODEL", "u64->", sp.model)
					elseif age > 3.5 then
						prop_spawned_idx[idx] = true -- skip unloadable model without stalling floor!
					end
				end
			end
		end
		if remaining == 0 and #pending_props == 0 and not prop_done_logged then
			prop_done_logged = true
			vise.log("[ViceCityCasino] Luxury floor ready: " .. tostring(#spawned_props) .. " / " .. tostring(#PROP_BLUEPRINT) .. " props active.")
		end
	end

	-- Stream 3 luxury Valet vehicles along the Porte-Cochere!
	if casino_streamed and not vehs_requested then
		local ready = true
		for _, vc in ipairs(VALET_CARS) do
			if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", vc.model) ~= true then
				ncall("STREAMING::REQUEST_MODEL", "u64->", vc.model)
				ready = false
			end
		end
		if ready then
			vehs_requested = true
			local existing_vehs = World.get_all_vehicles()
			for _, vc in ipairs(VALET_CARS) do
				local blocked = false
				for _, ev in ipairs(existing_vehs) do
					if exists(ev) then
						local ex, ey = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ev, true)
						if ex and ey and dist2d(ex, ey, vc.x, vc.y) < 5.5 then
							blocked = true
							break
						end
					end
				end
				if not blocked then
					local req = ncall("VISE::_CREATE_VEHICLE_TRACKED", "u64,v3,f32->u32", vc.model, vc.x, vc.y, vc.z, vc.h)
					if type(req) == "number" and req > 0 then
						table.insert(pending_vehs, { req_id = req, model = vc.model, x = vc.x, y = vc.y, z = vc.z, h = vc.h, age = 0.0 })
					end
				end
			end
		end
	end

	for i = #pending_vehs, 1, -1 do
		local vj = pending_vehs[i]
		vj.age += dt
		local ok, st, vh = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", vj.req_id)
		if ok and st == 2 and exists(vh) then
			local vs = vh :: string
			ncall("VISE::_CREATE_RELEASE", "u32->b", vj.req_id)
			ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", vj.model)
			if casino_streamed then
				ncall("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", vs, false, 0, false)
				ncall("VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", vs, 2)
				ncall("VEHICLE::SET_VEHICLE_DIRT_LEVEL", "h,f32->", vs, 0.0)
				ncall("VEHICLE::SET_VEHICLE_LIGHTS", "h,i32->", vs, 2)
				table.insert(spawned_vehs, vs)
			else
				ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", vs)
			end
			table.remove(pending_vehs, i)
		elseif (ok and (st == 0 or st == 3)) or vj.age > 6.0 then
			ncall("VISE::_CREATE_RELEASE", "u32->b", vj.req_id)
			ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", vj.model)
			table.remove(pending_vehs, i)
		end
	end
end

local function despawn_casino_world()
	casino_streamed = false
	table.clear(prop_spawned_idx)
	table.clear(prop_req_age)
	prop_done_logged = false
	vehs_requested = false
	npcs_requested = false
	clear_near_prompt()
	end_table_session()

	for _, j in ipairs(pending_props) do
		ncall("VISE::_CREATE_RELEASE", "u32->b", j.req_id)
		ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.spec.model)
	end
	table.clear(pending_props)
	for _, h in ipairs(spawned_props) do
		if exists(h) then ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", h) end
	end
	table.clear(spawned_props)

	for _, vj in ipairs(pending_vehs) do
		ncall("VISE::_CREATE_RELEASE", "u32->b", vj.req_id)
		ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", vj.model)
	end
	table.clear(pending_vehs)
	for _, vh in ipairs(spawned_vehs) do
		if exists(vh) then ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", vh) end
	end
	table.clear(spawned_vehs)

	for k in pairs(staff_handles) do Focus.unregister("casino_focus_" .. k) end
	table.clear(npc_queue)
	npc_queue_cursor = 1
	npc_active_count = 0
	npc_done_logged = false
	table.clear(staff_handles)
	table.clear(rival_handles)
	table.clear(crowd_handles)
	for _, tr in ipairs(TABLES_RT) do
		tr.dealer_ped = nil
		table.clear(tr.rival_peds)
	end
	pcall(function() npc_cast:cleanup() end)
end

-- ============================================================================
-- Tight <= 2.2m Native Contextual Proximity Scanner (ZERO Overlapping Prompts!)
-- ============================================================================
local function prompt_label_for_table(td: Cat.TableDef): string
	if td.game == "poker" then
		if td.tier == "billionaire" then return "Billionaires' Texas Hold'em ($500K/$1M)" end
		return I18n.t("casino_play_poker")
	elseif td.game == "blackjack" then return I18n.t("casino_play_bj")
	elseif td.game == "roulette" then return I18n.t("casino_play_roulette")
	elseif td.game == "slots" then return I18n.t("casino_play_slots")
	elseif td.game == "craps" then return I18n.t("casino_play_craps")
	elseif td.game == "baccarat" then return I18n.t("casino_play_baccarat")
	elseif td.game == "pool" then return I18n.t("casino_play_pool")
	end
	return td.label
end

local function update_proximity_prompt(px: number, py: number, pz: number)
	if active_session ~= nil or is_list_open() or G.is_other_ui_active("casino_menu") then
		clear_near_prompt()
		return
	end

	local best_key = ""
	local best_text = ""
	local best_d = 2.35
	local best_x, best_y, best_z = 0.0, 0.0, 0.0
	local best_fn: (() -> ())? = nil

	-- 1. Check all 21 playable gaming tables, slot machines & 8-ball pool table!
	for _, tr in ipairs(TABLES_RT) do
		local max_r = if tr.def.game == "slots" then 1.85 elseif tr.def.game == "pool" then 2.35 else 2.25
		local d = dist3d(px, py, pz, tr.x, tr.y, tr.z)
		if d < max_r and d < best_d and math.abs(pz - tr.z) < 1.8 then
			best_d = d
			best_key = "tbl_" .. tr.def.id
			best_text = prompt_label_for_table(tr.def)
			best_x, best_y, best_z = tr.x, tr.y, tr.z + 1.05
			local captured = tr
			best_fn = function() open_table_game(captured) end
		end
	end

	-- 2. Cashier Cage
	local dc = dist3d(px, py, pz, CAGE.x, CAGE.y, CAGE.z)
	if dc < 2.35 and dc < best_d and math.abs(pz - CAGE.z) < 1.8 then
		best_d = dc
		best_key = "casino_cage"
		best_text = I18n.t("casino_cashier")
		best_x, best_y, best_z = CAGE.x, CAGE.y, CAGE.z + 1.15
		best_fn = open_cashier_menu
	end

	-- 3. Upper Built-In Luxury Bar & Lower Terrace Cocktail Bar
	local dbu = dist3d(px, py, pz, BAR_UPPER.x, BAR_UPPER.y, BAR_UPPER.z)
	if dbu < 2.35 and dbu < best_d and math.abs(pz - BAR_UPPER.z) < 1.8 then
		best_d = dbu
		best_key = "casino_bar_upper"
		best_text = I18n.t("casino_bar")
		best_x, best_y, best_z = BAR_UPPER.x, BAR_UPPER.y, BAR_UPPER.z + 1.15
		best_fn = function() open_bar_menu("bar_upper") end
	end
	local dbl = dist3d(px, py, pz, BAR_LOWER_X, BAR_LOWER_Y, BAR_LOWER_Z)
	if dbl < 2.25 and dbl < best_d and math.abs(pz - BAR_LOWER_Z) < 1.8 then
		best_d = dbl
		best_key = "casino_bar_lower"
		best_text = I18n.t("casino_bar")
		best_x, best_y, best_z = BAR_LOWER_X, BAR_LOWER_Y, BAR_LOWER_Z + 1.15
		best_fn = function() open_bar_menu("bar_lower") end
	end

	-- 4. 2 Casino ATMs
	for _, atm in ipairs(Cat.SECURITY.atms) do
		local da = dist3d(px, py, pz, atm.x, atm.y, atm.z)
		if da < 2.0 and da < best_d and math.abs(pz - atm.z) < 1.8 then
			best_d = da
			best_key = "casino_" .. atm.id
			best_text = I18n.t("casino_atm")
			best_x, best_y, best_z = atm.x, atm.y, atm.z + 1.25
			local aid = atm.id
			best_fn = function() open_atm_menu(aid) end
		end
	end

	if best_fn ~= nil then
		if near_prompt_key ~= best_key or (near_prompt ~= nil and not near_prompt:exists()) then
			clear_near_prompt()
			if ok_gui and type(GameUI) == "table" and type(GameUI.prompt) == "function" then
				local okp, ph = pcall(GameUI.prompt, {
					text = best_text,
					at = { x = best_x, y = best_y, z = best_z },
					on_press = best_fn,
				})
				if okp and ph ~= nil then
					near_prompt = ph
					near_prompt_key = best_key
				end
			end
		end
	else
		clear_near_prompt()
	end
end

-- ============================================================================
-- Main Tick Loop
-- ============================================================================
local boot_s = 0.0
local prompt_t = 0.0

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	if not vise.native.available() then return end
	boot_s += step

	State.tick_clock(step)
	I18n.refresh(step)
	if ok_gui and type(GameUI) == "table" and type(GameUI.update) == "function" then
		pcall(GameUI.update)
	end
	G.tick_bar_refill(step)
	npc_cast:tick(step)
	Talk.tick(step)

	-- Register stock-aligned Vice City Casino map blip
	if boot_s > 4.0 and casino_blip == nil then
		casino_blip = Icons.add_blip("casino", Cat.ANCHOR.BLIP_X, Cat.ANCHOR.BLIP_Y, Cat.ANCHOR.BLIP_Z, I18n.t("casino_name"))
	end

	-- Keep UI lock heartbeat alive while a Casino table game is open!
	if active_session ~= nil then
		G.ui_heartbeat("casino_game")
		return
	end

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	if not (px and py and pz) then return end

	local d_center = dist2d(px, py, Cat.ANCHOR.ox, Cat.ANCHOR.oy)
	if d_center <= Cat.ANCHOR.STREAM_RADIUS then
		if not casino_streamed then
			casino_streamed = true
			table.clear(prop_spawned_idx)
			table.clear(prop_req_age)
			prop_done_logged = false
			vehs_requested = false
			spawn_casino_staff_and_crowd()
		end
		tick_prop_and_veh_streaming(step)
		tick_npc_queue(step)

		prompt_t -= step
		if prompt_t <= 0.0 then
			prompt_t = 0.14
			local in_veh = ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) == true
			if not in_veh then
				update_proximity_prompt(px, py, pz)
			else
				clear_near_prompt()
			end
		end
	elseif d_center > Cat.ANCHOR.DESPAWN_RADIUS and casino_streamed then
		despawn_casino_world()
	end

	Focus.tick(step, G.is_other_ui_active("casino_menu"))
end)

vise.on_unload(function(reason: string)
	if reason == "shutdown" then return end
	pcall(despawn_casino_world)
	if casino_blip ~= nil then Icons.remove_blip(casino_blip); casino_blip = nil end
	G.ui_release("casino_game")
	G.ui_release("casino_menu")
end)

vise.log("leonida_casino: loaded (Vice City Casino — 21 Playable Games, Sovereign Billionaires' Poker, Luxury Bar & Cashier Cage)")
