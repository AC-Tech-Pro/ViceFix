--!strict
-- Leonida Sleep In Any Bed v5.0 (`scripts/leonida_sleep.luau`)
--
-- 100% Native GTA VI Engine UI — ZERO ImGui!
--   * Detects all 74 verified GTA VI 1.0.2.1 bed, bunk, folding bed, hospital bed & mattress props
--     anywhere across Leonida (apartments, motels, hotels, random houses, cabins, trailers, hospitals)
--   * Native GTA VI world interaction prompt (`GameUI.prompt`) when beside any physical bed
--   * Opens GTA VI's REAL built-in vertical List Menu (`list_menu_helpers` -> `HUD::_OPEN_LIST_MENU_AT_COORDS`)
--     — the exact same native list menu GTA VI uses for fridges, beds & cupboards!
--   * Brief authentic GTA VI sleep-lie transition (`lying_ground_sleep_pillow` 0xCFA764BC) into native
--     `ui_kit_draw` game-sprite fade, clock advance, full health/stamina recovery, and hotel suite support!

local UI = require("ui_kit")
local Draw: any = UI.draw
local Look: any = UI.look

local ok_gui, GameUI = pcall(function()
	return require("game_ui")
end)

local NO_ENTITY = string.rep("\0", 16)
local SCEN_SLEEP_LIE = 0xCFA764BC -- verified 1.0.2.1 lying_ground_sleep_pillow

-- All 74 verified GTA VI 1.0.2.1 human bed / mattress / bunk / folding / hospital bed MM3-64 hashes
local BED_HASH_LIST: { string } = {
	"0x00861C56967A4EAA", "0x045B437F827C04EF", "0x0626D98E69CA48AE", -- vise-validate: model-hash
	"0x07B641D087986BDB", "0x085CA78FF1D1129B", "0x0907E5BBADB45188", -- vise-validate: model-hash
	"0x0EC499C090B22065", "0x0F29DF6637801918", "0x115DFD3A6A9C3A57", -- vise-validate: model-hash
	"0x145064EA11D45204", "0x18BA0459045FD575", "0x1AD15C85289D8E2B", -- vise-validate: model-hash
	"0x1DCAC9481EC9C91B", "0x213F34DC475A3B0A", "0x24079E0B90CDE7B8", -- vise-validate: model-hash
	"0x2B22755989A57467", "0x2D5CE44439F3EA15", "0x2F47F3F246F9C0AD", -- vise-validate: model-hash
	"0x3283A9EB789AF5F9", "0x3981C7FC8CD0975B", "0x47BA6C61FE955C57", -- vise-validate: model-hash
	"0x51D22921B766A1C5", "0x5440CB495C0606B4", "0x5A361B9F16BACB30", -- vise-validate: model-hash
	"0x5AA3F053AFAA7C12", "0x5DDABF666E415D68", "0x6009582D101FA7F2", -- vise-validate: model-hash
	"0x673E8F1DA5B4A135", "0x67C74BFD49F91FF8", "0x6E5CB64F450E2989", -- vise-validate: model-hash
	"0x6E63A845CF409EA7", "0x718D1309C314F565", "0x7466528906FCF17C", -- vise-validate: model-hash
	"0x7B5571BCA6852940", "0x7BF6DAB9B603A6C1", "0x7CDB9C7C53DCD64D", -- vise-validate: model-hash
	"0x7FE71050D9CA822C", "0x82D3BE6C497082DF", "0x8A5F57D568255655", -- vise-validate: model-hash
	"0x8B93D67D13E69CD8", "0x8EEF8BC8B53B44E1", "0x9376FFBA93029FA8", -- vise-validate: model-hash
	"0x95758A55E86A7159", "0x9A535F7143CF04FA", "0x9B860B24A71C8C4E", -- vise-validate: model-hash
	"0x9ECEB64BD2190A3B", "0xA10DB1CC2947281A", "0xA115D101AEFAF5EA", -- vise-validate: model-hash
	"0xA893DB96BDEB0869", "0xAFE2FDBE7932AEE1", "0xB56565B02812709B", -- vise-validate: model-hash
	"0xB5D87E29A2EF33E1", "0xB720E2F3AD405BA1", "0xBB45EC71A35908E7", -- vise-validate: model-hash
	"0xBEF2890FA8973EC2", "0xC0F4D099CFEB10DB", "0xC20710CE4976BC7E", -- vise-validate: model-hash
	"0xC357C4A26EF6460A", "0xC69F05C964A3F581", "0xC7158FD9D8BC1C38", -- vise-validate: model-hash
	"0xCA5009836B65671A", "0xCBDE31F1588F3ECD", "0xCE645C43D3A51934", -- vise-validate: model-hash
	"0xD1A2A0330479FE04", "0xD5B4D6E095C678F6", "0xD7E65D98BD764316", -- vise-validate: model-hash
	"0xD8B89E580A59022B", "0xDA9CA53BACBEBFD6", "0xDFEFC62AE466871D", -- vise-validate: model-hash
	"0xE0719B7455ABF5FB", "0xE6879759A4A02B34", "0xEF1867F40FD69AD4", -- vise-validate: model-hash
	"0xF34F1E4F543B8FFA", "0xFA542A80AC73D13E", -- vise-validate: model-hash
}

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

