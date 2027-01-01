--!strict
-- Leonida Physical Multi-Class Vehicle Storage & World Residence (`scripts/lib/leonida_storage.luau`)
--
-- Every owned Car, Bike, Boat, Plane, and Helicopter physically resides in a real world slot:
--   * Free Starter / Dealer Holding Bays (1 pickup slot per class, so first purchase always has a home!)
--   * Buyable Marinas (realistic vessel length limits: 36 ft small dock, 60 ft marina, 100 ft superyacht pier)
--   * Buyable Airfields & Helipads (realistic aircraft limits: 55 ft bush strip vs 75 ft VCIA jet hangar)
--   * Buyable Garages (Vice City Bayside, Pegassi Valet Vault, Gellhorn Track Garage)
--
-- When you walk/drive within 115m of any facility storing your vehicles, they physically spawn in their
-- exact slots so you can walk up and drive/sail/fly away!

local Catalog = require("leonida_catalog")
local World = require("world_helpers")

local Storage = {}

export type SlotDef = {
	label: string,
	accepts: { string }, -- subset of { "car", "boat", "plane", "heli" }
	max_len_ft: number,  -- realistic size cap (e.g. 36 ft small slip vs 100 ft superyacht berth)
	max_span_ft: number?, -- realistic wingspan cap for aircraft stands & helipads
	x: number,
	y: number,
	z: number,
	h: number,
}

export type FacilityDef = {
	id: string,
	name: string,
	area: string,
	kind: string,        -- "garage" | "marina" | "hangar" | "helipad" | "holding"
	price: number,       -- 0 = starter / dealer holding lot included free
	starter: boolean,
	icon: string,
	x: number,
	y: number,
	z: number,
	desc: string,
	slots: { SlotDef },
}

export type StoredVehicle = {
	uid: string,
	spec_id: string,
	facility_id: string,
	slot_idx: number,
	paid: number,
}

