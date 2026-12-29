--!strict
-- Vice City Casino — Pure Shared Architectural Catalog & Game Definitions
-- (`scripts/lib/leonida_casino_catalog.luau`)
--
-- SixM Portability Contract:
--   * ZERO GTA VI native calls, ZERO storage I/O.
--   * Ports 1:1 to `vicefix_shared/casino_catalog.lua` on a SixM multiplayer server.
--   * All positions are expressed cleanly in the verified Vice City Casino local
--     architectural frame (anchored on the real Rockstar building spine at
--     (-120.0, 3038.6, 2.92) with exact measured orientation angle), guaranteeing
--     zero teleports, flush floor grounding, and razor-sharp architectural symmetry.

local CasinoCatalog = {}

-- Verified GTA VI 1.0.2.1 Vice City Casino physical coordinates & exact building spine
CasinoCatalog.ANCHOR = {
	-- Central spine of the lower covered grandstand arcade (`z = 2.92m`)
	ox = -120.0,
	oy = 3038.6,
	oz = 2.92,
	-- Unit vector running West -> East along the covered colonnade (verified across 88m!)
	ex = 0.9444,
	ey = -0.3288,
	-- Unit vector running North -> South (facing outward toward the Racetrack & Stage)
	sx = -0.3288,
	sy = -0.9444,
	-- Exact GTA VI radian headings aligned with the Casino architecture
	H_SOUTH = 2.8065, -- Facing the Racetrack & Stage
	H_NORTH = 5.9481, -- Facing the Main Hall / Building wall
	H_EAST  = 4.3773, -- Facing East along the colonnade
	H_WEST  = 1.2357, -- Facing West toward Welcome Plaza & Valet
	-- Blip & main arrival reference
	BLIP_X = -152.0,
	BLIP_Y = 3112.0,
	BLIP_Z = 3.0,
	STREAM_RADIUS = 165.0,
	DESPAWN_RADIUS = 205.0,
	-- Verified Rockstar interior ID at the NW loading bay / back office (`(-150, 3150, 2.97)`)
	NW_INTERIOR_ID = 509953,
}

-- Pure math helper: transforms building-local (u_east, v_south, z_world, heading_offset_rad) to world coords
function CasinoCatalog.local_to_world(u_east: number, v_south: number, z: number, heading_rad: number): (number, number, number, number)
	local a = CasinoCatalog.ANCHOR
	local wx = a.ox + u_east * a.ex + v_south * a.sx
	local wy = a.oy + u_east * a.ey + v_south * a.sy
	local wh = heading_rad % (math.pi * 2.0)
	if wh < 0 then wh += math.pi * 2.0 end
	return wx, wy, z, wh
end

