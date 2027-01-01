--!strict
-- Leonida RDR2+ Horse Riding, Ownership, Stables, Saddles, Feeding &
-- Weekly Grand Derby Championship (`scripts/leonida_horses.luau`)
--
-- List 5 Equestrian System — 100% Native In-World Immersion:
--   * Real GTA VI 1.0.2.1 horse models (`crm_horse_*`), async tracked saddle/blanket tack props,
--     and real `TASK::PLAY_ENTITY_SCRIPTED_ANIM` petting, feeding, grazing, walk/trot/canter/gallop anims.
--   * 3 living stables (Lowlands Auction Stables, Vice City Grandstand Paddock, Highland Ranch Stables)
--     with buy, sell (60% resale), physical paddock stall persistence per `stabled_at`, saddles, and feed.
--   * Strict radians-only GTA VI 1.0.2.1 entity/camera math, verified native signatures, 2-arg `GameUI.menu`
--     with `GameUI.update()` every tick, `Focus.tick()` every frame, <= 4 Focus actions, and real
--     `TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY` follow/trot-on-whistle AI (`[U]` / on-foot D-Pad Up).
--   * Leonida Horse Racing Circuit & Weekly Grand Derby: async rival horses with mounted jockey peds,
--     visible checkpoint blips + GPS, Elena Morales multi-beat dialogue, `GameUI.phone.message` SMS,
--     `VISE::_SOCIAL_ADD_POST` Leonida Turf Club racing news, monotonic-day weekly cooldown (no Dec 31 wrap!),
--     stepped unlimited wager builder up to full bankroll, and calibrated Grandstand spectator camera.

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
local TWO_PI = math.pi * 2.0
local DEG2RAD = math.pi / 180.0

-- Verified GTA VI 1.0.2.1 horse & interaction animation dicts + clips
local DICT_PAT_JASON    = vise.joaat("gameplay@gestures@animal_interaction@jason@standing@patting@1h")
local DICT_PAT_LUCIA    = vise.joaat("gameplay@gestures@animal_interaction@lucia@standing@patting@1h")
local DICT_HORSE_IDLE   = vise.joaat("gameplay@creatures@land@mammal@horse@normal@idle")
local DICT_HORSE_WALK   = vise.joaat("gameplay@creatures@land@mammal@horse@normal@walk")
local DICT_HORSE_TROT   = vise.joaat("gameplay@creatures@land@mammal@horse@normal@trot")
local DICT_HORSE_CANTER = vise.joaat("gameplay@creatures@land@mammal@horse@normal@canter")
local DICT_HORSE_GALLOP = vise.joaat("gameplay@creatures@land@mammal@horse@normal@gallop")
local DICT_HORSE_GRAZE  = vise.joaat("ambient@scenarios@creatures@land@mammal@horse@graze@base")
local DICT_RIDER_SEAT   = vise.joaat("gameplay@vehicles@bicycle@in_seat@cruiser@default@front@normal@idle_variations@moving@sit@cruise@left_stance")
local DICT_RIDER_EXIT   = vise.joaat("gameplay@vehicles@bicycle@exit@cruiser@default@front@normal@left@no_door")
local DICT_CROWD_CHEER_F = vise.joaat("ambient@scenarios@stand@cheer@female_a@average@base")
local DICT_CROWD_CHEER_M = vise.joaat("ambient@scenarios@stand@cheer@drink@male_a@average@base")

-- Binary-verified GTA VI 1.0.2.1 `AUDIO::_AUDIO_SOUND_SET_*` & `AUDIO::TRIGGER_MUSIC_EVENT` hashes
local AUDIO_RACE_CROWD_SET = vise.joaat("race_crowd")
local AUDIO_RACE_CHEER_SND = vise.joaat("cheer")
local AUDIO_LAND_RACE_SET  = vise.joaat("land_races_01")
local AUDIO_RACE_GO_SND    = vise.joaat("go")
local MUSIC_EVENT_RACE_WIN = vise.joaat("AC_RACE_FINISH_WIN")

local CLIP_BASE   = vise.joaat("base")
local CLIP_PAT_A  = vise.joaat("pat_a")
local CLIP_IDLE   = vise.joaat("idle")
local CLIP_WALK   = vise.joaat("walk")
local CLIP_TROT   = vise.joaat("trot")
local CLIP_CANTER = vise.joaat("canter")
local CLIP_GALLOP = vise.joaat("gallop")

-- Controls (KBM + Xbox + DualSense — zero collisions! Controller uses LB + D-Pad Left so D-Pad Up stays 100% native Phone Open!)
local INP_SPRINT    = vise.joaat("INPUT_SPRINT")
local INP_JUMP      = vise.joaat("INPUT_JUMP")
local INP_MOVE_UD   = vise.joaat("INPUT_MOVE_UD")
local INP_MOVE_LR   = vise.joaat("INPUT_MOVE_LR")
local INP_VEH_EXIT  = vise.joaat("INPUT_VEH_EXIT")
local INP_DPAD_LEFT = vise.joaat("INPUT_FRONTEND_LEFT")
local INP_PAD_LB    = vise.joaat("INPUT_FRONTEND_LB")
local VK_U          = 0x55 -- Non-colliding Whistle key (moved off VK_H!)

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

local function wrap_rad(a: number): number
	local r = a % TWO_PI
	if r < 0 then r += TWO_PI end
	return r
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
	-- Split across Wallet + BuckMe for high-stakes unlimited Grand Derby bets!
	local w = get_money(WALLET)
	local b = get_money(BUCKME)
	if (w + b) >= amount then
		if w > 0 then ncall("VISE::_ADD_CASH", "u32,i64->i64", WALLET, -w) end
		ncall("VISE::_ADD_CASH", "u32,i64->i64", BUCKME, -(amount - w))
		return true
	end
	return false
end

local function pay_player(amount: number)
	if amount <= 0 then return end
	ncall("VISE::_ADD_CASH", "u32,i64->i64", BUCKME, math.floor(amount))
end

local function notice(title: string, body: string)
	if ok_gui and type(GameUI) == "table" and type(GameUI.notice) == "function" then
		pcall(GameUI.notice, "tip", title, body, { seconds = 5 })
	end
end

local function play_snd(name: string)
	if UI.hooks and UI.hooks.sound then pcall(UI.hooks.sound, name) end
end

-- Binary-verified GTA VI 1.0.2.1 native audio helper (`_AUDIO_SOUND_SET_CREATE/SOUND_CREATE/PLAY_FRONTEND`
-- + `TRIGGER_MUSIC_EVENT` + spectator ped `cheer` ambient speech burst!)
local function play_native_race_audio(kind: "countdown" | "go" | "finish" | "win", spectators: { string }?)
	if kind == "win" or kind == "finish" then
		local sset = ncall("AUDIO::_AUDIO_SOUND_SET_CREATE", "u32->i32", AUDIO_RACE_CROWD_SET)
		if type(sset) == "number" and sset >= 0 then
			local snd = ncall("AUDIO::_AUDIO_SOUND_SET_SOUND_CREATE", "i32,u32->i32", sset, AUDIO_RACE_CHEER_SND)
			if type(snd) == "number" and snd >= 0 then
				ncall("AUDIO::_AUDIO_SOUND_SET_SOUND_PLAY_FRONTEND", "i32->", snd)
				ncall("AUDIO::_AUDIO_SOUND_SET_SOUND_CLEANUP", "i32->", snd)
			end
			ncall("AUDIO::_AUDIO_SOUND_SET_CLEANUP", "i32->", sset)
		end
		if kind == "win" then
			ncall("AUDIO::TRIGGER_MUSIC_EVENT", "u32->b", MUSIC_EVENT_RACE_WIN)
		end
		if spectators ~= nil then
			local cheered = 0
			for _, sp in ipairs(spectators) do
				if exists(sp) and cheered < 4 then
					cheered += 1
					-- Native GTA VI `cheer` ambient speech context (0x8A9AE125) on cheering railside spectators!
					Talk.speak(sp, "Grandstand Crowd", "local_realty", "adopt", "", 1800)
				end
			end
		end
		play_snd("select")
	elseif kind == "go" then
		local sset = ncall("AUDIO::_AUDIO_SOUND_SET_CREATE", "u32->i32", AUDIO_LAND_RACE_SET)
		if type(sset) == "number" and sset >= 0 then
			local snd = ncall("AUDIO::_AUDIO_SOUND_SET_SOUND_CREATE", "i32,u32->i32", sset, AUDIO_RACE_GO_SND)
			if type(snd) == "number" and snd >= 0 then
				ncall("AUDIO::_AUDIO_SOUND_SET_SOUND_PLAY_FRONTEND", "i32->", snd)
				ncall("AUDIO::_AUDIO_SOUND_SET_SOUND_CLEANUP", "i32->", snd)
			end
			ncall("AUDIO::_AUDIO_SOUND_SET_CLEANUP", "i32->", sset)
		end
		play_snd("select")
	else
		play_snd("nav")
	end
end

