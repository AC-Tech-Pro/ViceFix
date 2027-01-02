--!strict
-- Vice City Casino — Pure Shared Architectural Catalog & Game Definitions
-- (`scripts/lib/leonida_casino_catalog.luau`)
--
-- SixM Portability Contract:
--   * ZERO GTA VI native calls, ZERO storage I/O.
--   * Ports 1:1 to `vicefix_shared/casino_catalog.lua` on a SixM multiplayer server.
--   * Exact coordinate frame inside Rockstar's real Vice City Casino building (`nm_38_casino`):
--       Origin (0, 0, 0) = (-152.0, 3112.0, 1.94), heading = -0.34074 rad (-19.523 deg)
--       +X = East deeper into the enclosed multi-room Casino interior
--       +Y = North-East (left when walking through the West Porte-Cochere doors)
--       +Z = Up above the ground-floor slab (z = 1.94m world)
--   * EX-12 Compliance: Unintegrated Vault Chamber & synthetic Stockade loop removed;
--     Back-of-House cleanly encloses Room 6A (Security Ops) & Room 6B (Manager's Executive
--     Office + Reinforced Safe), alongside the Cashier Cage & 2 Bank of Liberty ATMs.

local CasinoCatalog = {}

-- The standalone beta uses only ViceFix add-ons. Keep the exact local
-- coordinate frame so dealers, heist patrols and game pieces stay aligned.
CasinoCatalog.PIER = false
CasinoCatalog.ANCHOR = {
	ox = -152.0,
	oy = 3112.0,
	oz = 1.94,
	-- Exact nm_38_casino building orientation basis (-19.523 deg)
	ex = 0.942506,  -- +X unit vector (East into building)
	ey = -0.334191,
	nx = 0.334191,  -- +Y unit vector (North-East along West facade)
	ny = 0.942506,
	BLDG_H = -0.34074, -- Exact GTA VI radian heading of the building & all arch meshes
	-- Blip at West Porte-Cochere main entrance doors (walk straight in — ZERO teleports!)
	BLIP_X = -153.2,
	BLIP_Y = 3108.2,
	BLIP_Z = 2.0,
	STREAM_RADIUS = 112.0,
	DESPAWN_RADIUS = 136.0,
}

if CasinoCatalog.PIER then
    local a = CasinoCatalog.ANCHOR
    a.ox, a.oy = 2176.0, 505.0
    a.BLIP_X, a.BLIP_Y = 2170.67, 502.65
end

-- Pure local-to-world transform matching `tools/casino_assets/gen_meshes.py` to 0.000mm!
function CasinoCatalog.local_to_world(lx: number, ly: number, dz: number, rel_h: number): (number, number, number, number)
	local a = CasinoCatalog.ANCHOR
	local wx = a.ox + lx * a.ex + ly * a.nx
	local wy = a.oy + lx * a.ey + ly * a.ny
	local wz = a.oz + dz
	local wh = (a.BLDG_H + rel_h) % (math.pi * 2.0)
	if wh < 0 then wh += math.pi * 2.0 end
	return wx, wy, wz, wh
end

-- Transform a point `(ox, oy, oz)` in a table/prop's own local frame into world coordinates
function CasinoCatalog.table_local_to_world(
	tx: number, ty: number, tz: number, th: number,
	ox: number, oy: number, oz: number
): (number, number, number)
	local c, s = math.cos(th), math.sin(th)
	-- GTA VI entity basis: local +X = (cos h, sin h), local +Y = (-sin h, cos h)
	local wx = tx + ox * c - oy * s
	local wy = ty + ox * s + oy * c
	return wx, wy, tz + oz
end

-- ============================================================================
-- Custom ViceFix 3D Casino Architecture, Tables, Moving Game Pieces & Collisions
-- (Compiled via `tools/casino_assets/build_all.py` into `vf_cas_vis_types.ztyp` & `vf_cas_col_types.ztyp`)
-- ============================================================================
CasinoCatalog.CUSTOM = {
	-- 11 Enclosed Multi-Room Architecture Visual Meshes (spawned at exact ANCHOR origin!)
	arch_vis = {
		"0xA4807373483CBA2F", -- vise-validate: model-hash (vf_cas_arch_floor_foyer)
		"0x62B0CD1503009E21", -- vise-validate: model-hash (vf_cas_arch_foyer_medallion)
		"0x12832E149ADAD034", -- vise-validate: model-hash (vf_cas_arch_floor_main)
		"0xBB3276938B0B5A6E", -- vise-validate: model-hash (vf_cas_arch_floor_vip)
		"0xCA1087D238808492", -- vise-validate: model-hash (vf_cas_arch_floor_vault)
		"0x247E372FF8B3226C", -- vise-validate: model-hash (vf_cas_arch_walls_main)
		"0x047B9F24AE5B43AB", -- vise-validate: model-hash (vf_cas_arch_walls_vip)
		"0x9CCFCC75C94AEA3C", -- vise-validate: model-hash (vf_cas_arch_walls_vault)
		"0xD43213B21B03D184", -- vise-validate: model-hash (vf_cas_arch_ceiling)
		"0x34C6BF1DF0D172BE", -- vise-validate: model-hash (vf_cas_arch_pendants)
		"0xD4F2EE4D496AFEA5", -- vise-validate: model-hash (vf_cas_arch_bar_back)
	},
	-- 33 Compact Centered Solid Box Collision Slabs `{ m, lx, ly, dz }` matching `manifest.json` 1:1!
	-- Covers ALL floors, exterior/interior walls, Foyer divider, BOH partitions, Cashier Cage + staff jamb,
	-- Main Bar + returns + back-bar, & VIP Mini-Bar + back credenza! (ZERO walk-through walls!)
	arch_col = {
		{ m = "0x5E813E7081B6BBCB", lx = if CasinoCatalog.PIER then 2.5 else 5.820, ly =  -0.250, dz = -0.175 }, -- vise-validate: model-hash (vf_cas_col_floor_foyer)
		{ m = "0xFD4E4B2D165A06F8", lx = 18.500, ly =  -0.450, dz = -0.175 }, -- vise-validate: model-hash (vf_cas_col_floor_main1)
		{ m = "0xCE25E4F331A97114", lx = 32.500, ly =  -0.450, dz = -0.175 }, -- vise-validate: model-hash (vf_cas_col_floor_main2)
		{ m = "0x34651F63F087D2DA", lx = 46.550, ly =  -0.450, dz = -0.175 }, -- vise-validate: model-hash (vf_cas_col_floor_vip)
		{ m = "0x077ADFE4D9DEB7EA", lx = 14.425, ly = -15.550, dz = -0.175 }, -- vise-validate: model-hash (vf_cas_col_floor_boh1)
		{ m = "0x03FE28CE9C685203", lx = 15.050, ly =  11.050, dz =  3.400 }, -- vise-validate: model-hash (vf_cas_col_wall_n1)
		{ m = "0xA3BBBAC10ED635F2", lx = 40.750, ly =  11.050, dz =  3.400 }, -- vise-validate: model-hash (vf_cas_col_wall_n2)
		{ m = "0xC6272884EB78DEC8", lx = 14.425, ly = -19.550, dz =  2.300 }, -- vise-validate: model-hash (vf_cas_col_wall_s1)
		{ m = "0x1EEB8CEA08636286", lx = 53.525, ly =  -0.475, dz =  3.400 }, -- vise-validate: model-hash (vf_cas_col_wall_e)
		{ m = "0x3F4AFDFFD4A32793", lx =  0.550, ly =  -8.325, dz =  3.400 }, -- vise-validate: model-hash (vf_cas_col_wall_w_s)
		{ m = "0x693581EBCF44C860", lx =  1.400, ly =  -2.600, dz =  3.400 }, -- vise-validate: model-hash (vf_cas_col_wall_w_ret)
		{ m = "0xEC1D2E4A8DA66876", lx =  1.040, ly =   2.750, dz =  3.400 }, -- vise-validate: model-hash (vf_cas_col_wall_w_nw)
		{ m = "0xF37CFC2D3FA315A2", lx =  2.250, ly =   6.975, dz =  3.400 }, -- vise-validate: model-hash (vf_cas_col_wall_w_n)
		{ m = "0xE02BC4D4025B5338", lx =  2.250, ly = -15.500, dz =  3.400 }, -- vise-validate: model-hash (vf_cas_col_wall_w_boh)
		{ m = "0xDE097497D879178F", lx = 11.500, ly =  -9.475, dz =  3.400 }, -- vise-validate: model-hash (vf_cas_col_foyer_s)
		{ m = "0xCCC189F7C8CE0313", lx = 11.500, ly =   3.900, dz =  3.400 }, -- vise-validate: model-hash (vf_cas_col_foyer_m)
		{ m = "0x419CD21DE518D520", lx = 11.500, ly =   9.825, dz =  3.400 }, -- vise-validate: model-hash (vf_cas_col_foyer_n)
		{ m = "0xF75F8B7BB8F566D5", lx = 39.500, ly =   5.850, dz =  3.400 }, -- vise-validate: model-hash (vf_cas_col_vip_n)
		{ m = "0x3EEBF0B2062AB835", lx = 39.500, ly =  -8.800, dz =  3.400 }, -- vise-validate: model-hash (vf_cas_col_vip_s)
		{ m = "0x9B3DCADCE3D0F6CF", lx =  4.050, ly = -11.850, dz =  3.400 }, -- vise-validate: model-hash (vf_cas_col_boh_w)
		{ m = "0x847882FA7C7C8F33", lx = 14.000, ly = -11.850, dz =  3.400 }, -- vise-validate: model-hash (vf_cas_col_boh_m)
		{ m = "0x30012AAD203CF125", lx = 37.850, ly = -11.850, dz =  3.400 }, -- vise-validate: model-hash (vf_cas_col_boh_e)
		{ m = "0xF0AA7B7B2005CB06", lx = 15.000, ly = -17.250, dz =  2.300 }, -- vise-validate: model-hash (vf_cas_col_boh_p1_s)
		{ m = "0x093223989F72E922", lx = 15.000, ly = -12.325, dz =  2.300 }, -- vise-validate: model-hash (vf_cas_col_boh_p1_n)
		{ m = "0x361819D67219B135", lx = 26.500, ly = -15.700, dz =  2.300 }, -- vise-validate: model-hash (vf_cas_col_boh_east)
		{ m = "0x530D4E9E1DB76933", lx =  5.750, ly =   3.520, dz =  1.275 }, -- vise-validate: model-hash (vf_cas_col_cage)
		{ m = "0xC1AD526A4C66A2E3", lx = 11.150, ly =   3.520, dz =  1.275 }, -- vise-validate: model-hash (vf_cas_col_cage_jamb)
		{ m = "0xDEA3C754E1C0A1F7", lx = 19.000, ly =   6.600, dz =  0.570 }, -- vise-validate: model-hash (vf_cas_col_bar)
		{ m = "0x64CC07B5793539B9", lx = 14.325, ly =   8.100, dz =  0.540 }, -- vise-validate: model-hash (vf_cas_col_bar_ret_w)
		{ m = "0xBFBCC905412A48DF", lx = 23.675, ly =   8.100, dz =  0.540 }, -- vise-validate: model-hash (vf_cas_col_bar_ret_e)
		{ m = "0xBF3E648B81BE52E0", lx = 19.000, ly =  10.310, dz =  1.425 }, -- vise-validate: model-hash (vf_cas_col_bar_back)
		{ m = "0x80BB21CFE79DB0A3", lx = 44.500, ly =   8.250, dz =  0.570 }, -- vise-validate: model-hash (vf_cas_col_vip_bar)
		{ m = "0xFCBD471D3A39605C", lx = 44.500, ly =  10.450, dz =  0.560 }, -- vise-validate: model-hash (vf_cas_col_vip_bar_back)
	},
	-- All 13 Grand Main Hall, Foyer & VIP Pillar local coordinates (paired with `col_pillar`!)
	pillars = {
		{ lx = 16.5, ly = -9.6 }, { lx = 16.5, ly = 4.2 },
		{ lx = 24.0, ly = -9.6 }, { lx = 24.0, ly = 4.2 },
		{ lx = 31.5, ly = -9.6 }, { lx = 31.5, ly = 4.2 },
		{ lx = 38.5, ly = -9.6 }, { lx = 38.5, ly = 4.2 },
		{ lx =  6.2, ly = -7.2 },
		{ lx = 42.5, ly = -9.0 }, { lx = 42.5, ly = 7.5 },
		{ lx = 51.0, ly = -9.0 }, { lx = 51.0, ly = 7.5 },
	},
	-- Bespoke 3D Gaming Tables, Moving 3D Game Pieces & Exact Per-Table Collision Boxes
	tbl_poker         = "0xBDAFD7CE2D398C95", -- vise-validate: model-hash (vf_cas_tbl_poker)
	tbl_poker_vip     = "0x25E47FB9FB4E8075", -- vise-validate: model-hash (vf_cas_tbl_poker_vip)
	tbl_blackjack     = "0xD87ADEF06FD3A039", -- vise-validate: model-hash (vf_cas_tbl_blackjack)
	tbl_roulette      = "0x4E4759117F838B72", -- vise-validate: model-hash (vf_cas_tbl_roulette)
	tbl_roulette_us   = "0x0F69C3D39BB630F2", -- vise-validate: model-hash (vf_cas_tbl_roulette_us — split 0 & 00!)
	tbl_craps         = "0xE5671ABE82E64073", -- vise-validate: model-hash (vf_cas_tbl_craps)
	tbl_baccarat      = "0x7B5DC4CAC9373679", -- vise-validate: model-hash (vf_cas_tbl_baccarat)
	roulette_rotor    = "0x3A7718A10FFC96B4", -- vise-validate: model-hash (vf_cas_roulette_rotor)
	roulette_rotor_us = "0x3FBCB92748E50E63", -- vise-validate: model-hash (vf_cas_roulette_rotor_us — 38 pockets!)
	roulette_ball     = "0xFCB3F36EE0D55D07", -- vise-validate: model-hash (vf_cas_roulette_ball)
	craps_puck        = "0xCE0112BB939E937C", -- vise-validate: model-hash (vf_cas_craps_puck — ON/OFF!)
	die               = "0x2F3547AC12F79073", -- vise-validate: model-hash (vf_cas_die)
	slot_cab          = "0x390194F2458E38CB", -- vise-validate: model-hash (vf_cas_slot_cab — Vice Sunset 777)
	slot_cab_5reel    = "0x891300CC4D4CD621", -- vise-validate: model-hash (vf_cas_slot_cab_5reel — Leonida Gold 5-Reel!)
	slot_cab_vip      = "0x05CEE28B3C991049", -- vise-validate: model-hash (vf_cas_slot_cab_vip — Diamond Vault!)
	slot_reel         = "0x7ADF78ABB17BD665", -- vise-validate: model-hash (vf_cas_slot_reel)
	slot_lever        = "0x30F12D37E6EFDDDC", -- vise-validate: model-hash (vf_cas_slot_lever — animated 3D pull arm!)
	hover_marker      = "0x63C645C22E49445E", -- vise-validate: model-hash (vf_cas_hover_marker — Roulette/Craps felt ring!)
	aim_dot           = "0x0ADF58666F72D1E6", -- vise-validate: model-hash (vf_cas_aim_dot — Pool cue sightline bead!)
	aim_dot_tgt       = "0x8098C2332D4080BB", -- vise-validate: model-hash (vf_cas_aim_dot_tgt — Pool target path bead!)
	aim_ghost         = "0xC75C99E7DD6C164F", -- vise-validate: model-hash (vf_cas_aim_ghost — Pool ghost-ball ring!)
	power_pip         = "0x8683A9E0305CDE7C", -- vise-validate: model-hash (vf_cas_power_pip — Pool diegetic power pip!)
	col_pillar        = "0x1FA4EA5373852731", -- vise-validate: model-hash (vf_cas_col_pillar)
	col_tbl_poker     = "0xBE15E2A1EA02FA8F", -- vise-validate: model-hash (vf_cas_col_tbl_poker)
	col_tbl_poker_vip = "0xCED8EC208E6B5C54", -- vise-validate: model-hash (vf_cas_col_tbl_poker_vip — 3.10m x 1.76m!)
	col_tbl_game      = "0x5A630B658990D45E", -- vise-validate: model-hash (vf_cas_col_tbl_game)
	col_slot          = "0x9AE5D0521A1E2437", -- vise-validate: model-hash (vf_cas_col_slot)
	col_slot_5reel    = "0xED6AAD3023AE537F", -- vise-validate: model-hash (vf_cas_col_slot_5reel)
	-- 3D Chip Stacks & Dealer Puck
	chip_red          = "0x05798CD63338F640", -- vise-validate: model-hash (vf_cas_chip_red)
	chip_green        = "0x9CE73467F5366AE9", -- vise-validate: model-hash (vf_cas_chip_green)
	chip_black        = "0x2C244A3EEF57AC3F", -- vise-validate: model-hash (vf_cas_chip_black)
	chip_purple       = "0x9E3E1C554282E36B", -- vise-validate: model-hash (vf_cas_chip_purple)
	chip_gold         = "0xC80A385F7639A283", -- vise-validate: model-hash (vf_cas_chip_gold)
	chip_platinum     = "0xAA96C86E271479B9", -- vise-validate: model-hash (vf_cas_chip_platinum)
	chip_sovereign    = "0x15AE76D02BBA7D52", -- vise-validate: model-hash (vf_cas_chip_sovereign)
	dealer_btn        = "0x4B85CBB789D0C350", -- vise-validate: model-hash (vf_cas_dealer_btn)
	deco_torchiere    = "0x1E3A2A4FF2D79415", -- vise-validate: model-hash (vf_cas_deco_torchiere — Art Deco brass/opal uplight!)
}

