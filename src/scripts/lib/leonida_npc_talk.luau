--!strict
-- Leonida Living NPC Voices, Multi-Beat Stories, Existing World NPC Adoption & Contextual Venues v3.0
-- (`scripts/lib/leonida_npc_talk.luau`)
--
-- Features:
--   1. NATIVE GTA VI VOICES FIRST ("native_first") with Rockstar viseme lip-sync + speech gestures
--   2. MULTI-BEAT STORY SEQUENCER (`Talk.play_conversation`) for deep, rotating NPC lore & dialogue (R2)
--   3. EXISTING AMBIENT/SCENARIO WORLD NPC ADOPTION (`Talk.find_existing_venue_npc`) so real in-world
--      hotel receptionists and venue staff handle dealings directly when present instead of spawning clones (R8)
--   4. BUILT IN-WORLD CONTEXTUAL ENVIRONMENTS (`Talk.ensure_venue_props` / `Talk.release_venue_props`)
--      streaming grounded GTA VI 1.0.2.1 desks, counters, office chairs, laptops, monitors, phones &
--      outdoor shade gazebos for every outdoor venue so every NPC belongs natively to the world (R8 + R16)!

local World = require("world_helpers")
local Cleanup = require("leonida_cleanup")
local Protagonist = require("leonida_protagonist")

local Talk = {}

local NO_ENTITY = string.rep("\0", 16)

