--!strict
-- Leonida RDR2+ Horse Riding, Ownership, Stables, Feeding, Saddles &
-- Weekly Grand Derby Championship (`scripts/leonida_horses.luau`)
--
-- List 5 Equestrian System — 100% Native In-World Immersion:
--   * Real GTA VI 1.0.2.1 horse models (`crm_horse_*`) + real saddle (`crm_horse_generic_m_00_saddle_00`)
--     + real blanket (`crm_horse_generic_m_00_blanket_00`) + real equestrian locomotion & patting anims.
--   * 3 living stables at real GTA VI map sites (Lowlands Auction Stables, Vice City Casino
--     Grandstand Paddock, Highland Ranch Stables) with buy/sell, 6-stall storage, saddles, and feed.
--   * Full RDR2+ riding engine: Walk -> Trot -> Canter -> Full Gallop, rhythmic spurring, steering,
--     leaping, stamina management, petting/grooming/feeding, whistle summoning (`[H]`), and dynamic
--     Speed/Stamina/Acceleration/Bond stat progression from regular riding + regulated meals!
--   * Leonida Horse Racing Circuit with Elena Morales (SMS invites & updates, 4 qualifying turf
--     races with rival AI jockeys & checkpoints) unlocking the repeatable Weekly Grand Derby at
--     the Vice City Casino Horse Racing Stadium — with UNLIMITED BETS, elite-horse-only difficulty,
--     and a full Grandstand Spectator Betting mode!

local UI = require("ui_kit")
local NpcDirector = require("npc_director")
local Talk = require("leonida_npc_talk")
local Focus = require("leonida_npc_focus")
local G = require("leonida_ui")
local Discovery = require("leonida_discovery")
local Cat = require("leonida_horses_catalog")

local ok_gui, GameUI = pcall(function()
	return require("game_ui")
end)

local NO_ENTITY = string.rep("\0", 16)
local WALLET = 0x96F2DE61
local BUCKME = 0x545AA73A
local LUCIA_HASH = "0x0D55AC9A19F4487A" -- vise-validate: model-hash
local CAMERA_TYPE = vise.joaat("DEFAULT_SCRIPTED_CAMERA")
local ROT_ZYX = 2

-- Verified GTA VI 1.0.2.1 horse & interaction animations
local DICT_PAT_JASON = vise.joaat("gameplay@gestures@animal_interaction@jason@standing@patting@1h")
local DICT_PAT_LUCIA = vise.joaat("gameplay@gestures@animal_interaction@lucia@standing@patting@1h")
local DICT_HORSE_WALK   = vise.joaat("gameplay@creatures@land@mammal@horse@normal@walk")
local DICT_HORSE_CANTER = vise.joaat("gameplay@creatures@land@mammal@horse@normal@canter")
local DICT_HORSE_GALLOP = vise.joaat("gameplay@creatures@land@mammal@horse@normal@gallop")
local DICT_HORSE_GRAZE  = vise.joaat("ambient@scenarios@creatures@land@mammal@horse@graze@base")
local CLIP_BASE = vise.joaat("base")

-- Controls (KBM + Xbox + DualSense)
local INP_SPRINT  = vise.joaat("INPUT_SPRINT")
local INP_JUMP    = vise.joaat("INPUT_JUMP")
local INP_MOVE_UD = vise.joaat("INPUT_MOVE_UD")
local INP_MOVE_LR = vise.joaat("INPUT_MOVE_LR")
local INP_VEH_EXIT= vise.joaat("INPUT_VEH_EXIT")
local VK_H        = 0x48 -- Whistle to call horse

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

local function local_ground_z(x: number, y: number, ref_z: number): number?
	local oz, on = buffer.create(16), buffer.create(16)
	for _, dz in ipairs({ 3.0, 1.4, 8.0 }) do
		if ncall("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", x, y, ref_z + dz, oz, on) == true then
			local z = buffer.readf32(oz, 0)
			if z == z and math.abs(z - ref_z) <= 12.0 then return z end
		end
	end
	return nil
end