-- Binary-verified GTA VI 1.0.2.1 64-bit model hashes (extracted from live game catalog)
CasinoCatalog.MODELS = {
	props = {
		-- Pool / Billiards
		pool_table      = "0x85D0327384C390FC", -- vise-validate: model-hash (prop_am_pool_table_01a)
		pool_cue        = "0xCFFB5AC427DF0E09", -- vise-validate: model-hash (prop_am_pool_cue_01a)
		pool_triangle   = "0x85EA0589C407190C", -- vise-validate: model-hash (prop_am_pool_triangle_01a)
		-- Gaming Tables, Cards & Luxury Seating
		cards_a         = "0x8CF6F628FDF2E3E4", -- vise-validate: model-hash (prop_am_playing_cards_01a)
		cards_b         = "0xFC5EBA0B10AA1A2D", -- vise-validate: model-hash (prop_am_playing_cards_01b)
		cards_c         = "0x91FAA89478ED7733", -- vise-validate: model-hash (prop_am_playing_cards_02a)
		table_round     = "0xDAE726C30E14DD70", -- vise-validate: model-hash (prop_am_table_dining_10b — grand solid casino table)
		table_oval      = "0x2E56DDF776DC5088", -- vise-validate: model-hash (prop_am_table_dining_08a — grand solid mahogany table)
		table_long      = "0x2E56DDF776DC5088", -- vise-validate: model-hash (prop_am_table_dining_08a)
		table_vip       = "0xDAE726C30E14DD70", -- vise-validate: model-hash (prop_am_table_dining_10b)
		table_glass     = "0xB6721DC4F6FC0ACB", -- vise-validate: model-hash (prop_am_table_glass_01a)
		table_console   = "0xAA7035FFCBC8862B", -- vise-validate: model-hash (prop_am_table_console_02a)
		chair_ornate    = "0x1C77296938EBA2B6", -- vise-validate: model-hash (prop_am_chair_ornate_01a)
		chair_ornate_b  = "0xA99782F37054729C", -- vise-validate: model-hash (prop_am_chair_ornate_01b)
		chair_leather   = "0x1249C5D20C0E7757", -- vise-validate: model-hash (prop_am_chair_leather_02a)
		chair_arm       = "0xD797710DDCFE923B", -- vise-validate: model-hash (prop_am_chair_arm_10a)
		chair_modern    = "0x83C27E761D543041", -- vise-validate: model-hash (prop_am_chair_modern_01a)
		stool_gold      = "0x912DDD5B5C416A2D", -- vise-validate: model-hash (prop_am_chair_stool_10a)
		stool_bar       = "0xD751A2BCF06CAFCA", -- vise-validate: model-hash (prop_am_chair_stool_01a)
		sofa_vip_l      = "0xEA4DC5013CABA066", -- vise-validate: model-hash (prop_am_sofa_38a_l)
		sofa_vip_4s     = "0xC8353644AC9C37F4", -- vise-validate: model-hash (prop_am_sofa_39a_4s)
		-- Velvet Stanchions, Chandeliers, Decor, Counters & Slot Cabinets
		rope_gold       = "0xE5FE713520B499B4", -- vise-validate: model-hash (prop_am_barrier_rope_01a)
		rope_velvet     = "0x326DDC52DAE1DEF2", -- vise-validate: model-hash (prop_am_barrier_rope_02a)
		hostess_podium  = "0xAA7035FFCBC8862B", -- vise-validate: model-hash (prop_am_table_console_02a — 64-bit verified)
		menu_stand      = "0xB054222222DBFAC4", -- vise-validate: model-hash (prop_am_menu_stand_capriclub_01a)
		chandelier      = "0x3B2B52B8AB50E9AD", -- vise-validate: model-hash (prop_am_light_chandelier_01a)
		pendant_pool    = "0xE8525D149C8E7DD1", -- vise-validate: model-hash (prop_am_light_pendant_shade_03a)
		floor_lamp      = "0xF36FF3BC44C71648", -- vise-validate: model-hash (prop_am_light_floor_club_shade_02a)
		table_lamp      = "0xE25808A59FCF14CD", -- vise-validate: model-hash (prop_am_light_table_club_shade_01a)
		neon_cocktail   = "0x6A5596901FF3D2A2", -- vise-validate: model-hash (prop_am_sign_neon_cocktail_01a)
		neon_open       = "0xAC88A936B761992C", -- vise-validate: model-hash (prop_am_sign_neon_open_02a)
		sculpture_a     = "0x73D36601F1E0066B", -- vise-validate: model-hash (prop_am_art_sculpture_01a)
		sculpture_b     = "0x64349A41C7726FA1", -- vise-validate: model-hash (prop_am_art_sculpture_01b)
		counter_cage    = "0xFED38D3CAA6176B2", -- vise-validate: model-hash (prop_am_counter_retail_18a)
		counter_bar     = "0xE9D7301E41A7C8EF", -- vise-validate: model-hash (prop_am_counter_retail_08a)
		slot_kiosk      = "0xEB8D8D7BE6013EC5", -- vise-validate: model-hash (prop_am_tickets_kiosk_amloco_01a)
		slot_cabinet_a  = "0xEB8D8D7BE6013EC5", -- vise-validate: model-hash (prop_am_tickets_kiosk_amloco_01a — illuminated gaming kiosk)
		slot_cabinet_b  = "0xEB8D8D7BE6013EC5", -- vise-validate: model-hash (prop_am_tickets_kiosk_amloco_01a — illuminated gaming kiosk)
		tv_display      = "0xEE565D7A35A64654", -- vise-validate: model-hash (prop_am_tv_05a)
		-- Luxury Bar & Spirits
		bar_spirits_a   = "0xEDB1C2C240F20CC3", -- vise-validate: model-hash (prop_am_bar_display_spirits_01a)
		bar_spirits_b   = "0x3C96436133391438", -- vise-validate: model-hash (prop_am_bar_display_spirits_02a)
		bar_fridge      = "0x1867364B73ECF974", -- vise-validate: model-hash (prop_am_bar_fridge_01a)
		bar_ice         = "0x9A38DE8F1B3246F3", -- vise-validate: model-hash (prop_am_bar_ice_01a)
		bar_tap         = "0x631AAC6093191BA7", -- vise-validate: model-hash (prop_am_bar_pump_01a)
		glass_champagne = "0x3B200E17D685E073", -- vise-validate: model-hash (prop_am_glass_champagne_01a)
		glass_cocktail  = "0x61DC4BDC2388CEBC", -- vise-validate: model-hash (prop_am_glass_cocktail_01a)
		bottle_gin      = "0x8B3100346CD14AA1", -- vise-validate: model-hash (prop_am_gin_windsor_bottle_01c)
		-- Security, CCTV, Alarm, ATM, Safe, Vault & Cash Loot
		atm_bank        = "0x12A9C71EF5A236F6", -- vise-validate: model-hash (prop_am_atm_bankofliberty_01a)
		atm_generic     = "0xBE6C72B30FB3C7AD", -- vise-validate: model-hash (prop_am_atm_generic_01a)
		safe_large      = "0x5C5DD3FBE570FFE9", -- vise-validate: model-hash (prop_am_rob_safe_reinforced_large_01a)
		safe_medium     = "0x2801CE58677FBCA4", -- vise-validate: model-hash (prop_am_rob_safe_reinforced_medium_01a)
		alarm_silent    = "0x27BFB245D173436E", -- vise-validate: model-hash (prop_am_rob_alarm_silent_01a)
		alarm_sounder   = "0xEFA48E087555F2F0", -- vise-validate: model-hash (prop_am_alarm_sounder_01a)
		cctv_cam_a      = "0x0DBB54B0E7CB4895", -- vise-validate: model-hash (prop_am_cctv_camera_01a)
		cctv_cam_b      = "0xE3AE032C9DD1E87F", -- vise-validate: model-hash (prop_am_cctv_camera_02a)
		cctv_control    = "0x3825D7C90BFC1715", -- vise-validate: model-hash (prop_am_cctv_control_01b)
		cctv_monitor    = "0xA62AFEBC10F032C0", -- vise-validate: model-hash (prop_am_cctv_monitor_01a)
		keypad          = "0xB7CF00AA35C2846C", -- vise-validate: model-hash (prop_am_keypad_01a)
		fuse_box        = "0x67FE990479CBA4DA", -- vise-validate: model-hash (prop_am_fuse_box_01a)
		vault_door      = "0xA4D0AE69B1AADB32", -- vise-validate: model-hash (prop_am_door_bunker_01a_r)
		cash_pile       = "0xEFFFD54F1D2716A5", -- vise-validate: model-hash (prop_am_com_cash_pile_pocket_01a)
		cash_pile_big   = "0xA52EB6EE3D6D2989", -- vise-validate: model-hash (prop_am_com_cash_pile_pocket_02a)
		cash_strap      = "0x96CBFC2474941578", -- vise-validate: model-hash (prop_am_com_cash_strap_bagged_01a)
		cash_cassette   = "0x87F3B035A37F98A9", -- vise-validate: model-hash (prop_am_com_cash_cassette_01a)
		duffle_bag      = "0xCC8B2EC5037E818D", -- vise-validate: model-hash (prop_am_con_bag_player_duffle_01a)
		gold_coin       = "0xB5F9F3D6D3969248", -- vise-validate: model-hash (prop_am_ld_dis_goldcoin_01a)
		cash_cart       = "0x8EEF7C3D86C744D8", -- vise-validate: model-hash (prop_am_trolley_cart_01a)
		bank_display    = "0x88E17947D430D802", -- vise-validate: model-hash (prop_am_display_bank_01a)
	},
	peds = {
		teller_f        = "0x3E75EEB143493024", -- vise-validate: model-hash (s_f_x_aa_banktellerhigh_00)
		teller_m        = "0xD8FDA990E6DBF97A", -- vise-validate: model-hash (s_m_x_aa_banktellerhigh_00)
		bartender_f     = "0xAC97ADEDD3E53F90", -- vise-validate: model-hash (s_f_x_aa_barstaffformal_00)
		bartender_m     = "0xF1A4A15A3C5F920C", -- vise-validate: model-hash (s_m_x_aa_barstaffformal_00)
		dealer_f        = "0x5EF62E4B7D333744", -- vise-validate: model-hash (s_f_x_aa_hotelstafffrontdeskhigh_00)
		dealer_m        = "0xBE57B6A7B8E40B8C", -- vise-validate: model-hash (s_m_x_aa_hotelstafffrontdeskhigh_00)
		hostess_f       = "0x7EB8DC9C85E14433", -- vise-validate: model-hash (s_f_x_aa_restaurantstaffhostformal_00)
		pit_boss_m      = "0x7B6474B7364132A1", -- vise-validate: model-hash (s_m_x_aa_countryclubstaff_00)
		valet_m         = "0x47B9C46A2EA16FAD", -- vise-validate: model-hash (s_m_x_aa_hotelstaffvalet_00)
		concierge_m     = "0x2BB2B91B64B55801", -- vise-validate: model-hash (s_m_x_yh_yhotelstaffconcierge_00)
		bouncer_m       = "0xF63449A8E51DB6A3", -- vise-validate: model-hash (s_m_m_aa_bouncerhigh_00)
		security_m      = "0x416BE529F9324D33", -- vise-validate: model-hash (s_m_x_aa_privatesecurityhigh_00)
		security_f      = "0x1DB6838691F188B1", -- vise-validate: model-hash (s_f_x_aa_privatesecurityhighend_00)
		vault_guard_m   = "0x7A0560E1931C1ECE", -- vise-validate: model-hash (s_m_x_aa_securityguardbank_00)
		vip_sec_a       = "0x0CF7D6E42B585A9F", -- vise-validate: model-hash (g_m_m_penthouse_security_00)
		vip_sec_b       = "0xAFC1AF61FA615800", -- vise-validate: model-hash (g_m_m_penthouse_security_01)
		truck_driver    = "0x719B973E3C6E8792", -- vise-validate: model-hash (s_m_x_aa_armoredtruckdriver_00)
		truck_swat      = "0xE30935864A8FDB5A", -- vise-validate: model-hash (s_m_x_aa_armoredswat_00)
		-- Billionaires, Whales & Elegant Casino Guests
		whale_old_m     = "0x5E71AA00C46D8770", -- vise-validate: model-hash (a_m_x_aa_wealthyoldmoney_mixed_mixed_high_00)
		whale_old_f     = "0x9E64B8BEF9416991", -- vise-validate: model-hash (a_f_x_aa_wealthyoldmoney_mixed_mixed_high_00)
		corp_exec_m     = "0x37E46824DE0001A9", -- vise-validate: model-hash (a_m_m_aa_corporate_formal_mixed_high_00)
		corp_exec_f     = "0x05FE32FB3876D61D", -- vise-validate: model-hash (a_f_m_aa_corporate_formal_mixed_high_00)
		bigshot_m       = "0x32EDCFD0174003E8", -- vise-validate: model-hash (a_m_m_aa_bigshot_beachpop_mixed_high_00)
		club_eleg_m     = "0xC0234446BB032630", -- vise-validate: model-hash (a_m_x_aa_daywearcountryclubelegant_mixed_mixed_high_00)
		club_eleg_f     = "0x99639DB7E96597F0", -- vise-validate: model-hash (a_f_x_aa_daywearcountryclubelegant_mixed_mixed_high_00)
		art_tycoon_m    = "0x702D0B73C40FB133", -- vise-validate: model-hash (a_m_x_aa_artbuyer_mixed_mixed_high_00)
		art_tycoon_f    = "0x2AE01AB3BD591774", -- vise-validate: model-hash (a_f_x_aa_artbuyer_mixed_mixed_high_00)
		sugardaddy_m    = "0x69BE63292F881387", -- vise-validate: model-hash (a_m_o_aa_sugardaddy_mixed_mixed_high_00)
		socialite_f     = "0x46F6AEB31BF1C3B7", -- vise-validate: model-hash (a_f_y_aa_sugarbaby_nightlife_mixed_mid_00)
		nightlife_m     = "0xF404154F7CFDECAE", -- vise-validate: model-hash (a_m_y_aa_nightlife_casual_mixed_mid_00)
		nightlife_f     = "0x42F8BE656D5B90EA", -- vise-validate: model-hash (a_f_y_aa_nightlife_sexy_mixed_mid_00)
	},
	vehicles = {
		armored_truck   = "0xBD6121AD56729DC4", -- vise-validate: model-hash (stockade)
		windsor_drop    = "0xE35F4C932B2E9C3F", -- vise-validate: model-hash (windsor2)
		jubilee         = "0xDFEDAFE6AF0544CA", -- vise-validate: model-hash (jubilee)
		emerus          = "0x9132B1FA6B156C7C", -- vise-validate: model-hash (emerus)
	},
}

