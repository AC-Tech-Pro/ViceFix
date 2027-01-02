--!strict
-- Leonida Interactive Pets, Companions & Physical Residence Enclosures v4.0 (`scripts/leonida_pets.luau`)
--
-- v4.0 Native Rockstar Visual, Focus & Physical World Overhaul:
--   * Authentic GTA VI Focus-On-NPC (`LT` / `L2` / `Right-Click`) on ALL 3 Pet Shop / Sanctuary handlers,
--     on your Active Companion Pet (`PET & PRAISE`, `FEED TREAT`, `MODE`, `COMPANION MENU`), AND on
--     Resting Home Pets lounging in your residence yard/enclosure (`BRING WITH ME`, `PET`, `FEED`)!
--   * 100% Native GTA VI Settings Purple Schema (`G.gta_purple_backdrop` + palms + native blur, slanted tabs,
--     hairline rows with sweeping white-to-transparent highlight, open editorial right column with fading pink rule,
--     live Hunger & Bond bars, top-right BuckMe/Cash balance & bottom-right outlined Rockstar button hints!)
--   * Physical Big-Animal Yard Enclosures: streams authentic verified GTA VI 1.0.2.1 animal cages, chainlink/timber
--     paddock fencing & water/feed bowls into your residence yard when within 85m, plus resting home pets!

local UI = require("ui_kit")
local World = require("world_helpers")
local NpcDirector = require("npc_director")
local Catalog = require("leonida_catalog")
local Icons = require("leonida_icons")
local Talk = require("leonida_npc_talk")
local Dialogue = require("leonida_dialogue")
local Focus = require("leonida_npc_focus")
local Cinematics = require("leonida_cinematics")
local G = require("leonida_ui")
local Cleanup = require("leonida_cleanup")
local Protagonist = require("leonida_protagonist")

local ok_gui, GameUI = pcall(function()
	return require("game_ui")
end)
-- Read-only highlight index observer for live-scroll 3D pet showcase swaps (never calls ListMenu.open!)
local ok_lm, ListMenu = pcall(function()
	return require("list_menu_helpers")
end)

local WALLET = 0x96F2DE61
local BUCKME = 0x545AA73A
local NO_ENTITY = string.rep("\0", 16)
local PET_REL_HASH = vise.joaat("LEONIDA_COMPANION_PET")
local PAT_DICT_JASON = vise.joaat("gameplay@gestures@animal_interaction@jason@standing@patting@1h")
local PAT_DICT_LUCIA = vise.joaat("gameplay@gestures@animal_interaction@lucia@standing@patting@1h")
local PAT_CLIP_PLAYER = vise.joaat("pat_a")
local PAT_CLIP_ANIMAL = vise.joaat("pat_a_animal")
local FETCH_PROP = "0x8447BFD3E0C82445" -- vise-validate: model-hash (prop_am_bowl_01a / fetchable yard prop)

-- Verified private-lawn `YARD_ANCHOR` coords for ALL 15 `has_yard` residences (inward on private house grounds, NEVER street curb!)
local YARD_ANCHOR: { [string]: { x: number, y: number, z: number } } = {
	["41b30a9c"] = { x = -927.5,  y = 4020.5,  z = 29.00 }, -- Waning Sands Trailer private desert yard
	["d12694f8"] = { x = -2671.5, y = -3234.0, z = 6.50  }, -- Hamlet Cottage rear garden
	["28f9b969"] = { x = -1870.0, y = -2073.5, z = 4.90  }, -- Southside House private back lot
	["fdbe4eb2"] = { x = -776.5,  y = 1482.5,  z = 3.70  }, -- 9th Ave House enclosed backyard
	["0ce641d5"] = { x = -1352.5, y = -732.0,  z = 3.60  }, -- Salton House side lawn
	["7260b9a4"] = { x = -1950.5, y = 7045.0,  z = 44.20 }, -- Lake Tallaloko Cabin pine clearing
	["73d16432"] = { x = -1448.5, y = 2991.0,  z = 15.10 }, -- Belville House rear lawn
	["bf423ee1"] = { x = -2578.5, y = 4252.0,  z = 23.00 }, -- Kelly County House ranch paddock
	["3bd46e8b"] = { x = -4585.5, y = -2934.0, z = 2.60  }, -- Watson Lake House lakefront grounds
	["ffb7abc1"] = { x = -2355.5, y = -5518.0, z = 3.00  }, -- Key Lento Stilt House shoreline yard
	["a3291a6f"] = { x = -8.5,    y = 3512.5,  z = 3.60  }, -- Lake Bonner House lakeside garden
	["b577b050"] = { x = 532.0,   y = 2296.5,  z = 3.90  }, -- Leaf Links Mansion palm grounds
	["7dbeff7e"] = { x = -6654.0, y = -256.5,  z = 5.40  }, -- Capri Mansion coastal terrace lawn
	["7778f46e"] = { x = 474.5,   y = 1205.5,  z = 2.80  }, -- Vespucci Mansion bayfront grounds
	["d320f240"] = { x = 608.0,   y = 408.0,   z = 4.56  }, -- Star Island Mansion private inner lawn
}

local PET_PATROL: { Talk.PatrolOffset } = {
	{ fwd = 1.6, right = 1.2, dh = 0.4, scen = Talk.SCENARIOS.CLIPBOARD },
	{ fwd = 1.2, right = -1.3, dh = -0.5, scen = Talk.SCENARIOS.TABLET },
}

export type PetSpec = {
	id: string,
	name: string,
	species: string,
	tier: string,           -- "domestic" | "exotic"
	size: string,           -- "small" | "medium" | "big"
	enclosure_req: string?, -- nil | "predator" | "lagoon" | "stable"
	food_kind: string,      -- "kibble" | "meat"
	can_fight: boolean,
	price: number,
	model: string,
	hp: number,
	desc: string,
}

export type EnclosureDef = {
	id: string,
	name: string,
	price: number,
	desc: string,
	props: { { model: string, dx: number, dy: number, h: number } },
}

-- Verified GTA VI 1.0.2.1 yard habitat props (extra_catalog_data.hpp)
local ENCLOSURES: { EnclosureDef } = {
	{
		id = "predator",
		name = "Reinforced Predator Compound",
		price = 45000,
		desc = "Heavy steel-mesh habitat & shaded den required to house Panthers, Tigers & Bears in your yard.",
		props = {
			{ model = "0x711B5C25E7ADD7D4", dx = 6.5, dy = 4.0, h = 0.0 },   -- vise-validate: model-hash (prop_am_cage_animal_l_01a)
			{ model = "0x43E6E75B5889CBB2", dx = 10.2, dy = 4.0, h = 1.57 }, -- vise-validate: model-hash (prop_am_cage_animal_l_02a)
			{ model = "0xBB8A2199E33B828A", dx = 8.4, dy = 1.2, h = 0.0 },   -- vise-validate: model-hash (prop_am_gate_fencechainlink_07a)
			{ model = "0x8447BFD3E0C82445", dx = 8.0, dy = 3.2, h = 0.0 },   -- vise-validate: model-hash (prop_am_bowl_01a)
		},
	},
	{
		id = "lagoon",
		name = "Waterfront Gator Lagoon",
		price = 35000,
		desc = "Basking deck, marsh pool & security perimeter required to house American Alligators at home.",
		props = {
			{ model = "0x8A2786EB86739876", dx = -6.5, dy = 5.0, h = 0.0 },  -- vise-validate: model-hash (prop_am_cage_animal_02a)
			{ model = "0xBB8A2199E33B828A", dx = -4.2, dy = 2.6, h = 0.78 }, -- vise-validate: model-hash (prop_am_gate_fencechainlink_07a)
			{ model = "0xA4BBF320EE64034D", dx = -8.2, dy = 4.2, h = 1.57 }, -- vise-validate: model-hash (prop_am_beach_storage_01a)
			{ model = "0x8447BFD3E0C82445", dx = -6.0, dy = 3.5, h = 0.0 },  -- vise-validate: model-hash (prop_am_bowl_01a)
		},
	},
	{
		id = "stable",
		name = "Timber Stable & Paddock",
		price = 28000,
		desc = "Covered wooden stall, feed trough & fenced paddock required for Quarter Horses & Wild Boars.",
		props = {
			{ model = "0xDDD878158ED70A57", dx = 4.5, dy = -6.5, h = 0.0 },  -- vise-validate: model-hash (prop_am_gate_fencewood_04a)
			{ model = "0x65736E5028B1989F", dx = 8.2, dy = -6.5, h = 1.57 }, -- vise-validate: model-hash (prop_am_gate_fencewood_res_01a)
			{ model = "0xA4BBF320EE64034D", dx = 6.2, dy = -8.4, h = 0.0 },  -- vise-validate: model-hash (prop_am_beach_storage_01a)
			{ model = "0x8447BFD3E0C82445", dx = 6.4, dy = -5.8, h = 0.0 },  -- vise-validate: model-hash (prop_am_bowl_01a)
		},
	},
}

local ENC_BY_ID: { [string]: EnclosureDef } = {}
for _, e in ipairs(ENCLOSURES) do ENC_BY_ID[e.id] = e end

local PET_CATALOG: { PetSpec } = {
	{
		id = "shepherd", name = "German Shepherd", species = "K9 Guard Dog", tier = "domestic", size = "medium",
		food_kind = "kibble", can_fight = true, price = 2400, model = "0x1CFE14F55D98CE23", hp = 320, -- vise-validate: model-hash
		desc = "Fearless, intelligent protection dog that stays glued to your flank and neutralizes threats.",
	},
	{
		id = "rottweiler", name = "Rottweiler", species = "Heavy Guard Dog", tier = "domestic", size = "medium",
		food_kind = "kibble", can_fight = true, price = 2800, model = "0x3CD15BC7AE86F886", hp = 360, -- vise-validate: model-hash
		desc = "Muscular powerhouse bred for unwavering loyalty and devastating close-quarters defense.",
	},
	{
		id = "doberman", name = "Doberman Pinscher", species = "Guard Dog", tier = "domestic", size = "medium",
		food_kind = "kibble", can_fight = true, price = 2600, model = "0x72FA12A8666EFEF6", hp = 300, -- vise-validate: model-hash
		desc = "Sleek Vice City estate protector with lightning sprint speed and keen threat awareness.",
	},
	{
		id = "malinois", name = "Belgian Malinois", species = "Tactical K9", tier = "domestic", size = "medium",
		food_kind = "kibble", can_fight = true, price = 3200, model = "0x9358E3A84ADD3C63", hp = 340, -- vise-validate: model-hash
		desc = "Elite working K9 built for relentless pursuit, protection and high-stamina missions.",
	},
	{
		id = "pitbull", name = "American Pit Bull", species = "Fighter Dog", tier = "domestic", size = "medium",
		food_kind = "kibble", can_fight = true, price = 1800, model = "0x93E7B25792C942F7", hp = 330, -- vise-validate: model-hash
		desc = "Courageous, affectionate street companion with iron jaws when defending its owner.",
	},
	{
		id = "labrador", name = "Labrador Retriever", species = "Family Dog", tier = "domestic", size = "medium",
		food_kind = "kibble", can_fight = true, price = 1400, model = "0x90672F82474E460F", hp = 260, -- vise-validate: model-hash
		desc = "Loyal coastal retriever eager for beach runs, boat rides and guarding your safehouse.",
	},
	{
		id = "frenchbulldog", name = "French Bulldog", species = "Apartment Dog", tier = "domestic", size = "small",
		food_kind = "kibble", can_fight = false, price = 2200, model = "0xC968E5447A26CB76", hp = 200, -- vise-validate: model-hash
		desc = "Compact Vice Beach favorite that thrives in apartments, condos and penthouse suites.",
	},
	{
		id = "dachshund", name = "Dachshund", species = "Small Hound", tier = "domestic", size = "small",
		food_kind = "kibble", can_fight = false, price = 1200, model = "0x5FA031C389DF74AD", hp = 180, -- vise-validate: model-hash
		desc = "Spirited, low-slung sausage hound with boundless personality for any residence.",
	},
	{
		id = "cat_shorthair", name = "American Shorthair", species = "House Cat", tier = "domestic", size = "small",
		food_kind = "kibble", can_fight = false, price = 650, model = "0xE69175F200B551C1", hp = 160, -- vise-validate: model-hash
		desc = "Independent, affectionate feline companion suited to every apartment and mansion.",
	},
	{
		id = "macaw", name = "Scarlet Macaw", species = "Tropical Parrot", tier = "domestic", size = "small",
		food_kind = "kibble", can_fight = false, price = 3500, model = "0xEFF1C667AF06119D", hp = 150, -- vise-validate: model-hash
		desc = "Vibrant Vice City tropical macaw that brings color and life to your home.",
	},
	{
		id = "raccoon", name = "Northern Raccoon", species = "Tame Critter", tier = "domestic", size = "small",
		food_kind = "kibble", can_fight = false, price = 1600, model = "0xFB70E5F41A8EB361", hp = 180, -- vise-validate: model-hash
		desc = "Clever hand-raised Leonida bandit that follows at your heels looking for snacks.",
	},
	{
		id = "otter", name = "River Otter", species = "Water Companion", tier = "domestic", size = "small",
		food_kind = "kibble", can_fight = false, price = 2900, model = "0xCE236E48E657B076", hp = 190, -- vise-validate: model-hash
		desc = "Playful, intelligent river otter at home along Keys docks or waterfront estates.",
	},
	{
		id = "florida_panther", name = "Florida Panther", species = "Apex Big Cat", tier = "exotic", size = "big",
		enclosure_req = "predator", food_kind = "meat", can_fight = true, price = 28000, model = "0x26417F50D0746FE7", hp = 520, -- vise-validate: model-hash
		desc = "Rare native Leonida apex predator. Silent stalker with lethal pounce — requires Predator Compound.",
	},
	{
		id = "black_panther", name = "Shadow Black Panther", species = "Rare Big Cat", tier = "exotic", size = "big",
		enclosure_req = "predator", food_kind = "meat", can_fight = true, price = 42000, model = "0xC6E7E49266B1EE9F", hp = 580, -- vise-validate: model-hash
		desc = "Jet-black melanistic big cat bred for estate security — requires Predator Compound.",
	},
	{
		id = "bengal_tiger", name = "Bengal Tiger", species = "Kingpin Predator", tier = "exotic", size = "big",
		enclosure_req = "predator", food_kind = "meat", can_fight = true, price = 68000, model = "0xE7F7F58DC54686D9", hp = 720, -- vise-validate: model-hash
		desc = "Vice City kingpin's ultimate status symbol and terrifying bodyguard — requires Predator Compound.",
	},
	{
		id = "black_bear", name = "American Black Bear", species = "Heavy Bear", tier = "exotic", size = "big",
		enclosure_req = "predator", food_kind = "meat", can_fight = true, price = 36000, model = "0x77DC3510037DCE9B", hp = 760, -- vise-validate: model-hash
		desc = "Mount Kalaga heavyweight bruiser that absorbs punishment and bowls over attackers — requires Predator Compound.",
	},
	{
		id = "alligator", name = "American Alligator", species = "Swamp Apex", tier = "exotic", size = "big",
		enclosure_req = "lagoon", food_kind = "meat", can_fight = true, price = 22000, model = "0xD824844D21A18524", hp = 640, -- vise-validate: model-hash
		desc = "Armored Grassrivers ambush predator loyal only to its handler — requires Waterfront Gator Lagoon.",
	},
	{
		id = "horse", name = "Quarter Horse", species = "Ranch Stallion", tier = "exotic", size = "big",
		enclosure_req = "stable", food_kind = "kibble", can_fight = false, price = 18500, model = "0x3221ACA0CDC1F58D", hp = 480, -- vise-validate: model-hash (crm_horse_generic_m_00)
		desc = "Strong county ranch quarter horse ideal for rural estates — requires Stable & Paddock.",
	},
	{
		id = "wild_boar", name = "Leonida Wild Boar", species = "Tusker", tier = "exotic", size = "big",
		enclosure_req = "stable", food_kind = "kibble", can_fight = true, price = 11500, model = "0x63CD79FA8E9A2350", hp = 400, -- vise-validate: model-hash
		desc = "Aggressive tusked charger that rams hostile targets head-on — requires Stable & Paddock.",
	},
}

