--!strict
-- Leonida Physical Walk-In Hotels & Motels v5.0 (`scripts/leonida_hotels.luau`)
--
-- 100% Native GTA VI Architecture — ZERO Custom Popup Menus, ZERO Teleports!
--   * R1 (Single In-Game Focus UI): Focusing on any hotel/motel receptionist (`LT`/`RMB`) shows strictly
--     `Check In / Rooms` (primary -> opens GTA VI's REAL native `ListMenu` directly in-world!) and
--     `Talk to <Name>` (plays deep multi-beat rotating stories from `leonida_dialogue.luau`).
--   * R8 (Contextual World NPCs & Environments): Y Hotel concierge stands INSIDE the real walk-in
--     Ocean Beach marble lobby `(1959.50, 1588.50, 4.60)`, adopting any existing ambient concierge ped
--     already staffing the desk! Roadside motels build grounded reception counter kiosks (`counter_kiosk`).
--   * R12 & R14 (Physical Walk-In Rooms + Paid Duration Clock + Bed + Buyable Room Food):
--     Renting unlocks the REAL physical room door via `VISE::_DOOR_FIND_NEAREST` +
--     `OBJECT::_REQUEST_SET_DOOR_FLAGS(id, true, 1, 0, 0)` + `OBJECT::_SET_DOOR_OPEN_RATIO`
--     (and enables all floors on Y Hotel's real lobby elevators to Floor 7 Suite 701!).
--     Paid stays tick down accurately in real in-game hours (24h/day, advancing across sleep).
--     Every rented room provides a working Bed (`leonida_sleep`) AND a physical in-room Minibar / Food
--     menu (`ListMenu` -> Espresso, Sandwich, Craft Beer, Prime Steak, Champagne + real eat/drink anims!).
--   * R13 (Post-Check-In Reveal Cinematic): Smoothly reveals the unlocked physical door or lobby elevator
--     without teleporting, leaving the player physically walking right into their suite!

local UI = require("ui_kit")
local NpcDirector = require("npc_director")
local Catalog = require("leonida_catalog")
local Icons = require("leonida_icons")
local Talk = require("leonida_npc_talk")
local Dialogue = require("leonida_dialogue")
local Focus = require("leonida_npc_focus")
local Cinematics = require("leonida_cinematics")
local G = require("leonida_ui")
local I18n = require("leonida_i18n")
local Cleanup = require("leonida_cleanup")

local ok_gui, GameUI = pcall(function()
	return require("game_ui")
end)

local WALLET = 0x96F2DE61
local BUCKME = 0x545AA73A
local NO_ENTITY = string.rep("\0", 16)

-- Verified GTA VI 1.0.2.1 food & drink scenario hashes
local SCEN_EAT_SANDWICH = 0xA399EA23
local SCEN_DRINK_BOTTLE = 0x68AA60CB
local SCEN_DRINK_COFFEE = 0x03440D83
local PROP_MINIBAR      = "0x1867364B73ECF974" -- vise-validate: model-hash (prop_am_bar_fridge_01a)
local PROP_COOLER       = "0x8D2BC7351CB3FB15" -- vise-validate: model-hash (prop_am_champagne_cooler_01a)
local DOOR_FLAGS_PERMANENTLY_LOCKED = 0x01000001

export type RoomUnit = {
	unit_id: string,
	label: string,
	door: { x: number, y: number, z: number },
	room: { x: number, y: number, z: number, h: number },
	minibar: { x: number, y: number, z: number, h: number },
}

export type HotelDef = {
	id: string,
	name: string,
	area: string,
	tier: string, -- "motel" | "mid" | "luxury"
	rate: number,
	npc_name: string,
	npc_scenario: number?,
	voice_pack: string,
	npc_model: string,
	prop_kit: string, -- "indoor_only" | "counter_kiosk"
	adopt_existing: boolean,
	room_label: string,
	desk: { x: number, y: number, z: number, h: number },
	door: { x: number, y: number, z: number },          -- primary physical lockable room door coords
	room: { x: number, y: number, z: number, h: number }, -- primary physical walk-in room center
	minibar: { x: number, y: number, z: number, h: number },
	units: { RoomUnit }?,                               -- 100% RPF-verified walk-in MLO rooms (18 total rooms across 7 hotels!)
	elevators: { { x: number, y: number, z: number } }?,
	greeting: string,
	amenities: string,
}

-- Verified GTA VI 1.0.2.1 Starlet Motel (`lo_int1_01`) boarded-window IPL 64-bit `name64` hashes
-- (`STREAMING::REMOVE_IPL_HASH` at `+0x04469D61` loads `mov rcx, qword ptr [rax]` -> `u64`!)
local STARLET_BOARD_IPLS: { string } = {
	"0xE75F06E18B4E2116", -- vise-validate: model-hash (lo_int1_01_lo_int1_01_boarded_windows)
	"0x2B7870D1CF1FE97B", -- vise-validate: model-hash (lo_int1_01_lo_int1_01_boarded_windows_lod)
	"0x0860F5C8E82552C7", -- vise-validate: model-hash (lo_int1_01_lo_int1_01_boarded_windows_slod)
	"0x39C9E1AF453DEE3C", -- vise-validate: model-hash (lo_int1_01_lo_int1_01_boarded_windows_instances_0)
}
local STARLET_BOARD_HIDES: { { x: number, y: number, z: number, r: number, model: string } } = {
	{ x = -5343.55, y = 3449.12, z = 65.77, r = 4.0, model = "0x2BC3482E20BFE3FF" }, -- vise-validate: model-hash
	{ x = -5342.31, y = 3447.02, z = 65.80, r = 4.0, model = "0xFB8822DB8E06A6E0" }, -- vise-validate: model-hash
	{ x = -5340.63, y = 3443.44, z = 65.80, r = 4.0, model = "0xD111F8DD6681E212" }, -- vise-validate: model-hash
	{ x = -5341.29, y = 3444.76, z = 65.81, r = 4.0, model = "0x275C43E801412F21" }, -- vise-validate: model-hash
	{ x = -5355.61, y = 3498.61, z = 65.98, r = 4.0, model = "0x99D2AE3F5C3FAC90" }, -- vise-validate: model-hash
	{ x = -5346.64, y = 3477.94, z = 66.88, r = 45.0, model = "0xEC41315156663867" }, -- vise-validate: model-hash (lo_int1_01_boarded_windows)
	{ x = -5331.50, y = 3505.67, z = 66.89, r = 4.0, model = "0xD0FBAC03FC553FB6" }, -- vise-validate: model-hash
	{ x = -5365.59, y = 3491.89, z = 66.67, r = 4.0, model = "0x3CFD2FE78C8C8370" }, -- vise-validate: model-hash
	{ x = -5342.26, y = 3449.89, z = 66.92, r = 4.0, model = "0x41F862DD38F292B4" }, -- vise-validate: model-hash
	{ x = -5352.78, y = 3468.87, z = 66.87, r = 4.0, model = "0x41F862DD38F292B4" }, -- vise-validate: model-hash
	{ x = -5365.58, y = 3492.10, z = 66.64, r = 4.0, model = "0x1ABB9B7738F24676" }, -- vise-validate: model-hash
	{ x = -5357.98, y = 3478.20, z = 66.89, r = 4.0, model = "0x1ABB9B7738F24676" }, -- vise-validate: model-hash
	{ x = -5355.78, y = 3499.15, z = 65.93, r = 4.0, model = "0x1A1CAF49822BBC99" }, -- vise-validate: model-hash
}

-- 7 real walk-in Hotel & Motel venues across Leonida offering 18 RPF-verified physical MLO walk-in rooms (ZERO synthetic guesses, ZERO teleports!)
local HOTELS: { HotelDef } = {
	{
		id = "y_hotel",
		name = "Y Hotel Ocean Beach",
		area = "Ocean Beach, Vice City",
		tier = "luxury",
		rate = 850,
		npc_name = "Julian",
		npc_scenario = 0x42F05C9B, -- stand_counter_shopkeeper
		voice_pack = "hotel_luxury",
		npc_model = "0x2BB2B91B64B55801", -- vise-validate: model-hash (s_m_x_yh_yhotelstaffconcierge_00)
		prop_kit = "indoor_only",
		adopt_existing = true,
		room_label = "Floor 7 Suite 701 (via Elevators)",
		desk = { x = 1959.50, y = 1588.50, z = 4.60, h = 3.14 },
		door = { x = 1999.33, y = 1585.46, z = 25.72 },
		room = { x = 2001.47, y = 1588.82, z = 25.72, h = 1.60 },
		minibar = { x = 2002.60, y = 1587.20, z = 25.72, h = 3.14 },
		units = {
			{
				unit_id = "y_701", label = "Suite 701 (Ocean View · nb15b_hot_1_f1a)",
				door = { x = 1999.33, y = 1585.46, z = 25.72 },
				room = { x = 2001.47, y = 1588.82, z = 25.72, h = 1.60 },
				minibar = { x = 2002.60, y = 1587.20, z = 25.72, h = 3.14 },
			},
		},
		elevators = {
			{ x = 1945.09, y = 1586.60, z = 4.54 },
			{ x = 1987.31, y = 1588.54, z = 4.54 },
		},
		greeting = "Good evening, welcome to the Y Hotel lobby. Floor 7 Suite 701 is prepared whenever you'd like to check in.",
		amenities = "Floor 7 Ocean Suite · Real Elevator Access · Bed, Wardrobe & Minibar",
	},
	{
		id = "sweetbay_inn",
		name = "Sweetbay Coast Inn",
		area = "Capri",
		tier = "mid",
		rate = 290,
		npc_name = "Derek",
		npc_scenario = 0x42F05C9B,
		voice_pack = "hotel_luxury",
		npc_model = "0x268D3D24EDE9306E", -- vise-validate: model-hash (s_m_x_aa_hotelstafffrontdeskmid_00)
		prop_kit = "counter_kiosk",
		adopt_existing = true,
		room_label = "Units 102, 201 & 204 (Walk-In MLOs)",
		desk = { x = -6814.20, y = 145.50, z = 11.40, h = 1.45 },
		door = { x = -6820.20, y = 138.00, z = 12.10 },
		room = { x = -6821.60, y = 136.60, z = 12.10, h = 1.57 },
		minibar = { x = -6822.40, y = 135.40, z = 12.10, h = 0.0 },
		-- All 3 real RPF-verified `tw4_26_interior_int_mot_2_gfa_bespoke_milo` units!
		units = {
			{
				unit_id = "sb_102", label = "Unit 102 (Courtyard Queen)",
				door = { x = -6820.20, y = 138.00, z = 12.10 },
				room = { x = -6821.60, y = 136.60, z = 12.10, h = 1.57 },
				minibar = { x = -6822.40, y = 135.40, z = 12.10, h = 0.0 },
			},
			{
				unit_id = "sb_201", label = "Unit 201 (Upper West Suite)",
				door = { x = -6824.20, y = 159.35, z = 14.99 },
				room = { x = -6827.64, y = 159.35, z = 14.99, h = 1.57 },
				minibar = { x = -6828.60, y = 158.20, z = 14.99, h = 0.0 },
			},
			{
				unit_id = "sb_204", label = "Unit 204 (Upper East Bayside)",
				door = { x = -6793.80, y = 143.22, z = 14.94 },
				room = { x = -6790.39, y = 143.22, z = 14.94, h = 4.71 },
				minibar = { x = -6789.40, y = 142.10, z = 14.94, h = 0.0 },
			},
		},
		greeting = "Welcome to Sweetbay Coast Inn in Capri. Three walk-in bayside units with stocked minibars and quiet parking.",
		amenities = "3 Real Walk-In MLO Rooms · Bayside View · Bed, Wardrobe & Minibar",
	},
	{
		id = "sunlite_motel",
		name = "Sunlite Motel",
		area = "Ocean Beach South",
		tier = "motel",
		rate = 110,
		npc_name = "Brenda",
		npc_scenario = 0x42F05C9B,
		voice_pack = "hotel_motel",
		npc_model = "0xC36725CDEF16DC51", -- vise-validate: model-hash (s_f_x_aa_hotelstafffrontdesklow_00)
		prop_kit = "counter_kiosk",
		adopt_existing = true,
		room_label = "Room 204 (Upper Walkway)",
		desk = { x = 1926.20, y = 415.20, z = 2.85, h = 4.70 },
		door = { x = 1916.20, y = 415.50, z = 7.70 },
		room = { x = 1914.70, y = 415.50, z = 7.70, h = 4.70 },
		minibar = { x = 1913.60, y = 414.40, z = 7.70, h = 0.0 },
		-- Verified real `sb_23_interior_sb23_mot_1_f1_bespoke_milo_` MLO
		units = {
			{
				unit_id = "sl_204", label = "Room 204 (Upper Walkway)",
				door = { x = 1916.20, y = 415.50, z = 7.70 },
				room = { x = 1914.70, y = 415.50, z = 7.70, h = 4.70 },
				minibar = { x = 1913.60, y = 414.40, z = 7.70, h = 0.0 },
			},
		},
		greeting = "Hey hon, welcome to Sunlite Motel! Clean room upstairs, cold AC, stocked mini-fridge and zero questions.",
		amenities = "Walk-In Upper MLO Room · Beach Access · Bed, Wardrobe & Fridge",
	},
	{
		id = "velvet_palm_motel",
		name = "Velvet Palm Motel",
		area = "Tequesta Retreat",
		tier = "motel",
		rate = 95,
		npc_name = "Marisol",
		npc_scenario = 0x42F05C9B,
		voice_pack = "hotel_motel",
		npc_model = "0xC36725CDEF16DC51", -- vise-validate: model-hash (s_f_x_aa_hotelstafffrontdesklow_00)
		prop_kit = "counter_kiosk",
		adopt_existing = true,
		room_label = "Room 104 (Courtyard Entry)",
		desk = { x = -1125.80, y = -978.50, z = 2.15, h = 0.55 },
		door = { x = -1137.80, y = -972.20, z = 2.40 },
		room = { x = -1139.60, y = -971.80, z = 2.40, h = 0.0 },
		minibar = { x = -1140.40, y = -970.80, z = 2.40, h = 1.57 },
		units = {
			{
				unit_id = "vp_104", label = "Room 104 (Courtyard Entry)",
				door = { x = -1137.80, y = -972.20, z = 2.40 },
				room = { x = -1139.60, y = -971.80, z = 2.40, h = 0.0 },
				minibar = { x = -1140.40, y = -970.80, z = 2.40, h = 1.57 },
			},
		},
		greeting = "Looking for a discreet room off the boulevard? Velvet Palm's walk-in courtyard room is clean and ready.",
		amenities = "Walk-In Ground Room · Downtown Access · Bed, Wardrobe & Fridge",
	},
	{
		id = "manatee_motel",
		name = "Manatee Roadside Motel",
		area = "Hamlet / Southpoint",
		tier = "motel",
		rate = 105,
		npc_name = "Tammy",
		npc_scenario = 0x42F05C9B,
		voice_pack = "hotel_motel",
		npc_model = "0xC36725CDEF16DC51", -- vise-validate: model-hash (s_f_x_aa_hotelstafffrontdesklow_00)
		prop_kit = "counter_kiosk",
		adopt_existing = true,
		room_label = "Units 101 & 102 (Keys Highway MLOs)",
		desk = { x = -3022.00, y = -4126.20, z = 1.55, h = 0.15 },
		door = { x = -3019.20, y = -4120.20, z = 2.90 },
		room = { x = -3018.10, y = -4118.70, z = 2.90, h = 1.50 },
		minibar = { x = -3017.20, y = -4117.60, z = 2.90, h = 3.14 },
		-- Both real RPF-verified `ma_mar_02_interior_ma_mar02_mot_1_gfa_bespoke_milo` units!
		units = {
			{
				unit_id = "mn_101", label = "Unit 101 (East Highway Wing)",
				door = { x = -3019.20, y = -4120.20, z = 2.90 },
				room = { x = -3018.10, y = -4118.70, z = 2.90, h = 1.50 },
				minibar = { x = -3017.20, y = -4117.60, z = 2.90, h = 3.14 },
			},
			{
				unit_id = "mn_102", label = "Unit 102 (West Marsh Wing)",
				door = { x = -3028.80, y = -4114.60, z = 2.57 },
				room = { x = -3026.92, y = -4109.60, z = 2.57, h = 1.50 },
				minibar = { x = -3026.00, y = -4108.50, z = 2.57, h = 3.14 },
			},
		},
		greeting = "Welcome to Manatee Motel — right off the Keys highway. Grab a key and walk right into Unit 101 or 102.",
		amenities = "2 Real Walk-In MLO Rooms · Keys Highway · Bed, Wardrobe & Cooler",
	},
	{
		id = "gellhorn_motel",
		name = "Starlet Motel",
		area = "Port Gellhorn",
		tier = "motel",
		rate = 120,
		npc_name = "Charlene",
		npc_scenario = 0x42F05C9B,
		voice_pack = "hotel_motel",
		npc_model = "0xC36725CDEF16DC51", -- vise-validate: model-hash (s_f_x_aa_hotelstafffrontdesklow_00)
		prop_kit = "counter_kiosk",
		adopt_existing = true,
		room_label = "Units 11–16 (Unboarded Walk-In MLOs)",
		desk = { x = -5353.50, y = 3496.50, z = 65.80, h = 2.95 },
		door = { x = -5340.60, y = 3503.80, z = 67.00 },
		room = { x = -5338.86, y = 3504.67, z = 67.00, h = 2.10 },
		minibar = { x = -5337.90, y = 3505.40, z = 67.00, h = 0.0 },
		-- 6 real RPF-verified `lo_int1_01_interior_lo_int101_mot_1_*` MLO units (boards stripped via IPL/ModelHide!)
		units = {
			{
				unit_id = "st_11", label = "Unit 11 (North Courtyard · gfc)",
				door = { x = -5340.60, y = 3503.80, z = 67.00 },
				room = { x = -5338.86, y = 3504.67, z = 67.00, h = 2.10 },
				minibar = { x = -5337.90, y = 3505.40, z = 67.00, h = 0.0 },
			},
			{
				unit_id = "st_12", label = "Unit 12 (Restored Queen · gff_4)",
				door = { x = -5352.57, y = 3501.50, z = 66.55 },
				room = { x = -5353.56, y = 3505.80, z = 66.55, h = 2.10 },
				minibar = { x = -5354.40, y = 3506.60, z = 66.55, h = 0.0 },
			},
			{
				unit_id = "st_13", label = "Unit 13 (Center Courtyard · gfd)",
				door = { x = -5355.31, y = 3499.98, z = 66.53 },
				room = { x = -5358.46, y = 3503.18, z = 66.53, h = 2.10 },
				minibar = { x = -5359.30, y = 3503.90, z = 66.53, h = 0.0 },
			},
			{
				unit_id = "st_14", label = "Unit 14 (West Wing · gff_6)",
				door = { x = -5362.09, y = 3496.23, z = 66.53 },
				room = { x = -5363.09, y = 3500.52, z = 66.53, h = 2.10 },
				minibar = { x = -5363.90, y = 3501.30, z = 66.53, h = 0.0 },
			},
			{
				unit_id = "st_15", label = "Unit 15 (Corner Suite · gff_5)",
				door = { x = -5366.83, y = 3493.61, z = 66.54 },
				room = { x = -5367.82, y = 3497.90, z = 66.54, h = 2.10 },
				minibar = { x = -5368.60, y = 3498.70, z = 66.54, h = 0.0 },
			},
			{
				unit_id = "st_16", label = "Unit 16 (South Wing · gff)",
				door = { x = -5365.36, y = 3487.59, z = 66.52 },
				room = { x = -5369.68, y = 3486.60, z = 66.52, h = 2.10 },
				minibar = { x = -5370.40, y = 3485.80, z = 66.52, h = 0.0 },
			},
		},
		greeting = "Long drive up to Port Gellhorn? Starlet Motel's got Units 11 through 16 freshly unboarded and open — walk straight in and rest up.",
		amenities = "6 Real Unboarded Gellhorn MLOs · Near Raceway · Bed, Wardrobe & Fridge",
	},
	{
		id = "big_day_motel",
		name = "Big Day Motel",
		area = "Ambrosia",
		tier = "motel",
		rate = 135,
		npc_name = "Garrett",
		npc_scenario = 0x42F05C9B,
		voice_pack = "hotel_luxury",
		npc_model = "0x268D3D24EDE9306E", -- vise-validate: model-hash (s_m_x_aa_hotelstafffrontdeskmid_00)
		prop_kit = "counter_kiosk",
		adopt_existing = true,
		room_label = "Units 2, 4, 6 & 8 (Walk-In MLOs)",
		desk = { x = -2793.50, y = 4517.20, z = 24.15, h = 5.40 },
		door = { x = -2788.60, y = 4519.20, z = 24.20 },
		room = { x = -2787.20, y = 4520.00, z = 24.20, h = 1.20 },
		minibar = { x = -2786.20, y = 4520.90, z = 24.20, h = 3.14 },
		-- All 4 real RPF-verified `tw3_10_interior_int_mot_3` + `tw3_10_mot_1` MLO units!
		units = {
			{
				unit_id = "bd_2", label = "Unit 2 (Ground East · int_mot_3)",
				door = { x = -2788.60, y = 4519.20, z = 24.20 },
				room = { x = -2787.20, y = 4520.00, z = 24.20, h = 1.20 },
				minibar = { x = -2786.20, y = 4520.90, z = 24.20, h = 3.14 },
			},
			{
				unit_id = "bd_4", label = "Unit 4 (North Strip · int_mot_3_1)",
				door = { x = -2782.93, y = 4535.18, z = 23.00 },
				room = { x = -2779.23, y = 4535.33, z = 23.00, h = 1.20 },
				minibar = { x = -2778.20, y = 4536.20, z = 23.00, h = 3.14 },
			},
			{
				unit_id = "bd_6", label = "Unit 6 (Far North · int_mot_3_2)",
				door = { x = -2780.90, y = 4542.80, z = 23.00 },
				room = { x = -2777.19, y = 4542.95, z = 23.00, h = 1.20 },
				minibar = { x = -2776.20, y = 4543.80, z = 23.00, h = 3.14 },
			},
			{
				unit_id = "bd_8", label = "Unit 8 (West Corner · tw3_10_mot_1)",
				door = { x = -2806.85, y = 4514.14, z = 23.77 },
				room = { x = -2806.06, y = 4510.27, z = 23.77, h = 1.20 },
				minibar = { x = -2805.20, y = 4509.40, z = 23.77, h = 3.14 },
			},
		},
		greeting = "Welcome to Big Day Motel in Ambrosia. Four quiet ground-floor walk-in units right across the courtyard.",
		amenities = "4 Real Walk-In MLO Rooms · Ambrosia · Bed, Wardrobe & Fridge",
	},
}

local function hotel_units(h: HotelDef): { RoomUnit }
	if h.units ~= nil and #h.units > 0 then return h.units end
	return {
		{ unit_id = h.id .. "_main", label = h.room_label, door = h.door, room = h.room, minibar = h.minibar },
	}
end

-- Buyable In-Room Minibar & Room Service Menu (R12)
type FoodItem = { label: string, price: number, heal: number, scen: number, msg: string }
local ROOM_MENU: { FoodItem } = {
	{ label = "Cuban Espresso — $12",      price = 12, heal = 30,  scen = SCEN_DRINK_COFFEE, msg = "Fresh Cuban espresso — stamina restored." },
	{ label = "Cold Craft Beer — $15",     price = 15, heal = 25,  scen = SCEN_DRINK_BOTTLE, msg = "Ice-cold craft beer — refreshed." },
	{ label = "Club Sandwich — $24",       price = 24, heal = 65,  scen = SCEN_EAT_SANDWICH, msg = "Fresh club sandwich — health recovered." },
	{ label = "Room Service Steak — $45",  price = 45, heal = 100, scen = SCEN_EAT_SANDWICH, msg = "Grilled prime steak & sides — full health & stamina!" },
	{ label = "Vintage Champagne — $85",   price = 85, heal = 100, scen = SCEN_DRINK_BOTTLE, msg = "Chilled Vice City champagne — full vitality!" },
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

local function local_ground_z(x: number, y: number, ref_z: number): number?
	local oz, on = buffer.create(16), buffer.create(16)
	for _, dz in ipairs({ 1.6, 0.8 }) do
		if ncall("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", x, y, ref_z + dz, oz, on) == true then
			local gz = buffer.readf32(oz, 0)
			if gz == gz and math.abs(gz - ref_z) <= 2.2 then return gz end
		end
	end
	return nil
end

local function play_snd(name: string)
	if UI.hooks.sound then pcall(UI.hooks.sound, name) end
end

local function hint(title: string, body: string, sec: number?)
	if ok_gui and type(GameUI) == "table" and type(GameUI.notice) == "function" then
		pcall(GameUI.notice, "tip", title, body, { seconds = sec or 5 })
	end
end

local function get_balance(bucket: number): number
	local v = ncall("VISE::_ADD_CASH", "u32,i64->i64", bucket, 0)
	return if type(v) == "number" and v == v then math.max(0, math.floor(v)) else 0
end

local function charge_any(amount: number): boolean
	if amount <= 0 then return true end
	for _, bucket in ipairs({ BUCKME, WALLET }) do
		local before = get_balance(bucket)
		if before >= amount then
			ncall("VISE::_ADD_CASH", "u32,i64->i64", bucket, -amount)
			if get_balance(bucket) <= before - amount + 1 then return true end
		end
	end
	return false
end

-- ---------------------------------------------------------------------------
-- Paid Stay Persistence in Real In-Game Hours (24h = 1 Day)
-- ---------------------------------------------------------------------------
local stays_hours: { [string]: number } = {} -- hotel_id -> remaining in-game hours (> 0 = active!)
do
	local sh = vise.storage.get("stays_hours_v2")
	if type(sh) == "table" then
		for k, v in pairs(sh) do
			if type(k) == "string" and type(v) == "number" and v > 0 then stays_hours[k] = v end
		end
	else
		-- Migrate legacy night counts seamlessly (1 night = 24 in-game hours)
		local old = vise.storage.get("stays")
		if type(old) == "table" then
			for k, v in pairs(old) do
				if type(k) == "string" and type(v) == "number" and v > 0 then
					stays_hours[k] = math.floor(v) * 24.0
				end
			end
		end
	end
end

local function stays_days_map(): { [string]: number }
	local out: { [string]: number } = {}
	for k, hrs in pairs(stays_hours) do
		if hrs > 0 then out[k] = math.max(1, math.ceil(hrs / 24.0)) end
	end
	return out
end

local function save_stays()
	pcall(vise.storage.set, "stays_hours_v2", stays_hours)
	pcall(vise.storage.set, "stays", stays_days_map())
	pcall(vise.events.emit, "leonida:hotels_state", {
		stays = stays_days_map(),
		stays_hours = stays_hours,
		hotels = HOTELS,
	})
end

-- Safe 1.0.2.1 Door Unlock / Lock Helper (`VISE::_DOOR_FIND_NEAREST` + `_DOOR_GET_INFO` checking `flags ~= 0x01000001`!)
local room_door_ids: { [string]: string } = {}
local room_door_state: { [string]: string } = {} -- unit_id -> "unlocked" | "locked"
local hotel_active_unit: { [string]: number } = {} -- hotel_id -> 1-based selected unit index
local hotel_outfit_idx = 0
local starlet_unboarded = false

-- Genuine Starlet Motel (`lo_int1_01`) Unboarding:
-- Unloads `lo_int1_01_lo_int1_01_boarded_windows` IPL 64-bit hashes via binary-verified `REMOVE_IPL_HASH("u64->")`
-- AND hides all 13 boarded-window/door props via binary-verified `CREATE_MODEL_HIDE("v3,f32,u64,b,b->")`!
local function set_starlet_unboarded(active: boolean)
	if active == starlet_unboarded then return end
	starlet_unboarded = active
	if active then
		for _, ipl_h in ipairs(STARLET_BOARD_IPLS) do
			if ncall("STREAMING::IS_IPL_ACTIVE_HASH", "u64->b", ipl_h) == true then
				ncall("STREAMING::REMOVE_IPL_HASH", "u64->", ipl_h)
			else
				ncall("STREAMING::REMOVE_IPL_HASH", "u64->", ipl_h)
			end
		end
		for _, bh in ipairs(STARLET_BOARD_HIDES) do
			ncall("ENTITY::CREATE_MODEL_HIDE", "v3,f32,u64,b,b->", bh.x, bh.y, bh.z, math.max(bh.r, 12.0), bh.model, false, false)
		end
	else
		for _, bh in ipairs(STARLET_BOARD_HIDES) do
			ncall("ENTITY::REMOVE_MODEL_HIDE", "v3,f32,u64,b->", bh.x, bh.y, bh.z, math.max(bh.r, 12.0), bh.model, false)
		end
	end
end

local function resolve_unit_door(u: RoomUnit): string?
	if room_door_ids[u.unit_id] ~= nil then return room_door_ids[u.unit_id] end
	local ok, did = pcall(vise.native.call, "VISE::_DOOR_FIND_NEAREST", "f32,f32,f32,f32->u64",
		u.door.x, u.door.y, u.door.z, 6.0)
	if ok and type(did) == "string" and did ~= "" and did ~= "0x0" and did ~= "0x0000000000000000" then
		-- Verify door exists AND is NOT permanently locked (`flags ~= 0x01000001` per NR-17!)
		local ok2, found, flags = pcall(vise.native.call, "VISE::_DOOR_GET_INFO", "u64->b,u32,f32,f32", did)
		if ok2 and found == true and flags ~= DOOR_FLAGS_PERMANENTLY_LOCKED then
			room_door_ids[u.unit_id] = did
			return did
		end
	end
	return nil
end

local function set_hotel_access(h: HotelDef, unlocked: boolean, swing_open: boolean?)
	-- Enable all floors on Y Hotel's real lobby elevators while stay is active!
	if unlocked and h.elevators ~= nil then
		for _, el in ipairs(h.elevators) do
			local eid = ncall("MISC::_FIND_ELEVATOR_AT_COORDS", "v3->u32", el.x, el.y, el.z)
			if type(eid) == "number" and eid ~= 0 then
				ncall("MISC::_ENABLE_ALL_FLOORS_OF_ELEVATOR", "u32->", eid)
			end
		end
	end

	local units = hotel_units(h)
	local sel_idx = hotel_active_unit[h.id] or 1
	for idx, u in ipairs(units) do
		local did = resolve_unit_door(u)
		if did ~= nil then
			local should_open = unlocked and (idx == sel_idx or #units == 1)
			local want = if should_open then "unlocked" else "locked"
			if room_door_state[u.unit_id] ~= want or (should_open and swing_open == true) then
				if should_open then
					ncall("OBJECT::_REQUEST_SET_DOOR_FLAGS", "u64,b,i32,i32,i32->", did, true, 1, 0, 0)
					if swing_open == true then
						ncall("OBJECT::_SET_DOOR_OPEN_RATIO", "u64,f32,b,i32->", did, 0.92, false, 2)
					end
				else
					ncall("OBJECT::_SET_DOOR_OPEN_RATIO", "u64,f32,b,i32->", did, 0.0, false, 2)
					ncall("OBJECT::_REQUEST_SET_DOOR_FLAGS", "u64,b,i32,i32,i32->", did, true, 1, 1, 0)
				end
				room_door_state[u.unit_id] = want
			end
		end
	end
end

local function active_unit_for(h: HotelDef): RoomUnit
	local units = hotel_units(h)
	local idx = hotel_active_unit[h.id] or 1
	return units[idx] or units[1]
end

-- Streamed Physical In-Room Minibar Props (VISE 1.2.0 tracked async spawn!)
type MinibarJob = { req_id: number, model: string, heading: number, age: number }
local minibar_props: { [string]: string } = {}
local minibar_jobs: { [string]: MinibarJob } = {}

local function ensure_minibar_prop(h: HotelDef)
	local u = active_unit_for(h)
	if exists(minibar_props[h.id]) or minibar_jobs[h.id] ~= nil then return end
	local mdl = if h.tier == "luxury" then PROP_COOLER else PROP_MINIBAR
	if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", mdl) ~= true then
		ncall("STREAMING::REQUEST_MODEL", "u64->", mdl)
		return
	end
	local req = ncall("VISE::_CREATE_OBJECT_TRACKED", "u64,v3,b->u32",
		mdl, u.minibar.x, u.minibar.y, u.minibar.z, false)
	if type(req) == "number" and req > 0 then
		minibar_jobs[h.id] = { req_id = req, model = mdl, heading = u.minibar.h, age = 0.0 }
	else
		ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", mdl)
	end
end

local function poll_minibar_jobs(dt: number)
	for hid, j in pairs(minibar_jobs) do
		j.age += dt
		local ok, state, handle = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", j.req_id)
		if ok and state == 2 and exists(handle) then
			local os = handle :: string
			ncall("VISE::_CREATE_RELEASE", "u32->b", j.req_id)
			ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.model)
			ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", os, j.heading)
			ncall("OBJECT::PLACE_OBJECT_ON_GROUND_PROPERLY", "h,b,b->b", os, false, false)
			ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", os, true)
			ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", os, true)
			minibar_props[hid] = os
			minibar_jobs[hid] = nil
		elseif (ok and (state == 0 or state == 3)) or j.age > 5.0 then
			ncall("VISE::_CREATE_RELEASE", "u32->b", j.req_id)
			ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.model)
			minibar_jobs[hid] = nil
		end
	end
end

local function release_minibar_prop(hid: string)
	local j = minibar_jobs[hid]
	if j ~= nil then
		ncall("VISE::_CREATE_RELEASE", "u32->b", j.req_id)
		ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.model)
		minibar_jobs[hid] = nil
	end
	local obj = minibar_props[hid]
	minibar_props[hid] = nil
	if exists(obj) then
		Cleanup.delete_object(obj)
	end
end

-- ---------------------------------------------------------------------------
-- 100% NATIVE GTA VI ListMenu via GameUI.menu (Front Desk Check-In AND In-Room Minibar!)
-- ZERO custom purple popup windows, ZERO double-polling!
-- ---------------------------------------------------------------------------
type MenuAction = { label: string, fn: () -> () }

local function ensure_gameplay_cam()
	if ncall("CAMERA::IS_CINEMATIC_IDLE_CAM_RENDERING", "->b") == true then
		ncall("CAMERA::_TRIGGER_CINEMATIC_CAM_EXIT", "->")
	end
end

local function is_list_open(): boolean
	return ok_gui and type(GameUI) == "table" and type(GameUI.is_menu_open) == "function" and GameUI.is_menu_open() == true
end

local function close_list()
	if ok_gui and type(GameUI) == "table" and type(GameUI.close_menu) == "function" then
		pcall(GameUI.close_menu)
	end
	G.ui_release("hotel_menu")
end

local npc_handles: { [string]: string } = {}
local HOTEL_PATROL: { Talk.PatrolOffset } = {
	{ fwd = 0.4, right = 1.1, dh = 0.35, scen = Talk.SCENARIOS.TABLET },
	{ fwd = 0.2, right = -1.1, dh = -0.35, scen = Talk.SCENARIOS.LEAN_PHONE },
}

local function complete_booking(h: HotelDef, days: number, mult: number)
	local cost = math.floor(h.rate * days * mult + 0.5)
	if not charge_any(cost) then
		hint("Booking Declined", "Need " .. Catalog.fmt_money(cost) .. " in BuckMe or Wallet Cash.", 5)
		play_snd("back")
		return
	end
	local u = active_unit_for(h)
	local was_active = (stays_hours[h.id] or 0) > 0
	stays_hours[h.id] = (stays_hours[h.id] or 0) + days * 24.0
	save_stays()
	set_hotel_access(h, true, true)
	pcall(vise.events.emit, "leonida:hotel_checked_in", { id = h.id, name = h.name, days = days })

	local total_days = math.max(1, math.ceil((stays_hours[h.id] or 24) / 24.0))
	local msg_body = string.format("%s unlocked (%d day%s · %s). Walk right in — bed, wardrobe & room food inside!",
		u.label, total_days, if total_days == 1 then "" else "s", Catalog.fmt_money(cost))
	Talk.speak(npc_handles[h.id], h.npc_name, h.voice_pack, "rent",
		string.format("Your keycard for %s is active for %d day%s. Walk straight in anytime — minibar's stocked!",
			u.label, total_days, if total_days == 1 then "" else "s"), 5200)
	play_snd("select")

	-- R13: Smooth post-check-in reveal cinematic toward unlocked room door / lobby elevator (ZERO teleports!)
	if not was_active then
		if h.elevators ~= nil and #h.elevators > 0 then
			local el = h.elevators[1]
			Cinematics.play_hotel_checkin(h.desk.x, h.desk.y, h.desk.z, el.x, el.y, el.z, function()
				hint("Checked In — " .. h.name, msg_body, 7)
			end)
		else
			Cinematics.play_hotel_checkin(h.desk.x, h.desk.y, h.desk.z, u.door.x, u.door.y, u.door.z, function()
				hint("Checked In — " .. h.name, msg_body, 7)
			end)
		end
	else
		hint("Stay Extended — " .. h.name, msg_body, 7)
	end
end

local function open_native_desk_menu(h: HotelDef)
	if is_list_open() or Cinematics.is_active() or G.is_other_ui_active("hotel_menu") then return end
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	ensure_gameplay_cam()
	if not G.ui_acquire("hotel_menu", "list") then return end
	local hrs = stays_hours[h.id] or 0
	local actions: { MenuAction } = {}
	local units = hotel_units(h)
	local sel_u = active_unit_for(h)

	local p1 = Catalog.fmt_money(h.rate)
	local p3 = Catalog.fmt_money(h.rate * 3)
	local p7 = Catalog.fmt_money(math.floor(h.rate * 7 * 0.85 + 0.5))

	if #units > 1 then
		table.insert(actions, {
			label = "Selected Room: " .. sel_u.label .. " (Cycle)",
			fn = function()
				local nxt = ((hotel_active_unit[h.id] or 1) % #units) + 1
				hotel_active_unit[h.id] = nxt
				release_minibar_prop(h.id)
				if (stays_hours[h.id] or 0) > 0 then set_hotel_access(h, true, true) end
				hint(h.name, "Assigned room changed to " .. units[nxt].label .. ".", 5)
				play_snd("select")
			end,
		})
	end

	if hrs > 0 then
		local rem_d = math.floor(hrs / 24)
		local rem_h = math.floor(hrs % 24)
		table.insert(actions, {
			label = string.format("Extend +1 Day (%s)", p1),
			fn = function() complete_booking(h, 1, 1.0) end,
		})
		table.insert(actions, {
			label = string.format("Extend +3 Days (%s)", p3),
			fn = function() complete_booking(h, 3, 1.0) end,
		})
		table.insert(actions, {
			label = string.format("Extend +7 Days (%s)", p7),
			fn = function() complete_booking(h, 7, 0.85) end,
		})
		table.insert(actions, {
			label = "Room Info & Key Status",
			fn = function()
				hint(h.name, string.format("%s unlocked · %dd %dh remaining. Walk in directly for bed, wardrobe & minibar.", sel_u.label, rem_d, rem_h), 6)
			end,
		})
		table.insert(actions, {
			label = "Check Out Early",
			fn = function()
				stays_hours[h.id] = nil
				save_stays()
				set_hotel_access(h, false, false)
				Talk.speak(npc_handles[h.id], h.npc_name, h.voice_pack, "bye", "Thank you for staying with us. Safe travels across Leonida!", 3500)
				hint("Checked Out", "Returned room key for " .. h.name .. ".", 5)
				play_snd("back")
			end,
		})
	else
		table.insert(actions, {
			label = string.format("Rent 1 Day (%s)", p1),
			fn = function() complete_booking(h, 1, 1.0) end,
		})
		table.insert(actions, {
			label = string.format("Rent 3 Days (%s)", p3),
			fn = function() complete_booking(h, 3, 1.0) end,
		})
		table.insert(actions, {
			label = string.format("Weekly Rate — 7 Days (%s)", p7),
			fn = function() complete_booking(h, 7, 0.85) end,
		})
	end

	local labels: { any } = {}
	for _, a in ipairs(actions) do table.insert(labels, a.label) end
	local okm = GameUI.menu(labels, {
		highlight = 1,
		stay_open = false,
		on_select = function(idx: number)
			G.ui_release("hotel_menu")
			local act = actions[idx]
			if act ~= nil then act.fn() end
		end,
		on_cancel = function()
			G.ui_release("hotel_menu")
			play_snd("back")
		end,
	})
	if okm then
		Talk.speak(npc_handles[h.id], h.npc_name, h.voice_pack, "greet", h.greeting, 4200)
		play_snd("select")
	else
		G.ui_release("hotel_menu")
	end
end

local function open_room_wardrobe_menu(_h: HotelDef)
	if is_list_open() or Cinematics.is_active() or G.is_other_ui_active("hotel_menu") then return end
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	ensure_gameplay_cam()
	if not G.ui_acquire("hotel_menu", "list") then return end
	local labels: { any } = {
		"Change Outfit (Next Preset)",
		"Shower & Freshen Up",
		"Press & Clean Clothes",
	}
	local okm = GameUI.menu(labels, {
		highlight = 1,
		stay_open = false,
		on_select = function(idx: number)
			G.ui_release("hotel_menu")
			local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
			if not exists(ped) then return end
			if idx == 1 then
				hotel_outfit_idx = (hotel_outfit_idx + 1) % 6
				ncall("PED::_SET_PRESET_OUTFIT_FOR_PED", "h,u32->b", ped, hotel_outfit_idx)
				ncall("PED::_SET_OUTFIT_DIRT_LEVEL", "h,f32->", ped, 0.0)
				ncall("PED::_SET_OUTFIT_WETNESS_LEVEL", "h,f32->", ped, 0.0)
			elseif idx == 2 then
				ncall("PED::_SET_OUTFIT_DIRT_LEVEL", "h,f32->", ped, 0.0)
				ncall("PED::_SET_OUTFIT_WETNESS_LEVEL", "h,f32->", ped, 0.0)
				G.start_bar_refill(25, true, 1.0)
			elseif idx == 3 then
				ncall("PED::_SET_OUTFIT_DIRT_LEVEL", "h,f32->", ped, 0.0)
			end
			play_snd("select")
		end,
		on_cancel = function()
			G.ui_release("hotel_menu")
			play_snd("back")
		end,
	})
	if okm then play_snd("select") else G.ui_release("hotel_menu") end
end

local function consume_room_food(item: FoodItem)
	if not charge_any(item.price) then
		hint("Room Minibar", "Need " .. Catalog.fmt_money(item.price) .. " in BuckMe or Wallet Cash.", 4)
		play_snd("back")
		return
	end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) then
		ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->",
			ped, item.scen, 4200, true, 0, -1.0, false)
		-- Native GTA VI health & stamina bar refill animation (ZERO unnecessary bottom hint!)
		G.start_bar_refill(item.heal, true, 1.3)
	end
	play_snd("select")