-- ============================================================================
-- Named Billionaires, High-Rollers & Pool Sharks (for Poker AI & Pool Wagering)
-- ============================================================================
export type OpponentDef = {
	id: string,
	name: string,
	title: string,
	tier: string, -- "public" | "executive" | "high_roller" | "billionaire" | "pool"
	ped_model: string,
	bankroll: number,
	aggression: number, -- 0.0..1.0
	bluff_rate: number, -- 0.0..1.0
	tightness: number,  -- 0.0..1.0 (higher = plays stronger hands only)
	tell: string,
	quip_win: string,
	quip_lose: string,
	quip_bluff: string,
}

CasinoCatalog.OPPONENTS = {
	-- Sovereign Billionaires' Table ($180M - $950M real bankrolls!)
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
	-- Pool Sharks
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

-- ============================================================================
-- Playable Casino Gaming Tables, Slot Machines, Pool Table & Luxury Bar
-- ============================================================================
export type TableDef = {
	id: string,
	label: string,
	game: string, -- "poker" | "blackjack" | "roulette" | "slots" | "craps" | "baccarat" | "pool"
	tier: string, -- "public" | "executive" | "vip" | "billionaire"
	zone: string, -- "lower" | "upper_vip" | "pool_parlor"
	u: number,    -- local East offset from ANCHOR
	v: number,    -- local South offset from ANCHOR
	z: number,    -- world floor Z
	dh: number,   -- heading offset relative to H_SOUTH
	min_bet: number,
	max_bet: number,
	small_blind: number?,
	big_blind: number?,
	min_buyin: number?,
	max_buyin: number?,
	theme: string?, -- for slots ("sunset777" | "leonida_gold" | "diamond_vault") or roulette ("european" | "american")
	dealer_model: string?,
	opponents: { string }?,
}

CasinoCatalog.TABLES = {
	-- ========== ZONE B: GROUND-LEVEL COVERED MAIN CASINO CONCOURSE (z = 2.92m) ==========
	-- Verified live: v = +1.8 sits cleanly along the sheltered Arcade storefront; v = +5.4 centers the wide flat promenade!
	-- 8 Playable Luxury Slot Machine Kiosks (West Concourse, u = -34..-18.6, v = +4.0 — 100% clear of pillars!)
	{ id = "slot_1", label = "Vice Sunset 777 Slots ($10–$5,000)", game = "slots", tier = "public", zone = "lower",
		u = -34.0, v = 4.0, z = 2.92, dh = 0.0, min_bet = 10, max_bet = 5000, theme = "sunset777" },
	{ id = "slot_2", label = "Vice Sunset 777 Slots ($10–$5,000)", game = "slots", tier = "public", zone = "lower",
		u = -31.8, v = 4.0, z = 2.92, dh = 0.0, min_bet = 10, max_bet = 5000, theme = "sunset777" },
	{ id = "slot_3", label = "Leonida Gold Megaways ($50–$25,000)", game = "slots", tier = "public", zone = "lower",
		u = -29.6, v = 4.0, z = 2.92, dh = 0.0, min_bet = 50, max_bet = 25000, theme = "leonida_gold" },
	{ id = "slot_4", label = "Leonida Gold Megaways ($50–$25,000)", game = "slots", tier = "public", zone = "lower",
		u = -27.4, v = 4.0, z = 2.92, dh = 0.0, min_bet = 50, max_bet = 25000, theme = "leonida_gold" },
	{ id = "slot_5", label = "Vice Sunset 777 Progressive ($100–$50,000)", game = "slots", tier = "executive", zone = "lower",
		u = -25.2, v = 4.0, z = 2.92, dh = 0.0, min_bet = 100, max_bet = 50000, theme = "sunset777" },
	{ id = "slot_6", label = "Leonida Gold Progressive ($250–$100,000)", game = "slots", tier = "executive", zone = "lower",
		u = -23.0, v = 4.0, z = 2.92, dh = 0.0, min_bet = 250, max_bet = 100000, theme = "leonida_gold" },
	{ id = "slot_7", label = "Billionaire Diamond Vault ($5,000–$500,000)", game = "slots", tier = "vip", zone = "lower",
		u = -20.8, v = 4.0, z = 2.92, dh = 0.0, min_bet = 5000, max_bet = 500000, theme = "diamond_vault" },
	{ id = "slot_8", label = "Billionaire Diamond Vault ($10,000–$1,000,000)", game = "slots", tier = "vip", zone = "lower",
		u = -18.6, v = 4.0, z = 2.92, dh = 0.0, min_bet = 10000, max_bet = 1000000, theme = "diamond_vault" },

	-- Main Table Games Pit (Center Covered Concourse, u = -12..+17, v = +5.2 — 100% clear of glass storefronts!)
	{ id = "bj_public", label = "Classic Blackjack ($50–$5,000)", game = "blackjack", tier = "public", zone = "lower",
		u = -11.5, v = 5.2, z = 2.92, dh = 0.0, min_bet = 50, max_bet = 5000,
		dealer_model = CasinoCatalog.MODELS.peds.dealer_f },
	{ id = "bj_exec", label = "Executive Blackjack ($1,000–$50,000)", game = "blackjack", tier = "executive", zone = "lower",
		u = -4.5, v = 5.2, z = 2.92, dh = 0.0, min_bet = 1000, max_bet = 50000,
		dealer_model = CasinoCatalog.MODELS.peds.dealer_m },
	{ id = "roulette_eu", label = "European Roulette ($25–$100,000)", game = "roulette", tier = "public", zone = "lower",
		u = 2.5, v = 5.2, z = 2.92, dh = 0.0, min_bet = 25, max_bet = 100000, theme = "european",
		dealer_model = CasinoCatalog.MODELS.peds.dealer_f },
	{ id = "craps_main", label = "Vice City Craps ($50–$100,000)", game = "craps", tier = "public", zone = "lower",
		u = 9.8, v = 5.2, z = 2.92, dh = 0.0, min_bet = 50, max_bet = 100000,
		dealer_model = CasinoCatalog.MODELS.peds.pit_boss_m },
	{ id = "baccarat_main", label = "Punto Banco Baccarat ($100–$250,000)", game = "baccarat", tier = "executive", zone = "lower",
		u = 17.0, v = 5.2, z = 2.92, dh = 0.0, min_bet = 100, max_bet = 250000,
		dealer_model = CasinoCatalog.MODELS.peds.dealer_m },

	-- Main Poker Pit (Public & Executive Texas Hold'em — RDR2-Grade!)
	{ id = "poker_public", label = "Texas Hold'em — Vice Palms ($50/$100)", game = "poker", tier = "public", zone = "lower",
		u = 23.5, v = 5.2, z = 2.92, dh = 0.0, min_bet = 100, max_bet = 25000,
		small_blind = 50, big_blind = 100, min_buyin = 2500, max_buyin = 25000,
		dealer_model = CasinoCatalog.MODELS.peds.dealer_f,
		opponents = { "bobby", "sofia", "ray" } },
	{ id = "poker_exec", label = "Texas Hold'em — Emerald Club ($2.5K/$5K)", game = "poker", tier = "executive", zone = "lower",
		u = 30.5, v = 5.2, z = 2.92, dh = 0.0, min_bet = 5000, max_bet = 1000000,
		small_blind = 2500, big_blind = 5000, min_buyin = 100000, max_buyin = 1000000,
		dealer_model = CasinoCatalog.MODELS.peds.dealer_m,
		opponents = { "ray", "sofia", "dante", "chloe" } },

	-- Billiards & Wagered 8-Ball Pool Parlor (East Shaded Porch Alcove, u = 37.0, v = +5.4 — clear of driveway!)
	{ id = "pool_wager", label = "8-Ball Pool — High-Stakes Wagering ($500–$500K)", game = "pool", tier = "public", zone = "pool_parlor",
		u = 37.0, v = 5.4, z = 2.92, dh = 1.5708, min_bet = 500, max_bet = 500000,
		dealer_model = CasinoCatalog.MODELS.peds.bigshot_m,
		opponents = { "shark_rico", "shark_elena" } },

	-- ========== ZONE C: UPPER COVERED VIP PROMENADE & BILLIONAIRE SALON (z = 8.17m) ==========
	-- Verified live: v = +5.2 sits dead-flat on the shaded upper promenade in front of the purple bleachers!
	{ id = "vip_blackjack", label = "VIP High-Limit Blackjack ($25K–$5M)", game = "blackjack", tier = "vip", zone = "upper_vip",
		u = -34.0, v = 5.2, z = 8.17, dh = 0.0, min_bet = 25000, max_bet = 5000000,
		dealer_model = CasinoCatalog.MODELS.peds.dealer_f },
	{ id = "vip_roulette", label = "VIP Sovereign Roulette ($10K–$2M)", game = "roulette", tier = "vip", zone = "upper_vip",
		u = -27.5, v = 5.2, z = 8.17, dh = 0.0, min_bet = 10000, max_bet = 2000000, theme = "european",
		dealer_model = CasinoCatalog.MODELS.peds.dealer_m },
	{ id = "vip_baccarat", label = "VIP Whale Baccarat ($50K–$10M)", game = "baccarat", tier = "vip", zone = "upper_vip",
		u = -21.0, v = 5.2, z = 8.17, dh = 0.0, min_bet = 50000, max_bet = 10000000,
		dealer_model = CasinoCatalog.MODELS.peds.dealer_f },
	{ id = "poker_highroller", label = "VIP High-Roller Texas Hold'em ($50K/$100K)", game = "poker", tier = "vip", zone = "upper_vip",
		u = -13.5, v = 5.2, z = 8.17, dh = 0.0, min_bet = 100000, max_bet = 25000000,
		small_blind = 50000, big_blind = 100000, min_buyin = 2500000, max_buyin = 25000000,
		dealer_model = CasinoCatalog.MODELS.peds.pit_boss_m,
		opponents = { "dante", "chloe", "isabella", "marcus" } },
	{ id = "poker_billionaire", label = "THE SOVEREIGN BILLIONAIRES' POKER ($500K/$1M)", game = "poker", tier = "billionaire", zone = "upper_vip",
		u = -41.5, v = 5.2, z = 8.17, dh = 0.0, min_bet = 1000000, max_bet = 250000000,
		small_blind = 500000, big_blind = 1000000, min_buyin = 10000000, max_buyin = 250000000,
		dealer_model = CasinoCatalog.MODELS.peds.concierge_m,
		opponents = { "tariq", "victor", "helena", "marcus", "isabella" } },
}

-- ============================================================================
-- Luxury Bar Menu (Upper Promenade Built-In Bar & Ground Terrace)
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
	-- Built-in Rockstar upper promenade bar (verified live on the flat wood deck!) + ground terrace cocktail bar
	upper = { x = -114.2, y = 3032.4, z = 8.17, h = 2.81 },
	lower = { u = -15.5, v = 8.4, z = 2.92, dh = 3.14159 },
	drinks = {
		{ id = "vice_sunset",   name = "Vice Sunset Cocktail",           price = 35,   drunk_add = 0.14, heal = 12, desc = "Aged rum, blood orange, and hibiscus mist." },
		{ id = "espresso_mart", name = "Leonida Espresso Martini",       price = 50,   drunk_add = 0.12, heal = 18, desc = "Cold-brew cafecito shaken with top-shelf vodka." },
		{ id = "single_malt",   name = "Macallan 30-Year Single Malt",   price = 250,  drunk_add = 0.22, heal = 25, desc = "Neat over hand-carved crystal ice." },
		{ id = "dom_champagne", name = "Dom Sovereign Vintage Flute",    price = 600,  drunk_add = 0.24, heal = 35, desc = "Chilled grand cru poured tableside." },
		{ id = "gold_tequila",  name = "Casa Del Oro Reserve Tequila",   price = 1200, drunk_add = 0.28, heal = 40, desc = "Extra anejo aged in French oak casks." },
		{ id = "billionaire",   name = "1974 Sovereign Champagne Bottle",price = 5000, drunk_add = 0.42, heal = 65, desc = "VIP bottle service celebrated across the entire floor." },
	} :: { DrinkDef },
}

-- ============================================================================
-- Zone D: Cashier Cage, ATMs, CCTV Cameras, Alarm Panel, Safe, Vault & Armored Truck Route
-- ============================================================================
CasinoCatalog.SECURITY = {
	-- Cashier Cage (West Arcade Entry — buy/sell chips OR rob cashier drawers!)
	cashier_cage = {
		x = -148.5, y = 3098.0, z = 2.94, h = 1.24,
		loot_min = 25000, loot_max = 95000,
	},
	-- 2 Physical Bank-of-Liberty ATMs under the West Welcome Porte-Cochère (usable AND robbable!)
	atms = {
		{ id = "atm_welcome_1", x = -147.2, y = 3117.5, z = 2.94, h = 4.38, loot_min = 14000, loot_max = 38000 },
		{ id = "atm_welcome_2", x = -148.6, y = 3113.5, z = 2.94, h = 4.38, loot_min = 14000, loot_max = 38000 },
	},
	-- Security Operations & Alarm Breaker Terminal (tucked cleanly along NW service wall apron — clear of parking lane!)
	security_room = {
		x = -141.4, y = 3151.6, z = 2.96, h = 5.95,
		alarm_panel = { x = -140.2, y = 3151.2, z = 2.96, h = 5.95 },
		fuse_box    = { x = -142.8, y = 3152.0, z = 2.96, h = 5.95 },
	},
	-- Reinforced Manager's Safe (tucked flush along NW concrete curb!)
	manager_safe = {
		x = -139.2, y = 3152.4, z = 2.96, h = 5.95,
		loot_min = 180000, loot_max = 450000,
	},
	-- Armored Casino Cash Vault (tucked cleanly along NW concrete bay edge facing Stockade truck!)
	vault = {
		x = -146.2, y = 3154.0, z = 2.96, h = 5.95,
		keypad_x = -144.4, keypad_y = 3153.6, keypad_z = 2.96,
		loot_min = 1800000, loot_max = 4800000,
		grace_window_sec = 75.0,
	},
	-- 6 Live Sweeping CCTV Cameras covering every entrance, gaming floor, cage, VIP salon, and vault bay
	cameras = {
		{ id = "cam_welcome",  label = "Welcome Porte-Cochere", x = -153.5, y = 3110.0, z = 6.2, heading = 1.24, range = 18.0, fov_deg = 70.0 },
		{ id = "cam_cage",     label = "Cashier Cage",          x = -146.5, y = 3099.5, z = 5.8, heading = 1.60, range = 16.0, fov_deg = 75.0 },
		{ id = "cam_floor_w",  label = "Slots & Main Pit",      x = -132.0, y = 3042.5, z = 5.6, heading = 2.81, range = 20.0, fov_deg = 75.0 },
		{ id = "cam_floor_e",  label = "Poker & Pool Wing",     x = -96.0,  y = 3030.0, z = 5.6, heading = 2.81, range = 20.0, fov_deg = 75.0 },
		{ id = "cam_vip",      label = "VIP Billionaire Salon", x = -152.0, y = 3051.5, z = 11.4, heading = 4.20, range = 18.0, fov_deg = 75.0 },
		{ id = "cam_vault",    label = "Vault Loading Bay",     x = -152.5, y = 3151.5, z = 5.8, heading = 5.95, range = 18.0, fov_deg = 80.0 },
	},
	-- Live Scheduled Armored Truck (`stockade`) Route linking Lombank Bayside <-> Fleeca Downtown <-> Vice City Casino Vault Bay!
	armored_truck_route = {
		cycle_seconds = 420.0,   -- Full bank-to-casino convoy rotation every 7 minutes
		dock_dwell_seconds = 90.0, -- Truck stops at Vice City Casino Loading Bay for 90s while guards unload cash cassettes!
		loot_min = 280000,
		loot_max = 750000,
		stops = {
			{ id = "casino_bay",      name = "Vice City Casino Vault Bay", x = -158.0, y = 3164.0, z = 3.0, h = 2.81 },
			{ id = "casino_exit",     name = "Casino Blvd Driveway",       x = -88.0,  y = 3205.0, z = 3.2, h = 4.40 },
			{ id = "lombank_bayside", name = "Lombank - Bayside",          x = -352.0, y = 1625.0, z = 3.0, h = 0.00 },
			{ id = "fleeca_downtown", name = "Fleeca - Downtown",          x = -716.0, y = -172.0, z = 3.1, h = 1.57 },
		},
	},
	-- Heavy Armed Casino Security Guard Posts (escalate hard during robbery!)
	guard_posts = {
		{ id = "guard_welcome_l", x = -150.5, y = 3114.5, z = 2.94, h = 1.24, model = CasinoCatalog.MODELS.peds.bouncer_m,    role = "bouncer" },
		{ id = "guard_welcome_r", x = -151.5, y = 3108.5, z = 2.94, h = 1.24, model = CasinoCatalog.MODELS.peds.security_m,   role = "security" },
		{ id = "guard_cage",      x = -146.5, y = 3095.5, z = 2.94, h = 1.24, model = CasinoCatalog.MODELS.peds.vault_guard_m, role = "cage_guard" },
		{ id = "guard_floor",     x = -114.0, y = 3035.0, z = 2.92, h = 2.81, model = CasinoCatalog.MODELS.peds.security_f,   role = "floor_patrol" },
		{ id = "guard_vip_rope",  x = -159.5, y = 3054.2, z = 8.17, h = 4.38, model = CasinoCatalog.MODELS.peds.vip_sec_a,    role = "vip_guard" },
		{ id = "guard_vault_1",   x = -147.8, y = 3151.5, z = 2.96, h = 5.95, model = CasinoCatalog.MODELS.peds.vip_sec_b,    role = "vault_heavy" },
		{ id = "guard_vault_2",   x = -153.0, y = 3152.0, z = 2.96, h = 5.95, model = CasinoCatalog.MODELS.peds.truck_swat,   role = "vault_heavy" },
	},
}

function CasinoCatalog.get_opponent(id: string): OpponentDef?
	for _, op in ipairs(CasinoCatalog.OPPONENTS) do
		if op.id == id then return op end
	end
	return nil
end

function CasinoCatalog.get_table(id: string): TableDef?
	for _, t in ipairs(CasinoCatalog.TABLES) do
		if t.id == id then return t end
	end
	return nil
end

return CasinoCatalog