-- All 53 Double-Sided Physical 3D Playing Cards ("back" + 52 faces matching C++ card_code!)
CasinoCatalog.CARDS = {
	["back"] = "0x1D86C132A4323549", -- vise-validate: model-hash (vf_cas_card_back)
	["2s"]  = "0xCF529448831716EF", -- vise-validate: model-hash (vf_cas_card_2s)
	["3s"]  = "0x5FA760D1B1D58AFA", -- vise-validate: model-hash (vf_cas_card_3s)
	["4s"]  = "0x0C4FBB581E8AC5E3", -- vise-validate: model-hash (vf_cas_card_4s)
	["5s"]  = "0x9A6E5A6892AB3BB4", -- vise-validate: model-hash (vf_cas_card_5s)
	["6s"]  = "0xACD0FA3AB7B2F1E7", -- vise-validate: model-hash (vf_cas_card_6s)
	["7s"]  = "0x0344088651E3B0CB", -- vise-validate: model-hash (vf_cas_card_7s)
	["8s"]  = "0x7F81E948D182FF7A", -- vise-validate: model-hash (vf_cas_card_8s)
	["9s"]  = "0xF4030D2B017C5791", -- vise-validate: model-hash (vf_cas_card_9s)
	["10s"] = "0x1247EBF72DDD27A5", -- vise-validate: model-hash (vf_cas_card_10s)
	["js"]  = "0x01F6589EBE0489CF", -- vise-validate: model-hash (vf_cas_card_js)
	["qs"]  = "0xD47EB716309D6517", -- vise-validate: model-hash (vf_cas_card_qs)
	["ks"]  = "0x61982A8118E8DA9B", -- vise-validate: model-hash (vf_cas_card_ks)
	["as"]  = "0xCA46BCED95CDF12A", -- vise-validate: model-hash (vf_cas_card_as)
	["2h"]  = "0x54453678B8D09983", -- vise-validate: model-hash (vf_cas_card_2h)
	["3h"]  = "0xAF49BDD30E65F194", -- vise-validate: model-hash (vf_cas_card_3h)
	["4h"]  = "0x808662D18FBDA69F", -- vise-validate: model-hash (vf_cas_card_4h)
	["5h"]  = "0x697A0C906B37B6A8", -- vise-validate: model-hash (vf_cas_card_5h)
	["6h"]  = "0xF284332646FB23A7", -- vise-validate: model-hash (vf_cas_card_6h)
	["7h"]  = "0x9EDDC628B6BA7298", -- vise-validate: model-hash (vf_cas_card_7h)
	["8h"]  = "0xCD26439F1251B3BA", -- vise-validate: model-hash (vf_cas_card_8h)
	["9h"]  = "0x51538EE241456079", -- vise-validate: model-hash (vf_cas_card_9h)
	["10h"] = "0x6F377118803ABA4D", -- vise-validate: model-hash (vf_cas_card_10h)
	["jh"]  = "0xB0AE001419620576", -- vise-validate: model-hash (vf_cas_card_jh)
	["qh"]  = "0x7927DB0710A25137", -- vise-validate: model-hash (vf_cas_card_qh)
	["kh"]  = "0x670EA6DDCFF1DB43", -- vise-validate: model-hash (vf_cas_card_kh)
	["ah"]  = "0x63F82F578699AF1E", -- vise-validate: model-hash (vf_cas_card_ah)
	["2d"]  = "0x6FF1E7DE7F975ACE", -- vise-validate: model-hash (vf_cas_card_2d)
	["3d"]  = "0xDD1667D016E89680", -- vise-validate: model-hash (vf_cas_card_3d)
	["4d"]  = "0xFDF98AA843BD3804", -- vise-validate: model-hash (vf_cas_card_4d)
	["5d"]  = "0x465D0B8A51E02F5E", -- vise-validate: model-hash (vf_cas_card_5d)
	["6d"]  = "0x0C9FDD5023CDAF01", -- vise-validate: model-hash (vf_cas_card_6d)
	["7d"]  = "0x654A1700500DD425", -- vise-validate: model-hash (vf_cas_card_7d)
	["8d"]  = "0x70436F3DC9F2800D", -- vise-validate: model-hash (vf_cas_card_8d)
	["9d"]  = "0xD97530F0505DB563", -- vise-validate: model-hash (vf_cas_card_9d)
	["10d"] = "0x5DBE5BBB91B99DEA", -- vise-validate: model-hash (vf_cas_card_10d)
	["jd"]  = "0x1BFDBC3B84E02912", -- vise-validate: model-hash (vf_cas_card_jd)
	["qd"]  = "0x2B01B0F458F77977", -- vise-validate: model-hash (vf_cas_card_qd)
	["kd"]  = "0xB13CB993ABDA10CF", -- vise-validate: model-hash (vf_cas_card_kd)
	["ad"]  = "0x5BF2D890B3269039", -- vise-validate: model-hash (vf_cas_card_ad)
	["2c"]  = "0x103E7055DC4EE80D", -- vise-validate: model-hash (vf_cas_card_2c)
	["3c"]  = "0x5401B9B21BDCD103", -- vise-validate: model-hash (vf_cas_card_3c)
	["4c"]  = "0x29AF649FEEE64083", -- vise-validate: model-hash (vf_cas_card_4c)
	["5c"]  = "0xB1C474BB27748487", -- vise-validate: model-hash (vf_cas_card_5c)
	["6c"]  = "0xEFAEA44BBB0A2CC8", -- vise-validate: model-hash (vf_cas_card_6c)
	["7c"]  = "0xB2E69B7001F444CD", -- vise-validate: model-hash (vf_cas_card_7c)
	["8c"]  = "0xB40B50225524F977", -- vise-validate: model-hash (vf_cas_card_8c)
	["9c"]  = "0xC348B620AC3FD5A8", -- vise-validate: model-hash (vf_cas_card_9c)
	["10c"] = "0x33368A472B46310E", -- vise-validate: model-hash (vf_cas_card_10c)
	["jc"]  = "0x83349D8406ED715D", -- vise-validate: model-hash (vf_cas_card_jc)
	["qc"]  = "0x671293FB5DFEA96C", -- vise-validate: model-hash (vf_cas_card_qc)
	["kc"]  = "0x7F93AA271FF756F8", -- vise-validate: model-hash (vf_cas_card_kc)
	["ac"]  = "0x2DB2CF5754732C4D", -- vise-validate: model-hash (vf_cas_card_ac)
} :: { [string]: string }

-- All 16 Real Stock GTA VI 1.0.2.1 3D Pool Balls (index 0 = Cue, 1..15 = Solids/8-Ball/Stripes)
CasinoCatalog.POOL_BALLS = {
	[0]  = "0xF09E41F14FEB602C", -- vise-validate: model-hash (prop_am_pool_ball_cue)
	[1]  = "0x05225D29F4E69C85", -- vise-validate: model-hash (prop_am_pool_ball_01a)
	[2]  = "0x7EDFD48BC986176D", -- vise-validate: model-hash (prop_am_pool_ball_02a)
	[3]  = "0xC0F2713ADABD8377", -- vise-validate: model-hash (prop_am_pool_ball_03a)
	[4]  = "0xC624F866EBE4A9FA", -- vise-validate: model-hash (prop_am_pool_ball_04a)
	[5]  = "0xB0409B65FC36806E", -- vise-validate: model-hash (prop_am_pool_ball_05a)
	[6]  = "0x4D7757E4175B3AA7", -- vise-validate: model-hash (prop_am_pool_ball_06a)
	[7]  = "0x9CA17951FFB24B03", -- vise-validate: model-hash (prop_am_pool_ball_07a)
	[8]  = "0x41EB04B1D104C203", -- vise-validate: model-hash (prop_am_pool_ball_08a)
	[9]  = "0x6DA41DEBD8A44491", -- vise-validate: model-hash (prop_am_pool_ball_09a)
	[10] = "0x4C3E07F9974FA23F", -- vise-validate: model-hash (prop_am_pool_ball_10a)
	[11] = "0x995AE8FBDE529694", -- vise-validate: model-hash (prop_am_pool_ball_11a)
	[12] = "0x77EA6A0C3201AA98", -- vise-validate: model-hash (prop_am_pool_ball_12a)
	[13] = "0xFA9A5BCB02E3DA86", -- vise-validate: model-hash (prop_am_pool_ball_13a)
	[14] = "0x2D7FF0AE0FC14FE5", -- vise-validate: model-hash (prop_am_pool_ball_14a)
	[15] = "0x29507D7F7D9CEEEE", -- vise-validate: model-hash (prop_am_pool_ball_15a)
} :: { [number]: string }

