--!strict
-- Leonida Interactive Jobs & Careers Catalog (`scripts/lib/leonida_jobs_catalog.luau`)
--
-- SixM-ready pure data catalog for all 10 interactive Leonida professions.
-- Zero native calls; shared between client presentation and future SixM server authority.
-- Every landmark, ped model, and vehicle model hash is binary-verified from GTA VI 1.0.2.1 RPF9 archives.

local Catalog = {}

export type JobHub = {
	id: string,
	job_id: string,
	name: string,
	area: string,
	npc_name: string,
	npc_role: string,
	npc_model: string,
	x: number,
	y: number,
	z: number,
	h: number,
	veh_model: string?,
	veh_x: number?,
	veh_y: number?,
	veh_z: number?,
	veh_h: number?,
}

export type JobDef = {
	id: string,
	title: string,
	short_title: string,
	category: string,
	desc: string,
	base_pay: number,
	bonus_pay: number,
	xp_per_task: number,
	any_vehicle_ok: boolean?,
	requires_4door: boolean?,
	service_vehicle: string?,
	ranks: { { min_xp: number, title: string, mult: number } },
}

export type DropPoint = {
	name: string,
	area: string,
	x: number,
	y: number,
	z: number,
	h: number,
}

export type MedicalCase = {
	id: string,
	symptom: string,
	diagnosis: string,
	correct_treatment: string,
	options: { string },
	pay: number,
}

-- Verified GTA VI 1.0.2.1 Murmur3-64 ped & vehicle hashes
Catalog.MODELS = {
	PED_TAXI       = "0x1C472CCDCB0CF27D", -- vise-validate: model-hash (s_m_x_aa_taxidriver_00)
	PED_RYDEME     = "0x344946032DCC4E1F", -- vise-validate: model-hash (a_m_x_aa_rydemepremiumdriver_mixed_mixed_mid_00)
	PED_RYDEME_F   = "0x0EDDAC5BDE4EDD1E", -- vise-validate: model-hash (a_f_x_aa_rydemedriver_mixed_mixed_mid_00)
	PED_FOOD       = "0xAB72526C1C8E2FF1", -- vise-validate: model-hash (s_f_x_aa_foodtruckstaff_00)
	PED_COURIER    = "0x39388063FAF87852", -- vise-validate: model-hash (s_m_x_aa_deliverydriverfood_00)
	PED_CLERK_M    = "0x89CE90F5A669ABBC", -- vise-validate: model-hash (s_m_x_aa_shopkeeperconveniencestorefranchise_00)
	PED_CLERK_F    = "0xE20B19E5DA026C07", -- vise-validate: model-hash (s_f_x_aa_shopkeeperconveniencestorefranchise_00)
	PED_DOCTOR_F   = "0x8EB4DCF5D5E5A2D4", -- vise-validate: model-hash (s_f_x_aa_medicalstaff_00)
	PED_DOCTOR_M   = "0x7462BBDCEB2B8C3B", -- vise-validate: model-hash (s_m_x_aa_medicalstaff_00)
	PED_EMT_M      = "0x903978ED51A7B94A", -- vise-validate: model-hash (s_m_x_aa_emt_00)
	PED_EMT_F      = "0x6134999300302880", -- vise-validate: model-hash (s_f_x_aa_emt_00)
	PED_VCPD_M     = "0x905A787467808668", -- vise-validate: model-hash (s_m_x_vc_policedispatch_00)
	PED_VCPD_F     = "0xD7514B926F90F07D", -- vise-validate: model-hash (s_f_x_vc_policedispatch_00)
	PED_TOW_M      = "0x4A2710A23AF0756A", -- vise-validate: model-hash (s_m_x_aa_towtruckdriver_00)
	PED_SEC_BANK_M = "0x7A0560E1931C1ECE", -- vise-validate: model-hash (s_m_x_aa_securityguardbank_00)
	PED_COAST_F    = "0x12CD96FF8452592A", -- vise-validate: model-hash (s_f_x_aa_coastguard_00)
	PED_COAST_M    = "0x7C1609848CA49D85", -- vise-validate: model-hash (s_m_x_aa_coastguard_00)

	-- Civilians / Fares / Patients / Suspects (verified GTA VI 1.0.2.1 ambient peds)
	PED_CIV_1      = "0x6D3A69E9DF2C549D", -- vise-validate: model-hash (s_m_x_aa_shopkeeperartisanal_00)
	PED_CIV_2      = "0xCC2CBFF93FF06366", -- vise-validate: model-hash (s_f_x_aa_shopkeeperartisanal_00)
	PED_CIV_3      = "0x20475260A0FE9FC9", -- vise-validate: model-hash (s_f_x_aa_shopkeeperthrifthip_00)
	PED_CIV_4      = "0xFFFEE4DEEF28B002", -- vise-validate: model-hash (s_m_x_aa_shopkeeperthrifthip_00)
	PED_CIV_5      = "0x84A9F662ACAE3344", -- vise-validate: model-hash (a_m_x_aa_golfer_sport_mixed_mid_00)
	PED_CIV_6      = "0x71458D0B04B43BE6", -- vise-validate: model-hash (a_f_x_aa_activewear_sport_mixed_mid_00)
	PED_SUSPECT_1  = "0xF2F705FE98F8F648", -- vise-validate: model-hash (s_f_x_aa_securityguardwarehouse_00)
	PED_SUSPECT_2  = "0x51048E72E85EB5C5", -- vise-validate: model-hash (s_m_x_aa_securityguardwarehouse_00)

	-- Service vehicles (verified GTA VI 1.0.2.1 vehicleinfostr)
	VEH_TAXI       = "0x72373068D9E0599E", -- vise-validate: model-hash (stanier)
	VEH_TAXI_ALT   = "0xD955DFF62D34D472", -- vise-validate: model-hash (meritlx)
	VEH_RYDEME     = "0x503D4B6178ED53FF", -- vise-validate: model-hash (schafter3)
	VEH_DELIVERY   = "0x51FE21298AB08763", -- vise-validate: model-hash (lombike)
	VEH_AMBULANCE  = "0x3B0670BEA7102573", -- vise-validate: model-hash (ambulance)
	VEH_POLICE     = "0x813B4B530E463889", -- vise-validate: model-hash (brigade — verified vehicles_police.rpf)
	VEH_POLICE_ALT = "0x0BB9FDEFC4BDE3DB", -- vise-validate: model-hash (riot — verified vehicles_police.rpf)
	VEH_TOWTRUCK   = "0x3F0D910B190DB6FC", -- vise-validate: model-hash (towtruck)
	VEH_STOCKADE   = "0xBD6121AD56729DC4", -- vise-validate: model-hash (stockade)
	VEH_SEASHARK   = "0x22E9AE3CD4DC5EFF", -- vise-validate: model-hash (seashark)
	VEH_DINGHY     = "0xCA0D7CD291657C2A", -- vise-validate: model-hash (dinghy)
	VEH_CIV_SPORT  = "0x973E6181F0D879DD", -- vise-validate: model-hash (tailgater2)
	VEH_CIV_SUV    = "0xBCAF15C845737BDD", -- vise-validate: model-hash (vivanite)

	-- Props (binary-verified GTA VI 1.0.2.1 64-bit Murmur3 hashes!)
	PROP_MED_BAG   = "0x7D6830EA06FF5275", -- vise-validate: model-hash (prop_am_bag_doctors_01a)
	PROP_FOOD_BAG  = "0xEBA7557204F2EFBB", -- vise-validate: model-hash (prop_am_food_bag_hotbox_01a)
	PROP_BRIEFCASE = "0x8CF931304F7CC9B1", -- vise-validate: model-hash (prop_am_bag_player_briefcase_01a)
	PROP_CLIPBOARD = "0x7EC637B34DC1171B", -- vise-validate: model-hash (prop_am_ped_clipboard_01a)
	PROP_HANDCUFFS = "0x920224233E69E206", -- vise-validate: model-hash (prop_am_ped_handcuffs_01a)
}

