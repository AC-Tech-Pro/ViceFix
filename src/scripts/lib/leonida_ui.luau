--!strict
-- Leonida Native GTA VI UI Engine & Unified KBM + Mouse + Controller Input v3.0 (`scripts/lib/leonida_ui.luau`)
--
-- Exact 1:1 visual recreation of GTA VI's native Pause, Settings & Mod-Shop UI schema
-- (measured directly from GTA VI 1.0.2.1 Settings & Pay 'n' Spray screens + ui_kit_look.luau):
--   * Full-bleed translucent Vice magenta-plum gradient + real Vice City palm-tree silhouette wallpaper
--   * Native condensed uppercase display headers (`ArialNovaCond-Bold`), crisp sans rows & heavy hints
--   * Slanted parallelogram tab strip (`[L1]/[Q]` .. solid white active tab .. `[R1]/[E]`)
--   * Hairline-divided rows with sweeping white-to-transparent horizontal gradient highlight
--   * Authentic GTA VI pink sliders (`#FD8AB4`) with vertical notch, pink pill switches & `< 1 / 4 >` chevrons
--   * Open editorial right-side detail column with fading Vice pink rule & optional Settings-style info_box
--   * Native GTA VI dark-slate Pay 'n' Spray showroom left-curtain (NO floating boxes!) + BuckMe balance
--   * Authentic bottom-right outlined heavy Rockstar button hints (PlayStation / Xbox / KBM auto-switch!)
--   * Real Win32 Mouse Hover, Click, Slider Drag & Scroll Wheel + full KBM + Xbox/DualSense Controller!

local G = {}

export type Color = { number } -- { r, g, b, a } with r,g,b in 0..255 and a in 0..1

-- Exact GTA VI 1.0.2.1 measured colors (ui_kit_look.luau + native Settings screenshot)
G.GTA = {
	text        = { 249, 249, 249, 1.00 },
	ink         = { 32,  32,  44,  1.00 },
	panel       = { 32,  32,  44,  0.94 },
	panel_fade  = { 32,  32,  44,  0.00 },
	pink        = { 253, 138, 180, 1.00 }, -- GTA VI signature Settings slider / switch / rule pink
	pink_soft   = { 253, 138, 180, 0.25 },
	pink_zero   = { 253, 138, 180, 0.00 },
	part_edge   = { 37,  34,  47,  1.00 }, -- dark outline around sliders & toggle pills
	track_bg    = { 18,  15,  26,  0.58 }, -- slider dark track interior
	tab_fill    = { 255, 255, 255, 0.09 },
	tab_edge    = { 255, 255, 255, 0.22 },
	tab_hover   = { 255, 255, 255, 0.16 },
	list_line   = { 255, 255, 255, 0.20 },
	list_line2  = { 255, 255, 255, 0.07 },
	row_hover   = { 255, 255, 255, 0.065 },
	sweep_end   = { 210, 200, 220, 0.64 },
	off         = { 165, 163, 168, 1.00 },
	counter_off = { 255, 255, 255, 0.45 },
	thumb       = { 255, 255, 255, 0.28 },
	switch_off  = { 255, 255, 255, 0.30 },
	box         = { 28,  28,  40,  0.92 }, -- Settings > Account info_box dark card
	outline     = { 2,   2,   4,   0.95 }, -- dark edge around bottom-right hints
	hint_off    = { 115, 115, 120, 1.00 },
	-- Exact translucent GTA VI Settings magenta-plum Vice City backdrop stops
	plum_tl     = { 68,  34,  76,  0.90 },
	plum_tr     = { 132, 58,  112, 0.88 },
	plum_bl     = { 50,  24,  64,  0.92 },
	plum_br     = { 104, 46,  96,  0.90 },
	-- Shop / status semantic accents
	mint        = { 76,  218, 152, 1.00 },
	amber       = { 255, 194, 78,  1.00 },
	teal        = { 54,  214, 224, 1.00 },
	red         = { 236, 78,  88,  1.00 },
	lilac       = { 196, 140, 255, 1.00 },
}

-- Backward-compatible palette alias (tuned cleanly to GTA VI palette)
G.COL = {
	dim = { 8, 8, 14, 0.56 },
	bg = { 32, 32, 44, 0.94 },
	header = { 28, 28, 40, 0.96 },
	card = { 32, 32, 44, 0.94 },
	subcard = { 22, 22, 34, 0.88 },
	row_bg = { 255, 255, 255, 0.04 },
	row_hover = { 255, 255, 255, 0.085 },
	row_sel = { 249, 249, 249, 0.98 },
	line = { 255, 255, 255, 0.18 },
	line_hi = { 255, 255, 255, 0.28 },
	bar_bg = { 255, 255, 255, 0.16 },
	text = { 249, 249, 249, 1.0 },
	sub = { 192, 192, 204, 1.0 },
	muted = { 142, 142, 156, 1.0 },
	ink = { 32, 32, 44, 1.0 },
	coral = { 253, 138, 180, 1.0 },
	pink = { 253, 138, 180, 1.0 },
	amber = { 255, 194, 78, 1.0 },
	gold = { 255, 194, 78, 1.0 },
	cyan = { 54, 214, 224, 1.0 },
	teal = { 54, 214, 224, 1.0 },
	mint = { 76, 218, 152, 1.0 },
	purple = { 196, 140, 255, 1.0 },
	red = { 236, 78, 88, 1.0 },
	pause_bg = { 32, 32, 44, 0.95 },
	pause_hdr = { 28, 28, 40, 0.98 },
	pause_panel = { 32, 32, 44, 0.95 },
	pause_card = { 28, 28, 40, 0.94 },
	pause_row = { 255, 255, 255, 0.05 },
	pause_sel = { 249, 249, 249, 0.98 },
	pause_ink = { 32, 32, 44, 1.0 },
	pause_line = { 255, 255, 255, 0.18 },
	pause_accent = { 253, 138, 180, 1.0 },
}

export type FontSpec = { px: number, w: number } -- { base_1080p_px, weight: 0=Regular 1=SemiBold 2=Bold }

G.F = {
	-- Exact pixel-matched GTA VI Settings typography (identical to mod_manager_bridge.asi v3.1.1!)
	cond_xl = { px = 36,   w = 2 } :: FontSpec, -- top-left display titles ("MODS", showroom title)
	cond_lg = { px = 27,   w = 2 } :: FontSpec, -- section headers & editorial detail headings
	cond_md = { px = 20,   w = 2 } :: FontSpec, -- slanted tab strip
	cond_sm = { px = 15.5, w = 2 } :: FontSpec, -- pink micro-labels, stat headers, badges
	heavy   = { px = 19,   w = 2 } :: FontSpec, -- prices & bottom-right outlined button hints
	money   = { px = 30,   w = 2 } :: FontSpec, -- top-right BuckMe / Cash balance
	-- Standard faces (preserved for compatibility)
	h1      = { px = 36,   w = 2 } :: FontSpec,
	h2      = { px = 27,   w = 2 } :: FontSpec,
	h3      = { px = 21,   w = 1 } :: FontSpec,
	bold    = { px = 21,   w = 1 } :: FontSpec,
	body    = { px = 21,   w = 0 } :: FontSpec, -- hairline row labels & editorial paragraphs
	small   = { px = 16.5, w = 0 } :: FontSpec, -- row subtitles & captions
	micro   = { px = 15,   w = 2 } :: FontSpec,
}

function G.init_fonts(_target_sh: number?)
	-- No-op: text uses VISE's hardware-scaled `draw_text_px` / `measure_text_px` directly at live viewport scale!
end

-- ---------------------------------------------------------------------------
-- Viewport & Adaptive Resolution Scaling
-- ---------------------------------------------------------------------------
local bridge_w, bridge_h = 1920, 1080

function G.set_bridge_viewport(w: number, h: number)
	if w >= 640 and h >= 480 then
		bridge_w, bridge_h = w, h
	end
end

function G.viewport(): (number, number, number)
	local sw, sh = bridge_w, bridge_h
	if vise and vise.ui and vise.ui.viewport_size then
		local ok, vw, vh = pcall(vise.ui.viewport_size)
		if ok and type(vw) == "number" and type(vh) == "number" and vw >= 640 and vh >= 480 then
			sw, sh = vw, vh
		end
	end
	local scale = math.clamp(sh / 1080.0, 0.85, 2.0)
	return sw, sh, scale
end

function G.u(): number
	local _, _, scale = G.viewport()
	return scale
end

function G.safe_canvas(sw: number, sh: number): (number, number)
	local safe_w = math.min(sw, math.floor(sh * 16 / 9 + 0.5))
	local safe_x = math.floor((sw - safe_w) * 0.5)
	return safe_x, safe_w
end

function G.adaptive_frame(sw: number, sh: number, frac_w: number?, frac_h: number?, max_w: number?, max_h: number?): (number, number, number, number)
	local fw_f = frac_w or 0.88
	local fh_f = frac_h or 0.88
	local mw = max_w
	local mh = max_h
	if mw == nil and fw_f > 2.0 then
		mw = fw_f; mh = fh_f; fw_f = 0.88; fh_f = 0.88
	end
	local fw = math.min(mw or 1920, math.floor(sw * fw_f))
	local fh = math.min(mh or 960, math.floor(sh * fh_f))
	fw = math.max(920, math.min(fw, sw - 56))
	fh = math.max(620, math.min(fh, sh - 56))
	local fx = math.floor((sw - fw) * 0.5)
	local fy = math.floor((sh - fh) * 0.5)
	return fx, fy, fw, fh