local function hint(title: string, body: string, sec: number?)
	if ok_gui and type(GameUI) == "table" and type(GameUI.hint) == "function" then
		pcall(GameUI.hint, title, body, sec or 5)
	end
end

-- Config synced with Pause > Mods & F11
local cfg = { enabled = true, restore_health = true }
do
	local e = vise.storage.get("enabled")
	if type(e) == "boolean" then cfg.enabled = e end
	local h = vise.storage.get("restore_health")
	if type(h) == "boolean" then cfg.restore_health = h end
	vise.storage.set("enabled", cfg.enabled)
	vise.storage.set("restore_health", cfg.restore_health)
end

vise.events.on("leonida_sleep:config_set", function(p: any)
	if type(p) ~= "table" then return end
	if p.key == "sleep_enabled" and type(p.value) == "boolean" then
		cfg.enabled = p.value
		vise.storage.set("enabled", cfg.enabled)
		if not cfg.enabled and is_list_open() then close_list() end
	elseif p.key == "sleep_heal" and type(p.value) == "boolean" then
		cfg.restore_health = p.value
		vise.storage.set("restore_health", cfg.restore_health)
	end
end)

type SleepOpt = { label: string, delta_h: number?, target_h: number? }
-- Fixed literal row strings (per list_menu_helpers text-pool hygiene: zero dynamic counters!)
local SLEEP_OPTS: { SleepOpt } = {
	{ label = "Power Nap (4 Hours)", delta_h = 4 },
	{ label = "Full Night's Sleep (8 Hours)", delta_h = 8 },
	{ label = "Sleep Until Morning (07:00)", target_h = 7 },
	{ label = "Sleep Until Evening (19:00)", target_h = 19 },
}

local menu_title = "BED"
local menu_bed_pos: { x: number, y: number, z: number, h: number }? = nil
local cur_clock_h = 12
local cur_clock_m = 0

local sleep_seq: {
	phase: string, -- "lie" | "fade_out" | "rest" | "fade_in"
	timer: number,
	dur: number,
	fade: number,
	start_h: number,
	start_m: number,
	target_h: number,
	target_m: number,
	slept_h: number,
	bed_label: string,
}? = nil

local function play_snd(name: string)
	if UI.hooks.sound then pcall(UI.hooks.sound, name) end
end

local function compute_wake_time(opt: SleepOpt): (number, number, number)
	if opt.delta_h ~= nil then
		return (cur_clock_h + opt.delta_h) % 24, cur_clock_m, opt.delta_h
	end
	local th = opt.target_h or 7
	local diff = (th - cur_clock_h) % 24
	if diff <= 0 then diff = 24 end
	return th, 0, diff
end

local function begin_sleep(opt: SleepOpt)
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local px, py = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	local wh, wm, slept = compute_wake_time(opt)
	local label = menu_title
	local bed = menu_bed_pos

	if bed ~= nil and px and py then
		local hdg = math.atan2(-(bed.x - px), bed.y - py)
		ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, hdg)
	end
	ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->",
		ped, SCEN_SLEEP_LIE, 3500, true, 0, -1.0, false)

	local ch = ncall("CLOCK::GET_CLOCK_HOURS", "->i32")
	local cm = ncall("CLOCK::GET_CLOCK_MINUTES", "->i32")
	sleep_seq = {
		phase = "lie",
		timer = 0.0,
		dur = 0.85,
		fade = 0.0,
		start_h = if type(ch) == "number" then ch else cur_clock_h,
		start_m = if type(cm) == "number" then cm else cur_clock_m,
		target_h = wh,
		target_m = wm,
		slept_h = slept,
		bed_label = label,
	}
end

local function is_list_open(): boolean
	return ok_gui and type(GameUI) == "table" and type(GameUI.is_menu_open) == "function" and GameUI.is_menu_open() == true
