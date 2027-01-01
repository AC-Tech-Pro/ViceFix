--!strict
-- Leonida Street Substances, Dealers & World Drug Bag Catalog (`lib/leonida_drugs_catalog.luau`)
--
-- Pure data catalog decoupled for future SixM client/server portability:
--   * 7 balanced substances modeled after authentic GTA VI 1.0.2.1 `am_ld_commodities.rpf` drug props.
--   * Real GTA VI 1.0.2.1 bag hashes for live world `LT`/`RMB` Focus pinching into Personal Stash.
--   * Real story drug contact models (`cs_tyrone_russo`, `cs_dook`) + regional street plugs with
--     distinct stock & regional buy/sell pricing (resell ALWAYS strictly below purchase price!).

local M = {}

export type DrugDef = {
	id: string,
	name: string,
	street_name: string,
	desc: string,
	base_buy: number,
	base_sell: number, -- Always strictly lower than base_buy!
	max_carry: number,
	duration_s: number,
	addiction_gain: number,
	-- Balanced physiological effects (scaled down by rapid-use tolerance!)
	stamina_mult: number,      -- >1 faster recharge, <1 slower
	move_mult: number,         -- sprint/move speed multiplier
	focus_rate: number,        -- special/focus meter change per second
	defense_mult: number,      -- damage resistance multiplier
	immediate_hp: number,      -- negative = instant health toll, positive = temp boost
	temp_hp_bonus: number,     -- temporary extra health buffer (followed by crash!)
	comedown_hp: number,       -- negative = health hit when drug wears off
	drunk_level: number,       -- 0.0..0.45 visual sway
	timecycle: string,         -- GTA VI timecycle modifier name
	anim_kind: "snort" | "smoke" | "pill" | "drink",
	prop_hash: string,
	bag_hashes: { string },
}