local PET_BY_ID: { [string]: PetSpec } = {}
for _, pt in ipairs(PET_CATALOG) do PET_BY_ID[pt.id] = pt end

-- Domestic dogs & cats that natively receive GTA VI's built-in "Pet" prompt on INPUT_CONTEXT_A!
-- Preserving native "Pet" and omitting custom "Pet & Praise" eliminates duplicate "Pet" 100%!
local NATIVE_PETTABLE_IDS: { [string]: boolean } = {
	shepherd = true,
	rottweiler = true,
	doberman = true,
	malinois = true,
	pitbull = true,
	labrador = true,
	frenchbulldog = true,
	dachshund = true,
	cat_shorthair = true,
}

type PetShopDef = {
	id: string,
	name: string,
	short: string,
	tier: string, -- "domestic" | "exotic"
	icon: string,
	npc_name: string,
	npc_scenario: number?,
	voice_pack: string,
	npc_model: string,
	greeting: string,
	x: number, y: number, z: number, h: number,
}

local PET_SHOPS: { PetShopDef } = {
	{
		id = "vice_pet_boutique",
		name = "VICE CITY PET CARE & ADOPTION",
		short = "Vice City Pets",
		tier = "domestic",
		icon = "pet_shop",
		npc_name = "Dr. Sofia",
		npc_scenario = 0x42F05C9B, -- stand_counter_shopkeeper
		voice_pack = "pet_vet",
		npc_model = "0x8EB4DCF5D5E5A2D4", -- vise-validate: model-hash (s_f_x_aa_medicalstaff_00)
		greeting = "Welcome to Vice City Pet Care! Every dog, cat and companion here is vaccinated, loyal and ready to follow you home.",
		-- Open oceanfront grassy park lawn beside Y Hotel sidewalk (off the asphalt lot, facing South toward walkway!)
		x = 1939.50, y = 1529.20, z = 3.85, h = 3.14,
	},
	{
		id = "pet_pep_vet",
		name = "PET PEP VETERINARY & ADOPTION",
		short = "Pet Pep Vet",
		tier = "domestic",
		icon = "pet_shop",
		npc_name = "Dr. Priya Nair",
		npc_scenario = 0x42F05C9B, -- stand_counter_shopkeeper
		voice_pack = "pet_vet",
		npc_model = "0x8EB4DCF5D5E5A2D4", -- vise-validate: model-hash (s_f_x_aa_medicalstaff_00)
		greeting = "Welcome to Pet Pep Veterinary in Capri! Ready to adopt a loyal companion or stock up on gourmet food?",
		x = -6874.27, y = -9.69, z = 6.94, h = 2.20,
	},
	{
		id = "key_lento_exotics",
		name = "KEY LENTO EXOTIC SANCTUARY",
		short = "Exotic Animals",
		tier = "exotic",
		icon = "pet_exotic",
		npc_name = "Gator Lou",
		npc_scenario = 0xD5BA327D, -- stand_clipboard_inventory
		voice_pack = "pet_exotic",
		npc_model = "0x27EFB0709DCD95BB", -- vise-validate: model-hash (s_m_x_aa_attractionstaffzookeeper_00)
		greeting = "Easy there... welcome to Key Lento Exotics. Panthers, tigers, bears and gators — just make sure your residence has a built enclosure first.",
		x = -2504.00, y = -5980.00, z = 3.85, h = 1.10,
	},
}

local PET_SHOP_KITS: { [string]: string } = {
	vice_pet_boutique = "pet_pavilion",
	pet_pep_vet       = "pet_pavilion",
	key_lento_exotics = "pit_booth",
}

-- Living ambient showcase animals resting beside each pet adoption pavilion!
local shop_pet_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })
local shop_ambient_started: { [string]: boolean } = {}
local shop_ambient_handles: { [string]: { string } } = {}
local shop_ambient_set: { [string]: boolean } = {}

local SHOP_AMBIENT_SPECS: { [string]: { { model: string, fwd: number, right: number, dh: number, scen: number } } } = {
	vice_pet_boutique = {
		{ model = "0x90672F82474E460F", fwd = 1.35, right = -2.25, dh =  0.20, scen = Talk.SCENARIOS.DOG_SIT },       -- vise-validate: model-hash (Labrador Retriever clear beside dog bed!)
		{ model = "0xC968E5447A26CB76", fwd = 1.65, right = -0.95, dh = -0.15, scen = Talk.SCENARIOS.DOG_SMALL_SIT }, -- vise-validate: model-hash (French Bulldog beside bowls!)
	},
	pet_pep_vet = {
		{ model = "0x90672F82474E460F", fwd = 1.35, right = -2.25, dh =  0.20, scen = Talk.SCENARIOS.DOG_SIT },       -- vise-validate: model-hash (Labrador Retriever)
		{ model = "0xE69175F200B551C1", fwd = 1.65, right = -0.95, dh = -0.15, scen = Talk.SCENARIOS.CAT_SIT },       -- vise-validate: model-hash (American Shorthair)
	},
	key_lento_exotics = {
		{ model = "0x26417F50D0746FE7", fwd = 1.25, right = -2.35, dh =  0.20, scen = Talk.SCENARIOS.PANTHER_SIT },   -- vise-validate: model-hash (Florida Panther)
		{ model = "0x1CFE14F55D98CE23", fwd = 1.50, right =  1.65, dh = -0.25, scen = Talk.SCENARIOS.DOG_SIT },       -- vise-validate: model-hash (German Shepherd)
	},
}

type ShopPetJob = {
	sid: string,
	model: string,
	x: number, y: number, z: number, h: number,
	scen: number,
	req: number?,
	waited: number,
}
local shop_ambient_jobs: { ShopPetJob } = {}

local CAMERA_TYPE = vise.joaat("DEFAULT_SCRIPTED_CAMERA")
local ROT_ZYX = 2
local pet_prev_cam: number? = nil
local pet_prev_angle = 0.0
local pet_prev_ent: string? = nil
local pet_prev_spec_id: string? = nil
local pet_prev_want: PetSpec? = nil
local pet_prev_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })
local adopt_cin_pending: { uid: string, is_domestic: boolean, name: string? }? = nil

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

local function ground_z(x: number, y: number, start_z: number): number
	local oz, on = buffer.create(16), buffer.create(16)
	for _, dz in ipairs({ 1.6, 0.8 }) do
		if ncall("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", x, y, start_z + dz, oz, on) == true then
			local z = buffer.readf32(oz, 0)
			if z == z and math.abs(z - start_z) <= 2.5 then return z end
		end
	end
	return start_z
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

local function tick_shop_ambient_jobs(dt: number)
	for i = #shop_ambient_jobs, 1, -1 do
		local j = shop_ambient_jobs[i]
		j.waited += dt
		if not shop_ambient_started[j.sid] then
			if j.req ~= nil then ncall("VISE::_CREATE_RELEASE", "u32->b", j.req) end
			ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.model)
			table.remove(shop_ambient_jobs, i)
		elseif j.req == nil then
			if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", j.model) == true then
				local gz = local_ground_z(j.x, j.y, j.z) or j.z
				-- Animal ped spawn Z is torso/capsule center (+0.85m above ground so paws settle cleanly above terrain!)
				local req = ncall("VISE::_CREATE_PED_TRACKED", "u64,v3,f32->u32", j.model, j.x, j.y, gz + 0.85, j.h)
				if type(req) == "number" and req > 0 then
					j.req = req
					j.waited = 0.0
				else
					ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.model)
					table.remove(shop_ambient_jobs, i)
				end
			elseif j.waited > 6.0 then
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.model)
				table.remove(shop_ambient_jobs, i)
			end
		else
			local ok, st_code, ent = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", j.req)
			if ok and st_code == 2 and exists(ent) then
				local eh = ent :: string
				ncall("VISE::_CREATE_RELEASE", "u32->b", j.req)
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.model)
				ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", eh, true)
				ncall("ENTITY::SET_ENTITY_ALPHA", "h,i32,b->", eh, 255, false)
				ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", eh, true, true)
				ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", eh, true)
				ncall("FLOCK::_ALLOW_ANIMAL_WILD_BEHAVIOUR", "h,i32->", eh, 0)
				ncall("TASK::TASK_SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", eh, true)
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", eh, j.h)
				ncall("TASK::TASK_STAND_STILL", "h,i32->", eh, -1)
				ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", eh, j.scen, -1, false, 0, j.h, false)
				shop_ambient_set[eh] = true
				if shop_ambient_handles[j.sid] == nil then shop_ambient_handles[j.sid] = {} end
				table.insert(shop_ambient_handles[j.sid], eh)
				table.remove(shop_ambient_jobs, i)
			elseif (ok and (st_code == 0 or st_code == 3)) or j.waited > 6.0 then
				ncall("VISE::_CREATE_RELEASE", "u32->b", j.req)
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.model)
				table.remove(shop_ambient_jobs, i)
			end
		end
	end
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

local function charge_money(bucket: number, amount: number): boolean
	if amount <= 0 then return true end
	if get_balance(bucket) < amount then return false end
	local before = get_balance(bucket)
	ncall("VISE::_ADD_CASH", "u32,i64->i64", bucket, -amount)
	return get_balance(bucket) <= before - amount + 1
end

-- Persistent Pet Ownership, Enclosures, Food & Settings
export type OwnedPet = {
	uid: string,
	spec_id: string,
	home_prop_id: string,
	hunger: number,
	bond: number,
	custom_name: string?,
	coat_idx: number?,
	starve_s: number?,
}

local PET_NAMES: { string } = {
	"Biscuit", "Rex", "Luna", "Chico", "Mango", "Shadow", "Ace", "Coco",
	"Bella", "Zeus", "Rocco", "Cleo", "Duke", "Maya", "Diesel", "Sunny",
	"Nova", "Spike", "Bear", "Lola", "Max", "Nala", "Bruno", "Ziggy",
}

local cfg = { hunger_enabled = true, combat_enabled = true, ride_in_vehicles = true }
local owned_pets: { OwnedPet } = {}
local built_enclosures: { [string]: boolean } = {}
local food_kibble = 5
local food_meat = 3
local active_pet_uid: string? = nil
local pet_seq = 1

local function pet_display_name(rec: OwnedPet, sp: PetSpec): string
	if type(rec.custom_name) == "string" and rec.custom_name ~= "" then
		return rec.custom_name
	end
	return sp.name
end

local function load_state()
	local he = vise.storage.get("hunger_enabled")
	if type(he) == "boolean" then cfg.hunger_enabled = he end
	local ce = vise.storage.get("combat_enabled")
	if type(ce) == "boolean" then cfg.combat_enabled = ce end
	local rv = vise.storage.get("ride_in_vehicles")
	if type(rv) == "boolean" then cfg.ride_in_vehicles = rv end
	local fk = vise.storage.get("food_kibble")
	if type(fk) == "number" then food_kibble = math.max(0, math.floor(fk)) end
	local fm = vise.storage.get("food_meat")
	if type(fm) == "number" then food_meat = math.max(0, math.floor(fm)) end
	local be = vise.storage.get("enclosures")
	if type(be) == "table" then
		for k, v in pairs(be) do
			if type(k) == "string" and v == true then built_enclosures[k] = true end
		end
	end
	local op = vise.storage.get("owned_pets")
	if type(op) == "table" then
		for _, rec in ipairs(op) do
			if type(rec) == "table" and type(rec.spec_id) == "string" and PET_BY_ID[rec.spec_id] ~= nil then
				table.insert(owned_pets, {
					uid = tostring(rec.uid or ("p" .. tostring(pet_seq))),
					spec_id = rec.spec_id,
					home_prop_id = tostring(rec.home_prop_id or "d320f240"),
					hunger = math.clamp(tonumber(rec.hunger) or 100, 0, 100),
					bond = math.clamp(tonumber(rec.bond) or 15, 0, 100),
					custom_name = if type(rec.custom_name) == "string" and rec.custom_name ~= "" then rec.custom_name else nil,
					coat_idx = if type(rec.coat_idx) == "number" then math.floor(rec.coat_idx) else nil,
					starve_s = if type(rec.starve_s) == "number" then math.max(0, rec.starve_s) else 0,
				})
				pet_seq += 1
			end
		end
	end
	local ap = vise.storage.get("active_pet_uid")
	if type(ap) == "string" and ap ~= "" then active_pet_uid = ap end
	vise.storage.set("hunger_enabled", cfg.hunger_enabled)
	vise.storage.set("combat_enabled", cfg.combat_enabled)
	vise.storage.set("ride_in_vehicles", cfg.ride_in_vehicles)
end
load_state()

local function save_state()
	pcall(vise.storage.set, "hunger_enabled", cfg.hunger_enabled)
	pcall(vise.storage.set, "combat_enabled", cfg.combat_enabled)
	pcall(vise.storage.set, "ride_in_vehicles", cfg.ride_in_vehicles)
	pcall(vise.storage.set, "food_kibble", food_kibble)
	pcall(vise.storage.set, "food_meat", food_meat)
	pcall(vise.storage.set, "enclosures", built_enclosures)
	pcall(vise.storage.set, "owned_pets", owned_pets)
	pcall(vise.storage.set, "active_pet_uid", active_pet_uid or "")
	pcall(vise.events.emit, "leonida:pets_state", {
		pets = owned_pets, enclosures = built_enclosures,
		kibble = food_kibble, meat = food_meat, active_uid = active_pet_uid,
	})
