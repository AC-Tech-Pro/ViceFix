--!strict
-- Leonida Surfing & Skateboarding Boards, Shops & Prop Detection Catalog (`lib/leonida_boards_catalog.luau`)
--
-- Pure data catalog decoupled for SixM client/server portability:
--   * Verified GTA VI 1.0.2.1 surfboard props (`prop_am_surfboard_01a/02a/03a`) and shop wall props.
--   * Verified GTA VI 1.0.2.1 skateboard display props (`mint_skateboards_dsp_01a..04a`).
--   * Dedicated Ocean Beach Surf Shop & Downtown Skate Shop PLUS dynamic detection at EVERY shop
--     rendering a surfboard or skateboard anywhere across Leonida!

local M = {}

export type BoardDef = {
	id: string,
	kind: "surf" | "skate",
	name: string,
	brand: string,
	price: number,
	sell_price: number,
	model: string,
	speed: number,    -- 1..10
	stability: number,-- 1..10 (balance forgiveness)
	agility: number,  -- 1..10 (carve / flip responsiveness)
	desc: string,
}

M.SURF_SHOP_DETECT_PROPS = {
	"0xC1114394A87FB245", -- vise-validate: model-hash (prop_am_surfboard_01a)
	"0xBEA8B8B59AE5AAF2", -- vise-validate: model-hash (prop_am_surfboard_02a)
	"0xB69CB4F526C28337", -- vise-validate: model-hash (prop_am_surfboard_03a)
	"0x44BD18C36E38DEC3", -- vise-validate: model-hash (mint_surfboard_wall_01a)
	"0x62AAB2877CD852CB", -- vise-validate: model-hash (mint_surfboard_wall_01b)
	"0xDF00697CADB67E82", -- vise-validate: model-hash (mint_surfboard_ceiling_01a)
	"0x0D46764BE81FAD4D", -- vise-validate: model-hash (mint_surfboard_ceiling_01b)
	"0x9C2BEE0991181FD2", -- vise-validate: model-hash (prop_am_sign_surfboard_01a)
}

M.SKATE_SHOP_DETECT_PROPS = {
	"0x6EFFD188BE34A35C", -- vise-validate: model-hash (mint_skateboards_dsp_01a)
	"0x1942E55E0607FCE9", -- vise-validate: model-hash (mint_skateboards_dsp_02a)
	"0x4B6AC46555953C55", -- vise-validate: model-hash (mint_skateboards_dsp_03a)
	"0x3F80F309503BCA94", -- vise-validate: model-hash (mint_skateboards_dsp_04a)
	"0xC0DA43028B231511", -- vise-validate: model-hash (nm05_clt1b_branding_skateboards)
}

M.BOARDS = {
	-- SURFBOARDS (Real GTA VI 1.0.2.1 `am_beach.rpf` surfboard models!)
	{
		id = "surf_foam_long", kind = "surf", name = "Vice Keys 9'0 Foam Longboard", brand = "SunCoast",
		price = 650, sell_price = 380,
		model = "0xC1114394A87FB245", -- vise-validate: model-hash (prop_am_surfboard_01a)
		speed = 5, stability = 10, agility = 5,
		desc = "High-buoyancy beginner longboard. Forgiving pop-ups and effortless glide on mellow beach swells.",
	},
	{
		id = "surf_fish_twin", kind = "surf", name = "Ocean Beach 6'2 Twin-Fin Fish", brand = "Coral Reef Co.",
		price = 1450, sell_price = 870,
		model = "0xBEA8B8B59AE5AAF2", -- vise-validate: model-hash (prop_am_surfboard_02a)
		speed = 7, stability = 7, agility = 8,
		desc = "Snappy swallow-tail twin-fin built for fast down-the-line pumping and flowing rail cutbacks.",
	},
	{
		id = "surf_pro_short", kind = "surf", name = "Leonida Pro 5'10 Carbon Thruster", brand = "Apex Surfworks",
		price = 3200, sell_price = 1950,
		model = "0xB69CB4F526C28337", -- vise-validate: model-hash (prop_am_surfboard_03a)
		speed = 10, stability = 5, agility = 10,
		desc = "Competition carbon-stringer shortboard. Demands real balance, rewarding skilled surfers with vertical lip snaps and big airs.",
	},
	-- SKATEBOARDS (Real GTA VI 1.0.2.1 `am_shop_fixings.rpf` skate models!)
	{
		id = "skate_cruiser", kind = "skate", name = "Vice Boardwalk Cruiser 8.5\"", brand = "Palm Rollers",
		price = 280, sell_price = 160,
		model = "0x6EFFD188BE34A35C", -- vise-validate: model-hash (mint_skateboards_dsp_01a)
		speed = 7, stability = 9, agility = 6,
		desc = "Soft 78A urethane cruiser wheels for smooth boardwalk carving and steady manuals.",
	},
	{
		id = "skate_street_maple", kind = "skate", name = "7-Ply Street Deck 8.0\"", brand = "Midtown Concrete",
		price = 540, sell_price = 310,
		model = "0x1942E55E0607FCE9", -- vise-validate: model-hash (mint_skateboards_dsp_02a)
		speed = 8, stability = 7, agility = 8,
		desc = "Balanced twin-kick Canadian maple street setup tuned for crisp ollies, kickflips, and ledge grinds.",
	},
	{
		id = "skate_pro_carbon", kind = "skate", name = "Leonida Pro Hollow-Ti 7.75\"", brand = "Vice Skate Lab",
		price = 1250, sell_price = 740,
		model = "0x4B6AC46555953C55", -- vise-validate: model-hash (mint_skateboards_dsp_03a)
		speed = 10, stability = 6, agility = 10,
		desc = "Featherweight titanium-truck competition deck with explosive pop and blazing flip rotation.",
	},
} :: { BoardDef }