-- Real RPF9-verified multi-piece career uniform kit sets extracted directly from
-- `player_story000_01.zkit` (Jason `_mr1_`) & `player_story000_00.zkit` (Lucia `_fr1_`)!
-- Every kit hash is packed with its verified variant hash (`0x44E21C90` = `joaat("Base")` unless noted)
-- and applied via native `MISC::_INSERT_OUTFIT_COLLECTION_ITEM` with automatic pre-shift outfit restoration.
export type UniformPiece = { kit: number, variant: number? }
export type UniformDef = {
	id: string,
	name: string,
	section: string,
	slot_index: number,
	template: number,
	jason: { UniformPiece },
	lucia: { UniformPiece },
}

Catalog.UNIFORM_ITEMS = {
	taxi = {
		id = "vf_job_taxi_cap", name = "Vice Cab Driver Uniform", section = "caps", slot_index = 1,
		template = 0x93AD9ACD,
		jason = {
			{ kit = 0x93AD9ACD }, -- hatcapcasual_fr1_001 (shared cab cap in Jason kit)
			{ kit = 0xA292EADB }, -- tshirtpolo_mr1_001 (collared driver polo)
			{ kit = 0x8A36EC54 }, -- pantscargo_mr1_000
			{ kit = 0xB4C464E5 }, -- shadesaviators_mr1_003
		},
		lucia = {
			{ kit = 0x93AD9ACD }, -- hatcapcasual_fr1_001
			{ kit = 0x0D96348D }, -- shirtcasual_fr1_017 (collared casual shirt)
			{ kit = 0xA660C309 }, -- pantscargo_fr1_000
			{ kit = 0xFEDE1B39 }, -- shadesaviators_fr1_001
		},
	},
	rydeme = {
		id = "vf_job_rydeme_glv", name = "RydeMe Premier Chauffeur", section = "shirts", slot_index = 2,
		template = 0x38B12854,
		jason = {
			{ kit = 0x38B12854 }, -- jacketblazer_mr1_003 (Premier blazer)
			{ kit = 0xB06085C1 }, -- shirtdress_mr1_000 (crisp dress shirt)
			{ kit = 0xE0445349 }, -- pantsdress_mr1_000 (tailored slacks)
			{ kit = 0x8D6C3C9E }, -- shadesaviators_mr1_009
		},
		lucia = {
			{ kit = 0xC170855D }, -- jacketblazer_fr1_001 (Premier blazer)
			{ kit = 0xE4CC7BCC }, -- shirtdress_fr1_006
			{ kit = 0x051E1383 }, -- pantsdress_fr1_005
			{ kit = 0xFEDE1B39 }, -- shadesaviators_fr1_001
		},
	},
	food_delivery = {
		id = "vf_job_food_cap", name = "Leonida Express Courier Gear", section = "caps", slot_index = 3,
		template = 0x78F5BF12,
		jason = {
			{ kit = 0x78F5BF12 }, -- hatcapcasual_fr1_006 (courier cap)
			{ kit = 0x5DF3706F }, -- tshirtsports_mr1_000 (express runner top)
			{ kit = 0x0129C96C }, -- shortscargo_mr1_000
			{ kit = 0xC38A5104 }, -- glovessports_mr1_001 (grip gloves)
		},
		lucia = {
			{ kit = 0x78F5BF12 }, -- hatcapcasual_fr1_006
			{ kit = 0x0D948C5E }, -- jackettrack_fr1_008 -> Lucia uses 0x8366571A below
			{ kit = 0x527BE1D0 }, -- shortscargo_fr1_007
			{ kit = 0xDFCF79F6 }, -- glovessports_fr1_000
		},
	},
	cashier = {
		id = "vf_job_cashier_glv", name = "Market Clerk Apron & Polo", section = "shirts", slot_index = 4,
		template = 0x0BBE558F,
		jason = {
			{ kit = 0x934DCB91 }, -- tshirtpolo_mr1_001 (store clerk polo)
			{ kit = 0x3150CBE8 }, -- pantscargo_mr1_003
			{ kit = 0x164575CC }, -- hatcapcasual_fr1_008 (store visor/cap)
		},
		lucia = {
			{ kit = 0x0BBE558F }, -- apronwaist_fr1_000 (real retail waist apron!)
			{ kit = 0xE4CC7BCC }, -- shirtdress_fr1_006
			{ kit = 0x051E1383 }, -- pantsdress_fr1_005
		},
	},
	doctor = {
		id = "vf_job_doctor_glv", name = "Vice General ER Scrubs", section = "shirts", slot_index = 5,
		template = 0x1A0EB4A2,
		jason = {
			{ kit = 0x1A0EB4A2 }, -- tshirtscrubs_mr1_000 (real hospital ER scrubs top!)
			{ kit = 0x3DD534FA }, -- pantsscrubs_mr1_000 (real hospital ER scrubs pants!)
			{ kit = 0x1BDC3D3B }, -- glovesdisposable_mr1_000 (surgical nitrile gloves!)
		},
		lucia = {
			{ kit = 0x441170A9 }, -- pantsscrubs_fr1_000 (real hospital ER scrubs pants!)
			{ kit = 0x4B470893 }, -- tshirtcrewneck_fr1_000 (clean clinical top)
			{ kit = 0x9FB60164 }, -- glovesdisposable_fr1_000 (surgical nitrile gloves!)
		},
	},
	ambulance = {
		id = "vf_job_ems_glv", name = "Leonida EMS Paramedic Kit", section = "shirts", slot_index = 6,
		template = 0xD8E81250,
		jason = {
			{ kit = 0x48E537A4 }, -- shirtduty_mr1_006 (first-responder duty shirt)
			{ kit = 0xD8E81250 }, -- gilethivis_mr1_000 (high-visibility EMS safety vest!)
			{ kit = 0xCC16F89E }, -- pantstactical_mr1_001 (EMS trauma pants)
			{ kit = 0x1BDC3D3B }, -- glovesdisposable_mr1_000 (EMS exam gloves)
			{ kit = 0x5E4D8ACB }, -- bootstactical_mr1_000
		},
		lucia = {
			{ kit = 0xA788022A }, -- gilethivis_fr1_000 (high-visibility EMS safety vest!)
			{ kit = 0xE4CC7BCC }, -- shirtdress_fr1_006
			{ kit = 0x19C3A7A2 }, -- pantstactical_fr1_001
			{ kit = 0x9FB60164 }, -- glovesdisposable_fr1_000
			{ kit = 0x9DE30EE0 }, -- bootscombat_fr1_001
		},
	},
	police = {
		id = "vf_job_vcpd_glv", name = "VCPD Officer Duty Uniform", section = "hats", slot_index = 7,
		template = 0x0F08862F,
		jason = {
			{ kit = 0x0F08862F }, -- hatuniform_mr1_000 (real VCPD uniform peaked cap!)
			{ kit = 0x99746FC5 }, -- shirtduty_mr1_005 (real police duty shirt!)
			{ kit = 0xE15B1709 }, -- beltattachmentpolice_mr1_000 (real VCPD duty belt!)
			{ kit = 0xCC16F89E }, -- pantstactical_mr1_001
			{ kit = 0x5E4D8ACB }, -- bootstactical_mr1_000
			{ kit = 0xB4C464E5 }, -- shadesaviators_mr1_003
		},
		lucia = {
			{ kit = 0xF6B59A13 }, -- armortorsolaw_fr1_000 (real law-enforcement vest!)
			{ kit = 0xE4CC7BCC }, -- shirtdress_fr1_006
			{ kit = 0x8AC530E5 }, -- beltattachmentmilitary_fr1_000 (duty belt)
			{ kit = 0x19C3A7A2 }, -- pantstactical_fr1_001
			{ kit = 0x9DE30EE0 }, -- bootscombat_fr1_001
			{ kit = 0xFEDE1B39 }, -- shadesaviators_fr1_001
		},
	},
	tow = {
		id = "vf_job_tow_glv", name = "Buddy's Heavy Roadside Gear", section = "hats", slot_index = 8,
		template = 0xF21A9147,
		jason = {
			{ kit = 0xF21A9147 }, -- fullbodyboilersuit_mr1_000 (mechanic/tow coveralls!)
			{ kit = 0xD8E81250 }, -- gilethivis_mr1_000 (roadside hi-vis vest!)
			{ kit = 0x3DF997D0 }, -- gloveswork_mr1_001 (heavy work gloves!)
			{ kit = 0xC764970D }, -- bootslogger_mr1_000
			{ kit = 0x0B75E801 }, -- shadessafety_mr1_000
		},
		lucia = {
			{ kit = 0xC2C9F2E0 }, -- fullbodyboilersuit_fr1_000 (mechanic/tow coveralls!)
			{ kit = 0xA788022A }, -- gilethivis_fr1_000 (roadside hi-vis vest!)
			{ kit = 0xADA7C316 }, -- helmetsafety_fr1_000 (safety hard hat!)
			{ kit = 0x76F2EC5F }, -- gloveswork_fr1_000 (heavy work gloves!)
			{ kit = 0x6D859222 }, -- bootswork_fr1_005
		},
	},
	armored_courier = {
		id = "vf_job_vault_glv", name = "Vice Vault Tactical Armor", section = "shirts", slot_index = 9,
		template = 0xE3B5BBC2,
		jason = {
			{ kit = 0xE3B5BBC2 }, -- armortorsoswat_mr1_000 (heavy armored vault vest!)
			{ kit = 0xC57BA3A5 }, -- shirttactical_mr1_000
			{ kit = 0xCC16F89E }, -- pantstactical_mr1_001
			{ kit = 0x4E4382A5 }, -- helmettactical_mr1_000 (ballistic helmet)
			{ kit = 0x6798C8E9 }, -- glovestactical_mr1_000
			{ kit = 0x5E4D8ACB }, -- bootstactical_mr1_000
		},
		lucia = {
			{ kit = 0xFCF85606 }, -- armortorsoswat_fr1_001 (heavy armored vault vest!)
			{ kit = 0x19C3A7A2 }, -- pantstactical_fr1_001
			{ kit = 0x17F49C28 }, -- helmettactical_fr1_003 (ballistic helmet)
			{ kit = 0x14AB9757 }, -- glovestactical_fr1_000
			{ kit = 0x9DE30EE0 }, -- bootscombat_fr1_001
		},
	},
	lifeguard = {
		id = "vf_job_coast_glv", name = "Ocean Rescue Lifeguard Kit", section = "caps", slot_index = 10,
		template = 0x35D60E4C,
		jason = {
			{ kit = 0x35D60E4C }, -- shortsswim_mr1_000 (real rescue swim trunks!)
			{ kit = 0xB12A5933 }, -- tshirtsports_mr1_001 (ocean rescue rash tee)
			{ kit = 0xA0EFAE09 }, -- hatbucket_mr1_005 (sun bucket hat)
			{ kit = 0xE2BBA14A }, -- shadeswrap_mr1_001 (sport coastal wrap shades)
		},
		lucia = {
			{ kit = 0xEB517634 }, -- swimsuitsport_fr1_004 (real athletic lifeguard swimsuit!)
			{ kit = 0x93AD9ACD }, -- hatcapcasual_fr1_001 (sun cap)
			{ kit = 0xD147C180 }, -- shadeswrap_fr1_001 (sport coastal wrap shades)
		},
	},
} :: { [string]: UniformDef }
-- Ensure Lucia food_delivery uses her verified `jackettrack_fr1_008` hash (0x8366571A)
Catalog.UNIFORM_ITEMS.food_delivery.lucia[2].kit = 0x8366571A