-- Verified GTA VI 1.0.2.1 `am_ld_commodities.rpf` & `am_ld_drugs.rpf` 64-bit model hashes
M.DRUGS = {
	{
		id = "cocaine",
		name = "Cocaine",
		street_name = "Vice Snow (Bump)",
		desc = "Sharp adrenaline and near-endless sprint energy, with a rapid cardiovascular health toll and harsher crash on repeat bumps.",
		base_buy = 450, base_sell = 270, max_carry = 8,
		duration_s = 90.0, addiction_gain = 24.0,
		stamina_mult = 1.65, move_mult = 1.14, focus_rate = 1.10, defense_mult = 1.05,
		immediate_hp = -12, temp_hp_bonus = 0, comedown_hp = -8, drunk_level = 0.0,
		timecycle = "MP_corona_switch", anim_kind = "snort",
		prop_hash = "0x700A7B9C80F38305", -- vise-validate: model-hash (prop_am_com_drugs_coke_bagged_01a)
		bag_hashes = {
			"0x700A7B9C80F38305", -- vise-validate: model-hash (prop_am_com_drugs_coke_bagged_01a)
			"0x016D1AEB8A3E48D9", -- vise-validate: model-hash (prop_am_com_drugs_coke_bagged_01b)
			"0xE9B93D92C153ECB5", -- vise-validate: model-hash (prop_am_com_drugs_coke_bagged_07a)
			"0x3599C138B724163D", -- vise-validate: model-hash (prop_am_com_drugs_coke_bagged_08a)
			"0xC02B1330023C3C80", -- vise-validate: model-hash (prop_am_com_drugs_coke_bagged_cc_01a)
			"0x33812FEADA58AB2F", -- vise-validate: model-hash (prop_am_com_drugs_coke_bagged_crowex_01a)
			"0xCBB396010E97BBD7", -- vise-validate: model-hash (prop_am_com_drugs_coke_bagged_crowex_01b)
			"0x53F5C08B01E85891", -- vise-validate: model-hash (prop_am_com_drugs_coke_bagged_mymy_01a)
			"0x9DD354F039C69EC7", -- vise-validate: model-hash (prop_am_com_drugs_coke_bagged_pn_01a)
			"0xDDDCF9C971EFC8D6", -- vise-validate: model-hash (prop_am_com_drugs_coke_bagged_pn_01b)
			"0x43D7F2A355812703", -- vise-validate: model-hash (prop_am_com_drugs_coke_bagged_sc_01a)
		},
	},
	{
		id = "weed",
		name = "Cannabis",
		street_name = "Leonida Kush (Joint)",
		desc = "Steady Focus recharge and calm nerves with mild pain relief, traded for slower sprinting and a warm coastal haze.",
		base_buy = 130, base_sell = 75, max_carry = 10,
		duration_s = 110.0, addiction_gain = 10.0,
		stamina_mult = 0.85, move_mult = 0.86, focus_rate = 1.45, defense_mult = 1.08,
		immediate_hp = 8, temp_hp_bonus = 0, comedown_hp = 0, drunk_level = 0.14,
		timecycle = "stoned", anim_kind = "smoke",
		prop_hash = "0x6617D8869E9FB710", -- vise-validate: model-hash (prop_am_com_drugs_weed_bagged_01a)
		bag_hashes = {
			"0x6617D8869E9FB710", -- vise-validate: model-hash (prop_am_com_drugs_weed_bagged_01a)
		},
	},
	{
		id = "meth",
		name = "Crystal Meth",
		street_name = "Gellhorn Crystal",
		desc = "High combat grit, damage resistance, and relentless stamina — severely drains health and spikes addiction quickly.",
		base_buy = 390, base_sell = 215, max_carry = 6,
		duration_s = 105.0, addiction_gain = 30.0,
		stamina_mult = 1.80, move_mult = 1.18, focus_rate = 0.90, defense_mult = 1.28,
		immediate_hp = -16, temp_hp_bonus = 0, comedown_hp = -14, drunk_level = 0.12,
		timecycle = "drug_flying_base", anim_kind = "snort",
		prop_hash = "0x4622341466E1FC28", -- vise-validate: model-hash (prop_am_com_drugs_meth_bagged_01a)
		bag_hashes = {
			"0x4622341466E1FC28", -- vise-validate: model-hash (prop_am_com_drugs_meth_bagged_01a)
			"0x6CE1C77FC589BB0A", -- vise-validate: model-hash (prop_am_com_drugs_meth_cellerica_01a)
		},
	},
	{
		id = "lean",
		name = "Codeine Lean",
		street_name = "Vice Syrup (Double Cup)",
		desc = "Grants a heavy temporary health buffer and steady nerves, followed by a sluggish movement drop and hard life crash when it fades.",
		base_buy = 240, base_sell = 140, max_carry = 6,
		duration_s = 95.0, addiction_gain = 22.0,
		stamina_mult = 0.72, move_mult = 0.80, focus_rate = 0.75, defense_mult = 1.15,
		immediate_hp = 0, temp_hp_bonus = 35, comedown_hp = -26, drunk_level = 0.22,
		timecycle = "drug_wobbly", anim_kind = "drink",
		prop_hash = "0xF81445744FAB7A58", -- vise-validate: model-hash (prop_am_drinkable_lean_cup_01a)
		bag_hashes = {
			"0x984F3DE9F93EE2CD", -- vise-validate: model-hash (prop_am_com_drugs_lean_bagged_01a)
		},
	},
	{
		id = "molly",
		name = "Ecstasy / Molly",
		street_name = "Starlight Roll (Cap)",
		desc = "Euphoric stamina and fast Focus recovery under Vice City lights, followed by a dehydrating health comedown.",
		base_buy = 280, base_sell = 160, max_carry = 8,
		duration_s = 95.0, addiction_gain = 18.0,
		stamina_mult = 1.40, move_mult = 1.08, focus_rate = 1.65, defense_mult = 1.0,
		immediate_hp = -4, temp_hp_bonus = 0, comedown_hp = -14, drunk_level = 0.16,
		timecycle = "Bloom", anim_kind = "pill",
		prop_hash = "0xAB291F1A62BEA86E", -- vise-validate: model-hash (prop_am_com_drugs_molly_bag_small_01a)
		bag_hashes = {
			"0x99B4D5245434442A", -- vise-validate: model-hash (prop_am_com_drugs_ecstacy_bagged_01a)
			"0xAB291F1A62BEA86E", -- vise-validate: model-hash (prop_am_com_drugs_molly_bag_small_01a)
		},
	},
	{
		id = "shrooms",
		name = "Psilocybin Shrooms",
		street_name = "Everglades Caps",
		desc = "Heightens deep Focus and slows perception drain, traded for wobbly footing and reduced sprint speed.",
		base_buy = 210, base_sell = 120, max_carry = 6,
		duration_s = 115.0, addiction_gain = 11.0,
		stamina_mult = 0.80, move_mult = 0.88, focus_rate = 2.05, defense_mult = 1.0,
		immediate_hp = -3, temp_hp_bonus = 0, comedown_hp = -4, drunk_level = 0.28,
		timecycle = "drug_drive_blend01", anim_kind = "pill",
		prop_hash = "0xB70B0947AD626E7B", -- vise-validate: model-hash (prop_am_com_drugs_mushrooms_bagged_01a)
		bag_hashes = {
			"0xB70B0947AD626E7B", -- vise-validate: model-hash (prop_am_com_drugs_mushrooms_bagged_01a)
		},
	},
	{
		id = "acid",
		name = "LSD / Acid",
		street_name = "Vice Blotter Tab",
		desc = "Unlocks prolonged Focus clarity and intense visual distortion, taking a minor mental health toll as it peaks.",
		base_buy = 260, base_sell = 145, max_carry = 6,
		duration_s = 125.0, addiction_gain = 13.0,
		stamina_mult = 0.90, move_mult = 0.95, focus_rate = 2.35, defense_mult = 0.94,
		immediate_hp = -8, temp_hp_bonus = 0, comedown_hp = -6, drunk_level = 0.34,
		timecycle = "drug_drive_blend02", anim_kind = "pill",
		prop_hash = "0xD272163847A7E566", -- vise-validate: model-hash (prop_am_com_drugs_acid_bagged_01a)
		bag_hashes = {
			"0xD272163847A7E566", -- vise-validate: model-hash (prop_am_com_drugs_acid_bagged_01a)
		},
	},
} :: { DrugDef }

