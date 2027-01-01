--!strict
-- Leonida Physics Surfing & Skateboarding System (`scripts/leonida_boards.luau`)
--
-- List 5 Surfing & Skateboarding — 100% Native Physical World Immersion:
--   * Buy/sell surfboards & skateboards at dedicated coastal surf/skate shops AND dynamically at
--     EVERY shop rendering a surfboard or skateboard prop anywhere on the map (registered directly
--     on the real prop entity!).
--   * Store boards in Home Board Deposit racks aligned 1:1 with all 18 owned `leonida_safehouses`
--     residences (+ Jason's starter place), checking real residence ownership.
--   * Async `VISE::_CREATE_OBJECT_TRACKED` board spawning + `SET_MODEL_AS_NO_LONGER_NEEDED`.
--   * Hand-bone carry (`PED::GET_PED_BONE_INDEX(ped, 57005)`), real vehicle roof-height computation
--     via `MISC::GET_MODEL_DIMENSIONS` restricted to 4-wheel roofed cars/SUVs/trucks, and authentic
--     surf/skate animations (prone paddle, crouch carve, kick-push, ollie, kickflip, grind).
--   * Strict radians-only entity/camera rotation math (zero 57.3x spin!), verified 1.0.2.1 native
--     signatures, floating/dropped board recovery on wipeout/bail, 2-arg `GameUI.menu` + `GameUI.update()`,
--     `Focus.tick()`, and a crash-free GTA VI-style animated proficiency bar rendered inside `UI.hud(...)`!

local UI = require("ui_kit")
local Draw: any = UI.draw
local Look: any = UI.look
local World = require("world_helpers")
local NpcDirector = require("npc_director")
local Talk = require("leonida_npc_talk")
local Focus = require("leonida_npc_focus")
local G = require("leonida_ui")
local Discovery = require("leonida_discovery")
local Cat = require("leonida_boards_catalog")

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
local BONE_R_HAND = 57005

-- Verified GTA VI 1.0.2.1 gender-matched animations for carry, surfing & skateboarding phases
local DICT_SURF_PADDLE   = vise.joaat("gameplay@locomotion@swim@surface@1arm_sidestroke@normal@unarmed@rh@walk")
local DICT_SURF_POPUP    = vise.joaat("gameplay@locomotion@male_generic@combat@prone_front@getup@to_idle")
local DICT_SURF_CROUCH_F = vise.joaat("gameplay@locomotion@female_generic@cover@crouching@idle@stance_left_wide")
local DICT_SURF_CROUCH_M = vise.joaat("gameplay@locomotion@male_generic@cover@crouching@idle@stance_left_wide")
local DICT_SKATE_STANCE_F = vise.joaat("gameplay@locomotion@female_generic@cover@crouching@idle@stance_right_wide")
local DICT_SKATE_STANCE_M = vise.joaat("gameplay@locomotion@male_generic@cover@crouching@idle@stance_right_wide")
local DICT_AIR_JUMP      = vise.joaat("gameplay@locomotion@airborne@jump@freefall@normal@unarmed@idle")
local DICT_CARRY_UNDERARM = vise.joaat("gameplay@interaction_prop@carry@special_loco@clutch_bag@rh@walk")
local DICT_CARRY_1H_M    = vise.joaat("gameplay@locomotion@male_generic@carry@heavy@standing@one_hand@rh@walk")
local DICT_CARRY_1H_F    = vise.joaat("gameplay@locomotion@female_generic@carry@heavy@standing@one_hand@rh@walk")
local CLIP_BASE = vise.joaat("base")
local CLIP_IDLE = vise.joaat("idle")
local CLIP_WALK = vise.joaat("walk")
local AF_UPPER_LOOP = 49 -- AF_LOOPING (1) | AF_UPPERBODY (16) | AF_SECONDARY (32) -> arms carry, legs walk freely!

-- Binary-verified GTA VI 1.0.2.1 SHAPETEST raycast flags (World Map 1 | Props/Objects 16 = 17)
-- NOTE: Uses GET_SHAPE_TEST_RESULT (never GET_SHAPE_TEST_RESULT_INCLUDING_MATERIAL!)
local SHAPETEST_WORLD_OBJ = 17

-- Native Controls (KBM + Xbox + DualSense)
local INP_SPRINT   = vise.joaat("INPUT_SPRINT")
local INP_JUMP     = vise.joaat("INPUT_JUMP")
local INP_MOVE_UD  = vise.joaat("INPUT_MOVE_UD")
local INP_MOVE_LR  = vise.joaat("INPUT_MOVE_LR")
local INP_VEH_EXIT = vise.joaat("INPUT_VEH_EXIT")
local INP_ATTACK   = vise.joaat("INPUT_ATTACK")
local INP_AIM      = vise.joaat("INPUT_AIM")
local INP_VEH_AIM  = vise.joaat("INPUT_VEH_AIM")
local INP_CONTEXT  = vise.joaat("INPUT_CONTEXT")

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
	for _, dz in ipairs({ 2.5, 1.0, 6.0 }) do
		if ncall("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", x, y, ref_z + dz, oz, on) == true then
			local z = buffer.readf32(oz, 0)
			if z == z and math.abs(z - ref_z) <= 8.0 then return z end
		end
	end
	return nil
end

-- Binary-verified GTA VI 1.0.2.1 synchronous 3D raycast (`START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE`
-- at RVA 0x04462E00 + 6-arg `GET_SHAPE_TEST_RESULT` at RVA 0x0445F390) for real rail/ledge/ramp collision!
local function probe_los_ray(
	x1: number, y1: number, z1: number,
	x2: number, y2: number, z2: number,
	ignore_ent: string?,
	flags: number?
): (boolean, number, number, number, number, number, number, string?)
	local ign = if ignore_ent ~= nil and #ignore_ent == 16 then ignore_ent else NO_ENTITY
	local h = ncall("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32",
		x1, y1, z1, x2, y2, z2, flags or SHAPETEST_WORLD_OBJ, ign, 7)
	if type(h) ~= "number" or h == 0 then
		return false, 0, 0, 0, 0, 0, 1, nil
	end
	local b_hit  = buffer.create(8)
	local b_end  = buffer.create(16)
	local b_norm = buffer.create(16)
	local b_ent  = buffer.create(16)
	local status = ncall("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->i32",
		h, b_hit, b_end, b_norm, b_ent, false)
	if status == 2 and buffer.readi32(b_hit, 0) ~= 0 then
		local hx, hy, hz = buffer.readf32(b_end, 0), buffer.readf32(b_end, 4), buffer.readf32(b_end, 8)
		local nx, ny, nz = buffer.readf32(b_norm, 0), buffer.readf32(b_norm, 4), buffer.readf32(b_norm, 8)
		local hit_ent = buffer.readstring(b_ent, 0, 16)
		if hx == hx and hy == hy and hz == hz then
			return true, hx, hy, hz, nx, ny, nz, (if hit_ent ~= NO_ENTITY then hit_ent else nil)
		end
	end
	return false, 0, 0, 0, 0, 0, 1, nil
end

local function get_water_h(x: number, y: number, z: number): (boolean, number, number)
	local b1, b2 = buffer.create(8), buffer.create(8)
	local ok1 = ncall("WATER::GET_WATER_HEIGHT", "v3,buf->b", x, y, z, b1) == true
	local ok2 = ncall("WATER::GET_WATER_HEIGHT_NO_WAVES", "v3,buf->b", x, y, z, b2) == true
	if ok1 then
		local wh = buffer.readf32(b1, 0)
		local calm = if ok2 then buffer.readf32(b2, 0) else wh
		return true, wh, calm
	end
	return false, -999.0, -999.0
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

local function charge_player(amount: number): boolean
	if amount <= 0 then return true end
	if get_money(WALLET) >= amount then ncall("VISE::_ADD_CASH", "u32,i64->i64", WALLET, -amount); return true end
	if get_money(BUCKME) >= amount then ncall("VISE::_ADD_CASH", "u32,i64->i64", BUCKME, -amount); return true end
	return false
end

local function pay_player(amount: number)
	if amount > 0 then ncall("VISE::_ADD_CASH", "u32,i64->i64", WALLET, amount) end
end

local function notice(title: string, body: string)
	if ok_gui and type(GameUI) == "table" and type(GameUI.notice) == "function" then
		pcall(GameUI.notice, "tip", title, body, { seconds = 4 })
	end
end

local function play_snd(name: string)
	if UI.hooks and UI.hooks.sound then pcall(UI.hooks.sound, name) end
end

local function delete_ent_safe(h: string?)
	if h == nil or not exists(h) then return end
	ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
	ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false)
	ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", h, 0.0, 0.0, -400.0, false, false, false, 0.0)
	ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", h)
end

local function play_scripted_anim(ent: string, dict_hash: number, clip_hash: number, dur_ms: number, loop_flag: boolean?, anim_flags: number?)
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
	if type(anim_flags) == "number" and anim_flags ~= 0 then
		buffer.writeu32(params, 0x2C, anim_flags)
	end
	buffer.writef32(params, 0x50, -1.0)
	buffer.writeu8(params, 0x88, if loop_flag then 1 else 0)
	ncall("TASK::PLAY_ENTITY_SCRIPTED_ANIM", "h,sbuf->", ent, params)
end

-- Safe 2-arg `GameUI.menu` helper (strict <= 12 rows, zero `G.ui_lock` deadlocks!)
local active_menu_owner: string? = nil