end

local function open_native_minibar_menu(h: HotelDef)
	if is_list_open() or Cinematics.is_active() or G.is_other_ui_active("hotel_menu") then return end
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	ensure_gameplay_cam()
	if not G.ui_acquire("hotel_menu", "list") then return end
	local actions: { MenuAction } = {}
	local labels: { any } = {}
	for _, item in ipairs(ROOM_MENU) do
		table.insert(labels, item.label)
		table.insert(actions, {
			label = item.label,
			fn = function() consume_room_food(item) end,
		})
	end
	local okm = GameUI.menu(labels, {
		highlight = 1,
		stay_open = false,
		on_select = function(idx: number)
			G.ui_release("hotel_menu")
			local act = actions[idx]
			if act ~= nil then act.fn() end
		end,
		on_cancel = function()
			G.ui_release("hotel_menu")
			play_snd("back")
		end,
	})
	if okm then
		play_snd("select")
	else
		G.ui_release("hotel_menu")
	end
end

-- ---------------------------------------------------------------------------
-- Map Blips, Living / Adopted Receptionists & Single Focus UI (R1 + R2 + R8)
-- ---------------------------------------------------------------------------
local hotel_blips: { any } = {}
local blips_built = false
local npc_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })
local npc_spawned: { [string]: boolean } = {}
local clerk_request: { [string]: number } = {}
local npc_adopted: { [string]: boolean } = {}
local npc_wait_t: { [string]: number } = {}
local hotel_disc_fired = false