end

local function close_list()
	if ok_gui and type(GameUI) == "table" and type(GameUI.close_menu) == "function" then
		pcall(GameUI.close_menu)
	end
end

local function open_sleep_menu(title: string, bx: number, by: number, bz: number, bh: number)
	if is_list_open() or sleep_seq ~= nil then return end
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	if ncall("CAMERA::IS_CINEMATIC_CAM_RENDERING", "->b") == true then
		ncall("CAMERA::_TRIGGER_CINEMATIC_CAM_EXIT", "->")
	end
	menu_title = title
	menu_bed_pos = { x = bx, y = by, z = bz, h = bh }
	local rows: { any } = {}
	for _, opt in ipairs(SLEEP_OPTS) do
		table.insert(rows, opt.label)
	end
	local okm = GameUI.menu(rows, {
		highlight = 2,
		stay_open = false,
		on_select = function(picked_row: number)
			local opt = SLEEP_OPTS[picked_row]
			if opt ~= nil then
				play_snd("select")
				begin_sleep(opt)
			end
		end,
		on_cancel = function()
			play_snd("back")
		end,
	})
	if okm then
		play_snd("select")
	end
end

vise.events.on("leonida:trigger_sleep", function(p: any)
	if type(p) ~= "table" then return end
	open_sleep_menu(
		tostring(p.title or "HOTEL SUITE BED"),
		tonumber(p.x) or 0, tonumber(p.y) or 0, tonumber(p.z) or 0, tonumber(p.h) or 0
	)
end)

-- 100% Native GTA VI Game-Sprite Fade during active sleep time-lapse (ZERO ImGui!)
local _fade_hud = UI.hud(function()
	local sq = sleep_seq
	if sq == nil then return end
	local a = math.clamp(sq.fade, 0, 1)
	if a <= 0.01 then return end
	local W = Draw.width()
	local H = Draw.height()
	local u = Look.u
	Draw.set_alpha(1.0)
	Draw.rect(0, 0, W, H, { 8, 8, 14, a })
	if a > 0.35 then
		local ta = math.clamp((a - 0.35) / 0.65, 0, 1)
		Draw.set_alpha(ta)
		Draw.text("RESTING  ·  " .. string.upper(sq.bed_label), W * 0.5, H * 0.5 - u(54), {
			size = Draw.cap_size(u(18), "condensed"), face = "condensed",
			color = { 253, 138, 180, 1.0 }, align = "center", capline = true,
		})
		Draw.text(string.format("%02d:%02d   ->   %02d:%02d", sq.start_h, sq.start_m, sq.target_h, sq.target_m),
			W * 0.5, H * 0.5 - u(12), {
				size = Draw.cap_size(u(34), "condensed"), face = "condensed",
				color = { 249, 249, 249, 1.0 }, align = "center", capline = true,
			})
		Draw.text(string.format("Advancing %d hours — recovering health & stamina", sq.slept_h),
			W * 0.5, H * 0.5 + u(38), {
				size = Draw.cap_size(u(16), "plain"), face = "plain",
				color = { 205, 205, 218, 0.92 }, align = "center", capline = true,
			})
	end
	Draw.set_alpha(1.0)
end)

-- World Bed Scanner (runs every 0.35s, zero FPS overhead!)
local scan_t = 0.0
local near_bed: { handle: string, x: number, y: number, z: number, h: number }? = nil
local bed_prompt: any = nil
local bed_prompt_key = ""
local last_near_emitted = false

local function set_near_emitted(v: boolean)
	if v ~= last_near_emitted then
		last_near_emitted = v
		pcall(vise.events.emit, "leonida:near_bed", v)
	end
end

local function clear_bed_prompt()
	if bed_prompt ~= nil then
		pcall(function() bed_prompt:remove() end)
		bed_prompt = nil
		bed_prompt_key = ""
	end
end

local function scan_nearest_bed(px: number, py: number, pz: number)
	local best_h: string? = nil
	local best_d2 = 3.5 * 3.5
	local bx, by, bz, bh = 0.0, 0.0, 0.0, 0.0
	for _, hash in ipairs(BED_HASH_LIST) do
		local obj = ncall("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", px, py, pz, 3.5, hash, 0, false)
		if not exists(obj) then
			obj = ncall("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", px, py, pz, 3.5, hash, 0, true)
		end
		if exists(obj) then
			local ox, oy, oz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", obj, true)
			if ox and oy and oz and math.abs(oz - pz) < 2.0 then
				local dx, dy = ox - px, oy - py
				local d2 = dx * dx + dy * dy
				if d2 < best_d2 then
					best_d2 = d2
					best_h = obj :: string
					bx, by, bz = ox, oy, oz
					bh = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", obj) or 0.0
				end
			end
		end
	end
	if best_h ~= nil then
		near_bed = { handle = best_h :: string, x = bx, y = by, z = bz, h = bh }
	else
		near_bed = nil
	end
