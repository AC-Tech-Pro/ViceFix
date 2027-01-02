--!strict
-- Leonida Grounded Dealerships, Real Estate & Physical Storage Catalog v2.0 (`scripts/lib/leonida_catalog.luau`)
--
-- Design Principles:
--   1. ZERO unique/story/police/military/giant-airliner models for sale (removed lazer, polmav, cargobob,
--      valkyrie, buzzard, jet, jet2, ganado, etc.)
--   2. Grounded GTA VI single-player pricing calibrated to real scanner fees (~6x-8x) and Homestead homes
--      ($12k starter apartment -> $1,000,000 Star Island Mansion) so every upgrade feels earned!
--   3. Class-appropriate tiered dealerships: luxury exotics ONLY at Pegassi Plaza, street/muscle/SUVs at
--      Salton Street Autos, motorcycles/track at Gellhorn Raceway, superyachts at Vice Dock, small craft
--      at Key Lento, executive jets/helis at VCIA, bush/prop/seaplanes at Southpoint Airfield.

local Catalog = {}

export type VehicleSpec = {
	id: string,
	name: string,
	maker: string,
	kind: string,       -- "boat" | "plane" | "heli" | "car"
	tier: string,       -- "small_boat" | "yacht" | "bush_air" | "exec_air" | "luxury_car" | "street_car" | "moto"
	cat: string,        -- sub-tab id inside showroom / phone app
	class_label: string,
	model: string,      -- 64-bit MM3-64 model hash
	price: number,
	atlas: string,      -- "boats" | "aircraft" | "cars" | "street"
	tile: number,       -- 0-based index in 6x4 2048x1024 atlas
	seats: number,
	len_ft: number,
	span_ft: number?,
	top_str: string,
	stats: { number },  -- { speed, accel, handling, armor } 0..100
	desc: string,
	rv: boolean?,
	cabin_sleep: boolean?,
}

export type PropertySpec = {
	id: string,
	name: string,
	area: string,
	tier: string,       -- "starter" | "luxury"
	cat: string,        -- "homes" | "mansions" | "garages"
	kind_label: string,
	price: number,
	tile: number,
	specs: string,
	has_yard: boolean,  -- eligible for Big-Animal Habitat Enclosure upgrades!
	buy_how: string,
	stats: { number },  -- { luxury, space, location, security } 0..100
	x: number,
	y: number,
	z: number,
	desc: string,
}

export type ShowroomSpec = {
	id: string,
	name: string,
	short: string,
	kind: string,       -- "boats" | "aircraft" | "cars" | "realty"
	tier: string,       -- filters catalog by prestige/class!
	icon: string,       -- custom GTA VI map icon id
	color: number,
	npc_model: string,
	npc_name: string,
	npc_scenario: number?,
	voice_pack: string, -- Fallback studio voice pack id (native GTA VI voice plays first!)
	display_id: string?,
	seller: { x: number, y: number, z: number, h: number },
	preview: { x: number, y: number, z: number, h: number },
	deliver: { x: number, y: number, z: number, h: number },
	deliver_heli: { x: number, y: number, z: number, h: number }?,
	prompt: string,
	greeting: string,
	tabs: { { id: string, label: string } },
}

-- ---------------------------------------------------------------------------
-- 1. CIVILIAN BOATS & LUXURY YACHTS (21 verified models, realistic prices)
--    Small Craft & Sportfishers -> Key Lento Boatworks
--    Express Cruisers & Superyachts -> Vice Dock Luxury Yachts
-- ---------------------------------------------------------------------------
Catalog.BOATS = {
	-- Small Craft & Personal Watercraft (Key Lento Boatworks)
	{
		id = "kayak", name = "Crest Kayak", maker = "Crest Marine", kind = "boat", tier = "small_boat", cat = "small",
		class_label = "PADDLE CRAFT", model = "0x590417B30B283C70", price = 1800, atlas = "boats", tile = 0, -- vise-validate: model-hash
		seats = 1, len_ft = 11, top_str = "8 KTS", stats = { 16, 35, 96, 25 },
		desc = "Featherweight touring kayak built for quiet Keys mangrove channels and shallow coves.",
	},
	{
		id = "airgator", name = "Airgator Airboat 09", maker = "Airgator", kind = "boat", tier = "small_boat", cat = "small",
		class_label = "SWAMP AIRBOAT", model = "0x10880FEC5B245C35", price = 24000, atlas = "boats", tile = 1, -- vise-validate: model-hash
		seats = 4, len_ft = 21, top_str = "34 KTS", stats = { 48, 62, 74, 52 },
		desc = "Flat-bottomed Grassrivers fan boat built to skim sawgrass marshes, mudflats and open bay.",
	},
	{
		id = "seashark", name = "Hydroblast PWC", maker = "Speedophile", kind = "boat", tier = "small_boat", cat = "small",
		class_label = "JET SKI", model = "0x22E9AE3CD4DC5EFF", price = 12500, atlas = "boats", tile = 2, -- vise-validate: model-hash
		seats = 2, len_ft = 12, top_str = "54 KTS", stats = { 76, 88, 92, 34 },
		desc = "Supercharged personal watercraft built for carving Vice Beach surf and quick harbor sprints.",
	},
	{
		id = "azure", name = "Seashark Azure", maker = "Speedophile", kind = "boat", tier = "small_boat", cat = "small",
		class_label = "SPORT JET SKI", model = "0x56A1339AB42CC155", price = 15000, atlas = "boats", tile = 3, -- vise-validate: model-hash
		seats = 2, len_ft = 10, top_str = "58 KTS", stats = { 82, 92, 95, 32 },
		desc = "Compact turquoise race-hull PWC tuned for crisp throttle snap and tight wake jumps.",
	},
	{
		id = "sedna", name = "Seashark Sedna", maker = "Speedophile", kind = "boat", tier = "small_boat", cat = "small",
		class_label = "TOURING PWC", model = "0x5C11A6E01395A464", price = 17500, atlas = "boats", tile = 4, -- vise-validate: model-hash
		seats = 2, len_ft = 12, top_str = "56 KTS", stats = { 80, 86, 88, 42 },
		desc = "Long-hull cruiser jet ski with stepped V-bottom stability for rough offshore swells.",
	},
	{
		id = "dinghy", name = "Dingus Como RIB", maker = "Dingus", kind = "boat", tier = "small_boat", cat = "small",
		class_label = "INFLATABLE RIB", model = "0xCA0D7CD291657C2A", price = 44000, atlas = "boats", tile = 5, -- vise-validate: model-hash
		seats = 4, len_ft = 26, top_str = "46 KTS", stats = { 68, 72, 82, 70 },
		desc = "Heavy rigid-inflatable coastal boat favored for deep-water dive runs and rough chop grip.",
	},
	-- Speedboats & Offshore Fishing (Key Lento Boatworks)
	{
		id = "skivvy", name = "Lure Predator L20S", maker = "Lure Marine", kind = "boat", tier = "small_boat", cat = "sport",
		class_label = "BAY SKIFF", model = "0xAF87F68524660D3C", price = 36000, atlas = "boats", tile = 6, -- vise-validate: model-hash
		seats = 4, len_ft = 21, top_str = "38 KTS", stats = { 56, 62, 76, 54 },
		desc = "Open center-console flats skiff with T-top shade built for coastal hopping around Leonida.",
	},
	{
		id = "bombora", name = "Bombora S23 CCS", maker = "Bombora", kind = "boat", tier = "small_boat", cat = "sport",
		class_label = "SPORT RUNABOUT", model = "0xC82C4ABAAC7897A2", price = 48000, atlas = "boats", tile = 7, -- vise-validate: model-hash
		seats = 4, len_ft = 20, top_str = "45 KTS", stats = { 66, 70, 80, 58 },
		desc = "Nimble 20-foot bowrider with bimini top and responsive sterndrive for weekend harbor runs.",
	},
	{
		id = "lurepredator", name = "L35P Offshore", maker = "Lure Marine", kind = "boat", tier = "small_boat", cat = "sport",
		class_label = "CENTER CONSOLE", model = "0x4788466D317AC90C", price = 88000, atlas = "boats", tile = 8, -- vise-validate: model-hash
		seats = 5, len_ft = 28, top_str = "52 KTS", stats = { 74, 72, 74, 68 },
		desc = "Twin-outboard offshore fishing console engineered to slice deep Atlantic swells cleanly.",
	},
	{
		id = "nepa", name = "Dingus Nepa 35", maker = "Dingus", kind = "boat", tier = "small_boat", cat = "sport",
		class_label = "OFFSHORE RIB", model = "0x32C29D59D28ACF7A", price = 115000, atlas = "boats", tile = 9, -- vise-validate: model-hash
		seats = 6, len_ft = 35, top_str = "55 KTS", stats = { 78, 76, 76, 80 },
		desc = "Extended 35-foot triple-outboard RIB with reinforced collars built for fast island crossings.",
	},
	{
		id = "squalo", name = "Shitzu Squalo", maker = "Shitzu", kind = "boat", tier = "small_boat", cat = "sport",
		class_label = "SPEEDBOAT", model = "0x1894B0C683E7E218", price = 135000, atlas = "boats", tile = 10, -- vise-validate: model-hash
		seats = 4, len_ft = 32, top_str = "64 KTS", stats = { 90, 86, 82, 60 },
		desc = "Classic Vice City performance speedboat with sculpted chine hull and roaring V8 exhaust.",
	},
	{
		id = "seaenchantress", name = "Sea Enchantress", maker = "Keys Custom", kind = "boat", tier = "small_boat", cat = "sport",
		class_label = "SPORTFISHER", model = "0x1D607A69053F1E1D", price = 195000, atlas = "boats", tile = 11, -- vise-validate: model-hash
		seats = 6, len_ft = 58, top_str = "36 KTS", stats = { 54, 48, 56, 82 }, cabin_sleep = true,
		desc = "Tower-rigged deep-sea marlin cruiser with enclosed sleeping cabin and heavy-weather bluewater hull.",
	},
	{
		id = "rhode", name = "Rugger Rhode 51", maker = "Rugger", kind = "boat", tier = "small_boat", cat = "sport",
		class_label = "OFFSHORE RACER", model = "0x9B5FFA9D722EF2D7", price = 225000, atlas = "boats", tile = 12, -- vise-validate: model-hash
		seats = 6, len_ft = 51, top_str = "62 KTS", stats = { 88, 80, 74, 72 }, cabin_sleep = true,
		desc = "Quad-outboard 51-foot performance hull with forward cabin berth for Keys poker runs.",
	},
	{
		id = "hemming", name = "Rugger Hemming", maker = "Rugger", kind = "boat", tier = "small_boat", cat = "sport",
		class_label = "CABIN CRUISER", model = "0x743D62FABE07D567", price = 165000, atlas = "boats", tile = 13, -- vise-validate: model-hash
		seats = 4, len_ft = 43, top_str = "42 KTS", stats = { 62, 56, 64, 84 }, cabin_sleep = true,
		desc = "All-weather pilot-house work cruiser pairing heavy hull plating with twin marine diesels.",
	},
	-- Luxury Cruisers, Hyper Boats & Superyachts (Vice Dock Luxury Yachts ONLY!)
	{
		id = "speeder700gt", name = "Speeder 700 GT", maker = "Pegassi Marine", kind = "boat", tier = "yacht", cat = "cruisers",
		class_label = "LUXURY DAYBOAT", model = "0xEED924E131E0F119", price = 275000, atlas = "boats", tile = 14, -- vise-validate: model-hash
		seats = 6, len_ft = 34, top_str = "72 KTS", stats = { 98, 94, 85, 64 },
		desc = "Teak-decked Italian hyper-speedboat: blistering 72-knot pace wrapped in bespoke yacht craft.",
	},
	{
		id = "shasa", name = "Calder Shasa 39", maker = "Calder Yachts", kind = "boat", tier = "yacht", cat = "cruisers",
		class_label = "EXPRESS CRUISER", model = "0x59428F74A4FF74E6", price = 290000, atlas = "boats", tile = 15, -- vise-validate: model-hash
		seats = 6, len_ft = 39, top_str = "48 KTS", stats = { 70, 64, 68, 76 }, cabin_sleep = true,
		desc = "Sleek open-cockpit day yacht with below-deck sleeper cabin crafted for Star Island sunset cruises.",
	},
	{
		id = "marquis", name = "Calder Marquis", maker = "Calder Yachts", kind = "boat", tier = "yacht", cat = "cruisers",
		class_label = "LUXURY SAILBOAT", model = "0xBACEFD457E065833", price = 365000, atlas = "boats", tile = 20, -- vise-validate: model-hash
		seats = 6, len_ft = 54, top_str = "28 KTS", stats = { 42, 38, 66, 80 }, cabin_sleep = true,
		desc = "Classic teak-decked 54-foot ocean sloop with below-deck berth blending nautical craft with auxiliary power.",
	},
	{
		id = "torlan", name = "Calder Torlan 52", maker = "Calder Yachts", kind = "boat", tier = "yacht", cat = "yachts",
		class_label = "SPORT YACHT", model = "0x132AA45AE110FEDB", price = 485000, atlas = "boats", tile = 16, -- vise-validate: model-hash
		seats = 6, len_ft = 52, top_str = "46 KTS", stats = { 68, 60, 62, 84 }, cabin_sleep = true,
		desc = "Hardtop metallic sport yacht with panoramic salon glass and full overnight sleeping quarters.",
	},
	{
		id = "calder", name = "Calder CB69 Cat", maker = "Calder Yachts", kind = "boat", tier = "yacht", cat = "yachts",
		class_label = "POWER CATAMARAN", model = "0x7929BE798B1D0469", price = 740000, atlas = "boats", tile = 17, -- vise-validate: model-hash
		seats = 8, len_ft = 69, top_str = "34 KTS", stats = { 50, 44, 52, 92 }, cabin_sleep = true,
		desc = "Double-deck 69-foot twin-hull catamaran offering wide beam stability, staterooms and flybridge.",
	},
	{
		id = "dibnah", name = "Calder Dibnah 84", maker = "Calder Yachts", kind = "boat", tier = "yacht", cat = "yachts",
		class_label = "FLYBRIDGE YACHT", model = "0x253F459366E7DC59", price = 1050000, atlas = "boats", tile = 19, -- vise-validate: model-hash
		seats = 10, len_ft = 84, top_str = "38 KTS", stats = { 56, 48, 50, 95 }, cabin_sleep = true,
		desc = "Three-tier bluewater motor yacht with towering upper helm, sun deck and lavish sleeping suites.",
	},
	{
		id = "yakuruna", name = "Calder Yakuruna", maker = "Calder Yachts", kind = "boat", tier = "yacht", cat = "yachts",
		class_label = "SUPERYACHT", model = "0x13BE53D008CE965F", price = 1450000, atlas = "boats", tile = 18, -- vise-validate: model-hash
		seats = 10, len_ft = 92, top_str = "40 KTS", stats = { 60, 50, 48, 98 }, cabin_sleep = true,
		desc = "Flagship 92-foot stealth superyacht with full overnight staterooms. Requires a Superyacht Berth.",
	},
} :: { VehicleSpec }