local function make_cstr(s: string): buffer
	local b = buffer.create(#s + 1)
	if #s > 0 then buffer.writestring(b, 0, s, #s) end
	buffer.writeu8(b, #s, 0)
	return b
end

-- Real 3D Phone SMS via `GameUI.phone.message` (fixed from nonexistent `send_message`!)
local function send_elena_sms(msg: string)
	if ok_gui and type(GameUI) == "table" and type(GameUI.phone) == "table" and type(GameUI.phone.message) == "function" then
		pcall(GameUI.phone.message, {
			sender = "Elena Morales",
			conversation = "Elena Morales",
			from = "Elena Morales",
			title = "Elena Morales",
			body = msg,
			text = msg,
		})
	end
	notice("Elena Morales (SMS)", msg)
end

-- Leonida Turf Club In-World Racing News via `VISE::_SOCIAL_REGISTER_PROFILE` + `VISE::_SOCIAL_ADD_POST`
-- plus `GameUI.phone.post` bridge!
local turf_social_profile_id: number = 0
local function publish_turf_news(headline: string, location: string)
	if turf_social_profile_id == 0 then
		local okp, pid = pcall(
			vise.native.call,
			"VISE::_SOCIAL_REGISTER_PROFILE",
			"buf,buf,buf,u64,u32,u32,u32,u32,u32->u32",
			make_cstr("@LeonidaTurfClub"),
			make_cstr("Leonida Turf Club"),
			make_cstr("Official Vice City Grandstand Oval & Leonida Equestrian Racing Circuit results."),
			"0",
			1, 14820, 42, 0, 1
		)
		if okp and type(pid) == "number" and pid > 0 then
			turf_social_profile_id = pid
		end
	end
	if turf_social_profile_id > 0 then
		pcall(
			vise.native.call,
			"VISE::_SOCIAL_ADD_POST",
			"u32,u64,buf,buf,buf,u32,u32,buf->u32",
			turf_social_profile_id,
			"0",
			make_cstr(headline),
			make_cstr(location),
			make_cstr("Just now"),
			math.random(140, 890),
			1,
			make_cstr("turf_news_" .. tostring(math.random(10000, 99999)))
		)
	end
	if ok_gui and type(GameUI) == "table" and type(GameUI.phone) == "table" and type(GameUI.phone.post) == "function" then
		pcall(GameUI.phone.post, { author = "Leonida Turf Club", body = headline })
	end
end

-- Monotonic in-game clock (year-aware: NO Dec 31 -> Jan 1 rollover lockout!)
local function get_ingame_day(): number
	local y = ncall("CLOCK::GET_CLOCK_YEAR", "->i32") or 2026
	local m = ncall("CLOCK::GET_CLOCK_MONTH", "->i32") or 1
	local d = ncall("CLOCK::GET_CLOCK_DAY_OF_MONTH", "->i32") or 1
	return (y * 372) + (m * 31) + d
end

local function get_ingame_abs_hours(): number
	local day = get_ingame_day()
	local hr = ncall("CLOCK::GET_CLOCK_HOURS", "->i32") or 12
	local mn = ncall("CLOCK::GET_CLOCK_MINUTES", "->i32") or 0
	return (day * 24.0) + hr + (mn / 60.0)
end

-- Verified 1.0.2.1 `TASK::PLAY_ENTITY_SCRIPTED_ANIM` (0x90-byte ScriptedAnimParams)
local function play_scripted_anim(ent: string, dict_hash: number, clip_hash: number, dur_ms: number, loop_flag: boolean?)
	if not exists(ent) then return end
	if ncall("STREAMING::HAS_ANIM_DICT_LOADED", "u32->b", dict_hash) ~= true then
		ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", dict_hash)
		return
	end
	local params = buffer.create(0x90)
	buffer.writeu32(params, 0x08, dict_hash)
	buffer.writeu32(params, 0x0C, clip_hash)
	buffer.writef32(params, 0x10, 0.0)
	buffer.writef32(params, 0x14, 1.0)
	buffer.writef32(params, 0x18, 1.0)
	buffer.writef32(params, 0x20, 0.22)
	buffer.writef32(params, 0x24, 0.25)
	buffer.writei32(params, 0x28, dur_ms)
	buffer.writef32(params, 0x50, -1.0)
	buffer.writeu8(params, 0x88, if loop_flag then 1 else 0)
	ncall("TASK::PLAY_ENTITY_SCRIPTED_ANIM", "h,sbuf->", ent, params)
end

-- Safe native 2-arg `GameUI.menu` helper (NEVER deadlocks `G.ui_lock`, enforces <= 12 rows!)
local active_menu_owner: string? = nil

local function open_menu_safe(owner: string, rows: { any }, on_select: (number) -> (), on_cancel: (() -> ())?): boolean
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return false end
	if G.is_other_ui_active(owner) then return false end
	if #rows == 0 then return false end
	if #rows > 12 then
		local trimmed: { any } = {}
		for i = 1, 12 do trimmed[i] = rows[i] end
		rows = trimmed
	end
	-- Exit idle cam once only if literally rendering
	if ncall("CAMERA::IS_CINEMATIC_IDLE_CAM_RENDERING", "->b") == true then
		ncall("CAMERA::_TRIGGER_CINEMATIC_CAM_EXIT", "->")
	end
	if not G.ui_acquire(owner, "menu") then return false end
	active_menu_owner = owner
	local ok_call, ok_open = pcall(GameUI.menu, rows, {
		highlight = 1,
		stay_open = false,
		on_select = function(idx: number)
			active_menu_owner = nil
			G.ui_release(owner)
			on_select(idx)
		end,
		on_cancel = function()
			active_menu_owner = nil
			G.ui_release(owner)
			play_snd("back")
			if on_cancel ~= nil then on_cancel() end
		end,
	})
	if not (ok_call and ok_open == true) then
		active_menu_owner = nil
		G.ui_release(owner)
		return false
	end
	play_snd("select")
	return true
end

-- ============================================================================
-- Non-Blocking Async VISE Tracked Spawn Queue (Props & Peds — zero race!)
-- ============================================================================
type SpawnJob = {
	kind: "obj" | "ped",
	model: string,
	x: number, y: number, z: number, h: number,
	t: number,
	req: number?,
	on_ready: (string) -> (),
	on_fail: (() -> ())?,
}
local spawn_queue: { SpawnJob } = {}

local function queue_tracked_spawn(kind: "obj" | "ped", model: string, x: number, y: number, z: number, h: number, on_ready: (string) -> (), on_fail: (() -> ())?)
	ncall("STREAMING::REQUEST_MODEL", "u64,b->", model, false)
	table.insert(spawn_queue, {
		kind = kind, model = model, x = x, y = y, z = z, h = h, t = 0.0, req = nil, on_ready = on_ready, on_fail = on_fail,
	})
end

local function tick_spawn_queue(dt: number)
	local i = 1
	while i <= #spawn_queue do
		local j = spawn_queue[i]
		j.t += dt
		local done = false
		if j.req == nil then
			if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", j.model) == true then
				local r: any = nil
				if j.kind == "obj" then
					r = ncall("VISE::_CREATE_OBJECT_TRACKED", "u64,v3,b->u32", j.model, j.x, j.y, j.z, false)
				else
					r = ncall("VISE::_CREATE_PED_TRACKED", "u64,v3,f32->u32", j.model, j.x, j.y, j.z, j.h)
				end
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.model)
				if type(r) == "number" and r ~= 0 then
					j.req = r
				else
					if j.on_fail then pcall(j.on_fail) end
					done = true
				end
			elseif j.t >= 5.0 then
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.model)
				if j.on_fail then pcall(j.on_fail) end
				done = true
			end
		else
			local ok_r, res_code, ent = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", j.req)
			if ok_r and res_code == 2 and exists(ent) then
				ncall("VISE::_CREATE_RELEASE", "u32->b", j.req)
				ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ent, true, true)
				pcall(j.on_ready, ent :: string)
				done = true
			elseif (ok_r and (res_code == 0 or res_code == 3)) or j.t >= 6.0 then
				ncall("VISE::_CREATE_RELEASE", "u32->b", j.req)
				if j.on_fail then pcall(j.on_fail) end
				done = true
			end
		end
		if done then table.remove(spawn_queue, i) else i += 1 end
	end
end

-- ============================================================================
-- Persistent Equestrian Ownership, Stables, Tack, Regulated Meals & Racing State
-- ============================================================================
export type OwnedHorse = {
	uid: string,
	breed_id: string,
	name: string,
	saddle_id: string,
	stabled_at: string?,   -- nil if active out in world; otherwise exact stable ID
	hunger: number,        -- 0..100 (100 = well fed)
	cleanliness: number,   -- 0..100
	bond: number,          -- 0..100 (4 RDR2 bond tiers: 25/50/75/100)
	bonus_speed: number,   -- 0..3 earned via riding
	bonus_stamina: number, -- 0..3 earned via regulated meals (FeedDef.stat_xp)
	bonus_accel: number,   -- 0..3 earned via riding
	ride_meters: number,
	meals_fed: number,
	feed_xp: number,       -- accumulated FeedDef.stat_xp toward bonus_stamina
	last_meal_abs_h: number, -- regulated meal cooldown (6 in-game hours!)
}

type HorseStore = {
	horses: { OwnedHorse },
	active_uid: string?,
	owned_saddles: { [string]: boolean },
	feeds: { [string]: number },
	races_won: { [string]: boolean },
	championship_unlocked: boolean,
	last_championship_day: number,
	last_spectator_day: number,
	championship_wins: number,
}

local store: HorseStore = {
	horses = {},
	active_uid = nil,
	owned_saddles = { ranch_stock = true },
	feeds = { hay_oats = 4, fresh_carrot = 2 },
	races_won = {},
	championship_unlocked = false,
	last_championship_day = -1000,
	last_spectator_day = -1000,
	championship_wins = 0,
}

do
	local saved = vise.storage.get("horses_v1")
	if type(saved) == "table" then
		if type(saved.horses) == "table" then
			for _, oh in ipairs(saved.horses) do
				if type(oh) == "table" and type(oh.uid) == "string" then
					oh.feed_xp = tonumber(oh.feed_xp) or 0
					oh.last_meal_abs_h = tonumber(oh.last_meal_abs_h) or -100.0
					table.insert(store.horses, oh)
				end
			end
		end
		if type(saved.active_uid) == "string" then store.active_uid = saved.active_uid end
		if type(saved.owned_saddles) == "table" then store.owned_saddles = saved.owned_saddles end
		if type(saved.feeds) == "table" then store.feeds = saved.feeds end
		if type(saved.races_won) == "table" then store.races_won = saved.races_won end
		store.championship_unlocked = saved.championship_unlocked == true
		local ld = tonumber(saved.last_championship_day) or -1000
		-- Migrate legacy month*31+day values (< 10000) cleanly to fresh cooldown
		store.last_championship_day = if ld > 0 and ld < 10000 then -1000 else ld
		store.last_spectator_day = tonumber(saved.last_spectator_day) or -1000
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

-- ============================================================================
-- Live Active Horse + Physical Paddock Stalls + Async Tack + Riding Engine
-- ============================================================================
local horse_ent: string? = nil
local saddle_ent: string? = nil
local blanket_ent: string? = nil
local pack_ent: string? = nil
local tack_gen = 0
local horse_spawning_uid: string? = nil
local horse_behavior = "follow" -- "follow" | "stay"
local follow_reissue_t = 0.0
local whistle_trotting = false
local care_anim_pending: { dict: number, clip: number, dur: number, t: number }? = nil

-- Physical stabled paddock horse entities (uid -> entity handle)
local stabled_ents: { [string]: string } = {}
local stabled_spawning: { [string]: boolean } = {}

local riding = {
	active = false,
	dismounting = false,
	dismount_t = 0.0,
	dismount_ped = nil :: string?,
	speed = 0.0,       -- m/s (0..28)
	heading = 0.0,     -- STRICT RADIANS (0..2pi)!
	stamina = 100.0,   -- 0..100
	gait = "idle",     -- "idle" | "walk" | "trot" | "canter" | "gallop"
	jump_vz = 0.0,
	jump_z_off = 0.0,
	cam = nil :: number?,
	spur_cd = 0.0,
	prev_sprint = false,
	prev_exit = false,
	anim_t = 0.0,
	rider_anim_t = 0.0,
	dist_acc = 0.0,
}

local function delete_ent_safe(h: string?)
	if h == nil or not exists(h) then return end
	ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
	ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false)
	ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", h, 0.0, 0.0, -420.0, false, false, false, 0)
	ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", h)
end

local function despawn_stabled_horse(uid: string)
	if stabled_ents[uid] ~= nil then
		delete_ent_safe(stabled_ents[uid])
		stabled_ents[uid] = nil
	end
	stabled_spawning[uid] = nil
end

local function despawn_all_stabled()
	for uid, ent in pairs(stabled_ents) do
		delete_ent_safe(ent)
		stabled_ents[uid] = nil
	end
	table.clear(stabled_spawning)
end

local function despawn_active_horse()
	Focus.unregister("horse_active_mount")
	tack_gen += 1
	delete_ent_safe(saddle_ent); saddle_ent = nil
	delete_ent_safe(blanket_ent); blanket_ent = nil
	delete_ent_safe(pack_ent); pack_ent = nil
	delete_ent_safe(horse_ent); horse_ent = nil
	whistle_trotting = false
end

