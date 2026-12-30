--!strict
-- Leonida Equestrian, Stables, Saddles & Turf Championship Catalog (`lib/leonida_horses_catalog.luau`)
--
-- Pure data definitions decoupled for SixM client/server portability:
--   * Verified GTA VI 1.0.2.1 horse models (`crm_horse_quarter_m_00`, `crm_horse_m_00`,
--     `crm_horse_generic_m_00`), real saddle (`crm_horse_generic_m_00_saddle_00`), and
--     real blanket (`crm_horse_generic_m_00_blanket_00`).
--   * Real verified map locations from GTA VI 1.0.2.1 `.zmap` files:
--       - Vice City Casino Grandstand Oval (`nm_38.zmap`: -155, 2998, 2.5)
--       - Lowlands Auction Stables (`lo_spl_08`: -841.4, 2664.6, 13.4)
--       - Port Gellhorn Country Racetrack (`lo_lr4_01`: -3691.7, 5132.7, 43.3)
--       - Foothills Highland Ranch Stables (`fh_shl_06`: -3379.9, 7573.3, 48.4)

local M = {}

M.MODEL_HORSE_QUARTER = "0xD408A41533BD716D" -- vise-validate: model-hash (crm_horse_quarter_m_00)
M.MODEL_HORSE_STD     = "0x8E6929B2E73E3F2C" -- vise-validate: model-hash (crm_horse_m_00)
M.MODEL_HORSE_GENERIC = "0x3221ACA0CDC1F58D" -- vise-validate: model-hash (crm_horse_generic_m_00)
M.PROP_SADDLE         = "0x9C8840F875FD8CDC" -- vise-validate: model-hash (crm_horse_generic_m_00_saddle_00)
M.PROP_BLANKET        = "0xF10BF8B3ACB760C0" -- vise-validate: model-hash (crm_horse_generic_m_00_blanket_00)

export type HorseBreed = {
	id: string,
	name: string,
	coat: string,
	tier: number, -- 1..4 (tier >= 3 eligible for Grand Derby without extra training!)
	price: number,
	model: string,
	base_speed: number,   -- 1..10
	base_stamina: number, -- 1..10
	base_accel: number,   -- 1..10
	base_handling: number,-- 1..10
	desc: string,
}

M.BREEDS = {
	{
		id = "leonida_quarter", name = "Leonida Quarter Horse", coat = "Chestnut Bay", tier = 1,
		price = 12500, model = M.MODEL_HORSE_QUARTER,
		base_speed = 5, base_stamina = 6, base_accel = 6, base_handling = 6,
		desc = "Sure-footed ranch workhorse ideal for trails, swamps, and learning the reins.",
	},
	{
		id = "glades_mustang", name = "Grassrivers Mustang", coat = "Buckskin Dun", tier = 1,
		price = 22000, model = M.MODEL_HORSE_GENERIC,
		base_speed = 6, base_stamina = 7, base_accel = 6, base_handling = 6,
		desc = "Wild-bred endurance runner with fearless temperament around city traffic.",
	},
	{
		id = "ambrosia_paint", name = "Ambrosia Paint", coat = "Tobiano Pinto", tier = 2,
		price = 36000, model = M.MODEL_HORSE_QUARTER,
		base_speed = 6, base_stamina = 7, base_accel = 7, base_handling = 7,
		desc = "Responsive circuit contender prized at Lowlands auctions for tight cornering.",
	},
	{
		id = "keys_warmblood", name = "Leonida Warmblood", coat = "Dapple Grey", tier = 2,
		price = 58000, model = M.MODEL_HORSE_STD,
		base_speed = 7, base_stamina = 8, base_accel = 7, base_handling = 7,
		desc = "Balanced coastal showjumper with deep lungs for multi-lap turf races.",
	},
	{
		id = "vice_thoroughbred", name = "Vice City Thoroughbred", coat = "Blood Bay", tier = 3,
		price = 95000, model = M.MODEL_HORSE_STD,
		base_speed = 8, base_stamina = 7, base_accel = 8, base_handling = 7,
		desc = "Pure sprint thoroughbred bred for the Vice City Casino grandstand straightaways.",
	},
	{
		id = "gellhorn_arabian", name = "Port Gellhorn Arabian", coat = "Rose Grey", tier = 3,
		price = 165000, model = M.MODEL_HORSE_STD,
		base_speed = 8, base_stamina = 9, base_accel = 9, base_handling = 9,
		desc = "Elite agile championship mount with razor turn-in and relentless recovery.",
	},
	{
		id = "star_akhal_teke", name = "Star Island Akhal-Teke", coat = "Metallic Palomino", tier = 4,
		price = 285000, model = M.MODEL_HORSE_QUARTER,
		base_speed = 9, base_stamina = 9, base_accel = 9, base_handling = 8,
		desc = "Golden-coated billionaire's import — built to dominate the Grand Derby.",
	},
	{
		id = "sovereign_stallion", name = "Sovereign Black Stallion", coat = "Obsidian Jet", tier = 4,
		price = 480000, model = M.MODEL_HORSE_STD,
		base_speed = 10, base_stamina = 9, base_accel = 10, base_handling = 9,
		desc = "Undisputed crown jewel of the Leonida Turf Club. Maximum natural velocity and presence.",
	},
} :: { HorseBreed }