-- ---------------------------------------------------------------------------
-- Physical Storage Facilities Across Leonida (Realistic Limits & World Slots)
-- ---------------------------------------------------------------------------
Storage.FACILITIES = {
	-- Starter / Dealer Holding Bays (included free so you always have realistic initial capacity)
	{
		id = "fac_starter_carport",
		name = "Key Lento Carport & Lot",
		area = "Key Lento",
		kind = "garage",
		price = 0,
		starter = true,
		icon = "garage",
		x = -2344.7, y = -5544.5, z = 2.30,
		desc = "Starter residence driveway & carport holding up to 2 cars, bikes, or RVs.",
		slots = {
			{ label = "Driveway 1", accepts = { "car" }, max_len_ft = 36, x = -2344.71, y = -5544.48, z = 2.30, h = 4.51 },
			{ label = "Driveway 2", accepts = { "car" }, max_len_ft = 36, x = -2350.37, y = -5532.45, z = 2.90, h = 0.08 },
		},
	},
	{
		id = "fac_dealer_pickup_car",
		name = "Pegassi Plaza Pickup Bay",
		area = "Tequesta Retreat",
		kind = "holding",
		price = 0,
		starter = true,
		icon = "luxury_car",
		x = -46.20, y = -959.40, z = 9.73,
		desc = "Complimentary dealership holding bay (1 slot) at Sunrise Autos.",
		slots = {
			{ label = "Pickup Bay", accepts = { "car" }, max_len_ft = 36, x = -46.20, y = -959.40, z = 9.73, h = 1.06 },
		},
	},
	{
		id = "fac_keys_small_dock",
		name = "Key Lento Small-Craft Dock",
		area = "Key Lento",
		kind = "marina",
		price = 0,
		starter = true,
		icon = "boat",
		x = -3238.0, y = -6498.0, z = 0.35,
		desc = "Starter dockside slips (2 slips, max 38 ft) for kayaks, jet skis, skiffs & runabouts.",
		slots = {
			{ label = "Slip A (<=38 ft)", accepts = { "boat" }, max_len_ft = 38, x = -3238.0, y = -6498.0, z = 0.35, h = 5.95 },
			{ label = "Slip B (<=38 ft)", accepts = { "boat" }, max_len_ft = 38, x = -3228.0, y = -6486.0, z = 0.35, h = 5.95 },
		},
	},
	-- Buyable Garages (35 Standalone Buyable Car Garages & Collector Lots Across Leonida!)
	{
		id = "fac_bayside_garage",
		name = "Vice Bayside Collector Lot",
		area = "Decor District, Vice City",
		kind = "garage",
		price = 45000,
		starter = false,
		icon = "garage",
		x = -203.78, y = 2027.44, z = 2.29,
		desc = "Private 4-bay Vice City lot for street cars, sports classics, bikes & RVs.",
		slots = {
			{ label = "Bay 1", accepts = { "car" }, max_len_ft = 36, x = -203.78, y = 2027.44, z = 2.29, h = 0.01 },
			{ label = "Bay 2", accepts = { "car" }, max_len_ft = 36, x = -203.68, y = 2036.53, z = 2.34, h = 1.59 },
			{ label = "Bay 3", accepts = { "car" }, max_len_ft = 36, x = -196.50, y = 2027.44, z = 2.29, h = 0.01 },
			{ label = "Bay 4", accepts = { "car" }, max_len_ft = 36, x = -196.50, y = 2036.53, z = 2.34, h = 1.59 },
		},
	},
	{
		id = "fac_ocean_vault",
		name = "Ocean Beach Level 2 Vault",
		area = "Ocean Beach, Vice City",
		kind = "garage",
		price = 165000,
		starter = false,
		icon = "garage",
		x = 1424.09, y = 1349.97, z = 6.80,
		desc = "Gated 6-bay Ocean Beach concrete deck tailored for supercars & luxury exotics.",
		slots = {
			{ label = "Vault 1", accepts = { "car" }, max_len_ft = 24, x = 1417.27, y = 1353.97, z = 6.79, h = 3.26 },
			{ label = "Vault 2", accepts = { "car" }, max_len_ft = 24, x = 1413.59, y = 1353.85, z = 6.79, h = 3.26 },
			{ label = "Vault 3", accepts = { "car" }, max_len_ft = 24, x = 1424.09, y = 1349.97, z = 6.80, h = 1.68 },
			{ label = "Vault 4", accepts = { "car" }, max_len_ft = 24, x = 1433.20, y = 1350.94, z = 6.80, h = 1.68 },
			{ label = "Vault 5", accepts = { "car" }, max_len_ft = 24, x = 1442.32, y = 1351.90, z = 6.79, h = 1.68 },
			{ label = "Vault 6", accepts = { "car" }, max_len_ft = 24, x = 1451.43, y = 1352.87, z = 6.79, h = 1.68 },
		},
	},
	{
		id = "fac_gellhorn_paddock",
		name = "Gellhorn Trackside Paddock",
		area = "Port Gellhorn",
		kind = "garage",
		price = 125000,
		starter = false,
		icon = "moto",
		x = -6712.03, y = 2297.54, z = 18.61,
		desc = "Six trackside paddock bays at Gellhorn Raceway for motorcycles, coupes, race cars & RVs.",
		slots = {
			{ label = "Pit Bay 1", accepts = { "car" }, max_len_ft = 36, x = -6696.60, y = 2316.09, z = 18.61, h = 0.88 },
			{ label = "Pit Bay 2", accepts = { "car" }, max_len_ft = 36, x = -6701.75, y = 2309.91, z = 18.61, h = 0.88 },
			{ label = "Pit Bay 3", accepts = { "car" }, max_len_ft = 36, x = -6712.03, y = 2297.54, z = 18.61, h = 0.88 },
			{ label = "Pit Bay 4", accepts = { "car" }, max_len_ft = 36, x = -6717.17, y = 2291.35, z = 18.61, h = 0.88 },
			{ label = "Pit Bay 5", accepts = { "car" }, max_len_ft = 36, x = -6727.46, y = 2278.98, z = 18.61, h = 0.88 },
			{ label = "Pit Bay 6", accepts = { "car" }, max_len_ft = 36, x = -6732.60, y = 2272.80, z = 18.61, h = 0.88 },
		},
	},
	{
		id = "fac_chips_lot",
		name = "Chip's Back Lot",
		area = "Key Lento",
		kind = "garage",
		price = 28000,
		starter = false,
		icon = "garage",
		x = -2503.64, y = -6046.41, z = 4.41,
		desc = "Discreet 2-bay Keys yard behind Chip's Body Shop with zero questions asked.",
		slots = {
			{ label = "Back Lot 1", accepts = { "car" }, max_len_ft = 36, x = -2503.64, y = -6046.41, z = 4.41, h = 4.22 },
			{ label = "Back Lot 2", accepts = { "car" }, max_len_ft = 36, x = -2508.20, y = -6041.80, z = 4.41, h = 4.22 },
		},
	},
	{
		id = "fac_tenth_ave_lot",
		name = "10th Avenue Lot",
		area = "La Perle, Vice City",
		kind = "garage",
		price = 30000,
		starter = false,
		icon = "garage",
		x = -755.34, y = 1668.00, z = 4.80,
		desc = "Budget 3-bay La Perle side lot tucked off NW 10th Ave for quick city stashes.",
		slots = {
			{ label = "Lot Bay 1", accepts = { "car" }, max_len_ft = 28, x = -751.09, y = 1663.31, z = 4.36, h = 0.94 },
			{ label = "Lot Bay 2", accepts = { "car" }, max_len_ft = 28, x = -763.24, y = 1665.22, z = 5.00, h = 0.27 },
			{ label = "Lot Bay 3", accepts = { "car" }, max_len_ft = 28, x = -755.34, y = 1675.09, z = 4.95, h = 2.13 },
		},
	},
	{
		id = "fac_monarch_warehouse",
		name = "Old Monarch Warehouse",
		area = "Sweetbay Road, Capri",
		kind = "garage",
		price = 75000,
		starter = false,
		icon = "garage",
		x = -6651.59, y = 485.08, z = 10.66,
		desc = "Five quiet storage bays beside the old Monarch Fiber warehouse in Capri.",
		slots = {
			{ label = "Monarch 1", accepts = { "car" }, max_len_ft = 36, x = -6652.44, y = 478.14, z = 10.57, h = 4.59 },
			{ label = "Monarch 2", accepts = { "car" }, max_len_ft = 36, x = -6652.02, y = 481.61, z = 10.62, h = 4.59 },
			{ label = "Monarch 3", accepts = { "car" }, max_len_ft = 36, x = -6651.59, y = 485.08, z = 10.66, h = 4.59 },
			{ label = "Monarch 4", accepts = { "car" }, max_len_ft = 36, x = -6651.16, y = 488.56, z = 10.72, h = 4.59 },
			{ label = "Monarch 5", accepts = { "car" }, max_len_ft = 36, x = -6650.73, y = 492.03, z = 10.79, h = 4.59 },
		},
	},
	{
		id = "fac_kalaga_camp",
		name = "Kalaga Backwoods Camp",
		area = "Mount Kalaga",
		kind = "garage",
		price = 60000,
		starter = false,
		icon = "garage",
		x = -2805.00, y = 7395.00, z = 70.50,
		desc = "Four mountain clearing spots in Mount Kalaga National Park built for off-roaders & RVs.",
		slots = {
			{ label = "Camp Spot 1", accepts = { "car" }, max_len_ft = 36, x = -2819.49, y = 7394.70, z = 70.82, h = 5.32 },
			{ label = "Camp Spot 2", accepts = { "car" }, max_len_ft = 36, x = -2813.60, y = 7403.83, z = 71.36, h = 0.84 },
			{ label = "Camp Spot 3", accepts = { "car" }, max_len_ft = 36, x = -2792.28, y = 7395.05, z = 69.61, h = 5.49 },
			{ label = "Camp Spot 4", accepts = { "car" }, max_len_ft = 36, x = -2788.13, y = 7361.76, z = 69.49, h = 4.53 },
		},
	},
	{
		id = "fac_pegassi_tower",
		name = "Pegassi East Tower Valet",
		area = "Tequesta Retreat, Vice City",
		kind = "garage",
		price = 240000,
		starter = false,
		icon = "luxury_car",
		x = -64.74, y = -953.18, z = 9.72,
		desc = "Three VIP valet spots along the Pegassi Residences brick circle for flagship hypercars.",
		slots = {
			{ label = "Valet 1", accepts = { "car" }, max_len_ft = 24, x = -74.29, y = -954.41, z = 9.74, h = 1.86 },
			{ label = "Valet 2", accepts = { "car" }, max_len_ft = 24, x = -64.74, y = -953.18, z = 9.72, h = 1.49 },
			{ label = "Valet 3", accepts = { "car" }, max_len_ft = 24, x = -54.12, y = -956.66, z = 9.73, h = 1.06 },
		},
	},
	{
		id = "05ed16a9",
		name = "Ocean Beach Double Garage",
		area = "Ocean Beach",
		kind = "garage",
		price = 68000,
		starter = false,
		icon = "garage",
		x = 1659.90, y = 446.06, z = 2.92,
		desc = "Two coastal steel-door lock-up bays steps off Ocean Beach Boulevard.",
		slots = {
			{ label = "Bay 1", accepts = { "car" }, max_len_ft = 32, x = 1659.90, y = 446.06, z = 2.92, h = 1.35 },
			{ label = "Bay 2", accepts = { "car" }, max_len_ft = 32, x = 1658.38, y = 439.09, z = 2.92, h = 1.35 },
		},
	},
	{
		id = "42185437",
		name = "North Canal Double Garage",
		area = "North Canal, Vice City",
		kind = "garage",
		price = 46000,
		starter = false,
		icon = "garage",
		x = -348.79, y = 1708.18, z = 3.74,
		desc = "Clean 2-bay canal-side lock-up in northern Vice City with fast highway egress.",
		slots = {
			{ label = "Bay 1", accepts = { "car" }, max_len_ft = 32, x = -348.79, y = 1708.18, z = 3.74, h = 1.06 },
			{ label = "Bay 2", accepts = { "car" }, max_len_ft = 32, x = -345.67, y = 1714.32, z = 3.74, h = 1.06 },
		},
	},
	{
		id = "0c91daf5",
		name = "Marsh Bend Garage",
		area = "South Leonida",
		kind = "garage",
		price = 14400,
		starter = false,
		icon = "garage",
		x = -2345.03, y = -3426.89, z = 9.47,
		desc = "Budget southern lock-up garage ideal for stashing getaway vehicles out of sight.",
		slots = {
			{ label = "Bay 1", accepts = { "car" }, max_len_ft = 32, x = -2345.03, y = -3426.89, z = 9.47, h = 1.59 },
			{ label = "Bay 2", accepts = { "car" }, max_len_ft = 32, x = -2351.20, y = -3427.10, z = 9.10, h = 1.59 },
		},
	},
	{
		id = "299521c5",
		name = "Crosstown Garage",
		area = "Crosstown, Vice City",
		kind = "garage",
		price = 25000,
		starter = false,
		icon = "garage",
		x = -1369.25, y = -379.58, z = 3.90,
		desc = "Wide industrial warehouse garage minutes from Sunrise Auto Center and downtown.",
		slots = {
			{ label = "Bay 1", accepts = { "car" }, max_len_ft = 36, x = -1369.25, y = -379.58, z = 3.90, h = 5.13 },
			{ label = "Bay 2", accepts = { "car" }, max_len_ft = 36, x = -1363.80, y = -384.20, z = 3.90, h = 5.13 },
		},
	},
	{
		id = "1a31c7f5",
		name = "Crosstown West Annex",
		area = "Vice City West",
		kind = "garage",
		price = 22000,
		starter = false,
		icon = "garage",
		x = -1407.90, y = -702.20, z = 3.60,
		desc = "Commercial steel shutter annex off Crosstown industrial spur.",
		slots = {
			{ label = "Annex 1", accepts = { "car" }, max_len_ft = 36, x = -1407.90, y = -702.20, z = 3.60, h = 1.57 },
			{ label = "Annex 2", accepts = { "car" }, max_len_ft = 36, x = -1402.40, y = -702.20, z = 3.60, h = 1.57 },
		},
	},
	{
		id = "5eebe2fe",
		name = "Underpass Garage",
		area = "Vice City Central",
		kind = "garage",
		price = 24000,
		starter = false,
		icon = "garage",
		x = -673.32, y = 1382.46, z = 3.39,
		desc = "Discreet concrete city lock-up tucked beneath central Vice City roadways.",
		slots = {
			{ label = "Bay 1", accepts = { "car" }, max_len_ft = 32, x = -673.32, y = 1382.46, z = 3.39, h = 5.60 },
			{ label = "Bay 2", accepts = { "car" }, max_len_ft = 32, x = -669.10, y = 1390.90, z = 3.50, h = 5.60 },
		},
	},
	{
		id = "c00677c7",
		name = "Kelly County Garage",
		area = "Kelly County",
		kind = "garage",
		price = 19500,
		starter = false,
		icon = "garage",
		x = -2924.00, y = 4213.85, z = 23.52,
		desc = "Rural 2-bay barn lock-up out in Kelly County ideal for trucks, muscle cars & RVs.",
		slots = {
			{ label = "Bay 1", accepts = { "car" }, max_len_ft = 36, x = -2924.00, y = 4213.85, z = 23.52, h = 2.05 },
			{ label = "Bay 2", accepts = { "car" }, max_len_ft = 36, x = -2918.80, y = 4218.60, z = 23.50, h = 2.05 },
		},
	},
	{
		id = "db6118b4",
		name = "Ocean Strip Garage",
		area = "Ocean Beach",
		kind = "garage",
		price = 52000,
		starter = false,
		icon = "garage",
		x = 1947.08, y = 862.62, z = 4.53,
		desc = "Clean beachside 2-bay shutter lock-up two blocks off the Ocean Beach strip.",
		slots = {
			{ label = "Bay 1", accepts = { "car" }, max_len_ft = 28, x = 1947.08, y = 862.62, z = 4.53, h = 4.59 },
			{ label = "Bay 2", accepts = { "car" }, max_len_ft = 28, x = 1947.50, y = 856.20, z = 4.53, h = 4.59 },
		},
	},
	{
		id = "f4b14cd5",
		name = "Key Lento Garage",
		area = "Key Lento",
		kind = "garage",
		price = 18500,
		starter = false,
		icon = "garage",
		x = -2325.73, y = -5705.73, z = 4.16,
		desc = "Sturdy island storage bay right off the Key Lento overseas highway.",
		slots = {
			{ label = "Bay 1", accepts = { "car" }, max_len_ft = 32, x = -2325.73, y = -5705.73, z = 4.16, h = 0.35 },
			{ label = "Bay 2", accepts = { "car" }, max_len_ft = 32, x = -2320.40, y = -5703.20, z = 4.16, h = 0.35 },
		},
	},
	{
		id = "f9a969e8",
		name = "Palm Key Garage",
		area = "Palm Key",
		kind = "garage",
		price = 15300,
		starter = false,
		icon = "garage",
		x = -3989.46, y = -3001.86, z = 5.27,
		desc = "Sturdy western keys garage with heavy steel shutter and clean highway access.",
		slots = {
			{ label = "Bay 1", accepts = { "car" }, max_len_ft = 32, x = -3989.46, y = -3001.86, z = 5.27, h = 3.29 },
			{ label = "Bay 2", accepts = { "car" }, max_len_ft = 32, x = -3987.40, y = -3010.20, z = 5.15, h = 3.29 },
		},
	},
	{
		id = "9eb155fe",
		name = "North Surf Garage",
		area = "North Beach",
		kind = "garage",
		price = 42500,
		starter = false,
		icon = "garage",
		x = 1511.30, y = 2052.30, z = 6.00,
		desc = "Clean beachside vault for exotics along Vice City's northern coastline.",
		slots = {
			{ label = "Bay 1", accepts = { "car" }, max_len_ft = 28, x = 1511.30, y = 2052.30, z = 6.00, h = 1.57 },
			{ label = "Bay 2", accepts = { "car" }, max_len_ft = 28, x = 1511.30, y = 2046.00, z = 6.00, h = 1.57 },
		},
	},
	{
		id = "b1d2df11",
		name = "Ocean Mile Garage",
		area = "Ocean Beach",
		kind = "garage",
		price = 50000,
		starter = false,
		icon = "garage",
		x = 1830.10, y = 1017.70, z = 4.10,
		desc = "Premier Ocean Beach storage bay steps from luxury condos and coastal hotels.",
		slots = {
			{ label = "Bay 1", accepts = { "car" }, max_len_ft = 28, x = 1830.10, y = 1017.70, z = 4.10, h = 3.14 },
			{ label = "Bay 2", accepts = { "car" }, max_len_ft = 28, x = 1824.20, y = 1017.70, z = 4.10, h = 3.14 },
		},
	},
	{
		id = "fac_euroform_alley",
		name = "Euroform Alley Lock-Up",
		area = "Tequesta, Vice City",
		kind = "garage",
		price = 38000,
		starter = false,
		icon = "garage",
		x = -1157.54, y = -89.45, z = 1.10,
		desc = "Discreet 2-bay roller-door alley storage right behind Euroform Automotive.",
		slots = {
			{ label = "Alley Bay 1", accepts = { "car" }, max_len_ft = 32, x = -1157.54, y = -89.45, z = 1.10, h = 3.17 },
			{ label = "Alley Bay 2", accepts = { "car" }, max_len_ft = 32, x = -1159.68, y = -85.78, z = 2.15, h = 1.57 },
		},
	},
	{
		id = "fac_euroform_roof",
		name = "Euroform Rooftop Deck",
		area = "Tequesta, Vice City",
		kind = "garage",
		price = 82000,
		starter = false,
		icon = "garage",
		x = -1080.22, y = -337.98, z = 28.68,
		desc = "Elevated 4-bay open-air parking structure deck overlooking central Tequesta.",
		slots = {
			{ label = "Deck 1", accepts = { "car" }, max_len_ft = 28, x = -1080.22, y = -337.98, z = 28.68, h = 5.02 },
			{ label = "Deck 2", accepts = { "car" }, max_len_ft = 28, x = -1085.60, y = -335.80, z = 28.68, h = 5.02 },
			{ label = "Deck 3", accepts = { "car" }, max_len_ft = 28, x = -1091.00, y = -333.60, z = 28.68, h = 5.02 },
			{ label = "Deck 4", accepts = { "car" }, max_len_ft = 28, x = -1074.80, y = -340.10, z = 28.68, h = 5.02 },
		},
	},
	{
		id = "fac_wildhog_workshop",
		name = "Wild Hog Point Barn",
		area = "Port Gellhorn West",
		kind = "garage",
		price = 44000,
		starter = false,
		icon = "garage",
		x = -7371.70, y = 3169.52, z = 4.94,
		desc = "Remote 3-bay rural workshop shelter at Wild Hog Point for off-roaders, muscle & RVs.",
		slots = {
			{ label = "Barn Bay 1", accepts = { "car" }, max_len_ft = 36, x = -7371.70, y = 3169.52, z = 4.94, h = 0.86 },
			{ label = "Barn Bay 2", accepts = { "car" }, max_len_ft = 36, x = -7366.20, y = 3174.10, z = 4.90, h = 0.86 },
			{ label = "Barn Bay 3", accepts = { "car" }, max_len_ft = 36, x = -7361.00, y = 3178.40, z = 4.85, h = 0.86 },
		},
	},
	{
		id = "fac_gellhorn_south_pits",
		name = "Gellhorn South Paddock",
		area = "Port Gellhorn",
		kind = "garage",
		price = 92000,
		starter = false,
		icon = "moto",
		x = -6784.03, y = 2210.94, z = 18.61,
		desc = "Four southern trackside pit stalls at Gellhorn Raceway with wide trailer & RV clearance.",
		slots = {
			{ label = "South Stall 1", accepts = { "car" }, max_len_ft = 36, x = -6778.89, y = 2217.13, z = 18.61, h = 0.88 },
			{ label = "South Stall 2", accepts = { "car" }, max_len_ft = 36, x = -6784.03, y = 2210.94, z = 18.61, h = 0.88 },
			{ label = "South Stall 3", accepts = { "car" }, max_len_ft = 36, x = -6794.31, y = 2198.57, z = 18.61, h = 0.88 },
			{ label = "South Stall 4", accepts = { "car" }, max_len_ft = 36, x = -6799.46, y = 2192.39, z = 18.61, h = 0.88 },
		},
	},
	{
		id = "fac_gellhorn_north_pits",
		name = "Gellhorn North Paddock",
		area = "Port Gellhorn",
		kind = "garage",
		price = 96000,
		starter = false,
		icon = "moto",
		x = -6825.17, y = 2161.46, z = 18.61,
		desc = "Four end-row raceway bays along the Gellhorn straight for collector bikes & track cars.",
		slots = {
			{ label = "End Stall 1", accepts = { "car" }, max_len_ft = 36, x = -6814.89, y = 2173.83, z = 18.61, h = 0.88 },
			{ label = "End Stall 2", accepts = { "car" }, max_len_ft = 36, x = -6825.17, y = 2161.46, z = 18.61, h = 0.88 },
			{ label = "End Stall 3", accepts = { "car" }, max_len_ft = 36, x = -6830.31, y = 2155.27, z = 18.61, h = 0.88 },
			{ label = "End Stall 4", accepts = { "car" }, max_len_ft = 36, x = -6835.46, y = 2149.09, z = 18.61, h = 0.88 },
		},
	},
	{
		id = "fac_salton_forecourt",
		name = "Salton Auto Storage Yard",
		area = "Salton, Vice City",
		kind = "garage",
		price = 54000,
		starter = false,
		icon = "garage",
		x = -1624.50, y = -1764.00, z = 4.47,
		desc = "Sunlit 3-bay paved yard adjacent to Salton Street Autos built for muscle cars & RVs.",
		slots = {
			{ label = "Salton Bay 1", accepts = { "car" }, max_len_ft = 36, x = -1624.50, y = -1764.00, z = 4.47, h = 2.35 },
			{ label = "Salton Bay 2", accepts = { "car" }, max_len_ft = 36, x = -1619.20, y = -1769.20, z = 4.47, h = 2.35 },
			{ label = "Salton Bay 3", accepts = { "car" }, max_len_ft = 36, x = -1614.00, y = -1774.40, z = 4.47, h = 2.35 },
		},
	},
	{
		id = "fac_hamlet_courtyard",
		name = "Hamlet Courtyard Lock-Up",
		area = "Hamlet",
		kind = "garage",
		price = 26000,
		starter = false,
		icon = "garage",
		x = -2652.00, y = -3204.00, z = 5.66,
		desc = "Quiet 2-bay residential courtyard lot in southern Hamlet.",
		slots = {
			{ label = "Courtyard 1", accepts = { "car" }, max_len_ft = 32, x = -2652.00, y = -3204.00, z = 5.66, h = 3.14 },
			{ label = "Courtyard 2", accepts = { "car" }, max_len_ft = 32, x = -2646.50, y = -3204.00, z = 5.66, h = 3.14 },
		},
	},
	{
		id = "fac_vcia_longterm",
		name = "VCIA Long-Term Vault",
		area = "Vice City Int'l",
		kind = "garage",
		price = 110000,
		starter = false,
		icon = "garage",
		x = -2592.00, y = -68.00, z = 3.26,
		desc = "Four secure airport-apron bays steps from Autograph Executive Aviation.",
		slots = {
			{ label = "Apron Bay 1", accepts = { "car" }, max_len_ft = 32, x = -2592.00, y = -68.00, z = 3.26, h = 3.60 },
			{ label = "Apron Bay 2", accepts = { "car" }, max_len_ft = 32, x = -2586.50, y = -64.50, z = 3.26, h = 3.60 },
			{ label = "Apron Bay 3", accepts = { "car" }, max_len_ft = 32, x = -2581.00, y = -61.00, z = 3.26, h = 3.60 },
			{ label = "Apron Bay 4", accepts = { "car" }, max_len_ft = 32, x = -2575.50, y = -57.50, z = 3.26, h = 3.60 },
		},
	},
	{
		id = "fac_bayside_promenade",
		name = "Bayside Promenade Lot",
		area = "Vice City Harbor",
		kind = "garage",
		price = 78000,
		starter = false,
		icon = "garage",
		x = -168.00, y = 405.00, z = 2.10,
		desc = "Three waterfront bays steps from Vice Dock Yachts & Premier Realty.",
		slots = {
			{ label = "Harbor Bay 1", accepts = { "car" }, max_len_ft = 28, x = -168.00, y = 405.00, z = 2.10, h = 5.55 },
			{ label = "Harbor Bay 2", accepts = { "car" }, max_len_ft = 28, x = -173.50, y = 400.50, z = 2.10, h = 5.55 },
			{ label = "Harbor Bay 3", accepts = { "car" }, max_len_ft = 28, x = -179.00, y = 396.00, z = 2.10, h = 5.55 },
		},
	},
	{
		id = "fac_peacock_shore",
		name = "Peacock Bay Shore Garage",
		area = "Peacock Bay",
		kind = "garage",
		price = 34000,
		starter = false,
		icon = "garage",
		x = -1076.94, y = -2230.56, z = 2.57,
		desc = "Two shorefront parking bays right outside Peacock Bay Pier 2.",
		slots = {
			{ label = "Shore Bay 1", accepts = { "car" }, max_len_ft = 32, x = -1076.94, y = -2230.56, z = 2.57, h = 3.61 },
			{ label = "Shore Bay 2", accepts = { "car" }, max_len_ft = 32, x = -1082.40, y = -2227.20, z = 2.57, h = 3.61 },
		},
	},
	{
		id = "fac_ambrosia_mill",
		name = "Ambrosia Mill Yard",
		area = "Ambrosia",
		kind = "garage",
		price = 32000,
		starter = false,
		icon = "garage",
		x = -4618.00, y = 3965.00, z = 14.50,
		desc = "Three industrial cane-country bays in Ambrosia with room for full-size RVs.",
		slots = {
			{ label = "Mill Bay 1", accepts = { "car" }, max_len_ft = 36, x = -4618.00, y = 3965.00, z = 14.50, h = 1.57 },
			{ label = "Mill Bay 2", accepts = { "car" }, max_len_ft = 36, x = -4618.00, y = 3972.00, z = 14.50, h = 1.57 },
			{ label = "Mill Bay 3", accepts = { "car" }, max_len_ft = 36, x = -4618.00, y = 3979.00, z = 14.50, h = 1.57 },
		},
	},
	{
		id = "fac_belville_strip",
		name = "Belville Suburban Bays",
		area = "Belville",
		kind = "garage",
		price = 39000,
		starter = false,
		icon = "garage",
		x = -1420.00, y = 2972.00, z = 14.90,
		desc = "Two clean paved suburban storage bays off Belville Boulevard.",
		slots = {
			{ label = "Belville 1", accepts = { "car" }, max_len_ft = 32, x = -1420.00, y = 2972.00, z = 14.90, h = 0.0 },
			{ label = "Belville 2", accepts = { "car" }, max_len_ft = 32, x = -1414.50, y = 2972.00, z = 14.90, h = 0.0 },
		},
	},
	{
		id = "fac_tallaloko_lodge_lot",
		name = "Tallaloko Alpine Lot",
		area = "Mount Kalaga",
		kind = "garage",
		price = 64000,
		starter = false,
		icon = "garage",
		x = -1928.00, y = 7035.00, z = 44.10,
		desc = "Three pine-lined mountain parking bays beside Tallaloko Lakeside Resort.",
		slots = {
			{ label = "Alpine 1", accepts = { "car" }, max_len_ft = 36, x = -1928.00, y = 7035.00, z = 44.10, h = 1.57 },
			{ label = "Alpine 2", accepts = { "car" }, max_len_ft = 36, x = -1922.50, y = 7035.00, z = 44.10, h = 1.57 },
			{ label = "Alpine 3", accepts = { "car" }, max_len_ft = 36, x = -1917.00, y = 7035.00, z = 44.10, h = 1.57 },
		},
	},
	{
		id = "fac_watson_boathouse_lot",
		name = "Watson Marsh Carport",
		area = "Watson Lake",
		kind = "garage",
		price = 31000,
		starter = false,
		icon = "garage",
		x = -4552.00, y = -2952.00, z = 2.60,
		desc = "Two waterfront gravel bays overlooking Watson Lake marshlands.",
		slots = {
			{ label = "Marsh 1", accepts = { "car" }, max_len_ft = 36, x = -4552.00, y = -2952.00, z = 2.60, h = 0.0 },
			{ label = "Marsh 2", accepts = { "car" }, max_len_ft = 36, x = -4546.50, y = -2952.00, z = 2.60, h = 0.0 },
		},
	},
	{
		id = "fac_ocean_drive_north",
		name = "Ocean Drive North Deck",
		area = "Ocean Beach, Vice City",
		kind = "garage",
		price = 135000,
		starter = false,
		icon = "luxury_car",
		x = 1948.50, y = 1562.00, z = 4.50,
		desc = "Four prime Ocean Drive parking bays right beside the Y Hotel beachfront strip.",
		slots = {
			{ label = "North Deck 1", accepts = { "car" }, max_len_ft = 28, x = 1948.50, y = 1562.00, z = 4.50, h = 4.71 },
			{ label = "North Deck 2", accepts = { "car" }, max_len_ft = 28, x = 1948.50, y = 1556.00, z = 4.50, h = 4.71 },
			{ label = "North Deck 3", accepts = { "car" }, max_len_ft = 28, x = 1948.50, y = 1550.00, z = 4.50, h = 4.71 },
			{ label = "North Deck 4", accepts = { "car" }, max_len_ft = 28, x = 1948.50, y = 1544.00, z = 4.50, h = 4.71 },
		},
	},
	-- Buyable Boat Marinas & Superyacht Pier
	{
		id = "fac_peacock_pier2",
		name = "Peacock Bay Pier 2 Slips",
		area = "Peacock Bay",
		kind = "marina",
		price = 48000,
		starter = false,
		icon = "boat",
		x = -928.72, y = -2478.26, z = 0.30,
		desc = "Two quiet end-of-pier slips (max 62 ft) at Peacock Bay for cruisers & sportfishers.",
		slots = {
			{ label = "Slip 33 (<=62 ft)", accepts = { "boat" }, max_len_ft = 62, x = -932.07, y = -2488.49, z = 0.30, h = 2.11 },
			{ label = "Slip 34 (<=62 ft)", accepts = { "boat" }, max_len_ft = 62, x = -914.42, y = -2476.68, z = 0.30, h = 5.26 },
		},
	},
	{
		id = "fac_vicedock_slips",
		name = "Vice Dock Marina Slips",
		area = "Vice City Harbor",
		kind = "marina",
		price = 85000,
		starter = false,
		icon = "yacht",
		x = -46.0, y = 498.0, z = 0.30,
		desc = "Three protected harbor slips (max 60 ft) for speedboats, sportfishers & express yachts.",
		slots = {
			{ label = "Harbor Slip 1 (<=60 ft)", accepts = { "boat" }, max_len_ft = 60, x = -46.0, y = 498.0, z = 0.30, h = 2.35 },
			{ label = "Harbor Slip 2 (<=60 ft)", accepts = { "boat" }, max_len_ft = 60, x = -62.0, y = 516.0, z = 0.30, h = 2.35 },
			{ label = "Harbor Slip 3 (<=60 ft)", accepts = { "boat" }, max_len_ft = 60, x = -78.0, y = 534.0, z = 0.30, h = 2.35 },
		},
	},
	{
		id = "fac_manatee_berths",
		name = "Manatee Superyacht Pier",
		area = "Penmarch Isle",
		kind = "marina",
		price = 260000,
		starter = false,
		icon = "yacht",
		x = 834.0, y = 1757.4, z = 0.30,
		desc = "Two deep-water Admiral Berths (up to 105 ft) required for large luxury yachts & superyachts.",
		slots = {
			{ label = "Admiral Berth 1 (105 ft)", accepts = { "boat" }, max_len_ft = 105, x = 828.36, y = 1755.30, z = 0.30, h = 3.49 },
			{ label = "Admiral Berth 2 (105 ft)", accepts = { "boat" }, max_len_ft = 105, x = 805.00, y = 1782.00, z = 0.30, h = 3.49 },
		},
	},
	-- Buyable Airfields, Hangars & Helipads (Enforcing BOTH Length & Wingspan Limits!)
	{
		id = "fac_southpoint_hangar",
		name = "Southpoint Strip & Pad",
		area = "Mariana County",
		kind = "hangar",
		price = 190000,
		starter = false,
		icon = "airfield",
		x = -2789.46, y = -4263.93, z = 3.05,
		desc = "Private southern airstrip holding 2 prop/bush planes (<=55 ft len, <=54 ft span) plus 1 helicopter.",
		slots = {
			{ label = "Strip Stand 1 (<=54 ft span)", accepts = { "plane", "heli" }, max_len_ft = 55, max_span_ft = 54, x = -2789.46, y = -4263.93, z = 3.05, h = 3.73 },
			{ label = "Strip Stand 2 (<=54 ft span)", accepts = { "plane", "heli" }, max_len_ft = 55, max_span_ft = 54, x = -2805.00, y = -4246.00, z = 3.05, h = 3.73 },
			{ label = "Southpoint Helipad", accepts = { "heli" }, max_len_ft = 55, max_span_ft = 42, x = -2776.73, y = -4209.84, z = 3.45, h = 3.14 },
		},
	},
	{
		id = "fac_vcia_hangar",
		name = "VCIA Executive Hangar",
		area = "Vice City Int'l",
		kind = "hangar",
		price = 480000,
		starter = false,
		icon = "plane",
		x = -2750.0, y = -235.0, z = 3.30,
		desc = "Private VCIA corporate hangar holding 2 executive jets (<=75 ft len, <=66 ft span) and 2 VIP helis.",
		slots = {
			{ label = "Exec Bay 1 (<=66 ft span)", accepts = { "plane" }, max_len_ft = 75, max_span_ft = 66, x = -2750.0, y = -235.0, z = 3.30, h = 0.45 },
			{ label = "Exec Bay 2 (<=66 ft span)", accepts = { "plane" }, max_len_ft = 75, max_span_ft = 66, x = -2778.0, y = -210.0, z = 3.30, h = 0.45 },
			{ label = "VCIA Helipad A", accepts = { "heli" }, max_len_ft = 65, max_span_ft = 48, x = -2555.0, y = -105.0, z = 3.30, h = 3.14 },
			{ label = "VCIA Helipad B", accepts = { "heli" }, max_len_ft = 65, max_span_ft = 48, x = -2532.0, y = -115.0, z = 3.30, h = 3.14 },
		},
	},
	{
		id = "fac_dealer_pickup_air",
		name = "Southpoint Charter Tie-Down",
		area = "Mariana County",
		kind = "holding",
		price = 0,
		starter = true,
		icon = "airfield",
		x = -2766.50, y = -4219.00, z = 3.45,
		desc = "Starter charter tie-down (1 light plane or scout heli <=36 ft len, <=44 ft span) at Southpoint.",
		slots = {
			{ label = "Tie-Down 1 (<=44 ft span)", accepts = { "plane", "heli" }, max_len_ft = 36, max_span_ft = 44, x = -2766.50, y = -4219.00, z = 3.45, h = 3.14 },
		},
	},
} :: { FacilityDef }