-- ---------------------------------------------------------------------------
-- 2. CIVILIAN AIRCRAFT ONLY (13 verified models - NO military/police/airliners!)
--    Prop Planes, Seaplane & Sea Sparrow -> Southpoint Bush & Charter Air
--    Executive Jets & VIP Helicopters -> Autograph Executive Aviation (VCIA)
-- ---------------------------------------------------------------------------
Catalog.AIRCRAFT = {
	-- Bush, Prop, Stunt & Seaplanes (Southpoint Bush & Charter Aviation)
	{
		id = "duster", name = "Bottcher Duster", maker = "Bottcher Aero", kind = "plane", tier = "bush_air", cat = "prop",
		class_label = "BIPLANE", model = "0xA44599A225B944EE", price = 78000, atlas = "aircraft", tile = 0, -- vise-validate: model-hash
		seats = 2, len_ft = 28, span_ft = 35, top_str = "115 KTS", stats = { 42, 54, 82, 38 },
		desc = "Open-cockpit radial biplane ideal for low-level Grassrivers passes and rural dirt strips.",
	},
	{
		id = "duster2", name = "Lapwing 300-H", maker = "Lapwing Aero", kind = "plane", tier = "bush_air", cat = "prop",
		class_label = "UTILITY PROP", model = "0x01707A893E970344", price = 98000, atlas = "aircraft", tile = 1, -- vise-validate: model-hash
		seats = 1, len_ft = 31, span_ft = 48, top_str = "128 KTS", stats = { 48, 58, 76, 52 },
		desc = "Heavy-wing Leonida agricultural aircraft with rugged taildragger gear and short takeoff roll.",
	},
	{
		id = "mammatus", name = "Lapwing Mammatus", maker = "Lapwing Aero", kind = "plane", tier = "bush_air", cat = "prop",
		class_label = "TOURING PROP", model = "0x67A1CBFE0ADDFD54", price = 148000, atlas = "aircraft", tile = 3, -- vise-validate: model-hash
		seats = 4, len_ft = 28, span_ft = 42, top_str = "142 KTS", stats = { 54, 60, 74, 54 },
		desc = "Dependable high-wing four-seater built for Leonida coastal hops and private airstrips.",
	},
	{
		id = "mallard", name = "Lapwing Mallard", maker = "Lapwing Aero", kind = "plane", tier = "bush_air", cat = "prop",
		class_label = "STUNT PLANE", model = "0xF9C61F0E90752BED", price = 185000, atlas = "aircraft", tile = 2, -- vise-validate: model-hash
		seats = 1, len_ft = 24, span_ft = 27, top_str = "175 KTS", stats = { 66, 84, 98, 36 },
		desc = "Competition aerobatic stunt plane with razor roll rate and crisp low-altitude agility.",
	},
	{
		id = "dodo", name = "Mammoth Dodo", maker = "Mammoth", kind = "plane", tier = "bush_air", cat = "prop",
		class_label = "AMPHIBIOUS SEAPLANE", model = "0xAFBE251620DAF34D", price = 225000, atlas = "aircraft", tile = 4, -- vise-validate: model-hash
		seats = 4, len_ft = 34, span_ft = 46, top_str = "138 KTS", stats = { 52, 58, 72, 66 },
		desc = "Twin-pontoon amphibious bush plane that touches down effortlessly on runways, lakes or bays.",
	},
	{
		id = "216cstreamer", name = "Streamer 216-C", maker = "Mammoth", kind = "plane", tier = "bush_air", cat = "prop",
		class_label = "TWIN TURBOPROP", model = "0xA10BB1F7EDA7D841", price = 295000, atlas = "aircraft", tile = 5, -- vise-validate: model-hash
		seats = 8, len_ft = 34, span_ft = 52, top_str = "168 KTS", stats = { 64, 66, 68, 74 },
		desc = "Twin-turboprop island charter carrying eight passengers cleanly between Leonida strips.",
	},
	{
		id = "seasparrow", name = "Nagasaki Sea Sparrow", maker = "Nagasaki", kind = "heli", tier = "bush_air", cat = "heli",
		class_label = "AMPHIBIOUS HELI", model = "0xA71A14DE62ABC578", price = 265000, atlas = "aircraft", tile = 11, -- vise-validate: model-hash
		seats = 2, len_ft = 32, span_ft = 30, top_str = "132 KTS", stats = { 62, 78, 92, 44 },
		desc = "Agile float-equipped scout helicopter that lands smoothly on helipads, fields or open sea.",
	},
	-- Executive Jets & Luxury Helicopters (Autograph Executive Aviation - VCIA ONLY!)
	{
		id = "shamal", name = "Buckingham Shamal", maker = "Buckingham", kind = "plane", tier = "exec_air", cat = "jets",
		class_label = "PRIVATE JET", model = "0xA12D0ADFB58E0BC1", price = 680000, atlas = "aircraft", tile = 6, -- vise-validate: model-hash
		seats = 10, len_ft = 47, span_ft = 46, top_str = "340 KTS", stats = { 86, 78, 74, 72 },
		desc = "Twin-turbofan executive jet delivering VIP speed out of Vice City International Airport.",
	},
	{
		id = "nimbus", name = "Lapwing Nimbus", maker = "Lapwing Aero", kind = "plane", tier = "exec_air", cat = "jets",
		class_label = "FLAGSHIP JET", model = "0xE083106878133705", price = 1080000, atlas = "aircraft", tile = 7, -- vise-validate: model-hash
		seats = 8, len_ft = 60, span_ft = 58, top_str = "365 KTS", stats = { 90, 82, 76, 78 },
		desc = "Obsidian-and-gold intercontinental private jet - the pinnacle of civilian aviation in Leonida.",
	},
	{
		id = "maverick", name = "Buckingham Maverick", maker = "Buckingham", kind = "heli", tier = "exec_air", cat = "heli",
		class_label = "UTILITY HELI", model = "0x7261F9EAA39B720E", price = 390000, atlas = "aircraft", tile = 12, -- vise-validate: model-hash
		seats = 4, len_ft = 41, span_ft = 38, top_str = "146 KTS", stats = { 70, 74, 80, 62 },
		desc = "Four-seat twin-turbine Leonida workhorse balancing smooth handling with dependable lift.",
	},
	{
		id = "swift", name = "Buckingham Swift", maker = "Buckingham", kind = "heli", tier = "exec_air", cat = "heli",
		class_label = "EXEC HELI", model = "0x82DB2B6C2C21A79A", price = 640000, atlas = "aircraft", tile = 16, -- vise-validate: model-hash
		seats = 4, len_ft = 50, span_ft = 38, top_str = "172 KTS", stats = { 86, 82, 84, 64 },
		desc = "Retractable-gear streamlined executive rotorcraft renowned for fast coastal commuting.",
	},
	{
		id = "supervolito", name = "Buckingham SuperVolito", maker = "Buckingham", kind = "heli", tier = "exec_air", cat = "heli",
		class_label = "LUXURY HELI", model = "0x1B71D2901009EB57", price = 760000, atlas = "aircraft", tile = 15, -- vise-validate: model-hash
		seats = 4, len_ft = 41, span_ft = 36, top_str = "168 KTS", stats = { 84, 84, 86, 66 },
		desc = "Carbon-trimmed Star Island commuter pairing whisper-quiet luxury cabin with rapid climb.",
	},
	{
		id = "volatus", name = "Buckingham Volatus", maker = "Buckingham", kind = "heli", tier = "exec_air", cat = "heli",
		class_label = "VIP HYPER HELI", model = "0xD1AC77F0E14DBC67", price = 940000, atlas = "aircraft", tile = 17, -- vise-validate: model-hash
		seats = 4, len_ft = 51, span_ft = 41, top_str = "182 KTS", stats = { 92, 90, 88, 68 },
		desc = "Angular stealth-styled VIP helicopter - the fastest civilian rotorcraft in Leonida's skies.",
	},
} :: { VehicleSpec }