local function ensure_blips()
	if blips_built then return end
	for _, h in ipairs(HOTELS) do
		local lbl = if (stays_hours[h.id] or 0) > 0 then (h.name .. " (Rented)") else h.name
		local b = Icons.add_blip("hotel", h.desk.x, h.desk.y, h.desk.z, lbl)
		if b ~= nil then table.insert(hotel_blips, b) end
	end
	blips_built = true
end

local function clear_blips()
	for _, b in ipairs(hotel_blips) do Icons.remove_blip(b) end
	table.clear(hotel_blips)
	blips_built = false
end

local function register_hotel_focus(h: HotelDef, ped: string)
	Focus.register({
		id = "hotel_" .. h.id,
		entity = ped,
		name = h.npc_name,
		role = h.name,
		max_dist = 4.2,
		is_animal = false,
		-- R1: Strictly 1 primary in-world action (`Check In / Rooms` -> native ListMenu, NO extra popup!)
		-- + 1 rich rotating storytelling conversation (`Talk to <Name>` -> multi-beat lore!)
		actions = function()
			local hrs = stays_hours[h.id] or 0
			return {
				{
					label = if hrs > 0 then "Room & Stay Options" else "Check In / Rent Room",
					on_press = function() open_native_desk_menu(h) end,
				},
				{
					label = "Talk to " .. h.npc_name,
					on_press = function()
						local ch = ncall("CLOCK::GET_CLOCK_HOURS", "->i32") or 12
						local rain = (ncall("MISC::GET_RAIN_LEVEL", "->f32") or 0) > 0.15
						local story = Dialogue.next_story(h.id, {
							protagonist = Talk.get_protagonist(),
							hour = ch,
							raining = rain,
							hotel_nights = if hrs > 0 then math.ceil(hrs / 24.0) else 0,
						})
						Talk.play_conversation(npc_handles[h.id], h.npc_name, h.voice_pack, story)
					end,
				},
			}
		end,
	})