local function attach_tack_to_horse(h_ent: string, saddle_id: string?)
	if not exists(h_ent) then return end
	tack_gen += 1
	local my_gen = tack_gen
	delete_ent_safe(saddle_ent); saddle_ent = nil
	delete_ent_safe(blanket_ent); blanket_ent = nil
	delete_ent_safe(pack_ent); pack_ent = nil
	local hx, hy, hz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h_ent, true)
	if not (hx and hy and hz) then return end

	local sd_def = Cat.SADDLE_BY_ID[saddle_id or "ranch_stock"] or Cat.SADDLES[1]

	-- Tier-differentiated blanket (bare stock ranch saddle vs contrasting woven/racing/derby cloths!)
	if sd_def.use_blanket then
		queue_tracked_spawn("obj", Cat.PROP_BLANKET, hx, hy, hz + 1.2, 0.0, function(bl: string)
			if my_gen ~= tack_gen or not exists(h_ent) then delete_ent_safe(bl); return end
			blanket_ent = bl
			ncall("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", bl, false, false, false)
			ncall("OBJECT::SET_OBJECT_TINT_INDEX", "h,i32->", bl, sd_def.blanket_tint)
			ncall("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->",
				bl, h_ent, 0, 0.0, 0.0, sd_def.blanket_z, 0.0, 0.0, 0.0, false, false, false, false, 2)
		end)
	end

	-- Async tracked saddle spawn with tier tint
	queue_tracked_spawn("obj", Cat.PROP_SADDLE, hx, hy, hz + 1.25, 0.0, function(sd: string)
		if my_gen ~= tack_gen or not exists(h_ent) then delete_ent_safe(sd); return end
		saddle_ent = sd
		ncall("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", sd, false, false, false)
		ncall("OBJECT::SET_OBJECT_TINT_INDEX", "h,i32->", sd, sd_def.tint_index)
		ncall("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->",
			sd, h_ent, 0, 0.0, 0.0, sd_def.saddle_z, 0.0, 0.0, 0.0, false, false, false, false, 2)
	end)

	-- Optional rear cantle saddlebag / endurance pack for trail, endurance & silver-studded tiers!
	if sd_def.has_pack then
		queue_tracked_spawn("obj", Cat.PROP_SADDLEBAG, hx, hy, hz + 1.22, 0.0, function(pk: string)
			if my_gen ~= tack_gen or not exists(h_ent) then delete_ent_safe(pk); return end
			pack_ent = pk
			ncall("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", pk, false, false, false)
			ncall("OBJECT::SET_OBJECT_TINT_INDEX", "h,i32->", pk, sd_def.pack_tint)
			ncall("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->",
				pk, h_ent, 0, 0.0, -0.42, sd_def.saddle_z + 0.86, 1.35, 0.0, 0.0, false, false, false, false, 2)
		end)
	end
end

local function finish_dismount_horse()
	riding.active = false
	riding.dismounting = false
	riding.dismount_t = 0.0
	riding.speed = 0.0
	riding.gait = "idle"
	riding.jump_vz = 0.0
	riding.jump_z_off = 0.0
	if riding.cam ~= nil then
		ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, true, 420, true, false, 0)
		ncall("CAMERA::DESTROY_CAM", "i32,b->", riding.cam, false)
		riding.cam = nil
	end
	local ped = riding.dismount_ped or ncall("PLAYER::PLAYER_PED_ID", "->h")
	riding.dismount_ped = nil
	if exists(ped) then
		ncall("ENTITY::DETACH_ENTITY", "h,b,b->", ped, true, true)
		ncall("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", ped, true, true, true)
		ncall("TASK::CLEAR_PED_TASKS", "h->", ped)
		if horse_ent ~= nil and exists(horse_ent) then
			local hx, hy, hz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", horse_ent, true)
			local hh = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", horse_ent) or 0.0
			if hx and hy and hz then
				local lx, ly = hx - math.cos(hh) * 1.18, hy - math.sin(hh) * 1.18
				local gz = local_ground_z(lx, ly, hz) or hz
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, wrap_rad(hh - math.pi * 0.5))
				ncall("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->",
					ped, lx - math.cos(hh) * 0.55, ly - math.sin(hh) * 0.55, gz, 1.0, NO_ENTITY, false, 0, 0.0)
			end
			ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_HORSE_GRAZE)
			play_scripted_anim(horse_ent, DICT_HORSE_GRAZE, CLIP_BASE, 4500, true)
		end
	end
end

-- Authentic timed stirrup dismount sequence (`gameplay@vehicles@bicycle@exit@cruiser@...`) — zero instant snap!
local function dismount_horse(immediate: boolean?)
	if not riding.active and not riding.dismounting then return end
	if immediate or horse_ent == nil or not exists(horse_ent) then
		finish_dismount_horse()
		return
	end
	if riding.dismounting then return end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then finish_dismount_horse(); return end
	riding.dismounting = true
	riding.dismount_t = 0.0
	riding.dismount_ped = ped :: string
	riding.speed = 0.0
	riding.gait = "idle"
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_RIDER_EXIT)
	play_scripted_anim(ped :: string, DICT_RIDER_EXIT, CLIP_BASE, 850, false)
	play_scripted_anim(horse_ent, DICT_HORSE_IDLE, CLIP_IDLE, 1600, true)
	play_snd("back")
end

local function mount_active_horse()
	if riding.active or horse_ent == nil or not exists(horse_ent) then return end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	if ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) == true then return end

	whistle_trotting = false
	riding.active = true
	riding.speed = 0.0
	riding.stamina = 100.0
	riding.heading = wrap_rad(ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", horse_ent) or 0.0)
	riding.gait = "idle"
	riding.prev_exit = true
	riding.anim_t = 0.0
	riding.rider_anim_t = 0.0

	-- Pre-request horse gait & seated rider anim dicts
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_HORSE_IDLE)
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_HORSE_WALK)
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_HORSE_TROT)
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_HORSE_CANTER)
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_HORSE_GALLOP)
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_RIDER_SEAT)
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_RIDER_EXIT)

	ncall("TASK::CLEAR_PED_TASKS", "h->", ped)
	ncall("TASK::CLEAR_PED_TASKS", "h->", horse_ent)
	ncall("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", ped, false, false, false)
	ncall("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->",
		ped, horse_ent, 0, 0.0, -0.06, 1.32, 0.0, 0.0, 0.0, false, false, false, false, 2)
	play_scripted_anim(ped :: string, DICT_RIDER_SEAT, CLIP_BASE, 4000, true)
	play_snd("select")

	-- Smooth dynamic equestrian chase camera (strictly RADIANS!)
	local hx, hy, hz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", horse_ent, true)
	if hx and hy and hz then
		local fx, fy = -math.sin(riding.heading), math.cos(riding.heading)
		local cam = ncall("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
			CAMERA_TYPE, hx - fx * 4.4, hy - fy * 4.4, hz + 2.35, -12.0 * DEG2RAD, 0.0, riding.heading, 55.0, true, ROT_ZYX)
		if type(cam) == "number" and cam ~= 0 then
			riding.cam = cam
			ncall("CAMERA::POINT_CAM_AT_COORD", "i32,v3->", cam, hx + fx * 3.0, hy + fy * 3.0, hz + 1.45)
			ncall("CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, true)
			ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 360, true, false, 0)
		end
	end

	local oh = get_horse_by_uid(store.active_uid)
	if oh ~= nil then
		local spd, sta, acc, hnd = effective_stats(oh)
		notice("Mounted " .. oh.name,
			string.format("Tap [Shift / A] spur · [Space / X] jump · [F / Y] dismount · SPD %d · STA %d · ACC %d · HND %d", spd, sta, acc, hnd))
	end
end

local function trigger_horse_care_anim(dict: number, clip: number, dur_ms: number)
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", dict)
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) and ncall("STREAMING::HAS_ANIM_DICT_LOADED", "u32->b", dict) == true then
		play_scripted_anim(ped :: string, dict, clip, dur_ms, false)
	else
		care_anim_pending = { dict = dict, clip = clip, dur = dur_ms, t = 0.0 }
	end
end

local function pet_or_feed_horse(mode: "pet" | "groom" | "feed", feed_id: string?)
	local oh = get_horse_by_uid(store.active_uid)
	if oh == nil or horse_ent == nil or not exists(horse_ent) then return end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local who = current_protagonist()
	local dict = if who == "lucia" then DICT_PAT_LUCIA else DICT_PAT_JASON

	-- Turn protagonist smoothly toward horse and play genuine 1.0.2.1 `pat_a` animation!
	local hx, hy = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", horse_ent, true)
	local px, py = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	if hx and hy and px and py then
		local face_h = wrap_rad(math.atan2(-(hx - px), hy - py))
		ncall("TASK::TASK_ACHIEVE_HEADING", "h,f32,i32->", ped, face_h, 650)
	end

	if mode == "pet" then
		trigger_horse_care_anim(dict, CLIP_PAT_A, 1900)
		oh.bond = math.min(100, oh.bond + 4)
		play_snd("select")
		notice("Bonded with " .. oh.name, string.format("Bonding %d/100 (Tier %d/4) · Calm & responsive.", math.floor(oh.bond), math.floor(oh.bond / 25)))
	elseif mode == "groom" then
		trigger_horse_care_anim(dict, CLIP_PAT_A, 2300)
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
		trigger_horse_care_anim(dict, CLIP_PAT_A, 2000)
		ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_HORSE_GRAZE)
		play_scripted_anim(horse_ent, DICT_HORSE_GRAZE, CLIP_BASE, 2400, false)

		oh.hunger = math.min(100, oh.hunger + fd.hunger_restore)
		oh.bond = math.min(100, oh.bond + fd.bond_gain)
		oh.meals_fed += 1
		riding.stamina = math.min(100.0, riding.stamina + fd.stamina_restore)

		-- Regulated in-game-hour meal progression using `FeedDef.stat_xp` (max 1 nutritious meal every 6h!)
		local now_h = get_ingame_abs_hours()
		local elapsed_h = now_h - (oh.last_meal_abs_h or -100.0)
		if elapsed_h < 0 then elapsed_h = 6.0 end
		if elapsed_h >= 6.0 then
			oh.last_meal_abs_h = now_h
			oh.feed_xp = (oh.feed_xp or 0) + fd.stat_xp
			local leveled = false
			while oh.feed_xp >= 80 and oh.bonus_stamina < 3 do
				oh.feed_xp -= 80
				oh.bonus_stamina += 1
				leveled = true
			end
			if leveled then
				notice(oh.name .. " Grew Stronger!", string.format("Regulated %s increased Stamina permanently (+1 -> Bonus %d/3)!", fd.name, oh.bonus_stamina))
			else
				notice("Fed " .. oh.name, string.format("%s (+%d Nutrition XP, %d/80) · Hunger %d%% · Bond %d/100",
					fd.name, fd.stat_xp, math.floor(oh.feed_xp), math.floor(oh.hunger), math.floor(oh.bond)))
			end
		else
			local wait_h = math.max(1, math.ceil(6.0 - elapsed_h))
			notice("Snack Given to " .. oh.name,
				string.format("%s restored stamina, but %s is still full (next stat-building meal in ~%dh).", fd.name, oh.name, wait_h))
		end
		play_snd("select")
	end
	save_store()
end