export type SaddleDef = {
	id: string,
	name: string,
	price: number,
	speed_bonus: number,
	stamina_bonus: number,
	accel_bonus: number,
	handling_bonus: number,
	stamina_drain_mult: number,
	desc: string,
}

M.SADDLES = {
	{
		id = "ranch_stock", name = "Ranch Leather Saddle", price = 0,
		speed_bonus = 0, stamina_bonus = 0, accel_bonus = 0, handling_bonus = 0, stamina_drain_mult = 1.00,
		desc = "Standard broken-in working leather saddle.",
	},
	{
		id = "glades_trail", name = "Glades Trail Saddle", price = 3200,
		speed_bonus = 0, stamina_bonus = 1, accel_bonus = 0, handling_bonus = 1, stamina_drain_mult = 0.88,
		desc = "Balanced padded tree that eases fatigue on long cross-county rides.",
	},
	{
		id = "gellhorn_endurance", name = "Gellhorn Endurance Tack", price = 7800,
		speed_bonus = 1, stamina_bonus = 2, accel_bonus = 0, handling_bonus = 1, stamina_drain_mult = 0.78,
		desc = "Ventilated endurance rig built for multi-lap dirt and turf stamina management.",
	},
	{
		id = "vice_racing_lite", name = "Vice Racing Ultralight", price = 16500,
		speed_bonus = 2, stamina_bonus = 0, accel_bonus = 2, handling_bonus = 1, stamina_drain_mult = 0.85,
		desc = "Featherweight jockey saddle trimmed for explosive gate launches and straight-line pace.",
	},
	{
		id = "cuban_silver", name = "Little Cuba Silver-Studded", price = 28000,
		speed_bonus = 1, stamina_bonus = 2, accel_bonus = 1, handling_bonus = 2, stamina_drain_mult = 0.72,
		desc = "Hand-tooled championship leather with sterling stirrups and balanced grip.",
	},
	{
		id = "sovereign_derby", name = "Sovereign Derby Carbon-Leather", price = 62000,
		speed_bonus = 3, stamina_bonus = 2, accel_bonus = 3, handling_bonus = 2, stamina_drain_mult = 0.62,
		desc = "Bespoke carbon-tree Grand Derby tack — peak speed, burst acceleration, and stamina efficiency.",
	},
} :: { SaddleDef }

export type FeedDef = {
	id: string,
	name: string,
	price: number,
	hunger_restore: number,
	stamina_restore: number,
	stat_xp: number,
	bond_gain: number,
}

