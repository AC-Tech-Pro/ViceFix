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

local ok_gui, GameUI = pcall(function()
	return require("game_ui")
end)

local WALLET = 0x96F2DE61
local BUCKME = 0x545AA73A
local NO_ENTITY = string.rep("\0", 16)
local PET_REL_HASH = vise.joaat("LEONIDA_COMPANION_PET")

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
		enclosure_req = "stable", food_kind = "kibble", can_fight = false, price = 18500, model = "0xD408A41533BD716D", hp = 480, -- vise-validate: model-hash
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
		-- Open oceanfront park lawn beside Y Hotel (zero streetlamps or palm trunks blocking 3D showcase/cinematic!)
		x = 1941.00, y = 1521.00, z = 3.70, h = 4.71,
	},
	{
		id = "pet_pep_vet",
		name = "PET PEP VETERINARY & ADOPTION",
		short = "Pet Pep Vet",
		tier = "domestic",
		icon = "pet_shop",
		npc_name = "Dr. Sofia",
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

local CAMERA_TYPE = vise.joaat("DEFAULT_SCRIPTED_CAMERA")
local ROT_ZYX = 2
local pet_prev_cam: number? = nil
local pet_prev_angle = 0.0
local pet_prev_ent: string? = nil
local pet_prev_spec_id: string? = nil
local pet_prev_want: PetSpec? = nil
local pet_prev_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })
local adopt_cin_pending: { is_domestic: boolean, name: string? }? = nil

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

local function play_snd(name: string)
	if UI.hooks.sound then pcall(UI.hooks.sound, name) end
end

local function hint(title: string, body: string, sec: number?)
	if ok_gui and type(GameUI) == "table" and type(GameUI.hint) == "function" then
		pcall(GameUI.hint, title, body, sec or 6)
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

local function has_any_enclosure(enc_id: string): (boolean, string?)
	for _, prop in ipairs(Catalog.PROPERTIES) do
		if prop.has_yard and built_enclosures[prop.id .. ":" .. enc_id] then
			return true, prop.id
		end
	end
	return false, nil
end

local function yard_residences(): { Catalog.PropertySpec }
	local out: { Catalog.PropertySpec } = {}
	for _, p in ipairs(Catalog.PROPERTIES) do
		if p.has_yard then table.insert(out, p) end
	end
	return out
end

-- Live Active Pet Companion Entity & AI
local pet_handle: string? = nil
local pet_blip: any = nil
local pet_mode = "follow" -- "follow" | "stay" | "guard"
local pet_spawn_job: { rec: OwnedPet, spec: PetSpec, waited: number, phase: string, x: number, y: number, z: number }? = nil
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

local function despawn_active_pet()
	Focus.unregister("active_pet")
	if pet_spawn_job ~= nil then
		ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", pet_spawn_job.spec.model)
		pet_spawn_job = nil
	end
	if pet_handle ~= nil and exists(pet_handle) then
		ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", pet_handle, false)
		ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", pet_handle)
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

local function do_pet_praise(rec: OwnedPet, sp: PetSpec, handle: string?)
	rec.bond = math.min(100, rec.bond + 8)
	save_state()
	if exists(handle) then Talk.face_player(handle) end
	play_snd("select")
end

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
	hunger_warned = false
	hunger_crit_warned = false
	if exists(handle) then
		if pet_fleeing or pet_trapped_starving then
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
	Focus.register({
		id = "active_pet",
		entity = h,
		name = sp.name,
		role = sp.species,
		sub = string.format("Hunger %d%% · Bond %d%% · %s", math.floor(rec.hunger), math.floor(rec.bond), string.upper(pet_mode)),
		max_dist = 5.5,
		min_dot = 0.93,
		is_animal = true,
		keep_native_pet = keep_native,
		actions = function()
			local have = if sp.food_kind == "meat" then food_meat else food_kibble
			local fname = if sp.food_kind == "meat" then "Raw Meat" else "Kibble"
			-- Domestic dogs & cats preserve ALL built-in GTA VI native slots (Space=Praise, E=Pet, F=Scold)!
			-- Bind strictly "Companion Menu" onto the 100% free native slot Ctrl (B) -> ZERO collision & ZERO duplicate Pet!
			if keep_native then
				return {
					{ label = "Companion Menu", on_press = function() open_pet_care() end },
				}
			end
			-- Non-pettable exotics (Panther/Tiger/Bear/Gator/Horse/Bird) use all 4 native slots cleanly.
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

-- Physical Big-Animal Yard Enclosures & Resting Home Pets (Streamed cleanly within 85m!)
local spawned_enc_objs: { [string]: { { handle: string?, model: string, x: number, y: number, z: number, h: number, queued: boolean } } } = {}
local home_pet_handles: { [string]: string } = {}
local home_pet_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })
local home_pet_spawning: { [string]: boolean } = {}

local function cleanup_enclosure_key(key: string)
	local list = spawned_enc_objs[key]
	if list == nil then return end
	for _, entry in ipairs(list) do
		if entry.handle ~= nil and exists(entry.handle) then
			ncall("OBJECT::DELETE_OBJECT", "buf->", buffer.fromstring(entry.handle))
		end
	end
	spawned_enc_objs[key] = nil
end

local function cleanup_all_enclosures()
	for k in pairs(spawned_enc_objs) do cleanup_enclosure_key(k) end
	for uid, h in pairs(home_pet_handles) do
		Focus.unregister("home_pet_" .. uid)
		if exists(h) then ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", h) end
	end
	table.clear(home_pet_handles)
	table.clear(home_pet_spawning)
end