end

-- In-Room Native Prompts (Bed fallback + Minibar/Food inside physically unlocked hotel rooms!)
local near_bed_from_sleep = false
vise.events.on("leonida:near_bed", function(v: any) near_bed_from_sleep = (v == true) end)

local room_minibar_prompt: any = nil
local room_minibar_hid = ""
local room_bed_prompt: any = nil
local room_bed_hid = ""
local room_wardrobe_prompt: any = nil
local room_wardrobe_hid = ""
local last_sleep_deduct_t = -10.0

local function deduct_stay_hours(delta_h: number)
	if delta_h <= 0 then return end
	local changed = false
	for _, h in ipairs(HOTELS) do
		local rem = stays_hours[h.id]
		if rem ~= nil and rem > 0 then
			rem -= delta_h
			if rem <= 0 then
				stays_hours[h.id] = nil
				changed = true
				set_hotel_access(h, false, false)
				hint("Stay Expired — " .. h.name, "Your paid room stay has ended. Check in again anytime at the front desk.", 6)
			else
				stays_hours[h.id] = rem
			end
		end
	end
	if changed then save_stays() end
end

local boot_s = 0.0
-- Directly honor exact slept hours (fixes 24h mod-1440 zero-deduction bug!)
vise.events.on("leonida:slept", function(p: any)
	if type(p) ~= "table" then return end
	local hrs = tonumber(p.hours)
	if type(hrs) == "number" and hrs > 0 then
		last_sleep_deduct_t = boot_s
		deduct_stay_hours(hrs)
	end
end)

