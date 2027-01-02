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
--   * Physical paddock stall coordinates per stable so stabled horses visibly reside in their stalls.

local M = {}

-- GTA VI 1.0.2.1 ships a single complete horse metaped `.zkit` (`crm_horse_generic_m_00.zkit`) with
-- 5 verified outfit presets (`0x9C12E965`, `0x1C10695E`, `0x2E470DCB` bare coats; `0x03104D59` native saddled + blanketed!).
-- `crm_horse_quarter_m_00` and `crm_horse_m_00` are fragment-only stubs without `.zkit`/body drawables.
M.MODEL_HORSE_GENERIC = "0x3221ACA0CDC1F58D" -- vise-validate: model-hash (crm_horse_generic_m_00)
M.MODEL_HORSE_QUARTER = "0x3221ACA0CDC1F58D" -- vise-validate: model-hash (crm_horse_generic_m_00)
M.MODEL_HORSE_STD     = "0x3221ACA0CDC1F58D" -- vise-validate: model-hash (crm_horse_generic_m_00)
M.PRESET_COATS        = { 0x9C12E965, 0x1C10695E, 0x2E470DCB }
M.PRESET_SADDLED      = 0x03104D59 -- 8-component native metaped saddled + blanketed preset!
M.PROP_SADDLE         = "0x9C8840F875FD8CDC" -- vise-validate: model-hash (crm_horse_generic_m_00_saddle_00)
M.PROP_BLANKET        = "0xF10BF8B3ACB760C0" -- vise-validate: model-hash (crm_horse_generic_m_00_blanket_00)

-- Verified GTA VI 1.0.2.1 paddock, stable & car-race-parity starting-gate/finish-arch props
M.PROP_HAYBALE_1      = "0x3A1DC83B7D0FD5FA" -- vise-validate: model-hash (prop_am_haybale_seating_01a — compact square straw bale)
M.PROP_HAYBALE_2      = "0x3A1DC83B7D0FD5FA" -- vise-validate: model-hash (prop_am_haybale_seating_01a — compact square straw bale)
M.PROP_FENCE_1        = "0xC59B417262AA40A8" -- vise-validate: model-hash (prop_am_fence_wood_01a — authentic timber ranch rail)
M.PROP_FENCE_2        = "0xD2F488100C04C32D" -- vise-validate: model-hash (prop_am_fence_wood_02a — authentic timber ranch rail)
M.PROP_TROUGH         = "0xCA2AECA3A57C8C7D" -- vise-validate: model-hash (prop_am_livestock_trough_01a)
M.PROP_RACE_ARCH      = "0x57B87BD03A369D20" -- vise-validate: model-hash (prop_am_inflatable_arch_01a)
M.PROP_START_GATE     = "0xC52F209463FA6991" -- vise-validate: model-hash (prop_am_gate_arched_01a_frame)
M.PROP_RACE_POLE      = "0x9CD197585281F3EB" -- vise-validate: model-hash (prop_am_horse_pole_01a)
M.PROP_SADDLERACK     = "0xAE49C27000BB7FD5" -- vise-validate: model-hash (prefab_am_saddlerack_01)
M.PROP_SADDLEBAG      = "0xDD8AE069395A9438" -- vise-validate: model-hash (prop_am_backpack_01b)

-- Verified GTA VI 1.0.2.1 grandstand & railside cheering spectator ped pool
M.SPECTATOR_MODELS = {
	"0x84A9F662ACAE3344", -- vise-validate: model-hash (a_m_x_aa_golfer_sport_mixed_mid_00)
	"0x71458D0B04B43BE6", -- vise-validate: model-hash (a_f_x_aa_activewear_sport_mixed_mid_00)
	"0x6D3A69E9DF2C549D", -- vise-validate: model-hash (s_m_x_aa_shopkeeperartisanal_00)
	"0xCC2CBFF93FF06366", -- vise-validate: model-hash (s_f_x_aa_shopkeeperartisanal_00)
	"0x20475260A0FE9FC9", -- vise-validate: model-hash (s_f_x_aa_shopkeeperthrifthip_00)
	"0xFFFEE4DEEF28B002", -- vise-validate: model-hash (s_m_x_aa_shopkeeperthrifthip_00)
}