M.BY_ID = {} :: { [string]: BoardDef }
for _, b in ipairs(M.BOARDS) do M.BY_ID[b.id] = b end

export type BoardShopDef = {
	id: string,
	kind: "surf" | "skate" | "both",
	name: string,
	keeper: string,
	model: string,
	x: number, y: number, z: number, h: number,
}

M.SHOPS = {
	{
		id = "shop_vice_surf", kind = "surf",
		name = "Ocean Beach Surf & Wax", keeper = "Kai Delgado",
		model = "0x522BD429401B50A5", -- vise-validate: model-hash
		x = 1994.50, y = 448.20, z = 4.20, h = 1.95,
	},
	{
		id = "shop_keys_surf", kind = "surf",
		name = "Key Lento Wave Shack", keeper = "Mila Torres",
		model = "0x0D4889A68A1D79FB", -- vise-validate: model-hash
		x = -2380.20, y = -5535.40, z = 4.80, h = 0.60,
	},
	{
		id = "shop_downtown_skate", kind = "skate",
		name = "Midtown Concrete Skate Shop", keeper = "Zeke Cruz",
		model = "0x89CE90F5A669ABBC", -- vise-validate: model-hash
		x = -912.40, y = 128.50, z = 11.00, h = 3.10,
	},
	{
		id = "shop_beach_skate", kind = "both",
		name = "Vice Boardwalk Surf & Skate", keeper = "Skye Navarro",
		model = "0xE20B19E5DA026C07", -- vise-validate: model-hash
		x = 1915.20, y = 1560.40, z = 12.60, h = 4.50,
	},
} :: { BoardShopDef }

-- Verified home board-rack anchor points (Jason's Place + Vice City / Keys safehouses)
M.HOME_DEPOSITS = {
	{ id = "home_jasons_place",  name = "Jason's Place Board Rack",   x = -2332.80, y = -5531.60, z = 4.90 },
	{ id = "home_ocean_beach",   name = "Ocean Beach Condo Rack",     x = 1852.40,  y = 1485.00,  z = 12.60 },
	{ id = "home_star_island",   name = "Star Island Estate Deposit", x = 842.10,   y = 665.50,   z = 4.80 },
	{ id = "home_vice_casino",   name = "Vice City Suite Deposit",    x = -195.00,  y = 3155.00,  z = 4.20 },
	{ id = "home_gellhorn",      name = "Port Gellhorn House Rack",   x = -5280.40, y = 3452.00,  z = 65.50 },
}

function M.proficiency_rank(xp: number): (number, string)
	if xp >= 85 then return 5, "Leonida Legend"
	elseif xp >= 60 then return 4, "Pro Rider"
	elseif xp >= 38 then return 3, "Local Ripper"
	elseif xp >= 16 then return 2, "Cruiser"
	else return 1, "Rookie" end
end

return M