local function clear_room_prompts()
	if room_minibar_prompt ~= nil then
		pcall(function() room_minibar_prompt:remove() end)
		room_minibar_prompt = nil
		room_minibar_hid = ""
	end
	if room_bed_prompt ~= nil then
		pcall(function() room_bed_prompt:remove() end)
		room_bed_prompt = nil
		room_bed_hid = ""
	end
	if room_wardrobe_prompt ~= nil then
		pcall(function() room_wardrobe_prompt:remove() end)
		room_wardrobe_prompt = nil
		room_wardrobe_hid = ""
	end
end

-- Phone App event bridge (allows clean Leonida Realty phone app to book & view hotels!)
vise.events.on("leonida:request_hotels", function()
	pcall(vise.events.emit, "leonida:hotels_state", {
		stays = stays_days_map(),
		stays_hours = stays_hours,
		hotels = HOTELS,
	})
end)

vise.events.on("leonida:hotel_book_remote", function(p: any)
	if type(p) ~= "table" or type(p.id) ~= "string" then return end
	for _, h in ipairs(HOTELS) do
		if h.id == p.id then
			local days = math.clamp(tonumber(p.nights) or 1, 1, 7)
			local mult = if days >= 7 then 0.85 else 1.0
			local cost = math.floor(h.rate * days * mult + 0.5)
			if charge_any(cost) then
				stays_hours[h.id] = (stays_hours[h.id] or 0) + days * 24.0
				save_stays()
				set_hotel_access(h, true, false)
				ncall("HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32->", h.desk.x, h.desk.y)
				hint("Hotel Reserved", string.format("Booked %d day(s) at %s (%s). %s is unlocked — GPS set!", days, h.name, Catalog.fmt_money(cost), h.room_label), 6)
			else
				hint("Booking Declined", "Need " .. Catalog.fmt_money(cost) .. " in BuckMe or Cash.", 5)
			end
			return
		end
	end
end)

