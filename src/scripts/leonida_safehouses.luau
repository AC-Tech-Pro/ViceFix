--!strict
-- Leonida Safehouses v6.0: Multi-Garage & Multi-Spot Estates, Waterfront Moorings, Beds & Kitchens (`scripts/leonida_safehouses.luau`)
--
-- Guarantees every single bought Homestead residence & standalone garage delivers the complete GTA VI experience:
--   1. MULTI-GARAGE & MULTI-SPOT STORAGE: Imports ALL 61 surveyed Homestead car parking bays (`parking.tsv`)
--      PLUS ALL 7 waterfront boat moorings (`moorings.tsv`) PLUS dedicated bay for 10th Ave Apartment!
--      * Star Island Mansion: 7 Car Bays + 2 Waterfront Boat Moorings!
--      * Leaf Links Mansion: 5 Car Bays!
--      * Watson Lake House: 5 Car Bays + 1 Boat Mooring!
--      * Vespucci Mansion: 4 Car Bays + 1 Boat Mooring!
--      * Capri / Key Lento (+3 Boat Moorings) / Tallaloko / Waning Sands: 3 Car Bays each!
--      * 7 Mid-Size Homes & Bigger Standalone Garages (`05ed16a9`, `42185437`): 2 Car Bays each!
--      Every bay persists independently and streams its saved vehicle physically when you approach!
--   2. WORKING BED: Guaranteed `Sleep in Safehouse Bed` prompt inside every bought home.
--   3. PHYSICAL KITCHEN / FRIDGE FOOD ACCESS: Anchors directly onto real kitchen fridge/counter props inside
--      each home (scanned live via verified GTA VI fridge/appliance hashes) with real eat/drink animations
--      and smooth native GTA VI health/stamina HUD bar refill!

local UI = require("ui_kit")
local World = require("world_helpers")
local NpcDirector = require("npc_director")
local Catalog = require("leonida_catalog")
local Talk = require("leonida_npc_talk")
local Dialogue = require("leonida_dialogue")
local Focus = require("leonida_npc_focus")
local Cinematics = require("leonida_cinematics")
local G = require("leonida_ui")
local I18n = require("leonida_i18n")
local Cleanup = require("leonida_cleanup")
local Protagonist = require("leonida_protagonist")

local fam_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })

local ok_gui, GameUI = pcall(function()
	return require("game_ui")
end)

local WALLET = 0x96F2DE61
local BUCKME = 0x545AA73A
local JASON_HASH = Protagonist.JASON_MODEL
local LUCIA_HASH = Protagonist.LUCIA_MODEL
local TOMAS_HASH = "0x5640FC525A6C67C8" -- vise-validate: model-hash (cs_tomas_toddler)
local RYDEME_CAB_1 = "0xBCAF15C845737BDD" -- vise-validate: model-hash (vivanite)
local RYDEME_CAB_2 = "0x72373068D9E0599E" -- vise-validate: model-hash (stanier)
local PARTNER_CAR_JASON = "0x9132B1FA6B156C7C" -- vise-validate: model-hash
local PARTNER_CAR_LUCIA = "0x53A3F4AE497E0C3B" -- vise-validate: model-hash
local DRIVER_HASH = "0x6E1532FDBD31239D" -- vise-validate: model-hash
local PROP_DUFFEL = "0xEA4BEE3A1CE77FE8" -- vise-validate: model-hash (prop_am_bag_player_duffle_gym_02a)
local PROP_SUITCASE_1 = "0x87B85BA00CF6BC27" -- vise-validate: model-hash (prop_am_luggage_01a)
local PROP_RUCKSACK = "0xCBC44C77A3DF5B86" -- vise-validate: model-hash (prop_am_bag_player_rucksack_leather_01a)

local INP_DPAD_RIGHT = vise.joaat("INPUT_FRONTEND_RIGHT")
local INP_LB = vise.joaat("INPUT_FRONTEND_LB")
local INP_RB = vise.joaat("INPUT_FRONTEND_RB")
local VK_G = 0x47
local DEG2RAD = math.pi / 180.0
local DOOR_FLAGS_PERMANENTLY_LOCKED = 0x01000001
local BONE_RIGHT_HAND = 57005

local NO_ENTITY = string.rep("\0", 16)
local SCEN_EAT_SANDWICH = 0xA399EA23
local SCEN_DRINK_BOTTLE = 0x68AA60CB
local SCEN_DRINK_COFFEE = 0x03440D83

-- Verified GTA VI 1.0.2.1 Wardrobe & Closet Props (`catalog.db`)
local WARDROBE_PROP_HASHES: { string } = {
	"0xD2C5EA1B67598BF0", -- vise-validate: model-hash (prop_am_wardrobe_01a)
	"0x55D4C39A585BCD93", -- vise-validate: model-hash (prop_am_furnset02_wardrobe_01a)
	"0x6B896906E5B3F8CE", -- vise-validate: model-hash (prop_am_furnset02_wardrobe_01b)
	"0x2F32DEFC1AD80FA7", -- vise-validate: model-hash (prop_am_code_ib_wardrobe_01a)
	"0x3AD912C98AA2DF9D", -- vise-validate: model-hash (prop_am_code_ib_wardrobe_01b)
	"0x3DBBB17D1389EF05", -- vise-validate: model-hash (mint_wardrobe_wooden_01a)
	"0x9FC7564FEC320496", -- vise-validate: model-hash (prop_am_door_int_hsb_closetdoor_01a)
	"0x3A012C111AF9FD45", -- vise-validate: model-hash (prop_am_door_int_vi08_closet)
}

-- All 35 verified GTA VI 1.0.2.1 Refrigerator, Bar Fridge, Microwave & Water Cooler props (from Homestead designs.tsv)
-- Anchors "Safehouse Fridge & Kitchen" directly onto the REAL physical appliance inside owned homes!
local KITCHEN_PROP_HASHES: { string } = {
	-- Full Refrigerators
	"0x4AB6E467100191DC", "0x132342C7EEB5D4E3", "0xC101B6CEC6215DFC", -- vise-validate: model-hash
	"0x61F4C7DB5F802A50", "0xE9BF4E579399B71E", "0x3F7048F8AD6E49BF", -- vise-validate: model-hash
	"0xAE3E9A3FFF82F498", "0x51F7E5E643E47695", "0x93F2E042F4F0257E", -- vise-validate: model-hash
	"0xEE64DA95FB64DDB0", -- vise-validate: model-hash
	-- Bar Fridges & Mini-Fridges
	"0x31902FAE0A65CAE2", "0xE033F57265F4ED29", "0x8C9270807ED3983F", -- vise-validate: model-hash
	"0xF18483AAE926B136", "0x6BA4D6AC1E394A7E", "0x1867364B73ECF974", -- vise-validate: model-hash
	"0x3D341A2DCE257316", "0x6B808B5F3A73ED86", "0x469D4F75B05392A1", -- vise-validate: model-hash
	"0xEC902161AD12FE27", "0xCBE4CB832A38E00C", "0xE30D6F666148E5DF", -- vise-validate: model-hash
	"0x531E7B9EF7713EBB", "0x7635609F69C9025B", "0x64E64543A6F51B8A", -- vise-validate: model-hash
	"0xFF8572E17A6FABB7", "0x08B98704C39E37A7", -- vise-validate: model-hash
	-- Microwaves & Water Coolers
	"0x60D3FE6D38D5B246", "0x532B410D06463303", "0xD14643BB5E36039F", -- vise-validate: model-hash
	"0x180F20091BACE24D", "0x47C5E156D8B4B17B", "0x083AC99469C83C00", -- vise-validate: model-hash
	"0x77447AAFE4F63593", "0xFEE89C02DFC7562F", -- vise-validate: model-hash
}

export type BayDef = {
	x: number, y: number, z: number, h: number,
	kind: string, -- "car" | "boat"
	label: string,
}

export type HomeDef = {
	id: string,
	name: string,
	interior: { x: number, y: number, z: number }?, -- nil for standalone garages
	kitchen: { x: number, y: number, z: number }?,
	radius: number,
	bays: { BayDef },
}

local function car_bay(x: number, y: number, z: number, deg: number, idx: number, tot: number): BayDef
	local lbl = if tot > 1 then string.format("Garage Bay %d / %d", idx, tot) else "Garage Bay"
	return { x = x, y = y, z = z, h = deg * DEG2RAD, kind = "car", label = lbl }
end

local function boat_bay(x: number, y: number, z: number, deg: number, idx: number, tot: number): BayDef
	local lbl = if tot > 1 then string.format("Boat Mooring %d / %d", idx, tot) else "Boat Mooring"
	return { x = x, y = y, z = z, h = deg * DEG2RAD, kind = "boat", label = lbl }
end