-- ---------------------------------------------------------------------------
-- 3. CIVILIAN CARS & MOTORCYCLES (Tiered: Luxury / Street / Motorsports)
--    Grounded GTA VI single-player prices anchored to real scanner fees (~6x-8x)!
-- ---------------------------------------------------------------------------
Catalog.CARS = {
	-- TIER A: LUXURY EXOTICS & GRAND TOURERS (Sunrise Luxury Autos - Pegassi Plaza ONLY!)
	{
		id = "emerus", name = "Progen Emerus", maker = "Progen", kind = "car", tier = "luxury_car", cat = "super",
		class_label = "HYPERCAR", model = "0x9132B1FA6B156C7C", price = 420000, atlas = "cars", tile = 0, -- vise-validate: model-hash
		seats = 2, len_ft = 17, top_str = "200 MPH", stats = { 98, 96, 95, 62 },
		desc = "Track-bred British carbon hypercar combining razor front aero with blistering cornering grip.",
	},
	{
		id = "furia", name = "Piccia Furia", maker = "Piccia", kind = "car", tier = "luxury_car", cat = "super",
		class_label = "SUPERCAR", model = "0x53A3F4AE497E0C3B", price = 465000, atlas = "cars", tile = 1, -- vise-validate: model-hash
		seats = 2, len_ft = 15, top_str = "195 MPH", stats = { 96, 94, 92, 60 },
		desc = "Active-wing Italian mid-engine exotic with explosive AWD launch and Ocean Drive prestige.",
	},
	{
		id = "thrax", name = "Truffade Thrax", maker = "Truffade", kind = "car", tier = "luxury_car", cat = "super",
		class_label = "HYPERCAR", model = "0x98616824B640027A", price = 520000, atlas = "cars", tile = 5, -- vise-validate: model-hash
		seats = 2, len_ft = 15, top_str = "202 MPH", stats = { 100, 95, 90, 70 },
		desc = "Quad-turbo W16 pinnacle of excess - Pegassi Plaza's fastest top-speed machine.",
	},
	{
		id = "zorrusso", name = "Granforma Zorrusso", maker = "Granforma", kind = "car", tier = "luxury_car", cat = "super",
		class_label = "HYPERCAR", model = "0xE2DB600C92AC9F01", price = 610000, atlas = "cars", tile = 7, -- vise-validate: model-hash
		seats = 2, len_ft = 16, top_str = "170 MPH", stats = { 86, 92, 90, 64 },
		desc = "Coachbuilt Italian flagship combining sculpted open-canopy drama with fierce traction.",
	},
	{
		id = "vitello", name = "Pegassi Vitello", maker = "Pegassi", kind = "car", tier = "luxury_car", cat = "super",
		class_label = "SUPERCAR", model = "0xB6D4DCD1E5ACCBE0", price = 395000, atlas = "cars", tile = 6, -- vise-validate: model-hash
		seats = 2, len_ft = 16, top_str = "184 MPH", stats = { 91, 90, 88, 62 },
		desc = "Low-slung scissor-door Pegassi flagship designed to own Vice City's nightlife strip.",
	},
	{
		id = "tempesta", name = "Pegassi Tempesta", maker = "Pegassi", kind = "car", tier = "luxury_car", cat = "super",
		class_label = "SUPERCAR", model = "0xC5DFEB180225A12A", price = 275000, atlas = "cars", tile = 4, -- vise-validate: model-hash
		seats = 2, len_ft = 15, top_str = "171 MPH", stats = { 86, 90, 91, 60 },
		desc = "Naturally aspirated V10 wedge offering telepathic turn-in and screaming exhaust acoustics.",
	},
	{
		id = "italirsx", name = "Grotti Itali RSX", maker = "Grotti", kind = "car", tier = "luxury_car", cat = "gt",
		class_label = "EXOTIC SPORTS", model = "0xFC18EF4CCE88602D", price = 285000, atlas = "cars", tile = 2, -- vise-validate: model-hash
		seats = 2, len_ft = 16, top_str = "190 MPH", stats = { 94, 95, 93, 62 },
		desc = "Hybrid twin-turbo V8 Grotti engineered for effortless triple-digit causeway sprints.",
	},
	{
		id = "comet7", name = "Pfister Comet S2", maker = "Pfister", kind = "car", tier = "luxury_car", cat = "gt",
		class_label = "LUXURY SPORTS", model = "0xF061C09618DF81F2", price = 215000, atlas = "cars", tile = 9, -- vise-validate: model-hash
		seats = 2, len_ft = 15, top_str = "193 MPH", stats = { 95, 90, 88, 64 },
		desc = "Rear-engine precision coupe with surgical balance and blisteringly quick highway pull.",
	},
	{
		id = "coquette4", name = "Invetero Coquette D10", maker = "Invetero", kind = "car", tier = "luxury_car", cat = "gt",
		class_label = "EXOTIC SPORTS", model = "0x96F79E5E3405B7E9", price = 195000, atlas = "cars", tile = 8, -- vise-validate: model-hash
		seats = 2, len_ft = 16, top_str = "187 MPH", stats = { 92, 88, 86, 62 },
		desc = "Mid-engine American sports icon delivering European supercar pace on Vice boulevards.",
	},
	{
		id = "paragon", name = "Ascot Paragon", maker = "Ascot", kind = "car", tier = "luxury_car", cat = "gt",
		class_label = "LUXURY GT", model = "0xD97CB42A0C5CC67D", price = 175000, atlas = "cars", tile = 13, -- vise-validate: model-hash
		seats = 2, len_ft = 17, top_str = "158 MPH", stats = { 78, 80, 84, 74 },
		desc = "Hand-stitched British grand tourer fusing effortless V12 torque with executive poise.",
	},
	{
		id = "carbonizzare", name = "Grotti Carbonizzare", maker = "Grotti", kind = "car", tier = "luxury_car", cat = "gt",
		class_label = "GT ROADSTER", model = "0xAB50F48174204E80", price = 155000, atlas = "cars", tile = 3, -- vise-validate: model-hash
		seats = 2, len_ft = 16, top_str = "164 MPH", stats = { 84, 82, 82, 58 },
		desc = "Front-engine Italian V12 hardtop convertible crafted for top-down Ocean Beach drives.",
	},
	{
		id = "infernus2", name = "'96 Pegassi Infernus", maker = "Pegassi", kind = "car", tier = "luxury_car", cat = "gt",
		class_label = "COLLECTOR CLASSIC", model = "0x541613F9417C82BA", price = 245000, atlas = "cars", tile = 15, -- vise-validate: model-hash
		seats = 2, len_ft = 15, top_str = "191 MPH", stats = { 94, 88, 82, 56 },
		desc = "Collector-grade 1990s poster exotic packing brutal 191 mph top speed under classic wedges.",
	},
	{
		id = "cheetah2", name = "'95 Grotti Cheetah", maker = "Grotti", kind = "car", tier = "luxury_car", cat = "gt",
		class_label = "COLLECTOR CLASSIC", model = "0xA7F6AF9F0637077C", price = 225000, atlas = "cars", tile = 14, -- vise-validate: model-hash
		seats = 2, len_ft = 15, top_str = "174 MPH", stats = { 86, 84, 86, 56 },
		desc = "Wide-hipped Vice City collector classic with iconic side strakes and raw analog speed.",
	},
	{
		id = "mambagt", name = "'64 Declasse Mamba GT", maker = "Declasse", kind = "car", tier = "luxury_car", cat = "gt",
		class_label = "VINTAGE ROADSTER", model = "0x7BC49229355A3150", price = 185000, atlas = "cars", tile = 17, -- vise-validate: model-hash
		seats = 2, len_ft = 14, top_str = "175 MPH", stats = { 86, 84, 72, 54 },
		desc = "Featherweight 1960s big-block V8 collector roadster with ferocious punch and vintage chrome.",
	},

	-- TIER B: STREET, MUSCLE & SPORT COUPES (Sunrise Auto Center - Salton ONLY!)
	{
		id = "buffalo6", name = "'19 Bravado Buffalo", maker = "Bravado", kind = "car", tier = "street_car", cat = "muscle",
		class_label = "MUSCLE SEDAN", model = "0x006FB8715D528CAE", price = 74000, atlas = "cars", tile = 16, -- vise-validate: model-hash
		seats = 4, len_ft = 17, top_str = "160 MPH", stats = { 78, 82, 74, 78 },
		desc = "Supercharged four-door American muscle icon - plenty of room for a crew and fast off the line.",
	},
	{
		id = "banshee", name = "Bravado Banshee", maker = "Bravado", kind = "car", tier = "street_car", cat = "muscle",
		class_label = "STREET SPORTS", model = "0x4892BE1F9E76DE37", price = 105000, atlas = "cars", tile = 10, -- vise-validate: model-hash
		seats = 2, len_ft = 16, top_str = "166 MPH", stats = { 82, 80, 78, 60 },
		desc = "Pure rear-wheel-drive V10 brawler that rewards brave hands with massive drift angles.",
	},
	{
		id = "drafter", name = "Obey 8F Drafter", maker = "Obey", kind = "car", tier = "street_car", cat = "coupes",
		class_label = "SPORT COUPE", model = "0x23C17EE8ED35894A", price = 112000, atlas = "cars", tile = 12, -- vise-validate: model-hash
		seats = 2, len_ft = 16, top_str = "159 MPH", stats = { 78, 82, 85, 68 },
		desc = "All-wheel-drive sport coupe with sharp exhaust crackle and confident rain traction.",
	},
	{
		id = "cypher", name = "Ubermacht Cypher", maker = "Ubermacht", kind = "car", tier = "street_car", cat = "coupes",
		class_label = "SPORT COUPE", model = "0x321B763D05866BAD", price = 124000, atlas = "cars", tile = 11, -- vise-validate: model-hash
		seats = 2, len_ft = 15, top_str = "164 MPH", stats = { 80, 82, 88, 66 },
		desc = "Compact German twin-turbo coupe famous for balanced handling and everyday usability.",
	},

	-- TIER B2: RVS & CAMPERS (Buyable & Sleepable Mobile Homes at Sunrise Street Autos + Phone Motors!)
	{
		id = "moocher", name = "'83 Moocher Camper", maker = "Brute", kind = "car", tier = "street_car", cat = "rvs",
		class_label = "RV CAMPER", model = "0x071F190F26C024CC", price = 26500, atlas = "cars", tile = 24, -- vise-validate: model-hash
		seats = 4, len_ft = 22, top_str = "88 MPH", stats = { 44, 42, 54, 72 }, rv = true, cabin_sleep = true,
		desc = "Compact 1983 pop-top camper van with built-in sleeper bunk. Park anywhere across Leonida to sleep inside.",
	},
	{
		id = "journey", name = "'78 Zirconium Journey", maker = "Zirconium", kind = "car", tier = "street_car", cat = "rvs",
		class_label = "MOTORHOME RV", model = "0x21D5061307A28EDC", price = 32000, atlas = "cars", tile = 25, -- vise-validate: model-hash
		seats = 6, len_ft = 28, top_str = "82 MPH", stats = { 40, 38, 46, 78 }, rv = true, cabin_sleep = true,
		desc = "Classic Leonida highway motorhome with rear double bed and kitchenette — a self-contained mobile safehouse.",
	},
	{
		id = "trotter", name = "'95 Trotter Overland", maker = "Brute", kind = "car", tier = "street_car", cat = "rvs",
		class_label = "OVERLAND RV", model = "0x2559BA9E0E35B891", price = 48000, atlas = "cars", tile = 26, -- vise-validate: model-hash
		seats = 4, len_ft = 26, top_str = "94 MPH", stats = { 48, 46, 52, 82 }, rv = true, cabin_sleep = true,
		desc = "Rugged 1995 expedition RV built for Mount Kalaga dirt roads and Grassrivers camps with full sleeper cabin.",
	},
	{
		id = "voyager", name = "Zirconium Voyager Coach", maker = "Zirconium", kind = "car", tier = "street_car", cat = "rvs",
		class_label = "LUXURY RV COACH", model = "0x2D3AD15FD56BCBC0", price = 92000, atlas = "cars", tile = 27, -- vise-validate: model-hash
		seats = 6, len_ft = 32, top_str = "102 MPH", stats = { 54, 52, 50, 88 }, rv = true, cabin_sleep = true,
		desc = "Modern touring land-yacht motorhome featuring master sleeper suite, galley fridge and highway poise.",
	},

	-- TIER C: MOTORCYCLES & TRACK POWERSPORTS (Gellhorn Raceway Motorsports ONLY!)
	{
		id = "sanchez", name = "Maibatsu Sanchez", maker = "Maibatsu", kind = "car", tier = "moto", cat = "bikes",
		class_label = "DIRT BIKE", model = "0x10D323D555AC74DB", price = 11500, atlas = "cars", tile = 23, -- vise-validate: model-hash
		seats = 2, len_ft = 8, top_str = "110 MPH", stats = { 58, 78, 96, 42 },
		desc = "Lightweight backcountry dirt bike built for Mount Kalaga trails, dunes and jumps.",
	},
	{
		id = "double", name = "Dinka Double-T", maker = "Dinka", kind = "car", tier = "moto", cat = "bikes",
		class_label = "SPORT BIKE", model = "0xBBE573F0B7DA49A8", price = 24000, atlas = "cars", tile = 19, -- vise-validate: model-hash
		seats = 2, len_ft = 7, top_str = "160 MPH", stats = { 82, 88, 90, 28 },
		desc = "High-RPM street superbike tuned for highway sprints and razor-sharp alley filtering.",
	},
	{
		id = "fcr", name = "Ubermacht FCR 1000", maker = "Ubermacht", kind = "car", tier = "moto", cat = "bikes",
		class_label = "CAFE RACER", model = "0xC7F646CD87F9A2F4", price = 29000, atlas = "cars", tile = 22, -- vise-validate: model-hash
		seats = 1, len_ft = 7, top_str = "146 MPH", stats = { 74, 80, 86, 34 },
		desc = "Minimalist retro cafe racer mixing bespoke metalwork with nimble city handling.",
	},
	{
		id = "nightblade2", name = "Western Nightblade", maker = "Western", kind = "car", tier = "moto", cat = "bikes",
		class_label = "CHOPPER", model = "0xA31EFFE428B7274C", price = 36000, atlas = "cars", tile = 20, -- vise-validate: model-hash
		seats = 2, len_ft = 8, top_str = "123 MPH", stats = { 66, 74, 72, 46 },
		desc = "Low-slung dark-chrome V-twin cruiser built to rumble down Leonida highways at dusk.",
	},
	{
		id = "carbonrs", name = "Nagasaki Carbon RS", maker = "Nagasaki", kind = "car", tier = "moto", cat = "bikes",
		class_label = "SUPERBIKE", model = "0x736D06980A834213", price = 48000, atlas = "cars", tile = 18, -- vise-validate: model-hash
		seats = 2, len_ft = 7, top_str = "169 MPH", stats = { 86, 94, 92, 28 },
		desc = "Exposed carbon-fiber literbike offering instantaneous throttle snap and race geometry.",
	},
	{
		id = "sfb1000", name = "Nagasaki SFB 1000", maker = "Nagasaki", kind = "car", tier = "moto", cat = "bikes",
		class_label = "HYPER BIKE", model = "0x074C429DDE950BC5", price = 68000, atlas = "cars", tile = 21, -- vise-validate: model-hash
		seats = 2, len_ft = 7, top_str = "169 MPH", stats = { 88, 96, 94, 30 },
		desc = "Track-focused flagship superbike with ferocious midrange pull and surgical lean angles.",
	},
} :: { VehicleSpec }

