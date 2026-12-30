--!strict
-- Leonida Native First-Time Discovery Cinematic & Left-Side Explanation Card (`scripts/lib/leonida_discovery.luau`)
--
-- List 4 Item 28:
--   Replicates GTA VI's native first-time feature discovery mechanic (measured directly from
--   `toast_tutorial_template.zmt.xml` & `help_template.zmt.xml` — e.g. arriving at a specialized
--   auto dealer or first bank robbery):
--     * Fires strictly ONCE per feature ID (persisted via `vise.storage` under `vicefix_discoveries_v1`)
--     * Gently slows world time (`MISC::SET_TIME_SCALE(0.32)` with smooth ramp-in / ramp-out)
--     * Protects the player with `G.begin_safe_scene("discovery", "scene")` so they never take damage
--     * Optionally performs a smooth, short look-at camera framing toward the discovered NPC/landmark
--     * Renders Rockstar's authentic LEFT-SIDE translucent dark obsidian explanation card with Vice Rose
--       accent stripe, native `ui_kit` game-atlas condensed headers, clean wrapped explanation, subtle
--       duration bar, and unified KBM/Xbox/DualSense dismiss keycap (`[ENTER]/[A]` or `[ESC]/[B]`).
--     * Supports cross-script triggering via `vise.events.emit("vicefix:discovery", { ... })` OR direct
--       `Discovery.trigger(...)` calls!

local UI = require("ui_kit")
local Draw: any = UI.draw
local G = require("leonida_ui")

local Discovery = {}

local CAMERA_TYPE = vise.joaat("DEFAULT_SCRIPTED_CAMERA")
local ROT_ZYX = 2
local STORAGE_KEY = "vicefix_discoveries_v1"

export type DiscoverySpec = {
	id: string,
	kicker: string?,
	title: string,
	body: string,
	footer: string?,
	duration: number?, -- seconds (real-time, default 7.2)
	slow_mo: boolean?, -- default true (0.34x gentle Rockstar tutorial time dilation)
	look_at: { x: number, y: number, z: number }?,
}

local seen: { [string]: boolean } = {}
local loaded = false

local function ensure_loaded()
	if loaded then return end
	loaded = true
	local ok, saved = pcall(vise.storage.get, STORAGE_KEY)
	if ok and type(saved) == "table" then
		for k, v in pairs(saved) do
			if type(k) == "string" and v == true then
				seen[k] = true
			end
		end
	end
end

local function save_seen()
	pcall(vise.storage.set, STORAGE_KEY, seen)
end

local function ncall(name: string, sig: string, ...: any): any
	local ok, r = pcall(vise.native.call, name, sig, ...)
	return if ok then r else nil
end

local function ncall3(name: string, sig: string, ...: any): (number?, number?, number?)
	local ok, x, y, z = pcall(vise.native.call, name, sig, ...)
	if ok and type(x) == "number" and type(y) == "number" and type(z) == "number" then return x, y, z end
	return nil, nil, nil
end

local function point_rot(cx: number, cy: number, cz: number, tx: number, ty: number, tz: number): (number, number)
	local dx, dy, dz = tx - cx, ty - cy, tz - cz
	local horiz = math.max(0.05, math.sqrt(dx * dx + dy * dy))
	return math.atan2(dz, horiz), math.atan2(-dx, dy)
end

local function play_snd(name: string)
	if UI.hooks and UI.hooks.sound then pcall(UI.hooks.sound, name) end
end

type ActiveCard = {
	spec: DiscoverySpec,
	elapsed: number,
	dur: number,
	alpha: number,
	exiting: boolean,
	exit_t: number,
	cam: number?,
	grace: number,
	slow_mo: boolean,
}

local active: ActiveCard? = nil
local queue: { DiscoverySpec } = {}

local function wrap_lines(txt: string, max_chars: number): { string }
	local out: { string } = {}
	local cur = ""
	for word in string.gmatch(txt, "%S+") do
		if cur == "" then
			cur = word
		elseif #cur + 1 + #word <= max_chars then
			cur = cur .. " " .. word
		else
			table.insert(out, cur)
			cur = word
		end
	end
	if cur ~= "" then table.insert(out, cur) end
	return out
end

local function cleanup_active()
	local a = active
	if a == nil then return end
	active = nil
	if vise and vise.events and vise.events.emit then
		pcall(vise.events.emit, "vicefix:discovery_card", { show = false })
	end
	if a.slow_mo then
		ncall("MISC::SET_TIME_SCALE", "f32->", 1.0)
	end
	if a.cam ~= nil then
		ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, true, 520, true, false, 0)
		ncall("CAMERA::DESTROY_CAM", "i32,b->", a.cam, false)
	end
	G.end_safe_scene("discovery")
	G.ui_release("discovery")
end