-- Binary-verified GTA VI 1.0.2.1 Stock Props, Peds & Vehicles
CasinoCatalog.MODELS = {
	props = {
		pool_table        = "0x301C91A7E61709BC", -- vise-validate: model-hash (prop_am_pool_table_03a)
		pool_cue          = "0xCFFB5AC427DF0E09", -- vise-validate: model-hash (prop_am_pool_cue_01a)
		pool_triangle     = "0x85EA0589C407190C", -- vise-validate: model-hash (prop_am_pool_triangle_01a)
		desk_exec         = "0xAAC43A02DBE9BFBB", -- vise-validate: model-hash (prop_am_desk_office_12a — Security Ops & Manager Office desks!)
		desk_blotter      = "0xAD8FF49EB92CE0DF", -- vise-validate: model-hash (prop_am_desk_blotter_01a)
		desk_clutter      = "0xBBBE0F8347BEA300", -- vise-validate: model-hash (prop_am_clutter_desk_01a)
		table_console     = "0xAA7035FFCBC8862B", -- vise-validate: model-hash (prop_am_table_console_02a)
		table_louisxv     = "0xC18BED993F9E91FC", -- vise-validate: model-hash (prop_am_table_console_louisxv_01a — gilded Foyer console!)
		lamp_candle       = "0x1C91E465089C42C3", -- vise-validate: model-hash (prop_am_lamp_candle_01a)
		chair_ornate      = "0x1C77296938EBA2B6", -- vise-validate: model-hash (prop_am_chair_ornate_01a)
		chair_ornate_b    = "0xA99782F37054729C", -- vise-validate: model-hash (prop_am_chair_ornate_01b)
		chair_leather     = "0x1249C5D20C0E7757", -- vise-validate: model-hash (prop_am_chair_leather_02a)
		chair_office      = "0xDB92490E41755F81", -- vise-validate: model-hash (prop_am_chair_office_01a)
		stool_gold        = "0x912DDD5B5C416A2D", -- vise-validate: model-hash (prop_am_chair_stool_10a)
		stool_bar         = "0xD751A2BCF06CAFCA", -- vise-validate: model-hash (prop_am_chair_stool_01a)
		sofa_vip_l        = "0xEA4DC5013CABA066", -- vise-validate: model-hash (prop_am_sofa_38a_l)
		rope_gold         = "0xE5FE713520B499B4", -- vise-validate: model-hash (prop_am_barrier_rope_01a)
		rope_velvet       = "0x326DDC52DAE1DEF2", -- vise-validate: model-hash (prop_am_barrier_rope_02a)
		menu_stand        = "0xB054222222DBFAC4", -- vise-validate: model-hash (prop_am_menu_stand_capriclub_01a)
		chandelier        = "0x3B2B52B8AB50E9AD", -- vise-validate: model-hash (prop_am_light_chandelier_01a)
		chandelier_b      = "0xBAB573AACDCD6367", -- vise-validate: model-hash (prop_am_light_chandelier_02a)
		chandelier_flush  = "0x5E2FDE6ACF19F464", -- vise-validate: model-hash (prop_am_light_chandelier_semiflush_01a)
		pendant_pool      = "0xE8525D149C8E7DD1", -- vise-validate: model-hash (prop_am_light_pendant_shade_03a)
		floor_lamp        = "0xF36FF3BC44C71648", -- vise-validate: model-hash (prop_am_light_floor_club_shade_02a)
		palm_lamp         = "0x91163A9F91F242B6", -- vise-validate: model-hash (prop_am_light_floor_palm_lamp_01a)
		sconce_orb        = "0x115F59397EF64BE0", -- vise-validate: model-hash (prop_am_light_sconce_orb_01a)
		sconce_halfmoon   = "0x051D2DDD2CB7AAB5", -- vise-validate: model-hash (prop_am_light_sconce_halfmoon_01a)
		neon_cocktail     = "0x6A5596901FF3D2A2", -- vise-validate: model-hash (prop_am_sign_neon_cocktail_01a)
		sculpture_a       = "0x73D36601F1E0066B", -- vise-validate: model-hash (prop_am_art_sculpture_01a)
		art_vase          = "0x8D31EAEBD91600D9", -- vise-validate: model-hash (prop_am_art_vase_01a)
		coffee_tbl_a      = "0xF46ACB8DB271CB9A", -- vise-validate: model-hash (prop_am_table_coffee_01a)
		coffee_tbl_b      = "0x024D6B14B96B0D5D", -- vise-validate: model-hash (prop_am_table_coffee_02a)
		champagne_cooler  = "0x284DF2EE84C33BB3", -- vise-validate: model-hash (prop_am_champagne_bleuterd_cooler_01a)
		whiskey_macbeth   = "0xC5E84297A0F683A4", -- vise-validate: model-hash (prop_am_whiskey_macbeth_bottle_01a)
		whiskey_richards  = "0xDBB6B07A4CD8A2AA", -- vise-validate: model-hash (prop_am_whiskey_richards_bottle_01a)
		server_rack_a     = "0x0E1CE2A605967815", -- vise-validate: model-hash (prop_am_server_01a)
		server_rack_b     = "0x8E00E7BD58804666", -- vise-validate: model-hash (prop_am_server_02a)
		server_rack_c     = "0xDBD931C574195CD2", -- vise-validate: model-hash (prop_am_server_05a)
		filing_cab_a      = "0x501705C758335EA7", -- vise-validate: model-hash (prop_am_cabinet_filing_01a)
		filing_cab_b      = "0x4FC96C490907213E", -- vise-validate: model-hash (prop_am_cabinet_filing_02a)
		filing_box_a      = "0xBAAF036788A33500", -- vise-validate: model-hash (prop_am_box_filing_01a)
		bar_spirits_a     = "0xEDB1C2C240F20CC3", -- vise-validate: model-hash (prop_am_bar_display_spirits_01a)
		bar_spirits_b     = "0x3C96436133391438", -- vise-validate: model-hash (prop_am_bar_display_spirits_02a)
		bar_ice           = "0x9A38DE8F1B3246F3", -- vise-validate: model-hash (prop_am_bar_ice_01a)
		glass_champagne   = "0x3B200E17D685E073", -- vise-validate: model-hash (prop_am_glass_champagne_01a)
		glass_cocktail    = "0x61DC4BDC2388CEBC", -- vise-validate: model-hash (prop_am_glass_cocktail_01a)
		bottle_champagne  = "0xA5A8E016D8240644", -- vise-validate: model-hash (prop_am_champagne_antoine_houbert_01a)
		bottle_gin        = "0x8B3100346CD14AA1", -- vise-validate: model-hash (prop_am_gin_windsor_bottle_01c)
		-- Native GTA VI Robbery, ATM, Safe, Alarm & CCTV Props
		atm_int_bank      = "0xEFB39D51127C980C", -- vise-validate: model-hash (prop_am_atm_int_bankofliberty_01a)
		safe_large        = "0x5C5DD3FBE570FFE9", -- vise-validate: model-hash (prop_am_rob_safe_reinforced_large_01a)
		alarm_silent      = "0x27BFB245D173436E", -- vise-validate: model-hash (prop_am_rob_alarm_silent_01a)
		alarm_sounder     = "0xEFA48E087555F2F0", -- vise-validate: model-hash (prop_am_alarm_sounder_01a)
		cctv_cam_a        = "0x0DBB54B0E7CB4895", -- vise-validate: model-hash (prop_am_cctv_camera_01a)
		cctv_cam_b        = "0xE3AE032C9DD1E87F", -- vise-validate: model-hash (prop_am_cctv_camera_02a)
		cctv_control      = "0x3825D7C90BFC1715", -- vise-validate: model-hash (prop_am_cctv_control_01b)
		cctv_monitor      = "0xA62AFEBC10F032C0", -- vise-validate: model-hash (prop_am_cctv_monitor_01a)
		cctv_mon_b        = "0x23EC24248F734B5C", -- vise-validate: model-hash (prop_am_cctv_monitor_02a)
		cctv_mon_c        = "0xC65877AB129B84FD", -- vise-validate: model-hash (prop_am_cctv_monitor_03a)
		fuse_box          = "0x67FE990479CBA4DA", -- vise-validate: model-hash (prop_am_fuse_box_01a)
		cash_counter      = "0x266FDB192C01251E", -- vise-validate: model-hash (prop_am_cash_counter_01a — real Rockstar bill counter!)
		cash_bundle       = "0x30310B5AE0CB1AA4", -- vise-validate: model-hash (prop_am_com_cash_bundle_01e)
		cash_stack_1      = "0xEFFFD54F1D2716A5", -- vise-validate: model-hash (prop_am_com_cash_pile_pocket_01a)
		cash_stack_2      = "0xA52EB6EE3D6D2989", -- vise-validate: model-hash (prop_am_com_cash_pile_pocket_02a)
		cash_stack_3      = "0x96CBFC2474941578", -- vise-validate: model-hash (prop_am_com_cash_strap_bagged_01a)
		cash_cassette     = "0x87F3B035A37F98A9", -- vise-validate: model-hash (prop_am_com_cash_cassette_01a)
		cash_strap        = "0x96CBFC2474941578", -- vise-validate: model-hash (prop_am_com_cash_strap_bagged_01a)
		cash_cart         = "0x8EEF7C3D86C744D8", -- vise-validate: model-hash (prop_am_trolley_cart_01a)
		bank_display      = "0x88E17947D430D802", -- vise-validate: model-hash (prop_am_display_bank_01a)
		-- Real GTA VI 1.0.2.1 Swinging Commercial/Industrial Security Staff Doors (`am_door_standard.ztyp`)
		door_sec_l        = "0xA70817A75FE5F89F", -- vise-validate: model-hash (prop_am_door_comind_10a_l — 1.01m x 2.20m)
		door_sec_r        = "0x2ADDCE83D669498E", -- vise-validate: model-hash (prop_am_door_comind_10a_r — 1.02m x 2.20m)
		door_cage_l       = "0xB64F58F2540610D5", -- vise-validate: model-hash (prop_am_door_comind_03a_nrrw_l — 0.84m x 2.20m)
		door_cage_r       = "0xBA246A898B74A795", -- vise-validate: model-hash (prop_am_door_comind_03a_nrrw_r — 0.85m x 2.20m)
	},
	peds = {
		teller_f          = "0x3E75EEB143493024", -- vise-validate: model-hash (s_f_x_aa_banktellerhigh_00)
		teller_m          = "0xD8FDA990E6DBF97A", -- vise-validate: model-hash (s_m_x_aa_banktellerhigh_00)
		bartender_f       = "0xAC97ADEDD3E53F90", -- vise-validate: model-hash (s_f_x_aa_barstaffformal_00)
		bartender_m       = "0xF1A4A15A3C5F920C", -- vise-validate: model-hash (s_m_x_aa_barstaffformal_00)
		dealer_f          = "0x5EF62E4B7D333744", -- vise-validate: model-hash (s_f_x_aa_hotelstafffrontdeskhigh_00)
		dealer_m          = "0xBE57B6A7B8E40B8C", -- vise-validate: model-hash (s_m_x_aa_hotelstafffrontdeskhigh_00)
		hostess_f         = "0x7EB8DC9C85E14433", -- vise-validate: model-hash (s_f_x_aa_restaurantstaffhostformal_00)
		pit_boss_m        = "0x7B6474B7364132A1", -- vise-validate: model-hash (s_m_x_aa_countryclubstaff_00)
		valet_m           = "0x47B9C46A2EA16FAD", -- vise-validate: model-hash (s_m_x_aa_hotelstaffvalet_00)
		concierge_m       = "0x2BB2B91B64B55801", -- vise-validate: model-hash (s_m_x_yh_yhotelstaffconcierge_00)
		bouncer_m         = "0xF63449A8E51DB6A3", -- vise-validate: model-hash (s_m_m_aa_bouncerhigh_00)
		security_m        = "0x416BE529F9324D33", -- vise-validate: model-hash (s_m_x_aa_privatesecurityhigh_00)
		security_f        = "0x1DB6838691F188B1", -- vise-validate: model-hash (s_f_x_aa_privatesecurityhighend_00)
		bank_guard_m      = "0x7A0560E1931C1ECE", -- vise-validate: model-hash (s_m_x_aa_securityguardbank_00)
		vip_sec_a         = "0x0CF7D6E42B585A9F", -- vise-validate: model-hash (g_m_m_penthouse_security_00)
		-- Billionaires, High-Rollers & Guests
		whale_old_m       = "0x5E71AA00C46D8770", -- vise-validate: model-hash (a_m_x_aa_wealthyoldmoney_mixed_mixed_high_00)
		whale_old_f       = "0x9E64B8BEF9416991", -- vise-validate: model-hash (a_f_x_aa_wealthyoldmoney_mixed_mixed_high_00)
		corp_exec_m       = "0x37E46824DE0001A9", -- vise-validate: model-hash (a_m_m_aa_corporate_formal_mixed_high_00)
		corp_exec_f       = "0x05FE32FB3876D61D", -- vise-validate: model-hash (a_f_m_aa_corporate_formal_mixed_high_00)
		bigshot_m         = "0x32EDCFD0174003E8", -- vise-validate: model-hash (a_m_m_aa_bigshot_beachpop_mixed_high_00)
		club_eleg_m       = "0xC0234446BB032630", -- vise-validate: model-hash (a_m_x_aa_daywearcountryclubelegant_mixed_mixed_high_00)
		club_eleg_f       = "0x99639DB7E96597F0", -- vise-validate: model-hash (a_f_x_aa_daywearcountryclubelegant_mixed_mixed_high_00)
		art_tycoon_f      = "0x2AE01AB3BD591774", -- vise-validate: model-hash (a_f_x_aa_artbuyer_mixed_mixed_high_00)
		sugardaddy_m      = "0x69BE63292F881387", -- vise-validate: model-hash (a_m_o_aa_sugardaddy_mixed_mixed_high_00)
		socialite_f       = "0x46F6AEB31BF1C3B7", -- vise-validate: model-hash (a_f_y_aa_sugarbaby_nightlife_mixed_mid_00)
		nightlife_m       = "0xF404154F7CFDECAE", -- vise-validate: model-hash (a_m_y_aa_nightlife_casual_mixed_mid_00)
		nightlife_f       = "0x42F8BE656D5B90EA", -- vise-validate: model-hash (a_f_y_aa_nightlife_sexy_mixed_mid_00)
	},
	vehicles = {
		emerus            = "0x9132B1FA6B156C7C", -- vise-validate: model-hash (emerus)
	},
}