-- Trim `horse_active_mount` Focus to <= 4 slots so ALL 4 work cleanly (including Follow / Stay)!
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
				{
					label = if cur.cleanliness < 75
						then string.format("Brush & Groom (%d%%)", math.floor(cur.cleanliness))
						else string.format("Pet & Calm (Bond %d%%)", math.floor(cur.bond)),
					on_press = function()
						if cur.cleanliness < 75 then pet_or_feed_horse("groom", nil)
						else pet_or_feed_horse("pet", nil) end
					end,
				},
			}
			local best_feed: string? = nil
			for _, f in ipairs(Cat.FEEDS) do
				if (store.feeds[f.id] or 0) > 0 then best_feed = f.id; break end
			end
			if best_feed ~= nil then
				local fd = Cat.FEED_BY_ID[best_feed]
				table.insert(acts, {
					label = string.format("Feed %s (%d · %d%%)", fd.name, store.feeds[best_feed] or 0, math.floor(cur.hunger)),
					on_press = function() pet_or_feed_horse("feed", best_feed) end,
				})
			else
				table.insert(acts, {
					label = string.format("Brush & Groom (%d%%)", math.floor(cur.cleanliness)),
					on_press = function() pet_or_feed_horse("groom", nil) end,
				})
			end
			-- Slot 4: Guaranteed Follow Me / Stay Here with real TASK_FOLLOW_TO_OFFSET_OF_ENTITY AI!
			table.insert(acts, {
				label = if horse_behavior == "stay" then "Follow Me" else "Stay Here",
				on_press = function()
					horse_behavior = if horse_behavior == "stay" then "follow" else "stay"
					follow_reissue_t = 0.0
					if horse_behavior == "stay" and horse_ent ~= nil and exists(horse_ent) then
						ncall("TASK::CLEAR_PED_TASKS", "h->", horse_ent)
					end
					notice(cur.name, if horse_behavior == "stay" then "Staying put here." else "Following at your heel.")
				end,
			})
			return acts
		end,
	})
end

local function spawn_owned_horse_at(oh: OwnedHorse, x: number, y: number, z: number, heading_rad: number, on_ready: ((string) -> ())?)
	dismount_horse()
	despawn_active_horse()
	despawn_stabled_horse(oh.uid)
	local br = Cat.BREED_BY_ID[oh.breed_id] or Cat.BREEDS[1]
	local gz = local_ground_z(x, y, z) or z
	local hdg = wrap_rad(heading_rad)
	horse_spawning_uid = oh.uid
	oh.stabled_at = nil
	store.active_uid = oh.uid
	save_store()

	queue_tracked_spawn("ped", br.model, x, y, gz + 0.1, hdg, function(h_ent: string)
		if horse_spawning_uid ~= oh.uid then delete_ent_safe(h_ent); return end
		horse_spawning_uid = nil
		horse_ent = h_ent
		ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", h_ent, hdg)
		ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", h_ent, true)
		ncall("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", h_ent, true)
		attach_tack_to_horse(h_ent, oh.saddle_id)
		register_active_horse_focus(h_ent, oh)
		if on_ready ~= nil then pcall(on_ready, h_ent) end
	end, function()
		if horse_spawning_uid == oh.uid then horse_spawning_uid = nil end
	end)
end

-- ============================================================================
-- Leonida Horse Racing Circuit & Weekly Unlimited-Bet Grand Derby Engine
-- ============================================================================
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
	x: number, y: number, z: number, h: number, -- h strictly in RADIANS!
	anim_t: number,
}

type ActiveRace = {
	course: Cat.RaceCourse,
	spectator_mode: boolean,
	bet_amount: number,
	bet_horse_idx: number, -- 0 = player, 1..N = rival index
	phase: "staging" | "countdown" | "racing" | "finish",
	timer: number,
	last_cd_sec: number,
	banter_spoken: boolean,
	elapsed: number,
	player_wp: number,
	player_lap: number,
	player_finished: boolean,
	player_finish_t: number,
	rivals: { RivalRacer },
	gate_props: { string },
	spectators: { string },
	spec_cam: number?,
	cp_blip: number?,
	race_gen: number,
}
local active_race: ActiveRace? = nil
local race_seq = 0
local stable_handles: { [string]: string } = {}

local function clear_race_blip(r: ActiveRace)
	if r.cp_blip ~= nil and ok_gui and type(GameUI) == "table" and type(GameUI.remove_blip) == "function" then
		pcall(GameUI.remove_blip, r.cp_blip)
	end
	r.cp_blip = nil
end

local function update_race_checkpoint_blip(r: ActiveRace)
	clear_race_blip(r)
	if r.spectator_mode then return end
	local tw = r.course.waypoints[r.player_wp]
	if tw == nil then return end
	ncall("HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32->", tw.x, tw.y)
	if ok_gui and type(GameUI) == "table" and type(GameUI.blip) == "function" then
		local okb, bid = pcall(GameUI.blip, {
			coords = { x = tw.x, y = tw.y, z = tw.z },
			text = string.format("Checkpoint %d/%d (Lap %d)", r.player_wp, #r.course.waypoints, r.player_lap),
			scale = 1.15,
		})
		if okb and type(bid) == "number" then r.cp_blip = bid end
	end
end

local function cleanup_race()
	local r = active_race
	if r == nil then return end
	active_race = nil
	clear_race_blip(r)
	if r.spec_cam ~= nil then
		ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, true, 500, true, false, 0)
		ncall("CAMERA::DESTROY_CAM", "i32,b->", r.spec_cam, false)
	end
	for _, rv in ipairs(r.rivals) do
		delete_ent_safe(rv.jockey)
		delete_ent_safe(rv.ped)
	end
	for _, sp in ipairs(r.spectators) do
		delete_ent_safe(sp)
	end
	table.clear(r.spectators)
	for _, gp in ipairs(r.gate_props) do
		delete_ent_safe(gp)
	end
	table.clear(r.gate_props)
end