M.BY_ID = {} :: { [string]: DrugDef }
M.BAG_HASH_TO_DRUG = {} :: { [string]: DrugDef }
for _, d in ipairs(M.DRUGS) do
	M.BY_ID[d.id] = d
	for _, bh in ipairs(d.bag_hashes) do
		M.BAG_HASH_TO_DRUG[string.upper(bh)] = d
	end
end

-- Real GTA VI story drug buyers/contacts + street buyer/dealer/cartel/gang contacts
-- (adopted dynamically wherever Rockstar spawns them across Leonida!)
M.STORY_BUYER_MODELS = {
	["0x62052CE2A2E08B1C"] = { id = "tyrone",      name = "Tyrone Russo",    price_mult = 0.95, stock = { "cocaine", "weed", "lean", "molly" } }, -- vise-validate: model-hash
	["0x5CFAFD8AF4307F63"] = { id = "tyrone",      name = "Tyrone",          price_mult = 0.95, stock = { "cocaine", "weed", "lean", "molly" } }, -- vise-validate: model-hash
	["0xC2BDC94330BA6E27"] = { id = "dook",        name = "Dook",            price_mult = 0.90, stock = { "meth", "cocaine", "acid", "shrooms" } }, -- vise-validate: model-hash
	["0x16EF8D8FBB7F364E"] = { id = "goon_joe",    name = "Street Connect",  price_mult = 1.00, stock = { "cocaine", "weed", "lean", "molly" } }, -- vise-validate: model-hash (cs_dealergoon_joe)
	["0x9F1EA99D70037EDB"] = { id = "goon_milton", name = "Corner Plug",     price_mult = 1.00, stock = { "cocaine", "meth", "weed", "acid" } },  -- vise-validate: model-hash (cs_dealergoon_milton)
	["0xF469F100A0C99134"] = { id = "street_city", name = "Street Buyer",    price_mult = 1.05, stock = { "weed", "cocaine", "molly", "lean" } }, -- vise-validate: model-hash (a_m_x_aa_criminalcity_casual_mixed_mid_00)
	["0xBDA922EA28C10A17"] = { id = "street_cr",   name = "Alley Buyer",     price_mult = 1.04, stock = { "cocaine", "meth", "lean", "molly" } }, -- vise-validate: model-hash (a_m_x_aa_criminalcitycrime_casual_mixed_mid_00)
	["0xCFEB96B30B150631"] = { id = "street_rur",  name = "Backroad Buyer",  price_mult = 0.96, stock = { "meth", "weed", "shrooms", "acid" } },  -- vise-validate: model-hash (a_m_x_aa_criminalrural_casual_mixed_mid_00)
	["0xBE87B459DB325423"] = { id = "street_in",   name = "Block Buyer",     price_mult = 1.02, stock = { "weed", "lean", "molly", "cocaine" } }, -- vise-validate: model-hash (a_m_y_aa_criminalinnercity_casual_mixed_low_00)
	["0xF77E3D519688C722"] = { id = "junkie_m",    name = "Street Buyer",    price_mult = 1.08, stock = { "weed", "meth", "lean" } },             -- vise-validate: model-hash (a_m_x_aa_junkie_mixed_mixed_low_00)
	["0x3DEF2922A3D1AF6B"] = { id = "junkie_f",    name = "Street Buyer",    price_mult = 1.08, stock = { "weed", "molly", "acid" } },            -- vise-validate: model-hash (a_f_x_aa_junkie_mixed_mixed_low_00)
	["0x052C28DD4E645BE0"] = { id = "cartel",      name = "Cartel Contact",  price_mult = 0.92, stock = { "cocaine", "meth", "acid", "molly" } }, -- vise-validate: model-hash (g_m_m_coa_cartel_00)
	["0x7A0C70B1A3894E98"] = { id = "narco",       name = "Drop-Off Broker", price_mult = 0.94, stock = { "cocaine", "weed", "shrooms", "lean" } }, -- vise-validate: model-hash (g_m_m_cmp_narbr_00)
	["0xAC60C214EDB55AB7"] = { id = "ecstasy_g",   name = "Club Connect",    price_mult = 1.06, stock = { "molly", "acid", "cocaine", "lean" } }, -- vise-validate: model-hash (g_m_m_cmp_ectsy_00)
	["0x932B9BE7DE2F92F8"] = { id = "shroom_g",    name = "Grower Contact",  price_mult = 0.95, stock = { "shrooms", "weed", "acid" } },          -- vise-validate: model-hash (g_m_m_cmp_cmush_00)
}