-- ============================================================================
-- Named Leonida Billionaires, High-Rollers & Pool Sharks
-- ============================================================================
export type OpponentDef = {
	id: string,
	name: string,
	title: string,
	tier: string,
	ped_model: string,
	bankroll: number,
	aggression: number,
	bluff_rate: number,
	tightness: number,
	tell: string,
	quip_win: string,
	quip_lose: string,
	quip_bluff: string,
}

CasinoCatalog.OPPONENTS = {
	-- Sovereign Billionaires' Poker Table ($390M - $950M real bankrolls!)
	{
		id = "tariq", name = "Tariq Al-Mansoor", title = "Sovereign Wealth Heir", tier = "billionaire",
		ped_model = CasinoCatalog.MODELS.peds.whale_old_m, bankroll = 950000000,
		aggression = 0.82, bluff_rate = 0.34, tightness = 0.42,
		tell = "Taps his platinum watch twice before a massive river overbet.",
		quip_win = "Another hundred million for the yacht fund. Deal again.",
		quip_lose = "Bold play. You've earned my respect—and a fraction of my pocket change.",
		quip_bluff = "You don't buy skyscrapers in Vice City by folding to small talk.",
	},
	{
		id = "victor", name = "Victor Delgado", title = "Leonida Shipping Magnate", tier = "billionaire",
		ped_model = CasinoCatalog.MODELS.peds.corp_exec_m, bankroll = 840000000,
		aggression = 0.74, bluff_rate = 0.24, tightness = 0.68,
		tell = "Sets his whiskey glass dead still when holding pocket monsters.",
		quip_win = "The port runs on math, friend. So does this table.",
		quip_lose = "Enjoy the chips. I'll collect them with interest by midnight.",
		quip_bluff = "Call me if you think you can afford the lesson.",
	},
	{
		id = "helena", name = "Helena Kestrel", title = "Apex Tech Founder", tier = "billionaire",
		ped_model = CasinoCatalog.MODELS.peds.corp_exec_f, bankroll = 620000000,
		aggression = 0.88, bluff_rate = 0.38, tightness = 0.56,
		tell = "Smirks slightly before check-raising polarized draws.",
		quip_win = "Every tell you have is already in my model.",
		quip_lose = "Variance. Let's run it back for double.",
		quip_bluff = "All in. Let's see what your nerve is actually worth.",
	},
	{
		id = "marcus", name = "Marcus Sterling", title = "Star Island Real Estate Baron", tier = "billionaire",
		ped_model = CasinoCatalog.MODELS.peds.sugardaddy_m, bankroll = 480000000,
		aggression = 0.65, bluff_rate = 0.28, tightness = 0.38,
		tell = "Leans back laughing loudly when chasing a flush draw.",
		quip_win = "Now THAT'S how we close a deal on Ocean Beach!",
		quip_lose = "Ha! Take it, kid—I've got three towers printing cash down the block.",
		quip_bluff = "Money's only fun when you push the whole mountain in!",
	},
	{
		id = "isabella", name = "Isabella Voss", title = "Fine Art & Syndicate Financier", tier = "billionaire",
		ped_model = CasinoCatalog.MODELS.peds.art_tycoon_f, bankroll = 390000000,
		aggression = 0.78, bluff_rate = 0.31, tightness = 0.64,
		tell = "Never blinks when slow-playing a full house.",
		quip_win = "A masterpiece. Simply priceless.",
		quip_lose = "Cold-blooded. I like sitting across from someone dangerous.",
		quip_bluff = "Care to test your taste against mine?",
	},
	-- High-Roller & Executive Table Sharks
	{
		id = "dante", name = "Dante Moretti", title = "Vice Beach Club Owner", tier = "high_roller",
		ped_model = CasinoCatalog.MODELS.peds.bigshot_m, bankroll = 45000000,
		aggression = 0.76, bluff_rate = 0.30, tightness = 0.50,
		tell = "Adjusts his collar right before firing a triple-barrel bluff.",
		quip_win = "House lights shine bright on Moretti tonight.",
		quip_lose = "Alright, alright—nice hand.",
		quip_bluff = "Either call or get out of the velvet ropes.",
	},
	{
		id = "chloe", name = "Chloe Beauregard", title = "Leaf Links Heiress", tier = "high_roller",
		ped_model = CasinoCatalog.MODELS.peds.whale_old_f, bankroll = 32000000,
		aggression = 0.62, bluff_rate = 0.22, tightness = 0.66,
		tell = "Glances quickly at her stack whenever she flops two pair or better.",
		quip_win = "Champagne for the table, darling.",
		quip_lose = "Well played. You actually read the river.",
		quip_bluff = "Let's make this interesting, shall we?",
	},
	{
		id = "ray", name = "Ray 'Two-Tone' Vega", title = "Pro Tournament Grinder", tier = "executive",
		ped_model = CasinoCatalog.MODELS.peds.club_eleg_m, bankroll = 4500000,
		aggression = 0.70, bluff_rate = 0.27, tightness = 0.62,
		tell = "Riffles chips slowly when calculating real pot odds.",
		quip_win = "Standard value bet. Thanks for paying it off.",
		quip_lose = "Sick river. Nice pot.",
		quip_bluff = "Your range is capped. I'm raising.",
	},
	{
		id = "sofia", name = "Sofia Cruz", title = "Ocean Beach Crypto Trader", tier = "executive",
		ped_model = CasinoCatalog.MODELS.peds.club_eleg_f, bankroll = 3200000,
		aggression = 0.84, bluff_rate = 0.40, tightness = 0.40,
		tell = "Raises fast pre-flop with suited connectors.",
		quip_win = "To the moon, baby!",
		quip_lose = "Rugged on the river... brutal.",
		quip_bluff = "Diamond hands—I'm shipping it.",
	},
	{
		id = "bobby", name = "Bobby 'Keys' Malone", title = "Local Regular", tier = "public",
		ped_model = CasinoCatalog.MODELS.peds.nightlife_m, bankroll = 85000,
		aggression = 0.48, bluff_rate = 0.20, tightness = 0.45,
		tell = "Coughs softly whenever he misses his draw.",
		quip_win = "Drinks are on Bobby tonight!",
		quip_lose = "Aw man, I swore my jacks were good!",
		quip_bluff = "Come on, fold already!",
	},
	-- Pool Sharks (BOTH physically present in the Pool Parlor so models always match!)
	{
		id = "shark_rico", name = "Rico 'Eight-Ball' Navarro", title = "Vice City Hustler", tier = "pool",
		ped_model = CasinoCatalog.MODELS.peds.bigshot_m, bankroll = 1200000,
		aggression = 0.72, bluff_rate = 0.15, tightness = 0.70,
		tell = "Chalks the cue twice before a bank shot.",
		quip_win = "Corner pocket, clean as glass. Pay up.",
		quip_lose = "Damn, you've got ice in your stroke. Take the cash.",
		quip_bluff = "Double or nothing on the next rack?",
	},
	{
		id = "shark_elena", name = "Elena 'Silk' Kovacs", title = "International Billiards Pro", tier = "pool",
		ped_model = CasinoCatalog.MODELS.peds.art_tycoon_f, bankroll = 8500000,
		aggression = 0.85, bluff_rate = 0.10, tightness = 0.85,
		tell = "Studies the cushion angle for three seconds on precision safety shots.",
		quip_win = "Geometry never lies.",
		quip_lose = "Impressive table run. You earned every dollar.",
		quip_bluff = "Name your stake—I don't miss.",
	},
}

function CasinoCatalog.get_opponent(id: string): OpponentDef?
	for _, o in ipairs(CasinoCatalog.OPPONENTS) do
		if o.id == id then return o end
	end
	return nil
end

-- ============================================================================
-- Enclosed Gaming Floor Tables, 10 Slot Machines (3-Reel & 5-Reel!) & Pool Parlor
-- ============================================================================
export type TableDef = {
	id: string,
	label: string,
	game: string, -- "poker" | "blackjack" | "roulette" | "slots" | "craps" | "baccarat" | "pool"
	tier: string, -- "public" | "executive" | "vip" | "billionaire"
	zone: string, -- "main_hall" | "pool_parlor" | "vip_salon"
	lx: number,
	ly: number,
	rel_h: number,
	min_bet: number,
	max_bet: number,
	small_blind: number?,
	big_blind: number?,
	min_buyin: number?,
	max_buyin: number?,
	theme: string?,
	dealer_model: string?,
	opponents: { string }?,
}