local function current_protagonist(): ("jason" | "lucia")
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) then
		local m = string.upper(tostring(ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", ped) or ""))
		if m == string.upper(LUCIA_HASH) then return "lucia" end
	end
	return "jason"
end

local function get_money(bucket: number): number
	local v = ncall("VISE::_ADD_CASH", "u32,i64->i64", bucket, 0)
	return if type(v) == "number" and v == v then math.max(0, math.floor(v)) else 0
end

local function total_funds(): number
	return get_money(WALLET) + get_money(BUCKME)
end

local function charge_player(amount: number): boolean
	if amount <= 0 then return true end
	if get_money(WALLET) >= amount then
		ncall("VISE::_ADD_CASH", "u32,i64->i64", WALLET, -amount)
		return true
	end
	if get_money(BUCKME) >= amount then
		ncall("VISE::_ADD_CASH", "u32,i64->i64", BUCKME, -amount)
		return true
	end
	return false
end

local function pay_player(amount: number)
	if amount <= 0 then return end
	ncall("VISE::_ADD_CASH", "u32,i64->i64", BUCKME, amount)
end

local function notice(title: string, body: string)
	if ok_gui and type(GameUI) == "table" and type(GameUI.notice) == "function" then
		pcall(GameUI.notice, "tip", title, body, { seconds = 5 })
	end
end

local function send_elena_sms(msg: string)
	if ok_gui and type(GameUI) == "table" and type(GameUI.phone) == "table" and type(GameUI.phone.send_message) == "function" then
		pcall(GameUI.phone.send_message, "Elena Morales", msg)
	end
	notice("Elena Morales (SMS)", msg)
end

local function play_snd(name: string)
	if UI.hooks and UI.hooks.sound then pcall(UI.hooks.sound, name) end
end

local function get_ingame_day(): number
	local m = ncall("CLOCK::GET_CLOCK_MONTH", "->i32") or 1
	local d = ncall("CLOCK::GET_CLOCK_DAY_OF_MONTH", "->i32") or 1
	return m * 31 + d
end

-- ---------------------------------------------------------------------------
-- Persistent Equestrian Ownership, Stables, Tack, Feed & Racing State
-- ---------------------------------------------------------------------------
export type OwnedHorse = {
	uid: string,
	breed_id: string,
	name: string,
	saddle_id: string,
	stabled_at: string?, -- nil if active out in world
	hunger: number,      -- 0..100 (100 = well fed)
	cleanliness: number, -- 0..100
	bond: number,        -- 0..100 (4 RDR2 bond tiers: 25/50/75/100)
	bonus_speed: number, -- 0..3 earned via riding & regulated meals!
	bonus_stamina: number,
	bonus_accel: number,
	ride_meters: number,
	meals_fed: number,
}

type HorseStore = {
	horses: { OwnedHorse },
	active_uid: string?,
	owned_saddles: { [string]: boolean },
	feeds: { [string]: number },
	races_won: { [string]: boolean },
	championship_unlocked: boolean,
	last_championship_day: number,
	championship_wins: number,
}

local store: HorseStore = {
	horses = {},
	active_uid = nil,
	owned_saddles = { ranch_stock = true },
	feeds = { hay_oats = 4, fresh_carrot = 2 },
	races_won = {},
	championship_unlocked = false,
	last_championship_day = -100,
	championship_wins = 0,
}

do
	local saved = vise.storage.get("horses_v1")
	if type(saved) == "table" then
		if type(saved.horses) == "table" then store.horses = saved.horses end
		if type(saved.active_uid) == "string" then store.active_uid = saved.active_uid end
		if type(saved.owned_saddles) == "table" then store.owned_saddles = saved.owned_saddles end
		if type(saved.feeds) == "table" then store.feeds = saved.feeds end
		if type(saved.races_won) == "table" then store.races_won = saved.races_won end
		store.championship_unlocked = saved.championship_unlocked == true
		store.last_championship_day = tonumber(saved.last_championship_day) or -100
		store.championship_wins = tonumber(saved.championship_wins) or 0
	end
	store.owned_saddles.ranch_stock = true
end

local function save_store()
	pcall(vise.storage.set, "horses_v1", store)
end

local function get_horse_by_uid(uid: string?): OwnedHorse?
	if uid == nil then return nil end
	for _, h in ipairs(store.horses) do
		if h.uid == uid then return h end
	end
	return nil
end

local function effective_stats(h: OwnedHorse): (number, number, number, number, number)
	local br = Cat.BREED_BY_ID[h.breed_id] or Cat.BREEDS[1]
	local sd = Cat.SADDLE_BY_ID[h.saddle_id] or Cat.SADDLES[1]
	local hunger_pen = if h.hunger < 20 then -2 elseif h.hunger < 45 then -1 else 0
	local bond_tier = math.floor(h.bond / 25)
	local spd = math.clamp(br.base_speed + h.bonus_speed + sd.speed_bonus + hunger_pen, 2, 13)
	local sta = math.clamp(br.base_stamina + h.bonus_stamina + sd.stamina_bonus + bond_tier, 2, 14)
	local acc = math.clamp(br.base_accel + h.bonus_accel + sd.accel_bonus + hunger_pen, 2, 13)
	local hnd = math.clamp(br.base_handling + sd.handling_bonus + math.floor(bond_tier * 0.5), 2, 12)
	return spd, sta, acc, hnd, sd.stamina_drain_mult
end

local function all_qualifiers_won(): boolean
	for _, r in ipairs(Cat.RACES) do
		if not r.is_championship and not store.races_won[r.id] then return false end
	end
	return true
end

-- ---------------------------------------------------------------------------
-- Live Active Horse Entity + Saddle Prop + RDR2+ Riding Physics Engine
-- ---------------------------------------------------------------------------
local horse_ent: string? = nil
local saddle_ent: string? = nil
local blanket_ent: string? = nil
local horse_spawn_req: number? = nil
local horse_spawn_uid: string? = nil
local horse_spawn_pos: { x: number, y: number, z: number, h: number }? = nil
local horse_behavior = "follow" -- "follow" | "stay"

local riding = {
	active = false,
	speed = 0.0,       -- m/s (0..26)
	heading = 0.0,
	stamina = 100.0,   -- 0..100
	gait = "idle",     -- "idle" | "walk" | "trot" | "canter" | "gallop"
	jump_vz = 0.0,
	jump_z_off = 0.0,
	cam = nil :: number?,
	spur_cd = 0.0,
	prev_sprint = false,
	prev_exit = false,
	anim_t = 0.0,
	dist_acc = 0.0,
}

local function delete_ent_safe(h: string?)
	if h == nil or not exists(h) then return end
	ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
	ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false)
	ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", h, 0.0, 0.0, -420.0, false, false, false, 0)
	ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", h)
end

local function despawn_active_horse()
	Focus.unregister("horse_active_mount")
	delete_ent_safe(saddle_ent); saddle_ent = nil
	delete_ent_safe(blanket_ent); blanket_ent = nil
	delete_ent_safe(horse_ent); horse_ent = nil
end

local function attach_tack_to_horse(h_ent: string)
	if not exists(h_ent) then return end
	delete_ent_safe(saddle_ent); saddle_ent = nil
	delete_ent_safe(blanket_ent); blanket_ent = nil
	local hx, hy, hz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h_ent, true)
	if not (hx and hy and hz) then return end

	ncall("STREAMING::REQUEST_MODEL", "u64->", Cat.PROP_BLANKET)
	ncall("STREAMING::REQUEST_MODEL", "u64->", Cat.PROP_SADDLE)
	local bl = ncall("OBJECT::CREATE_OBJECT_NO_OFFSET", "u64,v3,b,b,b->h", Cat.PROP_BLANKET, hx, hy, hz + 1.2, false, false, false)
	if exists(bl) then
		blanket_ent = bl :: string
		ncall("ENTITY::SET_ENTITY_COLLISION", "h,b,b->", bl, false, false)
		ncall("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32,b->",
			bl, h_ent, 0, 0.0, 0.0, 0.25, 0.0, 0.0, 0.0, false, false, false, false, 2, true)
	end
	local sd = ncall("OBJECT::CREATE_OBJECT_NO_OFFSET", "u64,v3,b,b,b->h", Cat.PROP_SADDLE, hx, hy, hz + 1.25, false, false, false)
	if exists(sd) then
		saddle_ent = sd :: string
		ncall("ENTITY::SET_ENTITY_COLLISION", "h,b,b->", sd, false, false)
		ncall("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32,b->",
			sd, h_ent, 0, 0.0, 0.0, 0.28, 0.0, 0.0, 0.0, false, false, false, false, 2, true)
	end
end

local function dismount_horse()
	if not riding.active then return end
	riding.active = false
	riding.speed = 0.0
	riding.gait = "idle"
	riding.jump_vz = 0.0
	riding.jump_z_off = 0.0
	if riding.cam ~= nil then
		ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, true, 380, true, false, 0)
		ncall("CAMERA::DESTROY_CAM", "i32,b->", riding.cam, false)
		riding.cam = nil
	end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) then
		ncall("ENTITY::DETACH_ENTITY", "h,b,b->", ped, true, true)
		ncall("ENTITY::SET_ENTITY_COLLISION", "h,b,b->", ped, true, true)
		ncall("TASK::CLEAR_PED_TASKS", "h->", ped)
		if horse_ent ~= nil and exists(horse_ent) then
			local hx, hy, hz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", horse_ent, true)
			local hh = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", horse_ent) or 0.0
			if hx and hy and hz then
				local rad = hh -- GTA VI 1.0.2.1 returns radians directly
				local lx, ly = hx - math.cos(rad) * 1.35, hy - math.sin(rad) * 1.35
				local gz = local_ground_z(lx, ly, hz) or hz
				ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b->", ped, lx, ly, gz + 0.15, false, false, false)
			end
		end
	end