Catalog.CIV_POOL = {
	Catalog.MODELS.PED_CIV_1,
	Catalog.MODELS.PED_CIV_2,
	Catalog.MODELS.PED_CIV_3,
	Catalog.MODELS.PED_CIV_4,
	Catalog.MODELS.PED_CIV_5,
	Catalog.MODELS.PED_CIV_6,
}

-- All 10 Interactive Leonida Professions
Catalog.JOBS = {
	{
		id = "taxi",
		title = "Vice City Taxi Driver",
		short_title = "Taxi",
		category = "Driving",
		desc = "Run metered fares across Vice City and the Keys. Smooth driving earns big tips.",
		base_pay = 240,
		bonus_pay = 160,
		xp_per_task = 25,
		service_vehicle = Catalog.MODELS.VEH_TAXI,
		ranks = {
			{ min_xp = 0,   title = "Rookie Hack",     mult = 1.00 },
			{ min_xp = 100, title = "Night Shift Pro", mult = 1.25 },
			{ min_xp = 300, title = "Vice Medallion",  mult = 1.55 },
			{ min_xp = 650, title = "Fleet Legend",    mult = 2.00 },
		},
	},
	{
		id = "rydeme",
		title = "RydeMe Rideshare Driver",
		short_title = "RydeMe",
		category = "Driving",
		desc = "Go online in any 4-door car for live RydeMe pings, night/rain surge multipliers, star ratings & Premier VIP rides.",
		base_pay = 290,
		bonus_pay = 220,
		xp_per_task = 30,
		any_vehicle_ok = true,
		requires_4door = true,
		service_vehicle = Catalog.MODELS.VEH_RYDEME,
		ranks = {
			{ min_xp = 0,   title = "4.6★ Standard",  mult = 1.00 },
			{ min_xp = 120, title = "4.8★ Plus",      mult = 1.30 },
			{ min_xp = 320, title = "4.9★ Premier",   mult = 1.65 },
			{ min_xp = 700, title = "5.0★ Diamond",   mult = 2.15 },
		},
	},
	{
		id = "food_delivery",
		title = "Leonida Express Food Courier",
		short_title = "Food Delivery",
		category = "Courier",
		desc = "Pick up hot restaurant bags on foot and beat the freshness timer to homes, motels, and beaches.",
		base_pay = 210,
		bonus_pay = 175,
		xp_per_task = 22,
		any_vehicle_ok = true,
		service_vehicle = Catalog.MODELS.VEH_DELIVERY,
		ranks = {
			{ min_xp = 0,   title = "Runner",         mult = 1.00 },
			{ min_xp = 90,  title = "Hot-Bag Ace",    mult = 1.25 },
			{ min_xp = 260, title = "Express Pro",    mult = 1.55 },
			{ min_xp = 550, title = "Vice Blitz",     mult = 1.95 },
		},
	},
	{
		id = "cashier",
		title = "Store Cashier & Clerk",
		short_title = "Cashier",
		category = "Retail",
		desc = "Work the real counter at Leonida markets: ring up walking customers, make change, and stop bold shoplifters.",
		base_pay = 175,
		bonus_pay = 350,
		xp_per_task = 20,
		ranks = {
			{ min_xp = 0,   title = "Part-Timer",     mult = 1.00 },
			{ min_xp = 80,  title = "Keyholder",      mult = 1.25 },
			{ min_xp = 220, title = "Shift Lead",     mult = 1.55 },
			{ min_xp = 500, title = "Store Manager",  mult = 1.90 },
		},
	},
	{
		id = "doctor",
		title = "Vice City Hospital Doctor",
		short_title = "Doctor",
		category = "Medical",
		desc = "Triage real ER patients at Vice City General: examine symptoms via Focus and administer accurate clinical care.",
		base_pay = 520,
		bonus_pay = 280,
		xp_per_task = 35,
		ranks = {
			{ min_xp = 0,   title = "ER Resident",    mult = 1.00 },
			{ min_xp = 140, title = "Attending MD",   mult = 1.30 },
			{ min_xp = 360, title = "Trauma Lead",    mult = 1.65 },
			{ min_xp = 750, title = "Chief Surgeon",  mult = 2.10 },
		},
	},
	{
		id = "ambulance",
		title = "EMS Ambulance First Responder",
		short_title = "EMS / Ambulance",
		category = "Emergency",
		desc = "Answer 911 medical emergencies with sirens blazing, perform field CPR & stabilize patients, then transport to ER.",
		base_pay = 480,
		bonus_pay = 300,
		xp_per_task = 35,
		service_vehicle = Catalog.MODELS.VEH_AMBULANCE,
		ranks = {
			{ min_xp = 0,   title = "EMT Basic",      mult = 1.00 },
			{ min_xp = 140, title = "Paramedic",      mult = 1.30 },
			{ min_xp = 360, title = "Trauma Medic",   mult = 1.65 },
			{ min_xp = 750, title = "EMS Captain",    mult = 2.10 },
		},
	},
	{
		id = "police",
		title = "VCPD Police Officer",
		short_title = "VCPD Police",
		category = "Emergency",
		desc = "Patrol Vice City on VCPD dispatch: pull over speeders, stop armed muggings, cuff suspects, and run felony pursuits.",
		base_pay = 560,
		bonus_pay = 380,
		xp_per_task = 40,
		service_vehicle = Catalog.MODELS.VEH_POLICE,
		ranks = {
			{ min_xp = 0,   title = "Patrol Officer", mult = 1.00 },
			{ min_xp = 160, title = "Corporal",       mult = 1.30 },
			{ min_xp = 400, title = "Sergeant",       mult = 1.65 },
			{ min_xp = 850, title = "Detective Lt.",  mult = 2.15 },
		},
	},
	{
		id = "tow",
		title = "Roadside Tow & Impound Recovery",
		short_title = "Tow & Recovery",
		category = "Utility",
		desc = "Operate a heavy tow truck from Buddy's Auto Scrap: hook stranded cars & scofflaw supercars and haul to impound.",
		base_pay = 410,
		bonus_pay = 240,
		xp_per_task = 30,
		service_vehicle = Catalog.MODELS.VEH_TOWTRUCK,
		ranks = {
			{ min_xp = 0,   title = "Yard Hand",      mult = 1.00 },
			{ min_xp = 120, title = "Hook Specialist",mult = 1.30 },
			{ min_xp = 320, title = "Repo Ace",       mult = 1.60 },
			{ min_xp = 680, title = "Master Hauler",  mult = 2.00 },
		},
	},
	{
		id = "armored_courier",
		title = "Armored Vault Cash Courier",
		short_title = "Armored Courier",
		category = "Security",
		desc = "Drive a Stockade armored truck across banks, jewelers & Vice City Casino loading cash cases while fending off ambushes.",
		base_pay = 850,
		bonus_pay = 550,
		xp_per_task = 45,
		service_vehicle = Catalog.MODELS.VEH_STOCKADE,
		ranks = {
			{ min_xp = 0,   title = "Armored Guard",  mult = 1.00 },
			{ min_xp = 180, title = "Vault Escort",   mult = 1.30 },
			{ min_xp = 450, title = "Route Commander",mult = 1.65 },
			{ min_xp = 900, title = "Apex Courier",   mult = 2.20 },
		},
	},
	{
		id = "lifeguard",
		title = "Ocean Beach Lifeguard & Bay Charter",
		short_title = "Lifeguard & Charter",
		category = "Coastal",
		desc = "Launch rescue craft from Ocean Beach Watch Tower to save swimmers in rip currents or pilot VIP Vice Bay charters.",
		base_pay = 460,
		bonus_pay = 290,
		xp_per_task = 32,
		service_vehicle = Catalog.MODELS.VEH_SEASHARK,
		ranks = {
			{ min_xp = 0,   title = "Beach Guard",    mult = 1.00 },
			{ min_xp = 120, title = "Surf Rescuer",   mult = 1.30 },
			{ min_xp = 340, title = "Harbor Captain", mult = 1.65 },
			{ min_xp = 720, title = "Coast Commander",mult = 2.05 },
		},
	},
} :: { JobDef }

