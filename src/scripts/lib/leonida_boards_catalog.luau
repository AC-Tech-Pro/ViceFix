--!strict
-- Leonida Surfing & Skateboarding Boards, Shops & Prop Detection Catalog (`lib/leonida_boards_catalog.luau`)
--
-- Pure data catalog decoupled for SixM client/server portability:
--   * Verified GTA VI 1.0.2.1 surfboard props (`prop_am_surfboard_01a/02a/03a`) and shop wall props.
--   * Custom compiled ViceFix single-deck wheeled skateboards (`vf_board_skate_cruiser`,
--     `vf_board_skate_street`, `vf_board_skate_pro` via `tools/board_assets/build_skateboard.py`)
--     with automatic fallback to `prop_am_boogie_board_01a` if `board_stream` is not staged yet,
--     while keeping `mint_skateboards_dsp_01a..04a` strictly for dynamic shop detection!
--   * Dedicated Ocean Beach Surf Shop & Downtown Skate Shop PLUS dynamic detection at EVERY shop
--     rendering a surfboard or skateboard anywhere across Leonida!
--   * Home Board Deposits aligned 1:1 with ALL 18 verified `leonida_safehouses.luau` residences
--     plus Jason's starter place (checking residence ownership cleanly!).

local M = {}

export type BoardDef = {
	id: string,
	kind: "surf" | "skate",
	name: string,
	brand: string,
	price: number,
	sell_price: number,
	model: string,
	fallback_model: string?,
	tint_index: number,
	speed: number,     -- 1..10
	stability: number, -- 1..10 (balance forgiveness)
	agility: number,   -- 1..10 (carve / flip responsiveness)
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
	"0xD876E4DA700CA52D", -- vise-validate: model-hash (prop_am_boogie_board_01a)
}

-- Retail skateboard display racks kept strictly for dynamic skate-shop detection!
M.SKATE_SHOP_DETECT_PROPS = {
	"0x6EFFD188BE34A35C", -- vise-validate: model-hash (mint_skateboards_dsp_01a)
	"0x1942E55E0607FCE9", -- vise-validate: model-hash (mint_skateboards_dsp_02a)
	"0x4B6AC46555953C55", -- vise-validate: model-hash (mint_skateboards_dsp_03a)
	"0x3F80F309503BCA94", -- vise-validate: model-hash (mint_skateboards_dsp_04a)
	"0xC0DA43028B231511", -- vise-validate: model-hash (nm05_clt1b_branding_skateboards)
}