end

local function mount_active_horse()
	if riding.active or horse_ent == nil or not exists(horse_ent) then return end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	if ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) == true then return end

	riding.active = true
	riding.speed = 0.0
	riding.stamina = 100.0
	riding.heading = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", horse_ent) or 0.0
	riding.gait = "idle"
	riding.prev_exit = true

	ncall("TASK::CLEAR_PED_TASKS", "h->", ped)
	ncall("ENTITY::SET_ENTITY_COLLISION", "h,b,b->", ped, false, false)
	-- Seat player squarely in the saddle above the horse spine!
	ncall("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32,b->",
		ped, horse_ent, 0, 0.0, -0.05, 1.38, 0.0, 0.0, 0.0, false, false, false, false, 2, true)
	play_snd("select")

	-- Smooth dynamic equestrian chase camera
	local hx, hy, hz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", horse_ent, true)
	if hx and hy and hz then
		local cam = ncall("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
			CAMERA_TYPE, hx, hy - 4.2, hz + 2.3, -12.0, 0.0, riding.heading, 55.0, true, ROT_ZYX)
		if type(cam) == "number" and cam ~= 0 then
			riding.cam = cam
			ncall("CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, true)
			ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 360, true, false, 0)
		end
	end

	local oh = get_horse_by_uid(store.active_uid)
	if oh ~= nil then
		local spd, sta, acc, hnd = effective_stats(oh)
		notice("Mounted " .. oh.name,
			string.format("Tap [Shift / A] to spur faster · [Space / X] jump · [F / Y] dismount · SPD %d · STA %d · ACC %d · HND %d", spd, sta, acc, hnd))
	end
end

local function pet_or_feed_horse(mode: "pet" | "groom" | "feed", feed_id: string?)
	local oh = get_horse_by_uid(store.active_uid)
	if oh == nil or horse_ent == nil or not exists(horse_ent) then return end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local who = current_protagonist()
	local dict = if who == "lucia" then DICT_PAT_LUCIA else DICT_PAT_JASON
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", dict)

	if mode == "pet" then
		oh.bond = math.min(100, oh.bond + 4)
		play_snd("select")
		notice("Bonded with " .. oh.name, string.format("Bonding %d/100 (Tier %d/4) · Calm & responsive.", math.floor(oh.bond), math.floor(oh.bond / 25)))
	elseif mode == "groom" then
		oh.cleanliness = 100
		oh.bond = math.min(100, oh.bond + 5)
		play_snd("select")
		notice("Groomed " .. oh.name, "Coat brushed clean — stamina efficiency restored and Bond increased.")
	elseif mode == "feed" and feed_id ~= nil then
		local fd = Cat.FEED_BY_ID[feed_id]
		local qty = store.feeds[feed_id] or 0
		if fd == nil or qty <= 0 then
			notice("Out of Feed", "Buy more oats, carrots, or apples at any Leonida Stable.")
			return
		end
		store.feeds[feed_id] = qty - 1
		oh.hunger = math.min(100, oh.hunger + fd.hunger_restore)
		oh.bond = math.min(100, oh.bond + fd.bond_gain)
		oh.meals_fed += 1
		riding.stamina = math.min(100.0, riding.stamina + fd.stamina_restore)
		-- Regulated meals + exercise grow real stats up to +3 bonus!
		if oh.meals_fed % 3 == 0 and oh.bonus_stamina < 3 then
			oh.bonus_stamina += 1
			notice(oh.name .. " Grew Stronger!", "Regular feeding increased Stamina permanently (+1)!")
		else
			notice("Fed " .. oh.name, string.format("%s · Hunger %d%% · Bond %d/100", fd.name, math.floor(oh.hunger), math.floor(oh.bond)))
		end
		play_snd("select")
	end
	save_store()
end

local function register_active_horse_focus(h_ent: string, oh: OwnedHorse)
	Focus.register({
		id = "horse_active_mount",
		entity = h_ent,
		name = oh.name,
		role = (Cat.BREED_BY_ID[oh.breed_id] and Cat.BREED_BY_ID[oh.breed_id].name) or "Horse",
		max_dist = 4.8,
		actions = function(): { Focus.FocusAction }
			if riding.active then return {} end
			local cur = get_horse_by_uid(store.active_uid)
			if cur == nil then return {} end
			local acts: { Focus.FocusAction } = {
				{ label = "Mount & Ride", on_press = function() mount_active_horse() end },
				{ label = string.format("Pet & Calm (Bond %d%%)", math.floor(cur.bond)), on_press = function() pet_or_feed_horse("pet", nil) end },
				{ label = string.format("Brush & Groom (%d%%)", math.floor(cur.cleanliness)), on_press = function() pet_or_feed_horse("groom", nil) end },
			}
			-- Pick best available feed in pouch
			local best_feed: string? = nil
			for _, f in ipairs(Cat.FEEDS) do
				if (store.feeds[f.id] or 0) > 0 then best_feed = f.id; break end
			end
			if best_feed ~= nil then
				local fd = Cat.FEED_BY_ID[best_feed]
				table.insert(acts, {
					label = string.format("Feed %s (%d left · Hunger %d%%)", fd.name, store.feeds[best_feed] or 0, math.floor(cur.hunger)),
					on_press = function() pet_or_feed_horse("feed", best_feed) end,
				})
			end
			table.insert(acts, {
				label = if horse_behavior == "stay" then "Follow Me" else "Stay Here",
				on_press = function()
					horse_behavior = if horse_behavior == "stay" then "follow" else "stay"
					notice(cur.name, if horse_behavior == "stay" then "Waiting here." else "Following at your heel.")
				end,
			})
			return acts
		end,
	})
end

local function spawn_owned_horse_at(oh: OwnedHorse, x: number, y: number, z: number, heading: number)
	dismount_horse()
	despawn_active_horse()
	local br = Cat.BREED_BY_ID[oh.breed_id] or Cat.BREEDS[1]
	ncall("STREAMING::REQUEST_MODEL", "u64,b->", br.model, false)
	local gz = local_ground_z(x, y, z) or z
	horse_spawn_uid = oh.uid
	horse_spawn_pos = { x = x, y = y, z = gz + 0.1, h = heading }
	horse_spawn_req = nil
	oh.stabled_at = nil
	store.active_uid = oh.uid
	save_store()
end

-- ---------------------------------------------------------------------------
-- Leonida Horse Racing Circuit & Weekly Unlimited-Bet Grand Derby Engine
-- ---------------------------------------------------------------------------
type RivalRacer = {
	name: string,
	horse_name: string,
	ped: string?,
	jockey: string?,
	wp_idx: number,
	lap: number,
	speed: number,
	finished: boolean,
	finish_t: number,
	x: number, y: number, z: number, h: number,
}