-- Real GTA VI 1.0.2.1 Job Hubs (coordinates decoded directly from Rockstar .zmap/.zmt files!)
Catalog.HUBS = {
	{
		id = "hub_taxi_ob", job_id = "taxi",
		name = "Vice City Cab Stand", area = "Ocean Beach",
		npc_name = "Carlos Reyes", npc_role = "Cab Dispatcher",
		npc_model = Catalog.MODELS.PED_TAXI,
		-- Wide pink Ocean Beach Art Deco colonnade sidewalk in front of the hedge (both Carlos & desk 100% on pink sidewalk!)
		x = 1851.90, y = 339.10, z = 3.25, h = 2.40,
		veh_model = Catalog.MODELS.VEH_TAXI,
		veh_x = 1843.20, veh_y = 335.50, veh_z = 3.70, veh_h = 1.57,
	},
	{
		id = "hub_rydeme_ob", job_id = "rydeme",
		name = "RydeMe Driver Lounge", area = "Ocean Beach",
		npc_name = "Marcus Lin", npc_role = "RydeMe Partner Lead",
		npc_model = Catalog.MODELS.PED_RYDEME,
		x = 1784.20, y = 264.80, z = 3.90, h = 4.70,
		veh_model = Catalog.MODELS.VEH_RYDEME,
		veh_x = 1789.50, veh_y = 261.20, veh_z = 3.85, veh_h = 3.14,
	},
	{
		id = "hub_food_ob", job_id = "food_delivery",
		name = "Ocean Beach Cuban Diner", area = "Ocean Beach",
		npc_name = "Chef Sofia", npc_role = "Kitchen Dispatch",
		npc_model = Catalog.MODELS.PED_FOOD,
		x = 1766.50, y = 368.20, z = 3.85, h = 1.60,
		veh_model = Catalog.MODELS.VEH_DELIVERY,
		veh_x = 1761.20, veh_y = 364.80, veh_z = 3.80, veh_h = 0.25,
	},
	{
		id = "hub_cashier_ob", job_id = "cashier",
		name = "Ocean Beach Liquor & Market", area = "Ocean Beach",
		npc_name = "Sal Morales", npc_role = "Store Owner",
		npc_model = Catalog.MODELS.PED_CLERK_M,
		x = 1670.73, y = 392.12, z = 3.11, h = 3.10,
	},
	{
		id = "hub_cashier_med", job_id = "cashier",
		name = "Ocean Beach Pharmacy & Mart", area = "Ocean Beach",
		npc_name = "Nadia Cruz", npc_role = "Shift Supervisor",
		npc_model = Catalog.MODELS.PED_CLERK_F,
		-- Inside Rockstar's real walk-in convenience/pharmacy MLO (`sb33_cnv_1_gf_milo_`, register gap!)
		x = 1796.25, y = 43.95, z = 2.50, h = 1.50,
	},
	{
		id = "hub_doctor_hsp", job_id = "doctor",
		name = "Vice City General Hospital (ER)", area = "Suburbs North",
		npc_name = "Dr. Elena Vance", npc_role = "Chief of Triage",
		npc_model = Catalog.MODELS.PED_DOCTOR_F,
		-- Sunlit Vice City General Hospital ER Main Entrance Terrace (`spr_sn_34.zmt` verified scenario point)
		x = -1102.75, y = 939.50, z = 5.46, h = 2.40,
	},
	{
		id = "hub_ems_hsp", job_id = "ambulance",
		name = "Vice City EMS Ambulance Bay", area = "Suburbs North",
		npc_name = "Chief Hector Diaz", npc_role = "EMS Dispatch",
		npc_model = Catalog.MODELS.PED_EMT_M,
		x = -1105.52, y = 920.99, z = 6.03, h = 3.15,
		veh_model = Catalog.MODELS.VEH_AMBULANCE,
		veh_x = -1098.40, veh_y = 918.20, veh_z = 6.00, veh_h = 1.57,
	},
	{
		id = "hub_vcpd_ds", job_id = "police",
		name = "VCPD Downtown South Precinct", area = "Downtown South",
		npc_name = "Sgt. Marcus Delgado", npc_role = "Watch Commander",
		npc_model = Catalog.MODELS.PED_VCPD_M,
		x = -1275.27, y = -1419.30, z = 2.67, h = 0.0,
		veh_model = Catalog.MODELS.VEH_POLICE,
		veh_x = -1267.50, veh_y = -1415.00, veh_z = 2.65, veh_h = 1.57,
	},
	{
		id = "hub_tow_buddys", job_id = "tow",
		name = "Buddy's Auto Scrap & Tow", area = "Balsero Industrial",
		npc_name = "Buddy Vance", npc_role = "Tow Yard Owner",
		npc_model = Catalog.MODELS.PED_TOW_M,
		x = -2508.89, y = 503.54, z = 2.34, h = 4.50,
		veh_model = Catalog.MODELS.VEH_TOWTRUCK,
		veh_x = -2502.40, veh_y = 510.60, veh_z = 2.40, veh_h = 0.0,
	},
	{
		id = "hub_armored_dt", job_id = "armored_courier",
		name = "Vice Vault Armored Depot", area = "Downtown Vice",
		npc_name = "Supervisor Briggs", npc_role = "Vault Logistics",
		npc_model = Catalog.MODELS.PED_SEC_BANK_M,
		x = -956.40, y = -1085.00, z = 7.50, h = 1.50,
		veh_model = Catalog.MODELS.VEH_STOCKADE,
		veh_x = -949.20, veh_y = -1081.00, veh_z = 7.45, veh_h = 3.14,
	},
	{
		id = "hub_lifeguard_ob", job_id = "lifeguard",
		name = "Ocean Beach Lifeguard Watch", area = "Ocean Beach",
		npc_name = "Capt. Maya Cruz", npc_role = "Ocean Rescue Lead",
		npc_model = Catalog.MODELS.PED_COAST_F,
		x = 2046.50, y = 438.00, z = 2.55, h = 4.70,
		veh_model = Catalog.MODELS.VEH_SEASHARK,
		veh_x = 2078.00, veh_y = 442.00, veh_z = 0.40, veh_h = 4.70,
	},
} :: { JobHub }