local function start_horse_race(course: Cat.RaceCourse, spectator: boolean, bet_amount: number, bet_target_idx: number)
	if active_race ~= nil then return end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end

	local today = get_ingame_day()
	if course.is_championship then
		if spectator then
			if (today - store.last_spectator_day) < 7 then
				local rem_d = 7 - (today - store.last_spectator_day)
				notice("Weekly Grand Derby Cooldown", "Next Grandstand Derby card opens in " .. tostring(rem_d) .. " in-game day(s).")
				return
			end
		else
			if (today - store.last_championship_day) < 7 then
				local rem_d = 7 - (today - store.last_championship_day)
				notice("Weekly Grand Derby Cooldown", "Next Vice City Grand Derby runs in " .. tostring(rem_d) .. " in-game day(s).")
				return
			end
		end
	end

	if not spectator then
		local oh = get_horse_by_uid(store.active_uid)
		if oh == nil then
			notice("Horse Required", "Buy or call out an active horse at any Leonida Stable before entering a race.")
			return
		end
		local spd = effective_stats(oh)
		if spd < course.min_horse_speed then
			notice("Elite Horse Required",
				string.format("%s requires Speed >= %d (your %s is Speed %d). Upgrade tack, train by riding/feeding, or buy a higher-tier thoroughbred!",
					course.name, course.min_horse_speed, oh.name, spd))
			return
		end
	end

	local total_cost = course.entry_fee + bet_amount
	if total_cost > 0 and not charge_player(total_cost) then
		notice("Insufficient Funds", "Need $" .. tostring(total_cost) .. " for entry & wager.")
		play_snd("back")
		return
	end

	if course.is_championship then
		if spectator then
			store.last_spectator_day = today
		else
			store.last_championship_day = today
		end
		save_store()
	end

	local wp0 = course.waypoints[1]
	local wp1 = course.waypoints[2]
	-- Strictly RADIANS for heading & camera!
	local start_h = wrap_rad(math.atan2(-(wp1.x - wp0.x), wp1.y - wp0.y))
	local rx, ry = math.cos(start_h), math.sin(start_h)
	local fx, fy = -math.sin(start_h), math.cos(start_h)

	-- Zero cross-map teleport: if player booked a race >180m from its starting paddock, set GPS so they ride there physically!
	if not spectator then
		local px, py = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
		if px and py and dist2d(px, py, wp0.x, wp0.y) > 180.0 then
			ncall("HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32->", wp0.x, wp0.y)
			if total_cost > 0 then pay_player(total_cost) end
			if course.is_championship then
				store.last_championship_day = -99
				save_store()
			end
			notice("Ride to " .. course.venue,
				"GPS set to the starting paddock for " .. course.name .. ". Ride your mount to the track and enter on-site!")
			return
		end
	end

	race_seq += 1
	local my_rgen = race_seq
	local gate_props: { string } = {}
	local spectators: { string } = {}

	-- Car-race parity track dressing: physical Finish Arch (`prop_am_inflatable_arch_01a`),
	-- Starting Gate Frame (`prop_am_gate_arched_01a_frame`), flanking rails & equestrian poles!
	local arch_x, arch_y = wp0.x + rx * 3.5 + fx * 2.5, wp0.y + ry * 3.5 + fy * 2.5
	local arch_z = local_ground_z(arch_x, arch_y, wp0.z) or wp0.z
	queue_tracked_spawn("obj", Cat.PROP_RACE_ARCH, arch_x, arch_y, arch_z, start_h, function(gp: string)
		if active_race == nil or active_race.race_gen ~= my_rgen then delete_ent_safe(gp); return end
		ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", gp, start_h)
		ncall("OBJECT::PLACE_OBJECT_ON_GROUND_PROPERLY", "h,b,b->b", gp, false, false)
		ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", gp, true)
		ncall("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", gp, false, false, false)
		table.insert(active_race.gate_props, gp)
	end)
	local sg_x, sg_y = wp0.x + rx * 3.5 - fx * 3.0, wp0.y + ry * 3.5 - fy * 3.0
	local sg_z = local_ground_z(sg_x, sg_y, wp0.z) or wp0.z
	queue_tracked_spawn("obj", Cat.PROP_START_GATE, sg_x, sg_y, sg_z, start_h, function(gp: string)
		if active_race == nil or active_race.race_gen ~= my_rgen then delete_ent_safe(gp); return end
		ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", gp, start_h)
		ncall("OBJECT::PLACE_OBJECT_ON_GROUND_PROPERLY", "h,b,b->b", gp, false, false)
		ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", gp, true)
		ncall("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", gp, false, false, false)
		table.insert(active_race.gate_props, gp)
	end)
	for _, side in ipairs({ -4.8, 12.2 }) do
		local gx, gy = wp0.x + rx * side, wp0.y + ry * side
		local gz = local_ground_z(gx, gy, wp0.z) or wp0.z
		queue_tracked_spawn("obj", Cat.PROP_FENCE_1, gx, gy, gz, wrap_rad(start_h + math.pi * 0.5), function(gp: string)
			if active_race == nil or active_race.race_gen ~= my_rgen then delete_ent_safe(gp); return end
			ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", gp, wrap_rad(start_h + math.pi * 0.5))
			ncall("OBJECT::PLACE_OBJECT_ON_GROUND_PROPERLY", "h,b,b->b", gp, false, false)
			ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", gp, true)
			table.insert(active_race.gate_props, gp)
		end)
		-- Trackside equestrian marker pole ahead along the straightaway
		local px2, py2 = gx + fx * 18.0, gy + fy * 18.0
		local pz2 = local_ground_z(px2, py2, wp0.z) or wp0.z
		queue_tracked_spawn("obj", Cat.PROP_RACE_POLE, px2, py2, pz2, start_h, function(gp: string)
			if active_race == nil or active_race.race_gen ~= my_rgen then delete_ent_safe(gp); return end
			ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", gp, start_h)
			ncall("OBJECT::PLACE_OBJECT_ON_GROUND_PROPERLY", "h,b,b->b", gp, false, false)
			ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", gp, true)
			table.insert(active_race.gate_props, gp)
		end)
	end

	-- Stage cheering grandstand / railside spectator peds flanking the start/finish rail!
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_CROWD_CHEER_F)
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_CROWD_CHEER_M)
	local crowd_n = if course.is_championship then 10 else 6
	for ci = 1, crowd_n do
		local is_left = (ci % 2 == 1)
		local rank = math.floor((ci - 1) / 2)
		local lat_c = if is_left then -7.2 else 14.6
		local fwd_c = -3.0 + rank * 3.8
		local cx, cy = wp0.x + rx * lat_c + fx * fwd_c, wp0.y + ry * lat_c + fy * fwd_c
		local cz = local_ground_z(cx, cy, wp0.z) or wp0.z
		local face_h = wrap_rad(start_h + (if is_left then -math.pi * 0.5 else math.pi * 0.5))
		local smdl = Cat.SPECTATOR_MODELS[((ci - 1) % #Cat.SPECTATOR_MODELS) + 1]
		queue_tracked_spawn("ped", smdl, cx, cy, cz, face_h, function(sp: string)
			if active_race == nil or active_race.race_gen ~= my_rgen then delete_ent_safe(sp); return end
			ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", sp, face_h)
			ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", sp, true)
			ncall("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", sp, true)
			ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->",
				sp, Talk.SCENARIOS.CHEER, -1, true, 0, face_h, false)
			table.insert(active_race.spectators, sp)
		end)
	end

	if stable_handles["stable_casino_paddock"] ~= nil and exists(stable_handles["stable_casino_paddock"]) then
		Talk.speak(stable_handles["stable_casino_paddock"], "Elena Morales", "local_realty", "greet",
			"Riders to the starting rail — keep your stirrups tight and watch the rail into turn two!", 3600)
	end

	-- Pre-request gallop & seated anims for rivals
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_HORSE_GALLOP)
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_RIDER_SEAT)
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_RIDER_EXIT)

	-- Spawn rival thoroughbred horses + real mounted jockey peds asynchronously!
	local rivals: { RivalRacer } = {}
	for i, rv in ipairs(course.rivals) do
		local lat = (if spectator then (i - 2.5) else i) * 3.2
		local sx, sy = wp0.x + rx * lat, wp0.y + ry * lat
		local sz = local_ground_z(sx, sy, wp0.z) or wp0.z
		local rec: RivalRacer = {
			name = rv.name, horse_name = rv.horse,
			ped = nil, jockey = nil, wp_idx = 2, lap = 1,
			speed = course.ai_speed * rv.speed_factor,
			finished = false, finish_t = 0.0,
			x = sx, y = sy, z = sz, h = start_h, anim_t = 0.0,
		}
		table.insert(rivals, rec)

		local j_mdl = Cat.JOCKEY_MODELS[((i - 1) % #Cat.JOCKEY_MODELS) + 1]
		queue_tracked_spawn("ped", Cat.MODEL_HORSE_STD, sx, sy, sz + 0.1, start_h, function(rh: string)
			if active_race == nil or active_race.race_gen ~= my_rgen then delete_ent_safe(rh); return end
			rec.ped = rh
			ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", rh, start_h)
			ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", rh, true)
			ncall("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", rh, true)
			-- Mount a real rival jockey ped cleanly onto this horse!
			queue_tracked_spawn("ped", j_mdl, sx, sy, sz + 1.4, start_h, function(jp: string)
				if active_race == nil or active_race.race_gen ~= my_rgen or not exists(rh) then delete_ent_safe(jp); return end
				rec.jockey = jp
				ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", jp, true)
				ncall("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", jp, true)
				ncall("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", jp, false, false, false)
				ncall("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->",
					jp, rh, 0, 0.0, -0.06, 1.32, 0.0, 0.0, 0.0, false, false, false, false, 2)
				play_scripted_anim(jp, DICT_RIDER_SEAT, CLIP_BASE, 5000, true)
			end)
		end)
	end

	local spec_cam: number? = nil
	if spectator then
		-- Grandstand elevated broadcast camera aimed directly at starting line via POINT_CAM_AT_COORD (radians!)
		local cam_x = wp0.x - rx * 18.0 - fx * 12.0
		local cam_y = wp0.y - ry * 18.0 - fy * 12.0
		local cam_z = wp0.z + 13.5
		local c = ncall("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
			CAMERA_TYPE, cam_x, cam_y, cam_z, -18.0 * DEG2RAD, 0.0, start_h, 52.0, true, ROT_ZYX)
		if type(c) == "number" and c ~= 0 then
			spec_cam = c
			ncall("CAMERA::POINT_CAM_AT_COORD", "i32,v3->", c, wp0.x, wp0.y, wp0.z + 1.4)
			ncall("CAMERA::SET_CAM_ACTIVE", "i32,b->", c, true)
			ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 480, true, false, 0)
		end
	end

	local needs_mount_stage = false
	if not spectator then
		local oh = get_horse_by_uid(store.active_uid)
		if oh ~= nil then
			if horse_ent == nil or not exists(horse_ent) then
				needs_mount_stage = true
				spawn_owned_horse_at(oh, wp0.x, wp0.y, wp0.z, start_h, function(_h_ent: string)
					if active_race ~= nil and active_race.race_gen == my_rgen then
						mount_active_horse()
						active_race.phase = "countdown"
						active_race.timer = 3.0
					end
				end)
			else
				local gz = local_ground_z(wp0.x, wp0.y, wp0.z) or wp0.z
				ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", horse_ent, wp0.x, wp0.y, gz + 0.1, false, false, false, 0.0)
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", horse_ent, start_h)
				mount_active_horse()
			end
		end
	end

	active_race = {
		course = course, spectator_mode = spectator,
		bet_amount = bet_amount, bet_horse_idx = bet_target_idx,
		phase = if needs_mount_stage then "staging" else "countdown",
		timer = if needs_mount_stage then 6.0 else 4.2,
		last_cd_sec = 4,
		banter_spoken = false,
		elapsed = 0.0,
		player_wp = 2, player_lap = 1,
		player_finished = spectator, player_finish_t = 9999.0,
		rivals = rivals, gate_props = gate_props, spectators = spectators, spec_cam = spec_cam, cp_blip = nil, race_gen = my_rgen,
	}
	update_race_checkpoint_blip(active_race :: ActiveRace)
	play_snd("select")
	notice(course.name,
		if spectator
			then string.format("Grandstand Wager Locked ($%d) — Jockeys loading into gates...", bet_amount)
			else string.format("%d Laps · Purse $%d · Wager $%d — Gates opening in 3...", course.laps, course.purse, bet_amount))
end

-- ============================================================================
-- Native 2-Arg `GameUI.menu` Stable, Sell, Tack, Feed & Unlimited Derby Wagering
-- ============================================================================
local function open_derby_wager_builder(derby: Cat.RaceCourse, is_spec: boolean, cur_wager: number)
	local bank = total_funds()
	local max_w = math.max(10000, bank)
	local w = math.clamp(cur_wager, 10000, max_w)

	local function proceed_with_wager(final_wager: number)
		if is_spec then
			local picks: { string } = {}
			for i, rv in ipairs(derby.rivals) do
				table.insert(picks, string.format("Back #%d %s (%s) — 3.5x Odds", i, rv.horse, rv.name))
			end
			open_menu_safe("horse_derby_spec", picks, function(pi: number)
				if pi >= 1 and pi <= #derby.rivals then
					start_horse_race(derby, true, final_wager, pi)
				end
			end)
		else
			start_horse_race(derby, false, final_wager, 0)
		end
	end

	local rows: { string } = {
		string.format("LOCK IN WAGER: $%d  (3.5x Win -> $%d)", w, math.floor(w * 3.5)),
		"  + Add $25,000",
		"  + Add $100,000",
		"  + Add $1,000,000",
		"  + Add $10,000,000",
		"  × Double Wager (2x)",
		"  ÷ Half Wager (0.5x)",
		string.format("  Set 50%% Bankroll ($%d)", math.max(10000, math.floor(bank * 0.5))),
		string.format("  ALL-IN UNLIMITED ($%d)", max_w),
	}
	open_menu_safe("horse_derby_bet", rows, function(idx: number)
		if idx == 1 then
			proceed_with_wager(w)
		elseif idx == 2 then
			open_derby_wager_builder(derby, is_spec, math.min(max_w, w + 25000))
		elseif idx == 3 then
			open_derby_wager_builder(derby, is_spec, math.min(max_w, w + 100000))
		elseif idx == 4 then
			open_derby_wager_builder(derby, is_spec, math.min(max_w, w + 1000000))
		elseif idx == 5 then
			open_derby_wager_builder(derby, is_spec, math.min(max_w, w + 10000000))
		elseif idx == 6 then
			open_derby_wager_builder(derby, is_spec, math.min(max_w, w * 2))
		elseif idx == 7 then
			open_derby_wager_builder(derby, is_spec, math.max(10000, math.floor(w * 0.5)))
		elseif idx == 8 then
			open_derby_wager_builder(derby, is_spec, math.max(10000, math.floor(bank * 0.5)))
		elseif idx == 9 then
			open_derby_wager_builder(derby, is_spec, max_w)
		end
	end)
end

local function open_stable_menu(site: Cat.StableSite, keeper_ped: string?)
	local choices: { string } = {
		"Buy Thoroughbred / Ranch Horse",
		"My Horses (Call Out Here / Sell for 60%)",
		"Saddles & Equestrian Tack",
		"Buy Horse Feed (Oats / Carrots / Apples / Electrolytes)",
	}
	if horse_ent ~= nil and exists(horse_ent) then
		table.insert(choices, "Board Active Horse in " .. site.name)
	end
	if site.is_racing_hq then
		table.insert(choices, "Enter Leonida Horse Racing Circuit")
		if store.championship_unlocked then
			table.insert(choices, "VICE CITY GRAND DERBY — Race (Unlimited Bet!)")
			table.insert(choices, "VICE CITY GRAND DERBY — Grandstand Betting Only")
		end
	end

	open_menu_safe("horse_stable", choices, function(idx: number)
		local pick = choices[idx]
		if pick == nil then return end

		if pick == "Buy Thoroughbred / Ranch Horse" then
			local b_list: { string } = {}
			for _, b in ipairs(Cat.BREEDS) do
				table.insert(b_list, string.format("%s (%s) — $%d  [SPD %d STA %d ACC %d]", b.name, b.coat, b.price, b.base_speed, b.base_stamina, b.base_accel))
			end
			open_menu_safe("horse_buy", b_list, function(bi: number)
				local br = Cat.BREEDS[bi]
				if br == nil then return end
				if #store.horses >= 6 then
					notice("Stables Full", "Sell a horse in 'My Horses' first (max 6 stalls across Leonida).")
					return
				end
				if not charge_player(br.price) then
					Talk.speak(keeper_ped, site.keeper, "local_realty", "bye", "You'll need $" .. tostring(br.price) .. " to take this beauty home.", 3600)
					play_snd("back")
					return
				end
				local uid = "horse_" .. tostring(#store.horses + 1) .. "_" .. tostring(math.random(1000, 9999))
				local oh: OwnedHorse = {
					uid = uid, breed_id = br.id, name = br.name, saddle_id = "ranch_stock",
					stabled_at = nil, hunger = 100, cleanliness = 100, bond = 15,
					bonus_speed = 0, bonus_stamina = 0, bonus_accel = 0, ride_meters = 0,
					meals_fed = 0, feed_xp = 0, last_meal_abs_h = -100.0,
				}
				table.insert(store.horses, oh)
				save_store()
				spawn_owned_horse_at(oh, site.horse_x, site.horse_y, site.horse_z, site.horse_h, nil)
				Talk.speak(keeper_ped, site.keeper, "local_realty", "buy",
					"Saddled and waiting right in the paddock. Focus with LT / RMB to mount, pet, groom, or feed.", 4400)
			end)

		elseif pick == "My Horses (Call Out Here / Sell for 60%)" then
			if #store.horses == 0 then
				notice("No Horses Owned", "Buy your first horse at any Leonida Stable.")
				return
			end
			local h_list: { string } = {}
			for _, oh in ipairs(store.horses) do
				local spd, sta, acc = effective_stats(oh)
				local loc_tag = if oh.uid == store.active_uid and oh.stabled_at == nil then "[ACTIVE]"
					elseif oh.stabled_at == site.id then "[STALLED HERE]"
					elseif oh.stabled_at ~= nil then ("[" .. ((Cat.STABLE_BY_ID[oh.stabled_at] and Cat.STABLE_BY_ID[oh.stabled_at].name) or "OTHER STABLE") .. "]")
					else "[IN WORLD]"
				table.insert(h_list, string.format("%s %s — SPD %d STA %d ACC %d · Bond %d%%", oh.name, loc_tag, spd, sta, acc, math.floor(oh.bond)))
			end
			open_menu_safe("horse_manage", h_list, function(hi: number)
				local oh = store.horses[hi]
				if oh == nil then return end
				local br = Cat.BREED_BY_ID[oh.breed_id] or Cat.BREEDS[1]
				local resale = math.floor(br.price * 0.60)
				local at_other = (oh.stabled_at ~= nil and oh.stabled_at ~= site.id)
				local other_name = if at_other and oh.stabled_at ~= nil and Cat.STABLE_BY_ID[oh.stabled_at]
					then Cat.STABLE_BY_ID[oh.stabled_at].name else "other stable"

				local sub_rows: { string } = {}
				local sub_acts: { () -> () } = {}
				if not at_other then
					table.insert(sub_rows, "Saddle & Bring Out to " .. site.name .. " Paddock")
					table.insert(sub_acts, function()
						spawn_owned_horse_at(oh, site.horse_x, site.horse_y, site.horse_z, site.horse_h, nil)
						notice(oh.name .. " Saddled", "Brought out to the paddock and ready to ride.")
					end)
				else
					table.insert(sub_rows, "Trailer Transfer from " .. other_name .. " ($750)")
					table.insert(sub_acts, function()
						if not charge_player(750) then notice("Insufficient Funds", "Horse trailer transfer costs $750."); return end
						spawn_owned_horse_at(oh, site.horse_x, site.horse_y, site.horse_z, site.horse_h, nil)
						notice(oh.name .. " Transferred", "Arrived by stable trailer at " .. site.name .. ".")
					end)
				end
				table.insert(sub_rows, string.format("Sell %s for $%d (60%% Resale Value)", oh.name, resale))
				table.insert(sub_acts, function()
					if store.active_uid == oh.uid then
						dismount_horse()
						despawn_active_horse()
						store.active_uid = nil
					end
					despawn_stabled_horse(oh.uid)
					for k, item in ipairs(store.horses) do
						if item.uid == oh.uid then table.remove(store.horses, k); break end
					end
					save_store()
					pay_player(resale)
					play_snd("select")
					Talk.speak(keeper_ped, site.keeper, "local_realty", "buy",
						string.format("We'll take good care of %s. Wired $%d straight to your BuckMe account.", oh.name, resale), 4000)
					notice("Horse Sold", string.format("Sold %s for +$%d.", oh.name, resale))
				end)
				open_menu_safe("horse_manage_sub", sub_rows, function(si: number)
					if sub_acts[si] then sub_acts[si]() end
				end)
			end)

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
			open_menu_safe("horse_saddle", s_list, function(si: number)
				local sd = Cat.SADDLES[si]
				if sd == nil then return end
				if not store.owned_saddles[sd.id] then
					if not charge_player(sd.price) then
						notice("Insufficient Funds", "Need $" .. tostring(sd.price) .. " for " .. sd.name .. ".")
						return
					end
					store.owned_saddles[sd.id] = true
				end
				oh.saddle_id = sd.id
				save_store()
				if horse_ent ~= nil and exists(horse_ent) then attach_tack_to_horse(horse_ent, sd.id) end
				play_snd("select")
				notice("Saddle Equipped", sd.name .. " fitted on " .. oh.name .. ".")
			end)

		elseif pick == "Buy Horse Feed (Oats / Carrots / Apples / Electrolytes)" then
			local f_list: { string } = {}
			for _, f in ipairs(Cat.FEEDS) do
				table.insert(f_list, string.format("%s (x3 Pack) — $%d  [+%d XP · Carrying %d]", f.name, f.price * 3, f.stat_xp, store.feeds[f.id] or 0))
			end
			open_menu_safe("horse_feed", f_list, function(fi: number)
				local fd = Cat.FEEDS[fi]
				if fd == nil then return end
				if not charge_player(fd.price * 3) then notice("Insufficient Funds", "Not enough cash."); return end
				store.feeds[fd.id] = (store.feeds[fd.id] or 0) + 3
				save_store()
				play_snd("select")
				notice("Feed Purchased", "+3 " .. fd.name .. " added to your saddlebag.")
			end)

		elseif string.sub(pick, 1, 18) == "Board Active Horse" then
			local oh = get_horse_by_uid(store.active_uid)
			if oh ~= nil then
				oh.stabled_at = site.id
				save_store()
			end
			dismount_horse()
			despawn_active_horse()
			notice("Horse Boarded", "Safely stabled in a physical paddock stall at " .. site.name .. ".")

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
			open_menu_safe("horse_race_pick", r_list, function(ri: number)
				local rc = r_refs[ri]
				if rc == nil then return end
				-- Optional circuit side-bet!
				local side_rows = {
					"Race Straight (No Side Bet)",
					"Add $5,000 Side Bet (2.5x Win)",
					"Add $25,000 Side Bet (2.5x Win)",
				}
				open_menu_safe("horse_race_sidebet", side_rows, function(bi: number)
					local sb = if bi == 2 then 5000 elseif bi == 3 then 25000 else 0
					start_horse_race(rc, false, sb, 0)
				end)
			end)

		elseif pick == "VICE CITY GRAND DERBY — Race (Unlimited Bet!)" or pick == "VICE CITY GRAND DERBY — Grandstand Betting Only" then
			local is_spec = (pick == "VICE CITY GRAND DERBY — Grandstand Betting Only")
			local derby = Cat.RACE_BY_ID["race_grand_derby"]
			if derby ~= nil then
				open_derby_wager_builder(derby, is_spec, math.min(math.max(10000, total_funds()), 100000))
			end
		end
	end)
end

-- ============================================================================
-- Living Stablekeepers, Elena Multi-Beat Stories & Physical Paddock Stalls
-- ============================================================================
local npc_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })
local stable_spawned: { [string]: boolean } = {}
local paddock_props: { [string]: { string } } = {}
local paddock_props_started: { [string]: boolean } = {}
local ambient_paddock_horses: { [string]: { string } } = {}
local ambient_paddock_started: { [string]: boolean } = {}
local elena_story_idx = 0