end

local function remove_owned_pet_by_uid(uid: string)
	for i = #owned_pets, 1, -1 do
		if owned_pets[i].uid == uid then
			table.remove(owned_pets, i)
		end
	end
	if active_pet_uid == uid then active_pet_uid = nil end
	save_state()
end

local function prop_by_id(pid: string): Catalog.PropertySpec?
	for _, p in ipairs(Catalog.PROPERTIES) do
		if p.id == pid then return p end
	end
	return nil
end

local owned_homes_map: { [string]: boolean } = {}
local main_safehouse_id: string = ""
do
	local oh = vise.storage.get("known_owned_homes")
	if type(oh) == "table" then
		for k, v in pairs(oh) do
			if type(k) == "string" and v == true then owned_homes_map[k] = true end
		end
	end
	local ms = vise.storage.get("known_main_safehouse")
	if type(ms) == "string" and ms ~= "" then main_safehouse_id = ms end
end

local function persist_known_homes()
	pcall(vise.storage.set, "known_owned_homes", owned_homes_map)
	pcall(vise.storage.set, "known_main_safehouse", main_safehouse_id)
end

vise.events.on("leonida:homestead_owned", function(p: any)
	if type(p) ~= "table" then return end
	local ch = false
	if type(p.ids) == "table" then
		for _, id in ipairs(p.ids) do
			if type(id) == "string" and not owned_homes_map[id] then
				owned_homes_map[id] = true
				ch = true
			end
		end
	end
	if type(p.sold) == "table" then
		for _, id in ipairs(p.sold) do
			if type(id) == "string" and owned_homes_map[id] then
				owned_homes_map[id] = nil
				ch = true
			end
		end
	end
	if ch then persist_known_homes() end
end)

vise.events.on("leonida:main_safehouse", function(p: any)
	if type(p) == "table" and type(p.id) == "string" and p.id ~= "" then
		main_safehouse_id = p.id
		owned_homes_map[p.id] = true
		persist_known_homes()
	end
end)

local function owned_residences(): { Catalog.PropertySpec }
	local out: { Catalog.PropertySpec } = {}
	for _, p in ipairs(Catalog.PROPERTIES) do
		if (p.cat == "homes" or p.cat == "mansions") and owned_homes_map[p.id] then
			table.insert(out, p)
		end
	end
	return out
end

local function owned_yard_residences(): { Catalog.PropertySpec }
	local out: { Catalog.PropertySpec } = {}
	for _, p in ipairs(Catalog.PROPERTIES) do
		if p.has_yard and owned_homes_map[p.id] then
			table.insert(out, p)
		end
	end
	return out
end

local function default_pet_home_id(): string
	if main_safehouse_id ~= "" and owned_homes_map[main_safehouse_id] then
		return main_safehouse_id
	end
	local homes = owned_residences()
	if #homes > 0 then return homes[1].id end
	return "4c4e5260"
end

local function has_any_enclosure(enc_id: string): (boolean, string?)
	for _, prop in ipairs(Catalog.PROPERTIES) do
		if prop.has_yard and owned_homes_map[prop.id] and built_enclosures[prop.id .. ":" .. enc_id] then
			return true, prop.id
		end
	end
	return false, nil
end

local function yard_residences(): { Catalog.PropertySpec }
	return owned_yard_residences()
end

-- Live Active Pet Companion Entity & AI
local pet_handle: string? = nil
local pet_blip: any = nil
local pet_mode = "follow" -- "follow" | "stay" | "guard"
local pet_spawn_job: { rec: OwnedPet, spec: PetSpec, waited: number, request: number?, x: number, y: number, z: number }? = nil
local rel_initialized = false
local hunger_warned = false
local hunger_crit_warned = false
local pet_fleeing = false
local pet_flee_start_x, pet_flee_start_y = 0.0, 0.0
local pet_flee_t = 0.0
local pet_trapped_starving = false
local pet_riding_veh: string? = nil
local stray_focus_ent: string? = nil
local stray_focus_spec: PetSpec? = nil
local stray_scan_t = 0.0
local ai_t = 0.0
local respawn_cd = 1.5

-- Reverse hash lookup for adopting wild/stray domestic dogs & cats on the street!
local DOMESTIC_MODEL_TO_SPEC: { [string]: PetSpec } = {}
for _, pt in ipairs(PET_CATALOG) do
	if NATIVE_PETTABLE_IDS[pt.id] then
		DOMESTIC_MODEL_TO_SPEC[string.upper(pt.model)] = pt
	end
end

-- Forward declarations for Focus actions
local open_pet_care: () -> ()
local summon_pet: (rec: OwnedPet) -> ()

local function clear_pet_blip()
	if pet_blip ~= nil then Icons.remove_blip(pet_blip); pet_blip = nil end
end

local function release_pet_request()
	if pet_spawn_job ~= nil then
		if pet_spawn_job.request then
			ncall("VISE::_CREATE_RELEASE", "u32->b", pet_spawn_job.request)
		end
		ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", pet_spawn_job.spec.model)
		pet_spawn_job = nil
	end
end

local function despawn_active_pet()
	Focus.unregister("active_pet")
	release_pet_request()
	pet_fleeing = false
	pet_flee_t = 0
	pet_trapped_starving = false
	pet_riding_veh = nil
	if pet_handle ~= nil and exists(pet_handle) then
		Cleanup.delete_ped(pet_handle)
	end
	pet_handle = nil
	clear_pet_blip()
end

local function find_pet_rec(uid: string?): OwnedPet?
	if uid == nil or uid == "" then return nil end
	for _, r in ipairs(owned_pets) do
		if r.uid == uid then return r end
	end
	return nil
end

local function configure_loyal_pet(h: string, spec: PetSpec, in_group: boolean)
	local player = ncall("PLAYER::PLAYER_PED_ID", "->h")
	ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, true)
	ncall("ENTITY::SET_ENTITY_ALPHA", "h,i32,b->", h, 255, false)
	ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
	ncall("ENTITY::SET_ENTITY_MAX_HEALTH", "h,i32->", h, spec.hp)
	ncall("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", h, spec.hp, NO_ENTITY, false, false)
	ncall("FLOCK::_ALLOW_ANIMAL_WILD_BEHAVIOUR", "h,i32->", h, 0)
	if exists(player) then
		ncall("PED::SET_PED_OWNS_ANIMAL", "h,h,i32->", player, h, 0)
		local p_rel = ncall("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", player)
		if not rel_initialized then
			local out_buf = buffer.create(8)
			ncall("PED::ADD_RELATIONSHIP_GROUP", "u32,buf->b", PET_REL_HASH, out_buf)
			rel_initialized = true
		end
		ncall("PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", h, PET_REL_HASH)
		if type(p_rel) == "number" and p_rel ~= 0 then
			ncall("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", 1, PET_REL_HASH, p_rel)
			ncall("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", 1, p_rel, PET_REL_HASH)
		end
		if in_group then
			local grp = ncall("PED::GET_PED_GROUP_INDEX", "h->h", player)
			if exists(grp) then
				ncall("PED::SET_GROUP_SEPARATION_RANGE", "h,f32->", grp, 90.0)
				ncall("PED::SET_PED_AS_GROUP_MEMBER", "h,h->", h, grp)
				ncall("PED::SET_PED_CAN_TELEPORT_TO_GROUP_LEADER", "h,h,b->", h, grp, true)
			end
		end
	end
	ncall("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", h, 222, in_group) -- PCF_NeverLeavesGroup
	ncall("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", h, 31, true)
	ncall("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", h, 7, spec.can_fight and in_group)
	ncall("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", h, 16, spec.can_fight and in_group)
	ncall("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", h, 43, spec.can_fight and in_group)
	ncall("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", h, 8, not spec.can_fight)
end

local function command_follow(h: string, player: string)
	ncall("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY", "h,h,v3,f32,i32,f32,u64,u64,b,u64,b->",
		h, player, 1.4, -1.6, 0.0, 2.8, -1, 1.8, 0, 0, true, 0, false)
end

local function command_attack(h: string, spec: PetSpec, target: string)
	if not spec.can_fight then return end
	if spec.size == "big" then
		ncall("TASK::TASK_COMBAT_ANIMAL_CHARGE_PED", "h,h,u64,u64->", h, target, 0, 0)
	end
	ncall("TASK::TASK_COMBAT_PED", "h,h,u32,i32,i32,i32->", h, target, 0, 16, 0, 0)
end

local function play_scripted_anim_pet(ent: string, dict_hash: number, clip_hash: number, dur_ms: number)
	if not exists(ent) then return end
	local params = buffer.create(0x90)
	buffer.writeu32(params, 0x08, dict_hash)
	buffer.writeu32(params, 0x0C, clip_hash)
	buffer.writef32(params, 0x10, 0.0)
	buffer.writef32(params, 0x14, 1.0)
	buffer.writef32(params, 0x18, 1.0)
	buffer.writef32(params, 0x20, 0.22)
	buffer.writef32(params, 0x24, 0.28)
	buffer.writei32(params, 0x28, dur_ms)
	buffer.writef32(params, 0x50, -1.0)
	buffer.writeu8(params, 0x88, 0)
	ncall("TASK::PLAY_ENTITY_SCRIPTED_ANIM", "h,sbuf->", ent, params)
end

local pending_pat: { dict: number, pet: string?, is_dom: boolean, t: number }? = nil

local fetch_seq: {
	phase: string, -- "spawn" | "to_ball" | "return"
	req_id: number?,
	ball: string?,
	pet: string,
	rec: OwnedPet,
	sp: PetSpec,
	bx: number, by: number, bz: number,
	t: number,
}? = nil

local function stop_fetch_seq()
	local f = fetch_seq
	if f == nil then return end
	fetch_seq = nil
	if f.req_id ~= nil then
		ncall("VISE::_CREATE_RELEASE", "u32->b", f.req_id)
		ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", FETCH_PROP)
	end
	if f.ball ~= nil and exists(f.ball) then
		Cleanup.delete_object(f.ball)
	end
end

local function start_fetch_trick(rec: OwnedPet, sp: PetSpec, h: string)
	stop_fetch_seq()
	local pl = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not (exists(pl) and exists(h)) then return end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", pl, true)
	local ph = tonumber(ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", pl)) or 0.0
	if not (px and py and pz) then return end
	local bx = px - math.sin(ph) * 10.5
	local by = py + math.cos(ph) * 10.5
	local bz = local_ground_z(bx, by, pz) or pz
	ncall("STREAMING::REQUEST_MODEL", "u64->", FETCH_PROP)
	local req = ncall("VISE::_CREATE_OBJECT_TRACKED", "u64,v3,b->u32", FETCH_PROP, bx, by, bz + 0.15, false)
	ncall("PED::_PED_APPLY_SPEECH_GESTURES", "h,u32->", pl, vise.joaat("GENERIC_YES"))
	fetch_seq = {
		phase = if type(req) == "number" and req > 0 then "spawn" else "to_ball",
		req_id = if type(req) == "number" and req > 0 then req else nil,
		ball = nil,
		pet = h,
		rec = rec,
		sp = sp,
		bx = bx, by = by, bz = bz,
		t = 0.0,
	}
	ncall("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", h, bx, by, bz, 3.0, NO_ENTITY, false, 0, 0.0)
	hint(pet_display_name(rec, sp), pet_display_name(rec, sp) .. " darts off to fetch!", 4)
	play_snd("select")
end

local function do_pet_trick(rec: OwnedPet, sp: PetSpec, h: string?, trick: string)
	if not exists(h) then return end
	local ph = h :: string
	local nm = pet_display_name(rec, sp)
	Talk.face_player(ph)
	local hdg = tonumber(ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", ph)) or 0.0
	if trick == "sit" then
		pet_mode = "stay"
		local sc = if sp.id == "cat_shorthair" then Talk.SCENARIOS.CAT_SIT
			elseif sp.id == "florida_panther" or sp.id == "black_panther" or sp.id == "bengal_tiger" then Talk.SCENARIOS.PANTHER_SIT
			elseif sp.id == "black_bear" then Talk.SCENARIOS.BEAR_SIT
			elseif sp.size == "small" then Talk.SCENARIOS.DOG_SMALL_SIT
			else Talk.SCENARIOS.DOG_SIT
		ncall("TASK::CLEAR_PED_TASKS", "h->", ph)
		ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", ph, sc, -1, false, 0, hdg, false)
		rec.bond = math.min(100, rec.bond + 3)
		save_state()
		hint(nm, nm .. " sits obediently.", 3)
	elseif trick == "lie" then
		pet_mode = "stay"
		local sc = if sp.id == "cat_shorthair" then Talk.SCENARIOS.CAT_SIT
			elseif sp.id == "florida_panther" or sp.id == "black_panther" or sp.id == "bengal_tiger" then Talk.SCENARIOS.PANTHER_SIT
			elseif sp.id == "black_bear" then Talk.SCENARIOS.BEAR_SIT
			elseif sp.size == "small" then Talk.SCENARIOS.DOG_SMALL_REST
			else Talk.SCENARIOS.DOG_REST
		ncall("TASK::CLEAR_PED_TASKS", "h->", ph)
		ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", ph, sc, -1, false, 0, hdg, false)
		rec.bond = math.min(100, rec.bond + 3)
		save_state()
		hint(nm, nm .. " settles down calmly at your feet.", 3)
	elseif trick == "speak" then
		local is_non_dog = (sp.id == "cat_shorthair" or sp.id == "florida_panther" or sp.id == "black_panther" or sp.id == "bengal_tiger" or sp.id == "black_bear")
		local sc = if sp.id == "cat_shorthair" then Talk.SCENARIOS.CAT_SIT
			elseif sp.id == "florida_panther" or sp.id == "black_panther" or sp.id == "bengal_tiger" then Talk.SCENARIOS.PANTHER_SIT
			elseif sp.id == "black_bear" then Talk.SCENARIOS.BEAR_SIT
			elseif sp.size == "small" then Talk.SCENARIOS.DOG_BARK
			else Talk.SCENARIOS.DOG_HOWL
		ncall("TASK::CLEAR_PED_TASKS", "h->", ph)
		ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", ph, sc, 3200, false, 0, hdg, false)
		rec.bond = math.min(100, rec.bond + 4)
		save_state()
		hint(nm, if is_non_dog then (nm .. " vocalizes & responds on cue!") else (nm .. " barks & howls on cue!"), 3)
	elseif trick == "fetch" then
		start_fetch_trick(rec, sp, ph)
		return
	end
	play_snd("select")
end

local function do_pet_praise(rec: OwnedPet, sp: PetSpec, handle: string?)
	rec.bond = math.min(100, rec.bond + 8)
	save_state()
	if exists(handle) then
		Talk.face_player(handle)
		local pl = ncall("PLAYER::PLAYER_PED_ID", "->h")
		if exists(pl) then
			local dict = if Protagonist.is_lucia_ped(pl :: string) then PAT_DICT_LUCIA else PAT_DICT_JASON
			ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", dict)
			pending_pat = {
				dict = dict,
				pet = handle,
				is_dom = (NATIVE_PETTABLE_IDS[sp.id] == true),
				t = 0.0,
			}
		end
	end
	play_snd("select")
end

local home_pet_fleeing: { [string]: boolean } = {}
local function do_pet_feed(rec: OwnedPet, sp: PetSpec, handle: string?): boolean
	local have = if sp.food_kind == "meat" then food_meat else food_kibble
	local fname = if sp.food_kind == "meat" then "Prime Raw Meat" else "Gourmet Kibble"
	if have <= 0 then
		hint("Out of " .. fname, "Buy more at Vice City Pets, Pet Pep Vet, or Key Lento Exotics.", 5)
		play_snd("back")
		return false
	end
	if sp.food_kind == "meat" then food_meat -= 1 else food_kibble -= 1 end
	rec.hunger = 100
	rec.bond = math.min(100, rec.bond + 5)
	rec.starve_s = 0
	local active = rec.uid == active_pet_uid
	if active then
		hunger_warned = false
		hunger_crit_warned = false
	end
	if exists(handle) then
		if not active then ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", handle, true) end
		if not active and home_pet_fleeing[rec.uid] then
			home_pet_fleeing[rec.uid] = nil
			ncall("TASK::CLEAR_PED_TASKS", "h->", handle)
			configure_loyal_pet(handle :: string, sp, false)
		elseif active and (pet_fleeing or pet_trapped_starving) then
			pet_fleeing = false
			pet_trapped_starving = false
			pet_flee_t = 0
			configure_loyal_pet(handle :: string, sp, true)
		end
		Talk.face_player(handle)
		ncall("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", handle, sp.hp, NO_ENTITY, false, false)
	end
	save_state()
	play_snd("select")
	return true
end

local function register_active_pet_focus(rec: OwnedPet, sp: PetSpec, h: string)
	local keep_native = (NATIVE_PETTABLE_IDS[sp.id] == true)
	local nm = pet_display_name(rec, sp)
	Focus.register({
		id = "active_pet",
		entity = h,
		name = nm,
		role = sp.species,
		sub = string.format("Hunger %d%% · Bond %d%% · %s", math.floor(rec.hunger), math.floor(rec.bond), string.upper(pet_mode)),
		max_dist = 4.2,
		min_dot = 0.93,
		is_animal = true,
		keep_native_pet = keep_native,
		actions = function()
			local have = if sp.food_kind == "meat" then food_meat else food_kibble
			local fname = if sp.food_kind == "meat" then "Raw Meat" else "Kibble"
			if keep_native then
				return {
					{ label = "Companion Menu", on_press = function() open_pet_care() end },
				}
			end
			return {
				{ label = "Praise & Bond", on_press = function() do_pet_praise(rec, sp, h) end },
				{ label = string.format("Feed %s (%d)", fname, have), enabled = have > 0, on_press = function() do_pet_feed(rec, sp, h) end },
				{
					label = "Mode: " .. (if pet_mode == "follow" then "Stay Here" elseif pet_mode == "stay" then "Guard Area" else "Follow Me"),
					on_press = function()
						pet_mode = if pet_mode == "follow" then "stay" elseif pet_mode == "stay" then "guard" else "follow"
						if exists(h) then
							if pet_mode == "stay" then ncall("TASK::CLEAR_PED_TASKS", "h->", h)
							elseif pet_mode == "follow" then
								local pl = ncall("PLAYER::PLAYER_PED_ID", "->h")
								if exists(pl) then command_follow(h, pl) end
							end
						end
						play_snd("select")
					end,
				},
				{ label = "Companion Menu", on_press = function() open_pet_care() end },
			}
		end,
	})
end

-- Physical Big-Animal Yard Enclosures (VISE::_CREATE_OBJECT_TRACKED + PLACE_OBJECT_ON_GROUND_PROPERLY + SET_MODEL_AS_NO_LONGER_NEEDED!)
type EncEntry = {
	handle: string?,
	req_id: number?,
	model: string,
	x: number, y: number, z: number, h: number,
	age: number,
}
local spawned_enc_objs: { [string]: { EncEntry } } = {}
local home_pet_handles: { [string]: string } = {}
local home_pet_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })
local home_pet_spawning: { [string]: {} } = {}