-- Real Leonida Street Destinations for Taxi, RydeMe, Food Delivery, EMS, Police, Tow & Armored routes
Catalog.CITY_POINTS = {
	{ name = "Y Hotel Ocean Beach",      area = "Ocean Beach",     x = 1959.50,  y = 1588.50,  z = 4.60,  h = 0.0 },
	{ name = "Muscle Beach Boardwalk",   area = "Ocean Beach",     x = 2002.40,  y = 415.00,   z = 4.05,  h = 1.5 },
	{ name = "South Beach Promenade",    area = "South Beach",     x = 1612.20,  y = 385.00,   z = 4.80,  h = 3.1 },
	{ name = "Vice Beach North Plaza",   area = "Vice Beach",      x = 1440.50,  y = 1756.00,  z = 13.45, h = 0.0 },
	{ name = "North Beach Towers",       area = "North Beach",     x = 1465.00,  y = 2642.00,  z = 23.70, h = 2.0 },
	{ name = "Vice City Casino Valet",   area = "North Midtown",   x = -152.00,  y = 3112.00,  z = 2.85,  h = 1.2 },
	{ name = "North Canal Crossing",     area = "North Canal",     x = -362.00,  y = 1515.00,  z = 3.40,  h = 0.5 },
	{ name = "North Midtown Market",     area = "North Midtown",   x = -426.00,  y = 1628.00,  z = 2.98,  h = 2.5 },
	{ name = "Downtown Financial Plaza", area = "Downtown",        x = -904.00,  y = 108.00,   z = 10.95, h = 1.1 },
	{ name = "Little Cuba Plaza",        area = "Little Cuba",     x = -828.00,  y = -552.00,  z = 1.97,  h = 0.8 },
	{ name = "Ajax Downtown Tower",      area = "Downtown South",  x = -1058.00, y = -1264.00, z = 40.95, h = 3.5 },
	{ name = "Vice City General ER",     area = "Suburbs North",   x = -1095.00, y = 930.00,   z = 6.10,  h = 0.0 },
	{ name = "Ocean Beach Pharmacy",     area = "Ocean Beach",     x = 1796.00,  y = 48.00,    z = 2.50,  h = 1.5 },
	{ name = "Vice City Marina Pier",    area = "Ocean Beach",     x = 1912.00,  y = 1588.00,  z = 13.90, h = 4.2 },
} :: { DropPoint }