-- Live-verified GTA VI 1.0.2.1 NPC & Animal scenarios (from data.rpf/data/scenario/info/*.zmt)
Talk.SCENARIOS = {
	SHOPKEEPER      = 0x2380A8BF, -- stand_shopkeeper
	CLIPBOARD       = 0xD5BA327D, -- stand_clipboard_inventory
	TABLET          = 0x671519D0, -- stand_tablet
	COUNTER         = 0x42F05C9B, -- stand_counter_shopkeeper
	NOTEBOOK        = 0x34609DAC, -- stand_write_notebook
	ARMS_CROSSED    = 0x240964F6, -- stand_armscrossed
	CHEER           = 0x739EC644, -- stand_cheer
	WAIT            = 0xC6315488, -- stand_wait
	LEAN_PHONE      = 0xA98783F1, -- stand@cellphone (safe anywhere without wall)
	LEAN_WALL_PHONE = 0x289A69E5, -- lean_wall@cellphone
	SIT_SOFA        = 0xDCB81ADD, -- sit_sofa
	SIT_SOFA_TV     = 0xA16BAC02, -- sit_sofa_tv
	SIT_CHAIR_READ  = 0x0F8B1DBB, -- sit_chair_read
	DOG_SIT         = 0x3888F7C7, -- dog_sit
	DOG_SMALL_SIT   = 0x80D1E0B4, -- dog_small_sit
	CAT_SIT         = 0xFD854A4E, -- cat_sit
	PANTHER_SIT     = 0x33F6C78E, -- panther_sit
	BEAR_SIT        = 0x0C059789, -- bear_sit
	DOG_REST        = 0x1D26AFBF, -- dog_rest (lie down)
	DOG_SMALL_REST  = 0x71F369AD, -- dog_small_rest
	DOG_HOWL        = 0xC9866499, -- dog_howl (speak)
	DOG_BARK        = 0xCF2AF8F9, -- dog_bark
	DOG_ROLL        = 0xAB45B2DF, -- dog_roll
	DOG_BEG         = 0x1B368D18, -- dog_beg
}

-- Verified GTA VI 1.0.2.1 ambient speech context priority lists
local NATIVE_CTXS: { [string]: string } = {
	greet = "9770CD6D,9123729A,9C023ECA,DD552858",          -- shop_greet -> greet_friendly -> generic_greet -> generic_hi
	buy   = "625544E0,3B20E312,697B520F,8A9AE125,82D7C4BE", -- shop_buy -> shop_thanks -> thanks -> cheer -> generic_thanks
	rent  = "3B20E312,697B520F,9123729A,82D7C4BE",          -- shop_thanks -> thanks -> greet_friendly -> generic_thanks
	adopt = "697B520F,8A9AE125,9123729A,82D7C4BE",          -- thanks -> cheer -> greet_friendly -> generic_thanks
	test  = "38D50FCA,9123729A,697B520F,9C023ECA",          -- shop_nice_vehicle -> greet_friendly -> thanks -> generic_greet
	gps   = "9123729A,697B520F,9C023ECA",                   -- greet_friendly -> thanks -> generic_greet
	bye   = "960B1274,9AE2B3FC,C048E0C5,697B520F",          -- shop_goodbye -> bye -> generic_bye -> thanks
	reply = "9123729A,697B520F,82D7C4BE,9C023ECA",          -- protagonist friendly reply (Jason / Lucia native voice!)
}

local HAS_STUDIO_WAV: { [string]: boolean } = {
	greet = true, buy = true, rent = true, adopt = true,
}

-- Verified GTA VI 1.0.2.1 contextual booth & desk prop kits (`extra_catalog_data.hpp`)
export type PropSpec = { model: string, fwd: number, right: number, dz: number, dh: number }

local VENUE_PROP_KITS: { [string]: { PropSpec } } = {
	-- Outdoor luxury concierge desk (Realty / Tallaloko Resort VIP / Yachts / Boatworks)
	-- Clean mahogany desk + lit coastal parasol + flush laptop & desk phone (zero pop-up tent walls!)
	exec_pavilion = {
		{ model = "0xAAC43A02DBE9BFBB", fwd = 1.05, right =  0.00, dz = 0.00, dh = 3.14 }, -- vise-validate: model-hash (prop_am_desk_office_12a)
		{ model = "0xDDAEDD0D1E169759", fwd = -0.35, right =  1.38, dz = 0.00, dh = 0.00 }, -- vise-validate: model-hash (prop_am_parasol_03a_lights)
		{ model = "0x5541C19936A3746B", fwd = 1.05, right = -0.34, dz = 0.76, dh = 3.14 }, -- vise-validate: model-hash (prop_am_laptop_01a)
		{ model = "0x4B2CDD1DAED389E9", fwd = 1.02, right =  0.42, dz = 0.76, dh = 2.80 }, -- vise-validate: model-hash (prop_am_phone_desk_01a)
	},
	-- Outdoor sunlit dealership / hospital triage / airfield desk (clean grounded desk + laptop + phone)
	open_desk = {
		{ model = "0xEA5365DE0016B457", fwd = 1.08, right =  0.00, dz = 0.00,  dh = 3.14 }, -- vise-validate: model-hash (prop_am_desk_office_10a)
		{ model = "0x5541C19936A3746B", fwd = 1.06, right = -0.26, dz = 0.745, dh = 3.14 }, -- vise-validate: model-hash (prop_am_laptop_01a)
		{ model = "0x4B2CDD1DAED389E9", fwd = 1.04, right =  0.34, dz = 0.745, dh = 2.80 }, -- vise-validate: model-hash (prop_am_phone_desk_01a)
	},
	-- Street / Raceway / Tow Yard / Sanctuary rugged metal desk + shade parasol + folding chair
	pit_booth = {
		{ model = "0x7D5DE258D75FE468", fwd = 1.05, right =  0.00, dz = 0.00, dh = 3.14 }, -- vise-validate: model-hash (prop_am_desk_metal_01a)
		{ model = "0x34D5CBBD0AFFB61F", fwd = -0.35, right =  1.35, dz = 0.00, dh = 0.00 }, -- vise-validate: model-hash (prop_am_parasol_01a)
		{ model = "0xEDF0F24D868DB247", fwd = -0.82, right = -0.65, dz = 0.00, dh = 0.20 }, -- vise-validate: model-hash (prop_am_chair_fold_01a)
		{ model = "0x5541C19936A3746B", fwd = 1.05, right = -0.28, dz = 0.76, dh = 3.14 }, -- vise-validate: model-hash (prop_am_laptop_01a)
	},
	-- Roadside motel wooden check-in desk (grounded warm oak wood desk + flush laptop + desk phone + folding chair)
	counter_kiosk = {
		{ model = "0xCA8C55FFFE5B7334", fwd = 1.02, right =  0.00, dz = 0.00,  dh = 3.14 }, -- vise-validate: model-hash (prop_am_desk_cheap_02a)
		{ model = "0x5541C19936A3746B", fwd = 1.02, right = -0.18, dz = 0.735, dh = 3.14 }, -- vise-validate: model-hash (prop_am_laptop_01a)
		{ model = "0x4B2CDD1DAED389E9", fwd = 1.00, right =  0.24, dz = 0.735, dh = 2.85 }, -- vise-validate: model-hash (prop_am_phone_desk_01a)
		{ model = "0xEDF0F24D868DB247", fwd = -0.85, right =  0.55, dz = 0.00,  dh = 0.25 }, -- vise-validate: model-hash (prop_am_chair_fold_01a)
	},
	-- Pet Care & Adoption Boutique (parasol + clean vet reception desk + dog bed, bowls, food tray & doghouse!)
	pet_pavilion = {
		{ model = "0xEA5365DE0016B457", fwd = 0.92, right =  0.00, dz = 0.00,  dh = 3.14 }, -- vise-validate: model-hash (prop_am_desk_office_10a)
		{ model = "0x2A26C771CB137E82", fwd = -0.35, right =  1.40, dz = 0.00,  dh = 0.00 }, -- vise-validate: model-hash (prop_am_parasol_03a)
		{ model = "0x5541C19936A3746B", fwd = 0.92, right = -0.26, dz = 0.745, dh = 3.14 }, -- vise-validate: model-hash (prop_am_laptop_01a)
		{ model = "0x4B2CDD1DAED389E9", fwd = 0.90, right =  0.34, dz = 0.745, dh = 2.80 }, -- vise-validate: model-hash (prop_am_phone_desk_01a)
		{ model = "0x791CD8BE171477CA", fwd = 0.75, right = -1.80, dz = 0.00,  dh = 0.30 }, -- vise-validate: model-hash (prop_am_dog_bed_01a)
		{ model = "0xC7416B1DE292F417", fwd = 1.55, right = -1.45, dz = 0.00,  dh = 0.00 }, -- vise-validate: model-hash (prop_am_dog_bowl_01a)
		{ model = "0xF550BEC851EB750D", fwd = 1.55, right = -1.95, dz = 0.00,  dh = 0.20 }, -- vise-validate: model-hash (prop_am_dog_foodtray_01a)
		{ model = "0x6C344F26EE71545E", fwd = -0.95, right = -2.10, dz = 0.00,  dh = 0.35 }, -- vise-validate: model-hash (prop_am_doghouse_01a)
	},
	-- Coastal Surf & Skate Beach Stand (beach parasol + wooden counter + folding beach chair + coolbox)
	surf_shack = {
		{ model = "0xCA8C55FFFE5B7334", fwd = 1.05, right =  0.00, dz = 0.00,  dh = 3.14 }, -- vise-validate: model-hash (prop_am_desk_cheap_02a)
		{ model = "0x6AACAC9783AC0C9F", fwd = -0.35, right =  1.38, dz = 0.00,  dh = 0.00 }, -- vise-validate: model-hash (prop_am_parasol_02a)
		{ model = "0xEDF0F24D868DB247", fwd = -0.82, right =  0.65, dz = 0.00,  dh = -0.25 }, -- vise-validate: model-hash (prop_am_chair_fold_01a)
		{ model = "0x9CF160FC793C0153", fwd = 0.95, right = -1.25, dz = 0.00,  dh = 0.20 }, -- vise-validate: model-hash (prop_am_coolbox_01a)
		{ model = "0x5541C19936A3746B", fwd = 1.05, right = -0.20, dz = 0.735, dh = 3.14 }, -- vise-validate: model-hash (prop_am_laptop_01a)
	},
	-- Equestrian Stable & Turf Club Steward Stand (warm oak ranch desk + saddle rack + parasol + folding chair)
	stable_booth = {
		{ model = "0xCA8C55FFFE5B7334", fwd = 1.05, right =  0.00, dz = 0.00,  dh = 3.14 }, -- vise-validate: model-hash (prop_am_desk_cheap_02a)
		{ model = "0x34D5CBBD0AFFB61F", fwd = -0.35, right = -1.35, dz = 0.00,  dh = 0.00 }, -- vise-validate: model-hash (prop_am_parasol_01a)
		{ model = "0xAE49C27000BB7FD5", fwd = -0.65, right =  1.65, dz = 0.00,  dh = 0.45 }, -- vise-validate: model-hash (prefab_am_saddlerack_01)
		{ model = "0xEDF0F24D868DB247", fwd = -0.82, right = -0.60, dz = 0.00,  dh = 0.20 }, -- vise-validate: model-hash (prop_am_chair_fold_01a)
		{ model = "0x5541C19936A3746B", fwd = 1.05, right = -0.18, dz = 0.735, dh = 3.14 }, -- vise-validate: model-hash (prop_am_laptop_01a)
	},
}

local voice_mode = "native_first" -- "native_first" | "native_only" | "studio_custom" | "muted"
local active_voice_id: number? = nil
local req_seq = 0

type PendingReq = {
	req_id: number,
	npc_ped: string?,
	speaker_name: string,
	voice_pack: string,
	line_id: string,
	subtitle_text: string,
	dur_ms: number,
}
local pending_req: PendingReq? = nil
local talking_until: { [string]: number } = {}
local now_s = 0.0

type RoutineState = {
	phase: string, -- "station" | "walk_out" | "inspect" | "walk_back"
	next_switch: number,
	cycle: number,
	cur_scen: number,
	was_alert: boolean,
}
local routine_states: { [string]: RoutineState } = {}
local UNARMED_HASH = vise.joaat("WEAPON_UNARMED")

export type PatrolOffset = { fwd: number, right: number, dh: number?, scen: number? }

-- Active Multi-Beat Conversation Queue (R2 — supports two-way NPC + Jason/Lucia spoken replies!)
export type ConvoBeat = {
	line_id: string,
	text: string,
	dur_ms: number?,
	speaker: string?, -- "npc" (default) | "player"
	jason_text: string?,
	lucia_text: string?,
}

type ConvoState = {
	npc_ped: string?,
	speaker_name: string,
	voice_pack: string,
	beats: { ConvoBeat },
	idx: number,
	wait_s: number,
}
local active_convo: ConvoState? = nil

-- Track adopted vanilla ambient NPCs so two venues never claim the same ped
local adopted_peds: { [string]: string } = {} -- ped_handle -> venue_id

-- Built contextual venue props (venue_id -> { handles }) + tracked async spawn queue (VISE 1.2.0)
type PendingProp = {
	venue_id: string,
	req_id: number,
	model: string,
	heading: number,
	ground_snap: boolean,
	is_anchor_desk: boolean,
	age: number,
}
type WaitingTabletopProp = {
	venue_id: string,
	model: string,
	px: number,
	py: number,
	dz: number,
	heading: number,
	age: number,
}
local venue_props: { [string]: { string } } = {}
local venue_props_pending: { PendingProp } = {}
local venue_props_started: { [string]: boolean } = {}
local venue_tabletop_wait: { WaitingTabletopProp } = {}
local venue_desk_z: { [string]: number } = {}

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

local function guid_to_hex_pair(h: string): (string, string)
	local lo_lo = string.byte(h, 1) + string.byte(h, 2) * 256 + string.byte(h, 3) * 65536 + string.byte(h, 4) * 16777216
	local lo_hi = string.byte(h, 5) + string.byte(h, 6) * 256 + string.byte(h, 7) * 65536 + string.byte(h, 8) * 16777216
	local hi_lo = string.byte(h, 9) + string.byte(h, 10) * 256 + string.byte(h, 11) * 65536 + string.byte(h, 12) * 16777216
	local hi_hi = string.byte(h, 13) + string.byte(h, 14) * 256 + string.byte(h, 15) * 65536 + string.byte(h, 16) * 16777216
	return string.format("0x%08X%08X", lo_hi, lo_lo), string.format("0x%08X%08X", hi_hi, hi_lo)
end

function Talk.get_protagonist(): string
	return Protagonist.current()
end

function Talk.set_voice_mode(mode: string)
	if mode == "native_first" or mode == "native_only" or mode == "studio_custom" or mode == "muted" then
		voice_mode = mode
	end
end

function Talk.get_voice_mode(): string
	return voice_mode
end

function Talk.set_voices_enabled(on: boolean)
	if not on then
		voice_mode = "muted"
	elseif voice_mode == "muted" then
		voice_mode = "native_first"
	end
end

function Talk.is_voices_enabled(): boolean
	return voice_mode ~= "muted"
end

function Talk.update_listener()
	local audio = (vise :: any).audio
	if type(audio) ~= "table" or type(audio.listener) ~= "function" then return end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	local ph = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", ped)
	if px and py and pz and type(ph) == "number" then
		pcall(audio.listener, px, py, pz + 1.5, ph)
	end
end

local function show_subtitle(speaker_name: string, subtitle_text: string, dur_ms: number)
	local sub = (vise :: any).subtitle
	if type(sub) == "table" and type(sub.show) == "function" then
		pcall(sub.show, speaker_name .. ": " .. subtitle_text, dur_ms)
	end
end

local function play_studio_wav(npc_ped: string?, voice_pack: string, line_id: string): boolean
	if not HAS_STUDIO_WAV[line_id] then return false end
	local audio = (vise :: any).audio
	if type(audio) ~= "table" then return false end
	local wav = "leonida_voices/" .. voice_pack .. "_" .. line_id .. ".wav"
	Talk.update_listener()

	if exists(npc_ped) and type(audio.play_at) == "function" then
		local nx, ny, nz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", npc_ped, true)
		if nx and ny and nz then
			local ok, vid = pcall(audio.play_at, wav, nx, ny, nz + 1.58, { volume = 0.90, near = 3.5, far = 26.0 })
			if ok and type(vid) == "number" then
				active_voice_id = vid
				return true
			end
		end
	end
	if type(audio.play) == "function" then
		local ok, vid = pcall(audio.play, wav, { volume = 0.86 })
		if ok and type(vid) == "number" then
			active_voice_id = vid
			return true
		end
	end
	return false
end

if vise and vise.events and vise.events.on then
	vise.events.on("leonida:config_set", function(p: any)
		if type(p) ~= "table" then return end
		if p.key == "voice_mode" and type(p.value) == "string" then
			Talk.set_voice_mode(p.value)
		elseif p.key == "npc_voices" and type(p.value) == "boolean" then
			Talk.set_voices_enabled(p.value)
		end
	end)
	vise.events.on("modmgr:speech_result", function(res: any)
		if type(res) ~= "table" or pending_req == nil then return end
		local pr = pending_req :: PendingReq
		if tonumber(res.req_id) ~= pr.req_id then return end
		pending_req = nil
		if res.played == true then
			-- Native Rockstar voice + viseme lip-sync is playing cleanly; always show readable subtitle too!
			show_subtitle(pr.speaker_name, pr.subtitle_text, pr.dur_ms)
			return
		end
		if voice_mode == "native_first" and pr.voice_pack ~= "__player__" then
			play_studio_wav(pr.npc_ped, pr.voice_pack, pr.line_id)
		end
		show_subtitle(pr.speaker_name, pr.subtitle_text, pr.dur_ms)
	end)
end

-- ---------------------------------------------------------------------------
-- Existing Ambient/Scenario World NPC Adoption (R8)
-- Finds an already-present GTA VI human NPC staffing a real interior desk/lobby/shop
-- so we enhance the real in-world receptionist instead of spawning a clone beside them!
-- ---------------------------------------------------------------------------
function Talk.find_existing_venue_npc(venue_id: string, x: number, y: number, z: number, radius: number, exclude_handles: { [string]: boolean }?): string?
	local player_ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	local best: string? = nil
	local best_score = 1e9
	local r2 = radius * radius

	for _, ped in ipairs(World.get_all_peds()) do
		if exists(ped) and ped ~= player_ped then
			local owner = adopted_peds[ped]
			local excluded = exclude_handles ~= nil and exclude_handles[ped] == true
			if not excluded and (owner == nil or owner == venue_id) then
				local is_human = ncall("PED::IS_PED_HUMAN", "h->b", ped)
				local dead = ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", ped, false)
				local in_veh = ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false)
				if is_human == true and dead ~= true and in_veh ~= true then
					local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
					if px and py and pz and math.abs(pz - z) <= 2.4 then
						local dx, dy = px - x, py - y
						local d2 = dx * dx + dy * dy
						if d2 <= r2 then
							-- Strongly prefer NPCs already running an ambient scenario (e.g. desk/reception/standing clerk)
							local in_scen = ncall("TASK::IS_PED_ACTIVE_IN_SCENARIO", "h->b", ped) == true
							local score = math.sqrt(d2) - (if in_scen then 3.5 else 0.0)
							if score < best_score then
								best_score = score
								best = ped
							end
						end
					end
				end
			end
		end
	end

	if best ~= nil then
		adopted_peds[best] = venue_id
		ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", best, true, true)
		ncall("TASK::TASK_SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", best, true)
	end
	return best
end

function Talk.release_adopted_npc(venue_id: string, ped: string?)
	if ped ~= nil and adopted_peds[ped] == venue_id then
		adopted_peds[ped] = nil
		if exists(ped) then
			ncall("TASK::TASK_SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, false)
			local b = buffer.create(16)
			buffer.writestring(b, 0, ped, 16)
			ncall("ENTITY::SET_PED_AS_NO_LONGER_NEEDED", "buf->", b)
		end
	end
end

-- A director can own several stores. Only remove the departing clerk.
-- Ambient staff belong to the population manager, even on a stale handle.
function Talk.release_venue_staff(venue_id: string, director: any, ped: string?)
	if ped == nil then return end
	if adopted_peds[ped] ~= nil then
		Talk.release_adopted_npc(venue_id, ped)
	elseif exists(ped) then
		director:delete(ped)
	else
		director:untrack(ped)
	end
end

-- ---------------------------------------------------------------------------
-- Built Contextual In-World Venue Booths & Desks (R8 + R16)
-- Streams grounded GTA VI 1.0.2.1 desk, chair, laptop, monitor, phone & pavilion props
-- around outdoor/unfurnished NPCs so they look native to the world!
-- ---------------------------------------------------------------------------
local function local_ground_z(x: number, y: number, ref_z: number): number
	local oz, on = buffer.create(16), buffer.create(16)
	-- Start low (+0.65m first) so covered motel/porch overhangs NEVER capture the raycast and float props!
	for _, dz in ipairs({ 0.65, 1.35 }) do
		if ncall("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", x, y, ref_z + dz, oz, on) == true then
			local gz = buffer.readf32(oz, 0)
			if gz == gz and math.abs(gz - ref_z) <= 1.35 then return gz end
		end
	end
	return ref_z
end

function Talk.ensure_venue_props(venue_id: string, kit_name: string?, x: number, y: number, z: number, heading: number)
	if kit_name == nil or kit_name == "" or kit_name == "indoor_only" then return end
	local kit = VENUE_PROP_KITS[kit_name]
	if kit == nil then return end

	if venue_props_started[venue_id] then return end
	local existing = venue_props[venue_id]
	if existing ~= nil and #existing > 0 then
		local alive = 0
		for _, h in ipairs(existing) do if exists(h) then alive += 1 end end
		if alive > 0 then return end
		venue_props[venue_id] = nil
	end

	-- Stream all prop models asynchronously first (never block tick!)
	local all_loaded = true
	for _, p in ipairs(kit) do
		if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", p.model) ~= true then
			ncall("STREAMING::REQUEST_MODEL", "u64->", p.model)
			all_loaded = false
		end
	end
	if not all_loaded then return end

	-- Forward & right unit vectors from GTA heading (radians, +Y at h=0, -sin(h), cos(h))
	local fx, fy = -math.sin(heading), math.cos(heading)
	local rx, ry = math.cos(heading), math.sin(heading)
	local base_gz = local_ground_z(x, y, z)

	venue_props_started[venue_id] = true
	venue_props[venue_id] = {}
	venue_desk_z[venue_id] = nil
	local has_anchor_desk = (#kit > 0 and kit[1].dz <= 0.05)
	for idx, p in ipairs(kit) do
		local px = x + fx * p.fwd + rx * p.right
		local py = y + fy * p.fwd + ry * p.right
		if p.dz > 0.05 and has_anchor_desk then
			-- Wait for the ground-snapped anchor desk to settle so tabletop items sit millimeter-flush at ANY terrain slope!
			table.insert(venue_tabletop_wait, {
				venue_id = venue_id,
				model = p.model,
				px = px,
				py = py,
				dz = p.dz,
				heading = heading + p.dh,
				age = 0.0,
			})
		else
			local spot_gz = local_ground_z(px, py, base_gz)
			local pz = if p.dz > 0.05 then (spot_gz + p.dz) else spot_gz
			local req = ncall("VISE::_CREATE_OBJECT_TRACKED", "u64,v3,b->u32", p.model, px, py, pz, false)
			if type(req) == "number" and req > 0 then
				table.insert(venue_props_pending, {
					venue_id = venue_id,
					req_id = req,
					model = p.model,
					heading = heading + p.dh,
					ground_snap = (p.dz <= 0.05),
					is_anchor_desk = (idx == 1 and p.dz <= 0.05),
					age = 0.0,
				})
			else
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", p.model)
			end
		end
	end
end

local function poll_pending_venue_props(dt: number)
	if #venue_props_pending > 0 then
		for i = #venue_props_pending, 1, -1 do
			local job = venue_props_pending[i]
			job.age += dt
			local ok, state, handle = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", job.req_id)
			if ok and state == 2 and exists(handle) then
				local os = handle :: string
				ncall("VISE::_CREATE_RELEASE", "u32->b", job.req_id)
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", job.model)
				if venue_props_started[job.venue_id] then
					ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", os, job.heading)
					if job.ground_snap then
						ncall("OBJECT::PLACE_OBJECT_ON_GROUND_PROPERLY", "h,b,b->b", os, false, false)
					end
					ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", os, true)
					ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", os, true)
					if job.is_anchor_desk then
						local _, _, desk_z = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", os, true)
						if type(desk_z) == "number" and desk_z == desk_z then
							venue_desk_z[job.venue_id] = desk_z
						end
					end
					if venue_props[job.venue_id] == nil then venue_props[job.venue_id] = {} end
					table.insert(venue_props[job.venue_id], os)
				else
					Cleanup.delete_object(os)
				end
				table.remove(venue_props_pending, i)
			elseif (ok and (state == 0 or state == 3)) or job.age > 5.0 then
				ncall("VISE::_CREATE_RELEASE", "u32->b", job.req_id)
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", job.model)
				table.remove(venue_props_pending, i)
			end
		end
	end

	-- Spawn waiting tabletop props once their venue's ground-snapped anchor desk has settled!
	if #venue_tabletop_wait > 0 then
		for i = #venue_tabletop_wait, 1, -1 do
			local w = venue_tabletop_wait[i]
			w.age += dt
			if not venue_props_started[w.venue_id] or w.age > 6.0 then
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", w.model)
				table.remove(venue_tabletop_wait, i)
			else
				local dz_base = venue_desk_z[w.venue_id]
				if dz_base ~= nil then
					if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", w.model) ~= true then
						ncall("STREAMING::REQUEST_MODEL", "u64->", w.model)
					else
						local req = ncall("VISE::_CREATE_OBJECT_TRACKED", "u64,v3,b->u32", w.model, w.px, w.py, dz_base + w.dz, false)
						if type(req) == "number" and req > 0 then
							table.insert(venue_props_pending, {
								venue_id = w.venue_id,
								req_id = req,
								model = w.model,
								heading = w.heading,
								ground_snap = false,
								is_anchor_desk = false,
								age = 0.0,
							})
						else
							ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", w.model)
						end
						table.remove(venue_tabletop_wait, i)
					end
				end
			end
		end
	end
end

function Talk.release_venue_props(venue_id: string)
	venue_props_started[venue_id] = nil
	venue_desk_z[venue_id] = nil
	for i = #venue_tabletop_wait, 1, -1 do
		if venue_tabletop_wait[i].venue_id == venue_id then
			ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", venue_tabletop_wait[i].model)
			table.remove(venue_tabletop_wait, i)
		end
	end
	for i = #venue_props_pending, 1, -1 do
		if venue_props_pending[i].venue_id == venue_id then
			ncall("VISE::_CREATE_RELEASE", "u32->b", venue_props_pending[i].req_id)
			ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", venue_props_pending[i].model)
			table.remove(venue_props_pending, i)
		end
	end
	local list = venue_props[venue_id]
	venue_props[venue_id] = nil
	if list == nil then return end
	for _, h in ipairs(list) do
		if exists(h) then
			Cleanup.delete_object(h)
		end
	end
end

function Talk.release_all_venue_props()
	local ids: { string } = {}
	for vid in pairs(venue_props) do table.insert(ids, vid) end
	for _, vid in ipairs(ids) do Talk.release_venue_props(vid) end
end

-- Configure a living, animated GTA VI NPC running an authentic idle scenario
function Talk.setup_living_npc(ped: string?, scenario_hash: number?, heading: number?)
	if not exists(ped) then return end
	local hdg = heading or 0.0
	ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, false)
	ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true)
	ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, hdg)
	ncall("TASK::TASK_SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ped, true)
	ncall("PED::SET_PED_CAN_RAGDOLL_FROM_PLAYER_IMPACT", "h,b->", ped, false)
	ncall("PED::SET_PED_KEEP_TASK", "h,b->", ped, true)
	local scen = scenario_hash or Talk.SCENARIOS.COUNTER
	ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", ped, scen, -1, false, 0, hdg, false)
end

-- Living multi-step NPC routine: keeps venue staff alive with rotating work scenarios,
-- weather awareness, armed-player wariness, and optional short showroom/patio patrol loops!
function Talk.maintain_living_npc(ped: string?, x: number, y: number, z: number, heading: number, scenario_hash: number?, patrol_offsets: { PatrolOffset }?)
	if not exists(ped) then return end
	local p = ped :: string
	local until_t = talking_until[p]
	if until_t ~= nil and now_s < until_t then return end

	-- Don't teleport an adopted ambient NPC away from Rockstar's built-in counter!
	if adopted_peds[p] ~= nil then return end

	local base_scen = scenario_hash or Talk.SCENARIOS.COUNTER
	local st = routine_states[p]
	if st == nil then
		st = {
			phase = "station",
			next_switch = now_s + 16.0 + (string.byte(p, 1) % 11),
			cycle = 0,
			cur_scen = base_scen,
			was_alert = false,
		}
		routine_states[p] = st
	end

	-- React dynamically if player approaches within 9m holding a drawn weapon
	local player_ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(player_ped) then
		local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", player_ped, true)
		local nx, ny, nz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", p, true)
		if px and py and pz and nx and ny and nz then
			local pd2 = (px - nx) * (px - nx) + (py - ny) * (py - ny)
			local wep = ncall("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", player_ped)
			local armed = (type(wep) == "number" and wep ~= 0 and wep ~= UNARMED_HASH)
			if pd2 < 81.0 and armed then
				if not st.was_alert then
					st.was_alert = true
					ncall("TASK::CLEAR_PED_TASKS", "h->", p)
					Talk.face_player(p)
					ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", p, Talk.SCENARIOS.WAIT, -1, false, 0, heading, false)
				else
					ncall("TASK::TASK_LOOK_AT_ENTITY", "h,h,i32,b,i32,u64->", p, player_ped, 2000, false, 2, 0)
				end
				return
			elseif st.was_alert then
				st.was_alert = false
				st.phase = "station"
				st.next_switch = now_s + 6.0
			end
		end
	end

	local nx, ny, nz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", p, true)
	local max_drift = if (patrol_offsets ~= nil and #patrol_offsets > 0) then 8.5 else 2.2
	if nx and ny and nz then
		local dx, dy = nx - x, ny - y
		local dist2 = dx * dx + dy * dy
		if dist2 > (max_drift * max_drift) or math.abs((nz - 0.98) - z) > 2.6 then
			ncall("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", p, false, false)
			ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", p, x, y, z + 0.98, false, false, false, 0)
			ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", p, heading)
			st.phase = "station"
			st.cur_scen = base_scen
			st.next_switch = now_s + 18.0
			ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", p, base_scen, -1, false, 0, heading, false)
			return
		end

		-- Multi-step patrol walkout / inspect / walk-back when patrol_offsets are configured
		if patrol_offsets ~= nil and #patrol_offsets > 0 then
			local fx, fy = -math.sin(heading), math.cos(heading)
			local rx, ry = math.cos(heading), math.sin(heading)
			if st.phase == "walk_out" then
				local pt = patrol_offsets[((st.cycle - 1) % #patrol_offsets) + 1]
				local tx, ty = x + fx * pt.fwd + rx * pt.right, y + fy * pt.fwd + ry * pt.right
				local rem2 = (nx - tx) * (nx - tx) + (ny - ty) * (ny - ty)
				if rem2 < 0.75 or now_s >= st.next_switch then
					st.phase = "inspect"
					st.next_switch = now_s + 9.5
					local ih = heading + (pt.dh or 0.0)
					local iscen = pt.scen or Talk.SCENARIOS.CLIPBOARD
					st.cur_scen = iscen
					ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", p, iscen, -1, false, 0, ih, false)
				end
				return
			elseif st.phase == "inspect" then
				if now_s >= st.next_switch then
					st.phase = "walk_back"
					st.next_switch = now_s + 10.0
					ncall("TASK::CLEAR_PED_TASKS", "h->", p)
					ncall("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", p, x, y, z, 1.0, NO_ENTITY, false, 0, 0.0)
				end
				return
			elseif st.phase == "walk_back" then
				if dist2 < 0.65 or now_s >= st.next_switch then
					st.phase = "station"
					st.next_switch = now_s + 20.0
					st.cur_scen = base_scen
					ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", p, base_scen, -1, false, 0, heading, false)
				end
				return
			end
		end
	end

	-- Station phase: rotate smoothly through contextual work scenarios (and trigger patrol walkout every 3rd cycle)
	if now_s >= st.next_switch then
		st.cycle += 1
		if patrol_offsets ~= nil and #patrol_offsets > 0 and (st.cycle % 3 == 0) then
			local pt = patrol_offsets[((st.cycle - 1) % #patrol_offsets) + 1]
			local fx, fy = -math.sin(heading), math.cos(heading)
			local rx, ry = math.cos(heading), math.sin(heading)
			local tx, ty = x + fx * pt.fwd + rx * pt.right, y + fy * pt.fwd + ry * pt.right
			local tz = local_ground_z(tx, ty, z)
			st.phase = "walk_out"
			st.next_switch = now_s + 9.0
			ncall("TASK::CLEAR_PED_TASKS", "h->", p)
			ncall("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", p, tx, ty, tz, 1.0, NO_ENTITY, false, 0, 0.0)
			return
		end

		local rain = tonumber(ncall("MISC::GET_RAIN_LEVEL", "->f32")) or 0.0
		local pool = if rain > 0.35
			then { base_scen, Talk.SCENARIOS.LEAN_PHONE, Talk.SCENARIOS.ARMS_CROSSED }
			else { base_scen, Talk.SCENARIOS.TABLET, Talk.SCENARIOS.NOTEBOOK, Talk.SCENARIOS.LEAN_PHONE, Talk.SCENARIOS.CLIPBOARD }
		local pick = pool[(st.cycle % #pool) + 1]
		st.cur_scen = pick
		st.next_switch = now_s + 18.0 + ((st.cycle * 7) % 11)
		ncall("TASK::CLEAR_PED_TASKS", "h->", p)
		ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", p, pick, -1, false, 0, heading, false)
		return
	end

	local using_scen = ncall("TASK::IS_PED_ACTIVE_IN_SCENARIO", "h->b", p)
	if using_scen ~= true then
		ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", p, st.cur_scen, -1, false, 0, heading, false)
	end
end

function Talk.stop()
	pending_req = nil
	active_convo = nil
	local audio = (vise :: any).audio
	if active_voice_id ~= nil and type(audio) == "table" and type(audio.stop) == "function" then
		pcall(audio.stop, active_voice_id)
		active_voice_id = nil
	end
	local sub = (vise :: any).subtitle
	if type(sub) == "table" and type(sub.clear) == "function" then
		pcall(sub.clear)
	end
end

function Talk.face_player(npc_ped: string?)
	if not exists(npc_ped) then return end
	local p = npc_ped :: string
	local player_ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(player_ped) then return end
	local nx, ny = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", p, true)
	local px, py = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", player_ped, true)
	if nx and ny and px and py then
		local hdg = math.atan2(-(px - nx), py - ny)
		ncall("TASK::TASK_ACHIEVE_HEADING", "h,f32,i32->", p, hdg, 1400)
		ncall("TASK::TASK_LOOK_AT_ENTITY", "h,h,i32,b,i32,u64->", p, player_ped, 5200, false, 2, 0)
	end
end

local function speak_single(npc_ped: string?, speaker_name: string, voice_pack: string, line_id: string, subtitle_text: string, dur_ms: number?): number
	local ms = dur_ms or math.clamp(#subtitle_text * 52 + 1500, 3000, 7200)
	local target_ped = npc_ped
	if not exists(target_ped) and voice_pack == "__player__" then
		target_ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	end

	if exists(target_ped) then
		local p = target_ped :: string
		if voice_pack ~= "__player__" then
			talking_until[p] = now_s + (ms / 1000.0) + 1.5
			Talk.face_player(p)
		end
		local g_hash = if (line_id == "buy" or line_id == "rent" or line_id == "adopt")
			then vise.joaat("GENERIC_YES")
			elseif line_id == "greet" then vise.joaat("GENERIC_HI")
			else vise.joaat("GENERIC_TALK")
		ncall("PED::_PED_APPLY_SPEECH_GESTURES", "h,u32->", p, g_hash)
	end

	if voice_mode == "muted" then
		show_subtitle(speaker_name, subtitle_text, ms)
		return ms
	end

	if voice_mode == "studio_custom" and voice_pack ~= "__player__" then
		if play_studio_wav(target_ped, voice_pack, line_id) then
			show_subtitle(speaker_name, subtitle_text, ms)
			return ms
		end
	end

	if exists(target_ped) and vise and vise.events and vise.events.emit then
		local p = target_ped :: string
		req_seq += 1
		local lo_hex, hi_hex = guid_to_hex_pair(p)
		local ctxs = NATIVE_CTXS[line_id] or (if voice_pack == "__player__" then NATIVE_CTXS.reply else NATIVE_CTXS.greet)
		pending_req = {
			req_id = req_seq,
			npc_ped = p,
			speaker_name = speaker_name,
			voice_pack = voice_pack,
			line_id = line_id,
			subtitle_text = subtitle_text,
			dur_ms = ms,
		}
		pcall(vise.events.emit, "modmgr:cmd", {
			op = "native_speech",
			req_id = tostring(req_seq),
			lo = lo_hex,
			hi = hi_hex,
			ctxs = ctxs,
		})
		return ms
	end

	if voice_mode == "native_first" and voice_pack ~= "__player__" then
		play_studio_wav(target_ped, voice_pack, line_id)
	end
	show_subtitle(speaker_name, subtitle_text, ms)
	return ms
end

function Talk.speak(npc_ped: string?, speaker_name: string, voice_pack: string, line_id: string, subtitle_text: string, dur_ms: number?)
	Talk.stop()
	speak_single(npc_ped, speaker_name, voice_pack, line_id, subtitle_text, dur_ms)
end

local function resolve_beat_text(b: ConvoBeat, protag: string): string
	if protag == "lucia" and type(b.lucia_text) == "string" and b.lucia_text ~= "" then
		return b.lucia_text
	elseif protag == "jason" and type(b.jason_text) == "string" and b.jason_text ~= "" then
		return b.jason_text
	end
	return b.text
end

local function speak_beat(npc_ped: string?, speaker_name: string, voice_pack: string, b: ConvoBeat): number
	local protag = Talk.get_protagonist()
	local txt = resolve_beat_text(b, protag)
	if b.speaker == "player" then
		local player_ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
		local pname = if protag == "lucia" then "Lucia" else "Jason"
		local ms = b.dur_ms or math.clamp(#txt * 52 + 1300, 2600, 6200)
		if exists(player_ped) then
			if exists(npc_ped) then
				ncall("TASK::TASK_LOOK_AT_ENTITY", "h,h,i32,b,i32,u64->", player_ped, npc_ped, ms + 800, false, 2, 0)
			end
			ncall("PED::_PED_APPLY_SPEECH_GESTURES", "h,u32->", player_ped, vise.joaat("GENERIC_TALK"))
			if voice_mode ~= "muted" and vise and vise.events and vise.events.emit then
				req_seq += 1
				local lo_hex, hi_hex = guid_to_hex_pair(player_ped)
				pending_req = {
					req_id = req_seq,
					npc_ped = player_ped,
					speaker_name = pname,
					voice_pack = "__player__", -- never play NPC studio WAV for Jason/Lucia!
					line_id = b.line_id,
					subtitle_text = txt,
					dur_ms = ms,
				}
				pcall(vise.events.emit, "modmgr:cmd", {
					op = "native_speech",
					req_id = tostring(req_seq),
					lo = lo_hex,
					hi = hi_hex,
					ctxs = NATIVE_CTXS[b.line_id] or NATIVE_CTXS.reply,
				})
				return ms
			end
		end
		show_subtitle(pname, txt, ms)
		return ms
	end
	return speak_single(npc_ped, speaker_name, voice_pack, b.line_id, txt, b.dur_ms)
end

-- Play a multi-beat NPC story sequentially with natural timing, Jason/Lucia spoken replies & walk-away cancellation (R2)
function Talk.play_conversation(npc_ped: string?, speaker_name: string, voice_pack: string, beats: { ConvoBeat })
	Talk.stop()
	if #beats == 0 then return end
	local b1 = beats[1]
	local ms1 = speak_beat(npc_ped, speaker_name, voice_pack, b1)
	if #beats > 1 then
		active_convo = {
			npc_ped = npc_ped,
			speaker_name = speaker_name,
			voice_pack = voice_pack,
			beats = beats,
			idx = 2,
			wait_s = (ms1 / 1000.0) + 0.35,
		}
	end
end

local routine_gc_t = 0.0

function Talk.tick(dt: number)
	if dt <= 0 or dt >= 1.0 then return end
	now_s += dt
	poll_pending_venue_props(dt)
	routine_gc_t += dt
	if routine_gc_t >= 12.0 then
		routine_gc_t = 0.0
		for p in pairs(routine_states) do
			if not exists(p) then routine_states[p] = nil end
		end
	end
	local cv = active_convo
	if cv == nil then return end

	-- Cancel multi-beat story cleanly if player walked away (> 12m) or NPC despawned
	if exists(cv.npc_ped) then
		local player_ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
		if exists(player_ped) then
			local nx, ny = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", cv.npc_ped, true)
			local px, py = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", player_ped, true)
			if nx and ny and px and py then
				local dx, dy = nx - px, ny - py
				if dx * dx + dy * dy > 144.0 then
					active_convo = nil
					return
				end
			end
		end
	end

	cv.wait_s -= dt
	if cv.wait_s <= 0 then
		local b = cv.beats[cv.idx]
		if b == nil then
			active_convo = nil
			return
		end
		local ms = speak_beat(cv.npc_ped, cv.speaker_name, cv.voice_pack, b)
		cv.idx += 1
		if cv.idx > #cv.beats then
			active_convo = nil
		else
			cv.wait_s = (ms / 1000.0) + 0.35
		end
	end
end

return Talk