-- Custom ViceFix wheeled single-deck skateboards compiled by `tools/board_assets/build_skateboard.py`
-- (`build/board_stream/stream/addon/vf_board_skate_*.zdr` + `vf_boards_types.ztyp` + BC7 textures),
-- with automatic fallback to `prop_am_boogie_board_01a` (`0xD876E4DA700CA52D`) if stream isn't staged!
M.BOARDS = {
	-- SURFBOARDS (Real GTA VI 1.0.2.1 `am_beach.rpf` surfboard models!)
	{
		id = "surf_foam_long", kind = "surf", name = "Vice Keys 9'0 Foam Longboard", brand = "SunCoast",
		price = 650, sell_price = 380, tint_index = 0,
		model = "0xC1114394A87FB245", -- vise-validate: model-hash (prop_am_surfboard_01a)
		speed = 5, stability = 10, agility = 5,
		desc = "High-buoyancy beginner longboard. Forgiving pop-ups and effortless glide on mellow beach swells.",
	},
	{
		id = "surf_fish_twin", kind = "surf", name = "Ocean Beach 6'2 Twin-Fin Fish", brand = "Coral Reef Co.",
		price = 1450, sell_price = 870, tint_index = 1,
		model = "0xBEA8B8B59AE5AAF2", -- vise-validate: model-hash (prop_am_surfboard_02a)
		speed = 7, stability = 7, agility = 8,
		desc = "Snappy swallow-tail twin-fin built for fast down-the-line pumping and flowing rail cutbacks.",
	},
	{
		id = "surf_pro_short", kind = "surf", name = "Leonida Pro 5'10 Carbon Thruster", brand = "Apex Surfworks",
		price = 3200, sell_price = 1950, tint_index = 2,
		model = "0xB69CB4F526C28337", -- vise-validate: model-hash (prop_am_surfboard_03a)
		speed = 10, stability = 5, agility = 10,
		desc = "Competition carbon-stringer shortboard. Demands real balance, rewarding skilled surfers with vertical lip snaps and big airs.",
	},
	-- SKATEBOARDS (Custom centered single-deck wheeled `.zdr` models with concave maple deck, 2 metal trucks & 4 urethane wheels!)
	{
		id = "skate_cruiser", kind = "skate", name = "Vice Boardwalk Cruiser 8.5\"", brand = "Palm Rollers",
		price = 280, sell_price = 160, tint_index = 0,
		model = "0x0E1B825320D38032", -- vise-validate: model-hash (vf_board_skate_cruiser)
		fallback_model = "0xD876E4DA700CA52D", -- vise-validate: model-hash (prop_am_boogie_board_01a)
		speed = 7, stability = 9, agility = 6,
		desc = "Wide retro fishtail cruiser with soft 78A teal urethane wheels for smooth boardwalk carving and steady manuals.",
	},
	{
		id = "skate_street_maple", kind = "skate", name = "7-Ply Street Deck 8.0\"", brand = "Midtown Concrete",
		price = 540, sell_price = 310, tint_index = 0,
		model = "0x33473B870EFE8F10", -- vise-validate: model-hash (vf_board_skate_street)
		fallback_model = "0xD876E4DA700CA52D", -- vise-validate: model-hash (prop_am_boogie_board_01a)
		speed = 8, stability = 7, agility = 8,
		desc = "Balanced twin-kick Canadian maple street setup with raw silver trucks tuned for crisp ollies, kickflips, and 50-50 rail grinds.",
	},
	{
		id = "skate_pro_carbon", kind = "skate", name = "Leonida Pro Hollow-Ti 7.75\"", brand = "Vice Skate Lab",
		price = 1250, sell_price = 740, tint_index = 0,
		model = "0xA4AD01FAFF020A27", -- vise-validate: model-hash (vf_board_skate_pro)
		fallback_model = "0xD876E4DA700CA52D", -- vise-validate: model-hash (prop_am_boogie_board_01a)
		speed = 10, stability = 6, agility = 10,
		desc = "Featherweight carbon-gold deck with anodized titanium trucks, explosive pop, and blazing flip rotation.",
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
		model = "0x5206B59D2760907A", -- vise-validate: model-hash (s_m_x_aa_marinastaff_00)
		x = 1994.50, y = 448.20, z = 4.20, h = 1.95,
	},
	{
		id = "shop_keys_surf", kind = "surf",
		name = "Key Lento Wave Shack", keeper = "Mila Torres",
		model = "0x227C0E58D6CA2AF2", -- vise-validate: model-hash (s_f_x_aa_marinastaff_00)
		x = -2380.20, y = -5535.40, z = 4.80, h = 0.60,
	},
	{
		id = "shop_downtown_skate", kind = "skate",
		name = "Midtown Concrete Skate Shop", keeper = "Zeke Cruz",
		model = "0xF1B508C8730603AF", -- vise-validate: model-hash (a_m_y_aa_skatewear_casual_mixed_mid_00)
		x = -912.40, y = 128.50, z = 11.00, h = 3.10,
	},
	{
		id = "shop_beach_skate", kind = "both",
		name = "Vice Boardwalk Surf & Skate", keeper = "Skye Navarro",
		model = "0x0FFFDD3E009C810B", -- vise-validate: model-hash (a_f_y_aa_skatewear_casual_mixed_mid_00)
		x = 1915.20, y = 1560.40, z = 12.60, h = 4.50,
	},
} :: { BoardShopDef }

-- Verified display props placed beside each outdoor Surf & Skate shack!
M.SHOP_DISPLAY_SURF = {
	{ model = "0xC1114394A87FB245", fwd = -1.2, right =  2.3, dh = 0.25 }, -- vise-validate: model-hash (prop_am_surfboard_01a)
	{ model = "0xBEA8B8B59AE5AAF2", fwd = -1.6, right =  2.9, dh = 0.45 }, -- vise-validate: model-hash (prop_am_surfboard_02a)
	{ model = "0xB69CB4F526C28337", fwd = -1.0, right = -2.3, dh = -0.30 }, -- vise-validate: model-hash (prop_am_surfboard_03a)
	{ model = "0x9C2BEE0991181FD2", fwd =  1.6, right =  2.5, dh = 3.14 }, -- vise-validate: model-hash (prop_am_sign_surfboard_01a)
}
M.SHOP_DISPLAY_SKATE = {
	{ model = "0x6EFFD188BE34A35C", fwd = -1.2, right =  2.4, dh = 3.14 }, -- vise-validate: model-hash (mint_skateboards_dsp_01a)
	{ model = "0x1942E55E0607FCE9", fwd = -1.2, right = -2.4, dh = 3.14 }, -- vise-validate: model-hash (mint_skateboards_dsp_02a)
}