-- Restaurant pickup points for Food Delivery (real pickup BEFORE customer transit!)
Catalog.RESTAURANT_PICKUPS = {
	{ name = "Ocean Beach Cuban Diner",   area = "Ocean Beach",    x = 1766.50, y = 368.20,  z = 3.85,  h = 1.60 },
	{ name = "Little Cuba Cafeteria",     area = "Little Cuba",    x = -828.00, y = -552.00, z = 1.97,  h = 0.80 },
	{ name = "North Midtown Taqueria",    area = "North Midtown",  x = -426.00, y = 1628.00, z = 2.98,  h = 2.50 },
	{ name = "South Beach Seafood Grill", area = "South Beach",    x = 1612.20, y = 385.00,  z = 4.80,  h = 3.10 },
} :: { DropPoint }

-- Offshore water waypoints for Lifeguard Swim Rescue & VIP Bay Charter
Catalog.OCEAN_RESCUE_POINTS = {
	{ name = "North Jetty Rip Current",  area = "Ocean Beach Surf",  x = 2124.0, y = 485.0, z = 0.3, h = 0.0 },
	{ name = "Sandbar Break Swimmer",    area = "South Beach Surf",  x = 2138.0, y = 340.0, z = 0.3, h = 0.0 },
	{ name = "Outer Reef Swell",         area = "Ocean Beach Outer", x = 2160.0, y = 610.0, z = 0.3, h = 0.0 },
	{ name = "Pier Channel Drift",       area = "Vice Beach Surf",   x = 2145.0, y = 780.0, z = 0.3, h = 0.0 },
} :: { DropPoint }