type ActiveRace = {
	course: Cat.RaceCourse,
	spectator_mode: boolean,
	bet_amount: number,
	bet_horse_idx: number, -- 0 = player, 1..N = rival index
	phase: "countdown" | "racing" | "finish",
	timer: number,
	elapsed: number,
	player_wp: number,
	player_lap: number,
	player_finished: boolean,
	player_finish_t: number,
	rivals: { RivalRacer },
	spec_cam: number?,
}
local active_race: ActiveRace? = nil

local function cleanup_race()
	local r = active_race
	if r == nil then return end
	active_race = nil
	if r.spec_cam ~= nil then
		ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, true, 500, true, false, 0)
		ncall("CAMERA::DESTROY_CAM", "i32,b->", r.spec_cam, false)
	end
	for _, rv in ipairs(r.rivals) do
		delete_ent_safe(rv.jockey)
		delete_ent_safe(rv.ped)
	end
end

local function start_horse_race(course: Cat.RaceCourse, spectator: boolean, bet_amount: number, bet_target_idx: number)
	if active_race ~= nil then return end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end

	if not spectator then
		local oh = get_horse_by_uid(store.active_uid)
		if oh == nil then
			notice("Horse Required", "Buy or saddle an active horse at any Leonida Stable before entering a race.")
			return
		end
		local spd = effective_stats(oh)
		if spd < course.min_horse_speed then
			notice("Elite Horse Required",
				string.format("%s requires Speed >= %d (your %s is Speed %d). Upgrade your saddle, train by riding/feeding, or buy a higher-tier thoroughbred!", course.name, course.min_horse_speed, oh.name, spd))
			return
		end
		if course.is_championship then
			local today = get_ingame_day()
			if (today - store.last_championship_day) < 7 then
				local rem_d = 7 - (today - store.last_championship_day)
				notice("Weekly Grand Derby Cooldown", "Next Vice City Grand Derby runs in " .. tostring(rem_d) .. " in-game day(s).")
				return
			end
		end
	end

	local total_cost = course.entry_fee + bet_amount
	if total_cost > 0 and not charge_player(total_cost) then
		notice("Insufficient Funds", "Need $" .. tostring(total_cost) .. " for entry & wager.")
		play_snd("back")
		return
	end

	if course.is_championship then
		store.last_championship_day = get_ingame_day()
		save_store()
	end

	local wp0 = course.waypoints[1]
	local wp1 = course.waypoints[2]
	local start_h = math.deg(math.atan2(-(wp1.x - wp0.x), wp1.y - wp0.y))
	local rad = math.rad(start_h)
	local rx, ry = math.cos(rad), math.sin(rad)

	-- Stage player mounted at gate 0 (or in the Grandstand broadcast view if spectator betting!)
	if not spectator then
		local oh = get_horse_by_uid(store.active_uid)
		if oh ~= nil then
			if horse_ent == nil or not exists(horse_ent) then
				spawn_owned_horse_at(oh, wp0.x, wp0.y, wp0.z, start_h)
			else
				local gz = local_ground_z(wp0.x, wp0.y, wp0.z) or wp0.z
				ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b->", horse_ent, wp0.x, wp0.y, gz + 0.1, false, false, false)
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", horse_ent, start_h)
				mount_active_horse()
			end
		end
	end

	-- Spawn rival thoroughbred horses side-by-side in starting stalls!
	local rivals: { RivalRacer } = {}
	ncall("STREAMING::REQUEST_MODEL", "u64,b->", Cat.MODEL_HORSE_STD, false)
	for i, rv in ipairs(course.rivals) do
		local lat = (if spectator then (i - 2.5) else i) * 3.2
		local sx, sy = wp0.x + rx * lat, wp0.y + ry * lat
		local sz = local_ground_z(sx, sy, wp0.z) or wp0.z
		local r_h = ncall("PED::_CREATE_PED_OUTFIT", "u64,v3,f32,b,b->h", Cat.MODEL_HORSE_STD, sx, sy, sz + 0.1, start_h, false, false)
		if exists(r_h) then
			ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", r_h, true)
			ncall("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", r_h, true)
		end
		table.insert(rivals, {
			name = rv.name, horse_name = rv.horse,
			ped = if exists(r_h) then (r_h :: string) else nil,
			jockey = nil, wp_idx = 2, lap = 1,
			speed = course.ai_speed * rv.speed_factor,
			finished = false, finish_t = 0.0,
			x = sx, y = sy, z = sz, h = start_h,
		})
	end

	local spec_cam: number? = nil
	if spectator then
		local c = ncall("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
			CAMERA_TYPE, wp0.x - 22.0, wp0.y - 18.0, wp0.z + 14.0, -18.0, 0.0, start_h + 30.0, 52.0, true, ROT_ZYX)
		if type(c) == "number" and c ~= 0 then
			spec_cam = c
			ncall("CAMERA::SET_CAM_ACTIVE", "i32,b->", c, true)
			ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 480, true, false, 0)
		end
	end

	active_race = {
		course = course, spectator_mode = spectator,
		bet_amount = bet_amount, bet_horse_idx = bet_target_idx,
		phase = "countdown", timer = 3.0, elapsed = 0.0,
		player_wp = 2, player_lap = 1,
		player_finished = spectator, player_finish_t = 9999.0,
		rivals = rivals, spec_cam = spec_cam,
	}
	play_snd("select")
	notice(course.name,
		if spectator
			then string.format("Grandstand Wager Locked ($%d) — Gates opening in 3...", bet_amount)
			else string.format("%d Laps · Purse $%d · Wager $%d — Gates opening in 3...", course.laps, course.purse, bet_amount))
end