CasinoCatalog.TABLES = {
	-- ========== ROOM 2: 10 BESPOKE 3D SLOT MACHINES (3 Distinct Skins; Leonida Gold = 5 Physical Reels!) ==========
	{ id = "slot_1",  label = "Vice Sunset 777 Slots ($10-$5K)",           game = "slots", tier = "public",    zone = "main_hall", lx = 13.75, ly = -7.5, rel_h = -1.5708, min_bet = 10,    max_bet = 5000,    theme = "sunset777" },
	{ id = "slot_2",  label = "Vice Sunset 777 Slots ($10-$5K)",           game = "slots", tier = "public",    zone = "main_hall", lx = 13.75, ly = -5.5, rel_h = -1.5708, min_bet = 10,    max_bet = 5000,    theme = "sunset777" },
	{ id = "slot_3",  label = "Leonida Gold 5-Reel ($50-$25K)",            game = "slots", tier = "public",    zone = "main_hall", lx = 13.75, ly = -3.5, rel_h = -1.5708, min_bet = 50,    max_bet = 25000,   theme = "leonida_gold" },
	{ id = "slot_4",  label = "Leonida Gold 5-Reel Progressive ($250-$100K)", game = "slots", tier = "executive", zone = "main_hall", lx = 13.75, ly = -1.5, rel_h = -1.5708, min_bet = 250,   max_bet = 100000,  theme = "leonida_gold" },
	{ id = "slot_5",  label = "Billionaire Diamond Vault ($5K-$500K)",     game = "slots", tier = "vip",       zone = "main_hall", lx = 13.75, ly =  0.5, rel_h = -1.5708, min_bet = 5000,  max_bet = 500000,  theme = "diamond_vault" },
	{ id = "slot_6",  label = "Vice Sunset 777 Slots ($10-$5K)",           game = "slots", tier = "public",    zone = "main_hall", lx = 15.05, ly = -7.5, rel_h =  1.5708, min_bet = 10,    max_bet = 5000,    theme = "sunset777" },
	{ id = "slot_7",  label = "Vice Sunset 777 Progressive ($100-$50K)",   game = "slots", tier = "executive", zone = "main_hall", lx = 15.05, ly = -5.5, rel_h =  1.5708, min_bet = 100,   max_bet = 50000,   theme = "sunset777" },
	{ id = "slot_8",  label = "Leonida Gold 5-Reel ($50-$25K)",            game = "slots", tier = "public",    zone = "main_hall", lx = 15.05, ly = -3.5, rel_h =  1.5708, min_bet = 50,    max_bet = 25000,   theme = "leonida_gold" },
	{ id = "slot_9",  label = "Leonida Gold 5-Reel Progressive ($500-$250K)", game = "slots", tier = "executive", zone = "main_hall", lx = 15.05, ly = -1.5, rel_h =  1.5708, min_bet = 500,   max_bet = 250000,  theme = "leonida_gold" },
	{ id = "slot_10", label = "Billionaire Diamond Vault ($10K-$1M)",      game = "slots", tier = "vip",       zone = "main_hall", lx = 15.05, ly =  0.5, rel_h =  1.5708, min_bet = 10000, max_bet = 1000000, theme = "diamond_vault" },

	-- ========== ROOM 2: GRAND MAIN GAMING HALL TABLE GAMES (lx=20.5..36.2) ==========
	{ id = "bj_public",     label = "Classic Blackjack ($50-$5,000)",               game = "blackjack", tier = "public",    zone = "main_hall", lx = 20.5, ly =  0.5, rel_h = 0.0, min_bet = 50,   max_bet = 5000,   dealer_model = CasinoCatalog.MODELS.peds.dealer_f },
	{ id = "bj_exec",       label = "Executive Blackjack ($1,000-$50,000)",         game = "blackjack", tier = "executive", zone = "main_hall", lx = 20.5, ly = -5.5, rel_h = 0.0, min_bet = 1000, max_bet = 50000,  dealer_model = CasinoCatalog.MODELS.peds.dealer_m },
	{ id = "roulette_eu",   label = "European Roulette ($25-$100,000)",             game = "roulette",  tier = "public",    zone = "main_hall", lx = 26.0, ly =  0.5, rel_h = 0.0, min_bet = 25,   max_bet = 100000, theme = "european", dealer_model = CasinoCatalog.MODELS.peds.dealer_f },
	{ id = "roulette_us",   label = "American Roulette 00 ($100-$250,000)",         game = "roulette",  tier = "executive", zone = "main_hall", lx = 26.0, ly = -5.5, rel_h = 0.0, min_bet = 100,  max_bet = 250000, theme = "american", dealer_model = CasinoCatalog.MODELS.peds.dealer_m },
	{ id = "craps_main",    label = "Vice City Craps ($50-$100,000)",               game = "craps",     tier = "public",    zone = "main_hall", lx = 31.5, ly =  0.5, rel_h = 0.0, min_bet = 50,   max_bet = 100000, dealer_model = CasinoCatalog.MODELS.peds.pit_boss_m },
	{ id = "baccarat_main", label = "Punto Banco Baccarat ($100-$250,000)",         game = "baccarat",  tier = "executive", zone = "main_hall", lx = 31.5, ly = -5.5, rel_h = 0.0, min_bet = 100,  max_bet = 250000, dealer_model = CasinoCatalog.MODELS.peds.dealer_m },
	{ id = "poker_public",  label = "Texas Hold'em — Vice Palms ($50/$100)",        game = "poker",     tier = "public",    zone = "main_hall", lx = 36.2, ly =  0.5, rel_h = 0.0, min_bet = 100,  max_bet = 25000,
		small_blind = 50, big_blind = 100, min_buyin = 2500, max_buyin = 25000,
		dealer_model = CasinoCatalog.MODELS.peds.dealer_f, opponents = { "bobby", "sofia", "ray" } },
	{ id = "poker_exec",    label = "Texas Hold'em — Emerald Club ($2.5K/$5K)",     game = "poker",     tier = "executive", zone = "main_hall", lx = 36.2, ly = -5.5, rel_h = 0.0, min_bet = 5000, max_bet = 1000000,
		small_blind = 2500, big_blind = 5000, min_buyin = 100000, max_buyin = 1000000,
		dealer_model = CasinoCatalog.MODELS.peds.dealer_m, opponents = { "ray", "sofia", "dante", "chloe" } },

	-- ========== ROOM 3: WAGERED 8-BALL POOL PARLOR (North Alcove, lx=32.5, ly=+7.8) ==========
	{ id = "pool_wager", label = "8-Ball Pool — High-Stakes Wagering ($500-$500K)", game = "pool", tier = "public", zone = "pool_parlor",
		lx = 32.5, ly = 7.8, rel_h = 0.0, min_bet = 500, max_bet = 500000,
		dealer_model = CasinoCatalog.MODELS.peds.bigshot_m, opponents = { "shark_rico", "shark_elena" } },

	-- ========== ROOM 4: SOVEREIGN BILLIONAIRES' VIP SALON (lx=39.5..53.5) ==========
	{ id = "vip_blackjack",    label = "VIP High-Limit Blackjack ($25K-$5M)",           game = "blackjack", tier = "vip",         zone = "vip_salon", lx = 43.2, ly =  3.6, rel_h = 0.0, min_bet = 25000,   max_bet = 5000000,   dealer_model = CasinoCatalog.MODELS.peds.dealer_f },
	{ id = "vip_roulette",     label = "VIP Sovereign Roulette ($10K-$2M)",             game = "roulette",  tier = "vip",         zone = "vip_salon", lx = 43.2, ly = -8.2, rel_h = 0.0, min_bet = 10000,   max_bet = 2000000,   theme = "european", dealer_model = CasinoCatalog.MODELS.peds.dealer_m },
	{ id = "vip_baccarat",     label = "VIP Whale Baccarat ($50K-$10M)",                game = "baccarat",  tier = "vip",         zone = "vip_salon", lx = 49.5, ly =  3.6, rel_h = 0.0, min_bet = 50000,   max_bet = 10000000,  dealer_model = CasinoCatalog.MODELS.peds.dealer_f },
	{ id = "poker_highroller", label = "VIP High-Roller Texas Hold'em ($50K/$100K)",    game = "poker",     tier = "vip",         zone = "vip_salon", lx = 49.5, ly = -8.2, rel_h = 0.0, min_bet = 100000,  max_bet = 25000000,
		small_blind = 50000, big_blind = 100000, min_buyin = 2500000, max_buyin = 25000000,
		dealer_model = CasinoCatalog.MODELS.peds.pit_boss_m, opponents = { "dante", "chloe", "isabella", "marcus" } },
	{ id = "poker_billionaire", label = "THE SOVEREIGN BILLIONAIRES' POKER ($500K/$1M)", game = "poker",   tier = "billionaire", zone = "vip_salon", lx = 47.0, ly = -2.5, rel_h = 0.0, min_bet = 1000000, max_bet = 250000000,
		small_blind = 500000, big_blind = 1000000, min_buyin = 10000000, max_buyin = 250000000,
		dealer_model = CasinoCatalog.MODELS.peds.concierge_m, opponents = { "tariq", "victor", "helena", "marcus", "isabella" } },
} :: { TableDef }

-- ============================================================================
-- Luxury Bar Locations (Main Cocktail Bar + VIP Private Mini-Bar) & All 6 Drinks
-- ============================================================================
export type DrinkDef = {
	id: string,
	name: string,
	price: number,
	drunk_add: number,
	heal: number,
	desc: string,
}

CasinoCatalog.BAR = {
	main = { lx = 19.0, ly = 6.6, rel_h = 3.14159 },
	vip  = { lx = 44.5, ly = 8.2, rel_h = 3.14159 },
	drinks = {
		{ id = "vice_sunset",   name = "Vice Sunset Cocktail",            price = 35,   drunk_add = 0.14, heal = 12, desc = "Aged rum, blood orange, and hibiscus mist." },
		{ id = "espresso_mart", name = "Leonida Espresso Martini",        price = 50,   drunk_add = 0.12, heal = 18, desc = "Cold-brew cafecito shaken with top-shelf vodka." },
		{ id = "single_malt",   name = "Macallan 30-Year Single Malt",    price = 250,  drunk_add = 0.22, heal = 25, desc = "Neat over hand-carved crystal ice." },
		{ id = "dom_champagne", name = "Dom Sovereign Vintage Flute",     price = 600,  drunk_add = 0.24, heal = 35, desc = "Chilled grand cru poured tableside." },
		{ id = "gold_tequila",  name = "Casa Del Oro Reserve Tequila",    price = 1200, drunk_add = 0.28, heal = 40, desc = "Extra anejo aged in French oak casks." },
		{ id = "billionaire",   name = "1974 Sovereign Champagne Bottle", price = 5000, drunk_add = 0.42, heal = 65, desc = "VIP bottle service celebrated across the entire floor." },
	} :: { DrinkDef },
}

-- ============================================================================
-- Living Multi-Step Casino NPC Routines (Pit Bosses, Cocktail Servers, Walking Patrons)
-- ============================================================================
export type PatrolWaypoint = { lx: number, ly: number, rel_h: number, scen: number, dwell: number }
export type LivingRouteDef = {
	id: string,
	role: string, -- "pit_boss" | "cocktail_server" | "patron"
	model: string,
	waypoints: { PatrolWaypoint },
}

local S_CLIP   = 0xD5BA327D -- stand_clipboard_inventory
local S_TAB    = 0x671519D0 -- stand_tablet
local S_DRINK  = 0x68AA60CB -- stand_drink_bottle
local S_CHEER  = 0x739EC644 -- stand_cheer
local S_WAIT   = 0xC6315488 -- stand_wait
local S_CROSS  = 0x240964F6 -- stand_armscrossed

CasinoCatalog.LIVING_ROUTES = {
	-- 2 Patrolling Pit Bosses inspecting Main Gaming Hall & VIP Salon tables (clear of every dealer post!)
	{
		id = "pitboss_main", role = "pit_boss", model = CasinoCatalog.MODELS.peds.pit_boss_m,
		waypoints = {
			{ lx = 23.1, ly =  2.1, rel_h = 2.65,    scen = S_CLIP, dwell = 8.0 },
			{ lx = 28.6, ly =  2.1, rel_h = 3.14159, scen = S_TAB,  dwell = 7.5 },
			{ lx = 31.5, ly = -2.5, rel_h = 0.0,     scen = S_CLIP, dwell = 8.0 },
			{ lx = 33.8, ly = -2.5, rel_h = 3.14159, scen = S_TAB,  dwell = 8.5 },
			{ lx = 23.1, ly = -7.6, rel_h = 0.0,     scen = S_CLIP, dwell = 7.5 },
		},
	},
	{
		id = "pitboss_vip", role = "pit_boss", model = CasinoCatalog.MODELS.peds.concierge_m,
		waypoints = {
			{ lx = 41.8, ly =  0.2, rel_h = 0.0,     scen = S_TAB,   dwell = 8.5 },
			{ lx = 49.5, ly =  0.8, rel_h = 0.0,     scen = S_CLIP,  dwell = 8.0 },
			{ lx = 47.0, ly = -5.8, rel_h = 0.0,     scen = S_CROSS, dwell = 9.0 },
			{ lx = 42.6, ly = -5.8, rel_h = 3.14159, scen = S_TAB,   dwell = 7.5 },
		},
	},
	-- 2 Roving Cocktail Servers looping cleanly between Bars <-> Active Gaming Tables!
	{
		id = "server_main", role = "cocktail_server", model = CasinoCatalog.MODELS.peds.bartender_f,
		waypoints = {
			{ lx = 18.8, ly =  5.2, rel_h = 0.0,     scen = S_WAIT,  dwell = 5.5 }, -- Pickup at Main Bar
			{ lx = 20.5, ly = -2.4, rel_h = 0.0,     scen = S_WAIT,  dwell = 6.5 }, -- Serve Blackjack Pit
			{ lx = 26.0, ly = -2.4, rel_h = 3.14159, scen = S_WAIT,  dwell = 6.5 }, -- Serve Roulette
			{ lx = 35.0, ly = -2.4, rel_h = -1.5708, scen = S_WAIT,  dwell = 6.5 }, -- Serve Poker Pit
			{ lx = 31.0, ly =  5.4, rel_h = 0.0,     scen = S_WAIT,  dwell = 6.0 }, -- Serve Pool Parlor
		},
	},
	{
		id = "server_vip", role = "cocktail_server", model = CasinoCatalog.MODELS.peds.hostess_f,
		waypoints = {
			{ lx = 44.5, ly =  6.8, rel_h = 0.0,     scen = S_WAIT,  dwell = 5.5 }, -- Pickup at VIP Mini-Bar
			{ lx = 45.8, ly =  3.4, rel_h = 1.5708,  scen = S_WAIT,  dwell = 7.0 }, -- Serve VIP Blackjack
			{ lx = 44.8, ly = -2.5, rel_h = -1.5708, scen = S_WAIT,  dwell = 7.5 }, -- Serve Billionaires' Poker
			{ lx = 50.8, ly = -5.8, rel_h = 3.14159, scen = S_WAIT,  dwell = 6.5 }, -- Serve VIP High-Roller
		},
	},
	-- 6 Active Walking Casino Patrons strolling between Foyer, Slots, Cocktail Bar, Pool & Tables!
	{
		id = "patron_1", role = "patron", model = CasinoCatalog.MODELS.peds.nightlife_f,
		waypoints = {
			{ lx = 12.6, ly = -5.5, rel_h = -1.5708, scen = S_CHEER, dwell = 10.0 },
			{ lx = 16.4, ly =  4.9, rel_h =  0.0,    scen = S_DRINK, dwell = 9.0 },
			{ lx = 24.4, ly =  0.5, rel_h = -1.5708, scen = S_CHEER, dwell = 10.0 },
		},
	},
	{
		id = "patron_2", role = "patron", model = CasinoCatalog.MODELS.peds.socialite_f,
		waypoints = {
			{ lx = 16.2, ly = -1.5, rel_h =  1.5708, scen = S_DRINK, dwell = 11.0 },
			{ lx = 29.8, ly =  2.0, rel_h = -1.5708, scen = S_CHEER, dwell = 10.0 },
			{ lx = 21.2, ly =  4.9, rel_h =  0.0,    scen = S_DRINK, dwell = 9.0 },
		},
	},
	{
		id = "patron_3", role = "patron", model = CasinoCatalog.MODELS.peds.club_eleg_m,
		waypoints = {
			{ lx =  7.4, ly = -3.4, rel_h = -1.5708, scen = S_WAIT,  dwell = 8.0 },
			{ lx = 23.4, ly = -2.5, rel_h =  0.0,    scen = S_DRINK, dwell = 11.0 },
			{ lx = 31.2, ly =  5.8, rel_h =  0.0,    scen = S_CHEER, dwell = 10.0 },
		},
	},
	{
		id = "patron_4", role = "patron", model = CasinoCatalog.MODELS.peds.club_eleg_f,
		waypoints = {
			{ lx = 28.8, ly = -2.5, rel_h = 0.0,     scen = S_CHEER, dwell = 10.0 },
			{ lx = 19.6, ly = -2.4, rel_h = 0.0,     scen = S_DRINK, dwell = 11.0 },
			{ lx = 12.6, ly = -1.5, rel_h = -1.5708, scen = S_WAIT,  dwell = 9.0 },
		},
	},
	{
		id = "patron_5", role = "patron", model = CasinoCatalog.MODELS.peds.whale_old_f,
		waypoints = {
			{ lx = 46.2, ly =  1.6, rel_h = 0.0,     scen = S_DRINK, dwell = 12.0 },
			{ lx = 46.4, ly =  6.4, rel_h = 0.0,     scen = S_DRINK, dwell = 10.0 },
			{ lx = 51.2, ly =  1.4, rel_h = 0.0,     scen = S_CHEER, dwell = 11.0 },
		},
	},
	{
		id = "patron_6", role = "patron", model = CasinoCatalog.MODELS.peds.corp_exec_m,
		waypoints = {
			{ lx = 17.6, ly =  4.9, rel_h = 0.0,     scen = S_DRINK, dwell = 11.0 },
			{ lx =  5.8, ly =  1.6, rel_h = 0.0,     scen = S_WAIT,  dwell = 8.0 },
			{ lx = 26.0, ly = -7.6, rel_h = 0.0,     scen = S_CHEER, dwell = 10.0 },
		},
	},
} :: { LivingRouteDef }