-- ---------------------------------------------------------------------------
-- 4. APARTMENTS, HOUSES, MANSIONS, GARAGES & MARINAS
--    Prices match real Homestead signs & Real Garages VI lots 1:1!
--    has_yard marks residences eligible for Big-Animal Habitat Enclosures!
-- ---------------------------------------------------------------------------
Catalog.PROPERTIES = {
	-- Starter Homes, Apartments & Condos (South Leonida Realty + Phone Realty App)
	{
		id = "4c4e5260", name = "10th Ave Apartment", area = "Vice City", tier = "starter", cat = "homes",
		kind_label = "APARTMENT", price = 12000, tile = 0, has_yard = false,
		specs = "1 Parking Bay · Indoor Pets OK · Safehouse",
		buy_how = "Set GPS -> Buy at Homestead For Sale Sign (F)",
		stats = { 36, 40, 74, 52 }, x = -1002.2, y = 1070.2, z = 4.33,
		desc = "Affordable starter apartment right in the city with private entry and full Homestead decorating.",
	},
	{
		id = "41b30a9c", name = "Waning Sands Trailer", area = "Kelly County", tier = "starter", cat = "homes",
		kind_label = "TRAILER HOME", price = 20000, tile = 15, has_yard = true,
		specs = "3 Parking Bays · Yard Enclosure Eligible",
		buy_how = "Set GPS -> Buy at Homestead For Sale Sign (F)",
		stats = { 30, 44, 50, 56 }, x = -913.1, y = 4021.2, z = 28.16,
		desc = "Quiet backroads hideout with wide gravel lot, zero nosy neighbors and yard room for big animals.",
	},
	{
		id = "d12694f8", name = "Hamlet Cottage", area = "Hamlet", tier = "starter", cat = "homes",
		kind_label = "COTTAGE", price = 25000, tile = 8, has_yard = true,
		specs = "Fenced Yard · Yard Enclosure Eligible · Driveway",
		buy_how = "Set GPS -> Buy at Homestead For Sale Sign (F)",
		stats = { 44, 52, 62, 60 }, x = -2666.0, y = -3210.5, z = 5.75,
		desc = "Cozy pastel south-side cottage near South Leonida Realty and the Keys highway.",
	},
	{
		id = "28f9b969", name = "Southside House", area = "Vice City South", tier = "starter", cat = "homes",
		kind_label = "CITY HOUSE", price = 40000, tile = 12, has_yard = true,
		specs = "2 Parking Bays · Yard Enclosure Eligible",
		buy_how = "Set GPS -> Buy at Homestead For Sale Sign (F)",
		stats = { 50, 58, 76, 58 }, x = -1878.8, y = -2076.4, z = 4.05,
		desc = "Classic turquoise Vice City bungalow with downtown skyline backdrop and quick airport access.",
	},
	{
		id = "fdbe4eb2", name = "9th Ave House", area = "Vice City", tier = "starter", cat = "homes",
		kind_label = "SUBURBAN HOUSE", price = 55000, tile = 1, has_yard = true,
		specs = "2 Parking Bays · Fenced Lawn · Yard Enclosure",
		buy_how = "Set GPS -> Buy at Homestead For Sale Sign (F)",
		stats = { 56, 62, 78, 64 }, x = -783.7, y = 1471.5, z = 2.52,
		desc = "Well-kept central city home with gated front lawn and quick access to Vice Dock & shops.",
	},
	{
		id = "255caea2", name = "Ocean Beach Condo", area = "Ocean Beach", tier = "luxury", cat = "homes",
		kind_label = "BEACH CONDO", price = 65000, tile = 16, has_yard = false,
		specs = "Ocean Drive · Balcony · Indoor Pets OK",
		buy_how = "Set GPS -> Buy at Homestead For Sale Sign (F)",
		stats = { 72, 54, 95, 70 }, x = 1484.3, y = 1167.9, z = 14.97,
		desc = "Prime Art-Deco coastal condo steps from Ocean Beach boardwalk, hotels and marinas.",
	},
	{
		id = "0ce641d5", name = "Salton House", area = "Vice City West", tier = "starter", cat = "homes",
		kind_label = "SPANISH VILLA", price = 75000, tile = 7, has_yard = true,
		specs = "2 Parking Bays · Private Drive · Yard Enclosure",
		buy_how = "Set GPS -> Buy at Homestead For Sale Sign (F)",
		stats = { 62, 66, 72, 66 }, x = -1359.5, y = -722.3, z = 2.58,
		desc = "Classic stucco courtyard home shaded by mature palms minutes from downtown.",
	},
	{
		id = "7260b9a4", name = "Lake Tallaloko Cabin", area = "Mount Kalaga", tier = "starter", cat = "homes",
		kind_label = "LOG CABIN", price = 85000, tile = 9, has_yard = true,
		specs = "3 Parking Bays · Mountain Acreage · Safehouse",
		buy_how = "Set GPS -> Buy at Homestead For Sale Sign (F)",
		stats = { 68, 66, 64, 78 }, x = -1978.7, y = 7052.1, z = 40.95,
		desc = "Hand-hewn northern timber retreat in Mount Kalaga pine country - ideal for bears & panthers.",
	},
	{
		id = "73d16432", name = "Belville House", area = "Belville", tier = "starter", cat = "homes",
		kind_label = "FAMILY HOME", price = 110000, tile = 5, has_yard = true,
		specs = "2 Parking Bays · Manicured Yard · Safehouse",
		buy_how = "Set GPS -> Buy at Homestead For Sale Sign (F)",
		stats = { 70, 72, 74, 72 }, x = -1439.7, y = 2981.9, z = 14.08,
		desc = "Clean white suburban residence with wide lawn and attached garage.",
	},
	{
		id = "bf423ee1", name = "Kelly County House", area = "Kelly County", tier = "starter", cat = "homes",
		kind_label = "RANCH HOME", price = 150000, tile = 11, has_yard = true,
		specs = "2 Parking Bays · Horse & Exotic Compound Ready",
		buy_how = "Set GPS -> Buy at Homestead For Sale Sign (F)",
		stats = { 74, 78, 68, 76 }, x = -2592.6, y = 4235.0, z = 21.81,
		desc = "Sprawling county ranch with palm-lined circular drive and abundant yard space for enclosures.",
	},
	-- Luxury Mansions & Waterfront Estates (Vice City Premier Realty ONLY!)
	{
		id = "3bd46e8b", name = "Watson Lake House", area = "Watson Lake", tier = "luxury", cat = "mansions",
		kind_label = "LAKEFRONT HOUSE", price = 190000, tile = 10, has_yard = true,
		specs = "5 Parking Bays · 1 Boat Mooring · Gator Lagoon",
		buy_how = "Set GPS -> Buy at Homestead For Sale Sign (F)",
		stats = { 78, 76, 80, 76 }, x = -4568.3, y = -2949.0, z = 1.70,
		desc = "Elevated waterfront retreat with wrap-around balcony, boat mooring and marshland yard.",
	},
	{
		id = "ffb7abc1", name = "Key Lento Stilt House", area = "Key Lento", tier = "luxury", cat = "mansions",
		kind_label = "KEYS WATERFRONT", price = 220000, tile = 17, has_yard = true,
		specs = "3 Parking Bays · 3 Boat Moorings · Gator Lagoon",
		buy_how = "Set GPS -> Buy at Homestead For Sale Sign (F)",
		stats = { 80, 74, 86, 74 }, x = -2342.0, y = -5541.1, z = 1.86,
		desc = "Iconic Leonida Keys waterfront home featuring three direct deep-water boat slips.",
	},
	{
		id = "a3291a6f", name = "Lake Bonner House", area = "Lake Bonner", tier = "luxury", cat = "mansions",
		kind_label = "MEDITERRANEAN HOME", price = 260000, tile = 6, has_yard = true,
		specs = "2 Parking Bays · Yard Enclosure · Lakeside",
		buy_how = "Set GPS -> Buy at Homestead For Sale Sign (F)",
		stats = { 84, 80, 82, 82 }, x = -25.9, y = 3501.4, z = 2.71,
		desc = "Upscale Spanish-tile residence with paver driveway and serene lakeside grounds.",
	},
	{
		id = "5cdf19a0", name = "Peacock Bay Houseboat", area = "Peacock Bay", tier = "luxury", cat = "mansions",
		kind_label = "FLOATING HOME", price = 350000, tile = 14, has_yard = false,
		specs = "2 Shore Bays · Double-Deck Floating Vessel",
		buy_how = "Set GPS -> Buy at Homestead For Sale Sign (F)",
		stats = { 88, 72, 92, 80 }, x = -792.9, y = -2003.2, z = 1.43,
		desc = "Live directly on the water aboard a custom twin-deck floating residence in Peacock Bay.",
	},
	{
		id = "b577b050", name = "Leaf Links Mansion", area = "Leaf Links Island", tier = "luxury", cat = "mansions",
		kind_label = "PALM ESTATE", price = 475000, tile = 4, has_yard = true,
		specs = "5 Parking Bays · Estate Compound Eligible",
		buy_how = "Set GPS -> Buy at Homestead For Sale Sign (F)",
		stats = { 92, 90, 94, 90 }, x = 538.8, y = 2288.1, z = 3.35,
		desc = "Grand Mediterranean estate framed by royal palms on exclusive Leaf Links Island.",
	},
	{
		id = "7dbeff7e", name = "Capri Mansion", area = "Capri", tier = "luxury", cat = "mansions",
		kind_label = "MODERN VILLA", price = 650000, tile = 2, has_yard = true,
		specs = "3 Parking Bays · Estate Compound Eligible",
		buy_how = "Set GPS -> Buy at Homestead For Sale Sign (F)",
		stats = { 95, 92, 88, 92 }, x = -6671.8, y = -273.9, z = 3.41,
		desc = "Ultra-modern multi-level glass mansion perched on Capri's prestigious western coast.",
	},
	{
		id = "7778f46e", name = "Vespucci Mansion", area = "Star / Vespucci", tier = "luxury", cat = "mansions",
		kind_label = "POOL MANSION", price = 850000, tile = 13, has_yard = true,
		specs = "4 Parking Bays · 1 Boat Mooring · Pool Deck",
		buy_how = "Set GPS -> Buy at Homestead For Sale Sign (F)",
		stats = { 97, 94, 96, 94 }, x = 512.8, y = 1223.4, z = 1.29,
		desc = "Resort-grade bayfront mansion with infinity pool lounge and private yacht mooring.",
	},
	{
		id = "d320f240", name = "Star Island Mansion", area = "Star Island", tier = "luxury", cat = "mansions",
		kind_label = "FLAGSHIP ESTATE", price = 1000000, tile = 3, has_yard = true,
		specs = "7 Parking Bays · 2 Boat Moorings · 5 Rooms · Pool",
		buy_how = "Set GPS -> Buy at Homestead For Sale Sign (F)",
		stats = { 100, 100, 100, 98 }, x = 635.0, y = 410.7, z = 4.56,
		desc = "Vice City's crown jewel - monumental Star Island estate with pool terrace and dual yacht berths.",
	},
	-- Standalone Buyable Garages (35 Car Garages/Lots), Marinas & Hangars — 1:1 synced with Storage.FACILITIES!
	{
		id = "0c91daf5", name = "Marsh Bend Garage", area = "South Leonida", tier = "starter", cat = "garages",
		kind_label = "2-BAY GARAGE", price = 14400, tile = 22, has_yard = false,
		specs = "2 Car Bays · Budget Lock-Up",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 42, 60, 62, 72 }, x = -2345.0, y = -3426.9, z = 9.5,
		desc = "Budget southern lock-up garage ideal for stashing getaway vehicles out of sight.",
	},
	{
		id = "f9a969e8", name = "Palm Key Garage", area = "Palm Key", tier = "starter", cat = "garages",
		kind_label = "2-BAY GARAGE", price = 15300, tile = 23, has_yard = false,
		specs = "2 Car Bays · Roll-Up Shutter",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 44, 62, 66, 74 }, x = -3989.5, y = -3001.9, z = 5.3,
		desc = "Sturdy western keys garage with heavy steel shutter and clean highway access.",
	},
	{
		id = "f4b14cd5", name = "Key Lento Garage", area = "Key Lento", tier = "starter", cat = "garages",
		kind_label = "2-BAY GARAGE", price = 18500, tile = 23, has_yard = false,
		specs = "2 Car Bays · Keys Highway",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 46, 62, 68, 74 }, x = -2325.7, y = -5705.7, z = 4.2,
		desc = "Sturdy island storage bay right off the Key Lento overseas highway.",
	},
	{
		id = "c00677c7", name = "Kelly County Garage", area = "Kelly County", tier = "starter", cat = "garages",
		kind_label = "2-BAY BARN", price = 19500, tile = 22, has_yard = false,
		specs = "2 Wide Bays · Trucks & RVs",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 48, 66, 64, 76 }, x = -2924.0, y = 4213.9, z = 23.5,
		desc = "Rural 2-bay barn lock-up out in Kelly County ideal for trucks, muscle cars & RVs.",
	},
	{
		id = "1a31c7f5", name = "Crosstown West Annex", area = "Vice City West", tier = "starter", cat = "garages",
		kind_label = "2-BAY ANNEX", price = 22000, tile = 18, has_yard = false,
		specs = "2 Industrial Bays · Wide Clearance",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 54, 68, 78, 76 }, x = -1407.9, y = -702.2, z = 3.6,
		desc = "Commercial steel shutter annex off the Crosstown industrial spur.",
	},
	{
		id = "5eebe2fe", name = "Underpass Garage", area = "Vice City Central", tier = "starter", cat = "garages",
		kind_label = "2-BAY GARAGE", price = 24000, tile = 20, has_yard = false,
		specs = "2 Car Bays · Central City",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 54, 66, 82, 76 }, x = -673.3, y = 1382.5, z = 3.4,
		desc = "Discreet concrete city lock-up tucked beneath central Vice City roadways.",
	},
	{
		id = "299521c5", name = "Crosstown Garage", area = "Crosstown, Vice City", tier = "starter", cat = "garages",
		kind_label = "2-BAY GARAGE", price = 25000, tile = 18, has_yard = false,
		specs = "2 Wide Industrial Bays · RV Ready",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 58, 70, 80, 78 }, x = -1369.3, y = -379.6, z = 3.9,
		desc = "Wide industrial warehouse garage minutes from Sunrise Auto Center and downtown.",
	},
	{
		id = "fac_hamlet_courtyard", name = "Hamlet Courtyard Lock-Up", area = "Hamlet", tier = "starter", cat = "garages",
		kind_label = "2-BAY LOT", price = 26000, tile = 20, has_yard = false,
		specs = "2 Car Bays · Residential Courtyard",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 56, 68, 72, 76 }, x = -2652.0, y = -3204.0, z = 5.7,
		desc = "Quiet 2-bay residential courtyard lot in southern Hamlet.",
	},
	{
		id = "fac_chips_lot", name = "Chip's Back Lot", area = "Key Lento", tier = "starter", cat = "garages",
		kind_label = "2-BAY LOT", price = 28000, tile = 23, has_yard = false,
		specs = "2 Wide Bays · Behind Body Shop",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 56, 70, 70, 78 }, x = -2503.6, y = -6046.4, z = 4.4,
		desc = "Discreet 2-bay Keys yard behind Chip's Body Shop with zero questions asked.",
	},
	{
		id = "fac_tenth_ave_lot", name = "10th Avenue Lot", area = "La Perle, Vice City", tier = "starter", cat = "garages",
		kind_label = "3-BAY LOT", price = 30000, tile = 20, has_yard = false,
		specs = "3 City Bays · La Perle",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 58, 72, 80, 76 }, x = -755.3, y = 1668.0, z = 4.8,
		desc = "Budget 3-bay La Perle side lot tucked off NW 10th Ave for quick city stashes.",
	},
	{
		id = "fac_watson_boathouse_lot", name = "Watson Marsh Carport", area = "Watson Lake", tier = "starter", cat = "garages",
		kind_label = "2-BAY LOT", price = 31000, tile = 22, has_yard = false,
		specs = "2 Wide Bays · Trucks & RVs",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 58, 72, 68, 76 }, x = -4552.0, y = -2952.0, z = 2.6,
		desc = "Two waterfront gravel bays overlooking Watson Lake marshlands.",
	},
	{
		id = "fac_ambrosia_mill", name = "Ambrosia Mill Yard", area = "Ambrosia", tier = "starter", cat = "garages",
		kind_label = "3-BAY YARD", price = 32000, tile = 22, has_yard = false,
		specs = "3 Wide Bays · RV & Truck Ready",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 60, 74, 70, 78 }, x = -4618.0, y = 3965.0, z = 14.5,
		desc = "Three industrial cane-country bays in Ambrosia with room for full-size RVs.",
	},
	{
		id = "fac_peacock_shore", name = "Peacock Bay Shore Garage", area = "Peacock Bay", tier = "starter", cat = "garages",
		kind_label = "2-BAY SHORE", price = 34000, tile = 21, has_yard = false,
		specs = "2 Bays · Pier 2 Access",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 62, 72, 76, 78 }, x = -1076.9, y = -2230.6, z = 2.6,
		desc = "Two shorefront parking bays right outside Peacock Bay Pier 2.",
	},
	{
		id = "fac_euroform_alley", name = "Euroform Alley Lock-Up", area = "Tequesta, Vice City", tier = "starter", cat = "garages",
		kind_label = "2-BAY LOCK-UP", price = 38000, tile = 18, has_yard = false,
		specs = "2 Bays · Behind Euroform Shop",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 64, 74, 84, 80 }, x = -1157.5, y = -89.5, z = 1.1,
		desc = "Discreet 2-bay roller-door alley storage right behind Euroform Automotive.",
	},
	{
		id = "fac_belville_strip", name = "Belville Suburban Bays", area = "Belville", tier = "starter", cat = "garages",
		kind_label = "2-BAY LOT", price = 39000, tile = 20, has_yard = false,
		specs = "2 Suburban Bays · Paved",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 64, 74, 76, 78 }, x = -1420.0, y = 2972.0, z = 14.9,
		desc = "Two clean paved suburban storage bays off Belville Boulevard.",
	},
	{
		id = "fac_wildhog_workshop", name = "Wild Hog Point Barn", area = "Port Gellhorn West", tier = "starter", cat = "garages",
		kind_label = "3-BAY BARN", price = 44000, tile = 22, has_yard = false,
		specs = "3 Wide Bays · Rural Workshop",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 66, 78, 70, 80 }, x = -7371.7, y = 3169.5, z = 4.9,
		desc = "Remote 3-bay rural workshop shelter at Wild Hog Point for off-roaders, muscle & RVs.",
	},
	{
		id = "fac_bayside_garage", name = "Vice Bayside Collector Lot", area = "Decor District, Vice City", tier = "starter", cat = "garages",
		kind_label = "4-BAY LOT", price = 45000, tile = 20, has_yard = false,
		specs = "4 Wide Bays · Decor District",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 70, 78, 84, 82 }, x = -203.8, y = 2027.4, z = 2.3,
		desc = "Private 4-bay Vice City lot for street cars, sports classics, bikes & RVs.",
	},
	{
		id = "42185437", name = "North Canal Double Garage", area = "North Canal, Vice City", tier = "starter", cat = "garages",
		kind_label = "2-BAY GARAGE", price = 46000, tile = 21, has_yard = false,
		specs = "2 Canal Bays · Fast Highway Access",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 68, 74, 84, 80 }, x = -348.8, y = 1708.2, z = 3.7,
		desc = "Clean 2-bay canal-side lock-up in northern Vice City with fast highway egress.",
	},
	{
		id = "fac_salton_forecourt", name = "Salton Auto Storage Yard", area = "Salton, Vice City", tier = "starter", cat = "garages",
		kind_label = "3-BAY YARD", price = 54000, tile = 18, has_yard = false,
		specs = "3 Wide Bays · Muscle & RVs",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 70, 78, 82, 82 }, x = -1624.5, y = -1764.0, z = 4.5,
		desc = "Sunlit 3-bay paved yard adjacent to Salton Street Autos built for muscle cars & RVs.",
	},
	{
		id = "fac_kalaga_camp", name = "Kalaga Backwoods Camp", area = "Mount Kalaga", tier = "starter", cat = "garages",
		kind_label = "4-BAY CAMP", price = 60000, tile = 22, has_yard = false,
		specs = "4 Off-Road Bays · Mount Kalaga",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 72, 80, 72, 82 }, x = -2805.0, y = 7395.0, z = 70.5,
		desc = "Four mountain clearing spots in Mount Kalaga National Park built for off-roaders & RVs.",
	},
	{
		id = "fac_tallaloko_lodge_lot", name = "Tallaloko Alpine Lot", area = "Mount Kalaga", tier = "starter", cat = "garages",
		kind_label = "3-BAY LOT", price = 64000, tile = 22, has_yard = false,
		specs = "3 Alpine Bays · Resort Adjacent",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 74, 80, 76, 84 }, x = -1928.0, y = 7035.0, z = 44.1,
		desc = "Three pine-lined mountain parking bays beside Tallaloko Lakeside Resort.",
	},
	{
		id = "fac_monarch_warehouse", name = "Old Monarch Warehouse", area = "Sweetbay Road, Capri", tier = "starter", cat = "garages",
		kind_label = "5-BAY WAREHOUSE", price = 75000, tile = 18, has_yard = false,
		specs = "5 Wide Bays · Capri Industrial",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 76, 84, 78, 84 }, x = -6651.6, y = 485.1, z = 10.7,
		desc = "Five quiet storage bays beside the old Monarch Fiber warehouse in Capri.",
	},
	{
		id = "fac_gellhorn_south_pits", name = "Gellhorn South Paddock", area = "Port Gellhorn", tier = "starter", cat = "garages",
		kind_label = "4-BAY PADDOCK", price = 92000, tile = 18, has_yard = false,
		specs = "4 Trackside Stalls · RV Ready",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 78, 84, 80, 86 }, x = -6784.0, y = 2210.9, z = 18.6,
		desc = "Four southern trackside pit stalls at Gellhorn Raceway with wide trailer & RV clearance.",
	},
	{
		id = "fac_gellhorn_north_pits", name = "Gellhorn North Paddock", area = "Port Gellhorn", tier = "starter", cat = "garages",
		kind_label = "4-BAY PADDOCK", price = 96000, tile = 18, has_yard = false,
		specs = "4 End-Row Pit Stalls · Raceway",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 80, 84, 80, 86 }, x = -6825.2, y = 2161.5, z = 18.6,
		desc = "Four end-row raceway bays along the Gellhorn straight for collector bikes & track cars.",
	},
	{
		id = "fac_gellhorn_paddock", name = "Gellhorn Trackside Paddock", area = "Port Gellhorn", tier = "starter", cat = "garages",
		kind_label = "6-BAY PADDOCK", price = 125000, tile = 18, has_yard = false,
		specs = "6 Trackside Bays · Bikes, Race & RVs",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 84, 88, 82, 88 }, x = -6712.0, y = 2297.5, z = 18.6,
		desc = "Six trackside paddock bays at Gellhorn Raceway for motorcycles, coupes, race cars & RVs.",
	},
	{
		id = "9eb155fe", name = "North Surf Garage", area = "North Beach", tier = "luxury", cat = "garages",
		kind_label = "2-BAY VAULT", price = 42500, tile = 21, has_yard = false,
		specs = "2 Coastal Bays · North Beach",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 74, 76, 88, 84 }, x = 1511.3, y = 2052.3, z = 6.0,
		desc = "Clean beachside vault for exotics along Vice City's northern coastline.",
	},
	{
		id = "b1d2df11", name = "Ocean Mile Garage", area = "Ocean Beach", tier = "luxury", cat = "garages",
		kind_label = "2-BAY VAULT", price = 50000, tile = 19, has_yard = false,
		specs = "2 Prime Bays · Ocean Beach",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 80, 80, 94, 86 }, x = 1830.1, y = 1017.7, z = 4.1,
		desc = "Premier Ocean Beach storage bay steps from luxury condos and coastal hotels.",
	},
	{
		id = "db6118b4", name = "Ocean Strip Garage", area = "Ocean Beach", tier = "luxury", cat = "garages",
		kind_label = "2-BAY LOCK-UP", price = 52000, tile = 19, has_yard = false,
		specs = "2 Coastal Bays · Ocean Strip",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 78, 78, 92, 84 }, x = 1947.1, y = 862.6, z = 4.5,
		desc = "Clean beachside 2-bay shutter lock-up two blocks off the Ocean Beach strip.",
	},
	{
		id = "05ed16a9", name = "Ocean Beach Double Garage", area = "Ocean Beach", tier = "luxury", cat = "garages",
		kind_label = "2-BAY GARAGE", price = 68000, tile = 19, has_yard = false,
		specs = "2 Steel-Door Bays · Ocean Beach",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 82, 82, 92, 86 }, x = 1659.9, y = 446.1, z = 2.9,
		desc = "Two coastal steel-door lock-up bays steps off Ocean Beach Boulevard.",
	},
	{
		id = "fac_bayside_promenade", name = "Bayside Promenade Lot", area = "Vice City Harbor", tier = "luxury", cat = "garages",
		kind_label = "3-BAY HARBOR", price = 78000, tile = 21, has_yard = false,
		specs = "3 Waterfront Bays · Vice Harbor",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 82, 82, 92, 86 }, x = -168.0, y = 405.0, z = 2.1,
		desc = "Three waterfront bays steps from Vice Dock Yachts & Premier Realty.",
	},
	{
		id = "fac_euroform_roof", name = "Euroform Rooftop Deck", area = "Tequesta, Vice City", tier = "luxury", cat = "garages",
		kind_label = "4-BAY DECK", price = 82000, tile = 19, has_yard = false,
		specs = "4 Rooftop Bays · Central Tequesta",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 84, 84, 90, 88 }, x = -1080.2, y = -338.0, z = 28.7,
		desc = "Elevated 4-bay open-air parking structure deck overlooking central Tequesta.",
	},
	{
		id = "fac_vcia_longterm", name = "VCIA Long-Term Vault", area = "Vice City Int'l", tier = "luxury", cat = "garages",
		kind_label = "4-BAY APRON", price = 110000, tile = 18, has_yard = false,
		specs = "4 Secure Bays · Airport Apron",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 86, 86, 92, 90 }, x = -2592.0, y = -68.0, z = 3.3,
		desc = "Four secure airport-apron bays steps from Autograph Executive Aviation.",
	},
	{
		id = "fac_ocean_drive_north", name = "Ocean Drive North Deck", area = "Ocean Beach, Vice City", tier = "luxury", cat = "garages",
		kind_label = "4-BAY DECK", price = 135000, tile = 19, has_yard = false,
		specs = "4 Ocean Drive Bays · Y Hotel Strip",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 88, 86, 96, 90 }, x = 1948.5, y = 1562.0, z = 4.5,
		desc = "Four prime Ocean Drive parking bays right beside the Y Hotel beachfront strip.",
	},
	{
		id = "fac_ocean_vault", name = "Ocean Beach Level 2 Vault", area = "Ocean Beach, Vice City", tier = "luxury", cat = "garages",
		kind_label = "6-BAY VAULT", price = 165000, tile = 19, has_yard = false,
		specs = "6 Covered Supercar Bays · Gated Deck",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 92, 92, 96, 92 }, x = 1424.1, y = 1350.0, z = 6.8,
		desc = "Gated 6-bay Ocean Beach concrete deck tailored for supercars & luxury exotics.",
	},
	{
		id = "fac_pegassi_tower", name = "Pegassi East Tower Valet", area = "Tequesta Retreat, Vice City", tier = "luxury", cat = "garages",
		kind_label = "VIP VALET CIRCLE", price = 240000, tile = 19, has_yard = false,
		specs = "3 VIP Hypercar Bays · Valet Plaza",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 96, 90, 98, 94 }, x = -64.7, y = -953.2, z = 9.7,
		desc = "Three VIP valet spots along the Pegassi Residences brick circle for flagship hypercars.",
	},
	{
		id = "fac_peacock_pier2", name = "Peacock Bay Pier 2 Slips", area = "Peacock Bay", tier = "starter", cat = "garages",
		kind_label = "2-SLIP MARINA", price = 48000, tile = 14, has_yard = false,
		specs = "2 Boat Slips (up to 62 ft) · Physical Storage",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 72, 76, 84, 80 }, x = -928.7, y = -2478.3, z = 1.5,
		desc = "Two quiet end-of-pier slips at Peacock Bay for sportfishers & express cruisers.",
	},
	{
		id = "fac_vicedock_slips", name = "Vice Dock Marina Slips", area = "Vice City Harbor", tier = "luxury", cat = "garages",
		kind_label = "3-SLIP MARINA", price = 85000, tile = 14, has_yard = false,
		specs = "3 Boat Slips (up to 60 ft) · Physical Storage",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 78, 80, 92, 84 }, x = -46.0, y = 498.0, z = 1.5,
		desc = "Three deep-water slips in Vice City Harbor for speedboats, sportfishers & express cruisers.",
	},
	{
		id = "fac_manatee_berths", name = "Manatee Superyacht Pier", area = "Penmarch Isle", tier = "luxury", cat = "garages",
		kind_label = "SUPERYACHT PIER", price = 260000, tile = 14, has_yard = false,
		specs = "2 Deep Berths (up to 105 ft) · Superyacht Storage",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 94, 96, 90, 90 }, x = 834.0, y = 1757.4, z = 1.5,
		desc = "Admiral's Pier with two massive deep-water berths built for Dibnah 84 and Calder Yakuruna.",
	},
	{
		id = "fac_southpoint_hangar", name = "Southpoint Strip & Pad", area = "Mariana County", tier = "starter", cat = "garages",
		kind_label = "BUSH AIRFIELD", price = 190000, tile = 22, has_yard = false,
		specs = "2 Prop Stands (<=54 ft span) + 1 Helipad · Physical Storage",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 76, 86, 78, 86 }, x = -2789.5, y = -4263.9, z = 3.5,
		desc = "Private southern airstrip storing two bush/prop planes and one helicopter on-site.",
	},
	{
		id = "fac_vcia_hangar", name = "VCIA Executive Hangar", area = "Vice City Int'l", tier = "luxury", cat = "garages",
		kind_label = "EXEC JET HANGAR", price = 480000, tile = 18, has_yard = false,
		specs = "2 Jet Bays (<=66 ft span) + 2 VIP Helipads",
		buy_how = "Buy Here or in Phone > Sunshine",
		stats = { 96, 98, 94, 96 }, x = -2750.0, y = -235.0, z = 3.3,
		desc = "Private VCIA corporate hangar with full runway & wingspan clearance for Shamal & Nimbus jets.",
	},
} :: { PropertySpec }