local FAC_BY_ID: { [string]: FacilityDef } = {}
for _, f in ipairs(Storage.FACILITIES) do FAC_BY_ID[f.id] = f end

function Storage.facility_by_id(id: string): FacilityDef?
	return FAC_BY_ID[id]
end

function Storage.slot_accepts(slot: SlotDef, spec: Catalog.VehicleSpec): boolean
	local ok_kind = false
	for _, k in ipairs(slot.accepts) do
		if k == spec.kind then ok_kind = true; break end
	end
	if not ok_kind then return false end
	if spec.len_ft > slot.max_len_ft then return false end
	if slot.max_span_ft ~= nil and (spec.span_ft or spec.len_ft) > slot.max_span_ft then
		return false
	end
	return true
end

-- State persisted to storage + story save
local owned_facs: { [string]: boolean } = {}
local vehicles: { StoredVehicle } = {}
local uid_seq = 1
local story_loaded = false
local save_gen = 0
local SAVE_BLOB = "Leonida Storage"
local VM_TAG = string.format("%d_%d", math.random(100000, 999999), math.random(100000, 999999))

local function seed_starters()
	for _, f in ipairs(Storage.FACILITIES) do
		if f.starter then owned_facs[f.id] = true end
	end
end
seed_starters()

function Storage.owns_facility(fid: string): boolean
	return owned_facs[fid] == true