-- Rich Warm Bellagio-Grade Fixture-Anchored Interior Chandelier, Sconce & Tabletop Lighting Rig!
CasinoCatalog.LIGHTS = {
	-- Grand Entry Foyer (anchored to Crystal Chandelier + Palm Lamps + Cashier Cage bulkhead)
	{ lx =  6.0, ly = -3.0, dz = 5.2, r = 255, g = 224, b = 166, range = 20.0, intensity = 22.0 },
	{ lx =  5.5, ly =  1.2, dz = 3.2, r = 255, g = 210, b = 148, range = 13.0, intensity = 14.0 },
	{ lx =  6.0, ly =  6.5, dz = 3.9, r = 255, g = 238, b = 198, range = 15.0, intensity = 17.0 },
	-- Main Gaming Hall (anchored to Crystal Chandeliers & Colonnade Sconces)
	{ lx = 14.4, ly = -3.5, dz = 4.6, r = 255, g = 186, b = 144, range = 17.0, intensity = 16.0 },
	{ lx = 20.5, ly = -2.5, dz = 5.1, r = 255, g = 222, b = 156, range = 17.0, intensity = 20.0 },
	{ lx = 26.0, ly = -2.5, dz = 5.1, r = 255, g = 222, b = 156, range = 17.0, intensity = 20.0 },
	{ lx = 31.5, ly = -2.5, dz = 5.1, r = 255, g = 220, b = 152, range = 17.0, intensity = 20.0 },
	{ lx = 36.2, ly = -2.5, dz = 4.6, r = 255, g = 218, b = 148, range = 16.0, intensity = 18.0 },
	-- Cocktail Bar & 8-Ball Pool Parlor
	{ lx = 19.0, ly =  7.8, dz = 3.8, r = 255, g = 184, b = 132, range = 15.0, intensity = 18.0 },
	{ lx = 32.5, ly =  7.8, dz = 3.1, r = 246, g = 255, b = 234, range = 13.0, intensity = 17.0 },
	-- Sovereign Billionaires' VIP Salon (Golden Crystal Chandelier + Table Canopies + VIP Bar)
	{ lx = 47.0, ly = -2.5, dz = 5.1, r = 255, g = 224, b = 148, range = 18.0, intensity = 24.0 },
	{ lx = 43.2, ly =  3.6, dz = 4.2, r = 255, g = 214, b = 146, range = 15.0, intensity = 18.0 },
	{ lx = 49.5, ly = -8.0, dz = 4.2, r = 255, g = 214, b = 146, range = 15.0, intensity = 18.0 },
	{ lx = 44.5, ly =  8.2, dz = 3.6, r = 255, g = 198, b = 138, range = 12.0, intensity = 14.0 },
	-- Short throws along the brass portals and the two service counters.
	{ lx = 10.1, ly = -2.1, dz = 4.2, r = 255, g = 209, b = 151, range = 7, intensity = 26 },
	{ lx = 38.0, ly = -2.5, dz = 4.0, r = 255, g = 219, b = 156, range = 7, intensity = 30 },
	{ lx = 40.9, ly = -2.5, dz = 3.4, r = 160, g = 236, b = 224, range = 7, intensity = 18 },
	{ lx = 44.5, ly =  9.2, dz = 2.3, r = 143, g = 235, b = 253, range = 4, intensity = 11 },
	{ lx = 16.2, ly =  9.3, dz = 2.4, r = 255, g = 153, b =  87, range = 4, intensity = 12 },
	{ lx = 21.8, ly =  9.3, dz = 2.4, r = 255, g = 153, b =  87, range = 4, intensity = 12 },
	{ lx = 19.0, ly =  5.9, dz = 2.8, r = 255, g = 213, b = 154, range = 6, intensity = 16 },
	{ lx = 13.6, ly = -6.2, dz = 2.8, r = 255, g = 138, b = 130, range = 6, intensity = 14 },
	{ lx = 13.6, ly = -0.5, dz = 2.8, r = 164, g = 198, b = 255, range = 6, intensity = 14 },
	-- Bounced light below the glass skirts, along the piers and behind the cashier.
	{ lx =  5.8, ly =  2.2, dz = 2.8, r = 255, g = 231, b = 178, range = 5.0, intensity = 16 },
	{ lx =  6.0, ly = -3.0, dz = 4.3, r = 255, g = 224, b = 190, range = 5.0, intensity = 12 },
	{ lx = 12.6, ly = -3.5, dz = 2.5, r = 255, g = 209, b = 176, range = 7.0, intensity = 23 },
	{ lx = 17.1, ly = -3.5, dz = 2.7, r = 159, g = 212, b = 255, range = 7.0, intensity = 17 },
	{ lx = 20.5, ly = -2.5, dz = 4.1, r = 255, g = 222, b = 186, range = 6.0, intensity = 23 },
	{ lx = 26.0, ly = -2.5, dz = 4.1, r = 255, g = 231, b = 195, range = 6.0, intensity = 24 },
	{ lx = 31.5, ly = -2.5, dz = 4.1, r = 255, g = 218, b = 186, range = 6.0, intensity = 23 },
	{ lx = 47.0, ly = -2.5, dz = 3.9, r = 255, g = 230, b = 185, range = 7.0, intensity = 25 },
	{ lx = 51.4, ly = -2.5, dz = 2.8, r = 116, g = 210, b = 221, range = 6.0, intensity = 25 },
	-- Paired pools of light on the salon's end wall and behind the cocktail bar.
	{ lx = 51.6, ly = -6.0, dz = 2.9, r = 255, g = 194, b = 120, range = 5.5, intensity = 27 },
	{ lx = 51.6, ly =  1.0, dz = 2.9, r = 255, g = 194, b = 120, range = 5.5, intensity = 27 },
	{ lx = 19.0, ly =  8.4, dz = 2.2, r = 140, g = 226, b = 237, range = 4.0, intensity = 11 },
	-- Warm overhead teller lighting inside the Armored Cashier Cage (illuminates tellers & counter cleanly!)
	{ lx =  3.6, ly =  4.9, dz = 2.65, r = 255, g = 232, b = 188, range = 6.5, intensity = 24.0 },
	{ lx =  5.8, ly =  4.9, dz = 2.65, r = 255, g = 232, b = 188, range = 6.5, intensity = 26.0 },
	{ lx =  8.0, ly =  4.9, dz = 2.65, r = 255, g = 232, b = 188, range = 6.5, intensity = 24.0 },
	{ lx =  5.8, ly =  6.9, dz = 2.60, r = 255, g = 224, b = 176, range = 7.0, intensity = 18.0 },
	-- Warm Art Deco side-aisle fill lights along outer North & South gaming bays (eliminates dark side aisles!)
	{ lx = 19.0, ly = -9.6, dz = 2.95, r = 255, g = 208, b = 148, range = 8.0, intensity = 18.0 },
	{ lx = 26.0, ly = -9.6, dz = 2.95, r = 255, g = 208, b = 148, range = 8.0, intensity = 18.0 },
	{ lx = 33.0, ly = -9.6, dz = 2.95, r = 255, g = 208, b = 148, range = 8.0, intensity = 18.0 },
	{ lx = 19.0, ly =  3.6, dz = 2.95, r = 255, g = 208, b = 148, range = 7.5, intensity = 16.0 },
	{ lx = 26.0, ly =  3.6, dz = 2.95, r = 255, g = 208, b = 148, range = 7.5, intensity = 16.0 },
	{ lx = 33.0, ly =  3.6, dz = 2.95, r = 255, g = 208, b = 148, range = 7.5, intensity = 16.0 },
	-- Sovereign VIP Salon outer table & wall-sconce fill lights
	{ lx = 43.2, ly = -8.6, dz = 3.20, r = 255, g = 216, b = 152, range = 8.5, intensity = 20.0 },
	{ lx = 49.5, ly =  3.8, dz = 3.20, r = 255, g = 216, b = 152, range = 8.5, intensity = 20.0 },
	-- Short throws on the counter lip, the ATM apron and the safe dial.
	{ lx =  5.8, ly =   2.8, dz = 1.95, r = 255, g = 218, b = 161, range = 2.5, intensity = 3.5 },
	{ lx =  3.9, ly =  -9.4, dz = 2.10, r = 171, g = 215, b = 255, range = 3.1, intensity = 5.5 },
	{ lx = 21.5, ly = -17.3, dz = 1.95, r = 255, g = 221, b = 176, range = 2.9, intensity = 6.0 },
	-- Back-of-House Room 6A Security Ops (crisp cool tactical monitors + ceiling semi-flush) & Room 6B Manager Office (warm brass desk + safe spotlight)
	{ lx =  8.5, ly = -15.6, dz = 3.8, r = 205, g = 236, b = 255, range = 16.0, intensity = 28.0 },
	{ lx = 20.5, ly = -15.6, dz = 3.8, r = 255, g = 234, b = 190, range = 16.0, intensity = 30.0 },
	{ lx = 18.2, ly = -16.8, dz = 2.5, r = 255, g = 220, b = 158, range = 9.0,  intensity = 22.0 },
	{ lx = 21.5, ly = -16.8, dz = 2.7, r = 255, g = 226, b = 168, range = 10.0, intensity = 28.0 },
}
for _, x in ipairs({16.5, 24.0, 31.5, 38.5}) do
	for _, y in ipairs({-9.6, 4.2}) do
		table.insert(CasinoCatalog.LIGHTS, { lx = x-1.15, ly = y, dz = 2.85,
			r = 255, g = 184, b = 114, range = 5.2, intensity = 14 })
	end
end