-- ---------------------------------------------------------------------------
-- 5. CLASS-TIERED PHYSICAL SHOWROOMS & BROKERAGES (9 Verified World Venues)
-- ---------------------------------------------------------------------------
Catalog.SHOWROOMS = {
	{
		id = "vice_dock_yachts",
		name = "VICE DOCK LUXURY YACHTS",
		short = "Vice Dock Yachts",
		kind = "boats",
		tier = "yacht",
		icon = "yacht",
		color = 0x2ECCE8,
		npc_model = "0x2DC8B5A4BD0C556B", -- vise-validate: model-hash (s_m_x_aa_yachtcaptainmid_00)
		npc_name = "Capt. Rafael",
		npc_scenario = 0xD5BA327D, -- stand_clipboard_inventory
		voice_pack = "yacht_broker",
		display_id = "shasa",
		-- On the waterfront paving south of the flagpole, facing the promenade.
		seller = { x = -124.20, y = 412.20, z = 2.15, h = 1.57 },
		preview = { x = -40.0, y = 510.0, z = 0.25, h = 2.35 },
		deliver = { x = -40.0, y = 510.0, z = 0.25, h = 2.35 },
		prompt = "Speak with Capt. Rafael (Luxury Yachts)",
		greeting = "Welcome to Vice Dock Luxury Yachts. Looking for an express cruiser or a ninety-foot flagship today?",
		tabs = {
			{ id = "cruisers", label = "CRUISERS" },
			{ id = "yachts", label = "SUPERYACHTS" },
			{ id = "storage", label = "MY SLIPS" },
		},
	},
	{
		id = "key_lento_boatworks",
		name = "KEY LENTO BOATWORKS",
		short = "Key Lento Boats",
		kind = "boats",
		tier = "small_boat",
		icon = "boat",
		color = 0x2ECCE8,
		npc_model = "0x5206B59D2760907A", -- vise-validate: model-hash (s_m_x_aa_marinastaff_00)
		npc_name = "Dale",
		npc_scenario = 0x34609DAC, -- stand_write_notebook
		voice_pack = "keys_boat",
		display_id = "skivvy",
		-- The terrace landing leaves the seawall path, bench and gate clear.
		seller = { x = -3300.80, y = -6580.60, z = 1.95, h = 4.35 },
		preview = { x = -3238.0, y = -6498.0, z = 0.35, h = 5.95 },
		deliver = { x = -3238.0, y = -6498.0, z = 0.35, h = 5.95 },
		prompt = "Speak with Dale (Small Craft & Fishing)",
		greeting = "Hey there, welcome down to Key Lento Boatworks! Got jet skis, airboats, and offshore consoles ready to hit the chop.",
		tabs = {
			{ id = "small", label = "JET SKIS & SMALL" },
			{ id = "sport", label = "SPORT & FISH" },
			{ id = "storage", label = "MY SLIPS" },
		},
	},
	{
		id = "autograph_exec_air",
		name = "AUTOGRAPH EXECUTIVE AVIATION",
		short = "Autograph Aviation",
		kind = "aircraft",
		tier = "exec_air",
		icon = "plane",
		color = 0xF5B642,
		npc_model = "0x6DE15B100C56BF74", -- vise-validate: model-hash (a_f_x_aa_cellericaexecutive_mixed_mixed_mid_00)
		npc_name = "Camille Laurent",
		npc_scenario = 0x671519D0, -- stand_tablet
		voice_pack = "exec_air",
		display_id = "shamal",
		seller = { x = -2608.3, y = -77.8, z = 3.26, h = 3.60 },
		preview = { x = -2750.0, y = -235.0, z = 3.30, h = 0.45 },
		deliver = { x = -2750.0, y = -235.0, z = 3.30, h = 0.45 },
		deliver_heli = { x = -2555.0, y = -105.0, z = 3.30, h = 3.14 },
		prompt = "Speak with Camille Laurent (Executive Aviation)",
		greeting = "Good to see you at Autograph Aviation. Our private jets and executive helicopters are fueled on the VCIA tarmac.",
		tabs = {
			{ id = "jets", label = "PRIVATE JETS" },
			{ id = "heli", label = "VIP HELICOPTERS" },
			{ id = "storage", label = "MY HANGARS" },
		},
	},
	{
		id = "southpoint_bush_air",
		name = "SOUTHPOINT BUSH & CHARTER AIR",
		short = "Southpoint Aviation",
		kind = "aircraft",
		tier = "bush_air",
		icon = "airfield",
		color = 0xF5B642,
		npc_model = "0x4C7734F50820B5A9", -- vise-validate: model-hash (s_m_x_aa_airplanepilot_00)
		npc_name = "Hank",
		npc_scenario = 0x34609DAC, -- stand_write_notebook
		voice_pack = "bush_air",
		display_id = "duster",
		seller = { x = -2771.50, y = -4235.50, z = 2.33, h = 2.60 },
		preview = { x = -2789.46, y = -4263.93, z = 3.05, h = 3.73 },
		deliver = { x = -2789.46, y = -4263.93, z = 3.05, h = 3.73 },
		deliver_heli = { x = -2776.73, y = -4209.84, z = 3.45, h = 3.14 },
		prompt = "Speak with Hank (Bush & Charter Air)",
		greeting = "Welcome out to Southpoint Strip. If it has a prop or pontoons and can land in the backwoods, I sell it.",
		tabs = {
			{ id = "prop", label = "PROP & SEAPLANES" },
			{ id = "heli", label = "SCOUT HELI" },
			{ id = "storage", label = "MY HANGARS" },
		},
	},
	{
		id = "sunrise_luxury_autos",
		name = "SUNRISE LUXURY AUTOS",
		short = "Sunrise Luxury Autos",
		kind = "cars",
		tier = "luxury_car",
		icon = "luxury_car",
		color = 0xFF5C8A,
		npc_model = "0xBA1C7B4D6B384894", -- vise-validate: model-hash (s_m_x_aa_shopkeepercarsaleshigh_00)
		npc_name = "Marcus Bell",
		npc_scenario = 0xD5BA327D, -- stand_clipboard_inventory
		voice_pack = "luxury_auto",
		display_id = "emerus",
		-- Pegassi Residences East Tower Luxury Valet Plaza (verified 10/10 open plaza!)
		seller = { x = -74.29, y = -954.41, z = 9.74, h = 4.70 },
		preview = { x = -64.74, y = -953.18, z = 9.72, h = 1.49 },
		deliver = { x = -54.12, y = -956.66, z = 9.73, h = 1.06 },
		prompt = "Speak with Marcus (Exotics & Hypercars)",
		greeting = "Welcome to Sunrise Luxury Autos at Pegassi Plaza. Only Vice City's finest exotics and collector classics sit on this brick.",
		tabs = {
			{ id = "super", label = "HYPERCARS" },
			{ id = "gt", label = "EXOTIC GT & CLASSICS" },
			{ id = "storage", label = "MY GARAGES" },
		},
	},
	{
		id = "salton_street_autos",
		name = "SUNRISE STREET AUTOS",
		short = "Sunrise Street Autos",
		kind = "cars",
		tier = "street_car",
		icon = "street_car",
		color = 0xE87A5D,
		npc_model = "0x6E1532FDBD31239D", -- vise-validate: model-hash (s_m_x_aa_shopkeepercarsales_00)
		npc_name = "Rico",
		npc_scenario = 0x240964F6, -- stand_armscrossed
		voice_pack = "street_auto",
		display_id = "buffalo6",
		-- Real GTA VI Sunrise Autos Salton outdoor sunny forecourt (wide open sunlit asphalt in front of showroom!)
		seller = { x = -1646.50, y = -1774.50, z = 4.47, h = 5.65 },
		preview = { x = -1641.50, y = -1768.00, z = 4.47, h = 2.35 },
		deliver = { x = -1638.50, y = -1774.50, z = 4.47, h = 2.35 },
		prompt = "Speak with Rico (Muscle, Street & RVs)",
		greeting = "Yo, welcome to Sunrise Street Autos in Salton! Honest muscle, street coupes, and road-ready RV campers - no Pegassi Plaza markup.",
		tabs = {
			{ id = "muscle", label = "MUSCLE & SPORTS" },
			{ id = "coupes", label = "STREET COUPES" },
			{ id = "rvs", label = "RVS & CAMPERS" },
			{ id = "storage", label = "MY GARAGES" },
		},
	},
	{
		id = "gellhorn_motorsports",
		name = "GELLHORN RACEWAY MOTORSPORTS",
		short = "Gellhorn Motorsports",
		kind = "cars",
		tier = "moto",
		icon = "moto",
		color = 0xFF5C8A,
		npc_model = "0xB6B7E5184CB63070", -- vise-validate: model-hash (s_f_x_aa_genmech_00)
		npc_name = "Tessa Cole",
		npc_scenario = 0x240964F6, -- stand_armscrossed
		voice_pack = "moto_dealer",
		display_id = "carbonrs",
		-- Gellhorn Raceway open sunlit pit lane (verified 10/10!)
		seller = { x = -6743.00, y = 2238.50, z = 18.61, h = 5.02 },
		preview = { x = -6736.50, y = 2233.00, z = 18.61, h = 5.02 },
		deliver = { x = -6730.00, y = 2241.00, z = 18.61, h = 5.02 },
		prompt = "Speak with Tessa (Motorcycles & Track)",
		greeting = "Welcome to Gellhorn Raceway Motorsports! Every superbike, chopper and dirt machine here is tuned right on the pit lane.",
		tabs = {
			{ id = "bikes", label = "MOTORCYCLES" },
			{ id = "storage", label = "MY GARAGES" },
		},
	},
	{
		id = "vice_premier_realty",
		name = "VICE CITY PREMIER REALTY",
		short = "Vice City Premier Realty",
		kind = "realty",
		tier = "luxury",
		icon = "realty_lux",
		color = 0x38D69A,
		npc_model = "0x1822623CB24EA25D", -- vise-validate: model-hash (s_f_x_aa_shopkeeperjewelryhigh_00)
		npc_name = "Victoria Sterling",
		npc_scenario = 0x671519D0, -- stand_tablet
		voice_pack = "luxury_realty",
		-- Safe Bayside Waterfront Promenade (verified 10/10!)
		seller = { x = -156.0, y = 412.0, z = 2.10, h = 5.55 },
		preview = { x = -156.0, y = 412.0, z = 2.10, h = 5.55 },
		deliver = { x = -156.0, y = 412.0, z = 2.10, h = 5.55 },
		prompt = "Speak with Victoria (Luxury Real Estate)",
		greeting = "Welcome to Vice City Premier Realty. Let's explore Star Island estates, beachfront condos, superyacht piers and private hangars.",
		tabs = {
			{ id = "mansions", label = "MANSIONS & ESTATES" },
			{ id = "homes", label = "LUXURY CONDOS" },
			{ id = "garages", label = "PIERS & HANGARS" },
		},
	},
	{
		id = "south_leonida_realty",
		name = "SOUTH LEONIDA REAL ESTATE",
		short = "South Leonida Realty",
		kind = "realty",
		tier = "starter",
		icon = "realty",
		color = 0x38D69A,
		npc_model = "0x2C03011A2E8361CA", -- vise-validate: model-hash (s_f_x_aa_shopkeepercarsales_00)
		npc_name = "Carlotta",
		npc_scenario = 0x2380A8BF, -- stand_shopkeeper
		voice_pack = "local_realty",
		-- Safe Hamlet residential courtyard (clear of wooden mailbox post and parked cars!)
		seller = { x = -2665.00, y = -3199.80, z = 5.66, h = 3.14 },
		preview = { x = -2665.00, y = -3199.80, z = 5.66, h = 3.14 },
		deliver = { x = -2665.00, y = -3199.80, z = 5.66, h = 3.14 },
		prompt = "Speak with Carlotta (Homes & Garages)",
		greeting = "Welcome to South Leonida Real Estate! We handle honest starter apartments, cottages, cabins and lock-up garages across the county.",
		tabs = {
			{ id = "homes", label = "STARTER HOMES" },
			{ id = "garages", label = "GARAGES & STRIPS" },
		},
	},
} :: { ShowroomSpec }