local function open_menu_safe(owner: string, rows: { any }, on_select: (number) -> (), on_cancel: (() -> ())?): boolean
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return false end
	if G.is_other_ui_active(owner) or #rows == 0 then return false end
	if #rows > 12 then
		local t: { any } = {}
		for i = 1, 12 do t[i] = rows[i] end
		rows = t
	end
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
-- Non-Blocking Async VISE Tracked Object Spawn Queue (Zero Spawn Race!)
-- ============================================================================
type ObjSpawnJob = {
	model: string,
	fallback_model: string?,
	switched_fallback: boolean?,
	tint: number,
	x: number, y: number, z: number,
	t: number,
	req: number?,
	on_ready: (string) -> (),
}
local obj_queue: { ObjSpawnJob } = {}

local function spawn_board_prop_async(board_id: string, x: number, y: number, z: number, on_ready: (string) -> ())
	local bd = Cat.BY_ID[board_id]
	if bd == nil then return end
	ncall("STREAMING::REQUEST_MODEL", "u64,b->", bd.model, false)
	table.insert(obj_queue, {
		model = bd.model, fallback_model = bd.fallback_model, switched_fallback = false,
		tint = bd.tint_index, x = x, y = y, z = z, t = 0.0, req = nil, on_ready = on_ready,
	})
end

local function tick_obj_queue(dt: number)
	local i = 1
	while i <= #obj_queue do
		local j = obj_queue[i]
		j.t += dt
		local done = false
		if j.req == nil then
			if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", j.model) == true then
				local r = ncall("VISE::_CREATE_OBJECT_TRACKED", "u64,v3,b->u32", j.model, j.x, j.y, j.z, false)
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.model)
				if type(r) == "number" and r ~= 0 then
					j.req = r
				else
					done = true
				end
			elseif j.fallback_model ~= nil and not j.switched_fallback and j.t >= 1.6 then
				-- Graceful fallback if custom `board_stream` addon hasn't been staged yet
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.model)
				j.model = j.fallback_model
				j.switched_fallback = true
				j.t = 0.0
				ncall("STREAMING::REQUEST_MODEL", "u64,b->", j.model, false)
			elseif j.t >= 5.0 then
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.model)
				done = true
			end
		else
			local ok_r, res_code, ent = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", j.req)
			if ok_r and res_code == 2 and exists(ent) then
				ncall("VISE::_CREATE_RELEASE", "u32->b", j.req)
				ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", ent, true, true)
				ncall("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", ent, false, false, false)
				if j.tint ~= nil and j.tint > 0 then
					ncall("OBJECT::SET_OBJECT_TINT_INDEX", "h,i32->", ent, j.tint)
				end
				pcall(j.on_ready, ent :: string)
				done = true
			elseif (ok_r and (res_code == 0 or res_code == 3)) or j.t >= 6.0 then
				ncall("VISE::_CREATE_RELEASE", "u32->b", j.req)
				done = true
			end
		end
		if done then table.remove(obj_queue, i) else i += 1 end
	end
end

-- ============================================================================
-- Persistent Ownership, Homestead Residence Sync & Per-Character Proficiency
-- ============================================================================
type BoardStore = {
	owned: { [string]: boolean },
	surf_prof: { jason: number, lucia: number },
	skate_prof: { jason: number, lucia: number },
	owned_homes: { [string]: boolean },
}

local store: BoardStore = {
	owned = {},
	surf_prof = { jason = 0.0, lucia = 0.0 },
	skate_prof = { jason = 0.0, lucia = 0.0 },
	owned_homes = {},
}

do
	local saved = vise.storage.get("boards_v1")
	if type(saved) == "table" then
		if type(saved.owned) == "table" then store.owned = saved.owned end
		if type(saved.surf_prof) == "table" then
			store.surf_prof.jason = tonumber(saved.surf_prof.jason) or 0.0
			store.surf_prof.lucia = tonumber(saved.surf_prof.lucia) or 0.0
		end
		if type(saved.skate_prof) == "table" then
			store.skate_prof.jason = tonumber(saved.skate_prof.jason) or 0.0
			store.skate_prof.lucia = tonumber(saved.skate_prof.lucia) or 0.0
		end
		if type(saved.owned_homes) == "table" then
			for k, v in pairs(saved.owned_homes) do
				if type(k) == "string" and v == true then store.owned_homes[k] = true end
			end
		end
	end
	-- Also check if safehouses wrote owned_homes under shared storage
	local oh = vise.storage.get("owned_homes")
	if type(oh) == "table" then
		for k, v in pairs(oh) do
			if type(k) == "string" and v == true then store.owned_homes[k] = true end
		end
	end
end

local function save_store()
	pcall(vise.storage.set, "boards_v1", store)
end

-- Live sync owned residences from `leonida_safehouses.luau` / Homestead ledger events!
if vise and vise.events and vise.events.on then
	vise.events.on("leonida:homestead_owned", function(p: any)
		if type(p) ~= "table" then return end
		local changed = false
		if type(p.ids) == "table" then
			for _, id in ipairs(p.ids) do
				if type(id) == "string" and not store.owned_homes[id] then
					store.owned_homes[id] = true
					changed = true
				end
			end
		end
		if type(p.sold) == "table" then
			for _, id in ipairs(p.sold) do
				if type(id) == "string" and store.owned_homes[id] then
					store.owned_homes[id] = nil
					changed = true
				end
			end
		end
		if changed then save_store() end
	end)
end

local function is_deposit_owned(dp: Cat.HomeDepositDef): boolean
	if dp.home_id == nil then return true end -- Jason's starter home always accessible
	return store.owned_homes[dp.home_id] == true
end

-- ============================================================================
-- Native GTA VI-Style Animated Stat-Gain Bar via `UI.hud(...)` (ZERO crash!)
-- Uses valid `UI.draw.rect` + `UI.text(text, x, y, opts)` strictly in UI-kit coordinates!
-- ============================================================================
local prof_bar = {
	active = false,
	label = "",
	rank_name = "",
	prev_val = 0.0,
	cur_val = 0.0,
	disp_val = 0.0,
	timer = 0.0,
	trick_line = "",
}

local function award_proficiency(kind: "surf" | "skate", delta: number, trick_text: string)
	if delta <= 0 then return end
	local who = current_protagonist()
	local tbl = if kind == "surf" then store.surf_prof else store.skate_prof
	local before = tbl[who]
	local after = math.min(100.0, before + delta)
	tbl[who] = after
	save_store()
	local lvl, rname = Cat.proficiency_rank(after)
	local cname = if who == "lucia" then "LUCIA" else "JASON"
	prof_bar.active = true
	prof_bar.label = string.format("%s  ·  %s  (LV %d)", cname, if kind == "surf" then "SURFING" else "SKATEBOARDING", lvl)
	prof_bar.rank_name = rname
	prof_bar.prev_val = before
	prof_bar.cur_val = after
	prof_bar.disp_val = before
	prof_bar.timer = 4.6
	prof_bar.trick_line = trick_text
end

-- Registered once inside `UI.hud`: draws cleanly in GTA VI's native stat-bar style (16:9 & 21:9 safe!)
local _prof_hud = UI.hud(function(dt: number)
	if not prof_bar.active or UI.busy() then return end
	prof_bar.timer -= dt
	if prof_bar.timer <= 0 then
		prof_bar.active = false
		return
	end
	prof_bar.disp_val = prof_bar.disp_val + (prof_bar.cur_val - prof_bar.disp_val) * math.min(1.0, dt * 5.0)
	local sw = UI.width()
	local sh = UI.height()
	local u = math.clamp(sh / 1080.0, 0.75, 2.0)
	local bw = 390 * u
	local bh = 68 * u
	local bx = (sw - bw) * 0.5
	local by = sh - 134 * u
	local alpha = math.clamp(prof_bar.timer / 0.55, 0.0, 1.0)
	local pink = (Look and Look.colors and Look.colors.pink) or { 253, 138, 180, 1.0 }

	Draw.set_alpha(alpha)
	Draw.rect(bx, by, bw, bh, { 32, 32, 44, 0.88 })
	Draw.rect(bx, by, 5 * u, bh, { pink[1], pink[2], pink[3], 1.0 })
	UI.text(prof_bar.label, bx + 16 * u, by + 10 * u, {
		size = 18 * u, face = "condensed", capline = true, tracking = 0.7,
		color = { 249, 249, 249, 1.0 },
	})
	UI.text(string.format("%s · %d%%", prof_bar.rank_name, math.floor(prof_bar.disp_val + 0.5)), bx + bw - 14 * u, by + 10 * u, {
		size = 16 * u, face = "condensed", capline = true, align = "right",
		color = { pink[1], pink[2], pink[3], 1.0 },
	})
	-- Segmented 5-tier GTA VI native stat bar track + smooth animated fill
	local bar_x = bx + 16 * u
	local bar_y = by + 35 * u
	local bar_w = bw - 32 * u
	local bar_h = 8 * u
	Draw.rect(bar_x, bar_y, bar_w, bar_h, { 255, 255, 255, 0.22 })
	local fill_w = bar_w * math.clamp(prof_bar.disp_val / 100.0, 0.0, 1.0)
	if fill_w > 0.5 then
		Draw.rect(bar_x, bar_y, fill_w, bar_h, { pink[1], pink[2], pink[3], 1.0 })
	end
	for seg = 1, 4 do
		Draw.rect(bar_x + (bar_w * seg * 0.20) - 1 * u, bar_y, 2 * u, bar_h, { 20, 20, 30, 0.90 })
	end
	UI.text(prof_bar.trick_line, bx + 16 * u, by + 48 * u, {
		size = 14 * u, face = "plain", capline = true,
		color = { 215, 212, 222, 0.95 }, max_width = bw - 32 * u,
	})
	Draw.set_alpha(1.0)
end)