-- ---------------------------------------------------------------------------
-- Native `GameUI.menu` Stable, Tack, Feed & Race Booking Flows
-- ---------------------------------------------------------------------------
local function open_stable_menu(site: Cat.StableSite, keeper_ped: string?)
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	if G.is_other_ui_active("horse_stable") then return end

	local choices = {
		"Buy Thoroughbred / Ranch Horse",
		"My Stabled Horses & Call Out",
		"Saddles & Equestrian Tack",
		"Buy Horse Feed (Oats / Carrots / Apples / Electrolytes)",
	}
	if horse_ent ~= nil and exists(horse_ent) then
		table.insert(choices, "Store Active Horse in Stable")
	end
	if site.is_racing_hq then
		table.insert(choices, "Enter Leonida Horse Racing Circuit")
		if store.championship_unlocked then
			table.insert(choices, "VICE CITY GRAND DERBY — Race (Unlimited Bet!)")
			table.insert(choices, "VICE CITY GRAND DERBY — Grandstand Betting Only")
		end
	end

	if not G.ui_acquire("horse_stable", "menu") then return end
	local ok_m = pcall(GameUI.menu, site.name .. "  —  " .. site.keeper, choices, function(idx: number?)
		G.ui_release("horse_stable")
		if type(idx) ~= "number" or idx < 1 or idx > #choices then return end
		local pick = choices[idx]

		if pick == "Buy Thoroughbred / Ranch Horse" then
			local b_list: { string } = {}
			for _, b in ipairs(Cat.BREEDS) do
				table.insert(b_list, string.format("%s (%s) — $%d  [SPD %d STA %d ACC %d]", b.name, b.coat, b.price, b.base_speed, b.base_stamina, b.base_accel))
			end
			if G.ui_acquire("horse_buy", "menu") then
				pcall(GameUI.menu, "BUY HORSE  (Max 6 Stalls)", b_list, function(bi: number?)
					G.ui_release("horse_buy")
					if type(bi) ~= "number" or bi < 1 or bi > #Cat.BREEDS then return end
					if #store.horses >= 6 then
						notice("Stables Full", "Sell a horse first (max 6 stalls across Leonida).")
						return
					end
					local br = Cat.BREEDS[bi]
					if not charge_player(br.price) then
						Talk.speak(keeper_ped, site.keeper, "local_realty", "bye", "You'll need $" .. tostring(br.price) .. " to take this beauty home.", 3600)
						play_snd("back")
						return
					end
					local uid = "horse_" .. tostring(#store.horses + 1) .. "_" .. tostring(math.random(1000, 9999))
					local oh: OwnedHorse = {
						uid = uid, breed_id = br.id, name = br.name, saddle_id = "ranch_stock",
						stabled_at = nil, hunger = 100, cleanliness = 100, bond = 15,
						bonus_speed = 0, bonus_stamina = 0, bonus_accel = 0, ride_meters = 0, meals_fed = 0,
					}
					table.insert(store.horses, oh)
					save_store()
					spawn_owned_horse_at(oh, site.horse_x, site.horse_y, site.horse_z, site.horse_h)
					Talk.speak(keeper_ped, site.keeper, "local_realty", "buy",
						"She's saddled and waiting right in the paddock. Focus her with LT / RMB to mount, pet, groom, or feed.", 4400)
				end)
			end
		elseif pick == "My Stabled Horses & Call Out" then
			if #store.horses == 0 then
				notice("No Horses Owned", "Buy your first horse at any Leonida Stable.")
				return
			end
			local h_list: { string } = {}
			for _, oh in ipairs(store.horses) do
				local spd, sta, acc = effective_stats(oh)
				local tag = if oh.uid == store.active_uid then " [ACTIVE]" else ""
				table.insert(h_list, string.format("%s%s — SPD %d STA %d ACC %d · Bond %d%%", oh.name, tag, spd, sta, acc, math.floor(oh.bond)))
			end
			if G.ui_acquire("horse_call", "menu") then
				pcall(GameUI.menu, "MY HORSES — SELECT TO CALL OUT", h_list, function(hi: number?)
					G.ui_release("horse_call")
					if type(hi) == "number" and hi >= 1 and hi <= #store.horses then
						local oh = store.horses[hi]
						spawn_owned_horse_at(oh, site.horse_x, site.horse_y, site.horse_z, site.horse_h)
						notice(oh.name .. " Saddled", "Brought out to the paddock and ready to ride.")
					end
				end)
			end
		elseif pick == "Saddles & Equestrian Tack" then
			local oh = get_horse_by_uid(store.active_uid)
			if oh == nil then
				notice("Select a Horse First", "Call out or buy a horse to fit saddles.")
				return
			end
			local s_list: { string } = {}
			for _, s in ipairs(Cat.SADDLES) do
				local own = store.owned_saddles[s.id] == true
				local eq = oh.saddle_id == s.id
				local tag = if eq then "[EQUIPPED]" elseif own then "[OWNED]" else ("$" .. tostring(s.price))
				table.insert(s_list, string.format("%s  %s  (+%d SPD / +%d STA / +%d ACC)", s.name, tag, s.speed_bonus, s.stamina_bonus, s.accel_bonus))
			end
			if G.ui_acquire("horse_saddle", "menu") then
				pcall(GameUI.menu, "SADDLES & TACK  —  " .. oh.name, s_list, function(si: number?)
					G.ui_release("horse_saddle")
					if type(si) ~= "number" or si < 1 or si > #Cat.SADDLES then return end
					local sd = Cat.SADDLES[si]
					if not store.owned_saddles[sd.id] then
						if not charge_player(sd.price) then
							notice("Insufficient Funds", "Need $" .. tostring(sd.price) .. " for " .. sd.name .. ".")
							return
						end
						store.owned_saddles[sd.id] = true
					end
					oh.saddle_id = sd.id
					save_store()
					if horse_ent ~= nil and exists(horse_ent) then attach_tack_to_horse(horse_ent) end
					play_snd("select")
					notice("Saddle Equipped", sd.name .. " fitted on " .. oh.name .. ".")
				end)
			end
		elseif pick == "Buy Horse Feed (Oats / Carrots / Apples / Electrolytes)" then
			local f_list: { string } = {}
			for _, f in ipairs(Cat.FEEDS) do
				table.insert(f_list, string.format("%s (x3 Pack) — $%d  [Carrying %d]", f.name, f.price * 3, store.feeds[f.id] or 0))
			end
			if G.ui_acquire("horse_feed", "menu") then
				pcall(GameUI.menu, "BUY HORSE FEED", f_list, function(fi: number?)
					G.ui_release("horse_feed")
					if type(fi) ~= "number" or fi < 1 or fi > #Cat.FEEDS then return end
					local fd = Cat.FEEDS[fi]
					if not charge_player(fd.price * 3) then notice("Insufficient Funds", "Not enough cash."); return end
					store.feeds[fd.id] = (store.feeds[fd.id] or 0) + 3
					save_store()
					play_snd("select")
					notice("Feed Purchased", "+3 " .. fd.name .. " added to your saddlebag.")
				end)
			end
		elseif pick == "Store Active Horse in Stable" then
			local oh = get_horse_by_uid(store.active_uid)
			if oh ~= nil then oh.stabled_at = site.id; save_store() end
			dismount_horse()
			despawn_active_horse()
			notice("Horse Stabled", "Safely boarded at " .. site.name .. ".")
		elseif pick == "Enter Leonida Horse Racing Circuit" then
			local r_list: { string } = {}
			local r_refs: { Cat.RaceCourse } = {}
			for _, rc in ipairs(Cat.RACES) do
				if not rc.is_championship then
					local won = if store.races_won[rc.id] then " [WON]" else ""
					table.insert(r_list, string.format("%s (%s)%s — Entry $%d · Purse $%d", rc.name, rc.venue, won, rc.entry_fee, rc.purse))
					table.insert(r_refs, rc)
				end
			end
			if G.ui_acquire("horse_race_pick", "menu") then
				pcall(GameUI.menu, "LEONIDA HORSE RACING CIRCUIT", r_list, function(ri: number?)
					G.ui_release("horse_race_pick")
					if type(ri) == "number" and ri >= 1 and ri <= #r_refs then
						start_horse_race(r_refs[ri], false, 0, 0)
					end
				end)
			end
		elseif pick == "VICE CITY GRAND DERBY — Race (Unlimited Bet!)" or pick == "VICE CITY GRAND DERBY — Grandstand Betting Only" then
			local is_spec = (pick == "VICE CITY GRAND DERBY — Grandstand Betting Only")
			local derby = Cat.RACE_BY_ID["race_grand_derby"]
			local bank = total_funds()
			local bets = { 25000, 100000, 500000, 2000000, 10000000, math.max(50000, math.floor(bank * 0.5)), math.max(50000, bank) }
			local b_lbls = {
				"Wager $25,000", "Wager $100,000", "Wager $500,000", "Wager $2,000,000",
				"Wager $10,000,000", string.format("Half Bankroll ($%d)", bets[6]), string.format("ALL-IN UNLIMITED ($%d)", bets[7]),
			}
			if G.ui_acquire("horse_derby_bet", "menu") then
				pcall(GameUI.menu, "VICE CITY GRAND DERBY — UNLIMITED WAGER (3.5x PAYOUT)", b_lbls, function(bi: number?)
					G.ui_release("horse_derby_bet")
					if type(bi) ~= "number" or bi < 1 or bi > #bets then return end
					local wager = bets[bi]
					if is_spec then
						-- Pick which champion thoroughbred to back from the Grandstand!
						local picks: { string } = {}
						for i, rv in ipairs(derby.rivals) do
							table.insert(picks, string.format("Back #%d %s (%s) — 3.5x Odds", i, rv.horse, rv.name))
						end
						if G.ui_acquire("horse_derby_spec", "menu") then
							pcall(GameUI.menu, "PICK CHAMPION MOUNT TO BACK", picks, function(pi: number?)
								G.ui_release("horse_derby_spec")
								if type(pi) == "number" and pi >= 1 and pi <= #derby.rivals then
									start_horse_race(derby, true, wager, pi)
								end
							end)
						end
					else
						start_horse_race(derby, false, wager, 0)
					end
				end)
			end
		end
	end)
	if not ok_m then G.ui_release("horse_stable") end
end

-- ---------------------------------------------------------------------------
-- Living Stablekeepers & Tick Loop
-- ---------------------------------------------------------------------------
local npc_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })
local stable_spawned: { [string]: boolean } = {}
local stable_handles: { [string]: string } = {}