M.FEEDS = {
	{ id = "hay_oats",     name = "Sweet Oats & Hay",          price = 45,  hunger_restore = 35, stamina_restore = 30, stat_xp = 12, bond_gain = 4 },
	{ id = "fresh_carrot", name = "Fresh Leonida Carrots",     price = 75,  hunger_restore = 45, stamina_restore = 45, stat_xp = 18, bond_gain = 7 },
	{ id = "orchard_apple",name = "Ambrosia Orchard Apples",   price = 110, hunger_restore = 55, stamina_restore = 60, stat_xp = 26, bond_gain = 10 },
	{ id = "electrolytes", name = "Turf Pro Electrolyte Mash", price = 240, hunger_restore = 80, stamina_restore = 100,stat_xp = 42, bond_gain = 12 },
} :: { FeedDef }

export type StableSite = {
	id: string,
	name: string,
	keeper: string,
	model: string,
	x: number, y: number, z: number, h: number,
	horse_x: number, horse_y: number, horse_z: number, horse_h: number,
	is_racing_hq: boolean,
}

M.STABLES = {
	{
		id = "stable_auction_lowlands",
		name = "Lowlands Auction Stables",
		keeper = "Arthur Vance",
		model = "0x522BD429401B50A5", -- vise-validate: model-hash
		x = -841.40, y = 2664.65, z = 13.38, h = 1.60,
		horse_x = -834.80, horse_y = 2662.20, horse_z = 13.38, horse_h = 2.40,
		is_racing_hq = false,
	},
	{
		id = "stable_casino_paddock",
		name = "Vice City Grandstand Paddock",
		keeper = "Elena Morales",
		model = "0x0D4889A68A1D79FB", -- vise-validate: model-hash
		x = -168.50, y = 2992.40, z = 2.65, h = 4.70,
		horse_x = -156.00, horse_y = 2995.00, horse_z = 2.65, horse_h = 0.0,
		is_racing_hq = true,
	},
	{
		id = "stable_foothills_ranch",
		name = "Highland Ranch Stables",
		keeper = "Boone Mercer",
		model = "0x89CE90F5A669ABBC", -- vise-validate: model-hash
		x = -3379.90, y = 7573.28, z = 48.36, h = 2.80,
		horse_x = -3372.50, horse_y = 7569.40, horse_z = 48.36, horse_h = 1.10,
		is_racing_hq = false,
	},
} :: { StableSite }

export type RaceCourse = {
	id: string,
	name: string,
	venue: string,
	is_championship: boolean,
	laps: number,
	entry_fee: number,
	purse: number,
	ai_speed: number, -- m/s target cruise speed of rival jockeys
	min_horse_speed: number,
	rivals: { { name: string, horse: string, speed_factor: number } },
	waypoints: { { x: number, y: number, z: number } },
}