-- All 18 Homestead Residences + 9 Standalone Homestead Garages with ALL 61 car bays & 7 boat moorings!
local HOMES: { HomeDef } = {
	{
		id = "4c4e5260", name = "10th Ave Apartment",
		interior = { x = -998.4, y = 1075.3, z = 6.1 },
		kitchen  = { x = -999.6, y = 1074.0, z = 6.1 },
		radius = 9.0,
		bays = { car_bay(-1005.5, 1063.4, 4.35, 90.0, 1, 1) },
	},
	{
		id = "fdbe4eb2", name = "9th Ave House",
		interior = { x = -780.4, y = 1476.9, z = 4.0 },
		kitchen  = { x = -779.2, y = 1475.4, z = 4.0 },
		radius = 10.0,
		bays = {
			car_bay(-788.13, 1476.78, 3.7, 311.8, 1, 2),
			car_bay(-782.61, 1481.30, 3.6, 310.0, 2, 2),
		},
	},
	{
		id = "7dbeff7e", name = "Capri Mansion",
		interior = { x = -6661.0, y = -263.7, z = 5.7 },
		kitchen  = { x = -6659.5, y = -262.0, z = 5.7 },
		radius = 15.0,
		bays = {
			car_bay(-6666.2, -264.2, 5.7, 90.0, 1, 3),
			car_bay(-6668.6, -266.0, 5.7, 90.0, 2, 3),
			car_bay(-6659.0, -271.2, 5.7, 90.0, 3, 3),
		},
	},
	{
		id = "d320f240", name = "Star Island Mansion",
		interior = { x = 592.2, y = 393.2, z = 7.8 },
		kitchen  = { x = 602.3, y = 372.5, z = 3.8 },
		radius = 32.0,
		bays = {
			car_bay(603.95, 370.97, 4.8, 120.0, 1, 7),
			car_bay(600.58, 373.31, 4.8, 135.0, 2, 7),
			car_bay(603.12, 375.57, 4.8, 105.0, 3, 7),
			car_bay(617.17, 378.94, 4.7, 209.0, 4, 7),
			car_bay(620.60, 387.29, 4.7, 298.0, 5, 7),
			car_bay(613.36, 399.99, 4.8,  30.0, 6, 7),
			car_bay(603.16, 393.76, 4.8,  30.0, 7, 7),
			boat_bay(510.7, 391.0, 0.3, 15.0, 1, 2),
			boat_bay(522.8, 394.2, 0.3, 15.0, 2, 2),
		},
	},
	{
		id = "b577b050", name = "Leaf Links Mansion",
		interior = { x = 537.4, y = 2288.2, z = 4.3 },
		kitchen  = { x = 536.0, y = 2286.8, z = 4.3 },
		radius = 24.0,
		bays = {
			car_bay(519.82, 2260.84, 3.9, 268.0, 1, 5),
			car_bay(556.26, 2262.77, 3.9, 181.0, 2, 5),
			car_bay(545.95, 2257.16, 3.9,  92.0, 3, 5),
			car_bay(531.00, 2256.56, 3.9,  93.0, 4, 5),
			car_bay(512.27, 2258.99, 3.9,   2.0, 5, 5),
		},
	},
	{
		id = "73d16432", name = "Belville House",
		interior = { x = -1444.0, y = 2986.4, z = 15.2 },
		kitchen  = { x = -1442.5, y = 2985.5, z = 15.2 },
		radius = 12.0,
		bays = {
			car_bay(-1435.30, 2992.10, 15.3, 0.0, 1, 2),
			car_bay(-1433.35, 2982.35, 15.1, 0.0, 2, 2),
		},
	},
	{
		id = "a3291a6f", name = "Lake Bonner House",
		interior = { x = -15.9, y = 3507.9, z = 3.7 },
		kitchen  = { x = -14.8, y = 3506.5, z = 3.7 },
		radius = 12.0,
		bays = {
			car_bay(-22.2, 3505.4, 3.7, 0.0, 1, 2),
			car_bay(-18.8, 3511.9, 3.7, 0.0, 2, 2),
		},
	},
	{
		id = "0ce641d5", name = "Salton House",
		interior = { x = -1356.46, y = -726.73, z = 4.48 },
		kitchen  = { x = -1355.2, y = -727.7, z = 3.6 },
		radius = 10.0,
		bays = {
			car_bay(-1351.41, -723.15, 3.5, 204.0, 1, 2),
			car_bay(-1353.71, -718.25, 3.5, 206.0, 2, 2),
		},
	},
	{
		id = "d12694f8", name = "Hamlet Cottage",
		interior = { x = -2668.8, y = -3226.7, z = 6.7 },
		kitchen  = { x = -2667.5, y = -3225.4, z = 6.7 },
		radius = 10.0,
		bays = { car_bay(-2662.5, -3212.8, 6.8, 0.0, 1, 1) },
	},
	{
		id = "7260b9a4", name = "Lake Tallaloko Cabin",
		interior = { x = -1958.5, y = 7047.4, z = 44.8 },
		kitchen  = { x = -1957.2, y = 7046.0, z = 44.8 },
		radius = 12.0,
		bays = {
			car_bay(-1970.8, 7034.9, 43.5, 0.0, 1, 3),
			car_bay(-1971.8, 7040.0, 43.2, 0.0, 2, 3),
			car_bay(-1978.0, 7034.1, 43.4, 0.0, 3, 3),
		},
	},
	{
		id = "3bd46e8b", name = "Watson Lake House",
		interior = { x = -4578.9, y = -2939.8, z = 6.3 },
		kitchen  = { x = -4577.5, y = -2941.2, z = 6.3 },
		radius = 14.0,
		bays = {
			car_bay(-4585.5, -2933.8, 2.5, 0.0, 1, 5),
			car_bay(-4561.1, -2936.1, 2.7, 0.0, 2, 5),
			car_bay(-4570.3, -2958.1, 3.0, 0.0, 3, 5),
			car_bay(-4577.7, -2945.0, 2.4, 0.0, 4, 5),
			car_bay(-4577.2, -2956.0, 2.8, 0.0, 5, 5),
			boat_bay(-4639.5, -2883.2, 0.3, 57.0, 1, 1),
		},
	},
	{
		id = "bf423ee1", name = "Kelly County House",
		interior = { x = -2585.3, y = 4244.0, z = 23.2 },
		kitchen  = { x = -2584.0, y = 4242.8, z = 23.2 },
		radius = 12.0,
		bays = {
			car_bay(-2580.20, 4234.70, 23.2, 302.0, 1, 2),
			car_bay(-2588.62, 4227.36, 23.0, 303.0, 2, 2),
		},
	},
	{
		id = "28f9b969", name = "Southside House",
		interior = { x = -1874.5, y = -2074.7, z = 5.8 },
		kitchen  = { x = -1873.3, y = -2073.5, z = 5.8 },
		radius = 11.0,
		bays = {
			car_bay(-1865.07, -2079.67, 4.9, 332.0, 1, 2),
			car_bay(-1861.37, -2072.82, 4.8, 331.0, 2, 2),
		},
	},
	{
		id = "7778f46e", name = "Vespucci Mansion",
		interior = { x = 481.9, y = 1210.6, z = 2.9 },
		kitchen  = { x = 483.2, y = 1212.0, z = 2.9 },
		radius = 24.0,
		bays = {
			car_bay(504.96, 1211.95, 2.9, 196.0, 1, 4),
			car_bay(501.90, 1211.70, 2.9, 195.0, 2, 4),
			car_bay(496.71, 1226.34, 2.9, 159.0, 3, 4),
			car_bay(500.78, 1229.89, 2.8,  94.0, 4, 4),
			boat_bay(451.5, 1200.0, 0.3, 17.0, 1, 1),
		},
	},
	{
		id = "5cdf19a0", name = "Peacock Bay Houseboat",
		interior = { x = -783.8, y = -1978.5, z = 2.3 },
		kitchen  = { x = -782.4, y = -1977.4, z = 2.3 },
		radius = 11.0,
		bays = {
			car_bay(-861.52, -1990.60, 2.6, 331.0, 1, 2),
			car_bay(-858.62, -1992.19, 2.6, 331.0, 2, 2),
		},
	},
	{
		id = "41b30a9c", name = "Waning Sands Trailer",
		interior = { x = -920.9, y = 4021.0, z = 29.9 },
		kitchen  = { x = -919.6, y = 4020.2, z = 29.9 },
		radius = 9.0,
		bays = {
			car_bay(-915.67, 4016.42, 29.06, 106.0, 1, 3),
			car_bay(-913.37, 4023.95, 29.30,  43.0, 2, 3),
			car_bay(-912.68, 4034.35, 29.20,  53.0, 3, 3),
		},
	},
	{
		id = "255caea2", name = "Ocean Beach Condo",
		interior = { x = 1480.1, y = 1172.7, z = 16.1 },
		kitchen  = { x = 1481.4, y = 1171.6, z = 16.1 },
		radius = 9.0,
		bays = { car_bay(1461.73, 1146.64, 3.6, 0.0, 1, 1) },
	},
	{
		id = "ffb7abc1", name = "Key Lento Stilt House",
		interior = { x = -2351.63, y = -5522.83, z = 8.42 },
		kitchen  = { x = -2350.2, y = -5523.8, z = 8.42 },
		radius = 12.0,
		bays = {
			car_bay(-2350.37, -5532.45, 2.9,   5.0, 1, 3),
			car_bay(-2338.74, -5529.79, 3.0, 359.0, 2, 3),
			car_bay(-2338.70, -5537.76, 2.9,   2.0, 3, 3),
			boat_bay(-2368.7, -5509.1, 0.3, 101.0, 1, 3),
			boat_bay(-2389.0, -5521.0, 0.3,  20.0, 2, 3),
			boat_bay(-2374.0, -5528.0, 0.3, 350.0, 3, 3),
		},
	},
	-- Standalone Homestead Garages (multi-spot bays for bigger lock-ups!)
	{
		id = "05ed16a9", name = "Ocean Beach Double Garage", radius = 0.0,
		bays = {
			car_bay(1659.90, 446.06, 2.92, 77.3, 1, 2),
			car_bay(1658.38, 439.09, 2.92, 77.3, 2, 2),
		},
	},
	{
		id = "42185437", name = "North Canal Double Garage", radius = 0.0,
		bays = {
			car_bay(-348.79, 1708.18, 3.74, 60.7, 1, 2),
			car_bay(-345.67, 1714.32, 3.74, 60.7, 2, 2),
		},
	},
	{ id = "0c91daf5", name = "Marsh Bend Garage", radius = 0.0, bays = { car_bay(-2345.03, -3426.89, 9.47, 90.9, 1, 1) } },
	{ id = "299521c5", name = "Crosstown Garage",  radius = 0.0, bays = { car_bay(-1369.25, -379.58, 3.90, 294.1, 1, 1) } },
	{ id = "5eebe2fe", name = "Underpass Garage",  radius = 0.0, bays = { car_bay(-673.32, 1382.46, 3.39, 321.0, 1, 1) } },
	{ id = "c00677c7", name = "Kelly County Garage", radius = 0.0, bays = { car_bay(-2924.00, 4213.85, 23.52, 117.5, 1, 1) } },
	{ id = "db6118b4", name = "Ocean Strip Garage", radius = 0.0, bays = { car_bay(1947.08, 862.62, 4.53, 263.2, 1, 1) } },
	{ id = "f4b14cd5", name = "Key Lento Garage",  radius = 0.0, bays = { car_bay(-2325.73, -5705.73, 4.16, 20.1, 1, 1) } },
	{ id = "f9a969e8", name = "Palm Key Garage",   radius = 0.0, bays = { car_bay(-3989.46, -3001.86, 5.27, 188.7, 1, 1) } },
	{ id = "1a31c7f5", name = "Crosstown West Annex", radius = 0.0, bays = { car_bay(-1407.90, -702.20, 3.60, 90.0, 1, 1) } },
	{ id = "9eb155fe", name = "North Surf Garage", radius = 0.0, bays = { car_bay(1511.30, 2052.30, 6.00, 90.0, 1, 1) } },
	{ id = "b1d2df11", name = "Ocean Mile Garage", radius = 0.0, bays = { car_bay(1830.10, 1017.70, 4.10, 180.0, 1, 1) } },
}

type KitchenItem = { label: string, heal: number, scen: number }
local KITCHEN_MENU: { KitchenItem } = {
	{ label = "Brew Fresh Coffee",    heal = 35,  scen = SCEN_DRINK_COFFEE },
	{ label = "Grab Cold Drink",      heal = 30,  scen = SCEN_DRINK_BOTTLE },
	{ label = "Make Deli Sandwich",   heal = 70,  scen = SCEN_EAT_SANDWICH },
	{ label = "Eat Home-Cooked Meal", heal = 100, scen = SCEN_EAT_SANDWICH },
}

local veh_key_was_down = false
local outfit_preset_idx = 0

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
	if UI.hooks.sound then pcall(UI.hooks.sound, name) end
end

local function hint(title: string, body: string, sec: number?)
	if ok_gui and type(GameUI) == "table" and type(GameUI.notice) == "function" then
		pcall(GameUI.notice, "tip", title, body, { seconds = sec or 5 })
	end
end

-- ---------------------------------------------------------------------------
-- Ownership + Multi-Bay Persistent Safehouse Storage (`vise.storage`)
-- ---------------------------------------------------------------------------
export type ParkedRec = {
	model: string,
	name: string,
	pcol: number,
	scol: number,
}

local owned_homes: { [string]: boolean } = {}
local parked_bays: { [string]: ParkedRec } = {} -- "<home_id>:<bay_idx>" -> saved vehicle
local spawned_bays: { [string]: string } = {}   -- "<home_id>:<bay_idx>" -> live vehicle handle
local main_safehouse_id: string = ""
local story_final_mission_done: boolean = false
local story_best_ending_live: boolean = false
local story_best_ending_saved: boolean = false
local story_rel_broken: boolean = false
local story_lab_override: boolean? = nil
local tomas_at_main_home: boolean = false

local function home_price(h: HomeDef): number
	local spec = Catalog.property_by_id(h.id)
	if spec ~= nil and spec.price > 0 then return spec.price end
	-- Grounded fallback pricing matching Homestead estates by bay count & interior presence
	if h.interior == nil then return 45000 end
	local nb = #h.bays
	if nb >= 6 then return 950000 elseif nb >= 4 then return 450000 elseif nb >= 3 then return 185000 elseif nb == 2 then return 95000 end
	return 48000