-- Fast lookups
local BY_ID: { [string]: VehicleSpec } = {}
for _, v in ipairs(Catalog.BOATS) do BY_ID[v.id] = v end
for _, v in ipairs(Catalog.AIRCRAFT) do BY_ID[v.id] = v end
for _, v in ipairs(Catalog.CARS) do BY_ID[v.id] = v end

local PROP_BY_ID: { [string]: PropertySpec } = {}
for _, p in ipairs(Catalog.PROPERTIES) do PROP_BY_ID[p.id] = p end

function Catalog.vehicle_by_id(id: string): VehicleSpec?
	return BY_ID[id]
end

function Catalog.property_by_id(id: string): PropertySpec?
	return PROP_BY_ID[id]
end

function Catalog.showroom_by_id(id: string): ShowroomSpec?
	for _, s in ipairs(Catalog.SHOWROOMS) do
		if s.id == id then return s end
	end
	return nil
end

function Catalog.vehicles_for_showroom(sr: ShowroomSpec, cat: string): { VehicleSpec }
	local src = if sr.kind == "boats" then Catalog.BOATS
		elseif sr.kind == "aircraft" then Catalog.AIRCRAFT
		else Catalog.CARS
	local out: { VehicleSpec } = {}
	for _, v in ipairs(src) do
		if v.tier == sr.tier and v.cat == cat then
			table.insert(out, v)
		end
	end
	return out