-- ============================================================================
-- Room 5 & Room 6: Enclosed Cashier Cage, Stealable ATMs, Security Ops & Manager Safe
-- (EX-12 Compliant: ZERO unintegrated Vault Chamber or disconnected Stockade loop!)
-- ============================================================================
CasinoCatalog.SECURITY = {
	-- Cashier Cage service window facing Foyer (lx=5.8, ly=3.5)
	cashier_cage = {
		lx = 5.8, ly = 3.5, dz = 0.0, rel_h = 3.14159,
		loot_min = 25000, loot_max = 95000,
	},
	-- 2 Indoor Bank of Liberty ATMs mounted flush along South Foyer Wall facing NORTH (+Y) into the Foyer!
	atms = {
		{ id = "atm_foyer_1", lx = 3.2, ly = -10.82, rel_h = 3.14159, loot_min = 14000, loot_max = 38000 },
		{ id = "atm_foyer_2", lx = 4.7, ly = -10.82, rel_h = 3.14159, loot_min = 14000, loot_max = 38000 },
	},
	-- Room 6A: Security Operations Room (lx=2.3..15.0, ly=-19.3..-12.0)
	security_room = {
		desk       = { lx =  8.5, ly = -16.8, rel_h = 0.0 },
		alarm_box  = { lx = 11.8, ly = -19.1, rel_h = 0.0 },
		fuse_box   = { lx = 13.4, ly = -19.1, rel_h = 0.0 },
	},
	-- Room 6B: Manager's Executive Office & Reinforced Bank Safe (lx=15.0..26.5, ly=-19.3..-12.0)
	-- rel_h = pi faces the safe's combination dial & door NORTH cleanly into the executive office!
	manager_safe = {
		lx = 21.5, ly = -18.5, rel_h = 3.14159,
		loot_min = 180000, loot_max = 450000,
		grace_window_sec = 70.0,
	},
	-- 4 Physical Swinging & Lockable Security/Staff Double Doors (ZERO open naked holes — `CA-02`, `CA-13`!)
	doors = {
		{
			id = "boh_west", name_key = "door_boh_sec",
			lx_l = 6.00, ly_l = -11.85, lx_r = 8.00, ly_r = -11.85,
			mid_lx = 7.00, mid_ly = -11.85, rel_h = 0.0,
			model_l = CasinoCatalog.MODELS.props.door_sec_l,
			model_r = CasinoCatalog.MODELS.props.door_sec_r,
		},
		{
			id = "boh_east", name_key = "door_boh_mgr",
			lx_l = 20.00, ly_l = -11.85, lx_r = 22.00, ly_r = -11.85,
			mid_lx = 21.00, mid_ly = -11.85, rel_h = 0.0,
			model_l = CasinoCatalog.MODELS.props.door_sec_l,
			model_r = CasinoCatalog.MODELS.props.door_sec_r,
		},
		{
			id = "boh_office", name_key = "door_mgr_office",
			lx_l = 15.00, ly_l = -14.90, lx_r = 15.00, ly_r = -12.90,
			mid_lx = 15.00, mid_ly = -13.90, rel_h = 1.5708,
			model_l = CasinoCatalog.MODELS.props.door_sec_l,
			model_r = CasinoCatalog.MODELS.props.door_sec_r,
		},
		{
			id = "cage_staff", name_key = "door_cage_staff",
			lx_l = 9.16, ly_l = 3.52, lx_r = 10.84, ly_r = 3.52,
			mid_lx = 10.00, mid_ly = 3.52, rel_h = 0.0,
			model_l = CasinoCatalog.MODELS.props.door_cage_l,
			model_r = CasinoCatalog.MODELS.props.door_cage_r,
		},
	},
	-- 6 Live Sweeping, LOS-Gated & Shootable Interior CCTV Cameras
	cameras = {
		{ id = "cam_foyer",  label = "Entry Foyer CCTV",         lx = 11.0, ly =  -0.5, dz = 4.8, rel_h =  1.5708, range = 13.0, fov_deg = 62 },
		{ id = "cam_cage",   label = "Cashier Cage CCTV",        lx =  3.0, ly =   4.2, dz = 4.5, rel_h = -0.80,   range = 12.0, fov_deg = 60 },
		{ id = "cam_main",   label = "Main Gaming Hall CCTV",    lx = 26.0, ly = -11.4, dz = 5.0, rel_h =  0.0,    range = 15.0, fov_deg = 65 },
		{ id = "cam_vip",    label = "Sovereign VIP CCTV",       lx = 52.8, ly =  -2.5, dz = 5.0, rel_h =  1.5708, range = 14.0, fov_deg = 62 },
		{ id = "cam_sec",    label = "Security Ops CCTV",        lx = 14.4, ly = -12.4, dz = 3.8, rel_h =  3.14159,range = 12.0, fov_deg = 60 },
		{ id = "cam_mgr",    label = "Manager Safe Office CCTV", lx = 25.8, ly = -12.4, dz = 3.8, rel_h =  2.40,   range = 12.0, fov_deg = 64 },
	},
	-- 7 Armed, Killable, Fearless Casino Security & Bank Guards (including 2 active shift patrols!)
	guard_posts = {
		{ id = "guard_foyer",       lx =  8.6, ly =  -7.25, rel_h =  0.95,    model = CasinoCatalog.MODELS.peds.security_m,   role = "floor_guard" },
		{ id = "guard_cage",        lx = 10.2, ly =   6.2, rel_h =  3.14159, model = CasinoCatalog.MODELS.peds.security_f,   role = "cage_guard" },
		{ id = "guard_vip_door",    lx = 38.6, ly =  -5.6, rel_h =  1.5708,  model = CasinoCatalog.MODELS.peds.bouncer_m,    role = "vip_guard" },
		{ id = "guard_vip_in",      lx = 41.2, ly =   6.5, rel_h = -1.5708,  model = CasinoCatalog.MODELS.peds.vip_sec_a,    role = "vip_guard" },
		{ id = "guard_sec_ops",     lx =  6.8, ly = -15.2, rel_h =  0.0,     model = CasinoCatalog.MODELS.peds.bank_guard_m, role = "sec_guard" },
		{ id = "guard_patrol_main", lx = 17.5, ly =  -9.2, rel_h =  0.0,     model = CasinoCatalog.MODELS.peds.security_m,   role = "patrol_floor",
			patrol = {
				{ lx = 17.5, ly = -9.2, rel_h =  0.0,     dwell = 6.0 },
				{ lx = 28.0, ly = -9.2, rel_h =  0.0,     dwell = 6.0 },
				{ lx = 34.5, ly = -2.5, rel_h =  1.5708,  dwell = 6.0 },
				{ lx = 23.0, ly =  3.4, rel_h =  3.14159, dwell = 6.0 },
				{ lx = 12.6, ly =  1.5, rel_h =  1.5708,  dwell = 6.0 },
			},
		},
		{ id = "guard_patrol_boh",  lx = 18.0, ly = -14.0, rel_h =  0.0,     model = CasinoCatalog.MODELS.peds.bank_guard_m, role = "patrol_boh",
			patrol = {
				{ lx = 18.0, ly = -14.0, rel_h =  3.14159, dwell = 7.0 },
				{ lx = 23.2, ly = -15.8, rel_h =  1.5708,  dwell = 7.0 },
				{ lx = 12.0, ly = -14.0, rel_h =  3.14159, dwell = 7.0 },
				{ lx =  9.2, ly = -15.0, rel_h =  0.0,     dwell = 7.0 },
			},
		},
	},
}

-- ============================================================================
-- RPF-Verified Vanilla `nm_38_hd_6_45_63.zmap` Foyer Fake-Interior Props to Hide (`CA-01`)
-- Suppressed cleanly via binary-verified `ENTITY::CREATE_MODEL_HIDE("v3,f32,u64,b,b->", ..., false, false)`!
-- ============================================================================
CasinoCatalog.VANILLA_FOYER_HIDES = {
	{ model = "0x7B1996480C3DE582", x = -153.53, y = 3107.07, z = 1.91, r = 28.0 }, -- vise-validate: model-hash (prefab_am_fakeint_reception_5m)
	{ model = "0xE13BD226694D5667", x = -157.07, y = 3104.31, z = 1.94, r = 28.0 }, -- vise-validate: model-hash (prefab_am_fakeint_hotel_high_10m)
	{ model = "0x7E35D004D06E2F86", x = -154.65, y = 3105.57, z = 1.95, r = 20.0 }, -- vise-validate: model-hash (prop_am_bench_11a)
	{ model = "0x145A982B5AE4C33A", x = -156.30, y = 3110.85, z = 1.94, r = 14.0 }, -- vise-validate: model-hash (prop_am_sign_wetfloor_01a)
	{ model = "0x28CBDAB914602AC6", x = -156.76, y = 3110.09, z = 1.94, r = 14.0 }, -- vise-validate: model-hash (prop_am_bin_10a)
}

-- ============================================================================
-- `audio.rpf/core.metadata.rpf`-Verified GTA VI 1.0.2.1 Ambient Speech Contexts (`CA-10`, `NR-05`)
-- Exact `atPartialStringHash` hashes verified against 52.4MB of GTA VI speech metadata!
-- ============================================================================
CasinoCatalog.SPEECH_CTXS = {
	dealer_greet = { 0x9770CD6D, 0x01E3EA55, 0x9123729A, 0x9C023ECA, 0xDD552858 }, -- shop_greet -> greet_evening -> greet_friendly -> generic_greet -> generic_hi
	dealer_pay   = { 0x3B20E312, 0x625544E0, 0x82D7C4BE, 0x9123729A },             -- shop_thanks -> shop_buy -> generic_thanks -> greet_friendly
	bartender    = { 0x9770CD6D, 0x3B20E312, 0x9123729A, 0x9C023ECA },             -- shop_greet -> shop_thanks -> greet_friendly -> generic_greet
	bouncer_ok   = { 0x21CCBD90, 0x9123729A, 0x9C023ECA },                         -- bouncer_greet -> greet_friendly -> generic_greet
	bouncer_deny = { 0x2BF5BEB4, 0x70BADF2A, 0x7544FF0B },                         -- get_out -> move_along -> challenge_threaten
	patron_win   = { 0x75F41023, 0x9123729A, 0x9C023ECA },                         -- generic_cheer -> greet_friendly -> generic_greet
	patron_lose  = { 0xD24FF087, 0x535A7DD8, 0xA6B1F3DE },                         -- generic_curse_high -> generic_insult_med -> generic_whatever
	patron_bluff = { 0x7544FF0B, 0xEE74EB76, 0x9C023ECA },                         -- challenge_threaten -> combat_taunt -> generic_greet
	patron_chat  = { 0x9123729A, 0x9C023ECA, 0x4A71E319, 0x01E3EA55 },             -- greet_friendly -> generic_greet -> generic_hows_it_going -> greet_evening
	guard_warn   = { 0xE9EF5C63, 0x7544FF0B, 0x2BF5BEB4, 0x70BADF2A },             -- draw_gun -> challenge_threaten -> get_out -> move_along
	guard_combat = { 0x7F43037E, 0xEE74EB76, 0xACD43665, 0x7544FF0B },             -- generic_war_cry -> combat_taunt -> cover_me -> challenge_threaten
	panic_scream = { 0xCC882343, 0x3780E306, 0x2AA99E7A, 0x15D35A6F, 0x032B1553 }, -- generic_frightened_high -> generic_shocked_high -> scream_panic -> generic_frightened -> fight_run
	player_reply = { 0x9123729A, 0x82D7C4BE, 0x9C023ECA },                         -- greet_friendly -> generic_thanks -> generic_greet
} :: { [string]: { number } }