end

local function current_protagonist(): ("jason" | "lucia")
	return Protagonist.current()
end

-- Strict zero-spoiler best-ending gate (LW-15 / List 4 Item 29):
-- ONLY true when:
--   1. Active session is Story Mode (`G.is_story_mode()`),
--   2. Active playthrough has verified Best Ending (`"The End of the Road"` in any of GTA VI's
--      13 official locales + Achievement 6 unlocked, OR persisted inside THIS specific SARC save slot's
--      `best_ending_verified` flag so later side missions never revoke Tomás), AND
--   3. Live `g_TemperamentMgr + 0x190` confirms Jason & Lucia's relationship is NOT broken (`rel_broken == false`).
-- A brand-new Chapter 1 save slot has `story_best_ending_saved == false` and latest save title
-- `"Gone Fishing"` -> returns FALSE with ZERO spoilers even if Achievement 6 is globally unlocked!
local function is_best_ending_unlocked(): boolean
	if story_lab_override ~= nil then
		return story_lab_override == true
	end
	if not G.is_story_mode() then return false end
	if not story_final_mission_done then return false end
	if story_rel_broken then return false end
	if not (story_best_ending_live or story_best_ending_saved) then return false end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	return exists(ped)
end

local function get_money(bucket: number): number
	local v = ncall("VISE::_ADD_CASH", "u32,i64->i64", bucket, 0)
	return if type(v) == "number" and v == v then math.max(0, math.floor(v)) else 0
end

local function charge_player(amount: number): boolean
	if amount <= 0 then return true end
	if get_money(BUCKME) >= amount then
		ncall("VISE::_ADD_CASH", "u32,i64->i64", BUCKME, -amount)
		return true
	end
	if get_money(WALLET) >= amount then
		ncall("VISE::_ADD_CASH", "u32,i64->i64", WALLET, -amount)
		return true
	end
	return false
end

local function send_phone_text(sender: string, text: string)
	if ok_gui and type(GameUI) == "table" and type(GameUI.phone) == "table" and type(GameUI.phone.message) == "function" then
		pcall(GameUI.phone.message, { sender = sender, from = sender, title = sender, body = text, text = text })
	end
end

local active_call_id: number? = nil
local function show_phone_call(caller: string, status: string)
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.phone) == "table") then return end
	-- Reuse active call via call_update when already connected (zero leaked call IDs!)
	if active_call_id ~= nil and type(GameUI.phone.call_update) == "function" then
		pcall(GameUI.phone.call_update, active_call_id, { caller = caller, status = status, state = "connected" })
		return
	end
	if type(GameUI.phone.call_show) == "function" then
		local okc, cid = pcall(GameUI.phone.call_show, { caller = caller, status = status, state = "connected" })
		if okc and type(cid) == "number" then active_call_id = cid end
	end
end

local function end_phone_call()
	if active_call_id ~= nil and ok_gui and type(GameUI) == "table" and type(GameUI.phone) == "table" and type(GameUI.phone.call_end) == "function" then
		pcall(GameUI.phone.call_end, active_call_id)
	end
	active_call_id = nil
end

local function build_spots_map(): { [string]: number }
	local spots: { [string]: number } = {}
	for _, h in ipairs(HOMES) do
		local c = 0
		for _, b in ipairs(h.bays) do
			if b.kind == "car" then c += 1 end
		end
		spots[h.id] = math.max(1, c)
	end
	return spots
end

local function emit_owned_homestead_sync(extra_ids: { string }?)
	local ids: { string } = {}
	local seen: { [string]: boolean } = {}
	for id, on in pairs(owned_homes) do
		if on then table.insert(ids, id); seen[id] = true end
	end
	if extra_ids ~= nil then
		for _, id in ipairs(extra_ids) do
			if not seen[id] then table.insert(ids, id); seen[id] = true end
		end
	end
	pcall(vise.events.emit, "leonida:homestead_owned", {
		ids = ids,
		spots = build_spots_map(),
	})
end

-- Safely unlock physical doors of an owned property (strictly honoring `flags ~= 0x01000001`!)
local unlocked_home_doors: { [string]: boolean } = {}
local function unlock_deeded_home_doors(h: HomeDef)
	local anchors: { { x: number, y: number, z: number } } = {}
	if h.interior ~= nil then table.insert(anchors, h.interior) end
	if #h.bays > 0 then table.insert(anchors, { x = h.bays[1].x, y = h.bays[1].y, z = h.bays[1].z }) end
	for _, pt in ipairs(anchors) do
		local ok, did = pcall(vise.native.call, "VISE::_DOOR_FIND_NEAREST", "f32,f32,f32,f32->u64",
			pt.x, pt.y, pt.z, 9.5)
		if ok and type(did) == "string" and did ~= "" and did ~= "0x0" and did ~= "0x0000000000000000" then
			local ok2, found, flags = pcall(vise.native.call, "VISE::_DOOR_GET_INFO", "u64->b,u32,f32,f32", did)
			if ok2 and found == true and flags ~= DOOR_FLAGS_PERMANENTLY_LOCKED then
				ncall("OBJECT::_REQUEST_SET_DOOR_FLAGS", "u64,b,i32,i32,i32->", did, true, 1, 0, 0)
				unlocked_home_doors[h.id] = true
			end
		end
	end
end

-- Bi-directional Homestead ledger sync routed cleanly via `mod_manager_bridge.asi` (outside Luau sandbox!)
local function sync_homestead_ledger_buy(h: HomeDef, price: number)
	pcall(vise.events.emit, "vicefix:homestead_ledger_append", {
		id = h.id,
		name = h.name,
		price = math.floor(price),
		account = "BuckMe",
		action = "buy",
		source = "vf_walkup",
	})
end

local function bay_key(home_id: string, bay_idx: number): string
	return home_id .. ":" .. tostring(bay_idx)
end

do
	local oh = vise.storage.get("owned_homes")
	if type(oh) == "table" then
		for k, v in pairs(oh) do
			if type(k) == "string" and v == true then owned_homes[k] = true end
		end
	end
	-- Load multi-bay storage (and migrate legacy single-bay `parked_cars[home_id]` -> `:1` cleanly!)
	local pb = vise.storage.get("parked_bays")
	if type(pb) == "table" then
		for k, v in pairs(pb) do
			if type(k) == "string" and type(v) == "table" and type(v.model) == "string" then
				parked_bays[k] = {
					model = v.model,
					name = tostring(v.name or "Saved Vehicle"),
					pcol = tonumber(v.pcol) or 0,
					scol = tonumber(v.scol) or 0,
				}
			end
		end
	end
	local legacy = vise.storage.get("parked_cars")
	if type(legacy) == "table" then
		for k, v in pairs(legacy) do
			if type(k) == "string" and type(v) == "table" and type(v.model) == "string" then
				local bk = bay_key(k, 1)
				if parked_bays[bk] == nil then
					parked_bays[bk] = {
						model = v.model,
						name = tostring(v.name or "Saved Vehicle"),
						pcol = tonumber(v.pcol) or 0,
						scol = tonumber(v.scol) or 0,
					}
				end
			end
		end
	end
	local ms = vise.storage.get("main_safehouse_id")
	if type(ms) == "string" and ms ~= "" then main_safehouse_id = ms end
	local tf = vise.storage.get("tomas_at_main_home")
	if type(tf) == "boolean" then tomas_at_main_home = tf end
	local be = vise.storage.get("best_ending_verified")
	if type(be) == "boolean" then story_best_ending_saved = be end
end

local function save_safehouses()
	pcall(vise.storage.set, "owned_homes", owned_homes)
	pcall(vise.storage.set, "parked_bays", parked_bays)
	pcall(vise.storage.set, "main_safehouse_id", main_safehouse_id)
	pcall(vise.storage.set, "tomas_at_main_home", tomas_at_main_home)
	if story_best_ending_saved then
		pcall(vise.storage.set, "best_ending_verified", true)
	end
end