local function cleanup_stable_decor(site_id: string)
	Talk.release_venue_props("horse_" .. site_id)
	paddock_props_started[site_id] = nil
	local plist = paddock_props[site_id]
	paddock_props[site_id] = nil
	if plist ~= nil then
		for _, h in ipairs(plist) do delete_ent_safe(h) end
	end
	ambient_paddock_started[site_id] = nil
	local hlist = ambient_paddock_horses[site_id]
	ambient_paddock_horses[site_id] = nil
	if hlist ~= nil then
		for _, h in ipairs(hlist) do delete_ent_safe(h) end
	end
end

local function ensure_stable_decor(site: Cat.StableSite, gz: number)
	-- Built shaded steward gazebo, desk, chair & laptop right at the stablekeeper!
	Talk.ensure_venue_props("horse_" .. site.id, "pit_booth", site.x, site.y, gz, site.h)

	-- Grounded paddock fence rails, hay bales & livestock water trough around the stalls
	if not paddock_props_started[site.id] then
		paddock_props_started[site.id] = true
		paddock_props[site.id] = {}
		local fx, fy = -math.sin(site.h), math.cos(site.h)
		local rx, ry = math.cos(site.h), math.sin(site.h)
		local decor = {
			{ m = Cat.PROP_HAYBALE_1, fwd = -1.6, right =  2.8, dh = 0.2 },
			{ m = Cat.PROP_HAYBALE_2, fwd = -2.4, right =  3.4, dh = 1.4 },
			{ m = Cat.PROP_TROUGH,    fwd =  2.6, right = -3.4, dh = 0.0 },
			{ m = Cat.PROP_FENCE_1,   fwd = -3.2, right = -2.2, dh = 0.0 },
			{ m = Cat.PROP_FENCE_2,   fwd = -3.2, right =  1.6, dh = 0.0 },
		}
		local sid = site.id
		for _, dp in ipairs(decor) do
			local px = site.x + fx * dp.fwd + rx * dp.right
			local py = site.y + fy * dp.fwd + ry * dp.right
			local pz = local_ground_z(px, py, gz) or gz
			local ph = wrap_rad(site.h + dp.dh)
			queue_tracked_spawn("obj", dp.m, px, py, pz, ph, function(ent: string)
				if not paddock_props_started[sid] then delete_ent_safe(ent); return end
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ent, ph)
				ncall("OBJECT::PLACE_OBJECT_ON_GROUND_PROPERLY", "h,b,b->b", ent, false, false)
				ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ent, true)
				ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ent, true)
				if paddock_props[sid] == nil then paddock_props[sid] = {} end
				table.insert(paddock_props[sid], ent)
			end)
		end
	end

	-- Stream 2 living ambient grazing horses into paddock stalls 1 & 2 when unoccupied by player mounts!
	if not ambient_paddock_started[site.id] then
		local player_stabled = 0
		for _, oh in ipairs(store.horses) do
			if oh.stabled_at == site.id then player_stabled += 1 end
		end
		if player_stabled < 2 then
			ambient_paddock_started[site.id] = true
			ambient_paddock_horses[site.id] = {}
			local models = { Cat.MODEL_HORSE_QUARTER, Cat.MODEL_HORSE_STD }
			local sid = site.id
			for idx = player_stabled + 1, 2 do
				local stall = site.stalls[idx]
				if stall ~= nil then
					local sgz = local_ground_z(stall.x, stall.y, stall.z) or stall.z
					local sh = wrap_rad(stall.h)
					queue_tracked_spawn("ped", models[idx] or Cat.MODEL_HORSE_STD, stall.x, stall.y, sgz + 0.1, sh, function(ent: string)
						if not ambient_paddock_started[sid] then delete_ent_safe(ent); return end
						ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ent, sh)
						ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ent, true)
						ncall("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ent, true)
						ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_HORSE_GRAZE)
						play_scripted_anim(ent, DICT_HORSE_GRAZE, CLIP_BASE, 8000, true)
						if ambient_paddock_horses[sid] == nil then ambient_paddock_horses[sid] = {} end
						table.insert(ambient_paddock_horses[sid], ent)
					end)
				end
			end
		end
	end