-- ============================================================================
-- 12-Language Casino Focus, Cashier, Bar, VIP & Heist Localization (`CA-16`, `NR-13`)
-- ============================================================================
CasinoCatalog.L10N = {
	role_vip = {
		en = "Sovereign VIP", fr = "Salon VIP Souverain", de = "Sovereign VIP", it = "VIP Sovereign",
		es = "VIP Soberano", pt = "VIP Soberano", pl = "VIP Sovereign", ru = "VIP-зал",
		ko = "소버린 VIP", ja = "ソブリンVIP", zh = "至尊贵宾厅", tr = "Sovereign VIP",
	},
	role_chip_exchange = {
		en = "Chip Exchange", fr = "Change de jetons", de = "Chip-Wechsel", it = "Cambio fiches",
		es = "Cambio de fichas", pt = "Câmbio de Fichas", pl = "Wymiana żetonów", ru = "Обмен фишек",
		ko = "칩 교환소", ja = "チップ交換", zh = "筹码兑换", tr = "Fiş Değişimi",
	},
	cashier_exchange = {
		en = "Exchange Chips / Cash Out", fr = "Échanger / Encaisser les jetons", de = "Chips wechseln / Auszahlen", it = "Cambia fiches / Incassa",
		es = "Cambiar fichas / Cobrar", pt = "Trocar Fichas / Sacar", pl = "Wymień / Wypłać żetony", ru = "Обменять / Обналичить фишки",
		ko = "칩 교환 / 현금화", ja = "チップ交換・換金", zh = "兑换筹码 / 提现", tr = "Fiş Al / Nakde Çevir",
	},
	cashier_quick_100k = {
		en = "Quick Buy $100K Chips", fr = "Achat rapide 100 K$ jetons", de = "Schnellkauf 100.000 $ Chips", it = "Acquisto rapido 100K $",
		es = "Compra rápida $100K fichas", pt = "Compra Rápida $100K em Fichas", pl = "Szybki zakup 100 tys. $", ru = "Быстро купить $100K фишек",
		ko = "$100K 칩 빠른 구매", ja = "$100K チップ即時購入", zh = "快速购买 $100K 筹码", tr = "Hızlı $100K Fiş Al",
	},
	cashier_rob = {
		en = "Rob Cashier Cage", fr = "Braquer la caisse", de = "Kasse ausrauben", it = "Rapina la cassa",
		es = "Asaltar la caja", pt = "Assaltar o Caixa", pl = "Obraduj kasę", ru = "Ограбить кассу",
		ko = "캐셔 창구 털기", ja = "キャッシャーを強盗", zh = "抢劫收银台", tr = "Kasayı Soy",
	},
	role_luxury_bar = {
		en = "Luxury Bar", fr = "Bar de luxe", de = "Luxusbar", it = "Bar di lusso",
		es = "Bar de lujo", pt = "Bar de Luxo", pl = "Luksusowy bar", ru = "Элитный бар",
		ko = "럭셔리 바", ja = "高級バー", zh = "奢华酒吧", tr = "Lüks Bar",
	},
	bar_menu = {
		en = "Luxury Drinks Menu (6 Drinks)", fr = "Carte des boissons (6 choix)", de = "Getränkekarte (6 Drinks)", it = "Menu drink (6 scelte)",
		es = "Carta de bebidas (6 tragos)", pt = "Cardápio de Drinks (6 Opções)", pl = "Menu drinków (6 pozycji)", ru = "Меню напитков (6 позиций)",
		ko = "럭셔리 드링크 메뉴 (6종)", ja = "ドリンクメニュー（6種）", zh = "奢华酒水单（6款）", tr = "Lüks İçecek Menüsü (6 İçecek)",
	},
	bar_vice_sunset = {
		en = "Order Vice Sunset ($35)", fr = "Commander Vice Sunset (35 $)", de = "Vice Sunset bestellen (35 $)", it = "Ordina Vice Sunset (35 $)",
		es = "Pedir Vice Sunset ($35)", pt = "Pedir Vice Sunset ($35)", pl = "Zamów Vice Sunset (35 $)", ru = "Заказать Vice Sunset ($35)",
		ko = "바이스 선셋 주문 ($35)", ja = "バイス・サンセット ($35)", zh = "点一杯罪城日落 ($35)", tr = "Vice Sunset Sipariş Et ($35)",
	},
	bar_sit = {
		en = "Sit at Barstool", fr = "S'asseoir au bar", de = "Am Barhocker sitzen", it = "Siediti al bancone",
		es = "Sentarse en la barra", pt = "Sentar no Balcão", pl = "Usiądź przy barze", ru = "Сесть за барную стойку",
		ko = "바 스툴에 앉기", ja = "バースツールに座る", zh = "坐在吧台高脚凳", tr = "Bar Taburesine Otur",
	},
	vip_bar_name = {
		en = "Sovereign VIP Bar", fr = "Bar VIP Souverain", de = "Sovereign VIP-Bar", it = "Bar VIP Sovereign",
		es = "Bar VIP Soberano", pt = "Bar VIP Soberano", pl = "Bar VIP Sovereign", ru = "VIP-бар Sovereign",
		ko = "소버린 VIP 바", ja = "ソブリンVIPバー", zh = "至尊贵宾酒吧", tr = "Sovereign VIP Bar",
	},
	vip_bar_menu = {
		en = "VIP Drinks & Bottle Service", fr = "Boissons VIP et bouteilles", de = "VIP-Drinks & Flaschenservice", it = "Drink VIP e bottiglie",
		es = "Bebidas VIP y botellas", pt = "Drinks VIP e Garrafas", pl = "Drinki VIP i butelki", ru = "VIP-напитки и шампанское",
		ko = "VIP 드링크 및 보틀 서비스", ja = "VIPドリンク＆ボトル", zh = "贵宾酒水与开瓶服务", tr = "VIP İçecek ve Şişe Servisi",
	},
	vip_champagne = {
		en = "1974 Sovereign Champagne ($5K)", fr = "Champagne Souverain 1974 (5 K$)", de = "1974 Sovereign Champagner (5K $)", it = "Champagne Sovereign 1974 (5K $)",
		es = "Champán Soberano 1974 ($5K)", pt = "Champagne Soberano 1974 ($5K)", pl = "Szampan Sovereign 1974 (5K $)", ru = "Шампанское 1974 Sovereign ($5K)",
		ko = "1974 소버린 샴페인 ($5K)", ja = "1974 ソブリンシャンパン ($5K)", zh = "1974 至尊香槟 ($5K)", tr = "1974 Sovereign Şampanya ($5K)",
	},
	vip_bouncer_name = {
		en = "Sovereign VIP Bouncer", fr = "Videur VIP Souverain", de = "Sovereign VIP-Türsteher", it = "Buttafuori VIP Sovereign",
		es = "Guardia VIP Soberano", pt = "Segurança VIP Soberano", pl = "Ochroniarz VIP Sovereign", ru = "Вышибала VIP-зала",
		ko = "소버린 VIP 바운서", ja = "ソブリンVIPバウンサー", zh = "至尊贵宾厅保安", tr = "Sovereign VIP Güvenliği",
	},
	vip_status = {
		en = "Check VIP Membership Status", fr = "Vérifier statut VIP", de = "VIP-Status prüfen", it = "Verifica stato VIP",
		es = "Ver estado de socio VIP", pt = "Verificar Status VIP", pl = "Sprawdź status VIP", ru = "Проверить статус VIP",
		ko = "VIP 멤버십 상태 확인", ja = "VIP会員ステータス確認", zh = "查看贵宾会员等级", tr = "VIP Üyelik Durumunu Gör",
	},
	vip_buy_pass = {
		en = "Purchase VIP Salon Pass ($25,000)", fr = "Acheter pass Salon VIP (25 000 $)", de = "VIP-Salon-Pass kaufen (25.000 $)", it = "Acquista Pass VIP (25.000 $)",
		es = "Comprar pase Salón VIP ($25,000)", pt = "Comprar Passe VIP ($25.000)", pl = "Kup przepustkę VIP (25 000 $)", ru = "Купить пропуск VIP ($25,000)",
		ko = "VIP 살롱 패스 구매 ($25,000)", ja = "VIPサロンパス購入 ($25,000)", zh = "购买贵宾厅通行证 ($25,000)", tr = "VIP Salon Kartı Al ($25.000)",
	},
	atm_balance = {
		en = "Check BuckMe & Chips Balance", fr = "Solde BuckMe et jetons", de = "BuckMe- & Chip-Kontostand", it = "Saldo BuckMe e fiches",
		es = "Consultar BuckMe y fichas", pt = "Ver Saldo BuckMe e Fichas", pl = "Sprawdź saldo BuckMe i żetonów", ru = "Баланс BuckMe и фишек",
		ko = "BuckMe 및 칩 잔액 확인", ja = "BuckMe・チップ残高確認", zh = "查询 BuckMe 与筹码余额", tr = "BuckMe ve Fiş Bakiyesi",
	},
	atm_buy_25k = {
		en = "Buy $25,000 Chips", fr = "Acheter 25 000 $ en jetons", de = "25.000 $ Chips kaufen", it = "Acquista 25.000 $ fiches",
		es = "Comprar $25,000 en fichas", pt = "Comprar $25.000 em Fichas", pl = "Kup 25 000 $ w żetonach", ru = "Купить $25,000 фишек",
		ko = "$25,000 칩 구매", ja = "$25,000 チップ購入", zh = "购买 $25,000 筹码", tr = "$25.000 Fiş Satın Al",
	},
	atm_pry = {
		en = "Pry Open ATM Cassette", fr = "Forcer la cassette du distributeur", de = "Geldautomat-Kassette aufbrechen", it = "Scassina cassetta bancomat",
		es = "Forzar casete del cajero", pt = "Arrombar Gaveta do Caixa", pl = "Wyważ kasetę bankomatu", ru = "Вскрыть кассету банкомата",
		ko = "ATM 현금함 뜯기", ja = "ATMカセットをこじ開ける", zh = "撬开 ATM 钞箱", tr = "ATM Kasetini Zorla Aç",
	},
	hostess_ask = {
		en = "Ask About Casino & VIP Salon", fr = "Infos sur le casino et le VIP", de = "Über Casino & VIP-Salon fragen", it = "Chiedi del casinò e del VIP",
		es = "Preguntar sobre casino y VIP", pt = "Perguntar sobre Cassino e VIP", pl = "Zapytaj o kasyno i strefę VIP", ru = "Спросить о казино и VIP-зале",
		ko = "카지노 및 VIP 살롱 문의", ja = "カジノとVIPサロンについて聞く", zh = "询问赌场与贵宾厅", tr = "Kumarhane ve VIP Hakkında Sor",
	},
	fuse_cut = {
		en = "Cut Alarm & Camera Feed", fr = "Couper l'alarme et les caméras", de = "Alarm & Kameras abschalten", it = "Taglia allarme e telecamere",
		es = "Cortar alarma y cámaras", pt = "Cortar Alarme e Câmeras", pl = "Odetnij alarm i kamery", ru = "Отключить сигнализацию и камеры",
		ko = "경보 및 CCTV 회선 절단", ja = "警報・防犯カメラを遮断", zh = "切断警报与监控线路", tr = "Alarm ve Kamera Hattını Kes",
	},
	fuse_done = {
		en = "Security Feed Cut", fr = "Sécurité neutralisée", de = "Sicherheit deaktiviert", it = "Sicurezza disattivata",
		es = "Seguridad desactivada", pt = "Segurança Desativada", pl = "Zabezpieczenia wyłączone", ru = "Охрана отключена",
		ko = "보안 회선 차단됨", ja = "セキュリティ遮断済み", zh = "安保线路已切断", tr = "Güvenlik Hattı Kesildi",
	},
	safe_open = {
		en = "Safe Open", fr = "Coffre ouvert", de = "Tresor offen", it = "Cassaforte aperta",
		es = "Caja fuerte abierta", pt = "Cofre Aberto", pl = "Sejf otwarty", ru = "Сейф открыт",
		ko = "금고 열림", ja = "金庫開放済み", zh = "保险箱已打开", tr = "Kasa Açık",
	},
	loot_take = {
		en = "Grab Cash Bundle", fr = "Prendre les liasses", de = "Bargeldbündel nehmen", it = "Prendi mazzette",
		es = "Tomar fajos de efectivo", pt = "Pegar Maço de Dinheiro", pl = "Zabierz paczkę gotówki", ru = "Забрать пачку денег",
		ko = "현금 다발 챙기기", ja = "札束を奪う", zh = "拿取现金捆", tr = "Nakit Destesini Al",
	},
	door_boh_sec = {
		en = "Security Ops Door", fr = "Porte de la sécurité", de = "Sicherheitszentrale-Tür", it = "Porta sala sicurezza",
		es = "Puerta de Seguridad", pt = "Porta da Central de Segurança", pl = "Drzwi ochrony", ru = "Дверь поста охраны",
		ko = "보안실 출입문", ja = "セキュリティ室ドア", zh = "安保控制室门", tr = "Güvenlik Odası Kapısı",
	},
	door_boh_mgr = {
		en = "Staff Security Door", fr = "Porte réservée au personnel", de = "Personalsicherheitstür", it = "Porta sicurezza staff",
		es = "Puerta de personal", pt = "Porta Restrita de Segurança", pl = "Drzwi dla personelu", ru = "Служебная дверь охраны",
		ko = "직원 전용 보안문", ja = "関係者専用セキュリティドア", zh = "员工安保门", tr = "Personel Güvenlik Kapısı",
	},
	door_mgr_office = {
		en = "Manager Office Door", fr = "Porte du bureau du directeur", de = "Bürotür des Managers", it = "Porta ufficio direttore",
		es = "Puerta oficina del gerente", pt = "Porta do Escritório do Gerente", pl = "Drzwi biura menedżera", ru = "Дверь кабинета управляющего",
		ko = "매니저 사무실 문", ja = "支配人室ドア", zh = "经理办公室门", tr = "Müdür Odası Kapısı",
	},
	door_cage_staff = {
		en = "Cashier Cage Staff Door", fr = "Porte de service de la caisse", de = "Kassen-Personaltür", it = "Porta staff della cassa",
		es = "Puerta de servicio de caja", pt = "Porta Interna do Caixa", pl = "Drzwi służbowe kasy", ru = "Служебная дверь кассы",
		ko = "캐셔 직원 출입문", ja = "キャッシャー業務用ドア", zh = "收银台员工门", tr = "Kasa Personel Kapısı",
	},
	door_hack = {
		en = "Hack Security Keypad", fr = "Pirater le digicode", de = "Sicherheitspanel hacken", it = "Hackera tastierino",
		es = "Hackear teclado de seguridad", pt = "Hackear Painel de Segurança", pl = "Zhakuj zamek szyfrowy", ru = "Взломать кодовый замок",
		ko = "보안 키패드 해킹", ja = "セキュリティキーパッドをハック", zh = "破解安保密码锁", tr = "Güvenlik Panelini Hackle",
	},
	door_keycard = {
		en = "Unlock With Security Keycard", fr = "Déverrouiller (carte d'accès)", de = "Mit Schlüsselkarte öffnen", it = "Sblocca con tessera",
		es = "Abrir con tarjeta de seguridad", pt = "Destrancar com Cartão de Acesso", pl = "Otwórz kartą dostępu", ru = "Открыть ключ-картой охраны",
		ko = "보안 키카드로 잠금 해제", ja = "セキュリティカードで解錠", zh = "使用安保门禁卡解锁", tr = "Güvenlik Kartıyla Kilidi Aç",
	},
	door_push = {
		en = "Push Door Open", fr = "Ouvrir la porte", de = "Tür aufdrücken", it = "Spingi la porta",
		es = "Empujar puerta", pt = "Abrir Porta", pl = "Otwórz drzwi", ru = "Толкнуть дверь",
		ko = "문 밀어 열기", ja = "ドアを押し開ける", zh = "推开门", tr = "Kapıyı İt",
	},
	door_close = {
		en = "Close Security Door", fr = "Fermer la porte", de = "Tür schließen", it = "Chiudi porta",
		es = "Cerrar puerta", pt = "Fechar Porta", pl = "Zamknij drzwi", ru = "Закрыть дверь",
		ko = "문 닫기", ja = "ドアを閉める", zh = "关门", tr = "Kapıyı Kapat",
	},
	role_sec_door = {
		en = "Restricted Access", fr = "Accès restreint", de = "Zutritt verboten", it = "Accesso riservato",
		es = "Acceso restringido", pt = "Acesso Restrito", pl = "Strefa zastrzeżona", ru = "Служебный доступ",
		ko = "출입 제한 구역", ja = "立入禁止", zh = "限制区域", tr = "Kısıtlı Erişim",
	},
} :: { [string]: { [string]: string } }

function CasinoCatalog.tr(key: string, lang: string?): string
	local row = CasinoCatalog.L10N[key]
	if row == nil then return key end
	local l = if type(lang) == "string" and lang ~= "" then lang else "en"
	return row[l] or row.en or key
end

return CasinoCatalog