-- ============================================================================
-- Physical Board Transport: Hand-Bone Carry, 4-Wheel Roof Rack & Dropped Board
-- ============================================================================
local carried_board_id: string? = nil
local carried_ent: string? = nil
local carry_gen = 0
local carry_anim_t = 0.0
local roof_veh: string? = nil
local roof_board_id: string? = nil
local roof_ent: string? = nil
local roof_gen = 0

-- Floating / dropped board left in-world after wipeout or bail so player can swim/walk back!
local loose_board_id: string? = nil
local loose_board_ent: string? = nil

-- Active Surfing Session (STRICTLY RADIANS!)
local surf = {
	active = false,
	board_id = nil :: string?,
	ent = nil :: string?,
	gen = 0,
	phase = "paddle", -- "paddle" | "popup" | "riding"
	popup_t = 0.0,
	carve_surge = 0.0,
	speed = 0.0,
	heading = 0.0,    -- RADIANS!
	balance = 0.0,    -- -1.0 .. +1.0
	wave_score = 0.0,
	ride_time = 0.0,
	cam = nil :: number?,
	beaufort_set = false,
	prev_exit = false,
	anim_t = 0.0,
}

-- Active Skateboarding Session (STRICTLY RADIANS!)
local skate = {
	active = false,
	board_id = nil :: string?,
	ent = nil :: string?,
	gen = 0,
	speed = 0.0,
	heading = 0.0,    -- RADIANS!
	vz = 0.0,
	z_off = 0.0,
	airborne = false,
	grinding = false,
	grind_t = 0.0,
	grind_z = 0.0,
	grind_yaw = 0.0,  -- RADIANS! (0 = 50-50 inline lock, +/-1.28 rad = Boardslide!)
	slope_pitch = 0.0, -- RADIANS! (smoothed 3D surface pitch from SHAPETEST normal)
	ollie_charge = 0.0,
	flip_pitch = 0.0, -- RADIANS!
	flip_roll = 0.0,  -- RADIANS!
	trick_name = "",
	combo_xp = 0.0,
	cam = nil :: number?,
	prev_sprint = false,
	prev_jump = false,
	prev_exit = false,
	anim_t = 0.0,
}

local function clear_loose_board()
	Focus.unregister("board_loose_pickup")
	delete_ent_safe(loose_board_ent)
	loose_board_ent = nil
	loose_board_id = nil
end

local function drop_carried_board()
	carry_gen += 1
	carry_anim_t = 0.0
	delete_ent_safe(carried_ent)
	carried_ent = nil
	carried_board_id = nil
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) then
		ncall("TASK::STOP_ANIM_PLAYBACK", "h,i32,b->", ped, 0, true)
	end
end

local function maintain_carry_arm_pose(ped: string, dt: number)
	if carried_board_id == nil or carried_ent == nil or not exists(carried_ent) then return end
	local bd = Cat.BY_ID[carried_board_id]
	if bd == nil then return end
	carry_anim_t -= dt
	if carry_anim_t > 0.0 then return end
	carry_anim_t = 1.65
	local who = current_protagonist()
	-- Under-arm right-hand tuck for surfboards & skateboards; upper-body secondary flag (49) keeps legs 100% free!
	local dict = if bd.kind == "surf"
		then DICT_CARRY_UNDERARM
		else (if who == "lucia" then DICT_CARRY_1H_F else DICT_CARRY_1H_M)
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", dict)
	play_scripted_anim(ped, dict, CLIP_WALK, 2200, true, AF_UPPER_LOOP)
end

local function carry_board(board_id: string)
	local bd = Cat.BY_ID[board_id]
	if bd == nil then return end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	drop_carried_board()
	clear_loose_board()
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	if not (px and py and pz) then return end

	carried_board_id = board_id
	carry_anim_t = 0.0
	local my_gen = carry_gen
	local who = current_protagonist()
	local carry_dict = if bd.kind == "surf"
		then DICT_CARRY_UNDERARM
		else (if who == "lucia" then DICT_CARRY_1H_F else DICT_CARRY_1H_M)
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", carry_dict)

	spawn_board_prop_async(board_id, px, py, pz + 0.8, function(o: string)
		if my_gen ~= carry_gen or not exists(ped) then delete_ent_safe(o); return end
		carried_ent = o
		-- Attach directly to character's real right-hand bone (`SKEL_R_Hand = 57005`); binary-verified radians!
		local bone = ncall("PED::GET_PED_BONE_INDEX", "h,i32->i32", ped, BONE_R_HAND)
		if type(bone) ~= "number" or bone < 0 then bone = 0 end
		local ox, oy, oz = if bd.kind == "surf" then 0.14 else 0.10, 0.04, if bd.kind == "surf" then -0.02 else -0.04
		local rx, ry, rz = if bd.kind == "surf" then 1.32 else 1.52, 0.18, 0.0
		ncall("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->",
			o, ped, bone, ox, oy, oz, rx, ry, rz, false, false, false, false, 2)
		play_scripted_anim(ped :: string, carry_dict, CLIP_WALK, 2200, true, AF_UPPER_LOOP)
	end)
	play_snd("select")
	notice("Carrying " .. bd.name,
		if bd.kind == "surf"
			then "Focus any 4-wheel car (LT/RMB) to strap to roof, or wade into the ocean to paddle out!"
			else "Press [E / Context] while standing on pavement to drop and skate (or [Space] stays normal jump)!")
end

-- Check if a vehicle is a 4-wheel roofed car/SUV/van/truck eligible for roof-rack mounting!
local function is_roof_rack_vehicle(veh: string): boolean
	if not exists(veh) then return false end
	local mdl = ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
	if type(mdl) ~= "string" then return false end
	if ncall("VEHICLE::IS_THIS_MODEL_A_CAR", "u64->b", mdl) ~= true then return false end
	local vcls = ncall("VEHICLE::GET_VEHICLE_CLASS", "h->i32", veh)
	-- Exclude motorcycles (8), cycles (13), boats (14), helis (15), planes (16), open-wheel (22)
	if type(vcls) == "number" and (vcls == 8 or vcls == 13 or vcls == 14 or vcls == 15 or vcls == 16 or vcls == 22) then
		return false
	end
	return true
end

-- Compute exact roof height Z via `MISC::GET_MODEL_DIMENSIONS`!
local function compute_vehicle_roof_z(veh: string): number
	local mdl = ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
	if type(mdl) == "string" then
		local lo, hi = buffer.create(16), buffer.create(16)
		ncall("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", mdl, lo, hi)
		local max_z = buffer.readf32(hi, 8)
		if max_z == max_z and max_z >= 0.55 and max_z <= 3.6 then
			return max_z + 0.06
		end
	end
	return 1.05
end

local function mount_board_on_vehicle_roof(veh: string)
	if carried_board_id == nil or not exists(veh) then return end
	if not is_roof_rack_vehicle(veh) then
		notice("Roof Rack Unavailable", "Boards can only be strapped onto 4-wheel cars, SUVs, vans, or trucks.")
		return
	end
	local bid = carried_board_id
	local bd = Cat.BY_ID[bid]
	if bd == nil then return end
	roof_gen += 1
	local my_rgen = roof_gen
	if roof_ent ~= nil then delete_ent_safe(roof_ent); roof_ent = nil end
	local vx, vy, vz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", veh, true)
	if not (vx and vy and vz) then return end
	local roof_z = compute_vehicle_roof_z(veh)

	roof_veh = veh
	roof_board_id = bid
	drop_carried_board()
	spawn_board_prop_async(bid, vx, vy, vz + roof_z + 0.25, function(o: string)
		if my_rgen ~= roof_gen or not exists(veh) then delete_ent_safe(o); return end
		roof_ent = o
		-- Secure flat along vehicle roof centerline (binary-verified 10-arg radians signature!)
		ncall("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->",
			o, veh, 0, 0.0, -0.05, roof_z, 0.0, 0.0, 0.0, false, false, false, false, 2)
	end)
	play_snd("select")
	notice("Board Strapped to Roof", bd.name .. " mounted cleanly on your vehicle's roof. Drive to the coast!")
end

local function unload_board_from_roof()
	if roof_board_id == nil then return end
	local bid = roof_board_id
	roof_gen += 1
	delete_ent_safe(roof_ent)
	roof_ent = nil
	roof_veh = nil
	roof_board_id = nil
	carry_board(bid)
end

local start_surfing: (string) -> ()
local start_skateboarding: (string) -> ()

-- Keep board physically floating in water / resting on pavement after wipeout or bail!
local function leave_board_in_world(ent: string, board_id: string, is_surf: boolean)
	clear_loose_board()
	if not exists(ent) then return end
	loose_board_ent = ent
	loose_board_id = board_id
	local bd = Cat.BY_ID[board_id]
	local bname = if bd ~= nil then bd.name else "Board"
	Focus.register({
		id = "board_loose_pickup",
		entity = ent,
		is_object = true,
		name = bname,
		role = if is_surf then "Floating Surfboard" else "Dropped Skateboard",
		max_dist = 4.5,
		actions = function(): { Focus.FocusAction }
			return {
				{
					label = if is_surf then "Paddle Back On Board" else "Step Back On Board",
					on_press = function()
						local bid = loose_board_id
						clear_loose_board()
						if bid ~= nil then
							if is_surf then start_surfing(bid) else start_skateboarding(bid) end
						end
					end,
				},
				{
					label = "Pick Up " .. bname,
					on_press = function()
						local bid = loose_board_id
						clear_loose_board()
						if bid ~= nil then carry_board(bid) end
					end,
				},
			}
		end,
	})
