--!strict
-- Leonida 6-Player Co-Op Narrative Crew Roster & Character Catalog (`scripts/lib/leonida_coop_roster.luau`)
--
-- Pure data catalog for narrative-coherent playable Co-Op characters (up to 6 players in one host world).
-- Every ped model hash is binary-verified from GTA VI 1.0.2.1 `packs/base/data/metapeds.zmt`,
-- `character_kits_streamed.rpf/*.zkit`, and `catalog.db`:
--   * GTA VI 1.0.2.1 unifies all story characters inside `metapeds.zmt` (no separate `ig_*`/`sp_*` split):
--     each story companion (`cs_cal`, `cs_brian_heder`, `cs_tyrone_russo`, `cs_drequan`, `cs_boobie_ike`,
--     `cs_nastydimez_baelux`, `cs_nastydimez_roxyrashad`, `cs_raul`) shares the exact same full gameplay
--     biped skeleton (`43803930f036c164` male / `b7339b00658b88c9` female) and gameplay locomotion clip set
--     (`0xC1D51AF7`) as standard freeroam peds, plus a verified `fallback_model` if a kit fails to stream.
--   * Characters unlock organically based on host story stage:
--     `0` = prologue (Keys / Act 1), `1` = midgame (Vice City / Act 2),
--     `2` = endgame (Late Story / Act 3), `3` = epilogue (Post-Campaign).
--   * Per PH-13, Lucia (`persist_ledger = false`) is excluded from separate per-host-world guest ledger storage.

local Roster = {}

export type CrewChar = {
	id: string,
	name: string,
	model: string,
	fallback_model: string,
	perschar_hash: number?,
	role: string,
	bio: string,
	min_story_stage: number,
	is_protagonist: boolean,
	persist_ledger: boolean,
	starting_buckme: number,
}