vise.events.on("leonida:hotel_checkout_remote", function(p: any)
	if type(p) ~= "table" or type(p.id) ~= "string" then return end
	if stays_hours[p.id] ~= nil then
		stays_hours[p.id] = nil
		save_stays()
		for _, h in ipairs(HOTELS) do
			if h.id == p.id then set_hotel_access(h, false, false) end
		end
		hint("Checked Out", "Returned room key.", 5)
	end
end)

-- ---------------------------------------------------------------------------
-- Main Tick: Paid Stay Clock, Door Access, Contextual NPCs/Props & Room Prompts
-- ---------------------------------------------------------------------------
local last_clock_min: number? = nil
local door_poll_t = 0.0

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	if not vise.native.available() then return end
	if not G.is_story_mode() then return end

	boot_s += step
	Talk.tick(step)
	Cinematics.tick(step)
	poll_minibar_jobs(step)
	npc_cast:tick(step)

	if ok_gui and type(GameUI) == "table" and type(GameUI.update) == "function" then
		pcall(GameUI.update)
	end
	G.tick_bar_refill(step)

	-- Advance real in-game paid stay duration clock (skip duplicate tick right after leonida:slept!)
	local ch = ncall("CLOCK::GET_CLOCK_HOURS", "->i32")
	local cm = ncall("CLOCK::GET_CLOCK_MINUTES", "->i32")
	if type(ch) == "number" and type(cm) == "number" then
		local total_min = ch * 60 + cm
		if last_clock_min ~= nil then
			local delta_min = (total_min - (last_clock_min :: number)) % 1440
			if delta_min > 0 and delta_min < 1200 and (boot_s - last_sleep_deduct_t) > 2.5 then
				deduct_stay_hours(delta_min / 60.0)
			end
		end
		last_clock_min = total_min
	end

	if boot_s > 2.5 and not blips_built then ensure_blips() end

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	local px: number?, py: number?, pz: number? = nil, nil, nil
	local on_foot = false
	if exists(ped) then
		px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
		on_foot = ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) ~= true
	end

	-- Stream/adopt receptionists, build contextual reception kiosks, enforce real door locks/unlocks
	door_poll_t -= step
	local check_doors = door_poll_t <= 0
	if check_doors then door_poll_t = 0.75 end

	local active_room_h: HotelDef? = nil

	if px and py and pz then
		for _, h in ipairs(HOTELS) do
			local u = active_unit_for(h)
			local d_desk = dist2d(px, py, h.desk.x, h.desk.y)
			local d_room = dist2d(px, py, u.room.x, u.room.y)
			local hrs = stays_hours[h.id] or 0

			-- First-time organic discovery card when approaching any hotel/motel reception
			if d_desk < 18.0 and not hotel_disc_fired then
				hotel_disc_fired = true
				pcall(vise.events.emit, "vicefix:discovery", {
					id = "vicefix_hotels",
					kicker = "FIRST DISCOVERY  ·  HOSPITALITY",
					title = "WALK-IN HOTELS & MOTELS",
					body = "Focus on front desk staff with LT / RMB at 7 hotels & motels (18 real walk-in MLO rooms across Leonida, including Y Hotel Floor 7 & unboarded Starlet Motel). Renting unlocks real physical doors, elevators, beds, wardrobes, and minibars.",
					footer = "18 REAL WALK-IN ROOMS  ·  REAL LEASE CLOCK",
					look_at = { x = h.desk.x, y = h.desk.y, z = h.desk.z },
				})
			end

			-- Unboard Starlet Motel's real boarded-window IPL & props when approaching Port Gellhorn!
			if h.id == "gellhorn_motel" and check_doors then
				if d_desk < 130.0 then
					set_starlet_unboarded(true)
				elseif d_desk > 190.0 then
					set_starlet_unboarded(false)
				end
			end

			-- Build grounded reception kiosk props for outdoor motel desks
			if d_desk < 65.0 then
				Talk.ensure_venue_props("hotel_" .. h.id, h.prop_kit, h.desk.x, h.desk.y, h.desk.z, h.desk.h)
			elseif d_desk > 105.0 then
				Talk.release_venue_props("hotel_" .. h.id)
			end

			-- Adopt existing ambient receptionist if present at real lobby/desk, else spawn contextual clerk
			-- Wait 2.4s for indoor interiors so Rockstar's built-in front desk staff streams in first!
			if d_desk < 52.0 and not npc_spawned[h.id] then
				npc_wait_t[h.id] = (npc_wait_t[h.id] or 0) + step
				local need_wait = if h.prop_kit == "indoor_only" then 2.4 else 1.4
				if npc_wait_t[h.id] >= need_wait then
					local adopted: string? = nil
					if h.adopt_existing then
						adopted = Talk.find_existing_venue_npc("hotel_" .. h.id, h.desk.x, h.desk.y, h.desk.z, 7.0, npc_handles)
					end
					if adopted ~= nil then
						npc_spawned[h.id] = true
						npc_adopted[h.id] = true
						npc_handles[h.id] = adopted
						register_hotel_focus(h, adopted)
					else
						local gz = local_ground_z(h.desk.x, h.desk.y, h.desk.z) or h.desk.z
						npc_spawned[h.id] = true
						npc_adopted[h.id] = false
						local request = (clerk_request[h.id] or 0) + 1
						clerk_request[h.id] = request
						npc_cast:spawn_async({
							model = h.npc_model,
							x = h.desk.x, y = h.desk.y, z = gz,
							heading = h.desk.h,
							snap_ground = false, invincible = true,
							block_non_temp_events = true, mission_entity = true,
							tag = "hotel_" .. h.id,
						}, function(p_ent: string?)
							if clerk_request[h.id] ~= request then
								if p_ent and exists(p_ent) then npc_cast:delete(p_ent) end
								return
							end
							if p_ent ~= nil and exists(p_ent) then
								npc_handles[h.id] = p_ent
								Talk.setup_living_npc(p_ent, h.npc_scenario, h.desk.h)
								register_hotel_focus(h, p_ent)
							else
								npc_spawned[h.id] = false
							end
						end)
					end
				end
			elseif d_desk > 92.0 or (npc_handles[h.id] ~= nil and not exists(npc_handles[h.id])) then
				if npc_spawned[h.id] then
					clerk_request[h.id] = (clerk_request[h.id] or 0) + 1
					Focus.unregister("hotel_" .. h.id)
					Talk.release_venue_staff("hotel_" .. h.id, npc_cast, npc_handles[h.id])
					npc_spawned[h.id] = false
					npc_adopted[h.id] = false
					npc_handles[h.id] = nil
				end
				npc_wait_t[h.id] = 0
			elseif d_desk < 55.0 and npc_handles[h.id] ~= nil then
				local pat = if h.prop_kit == "indoor_only" then nil else HOTEL_PATROL
				Talk.maintain_living_npc(npc_handles[h.id], h.desk.x, h.desk.y, h.desk.z, h.desk.h, h.npc_scenario, pat)
			end

			-- Physical Walk-In Door Lock/Unlock + Y Hotel Elevators (ZERO teleports!)
			if check_doors and (d_room < 45.0 or d_desk < 45.0) then
				if hrs > 0 then
					set_hotel_access(h, true, false)
				else
					if d_room > 5.0 then set_hotel_access(h, false, false) end
				end
			end

			-- Stream in-room minibar prop & detect player physically inside their rented room!
			if hrs > 0 and d_room < 22.0 and math.abs(pz - u.room.z) < 3.5 then
				ensure_minibar_prop(h)
				if d_room < 6.0 and on_foot then
					active_room_h = h
				end
			elseif d_room > 40.0 or hrs <= 0 then
				release_minibar_prop(h.id)
			end
		end
	end

	-- Native In-Room Prompts: Minibar/Room Service + In-Room Wardrobe + Guaranteed Suite Bed!
	if active_room_h ~= nil and not is_list_open() and not Cinematics.is_active() and not G.is_other_ui_active("hotel_menu") and px and py and pz then
		local rh = active_room_h
		local ru = active_unit_for(rh)
		local mbx, mby, mbz = ru.minibar.x, ru.minibar.y, ru.minibar.z
		local mb_ent = minibar_props[rh.id]
		if exists(mb_ent) then
			local ex, ey, ez = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", mb_ent, true)
			if ex and ey and ez then mbx, mby, mbz = ex, ey, ez end
		end
		-- 1. Buyable Room Minibar / Food prompt anchored strictly beside the physical minibar prop
		local d_mb = dist2d(px, py, mbx, mby)
		if d_mb < 2.1 then
			if room_minibar_hid ~= ru.unit_id or (room_minibar_prompt ~= nil and not room_minibar_prompt:exists()) then
				if room_minibar_prompt ~= nil then pcall(function() room_minibar_prompt:remove() end) end
				if ok_gui and type(GameUI) == "table" and type(GameUI.prompt) == "function" then
					local okp, ph = pcall(GameUI.prompt, {
						text = I18n.t("room_minibar"),
						at = { x = mbx, y = mby, z = mbz + 0.85 },
						on_press = function() open_native_minibar_menu(rh) end,
					})
					if okp and ph ~= nil then
						room_minibar_prompt = ph
						room_minibar_hid = ru.unit_id
					end
				end
			end
		elseif room_minibar_prompt ~= nil then
			pcall(function() room_minibar_prompt:remove() end)
			room_minibar_prompt = nil
			room_minibar_hid = ""
		end

		-- 2. In-Room Wardrobe Prompt (opposite side of suite from minibar)
		local wx, wy, wz = ru.room.x - (mbx - ru.room.x), ru.room.y - (mby - ru.room.y), ru.room.z
		local d_w = dist2d(px, py, wx, wy)
		if d_mb >= 2.1 and d_w < 2.0 then
			if room_wardrobe_hid ~= ru.unit_id or (room_wardrobe_prompt ~= nil and not room_wardrobe_prompt:exists()) then
				if room_wardrobe_prompt ~= nil then pcall(function() room_wardrobe_prompt:remove() end) end
				if ok_gui and type(GameUI) == "table" and type(GameUI.prompt) == "function" then
					local okp, ph = pcall(GameUI.prompt, {
						text = "Room Wardrobe",
						at = { x = wx, y = wy, z = wz + 0.90 },
						on_press = function() open_room_wardrobe_menu(rh) end,
					})
					if okp and ph ~= nil then
						room_wardrobe_prompt = ph
						room_wardrobe_hid = ru.unit_id
					end
				end
			end
		elseif room_wardrobe_prompt ~= nil then
			pcall(function() room_wardrobe_prompt:remove() end)
			room_wardrobe_prompt = nil
			room_wardrobe_hid = ""
		end

		-- 3. Guaranteed Suite Bed prompt (only when standing right next to the bed and leonida_sleep didn't already show it!)
		if not near_bed_from_sleep and d_mb >= 2.1 and d_w >= 2.0 and dist2d(px, py, ru.room.x, ru.room.y) < 2.2 then
			if room_bed_hid ~= ru.unit_id or (room_bed_prompt ~= nil and not room_bed_prompt:exists()) then
				if room_bed_prompt ~= nil then pcall(function() room_bed_prompt:remove() end) end
				if ok_gui and type(GameUI) == "table" and type(GameUI.prompt) == "function" then
					local okp, ph = pcall(GameUI.prompt, {
						text = I18n.t("sleep_bed"),
						at = { x = ru.room.x, y = ru.room.y, z = ru.room.z + 0.85 },
						on_press = function()
							vise.events.emit("leonida:trigger_sleep", {
								title = rh.name .. " · " .. ru.label,
								x = ru.room.x, y = ru.room.y, z = ru.room.z, h = ru.room.h,
							})
						end,
					})
					if okp and ph ~= nil then
						room_bed_prompt = ph
						room_bed_hid = ru.unit_id
					end
				end
			end
		elseif room_bed_prompt ~= nil then
			pcall(function() room_bed_prompt:remove() end)
			room_bed_prompt = nil
			room_bed_hid = ""
		end
	else
		clear_room_prompts()
	end

	Focus.tick(step, is_list_open() or Cinematics.is_active())
	UI.tick(step)
end)

vise.on_unload(function(reason: string)
	if reason == "shutdown" then return end
	if is_list_open() then close_list() end
	G.ui_release("hotel_menu")
	Cinematics.stop()
	Talk.stop()
	clear_room_prompts()
	set_starlet_unboarded(false)
	for _, h in ipairs(HOTELS) do
		Talk.release_venue_props("hotel_" .. h.id)
		release_minibar_prop(h.id)
		if npc_adopted[h.id] then
			Talk.release_adopted_npc("hotel_" .. h.id, npc_handles[h.id])
		end
	end
	Focus.clear_all()
	clear_blips()
	pcall(function() npc_cast:cleanup() end)
end)