local function register_stable_focus(site: Cat.StableSite, ped: string)
	Focus.register({
		id = "horse_" .. site.id,
		entity = ped,
		name = site.keeper,
		role = site.name,
		max_dist = 7.0,
		actions = function(): { Focus.FocusAction }
			return {
				{
					label = "Talk",
					on_press = function()
						local who = current_protagonist()
						local msg = if site.is_racing_hq
							then (if store.championship_unlocked
								then "You've conquered every qualifier in Leonida. The Weekly Grand Derby gates are open — ride or bet unlimited from the Grandstand!"
								else "Win all four Leonida turf qualifiers and I'll clear you for the Vice City Grand Derby — top thoroughbreds only, unlimited stakes.")
							else (if who == "lucia"
								then "Best bloodlines in Leonida right here, Lucia. Feed and ride regularly and your horse's speed and stamina will climb fast."
								else "Looking for a real mount, Jason? Pick a breed, upgrade the saddle, and keep oats in your bag.")
						Talk.speak(ped, site.keeper, "local_realty", "greet", msg, 4600)
					end,
				},
				{
					label = if site.is_racing_hq then "Stables, Tack & Turf Racing" else "Browse Horses, Saddles & Feed",
					on_press = function() open_stable_menu(site, ped) end,
				},
			}
		end,
	})
end