-- Pre-race rival banter & Elena Morales starting-gate countdown calls
M.RIVAL_BANTER = {
	"Keep your stirrups tight — my bloodline eats Vice City dirt for breakfast!",
	"Hope you brought a lighter saddle, friend. Turn two is where pretenders fade.",
	"Grandstand's packed to the rafters today — don't blink when the gate pops!",
	"You're looking at the rail favorite. Try to stay out of my dust down the backstretch!",
}
M.COUNTDOWN_CALLS = {
	[3] = "THREE! Hands on the reins, riders — hold steady at the gate!",
	[2] = "TWO! Crowd's on their feet — lock into the stirrups!",
	[1] = "ONE! Deep breath, lean forward...",
	[0] = "AND THEY'RE OFF! Drive hard into the first turn!",
}

-- Verified GTA VI 1.0.2.1 equestrian & athletic rival jockey ped models (zero gym-tights XXL!)
M.JOCKEY_MODELS = {
	"0x78B6B933319EC8CA", -- vise-validate: model-hash (s_m_x_aa_equestrianstaff_00)
	"0xCC87C943C6407B98", -- vise-validate: model-hash (s_f_x_aa_equestrianstaff_00)
	"0x84A9F662ACAE3344", -- vise-validate: model-hash (a_m_x_aa_golfer_sport_mixed_mid_00)
	"0x71458D0B04B43BE6", -- vise-validate: model-hash (a_f_x_aa_activewear_sport_mixed_mid_00)
}

export type HorseBreed = {
	id: string,
	name: string,
	coat: string,
	tier: number, -- 1..4 (tier >= 3 eligible for Grand Derby without extra training!)
	price: number,
	model: string,
	base_speed: number,    -- 1..10
	base_stamina: number,  -- 1..10
	base_accel: number,    -- 1..10
	base_handling: number, -- 1..10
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
	tint_index: number,
	blanket_tint: number,
	use_blanket: boolean,
	has_pack: boolean,
	pack_tint: number,
	blanket_z: number,
	saddle_z: number,
	desc: string,
}