Roster.CHARACTERS = {
	{
		id = "jason",
		name = "Jason Duval",
		model = "0xFBF1DAE41545B75D", -- vise-validate: model-hash (player_story000_01 / Jason — verified metapeds.zmt)
		fallback_model = "0xFBF1DAE41545B75D", -- vise-validate: model-hash
		perschar_hash = 0x072B3FF4,
		role = "Co-Protagonist (Available when Host plays Lucia)",
		bio = "Ex-military Keys runner & wheelman. Tags alongside Lucia across all Leonida jobs and robberies.",
		min_story_stage = 0,
		is_protagonist = true,
		persist_ledger = true,
		starting_buckme = 25000,
	},
	{
		id = "lucia",
		name = "Lucia Caminos",
		model = "0x6B13B6B43F959856", -- vise-validate: model-hash (player_story000_00 / Lucia — verified metapeds.zmt)
		fallback_model = "0x6B13B6B43F959856", -- vise-validate: model-hash
		perschar_hash = 0xD058819F,
		role = "Co-Protagonist (Available when Host plays Jason)",
		bio = "Sharp, fearless fighter from Liberty City. Rides shotgun with Jason across every score.",
		min_story_stage = 0,
		is_protagonist = true,
		persist_ledger = false, -- PH-13: Lucia does not maintain a separate guest ledger
		starting_buckme = 0,
	},
	{
		id = "cal",
		name = "Cal Hampton",
		model = "0x78B26FDE46360CD8", -- vise-validate: model-hash (cs_cal — verified metapeds.zmt + cs_cal.zkit)
		fallback_model = "0xCFEB96B30B150631", -- vise-validate: model-hash (a_m_x_aa_criminalrural_casual_mixed_mid_00)
		role = "Keys Wingman & Comms Specialist",
		bio = "Jason's loyal Keys buddy — tracks Coast Guard channels, runs lookout, and holds down his own BuckMe stash.",
		min_story_stage = 0,
		is_protagonist = false,
		persist_ledger = true,
		starting_buckme = 25000,
	},
	{
		id = "brian",
		name = "Brian Heder",
		model = "0xB6912A80ED6C91A8", -- vise-validate: model-hash (cs_brian_heder — verified metapeds.zmt + cs_brian_heder.zkit)
		fallback_model = "0xAA79F347A9714369", -- vise-validate: model-hash (a_m_x_aa_genpopfishing_casual_mixed_high_00)
		role = "Keys Boatyard Boss & Smuggler",
		bio = "Old-school Keys runner who knows every dock, drop-off, and backroad in Leonida.",
		min_story_stage = 0,
		is_protagonist = false,
		persist_ledger = true,
		starting_buckme = 65000,
	},
	{
		id = "tyrone",
		name = "Tyrone Russo",
		model = "0x62052CE2A2E08B1C", -- vise-validate: model-hash (cs_tyrone_russo — verified metapeds.zmt + cs_tyrone_russo.zkit)
		fallback_model = "0xF469F100A0C99134", -- vise-validate: model-hash (a_m_x_aa_criminalcity_casual_mixed_mid_00)
		role = "Street Connect & Heavy Muscle",
		bio = "Vice City street operator ready to back up Jason & Lucia on armed heists and turf runs.",
		min_story_stage = 0,
		is_protagonist = false,
		persist_ledger = true,
		starting_buckme = 35000,
	},
	{
		id = "drequan",
		name = "Dre'Quan Priest",
		model = "0x7BECE0542858499B", -- vise-validate: model-hash (cs_drequan — verified metapeds.zmt + cs_drequan.zkit)
		fallback_model = "0x5811C7659F82FBAB", -- vise-validate: model-hash (a_m_x_aa_hiphop_nightlife_mixed_mid_00)
		role = "Only Raw Records Hustler",
		bio = "Ambitious Vice City promoter turning street scores into studio empire cash.",
		min_story_stage = 1,
		is_protagonist = false,
		persist_ledger = true,
		starting_buckme = 45000,
	},
	{
		id = "boobie",
		name = "Boobie Ike",
		model = "0x1AC332332A7E7C3F", -- vise-validate: model-hash (cs_boobie_ike — verified metapeds.zmt + cs_boobie_ike.zkit)
		fallback_model = "0xA734059CD72503F9", -- vise-validate: model-hash (a_m_x_aa_altfashion_nightlife_mixed_high_00)
		role = "Vice City Nightlife & Realty Mogul",
		bio = "Vice City legend owning clubs, real estate & recording studios — brings serious capital to any crew.",
		min_story_stage = 1,
		is_protagonist = false,
		persist_ledger = true,
		starting_buckme = 120000,
	},
	{
		id = "baeluxe",
		name = "Bae-Luxe (Real Dimez)",
		model = "0x83B2F7D66155D398", -- vise-validate: model-hash (cs_nastydimez_baelux — verified metapeds.zmt + zkit)
		fallback_model = "0xD7BEF0BF9AEDC957", -- vise-validate: model-hash (a_f_x_aa_hiphop_nightlife_mixed_mid_00)
		role = "Real Dimez Rapper & Street Hustler",
		bio = "Half of Vice City duo Real Dimez — sharp tongue, heavy clout, and fearless in Vice City nightlife.",
		min_story_stage = 1,
		is_protagonist = false,
		persist_ledger = true,
		starting_buckme = 55000,
	},
	{
		id = "roxy",
		name = "Roxy (Real Dimez)",
		model = "0x607D06DA3E308A2C", -- vise-validate: model-hash (cs_nastydimez_roxyrashad — verified metapeds.zmt + zkit)
		fallback_model = "0x2511F824A75AF21E", -- vise-validate: model-hash (a_f_x_aa_promotergirl_nightlife_mixed_mid_00)
		role = "Real Dimez Partner & Getaway Ace",
		bio = "Viral Leonida star and street-smart operator rolling with Dre'Quan and Only Raw Records.",
		min_story_stage = 1,
		is_protagonist = false,
		persist_ledger = true,
		starting_buckme = 55000,
	},
	{
		id = "raul",
		name = "Raul Bautista",
		model = "0x0520920FDF951443", -- vise-validate: model-hash (cs_raul — verified metapeds.zmt + cs_raul.zkit)
		fallback_model = "0xBDA922EA28C10A17", -- vise-validate: model-hash (a_m_x_aa_criminalcitycrime_casual_mixed_mid_00)
		role = "Veteran Bank Heist Specialist",
		bio = "Seasoned high-stakes bank robber — calm under fire when vaults and armored trucks go hot.",
		min_story_stage = 2,
		is_protagonist = false,
		persist_ledger = true,
		starting_buckme = 85000,
	},
} :: { CrewChar }