local function cleanup_enclosure_key(key: string)
	local list = spawned_enc_objs[key]
	if list == nil then return end
	for _, entry in ipairs(list) do
		if entry.req_id ~= nil then
			ncall("VISE::_CREATE_RELEASE", "u32->b", entry.req_id)
			ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", entry.model)
			entry.req_id = nil
		end
		if entry.handle ~= nil and exists(entry.handle) then
			Cleanup.delete_object(entry.handle)
		end
	end
	spawned_enc_objs[key] = nil
end

local function cleanup_all_enclosures()
	for k in pairs(spawned_enc_objs) do cleanup_enclosure_key(k) end
	for uid in pairs(home_pet_handles) do
		Focus.unregister("home_pet_" .. uid)
	end
	table.clear(home_pet_handles)
	table.clear(home_pet_spawning)
	table.clear(home_pet_fleeing)
end

local enc_tick_t = 0.0
local function tick_world_enclosures_and_home_pets(step: number, px: number, py: number)
	for _, list in pairs(spawned_enc_objs) do
		for _, entry in ipairs(list) do
			if entry.req_id ~= nil then
				entry.age += step
				local ok, st_code, handle = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", entry.req_id)
				if ok and st_code == 2 and exists(handle) then
					local os = handle :: string
					ncall("VISE::_CREATE_RELEASE", "u32->b", entry.req_id)
					ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", entry.model)
					entry.req_id = nil
					entry.handle = os
					ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", os, entry.h)
					ncall("OBJECT::PLACE_OBJECT_ON_GROUND_PROPERLY", "h,b,b->b", os, false, false)
					ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", os, true)
					ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", os, true)
				elseif (ok and (st_code == 0 or st_code == 3)) or entry.age > 5.0 then
					ncall("VISE::_CREATE_RELEASE", "u32->b", entry.req_id)
					ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", entry.model)
					entry.req_id = nil
				end
			end
		end
	end

	enc_tick_t -= step
	if enc_tick_t > 0 then return end
	enc_tick_t = 0.75

	for key, on in pairs(built_enclosures) do
		if on then
			local sep = string.find(key, ":", 1, true)
			if sep ~= nil then
				local pid = string.sub(key, 1, sep - 1)
				local eid = string.sub(key, sep + 1)
				local prop = prop_by_id(pid)
				local enc = ENC_BY_ID[eid]
				if prop ~= nil and enc ~= nil and owned_homes_map[pid] then
					local anchor = YARD_ANCHOR[pid] or prop
					local d = dist2d(px, py, anchor.x, anchor.y)
					if d < 85.0 then
						local list = spawned_enc_objs[key]
						if list == nil then
							list = {}
							for _, pr in ipairs(enc.props) do
								local gx = anchor.x + pr.dx
								local gy = anchor.y + pr.dy
								local gz = ground_z(gx, gy, anchor.z)
								table.insert(list, { model = pr.model, x = gx, y = gy, z = gz, h = pr.h, age = 0.0 })
							end
							spawned_enc_objs[key] = list
						end
						for _, entry in ipairs(list) do
							if (entry.handle == nil or not exists(entry.handle)) and entry.req_id == nil then
								if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", entry.model) == true then
									local req = ncall("VISE::_CREATE_OBJECT_TRACKED", "u64,v3,b->u32", entry.model, entry.x, entry.y, entry.z, false)
									if type(req) == "number" and req > 0 then
										entry.req_id = req
										entry.age = 0.0
									else
										ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", entry.model)
									end
								else
									ncall("STREAMING::REQUEST_MODEL", "u64->", entry.model)
								end
							end
						end
					elseif d > 125.0 and spawned_enc_objs[key] ~= nil then
						cleanup_enclosure_key(key)
					end
				end
			end
		end
	end

	local player = ncall("PLAYER::PLAYER_PED_ID", "->h")
	for idx = #owned_pets, 1, -1 do
		local rec = owned_pets[idx]
		local sp = PET_BY_ID[rec.spec_id]
		local prop = prop_by_id(rec.home_prop_id)
		if sp ~= nil and prop ~= nil then
			local nm = pet_display_name(rec, sp)
			local anchor = YARD_ANCHOR[prop.id] or prop
			local is_active = (rec.uid == active_pet_uid)
			local d = dist2d(px, py, anchor.x, anchor.y)
			local hh = home_pet_handles[rec.uid]
			if is_active or d > 105.0 then
				home_pet_spawning[rec.uid] = nil
				if hh ~= nil then
					Focus.unregister("home_pet_" .. rec.uid)
					if exists(hh) then home_pet_cast:delete(hh) else home_pet_cast:untrack(hh) end
					home_pet_handles[rec.uid] = nil
					home_pet_fleeing[rec.uid] = nil
				end
			elseif hh ~= nil then
				local present = exists(hh)
				if not present or ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", hh, false) == true then
					-- Streaming out does not establish a death.
					if present then home_pet_cast:release(hh) else home_pet_cast:untrack(hh) end
					home_pet_fleeing[rec.uid] = nil
					Focus.unregister("home_pet_" .. rec.uid)
					home_pet_handles[rec.uid] = nil
					home_pet_spawning[rec.uid] = nil
					if present and cfg.hunger_enabled and rec.hunger <= 0.1 then
						remove_owned_pet_by_uid(rec.uid)
						hint(nm .. " Lost at Home", nm .. " starved while left unfed at home.", 7)
					end
				elseif cfg.hunger_enabled and rec.hunger <= 0 then
					ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", hh, false)
					local trapped = (prop.has_yard == false) or (sp.enclosure_req ~= nil)
					if trapped then
						local cur_hp = tonumber(ncall("ENTITY::GET_ENTITY_HEALTH", "h->i32", hh)) or 100
						ncall("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", hh, math.max(0, cur_hp - 18), NO_ENTITY, false, false)
					elseif not home_pet_fleeing[rec.uid] and exists(player) then
						home_pet_fleeing[rec.uid] = true
						ncall("FLOCK::_ALLOW_ANIMAL_WILD_BEHAVIOUR", "h,i32->", hh, 1)
						ncall("TASK::TASK_FLEE_PED", "h,h,i32,u64->", hh, player, 0, 0)
						hint(nm .. " is Running Away!", nm .. " was left unfed at home and is running off!", 7)
					elseif home_pet_fleeing[rec.uid] then
						local ax, ay = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", hh, true)
						if ax and ay and dist2d(anchor.x, anchor.y, ax, ay) >= 75.0 then
							Focus.unregister("home_pet_" .. rec.uid)
							home_pet_cast:release(hh)
							home_pet_handles[rec.uid] = nil
							home_pet_fleeing[rec.uid] = nil
							remove_owned_pet_by_uid(rec.uid)
							hint(nm .. " Escaped!", nm .. " ran away from home looking for food.", 8)
						end
					end
				end
			elseif d < 70.0 and hh == nil and not home_pet_spawning[rec.uid] then
				local angle = (idx - 1) * 1.15
				local off_x = if sp.enclosure_req == "predator" then 8.2 elseif sp.enclosure_req == "lagoon" then -6.2 elseif sp.enclosure_req == "stable" then 6.2 else 2.5
				local off_y = if sp.enclosure_req == "predator" then 3.8 elseif sp.enclosure_req == "lagoon" then 4.2 elseif sp.enclosure_req == "stable" then -6.4 else 3.2
				local hx = anchor.x + off_x + math.cos(angle) * 1.4
				local hy = anchor.y + off_y + math.sin(angle) * 1.4
				local hz = local_ground_z(hx, hy, anchor.z)
				if hz ~= nil then
					local request = {}
					home_pet_spawning[rec.uid] = request
					home_pet_cast:spawn_async({
						model = sp.model, x = hx, y = hy, z = hz, heading = angle,
						snap_ground = false, invincible = (rec.hunger > 0), block_non_temp_events = true,
						mission_entity = true, behavior = "none", tag = "home_" .. rec.uid,
					}, function(ped, _err)
						if home_pet_spawning[rec.uid] ~= request then
							if ped and exists(ped) then home_pet_cast:delete(ped) end
							return
						end
						home_pet_spawning[rec.uid] = nil
						if ped and exists(ped) and (rec.uid == active_pet_uid or find_pet_rec(rec.uid) ~= rec or rec.home_prop_id ~= prop.id) then
							home_pet_cast:delete(ped)
							return
						end
						if ped ~= nil and exists(ped) then
							home_pet_handles[rec.uid] = ped
							configure_loyal_pet(ped, sp, false)
							if rec.coat_idx ~= nil then
								ncall("PED::_SET_PRESET_OUTFIT_FOR_PED", "h,u32->b", ped, rec.coat_idx)
							end
							ncall("TASK::TASK_WANDER_IN_AREA", "h,v3,f32,f32,f32->", ped, hx, hy, hz, 3.2, 2.0, 5.0)
							local keep_nat = (NATIVE_PETTABLE_IDS[sp.id] == true)
							Focus.register({
								id = "home_pet_" .. rec.uid,
								entity = ped,
								name = pet_display_name(rec, sp),
								role = sp.species .. " (At Home)",
								sub = string.format("Hunger %d%% · Bond %d%%", math.floor(rec.hunger), math.floor(rec.bond)),
								max_dist = 4.5,
								is_animal = true,
								keep_native_pet = keep_nat,
								actions = function()
									local have = if sp.food_kind == "meat" then food_meat else food_kibble
									local fname = if sp.food_kind == "meat" then "Raw Meat" else "Kibble"
									local dname = pet_display_name(rec, sp)
									if keep_nat then
										return {
											{
												label = "Bring With Me",
												on_press = function()
													Focus.unregister("home_pet_" .. rec.uid)
													if exists(ped) then home_pet_cast:delete(ped) end
													home_pet_handles[rec.uid] = nil
													home_pet_spawning[rec.uid] = nil
													summon_pet(rec)
													hint(dname, dname .. " is now following you!", 5)
												end,
											},
										}
									end
									return {
										{
											label = "Bring With Me",
											on_press = function()
												Focus.unregister("home_pet_" .. rec.uid)
												if exists(ped) then home_pet_cast:delete(ped) end
												home_pet_handles[rec.uid] = nil
												home_pet_spawning[rec.uid] = nil
												summon_pet(rec)
												hint(dname, dname .. " is now following you!", 5)
											end,
										},
										{ label = "Praise & Bond", on_press = function() do_pet_praise(rec, sp, ped) end },
										{ label = string.format("Feed %s (%d)", fname, have), enabled = have > 0, on_press = function() do_pet_feed(rec, sp, ped) end },
									}
								end,
							})
						end
					end)
				end
			end
		end
	end