end

function Storage.get_vehicles(): { StoredVehicle }
	return vehicles
end

function Storage.get_owned_facilities(): { FacilityDef }
	local out: { FacilityDef } = {}
	for _, f in ipairs(Storage.FACILITIES) do
		if owned_facs[f.id] then table.insert(out, f) end
	end
	return out
end

function Storage.is_slot_occupied(fid: string, sidx: number): StoredVehicle?
	for _, v in ipairs(vehicles) do
		if v.facility_id == fid and v.slot_idx == sidx then return v end
	end
	return nil
end

function Storage.find_free_slots(spec: Catalog.VehicleSpec): { { facility: FacilityDef, slot_idx: number, slot: SlotDef } }
	local out: { { facility: FacilityDef, slot_idx: number, slot: SlotDef } } = {}
	for _, f in ipairs(Storage.FACILITIES) do
		if owned_facs[f.id] then
			for i, sl in ipairs(f.slots) do
				if Storage.slot_accepts(sl, spec) and Storage.is_slot_occupied(f.id, i) == nil then
					table.insert(out, { facility = f, slot_idx = i, slot = sl })
				end
			end
		end
	end
	return out
end

function Storage.recommended_facility_hint(spec: Catalog.VehicleSpec): string
	if spec.kind == "boat" then
		if spec.len_ft > 62 then return "Buy Manatee Superyacht Pier ($260,000) via Premier Realty or Phone Sunshine App." end
		if spec.len_ft > 38 then return "Buy Peacock Bay Pier 2 ($48,000) or Vice Dock Marina Slips ($85,000) via Realty or Sunshine." end
		return "All boat slips full! Buy Peacock Bay Pier 2 ($48,000) or Vice Dock Slips ($85,000)."
	elseif spec.kind == "plane" then
		if spec.len_ft > 55 or (spec.span_ft or 0) > 54 then
			return "Wingspan/length requires VCIA Executive Hangar ($480,000) via Premier Realty or Sunshine."
		end
		return "Buy Southpoint Strip ($190,000) or VCIA Hangar ($480,000) for more aircraft storage."
	elseif spec.kind == "heli" then
		return "Buy Southpoint Strip ($190,000) or VCIA Executive Hangar ($480,000) for helipad space."
	end
	return "All car bays full! Buy any of 35 standalone garages via South Leonida Realty or Sunshine App."