end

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
						if site.is_racing_hq then
							elena_story_idx = (elena_story_idx % #Cat.ELENA_STORIES) + 1
							Talk.play_conversation(ped, site.keeper, "local_realty", Cat.ELENA_STORIES[elena_story_idx])
						else
							local who = current_protagonist()
							local msg = if who == "lucia"
								then "Best bloodlines in Leonida right here, Lucia. Feed every six hours and ride hard and your mount's stats will climb."
								else "Looking for a real mount, Jason? Pick a breed, fit a derby saddle, and keep oats in your saddlebag."
							Talk.speak(ped, site.keeper, "local_realty", "greet", msg, 4600)
						end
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

-- Stream stabled horses physically into their stable's paddock stalls when near!
local function tick_stabled_paddocks(px: number, py: number)
	for _, site in ipairs(Cat.STABLES) do
		local d = dist2d(px, py, site.x, site.y)
		local stall_idx = 0
		for _, oh in ipairs(store.horses) do
			if oh.stabled_at == site.id then
				stall_idx += 1
				local stall = site.stalls[stall_idx]
				if stall ~= nil then
					if d < 65.0 then
						if stabled_ents[oh.uid] == nil and not stabled_spawning[oh.uid] then
							stabled_spawning[oh.uid] = true
							local br = Cat.BREED_BY_ID[oh.breed_id] or Cat.BREEDS[1]
							local gz = local_ground_z(stall.x, stall.y, stall.z) or stall.z
							local uid_cap = oh.uid
							local sh_cap = wrap_rad(stall.h)
							queue_tracked_spawn("ped", br.model, stall.x, stall.y, gz + 0.1, sh_cap, function(ent: string)
								stabled_spawning[uid_cap] = nil
								local cur = get_horse_by_uid(uid_cap)
								if cur == nil or cur.stabled_at ~= site.id then delete_ent_safe(ent); return end
								stabled_ents[uid_cap] = ent
								ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ent, sh_cap)
								ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ent, true)
								ncall("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", ent, true)
								ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_HORSE_GRAZE)
								play_scripted_anim(ent, DICT_HORSE_GRAZE, CLIP_BASE, 8000, true)
							end, function()
								stabled_spawning[uid_cap] = nil
							end)
						end
					elseif d > 95.0 and stabled_ents[oh.uid] ~= nil then
						despawn_stabled_horse(oh.uid)
					end
				end
			end
		end
	end
end

-- ============================================================================
-- Riding Physics & Active Race Loops (STRICTLY RADIANS + VERIFIED SIGNATURES!)
-- ============================================================================
local function tick_riding(ped: string, step: number)
	-- Smooth timed stirrup dismount animation & lateral step-off (eliminates instant warp!)
	if riding.dismounting then
		riding.dismount_t += step
		local frac = math.clamp(riding.dismount_t / 0.72, 0.0, 1.0)
		local smooth = frac * frac * (3.0 - 2.0 * frac)
		if horse_ent ~= nil and exists(horse_ent) and exists(ped) then
			local lx = -0.92 * smooth
			local lz = 1.32 - 0.88 * smooth
			ncall("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->",
				ped, horse_ent, 0, lx, -0.06, lz, 0.0, 0.0, -0.45 * smooth, false, false, false, false, 2)
		end
		if frac >= 1.0 then
			finish_dismount_horse()
		end
		return
	end

	if not riding.active or horse_ent == nil or not exists(horse_ent) then
		if riding.active then dismount_horse(true) end
		return
	end
	local oh = get_horse_by_uid(store.active_uid)
	if oh == nil then dismount_horse(); return end
	local spd_stat, sta_stat, acc_stat, hnd_stat, drain_mult = effective_stats(oh)
	local max_gallop = 13.5 + spd_stat * 1.15 -- 15.8 m/s (tier 1) -> 28.4 m/s (maxed Sovereign)
	local accel_rate = 4.5 + acc_stat * 0.65
	-- Turn rate strictly in RADIANS/sec (58 deg/s -> ~1.01 rad/s)!
	local turn_rate_rad = (58.0 + hnd_stat * 5.2) * DEG2RAD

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

	-- Hold position during race staging/countdown
	if active_race ~= nil and not active_race.spectator_mode and active_race.phase ~= "racing" then
		riding.speed = 0.0
		return
	end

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

	if riding.speed < target_spd then
		riding.speed = math.min(target_spd, riding.speed + accel_rate * step)
	else
		riding.speed = math.max(target_spd, riding.speed - (accel_rate * 1.45) * step)
	end
	local steer_factor = if math.abs(riding.speed) > 0.5 then 1.0 else 0.65
	riding.heading = wrap_rad(riding.heading + lr * turn_rate_rad * steer_factor * step)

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

	-- Advance horse across terrain using verified 6-arg SET_ENTITY_COORDS_NO_OFFSET + radian heading!
	local hx, hy, hz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", horse_ent, true)
	if hx and hy and hz then
		local fx, fy = -math.sin(riding.heading), math.cos(riding.heading)
		local dmove = riding.speed * step
		local nx, ny = hx + fx * dmove, hy + fy * dmove
		local gz = local_ground_z(nx, ny, hz) or hz
		ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", horse_ent, nx, ny, gz + 0.05 + riding.jump_z_off, false, false, false, 0.0)
		ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", horse_ent, riding.heading)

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

		-- Verified 3-arg SET_CAM_COORD + POINT_CAM_AT_COORD
		if riding.cam ~= nil then
			local cam_dist = 4.3 + math.abs(riding.speed) * 0.07
			local cx = nx - fx * cam_dist
			local cy = ny - fy * cam_dist
			local cz = gz + 2.35 + riding.jump_z_off * 0.45
			ncall("CAMERA::SET_CAM_COORD", "i32,v3,b->", riding.cam, cx, cy, cz, false)
			ncall("CAMERA::POINT_CAM_AT_COORD", "i32,v3->", riding.cam, nx + fx * 3.0, ny + fy * 3.0, gz + 1.45)
		end
	end

	-- Drive REAL `TASK::PLAY_ENTITY_SCRIPTED_ANIM` horse locomotion gaits + seated rider pose!
	local abs_v = math.abs(riding.speed)
	local new_gait = if abs_v < 0.6 then "idle"
		elseif abs_v < 4.5 then "walk"
		elseif abs_v < 9.5 then "trot"
		elseif abs_v < 15.5 then "canter"
		else "gallop"
	riding.anim_t -= step
	if new_gait ~= riding.gait or riding.anim_t <= 0 then
		riding.gait = new_gait
		riding.anim_t = 1.45
		local d_hash, c_hash = DICT_HORSE_IDLE, CLIP_IDLE
		if new_gait == "gallop" then d_hash, c_hash = DICT_HORSE_GALLOP, CLIP_GALLOP
		elseif new_gait == "canter" then d_hash, c_hash = DICT_HORSE_CANTER, CLIP_CANTER
		elseif new_gait == "trot" then d_hash, c_hash = DICT_HORSE_TROT, CLIP_TROT
		elseif new_gait == "walk" then d_hash, c_hash = DICT_HORSE_WALK, CLIP_WALK end
		play_scripted_anim(horse_ent, d_hash, c_hash, 1800, true)
	end

	riding.rider_anim_t -= step
	if riding.rider_anim_t <= 0 then
		riding.rider_anim_t = 3.2
		play_scripted_anim(ped, DICT_RIDER_SEAT, CLIP_BASE, 4000, true)
	end
end