-- Full in-game bag base loot cash value (used to scale `ENTITY::_SET_LOOT_CASH_AMOUNT` proportionally on pinch!)
M.BAG_BASE_LOOT_VALUE = {
	cocaine = 1500,
	weed    = 500,
	meth    = 1300,
	lean    = 850,
	molly   = 1000,
	shrooms = 750,
	acid    = 900,
}

export type DealerSite = {
	id: string,
	name: string,
	neighborhood: string,
	model: string,
	x: number, y: number, z: number, h: number,
	price_mult: number,
	sell_mult: number, -- Always <= 0.72 of buy price
	stock: { string },
	active_hours: { number }, -- { start_hour, end_hour } (wraps past midnight)
	greet_jason: string,
	greet_lucia: string,
}

M.DEALERS = {
	{
		id = "plug_tyrone_connect",
		name = "T-Bone (Tyrone's Crew)",
		neighborhood = "Little Cuba / Midtown",
		model = "0xF469F100A0C99134", -- vise-validate: model-hash (a_m_x_aa_criminalcity_casual_mixed_mid_00)
		x = -804.20, y = -541.50, z = 3.40, h = 1.65,
		price_mult = 0.94, sell_mult = 0.65,
		stock = { "cocaine", "weed", "lean", "molly" },
		active_hours = { 10, 4 },
		greet_jason = "Tyrone said you move weight. Need personal bumps, lean, or offloading pocket stash?",
		greet_lucia = "Lucia — Tyrone vouched for you. Best snow and syrup on this side of the bridge.",
	},
	{
		id = "plug_dook_gellhorn",
		name = "Dook's Runner",
		neighborhood = "Port Gellhorn Strip",
		model = "0xCFEB96B30B150631", -- vise-validate: model-hash (a_m_x_aa_criminalrural_casual_mixed_mid_00)
		x = -5295.40, y = 3440.10, z = 65.50, h = 3.10,
		price_mult = 0.88, sell_mult = 0.60,
		stock = { "meth", "shrooms", "acid", "cocaine" },
		active_hours = { 14, 6 },
		greet_jason = "Port Gellhorn prices, no tourist tax. Crystal, caps, tabs — or sell back whatever's in your pocket.",
		greet_lucia = "Keep your voice down out here. You buying heavy stuff or unloading your personal stash?",
	},
	{
		id = "plug_ocean_beach",
		name = "Rico (Club Plug)",
		neighborhood = "Ocean Beach Back-Alley",
		model = "0xA7B3C88937C4FF93", -- vise-validate: model-hash (a_m_y_aa_clubgaycasual_nightlife_mixed_mid_00)
		x = 1862.50, y = 1528.40, z = 12.10, h = 4.65,
		price_mult = 1.12, sell_mult = 0.68,
		stock = { "molly", "cocaine", "weed", "acid", "lean" },
		active_hours = { 18, 8 },
		greet_jason = "Club crowd pays premium, man. Clean rolls, pure Vice snow, double cups — what you need?",
		greet_lucia = "Ocean Beach special, Lucia. Top-shelf rolls and snow if you're heading out tonight.",
	},
} :: { DealerSite }