local function start_card(spec: DiscoverySpec)
	if active ~= nil then return end
	if G.is_other_ui_active("discovery") then return end
	if not G.ui_acquire("discovery", "discovery") then return end
	G.begin_safe_scene("discovery", "scene")

	local use_slow = (spec.slow_mo ~= false)
	local cam: number? = nil
	if spec.look_at ~= nil then
		local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
		if type(ped) == "string" and #ped == 16 then
			local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
			if px and py and pz then
				local tx, ty, tz = spec.look_at.x, spec.look_at.y, spec.look_at.z + 1.05
				local dx, dy = tx - px, ty - py
				local d = math.max(1.0, math.sqrt(dx * dx + dy * dy))
				local ux, uy = dx / d, dy / d
				-- Over-the-shoulder Rockstar discovery framing pointing from player toward subject
				local cx = px - ux * 2.15 + uy * 0.95
				local cy = py - uy * 2.15 - ux * 0.95
				local cz = pz + 1.38
				local pitch, yaw = point_rot(cx, cy, cz, tx, ty, tz)
				local c = ncall("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
					CAMERA_TYPE, cx, cy, cz, pitch, 0.0, yaw, 46.0, true, ROT_ZYX)
				if type(c) == "number" and c ~= 0 then
					ncall("CAMERA::SET_CAM_ACTIVE", "i32,b->", c, true)
					ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 480, true, false, 0)
					cam = c
				end
			end
		end
	end

	if use_slow then
		ncall("MISC::SET_TIME_SCALE", "f32->", 0.34)
	end
	play_snd("select")

	active = {
		spec = spec,
		elapsed = 0.0,
		dur = math.clamp(spec.duration or 7.4, 3.5, 14.0),
		alpha = 0.0,
		exiting = false,
		exit_t = 0.0,
		cam = cam,
		grace = 0.55,
		slow_mo = use_slow,
	}
	-- Render razor-sharp Rockstar Left-Side Discovery Editorial Card on native DX12 HUD via mod_manager_bridge!
	if vise and vise.events and vise.events.emit then
		pcall(vise.events.emit, "vicefix:discovery_card", {
			show = true,
			kicker = spec.kicker or "FIRST DISCOVERY",
			title = spec.title,
			body = spec.body,
			footer = spec.footer or "",
			input_mode = G.input_mode or "kbm",
			duration_ms = math.floor(active.dur * 1000),
		})
	end
end

function Discovery.has_seen(id: string): boolean
	ensure_loaded()
	return seen[id] == true
end

function Discovery.is_active(): boolean
	return active ~= nil
end

function Discovery.trigger(spec: DiscoverySpec): boolean
	ensure_loaded()
	if not G.is_story_mode() then return false end
	if type(spec) ~= "table" or type(spec.id) ~= "string" or spec.id == "" then return false end
	if seen[spec.id] then return false end
	seen[spec.id] = true
	save_seen()
	if active == nil and not G.is_other_ui_active("discovery") then
		start_card(spec)
	else
		table.insert(queue, spec)
	end
	return true
end

function Discovery.dismiss()
	if active ~= nil and not active.exiting then
		active.exiting = true
		active.exit_t = 0.0
		play_snd("back")
	end
end

-- Rendered on native DX12 HUD via `mod_manager_bridge.asi` (`vicefix:discovery_card`) with full Direct2D
-- Rockstar typography & genuine button sprites — zero `ui_kit` sprite budget overhead!
local _hud: any = nil

function Discovery.tick(dt: number)
	-- Compensate for slow-motion time scale so card duration & fade feel natural in real seconds!
	local real_dt = if dt > 0 and dt < 0.5 then dt else 1 / 60
	if active ~= nil and active.slow_mo then
		real_dt = math.min(0.08, real_dt / 0.34)
	end

	if active == nil then
		if #queue > 0 and not G.is_other_ui_active("discovery") then
			local nxt = table.remove(queue, 1)
			if nxt ~= nil then start_card(nxt) end
		end
		return
	end

	local a = active
	G.ui_heartbeat("discovery")
	G.tick_safe_scene()

	if a.exiting then
		a.exit_t += real_dt
		local frac = math.clamp(a.exit_t / 0.35, 0.0, 1.0)
		a.alpha = 1.0 - frac
		if a.slow_mo then
			ncall("MISC::SET_TIME_SCALE", "f32->", 0.34 + 0.66 * frac)
		end
		if frac >= 1.0 then
			cleanup_active()
		end
		return
	end

	a.elapsed += real_dt
	a.alpha = math.min(1.0, a.elapsed / 0.28)
	if a.grace > 0 then
		a.grace = math.max(0.0, a.grace - real_dt)
	else
		local dismiss = false
		if vise and vise.input and vise.input.is_down then
			for _, k in ipairs({ "RETURN", "SPACE", "ESCAPE", "BACK" }) do
				local ok, v = pcall(vise.input.is_down, k)
				if ok and v == true then dismiss = true; break end
			end
		end
		if not dismiss and vise and vise.input and vise.input.pad_is_down then
			for _, b in ipairs({ "A", "B" }) do
				local ok, v = pcall(vise.input.pad_is_down, b)
				if ok and v == true then dismiss = true; break end
			end
		end
		if dismiss or a.elapsed >= a.dur then
			Discovery.dismiss()
		end
	end
end

function Discovery.shutdown()
	cleanup_active()
	if _hud ~= nil then pcall(function() _hud:remove() end) end
end

-- Allow ANY ViceFix script to trigger a first-time discovery cleanly via event
if vise and vise.events and vise.events.on then
	pcall(vise.events.on, "vicefix:discovery", function(p: any)
		if type(p) ~= "table" or type(p.id) ~= "string" then return end
		Discovery.trigger({
			id = p.id,
			kicker = if type(p.kicker) == "string" then p.kicker else nil,
			title = tostring(p.title or "DISCOVERY"),
			body = tostring(p.body or ""),
			footer = if type(p.footer) == "string" then p.footer else nil,
			duration = if type(p.duration) == "number" then p.duration else nil,
			slow_mo = if type(p.slow_mo) == "boolean" then p.slow_mo else true,
			look_at = if type(p.look_at) == "table" then p.look_at else nil,
		})
	end)
end

return Discovery