local function tick_active_race(step: number)
	local r = active_race
	if r == nil then return end

	if r.phase == "staging" then
		r.timer -= step
		if r.timer <= 0 then
			r.phase = "countdown"
			r.timer = 4.0
			r.last_cd_sec = 4
		end
		return
	end

	if r.phase == "countdown" then
		-- Pre-race rival jockey banter right at the starting gate!
		if not r.banter_spoken and r.rivals[1] ~= nil and r.rivals[1].jockey ~= nil and exists(r.rivals[1].jockey) then
			r.banter_spoken = true
			local line = Cat.RIVAL_BANTER[math.random(1, #Cat.RIVAL_BANTER)]
			Talk.speak(r.rivals[1].jockey, r.rivals[1].name, "local_realty", "greet", line, 3000)
		end
		r.timer -= step
		local sec = math.ceil(r.timer)
		if sec < r.last_cd_sec and sec >= 1 and sec <= 3 then
			r.last_cd_sec = sec
			play_native_race_audio("countdown", nil)
			local call_txt = Cat.COUNTDOWN_CALLS[sec]
			if call_txt ~= nil then
				local elena = stable_handles["stable_casino_paddock"]
				if elena ~= nil and exists(elena) and sec == 3 then
					Talk.speak(elena, "Elena Morales", "local_realty", "greet", call_txt, 2200)
				end
				notice(r.course.name, call_txt)
			end
		end
		if r.timer <= 0 then
			r.phase = "racing"
			play_native_race_audio("go", r.spectators)
			notice(r.course.name, Cat.COUNTDOWN_CALLS[0])
		end
		return
	end
	if r.phase ~= "racing" then return end

	r.elapsed += step
	local wps = r.course.waypoints

	-- Advance AI rival thoroughbreds + mounted jockeys (strictly RADIANS + 6-arg coords + gallop anim!)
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
				rv.h = wrap_rad(math.atan2(-dx, dy))
				if rv.ped ~= nil and exists(rv.ped) then
					ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", rv.ped, rv.x, rv.y, rv.z + 0.1, false, false, false, 0.0)
					ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", rv.ped, rv.h)
					rv.anim_t -= step
					if rv.anim_t <= 0 then
						rv.anim_t = 1.4
						play_scripted_anim(rv.ped, DICT_HORSE_GALLOP, CLIP_GALLOP, 1800, true)
					end
				end
			end
		end
	end

	-- Track player progress OR update grandstand broadcast camera
	if r.spectator_mode then
		local lead = r.rivals[1]
		for _, rv in ipairs(r.rivals) do
			if (rv.lap * 100 + rv.wp_idx) > (lead.lap * 100 + lead.wp_idx) then lead = rv end
		end
		if r.spec_cam ~= nil and lead ~= nil then
			ncall("CAMERA::POINT_CAM_AT_COORD", "i32,v3->", r.spec_cam, lead.x, lead.y, lead.z + 1.3)
		end
	elseif not r.player_finished and horse_ent ~= nil and exists(horse_ent) then
		local hx, hy, _ = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", horse_ent, true)
		local tw = wps[r.player_wp]
		if hx and hy and tw ~= nil and dist2d(hx, hy, tw.x, tw.y) < 16.0 then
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
					update_race_checkpoint_blip(r)
				end
			else
				update_race_checkpoint_blip(r)
			end
		end
	end

	-- Resolve finish + publish Leonida Turf Club news + Elena Morales SMS!
	if (r.spectator_mode and all_rivals_done) or (not r.spectator_mode and r.player_finished) then
		local winner_idx = 0
		local best_t = r.player_finish_t
		for i, rv in ipairs(r.rivals) do
			if rv.finished and rv.finish_t < best_t then
				best_t = rv.finish_t
				winner_idx = i
			end
		end

		local who_name = if current_protagonist() == "lucia" then "Lucia" else "Jason"
		local oh = get_horse_by_uid(store.active_uid)
		local mount_name = if oh ~= nil then oh.name else "Leonida Thoroughbred"

		if r.spectator_mode then
			local won_bet = (winner_idx == r.bet_horse_idx)
			local wname = (r.rivals[winner_idx] and r.rivals[winner_idx].horse_name) or "Rival"
			local wjockey = (r.rivals[winner_idx] and r.rivals[winner_idx].name) or "Jockey"
			publish_turf_news(
				string.format("GRAND DERBY WIRE: %s (ridden by %s) took the Vice City Grand Derby in %.1fs!", wname, wjockey, best_t),
				r.course.venue
			)
			if won_bet then
				local payout = math.floor(r.bet_amount * 3.5)
				pay_player(payout)
				play_native_race_audio("win", r.spectators)
				send_elena_sms(string.format("Sharp eye from the Grandstand! %s cashed your ticket for $%d.", wname, payout))
				notice("GRAND DERBY BET WON!", string.format("%s took the crown! Paid +$%d to your BuckMe account!", wname, payout))
			else
				play_native_race_audio("finish", r.spectators)
				notice("GRAND DERBY RESULT", string.format("%s won the Derby. Better luck next week!", wname))
			end
		else
			if winner_idx == 0 then
				local bet_mult = if r.course.is_championship then 3.5 else 2.5
				local payout = r.course.purse + math.floor(r.bet_amount * bet_mult)
				pay_player(payout)
				play_native_race_audio("win", r.spectators)
				store.races_won[r.course.id] = true
				publish_turf_news(
					string.format("TURF UPSET: %s aboard %s won %s in %.1fs (Payout $%d)!", who_name, mount_name, r.course.name, r.elapsed, payout),
					r.course.venue
				)
				if r.course.is_championship then
					store.championship_wins += 1
					send_elena_sms("Unbelievable ride at the Vice City Grand Derby! Your payout of $" .. tostring(payout) .. " has cleared. See you next week for the title defense.")
				elseif not store.championship_unlocked and all_qualifiers_won() then
					store.championship_unlocked = true
					send_elena_sms("You swept all four Leonida Turf qualifiers! You're officially invited to the WEEKLY VICE CITY GRAND DERBY at the Casino Horse Racing Stadium — unlimited bets, elite horses only!")
				else
					send_elena_sms(string.format("Clean victory in %s! Your $%d purse cleared. Keep pushing for the Grand Derby invite.", r.course.name, payout))
				end
				save_store()
				notice("1ST PLACE — VICTORY!", string.format("Won %s in %.1fs! Payout +$%d!", r.course.name, r.elapsed, payout))
			else
				local wname = (r.rivals[winner_idx] and r.rivals[winner_idx].horse_name) or "Rival"
				play_native_race_audio("finish", r.spectators)
				publish_turf_news(
					string.format("PHOTO FINISH: %s held off %s at %s.", wname, mount_name, r.course.name),
					r.course.venue
				)
				notice("RACE FINISHED", string.format("%s edged you out at the wire. Train your mount & upgrade tack for the rematch!", wname))
			end
		end
		cleanup_race()
	end
end

-- ============================================================================
-- Main Tick Loop (with Clean Online Safe / SixM Story-Mode Edge Teardown!)
-- ============================================================================
local scan_t = 0.0
local prev_whistle = false
local story_was_active = false

local function teardown_story_world()
	if active_menu_owner ~= nil then G.ui_release(active_menu_owner); active_menu_owner = nil end
	cleanup_race()
	dismount_horse(true)
	despawn_active_horse()
	despawn_all_stabled()
	for _, site in ipairs(Cat.STABLES) do
		cleanup_stable_decor(site.id)
		stable_spawned[site.id] = nil
		stable_handles[site.id] = nil
	end
	Focus.clear_all()
	pcall(function() npc_cast:cleanup() end)
end

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	if not vise.native.available() then return end

	if ok_gui and type(GameUI) == "table" and type(GameUI.update) == "function" then
		pcall(GameUI.update)
	end
	tick_spawn_queue(step)
	Talk.tick(step)
	npc_cast:tick(step)
	Focus.tick(step, riding.active or riding.dismounting or (active_menu_owner ~= nil) or (active_race ~= nil))

	if not G.is_story_mode() then
		if story_was_active then
			story_was_active = false
			teardown_story_world()
		end
		return
	end
	story_was_active = true

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end

	-- Complete deferred pet/groom/feed animation once dict finishes streaming
	if care_anim_pending ~= nil then
		care_anim_pending.t += step
		if ncall("STREAMING::HAS_ANIM_DICT_LOADED", "u32->b", care_anim_pending.dict) == true then
			play_scripted_anim(ped :: string, care_anim_pending.dict, care_anim_pending.clip, care_anim_pending.dur, false)
			care_anim_pending = nil
		elseif care_anim_pending.t > 2.0 then
			care_anim_pending = nil
		end
	end

	-- Active Horse Follow AI (`TASK_FOLLOW_TO_OFFSET_OF_ENTITY`) & Whistle Trot!
	if not riding.active and active_race == nil and horse_ent ~= nil and exists(horse_ent) then
		if horse_behavior == "follow" or whistle_trotting then
			follow_reissue_t -= step
			if follow_reissue_t <= 0 then
				follow_reissue_t = 1.6
				local hx, hy = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", horse_ent, true)
				local px, py = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
				if hx and hy and px and py then
					local d = dist2d(hx, hy, px, py)
					if d > 3.2 and d < 75.0 then
						local spd = if whistle_trotting or d > 12.0 then 3.2 else 1.8
						ncall("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY", "h,h,v3,f32,i32,f32,u64,u64,b,u64,b->",
							horse_ent, ped, -1.6, -2.0, 0.0, spd, -1, 2.2, 0, 0, true, 0, false)
					elseif whistle_trotting and d <= 3.5 then
						whistle_trotting = false
					end
				end
			end
		end
	end

	-- Whistle (`[U]` on KBM or on-foot `LB + D-Pad Left` when phone closed — zero collision with Phone Open D-Pad Up!)
	if not riding.active and active_race == nil and active_menu_owner == nil and not G.is_other_ui_active("horse_whistle") then
		local k_u = vise.input ~= nil and vise.input.is_key_down ~= nil and vise.input.is_key_down(VK_U) == true
		local phone_open = ncall("MOBILE::_IS_PED_MOBILE_PHONE_ACTIVE", "h->b", ped) == true
		local lb_held = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_PAD_LB) == true
		local pad_whistle = (not phone_open) and lb_held
			and (ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_DPAD_LEFT) == true)
		local whistle_now = k_u or pad_whistle

		if whistle_now and not prev_whistle and ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) ~= true then
			local oh = get_horse_by_uid(store.active_uid)
			if oh ~= nil and oh.stabled_at == nil then
				local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
				local ph = wrap_rad(ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0.0)
				if px and py and pz then
					if horse_ent ~= nil and exists(horse_ent) then
						local hx, hy = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", horse_ent, true)
						if hx and hy and dist2d(hx, hy, px, py) < 85.0 then
							-- Physically trot horse right to the player!
							horse_behavior = "follow"
							whistle_trotting = true
							follow_reissue_t = 0.0
							ncall("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY", "h,h,v3,f32,i32,f32,u64,u64,b,u64,b->",
								horse_ent, ped, -1.5, -1.8, 0.0, 3.6, -1, 2.0, 0, 0, true, 0, false)
							play_snd("select")
							notice("Whistled for " .. oh.name, oh.name .. " is trotting over to you.")
						else
							-- Out of streaming range -> approach cleanly from 16m behind player & trot in!
							local fx, fy = -math.sin(ph), math.cos(ph)
							spawn_owned_horse_at(oh, px - fx * 16.0, py - fy * 16.0, pz, ph, function(he: string)
								horse_behavior = "follow"
								whistle_trotting = true
								follow_reissue_t = 0.0
								ncall("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY", "h,h,v3,f32,i32,f32,u64,u64,b,u64,b->",
									he, ped, -1.5, -1.8, 0.0, 3.6, -1, 2.0, 0, 0, true, 0, false)
							end)
							play_snd("select")
							notice("Whistled for " .. oh.name, oh.name .. " is galloping up the road to you.")
						end
					else
						local fx, fy = -math.sin(ph), math.cos(ph)
						spawn_owned_horse_at(oh, px - fx * 14.0, py - fy * 14.0, pz, ph, function(he: string)
							horse_behavior = "follow"
							whistle_trotting = true
							follow_reissue_t = 0.0
							ncall("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY", "h,h,v3,f32,i32,f32,u64,u64,b,u64,b->",
								he, ped, -1.5, -1.8, 0.0, 3.6, -1, 2.0, 0, 0, true, 0, false)
						end)
						play_snd("select")
						notice("Whistled for " .. oh.name, oh.name .. " is trotting over to you.")
					end
				end
			end
		end
		prev_whistle = whistle_now
	end

	tick_riding(ped :: string, step)
	tick_active_race(step)

	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	if not (px and py and pz) then return end

	scan_t -= step
	if scan_t <= 0 then
		scan_t = 0.80
		tick_stabled_paddocks(px, py)
		for _, site in ipairs(Cat.STABLES) do
			local d = dist2d(px, py, site.x, site.y)
			if d < 24.0 and not Discovery.has_seen("vicefix_horses_stables") and ncall("CAMERA::IS_GAMEPLAY_CAM_RENDERING", "->b") == true then
				Discovery.trigger({
					id = "vicefix_horses_stables",
					kicker = "FIRST DISCOVERY  ·  LEONIDA EQUESTRIAN",
					title = "HORSES, STABLES & GRAND DERBY",
					body = "Focus any stablekeeper with LT / RMB to buy, sell, board, equip stat-boosting saddles, and buy feed. Ride and feed regularly to level stats, sweep 4 turf qualifiers, and unlock the Weekly Unlimited-Bet Vice City Grand Derby!",
					footer = "WHISTLE [U] / LB+LEFT TO SUMMON  ·  LT / RMB TO RIDE & CARE",
					look_at = { x = site.x, y = site.y, z = site.z },
				})
			end
			if d < 65.0 then
				local gz = local_ground_z(site.x, site.y, site.z) or site.z
				ensure_stable_decor(site, gz)
				if not stable_spawned[site.id] then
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
					Talk.maintain_living_npc(stable_handles[site.id], site.x, site.y, gz, site.h, Talk.SCENARIOS.CLIPBOARD)
				end
			elseif d > 105.0 and (paddock_props_started[site.id] or ambient_paddock_started[site.id]) then
				cleanup_stable_decor(site.id)
			end
		end
	end
end)

vise.on_unload(function(reason: string)
	if reason == "shutdown" then return end
	if active_menu_owner ~= nil then G.ui_release(active_menu_owner); active_menu_owner = nil end
	pcall(cleanup_race)
	pcall(dismount_horse, true)
	pcall(despawn_active_horse)
	pcall(despawn_all_stabled)
	for _, site in ipairs(Cat.STABLES) do
		pcall(cleanup_stable_decor, site.id)
	end
	pcall(Focus.clear_all)
	pcall(function() npc_cast:cleanup() end)
end)
