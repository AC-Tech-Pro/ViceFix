--!strict
-- Leonida 6-Player Co-Op Narrative Crew Roster & Character Catalog (`scripts/lib/leonida_coop_roster.luau`)
--
-- Pure data catalog for narrative-coherent playable Co-Op characters (up to 6 players in one host world).
-- Every ped model hash is binary-verified from GTA VI 1.0.2.1 RPF9 archives (`catalog.db`).
-- Characters unlock organically based on host story stage (`0` = Keys/Act 1, `1` = Vice City/Act 2, `2` = Late Story).

local Roster = {}

export type CrewChar = {
	id: string,
	name: string,
	model: string,
	role: string,
	bio: string,
	min_story_stage: number,
	is_protagonist: boolean,
	starting_buckme: number,
}

Roster.CHARACTERS = {
	{
		id = "jason",
		name = "Jason Duval",
		model = "0xC2EF4E3028B7EF11", -- vise-validate: model-hash
		role = "Co-Protagonist (Available when Host plays Lucia)",
		bio = "Ex-military Keys runner & wheelman. Tags alongside Lucia across all Leonida jobs and robberies.",
		min_story_stage = 0,
		is_protagonist = true,
		starting_buckme = 0, -- uses host world protagonist ledger
	},
	{
		id = "lucia",
		name = "Lucia Caminos",
		model = "0x0D55AC9A19F4487A", -- vise-validate: model-hash
		role = "Co-Protagonist (Available when Host plays Jason)",
		bio = "Sharp, fearless fighter from Liberty City. Rides shotgun with Jason across every score.",
		min_story_stage = 0,
		is_protagonist = true,
		starting_buckme = 0, -- uses host world protagonist ledger
	},
	{
		id = "cal",
		name = "Cal Hampton",
		model = "0xCFEB96B30B150631", -- vise-validate: model-hash (a_m_x_aa_criminalrural_casual_mixed_mid_00 — freeroam-safe Keys runner)
		role = "Keys Wingman & Comms Specialist",
		bio = "Jason's loyal Keys buddy — tracks Coast Guard channels, runs lookout, and holds down his own BuckMe stash.",
		min_story_stage = 0,
		is_protagonist = false,
		starting_buckme = 25000,
	},
	{
		id = "brian",
		name = "Brian Heder",
		model = "0xAA79F347A9714369", -- vise-validate: model-hash (a_m_x_aa_genpopfishing_casual_mixed_high_00 — freeroam-safe boatyard boss)
		role = "Keys Boatyard Boss & Smuggler",
		bio = "Old-school Keys runner who knows every dock, drop-off, and backroad in Leonida.",
		min_story_stage = 0,
		is_protagonist = false,
		starting_buckme = 65000,
	},
	{
		id = "tyrone",
		name = "Tyrone Russo",
		model = "0xF469F100A0C99134", -- vise-validate: model-hash (a_m_x_aa_criminalcity_casual_mixed_mid_00 — freeroam-safe street operator)
		role = "Street Connect & Heavy Muscle",
		bio = "Vice City street operator ready to back up Jason & Lucia on armed heists and turf runs.",
		min_story_stage = 0,
		is_protagonist = false,
		starting_buckme = 35000,
	},
	{
		id = "drequan",
		name = "Dre'Quan Priest",
		model = "0x5811C7659F82FBAB", -- vise-validate: model-hash (a_m_x_aa_hiphop_nightlife_mixed_mid_00 — freeroam-safe Vice promoter)
		role = "Only Raw Records Hustler",
		bio = "Ambitious Vice City promoter turning street scores into studio empire cash.",
		min_story_stage = 1,
		is_protagonist = false,
		starting_buckme = 45000,
	},
	{
		id = "boobie",
		name = "Boobie Ike",
		model = "0xA734059CD72503F9", -- vise-validate: model-hash (a_m_x_aa_altfashion_nightlife_mixed_high_00 — freeroam-safe nightlife mogul)
		role = "Vice City Nightlife & Realty Mogul",
		bio = "Vice City legend owning clubs, real estate & recording studios — brings serious capital to any crew.",
		min_story_stage = 1,
		is_protagonist = false,
		starting_buckme = 120000,
	},
	{
		id = "raul",
		name = "Raul Bautista",
		model = "0xBDA922EA28C10A17", -- vise-validate: model-hash (a_m_x_aa_criminalcitycrime_casual_mixed_mid_00 — freeroam-safe heist specialist)
		role = "Veteran Bank Heist Specialist",
		bio = "Seasoned high-stakes bank robber — calm under fire when vaults and armored trucks go hot.",
		min_story_stage = 1,
		is_protagonist = false,
		starting_buckme = 85000,
	},
} :: { CrewChar }

-- Quick controller text templates + full A-Z typing composer support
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