M.SADDLES = {
	{
		id = "ranch_stock", name = "Ranch Leather Saddle", price = 0,
		speed_bonus = 0, stamina_bonus = 0, accel_bonus = 0, handling_bonus = 0, stamina_drain_mult = 1.00,
		tint_index = 0, blanket_tint = 0, use_blanket = false, has_pack = false, pack_tint = 0,
		blanket_z = 0.24, saddle_z = 0.27,
		desc = "Standard broken-in bare leather working saddle (minimalist stock rig).",
	},
	{
		id = "glades_trail", name = "Glades Trail Saddle", price = 3200,
		speed_bonus = 0, stamina_bonus = 1, accel_bonus = 0, handling_bonus = 1, stamina_drain_mult = 0.88,
		tint_index = 1, blanket_tint = 3, use_blanket = true, has_pack = true, pack_tint = 1,
		blanket_z = 0.245, saddle_z = 0.275,
		desc = "Padded trail saddle with woven blanket and rear cantle trail pack for cross-county rides.",
	},
	{
		id = "gellhorn_endurance", name = "Gellhorn Endurance Tack", price = 7800,
		speed_bonus = 1, stamina_bonus = 2, accel_bonus = 0, handling_bonus = 1, stamina_drain_mult = 0.78,
		tint_index = 2, blanket_tint = 5, use_blanket = true, has_pack = true, pack_tint = 4,
		blanket_z = 0.25, saddle_z = 0.28,
		desc = "Ventilated endurance rig with high-vis quilted blanket and hydration saddle pack.",
	},
	{
		id = "vice_racing_lite", name = "Vice Racing Ultralight", price = 16500,
		speed_bonus = 2, stamina_bonus = 0, accel_bonus = 2, handling_bonus = 1, stamina_drain_mult = 0.85,
		tint_index = 3, blanket_tint = 7, use_blanket = true, has_pack = false, pack_tint = 0,
		blanket_z = 0.235, saddle_z = 0.265,
		desc = "Stripped featherweight jockey saddle over a bright Turf Club racing cloth for explosive gate launches.",
	},
	{
		id = "cuban_silver", name = "Little Cuba Silver-Studded", price = 28000,
		speed_bonus = 1, stamina_bonus = 2, accel_bonus = 1, handling_bonus = 2, stamina_drain_mult = 0.72,
		tint_index = 4, blanket_tint = 2, use_blanket = true, has_pack = true, pack_tint = 6,
		blanket_z = 0.255, saddle_z = 0.285,
		desc = "Hand-tooled silver-accent championship leather with crimson blanket and show saddlebag.",
	},
	{
		id = "sovereign_derby", name = "Sovereign Derby Carbon-Leather", price = 62000,
		speed_bonus = 3, stamina_bonus = 2, accel_bonus = 3, handling_bonus = 2, stamina_drain_mult = 0.62,
		tint_index = 6, blanket_tint = 1, use_blanket = true, has_pack = false, pack_tint = 0,
		blanket_z = 0.25, saddle_z = 0.28,
		desc = "Bespoke championship obsidian-gold Grand Derby tack — peak speed, burst acceleration, and stamina efficiency.",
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
	{ id = "hay_oats",      name = "Sweet Oats & Hay",          price = 45,  hunger_restore = 35, stamina_restore = 30, stat_xp = 12, bond_gain = 4 },
	{ id = "fresh_carrot",  name = "Fresh Leonida Carrots",     price = 75,  hunger_restore = 45, stamina_restore = 45, stat_xp = 18, bond_gain = 7 },
	{ id = "orchard_apple", name = "Ambrosia Orchard Apples",   price = 110, hunger_restore = 55, stamina_restore = 60, stat_xp = 26, bond_gain = 10 },
	{ id = "electrolytes",  name = "Turf Pro Electrolyte Mash", price = 240, hunger_restore = 80, stamina_restore = 100, stat_xp = 42, bond_gain = 12 },
} :: { FeedDef }

export type PaddockStall = { x: number, y: number, z: number, h: number }

export type StableSite = {
	id: string,
	name: string,
	keeper: string,
	model: string,
	x: number, y: number, z: number, h: number,
	horse_x: number, horse_y: number, horse_z: number, horse_h: number,
	is_racing_hq: boolean,
	stalls: { PaddockStall },
}

M.STABLES = {
	{
		id = "stable_auction_lowlands",
		name = "Lowlands Auction Stables",
		keeper = "Arthur Vance",
		model = "0x78B6B933319EC8CA", -- vise-validate: model-hash (s_m_x_aa_equestrianstaff_00)
		x = -841.40, y = 2664.65, z = 13.38, h = 1.60,
		horse_x = -834.80, horse_y = 2662.20, horse_z = 13.38, horse_h = 2.40,
		is_racing_hq = false,
		stalls = {
			{ x = -831.5, y = 2669.0, z = 13.38, h = 2.40 },
			{ x = -828.0, y = 2666.2, z = 13.38, h = 2.40 },
			{ x = -824.5, y = 2663.4, z = 13.38, h = 2.40 },
			{ x = -830.0, y = 2656.5, z = 13.38, h = 1.20 },
			{ x = -826.5, y = 2653.8, z = 13.38, h = 1.20 },
			{ x = -823.0, y = 2651.0, z = 13.38, h = 1.20 },
		},
	},
	{
		id = "stable_casino_paddock",
		name = "Vice City Grandstand Paddock",
		keeper = "Elena Morales",
		model = "0xCC87C943C6407B98", -- vise-validate: model-hash (s_f_x_aa_equestrianstaff_00)
		x = -168.50, y = 2992.40, z = 2.65, h = 4.70,
		horse_x = -156.00, horse_y = 2995.00, horse_z = 2.65, horse_h = 0.0,
		is_racing_hq = true,
		stalls = {
			{ x = -163.2, y = 2991.5, z = 2.65, h = 2.35 },
			{ x = -159.5, y = 2992.8, z = 2.65, h = 2.75 },
			{ x = -156.2, y = 2991.6, z = 2.65, h = 2.90 },
			{ x = -162.5, y = 2985.5, z = 2.65, h = 0.0 },
			{ x = -159.0, y = 2985.5, z = 2.65, h = 0.0 },
			{ x = -155.5, y = 2985.5, z = 2.65, h = 0.0 },
		},
	},
	{
		id = "stable_foothills_ranch",
		name = "Highland Ranch Stables",
		keeper = "Boone Mercer",
		model = "0xA9CD27A78698DC42", -- vise-validate: model-hash (s_m_x_aa_cattlerancher_00)
		x = -3379.90, y = 7573.28, z = 48.36, h = 2.80,
		horse_x = -3372.50, horse_y = 7569.40, horse_z = 48.36, horse_h = 1.10,
		is_racing_hq = false,
		stalls = {
			{ x = -3369.0, y = 7577.5, z = 48.36, h = 2.20 },
			{ x = -3365.2, y = 7574.8, z = 48.36, h = 2.20 },
			{ x = -3361.4, y = 7572.1, z = 48.36, h = 2.20 },
			{ x = -3368.0, y = 7563.5, z = 48.36, h = 0.80 },
			{ x = -3364.2, y = 7560.8, z = 48.36, h = 0.80 },
			{ x = -3360.4, y = 7558.1, z = 48.36, h = 0.80 },
		},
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

-- Multi-beat protagonist-aware stories for Elena Morales (Leonida Turf Club Steward)
M.ELENA_STORIES = {
	{
		{
			line_id = "greet", speaker = "npc",
			text = "Every thoroughbred in Leonida passes through this paddock before they ever smell Grandstand turf.",
			dur_ms = 4200,
		},
		{
			line_id = "reply", speaker = "player",
			text = "Sounds like serious money on the rail.",
			jason_text = "Saw the crowd pouring into the grandstand. Serious money riding on these rails.",
			lucia_text = "I grew up watching the grandstand odds boards. Who's running the book these days?",
			dur_ms = 3600,
		},
		{
			line_id = "greet", speaker = "npc",
			text = "Sweep all four qualifiers — Foothills, Lowlands, Gellhorn, and our Oval — and I'll sign your badge for the Weekly Grand Derby. Unlimited bets, zero ceiling.",
			dur_ms = 5200,
		},
	},
	{
		{
			line_id = "greet", speaker = "npc",
			text = "Don't starve your mount or overfeed them in five minutes. Real champions eat steady meals every six hours and put miles on their legs.",
			dur_ms = 4600,
		},
		{
			line_id = "reply", speaker = "player",
			text = "Good to know — we'll treat them right.",
			jason_text = "Got it. Steady feed, clean coat, and hard miles out on the trail.",
			lucia_text = "Same discipline as the gym — consistent routine beats shortcuts every time.",
			dur_ms = 3600,
		},
		{
			line_id = "greet", speaker = "npc",
			text = "And upgrade to a carbon-leather derby saddle once your bankroll grows. Cuts stamina drain right down the backstretch.",
			dur_ms = 4400,
		},
	},
	{
		{
			line_id = "greet", speaker = "npc",
			text = "Lord Alistair flew his Akhal-Teke straight onto Star Island last Tuesday. Already bragging on the Leonida Turf Club feed.",
			dur_ms = 4500,
		},
		{
			line_id = "reply", speaker = "player",
			text = "Let him talk — we'll settle it on the dirt.",
			jason_text = "Let him talk on the feed. We'll see who crosses the wire first.",
			lucia_text = "Nothing sweeter than taking a billionaire's money in front of the whole stadium.",
			dur_ms = 3800,
		},
		{
			line_id = "greet", speaker = "npc",
			text = "Even if your horse is resting, you can always book a Grandstand rail seat and back a champion mount for 3.5-to-1.",
			dur_ms = 4400,
		},
	},
}

M.BREED_BY_ID = {} :: { [string]: HorseBreed }
for _, b in ipairs(M.BREEDS) do M.BREED_BY_ID[b.id] = b end

M.SADDLE_BY_ID = {} :: { [string]: SaddleDef }
for _, s in ipairs(M.SADDLES) do M.SADDLE_BY_ID[s.id] = s end

M.FEED_BY_ID = {} :: { [string]: FeedDef }
for _, f in ipairs(M.FEEDS) do M.FEED_BY_ID[f.id] = f end

M.RACE_BY_ID = {} :: { [string]: RaceCourse }
for _, r in ipairs(M.RACES) do M.RACE_BY_ID[r.id] = r end

M.STABLE_BY_ID = {} :: { [string]: StableSite }
for _, st in ipairs(M.STABLES) do M.STABLE_BY_ID[st.id] = st end

return M