-- Primary one-tap quick texts (8 rows so composer menu stays <= 12 rows)
Roster.QUICK_TEXTS = {
	"On my way to your GPS!",
	"Grab a fast car — hitting the bank/casino now.",
	"Cops on me! Need backup!",
	"Meet me at Ocean Beach.",
	"Sending you BuckMe cash right now.",
	"Check out this spot — follow me.",
	"Ready for a mission whenever you are, Host.",
	"Let's hit the Vice City Casino!",
}

-- Secondary page of one-tap controller quick replies (<= 9 rows)
Roster.EXTRA_QUICK_TEXTS = {
	"Hop in my ride!",
	"Hold on — swapping cars at my garage.",
	"Answer your phone, calling you now!",
	"I'm outside the Y Hotel lobby.",
	"Meet at VCIA runway — grabbing a jet.",
	"Watch my back while I crack the safe.",
	"Can you wire me some BuckMe?",
	"Wait up, almost there!",
	"Good score! Splitting the take now.",
}

-- Composable phrase packs for controller custom-text builder (each <= 8 rows)
Roster.PHRASE_PACKS = {
	actions = {
		"On my way",
		"Wait for me",
		"Follow me",
		"Need backup",
		"Hop in",
		"Call me",
		"Watch out",
		"Ready now",
	},
	locations = {
		"at Ocean Beach",
		"at Vice City Casino",
		"at Y Hotel",
		"at Vice Dock",
		"at VCIA Airport",
		"at the Keys",
		"at Gellhorn",
		"at my safehouse",
	},
	crew = {
		"— cops are hot!",
		"— bring guns.",
		"— bring a fast car.",
		"— sending BuckMe!",
		"— need cash!",
		"— starting a job.",
		"— hitting the vault.",
		"— check GPS!",
	},
}

-- Canonical host story stages (`PH-12`: auto-detected from `vicefix:story_progress` & progression natives)
Roster.STORY_STAGES = {
	[0] = { key = "prologue", label = "Prologue (Keys / Act 1)" },
	[1] = { key = "midgame",  label = "Midgame (Vice City / Act 2)" },
	[2] = { key = "endgame",  label = "Endgame (Late Story / Act 3)" },
	[3] = { key = "epilogue", label = "Epilogue (Post-Campaign)" },
}

-- Controller D-Pad free-text composer character groups (`PH-17`: every submenu strictly <= 12 rows!)
Roster.CHAR_GROUPS = {
	{ id = "af",  label = "Letters A – F",       chars = { "A", "B", "C", "D", "E", "F" } },
	{ id = "gl",  label = "Letters G – L",       chars = { "G", "H", "I", "J", "K", "L" } },
	{ id = "mr",  label = "Letters M – R",       chars = { "M", "N", "O", "P", "Q", "R" } },
	{ id = "sz",  label = "Letters S – Z",       chars = { "S", "T", "U", "V", "W", "X", "Y", "Z" } },
	{ id = "num", label = "Numbers 0 – 9",       chars = { "0", "1", "2", "3", "4", "5", "6", "7", "8", "9" } },
	{ id = "sym", label = "Punctuation ! ? . :", chars = { "!", "?", ".", ",", "-", ":", "$", "/" } },
}

function Roster.stage_name(stage: number): string
	local info = Roster.STORY_STAGES[math.clamp(math.floor(stage), 0, 3)]
	return if info ~= nil then info.key else "midgame"
end

function Roster.stage_label(stage: number): string
	local info = Roster.STORY_STAGES[math.clamp(math.floor(stage), 0, 3)]
	return if info ~= nil then info.label else "Midgame (Vice City / Act 2)"
end

function Roster.stage_from_name(name: string): number?
	local lo = string.lower(name)
	for idx, info in pairs(Roster.STORY_STAGES) do
		if info.key == lo then return idx end
	end
	return nil
end

function Roster.get(id: string): CrewChar?
	for _, c in ipairs(Roster.CHARACTERS) do
		if c.id == id then return c end
	end
	return nil
end

function Roster.available_for_stage(story_stage: number, host_char: string): { CrewChar }
	local out: { CrewChar } = {}
	for _, c in ipairs(Roster.CHARACTERS) do
		if story_stage >= c.min_story_stage and c.id ~= host_char then
			table.insert(out, c)
		end
	end
	return out
end

return Roster