end

-- ============================================================================
-- Surfing Lifecycle & RAGE9 Ocean Wave Physics (STRICT RADIANS + ANIMATIONS!)
-- ============================================================================
local function stop_surfing(wipeout: boolean)
	if not surf.active then return end
	local bid = surf.board_id
	local bent = surf.ent
	surf.active = false
	surf.gen += 1
	if surf.beaufort_set then
		ncall("WATER::_OVERRIDE_OCEAN_BEAUFORT_SCALE", "i32,b->", 2, false)
		surf.beaufort_set = false
	end
	if surf.cam ~= nil then
		ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, true, 380, true, false, 0)
		ncall("CAMERA::DESTROY_CAM", "i32,b->", surf.cam, false)
		surf.cam = nil
	end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) then
		ncall("ENTITY::DETACH_ENTITY", "h,b,b->", ped, true, true)
		ncall("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", ped, true, true, true)
		ncall("TASK::CLEAR_PED_TASKS", "h->", ped)
		if wipeout then
			ncall("PED::_REQUEST_RAGDOLL_FOR_PED", "h,i32,i32,i32,b,b,b->", ped, 1400, 1400, 0, false, false, false)
			notice("WIPEOUT!", "Your surfboard is floating right beside you — swim back and LT-Focus to remount or grab it!")
		elseif surf.wave_score >= 4.0 then
			award_proficiency("surf", math.min(9.0, surf.wave_score * 0.45),
				string.format("Clean Wave Ride (%.1fs) · +%.1f%%", surf.ride_time, math.min(9.0, surf.wave_score * 0.45)))
		end
	end
	surf.ent = nil
	surf.board_id = nil
	if wipeout and bent ~= nil and exists(bent) and bid ~= nil then
		-- Leave board floating in the water instead of deleting it!
		ncall("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", bent, 0.0, 0.0, surf.heading, 2, true)
		leave_board_in_world(bent, bid, true)
	else
		delete_ent_safe(bent)
		if bid ~= nil then carry_board(bid) end
	end
end

start_surfing = function(board_id: string)
	if surf.active or skate.active then return end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	local ph = wrap_rad(ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0.0)
	if not (px and py and pz) then return end

	drop_carried_board()
	clear_loose_board()
	surf.gen += 1
	local my_gen = surf.gen

	local surf_crouch_dict = if current_protagonist() == "lucia" then DICT_SURF_CROUCH_F else DICT_SURF_CROUCH_M
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_SURF_PADDLE)
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_SURF_POPUP)
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", surf_crouch_dict)

	spawn_board_prop_async(board_id, px, py, pz, function(o: string)
		if my_gen ~= surf.gen or not exists(ped) then delete_ent_safe(o); return end
		ncall("WATER::_OVERRIDE_OCEAN_BEAUFORT_SCALE", "i32,b->", 5, true)
		ncall("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", ped, false, false, false)
		ncall("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->",
			ped, o, 0, 0.0, 0.0, 0.48, 0.0, 0.0, 0.0, false, false, false, false, 2)
		play_scripted_anim(ped :: string, DICT_SURF_PADDLE, CLIP_WALK, 2200, true)

		local fx, fy = -math.sin(ph), math.cos(ph)
		local cam = ncall("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
			CAMERA_TYPE, px - fx * 5.0, py - fy * 5.0, pz + 2.2, -10.0 * DEG2RAD, 0.0, ph, 58.0, true, ROT_ZYX)
		if type(cam) == "number" and cam ~= 0 then
			ncall("CAMERA::POINT_CAM_AT_COORD", "i32,v3->", cam, px + fx * 2.5, py + fy * 2.5, pz + 1.0)
			ncall("CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, true)
			ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 360, true, false, 0)
		else
			cam = nil
		end

		surf.active = true
		surf.board_id = board_id
		surf.ent = o
		surf.phase = "paddle"
		surf.popup_t = 0.0
		surf.carve_surge = 0.0
		surf.speed = 2.5
		surf.heading = ph
		surf.balance = 0.0
		surf.wave_score = 0.0
		surf.ride_time = 0.0
		surf.cam = cam
		surf.beaufort_set = true
		surf.prev_exit = true
		surf.anim_t = 0.0
		play_snd("select")
		notice("Paddling Out", "Paddle [W/Shift] · Press [Space / X] on a swell to POP UP and carve! · [F / Y] exit.")
	end)
end

local function tick_surfing(ped: string, step: number)
	if not surf.active or surf.ent == nil or not exists(surf.ent) then
		if surf.active then stop_surfing(false) end
		return
	end
	local bd = if surf.board_id ~= nil then Cat.BY_ID[surf.board_id] else nil
	if bd == nil then stop_surfing(false); return end

	local who = current_protagonist()
	local surf_crouch_dict = if who == "lucia" then DICT_SURF_CROUCH_F else DICT_SURF_CROUCH_M
	local prof = store.surf_prof[who] / 100.0
	local ud = -(ncall("PAD::GET_CONTROL_NORMAL", "i32,u32->f32", 0, INP_MOVE_UD) or 0.0)
	local lr = -(ncall("PAD::GET_CONTROL_NORMAL", "i32,u32->f32", 0, INP_MOVE_LR) or 0.0)
	local sprint = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_SPRINT) == true
	local jump   = ncall("PAD::IS_CONTROL_JUST_PRESSED", "i32,u32->b", 0, INP_JUMP) == true
	local exit_k = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_VEH_EXIT) == true
	if exit_k and not surf.prev_exit then stop_surfing(false); return end
	surf.prev_exit = exit_k

	local bx, by, bz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", surf.ent, true)
	if not (bx and by and bz) then return end

	local has_w, wh, calm = get_water_h(bx, by, bz + 4.0)
	if not has_w then stop_surfing(false); return end

	-- Strictly RADIANS for heading, forward/right vectors & wave slopes!
	local fx, fy = -math.sin(surf.heading), math.cos(surf.heading)
	local rx, ry = math.cos(surf.heading), math.sin(surf.heading)
	local _, wh_f = get_water_h(bx + fx * 1.4, by + fy * 1.4, bz + 4.0)
	local _, wh_r = get_water_h(bx + rx * 0.9, by + ry * 0.9, bz + 4.0)
	local wave_amp = math.max(0.0, wh - calm)
	local slope_fwd = math.clamp((wh - wh_f) / 1.4, -0.5, 0.5)
	local slope_lat = math.clamp((wh_r - wh) / 0.9, -0.5, 0.5)

	if surf.phase == "paddle" then
		local pad_spd = (2.8 + (if sprint then 2.4 else 0.0)) * (0.9 + prof * 0.25)
		surf.speed = surf.speed + (pad_spd * math.max(0.0, ud) - surf.speed) * math.min(1.0, step * 3.5)
		surf.heading = wrap_rad(surf.heading + lr * (72.0 * DEG2RAD) * step)
		surf.anim_t -= step
		if surf.anim_t <= 0 then
			surf.anim_t = 1.6
			play_scripted_anim(ped, DICT_SURF_PADDLE, CLIP_WALK, 2200, true)
		end
		if jump and (wave_amp > 0.04 or surf.speed > 2.6) then
			-- Stage 2: Authentic animated prone-to-standing POP-UP transition onto the wave face!
			surf.phase = "popup"
			surf.popup_t = 0.0
			surf.speed = math.max(7.2, surf.speed + 4.4 + bd.speed * 0.35)
			surf.balance = 0.0
			surf.carve_surge = 0.0
			play_scripted_anim(ped, DICT_SURF_POPUP, CLIP_BASE, 680, false)
			play_snd("select")
		end
	elseif surf.phase == "popup" then
		surf.popup_t += step
		local frac = math.clamp(surf.popup_t / 0.52, 0.0, 1.0)
		local smooth = frac * frac * (3.0 - 2.0 * frac)
		local z_rise = 0.48 + (0.92 - 0.48) * smooth
		ncall("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->",
			ped, surf.ent, 0, 0.0, 0.0, z_rise, 0.0, 0.0, 0.0, false, false, false, false, 2)
		surf.speed = math.min(11.5 + bd.speed * 0.65, surf.speed + (3.2 + wave_amp * 5.0) * step)
		surf.heading = wrap_rad(surf.heading + lr * (46.0 * DEG2RAD) * step)
		if frac >= 1.0 then
			surf.phase = "riding"
			surf.anim_t = 0.0
			play_scripted_anim(ped, surf_crouch_dict, CLIP_IDLE, 2400, true)
			notice("UP ON THE WAVE!", "Carve Left/Right · Pump [W] down the line · [Space / X] Lip Snap Cutback!")
		end
	else
		surf.ride_time += step
		-- Down-the-line rail pumping & steep wave-face speed surge
		local pump_boost = if ud > 0.25 and math.abs(lr) > 0.18 then 3.6 + prof * 1.4 else (if ud > 0.2 then 2.4 else 0.0)
		local wave_push = math.max(0.0, slope_fwd) * 19.0 + wave_amp * 7.2 + pump_boost
		local drag = 1.55 + math.abs(lr) * 1.05
		local max_v = 11.0 + bd.speed * 0.88 + prof * 4.5
		surf.speed = math.clamp(surf.speed + (wave_push - drag) * step, 2.0, max_v)
		local carve_rate_rad = (56.0 + bd.agility * 5.4 + prof * 24.0) * DEG2RAD
		surf.heading = wrap_rad(surf.heading + lr * carve_rate_rad * step)
		surf.carve_surge = math.max(0.0, surf.carve_surge - step * 2.2)

		local perturb = (slope_lat * 1.45 - lr * 0.55) * (1.26 - bd.stability * 0.055 - prof * 0.35)
		surf.balance = surf.balance + perturb * step
		surf.balance = surf.balance * math.max(0.0, 1.0 - step * (0.68 + prof * 0.55))
		if math.abs(surf.balance) > 1.05 then
			stop_surfing(true)
			return
		end

		surf.anim_t -= step
		if surf.anim_t <= 0 then
			surf.anim_t = 1.9
			play_scripted_anim(ped, surf_crouch_dict, CLIP_IDLE, 2400, true)
		end

		if jump and surf.speed > 7.2 then
			surf.wave_score += 5.8
			surf.carve_surge = 1.0
			surf.heading = wrap_rad(surf.heading + (if lr >= 0 then 0.38 else -0.38))
			play_scripted_anim(ped, DICT_AIR_JUMP, CLIP_BASE, 700, false)
			surf.anim_t = 0.65
			award_proficiency("surf", 2.4 + prof * 0.8, if wave_amp > 0.28 then "Vertical Lip Snap!" else "Rail Cutback!")
			play_snd("select")
		else
			surf.wave_score += step * (0.75 + math.abs(lr) * 0.85)
		end

		if surf.speed <= 2.3 and surf.ride_time > 3.0 then
			surf.phase = "paddle"
			ncall("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->",
				ped, surf.ent, 0, 0.0, 0.0, 0.48, 0.0, 0.0, 0.0, false, false, false, false, 2)
			if surf.wave_score >= 3.5 then
				award_proficiency("surf", math.min(8.0, surf.wave_score * 0.4),
					string.format("Wave Complete (%.1fs)", surf.ride_time))
				surf.wave_score = 0.0
				surf.ride_time = 0.0
			end
		end
	end

	local nx, ny = bx + fx * surf.speed * step, by + fy * surf.speed * step
	local _, nwh = get_water_h(nx, ny, bz + 4.0)
	local nose_pop = if surf.phase == "popup" then -6.0 * DEG2RAD else (surf.carve_surge * 14.0 * DEG2RAD)
	local pitch_rad = math.clamp(math.atan2(wh_f - wh, 1.4) + nose_pop, -26.0 * DEG2RAD, 28.0 * DEG2RAD)
	local roll_rad  = math.clamp((surf.balance * 28.0 + lr * 22.0) * DEG2RAD, -38.0 * DEG2RAD, 38.0 * DEG2RAD)
	ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", surf.ent, nx, ny, nwh + 0.06 + surf.carve_surge * 0.16, false, false, false, 0.0)
	ncall("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", surf.ent, pitch_rad, roll_rad, surf.heading, 2, true)

	if surf.cam ~= nil then
		local cx, cy, cz = nx - fx * 5.2 + rx * 0.8, ny - fy * 5.2 + ry * 0.8, nwh + 2.35
		ncall("CAMERA::SET_CAM_COORD", "i32,v3,b->", surf.cam, cx, cy, cz, false)
		ncall("CAMERA::POINT_CAM_AT_COORD", "i32,v3->", surf.cam, nx + fx * 2.5, ny + fy * 2.5, nwh + 1.0)
	end