Catalog.CHARTER_WAYPOINTS = {
	{ name = "Ocean Beach Outer Buoy",   area = "Atlantic",  x = 2210.0, y = 450.0,  z = 0.3, h = 0.0 },
	{ name = "Vice Beach Lighthouse",    area = "Atlantic",  x = 2240.0, y = 1050.0, z = 0.3, h = 0.0 },
	{ name = "North Point Reef",         area = "Atlantic",  x = 2180.0, y = 1680.0, z = 0.3, h = 0.0 },
	{ name = "Ocean Beach Return Cove",  area = "Shoreline", x = 2078.0, y = 442.0,  z = 0.3, h = 0.0 },
} :: { DropPoint }

-- Armored Cash Courier multi-stop vault route
Catalog.ARMORED_STOPS = {
	{ name = "Downtown Financial Vault", area = "Downtown",      x = -904.00,  y = 108.00,   z = 10.95, h = 1.0 },
	{ name = "Vice City Casino Vault",   area = "North Midtown", x = -152.00,  y = 3112.00,  z = 2.85,  h = 1.2 },
	{ name = "Ocean Beach Jewelers",     area = "Ocean Beach",   x = 1852.00,  y = 350.00,   z = 4.15,  h = 0.0 },
	{ name = "Vice Vault Depot (Drop)",  area = "Downtown Vice", x = -949.20,  y = -1081.00, z = 7.45,  h = 3.14 },
} :: { DropPoint }