vise.events.on("vicefix:story_progress", function(p: any)
	if type(p) ~= "table" then return end
	if p.source == "lab_rpc" then
		-- Deterministic Lab verification hook (never corrupts the user's real SARC save flag!)
		if p.reset == true then
			story_lab_override = nil
		elseif type(p.best_ending) == "boolean" then
			story_lab_override = (p.final_mission_done ~= false) and p.best_ending
		elseif type(p.final_mission_done) == "boolean" then
			story_lab_override = p.final_mission_done
		end
		return
	end
	if type(p.final_mission_done) == "boolean" then
		story_final_mission_done = p.final_mission_done
	end
	if type(p.rel_broken) == "boolean" then
		story_rel_broken = p.rel_broken
	end
	if type(p.best_ending) == "boolean" then
		story_best_ending_live = p.best_ending
		if p.best_ending == true and p.final_mission_done == true and p.rel_broken ~= true and not story_best_ending_saved then
			story_best_ending_saved = true
			pcall(vise.storage.set, "best_ending_verified", true)
		end
	end
end)

vise.events.on("vicefix:safehouse_probe", function(p: any)
	local req_id = if type(p) == "table" then tostring(p.req_id or "") else ""
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	local pm = if exists(ped) then tostring(ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", ped) or "") else ""
	pcall(vise.events.emit, "vicefix:safehouse_probe_res", {
		req_id = req_id,
		best_ending_unlocked = is_best_ending_unlocked(),
		final_mission_done = story_final_mission_done,
		best_ending_live = story_best_ending_live,
		best_ending_saved = story_best_ending_saved,
		rel_broken = story_rel_broken,
		player_model = pm,
	})
end)

local function find_home_by_id(id: string): HomeDef?
	for _, h in ipairs(HOMES) do
		if h.id == id then return h end
	end
	return nil
end

-- ---------------------------------------------------------------------------
-- List 4 Items 24 & 29: Dynamic Main Safehouse, Living Partner Relocation
-- (via RydeMe Ride-Share OR Own Car with Physical Luggage + Belongings)
-- & Strictly Post-Campaign Best-Ending Tomás Companion!
-- ---------------------------------------------------------------------------
type TrackedObjJob = {
	req_id: number,
	model: string,
	kind: string, -- "belonging" | "duffel"
	home_id: string,
	age: number,
}
local tracked_obj_jobs: { TrackedObjJob } = {}
local belongings_props: { string } = {}
local belongings_home_id: string = ""
local live_partner: string? = nil
local live_partner_home: string = ""
local partner_spawning = false
local live_tomas: string? = nil
local live_tomas_home: string = ""
local family_routine_t = 0.0
local partner_cycle = 0
local tomas_cycle = 0

type RelocSeq = {
	home: HomeDef,
	partner_who: "jason" | "lucia",
	use_rydeme: boolean,
	with_tomas: boolean,
	veh_model: string,
	spawn_x: number, spawn_y: number, spawn_z: number,
	phase: string, -- "stream" | "find_veh" | "drive" | "exit" | "walk_in" | "done"
	timer: number,
	veh: string?,
	driver: string?,
	partner: string?,
	bag: string?,
	bag_requested: boolean,
	tomas: string?,
	drop_x: number, drop_y: number, drop_z: number,
}
local reloc_seq: RelocSeq? = nil

local function hex_handle(h: string): string
	local parts = table.create(16)
	for i = 1, 16 do
		parts[i] = string.format("%02x", string.byte(h, i))
	end
	return table.concat(parts)
end

local function delete_ent_clean(h: string?)
	if not exists(h) then return end
	local hs = h :: string
	Cleanup.delete_entity(hs)
end

local function clear_belongings()
	for i = #tracked_obj_jobs, 1, -1 do
		if tracked_obj_jobs[i].kind == "belonging" then
			ncall("VISE::_CREATE_RELEASE", "u32->b", tracked_obj_jobs[i].req_id)
			ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", tracked_obj_jobs[i].model)
			table.remove(tracked_obj_jobs, i)
		end
	end
	for _, pr in ipairs(belongings_props) do delete_ent_clean(pr) end
	table.clear(belongings_props)
	belongings_home_id = ""
end

local function clear_living_family()
	Focus.unregister("safehouse_partner")
	Focus.unregister("safehouse_tomas")
	delete_ent_clean(live_partner); live_partner = nil; live_partner_home = ""
	delete_ent_clean(live_tomas); live_tomas = nil; live_tomas_home = ""
end

local function queue_tracked_obj(kind: string, home_id: string, model: string, x: number, y: number, z: number)
	ncall("STREAMING::REQUEST_MODEL", "u64->", model)
	local req = ncall("VISE::_CREATE_OBJECT_TRACKED", "u64,v3,b->u32", model, x, y, z, false)
	if type(req) == "number" and req > 0 then
		table.insert(tracked_obj_jobs, { req_id = req, model = model, kind = kind, home_id = home_id, age = 0.0 })
	else
		ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", model)
	end
end

local function poll_tracked_objs(dt: number)
	for i = #tracked_obj_jobs, 1, -1 do
		local job = tracked_obj_jobs[i]
		job.age += dt
		local ok, st_code, handle = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", job.req_id)
		if ok and st_code == 2 and exists(handle) then
			local os = handle :: string
			ncall("VISE::_CREATE_RELEASE", "u32->b", job.req_id)
			ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", job.model)
			ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", os, true, true)
			if job.kind == "belonging" then
				if belongings_home_id == job.home_id then
					ncall("OBJECT::PLACE_OBJECT_ON_GROUND_PROPERLY", "h,b,b->b", os, false, false)
					table.insert(belongings_props, os)
				else
					delete_ent_clean(os)
				end
			elseif job.kind == "duffel" then
				if reloc_seq ~= nil and exists(reloc_seq.partner) then
					local pp = reloc_seq.partner :: string
					reloc_seq.bag = os
					local hand_bone = ncall("PED::GET_PED_BONE_INDEX", "h,i32->i32", pp, BONE_RIGHT_HAND)
					local bone_idx = if type(hand_bone) == "number" and hand_bone >= 0 then hand_bone else 0
					ncall("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32,b->",
						os, pp, bone_idx, 0.14, 0.02, -0.06, 0.0, 90.0, 180.0, false, false, false, false, 2, true)
				else
					delete_ent_clean(os)
				end
			end
			table.remove(tracked_obj_jobs, i)
		elseif (ok and (st_code == 0 or st_code == 3)) or job.age > 5.0 then
			ncall("VISE::_CREATE_RELEASE", "u32->b", job.req_id)
			ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", job.model)
			table.remove(tracked_obj_jobs, i)
		end
	end
end

local function spawn_personal_belongings(h: HomeDef)
	if h.interior == nil then return end
	if belongings_home_id == h.id and (#belongings_props > 0 or #tracked_obj_jobs > 0) then return end
	clear_belongings()
	belongings_home_id = h.id
	local ix, iy, iz = h.interior.x, h.interior.y, h.interior.z
	local items = {
		{ mdl = PROP_SUITCASE_1, dx = 1.15,  dy = 0.65,  dz = 0.05 },
		{ mdl = PROP_DUFFEL,     dx = 1.45,  dy = 0.25,  dz = 0.05 },
		{ mdl = PROP_RUCKSACK,   dx = -0.95, dy = 0.85,  dz = 0.05 },
	}
	for _, it in ipairs(items) do
		queue_tracked_obj("belonging", h.id, it.mdl, ix + it.dx, iy + it.dy, iz + it.dz)
	end
end

local function start_indoor_living_routine(ped: string?, is_tomas: boolean)
	if not exists(ped) then return end
	local p = ped :: string
	local hdg = tonumber(ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", p)) or 0.0
	if is_tomas then
		tomas_cycle += 1
		-- Standing living routines only (no phantom air-sitting when no chair exists under spawn point!)
		local pool = { Talk.SCENARIOS.WAIT, Talk.SCENARIOS.CHEER, Talk.SCENARIOS.LEAN_PHONE }
		local sc = pool[(tomas_cycle % #pool) + 1]
		ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", p, sc, -1, false, 0, hdg, false)
	else
		partner_cycle += 1
		local pool = { Talk.SCENARIOS.LEAN_PHONE, SCEN_DRINK_COFFEE, Talk.SCENARIOS.TABLET, Talk.SCENARIOS.ARMS_CROSSED, Talk.SCENARIOS.WAIT }
		local sc = pool[(partner_cycle % #pool) + 1]
		ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", p, sc, -1, false, 0, hdg, false)
	end
end

local function register_tomas_focus(tomas_ped: string)
	if not is_best_ending_unlocked() or not exists(tomas_ped) then return end
	Focus.register({
		id = "safehouse_tomas",
		entity = tomas_ped,
		name = "Tomás",
		role = "Family",
		max_dist = 6.0,
		actions = function(): { Focus.FocusAction }
			local who = current_protagonist()
			local pl = ncall("PLAYER::PLAYER_PED_ID", "->h")
			local pname = if who == "lucia" then "Lucia" else "Jason"
			return {
				{
					label = "Check on Tomás",
					on_press = function()
						local story = Dialogue.next_story("safehouse_tomas", { protagonist = who })
						Talk.play_conversation(tomas_ped, "Tomás", "__player__", story)
						play_snd("select")
					end,
				},
				{
					label = "Comfort Tomás",
					on_press = function()
						-- Speak strictly on PLAYER_PED_ID with native protagonist voice (`"__player__"`)!
						Talk.speak(pl, pname, "__player__", "reply",
							if who == "lucia" then "We're right here, mi amor. Nobody's going anywhere." else "You're safe here with us, little guy.",
							3400)
						play_snd("select")
					end,
				},
				{
					label = "Play With Bear",
					on_press = function()
						ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->",
							tomas_ped, Talk.SCENARIOS.CHEER, 3500, true, 0, -1.0, false)
						play_snd("select")
					end,
				},
			}
		end,
	})
end

local tomas_spawning = false
local function spawn_tomas_inside_main(h: HomeDef)
	if not is_best_ending_unlocked() or not tomas_at_main_home or h.interior == nil then return end
	if (live_tomas_home == h.id and exists(live_tomas)) or tomas_spawning then return end
	delete_ent_clean(live_tomas); live_tomas = nil
	tomas_spawning = true
	local ix, iy, iz = h.interior.x, h.interior.y, h.interior.z
	fam_cast:spawn_async({
		model = TOMAS_HASH, x = ix - 0.65, y = iy + 0.55, z = iz,
		heading = math.pi, snap_ground = false, invincible = true,
		block_non_temp_events = true, mission_entity = true, behavior = "none", tag = "tomas",
	}, function(tp, _err)
		tomas_spawning = false
		if tp ~= nil and exists(tp) then
			live_tomas = tp :: string
			live_tomas_home = h.id
			Talk.setup_living_npc(tp :: string, Talk.SCENARIOS.WAIT, math.pi)
			register_tomas_focus(tp :: string)
		end
	end)
end

local function register_partner_focus(partner_ped: string, partner_name: string, home: HomeDef)
	if not exists(partner_ped) then return end
	Focus.register({
		id = "safehouse_partner",
		entity = partner_ped,
		name = partner_name,
		role = home.name .. " (Main Safehouse)",
		max_dist = 6.5,
		actions = function(): { Focus.FocusAction }
			local acts: { Focus.FocusAction } = {
				{
					label = "Talk",
					on_press = function()
						local story = Dialogue.next_story("safehouse_partner", { protagonist = current_protagonist() })
						Talk.play_conversation(partner_ped, partner_name, "__player__", story)
					end,
				},
			}
			-- List 4 Item 29: Strictly gated behind verified best-ending campaign completion (ZERO spoilers before!)
			if is_best_ending_unlocked() then
				table.insert(acts, {
					label = if tomas_at_main_home then "Have Tomás Visit Family" else "Have Tomás Live Here With Us",
					on_press = function()
						tomas_at_main_home = not tomas_at_main_home
						save_safehouses()
						if tomas_at_main_home then
							send_phone_text(partner_name, "Bringing Tomás over to stay with us at " .. home.name .. ".")
							spawn_tomas_inside_main(home)
						else
							Focus.unregister("safehouse_tomas")
							delete_ent_clean(live_tomas); live_tomas = nil; live_tomas_home = ""
							send_phone_text(partner_name, "Dropped Tomás off safely with family for a bit.")
						end
						play_snd("select")
					end,
				})
			end
			return acts
		end,
	})
end

local function begin_partner_relocation(h: HomeDef)
	if h.interior == nil then return end
	if reloc_seq ~= nil then
		delete_ent_clean(reloc_seq.bag)
		delete_ent_clean(reloc_seq.driver)
		delete_ent_clean(reloc_seq.veh)
		reloc_seq = nil
	end
	clear_living_family()

	local me = current_protagonist()
	local partner_who: "jason" | "lucia" = if me == "jason" then "lucia" else "jason"
	local partner_name = if partner_who == "lucia" then "Lucia" else "Jason"
	local use_rydeme = (math.random() < 0.52)
	local with_tomas = is_best_ending_unlocked() and tomas_at_main_home

	show_phone_call(partner_name, "Relocating to " .. h.name)
	local arrival_msg = if use_rydeme
		then (if with_tomas
			then "Just booked a RydeMe ride to " .. h.name .. ". Grabbing our bags and bringing Tomás with me — see you out front!"
			else "Booked a RydeMe ride over to " .. h.name .. " with our bags. Be right at the front door!")
		else (if with_tomas
			then "Packing our bags into my car and bringing Tomás over to " .. h.name .. " right now."
			else "Tossing our bags in the trunk and driving over to " .. h.name .. " now!")
	send_phone_text(partner_name, arrival_msg)

	local drop_x = if #h.bays > 0 then h.bays[1].x else (h.interior.x + 8.0)
	local drop_y = if #h.bays > 0 then h.bays[1].y else (h.interior.y + 8.0)
	local drop_z = if #h.bays > 0 then h.bays[1].z else h.interior.z

	local veh_mdl = if use_rydeme
		then (if math.random() < 0.5 then RYDEME_CAB_1 else RYDEME_CAB_2)
		else (if partner_who == "jason" then PARTNER_CAR_JASON else PARTNER_CAR_LUCIA)
	local p_mdl = if partner_who == "lucia" then LUCIA_HASH else JASON_HASH

	ncall("STREAMING::REQUEST_MODEL", "u64->", veh_mdl)
	ncall("STREAMING::REQUEST_MODEL", "u64->", p_mdl)
	ncall("STREAMING::REQUEST_MODEL", "u64->", PROP_DUFFEL)
	if use_rydeme then ncall("STREAMING::REQUEST_MODEL", "u64->", DRIVER_HASH) end
	if with_tomas then ncall("STREAMING::REQUEST_MODEL", "u64->", TOMAS_HASH) end

	G.begin_safe_scene("safehouse_reloc", "scene")
	reloc_seq = {
		home = h,
		partner_who = partner_who,
		use_rydeme = use_rydeme,
		with_tomas = with_tomas,
		veh_model = veh_mdl,
		spawn_x = drop_x + 22.0, spawn_y = drop_y + 14.0, spawn_z = drop_z + 0.45,
		phase = "stream",
		timer = 0.0,
		veh = nil,
		driver = nil,
		partner = nil,
		bag = nil,
		bag_requested = false,
		tomas = nil,
		drop_x = drop_x, drop_y = drop_y, drop_z = drop_z,
	}
end

local function set_as_main_safehouse(h: HomeDef)
	main_safehouse_id = h.id
	save_safehouses()
	pcall(vise.events.emit, "leonida:main_safehouse", { id = h.id, name = h.name })
	play_snd("select")
	spawn_personal_belongings(h)
	begin_partner_relocation(h)
end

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
	G.ui_release("safehouse_menu")
end

-- Deferred counter-offer reopen (avoids re-entering GameUI.menu synchronously inside on_select!)
local pending_walkup_reopen: { home: HomeDef, price: number, negotiated: boolean }? = nil

-- ---------------------------------------------------------------------------
-- List 4 Item 5: Physical Walk-Up House & Garage Purchasing via Phone Call / Text!
-- ---------------------------------------------------------------------------
local function open_walkup_agent_negotiation(h: HomeDef, counter_price: number?, negotiated_once: boolean?)
	if is_list_open() or G.is_other_ui_active("walkup_buy") then return end
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	ensure_gameplay_cam()
	if not G.ui_acquire("walkup_buy", "list") then return end

	local ask = counter_price or home_price(h)
	local broker = if ask >= 250000 then "Victoria Sterling (Realty)" else "Carlotta (South Leonida Realty)"
	local neg_price = math.floor(ask * 0.90)

	show_phone_call(broker, h.name .. " · " .. Catalog.fmt_price(ask))
	if not negotiated_once then
		send_phone_text(broker, "Hi! You're standing outside " .. h.name .. ". Asking price is " .. Catalog.fmt_price(ask) .. " — want to close today or make an offer?")
	end

	local labels: { any } = {
		"Accept " .. Catalog.fmt_price(ask) .. " & Buy Now",
	}
	local acts: { () -> () } = {
		function()
			end_phone_call()
			if not charge_player(ask) then
				send_phone_text(broker, "Wire didn't clear — you'll need " .. Catalog.fmt_price(ask) .. " in BuckMe or Cash.")
				play_snd("back")
				return
			end
			owned_homes[h.id] = true
			if main_safehouse_id == "" and h.interior ~= nil then
				main_safehouse_id = h.id
				pcall(vise.events.emit, "leonida:main_safehouse", { id = h.id, name = h.name })
			end
			save_safehouses()
			unlock_deeded_home_doors(h)
			sync_homestead_ledger_buy(h, ask)
			emit_owned_homestead_sync({ h.id })
			send_phone_text(broker, "Congratulations! The deed to " .. h.name .. " is yours. Doors & garage bays are unlocked now.")
			play_snd("select")
			local ax = if h.interior ~= nil then h.interior.x elseif #h.bays > 0 then h.bays[1].x else 0.0
			local ay = if h.interior ~= nil then h.interior.y elseif #h.bays > 0 then h.bays[1].y else 0.0
			local az = if h.interior ~= nil then h.interior.z elseif #h.bays > 0 then h.bays[1].z else 0.0
			Cinematics.play_property_purchase(ax, ay, az, 0.0, false, function()
				hint("Property Purchased", h.name .. " is now yours — walk right in!", 6)
			end)
		end,
	}

	if not negotiated_once then
		table.insert(labels, "Negotiate 10% Off (" .. Catalog.fmt_price(neg_price) .. ")")
		table.insert(acts, function()
			if math.random() < 0.65 then
				send_phone_text(broker, "Alright, you drive a hard bargain — seller approved " .. Catalog.fmt_price(neg_price) .. ". Ready to sign?")
				pending_walkup_reopen = { home = h, price = neg_price, negotiated = true }
			else
				local mid = math.floor(ask * 0.95)
				send_phone_text(broker, "Seller won't go that low, but they'll meet you at " .. Catalog.fmt_price(mid) .. ". Deal?")
				pending_walkup_reopen = { home = h, price = mid, negotiated = true }
			end
		end)
	end

	table.insert(labels, "Hang Up")
	table.insert(acts, function()
		end_phone_call()
		send_phone_text(broker, "No rush — call back anytime you're at " .. h.name .. ".")
		play_snd("back")
	end)

	local okm = GameUI.menu(labels, {
		highlight = 1,
		stay_open = false,
		on_select = function(idx: number)
			G.ui_release("walkup_buy")
			local fn = acts[idx]
			if fn ~= nil then fn() end
		end,
		on_cancel = function()
			G.ui_release("walkup_buy")
			end_phone_call()
			play_snd("back")
		end,
	})
	if okm then play_snd("select") else G.ui_release("walkup_buy"); end_phone_call() end
end

vise.events.on("leonida:homestead_owned", function(p: any)
	if type(p) ~= "table" or type(p.ids) ~= "table" then return end
	local changed = false
	for _, id in ipairs(p.ids) do
		if type(id) == "string" and not owned_homes[id] then
			owned_homes[id] = true
			changed = true
		end
	end
	if type(p.sold) == "table" then
		for _, id in ipairs(p.sold) do
			if type(id) == "string" and owned_homes[id] then
				owned_homes[id] = nil
				changed = true
			end
		end
	end
	if changed then save_safehouses() end
end)

-- Remote property purchase & Main Safehouse toggle from the `Realty` 3D Phone App
vise.events.on("leonida:buy_property_remote", function(p: any)
	if type(p) ~= "table" or type(p.id) ~= "string" then return end
	local want = string.lower(p.id)
	local target: HomeDef? = nil
	for _, h in ipairs(HOMES) do
		if string.lower(h.id) == want then target = h; break end
	end
	if target == nil then return end
	local h = target :: HomeDef
	if owned_homes[h.id] then return end
	local ask = if type(p.price) == "number" and p.price > 0 then math.floor(p.price) else home_price(h)
	if not charge_player(ask) then
		hint("Realty", "Need " .. Catalog.fmt_price(ask) .. " in BuckMe or Cash to close on " .. h.name .. ".", 5)
		return
	end
	owned_homes[h.id] = true
	if main_safehouse_id == "" and h.interior ~= nil then
		main_safehouse_id = h.id
		pcall(vise.events.emit, "leonida:main_safehouse", { id = h.id, name = h.name })
	end
	save_safehouses()
	unlock_deeded_home_doors(h)
	sync_homestead_ledger_buy(h, ask)
	emit_owned_homestead_sync({ h.id })
	local ax = if h.interior ~= nil then h.interior.x elseif #h.bays > 0 then h.bays[1].x else nil
	local ay = if h.interior ~= nil then h.interior.y elseif #h.bays > 0 then h.bays[1].y else nil
	if ax ~= nil and ay ~= nil then
		ncall("HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32->", ax, ay)
	end
	play_snd("select")
	hint("Deed Closed", h.name .. " is now yours — doors & garage bays unlocked. GPS pinned!", 6)
end)

vise.events.on("leonida:set_main_safehouse_remote", function(p: any)
	if type(p) ~= "table" or type(p.id) ~= "string" then return end
	local want = string.lower(p.id)
	for _, h in ipairs(HOMES) do
		if string.lower(h.id) == want and owned_homes[h.id] then
			main_safehouse_id = h.id
			save_safehouses()
			pcall(vise.events.emit, "leonida:main_safehouse", { id = h.id, name = h.name })
			play_snd("select")
			hint("Main Safehouse", h.name .. " set as your primary residence.", 4)
			return
		end
	end
end)

local near_bed_from_sleep = false
vise.events.on("leonida:near_bed", function(v: any) near_bed_from_sleep = (v == true) end)

-- Async per-bay vehicle streaming queue (streams multiple cars & boats smoothly across all occupied bays!)
type BaySpawnJob = { key: string, bay: BayDef, rec: ParkedRec, waited: number, phase: string }
local bay_job: BaySpawnJob? = nil

local function find_veh_near(x: number, y: number, z: number, model: string): string?
	local target = string.upper(model)
	local best: string? = nil
	local best_d2 = 18.0 * 18.0
	for _, h in ipairs(World.get_all_vehicles()) do
		if exists(h) then
			local m = ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
			if type(m) == "string" and string.upper(m) == target then
				local vx, vy, vz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
				if vx and vy and vz then
					local d2 = (vx - x) * (vx - x) + (vy - y) * (vy - y)
					if d2 < best_d2 then best_d2 = d2; best = h end
				end
			end
		end
	end
	return best
end

local function find_any_veh_in_bay(bay: BayDef): string?
	local best: string? = nil
	local rad = if bay.kind == "boat" then 11.0 else 4.2
	local best_d2 = rad * rad
	for _, h in ipairs(World.get_all_vehicles()) do
		if exists(h) then
			local vx, vy, vz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
			if vx and vy and vz and math.abs(vz - bay.z) < 3.5 then
				local d2 = (vx - bay.x) * (vx - bay.x) + (vy - bay.y) * (vy - bay.y)
				if d2 < best_d2 then best_d2 = d2; best = h end
			end
		end
	end
	return best
end

local function start_bay_spawn(bk: string, bay: BayDef, rec: ParkedRec)
	if bay_job ~= nil then return end
	bay_job = { key = bk, bay = bay, rec = rec, waited = 0, phase = "load" }
	ncall("STREAMING::REQUEST_MODEL", "u64->", rec.model)
end

local function open_wardrobe_menu(_h: HomeDef)
	if is_list_open() or G.is_other_ui_active("safehouse_menu") then return end
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	ensure_gameplay_cam()
	if not G.ui_acquire("safehouse_menu", "list") then return end
	local labels: { any } = {
		"Change Outfit (Next Preset)",
		"Freshen Up & Clean Clothes",
		"Dry Off & Press Outfit",
	}
	local okm = GameUI.menu(labels, {
		highlight = 1,
		stay_open = false,
		on_select = function(idx: number)
			G.ui_release("safehouse_menu")
			local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
			if not exists(ped) then return end
			if idx == 1 then
				outfit_preset_idx = (outfit_preset_idx + 1) % 6
				ncall("PED::_SET_PRESET_OUTFIT_FOR_PED", "h,u32->b", ped, outfit_preset_idx)
				ncall("PED::_SET_OUTFIT_DIRT_LEVEL", "h,f32->", ped, 0.0)
				ncall("PED::_SET_OUTFIT_WETNESS_LEVEL", "h,f32->", ped, 0.0)
			elseif idx == 2 then
				ncall("PED::_SET_OUTFIT_DIRT_LEVEL", "h,f32->", ped, 0.0)
				ncall("PED::_SET_OUTFIT_WETNESS_LEVEL", "h,f32->", ped, 0.0)
				G.start_bar_refill(20, true, 0.9)
			elseif idx == 3 then
				ncall("PED::_SET_OUTFIT_WETNESS_LEVEL", "h,f32->", ped, 0.0)
			end
			play_snd("select")
		end,
		on_cancel = function()
			G.ui_release("safehouse_menu")
			play_snd("back")
		end,
	})
	if okm then play_snd("select") else G.ui_release("safehouse_menu") end
end

local function open_kitchen_menu(_h: HomeDef)
	if is_list_open() or G.is_other_ui_active("safehouse_menu") then return end
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	ensure_gameplay_cam()
	if not G.ui_acquire("safehouse_menu", "list") then return end
	local labels: { any } = {}
	local acts: { () -> () } = {}
	for _, item in ipairs(KITCHEN_MENU) do
		table.insert(labels, item.label)
		table.insert(acts, function()
			local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
			if exists(ped) then
				ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->",
					ped, item.scen, 4000, true, 0, -1.0, false)
				G.start_bar_refill(item.heal, true, 1.3)
			end
			play_snd("select")
		end)
	end
	local okm = GameUI.menu(labels, {
		highlight = 1,
		stay_open = false,
		on_select = function(idx: number)
			G.ui_release("safehouse_menu")
			local fn = acts[idx]
			if fn ~= nil then fn() end
		end,
		on_cancel = function()
			G.ui_release("safehouse_menu")
			play_snd("back")
		end,
	})
	if okm then play_snd("select") else G.ui_release("safehouse_menu") end
end

local function open_garage_spot_menu(h: HomeDef, bay: BayDef, bay_idx: number, cur_veh: string?)
	if is_list_open() or G.is_other_ui_active("safehouse_menu") then return end
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	ensure_gameplay_cam()
	local bk = bay_key(h.id, bay_idx)
	local labels: { any } = {}
	local acts: { () -> () } = {}
	local saved = parked_bays[bk]

	if exists(cur_veh) then
		local v = cur_veh :: string
		table.insert(labels, if bay.kind == "boat" then "Moor & Save Vessel Here" else "Park & Save Vehicle in " .. bay.label)
		table.insert(acts, function()
			local mdl = tostring(ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", v) or "")
			if mdl == "" then return end
			ncall("VEHICLE::SET_VEHICLE_FIXED", "h->", v)
			ncall("VEHICLE::SET_VEHICLE_DIRT_LEVEL", "h,f32->", v, 0.0)
			ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", v, true, true)
			parked_bays[bk] = { model = mdl, name = "Saved Vehicle", pcol = 0, scol = 0 }
			spawned_bays[bk] = v
			save_safehouses()
			play_snd("select")
		end)
		table.insert(labels, "Repair & Wash")
		table.insert(acts, function()
			ncall("VEHICLE::SET_VEHICLE_FIXED", "h->", v)
			ncall("VEHICLE::SET_VEHICLE_DIRT_LEVEL", "h,f32->", v, 0.0)
			play_snd("select")
		end)
	end

	if saved ~= nil then
		table.insert(labels, "Retrieve Saved Vehicle to " .. bay.label)
		table.insert(acts, function()
			local old = spawned_bays[bk]
			if exists(old) then
				local z_off = if bay.kind == "boat" then 0.25 else 0.40
				ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", old, bay.x, bay.y, bay.z + z_off, false, false, false, 0)
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", old, bay.h)
				ncall("VEHICLE::SET_VEHICLE_FIXED", "h->", old)
				if bay.kind ~= "boat" then
					ncall("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", old, true, 0, true)
				end
			else
				start_bay_spawn(bk, bay, saved)
			end
			play_snd("select")
		end)
		table.insert(labels, "Clear Saved Slot")
		table.insert(acts, function()
			parked_bays[bk] = nil
			spawned_bays[bk] = nil
			save_safehouses()
			play_snd("back")
		end)
	end

	if #labels == 0 then
		hint(h.name .. " · " .. bay.label, "Drive or sail into this bay to save, repair, and store a vehicle here.", 5)
		return
	end
	if not G.ui_acquire("safehouse_menu", "list") then return end
	local okm = GameUI.menu(labels, {
		highlight = 1,
		stay_open = false,
		on_select = function(idx: number)
			G.ui_release("safehouse_menu")
			local fn = acts[idx]
			if fn ~= nil then fn() end
		end,
		on_cancel = function()
			G.ui_release("safehouse_menu")
			play_snd("back")
		end,
	})
	if okm then play_snd("select") else G.ui_release("safehouse_menu") end
end

local kitchen_prompt: any = nil
local kitchen_hid = ""
local bed_prompt: any = nil
local bed_hid = ""
local wardrobe_prompt: any = nil
local wardrobe_hid = ""
local park_prompt: any = nil
local park_hid = ""
local main_prompt: any = nil
local main_hid = ""
local buy_prompt: any = nil
local buy_hid = ""

local fridge_scan_t = 0.0
local cached_fridge: { x: number, y: number, z: number }? = nil
local cached_wardrobe: { x: number, y: number, z: number }? = nil

-- Binary-verified 1.0.2.1 GET_CLOSEST_OBJECT_OF_TYPE ("v3,f32,u64,u64,b->h") probing BOTH false and true
-- so Homestead mission-entity fridges & wardrobes are reliably discovered!
local function find_nearby_prop_in_list(hashes: { string }, px: number, py: number, pz: number, radius: number): { x: number, y: number, z: number }?
	local best: { x: number, y: number, z: number }? = nil
	local best_d2 = radius * radius
	for _, h in ipairs(hashes) do
		local obj = ncall("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", px, py, pz, radius, h, 0, false)
		if not exists(obj) then
			obj = ncall("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", px, py, pz, radius, h, 0, true)
		end
		if exists(obj) then
			local ox, oy, oz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", obj, true)
			if ox and oy and oz and math.abs(oz - pz) < 2.2 then
				local d2 = (ox - px) * (ox - px) + (oy - py) * (oy - py)
				if d2 < best_d2 then
					best_d2 = d2
					best = { x = ox, y = oy, z = oz }
				end
			end
		end
	end
	return best
end

local function clear_prompt(which: string)
	if which == "kitchen" and kitchen_prompt ~= nil then
		pcall(function() kitchen_prompt:remove() end); kitchen_prompt = nil; kitchen_hid = ""
	elseif which == "bed" and bed_prompt ~= nil then
		pcall(function() bed_prompt:remove() end); bed_prompt = nil; bed_hid = ""
	elseif which == "wardrobe" and wardrobe_prompt ~= nil then
		pcall(function() wardrobe_prompt:remove() end); wardrobe_prompt = nil; wardrobe_hid = ""
	elseif which == "park" and park_prompt ~= nil then
		pcall(function() park_prompt:remove() end); park_prompt = nil; park_hid = ""
	elseif which == "main" and main_prompt ~= nil then
		pcall(function() main_prompt:remove() end); main_prompt = nil; main_hid = ""
	elseif which == "buy" and buy_prompt ~= nil then
		pcall(function() buy_prompt:remove() end); buy_prompt = nil; buy_hid = ""
	end
end

local boot_s = 0.0
local world_t = 0.0
local emitted_boot_spots = false

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	if not vise.native.available() then return end
	if not G.is_story_mode() then return end
	boot_s += step

	if ok_gui and type(GameUI) == "table" and type(GameUI.update) == "function" then
		pcall(GameUI.update)
	end
	G.tick_bar_refill(step)
	G.tick_safe_scene()
	Cinematics.tick(step)
	Talk.tick(step)
	fam_cast:tick(step)
	poll_tracked_objs(step)

	-- Broadcast exact per-property bay counts (`spots`) so Sunshine phone app displays real multi-bay totals!
	if not emitted_boot_spots and boot_s >= 3.0 then
		emitted_boot_spots = true
		emit_owned_homestead_sync(nil)
	end

	-- Reopen walk-up negotiation menu cleanly on next tick (zero synchronous on_select re-entry!)
	if pending_walkup_reopen ~= nil and not is_list_open() then
		local req = pending_walkup_reopen
		pending_walkup_reopen = nil
		open_walkup_agent_negotiation(req.home, req.price, req.negotiated)
	end

	-- Advance live Partner Relocation Choreography (RydeMe Ride-Share OR Own Car + multi-tick find_veh + Duffel!)
	if reloc_seq ~= nil then
		local r = reloc_seq
		r.timer += step
		local intr = r.home.interior
		if intr == nil then
			G.end_safe_scene("safehouse_reloc"); end_phone_call(); reloc_seq = nil
		elseif r.phase == "stream" and r.timer >= 1.1 then
			local veh_mdl = r.veh_model
			if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", veh_mdl) == true or r.timer >= 3.5 then
				if ncall("VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", veh_mdl, r.spawn_x, r.spawn_y, r.spawn_z, 0.0) == 1 then
					r.phase = "find_veh"
					r.timer = 0.0
				else
					-- Direct walk-in fallback if street blocked vehicle spawn
					local p_mdl = if r.partner_who == "lucia" then LUCIA_HASH else JASON_HASH
					fam_cast:spawn_async({
						model = p_mdl, x = r.drop_x, y = r.drop_y, z = r.drop_z,
						heading = 0.0, snap_ground = false, invincible = true,
						block_non_temp_events = true, mission_entity = true, behavior = "none", tag = "reloc_partner",
					}, function(pped, _err)
						if pped ~= nil and exists(pped) and reloc_seq == r then r.partner = pped :: string end
					end)
					end_phone_call()
					r.phase = "drive"
					r.timer = 0.0
				end
			end
		elseif r.phase == "find_veh" then
			local found = find_veh_near(r.spawn_x, r.spawn_y, r.spawn_z, r.veh_model)
			if found ~= nil then
				r.veh = found
				local vh = found
				local veh_mdl = r.veh_model
				local p_mdl = if r.partner_who == "lucia" then LUCIA_HASH else JASON_HASH
				ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", vh, true, true)
				ncall("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", vh, true, 0, true)
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", veh_mdl)
				fam_cast:spawn_async({
					model = p_mdl, x = r.spawn_x, y = r.spawn_y, z = r.spawn_z + 0.5,
					heading = 0.0, snap_ground = false, invincible = true,
					block_non_temp_events = true, mission_entity = true, behavior = "none", tag = "reloc_partner",
				}, function(pped, _err)
					if pped ~= nil and exists(pped) and reloc_seq == r then
						r.partner = pped :: string
						if exists(vh) then
							if r.use_rydeme then
								ncall("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", pped, vh, 1)
							else
								ncall("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", pped, vh, -1)
								ncall("TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,u64,i32,f32,f32->",
									pped, vh, r.drop_x, r.drop_y, r.drop_z, 11.0, 0, veh_mdl, 786603, 3.2, 1.0)
							end
						end
					end
				end)
				if r.use_rydeme then
					fam_cast:spawn_async({
						model = DRIVER_HASH, x = r.spawn_x, y = r.spawn_y, z = r.spawn_z + 0.5,
						heading = 0.0, snap_ground = false, invincible = true,
						block_non_temp_events = true, mission_entity = true, behavior = "none", tag = "reloc_driver",
					}, function(drv, _err)
						if drv ~= nil and exists(drv) and exists(vh) and reloc_seq == r then
							r.driver = drv :: string
							ncall("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", drv, vh, -1)
							ncall("TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,u64,i32,f32,f32->",
								drv, vh, r.drop_x, r.drop_y, r.drop_z, 11.0, 0, veh_mdl, 786603, 3.2, 1.0)
						end
					end)
				end
				if r.with_tomas then
					fam_cast:spawn_async({
						model = TOMAS_HASH, x = r.spawn_x, y = r.spawn_y, z = r.spawn_z + 0.5,
						heading = 0.0, snap_ground = false, invincible = true,
						block_non_temp_events = true, mission_entity = true, behavior = "none", tag = "reloc_tomas",
					}, function(tp, _err)
						if tp ~= nil and exists(tp) and exists(vh) and reloc_seq == r then
							r.tomas = tp :: string
							ncall("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", tp, vh, 2)
						end
					end)
				end
				end_phone_call()
				r.phase = "drive"
				r.timer = 0.0
			elseif r.timer >= 3.5 then
				-- Multi-tick poll expired -> clean walk-in fallback
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", r.veh_model)
				local p_mdl = if r.partner_who == "lucia" then LUCIA_HASH else JASON_HASH
				fam_cast:spawn_async({
					model = p_mdl, x = r.drop_x, y = r.drop_y, z = r.drop_z,
					heading = 0.0, snap_ground = false, invincible = true,
					block_non_temp_events = true, mission_entity = true, behavior = "none", tag = "reloc_partner",
				}, function(pped, _err)
					if pped ~= nil and exists(pped) and reloc_seq == r then r.partner = pped :: string end
				end)
				end_phone_call()
				r.phase = "drive"
				r.timer = 0.0
			end
		elseif r.phase == "drive" then
			local arrived = r.timer >= 9.0 or not exists(r.veh)
			if not arrived and exists(r.veh) then
				local vx, vy = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", r.veh, true)
				if vx and vy and dist2d(vx, vy, r.drop_x, r.drop_y) < 5.5 then arrived = true end
			end
			if arrived then
				-- Binary-verified 1.0.2.1 6-arg TASK_LEAVE_VEHICLE ("h,h,i32,h,u64,i32->")
				if exists(r.partner) and exists(r.veh) then
					ncall("TASK::TASK_LEAVE_VEHICLE", "h,h,i32,h,u64,i32->", r.partner, r.veh, 0, NO_ENTITY, 0, 0)
				end
				if exists(r.tomas) and exists(r.veh) then
					ncall("TASK::TASK_LEAVE_VEHICLE", "h,h,i32,h,u64,i32->", r.tomas, r.veh, 0, NO_ENTITY, 0, 0)
				end
				r.phase = "exit"
				r.timer = 0.0
			end
		elseif r.phase == "exit" and r.timer >= 2.6 then
			-- Unlock deeded home doors BEFORE partner walks up so they enter seamlessly through real doorways!
			unlock_deeded_home_doors(r.home)
			-- Partner picks up tracked physical duffel (attached to right hand bone 57005!) & walks into home
			if exists(r.partner) then
				local pp = r.partner :: string
				local px0, py0, pz0 = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", pp, true)
				if px0 and py0 and pz0 and not r.bag_requested then
					r.bag_requested = true
					queue_tracked_obj("duffel", r.home.id, PROP_DUFFEL, px0, py0, pz0 + 0.5)
				end
				ncall("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->",
					pp, intr.x + 0.8, intr.y - 0.5, intr.z, 1.15, NO_ENTITY, false, 0, 0.0)
			end
			if exists(r.tomas) then
				ncall("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->",
					r.tomas, intr.x - 0.65, intr.y + 0.55, intr.z, 1.05, NO_ENTITY, false, 0, 0.0)
			end
			-- RydeMe ride-share driver pulls away cleanly once drop-off finishes!
			if r.use_rydeme and exists(r.driver) and exists(r.veh) then
				ncall("TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,u64,i32,f32,f32->",
					r.driver, r.veh, r.drop_x + 120.0, r.drop_y + 80.0, r.drop_z, 16.0, 0, r.veh_model, 786603, 10.0, 1.0)
			end
			r.phase = "walk_in"
			r.timer = 0.0
		elseif r.phase == "walk_in" and r.timer >= 9.0 then
			delete_ent_clean(r.bag); r.bag = nil
			local rel_p_mdl = if r.partner_who == "lucia" then LUCIA_HASH else JASON_HASH
			ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", rel_p_mdl)
			ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", PROP_DUFFEL)
			if r.use_rydeme then
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", DRIVER_HASH)
				delete_ent_clean(r.driver); delete_ent_clean(r.veh)
			elseif exists(r.veh) then
				local b = buffer.create(16)
				buffer.writestring(b, 0, r.veh :: string, 16)
				ncall("ENTITY::SET_VEHICLE_AS_NO_LONGER_NEEDED", "buf->", b)
			end
			if r.with_tomas then
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", TOMAS_HASH)
			end
			spawn_personal_belongings(r.home)
			if exists(r.partner) then
				local pp = r.partner :: string
				local p_name = if r.partner_who == "lucia" then "Lucia" else "Jason"
				local px1, py1 = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", pp, true)
				if not (px1 and py1 and dist2d(px1, py1, intr.x + 0.9, intr.y - 0.5) <= 2.6) then
					ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", pp, intr.x + 0.9, intr.y - 0.5, intr.z, false, false, false, 0)
				end
				live_partner = pp
				live_partner_home = r.home.id
				Talk.setup_living_npc(pp, Talk.SCENARIOS.LEAN_PHONE, math.pi)
				register_partner_focus(pp, p_name, r.home)
				Talk.speak(pp, p_name, "__player__", "greet",
					"Made it! Bags are inside — " .. r.home.name .. " is officially home base now.", 4200)
			end
			if r.with_tomas then
				if exists(r.tomas) then
					local tx1, ty1 = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", r.tomas, true)
					if not (tx1 and ty1 and dist2d(tx1, ty1, intr.x - 0.65, intr.y + 0.55) <= 2.6) then
						ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", r.tomas, intr.x - 0.65, intr.y + 0.55, intr.z, false, false, false, 0)
					end
					live_tomas = r.tomas
					live_tomas_home = r.home.id
					Talk.setup_living_npc(r.tomas :: string, Talk.SCENARIOS.WAIT, math.pi)
					register_tomas_focus(r.tomas :: string)
				else
					spawn_tomas_inside_main(r.home)
				end
			end
			G.end_safe_scene("safehouse_reloc")
			reloc_seq = nil
		end
	end

	-- Advance async per-bay spawn job
	if bay_job ~= nil then
		local j = bay_job
		j.waited += step
		if j.phase == "load" then
			if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", j.rec.model) == true then
				local z_off = if j.bay.kind == "boat" then 0.25 else 0.35
				if ncall("VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", j.rec.model, j.bay.x, j.bay.y, j.bay.z + z_off, j.bay.h) == 1 then
					j.phase = "find"; j.waited = 0
				else
					ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.rec.model)
					bay_job = nil
				end
			elseif j.waited > 6.0 then
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.rec.model)
				bay_job = nil
			end
		elseif j.phase == "find" then
			local found = find_veh_near(j.bay.x, j.bay.y, j.bay.z, j.rec.model)
			if found ~= nil then
				ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", found, true, true)
				ncall("VEHICLE::SET_VEHICLE_FIXED", "h->", found)
				ncall("VEHICLE::SET_VEHICLE_DIRT_LEVEL", "h,f32->", found, 0.0)
				if j.bay.kind ~= "boat" then
					ncall("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", found, true, 0, true)
				end
				spawned_bays[j.key] = found
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.rec.model)
				bay_job = nil
			elseif j.waited > 3.5 then
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.rec.model)
				bay_job = nil
			end
		end
	end

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then
		clear_prompt("kitchen"); clear_prompt("bed"); clear_prompt("park")
		return
	end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	if not (px and py and pz) then return end

	local in_veh = ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) == true
	local cur_veh: string? = if in_veh then ncall("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false) else nil

	-- Periodic background check: auto-detect entered bought homes & stream ALL saved vehicles across all bays!
	world_t -= step
	if world_t <= 0 then
		world_t = 0.9
		local int_id = ncall("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", ped) or 0
		for _, h in ipairs(HOMES) do
			if h.interior ~= nil then
				local d_int = dist2d(px, py, h.interior.x, h.interior.y)
				if type(int_id) == "number" and int_id ~= 0 and d_int < h.radius and math.abs(pz - h.interior.z) < 4.5 then
					if not owned_homes[h.id] then
						owned_homes[h.id] = true
						save_safehouses()
					end
				end
			end
			if owned_homes[h.id] then
				-- Keep physical deeded doors unlocked when approaching any owned home!
				local ref_x = if h.interior ~= nil then h.interior.x elseif #h.bays > 0 then h.bays[1].x else 0.0
				local ref_y = if h.interior ~= nil then h.interior.y elseif #h.bays > 0 then h.bays[1].y else 0.0
				if not unlocked_home_doors[h.id] and dist2d(px, py, ref_x, ref_y) < 32.0 then
					unlock_deeded_home_doors(h)
				end
				if bay_job == nil then
					for bidx, bay in ipairs(h.bays) do
						local bk = bay_key(h.id, bidx)
						local saved = parked_bays[bk]
						if saved ~= nil and not exists(spawned_bays[bk]) then
							if dist2d(px, py, bay.x, bay.y) < 75.0 then
								start_bay_spawn(bk, bay, saved)
								break
							end
						end
					end
				end
			end
		end
	end

	if is_list_open() or Cinematics.is_active() or G.is_other_ui_active("safehouse_menu") or G.is_other_ui_active("walkup_buy") then
		clear_prompt("kitchen"); clear_prompt("bed"); clear_prompt("wardrobe"); clear_prompt("park"); clear_prompt("main"); clear_prompt("buy")
		Focus.tick(step, true)
		UI.tick(step)
		return
	end

	-- Find active owned home interior, closest parking bay / boat mooring, OR closest unowned walk-up home/garage!
	local inside_home: HomeDef? = nil
	local park_home: HomeDef? = nil
	local park_bay: BayDef? = nil
	local park_idx = 1
	local best_bay_d = 999.0
	local walkup_home: HomeDef? = nil
	local best_buy_d = 999.0

	for _, h in ipairs(HOMES) do
		if owned_homes[h.id] then
			if not in_veh and h.interior ~= nil and dist2d(px, py, h.interior.x, h.interior.y) < h.radius and math.abs(pz - h.interior.z) < 4.8 then
				inside_home = h
			end
			for bidx, bay in ipairs(h.bays) do
				local trigger_r = if bay.kind == "boat" then 10.5 else 3.8
				local d = dist2d(px, py, bay.x, bay.y)
				if d < trigger_r and math.abs(pz - bay.z) < 3.5 and d < best_bay_d then
					best_bay_d = d
					park_home = h
					park_bay = bay
					park_idx = bidx
				end
			end
		elseif not in_veh then
			-- List 4 Item 5: Physical walk-up purchasing for BOTH houses AND standalone garages!
			local ax = if #h.bays > 0 then h.bays[1].x elseif h.interior ~= nil then h.interior.x else 0.0
			local ay = if #h.bays > 0 then h.bays[1].y elseif h.interior ~= nil then h.interior.y else 0.0
			local az = if #h.bays > 0 then h.bays[1].z elseif h.interior ~= nil then h.interior.z else 0.0
			local d = dist2d(px, py, ax, ay)
			if h.interior ~= nil then
				d = math.min(d, dist2d(px, py, h.interior.x, h.interior.y))
			end
			if d < 5.5 and math.abs(pz - az) < 4.5 and d < best_buy_d then
				best_buy_d = d
				walkup_home = h
			end
		end
	end

	-- Ensure belongings & living family routines stay active inside the designated Main Safehouse!
	if inside_home ~= nil and inside_home.id == main_safehouse_id and reloc_seq == nil then
		local mh = inside_home
		spawn_personal_belongings(mh)
		if (live_partner_home ~= mh.id or not exists(live_partner)) and not partner_spawning then
			local me = current_protagonist()
			local p_mdl = if me == "jason" then LUCIA_HASH else JASON_HASH
			local p_name = if me == "jason" then "Lucia" else "Jason"
			local intr = mh.interior :: { x: number, y: number, z: number }
			partner_spawning = true
			fam_cast:spawn_async({
				model = p_mdl, x = intr.x + 0.9, y = intr.y - 0.5, z = intr.z,
				heading = math.pi, snap_ground = false, invincible = true,
				block_non_temp_events = true, mission_entity = true, behavior = "none", tag = "main_partner",
			}, function(pp, _err)
				partner_spawning = false
				if pp ~= nil and exists(pp) then
					live_partner = pp :: string
					live_partner_home = mh.id
					Talk.setup_living_npc(pp :: string, Talk.SCENARIOS.LEAN_PHONE, math.pi)
					register_partner_focus(pp :: string, p_name, mh)
				end
			end)
		end
		if is_best_ending_unlocked() and tomas_at_main_home then
			spawn_tomas_inside_main(mh)
		end
		family_routine_t += step
		if family_routine_t >= 22.0 then
			family_routine_t = 0.0
			if exists(live_partner) then start_indoor_living_routine(live_partner, false) end
			if exists(live_tomas) then start_indoor_living_routine(live_tomas, true) end
		end
	end

	-- Walk-Up Physical House & Garage Purchase Prompt (List 4 Item 5)
	if walkup_home ~= nil and inside_home == nil then
		local wh = walkup_home
		local ax = if #wh.bays > 0 then wh.bays[1].x elseif wh.interior ~= nil then wh.interior.x else px
		local ay = if #wh.bays > 0 then wh.bays[1].y elseif wh.interior ~= nil then wh.interior.y else py
		local az = if #wh.bays > 0 then wh.bays[1].z elseif wh.interior ~= nil then wh.interior.z else pz
		local lx = if wh.interior ~= nil then wh.interior.x else ax
		local ly = if wh.interior ~= nil then wh.interior.y else ay
		local lz = if wh.interior ~= nil then wh.interior.z else az
		pcall(vise.events.emit, "vicefix:discovery", {
			id = "vicefix_walkup_realty",
			kicker = "FIRST DISCOVERY  ·  REAL ESTATE",
			title = "BUY HOMES IN PERSON BY PHONE",
			body = "Walk up to any purchasable house or garage across Leonida to call or text the listing agent on the spot. You can negotiate the price directly over the phone and move right in.",
			footer = "PHYSICAL WALK-UP PURCHASE  ·  PHONE NEGOTIATION",
			look_at = { x = lx, y = ly, z = lz },
		})
		if buy_hid ~= wh.id or (buy_prompt ~= nil and not buy_prompt:exists()) then
			clear_prompt("buy")
			if ok_gui and type(GameUI) == "table" and type(GameUI.prompt) == "function" then
				local okp, ph = pcall(GameUI.prompt, {
					text = "Call Agent: " .. wh.name .. " (" .. Catalog.fmt_price(home_price(wh)) .. ")",
					at = { x = ax, y = ay, z = az + 1.05 },
					on_press = function() open_walkup_agent_negotiation(wh, nil, false) end,
				})
				if okp and ph ~= nil then buy_prompt = ph; buy_hid = wh.id end
			end
		end
	else
		clear_prompt("buy")
	end

	-- 1. Interior Safehouse Kitchen / Physical Fridge Access + Physical Wardrobe + Guaranteed Bed + Main Safehouse
	if inside_home ~= nil and inside_home.interior ~= nil and inside_home.kitchen ~= nil then
		local ih = inside_home
		local kit = inside_home.kitchen
		local intr = inside_home.interior

		fridge_scan_t -= step
		if fridge_scan_t <= 0 then
			fridge_scan_t = 0.35
			cached_fridge = find_nearby_prop_in_list(KITCHEN_PROP_HASHES, px, py, pz, 2.8)
			cached_wardrobe = find_nearby_prop_in_list(WARDROBE_PROP_HASHES, px, py, pz, 2.8)
		end

		local anchor = cached_fridge
		local show_kitchen = false
		local ax, ay, az = kit.x, kit.y, kit.z
		if anchor ~= nil and dist2d(px, py, anchor.x, anchor.y) < 2.2 then
			show_kitchen = true
			ax, ay, az = anchor.x, anchor.y, anchor.z
		elseif dist2d(px, py, kit.x, kit.y) < 2.0 and math.abs(pz - kit.z) < 2.0 then
			show_kitchen = true
		end

		if show_kitchen then
			local want_kid = string.format("%s:%.1f:%.1f", ih.id, ax, ay)
			if kitchen_hid ~= want_kid or (kitchen_prompt ~= nil and not kitchen_prompt:exists()) then
				clear_prompt("kitchen")
				if ok_gui and type(GameUI) == "table" and type(GameUI.prompt) == "function" then
					local okp, ph = pcall(GameUI.prompt, {
						text = I18n.t("safehouse_fridge"),
						at = { x = ax, y = ay, z = az + 0.92 },
						on_press = function() open_kitchen_menu(ih) end,
					})
					if okp and ph ~= nil then kitchen_prompt = ph; kitchen_hid = want_kid end
				end
			end
		else
			clear_prompt("kitchen")
		end

		-- Physical Safehouse Wardrobe Prompt (anchors onto scanned wardrobe/closet prop, or bedroom corner fallback!)
		local w_anchor = cached_wardrobe
		local wx, wy, wz = intr.x - 1.55, intr.y + 1.25, intr.z
		local show_wardrobe = false
		if w_anchor ~= nil and dist2d(px, py, w_anchor.x, w_anchor.y) < 2.2 then
			show_wardrobe = true
			wx, wy, wz = w_anchor.x, w_anchor.y, w_anchor.z
		elseif not show_kitchen and dist2d(px, py, wx, wy) < 1.85 then
			show_wardrobe = true
		end

		if show_wardrobe and not show_kitchen then
			local want_wid = string.format("%s:%.1f:%.1f", ih.id, wx, wy)
			if wardrobe_hid ~= want_wid or (wardrobe_prompt ~= nil and not wardrobe_prompt:exists()) then
				clear_prompt("wardrobe")
				if ok_gui and type(GameUI) == "table" and type(GameUI.prompt) == "function" then
					local okp, ph = pcall(GameUI.prompt, {
						text = "Safehouse Wardrobe",
						at = { x = wx, y = wy, z = wz + 0.95 },
						on_press = function() open_wardrobe_menu(ih) end,
					})
					if okp and ph ~= nil then wardrobe_prompt = ph; wardrobe_hid = want_wid end
				end
			end
		else
			clear_prompt("wardrobe")
		end

		if not near_bed_from_sleep and not show_kitchen and not show_wardrobe and dist2d(px, py, intr.x, intr.y) < 2.1 then
			if bed_hid ~= ih.id or (bed_prompt ~= nil and not bed_prompt:exists()) then
				clear_prompt("bed")
				if ok_gui and type(GameUI) == "table" and type(GameUI.prompt) == "function" then
					local okp, ph = pcall(GameUI.prompt, {
						text = I18n.t("sleep_bed"),
						at = { x = intr.x, y = intr.y, z = intr.z + 0.8 },
						on_press = function()
							vise.events.emit("leonida:trigger_sleep", {
								title = ih.name,
								x = intr.x, y = intr.y, z = intr.z, h = 0.0,
							})
						end,
					})
					if okp and ph ~= nil then bed_prompt = ph; bed_hid = ih.id end
				end
			end
		else
			clear_prompt("bed")
		end

		-- List 4 Item 24: Set any owned house as Main Safehouse (accessible even in compact apartments!)
		local show_main_anchor = (ih.id ~= main_safehouse_id) and not show_kitchen and not show_wardrobe and not (bed_prompt ~= nil)
		if show_main_anchor then
			pcall(vise.events.emit, "vicefix:discovery", {
				id = "vicefix_main_safehouse",
				kicker = "FIRST DISCOVERY  ·  SAFEHOUSES",
				title = "MAIN SAFEHOUSE & RELOCATION",
				body = "All of your owned properties stay accessible at all times. Designate any owned house as your Main Safehouse while inside to call your partner — they will arrive with your luggage by RydeMe ride-share or their own car.",
				footer = "DYNAMIC MAIN SAFEHOUSE  ·  LIVING PARTNER",
				slow_mo = false,
			})
			if main_hid ~= ih.id or (main_prompt ~= nil and not main_prompt:exists()) then
				clear_prompt("main")
				if ok_gui and type(GameUI) == "table" and type(GameUI.prompt) == "function" then
					local okp, ph = pcall(GameUI.prompt, {
						text = "Set as Main Safehouse",
						at = { x = intr.x + 1.35, y = intr.y - 1.20, z = intr.z + 0.95 },
						on_press = function() set_as_main_safehouse(ih) end,
					})
					if okp and ph ~= nil then main_prompt = ph; main_hid = ih.id end
				end
			end
		else
			clear_prompt("main")
		end
	else
		clear_prompt("kitchen")
		clear_prompt("bed")
		clear_prompt("wardrobe")
		clear_prompt("main")
	end

	-- 2. Multi-Bay Safehouse Garage Spots & Waterfront Boat Moorings
	-- Inside vehicles: zero GameUI.prompt (`[Y]` Exit-Vehicle collision!) — use `[G]` / `D-Pad Right` + single native hint!
	-- On foot: clean native `GameUI.prompt`!
	if park_home ~= nil and park_bay ~= nil then
		local ph_home = park_home
		local ph_bay = park_bay
		local ph_idx = park_idx
		if in_veh and exists(cur_veh) then
			clear_prompt("park")
			local spd = tonumber(ncall("ENTITY::GET_ENTITY_SPEED", "h->f32", cur_veh)) or 0.0
			if spd < 2.5 then
				local p_key = ph_home.id .. ":veh:" .. tostring(ph_idx)
				if park_hid ~= p_key then
					park_hid = p_key
					hint(ph_bay.label, "Press [G] or D-Pad Right to save or manage your vehicle in this bay.", 5)
				end
				-- Strictly [G] or bare D-Pad Right in-vehicle (zero INP_CTX / [E] / [Y] exit or LB/RB chord collision!)
				local mod_held = (ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_LB) == true)
					or (ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_RB) == true)
				local down = (vise.input.is_key_down(VK_G) == true)
					or ((not mod_held) and ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_DPAD_RIGHT) == true)
				if down and not veh_key_was_down then
					open_garage_spot_menu(ph_home, ph_bay, ph_idx, cur_veh)
				end
				veh_key_was_down = down
			else
				park_hid = ""
				veh_key_was_down = false
			end
		else
			veh_key_was_down = false
			local bay_v = find_any_veh_in_bay(ph_bay)
			local want_txt = if bay_v ~= nil then ph_bay.label else ("Manage " .. ph_bay.label)
			local p_key = ph_home.id .. ":" .. tostring(ph_idx) .. ":" .. (if bay_v ~= nil then "v" else "e")
			if park_hid ~= p_key or (park_prompt ~= nil and not park_prompt:exists()) then
				clear_prompt("park")
				if ok_gui and type(GameUI) == "table" and type(GameUI.prompt) == "function" then
					local okp, pr = pcall(GameUI.prompt, {
						text = want_txt,
						at = { x = ph_bay.x, y = ph_bay.y, z = ph_bay.z + 0.9 },
						on_press = function()
							local live_v = find_any_veh_in_bay(ph_bay)
							open_garage_spot_menu(ph_home, ph_bay, ph_idx, live_v)
						end,
					})
					if okp and pr ~= nil then park_prompt = pr; park_hid = p_key end
				end
			end
		end
	else
		veh_key_was_down = false
		clear_prompt("park")
		park_hid = ""
	end

	Focus.tick(step, is_list_open() or Cinematics.is_active())
	UI.tick(step)
end)

vise.on_unload(function(reason: string)
	if reason == "shutdown" then return end
	if is_list_open() then close_list() end
	end_phone_call()
	Cinematics.stop()
	G.end_safe_scene("safehouse_reloc")
	G.ui_release("safehouse_menu")
	G.ui_release("walkup_buy")
	clear_prompt("kitchen"); clear_prompt("bed"); clear_prompt("wardrobe"); clear_prompt("park"); clear_prompt("main"); clear_prompt("buy")
	pcall(clear_belongings)
	pcall(clear_living_family)
	pcall(Focus.clear_all)
	pcall(function() fam_cast:cleanup() end)
end)