end

-- ============================================================================
-- Skateboarding Lifecycle & *Skate*-Inspired Trick / Grind Physics (RADIANS!)
-- ============================================================================
local function stop_skateboarding(bail: boolean)
	if not skate.active then return end
	local bid = skate.board_id
	local bent = skate.ent
	skate.active = false
	skate.gen += 1
	if skate.cam ~= nil then
		ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, true, 320, true, false, 0)
		ncall("CAMERA::DESTROY_CAM", "i32,b->", skate.cam, false)
		skate.cam = nil
	end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) then
		ncall("ENTITY::DETACH_ENTITY", "h,b,b->", ped, true, true)
		ncall("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", ped, true, true, true)
		ncall("TASK::CLEAR_PED_TASKS", "h->", ped)
		if bail then
			ncall("PED::_REQUEST_RAGDOLL_FOR_PED", "h,i32,i32,i32,b,b,b->", ped, 1200, 1200, 0, false, false, false)
			notice("BAIL!", "Board rolled nearby — LT-Focus it to step back on or pick it up!")
		end
	end
	skate.ent = nil
	skate.board_id = nil
	if bail and bent ~= nil and exists(bent) and bid ~= nil then
		-- Leave skateboard resting in-world on pavement instead of deleting!
		local bx, by, bz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", bent, true)
		if bx and by and bz then
			local gz = local_ground_z(bx, by, bz) or bz
			ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", bent, bx, by, gz + 0.08, false, false, false, 0.0)
		end
		ncall("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", bent, 0.0, 0.0, skate.heading, 2, true)
		leave_board_in_world(bent, bid, false)
	else
		delete_ent_safe(bent)
		if bid ~= nil then carry_board(bid) end
	end
end

start_skateboarding = function(board_id: string)
	if skate.active or surf.active then return end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	local ph = wrap_rad(ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0.0)
	if not (px and py and pz) then return end

	drop_carried_board()
	clear_loose_board()
	skate.gen += 1
	local my_gen = skate.gen
	local gz = local_ground_z(px, py, pz) or pz

	local skate_stance_dict = if current_protagonist() == "lucia" then DICT_SKATE_STANCE_F else DICT_SKATE_STANCE_M
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", skate_stance_dict)
	ncall("STREAMING::REQUEST_ANIM_DICT", "u32->", DICT_AIR_JUMP)

	spawn_board_prop_async(board_id, px, py, gz + 0.08, function(o: string)
		if my_gen ~= skate.gen or not exists(ped) then delete_ent_safe(o); return end
		ncall("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", ped, false, false, false)
		ncall("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->",
			ped, o, 0, 0.0, 0.0, 0.94, 0.0, 0.0, 0.0, false, false, false, false, 2)
		play_scripted_anim(ped :: string, skate_stance_dict, CLIP_IDLE, 2400, true)

		local fx, fy = -math.sin(ph), math.cos(ph)
		local cam = ncall("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
			CAMERA_TYPE, px - fx * 3.8, py - fy * 3.8, gz + 1.85, -10.0 * DEG2RAD, 0.0, ph, 56.0, true, ROT_ZYX)
		if type(cam) == "number" and cam ~= 0 then
			ncall("CAMERA::POINT_CAM_AT_COORD", "i32,v3->", cam, px + fx * 2.0, py + fy * 2.0, gz + 1.05)
			ncall("CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, true)
			ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 300, true, false, 0)
		else
			cam = nil
		end

		skate.active = true
		skate.board_id = board_id
		skate.ent = o
		skate.speed = 3.5
		skate.heading = ph
		skate.vz = 0.0
		skate.z_off = 0.0
		skate.airborne = false
		skate.grinding = false
		skate.grind_t = 0.0
		skate.grind_z = gz + 0.08
		skate.grind_yaw = 0.0
		skate.slope_pitch = 0.0
		skate.ollie_charge = 0.0
		skate.flip_pitch = 0.0
		skate.flip_roll = 0.0
		skate.trick_name = ""
		skate.combo_xp = 0.0
		skate.cam = cam
		skate.prev_exit = true
		skate.anim_t = 0.0
		play_snd("select")
		notice("Skating", "Tap [Shift/A] push · Hold & release [Space/X] Ollie · [LMB/RMB] Kickflip/Heelflip/360 Shuvit · [F/Y] pick up.")
	end)
end