end

-- GTA VI native HUD_PauseMenu depth-of-field blur post-FX (0xF4089660)
local PAUSE_POSTFX = 0xF4089660
function G.set_pause_blur(on: boolean)
	if not (vise and vise.native and vise.native.available and vise.native.available()) then return end
	if not on then
		-- Always stop unconditionally (post-FX queue has 1-frame activation latency!)
		pcall(vise.native.call, "GRAPHICS::_STOP_ANIMPOSTFX_STACKHASH", "u32->", PAUSE_POSTFX)
		return
	end
	local ok, playing = pcall(vise.native.call, "GRAPHICS::_IS_ANIMPOSTFX_STACKHASH_PLAYING", "u32->b", PAUSE_POSTFX)
	if ok and playing ~= true then
		pcall(vise.native.call, "GRAPHICS::_PLAY_ANIMPOSTFX_STACKHASH", "u32->", PAUSE_POSTFX)
	end
end

-- ---------------------------------------------------------------------------
-- Smooth Animation Math
-- ---------------------------------------------------------------------------
function G.lerp(a: number, b: number, t: number): number
	return a + (b - a) * math.clamp(t, 0, 1)
end

function G.damp(cur: number, target: number, speed: number, dt: number): number
	local k = 1 - math.exp(-speed * math.max(0, math.min(dt, 0.1)))
	return cur + (target - cur) * k
end

function G.ease_out_cubic(t: number): number
	local c = math.clamp(t, 0, 1)
	local inv = 1 - c
	return 1 - inv * inv * inv
end

function G.with_alpha(col: Color?, mult: number): Color
	if col == nil then return { 255, 255, 255, math.clamp(mult, 0, 1) } end
	return { col[1], col[2], col[3], (col[4] or 1.0) * math.clamp(mult, 0, 1) }
end

-- ---------------------------------------------------------------------------
-- Real Win32 Mouse Telemetry & Active Input Device Tracking ("kbm" | "xbox" | "ps")
-- ---------------------------------------------------------------------------
export type MouseState = {
	x: number, y: number, w: number, h: number,
	lmb: boolean, rmb: boolean, prev_lmb: boolean, prev_rmb: boolean,
	clicked: boolean, rclicked: boolean, lmb_click: boolean, rmb_click: boolean,
	wheel: number, moved: boolean, active: boolean,
}

G.mouse = {
	x = 960, y = 540, w = 1920, h = 1080,
	lmb = false, rmb = false, prev_lmb = false, prev_rmb = false,
	clicked = false, rclicked = false, lmb_click = false, rmb_click = false,
	wheel = 0, moved = false, active = false,
} :: MouseState

G.input_mode = "kbm" :: string -- "kbm" | "xbox" | "ps"

local mouse_owners: { [string]: boolean } = {}
local pending_wheel = 0
local raw_mouse = { x = 960, y = 540, w = 1920, h = 1080, lmb = false, rmb = false, moved = false }

local function detect_pad_style(): string
	if vise and vise.input and vise.input.pad_type then
		local ok, pt = pcall(vise.input.pad_type)
		if ok and type(pt) == "string" then
			local lo = string.lower(pt)
			if lo == "dualsense" or lo == "dualshock" then return "ps" end
		end
	end
	return "xbox"
end

function G.request_mouse(owner: string, active: boolean)
	local prev_any = next(mouse_owners) ~= nil
	if active then mouse_owners[owner] = true else mouse_owners[owner] = nil end
	local now_any = next(mouse_owners) ~= nil
	G.mouse.active = now_any
	if prev_any ~= now_any then
		pcall(vise.events.emit, "modmgr:cmd", { op = "mouse", active = now_any })
		if not now_any then
			pending_wheel = 0
			G.mouse.clicked = false
			G.mouse.rclicked = false
			G.mouse.wheel = 0
		end
	end
end

if vise and vise.events and vise.events.on then
	vise.events.on("modmgr:mouse", function(p: any)
		if type(p) ~= "table" then return end
		if type(p.x) == "number" then raw_mouse.x = p.x end
		if type(p.y) == "number" then raw_mouse.y = p.y end
		if type(p.w) == "number" and p.w >= 640 then raw_mouse.w = p.w; bridge_w = p.w end
		if type(p.h) == "number" and p.h >= 480 then raw_mouse.h = p.h; bridge_h = p.h end
		if type(p.lmb) == "boolean" then raw_mouse.lmb = p.lmb end
		if type(p.rmb) == "boolean" then raw_mouse.rmb = p.rmb end
		if type(p.wheel) == "number" and p.wheel ~= 0 then pending_wheel += p.wheel end
		if p.moved == true or p.lmb == true or p.rmb == true or (type(p.wheel) == "number" and p.wheel ~= 0) then
			raw_mouse.moved = true
			G.input_mode = "kbm"
		end
	end)
	vise.events.on("modmgr:state", function(p: any)
		if type(p) == "table" and type(p.vp_w) == "number" and type(p.vp_h) == "number" then
			G.set_bridge_viewport(p.vp_w, p.vp_h)
		end
	end)
	vise.events.on("modmgr:ui_lock_state", function(p: any)
		if type(p) ~= "table" then return end
		G.ui_lock.busy = (p.busy == true)
		G.ui_lock.engine_busy = (p.engine_busy == true)
		G.ui_lock.owner = if type(p.owner) == "string" then p.owner else ""
	end)
	vise.events.on("vicefix:online_mode", function(p: any)
		if type(p) ~= "table" then return end
		if type(p.mode) == "string" then
			G.online_mode = p.mode
		end
	end)
end

-- ---------------------------------------------------------------------------
-- Online Mod / GTA Online / SixM Runtime Compatibility State (List 4 Item 7)
-- ---------------------------------------------------------------------------
G.online_mode = "story" :: string -- "story" | "online_safe" | "sixm"

function G.is_story_mode(): boolean
	return G.online_mode == "story"
end

function G.is_online_safe(): boolean
	return G.online_mode == "online_safe"
end

function G.is_sixm(): boolean
	return G.online_mode == "sixm"
end

-- ---------------------------------------------------------------------------
-- Universal Player Safety Shield (List 4 Items 19 & 22)
-- Protects the player during vehicle spawns, benchmarks, custom scenes/animations,
-- and non-pause interactive world menus (matching vanilla GTA VI NPC-interaction
-- safety), and ALWAYS cleanly restores vulnerable gameplay on exit!
-- ---------------------------------------------------------------------------
local safe_holders: { [string]: string } = {} -- owner -> "scene" | "spawn" | "benchmark" | "world_menu"
local safe_active = false