end

function Catalog.vehicles_by_kind(kind: string): { VehicleSpec }
	if kind == "boats" or kind == "boat" then return Catalog.BOATS end
	if kind == "aircraft" or kind == "plane" or kind == "heli" then return Catalog.AIRCRAFT end
	return Catalog.CARS
end

function Catalog.properties_for_showroom(sr: ShowroomSpec, cat: string): { PropertySpec }
	local out: { PropertySpec } = {}
	for _, p in ipairs(Catalog.PROPERTIES) do
		if p.tier == sr.tier and p.cat == cat then
			table.insert(out, p)
		end
	end
	return out
end

function Catalog.properties_for(cat: string): { PropertySpec }
	local out: { PropertySpec } = {}
	for _, p in ipairs(Catalog.PROPERTIES) do
		if p.cat == cat then table.insert(out, p) end
	end
	return out
end

function Catalog.tile_uv(tile: number): { number }
	local col = tile % 6
	local row = math.floor(tile / 6)
	return {
		(col * 341 + 1) / 2048,
		(row * 256 + 1) / 1024,
		((col + 1) * 341 - 1) / 2048,
		((row + 1) * 256 - 1) / 1024,
	}
end

function Catalog.fmt_money(n: number): string
	local v = math.floor(n + 0.5)
	if v == 0 then return "$0" end
	local s = tostring(math.abs(v))
	local out = ""
	local len = #s
	for i = 1, len do
		out ..= string.sub(s, i, i)
		local rem = len - i
		if rem > 0 and rem % 3 == 0 then
			out ..= ","
		end
	end
	return (if v < 0 then "-$" else "$") .. out
end

function Catalog.fmt_price(n: number): string
	local v = math.floor(n + 0.5)
	if v <= 0 then return "FREE" end
	return Catalog.fmt_money(v)
end

return Catalog