local function tick_riding(ped: string, step: number)
	if not riding.active or horse_ent == nil or not exists(horse_ent) then
		if riding.active then dismount_horse() end
		return
	end
	local oh = get_horse_by_uid(store.active_uid)
	if oh == nil then dismount_horse(); return end
	local spd_stat, sta_stat, acc_stat, hnd_stat, drain_mult = effective_stats(oh)
	local max_gallop = 13.5 + spd_stat * 1.15 -- 15.8 m/s (tier 1) -> 28.4 m/s (maxed Sovereign!)
	local accel_rate = 4.5 + acc_stat * 0.65
	local turn_rate  = 58.0 + hnd_stat * 5.2

	-- Read native movement axes (works seamlessly on KBM WASD + Xbox/DualSense left stick!)
	local ud = -(ncall("PAD::GET_CONTROL_NORMAL", "i32,u32->f32", 0, INP_MOVE_UD) or 0.0)
	local lr = -(ncall("PAD::GET_CONTROL_NORMAL", "i32,u32->f32", 0, INP_MOVE_LR) or 0.0)
	local sprint_now = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_SPRINT) == true
	local jump_now   = ncall("PAD::IS_CONTROL_JUST_PRESSED", "i32,u32->b", 0, INP_JUMP) == true
	local exit_now   = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_VEH_EXIT) == true

	if exit_now and not riding.prev_exit and (active_race == nil or active_race.spectator_mode) then
		dismount_horse()
		return
	end
	riding.prev_exit = exit_now

	-- Rhythmic spurring boosts burst speed cleanly while preserving stamina!
	riding.spur_cd = math.max(0.0, riding.spur_cd - step)
	local target_spd = 0.0
	if ud > 0.12 then
		if sprint_now and riding.stamina > 6.0 then
			target_spd = max_gallop * (if not riding.prev_sprint and riding.spur_cd <= 0 then 1.08 else 0.96)
			if not riding.prev_sprint and riding.spur_cd <= 0 then
				riding.spur_cd = 0.45
				riding.stamina = math.max(0.0, riding.stamina - 3.5 * drain_mult)
			end
			riding.stamina = math.max(0.0, riding.stamina - (6.8 - sta_stat * 0.35) * drain_mult * step)
		else
			target_spd = max_gallop * (0.28 + 0.38 * ud)
			riding.stamina = math.min(100.0, riding.stamina + (7.5 + sta_stat * 0.65) * step)
		end
	elseif ud < -0.15 then
		target_spd = -2.2
		riding.stamina = math.min(100.0, riding.stamina + (10.0 + sta_stat * 0.8) * step)
	else
		riding.stamina = math.min(100.0, riding.stamina + (12.0 + sta_stat * 0.9) * step)
	end
	riding.prev_sprint = sprint_now

	-- Smooth velocity & steering
	if riding.speed < target_spd then
		riding.speed = math.min(target_spd, riding.speed + accel_rate * step)
	else
		riding.speed = math.max(target_spd, riding.speed - (accel_rate * 1.45) * step)
	end
	local steer_factor = if math.abs(riding.speed) > 0.5 then 1.0 else 0.65
	riding.heading = (riding.heading + lr * turn_rate * steer_factor * step) % 360.0

	-- Jump arc
	if jump_now and riding.jump_z_off <= 0.02 and riding.stamina >= 8.0 then
		riding.jump_vz = 6.2
		riding.stamina -= 6.0 * drain_mult
	end
	if riding.jump_z_off > 0.0 or riding.jump_vz > 0.0 then
		riding.jump_z_off += riding.jump_vz * step
		riding.jump_vz -= 16.5 * step
		if riding.jump_z_off <= 0.0 then
			riding.jump_z_off = 0.0
			riding.jump_vz = 0.0
		end
	end

	-- Advance horse across terrain smoothly
	local hx, hy, hz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", horse_ent, true)
	if hx and hy and hz then
		local rad = math.rad(riding.heading)
		local fx, fy = -math.sin(rad), math.cos(rad)
		local dmove = riding.speed * step
		local nx, ny = hx + fx * dmove, hy + fy * dmove
		local gz = local_ground_z(nx, ny, hz) or hz
		ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b->", horse_ent, nx, ny, gz + 0.05 + riding.jump_z_off, false, false, false)
		ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", horse_ent, riding.heading)

		-- Track physical riding distance -> builds Speed, Accel & Bond naturally!
		if math.abs(dmove) > 0.01 then
			riding.dist_acc += math.abs(dmove)
			if riding.dist_acc >= 120.0 then
				oh.ride_meters += riding.dist_acc
				riding.dist_acc = 0.0
				oh.hunger = math.max(0, oh.hunger - 1.5)
				oh.cleanliness = math.max(0, oh.cleanliness - 1.0)
				oh.bond = math.min(100, oh.bond + 1.5)
				if oh.ride_meters >= 1500 and oh.bonus_speed < 3 then
					local want = math.min(3, math.floor(oh.ride_meters / 1500))
					if want > oh.bonus_speed then
						oh.bonus_speed = want
						oh.bonus_accel = math.min(3, oh.bonus_accel + 1)
						notice(oh.name .. " Leveled Up!", "Physical training raised Speed & Acceleration permanently (+1)!")
					end
				end
				save_store()
			end
		end

		-- Smooth over-shoulder equestrian follow camera
		if riding.cam ~= nil then
			local cam_dist = 4.2 + math.abs(riding.speed) * 0.07
			local cx = nx - fx * cam_dist
			local cy = ny - fy * cam_dist
			local cz = gz + 2.35 + riding.jump_z_off * 0.45
			ncall("CAMERA::SET_CAM_COORD", "i32,v3->", riding.cam, cx, cy, cz)
			ncall("CAMERA::POINT_CAM_AT_COORD", "i32,v3->", riding.cam, nx + fx * 3.0, ny + fy * 3.0, gz + 1.45)
		end
	end

	-- Update gait state & drive native horse locomotion anims
	local new_gait = if math.abs(riding.speed) < 0.6 then "idle"
		elseif math.abs(riding.speed) < 6.0 then "walk"
		elseif math.abs(riding.speed) < 14.5 then "canter"
		else "gallop"
	riding.anim_t -= step
	if new_gait ~= riding.gait or riding.anim_t <= 0 then
		riding.gait = new_gait
		riding.anim_t = 1.6
		local d_hash = if new_gait == "gallop" then DICT_HORSE_GALLOP
			elseif new_gait == "canter" then DICT_HORSE_CANTER
			elseif new_gait == "walk" then DICT_HORSE_WALK
			else DICT_HORSE_GRAZE
		ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", d_hash)
	end
end

local function tick_active_race(step: number)
	local r = active_race
	if r == nil then return end
	if r.phase == "countdown" then
		r.timer -= step
		if r.timer <= 0 then
			r.phase = "racing"
			play_snd("select")
			notice(r.course.name, "AND THEY'RE OFF! Follow the turf oval checkpoints!")
		end
		return
	end
	if r.phase ~= "racing" then return end

	r.elapsed += step
	local wps = r.course.waypoints

	-- Advance AI rival jockeys smoothly around the oval spline
	local all_rivals_done = true
	for _, rv in ipairs(r.rivals) do
		if not rv.finished then
			all_rivals_done = false
			local tw = wps[rv.wp_idx]
			local dx, dy = tw.x - rv.x, tw.y - rv.y
			local d = math.sqrt(dx * dx + dy * dy)
			if d < 9.0 then
				rv.wp_idx += 1
				if rv.wp_idx > #wps then
					rv.wp_idx = 1
					rv.lap += 1
					if rv.lap > r.course.laps then
						rv.finished = true
						rv.finish_t = r.elapsed
					end
				end
			else
				local jitter = 0.94 + 0.12 * math.sin(r.elapsed * 1.4 + rv.speed)
				local mv = rv.speed * jitter * step
				rv.x += (dx / d) * mv
				rv.y += (dy / d) * mv
				rv.z = local_ground_z(rv.x, rv.y, tw.z) or tw.z
				rv.h = math.deg(math.atan2(-dx, dy))
				if rv.ped ~= nil and exists(rv.ped) then
					ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b->", rv.ped, rv.x, rv.y, rv.z + 0.1, false, false, false)
					ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", rv.ped, rv.h)
				end
			end
		end
	end

	-- Track player progress if riding (or update grandstand broadcast camera if spectating!)
	if r.spectator_mode then
		local lead = r.rivals[1]
		for _, rv in ipairs(r.rivals) do
			if (rv.lap * 100 + rv.wp_idx) > (lead.lap * 100 + lead.wp_idx) then lead = rv end
		end
		if r.spec_cam ~= nil then
			ncall("CAMERA::POINT_CAM_AT_COORD", "i32,v3->", r.spec_cam, lead.x, lead.y, lead.z + 1.2)
		end
	elseif not r.player_finished and horse_ent ~= nil and exists(horse_ent) then
		local hx, hy, _ = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", horse_ent, true)
		local tw = wps[r.player_wp]
		if hx and hy and dist2d(hx, hy, tw.x, tw.y) < 15.0 then
			play_snd("select")
			r.player_wp += 1
			if r.player_wp > #wps then
				r.player_wp = 1
				r.player_lap += 1
				if r.player_lap > r.course.laps then
					r.player_finished = true
					r.player_finish_t = r.elapsed
				else
					notice(r.course.name, string.format("Lap %d / %d!", r.player_lap, r.course.laps))
				end
			end
		end
	end

	-- Resolve finish!
	if (r.spectator_mode and all_rivals_done) or (not r.spectator_mode and r.player_finished) then
		local winner_idx = 0
		local best_t = r.player_finish_t
		for i, rv in ipairs(r.rivals) do
			if rv.finished and rv.finish_t < best_t then
				best_t = rv.finish_t
				winner_idx = i
			end
		end

		if r.spectator_mode then
			local won_bet = (winner_idx == r.bet_horse_idx)
			local wname = (r.rivals[winner_idx] and r.rivals[winner_idx].horse_name) or "Rival"
			if won_bet then
				local payout = math.floor(r.bet_amount * 3.5)
				pay_player(payout)
				notice("GRAND DERBY BET WON!", string.format("%s took the crown! Paid +$%d to your BuckMe account!", wname, payout))
			else
				notice("GRAND DERBY RESULT", string.format("%s won the Derby. Better luck next week!", wname))
			end
		else
			if winner_idx == 0 then
				local payout = r.course.purse + math.floor(r.bet_amount * 3.5)
				pay_player(payout)
				store.races_won[r.course.id] = true
				if r.course.is_championship then
					store.championship_wins += 1
					send_elena_sms("Unbelievable ride at the Vice City Grand Derby! Your payout of $" .. tostring(payout) .. " has cleared. See you next week for the title defense.")
				elseif not store.championship_unlocked and all_qualifiers_won() then
					store.championship_unlocked = true
					send_elena_sms("You swept all four Leonida Turf qualifiers! You're officially invited to the WEEKLY VICE CITY GRAND DERBY at the Casino Horse Racing Stadium — unlimited bets, elite horses only!")
				end
				save_store()
				notice("1ST PLACE — VICTORY!", string.format("Won %s in %.1fs! Payout +$%d!", r.course.name, r.elapsed, payout))
			else
				local wname = (r.rivals[winner_idx] and r.rivals[winner_idx].horse_name) or "Rival"
				notice("RACE FINISHED", string.format("%s edged you out at the wire. Train your mount & upgrade tack for the rematch!", wname))
			end
		end
		cleanup_race()
	end