end

summon_pet = function(rec: OwnedPet)
	local spec = PET_BY_ID[rec.spec_id]
	if spec == nil then return end
	if adopt_cin_pending and adopt_cin_pending.uid ~= rec.uid then adopt_cin_pending = nil end
	home_pet_spawning[rec.uid] = nil
	home_pet_fleeing[rec.uid] = nil
	-- Remove home copy if present
	if home_pet_handles[rec.uid] ~= nil then
		Focus.unregister("home_pet_" .. rec.uid)
		if exists(home_pet_handles[rec.uid]) then home_pet_cast:delete(home_pet_handles[rec.uid]) end
		home_pet_handles[rec.uid] = nil
	end
	despawn_active_pet()
	active_pet_uid = rec.uid
	pet_mode = "follow"
	hunger_warned = false
	save_state()
	local player = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(player) then return end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", player, true)
	local ph = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", player) or 0.0
	if not (px and py and pz) then return end
	local sx = px - math.sin(ph) * 2.2
	local sy = py + math.cos(ph) * 2.2
	pet_spawn_job = { rec = rec, spec = spec, waited = 0, request = nil, x = sx, y = sy, z = pz }
	ncall("STREAMING::REQUEST_MODEL", "u64->", spec.model)
end

local function find_nearest_hostile(px: number, py: number, pz: number, player: string): string?
	local best: string? = nil
	local best_d2 = 28.0 * 28.0
	for _, p in ipairs(World.get_all_peds(180)) do
		if exists(p) and p ~= player and p ~= pet_handle then
			local dead = ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", p, false)
			if dead ~= true then
				local fighting = ncall("PED::IS_PED_IN_COMBAT", "h,h->b", p, player) == true
					or ncall("PED::IS_PED_SHOOTING", "h->b", p) == true
				if fighting then
					local tx, ty, tz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", p, true)
					if tx and ty and tz then
						local d2 = (tx - px) * (tx - px) + (ty - py) * (ty - py) + (tz - pz) * (tz - pz)
						if d2 < best_d2 then best_d2 = d2; best = p end
					end
				end
			end
		end
	end
	return best
end

-- Map Blips & Adoption Shop NPCs
local shop_blips: { any } = {}
local blips_built = false
local npc_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })
local npc_spawned: { [string]: boolean } = {}
local clerk_request: { [string]: number } = {}
local npc_handles: { [string]: string } = {}
local npc_wait_t: { [string]: number } = {}

local function ensure_blips()
	if blips_built then return end
	for _, s in ipairs(PET_SHOPS) do
		local b = Icons.add_blip(s.icon, s.x, s.y, s.z, s.short)
		if b ~= nil then table.insert(shop_blips, b) end
	end
	blips_built = true
end

local function clear_blips()
	for _, b in ipairs(shop_blips) do Icons.remove_blip(b) end
	table.clear(shop_blips)
	blips_built = false
	clear_pet_blip()
end

-- 100% Native GTA VI GameUI.menu + Live 3D Animal Showcase (ZERO G.submit_doc overlays / ZERO toasts!)
local menu_mode = "" -- "" | "shop" | "pet_care"
local cur_shop: PetShopDef? = nil
local pay_buckme = true
local pending_menu_open: (() -> ())? = nil
local pet_disc_fired = false

local function ensure_gameplay_cam()
	if ncall("CAMERA::IS_CINEMATIC_IDLE_CAM_RENDERING", "->b") == true then
		ncall("CAMERA::_TRIGGER_CINEMATIC_CAM_EXIT", "->")
	end
end

local function is_list_open(): boolean
	return ok_gui and type(GameUI) == "table" and type(GameUI.is_menu_open) == "function" and GameUI.is_menu_open() == true
end

local function clear_pet_preview()
	if pet_prev_cam ~= nil then
		ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, true, 320, true, false, 0)
		ncall("CAMERA::SET_CAM_ACTIVE", "i32,b->", pet_prev_cam, false)
		ncall("CAMERA::DESTROY_CAM", "i32,b->", pet_prev_cam, false)
		pet_prev_cam = nil
	end
	pet_prev_ent = nil
	pet_prev_spec_id = nil
	pet_prev_want = nil
	pcall(function() pet_prev_cast:cleanup() end)
end

-- Live 3D Animal Showcase while browsing Pet Shop in native GameUI.menu (uses local_ground_z + snap_ground=false!)
local function update_pet_preview(dt: number, sh: PetShopDef, spec: PetSpec?)
	if spec == nil then clear_pet_preview(); return end
	local fx, fy = -math.sin(sh.h), math.cos(sh.h)
	local rx, ry = math.cos(sh.h), math.sin(sh.h)
	local px = sh.x + fx * 3.4 + rx * 1.4
	local py = sh.y + fy * 3.4 + ry * 1.4
	local pz = local_ground_z(px, py, sh.z) or sh.z
	local hdg = sh.h + math.pi

	if pet_prev_spec_id ~= spec.id then
		pet_prev_ent = nil
		pcall(function() pet_prev_cast:cleanup() end)
		pet_prev_spec_id = spec.id
		pet_prev_want = spec
		local target_id = spec.id
		pet_prev_cast:spawn_async({
			model = spec.model, x = px, y = py, z = pz, heading = hdg,
			snap_ground = false, invincible = true, block_non_temp_events = true,
			mission_entity = true, behavior = "none", tag = "pet_preview",
		}, function(ent: string?)
			if ent ~= nil and exists(ent) then
				if menu_mode ~= "shop" or pet_prev_spec_id ~= target_id then
					pet_prev_cast:delete(ent)
					return
				end
				pet_prev_ent = ent
				ncall("FLOCK::_ALLOW_ANIMAL_WILD_BEHAVIOUR", "h,i32->", ent, 0)
				ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ent, true)
				ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ent, true)
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ent, hdg)
			end
		end)
	end

	pet_prev_angle += dt * 0.28
	local ax, ay, az = px, py, pz
	if pet_prev_ent ~= nil and exists(pet_prev_ent) then
		local ex, ey, ez = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", pet_prev_ent, true)
		if ex and ey and ez then ax, ay, az = ex, ey, ez end
	end
	local away = if spec.size == "big" then 3.9 elseif spec.size == "medium" then 2.6 else 1.85
	local lift = if spec.size == "big" then 1.35 elseif spec.size == "medium" then 0.92 else 0.65
	local tz_off = if spec.size == "big" then 0.65 elseif spec.size == "medium" then 0.42 else 0.26
	local a = hdg + 0.45 + 0.42 * math.sin(pet_prev_angle)
	local cx = ax - math.sin(a) * away
	local cy = ay + math.cos(a) * away
	local cz = az + lift
	local dx, dy, dz = ax - cx, ay - cy, (az + tz_off) - cz
	local pitch = math.atan2(dz, math.max(0.05, math.sqrt(dx * dx + dy * dy)))
	local yaw = math.atan2(-dx, dy)
	if pet_prev_cam == nil then
		local c = ncall("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
			CAMERA_TYPE, cx, cy, cz, pitch, 0, yaw, 42.0, true, ROT_ZYX)
		if type(c) == "number" and c ~= 0 then
			pet_prev_cam = c
			ncall("CAMERA::SET_CAM_ACTIVE", "i32,b->", c, true)
			ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 350, true, false, 0)
		end
	else
		ncall("CAMERA::SET_CAM_COORD", "i32,v3,b->", pet_prev_cam, cx, cy, cz, false)
		ncall("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", pet_prev_cam, pitch, 0, yaw, ROT_ZYX, false)
	end
end

local function close_menu(say_bye: boolean?)
	local sh = cur_shop
	local was_shop = (menu_mode == "shop")
	menu_mode = ""
	cur_shop = nil
	pending_menu_open = nil
	clear_pet_preview()
	if ok_gui and type(GameUI) == "table" and type(GameUI.close_menu) == "function" then
		pcall(GameUI.close_menu)
	end
	G.ui_release("leonida_pets")
	if say_bye and was_shop and sh ~= nil then
		Talk.speak(npc_handles[sh.id], sh.npc_name, sh.voice_pack, "bye", "Take great care of your companions!", 2800)
	end
end

local function show_native_menu(rows: { any }, acts: { () -> () }, on_cancel_fn: () -> ())
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then
		close_menu(false)
		return
	end
	ensure_gameplay_cam()
	if #rows == 0 or #rows > 12 then
		close_menu(false)
		return
	end
	local okm = GameUI.menu(rows, {
		highlight = 1,
		stay_open = false,
		on_select = function(idx: number)
			local fn = acts[idx]
			if fn ~= nil then fn() else close_menu(false) end
		end,
		on_cancel = on_cancel_fn,
	})
	if okm then play_snd("select") else close_menu(false) end
end

local open_shop_root: (sh: PetShopDef) -> ()
local open_shop_adopt: (sh: PetShopDef, page: number) -> ()
local open_shop_enclosures: (sh: PetShopDef) -> ()
local open_enclosure_pick_home: (sh: PetShopDef, enc: EnclosureDef, page: number?) -> ()
local open_shop_supplies: (sh: PetShopDef) -> ()
local open_pet_tricks_menu: () -> ()
local open_pet_home_menu: (page: number?) -> ()
local adopt_page_specs: { PetSpec }? = nil

local function open_pet_confirm_adopt(sh: PetShopDef, pt: PetSpec)
	adopt_page_specs = nil
	pet_prev_want = pt
	local labels: { any } = {
		"Adopt " .. pt.name .. " — " .. Catalog.fmt_money(pt.price),
		"Payment: " .. (if pay_buckme then "BuckMe Checking" else "Wallet Cash") .. " (Switch)",
		"Back to Roster",
	}
	local acts: { () -> () } = {
		function()
			if pt.enclosure_req ~= nil then
				local has_e, home_id = has_any_enclosure(pt.enclosure_req)
				if not has_e then
					local ed = ENC_BY_ID[pt.enclosure_req]
					hint("Habitat Required", "Build " .. (if ed then ed.name else "a habitat") .. " on an owned yard home first!", 5)
					play_snd("back")
					pending_menu_open = function() open_shop_enclosures(sh) end
					return
				end
				local bucket = if pay_buckme then BUCKME else WALLET
				if charge_money(bucket, pt.price) then
					local rec: OwnedPet = {
						uid = "p" .. tostring(pet_seq), spec_id = pt.id,
						home_prop_id = home_id or default_pet_home_id(), hunger = 100, bond = 25,
					}
					pet_seq += 1
					table.insert(owned_pets, rec)
					save_state()
					Talk.speak(npc_handles[sh.id], sh.npc_name, sh.voice_pack, "adopt", "Respect the beast and keep 'em fed raw meat!", 4200)
					adopt_cin_pending = { uid = rec.uid, is_domestic = false, name = pt.name }
					close_menu(false)
					summon_pet(rec)
				else
					hint("Insufficient Funds", "Need " .. Catalog.fmt_money(pt.price) .. " in " .. (if pay_buckme then "BuckMe" else "Cash") .. ".", 5)
					play_snd("back")
					pending_menu_open = function() open_pet_confirm_adopt(sh, pt) end
				end
			else
				local bucket = if pay_buckme then BUCKME else WALLET
				if charge_money(bucket, pt.price) then
					local rec: OwnedPet = {
						uid = "p" .. tostring(pet_seq), spec_id = pt.id,
						home_prop_id = default_pet_home_id(), hunger = 100, bond = 30,
					}
					pet_seq += 1
					table.insert(owned_pets, rec)
					save_state()
					Talk.speak(npc_handles[sh.id], sh.npc_name, sh.voice_pack, "adopt", "Take great care of your new companion!", 3200)
					adopt_cin_pending = { uid = rec.uid, is_domestic = (NATIVE_PETTABLE_IDS[pt.id] == true), name = pt.name }
					close_menu(false)
					summon_pet(rec)
				else
					hint("Insufficient Funds", "Need " .. Catalog.fmt_money(pt.price) .. " in " .. (if pay_buckme then "BuckMe" else "Cash") .. ".", 5)
					play_snd("back")
					pending_menu_open = function() open_pet_confirm_adopt(sh, pt) end
				end
			end
		end,
		function()
			pay_buckme = not pay_buckme
			pending_menu_open = function() open_pet_confirm_adopt(sh, pt) end
		end,
		function()
			pending_menu_open = function() open_shop_adopt(sh, 1) end
		end,
	}
	show_native_menu(labels, acts, function() pending_menu_open = function() open_shop_adopt(sh, 1) end end)
end