local enc_tick_t = 0.0
local function tick_world_enclosures_and_home_pets(step: number, px: number, py: number)
	enc_tick_t -= step
	if enc_tick_t > 0 then return end
	enc_tick_t = 0.75

	-- Safe private lawn anchors for residences whose For Sale sign sits by the street curb
	local YARD_ANCHOR: { [string]: { x: number, y: number, z: number } } = {
		d320f240 = { x = 608.0, y = 408.0, z = 4.56 }, -- Star Island private mansion lawn inside walls & hedges (zero street props!)
	}
	-- 1. Stream physical enclosure props around built yard residences
	for key, on in pairs(built_enclosures) do
		if on then
			local sep = string.find(key, ":", 1, true)
			if sep ~= nil then
				local pid = string.sub(key, 1, sep - 1)
				local eid = string.sub(key, sep + 1)
				local prop = prop_by_id(pid)
				local enc = ENC_BY_ID[eid]
				if prop ~= nil and enc ~= nil then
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
								table.insert(list, { model = pr.model, x = gx, y = gy, z = gz, h = pr.h, queued = false })
							end
							spawned_enc_objs[key] = list
						end
						for _, entry in ipairs(list) do
							if entry.handle == nil or not exists(entry.handle) then
								if not entry.queued then
									ncall("STREAMING::REQUEST_MODEL", "u64->", entry.model)
									if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", entry.model) == true then
										if ncall("VISE::_CREATE_OBJECT", "u64,v3,b->i32", entry.model, entry.x, entry.y, entry.z, false) == 1 then
											entry.queued = true
										end
									end
								else
									local obj = ncall("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h",
										entry.x, entry.y, entry.z, 2.2, entry.model, 0, false)
									if exists(obj) then
										entry.handle = obj :: string
										ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", obj, entry.h)
										ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", obj, true)
									end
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

	-- 2. Stream resting owned pets in their residence yard when visiting home!
	for idx, rec in ipairs(owned_pets) do
		local sp = PET_BY_ID[rec.spec_id]
		local prop = prop_by_id(rec.home_prop_id)
		if sp ~= nil and prop ~= nil then
			local anchor = YARD_ANCHOR[prop.id] or prop
			local is_active = (rec.uid == active_pet_uid)
			local d = dist2d(px, py, anchor.x, anchor.y)
			if is_active or d > 105.0 then
				if home_pet_handles[rec.uid] ~= nil then
					Focus.unregister("home_pet_" .. rec.uid)
					if exists(home_pet_handles[rec.uid]) then
						ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", home_pet_handles[rec.uid])
					end
					home_pet_handles[rec.uid] = nil
					home_pet_spawning[rec.uid] = nil
				end
			elseif d < 70.0 and home_pet_handles[rec.uid] == nil and not home_pet_spawning[rec.uid] then
				local angle = (idx - 1) * 1.15
				local off_x = if sp.enclosure_req == "predator" then 8.2 elseif sp.enclosure_req == "lagoon" then -6.2 elseif sp.enclosure_req == "stable" then 6.2 else 2.5
				local off_y = if sp.enclosure_req == "predator" then 3.8 elseif sp.enclosure_req == "lagoon" then 4.2 elseif sp.enclosure_req == "stable" then -6.4 else 3.2
				local hx = anchor.x + off_x + math.cos(angle) * 1.4
				local hy = anchor.y + off_y + math.sin(angle) * 1.4
				local hz = local_ground_z(hx, hy, anchor.z)
				if hz ~= nil then
					home_pet_spawning[rec.uid] = true
					home_pet_cast:spawn_async({
						model = sp.model, x = hx, y = hy, z = hz, heading = angle,
						snap_ground = false, invincible = true, block_non_temp_events = true,
						mission_entity = true, behavior = "none", tag = "home_" .. rec.uid,
					}, function(ped, _err)
						if ped ~= nil and exists(ped) and rec.uid ~= active_pet_uid then
							home_pet_handles[rec.uid] = ped
							configure_loyal_pet(ped, sp, false)
							ncall("TASK::TASK_WANDER_IN_AREA", "h,v3,f32,f32,f32->", ped, hx, hy, hz, 3.2, 2.0, 5.0)
							local keep_nat = (NATIVE_PETTABLE_IDS[sp.id] == true)
							Focus.register({
								id = "home_pet_" .. rec.uid,
								entity = ped,
								name = sp.name,
								role = sp.species .. " (At Home)",
								sub = string.format("Hunger %d%% · Bond %d%%", math.floor(rec.hunger), math.floor(rec.bond)),
								max_dist = 7.0,
								is_animal = true,
								keep_native_pet = keep_nat,
								actions = function()
									local have = if sp.food_kind == "meat" then food_meat else food_kibble
									local fname = if sp.food_kind == "meat" then "Raw Meat" else "Kibble"
									if keep_nat then
										return {
											{
												label = "Bring With Me",
												on_press = function()
													Focus.unregister("home_pet_" .. rec.uid)
													if exists(ped) then ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", ped) end
													home_pet_handles[rec.uid] = nil
													home_pet_spawning[rec.uid] = nil
													summon_pet(rec)
													hint(sp.name, sp.name .. " is now following you!", 5)
												end,
											},
										}
									end
									return {
										{
											label = "Bring With Me",
											on_press = function()
												Focus.unregister("home_pet_" .. rec.uid)
												if exists(ped) then ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", ped) end
												home_pet_handles[rec.uid] = nil
												home_pet_spawning[rec.uid] = nil
												summon_pet(rec)
												hint(sp.name, sp.name .. " is now following you!", 5)
											end,
										},
										{ label = "Praise & Bond", on_press = function() do_pet_praise(rec, sp, ped) end },
										{ label = string.format("Feed %s (%d)", fname, have), enabled = have > 0, on_press = function() do_pet_feed(rec, sp, ped) end },
									}
								end,
							})
						else
							home_pet_spawning[rec.uid] = nil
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
	-- Remove home copy if present
	if home_pet_handles[rec.uid] ~= nil then
		Focus.unregister("home_pet_" .. rec.uid)
		if exists(home_pet_handles[rec.uid]) then ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", home_pet_handles[rec.uid]) end
		home_pet_handles[rec.uid] = nil
		home_pet_spawning[rec.uid] = nil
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
	pet_spawn_job = { rec = rec, spec = spec, waited = 0, phase = "load", x = sx, y = sy, z = pz }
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

-- Native GTA VI Settings-Schema Menu State
local menu_mode = "" -- "" | "shop" | "pet_care"
local cur_shop: PetShopDef? = nil
local tab_idx = 1
local sel_idx = 1
local scroll_idx = 1
local pay_buckme = true
local open_anim = 0.0
local toast_msg = ""
local toast_ttl = 0.0
local cached_bm, cached_wc = 0, 0
local inp = G.new_input()
local screen_obj: any = nil

local function clear_pet_preview()
	if pet_prev_cam ~= nil then
		ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, true, 320, true, false, 0)
		ncall("CAMERA::SET_CAM_ACTIVE", "i32,b->", pet_prev_cam, false)
		ncall("CAMERA::DESTROY_CAM", "i32,b->", pet_prev_cam, false)
		pet_prev_cam = nil
	end
	if pet_prev_ent ~= nil and exists(pet_prev_ent) then
		ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", pet_prev_ent, false)
		ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", pet_prev_ent)
	end
	pet_prev_ent = nil
	pet_prev_spec_id = nil
	pet_prev_want = nil
	pcall(function() pet_prev_cast:cleanup("pet_preview") end)