-- Exact RPF9-decoded GTA VI 1.0.2.1 native `con_deal` / `contact_dealer` & `dealer_summon`
-- street resale & vehicle-trunk drop-off zones (`americasstory000/{contact_dealer,dealer_summon,int_plnsh_deal_speedzone}/all.zmt`)!
-- Always resells strictly <= 70% of buy price via `M.sell_price(drug, zone.sell_mult)`.
export type ConDealZone = {
	id: string,
	name: string,
	buyer_name: string,
	x: number, y: number, z: number,
	radius: number,
	sell_mult: number,
	allow_trunk: boolean,
	stock: { string },
}

M.CON_DEAL_ZONES = {
	-- Tyrone Russo's Contact Dealer Apartment & Trunk Parking Zone (`con_deal` / `sn_11_contact_dealer_apartment`)
	{
		id = "con_tyrone_apt", name = "Tyrone's Suburbs North Drop-Off", buyer_name = "Tyrone Russo (Trunk Drop)",
		x = -813.63, y = 1420.13, z = 7.10, radius = 26.0, sell_mult = 0.68, allow_trunk = true,
		stock = { "cocaine", "weed", "lean", "molly", "meth", "shrooms", "acid" },
	},
	-- All 9 native `dealer_summon/all.zmt` street drop-off zones across Leonida
	{
		id = "ds_vice_beach", name = "Vice Beach Deal Spot", buyer_name = "Beach Connect (Drop-Off)",
		x = 1499.38, y = 516.86, z = 4.20, radius = 24.0, sell_mult = 0.66, allow_trunk = true,
		stock = { "cocaine", "weed", "molly", "lean", "acid", "shrooms", "meth" },
	},
	{
		id = "ds_downtown_w", name = "Downtown West Drop-Off", buyer_name = "Midtown Broker (Drop-Off)",
		x = -1204.16, y = 107.91, z = 10.50, radius = 24.0, sell_mult = 0.65, allow_trunk = true,
		stock = { "cocaine", "weed", "molly", "lean", "acid", "shrooms", "meth" },
	},
	{
		id = "ds_belville", name = "Belville North Deal Zone", buyer_name = "Belville Contact (Drop-Off)",
		x = -1367.08, y = 2871.87, z = 14.50, radius = 26.0, sell_mult = 0.64, allow_trunk = true,
		stock = { "cocaine", "weed", "lean", "molly", "meth", "shrooms", "acid" },
	},
	{
		id = "ds_hamlet_s", name = "Hamlet South Drop-Off", buyer_name = "Hamlet Connect (Drop-Off)",
		x = -2614.84, y = -3287.87, z = 6.70, radius = 26.0, sell_mult = 0.63, allow_trunk = true,
		stock = { "weed", "lean", "cocaine", "meth", "molly", "shrooms", "acid" },
	},
	{
		id = "ds_hamlet_strip", name = "Hamlet Strip Trunk Drop", buyer_name = "Strip Buyer (Drop-Off)",
		x = -2681.58, y = -3436.41, z = 6.62, radius = 24.0, sell_mult = 0.64, allow_trunk = true,
		stock = { "weed", "lean", "cocaine", "meth", "molly", "shrooms", "acid" },
	},
	{
		id = "ds_watson_lake", name = "Watson Lake / Ambrosia Drop", buyer_name = "Ambrosia Runner (Drop-Off)",
		x = -4784.63, y = -3221.61, z = 6.40, radius = 28.0, sell_mult = 0.62, allow_trunk = true,
		stock = { "meth", "weed", "shrooms", "acid", "cocaine", "lean", "molly" },
	},
	{
		id = "ds_kelly_county", name = "Kelly County North Drop-Off", buyer_name = "Dook's County Drop",
		x = -2970.24, y = 3977.06, z = 24.00, radius = 28.0, sell_mult = 0.61, allow_trunk = true,
		stock = { "meth", "shrooms", "acid", "weed", "cocaine", "lean", "molly" },
	},
	{
		id = "ds_gellhorn_nw", name = "Port Gellhorn NW Drop-Off", buyer_name = "Gellhorn Contact (Drop-Off)",
		x = -6869.29, y = 3736.35, z = 14.00, radius = 28.0, sell_mult = 0.61, allow_trunk = true,
		stock = { "meth", "cocaine", "acid", "shrooms", "weed", "lean", "molly" },
	},
	{
		id = "ds_capri_w", name = "West Coast Capri Drop-Off", buyer_name = "West Coast Broker (Drop-Off)",
		x = -6807.14, y = 376.64, z = 6.00, radius = 26.0, sell_mult = 0.65, allow_trunk = true,
		stock = { "cocaine", "molly", "acid", "weed", "lean", "shrooms", "meth" },
	},
	-- Native Stash Plane Deal Speedzone (`int_plnsh_deal_speedzone/all.zmt`)
	{
		id = "ds_airstrip_stash", name = "Airstrip Stash Drop-Off", buyer_name = "Cartel Drop Contact",
		x = -5892.00, y = -2458.00, z = 2.00, radius = 32.0, sell_mult = 0.67, allow_trunk = true,
		stock = { "cocaine", "meth", "weed", "acid", "molly", "lean", "shrooms" },
	},
} :: { ConDealZone }

function M.buy_price(drug: DrugDef, dealer_mult: number): number
	return math.max(25, math.floor(drug.base_buy * dealer_mult + 0.5))
end

function M.sell_price(drug: DrugDef, sell_mult: number): number
	-- Strictly always less than purchase price (capped <= 72% of cheapest buy price)
	local raw = math.floor(drug.base_sell * (0.90 + sell_mult * 0.25) + 0.5)
	local cap = math.floor(drug.base_buy * 0.70)
	return math.max(15, math.min(raw, cap))
end

return M