local function apply_player_safety(enable: boolean, lock_ragdoll: boolean)
	if not (vise and vise.native and vise.native.available and vise.native.available()) then return end
	local okp, ped = pcall(vise.native.call, "PLAYER::PLAYER_PED_ID", "->h")
	if not okp or type(ped) ~= "string" or #ped ~= 16 then return end
	pcall(vise.native.call, "ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, enable)
	pcall(vise.native.call, "PLAYER::SET_EVERYONE_IGNORE_PLAYER", "h,b->", ped, enable)
	pcall(vise.native.call, "PLAYER::SET_POLICE_IGNORE_PLAYER", "h,b->", ped, enable)
	pcall(vise.native.call, "PED::SET_PED_CAN_RAGDOLL", "h,b->", ped, not (enable and lock_ragdoll))
end

local function refresh_safe_shield()
	local any_holder = false
	local need_no_ragdoll = false
	for _, mode in pairs(safe_holders) do
		any_holder = true
		if mode ~= "world_menu" then need_no_ragdoll = true end
	end
	if any_holder then
		safe_active = true
		apply_player_safety(true, need_no_ragdoll)
	elseif safe_active then
		safe_active = false
		apply_player_safety(false, false)
	end
end

function G.begin_safe_scene(owner: string, mode: string?)
	if owner == "" then return end
	safe_holders[owner] = mode or "scene"
	refresh_safe_shield()
end

function G.end_safe_scene(owner: string)
	if owner == "" then return end
	safe_holders[owner] = nil
	refresh_safe_shield()
end

function G.tick_safe_scene()
	if not safe_active then return end
	refresh_safe_shield()
end

function G.clear_all_safe_scenes()
	table.clear(safe_holders)
	if safe_active then
		safe_active = false
		apply_player_safety(false, false)
	end
end

-- UI-05: Safe wrapper around GTA VI's native `GameUI.menu` for interactive world menus!
-- Acquires `G.ui_acquire` + `G.begin_safe_scene`, exits idle cam once ONLY if active,
-- and guarantees clean release on select, cancel, or open failure.
function G.open_safe_menu(owner: string, rows: { any }, opts: { [string]: any }?): boolean
	if not G.ui_acquire(owner, "world_menu") then
		return false
	end
	local ok_gui, GameUI = pcall(function()
		return require("game_ui")
	end)
	if not ok_gui or type(GameUI) ~= "table" or type(GameUI.menu) ~= "function" then
		G.ui_release(owner)
		return false
	end
	if vise and vise.native and vise.native.available and vise.native.available() then
		local ok_idle, is_idle = pcall(vise.native.call, "CAMERA::IS_CINEMATIC_IDLE_CAM_RENDERING", "->b")
		if ok_idle and is_idle == true then
			pcall(vise.native.call, "CAMERA::_TRIGGER_CINEMATIC_CAM_EXIT", "->")
		end
	end
	local src = opts or {}
	local stay_open = (src.stay_open == true)
	local user_sel = src.on_select
	local user_cancel = src.on_cancel
	local wrapped: { [string]: any } = {}
	for k, v in pairs(src) do
		wrapped[k] = v
	end
	wrapped.on_select = function(idx: number, row: any)
		if not stay_open then
			G.ui_release(owner)
		end
		if type(user_sel) == "function" then
			user_sel(idx, row)
		end
	end
	wrapped.on_cancel = function()
		G.ui_release(owner)
		if type(user_cancel) == "function" then
			user_cancel()
		end
	end
	local ok_call, ok_open = pcall(GameUI.menu, rows, wrapped)
	if not ok_call or ok_open ~= true then
		G.ui_release(owner)
		return false
	end
	return true
end

-- ---------------------------------------------------------------------------
-- Centralized Global UI Overlap Mutex + Native HUD Health/Stamina Bar Refill
-- Guarantees NO two menus, prompts, or hotkeys ever stack on top of each other.
-- ---------------------------------------------------------------------------
G.ui_lock = {
	busy = false,
	engine_busy = false,
	owner = "",
	local_owner = "",
}

function G.is_other_ui_active(self_owner: string?): boolean
	local me = self_owner or ""
	if G.ui_lock.engine_busy then return true end
	if G.ui_lock.busy and G.ui_lock.owner ~= "" and G.ui_lock.owner ~= me then
		return true
	end
	if G.ui_lock.local_owner ~= "" and G.ui_lock.local_owner ~= me then
		return true
	end
	return false
end

function G.ui_acquire(owner: string, kind: string?): boolean
	if G.is_other_ui_active(owner) then return false end
	G.ui_lock.local_owner = owner
	G.ui_lock.busy = true
	G.ui_lock.owner = owner
	if (kind or "menu") ~= "pause" then
		G.begin_safe_scene("ui:" .. owner, "world_menu")
	end
	if vise and vise.events and vise.events.emit then
		pcall(vise.events.emit, "modmgr:ui_lock", { owner = owner, open = true, kind = kind or "menu" })
	end
	return true
end

function G.ui_heartbeat(owner: string)
	if G.ui_lock.local_owner == owner and vise and vise.events and vise.events.emit then
		pcall(vise.events.emit, "modmgr:ui_lock", { owner = owner, open = true, kind = "heartbeat" })
	end
end

function G.ui_release(owner: string)
	if G.ui_lock.local_owner == owner or owner == "" then
		G.ui_lock.local_owner = ""
	end
	if G.ui_lock.owner == owner then
		G.ui_lock.busy = false
		G.ui_lock.owner = ""
	end
	if owner ~= "" then
		G.end_safe_scene("ui:" .. owner)
	end
	if vise and vise.events and vise.events.emit then
		pcall(vise.events.emit, "modmgr:ui_lock", { owner = owner, open = false })
	end
end

-- Smooth native GTA VI HUD health & stamina bar refill animation (zero bottom hint spam!)
type BarRefillJob = {
	start_hp: number,
	target_hp: number,
	stamina: boolean,
	elapsed: number,
	dur: number,
	last_step_hp: number,
}
local bar_refill: BarRefillJob? = nil

function G.start_bar_refill(heal_amount: number?, restore_stamina: boolean?, duration_s: number?)
	if not (vise and vise.native and vise.native.available and vise.native.available()) then return end
	local okp, ped = pcall(vise.native.call, "PLAYER::PLAYER_PED_ID", "->h")
	if not okp or type(ped) ~= "string" or #ped ~= 16 then return end
	local okc, cur_hp = pcall(vise.native.call, "ENTITY::GET_ENTITY_HEALTH", "h->i32", ped)
	local okm, max_hp = pcall(vise.native.call, "ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", ped)
	local ch = if okc and type(cur_hp) == "number" then cur_hp else 100
	local mh = if okm and type(max_hp) == "number" and max_hp > 100 then max_hp else 200
	local target = if heal_amount == nil or heal_amount <= 0 then mh else math.min(mh, ch + math.floor(heal_amount))
	bar_refill = {
		start_hp = ch,
		target_hp = math.max(ch, target),
		stamina = (restore_stamina ~= false),
		elapsed = 0.0,
		dur = math.clamp(duration_s or 1.15, 0.35, 2.5),
		last_step_hp = ch,
	}
	if restore_stamina ~= false then
		pcall(vise.native.call, "HUD::_SIGNAL_STAMINA_HUD_METER", "->")
	end
end

function G.tick_bar_refill(dt: number)
	local job = bar_refill
	if job == nil then return end
	if not (vise and vise.native and vise.native.available and vise.native.available()) then
		bar_refill = nil
		return
	end
	local okp, ped = pcall(vise.native.call, "PLAYER::PLAYER_PED_ID", "->h")
	if not okp or type(ped) ~= "string" or #ped ~= 16 then
		bar_refill = nil
		return
	end
	job.elapsed += math.max(0.0, math.min(dt, 0.25))
	local t = math.clamp(job.elapsed / job.dur, 0.0, 1.0)
	local ease = 1.0 - (1.0 - t) * (1.0 - t)
	local hp = math.floor(job.start_hp + (job.target_hp - job.start_hp) * ease + 0.5)
	if hp > job.last_step_hp or t >= 1.0 then
		job.last_step_hp = hp
		local zero_ent = string.rep("\0", 16)
		pcall(vise.native.call, "ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", ped, hp, zero_ent, false, false)
	end
	if job.stamina then
		pcall(vise.native.call, "PED::CHANGE_PED_STAMINA", "h,f32->b", ped, 25.0 * dt / job.dur * 4.0)
		pcall(vise.native.call, "HUD::_SIGNAL_STAMINA_HUD_METER", "->")
	end
	if t >= 1.0 then
		if job.stamina then
			pcall(vise.native.call, "PED::_RESTORE_PED_STAMINA", "h,f32->", ped, 100.0)
			pcall(vise.native.call, "PED::_RESET_PED_STAMINA", "h->", ped)
			pcall(vise.native.call, "HUD::_SIGNAL_STAMINA_HUD_METER", "->")
		end
		bar_refill = nil
	end
end

function G.step_mouse()
	local sw, sh = G.viewport()
	local sx = if raw_mouse.w > 0 then (sw / raw_mouse.w) else 1.0
	local sy = if raw_mouse.h > 0 then (sh / raw_mouse.h) else 1.0
	G.mouse.x = math.clamp(math.floor(raw_mouse.x * sx + 0.5), 0, sw)
	G.mouse.y = math.clamp(math.floor(raw_mouse.y * sy + 0.5), 0, sh)
	G.mouse.w = sw
	G.mouse.h = sh
	G.mouse.prev_lmb = G.mouse.lmb
	G.mouse.prev_rmb = G.mouse.rmb
	G.mouse.lmb = raw_mouse.lmb
	G.mouse.rmb = raw_mouse.rmb
	G.mouse.clicked = G.mouse.lmb and not G.mouse.prev_lmb
	G.mouse.rclicked = G.mouse.rmb and not G.mouse.prev_rmb
	G.mouse.lmb_click = G.mouse.clicked
	G.mouse.rmb_click = G.mouse.rclicked
	G.mouse.wheel = pending_wheel
	pending_wheel = 0
	G.mouse.moved = raw_mouse.moved
	raw_mouse.moved = false
end

function G.in_rect(mx: number, my: number, x: number, y: number, w: number, h: number): boolean
	return mx >= x and mx <= x + w and my >= y and my <= y + h
end

function G.hit(x: number, y: number, w: number, h: number): (boolean, boolean)
	if not G.mouse.active or G.input_mode ~= "kbm" then return false, false end
	local hov = G.in_rect(G.mouse.x, G.mouse.y, x, y, w, h)
	return hov, hov and G.mouse.clicked
end

-- ---------------------------------------------------------------------------
-- 100% Native GTA VI Direct2D -> TxdStore Compositor Bridge (`mod_manager_bridge.asi` v4.0)
-- ZERO ImGui calls! Renders inside GTA VI's own engine frame via 2-3 native sprites!
-- ---------------------------------------------------------------------------
export type NativeLayout = {
	sw: number, sh: number, u: number,
	safe_x0: number, safe_w: number,
	panel_x: number, panel_w: number,
	list_x: number, list_y: number, list_w: number, list_bot: number,
	row_h: number, hdr_h: number,
	tab_y: number, tab_h: number,
	detail_x: number, detail_w: number,
	hints_right: number,
	max_rows: number,
}

-- Pixel-identical to `gta6ui::compute_layout` in `gta6_native_compositor.hpp` v5.0
-- Strictly respects GTA VI's centered 16:9 safe frame on both 16:9 and 21:9 ultrawide!
function G.layout(sw: number, sh: number, is_showroom: boolean, has_sub_rows: boolean): NativeLayout
	local W = math.max(640, sw)
	local H = math.max(480, sh)
	local u = math.clamp(H / 1080.0, 0.72, 2.2)
	local hints_right = W - 38.0 * u
	if is_showroom then
		local pw = math.min(540.0 * u, W * 0.34)
		local lx = 32.0 * u
		local lw = pw - 64.0 * u
		local ly = 158.0 * u
		local rh = 64.0 * u
		local lb = H - 144.0 * u
		local dw = math.min(430.0 * u, W * 0.28)
		return {
			sw = W, sh = H, u = u,
			safe_x0 = 0, safe_w = W,
			panel_x = 0, panel_w = pw,
			list_x = lx, list_y = ly, list_w = lw, list_bot = lb,
			row_h = rh, hdr_h = 54.0 * u,
			tab_y = 74.0 * u, tab_h = 33.0 * u,
			detail_x = hints_right - dw, detail_w = dw,
			hints_right = hints_right,
			max_rows = math.clamp(math.floor((lb - ly) / rh), 5, 11),
		}
	end
	-- UI-11: Center non-showroom menus inside GTA VI's 16:9 safe frame on 21:9/32:9 ultrawide!
	local safe_w = math.min(W, H * (16.0 / 9.0))
	local safe_x0 = math.floor((W - safe_w) * 0.5)
	local lx = safe_x0 + 32.0 * u
	local lw = math.min(928.0 * u, math.max(560.0 * u, safe_w * 0.484))
	local ly = if has_sub_rows then (184.0 * u) else (138.0 * u)
	local rh = if has_sub_rows then (66.0 * u) else (62.0 * u)
	local lb = H - 150.0 * u
	local dw = math.min(660.0 * u, math.max(280.0 * u, safe_w - (lx - safe_x0) - lw - 138.0 * u))
	local dx = safe_x0 + safe_w - 70.0 * u - dw
	return {
		sw = W, sh = H, u = u,
		safe_x0 = safe_x0, safe_w = safe_w,
		panel_x = 0, panel_w = W,
		list_x = lx, list_y = ly, list_w = lw, list_bot = lb,
		row_h = rh, hdr_h = 72.0 * u,
		tab_y = 74.0 * u, tab_h = 34.0 * u,
		detail_x = dx, detail_w = dw,
		hints_right = safe_x0 + safe_w - 38.0 * u,
		max_rows = math.clamp(math.floor((lb - ly) / rh), 6, 12),
	}
end

function G.rgb_hex(col: Color?): number
	if col == nil then return 0 end
	local r = math.clamp(math.floor((col[1] or 255) + 0.5), 0, 255)
	local g = math.clamp(math.floor((col[2] or 255) + 0.5), 0, 255)
	local b = math.clamp(math.floor((col[3] or 255) + 0.5), 0, 255)
	return r * 65536 + g * 256 + b
end

-- Exact mouse hit-testing matching `Gta6Compositor` (for TxdStore menus!)
function G.hit_tabs(L: NativeLayout, tab_names: { string }): (number, number?)
	if not G.mouse.active or G.input_mode ~= "kbm" or #tab_names == 0 then return -1, nil end
	local u = L.u
	local multi = #tab_names > 1
	local cx = L.list_x + (if multi then (46.0 * u) else 0.0)
	local hover = -1
	local clicked: number? = nil
	for i, nm in ipairs(tab_names) do
		-- Arial Nova Cond Bold 19.5px averages ~9.45px/char uppercase + 32px padding
		local tw = math.max(68.0 * u, #nm * 9.45 * u + 32.0 * u)
		if G.in_rect(G.mouse.x, G.mouse.y, cx - 4.0 * u, L.tab_y, tw + 4.0 * u, L.tab_h) then
			hover = i - 1
			if G.mouse.clicked then clicked = i end
		end
		cx += tw + 5.0 * u
	end
	return hover, clicked
end

function G.hit_slider(L: NativeLayout, ry: number, rh: number): number?
	if not G.mouse.active or G.input_mode ~= "kbm" or not G.mouse.lmb then return nil end
	local u = L.u
	local sl_w = 186.0 * u
	local sx = L.list_x + L.list_w - 28.0 * u - 86.0 * u - sl_w
	if G.in_rect(G.mouse.x, G.mouse.y, sx - 8.0 * u, ry, sl_w + 16.0 * u, rh) then
		return math.clamp((G.mouse.x - sx) / sl_w, 0.0, 1.0)
	end
	return nil
end

function G.hit_choice(L: NativeLayout, ry: number, rh: number): number?
	if not G.mouse.active or G.input_mode ~= "kbm" or not G.mouse.clicked then return nil end
	local u = L.u
	local right_x = L.list_x + L.list_w - 28.0 * u
	if G.in_rect(G.mouse.x, G.mouse.y, right_x - 52.0 * u, ry, 26.0 * u, rh) then return -1 end
	if G.in_rect(G.mouse.x, G.mouse.y, right_x - 24.0 * u, ry, 30.0 * u, rh) then return 1 end
	return nil
end

function G.hit_balance(L: NativeLayout): boolean
	if not G.mouse.active or G.input_mode ~= "kbm" or not G.mouse.clicked then return false end
	local u = L.u
	return G.in_rect(G.mouse.x, G.mouse.y, L.hints_right - 340.0 * u, 100.0 * u, 350.0 * u, 68.0 * u)
end

local last_doc_owner = ""
local last_doc_sig = ""

local function fast_sig(v: any, out: { string })
	local tv = type(v)
	if tv == "string" then
		table.insert(out, v)
	elseif tv == "number" then
		table.insert(out, tostring(math.floor(v * 1000 + 0.5)))
	elseif tv == "boolean" then
		table.insert(out, if v then "T" else "F")
	elseif tv == "table" then
		table.insert(out, "{")
		local n = #v
		if n > 0 then
			for i = 1, n do fast_sig(v[i], out); table.insert(out, ",") end
		else
			-- Stable deterministic field list for UiDoc/UiRow/UiDetail/UiHint
			local keys = {
				"owner", "mode", "opaque", "title", "tab_idx", "tab_hover", "section_head", "sub_banner",
				"sel_idx", "scroll_idx", "hover_idx", "sel_num", "total_items",
				"has_balance", "buckme_str", "cash_str", "pay_buckme",
				"toast", "toast_col", "footnote", "input_mode",
				"tabs", "rows", "detail", "hints",
				"kind", "label", "sub", "val_text", "val_col", "accent", "bool_val", "locked", "slider_frac", "choice_idx", "choice_tot",
				"body", "extra_label", "extra_text", "box_image", "box_heading", "box_text",
				"price_text", "maker_line", "spec_line1", "spec_line2", "spec_line2_col", "bars",
				"value", "text", "color", "action", "disabled",
			}
			for _, k in ipairs(keys) do
				local fv = v[k]
				if fv ~= nil then
					table.insert(out, k); table.insert(out, ":"); fast_sig(fv, out); table.insert(out, ";")
				end
			end
		end
		table.insert(out, "}")
	end
end

-- Submits a `UiDoc` table to `mod_manager_bridge.asi` v4.0 (`leonida_ui:render`), ONLY emitting when changed!
function G.submit_doc(owner: string, doc: { [string]: any })
	if G.is_other_ui_active(owner) then return end
	G.ui_acquire(owner, "menu")
	doc.owner = owner
	doc.input_mode = G.input_mode
	local parts: { string } = {}
	fast_sig(doc, parts)
	local sig = table.concat(parts)
	if last_doc_owner == owner and last_doc_sig == sig then return end
	last_doc_owner = owner
	last_doc_sig = sig
	if vise and vise.events and vise.events.emit then
		pcall(vise.events.emit, "leonida_ui:render", doc)
	end
end

function G.close_doc(owner: string)
	if last_doc_owner == owner then
		last_doc_owner = ""
		last_doc_sig = ""
	end
	G.ui_release(owner)
	if vise and vise.events and vise.events.emit then
		pcall(vise.events.emit, "leonida_ui:close", { owner = owner })
	end
end

local GLYPHS: { [string]: { kbm: string, xbox: string, ps: string } } = {
	accept    = { kbm = "ENTER",  xbox = "A",       ps = "×" },
	back      = { kbm = "ESC",    xbox = "B",       ps = "○" },
	alt       = { kbm = "T",      xbox = "X",       ps = "□" },
	extra     = { kbm = "F",      xbox = "Y",       ps = "△" },
	tabs      = { kbm = "Q / E",  xbox = "LB / RB", ps = "L1 / R1" },
	tab_left  = { kbm = "Q",      xbox = "LB",      ps = "L1" },
	tab_right = { kbm = "E",      xbox = "RB",      ps = "R1" },
	nav       = { kbm = "W/S",    xbox = "D-PAD",   ps = "D-PAD" },
	adjust    = { kbm = "A / D",  xbox = "L / R",   ps = "L / R" },
	interact  = { kbm = "E",      xbox = "Y",       ps = "△" },
	mods_key  = { kbm = "F11",    xbox = "LB+VIEW", ps = "L1+OPT" },
}

function G.glyph(action: string): string
	local g = GLYPHS[action]
	if g == nil then return action end
	if G.input_mode == "ps" then return g.ps end
	if G.input_mode == "xbox" then return g.xbox end
	return g.kbm
end

-- ---------------------------------------------------------------------------
-- Core Drawing Primitives
-- ---------------------------------------------------------------------------
local function rgba(c: Color): (number, number, number, number)
	return (c[1] or 255) / 255, (c[2] or 255) / 255, (c[3] or 255) / 255, c[4] or 1.0
end

function G.rect(x: number, y: number, w: number, h: number, col: Color, rounding: number?)
	if w <= 0 or h <= 0 then return end
	local r, g, b, a = rgba(col)
	vise.ui.draw_rect(x, y, w, h, r, g, b, a, rounding or 0)
end

function G.gradient(x: number, y: number, w: number, h: number, c0: Color, c1: Color, vertical: boolean?)
	if w <= 0 or h <= 0 then return end
	local r0, g0, b0, a0 = rgba(c0)
	local r1, g1, b1, a1 = rgba(c1)
	if vise and vise.ui and vise.ui.draw_rect_gradient then
		local ok = pcall(vise.ui.draw_rect_gradient, x, y, w, h, r0, g0, b0, a0, r1, g1, b1, a1, if vertical then 1 else 0)
		if ok then return end
	end
	vise.ui.draw_rect(x, y, w, h, (r0 + r1) * 0.5, (g0 + g1) * 0.5, (b0 + b1) * 0.5, (a0 + a1) * 0.5, 0)
end

function G.img(path: string, x: number, y: number, w: number, h: number, alpha: number?): boolean
	if not (vise and vise.ui and vise.ui.draw_image) then return false end
	local ok, drawn = pcall(vise.ui.draw_image, path, x, y, w, h, 1.0, 1.0, 1.0, alpha or 1.0)
	return ok and drawn == true
end

function G.outline(x: number, y: number, w: number, h: number, col: Color, thick: number?)
	local t = thick or 1
	local r, g, b, a = rgba(col)
	vise.ui.draw_rect(x, y, w, t, r, g, b, a, 0)
	vise.ui.draw_rect(x, y + h - t, w, t, r, g, b, a, 0)
	vise.ui.draw_rect(x, y, t, h, r, g, b, a, 0)
	vise.ui.draw_rect(x + w - t, y, t, h, r, g, b, a, 0)
end

function G.card_with_hole(x: number, y: number, w: number, h: number, hx: number, hy: number, hw: number, hh: number, col: Color)
	G.rect(x, y, w, hy - y, col, 0)
	G.rect(x, hy + hh, w, (y + h) - (hy + hh), col, 0)
	G.rect(x, hy, hx - x, hh, col, 0)
	G.rect(hx + hw, hy, (x + w) - (hx + hw), hh, col, 0)
end

local function resolve_font(font: any): (number, number)
	local u = G.u()
	if type(font) == "table" and type(font.px) == "number" then
		return font.px * u, if type(font.w) == "number" then font.w else 0
	end
	return 20 * u, 0
end

function G.measure(txt: string, font: any): (number, number)
	local sz, wt = resolve_font(font)
	if vise and vise.ui and vise.ui.measure_text_px then
		local ok, w, h = pcall(vise.ui.measure_text_px, txt, sz, wt)
		if ok and type(w) == "number" and type(h) == "number" and w > 0 then
			return w, h
		end
	end
	if vise and vise.ui and vise.ui.measure_text then
		local ok, w, h = pcall(vise.ui.measure_text, txt)
		if ok and type(w) == "number" and type(h) == "number" and w > 0 then
			return w, h
		end
	end
	return #txt * sz * 0.52, sz
end

local function clip_text(txt: string, font: any, max_w: number?): string
	if max_w == nil or max_w <= 0 then return txt end
	if G.measure(txt, font) <= max_w then return txt end
	local ell = "..."
	local lo, hi = 1, #txt
	while lo < hi do
		local mid = math.floor((lo + hi + 1) / 2)
		if G.measure(string.sub(txt, 1, mid) .. ell, font) <= max_w then lo = mid else hi = mid - 1 end
	end
	return string.sub(txt, 1, math.max(1, lo)) .. ell
end

local function draw_px(x: number, y: number, s: string, sz: number, r: number, g: number, b: number, a: number, wt: number, align_i: number)
	if vise and vise.ui and vise.ui.draw_text_px then
		vise.ui.draw_text_px(x, y, s, sz, r, g, b, a, wt, align_i)
	else
		vise.ui.draw_text(x, y, s, r, g, b, a)
	end
end

function G.text(txt: string, x: number, y: number, font: any, col: Color, align: string?, max_w: number?)
	local s = clip_text(txt, font, max_w)
	local sz, wt = resolve_font(font)
	local align_i = if align == "right" then 2 elseif align == "center" then 1 else 0
	local r, g, b, a = rgba(col)
	draw_px(x, y, s, sz, r, g, b, a, wt, align_i)
end

function G.text_outlined(txt: string, x: number, y: number, font: any, col: Color, align: string?)
	local o = 1.5
	local sz, wt = resolve_font(font)
	local align_i = if align == "right" then 2 elseif align == "center" then 1 else 0
	local or_, og_, ob_, oa_ = rgba(G.GTA.outline)
	draw_px(x - o, y - o, txt, sz, or_, og_, ob_, oa_, wt, align_i)
	draw_px(x + o, y - o, txt, sz, or_, og_, ob_, oa_, wt, align_i)
	draw_px(x - o, y + o, txt, sz, or_, og_, ob_, oa_, wt, align_i)
	draw_px(x + o, y + o, txt, sz, or_, og_, ob_, oa_, wt, align_i)
	local r, g, b, a = rgba(col)
	draw_px(x, y, txt, sz, r, g, b, a, wt, align_i)
end

function G.wrap(txt: string, x: number, y: number, max_w: number, font: any, col: Color, line_h: number?, max_lines: number?): number
	local sz, wt = resolve_font(font)
	local lh = line_h or math.floor(sz * 1.38 + 0.5)
	local lim = max_lines or 8
	local lines: { string } = {}
	for para in string.gmatch(txt .. "\n", "(.-)\n") do
		if para == "" then
			if #lines < lim then table.insert(lines, "") end
		else
			local cur = ""
			for word in string.gmatch(para, "%S+") do
				local cand = if cur == "" then word else (cur .. " " .. word)
				if G.measure(cand, font) <= max_w then
					cur = cand
				else
					if cur ~= "" then
						table.insert(lines, cur)
						if #lines >= lim then cur = ""; break end
					end
					cur = word
				end
			end
			if cur ~= "" and #lines < lim then table.insert(lines, cur) end
		end
		if #lines >= lim then break end
	end
	local r, g, b, a = rgba(col)
	for i, ln in ipairs(lines) do
		if ln ~= "" then draw_px(x, y + (i - 1) * lh, ln, sz, r, g, b, a, wt, 0) end
	end
	return #lines * lh
end

-- ---------------------------------------------------------------------------
-- AUTHENTIC NATIVE GTA VI ROCKSTAR UI COMPONENTS (1:1 Settings / Pause / Shop)
-- ---------------------------------------------------------------------------

-- 1. Full-bleed translucent GTA VI Settings magenta-plum gradient + palm-tree silhouette wallpaper
function G.gta_purple_backdrop(sw: number, sh: number, alpha: number?)
	local a = alpha or 1.0
	-- Horizontal Vice magenta-plum sweep
	G.gradient(0, 0, sw, sh, G.with_alpha(G.GTA.plum_tl, a), G.with_alpha(G.GTA.plum_tr, a), false)
	-- Vertical dusk depth wash
	G.gradient(0, 0, sw, sh, { 38, 16, 48, 0.14 * a }, { 26, 12, 38, 0.42 * a }, true)
	-- Authentic bottom-right Vice City palm-tree silhouette wallpaper!
	local pw = math.floor(sh * 0.98)
	local ph = math.floor(pw * 0.5)
	G.img("leonida_icons/vice_palms.png", sw - pw + math.floor(sh * 0.04), sh - ph + math.floor(sh * 0.01), pw, ph, 0.85 * a)
end

-- 2. Native GTA VI Pay 'n' Spray / Pause dark-slate left curtain (NO box borders!)
function G.gta_shop_curtain(sw: number, sh: number, solid_w: number, fade_w: number, alpha: number?)
	local a = alpha or 0.90
	G.rect(0, 0, solid_w, sh, { 28, 28, 40, a }, 0)
	G.gradient(solid_w, 0, fade_w, sh, { 28, 28, 40, a }, { 28, 28, 40, 0.0 }, false)
end

-- Helper: Slanted GTA VI parallelogram tab box (matches Look.page tab_skew = 4px)
local function draw_slanted_box(x: number, y: number, w: number, h: number, col: Color, outline_col: Color?)
	local skew = 4
	local bands = 6
	local bh = h / bands
	for i = 0, bands - 1 do
		local sx = x - skew * (i / bands)
		G.rect(sx, y + i * bh, w, bh + 0.6, col, 0)
	end
	if outline_col ~= nil then
		G.rect(x, y, w, 1, outline_col, 0)
		G.rect(x - skew, y + h - 1, w, 1, outline_col, 0)
		local r, g, b, a = rgba(outline_col)
		vise.ui.draw_line(x, y, x - skew, y + h, r, g, b, a, 1.0)
		vise.ui.draw_line(x + w, y, x + w - skew, y + h, r, g, b, a, 1.0)
	end
end

-- 3. Native GTA VI Slanted Horizontal Tab Bar (`[L1/Q]  TAB1  [ACTIVE WHITE]  TAB3  [R1/E]`)
-- Returns clicked tab index (1-based) if user clicked a tab, else nil.
function G.gta_tabs(names: { string }, active_idx: number, x: number, y: number, h: number?): number?
	local u = G.u()
	local th = h or math.floor(35 * u + 0.5)
	local clicked: number? = nil
	local has_multi = #names > 1

	local cx = x
	if has_multi then
		-- Left shoulder / Q pill badge
		local lb_txt = G.glyph("tab_left")
		local lw_t, lh_t = G.measure(lb_txt, G.F.cond_sm)
		local pw = math.max(math.floor(30 * u), math.floor(lw_t + 14 * u))
		local ph = math.floor(23 * u)
		G.rect(cx, y + math.floor((th - ph) * 0.5), pw, ph, G.GTA.text, 4)
		G.text(lb_txt, cx + pw * 0.5, y + math.floor((th - lh_t) * 0.5), G.F.cond_sm, G.GTA.ink, "center")
		cx += pw + math.floor(14 * u)
	end

	for i, raw_name in ipairs(names) do
		local label = string.upper(raw_name)
		local tw = math.floor(G.measure(label, G.F.cond_md) + 34 * u)
		local on = (i == active_idx)
		local hov, clk = G.hit(cx - 4, y, tw + 4, th)
		if clk then clicked = i end

		if on then
			draw_slanted_box(cx, y + 1, tw, th - 2, G.GTA.text, nil)
		else
			draw_slanted_box(cx, y, tw, th, if hov then G.GTA.tab_hover else G.GTA.tab_fill, G.GTA.tab_edge)
		end
		local _, lh = G.measure(label, G.F.cond_md)
		G.text(label, cx + tw * 0.5 - 2, y + math.floor((th - lh) * 0.5), G.F.cond_md, if on then G.GTA.ink else G.GTA.text, "center")
		cx += tw + math.floor(6 * u)
	end

	if has_multi then
		cx += math.floor(10 * u)
		local rb_txt = G.glyph("tab_right")
		local rw_t, rh_t = G.measure(rb_txt, G.F.cond_sm)
		local pw = math.max(math.floor(30 * u), math.floor(rw_t + 14 * u))
		local ph = math.floor(23 * u)
		G.rect(cx, y + math.floor((th - ph) * 0.5), pw, ph, G.GTA.text, 4)
		G.text(rb_txt, cx + pw * 0.5, y + math.floor((th - rh_t) * 0.5), G.F.cond_sm, G.GTA.ink, "center")
	end
	return clicked
end

-- 4. Native GTA VI Condensed Section Heading (`AIM & LOOK SENSITIVITY`)
function G.gta_section_header(title: string, x: number, y: number)
	G.text(string.upper(title), x, y, G.F.cond_lg, G.GTA.text, "left")
end

-- 5. Native GTA VI Sweeping White-to-Transparent Row Highlight + Hairline Divider
function G.gta_row_bg(x: number, y: number, w: number, h: number, selected: boolean, hovered: boolean?, standout_col: Color?)
	if selected then
		local solid = math.floor(w * 0.42)
		G.rect(x, y, solid + 1, h, G.GTA.text, 0)
		G.gradient(x + solid, y, w - solid, h, G.GTA.text, G.GTA.sweep_end, false)
	else
		if hovered then
			G.rect(x, y, w, h, G.GTA.row_hover, 0)
		end
		-- Authentic GTA VI 2-pixel subtle bottom hairline divider
		G.rect(x, y + h - 2, w, 1, G.GTA.list_line, 0)
		G.rect(x, y + h - 1, w, 1, G.GTA.list_line2, 0)
	end
	if standout_col ~= nil then
		G.rect(x, y, 4, h - 1, standout_col, 0)
	end
end

-- 6. Native GTA VI Pink Pill Toggle Switch (`On [pink pill w/ white circle]`)
function G.gta_switch(right_x: number, mid_y: number, on: boolean, selected: boolean)
	local u = G.u()
	local sw_w, sw_h = math.floor(62 * u), math.floor(28 * u)
	local sx = right_x - sw_w
	local sy = mid_y - sw_h * 0.5
	local r = math.floor(sw_h * 0.5)

	G.rect(sx, sy, sw_w, sw_h, G.GTA.part_edge, r)
	if on then
		G.rect(sx + 2, sy + 2, sw_w - 4, sw_h - 4, G.GTA.pink, r - 2)
	else
		G.rect(sx + 2, sy + 2, sw_w - 4, sw_h - 4, G.GTA.switch_off, r - 2)
		G.rect(sx + 4, sy + 4, sw_w - 8, sw_h - 8, G.GTA.part_edge, r - 4)
	end
	local knob = math.floor(19 * u)
	local kx = if on then (right_x - 16 * u) else (sx + 17 * u)
	G.rect(kx - (knob + 2) * 0.5, mid_y - (knob + 2) * 0.5, knob + 2, knob + 2, G.GTA.part_edge, (knob + 2) * 0.5)
	G.rect(kx - knob * 0.5, mid_y - knob * 0.5, knob, knob, G.GTA.text, knob * 0.5)

	local col = if selected then G.GTA.ink else G.GTA.text
	local word = if on then "On" else "Off"
	local _, th = G.measure(word, G.F.body)
	G.text(word, sx - math.floor(24 * u), mid_y - th * 0.5, G.F.body, col, "right")
end

-- 7. Native GTA VI Pink Horizontal Slider with Vertical Thumb Notch + Numeric Value
-- Returns new fractional value (0..1) if mouse clicked/dragged on the slider track, else nil.
function G.gta_slider(right_x: number, mid_y: number, frac: number, val_str: string, selected: boolean): number?
	local u = G.u()
	local sl_w, sl_h = math.floor(186 * u), math.max(10, math.floor(13 * u))
	local sx = right_x - math.floor(86 * u) - sl_w
	local sy = mid_y - sl_h * 0.5
	local f = math.clamp(frac, 0, 1)

	-- Dark border + recessed translucent track
	G.rect(sx, sy, sl_w, sl_h, G.GTA.part_edge, 0)
	G.rect(sx + 1.5, sy + 1.5, sl_w - 3, sl_h - 3, G.GTA.track_bg, 0)
	-- GTA VI signature pink progress fill
	local fill = math.floor((sl_w - 3) * f)
	if fill > 0 then
		G.rect(sx + 1.5, sy + 1.5, fill, sl_h - 3, G.GTA.pink, 0)
	end
	-- Crisp vertical notch thumb taller than track (exact match to Horizontal Look Sensitivity!)
	local nub_w, nub_h = math.max(5, math.floor(6 * u)), math.floor(20 * u)
	local nx = math.clamp(sx + 1.5 + fill - nub_w * 0.5, sx, sx + sl_w - nub_w)
	G.rect(nx, mid_y - nub_h * 0.5 - 1, nub_w, nub_h + 2, G.GTA.part_edge, 0)
	G.rect(nx + 1.5, mid_y - nub_h * 0.5, nub_w - 3, nub_h, G.GTA.pink, 0)

	-- Right-aligned numeric value
	local col = if selected then G.GTA.ink else G.GTA.text
	local _, th = G.measure(val_str, G.F.body)
	G.text(val_str, right_x - math.floor(18 * u), mid_y - th * 0.5, G.F.body, col, "right")

	-- Interactive mouse click/drag on track
	if G.mouse.active and G.input_mode == "kbm" and G.mouse.lmb then
		if G.in_rect(G.mouse.x, G.mouse.y, sx - 8 * u, mid_y - 20 * u, sl_w + 16 * u, 40 * u) then
			return math.clamp((G.mouse.x - sx) / sl_w, 0, 1)
		end
	end
	return nil
end

-- 8. Native GTA VI Choice Row (`Standard   1 / 4   <  >`)
-- Returns -1 or +1 if user clicked `<` or `>`, else nil.
function G.gta_choice(right_x: number, mid_y: number, val_str: string, idx: number, total: number, selected: boolean): number?
	local u = G.u()
	local col = if selected then G.GTA.ink else G.GTA.text
	local sub = if selected then { 68, 68, 82, 0.85 } else G.GTA.counter_off
	local _, th = G.measure("A", G.F.body)
	local ty = mid_y - th * 0.5

	G.text(">", right_x - math.floor(6 * u), ty, G.F.heavy, col, "right")
	G.text("<", right_x - math.floor(36 * u), ty, G.F.heavy, col, "right")
	local cnt = string.format("%d  /  %d", idx, math.max(1, total))
	G.text(cnt, right_x - math.floor(66 * u), ty, G.F.body, sub, "right")
	local cw = G.measure(cnt, G.F.body)
	G.text(val_str, right_x - math.floor(66 * u) - cw - math.floor(20 * u), ty, G.F.body, col, "right")

	local _, clk_l = G.hit(right_x - math.floor(54 * u), mid_y - math.floor(22 * u), math.floor(26 * u), math.floor(44 * u))
	local _, clk_r = G.hit(right_x - math.floor(24 * u), mid_y - math.floor(22 * u), math.floor(28 * u), math.floor(44 * u))
	if clk_l then return -1 end
	if clk_r then return 1 end
	return nil
end

-- 9. Native GTA VI Thin Scrollbar & Bottom-Left `1 / 19` Counter
function G.gta_scrollbar(x: number, top_y: number, h: number, first_idx: number, shown: number, total: number)
	if total <= shown or total <= 0 then return end
	local u = G.u()
	local sbw = math.max(5, math.floor(6 * u))
	local th = math.max(math.floor(38 * u), math.floor(h * shown / total))
	local ty = top_y + math.floor((h - th) * (first_idx - 1) / math.max(1, total - shown))
	G.rect(x, top_y, sbw, h, { 255, 255, 255, 0.08 }, sbw * 0.5)
	G.rect(x, ty, sbw, th, G.GTA.thumb, sbw * 0.5)
end

function G.gta_counter(x: number, y: number, idx: number, total: number)
	local u = G.u()
	local a = tostring(idx)
	G.text(a, x, y, G.F.body, G.GTA.text, "left")
	local w = G.measure(a, G.F.body)
	G.text("  /  " .. tostring(total), x + w + math.floor(6 * u), y, G.F.body, G.GTA.counter_off, "left")
end

-- 10. Native GTA VI Open Editorial Right-Side Detail Column (NO boxy outer card!)
-- Optional `info_box = { image?, heading?, text?, footer? }` renders GTA VI's Settings > Account box cleanly underneath.
function G.gta_detail(x: number, y: number, w: number, title: string, body: string, opts: { [string]: any }?)
	local u = G.u()
	G.text(string.upper(title), x, y, G.F.cond_lg, G.GTA.text, "left", w)
	-- Signature GTA VI Pink horizontal rule fading smoothly to transparent on the right!
	local rule_y = y + math.floor(39 * u)
	local solid_w = math.min(math.floor(240 * u), math.floor(w * 0.40))
	G.rect(x, rule_y, solid_w, 2, G.GTA.pink, 0)
	G.gradient(x + solid_w, rule_y, w - solid_w, 2, G.GTA.pink, G.GTA.pink_zero, false)

	local body_lh = math.floor(29 * u)
	local used = G.wrap(body, x, rule_y + math.floor(22 * u), w, G.F.body, G.GTA.text, body_lh, 7)
	local cur_y = rule_y + math.floor(22 * u) + used + math.floor(18 * u)

	if opts ~= nil then
		if type(opts.extra_label) == "string" and type(opts.extra_text) == "string" then
			G.text(string.upper(opts.extra_label), x, cur_y, G.F.cond_sm, G.GTA.pink, "left", w)
			local eu = G.wrap(opts.extra_text, x, cur_y + math.floor(24 * u), w, G.F.small, G.COL.sub, math.floor(24 * u), 3)
			cur_y += math.floor(24 * u) + eu + math.floor(20 * u)
		end

		if type(opts.box) == "table" then
			local bx = opts.box
			local pad = math.floor(14 * u)
			local has_img = type(bx.image) == "string" and bx.image ~= ""
			if has_img then
				local iw = w - pad * 2
				local ih = math.min(math.floor(iw * 0.46), math.floor(225 * u))
				local bh = ih + math.floor(82 * u)
				G.rect(x, cur_y, w, bh, G.GTA.box, 2)
				G.rect(x, cur_y, w, 1, G.GTA.list_line, 0)
				G.img(bx.image, x + pad, cur_y + pad, iw, ih, 1.0)
				local ty = cur_y + pad + ih + math.floor(12 * u)
				if bx.heading then G.text(string.upper(bx.heading), x + pad, ty, G.F.cond_sm, G.GTA.pink, "left", iw); ty += math.floor(24 * u) end
				if bx.text then G.text(bx.text, x + pad, ty, G.F.small, G.GTA.text, "left", iw) end
			else
				local bh = math.floor(122 * u)
				G.rect(x, cur_y, w, bh, G.GTA.box, 2)
				G.rect(x, cur_y, w, 1, G.GTA.list_line, 0)
				local ty = cur_y + math.floor(18 * u)
				if bx.heading then G.text(string.upper(bx.heading), x + pad, ty, G.F.cond_sm, G.GTA.pink, "left", w - pad * 2); ty += math.floor(24 * u) end
				if bx.text then G.wrap(bx.text, x + pad, ty, w - pad * 2, G.F.small, G.GTA.text, math.floor(24 * u), 3) end
			end
		end
	end
end

-- 11. Global Unified Button Icon & Outlined Prompt Schema (List 4 Items 15 & 27)
-- Matches GTA VI 1.0.2.1 `Look.hints` @ REF_H = 1041 (`button = 30*k`, `2*k` dark ring,
-- `#F9F9F9` matte fill, uniform bold condensed uppercase labels with `1.5*k` dark drop-shadow).
function G.draw_unified_keycap(cx: number, mid_y: number, sym: string, is_circle: boolean, disabled: boolean?): number
	local _, sh = G.viewport()
	local k = sh / 1041.0
	local dis = disabled == true
	local ring = math.max(1.5, math.floor(2.0 * k + 0.5))
	local fill = if dis then G.GTA.hint_off else G.GTA.text
	if is_circle then
		local d = math.floor(30.0 * k + 0.5)
		local bx = cx - d * 0.5
		local by = mid_y - d * 0.5
		G.rect(bx, by, d, d, { 28, 28, 33, 0.96 }, d * 0.5)
		G.rect(bx + ring, by + ring, d - ring * 2, d - ring * 2, fill, (d - ring * 2) * 0.5)
		local _, shh = G.measure(sym, G.F.cond_sm)
		G.text(sym, cx, mid_y - shh * 0.5, G.F.cond_sm, G.GTA.ink, "center")
		return d
	end
	local kh = math.floor(28.0 * k + 0.5)
	local kw = math.max(math.floor(30.0 * k + 0.5), math.floor(G.measure(sym, G.F.cond_sm) + 15.0 * k))
	local bx = cx - kw * 0.5
	local by = mid_y - kh * 0.5
	local rad = math.floor(4.2 * k + 0.5)
	G.rect(bx, by, kw, kh, { 28, 28, 33, 0.96 }, rad + 1)
	G.rect(bx + ring, by + ring, kw - ring * 2, kh - ring * 2, fill, rad)
	local _, shh = G.measure(sym, G.F.cond_sm)
	G.text(sym, cx, mid_y - shh * 0.5, G.F.cond_sm, G.GTA.ink, "center")
	return kw
end

function G.gta_hints(sw: number, sh: number, hints: { { action: string, label: string, disabled: boolean? } })
	local k = sh / 1041.0
	local x = sw - math.floor(39.0 * k)
	local mid_y = math.floor(999.5 * k)
	local is_pad = (G.input_mode == "xbox" or G.input_mode == "ps")

	for i = #hints, 1, -1 do
		local h = hints[i]
		local dis = h.disabled == true
		local fg = if dis then G.GTA.hint_off else G.GTA.text
		local sym = G.glyph(h.action)
		local approx_w = if is_pad then math.floor(30.0 * k + 0.5)
			else math.max(math.floor(30.0 * k + 0.5), math.floor(G.measure(sym, G.F.cond_sm) + 15.0 * k))
		local drawn_w = G.draw_unified_keycap(x - approx_w * 0.5, mid_y, sym, is_pad, dis)
		x = x - drawn_w - math.floor(10.5 * k)

		local word = string.upper(h.label)
		local ww, wh = G.measure(word, G.F.heavy)
		G.text_outlined(word, x, mid_y - wh * 0.5, G.F.heavy, fg, "right")
		x = x - ww - math.floor(17.0 * k)
	end
end

-- 12. Native GTA VI Top-Right BuckMe / Cash Balance (matching Pay 'n' Spray / Real Garages)
-- Returns true if user clicked the balance toggle!
function G.gta_balance(sw: number, buckme_str: string, cash_str: string, pay_buckme: boolean): boolean
	local u = G.u()
	local rx = sw - math.floor(38 * u)
	local active_str = if pay_buckme then buckme_str else cash_str
	local acct_tag = if pay_buckme then "BUCKME" else "CASH"

	-- Active balance in GTA VI crisp heavy white with dark outline (legible over bright sky!)
	local top_y = math.floor(26 * u)
	local d = math.floor(29 * u)
	G.text_outlined(active_str, rx - d - math.floor(11 * u), top_y, G.F.money, G.GTA.text, "right")

	-- BuckMe / Cash badge disc on the right
	local by = top_y + math.floor(3 * u)
	G.rect(rx - d, by, d, d, G.GTA.outline, d * 0.5)
	G.rect(rx - d + 1.5, by + 1.5, d - 3, d - 3, if pay_buckme then G.GTA.lilac else G.GTA.mint, (d - 3) * 0.5)
	local sym = if pay_buckme then "B" else "$"
	local _, shh = G.measure(sym, G.F.cond_sm)
	G.text(sym, rx - d * 0.5, by + (d - shh) * 0.5, G.F.cond_sm, G.GTA.ink, "center")

	-- Crisp outlined secondary account line underneath (click to switch!)
	local sec = acct_tag .. "  [" .. G.glyph("extra") .. " SWITCH]  ·  " .. (if pay_buckme then ("CASH " .. cash_str) else ("BUCKME " .. buckme_str))
	G.text_outlined(sec, rx, top_y + math.floor(38 * u), G.F.cond_sm, { 236, 236, 244, 0.96 }, "right")
	local _, clk = G.hit(rx - math.floor(320 * u), top_y - 6, math.floor(320 * u), math.floor(68 * u))
	return clk
end

-- Legacy compatibility widgets (restyled cleanly to GTA VI palette)
function G.bar(label: string, val: number, right_txt: string?, x: number, y: number, w: number, fill_col: Color)
	local u = G.u()
	G.text(string.upper(label), x, y, G.F.cond_sm, G.COL.sub, "left")
	G.text(right_txt or tostring(math.floor(val)), x + w, y, G.F.cond_sm, G.GTA.text, "right")
	local by = y + math.floor(21 * u)
	local bh = math.max(6, math.floor(8 * u))
	G.rect(x, by, w, bh, G.GTA.part_edge, 0)
	G.rect(x + 1, by + 1, w - 2, bh - 2, G.GTA.track_bg, 0)
	local fw = math.floor((w - 2) * math.clamp(val, 0, 100) / 100)
	if fw > 1 then G.rect(x + 1, by + 1, fw, bh - 2, fill_col, 0) end
end

function G.pill(txt: string, x: number, y: number, w: number, h: number, bg: Color, fg: Color, font: any)
	local f = font or G.F.cond_md
	G.rect(x, y, w, h, bg, 2)
	local _, th = G.measure(txt, f)
	G.text(string.upper(txt), x + w * 0.5, y + (h - th) * 0.5, f, fg, "center", w - 12)
end

function G.switch_pill(on: boolean, x: number, y: number, w: number, h: number, _accent: Color, _on_light: boolean?)
	G.gta_switch(x + w, y + h * 0.5, on, false)
end

function G.stepper_bar(pct: number, x: number, y: number, w: number, h: number, accent: Color, _on_light: boolean?)
	G.rect(x, y, w, h, G.GTA.part_edge, 0)
	local fw = math.max(4, math.floor((w - 2) * math.clamp(pct, 0, 1)))
	G.rect(x + 1, y + 1, fw, h - 2, accent, 0)
end

function G.draw_cursor()
	if not G.mouse.active or G.input_mode ~= "kbm" then return end
	local mx, my = G.mouse.x, G.mouse.y
	G.rect(mx - 1, my - 1, 4, 18, { 0, 0, 0, 0.78 }, 1)
	G.rect(mx - 1, my - 1, 14, 4, { 0, 0, 0, 0.78 }, 1)
	G.rect(mx, my, 3, 15, G.GTA.text, 1)
	G.rect(mx, my, 12, 3, G.GTA.text, 1)
	G.rect(mx + 3, my + 3, 6, 6, G.GTA.pink, 2)
end

-- ---------------------------------------------------------------------------
-- Unified Isolated Keyboard + XInput/DualSense Controller Poller
-- ---------------------------------------------------------------------------
local KEY_MAP: { [string]: { string } } = {
	up = { "UP", "W" },
	down = { "DOWN", "S" },
	left = { "LEFT", "A" },
	right = { "RIGHT", "D" },
	tab_left = { "Q" },
	tab_right = { "E" },
	accept = { "RETURN", "SPACE" },
	alt = { "T" },
	extra = { "F" },
	back = { "ESCAPE", "CONTROL", "LCONTROL", "RCONTROL" },
}

local PAD_MAP: { [string]: { string } } = {
	up = { "DPAD_UP" },
	down = { "DPAD_DOWN" },
	left = { "DPAD_LEFT" },
	right = { "DPAD_RIGHT" },
	tab_left = { "LB" },
	tab_right = { "RB" },
	accept = { "A" },
	alt = { "X" },
	extra = { "Y" },
	back = { "B" },
}

local REPEAT_ACT = { up = true, down = true, left = true, right = true }
local ACT_LIST = { "up", "down", "left", "right", "tab_left", "tab_right", "accept", "alt", "extra", "back" }

export type InputState = {
	held: { [string]: number },
	next_rep: { [string]: number },
	pressed: { [string]: boolean },
	kb_grace: number,
	open_grace: number,
	need_rmb_up: boolean,
}

function G.new_input(): InputState
	return { held = {}, next_rep = {}, pressed = {}, kb_grace = 0, open_grace = 0, need_rmb_up = false }
end

local function any_kb_down(): boolean
	if not (vise and vise.input and vise.input.is_down) then return false end
	for _, a in ipairs(ACT_LIST) do
		for _, k in ipairs(KEY_MAP[a]) do
			local ok, v = pcall(vise.input.is_down, k)
			if ok and v == true then return true end
		end
	end
	return false
end

local function pad_stick_dir(act: string): boolean
	if not (vise and vise.input and vise.input.pad_axis) then return false end
	if act == "up" or act == "down" then
		local ok, ly = pcall(vise.input.pad_axis, "LY")
		if ok and type(ly) == "number" then
			if act == "up" and ly > 0.62 then return true end
			if act == "down" and ly < -0.62 then return true end
		end
	elseif act == "left" or act == "right" then
		local ok, lx = pcall(vise.input.pad_axis, "LX")
		if ok and type(lx) == "number" then
			if act == "right" and lx > 0.62 then return true end
			if act == "left" and lx < -0.62 then return true end
		end
	end
	return false
end

function G.settle_input(st: InputState)
	table.clear(st.pressed)
	-- Require fresh release of RMB/LMB & 0.28s grace so holding RMB to focus an NPC never insta-closes!
	st.open_grace = 0.28
	st.need_rmb_up = true
	G.mouse.prev_rmb = true
	G.mouse.prev_lmb = true
	G.mouse.clicked = false
	G.mouse.rclicked = false
	G.mouse.lmb_click = false
	G.mouse.rmb_click = false
	local kb_active = any_kb_down()
	if kb_active then
		st.kb_grace = 0.35
		G.input_mode = "kbm"
	end
	for _, a in ipairs(ACT_LIST) do
		local down = false
		if vise and vise.input and vise.input.is_down then
			for _, k in ipairs(KEY_MAP[a]) do
				local ok, v = pcall(vise.input.is_down, k)
				if ok and v == true then down = true; break end
			end
		end
		if not down and st.kb_grace <= 0 and vise and vise.input and vise.input.pad_is_down then
			for _, b in ipairs(PAD_MAP[a]) do
				local ok, v = pcall(vise.input.pad_is_down, b)
				if ok and v == true then down = true; break end
			end
		end
		if down then
			st.held[a] = 0
			st.next_rep[a] = math.huge
		else
			st.held[a] = nil
			st.next_rep[a] = nil
		end
	end
end

function G.poll_input(st: InputState, dt: number)
	table.clear(st.pressed)
	G.step_mouse()

	if st.open_grace > 0 then
		st.open_grace = math.max(0, st.open_grace - dt)
		G.mouse.clicked = false
		G.mouse.rclicked = false
		G.mouse.lmb_click = false
		G.mouse.rmb_click = false
	end
	if not G.mouse.rmb then
		st.need_rmb_up = false
	end

	if any_kb_down() then
		st.kb_grace = 0.35
		G.input_mode = "kbm"
	elseif st.kb_grace > 0 then
		st.kb_grace = math.max(0, st.kb_grace - dt)
	end

	if G.mouse.active and G.mouse.rclicked and st.open_grace <= 0 and not st.need_rmb_up then
		st.pressed.back = true
		G.input_mode = "kbm"
	end

	for _, a in ipairs(ACT_LIST) do
		local kb_down = false
		if vise and vise.input and vise.input.is_down then
			for _, k in ipairs(KEY_MAP[a]) do
				local ok, v = pcall(vise.input.is_down, k)
				if ok and v == true then kb_down = true; break end
			end
		end
		local pad_down = false
		if not kb_down and st.kb_grace <= 0 and vise and vise.input and vise.input.pad_is_down then
			for _, b in ipairs(PAD_MAP[a]) do
				local ok, v = pcall(vise.input.pad_is_down, b)
				if ok and v == true then pad_down = true; break end
			end
			if not pad_down and pad_stick_dir(a) then pad_down = true end
			if pad_down then G.input_mode = detect_pad_style() end
		end
		local down = kb_down or pad_down
		if down then
			local t = st.held[a]
			if t == nil then
				st.held[a] = 0
				if not (a == "back" and st.open_grace > 0) then
					st.pressed[a] = true
				end
				st.next_rep[a] = 0.34
			else
				t += dt
				st.held[a] = t
				if REPEAT_ACT[a] and t >= (st.next_rep[a] or math.huge) then
					st.pressed[a] = true
					st.next_rep[a] = t + 0.08
				end
			end
		else
			st.held[a] = nil
			st.next_rep[a] = nil
		end
	end
end

return G