end

-- Live 3D Animal Showcase while browsing Pet Shop side menu (R3: spawns actual 3D animal right in front of you!)
local function update_pet_preview(dt: number, sh: PetShopDef, spec: PetSpec?)
	if spec == nil then clear_pet_preview(); return end
	local fx, fy = -math.sin(sh.h), math.cos(sh.h)
	local rx, ry = math.cos(sh.h), math.sin(sh.h)
	local px = sh.x + fx * 3.4 + rx * 1.4
	local py = sh.y + fy * 3.4 + ry * 1.4
	local pz = ground_z(px, py, sh.z)
	local hdg = sh.h + math.pi

	if pet_prev_spec_id ~= spec.id then
		if pet_prev_ent ~= nil and exists(pet_prev_ent) then
			ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", pet_prev_ent, false)
			ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", pet_prev_ent)
			pet_prev_ent = nil
		end
		pcall(function() pet_prev_cast:cleanup("pet_preview") end)
		pet_prev_spec_id = spec.id
		pet_prev_want = spec
		local target_id = spec.id
		pet_prev_cast:spawn_async({
			model = spec.model, x = px, y = py, z = pz, heading = hdg,
			snap_ground = true, invincible = true, block_non_temp_events = true,
			mission_entity = true, behavior = "none", tag = "pet_preview",
		}, function(ent: string?)
			if ent ~= nil and exists(ent) then
				if menu_mode ~= "shop" or pet_prev_spec_id ~= target_id then
					ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", ent)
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

	-- Orbit gentle low-angle showcase camera around the live 3D animal!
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
	if menu_mode == "" then return end
	local sh = cur_shop
	local was_shop = (menu_mode == "shop")
	menu_mode = ""
	cur_shop = nil
	clear_pet_preview()
	G.close_doc("leonida_pets")
	G.set_pause_blur(false)
	G.request_mouse("leonida_pets", false)
	UI.unfocus(screen_obj)
	if say_bye and was_shop and sh ~= nil then
		Talk.speak(npc_handles[sh.id], sh.npc_name, sh.voice_pack, "bye", "Take great care of your companions!", 2800)
	end
	play_snd("back")
end

type UiRow = {
	label: string,
	sub: string,
	right: string?,
	right_col: G.Color?,
	desc: string,
	extra_label: string?,
	extra_text: string?,
	pet_spec: PetSpec?,
	action: () -> (),
}

local function build_shop_tabs(sh: PetShopDef): { { id: string, label: string } }
	if sh.tier == "exotic" then
		return {
			{ id = "adopt", label = "BIG EXOTICS" },
			{ id = "enclosures", label = "ENCLOSURES" },
			{ id = "supplies", label = "FOOD & MY PETS" },
		}
	end
	return {
		{ id = "adopt", label = "ADOPT PETS" },
		{ id = "supplies", label = "FOOD & MY PETS" },
	}
end

local function build_shop_rows(sh: PetShopDef, tid: string): { UiRow }
	local rows: { UiRow } = {}
	if tid == "adopt" then
		for _, pt in ipairs(PET_CATALOG) do
			if pt.tier == sh.tier then
				local ok_enc = true
				local enc_note = "Fits any apartment, condo, or house"
				if pt.enclosure_req ~= nil then
					local has_e = has_any_enclosure(pt.enclosure_req)
					ok_enc = has_e
					local ed = ENC_BY_ID[pt.enclosure_req]
					enc_note = if has_e
						then ("Habitat Ready (" .. (if ed then ed.name else pt.enclosure_req) .. ")")
						else ("REQUIRES " .. (if ed then ed.name else pt.enclosure_req) .. " (Enclosures Tab)")
				end
				table.insert(rows, {
					label = pt.name,
					sub = pt.species .. "  ·  " .. (if pt.can_fight then "Fights & Defends" else "Friendly Companion"),
					right = Catalog.fmt_money(pt.price),
					right_col = if ok_enc then G.GTA.amber else G.GTA.red,
					desc = pt.desc,
					extra_label = string.upper(pt.species .. "  ·  HP " .. tostring(pt.hp) .. "  ·  DIET: " .. pt.food_kind),
					extra_text = enc_note,
					pet_spec = pt,
					action = function()
						if pt.enclosure_req ~= nil then
							local has_e, home_id = has_any_enclosure(pt.enclosure_req)
							if not has_e then
								local ed = ENC_BY_ID[pt.enclosure_req]
								toast_msg = "Build " .. (if ed then ed.name else "a habitat") .. " in the ENCLOSURES tab first!"
								toast_ttl = 5.0
								play_snd("back")
								return
							end
							local bucket = if pay_buckme then BUCKME else WALLET
							if charge_money(bucket, pt.price) then
								local rec: OwnedPet = {
									uid = "p" .. tostring(pet_seq), spec_id = pt.id,
									home_prop_id = home_id or "d320f240", hunger = 100, bond = 25,
								}
								pet_seq += 1
								table.insert(owned_pets, rec)
								save_state()
								Talk.speak(npc_handles[sh.id], sh.npc_name, sh.voice_pack, "adopt", "Respect the beast and keep 'em fed raw meat!", 4200)
								adopt_cin_pending = { is_domestic = false, name = pt.name }
								close_menu(false)
								summon_pet(rec)
								hint("Companion Adopted", pt.name .. " is now following you! Focus (LT / Right-Click) to interact.", 7)
							else
								toast_msg = "Need " .. Catalog.fmt_money(pt.price) .. " (" .. G.glyph("extra") .. " switches account)"
								toast_ttl = 4.5
								play_snd("back")
							end
						else
							local bucket = if pay_buckme then BUCKME else WALLET
							if charge_money(bucket, pt.price) then
								local rec: OwnedPet = {
									uid = "p" .. tostring(pet_seq), spec_id = pt.id,
									home_prop_id = "d320f240", hunger = 100, bond = 30,
								}
								pet_seq += 1
								table.insert(owned_pets, rec)
								save_state()
								Talk.speak(npc_handles[sh.id], sh.npc_name, sh.voice_pack, "adopt", "Take great care of your new companion!", 3200)
								adopt_cin_pending = { is_domestic = (NATIVE_PETTABLE_IDS[pt.id] == true), name = pt.name }
								close_menu(false)
								summon_pet(rec)
							else
								toast_msg = "Need " .. Catalog.fmt_money(pt.price) .. " (" .. G.glyph("extra") .. " switches account)"
								toast_ttl = 4.5
								play_snd("back")
							end
						end
					end,
				})
			end
		end
	elseif tid == "enclosures" then
		local homes = yard_residences()
		for _, enc in ipairs(ENCLOSURES) do
			local has_e = has_any_enclosure(enc.id)
			table.insert(rows, {
				label = enc.name,
				sub = if has_e then "Built physically in your residence yard" else "Physical yard habitat upgrade for big animals",
				right = if has_e then "BUILT" else Catalog.fmt_money(enc.price),
				right_col = if has_e then G.GTA.mint else G.GTA.amber,
				desc = enc.desc,
				extra_label = "PHYSICAL YARD STRUCTURE",
				extra_text = if has_e then "Active at your residence — resting big companions appear inside your enclosure." else "Spawns real fencing, den/shelter & feed bowl in your yard.",
				action = function()
					if has_e then
						toast_msg = enc.name .. " is already built at your residence!"
						toast_ttl = 4.0
						return
					end
					local bucket = if pay_buckme then BUCKME else WALLET
					if charge_money(bucket, enc.price) then
						local home_id = if #homes > 0 then homes[#homes].id else "d320f240"
						built_enclosures[home_id .. ":" .. enc.id] = true
						save_state()
						toast_msg = "Built " .. enc.name .. "! Physical enclosure ready at your residence."
						toast_ttl = 5.5
						play_snd("select")
					else
						toast_msg = "Need " .. Catalog.fmt_money(enc.price) .. " (" .. G.glyph("extra") .. " switches account)"
						toast_ttl = 4.5
						play_snd("back")
					end
				end,
			})
		end
	else
		table.insert(rows, {
			label = "Gourmet Pet Kibble (+5 Meals)",
			sub = string.format("In Bag: %d  ·  For dogs, cats, birds & ranch pets", food_kibble),
			right = "$120", right_col = G.GTA.amber,
			desc = "Restores 100% hunger, heals injuries, and strengthens companion Bond.",
			action = function()
				local bucket = if pay_buckme then BUCKME else WALLET
				if charge_money(bucket, 120) then
					food_kibble += 5; save_state()
					toast_msg = "Bought 5x Gourmet Kibble (Total: " .. tostring(food_kibble) .. ")"
					toast_ttl = 4.0; play_snd("select")
				else
					toast_msg = "Need $120"; toast_ttl = 3.5; play_snd("back")
				end
			end,
		})
		table.insert(rows, {
			label = "Prime Raw Meat (+5 Meals)",
			sub = string.format("In Bag: %d  ·  For Panthers, Tigers, Bears & Gators", food_meat),
			right = "$350", right_col = G.GTA.amber,
			desc = "High-protein fresh cuts required to keep apex exotic companions strong and loyal.",
			action = function()
				local bucket = if pay_buckme then BUCKME else WALLET
				if charge_money(bucket, 350) then
					food_meat += 5; save_state()
					toast_msg = "Bought 5x Prime Raw Meat (Total: " .. tostring(food_meat) .. ")"
					toast_ttl = 4.0; play_snd("select")
				else
					toast_msg = "Need $350"; toast_ttl = 3.5; play_snd("back")
				end
			end,
		})
		for _, rec in ipairs(owned_pets) do
			local sp = PET_BY_ID[rec.spec_id]
			if sp ~= nil then
				local is_act = (active_pet_uid == rec.uid and exists(pet_handle))
				table.insert(rows, {
					label = sp.name .. (if is_act then " (With You)" else " (At Home)"),
					sub = string.format("Hunger %d%%  ·  Bond %d%%", math.floor(rec.hunger), math.floor(rec.bond)),
					right = if is_act then "ACTIVE" else "CALL",
					right_col = if is_act then G.GTA.mint else G.GTA.teal,
					desc = sp.desc,
					action = function()
						close_menu(false)
						summon_pet(rec)
						hint("Companion Called", sp.name .. " is joining you!", 5)
					end,
				})
			end
		end
	end
	return rows
end

local function build_pet_care_rows(): { UiRow }
	local rec = find_pet_rec(active_pet_uid)
	if rec == nil then return {} end
	local sp = PET_BY_ID[rec.spec_id]
	if sp == nil then return {} end
	local food_have = if sp.food_kind == "meat" then food_meat else food_kibble
	local food_name = if sp.food_kind == "meat" then "Prime Raw Meat" else "Gourmet Kibble"

	local rows: { UiRow } = {
		{
			label = "Pet & Praise " .. pet_display_name(rec, sp),
			sub = string.format("Bond: %d%%", math.floor(rec.bond)),
			right = "+BOND", right_col = G.GTA.mint,
			desc = "Spend a moment praising your companion to strengthen loyalty.",
			action = function()
				do_pet_praise(rec, sp, pet_handle)
				toast_msg = pet_display_name(rec, sp) .. " loves the attention! (Bond: " .. tostring(math.floor(rec.bond)) .. "%)"
				toast_ttl = 4.0
			end,
		},
		{
			label = "Feed " .. food_name .. " (" .. tostring(food_have) .. " left)",
			sub = string.format("Hunger: %d%%  (Starving pets flee or die if unfed!)", math.floor(rec.hunger)),
			right = if food_have > 0 then "FEED" else "EMPTY",
			right_col = if food_have > 0 then G.GTA.amber else G.GTA.red,
			desc = "Restores 100% hunger, heals injuries, and prevents starvation escape or death.",
			action = function()
				if do_pet_feed(rec, sp, pet_handle) then
					toast_msg = "Fed " .. pet_display_name(rec, sp) .. "! Full hunger & health restored."
					toast_ttl = 4.5
				else
					toast_msg = "Out of " .. food_name .. "!"
					toast_ttl = 4.5
				end
			end,
		},
		{
			label = "Behavior: " .. (if pet_mode == "follow" then "FOLLOWING ME" elseif pet_mode == "stay" then "STAYING HERE" else "GUARDING AREA"),
			sub = "Cycle Follow / Stay / Guard",
			right = "SWITCH", right_col = G.GTA.teal,
			desc = "Control whether your companion heels beside you, holds position, or patrols this area.",
			action = function()
				pet_mode = if pet_mode == "follow" then "stay" elseif pet_mode == "stay" then "guard" else "follow"
				if exists(pet_handle) then
					if pet_mode == "stay" then
						ncall("TASK::CLEAR_PED_TASKS", "h->", pet_handle)
					elseif pet_mode == "follow" then
						local p = ncall("PLAYER::PLAYER_PED_ID", "->h")
						if exists(p) then command_follow(pet_handle :: string, p) end
					end
				end
				toast_msg = pet_display_name(rec, sp) .. " mode: " .. string.upper(pet_mode)
				toast_ttl = 3.5; play_snd("select")
			end,
		},
		{
			label = "Trick: Sit & Rest",
			sub = "Commands companion to hold position calmly at your feet",
			right = "SIT", right_col = G.GTA.teal,
			desc = "Sets your companion to stay calmly seated beside you and strengthens Bond.",
			action = function()
				pet_mode = "stay"
				if exists(pet_handle) then
					ncall("TASK::CLEAR_PED_TASKS", "h->", pet_handle)
					Talk.face_player(pet_handle)
				end
				rec.bond = math.min(100, rec.bond + 3)
				save_state()
				toast_msg = pet_display_name(rec, sp) .. " sits obediently."
				toast_ttl = 3.2; play_snd("select")
			end,
		},
		{
			label = "Vehicle Ride-Along: " .. (if cfg.ride_in_vehicles then "ON" else "OFF"),
			sub = "Small & medium pets hop into passenger seats when you drive",
			right = if cfg.ride_in_vehicles then "ON" else "OFF",
			right_col = if cfg.ride_in_vehicles then G.GTA.mint else G.GTA.off,
			desc = "Automatically boards your car, SUV, truck, or RV passenger seat when you enter a vehicle.",
			action = function()
				cfg.ride_in_vehicles = not cfg.ride_in_vehicles
				save_state()
				toast_msg = "Vehicle Ride-Along: " .. (if cfg.ride_in_vehicles then "Enabled" else "Disabled")
				toast_ttl = 3.2; play_snd("select")
			end,
		},
		{
			label = "Rename: " .. pet_display_name(rec, sp),
			sub = "Cycle curated Leonida pet names",
			right = "RENAME", right_col = G.GTA.amber,
			desc = "Give your companion a custom name shown on Focus prompts, map blip, and menus.",
			action = function()
				local cur_i = 0
				for i, nm in ipairs(PET_NAMES) do
					if nm == rec.custom_name then cur_i = i; break end
				end
				rec.custom_name = PET_NAMES[(cur_i % #PET_NAMES) + 1]
				save_state()
				toast_msg = "Renamed companion to " .. tostring(rec.custom_name)
				toast_ttl = 3.2; play_snd("select")
			end,
		},
		{
			label = "Cycle Coat / Appearance",
			sub = "Switch coat & fur variation preset live",
			right = "COAT", right_col = G.GTA.pink,
			desc = "Cycles GTA VI's built-in animal coat & collar variation presets for this companion.",
			action = function()
				local next_c = ((rec.coat_idx or 0) + 1) % 6
				rec.coat_idx = next_c
				if exists(pet_handle) then
					ncall("PED::_SET_PRESET_OUTFIT_FOR_PED", "h,u32->b", pet_handle, next_c)
				end
				save_state()
				toast_msg = "Updated " .. pet_display_name(rec, sp) .. "'s coat preset."
				toast_ttl = 3.0; play_snd("select")
			end,
		},
	}
	if sp.can_fight then
		table.insert(rows, {
			label = "Defend / Attack Nearest Threat",
			sub = "Charges active hostiles within 28m",
			right = "ATTACK", right_col = G.GTA.pink,
			desc = "Commands " .. sp.name .. " to neutralize nearby hostile attackers.",
			action = function()
				local player = ncall("PLAYER::PLAYER_PED_ID", "->h")
				if exists(player) and exists(pet_handle) then
					local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", player, true)
					if px and py and pz then
						local foe = find_nearest_hostile(px, py, pz, player)
						if foe ~= nil then
							command_attack(pet_handle :: string, sp, foe)
							close_menu(false)
							hint(sp.name, "Charging hostile target!", 4)
						else
							toast_msg = "No active hostile targets detected nearby."
							toast_ttl = 3.5
						end
					end
				end
			end,
		})
	end
	table.insert(rows, {
		label = "Send Home to Residence",
		sub = "Rests physically in your residence yard/enclosure",
		right = "HOME", right_col = G.GTA.off,
		desc = "Returns " .. sp.name .. " home where they will relax in your yard until you focus on them to bring them out again.",
		action = function()
			active_pet_uid = nil
			despawn_active_pet()
			save_state()
			close_menu(false)
			hint("Companion Returned", sp.name .. " is resting safely at your residence.", 5)
		end,
	})
	return rows
end

local hover_row_idx = -1
local hover_tab_idx = -1

local function open_shop(sh: PetShopDef, start_tab: number?)
	if menu_mode ~= "" or Cinematics.is_active() or G.is_other_ui_active("leonida_pets") then return end
	if not G.ui_acquire("leonida_pets", "menu") then return end
	cur_shop = sh
	menu_mode = "shop"
	tab_idx = start_tab or 1
	sel_idx, scroll_idx = 1, 1
	hover_row_idx, hover_tab_idx = -1, -1
	open_anim = 1.0
	toast_msg = ""
	toast_ttl = 0
	cached_bm = get_balance(BUCKME)
	cached_wc = get_balance(WALLET)
	screen_obj.blur = false -- Live 3D Animal Showcase unobstructed on the right! (R3)
	G.set_pause_blur(false)
	G.request_mouse("leonida_pets", true)
	G.settle_input(inp)
	UI.focus(screen_obj)
	Talk.speak(npc_handles[sh.id], sh.npc_name, sh.voice_pack, "greet", sh.greeting, 5200)
	play_snd("select")
end

open_pet_care = function()
	if menu_mode ~= "" or Cinematics.is_active() or G.is_other_ui_active("leonida_pets") then return end
	if not G.ui_acquire("leonida_pets", "menu") then return end
	menu_mode = "pet_care"
	sel_idx, scroll_idx = 1, 1
	hover_row_idx, hover_tab_idx = -1, -1
	open_anim = 1.0
	toast_msg = ""
	toast_ttl = 0
	cached_bm = get_balance(BUCKME)
	cached_wc = get_balance(WALLET)
	screen_obj.blur = true
	G.set_pause_blur(true)
	G.request_mouse("leonida_pets", true)
	G.settle_input(inp)
	UI.focus(screen_obj)
	play_snd("select")
end

-- Register Pet Shop / Exotic Sanctuary Handler with Single Native Focus UI (R1 + R2)
local function register_pet_shop_focus(s: PetShopDef, ped: string)
	Focus.register({
		id = "petshop_" .. s.id,
		entity = ped,
		name = s.npc_name,
		role = s.short,
		max_dist = 8.0,
		is_animal = false,
		-- R1: Strictly 1 primary action + 1 rich rotating storytelling conversation!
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
							active_pet_name = if active_sp then active_sp.name else nil,
						})
						Talk.play_conversation(npc_handles[s.id], s.npc_name, s.voice_pack, story)
					end,
				},
			}
		end,
	})