export type HomeDepositDef = {
	id: string,
	home_id: string?, -- nil = always owned starter home; otherwise must be owned in Homestead/safehouses!
	name: string,
	x: number, y: number, z: number,
}

-- Aligned 1:1 with ALL 18 verified `leonida_safehouses.luau` residences + Jason's Key Lento starter home!
M.HOME_DEPOSITS = {
	{ id = "home_jasons_place",  home_id = nil,        name = "Jason's Place Board Rack",       x = -2344.71, y = -5544.48, z = 2.30 },
	{ id = "home_10th_ave",      home_id = "4c4e5260", name = "10th Ave Apt Board Rack",        x = -998.40,  y = 1075.30,  z = 6.10 },
	{ id = "home_9th_ave",       home_id = "fdbe4eb2", name = "9th Ave House Board Rack",       x = -780.40,  y = 1476.90,  z = 4.00 },
	{ id = "home_capri",         home_id = "7dbeff7e", name = "Capri Mansion Board Deposit",    x = -6661.00, y = -263.70,  z = 5.70 },
	{ id = "home_star_island",   home_id = "d320f240", name = "Star Island Mansion Deposit",    x = 592.20,   y = 393.20,   z = 7.80 },
	{ id = "home_leaf_links",    home_id = "b577b050", name = "Leaf Links Mansion Deposit",     x = 537.40,   y = 2288.20,  z = 4.30 },
	{ id = "home_belville",      home_id = "73d16432", name = "Belville House Board Rack",      x = -1444.00, y = 2986.40,  z = 15.20 },
	{ id = "home_lake_bonner",   home_id = "a3291a6f", name = "Lake Bonner House Board Rack",   x = -15.90,   y = 3507.90,  z = 3.70 },
	{ id = "home_salton",        home_id = "0ce641d5", name = "Salton House Board Rack",        x = -1356.46, y = -726.73,  z = 4.48 },
	{ id = "home_hamlet",        home_id = "d12694f8", name = "Hamlet Cottage Board Rack",      x = -2668.80, y = -3226.70, z = 6.70 },
	{ id = "home_tallaloko",     home_id = "7260b9a4", name = "Lake Tallaloko Cabin Rack",      x = -1958.50, y = 7047.40,  z = 44.80 },
	{ id = "home_watson_lake",   home_id = "3bd46e8b", name = "Watson Lake House Board Rack",   x = -4578.90, y = -2939.80, z = 6.30 },
	{ id = "home_kelly_county",  home_id = "bf423ee1", name = "Kelly County House Board Rack",  x = -2585.30, y = 4244.00,  z = 23.20 },
	{ id = "home_southside",     home_id = "28f9b969", name = "Southside House Board Rack",     x = -1874.50, y = -2074.70, z = 5.80 },
	{ id = "home_vespucci",      home_id = "7778f46e", name = "Vespucci Mansion Board Deposit", x = 481.90,   y = 1210.60,  z = 2.90 },
	{ id = "home_peacock_bay",   home_id = "5cdf19a0", name = "Peacock Bay Houseboat Rack",     x = -783.80,  y = -1978.50, z = 2.30 },
	{ id = "home_waning_sands",  home_id = "41b30a9c", name = "Waning Sands Trailer Rack",      x = -920.90,  y = 4021.00,  z = 29.90 },
	{ id = "home_ocean_beach",   home_id = "255caea2", name = "Ocean Beach Condo Board Rack",   x = 1480.10,  y = 1172.70,  z = 16.10 },
	{ id = "home_key_lento",     home_id = "ffb7abc1", name = "Key Lento Stilt House Rack",     x = -2351.63, y = -5522.83, z = 8.42 },
} :: { HomeDepositDef }

function M.proficiency_rank(xp: number): (number, string)
	if xp >= 85 then return 5, "Leonida Legend"
	elseif xp >= 60 then return 4, "Pro Rider"
	elseif xp >= 38 then return 3, "Local Ripper"
	elseif xp >= 16 then return 2, "Cruiser"
	else return 1, "Rookie" end
end

return M