end

function Storage.capacity_summary(kind: string): (number, number)
	local used, total = 0, 0
	for _, f in ipairs(Storage.FACILITIES) do
		if owned_facs[f.id] then
			for i, sl in ipairs(f.slots) do
				local matches = false
				for _, ak in ipairs(sl.accepts) do
					if ak == kind or (kind == "aircraft" and (ak == "plane" or ak == "heli")) then
						matches = true; break
					end
				end
				if matches then
					total += 1
					if Storage.is_slot_occupied(f.id, i) ~= nil then used += 1 end
				end
			end
		end
	end
	return used, total
end

local function serialize_blob(): string
	local fparts: { string } = {}
	for fid, on in pairs(owned_facs) do
		if on then table.insert(fparts, fid) end
	end
	table.sort(fparts)
	local vparts: { string } = {}
	for _, v in ipairs(vehicles) do
		table.insert(vparts, string.format("%s:%s:%s:%d:%d", v.uid, v.spec_id, v.facility_id, v.slot_idx, math.floor(v.paid)))
	end
	return "v2|" .. table.concat(fparts, ",") .. "|" .. table.concat(vparts, ";")
end

local function deserialize_blob(blob: string)
	if string.sub(blob, 1, 3) ~= "v2|" then return end
	local rest = string.sub(blob, 4)
	local bar = string.find(rest, "|", 1, true)
	if bar == nil then return end
	local fstr = string.sub(rest, 1, bar - 1)
	local vstr = string.sub(rest, bar + 1)
	seed_starters()
	for fid in string.gmatch(fstr, "[^,]+") do
		if FAC_BY_ID[fid] ~= nil then owned_facs[fid] = true end
	end
	table.clear(vehicles)
	for entry in string.gmatch(vstr, "[^;]+") do
		local p: { string } = {}
		for tok in string.gmatch(entry, "[^:]+") do table.insert(p, tok) end
		if #p >= 4 then
			local uid, sid, fid, sidx = p[1], p[2], p[3], tonumber(p[4]) or 1
			local paid = tonumber(p[5]) or 0
			if Catalog.vehicle_by_id(sid) ~= nil and FAC_BY_ID[fid] ~= nil then
				table.insert(vehicles, { uid = uid, spec_id = sid, facility_id = fid, slot_idx = sidx, paid = paid })
				local num = tonumber(string.match(uid, "%d+"))
				if num and num >= uid_seq then uid_seq = num + 1 end
			end
		end
	end