end

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	if not vise.native.available() then return end

	if ok_gui and type(GameUI) == "table" and type(GameUI.update) == "function" then
		pcall(GameUI.update)
	end

	local ch = ncall("CLOCK::GET_CLOCK_HOURS", "->i32")
	local cm = ncall("CLOCK::GET_CLOCK_MINUTES", "->i32")
	if type(ch) == "number" then cur_clock_h = ch end
	if type(cm) == "number" then cur_clock_m = cm end

	-- Advance active sleep transition cleanly
	if sleep_seq ~= nil then
		clear_bed_prompt()
		local sq = sleep_seq
		sq.timer += step
		if sq.phase == "lie" then
			sq.fade = 0.0
			if sq.timer >= sq.dur then
				local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
				if exists(ped) then ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true) end
				sq.phase = "fade_out"
				sq.timer = 0.0
				sq.dur = 0.65
			end
		elseif sq.phase == "fade_out" then
			sq.fade = math.min(1.0, sq.timer / sq.dur)
			if sq.timer >= sq.dur then
				ncall("CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", sq.target_h, sq.target_m, 0, false)
				local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
				if exists(ped) then
					ncall("TASK::CLEAR_PED_TASKS", "h->", ped)
					if cfg.restore_health then
						local max_hp = ncall("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", ped)
						if type(max_hp) == "number" and max_hp > 100 then
							ncall("ENTITY::SET_ENTITY_HEALTH", "h,i32,i32->", ped, max_hp, 0)
						end
						ncall("PED::_RESET_PED_STAMINA", "h->", ped)
					end
				end
				sq.phase = "rest"
				sq.timer = 0.0
				sq.dur = 0.85
				sq.fade = 1.0
			end
		elseif sq.phase == "rest" then
			sq.fade = 1.0
			if sq.timer >= sq.dur then
				sq.phase = "fade_in"
				sq.timer = 0.0
				sq.dur = 0.70
			end
		elseif sq.phase == "fade_in" then
			sq.fade = math.max(0.0, 1.0 - sq.timer / sq.dur)
			if sq.timer >= sq.dur then
				local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
				if exists(ped) then
					ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, false)
					ncall("TASK::CLEAR_PED_TASKS", "h->", ped)
				end
				hint(
					"Well Rested",
					string.format("Slept %d hours at %s — Woke at %02d:%02d.", sq.slept_h, sq.bed_label, sq.target_h, sq.target_m),
					6
				)
				sleep_seq = nil
			end
		end
		UI.tick(step)
		return
	end

	if not cfg.enabled or is_list_open() then
		clear_bed_prompt()
		UI.tick(step)
		return
	end

	scan_t -= step
	if scan_t <= 0 then
		scan_t = 0.35
		local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
		if exists(ped) and ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) ~= true then
			local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
			if px and py and pz then
				scan_nearest_bed(px, py, pz)
			else
				near_bed = nil
			end
		else
			near_bed = nil
		end
	end

	if near_bed ~= nil then
		set_near_emitted(true)
		local b = near_bed
		local key = string.format("%.1f_%.1f", b.x, b.y)
		if bed_prompt_key ~= key or (bed_prompt ~= nil and not bed_prompt:exists()) then
			clear_bed_prompt()
			if ok_gui and type(GameUI) == "table" and type(GameUI.prompt) == "function" then
				local okp, ph = pcall(GameUI.prompt, {
					text = "Sleep in Bed",
					at = { x = b.x, y = b.y, z = b.z + 0.85 },
					on_press = function()
						open_sleep_menu("Bed", b.x, b.y, b.z, b.h)
					end,
				})
				if okp and ph ~= nil then
					bed_prompt = ph
					bed_prompt_key = key
				end
			end
		end
	else
		set_near_emitted(false)
		clear_bed_prompt()
	end

	UI.tick(step)
end)

vise.on_unload(function(reason: string)
	if reason == "shutdown" then return end
	pcall(clear_bed_prompt)
	if vise.native.available() then
		pcall(close_list)
	end
	if _fade_hud ~= nil then pcall(function() _fade_hud:remove() end) end
end)