open_shop_adopt = function(sh: PetShopDef, page: number)
	local list: { PetSpec } = {}
	for _, pt in ipairs(PET_CATALOG) do
		if pt.tier == sh.tier then table.insert(list, pt) end
	end
	local per_page = 9
	local total_pages = math.max(1, math.ceil(#list / per_page))
	local pg = math.clamp(page, 1, total_pages)
	local start_i = (pg - 1) * per_page + 1
	local end_i = math.min(#list, start_i + per_page - 1)
	if list[start_i] ~= nil then pet_prev_want = list[start_i] end

	local labels: { any } = {}
	local acts: { () -> () } = {}
	local page_specs: { PetSpec } = {}
	for i = start_i, end_i do
		local pt = list[i]
		table.insert(page_specs, pt)
		local tag = ""
		if pt.enclosure_req ~= nil and not has_any_enclosure(pt.enclosure_req) then tag = " [Needs Habitat]" end
		table.insert(labels, string.format("%s — %s%s", pt.name, Catalog.fmt_money(pt.price), tag))
		table.insert(acts, function()
			pet_prev_want = pt
			pending_menu_open = function() open_pet_confirm_adopt(sh, pt) end
		end)
	end
	adopt_page_specs = page_specs
	if total_pages > 1 then
		local nxt = (pg % total_pages) + 1
		table.insert(labels, string.format("Next Page (%d / %d)", nxt, total_pages))
		table.insert(acts, function() pending_menu_open = function() open_shop_adopt(sh, nxt) end end)
	end
	table.insert(labels, "Back")
	table.insert(acts, function() pending_menu_open = function() open_shop_root(sh) end end)
	show_native_menu(labels, acts, function() pending_menu_open = function() open_shop_root(sh) end end)
end

open_enclosure_pick_home = function(sh: PetShopDef, enc: EnclosureDef, page: number?)
	adopt_page_specs = nil
	local homes = owned_yard_residences()
	if #homes == 0 then
		hint("Owned Yard Home Required", "Buy a residence with a yard (e.g. Hamlet Cottage, Belville House, or Mansion) before building " .. enc.name .. ".", 6)
		play_snd("back")
		pending_menu_open = function() open_shop_enclosures(sh) end
		return
	end
	local per_page = 9
	local total_pages = math.max(1, math.ceil(#homes / per_page))
	local pg = math.clamp(page or 1, 1, total_pages)
	local start_i = (pg - 1) * per_page + 1
	local end_i = math.min(#homes, start_i + per_page - 1)
	local labels: { any } = {}
	local acts: { () -> () } = {}
	for i = start_i, end_i do
		local prop = homes[i]
		local already = built_enclosures[prop.id .. ":" .. enc.id] == true
		table.insert(labels, if already then (prop.name .. " [BUILT]") else (prop.name .. " — Build (" .. Catalog.fmt_money(enc.price) .. ")"))
		table.insert(acts, function()
			if already then
				hint(enc.name, "Already built in the yard of " .. prop.name .. ".", 4)
				pending_menu_open = function() open_shop_enclosures(sh) end
				return
			end
			local bucket = if pay_buckme then BUCKME else WALLET
			if charge_money(bucket, enc.price) then
				built_enclosures[prop.id .. ":" .. enc.id] = true
				save_state()
				hint("Habitat Built", enc.name .. " constructed on the private yard of " .. prop.name .. "!", 6)
				play_snd("select")
				pending_menu_open = function() open_shop_enclosures(sh) end
			else
				hint("Insufficient Funds", "Need " .. Catalog.fmt_money(enc.price) .. ".", 5)
				play_snd("back")
				pending_menu_open = function() open_enclosure_pick_home(sh, enc, pg) end
			end
		end)
	end
	if total_pages > 1 then
		local nxt = (pg % total_pages) + 1
		table.insert(labels, string.format("Next Page (%d / %d)", nxt, total_pages))
		table.insert(acts, function() pending_menu_open = function() open_enclosure_pick_home(sh, enc, nxt) end end)
	end
	table.insert(labels, "Back")
	table.insert(acts, function() pending_menu_open = function() open_shop_enclosures(sh) end end)
	show_native_menu(labels, acts, function() pending_menu_open = function() open_shop_enclosures(sh) end end)
end

open_shop_enclosures = function(sh: PetShopDef)
	adopt_page_specs = nil
	clear_pet_preview()
	local homes = owned_yard_residences()
	local labels: { any } = {}
	local acts: { () -> () } = {}
	for _, enc in ipairs(ENCLOSURES) do
		local has_e = has_any_enclosure(enc.id)
		local suffix = if has_e then " [BUILT]" elseif #homes == 0 then " [Buy Yard Home First]" else (" — " .. Catalog.fmt_money(enc.price))
		table.insert(labels, enc.name .. suffix)
		table.insert(acts, function()
			pending_menu_open = function() open_enclosure_pick_home(sh, enc, 1) end
		end)
	end
	table.insert(labels, "Back")
	table.insert(acts, function() pending_menu_open = function() open_shop_root(sh) end end)
	show_native_menu(labels, acts, function() pending_menu_open = function() open_shop_root(sh) end end)
end

open_shop_supplies = function(sh: PetShopDef)
	adopt_page_specs = nil
	clear_pet_preview()
	local labels: { any } = {
		string.format("Buy Gourmet Kibble (+5) — $120 [Have: %d]", food_kibble),
		string.format("Buy Prime Raw Meat (+5) — $350 [Have: %d]", food_meat),
	}
	local acts: { () -> () } = {
		function()
			local bucket = if pay_buckme then BUCKME else WALLET
			if charge_money(bucket, 120) then
				food_kibble += 5; save_state()
				hint("Supplies Bought", "Gourmet Kibble: " .. tostring(food_kibble) .. " meals.", 4)
				play_snd("select")
			else
				hint("Insufficient Funds", "Need $120.", 4); play_snd("back")
			end
			pending_menu_open = function() open_shop_supplies(sh) end
		end,
		function()
			local bucket = if pay_buckme then BUCKME else WALLET
			if charge_money(bucket, 350) then
				food_meat += 5; save_state()
				hint("Supplies Bought", "Prime Raw Meat: " .. tostring(food_meat) .. " meals.", 4)
				play_snd("select")
			else
				hint("Insufficient Funds", "Need $350.", 4); play_snd("back")
			end
			pending_menu_open = function() open_shop_supplies(sh) end
		end,
	}
	local max_pets = math.min(#owned_pets, 8)
	for i = 1, max_pets do
		local rec = owned_pets[i]
		local sp = PET_BY_ID[rec.spec_id]
		if sp ~= nil then
			local dname = pet_display_name(rec, sp)
			local is_act = (active_pet_uid == rec.uid and exists(pet_handle))
			table.insert(labels, string.format("Call %s (%d%% Hunger)%s", dname, math.floor(rec.hunger), if is_act then " [ACTIVE]" else ""))
			table.insert(acts, function()
				close_menu(false)
				summon_pet(rec)
				hint("Companion Called", dname .. " is joining you!", 5)
			end)
		end
	end
	table.insert(labels, "Back")
	table.insert(acts, function() pending_menu_open = function() open_shop_root(sh) end end)
	show_native_menu(labels, acts, function() pending_menu_open = function() open_shop_root(sh) end end)
end

open_shop_root = function(sh: PetShopDef)
	adopt_page_specs = nil
	clear_pet_preview()
	local labels: { any } = {
		if sh.tier == "exotic" then "Browse Big Exotics (Live 3D Showcase)" else "Adopt Companion (Live 3D Showcase)",
	}
	local acts: { () -> () } = {
		function() pending_menu_open = function() open_shop_adopt(sh, 1) end end,
	}
	if sh.tier == "exotic" then
		table.insert(labels, "Build Residence Enclosures (Owned Yards)")
		table.insert(acts, function() pending_menu_open = function() open_shop_enclosures(sh) end end)
	end
	table.insert(labels, string.format("Pet Food & Call Owned Pets (%d)", #owned_pets))
	table.insert(acts, function() pending_menu_open = function() open_shop_supplies(sh) end end)
	table.insert(labels, "Payment Account: " .. (if pay_buckme then "BuckMe Checking" else "Wallet Cash"))
	table.insert(acts, function()
		pay_buckme = not pay_buckme
		pending_menu_open = function() open_shop_root(sh) end
	end)
	show_native_menu(labels, acts, function() close_menu(true) end)
end

open_pet_tricks_menu = function()
	local rec = find_pet_rec(active_pet_uid)
	local sp = if rec then PET_BY_ID[rec.spec_id] else nil
	if rec == nil or sp == nil then close_menu(false); return end
	local labels: { any } = {
		"Trick: Sit",
		"Trick: Lie Down",
		"Trick: Speak / Howl",
		"Trick: Fetch",
		"Back",
	}
	local acts: { () -> () } = {
		function() close_menu(false); do_pet_trick(rec, sp, pet_handle, "sit") end,
		function() close_menu(false); do_pet_trick(rec, sp, pet_handle, "lie") end,
		function() close_menu(false); do_pet_trick(rec, sp, pet_handle, "speak") end,
		function() close_menu(false); do_pet_trick(rec, sp, pet_handle, "fetch") end,
		function() pending_menu_open = function() open_pet_care() end end,
	}
	show_native_menu(labels, acts, function() pending_menu_open = function() open_pet_care() end end)
end

open_pet_home_menu = function(page: number?)
	local rec = find_pet_rec(active_pet_uid)
	local sp = if rec then PET_BY_ID[rec.spec_id] else nil
	if rec == nil or sp == nil then close_menu(false); return end
	local homes = if sp.enclosure_req ~= nil then owned_yard_residences() else owned_residences()
	if #homes == 0 then
		hint("No Owned Residences", "Buy any house or mansion to assign " .. pet_display_name(rec, sp) .. " a permanent home.", 5)
		close_menu(false)
		return
	end
	local per_page = 9
	local total_pages = math.max(1, math.ceil(#homes / per_page))
	local pg = math.clamp(page or 1, 1, total_pages)
	local start_i = (pg - 1) * per_page + 1
	local end_i = math.min(#homes, start_i + per_page - 1)
	local labels: { any } = {}
	local acts: { () -> () } = {}
	for i = start_i, end_i do
		local hp = homes[i]
		local cur = (rec.home_prop_id == hp.id)
		table.insert(labels, hp.name .. (if cur then " [CURRENT HOME]" else ""))
		table.insert(acts, function()
			rec.home_prop_id = hp.id
			save_state()
			hint("Home Assigned", pet_display_name(rec, sp) .. " now lives at " .. hp.name .. ".", 5)
			close_menu(false)
		end)
	end
	if total_pages > 1 then
		local nxt = (pg % total_pages) + 1
		table.insert(labels, string.format("Next Page (%d / %d)", nxt, total_pages))
		table.insert(acts, function() pending_menu_open = function() open_pet_home_menu(nxt) end end)
	end
	table.insert(labels, "Back")
	table.insert(acts, function() pending_menu_open = function() open_pet_care() end end)
	show_native_menu(labels, acts, function() pending_menu_open = function() open_pet_care() end end)
end

local function open_shop(sh: PetShopDef, _start_tab: number?)
	if menu_mode ~= "" or is_list_open() or Cinematics.is_active() or G.is_other_ui_active("leonida_pets") then return end
	if not G.ui_acquire("leonida_pets", "list") then return end
	cur_shop = sh
	menu_mode = "shop"
	Talk.speak(npc_handles[sh.id], sh.npc_name, sh.voice_pack, "greet", sh.greeting, 5200)
	open_shop_root(sh)
end

open_pet_care = function()
	local rec = find_pet_rec(active_pet_uid)
	local sp = if rec then PET_BY_ID[rec.spec_id] else nil
	if rec == nil or sp == nil then return end
	if is_list_open() or Cinematics.is_active() or (menu_mode == "" and G.is_other_ui_active("leonida_pets")) then return end
	if menu_mode == "" and not G.ui_acquire("leonida_pets", "list") then return end
	menu_mode = "pet_care"

	local nm = pet_display_name(rec, sp)
	local food_have = if sp.food_kind == "meat" then food_meat else food_kibble
	local food_name = if sp.food_kind == "meat" then "Raw Meat" else "Kibble"

	local labels: { any } = {
		string.format("Pet & Praise %s (Bond %d%%)", nm, math.floor(rec.bond)),
		string.format("Feed %s (%d left · Hunger %d%%)", food_name, food_have, math.floor(rec.hunger)),
		"Mode: " .. string.upper(pet_mode) .. " (Switch)",
		"Tricks: Sit / Lie Down / Speak / Fetch",
		"Vehicle Ride-Along: " .. (if cfg.ride_in_vehicles then "ON" else "OFF"),
		"Rename: " .. nm,
		"Cycle Coat / Appearance",
		"Assign Home Residence",
	}
	local acts: { () -> () } = {
		function() close_menu(false); do_pet_praise(rec, sp, pet_handle) end,
		function() close_menu(false); do_pet_feed(rec, sp, pet_handle) end,
		function()
			pet_mode = if pet_mode == "follow" then "stay" elseif pet_mode == "stay" then "guard" else "follow"
			if exists(pet_handle) then
				if pet_mode == "stay" then ncall("TASK::CLEAR_PED_TASKS", "h->", pet_handle)
				elseif pet_mode == "follow" then
					local p = ncall("PLAYER::PLAYER_PED_ID", "->h")
					if exists(p) then command_follow(pet_handle :: string, p) end
				end
			end
			hint(nm, "Behavior: " .. string.upper(pet_mode), 3)
			close_menu(false)
		end,
		function() pending_menu_open = function() open_pet_tricks_menu() end end,
		function()
			cfg.ride_in_vehicles = not cfg.ride_in_vehicles
			save_state()
			hint("Ride-Along", if cfg.ride_in_vehicles then "Enabled" else "Disabled", 3)
			close_menu(false)
		end,
		function()
			local cur_i = 0
			for i, pnm in ipairs(PET_NAMES) do
				if pnm == rec.custom_name then cur_i = i; break end
			end
			rec.custom_name = PET_NAMES[(cur_i % #PET_NAMES) + 1]
			save_state()
			if exists(pet_handle) then register_active_pet_focus(rec, sp, pet_handle :: string) end
			hint("Renamed Companion", "Now named " .. tostring(rec.custom_name), 4)
			close_menu(false)
		end,
		function()
			local next_c = ((rec.coat_idx or 0) + 1) % 6
			rec.coat_idx = next_c
			if exists(pet_handle) then
				ncall("PED::_SET_PRESET_OUTFIT_FOR_PED", "h,u32->b", pet_handle, next_c)
			end
			save_state()
			hint(nm, "Updated coat variation.", 3)
			close_menu(false)
		end,
		function() pending_menu_open = function() open_pet_home_menu() end end,
	}
	if sp.can_fight then
		table.insert(labels, "Defend / Attack Nearest Threat")
		table.insert(acts, function()
			close_menu(false)
			local player = ncall("PLAYER::PLAYER_PED_ID", "->h")
			if exists(player) and exists(pet_handle) then
				local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", player, true)
				if px and py and pz then
					local foe = find_nearest_hostile(px, py, pz, player)
					if foe ~= nil then
						command_attack(pet_handle :: string, sp, foe)
						hint(nm, "Charging hostile target!", 4)
					else
						hint(nm, "No active hostile targets nearby.", 3)
					end
				end
			end
		end)
	end
	table.insert(labels, "Send Home to Residence")
	table.insert(acts, function()
		active_pet_uid = nil
		despawn_active_pet()
		save_state()
		close_menu(false)
		hint("Companion Returned", nm .. " is resting at your residence.", 5)
	end)
	show_native_menu(labels, acts, function() close_menu(false) end)
end

local function register_pet_shop_focus(s: PetShopDef, ped: string)
	Focus.register({
		id = "petshop_" .. s.id,
		entity = ped,
		name = s.npc_name,
		role = s.short,
		max_dist = 4.5,
		is_animal = false,
		actions = function()
			return {
				{
					label = if s.tier == "exotic" then "Browse Exotics & Enclosures" else "Adopt Companion & Supplies",
					on_press = function() open_shop(s, 1) end,
				},
				{
					label = "Talk to " .. s.npc_name,
					on_press = function()
						local ch = ncall("CLOCK::GET_CLOCK_HOURS", "->i32") or 12
						local rain = (ncall("MISC::GET_RAIN_LEVEL", "->f32") or 0) > 0.15
						local active_rec = find_pet_rec(active_pet_uid)
						local active_sp = if active_rec then PET_BY_ID[active_rec.spec_id] else nil
						local story = Dialogue.next_story(s.id, {
							protagonist = Talk.get_protagonist(),
							hour = ch, raining = rain,
							owned_pets = #owned_pets,
							active_pet_name = if (active_rec and active_sp) then pet_display_name(active_rec, active_sp) else nil,
						})
						Talk.play_conversation(npc_handles[s.id], s.npc_name, s.voice_pack, story)
					end,
				},
			}
		end,
	})
end

-- External Events (Phone Realty App enclosure building + Pause/F11 settings!)
vise.events.on("leonida_pets:config_set", function(p: any)
	if type(p) ~= "table" then return end
	if p.key == "pet_hunger" and type(p.value) == "boolean" then cfg.hunger_enabled = p.value; save_state()
	elseif p.key == "pet_combat" and type(p.value) == "boolean" then cfg.combat_enabled = p.value; save_state() end
end)

vise.events.on("leonida:build_enclosure_remote", function(p: any)
	if type(p) ~= "table" or type(p.enc_id) ~= "string" then return end
	local enc = ENC_BY_ID[p.enc_id]
	if enc == nil then return end
	local owned_yards = owned_yard_residences()
	if #owned_yards == 0 then
		hint("Owned Yard Home Required", "Buy a residence with a yard first before building " .. enc.name .. ".", 6)
		return
	end
	local hid = if type(p.prop_id) == "string" and owned_homes_map[p.prop_id] then p.prop_id else owned_yards[1].id
	local target_prop = prop_by_id(hid)
	if target_prop == nil or not target_prop.has_yard then
		hid = owned_yards[1].id
		target_prop = owned_yards[1]
	end
	if built_enclosures[hid .. ":" .. enc.id] then
		hint("Enclosure Ready", enc.name .. " is already built at " .. (if target_prop then target_prop.name else hid) .. ".", 5)
		return
	end
	if charge_money(BUCKME, enc.price) then
		built_enclosures[hid .. ":" .. enc.id] = true
		save_state()
		hint("Residence Upgraded", "Built " .. enc.name .. " on the private yard of " .. (if target_prop then target_prop.name else hid) .. "!", 6)
	else
		hint("Insufficient Funds", "Need " .. Catalog.fmt_money(enc.price) .. " in BuckMe Checking.", 5)
	end
end)

-- Decay pet hunger when player sleeps so neglected pets realistically get hungry/starve!
vise.events.on("leonida:slept", function(p: any)
	if not cfg.hunger_enabled then return end
	local hrs = if type(p) == "table" and type(p.hours) == "number" then p.hours else 8
	local drop = math.max(1, hrs) * 4.5
	local lost_names: { string } = {}
	for i = #owned_pets, 1, -1 do
		local rec = owned_pets[i]
		local sp = PET_BY_ID[rec.spec_id]
		local prop = prop_by_id(rec.home_prop_id)
		rec.hunger = math.max(0, rec.hunger - drop)
		if rec.hunger <= 0 then
			rec.starve_s = (rec.starve_s or 0) + hrs * 18.0
			if rec.uid ~= active_pet_uid and (rec.starve_s or 0) >= 180.0 then
				if sp ~= nil then
					local nm = pet_display_name(rec, sp)
					local trapped = (prop == nil) or (prop.has_yard == false) or (sp.enclosure_req ~= nil)
					local reason = if trapped then (nm .. " starved indoors/in its enclosure") else (nm .. " ran away looking for food")
					table.insert(lost_names, reason)
				end
				table.remove(owned_pets, i)
			end
		end
	end
	save_state()
	if #lost_names > 0 then
		hint("Unfed Companion Lost", table.concat(lost_names, "; ") .. ".", 8)
	end
end)

vise.events.on("leonida:request_pets", function()
	pcall(vise.events.emit, "leonida:pets_state", {
		pets = owned_pets, enclosures = built_enclosures,
		kibble = food_kibble, meat = food_meat, active_uid = active_pet_uid,
	})
end)

-- Main Tick
local boot_s = 0.0

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	boot_s += step
	if not vise.native.available() then return end
	if not G.is_story_mode() then return end

	if ok_gui and type(GameUI) == "table" and type(GameUI.update) == "function" then
		pcall(GameUI.update)
	end
	if boot_s > 4.0 then ensure_blips() end
	npc_cast:tick(step)
	home_pet_cast:tick(step)
	shop_pet_cast:tick(step)
	tick_shop_ambient_jobs(step)
	pet_prev_cast:tick(step)
	Talk.tick(step)
	Cinematics.tick(step)
	local do_tether = (math.floor(boot_s * 0.4) ~= math.floor((boot_s - step) * 0.4))

	-- Advance pending native GameUI.menu submenu transitions & live-scroll 3D pet showcase swap!
	if pending_menu_open ~= nil and not is_list_open() then
		local fn = pending_menu_open
		pending_menu_open = nil
		fn()
	end
	if menu_mode == "shop" and cur_shop ~= nil then
		if adopt_page_specs ~= nil and is_list_open() and ok_lm and type(ListMenu) == "table" and type(ListMenu.highlighted) == "function" then
			local hi = ListMenu.highlighted()
			local h_spec = adopt_page_specs[hi]
			if h_spec ~= nil and h_spec ~= pet_prev_want then
				pet_prev_want = h_spec
			end
		end
		if pet_prev_want ~= nil then
			update_pet_preview(step, cur_shop :: PetShopDef, pet_prev_want)
		end
	else
		adopt_page_specs = nil
	end

	-- Advance pending patting animation (and cleanly release anim dict after playback!)
	if pending_pat ~= nil then
		local pp = pending_pat
		pp.t += step
		if ncall("STREAMING::HAS_ANIM_DICT_LOADED", "u32->b", pp.dict) == true then
			local pl = ncall("PLAYER::PLAYER_PED_ID", "->h")
			if exists(pl) then play_scripted_anim_pet(pl :: string, pp.dict, PAT_CLIP_PLAYER, 2200) end
			if pp.is_dom and exists(pp.pet) then play_scripted_anim_pet(pp.pet :: string, pp.dict, PAT_CLIP_ANIMAL, 2200) end
			ncall("STREAMING::REMOVE_ANIM_DICT", "u32->", pp.dict)
			pending_pat = nil
		elseif pp.t >= 0.9 then
			ncall("STREAMING::REMOVE_ANIM_DICT", "u32->", pp.dict)
			pending_pat = nil
		end
	end

	-- Advance active Fetch trick state machine
	if fetch_seq ~= nil then
		local f = fetch_seq
		f.t += step
		if not exists(f.pet) or f.t >= 18.0 then
			stop_fetch_seq()
		else
			if f.phase == "spawn" and f.req_id ~= nil then
				local ok, st_code, handle = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", f.req_id)
				if ok and st_code == 2 and exists(handle) then
					f.ball = handle :: string
					ncall("VISE::_CREATE_RELEASE", "u32->b", f.req_id)
					ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", FETCH_PROP)
					f.req_id = nil
					ncall("OBJECT::PLACE_OBJECT_ON_GROUND_PROPERLY", "h,b,b->b", f.ball, false, false)
					f.phase = "to_ball"
				elseif (ok and (st_code == 0 or st_code == 3)) or f.t > 2.5 then
					ncall("VISE::_CREATE_RELEASE", "u32->b", f.req_id)
					ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", FETCH_PROP)
					f.req_id = nil
					f.phase = "to_ball"
				end
			elseif f.phase == "to_ball" then
				local ax, ay = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", f.pet, true)
				if (ax and ay and dist2d(ax, ay, f.bx, f.by) < 1.9) or f.t >= 7.5 then
					if f.ball ~= nil and exists(f.ball) then
						Cleanup.delete_object(f.ball)
						f.ball = nil
					end
					f.phase = "return"
					f.t = 0.0
					local pl = ncall("PLAYER::PLAYER_PED_ID", "->h")
					if exists(pl) then command_follow(f.pet, pl :: string) end
				end
			elseif f.phase == "return" then
				local pl = ncall("PLAYER::PLAYER_PED_ID", "->h")
				local ax, ay = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", f.pet, true)
				local px0, py0 = if exists(pl) then ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", pl, true) else nil, nil
				if (ax and ay and px0 and py0 and dist2d(ax, ay, px0, py0) < 2.8) or f.t >= 7.5 then
					f.rec.bond = math.min(100, f.rec.bond + 6)
					save_state()
					hint(pet_display_name(f.rec, f.sp), pet_display_name(f.rec, f.sp) .. " brought it right back! (+Bond)", 4)
					play_snd("select")
					stop_fetch_seq()
				end
			end
		end
	end

	-- 1. Handle active pet spawn job
	if pet_spawn_job ~= nil then
		local j = pet_spawn_job
		j.waited += step
		-- Same-species animals may stand next to one another. Only bind
		-- the exact handle created by this request, including after retries.
		if j.request == nil then
			if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", j.spec.model) == true then
				local request = ncall("VISE::_CREATE_PED_TRACKED", "u64,v3,f32->u32", j.spec.model, j.x, j.y, j.z, 0.0)
				if type(request) == "number" and request > 0 then
					j.request = request
					j.waited = 0
				else
					release_pet_request()
				end
			elseif j.waited > 6.0 then
				release_pet_request()
			end
		else
			local ok, status, found = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", j.request)
			if ok and status == 2 and exists(found) then
				release_pet_request()
				pet_handle = found
				ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", found, true, true)
				configure_loyal_pet(found, j.spec, true)
				if j.rec.coat_idx ~= nil then
					ncall("PED::_SET_PRESET_OUTFIT_FOR_PED", "h,u32->b", found, j.rec.coat_idx)
				end
				register_active_pet_focus(j.rec, j.spec, found)
				local player = ncall("PLAYER::PLAYER_PED_ID", "->h")
				if adopt_cin_pending ~= nil and adopt_cin_pending.uid == j.rec.uid then
					local cin = adopt_cin_pending
					adopt_cin_pending = nil
					Cinematics.play_pet_adoption(found, cin.is_domestic, function()
						local p2 = ncall("PLAYER::PLAYER_PED_ID", "->h")
						if pet_handle ~= found or not exists(found) then return end
						if exists(p2) then command_follow(found, p2) end
						hint("Companion Adopted", (cin.name or pet_display_name(j.rec, j.spec)) .. " is now at your side! Focus (LT / Right-Click) to pet, feed, or command.", 6)
					end)
				elseif exists(player) then
					command_follow(found, player)
				end
			elseif (ok and (status == 0 or status == 3)) or j.waited >= 6.0 then
				release_pet_request()
			end
		end
	end

	-- 2. Passive Hunger Decay across ALL Home Pets (even when NO active pet is currently spawned!)
	if cfg.hunger_enabled and #owned_pets > 0 then
		for _, other in ipairs(owned_pets) do
			if other.uid ~= active_pet_uid then
				other.hunger = math.max(0, other.hunger - step * 0.010)
			end
		end
	end

	-- 2a. Active Companion AI, Hunger, Combat Defense & Live Map Blip
	local player = ncall("PLAYER::PLAYER_PED_ID", "->h")
	local px, py, pz = nil, nil, nil
	if exists(player) then px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", player, true) end

	if pet_handle ~= nil then
		local ex = exists(pet_handle)
		if ex and ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", pet_handle, false) == true then
			local rec = find_pet_rec(active_pet_uid)
			local sp = if rec then PET_BY_ID[rec.spec_id] else nil
			local was_starving = (rec ~= nil and cfg.hunger_enabled and rec.hunger <= 0.1)
			Focus.unregister("active_pet")
			clear_pet_blip()
			pet_handle = nil
			pet_fleeing = false
			pet_trapped_starving = false
			pet_riding_veh = nil
			if was_starving and rec ~= nil then
				local nm = if sp then pet_display_name(rec, sp) else "Your pet"
				remove_owned_pet_by_uid(rec.uid)
				hint(nm .. " Died of Starvation", nm .. " was left unfed too long and did not survive.", 8)
			else
				active_pet_uid = nil
				save_state()
				if sp ~= nil and rec ~= nil then
					local nm = pet_display_name(rec, sp)
					hint(nm .. " Returned Home", nm .. " was injured and retreated safely to your residence.", 6)
				end
			end
		elseif not ex then
			local rec = find_pet_rec(active_pet_uid)
			local sp = if rec then PET_BY_ID[rec.spec_id] else nil
			Focus.unregister("active_pet")
			clear_pet_blip()
			pet_handle = nil
			pet_riding_veh = nil
			if pet_fleeing and rec ~= nil then
				local nm = if sp then pet_display_name(rec, sp) else "Your pet"
				pet_fleeing = false
				pet_trapped_starving = false
				remove_owned_pet_by_uid(rec.uid)
				hint(nm .. " Ran Away!", nm .. " escaped into Leonida after being left unfed.", 8)
			else
				respawn_cd = 1.8
			end
		elseif px and py and pz then
			local rec = find_pet_rec(active_pet_uid)
			local sp = if rec then PET_BY_ID[rec.spec_id] else nil
			if rec ~= nil and sp ~= nil then
				local nm = pet_display_name(rec, sp)
				-- Passive hunger decay for active companion
				if cfg.hunger_enabled then
					rec.hunger = math.max(0, rec.hunger - step * 0.025)
					if rec.hunger < 25 and not hunger_warned then
						hunger_warned = true
						hint(nm .. " is Hungry", "Focus on " .. nm .. " (LT / Right-Click) to feed before it starves!", 6)
					elseif rec.hunger < 8 and not hunger_crit_warned then
						hunger_crit_warned = true
						hint(nm .. " is Starving!", "Feed " .. nm .. " immediately or it will flee or die!", 7)
					end

					-- STARVATION CONSEQUENCE: Flee if physically free to escape, or die if trapped!
					if rec.hunger <= 0 then
						local ax, ay, az = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", pet_handle, true)
						local int_id = ncall("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", pet_handle) or 0
						local trapped_now = (type(int_id) == "number" and int_id ~= 0)

						if not pet_fleeing and not pet_trapped_starving then
							if trapped_now then
								pet_trapped_starving = true
								hint(nm .. " is Trapped & Starving!", nm .. " cannot escape and is losing health fast!", 7)
							else
								-- Untether & make animal actively try to run away from player!
								pet_fleeing = true
								pet_flee_t = 0.0
								pet_flee_start_x, pet_flee_start_y = ax or px, ay or py
								ncall("PED::REMOVE_PED_FROM_GROUP", "h->", pet_handle)
								ncall("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", pet_handle, 222, false)
								ncall("FLOCK::_ALLOW_ANIMAL_WILD_BEHAVIOUR", "h,i32->", pet_handle, 1)
								ncall("TASK::TASK_FLEE_PED", "h,h,i32,u64->", pet_handle, player, 0, 0)
								hint(nm .. " is Running Away!", "Left unfed too long! Catch up and feed " .. nm .. " before it escapes!", 8)
							end
						elseif pet_fleeing and ax and ay then
							pet_flee_t += step
							local d_from_player = dist2d(px, py, ax, ay)
							local moved_d = dist2d(pet_flee_start_x, pet_flee_start_y, ax, ay)
							if d_from_player >= 85.0 then
								-- Permanently escaped into Leonida!
								Focus.unregister("active_pet")
								clear_pet_blip()
								ncall("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", buffer.fromstring(pet_handle :: string))
								pet_handle = nil
								pet_fleeing = false
								remove_owned_pet_by_uid(rec.uid)
								hint(nm .. " Escaped!", nm .. " ran away into Leonida because it was never fed.", 8)
							elseif pet_flee_t > 18.0 and moved_d < 4.0 then
								-- Physically boxed in / stuck behind fence or closed door -> starves to death!
								pet_fleeing = false
								pet_trapped_starving = true
								hint(nm .. " Cannot Escape!", nm .. " is trapped and dying of starvation!", 7)
							end
						end

						if pet_trapped_starving and exists(pet_handle) then
							rec.starve_s = (rec.starve_s or 0) + step
							if rec.starve_s >= 1.0 then
								rec.starve_s -= 1.0
								local cur_hp = ncall("ENTITY::GET_ENTITY_HEALTH", "h->i32", pet_handle) or 100
								local next_hp = math.max(0, (if type(cur_hp) == "number" then cur_hp else 100) - 18)
								ncall("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", pet_handle, next_hp, NO_ENTITY, false, false)
							end
						end
					end
				end

				-- Vehicle Ride-Along for Small & Medium Companions (when not fleeing/starving!)
				if pet_handle ~= nil and exists(pet_handle) and not pet_fleeing and not pet_trapped_starving and cfg.ride_in_vehicles and sp.size ~= "big" then
					local p_in_veh = ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", player, false) == true
					local p_veh: string? = if p_in_veh then ncall("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", player, false) else nil
					if p_in_veh and exists(p_veh) then
						local pet_in = ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", pet_handle, false) == true
						if not pet_in and pet_mode == "follow" then
							local max_p = ncall("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS", "h->i32", p_veh) or 0
							if type(max_p) == "number" and max_p >= 1 then
								for seat = 0, math.min(max_p - 1, 3) do
									if ncall("VEHICLE::IS_VEHICLE_SEAT_FREE", "h,i32->b", p_veh, seat) == true then
										ncall("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", pet_handle, p_veh, seat)
										pet_riding_veh = p_veh
										break
									end
								end
							end
						end
					elseif pet_riding_veh ~= nil then
						-- Player exited vehicle -> animated vehicle exit via binary-verified 6-arg TASK_LEAVE_VEHICLE (zero teleport!)
						local pet_in = ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", pet_handle, false) == true
						if pet_in and exists(pet_riding_veh) then
							ncall("TASK::TASK_LEAVE_VEHICLE", "h,h,i32,h,u64,i32->", pet_handle, pet_riding_veh, 0, NO_ENTITY, 0, 0)
						end
						pet_riding_veh = nil
					end
				end

				ai_t -= step
				if ai_t <= 0 and pet_handle ~= nil and exists(pet_handle) then
					ai_t = 1.25
					register_active_pet_focus(rec, sp, pet_handle :: string)
					local ax, ay, az = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", pet_handle, true)
					if ax and ay and az then
						clear_pet_blip()
						pet_blip = Icons.add_blip("pet_active", ax, ay, az, "Pet: " .. nm)
						if pet_fleeing then
							ncall("TASK::TASK_FLEE_PED", "h,h,i32,u64->", pet_handle, player, 0, 0)
						elseif not pet_trapped_starving and pet_riding_veh == nil then
							local d = dist2d(px, py, ax, ay)
							local fighting = false
							if cfg.combat_enabled and sp.can_fight and rec.hunger > 10 then
								local foe = find_nearest_hostile(px, py, pz, player)
								if foe ~= nil then
									command_attack(pet_handle :: string, sp, foe)
									fighting = true
								end
							end
							if not fighting and pet_mode == "follow" then
								if d > 55.0 then
									local ph = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", player) or 0.0
									ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", pet_handle, px - math.sin(ph) * 2.5, py + math.cos(ph) * 2.5, pz + 0.3, false, false, false, 0)
									command_follow(pet_handle :: string, player)
								elseif d > 4.5 then
									command_follow(pet_handle :: string, player)
								end
							end
						end
					end
				end
			end
		end
	elseif active_pet_uid ~= nil and pet_spawn_job == nil and pet_mode == "follow" and boot_s > 2.5 and px and py and pz then
		respawn_cd -= step
		if respawn_cd <= 0 then
			local in_veh = ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", player, false) == true
			if not in_veh then
				local rec = find_pet_rec(active_pet_uid)
				if rec ~= nil then
					summon_pet(rec)
					respawn_cd = 4.0
				else
					active_pet_uid = nil
				end
			else
				respawn_cd = 1.5
			end
		end
	end

	-- 2b. Wild / Stray Domestic Dog & Cat Adoption via Native Focus (LT / RMB + 1x Kibble!)
	if menu_mode == "" and px and py and pz then
		stray_scan_t -= step
		if stray_scan_t <= 0 then
			stray_scan_t = 1.0
			local best_s: string? = nil
			local best_sp: PetSpec? = nil
			local best_d2 = 6.5 * 6.5
			for _, ph_e in ipairs(World.get_all_peds(90)) do
				if exists(ph_e) and ph_e ~= player and ph_e ~= pet_handle and ph_e ~= pet_prev_ent and not shop_ambient_set[ph_e] then
					local is_home = false
					for _, hh in pairs(home_pet_handles) do if hh == ph_e then is_home = true; break end end
					if not is_home and ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", ph_e, false) ~= true then
						local mdl = tostring(ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", ph_e) or "")
						local sp = DOMESTIC_MODEL_TO_SPEC[string.upper(mdl)]
						if sp ~= nil then
							local sx, sy, sz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ph_e, true)
							if sx and sy and sz and math.abs(sz - pz) < 3.0 then
								local d2 = (sx - px) * (sx - px) + (sy - py) * (sy - py)
								if d2 < best_d2 then best_d2 = d2; best_s = ph_e; best_sp = sp end
							end
						end
					end
				end
			end
			if best_s ~= nil and best_sp ~= nil then
				stray_focus_ent = best_s
				stray_focus_spec = best_sp
				local stray_h = best_s :: string
				local stray_sp = best_sp :: PetSpec
				Focus.register({
					id = "stray_pet",
					entity = stray_h,
					name = "Stray " .. stray_sp.name,
					role = "Wild Stray",
					max_dist = 4.2,
					min_dot = 0.90,
					is_animal = true,
					keep_native_pet = true,
					actions = function()
						return {
							{
								label = if food_kibble > 0 then string.format("Adopt Stray (%d Kibble)", food_kibble) else "Need Kibble to Adopt",
								enabled = food_kibble > 0,
								on_press = function()
									if food_kibble <= 0 or not exists(stray_h) then return end
									food_kibble -= 1
									Focus.unregister("stray_pet")
									stray_focus_ent = nil
									local rec: OwnedPet = {
										uid = "p" .. tostring(pet_seq),
										spec_id = stray_sp.id,
										home_prop_id = default_pet_home_id(),
										hunger = 100,
										bond = 35,
										custom_name = PET_NAMES[(pet_seq % #PET_NAMES) + 1],
									}
									pet_seq += 1
									table.insert(owned_pets, rec)
									despawn_active_pet()
									active_pet_uid = rec.uid
									pet_handle = stray_h
									pet_mode = "follow"
									configure_loyal_pet(stray_h, stray_sp, true)
									register_active_pet_focus(rec, stray_sp, stray_h)
									local pl = ncall("PLAYER::PLAYER_PED_ID", "->h")
									if exists(pl) then command_follow(stray_h, pl) end
									save_state()
									play_snd("select")
									hint("Stray Adopted!", tostring(rec.custom_name) .. " (" .. stray_sp.name .. ") is now your loyal companion!", 6)
								end,
							},
						}
					end,
				})
			elseif stray_focus_ent ~= nil then
				Focus.unregister("stray_pet")
				stray_focus_ent = nil
				stray_focus_spec = nil
			end
		end
	end

	-- 3. Pet Shop NPCs (with adopt_existing probe + living multi-step routines!) + Discovery + Yard Enclosures
	if menu_mode == "" and px and py and pz then
		for _, s in ipairs(PET_SHOPS) do
			local d = dist2d(px, py, s.x, s.y)
			if d < 22.0 and not pet_disc_fired then
				pet_disc_fired = true
				pcall(vise.events.emit, "vicefix:discovery", {
					id = "vicefix_pets_sanctuary",
					kicker = "FIRST DISCOVERY  ·  COMPANIONS",
					title = "PETS & EXOTIC SANCTUARY",
					body = "Focus on handlers with LT / RMB to adopt domestic companions or exotic guardians (panthers, tigers, bears & gators). Build reinforced habitats on owned yard homes, teach 4 animated tricks, and keep pets fed!",
					footer = "19 SPECIES  ·  OWNED YARD ENCLOSURES  ·  LIVE 3D SHOWCASE",
					look_at = { x = s.x, y = s.y, z = s.z },
				})
			end
			if d < 65.0 then
				Talk.ensure_venue_props("petshop_" .. s.id, PET_SHOP_KITS[s.id], s.x, s.y, s.z, s.h)
				if not shop_ambient_started[s.id] then
					local specs = SHOP_AMBIENT_SPECS[s.id]
					local base_gz = local_ground_z(s.x, s.y, s.z)
					if specs ~= nil and base_gz ~= nil then
						shop_ambient_started[s.id] = true
						shop_ambient_handles[s.id] = {}
						local fx, fy = -math.sin(s.h), math.cos(s.h)
						local rx, ry = math.cos(s.h), math.sin(s.h)
						local sid = s.id
						for _, ap in ipairs(specs) do
							local ax = s.x + fx * ap.fwd + rx * ap.right
							local ay = s.y + fy * ap.fwd + ry * ap.right
							local az = local_ground_z(ax, ay, base_gz) or base_gz
							local ah = s.h + ap.dh
							ncall("STREAMING::REQUEST_MODEL", "u64->", ap.model)
							table.insert(shop_ambient_jobs, {
								sid = sid, model = ap.model, x = ax, y = ay, z = az, h = ah,
								scen = ap.scen, req = nil, waited = 0.0,
							})
						end
					end
				end
			elseif d > 105.0 then
				Talk.release_venue_props("petshop_" .. s.id)
				if shop_ambient_started[s.id] then
					shop_ambient_started[s.id] = nil
					local hl = shop_ambient_handles[s.id]
					shop_ambient_handles[s.id] = nil
					if hl ~= nil then
						for _, h in ipairs(hl) do
							shop_ambient_set[h] = nil
							if exists(h) then Cleanup.delete_ped(h) end
						end
					end
				end
			end
			if d < 65.0 and not npc_spawned[s.id] then
				local existing = Talk.find_existing_venue_npc("petshop_" .. s.id, s.x, s.y, s.z, 6.0, npc_handles)
				if existing ~= nil then
					npc_spawned[s.id] = true
					npc_handles[s.id] = existing
					register_pet_shop_focus(s, existing)
				else
					npc_wait_t[s.id] = (npc_wait_t[s.id] or 0.0) + step
					local gz = local_ground_z(s.x, s.y, s.z)
					if (gz ~= nil and npc_wait_t[s.id] >= 1.5) or (d < 40.0 and npc_wait_t[s.id] >= 2.0) then
						local spawn_z = gz or s.z
						npc_spawned[s.id] = true
						local request = (clerk_request[s.id] or 0) + 1
						clerk_request[s.id] = request
						npc_cast:spawn_async({
							model = s.npc_model, x = s.x, y = s.y, z = spawn_z, heading = s.h,
							snap_ground = false, invincible = true, block_non_temp_events = true,
							mission_entity = true, behavior = "none", tag = s.id,
						}, function(p2, _err)
							if clerk_request[s.id] ~= request then
								if p2 and exists(p2) then npc_cast:delete(p2) end
								return
							end
							if p2 ~= nil and exists(p2) then
								npc_handles[s.id] = p2
								Talk.setup_living_npc(p2, s.npc_scenario, s.h)
								register_pet_shop_focus(s, p2)
							else
								npc_spawned[s.id] = false
							end
						end)
					end
				end
			elseif d >= 85.0 or (npc_handles[s.id] ~= nil and not exists(npc_handles[s.id])) then
				if npc_spawned[s.id] then
					clerk_request[s.id] = (clerk_request[s.id] or 0) + 1
					Focus.unregister("petshop_" .. s.id)
					Talk.release_venue_staff("petshop_" .. s.id, npc_cast, npc_handles[s.id])
					npc_handles[s.id] = nil
					npc_spawned[s.id] = false
				end
				npc_wait_t[s.id] = 0.0
			elseif do_tether and d < 60.0 and npc_handles[s.id] ~= nil then
				local gz = local_ground_z(s.x, s.y, s.z) or s.z
				Talk.maintain_living_npc(npc_handles[s.id], s.x, s.y, gz, s.h, s.npc_scenario, PET_PATROL)
				register_pet_shop_focus(s, npc_handles[s.id])
			end
		end
		tick_world_enclosures_and_home_pets(step, px, py)
	end

	Focus.tick(step, menu_mode ~= "" or is_list_open() or Cinematics.is_active())
	UI.tick(step)
end)

vise.on_unload(function(reason: string)
	if reason == "shutdown" then return end
	pcall(stop_fetch_seq)
	pcall(Focus.clear_all)
	pcall(Cinematics.stop)
	pcall(close_menu, false)
	pcall(clear_pet_preview)
	for _, s in ipairs(PET_SHOPS) do
		pcall(Talk.release_adopted_npc, "petshop_" .. s.id, npc_handles[s.id])
		pcall(Talk.release_venue_props, "petshop_" .. s.id)
	end
	pcall(despawn_active_pet)
	pcall(cleanup_all_enclosures)
	pcall(clear_blips)
	for sid, hl in pairs(shop_ambient_handles) do
		shop_ambient_started[sid] = nil
		for _, h in ipairs(hl) do
			shop_ambient_set[h] = nil
			if exists(h) then pcall(Cleanup.delete_ped, h) end
		end
	end
	table.clear(shop_ambient_handles)
	for _, j in ipairs(shop_ambient_jobs) do
		if j.req ~= nil then pcall(ncall, "VISE::_CREATE_RELEASE", "u32->b", j.req) end
		pcall(ncall, "STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.model)
	end
	table.clear(shop_ambient_jobs)
	pcall(function() npc_cast:cleanup() end)
	pcall(function() home_pet_cast:cleanup() end)
	pcall(function() shop_pet_cast:cleanup() end)
	pcall(function() pet_prev_cast:cleanup() end)
end)