local function tick_skateboarding(ped: string, step: number)
	if not skate.active or skate.ent == nil or not exists(skate.ent) then
		if skate.active then stop_skateboarding(false) end
		return
	end
	local bd = if skate.board_id ~= nil then Cat.BY_ID[skate.board_id] else nil
	if bd == nil then stop_skateboarding(false); return end

	local who = current_protagonist()
	local skate_stance_dict = if who == "lucia" then DICT_SKATE_STANCE_F else DICT_SKATE_STANCE_M
	local prof = store.skate_prof[who] / 100.0
	local ud = -(ncall("PAD::GET_CONTROL_NORMAL", "i32,u32->f32", 0, INP_MOVE_UD) or 0.0)
	local lr = -(ncall("PAD::GET_CONTROL_NORMAL", "i32,u32->f32", 0, INP_MOVE_LR) or 0.0)
	local sprint = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_SPRINT) == true
	local jump   = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_JUMP) == true
	local atk    = ncall("PAD::IS_CONTROL_JUST_PRESSED", "i32,u32->b", 0, INP_ATTACK) == true
	local aim    = ncall("PAD::IS_CONTROL_JUST_PRESSED", "i32,u32->b", 0, INP_AIM) == true
	local exit_k = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_VEH_EXIT) == true
	if exit_k and not skate.prev_exit then stop_skateboarding(false); return end
	skate.prev_exit = exit_k

	local max_v = 11.5 + bd.speed * 0.72 + prof * 3.8
	if not skate.airborne then
		if sprint and not skate.prev_sprint then
			skate.speed = math.min(max_v, skate.speed + 3.2 + bd.agility * 0.14)
			play_scripted_anim(ped, skate_stance_dict, CLIP_IDLE, 1200, false)
		elseif ud < -0.25 then
			skate.speed = math.max(0.0, skate.speed - 9.5 * step)
		else
			skate.speed = math.max(0.0, skate.speed - 0.85 * step)
		end
		skate.heading = wrap_rad(skate.heading + lr * ((78.0 + bd.agility * 4.5) * DEG2RAD) * step)

		skate.anim_t -= step
		if skate.anim_t <= 0 then
			skate.anim_t = 1.9
			play_scripted_anim(ped, skate_stance_dict, CLIP_IDLE, 2400, true)
		end

		if jump then
			skate.ollie_charge = math.min(1.0, skate.ollie_charge + step * 2.2)
		elseif skate.prev_jump and skate.ollie_charge > 0.05 then
			local was_grind = skate.grinding
			skate.airborne = true
			skate.grinding = false
			skate.grind_yaw = 0.0
			skate.vz = 4.6 + skate.ollie_charge * (2.2 + prof * 1.4) + (if was_grind then 0.6 else 0.0)
			skate.z_off = 0.06
			skate.ollie_charge = 0.0
			skate.trick_name = if was_grind then "Grind Pop-Out" else "Ollie"
			skate.combo_xp = math.max(skate.combo_xp, if was_grind then 2.8 else 1.2)
			play_scripted_anim(ped, DICT_AIR_JUMP, CLIP_BASE, 1200, false)
			play_snd("select")
		end
	else
		-- Mid-air *Skate*-style flip tricks strictly in RADIANS (2*pi = 1 true full revolution!)
		if atk then
			skate.flip_roll += TWO_PI
			skate.trick_name = if lr < -0.2 then "Heelflip" else "Kickflip"
			skate.combo_xp = math.max(skate.combo_xp, 3.0)
			play_scripted_anim(ped, DICT_AIR_JUMP, CLIP_BASE, 1000, false)
		elseif aim then
			skate.flip_pitch += TWO_PI
			skate.trick_name = if math.abs(lr) > 0.25 then "360 Varial Flip" else "360 Pop Shuvit"
			skate.combo_xp = math.max(skate.combo_xp, 3.8)
			play_scripted_anim(ped, DICT_AIR_JUMP, CLIP_BASE, 1000, false)
		end
		local spin_rad = (480.0 + bd.agility * 30.0 + prof * 180.0) * DEG2RAD
		if skate.flip_roll > 0 then skate.flip_roll = math.max(0.0, skate.flip_roll - spin_rad * step) end
		if skate.flip_pitch > 0 then skate.flip_pitch = math.max(0.0, skate.flip_pitch - spin_rad * step) end

		skate.z_off += skate.vz * step
		skate.vz -= 15.5 * step
		if skate.z_off <= 0.0 then
			skate.z_off = 0.0
			skate.vz = 0.0
			skate.airborne = false
			local bail_rad = 55.0 * DEG2RAD
			if skate.flip_roll > bail_rad or skate.flip_pitch > bail_rad then
				stop_skateboarding(true)
				return
			end
			skate.flip_roll = 0.0
			skate.flip_pitch = 0.0
			play_scripted_anim(ped, skate_stance_dict, CLIP_IDLE, 2000, true)
			if skate.combo_xp > 0 then
				award_proficiency("skate", skate.combo_xp, "Stomped " .. skate.trick_name .. "!")
				skate.combo_xp = 0.0
			end
		end
	end
	skate.prev_sprint = sprint
	skate.prev_jump = jump

	local bx, by, bz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", skate.ent, true)
	if bx and by and bz then
		local fx, fy = -math.sin(skate.heading), math.cos(skate.heading)
		local rx, ry = math.cos(skate.heading), math.sin(skate.heading)
		local nx, ny = bx + fx * skate.speed * step, by + fy * skate.speed * step
		local gz = local_ground_z(nx, ny, bz) or bz
		local base_z = bz - skate.z_off

		-- Binary-verified 3D SHAPETEST raycasts:
		--   1) Center vertical ray catches real 3D rails, benches, concrete ledges, and skatepark props!
		--   2) Forward-down ray reads true 3D ramp/kicker slope & surface normal!
		--   3) Lateral left/right rays confirm thin rail / elevated ledge drop-off edges!
		local c_hit, _, _, c_hz, _, _, _, c_ent = probe_los_ray(nx, ny, bz + 0.65, nx, ny, gz - 0.35, skate.ent, SHAPETEST_WORLD_OBJ)
		local f_hit, _, _, f_hz, fnx, fny, fnz, _ = probe_los_ray(
			nx + fx * 0.90, ny + fy * 0.90, bz + 1.10,
			nx + fx * 0.90, ny + fy * 0.90, gz - 0.60,
			skate.ent, SHAPETEST_WORLD_OBJ
		)
		local l_hit, _, _, l_hz = probe_los_ray(nx - rx * 0.55, ny - ry * 0.55, bz + 0.55, nx - rx * 0.55, ny - ry * 0.55, gz - 0.55, skate.ent, SHAPETEST_WORLD_OBJ)
		local r_hit, _, _, r_hz = probe_los_ray(nx + rx * 0.55, ny + ry * 0.55, bz + 0.55, nx + rx * 0.55, ny + ry * 0.55, gz - 0.55, skate.ent, SHAPETEST_WORLD_OBJ)

		local surf_z = if c_hit and c_hz >= gz - 0.05 then c_hz else gz
		local surf_ahead_z = if f_hit then f_hz else (local_ground_z(nx + fx * 0.90, ny + fy * 0.90, surf_z) or surf_z)
		local side_low_z = math.min(if l_hit then l_hz else gz, if r_hit then r_hz else gz)
		local rail_raise = surf_z - side_low_z
		local slope_up = surf_ahead_z - surf_z
		local hit_prop = (c_ent ~= nil and c_ent ~= ped and c_ent ~= skate.ent)

		-- Real ramp slope pitch from 3D surface normal when riding on concrete banks/quarterpipes
		local target_pitch = 0.0
		if not skate.airborne and not skate.grinding and f_hit and fnz > 0.45 and fnz < 0.99 then
			local slope_dot = -(fnx * fx + fny * fy)
			target_pitch = math.clamp(math.atan2(slope_dot, fnz), -28.0 * DEG2RAD, 32.0 * DEG2RAD)
		end
		skate.slope_pitch = skate.slope_pitch + (target_pitch - skate.slope_pitch) * math.min(1.0, step * 10.0)

		-- Detect real 3D rail/ledge/curb grind lock (descending onto elevated rail/prop OR riding thin edge)
		local on_rail_surface = (hit_prop and (surf_z - gz) > 0.12 and (surf_z - gz) < 1.35)
			or (rail_raise > 0.18 and rail_raise < 1.35)

		if not skate.airborne and not skate.grinding and skate.speed > 5.8 and slope_up > 0.22 and slope_up < 1.20 and (not f_hit or fnz < 0.96) then
			-- Natural 3D ramp / kicker launch scaled by real surface normal steepness!
			local steep = if f_hit then math.clamp(1.0 - fnz, 0.05, 0.55) else 0.18
			skate.airborne = true
			skate.vz = math.min(7.8, 3.8 + slope_up * 3.6 + steep * 4.5 + skate.speed * 0.17)
			skate.z_off = 0.08
			skate.trick_name = "Ramp Air"
			skate.combo_xp = math.max(skate.combo_xp, 2.2)
			play_scripted_anim(ped, DICT_AIR_JUMP, CLIP_BASE, 1100, false)
			play_snd("select")
		elseif on_rail_surface and skate.speed > 3.6 and ((skate.airborne and skate.vz <= 1.2 and math.abs((base_z + skate.z_off) - surf_z) < 0.55) or skate.grinding or (not skate.airborne and rail_raise > 0.24)) then
			-- Lock cleanly onto the rail / ledge surface for 50-50 or Boardslide Grind!
			local entering = not skate.grinding
			skate.grinding = true
			skate.airborne = false
			skate.vz = 0.0
			skate.z_off = 0.0
			skate.flip_pitch = 0.0
			skate.flip_roll = 0.0
			skate.grind_z = surf_z + 0.06
			skate.grind_t += step
			skate.combo_xp += step * 3.2
			local target_gyaw = if math.abs(lr) > 0.30 then (if lr > 0 then 1.28 else -1.28) else 0.0
			skate.grind_yaw = skate.grind_yaw + (target_gyaw - skate.grind_yaw) * math.min(1.0, step * 12.0)
			skate.trick_name = if math.abs(skate.grind_yaw) > 0.55 then "Boardslide Grind" else "50-50 Rail Grind"
			if entering then play_snd("select") end
			local surf_crouch_dict = if who == "lucia" then DICT_SURF_CROUCH_F else DICT_SURF_CROUCH_M
			play_scripted_anim(ped, surf_crouch_dict, CLIP_IDLE, 1400, true)
		else
			if skate.grinding then
				if skate.grind_t >= 0.45 and skate.combo_xp > 0 then
					award_proficiency("skate", math.min(6.5, skate.combo_xp),
						string.format("%s (%.1fs)!", skate.trick_name, skate.grind_t))
					skate.combo_xp = 0.0
				end
				skate.grinding = false
				skate.grind_t = 0.0
			end
			skate.grind_yaw = skate.grind_yaw * math.max(0.0, 1.0 - step * 14.0)
		end

		local final_z = if skate.grinding then skate.grind_z else (surf_z + 0.06 + skate.z_off)
		local final_pitch = if skate.airborne then skate.flip_pitch else skate.slope_pitch
		local final_yaw = wrap_rad(skate.heading + skate.grind_yaw)
		ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", skate.ent, nx, ny, final_z, false, false, false, 0.0)
		ncall("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", skate.ent, final_pitch, skate.flip_roll, final_yaw, 2, true)

		if skate.cam ~= nil then
			local cx, cy, cz = nx - fx * 3.8, ny - fy * 3.8, final_z + 1.75 + skate.z_off * 0.35
			ncall("CAMERA::SET_CAM_COORD", "i32,v3,b->", skate.cam, cx, cy, cz, false)
			ncall("CAMERA::POINT_CAM_AT_COORD", "i32,v3->", skate.cam, nx + fx * 2.0, ny + fy * 2.0, final_z + 0.95)
		end
	end