end

local function submit_pets_doc(rows: { UiRow }, tabs: { { id: string, label: string } }, sel: number, sc: number)
	local title = "COMPANION CARE"
	local sec_head = "INTERACT & COMMAND"
	local tnames: { string } = {}
	if menu_mode == "shop" and cur_shop ~= nil then
		local sh = cur_shop :: PetShopDef
		title = sh.name
		sec_head = "HANDLER · " .. sh.npc_name .. "   —   " .. tabs[tab_idx].label
		for _, t in ipairs(tabs) do table.insert(tnames, t.label) end
	else
		local rec = find_pet_rec(active_pet_uid)
		local sp = if rec then PET_BY_ID[rec.spec_id] else nil
		if sp ~= nil and rec ~= nil then
			title = sp.name
			sec_head = string.upper(sp.species) .. "  ·  MODE: " .. string.upper(pet_mode)
		end
		tnames = { "COMPANION CARE" }
	end

	local doc_rows: { { [string]: any } } = {}
	for _, r in ipairs(rows) do
		table.insert(doc_rows, {
			kind = "item",
			label = r.label,
			sub = r.sub,
			val_text = r.right or "",
			val_col = if r.right_col ~= nil then G.rgb_hex(r.right_col) else G.rgb_hex(G.GTA.pink),
		})
	end

	local cur = rows[sel]
	local is_3d_shop = (menu_mode == "shop" and cur ~= nil and cur.pet_spec ~= nil)
	local detail: { [string]: any } = {}
	if cur ~= nil then
		if is_3d_shop and cur.pet_spec ~= nil then
			local pt = cur.pet_spec :: PetSpec
			local pet_img = if NATIVE_PETTABLE_IDS[pt.id] then ("leonida_icons/pets/" .. pt.id .. ".jpg") else "leonida_icons/card_realty.png"
			detail = {
				title = pt.name,
				price_text = cur.right or Catalog.fmt_money(pt.price),
				maker_line = pt.species .. "  ·  DIET: " .. string.upper(pt.food_kind),
				box_image = pet_img,
				spec_line1 = cur.extra_text or pt.desc,
				spec_line2 = if pt.can_fight then "COMBAT GUARDIAN · DEFENDS OWNER" else "LOYAL COMPANION · FITS ANY HOME",
				spec_line2_col = if pt.can_fight then G.rgb_hex(G.GTA.pink) else G.rgb_hex(G.GTA.mint),
				bars = {
					{ label = "VITALITY", value = math.clamp(pt.hp / 7.6, 20, 100), text = tostring(pt.hp) .. " HP", color = G.rgb_hex(G.GTA.mint) },
					{ label = "DEFENSE", value = if pt.can_fight then (if pt.size == "big" then 95 else 78) else 25, text = if pt.can_fight then "GUARD" else "CALM", color = G.rgb_hex(G.GTA.pink) },
				},
			}
		else
			detail = {
				title = cur.label,
				body = cur.desc,
				extra_label = cur.extra_label or "",
				extra_text = cur.extra_text or "",
			}
			if menu_mode == "shop" then
				detail.box_image = "leonida_icons/card_realty.png"
				detail.box_heading = string.format("OWNED PETS: %d   ·   KIBBLE: %d   ·   RAW MEAT: %d", #owned_pets, food_kibble, food_meat)
				detail.box_text = "Big animals live physically inside built residence enclosures; domestic companions fit any home."
			else
				local rec = find_pet_rec(active_pet_uid)
				if rec ~= nil then
					detail.bars = {
						{ label = "HUNGER / NUTRITION", value = rec.hunger, text = string.format("%d%%", math.floor(rec.hunger)), color = G.rgb_hex(G.GTA.pink) },
						{ label = "LOYALTY & BOND", value = rec.bond, text = string.format("%d%%", math.floor(rec.bond)), color = G.rgb_hex(G.GTA.mint) },
					}
				end
			end
		end
	end

	local hints: { { action: string, label: string, disabled: boolean? } } = {
		{ action = "accept", label = "Select" },
	}
	if menu_mode == "shop" then
		table.insert(hints, { action = "extra", label = if pay_buckme then "Pay Cash" else "Pay BuckMe" })
	end
	table.insert(hints, { action = "back", label = "Back" })

	G.submit_doc("leonida_pets", {
		mode = if is_3d_shop then "showroom" else "settings",
		opaque = false,
		alpha = 1.0,
		title = title,
		tabs = tnames,
		tab_idx = if menu_mode == "shop" then (tab_idx - 1) else 0,
		tab_hover = hover_tab_idx,
		section_head = sec_head,
		rows = doc_rows,
		sel_idx = math.max(0, sel - 1),
		scroll_idx = math.max(0, sc - 1),
		hover_idx = if hover_row_idx >= 1 then (hover_row_idx - 1) else -1,
		sel_num = if #rows > 0 then sel else 0,
		total_items = #rows,
		has_balance = true,
		buckme_str = Catalog.fmt_money(cached_bm),
		cash_str = Catalog.fmt_money(cached_wc),
		pay_buckme = pay_buckme,
		toast = if toast_ttl > 0 then toast_msg else "",
		toast_col = G.rgb_hex(G.GTA.mint),
		detail = detail,
		hints = hints,
	})
end

screen_obj = {
	blur = true,
	_closed = function()
		if menu_mode ~= "" then close_menu(false) end
	end,
	update = function(_self: any, dt: number): boolean
		if menu_mode == "" then return false end
		open_anim = math.min(1.0, open_anim + dt * 5.8)
		G.poll_input(inp, dt)
		local p = inp.pressed
		if toast_ttl > 0 then toast_ttl = math.max(0, toast_ttl - dt) end
		cached_bm = get_balance(BUCKME)
		cached_wc = get_balance(WALLET)
		if p.back then close_menu(true); return false end

		local sw, shh = G.viewport()
		local rows: { UiRow } = {}
		local tabs: { { id: string, label: string } } = {}
		if menu_mode == "shop" and cur_shop ~= nil then
			local sh = cur_shop :: PetShopDef
			tabs = build_shop_tabs(sh)
			rows = build_shop_rows(sh, tabs[tab_idx].id)
		else
			rows = build_pet_care_rows()
		end
		local is_3d_shop = (menu_mode == "shop" and rows[math.clamp(sel_idx, 1, math.max(1, #rows))] ~= nil and rows[math.clamp(sel_idx, 1, math.max(1, #rows))].pet_spec ~= nil)
		local L = G.layout(sw, shh, is_3d_shop, true)

		if menu_mode == "shop" and cur_shop ~= nil then
			local sh = cur_shop :: PetShopDef
			local tnames: { string } = {}
			for _, t in ipairs(tabs) do table.insert(tnames, t.label) end
			local htab, clk_tab = G.hit_tabs(L, tnames)
			hover_tab_idx = htab
			if clk_tab ~= nil and clk_tab ~= tab_idx then
				tab_idx = clk_tab; sel_idx, scroll_idx = 1, 1; play_snd("tab")
			elseif p.tab_left then tab_idx = ((tab_idx - 2) % #tabs) + 1; sel_idx, scroll_idx = 1, 1; play_snd("tab")
			elseif p.tab_right then tab_idx = (tab_idx % #tabs) + 1; sel_idx, scroll_idx = 1, 1; play_snd("tab") end
			if p.extra or G.hit_balance(L) then
				pay_buckme = not pay_buckme
				toast_msg = "Payment Account: " .. (if pay_buckme then "BuckMe Checking" else "Wallet Cash")
				toast_ttl = 3.5; play_snd("nav")
			end
			rows = build_shop_rows(sh, tabs[tab_idx].id)
		else
			hover_tab_idx = -1
		end

		local n = #rows
		sel_idx = math.clamp(sel_idx, 1, math.max(1, n))

		if p.up and n > 0 then sel_idx = if sel_idx > 1 then sel_idx - 1 else n; play_snd("nav") end
		if p.down and n > 0 then sel_idx = if sel_idx < n then sel_idx + 1 else 1; play_snd("nav") end
		if G.mouse.wheel ~= 0 and n > 0 then sel_idx = math.clamp(sel_idx - G.mouse.wheel, 1, n); play_snd("nav") end
		if sel_idx < scroll_idx then scroll_idx = sel_idx end
		if sel_idx > scroll_idx + L.max_rows - 1 then scroll_idx = sel_idx - L.max_rows + 1 end
		scroll_idx = math.clamp(scroll_idx, 1, math.max(1, n - L.max_rows + 1))

		hover_row_idx = -1
		local shown = math.min(L.max_rows, n - scroll_idx + 1)
		for i = 0, shown - 1 do
			local ridx = scroll_idx + i
			local ry = L.list_y + i * L.row_h
			local hov, clk = G.hit(L.list_x, ry, L.list_w, L.row_h)
			if hov then
				hover_row_idx = ridx
				if G.mouse.moved then sel_idx = ridx end
			end
			if clk and rows[ridx] ~= nil then
				rows[ridx].action()
				if menu_mode == "" then return false end
				rows = if menu_mode == "shop" and cur_shop ~= nil then build_shop_rows(cur_shop, tabs[tab_idx].id) else build_pet_care_rows()
				break
			end
		end
		if p.accept and rows[sel_idx] ~= nil then
			rows[sel_idx].action()
			if menu_mode == "" then return false end
			rows = if menu_mode == "shop" and cur_shop ~= nil then build_shop_rows(cur_shop, tabs[tab_idx].id) else build_pet_care_rows()
		end

		if menu_mode ~= "" then
			sel_idx = math.clamp(sel_idx, 1, math.max(1, #rows))
			local cur_r = rows[sel_idx]
			if menu_mode == "shop" and cur_shop ~= nil and cur_r ~= nil and cur_r.pet_spec ~= nil then
				G.set_pause_blur(false)
				update_pet_preview(dt, cur_shop :: PetShopDef, cur_r.pet_spec)
			else
				clear_pet_preview()
				G.set_pause_blur(true)
			end
			submit_pets_doc(rows, tabs, sel_idx, scroll_idx)
		end
		return menu_mode ~= ""
	end,
	draw = function(_self: any, _dt: number) end,
}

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
	if has_any_enclosure(enc.id) then
		hint("Enclosure Ready", enc.name .. " is already built at your residence.", 5)
		return
	end
	if charge_money(BUCKME, enc.price) then
		local hid = tostring(p.prop_id or "d320f240")
		built_enclosures[hid .. ":" .. enc.id] = true
		save_state()
		hint("Residence Upgraded", "Built " .. enc.name .. "! Physical enclosure placed in your yard.", 6)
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
		rec.hunger = math.max(0, rec.hunger - drop)
		if rec.hunger <= 0 then
			rec.starve_s = (rec.starve_s or 0) + hrs * 18.0
			-- If a home pet is left completely unfed for > 16h of sleep, trapped enclosed animals die & free pets run away!
			if rec.uid ~= active_pet_uid and (rec.starve_s or 0) >= 180.0 then
				if sp ~= nil then
					local nm = pet_display_name(rec, sp)
					local reason = if sp.enclosure_req ~= nil then (nm .. " starved in its enclosure") else (nm .. " ran away looking for food")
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

	if ok_gui and type(GameUI) == "table" and type(GameUI.update) == "function" then
		pcall(GameUI.update)
	end
	if boot_s > 4.0 then ensure_blips() end
	npc_cast:tick(step)
	home_pet_cast:tick(step)
	pet_prev_cast:tick(step)
	Talk.tick(step)
	Cinematics.tick(step)
	local do_tether = (math.floor(boot_s * 0.4) ~= math.floor((boot_s - step) * 0.4))

	-- 1. Handle active pet spawn job
	if pet_spawn_job ~= nil then
		local j = pet_spawn_job
		j.waited += step
		if j.phase == "load" then
			if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", j.spec.model) == true then
				if ncall("VISE::_CREATE_PED", "u64,v3,f32->i32", j.spec.model, j.x, j.y, j.z, 0.0) == 1 then
					j.phase = "find"
					j.waited = 0
				else
					ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.spec.model)
					pet_spawn_job = nil
				end
			elseif j.waited > 6.0 then
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.spec.model)
				pet_spawn_job = nil
			end
		elseif j.phase == "find" then
			local target = string.upper(j.spec.model)
			local found: string? = nil
			local best_d2 = 25.0 * 25.0
			for _, h in ipairs(World.get_all_peds(120)) do
				if exists(h) then
					local m = ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
					if type(m) == "string" and string.upper(m) == target then
						local vx, vy, vz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
						if vx and vy and vz then
							local d2 = (vx - j.x) * (vx - j.x) + (vy - j.y) * (vy - j.y)
							if d2 < best_d2 then best_d2 = d2; found = h end
						end
					end
				end
			end
			if found ~= nil then
				pet_handle = found
				configure_loyal_pet(found, j.spec, true)
				register_active_pet_focus(j.rec, j.spec, found)
				local player = ncall("PLAYER::PLAYER_PED_ID", "->h")
				if adopt_cin_pending ~= nil then
					local cin = adopt_cin_pending
					adopt_cin_pending = nil
					-- R13: Play unobstructed Jason/Lucia petting cinematic, then show confirmation banner cleanly on_done!
					Cinematics.play_pet_adoption(found, cin.is_domestic, function()
						local p2 = ncall("PLAYER::PLAYER_PED_ID", "->h")
						if exists(p2) and exists(found) then command_follow(found, p2) end
						hint("Companion Adopted", (cin.name or j.spec.name) .. " is now at your side! Focus (LT / Right-Click) to pet, feed, or command.", 6)
					end)
				elseif exists(player) then
					command_follow(found, player)
				end
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.spec.model)
				pet_spawn_job = nil
			elseif j.waited > 3.5 then
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.spec.model)
				pet_spawn_job = nil
			end
		end
	end

	-- 2. Active Companion AI, Hunger, Combat Defense & Live Map Blip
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
				-- Passive hunger decay across active + home pets
				if cfg.hunger_enabled then
					rec.hunger = math.max(0, rec.hunger - step * 0.025)
					for _, other in ipairs(owned_pets) do
						if other.uid ~= rec.uid then
							other.hunger = math.max(0, other.hunger - step * 0.010)
						end
					end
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
						-- Player exited vehicle -> hop pet out beside player smoothly!
						local pet_in = ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", pet_handle, false) == true
						if pet_in then
							local ph = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", player) or 0.0
							ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->",
								pet_handle, px - math.sin(ph) * 1.8, py + math.cos(ph) * 1.8, pz + 0.15, false, false, false, 0)
							command_follow(pet_handle :: string, player)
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
				if exists(ph_e) and ph_e ~= player and ph_e ~= pet_handle and ph_e ~= pet_prev_ent then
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
					max_dist = 6.0,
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
										home_prop_id = "d320f240",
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

	-- 3. Pet Shop NPCs + Contextual Booth Props + Physical Yard Enclosures & Resting Home Pets
	if menu_mode == "" and px and py and pz then
		for _, s in ipairs(PET_SHOPS) do
			local d = dist2d(px, py, s.x, s.y)
			if d < 65.0 then
				Talk.ensure_venue_props("petshop_" .. s.id, PET_SHOP_KITS[s.id], s.x, s.y, s.z, s.h)
			elseif d > 105.0 then
				Talk.release_venue_props("petshop_" .. s.id)
			end
			if d < 65.0 and not npc_spawned[s.id] then
				npc_wait_t[s.id] = (npc_wait_t[s.id] or 0.0) + step
				local gz = local_ground_z(s.x, s.y, s.z)
				if gz ~= nil or (d < 40.0 and npc_wait_t[s.id] >= 1.2) then
					local spawn_z = gz or s.z
					npc_spawned[s.id] = true
					npc_cast:spawn_async({
						model = s.npc_model, x = s.x, y = s.y, z = spawn_z, heading = s.h,
						snap_ground = false, invincible = true, block_non_temp_events = true,
						mission_entity = true, behavior = "none", tag = s.id,
					}, function(p2, _err)
						if p2 ~= nil and exists(p2) then
							npc_handles[s.id] = p2
							Talk.setup_living_npc(p2, s.npc_scenario, s.h)
							register_pet_shop_focus(s, p2)
						else
							npc_spawned[s.id] = false
						end
					end)
				end
			elseif d >= 85.0 then
				npc_wait_t[s.id] = 0.0
			elseif do_tether and d < 60.0 and npc_handles[s.id] ~= nil then
				local gz = local_ground_z(s.x, s.y, s.z) or s.z
				Talk.maintain_living_npc(npc_handles[s.id], s.x, s.y, gz, s.h, s.npc_scenario)
				register_pet_shop_focus(s, npc_handles[s.id])
			end
		end
		tick_world_enclosures_and_home_pets(step, px, py)
	end

	Focus.tick(step, menu_mode ~= "" or Cinematics.is_active())
	UI.tick(step)
end)

vise.on_unload(function(reason: string)
	if reason == "shutdown" then return end
	pcall(Focus.clear_all)
	pcall(Cinematics.stop)
	pcall(close_menu, false)
	pcall(clear_pet_preview)
	for _, s in ipairs(PET_SHOPS) do pcall(Talk.release_venue_props, "petshop_" .. s.id) end
	pcall(despawn_active_pet)
	pcall(cleanup_all_enclosures)
	pcall(clear_blips)
	pcall(function() npc_cast:cleanup() end)
	pcall(function() home_pet_cast:cleanup() end)
	pcall(function() pet_prev_cast:cleanup() end)
end)