-- 4 Qualifying Circuit Races + 1 Ultimate Weekly Grand Derby at Vice City Casino Horse Stadium (`nm_38`)!
M.RACES = {
	{
		id = "race_foothills", name = "Foothills Trail Cup", venue = "Highland Ranch Loop",
		is_championship = false, laps = 2, entry_fee = 2500, purse = 18000, ai_speed = 16.5, min_horse_speed = 4,
		rivals = {
			{ name = "Cole Mercer",   horse = "Dusty Spur",    speed_factor = 0.96 },
			{ name = "Tessa Ray",     horse = "Pine Runner",   speed_factor = 1.00 },
			{ name = "Hector Ruiz",   horse = "Red Creek",     speed_factor = 1.03 },
		},
		waypoints = {
			{ x = -3360, y = 7560, z = 48.4 }, { x = -3270, y = 7630, z = 48.4 },
			{ x = -3190, y = 7540, z = 48.4 }, { x = -3250, y = 7440, z = 48.4 },
			{ x = -3345, y = 7475, z = 48.4 },
		},
	},
	{
		id = "race_lowlands", name = "Lowlands Plantation Stakes", venue = "Auction Stables Turf",
		is_championship = false, laps = 2, entry_fee = 6000, purse = 42000, ai_speed = 18.2, min_horse_speed = 5,
		rivals = {
			{ name = "Jodie Vance",   horse = "Cane Lightning", speed_factor = 0.98 },
			{ name = "Devon Brooks",  horse = "Marsh King",     speed_factor = 1.02 },
			{ name = "Lina Costa",    horse = "Sugar Baron",    speed_factor = 1.05 },
		},
		waypoints = {
			{ x = -820, y = 2660, z = 13.4 }, { x = -660, y = 2690, z = 13.4 },
			{ x = -560, y = 2560, z = 13.4 }, { x = -690, y = 2440, z = 13.4 },
			{ x = -840, y = 2510, z = 13.4 },
		},
	},
	{
		id = "race_gellhorn", name = "Port Gellhorn Classic", venue = "Port Gellhorn Racetrack",
		is_championship = false, laps = 2, entry_fee = 14000, purse = 95000, ai_speed = 20.0, min_horse_speed = 6,
		rivals = {
			{ name = "Ricky Vance",   horse = "Iron Hoof",      speed_factor = 0.99 },
			{ name = "Sonia Mendez",  horse = "Bayou Comet",    speed_factor = 1.03 },
			{ name = "Travis Hale",   horse = "Gellhorn Gold",  speed_factor = 1.06 },
		},
		waypoints = {
			{ x = -3690, y = 5120, z = 43.3 }, { x = -3840, y = 5150, z = 43.3 },
			{ x = -3960, y = 5020, z = 43.3 }, { x = -3870, y = 4860, z = 43.3 },
			{ x = -3710, y = 4930, z = 43.3 },
		},
	},
	{
		id = "race_vice_qualifier", name = "Vice City Turf Qualifier", venue = "Vice City Casino Grandstand Oval",
		is_championship = false, laps = 3, entry_fee = 25000, purse = 180000, ai_speed = 21.8, min_horse_speed = 7,
		rivals = {
			{ name = "Marco Bellini", horse = "Starlight Flash", speed_factor = 1.00 },
			{ name = "Camila Reyes",  horse = "Neon Empress",    speed_factor = 1.03 },
			{ name = "Elena Morales", horse = "Vice Crown",      speed_factor = 1.07 },
		},
		waypoints = {
			{ x = -150, y = 3000, z = 2.6 }, { x = -110, y = 3190, z = 2.6 },
			{ x = -195, y = 3235, z = 2.6 }, { x = -235, y = 3010, z = 2.6 },
			{ x = -225, y = 2810, z = 2.6 }, { x = -130, y = 2805, z = 2.6 },
		},
	},
	{
		id = "race_grand_derby", name = "VICE CITY GRAND DERBY (WEEKLY)", venue = "Vice City Casino Horse Racing Stadium",
		is_championship = true, laps = 3, entry_fee = 0, purse = 500000, ai_speed = 24.2, min_horse_speed = 8,
		rivals = {
			{ name = "Lord Alistair", horse = "Sovereign Eclipse", speed_factor = 1.01 },
			{ name = "Camila Reyes",  horse = "Miami Mirage",      speed_factor = 1.04 },
			{ name = "Elena Morales", horse = "Midnight Crown",    speed_factor = 1.07 },
			{ name = "Victor Koval",  horse = "Golden Tsar",       speed_factor = 1.09 },
		},
		waypoints = {
			{ x = -150, y = 3000, z = 2.6 }, { x = -110, y = 3190, z = 2.6 },
			{ x = -195, y = 3235, z = 2.6 }, { x = -235, y = 3010, z = 2.6 },
			{ x = -225, y = 2810, z = 2.6 }, { x = -130, y = 2805, z = 2.6 },
		},
	},
} :: { RaceCourse }

M.BREED_BY_ID = {} :: { [string]: HorseBreed }
for _, b in ipairs(M.BREEDS) do M.BREED_BY_ID[b.id] = b end

M.SADDLE_BY_ID = {} :: { [string]: SaddleDef }
for _, s in ipairs(M.SADDLES) do M.SADDLE_BY_ID[s.id] = s end

M.FEED_BY_ID = {} :: { [string]: FeedDef }
for _, f in ipairs(M.FEEDS) do M.FEED_BY_ID[f.id] = f end

M.RACE_BY_ID = {} :: { [string]: RaceCourse }
for _, r in ipairs(M.RACES) do M.RACE_BY_ID[r.id] = r end

return M