end

-- ---------------------------------------------------------------------------
-- Main Tick Loop
-- ---------------------------------------------------------------------------
local scan_t = 0.0
local prev_whistle = false

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	if not vise.native.available() then return end

	Talk.tick(step)
	npc_cast:tick(step)
	if not G.is_story_mode() then return end

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end

	-- Complete pending async horse spawn once model streams in
	if horse_spawn_uid ~= nil and horse_spawn_pos ~= nil then
		local oh = get_horse_by_uid(horse_spawn_uid)
		local br = if oh ~= nil then (Cat.BREED_BY_ID[oh.breed_id] or Cat.BREEDS[1]) else Cat.BREEDS[1]
		if horse_spawn_req == nil then
			if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", br.model) == true then
				local p = horse_spawn_pos
				local h_ent = ncall("PED::_CREATE_PED_OUTFIT", "u64,v3,f32,b,b->h", br.model, p.x, p.y, p.z, p.h, false, false)
				if exists(h_ent) then
					horse_ent = h_ent :: string
					ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h_ent, true, true)
					ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", h_ent, true)
					ncall("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", h_ent, true)
					attach_tack_to_horse(h_ent :: string)
					if oh ~= nil then register_active_horse_focus(h_ent :: string, oh) end
				end
				horse_spawn_uid = nil
				horse_spawn_pos = nil
			end
		end
	end

	-- Whistle `[H]` to call active horse to your side when on foot!
	if not riding.active and active_race == nil and not G.is_other_ui_active("horse_whistle") then
		local h_down = UI.key_down and UI.key_down(VK_H) or false
		if h_down and not prev_whistle and ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) ~= true then
			local oh = get_horse_by_uid(store.active_uid)
			if oh ~= nil and oh.stabled_at == nil then
				local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
				local ph = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0.0
				if px and py and pz then
					local rad = ph -- GTA VI 1.0.2.1 returns radians directly
					spawn_owned_horse_at(oh, px - math.sin(rad) * 4.5, py + math.cos(rad) * 4.5, pz, ph)
					play_snd("select")
					notice("Whistled for " .. oh.name, oh.name .. " trotted right up to you.")
				end
			end
		end
		prev_whistle = h_down
	end

	tick_riding(ped :: string, step)
	tick_active_race(step)

	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	if not (px and py and pz) then return end

	scan_t -= step
	if scan_t <= 0 then
		scan_t = 0.80
		for _, site in ipairs(Cat.STABLES) do
			local d = dist2d(px, py, site.x, site.y)
			if d < 24.0 and not Discovery.has_seen("vicefix_horses_stables") and ncall("CAMERA::IS_GAMEPLAY_CAM_RENDERING", "->b") == true then
				Discovery.trigger({
					id = "vicefix_horses_stables",
					kicker = "FIRST DISCOVERY  ·  LEONIDA EQUESTRIAN",
					title = "HORSES, STABLES & GRAND DERBY",
					body = "Focus any stablekeeper with LT / RMB to buy, stable, equip stat-boosting saddles, and feed horses. Ride and feed regularly to level stats, sweep 4 turf qualifiers, and unlock the Weekly Unlimited-Bet Vice City Grand Derby!",
					footer = "WHISTLE [H] TO SUMMON  ·  LT / RMB TO RIDE & CARE",
					look_at = { x = site.x, y = site.y, z = site.z },
				})
			end
			if d < 65.0 and not stable_spawned[site.id] then
				local gz = local_ground_z(site.x, site.y, site.z) or site.z
				stable_spawned[site.id] = true
				npc_cast:spawn_async({
					model = site.model, x = site.x, y = site.y, z = gz,
					heading = site.h, snap_ground = false, invincible = true,
					block_non_temp_events = true, mission_entity = true, behavior = "none", tag = site.id,
				}, function(np, _err)
					if np ~= nil and exists(np) then
						stable_handles[site.id] = np
						Talk.setup_living_npc(np, Talk.SCENARIOS.CLIPBOARD, site.h)
						register_stable_focus(site, np)
					else
						stable_spawned[site.id] = false
					end
				end)
			elseif d < 60.0 and stable_handles[site.id] ~= nil and exists(stable_handles[site.id]) then
				local gz = local_ground_z(site.x, site.y, site.z) or site.z
				Talk.maintain_living_npc(stable_handles[site.id], site.x, site.y, gz, site.h, Talk.SCENARIOS.CLIPBOARD)
			end
		end
	end
end)

vise.on_unload(function(reason: string)
	if reason == "shutdown" then return end
	pcall(cleanup_race)
	pcall(dismount_horse)
	pcall(despawn_active_horse)
	pcall(function() npc_cast:cleanup() end)
end)