end

-- ============================================================================
-- Native 2-Arg `GameUI.menu` Shop & Home Board Deposit Flows (<= 12 rows!)
-- ============================================================================
local function open_board_shop_menu(shop_name: string, kind: "surf" | "skate" | "both", keeper_ped: string?)
	local choices: { string } = {}
	local entries: { { act: string, board: Cat.BoardDef } } = {}
	for _, b in ipairs(Cat.BOARDS) do
		if kind == "both" or b.kind == kind then
			local own = store.owned[b.id] == true
			if own then
				table.insert(choices, string.format("%s [OWNED] — Carry / Sell ($%d)", b.name, b.sell_price))
				table.insert(entries, { act = "manage", board = b })
			else
				table.insert(choices, string.format("Buy %s — $%d [SPD %d STAB %d AGL %d]", b.name, b.price, b.speed, b.stability, b.agility))
				table.insert(entries, { act = "buy", board = b })
			end
		end
	end

	open_menu_safe("board_shop", choices, function(idx: number)
		local ent = entries[idx]
		if ent == nil then return end
		local b = ent.board
		if ent.act == "buy" then
			if not charge_player(b.price) then
				Talk.speak(keeper_ped, shop_name, "local_realty", "bye", "Need $" .. tostring(b.price) .. " for that board.", 3400)
				play_snd("back")
				return
			end
			store.owned[b.id] = true
			save_store()
			carry_board(b.id)
			Talk.speak(keeper_ped, shop_name, "local_realty", "buy",
				"Freshly waxed and ready. Strap it to your car roof or store it in your Home Board Deposit anytime.", 4200)
		elseif ent.act == "manage" then
			local sub = {
				"Carry Out " .. b.name,
				string.format("Sell %s for +$%d", b.name, b.sell_price),
			}
			open_menu_safe("board_shop_sub", sub, function(si: number)
				if si == 1 then
					carry_board(b.id)
				elseif si == 2 then
					store.owned[b.id] = nil
					if carried_board_id == b.id then drop_carried_board() end
					if loose_board_id == b.id then clear_loose_board() end
					save_store()
					pay_player(b.sell_price)
					play_snd("select")
					notice("Board Sold", string.format("Sold %s for +$%d.", b.name, b.sell_price))
				end
			end)
		end
	end)
end

local function open_home_deposit_menu(rack_name: string)
	local choices: { string } = {}
	local entries: { { act: string, id: string } } = {}
	if carried_board_id ~= nil then
		local cb = Cat.BY_ID[carried_board_id]
		table.insert(choices, "Store Carried Board (" .. (cb and cb.name or carried_board_id) .. ") in Deposit")
		table.insert(entries, { act = "store", id = carried_board_id })
	end
	for _, b in ipairs(Cat.BOARDS) do
		if store.owned[b.id] and carried_board_id ~= b.id then
			table.insert(choices, string.format("Carry Out %s (%s)", b.name, if b.kind == "surf" then "Surfboard" else "Skateboard"))
			table.insert(entries, { act = "take", id = b.id })
		end
	end
	if #choices == 0 then
		table.insert(choices, "Board Deposit Empty — Buy boards at any Surf or Skate shop")
		table.insert(entries, { act = "noop", id = "" })
	end

	open_menu_safe("board_deposit", choices, function(idx: number)
		local e = entries[idx]
		if e == nil then return end
		if e.act == "store" then
			drop_carried_board()
			play_snd("select")
			notice("Board Stored", "Safely racked in " .. rack_name .. ".")
		elseif e.act == "take" then
			carry_board(e.id)
		end
	end)
end

-- ============================================================================
-- Dynamic World Scanners: Prop-Anchored Shops, 4-Wheel Roof Racks, Owned Homes
-- ============================================================================
local npc_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })
local shop_spawned: { [string]: boolean } = {}
local shop_handles: { [string]: string } = {}
local shop_display_props: { [string]: { string } } = {}
local shop_display_started: { [string]: boolean } = {}
local shop_display_set: { [string]: boolean } = {}
local dyn_shop_ent: string? = nil
local veh_focus_handle: string? = nil
local deposit_focus_id: string? = nil

local function cleanup_shop_decor(shop_id: string)
	Talk.release_venue_props("board_" .. shop_id)
	shop_display_started[shop_id] = nil
	local list = shop_display_props[shop_id]
	shop_display_props[shop_id] = nil
	if list ~= nil then
		for _, h in ipairs(list) do
			shop_display_set[h] = nil
			delete_ent_safe(h)
		end
	end
end

local function ensure_shop_decor(sh: Cat.BoardShopDef, gz: number)
	-- Built shaded coastal gazebo + counter desk right at the shopkeeper!
	Talk.ensure_venue_props("board_" .. sh.id, "pit_booth", sh.x, sh.y, gz, sh.h)

	if shop_display_started[sh.id] then return end
	shop_display_started[sh.id] = true
	shop_display_props[sh.id] = {}
	local fx, fy = -math.sin(sh.h), math.cos(sh.h)
	local rx, ry = math.cos(sh.h), math.sin(sh.h)
	local list: { { model: string, fwd: number, right: number, dh: number } } = {}
	if sh.kind == "surf" or sh.kind == "both" then
		for _, p in ipairs(Cat.SHOP_DISPLAY_SURF) do table.insert(list, p) end
	end
	if sh.kind == "skate" or sh.kind == "both" then
		for _, p in ipairs(Cat.SHOP_DISPLAY_SKATE) do table.insert(list, p) end
	end
	local sid = sh.id
	for _, dp in ipairs(list) do
		local px = sh.x + fx * dp.fwd + rx * dp.right
		local py = sh.y + fy * dp.fwd + ry * dp.right
		local pz = local_ground_z(px, py, gz) or gz
		local ph = wrap_rad(sh.h + dp.dh)
		ncall("STREAMING::REQUEST_MODEL", "u64,b->", dp.model, false)
		table.insert(obj_queue, {
			model = dp.model, tint = 0, x = px, y = py, z = pz, t = 0.0, req = nil,
			on_ready = function(ent: string)
				if not shop_display_started[sid] then delete_ent_safe(ent); return end
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ent, ph)
				ncall("OBJECT::PLACE_OBJECT_ON_GROUND_PROPERLY", "h,b,b->b", ent, false, false)
				ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ent, true)
				ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ent, true)
				if shop_display_props[sid] == nil then shop_display_props[sid] = {} end
				table.insert(shop_display_props[sid], ent)
				shop_display_set[ent] = true
			end,
		})
	end
end

local function scan_dynamic_board_props(px: number, py: number, pz: number)
	local found_kind: ("surf" | "skate")? = nil
	local found_ent: string? = nil

	for _, h in ipairs(Cat.SURF_SHOP_DETECT_PROPS) do
		for _, is_m in ipairs({ false, true }) do
			local o = ncall("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", px, py, pz, 7.5, h, 0, is_m)
			if exists(o) and not shop_display_set[o :: string] and o ~= carried_ent and o ~= roof_ent and o ~= surf.ent and o ~= loose_board_ent then
				found_kind = "surf"; found_ent = o :: string; break
			end
		end
		if found_ent ~= nil then break end
	end
	if found_ent == nil then
		for _, h in ipairs(Cat.SKATE_SHOP_DETECT_PROPS) do
			for _, is_m in ipairs({ false, true }) do
				local o = ncall("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", px, py, pz, 7.5, h, 0, is_m)
				if exists(o) and not shop_display_set[o :: string] and o ~= carried_ent and o ~= roof_ent and o ~= skate.ent and o ~= loose_board_ent then
					found_kind = "skate"; found_ent = o :: string; break
				end
			end
			if found_ent ~= nil then break end
		end
	end

	if found_ent ~= nil and found_kind ~= nil then
		if dyn_shop_ent ~= found_ent then
			Focus.unregister("board_dyn_shop")
			dyn_shop_ent = found_ent
			local k = found_kind
			-- Register dynamic shop focus directly on the real 3D prop entity!
			Focus.register({
				id = "board_dyn_shop",
				entity = found_ent,
				is_object = true,
				name = if k == "surf" then "Surfboard Rack" else "Skateboard Display",
				role = "Board Shop",
				max_dist = 6.0,
				actions = function()
					return { {
						label = if k == "surf" then "Buy / Sell Surfboards" else "Buy / Sell Skateboards",
						on_press = function() open_board_shop_menu("Leonida Board Shop", k, nil) end,
					} }
				end,
			})
		end
	elseif dyn_shop_ent ~= nil then
		Focus.unregister("board_dyn_shop")
		dyn_shop_ent = nil
	end
end