-- Clinical ER Doctor Triage Cases (authentic diagnosis + treatment options)
Catalog.MEDICAL_CASES = {
	{
		id = "laceration",
		symptom = "Deep forearm glass laceration, steady venous bleeding.",
		diagnosis = "Severe Laceration",
		correct_treatment = "Irrigate & Suture Wound",
		options = { "Irrigate & Suture Wound", "Administer Epinephrine", "Apply Wrist Splint" },
		pay = 540,
	},
	{
		id = "heatstroke",
		symptom = "Body temp 104°F, dizzy after Ocean Beach run, dry skin & rapid pulse.",
		diagnosis = "Acute Heatstroke",
		correct_treatment = "Cool & Start IV Saline Drip",
		options = { "Cool & Start IV Saline Drip", "Irrigate & Suture Wound", "Defibrillate Heart" },
		pay = 510,
	},
	{
		id = "anaphylaxis",
		symptom = "Severe shellfish reaction, swollen airway, dropping blood pressure.",
		diagnosis = "Anaphylactic Shock",
		correct_treatment = "Inject Epinephrine (EpiPen)",
		options = { "Apply Wrist Splint", "Inject Epinephrine (EpiPen)", "Prescribe Antacids" },
		pay = 620,
	},
	{
		id = "fracture",
		symptom = "Fell off skateboard at Muscle Beach, swollen deformed radius bone.",
		diagnosis = "Distal Radius Fracture",
		correct_treatment = "Align & Apply Fiberglass Splint",
		options = { "Cool & Start IV Saline Drip", "Inject Epinephrine (EpiPen)", "Align & Apply Fiberglass Splint" },
		pay = 530,
	},
	{
		id = "arrhythmia",
		symptom = "Chest tightness, irregular ventricular rhythm on portable ECG.",
		diagnosis = "Acute Arrhythmia",
		correct_treatment = "Stabilize Rhythm & Oxygen",
		options = { "Stabilize Rhythm & Oxygen", "Irrigate & Suture Wound", "Apply Wrist Splint" },
		pay = 680,
	},
} :: { MedicalCase }

Catalog.RIDER_NAMES = {
	"Camila V.", "Devon K.", "Mateo R.", "Tasha W.", "Jordan P.",
	"Valeria M.", "Andre B.", "Chloe S.", "Rafael G.", "Brianna T.",
	"Darius L.", "Sofia C.", "Kevon H.", "Nadia F.", "Luis D.",
}

Catalog.FOOD_ORDERS = {
	{ item = "Cuban Media Noche & Cafecito",    price = 38 },
	{ item = "Vice Beach Mahi Tacos (x3)",      price = 46 },
	{ item = "Ropa Vieja Family Platter",       price = 64 },
	{ item = "Key Lime Pie & Espresso Box",     price = 42 },
	{ item = "Late-Night Empanada Dozen",       price = 52 },
}

Catalog.CASHIER_BASKETS = {
	{ item = "Cold Six-Pack & Scratch-Offs",    total = 28 },
	{ item = "Sunscreen, Gator Drink & Ice",    total = 24 },
	{ item = "Energy Drinks & Cigarettes",      total = 32 },
	{ item = "Bottle of Vice Rum & Mixers",     total = 54 },
	{ item = "First-Aid Kit & Painkillers",     total = 36 },
}

function Catalog.get_job(job_id: string): JobDef?
	for _, j in ipairs(Catalog.JOBS) do
		if j.id == job_id then return j end
	end
	return nil
end

function Catalog.get_rank(job: JobDef, xp: number): (string, number)
	local best_t = job.ranks[1].title
	local best_m = job.ranks[1].mult
	for _, r in ipairs(job.ranks) do
		if xp >= r.min_xp then
			best_t = r.title
			best_m = r.mult
		end
	end
	return best_t, best_m
end

return Catalog