end

function Storage.save()
	local blob = serialize_blob()
	pcall(vise.storage.set, "storage_v2", blob)
	local gameui = (vise :: any).gameui
	if type(gameui) == "table" and type(gameui.save_set) == "function" then
		save_gen += 1
		pcall(gameui.save_set, SAVE_BLOB, save_gen, blob)
	end
	pcall(vise.events.emit, "leonida:storage_changed", { count = #vehicles, blob = blob, origin = VM_TAG })
end

function Storage.load_local()
	seed_starters()
	local b = vise.storage.get("storage_v2")
	if type(b) == "string" and b ~= "" then
		deserialize_blob(b)
	end
end

function Storage.try_load_story()
	if story_loaded then return end
	local gameui = (vise :: any).gameui
	if type(gameui) ~= "table" or type(gameui.save_get) ~= "function" then return end
	local ok, data = pcall(gameui.save_get, SAVE_BLOB)
	if not ok then return end
	story_loaded = true
	if type(data) == "string" and string.sub(data, 1, 3) == "v2|" then
		deserialize_blob(data)
		pcall(vise.storage.set, "storage_v2", data)
		pcall(vise.events.emit, "leonida:storage_changed", { count = #vehicles, blob = data, origin = VM_TAG })
	end
end

function Storage.unlock_facility(fid: string): boolean
	if FAC_BY_ID[fid] == nil then return false end
	owned_facs[fid] = true
	Storage.save()
	return true
end

function Storage.store_new(spec: Catalog.VehicleSpec, fid: string, slot_idx: number, paid: number): StoredVehicle?
	local fac = FAC_BY_ID[fid]
	if fac == nil or not owned_facs[fid] then return nil end
	local sl = fac.slots[slot_idx]
	if sl == nil or not Storage.slot_accepts(sl, spec) then return nil end
	if Storage.is_slot_occupied(fid, slot_idx) ~= nil then return nil end
	local uid = "v" .. tostring(uid_seq)
	uid_seq += 1
	local rec: StoredVehicle = {
		uid = uid,
		spec_id = spec.id,
		facility_id = fid,
		slot_idx = slot_idx,
		paid = paid,
	}
	table.insert(vehicles, rec)
	Storage.save()
	return rec
end

function Storage.move_vehicle(uid: string, fid: string, slot_idx: number): boolean
	local fac = FAC_BY_ID[fid]
	if fac == nil or not owned_facs[fid] then return false end
	local sl = fac.slots[slot_idx]
	if sl == nil then return false end
	for _, v in ipairs(vehicles) do
		if v.uid == uid then
			local spec = Catalog.vehicle_by_id(v.spec_id)
			if spec == nil or not Storage.slot_accepts(sl, spec) then return false end
			if Storage.is_slot_occupied(fid, slot_idx) ~= nil then return false end
			v.facility_id = fid
			v.slot_idx = slot_idx
			Storage.save()
			return true
		end
	end
	return false
end

function Storage.remove_vehicle(uid: string): StoredVehicle?
	for i, v in ipairs(vehicles) do
		if v.uid == uid then
			table.remove(vehicles, i)
			Storage.save()
			return v
		end
	end
	return nil
end

function Storage.owns_model(spec_id: string): boolean
	for _, v in ipairs(vehicles) do
		if v.spec_id == spec_id then return true end
	end
	return false
end

-- ---------------------------------------------------------------------------
-- Physical World Spawner (Vehicles physically sit in their assigned slots!)
-- ---------------------------------------------------------------------------
local NO_ENTITY = string.rep("\0", 16)
local spawned: { [string]: string } = {} -- uid -> entity handle
local driven_out: { [string]: boolean } = {} -- uid currently driven away by player
local spawn_q: { uid: string, spec: Catalog.VehicleSpec, slot: SlotDef, phase: string, waited: number, asked: number }? = nil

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

local function water_z(x: number, y: number, near_z: number): number?
	local out = buffer.create(16)
	if ncall("WATER::GET_WATER_HEIGHT", "v3,buf->b", x, y, near_z + 5.0, out) == true then
		local z = buffer.readf32(out, 0)
		if z == z and math.abs(z - near_z) < 60 then return z end
	end
	return nil
end

local function ground_z(x: number, y: number, start_z: number): number?
	local oz, on = buffer.create(16), buffer.create(16)
	if ncall("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", x, y, start_z, oz, on) == true then
		local z = buffer.readf32(oz, 0)
		if z == z then return z end
	end
	return nil
end

local function hex_handle(h: string): string
	local parts = table.create(16)
	for i = 1, 16 do
		parts[i] = string.format("%02x", string.byte(h, i))
	end
	return table.concat(parts)
end

local function despawn_uid(uid: string)
	local h = spawned[uid]
	if h ~= nil and exists(h) then
		ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false)
		ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", h, -3900.0, -7200.0, -45.0, false, false, false, 0)
		pcall(vise.events.emit, "boat_dealer:delete", hex_handle(h))
		ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", h)
	end
	spawned[uid] = nil
	driven_out[uid] = nil
end

function Storage.despawn_uid(uid: string)
	despawn_uid(uid)
end

function Storage.mark_active_handle(uid: string, h: string)
	spawned[uid] = h
	driven_out[uid] = true
end

function Storage.cleanup_world()
	if spawn_q ~= nil then
		ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", spawn_q.spec.model)
		spawn_q = nil
	end
	local keys: { string } = {}
	for uid in pairs(spawned) do table.insert(keys, uid) end
	for _, uid in ipairs(keys) do despawn_uid(uid) end
end

-- Call every tick from leonida_dealers.luau when world is active & no menu is blocking spawn
function Storage.tick_world(dt: number, px: number, py: number, menu_open: boolean)
	-- 1. Advance active physical slot spawn job
	if spawn_q ~= nil then
		local j = spawn_q
		j.waited += dt
		if j.phase == "load" then
			if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", j.spec.model) == true then
				local z = j.slot.z
				if j.spec.kind == "boat" then
					z = (water_z(j.slot.x, j.slot.y, j.slot.z) or j.slot.z) + 0.40
				else
					local gz = ground_z(j.slot.x, j.slot.y, j.slot.z + 2.0)
					if gz ~= nil and math.abs(gz - j.slot.z) <= 3.0 then z = gz + 0.35 end
				end
				if ncall("VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", j.spec.model, j.slot.x, j.slot.y, z, j.slot.h) == 1 then
					j.phase = "find"
					j.waited = 0
				else
					ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.spec.model)
					spawn_q = nil
				end
			elseif j.waited > 6.0 then
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.spec.model)
				spawn_q = nil
			elseif j.waited - j.asked >= 1.2 then
				j.asked = j.waited
				ncall("STREAMING::REQUEST_MODEL", "u64->", j.spec.model)
			end
		elseif j.phase == "find" then
			local target = string.upper(j.spec.model)
			local found: string? = nil
			local best_d2 = 30.0 * 30.0
			for _, h in ipairs(World.get_all_vehicles()) do
				if exists(h) then
					local m = ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
					if type(m) == "string" and string.upper(m) == target then
						local vx, vy, vz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
						if vx and vy and vz then
							local dx, dy = vx - j.slot.x, vy - j.slot.y
							local d2 = dx * dx + dy * dy
							if d2 < best_d2 then best_d2 = d2; found = h end
						end
					end
				end
			end
			if found ~= nil then
				ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", found, true, true)
				ncall("VEHICLE::SET_VEHICLE_DIRT_LEVEL", "h,f32->", found, 0.0)
				if j.spec.kind == "boat" then
					ncall("VEHICLE::SET_BOAT_ANCHOR", "h,b->", found, true)
				else
					ncall("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", found, true, 0, true)
				end
				spawned[j.uid] = found
				driven_out[j.uid] = false
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.spec.model)
				spawn_q = nil
			elseif j.waited > 3.0 then
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.spec.model)
				spawn_q = nil
			end
		end
	end

	-- 2. Track parked vs driven-out vehicles & stream physical vehicles in/out around player!
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	local ped_veh = if exists(ped) then ncall("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false) else nil

	for _, v in ipairs(vehicles) do
		local fac = FAC_BY_ID[v.facility_id]
		if fac ~= nil then
			local sl = fac.slots[v.slot_idx]
			if sl ~= nil then
				local h = spawned[v.uid]
				if h ~= nil then
					if not exists(h) then
						spawned[v.uid] = nil
						driven_out[v.uid] = nil
					else
						if ped_veh ~= nil and ped_veh == h then
							if not driven_out[v.uid] then
								driven_out[v.uid] = true
								-- Release boat anchor automatically when player boards!
								local sp = Catalog.vehicle_by_id(v.spec_id)
								if sp ~= nil and sp.kind == "boat" then
									ncall("VEHICLE::SET_BOAT_ANCHOR", "h,b->", h, false)
								end
							end
						elseif driven_out[v.uid] then
							-- Re-dock / return-to-bay detection when player parks vehicle back in its slot & steps out!
							local vx, vy = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
							local spd = tonumber(ncall("ENTITY::GET_ENTITY_SPEED", "h->f32", h)) or 99.0
							if vx and vy and dist2d(vx, vy, sl.x, sl.y) < 6.5 and spd < 0.8 then
								driven_out[v.uid] = false
								local sp = Catalog.vehicle_by_id(v.spec_id)
								if sp ~= nil and sp.kind == "boat" then
									ncall("VEHICLE::SET_BOAT_ANCHOR", "h,b->", h, true)
								end
							end
						else
							local d = dist2d(px, py, sl.x, sl.y)
							if d > 155.0 then
								despawn_uid(v.uid)
							end
						end
					end
				elseif not menu_open and spawn_q == nil then
					local d = dist2d(px, py, sl.x, sl.y)
					if d < 110.0 then
						local spec = Catalog.vehicle_by_id(v.spec_id)
						if spec ~= nil then
							-- Avoid spawning on top of a vehicle already parked right in that slot
							local blocked = false
							for _, eh in ipairs(World.get_all_vehicles()) do
								if exists(eh) then
									local vx, vy = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", eh, true)
									if vx and vy and dist2d(vx, vy, sl.x, sl.y) < 4.5 then
										blocked = true; break
									end
								end
							end
							if not blocked then
								spawn_q = { uid = v.uid, spec = spec, slot = sl, phase = "load", waited = 0, asked = 0 }
								ncall("STREAMING::REQUEST_MODEL", "u64->", spec.model)
							end
						end
					end
				end
			end
		end
	end
end

Storage.load_local()

-- Automatic Cross-VM Synchronization (keeps Dealerships & 3D Phone Apps 100% in sync!)
if vise and vise.events and vise.events.on then
	vise.events.on("leonida:storage_changed", function(p: any)
		if type(p) ~= "table" or p.origin == VM_TAG then return end
		if type(p.blob) == "string" and string.sub(p.blob, 1, 3) == "v2|" then
			local old_map: { [string]: string } = {}
			for _, v in ipairs(vehicles) do
				old_map[v.uid] = v.facility_id .. ":" .. tostring(v.slot_idx)
			end
			deserialize_blob(p.blob)
			pcall(vise.storage.set, "storage_v2", p.blob)
			local new_map: { [string]: string } = {}
			for _, v in ipairs(vehicles) do
				new_map[v.uid] = v.facility_id .. ":" .. tostring(v.slot_idx)
			end
			for uid, loc in pairs(old_map) do
				if new_map[uid] ~= loc then
					despawn_uid(uid)
				end
			end
		end
	end)
	vise.events.on("leonida:storage_sync_req", function(p: any)
		if type(p) == "table" and p.origin == VM_TAG then return end
		if story_loaded or #vehicles > 0 then
			pcall(vise.events.emit, "leonida:storage_changed", { count = #vehicles, blob = serialize_blob(), origin = VM_TAG })
		end
	end)
	pcall(vise.events.emit, "leonida:storage_sync_req", { origin = VM_TAG })
end

return Storage