-- ============================================================================
-- Main Tick Loop (with Clean Online Safe / SixM Story-Mode Edge Teardown!)
-- ============================================================================
local scan_t = 0.0
local prev_drop_ctx = false
local story_was_active = false

local function teardown_story_world()
	if active_menu_owner ~= nil then G.ui_release(active_menu_owner); active_menu_owner = nil end
	prof_bar.active = false
	stop_surfing(false)
	stop_skateboarding(false)
	drop_carried_board()
	clear_loose_board()
	delete_ent_safe(roof_ent); roof_ent = nil; roof_veh = nil; roof_board_id = nil
	for _, sh in ipairs(Cat.SHOPS) do
		cleanup_shop_decor(sh.id)
		shop_spawned[sh.id] = nil
		shop_handles[sh.id] = nil
	end
	dyn_shop_ent = nil
	veh_focus_handle = nil
	deposit_focus_id = nil
	Focus.clear_all()
	pcall(function() npc_cast:cleanup() end)
end

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	if not vise.native.available() then return end

	if ok_gui and type(GameUI) == "table" and type(GameUI.update) == "function" then
		pcall(GameUI.update)
	end
	UI.tick(step)
	tick_obj_queue(step)
	Talk.tick(step)
	npc_cast:tick(step)
	Focus.tick(step, surf.active or skate.active or (active_menu_owner ~= nil))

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

	if surf.active then tick_surfing(ped :: string, step); return end
	if skate.active then tick_skateboarding(ped :: string, step); return end

	-- Carrying board behavior: maintain upper-body carry pose while walking; auto-stow in vehicles; wade into ocean to surf; [E/Context] drops skateboard!
	if carried_board_id ~= nil then
		local in_veh = ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) == true
		if in_veh then
			local veh = ncall("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
			if exists(veh) and is_roof_rack_vehicle(veh :: string) then
				mount_board_on_vehicle_roof(veh :: string)
			else
				drop_carried_board()
				notice("Board Stowed", "Stowed board safely while riding in a vehicle without roof racks.")
			end
		else
			maintain_carry_arm_pose(ped :: string, step)
			local bd = Cat.BY_ID[carried_board_id]
			local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
			if bd ~= nil and px and py and pz then
				if bd.kind == "surf" then
					local has_w, wh = get_water_h(px, py, pz + 2.0)
					if has_w and (wh - pz) > 0.35 then
						start_surfing(carried_board_id)
						return
					end
				else
					-- Guard skateboard drop on INPUT_CONTEXT against LT/RMB Focus aim so [E] NEVER collides with Focus actions!
					local aim_held = (ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_AIM) == true)
						or (ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_VEH_AIM) == true)
					local ctx = (not aim_held) and (ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_CONTEXT) == true)
					if ctx and not prev_drop_ctx and active_menu_owner == nil and not G.is_other_ui_active("board_skate") then
						start_skateboarding(carried_board_id)
						prev_drop_ctx = true
						return
					end
					prev_drop_ctx = ctx
				end
			end
		end
	end

	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	if not (px and py and pz) then return end

	scan_t -= step
	if scan_t <= 0 then
		scan_t = 0.70

		-- 1. Dedicated Coastal Surf & Skate Shops
		for _, sh in ipairs(Cat.SHOPS) do
			local d = dist2d(px, py, sh.x, sh.y)
			if d < 20.0 and not Discovery.has_seen("vicefix_surf_skate") and ncall("CAMERA::IS_GAMEPLAY_CAM_RENDERING", "->b") == true then
				Discovery.trigger({
					id = "vicefix_surf_skate",
					kicker = "FIRST DISCOVERY  ·  SURF & SKATE",
					title = "SURFING & SKATEBOARDING",
					body = "Buy boards at any shop with surfboards or skateboards on display, store them in your owned Home Board Deposits, strap boards onto any 4-wheel vehicle roof (LT / RMB on car), and level up Jason & Lucia's Surfing & Skateboarding proficiency!",
					footer = "ROOF RACKS  ·  OCEAN WAVES  ·  STREET TRICKS",
					look_at = { x = sh.x, y = sh.y, z = sh.z },
				})
			end
			if d < 58.0 then
				local gz = local_ground_z(sh.x, sh.y, sh.z) or sh.z
				ensure_shop_decor(sh, gz)
				if not shop_spawned[sh.id] then
					shop_spawned[sh.id] = true
					npc_cast:spawn_async({
						model = sh.model, x = sh.x, y = sh.y, z = gz,
						heading = sh.h, snap_ground = false, invincible = true,
						block_non_temp_events = true, mission_entity = true, behavior = "none", tag = sh.id,
					}, function(np, _err)
						if np ~= nil and exists(np) then
							shop_handles[sh.id] = np
							Talk.setup_living_npc(np, Talk.SCENARIOS.ARMS_CROSSED, sh.h)
							Focus.register({
								id = "board_" .. sh.id, entity = np, name = sh.keeper, role = sh.name, max_dist = 6.5,
								actions = function()
									return {
										{ label = "Talk", on_press = function() Talk.speak(np, sh.keeper, "local_realty", "greet", "Swell's clean out on Vice Beach and the curbs downtown are waxed. Need a fresh board?", 4000) end },
										{ label = "Buy / Sell Boards", on_press = function() open_board_shop_menu(sh.name, sh.kind, np) end },
									}
								end,
							})
						else
							shop_spawned[sh.id] = false
						end
					end)
				elseif d < 55.0 and shop_handles[sh.id] ~= nil and exists(shop_handles[sh.id]) then
					Talk.maintain_living_npc(shop_handles[sh.id], sh.x, sh.y, gz, sh.h, Talk.SCENARIOS.ARMS_CROSSED)
				end
			elseif d > 95.0 and shop_display_started[sh.id] then
				cleanup_shop_decor(sh.id)
			end
		end

		-- 2. Dynamic scanner for ANY shop on the map displaying surfboards/skateboards!
		scan_dynamic_board_props(px, py, pz)

		-- 3. Home Board Deposit Racks (strictly at owned residences + Jason's Place!)
		local near_dep: Cat.HomeDepositDef? = nil
		for _, dp in ipairs(Cat.HOME_DEPOSITS) do
			if is_deposit_owned(dp) and dist2d(px, py, dp.x, dp.y) < 8.0 and math.abs(pz - dp.z) < 4.5 then
				near_dep = dp
				break
			end
		end
		if near_dep ~= nil then
			if deposit_focus_id ~= near_dep.id then
				if deposit_focus_id ~= nil then Focus.unregister("board_home_dep") end
				deposit_focus_id = near_dep.id
				local dref = near_dep
				Focus.register({
					id = "board_home_dep", pos = { x = dref.x, y = dref.y, z = dref.z },
					name = dref.name, role = "Home Board Deposit", max_dist = 6.5,
					actions = function()
						return { { label = "Open Home Board Deposit", on_press = function() open_home_deposit_menu(dref.name) end } }
					end,
				})
			end
		elseif deposit_focus_id ~= nil then
			Focus.unregister("board_home_dep")
			deposit_focus_id = nil
		end

		-- 4. Vehicle Roof-Rack Focus (strictly 4-wheel roofed vehicles!)
		if (carried_board_id ~= nil or roof_veh ~= nil) and ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) ~= true then
			local best_v: string? = nil
			local best_d = 4.6
			for _, vh in ipairs(World.get_all_vehicles()) do
				if exists(vh) and (vh == roof_veh or is_roof_rack_vehicle(vh)) then
					local vx, vy, vz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", vh, true)
					if vx and vy and vz and math.abs(vz - pz) < 3.0 then
						local d = dist2d(px, py, vx, vy)
						if d < best_d then best_d = d; best_v = vh end
					end
				end
			end
			if best_v ~= nil and veh_focus_handle ~= best_v then
				Focus.unregister("board_veh_roof")
				veh_focus_handle = best_v
				local vref = best_v
				Focus.register({
					id = "board_veh_roof", entity = vref, is_object = true, name = "Vehicle Roof Rack", role = "Board Transport", max_dist = 4.8,
					actions = function(): { Focus.FocusAction }
						local acts: { Focus.FocusAction } = {}
						if carried_board_id ~= nil and is_roof_rack_vehicle(vref) then
							table.insert(acts, { label = "Strap Board to Vehicle Roof", on_press = function() mount_board_on_vehicle_roof(vref) end })
						end
						if roof_veh == vref and roof_board_id ~= nil then
							table.insert(acts, { label = "Take Board Off Roof", on_press = function() unload_board_from_roof() end })
						end
						return acts
					end,
				})
			elseif best_v == nil and veh_focus_handle ~= nil then
				Focus.unregister("board_veh_roof")
				veh_focus_handle = nil
			end
		elseif veh_focus_handle ~= nil then
			Focus.unregister("board_veh_roof")
			veh_focus_handle = nil
		end
	end
end)

vise.on_unload(function(reason: string)
	if reason == "shutdown" then return end
	if active_menu_owner ~= nil then G.ui_release(active_menu_owner); active_menu_owner = nil end
	if _prof_hud ~= nil then pcall(function() _prof_hud:remove() end) end
	pcall(function() stop_surfing(false) end)
	pcall(function() stop_skateboarding(false) end)
	pcall(drop_carried_board)
	pcall(clear_loose_board)
	pcall(function() delete_ent_safe(roof_ent); roof_ent = nil end)
	for _, sh in ipairs(Cat.SHOPS) do
		pcall(cleanup_shop_decor, sh.id)
	end
	pcall(Focus.clear_all)
	pcall(function() npc_cast:cleanup() end)
end)
