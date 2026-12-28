--!strict
-- Leonida Unified Mod Manager Hub v4.0 (`scripts/mod_manager_hub.luau`)
--
-- Exact 1:1 Native GTA VI Settings / Pause Schema (matches GTA VI's real Settings screen):
--   * Full-bleed translucent Vice magenta-plum gradient + real Vice City palm-tree silhouettes + native blur
--   * Top-left condensed uppercase `MODS` title + slanted parallelogram tab bar (`[L1/Q] ... [R1/E]`)
--   * Hairline-divided rows with sweeping white-to-transparent horizontal selection highlight
--   * Authentic GTA VI pink sliders (`#FD8AB4`) with vertical notch & mouse click/drag, pink pill switches,
--     and `< Standard  1 / 4 >` choices
--   * Open editorial right-side detail column (NO outer box!) with fading Vice pink rule & Settings-style
--     `info_box` displaying real in-game preview artwork (`card_*.png`) and controls guide
--   * Bottom-left `1 / N` counter + thin scrollbar + bottom-right outlined Rockstar button hints!
--   * Full Mouse + Keyboard + Xbox / DualSense Controller support; synced live with `Pause > Mods`
--     (`mod_manager_bridge.asi` v3.0.0) and `Pause > Settings > Display > Leonida Mods`.
--
-- Strict Immersion Design (R17):
--   Settings & mod administration ONLY — zero teleport cheats, zero buying from mod UI.

local UI = require("ui_kit")
local G = require("leonida_ui")
local Storage = require("leonida_storage")

local ok_gui, GameUI = pcall(function()
	return require("game_ui")
end)

-- ---------------------------------------------------------------------------
-- State & Live Sync with mod_manager_bridge.asi + Companion Scripts
-- ---------------------------------------------------------------------------
local is_open = false
local view_mode = "f11" -- "f11" | "pause"
local open_anim = 0.0
local tab_idx = 1
local sel_idx = 1
local scroll_idx = 1
local cat_filter = "All"

local f11_was_down = false
local toast_msg = ""
local toast_ttl = 0.0
local state_ready = false
local sync_wait = 0.0
local inp = G.new_input()
local hub_screen: any = nil

local state: any = {
	ok = false,
	desktop_ok = false,
	pause_native = false,
	vp_w = 1920,
	vp_h = 1080,
	mods = {},
	configs = {
		classic = {
			lock_profile_professional = true,
			free_combat = true,
			kill_essential = true,
			kill_allies = true,
			mission_exception = true,
			steal_any_car = false,
			free_karma = false,
		},
		dealers = {
			price_multiplier = "1.0",
			show_blips = true,
			camera_orbit = true,
			npc_voices = true,
			voice_mode = "native_first",
		},
		world = {
			sleep_enabled = true,
			sleep_heal = true,
			pet_hunger = true,
			pet_combat = true,
		},
		hud = {
			available = true,
			hud_placement = "screen edges",
			hud_scale = "default",
		},
		real_garages = {
			price_multiplier = "1",
			everything_free = false,
			armored_vehicles = false,
		},
		vicegarage = {
			cars = "nose out",
			cars_go_to = "lots first",
		},
		viceboats = {
			fuel = true,
			registering = "100",
		},
		system = {
			toggle_vk = "45",
			mnk_enabled = true,
			homestead_enabled = true,
			disable_idle_cam = true,
		},
	},
}

local freedom_live: any = {
	jason_val = nil,
	lucia_val = nil,
	mission_active = false,
}

local TABS = {
	{ id = "mods",     label = "INSTALLED MODS", section = "ACTIVE MODS",               card = "leonida_icons/card_dealers.png" },
	{ id = "gameplay", label = "GAMEPLAY",       section = "CRIMINAL PROFILE & COMBAT", card = "leonida_icons/card_dealers.png" },
	{ id = "world",    label = "WORLD & LIFE",   section = "DEALERSHIPS, HOTELS & PETS", card = "leonida_icons/card_hotels.png" },
}

local MOD_FILTERS = { "All", "Dealerships", "Immersion", "Gameplay", "Garages", "Core" }

local function set_toast(msg: string)
	toast_msg = msg
	toast_ttl = 4.2
end

local function play_snd(name: string)
	if UI.hooks.sound then pcall(UI.hooks.sound, name) end
end

local function send_cmd(tbl: { [string]: any })
	if vise and vise.events and vise.events.emit then
		pcall(vise.events.emit, "modmgr:cmd", tbl)
	end
end

-- Event Subscriptions
if vise and vise.events and vise.events.on then
	vise.events.on("modmgr:state", function(p: any)
		if type(p) ~= "table" then return end
		state = p
		state_ready = true
		if type(p.msg) == "string" and p.msg ~= "" and p.msg ~= "Synced" then
			set_toast(p.msg)
		end
	end)

	vise.events.on("freedom:status", function(p: any)
		if type(p) ~= "table" then return end
		freedom_live = p
		if type(state.configs) == "table" and type(state.configs.classic) == "table" then
			local c = state.configs.classic
			if type(p.lock_profile_professional) == "boolean" then c.lock_profile_professional = p.lock_profile_professional end
			if type(p.free_combat) == "boolean" then c.free_combat = p.free_combat end
			if type(p.kill_essential) == "boolean" then c.kill_essential = p.kill_essential end
			if type(p.kill_allies) == "boolean" then c.kill_allies = p.kill_allies end
			if type(p.mission_exception) == "boolean" then c.mission_exception = p.mission_exception end
			if type(p.steal_any_car) == "boolean" then c.steal_any_car = p.steal_any_car end
			if type(p.free_karma) == "boolean" then c.free_karma = p.free_karma end
		end
	end)

	vise.events.on("leonida:dealers_cfg", function(p: any)
		if type(p) ~= "table" or type(p.cfg) ~= "table" then return end
		if type(state.configs) == "table" and type(state.configs.dealers) == "table" then
			local d = state.configs.dealers
			if type(p.cfg.price_multiplier) == "number" then d.price_multiplier = string.format("%.2f", p.cfg.price_multiplier) end
			if type(p.cfg.show_blips) == "boolean" then d.show_blips = p.cfg.show_blips end
			if type(p.cfg.camera_orbit) == "boolean" then d.camera_orbit = p.cfg.camera_orbit end
			if type(p.cfg.npc_voices) == "boolean" then d.npc_voices = p.cfg.npc_voices end
			if type(p.cfg.voice_mode) == "string" then d.voice_mode = p.cfg.voice_mode end
		end
	end)
end

-- ---------------------------------------------------------------------------
-- Live Config Mutators
-- ---------------------------------------------------------------------------
local function set_classic(key: string, val: boolean)
	state.configs.classic[key] = val
	send_cmd({ op = "set_config", section = "classic", key = key, value = val })
	set_toast("Applied live: " .. key .. " = " .. (if val then "On" else "Off"))
end

local function set_dealer(key: string, val: any)
	state.configs.dealers[key] = if type(val) == "number" then string.format("%.2f", val) else val
	pcall(vise.events.emit, "leonida:config_set", { key = key, value = val })
	set_toast("Updated Dealerships: " .. key .. " = " .. tostring(val))
end

local function set_sleep(key: string, val: boolean)
	state.configs.world[key] = val
	pcall(vise.events.emit, "leonida_sleep:config_set", { key = key, value = val })
	set_toast("Updated Sleep System: " .. (if val then "On" else "Off"))
end

local function set_pets(key: string, val: boolean)
	state.configs.world[key] = val
	pcall(vise.events.emit, "leonida_pets:config_set", { key = key, value = val })
	set_toast("Updated Companion Pets: " .. (if val then "On" else "Off"))
end

local function set_bridge_cfg(sec: string, key: string, val: any)
	if type(state.configs[sec]) == "table" then
		state.configs[sec][key] = val
	end
	send_cmd({ op = "set_config", section = sec, key = key, value = tostring(val) })
end

-- ---------------------------------------------------------------------------
-- Row Definitions per Tab
-- ---------------------------------------------------------------------------
type HubRow = {
	kind: string, -- "mod" | "toggle" | "slider" | "choice" | "action" | "info"
	label: string,
	desc: string,
	extra_label: string?,
	extra_text: string?,
	image: string?,
	bool_val: boolean?,
	val_str: string?,
	choice_idx: number?,
	choice_len: number?,
	frac: number?,
	mod_data: any?,
	on_accept: (() -> ())?,
	on_step: ((dir: number) -> ())?,
	on_drag: ((frac: number) -> ())?,
}

local function mod_matches_filter(m: any, filt: string): boolean
	if filt == "All" then return true end
	local cat = string.lower(tostring(m.cat or ""))
	if filt == "Dealerships" then return cat == "dealerships" or cat == "phone ui" or cat == "real estate" or cat == "boats" end
	if filt == "Immersion" then return cat == "immersion" or cat == "companions" end
	if filt == "Gameplay" then return cat == "gameplay" or cat == "graphics" or cat == "input" end
	if filt == "Garages" then return cat == "garages" or cat == "boats" or cat == "real estate" end
	if filt == "Core" then return cat == "core" or cat == "core ui" or m.core == true end
	return true
end

local function preview_image_for_mod(m: any): string
	local f = string.lower(tostring(m.file or ""))
	local c = string.lower(tostring(m.cat or ""))
	if string.find(f, "boat", 1, true) then return "leonida_icons/card_boats.png"
	elseif string.find(f, "air", 1, true) then return "leonida_icons/card_aircraft.png"
	elseif string.find(f, "hotel", 1, true) or string.find(f, "sleep", 1, true) then return "leonida_icons/card_hotels.png"
	elseif string.find(f, "homestead", 1, true) or string.find(f, "realty", 1, true) or c == "real estate" then return "leonida_icons/card_realty.png"
	elseif string.find(f, "garage", 1, true) or c == "garages" then return "leonida_icons/card_garages.png"
	end
	return "leonida_icons/card_dealers.png"
end

local function index_in(list: { string }, cur: string): number
	local lo = string.lower(cur)
	for i, v in ipairs(list) do
		if string.lower(v) == lo then return i end
	end
	return 1
end

local function cycle_val(list: { string }, cur: string, dir: number): string
	local idx = ((index_in(list, cur) - 1 + dir) % #list) + 1
	return list[idx]
end

local function step_num(cur: number, min_v: number, max_v: number, step_v: number, dir: number): number
	local n = math.floor((cur + dir * step_v) / step_v + 0.5) * step_v
	return math.clamp(n, min_v, max_v)
end

local function jump_to_tab(tab_id: string)
	local mapped = if (tab_id == "freedom" or tab_id == "system" or tab_id == "gameplay") then "gameplay"
		elseif (tab_id == "dealers" or tab_id == "garages" or tab_id == "world") then "world"
		else "mods"
	for i, t in ipairs(TABS) do
		if t.id == mapped then
			tab_idx = i
			sel_idx = 1
			scroll_idx = 1
			play_snd("select")
			return
		end
	end
end

local function build_rows(): { HubRow }
	local tid = TABS[tab_idx].id
	local rows: { HubRow } = {}

	if tid == "mods" then
		local mods = if type(state.mods) == "table" then state.mods else {}
		for _, m in ipairs(mods) do
			if mod_matches_filter(m, cat_filter) then
				table.insert(rows, {
					kind = "mod",
					label = tostring(m.name or m.file),
					desc = tostring(m.summary or ""),
					extra_label = string.upper(tostring(m.cat or "MOD") .. "  ·  " .. tostring(m.kind or "SCRIPT") .. "  ·  " .. tostring(m.kb or 0) .. " KB"),
					extra_text = tostring(m.controls or "Runs automatically in the background."),
					image = preview_image_for_mod(m),
					bool_val = m.enabled == true,
					mod_data = m,
					on_accept = function()
						if m.core then
							set_toast(tostring(m.name) .. " is a protected core runtime component.")
							play_snd("back")
						else
							send_cmd({ op = "toggle_mod", kind = m.kind, file = m.file, enable = not (m.enabled == true) })
							play_snd("select")
						end
					end,
				})
			end
		end
		if #rows == 0 then
			table.insert(rows, {
				kind = "info", label = "No mods in '" .. cat_filter .. "' filter",
				desc = "Press " .. G.glyph("extra") .. " to switch category filter and view all installed mods.",
			})
		end
		return rows
	end

	if tid == "gameplay" then
		local c = state.configs.classic
		local sys = state.configs.system
		local jv = if type(freedom_live.jason_val) == "number" then string.format("Jason %.2f", freedom_live.jason_val) else "Jason PRO"
		local lv = if type(freedom_live.lucia_val) == "number" then string.format("Lucia %.2f", freedom_live.lucia_val) else "Lucia PRO"
		local live_note = jv .. "  ·  " .. lv .. "  ·  " .. (if freedom_live.mission_active == true then "Mission Protected" else "Free Roam")
		table.insert(rows, {
			kind = "toggle",
			label = "Lock Criminal Profile (Professional)",
			desc = "Keeps both Jason and Lucia's **Criminal Profile** locked at **Professional** indefinitely without altering their Relationship meter.",
			extra_label = "LIVE TELEMETRY", extra_text = live_note,
			bool_val = c.lock_profile_professional == true,
			on_accept = function() set_classic("lock_profile_professional", not (state.configs.classic.lock_profile_professional == true)); play_snd("select") end,
			on_step = function(_d: number) set_classic("lock_profile_professional", not (state.configs.classic.lock_profile_professional == true)); play_snd("nav") end,
		})
		table.insert(rows, {
			kind = "toggle",
			label = "Draw & Use Weapons Anywhere",
			desc = "Removes interior, safehouse, club, and shop weapon restrictions so you can draw and aim freely across **Leonida**.",
			extra_label = "LIVE TELEMETRY", extra_text = live_note,
			bool_val = c.free_combat == true,
			on_accept = function() set_classic("free_combat", not (state.configs.classic.free_combat == true)); play_snd("select") end,
			on_step = function(_d: number) set_classic("free_combat", not (state.configs.classic.free_combat == true)); play_snd("nav") end,
		})
		table.insert(rows, {
			kind = "toggle",
			label = "Shoot Anybody (Free Roam)",
			desc = "Removes essential and ally invincibility flags in free roam while keeping active **story missions** safely protected.",
			extra_label = "MISSION SAFETY", extra_text = "Automatically suspends during active story missions when Mission Safety Exception is On.",
			bool_val = c.kill_essential == true,
			on_accept = function()
				local nv = not (state.configs.classic.kill_essential == true)
				set_classic("kill_essential", nv)
				set_classic("kill_allies", nv)
				play_snd("select")
			end,
			on_step = function(_d: number)
				local nv = not (state.configs.classic.kill_essential == true)
				set_classic("kill_essential", nv)
				set_classic("kill_allies", nv)
				play_snd("nav")
			end,
		})
		table.insert(rows, {
			kind = "toggle",
			label = "Mission Safety Exception",
			desc = "Recommended **On** — pauses Shoot Anybody during active story missions so objectives and cutscenes never soft-lock.",
			bool_val = c.mission_exception == true,
			on_accept = function() set_classic("mission_exception", not (state.configs.classic.mission_exception == true)); play_snd("select") end,
			on_step = function(_d: number) set_classic("mission_exception", not (state.configs.classic.mission_exception == true)); play_snd("nav") end,
		})
		table.insert(rows, {
			kind = "toggle",
			label = "Steal Any Neighborhood Car",
			desc = "Overrides locked neighborhood vehicle restrictions in free roam.",
			bool_val = c.steal_any_car == true,
			on_accept = function() set_classic("steal_any_car", not (state.configs.classic.steal_any_car == true)); play_snd("select") end,
			on_step = function(_d: number) set_classic("steal_any_car", not (state.configs.classic.steal_any_car == true)); play_snd("nav") end,
		})
		table.insert(rows, {
			kind = "toggle",
			label = "Disable Idle Camera Permanently",
			desc = "Prevents GTA VI's 30-second AFK cinematic idle camera from hijacking the camera or hiding interaction prompts while standing still.",
			extra_label = "CAMERA", extra_text = "Active live on foot and inside vehicles.",
			bool_val = sys.disable_idle_cam ~= false,
			on_accept = function() set_bridge_cfg("system", "disable_idle_cam", not (sys.disable_idle_cam ~= false)); play_snd("select") end,
			on_step = function(_d: number) set_bridge_cfg("system", "disable_idle_cam", not (sys.disable_idle_cam ~= false)); play_snd("nav") end,
		})
		local vk_vals = { "45", "115", "116", "119", "120" }
		local vk_lbls = { "Insert", "F4", "F5", "F8", "F9" }
		local cur_vk = tostring(sys.toggle_vk or "45")
		local vki = index_in(vk_vals, cur_vk)
		table.insert(rows, {
			kind = "choice",
			label = "VISE Trainer Menu Hotkey",
			desc = "Key that opens VISE's developer trainer menu. Mod Manager always opens via **Pause > Mods** or **F11**.",
			val_str = vk_lbls[vki], choice_idx = vki, choice_len = #vk_vals,
			on_step = function(dir: number) set_bridge_cfg("system", "toggle_vk", cycle_val(vk_vals, cur_vk, dir)); play_snd("nav") end,
			on_accept = function() set_bridge_cfg("system", "toggle_vk", cycle_val(vk_vals, cur_vk, 1)); play_snd("nav") end,
		})
		return rows
	end

	-- WORLD & LIFE Tab (Debloated, unified live settings for Dealerships, Hotels, Safehouses, Pets & Garages)
	local d = state.configs.dealers
	local w = state.configs.world
	local vg = state.configs.vicegarage
	local vb = state.configs.viceboats
	local mult = tonumber(d.price_multiplier) or 1.0
	table.insert(rows, {
		kind = "slider",
		label = "Dealership & Storage Price Scale",
		desc = "Scales car, boat, aircraft, and storage prices across all physical **showrooms** and **3D Phone Apps**. Default **1.00x** matches grounded GTA VI progression.",
		val_str = string.format("%.2fx", mult),
		frac = (mult - 0.25) / (5.0 - 0.25),
		image = "leonida_icons/card_dealers.png",
		on_step = function(dir: number)
			set_dealer("price_multiplier", step_num(tonumber(state.configs.dealers.price_multiplier) or 1.0, 0.25, 5.0, 0.25, dir))
			play_snd("nav")
		end,
		on_drag = function(f: number)
			local raw = 0.25 + f * (5.0 - 0.25)
			local snapped = math.clamp(math.floor(raw / 0.25 + 0.5) * 0.25, 0.25, 5.0)
			if math.abs(snapped - (tonumber(state.configs.dealers.price_multiplier) or 1.0)) >= 0.01 then
				set_dealer("price_multiplier", snapped)
			end
		end,
		on_accept = function()
			set_dealer("price_multiplier", step_num(tonumber(state.configs.dealers.price_multiplier) or 1.0, 0.25, 5.0, 0.25, 1))
			play_snd("nav")
		end,
	})
	local vm_vals = { "native_first", "native_only", "studio_custom", "muted" }
	local vm_labels = { "Native First", "Native Only", "Studio Fallback", "Muted" }
	local cur_vm = tostring(d.voice_mode or (if d.npc_voices == false then "muted" else "native_first"))
	local vmi = index_in(vm_vals, cur_vm)
	table.insert(rows, {
		kind = "choice",
		label = "NPC Voice Source",
		desc = "**Native First** prioritizes Rockstar's built-in GTA VI ambient voices and facial lip-sync on every NPC, falling back to studio lines only when needed.",
		val_str = vm_labels[vmi],
		choice_idx = vmi, choice_len = #vm_vals,
		on_step = function(dir: number) set_dealer("voice_mode", cycle_val(vm_vals, cur_vm, dir)); play_snd("nav") end,
		on_accept = function() set_dealer("voice_mode", cycle_val(vm_vals, cur_vm, 1)); play_snd("select") end,
	})
	table.insert(rows, {
		kind = "toggle",
		label = "Showroom 3D Camera Orbit",
		desc = "Smoothly orbits the live 3D camera around vehicles, animals, and properties while browsing side menus.",
		image = "leonida_icons/card_boats.png",
		bool_val = d.camera_orbit ~= false,
		on_accept = function() set_dealer("camera_orbit", not (state.configs.dealers.camera_orbit ~= false)); play_snd("select") end,
		on_step = function(_d: number) set_dealer("camera_orbit", not (state.configs.dealers.camera_orbit ~= false)); play_snd("nav") end,
	})
	table.insert(rows, {
		kind = "toggle",
		label = "World Map & Venue Icons",
		desc = "Displays custom GTA VI icons on the radar and Pause Map for dealerships, brokerages, walk-in hotels, pet sanctuaries, and storage.",
		image = "leonida_icons/card_realty.png",
		bool_val = d.show_blips ~= false,
		on_accept = function() set_dealer("show_blips", not (state.configs.dealers.show_blips ~= false)); play_snd("select") end,
		on_step = function(_d: number) set_dealer("show_blips", not (state.configs.dealers.show_blips ~= false)); play_snd("nav") end,
	})
	table.insert(rows, {
		kind = "toggle",
		label = "Sleep & Safehouse Rest",
		desc = "Enables resting in any of 74 verified beds, rented walk-in hotel suites, and bought safehouses to advance time and restore health and stamina.",
		image = "leonida_icons/card_hotels.png",
		bool_val = w.sleep_enabled ~= false,
		on_accept = function()
			local nv = not (state.configs.world.sleep_enabled ~= false)
			set_sleep("sleep_enabled", nv)
			set_sleep("sleep_heal", nv)
			play_snd("select")
		end,
		on_step = function(_d: number)
			local nv = not (state.configs.world.sleep_enabled ~= false)
			set_sleep("sleep_enabled", nv)
			set_sleep("sleep_heal", nv)
			play_snd("nav")
		end,
	})
	table.insert(rows, {
		kind = "toggle",
		label = "Companion Pet Hunger & Defend",
		desc = "Active domestic and exotic pets gradually get hungry (feed to bond and heal) and guard companions automatically defend you against attackers.",
		bool_val = w.pet_hunger ~= false,
		on_accept = function()
			local nv = not (state.configs.world.pet_hunger ~= false)
			set_pets("pet_hunger", nv)
			set_pets("pet_combat", nv)
			play_snd("select")
		end,
		on_step = function(_d: number)
			local nv = not (state.configs.world.pet_hunger ~= false)
			set_pets("pet_hunger", nv)
			set_pets("pet_combat", nv)
			play_snd("nav")
		end,
	})
	table.insert(rows, {
		kind = "toggle",
		label = "Boat Fuel & Dock Pumps",
		desc = "Enables realistic marine fuel consumption and refueling at 88 Leonida dock pumps.",
		image = "leonida_icons/card_boats.png",
		bool_val = vb.fuel ~= false,
		on_accept = function() set_bridge_cfg("viceboats", "fuel", not (vb.fuel ~= false)); play_snd("select") end,
		on_step = function(_d: number) set_bridge_cfg("viceboats", "fuel", not (vb.fuel ~= false)); play_snd("nav") end,
	})
	local pdirs = { "nose out", "nose in" }
	local cur_pd = tostring(vg.cars or "nose out")
	table.insert(rows, {
		kind = "choice",
		label = "Mega-Lot Parking Direction",
		desc = "Controls whether vehicles stored in multi-story garages park **nose out** for quick exit or **nose in**.",
		val_str = if cur_pd == "nose in" then "Nose In" else "Nose Out",
		choice_idx = index_in(pdirs, cur_pd), choice_len = #pdirs,
		on_step = function(dir: number) set_bridge_cfg("vicegarage", "cars", cycle_val(pdirs, cur_pd, dir)); play_snd("nav") end,
		on_accept = function() set_bridge_cfg("vicegarage", "cars", cycle_val(pdirs, cur_pd, 1)); play_snd("nav") end,
	})
	table.insert(rows, {
		kind = "action",
		label = "Rescan Installed Mods & Configs",
		desc = "Re-scans mods, plugins, scripts, and INI configs from disk without restarting GTA VI.",
		val_str = "SYNC",
		on_accept = function() send_cmd({ op = "refresh" }); set_toast("Rescanning installed mods & configs..."); play_snd("select") end,
	})
	return rows
end

-- ---------------------------------------------------------------------------
-- Native GTA VI TxdStore Menu Submission (ZERO ImGui! Pixel-matched to Pause > Mods!)
-- ---------------------------------------------------------------------------
local hover_row_idx = -1
local hover_tab_idx = -1

local function close_hub()
	if not is_open then return end
	local was_pause = (view_mode == "pause")
	is_open = false
	G.close_doc("mod_manager_hub")
	G.set_pause_blur(false)
	G.request_mouse("mod_manager_hub", false)
	if not was_pause then
		UI.unfocus(hub_screen)
	else
		send_cmd({ op = "pause_close" })
	end
end

local function open_hub(mode: string)
	if is_open then return end
	if mode ~= "pause" and G.is_other_ui_active("mod_manager_hub") then return end
	if mode ~= "pause" and not G.ui_acquire("mod_manager_hub", "menu") then return end
	view_mode = mode
	is_open = true
	open_anim = 1.0
	sel_idx = 1
	scroll_idx = 1
	hover_row_idx = -1
	hover_tab_idx = -1
	hub_screen.blur = (mode ~= "pause")
	if mode ~= "pause" then G.set_pause_blur(true) end
	G.request_mouse("mod_manager_hub", true)
	G.settle_input(inp)
	if mode ~= "pause" then
		UI.focus(hub_screen)
	end
	send_cmd({ op = "refresh" })
	pcall(vise.events.emit, "leonida:request_dealers_cfg")
	Storage.try_load_story()
	play_snd("select")
end

if vise and vise.events and vise.events.on then
	vise.events.on("modmgr:pause_open", function()
		open_hub("pause")
	end)
end

local function submit_hub_doc(rows: { HubRow }, sel: number, sc: number)
	local cur_tab = TABS[tab_idx]
	local tab_names: { string } = {}
	for _, t in ipairs(TABS) do table.insert(tab_names, t.label) end

	local sec_head = if cur_tab.id == "mods"
		then (cur_tab.section .. "   ·   FILTER: " .. string.upper(cat_filter))
		else cur_tab.section

	-- Prepend native GTA VI section header row (matches `Pause > Mods` & Settings layout 1:1!)
	local doc_rows: { { [string]: any } } = {
		{ kind = "header", label = sec_head },
	}
	for _, r in ipairs(rows) do
		local dr: { [string]: any } = {
			kind = if r.kind == "info" then "action" else r.kind,
			label = r.label,
			bool_val = r.bool_val == true,
			locked = (r.kind == "mod" and r.mod_data ~= nil and r.mod_data.core == true),
			val_text = if (r.kind == "mod" and r.mod_data ~= nil and r.mod_data.core == true) then "CORE" else (r.val_str or ""),
			slider_frac = r.frac or 0.0,
			choice_idx = r.choice_idx or 1,
			choice_tot = r.choice_len or 1,
		}
		table.insert(doc_rows, dr)
	end

	local cur = rows[sel]
	local detail: { [string]: any } = {}
	if cur ~= nil then
		local cu, ct = Storage.capacity_summary("car")
		local bu, bt = Storage.capacity_summary("boat")
		local au, at = Storage.capacity_summary("aircraft")
		local box_heading = string.format("FLEET STORAGE  ·  CARS %d/%d  ·  BOATS %d/%d  ·  AIR %d/%d", cu, ct, bu, bt, au, at)
		local box_text = "Purchase vehicles, properties, hotels & pets strictly in-world or via Jason/Lucia's 3D Phone Apps."
		if cur.kind == "mod" and type(cur.mod_data) == "table" then
			local md = cur.mod_data
			box_heading = "FILE: " .. tostring(md.file or "") .. "   ·   " .. (if md.core then "CORE" elseif md.enabled then "ACTIVE" else "DISABLED")
			box_text = if md.tab and md.tab ~= ""
				then ("Press [" .. G.glyph("alt") .. "] to jump directly to this mod's settings tab.")
				else tostring(md.controls or "Runs seamlessly in the background.")
		end
		detail = {
			title = cur.label,
			body = cur.desc,
			extra_label = cur.extra_label or "",
			extra_text = cur.extra_text or "",
			box_image = cur.image or cur_tab.card,
			box_heading = box_heading,
			box_text = box_text,
		}
	end

	local hints: { { action: string, label: string, disabled: boolean? } } = {}
	if cur_tab.id == "mods" then
		table.insert(hints, { action = "extra", label = "Filter: " .. cat_filter })
		if cur ~= nil and cur.kind == "mod" and type(cur.mod_data) == "table" and cur.mod_data.tab and cur.mod_data.tab ~= "" then
			table.insert(hints, { action = "alt", label = "Configure" })
		end
	end
	table.insert(hints, { action = "accept", label = "Toggle / Select" })
	table.insert(hints, { action = "back", label = "Back" })

	-- 0-based indices into `doc_rows` (row 0 is section header, selectable rows start at index 1!)
	local doc_scroll = if sc <= 1 then 0 else sc
	local doc_sel = if #rows > 0 then sel else 0
	local doc_hover = if hover_row_idx >= 1 then hover_row_idx else -1

	G.submit_doc("mod_manager_hub", {
		mode = "settings",
		opaque = false,
		alpha = 1.0,
		title = "MODS",
		tabs = tab_names,
		tab_idx = tab_idx - 1,
		tab_hover = hover_tab_idx,
		rows = doc_rows,
		sel_idx = doc_sel,
		scroll_idx = doc_scroll,
		hover_idx = doc_hover,
		sel_num = if #rows > 0 then sel else 0,
		total_items = #rows,
		toast = if toast_ttl > 0 then toast_msg else "",
		toast_col = G.rgb_hex(G.GTA.mint),
		detail = detail,
		hints = hints,
	})
end

-- ---------------------------------------------------------------------------
-- Interactive Focus Screen (Full Mouse + Wheel + Slider Drag + KBM + Controller)
-- ---------------------------------------------------------------------------
hub_screen = {
	blur = false,
	_closed = function()
		if is_open then
			local was_pause = (view_mode == "pause")
			is_open = false
			G.close_doc("mod_manager_hub")
			G.set_pause_blur(false)
			G.request_mouse("mod_manager_hub", false)
			if was_pause then send_cmd({ op = "pause_close" }) end
		end
	end,
	update = function(_self: any, dt: number): boolean
		if not is_open then return false end
		open_anim = math.min(1.0, open_anim + dt * 6.0)
		G.poll_input(inp, dt)
		local p = inp.pressed

		if p.back or G.mouse.rmb_click then
			close_hub()
			play_snd("back")
			return false
		end

		local sw, sh = G.viewport()
		local L = G.layout(sw, sh, false, false)

		local tab_names: { string } = {}
		for _, t in ipairs(TABS) do table.insert(tab_names, t.label) end
		local htab, clicked_tab = G.hit_tabs(L, tab_names)
		hover_tab_idx = htab
		if clicked_tab ~= nil and clicked_tab ~= tab_idx then
			tab_idx = clicked_tab
			sel_idx, scroll_idx = 1, 1
			play_snd("nav")
		elseif p.tab_left then
			tab_idx = if tab_idx > 1 then tab_idx - 1 else #TABS
			sel_idx, scroll_idx = 1, 1
			play_snd("nav")
		elseif p.tab_right then
			tab_idx = if tab_idx < #TABS then tab_idx + 1 else 1
			sel_idx, scroll_idx = 1, 1
			play_snd("nav")
		end

		if TABS[tab_idx].id == "mods" and p.extra then
			local idx = index_in(MOD_FILTERS, cat_filter)
			cat_filter = MOD_FILTERS[(idx % #MOD_FILTERS) + 1]
			sel_idx, scroll_idx = 1, 1
			play_snd("nav")
		end

		local rows = build_rows()
		local n = #rows
		sel_idx = math.clamp(sel_idx, 1, math.max(1, n))

		if p.up and n > 0 then
			sel_idx = if sel_idx > 1 then sel_idx - 1 else n
			play_snd("nav")
		elseif p.down and n > 0 then
			sel_idx = if sel_idx < n then sel_idx + 1 else 1
			play_snd("nav")
		end
		if G.mouse.wheel ~= 0 and n > 0 then
			sel_idx = math.clamp(sel_idx - G.mouse.wheel, 1, n)
			play_snd("nav")
		end

		-- Exact pixel-matched scroll window (accounting for header row when scroll == 1)
		local room = L.list_bot - L.list_y
		local max_vis_with_hdr = math.max(1, math.floor((room - L.hdr_h) / L.row_h))
		local max_vis_plain = math.max(1, math.floor(room / L.row_h))
		if sel_idx < scroll_idx then scroll_idx = sel_idx end
		local vis_now = if scroll_idx <= 1 then max_vis_with_hdr else max_vis_plain
		if sel_idx >= scroll_idx + vis_now then
			scroll_idx = sel_idx - max_vis_plain + 1
		end
		scroll_idx = math.clamp(scroll_idx, 1, math.max(1, n))

		-- Exact row mouse hover, click, slider drag & choice chevrons matching Gta6Compositor!
		hover_row_idx = -1
		local ry = L.list_y + (if scroll_idx <= 1 then L.hdr_h else 0.0)
		for idx = scroll_idx, n do
			if ry + L.row_h > L.list_bot + 1.0 then break end
			local r = rows[idx]
			local hov, clk = G.hit(L.list_x, ry, L.list_w, L.row_h)
			if hov then
				hover_row_idx = idx
				if G.mouse.moved then sel_idx = idx end
			end
			if r.kind == "slider" and r.on_drag ~= nil then
				local df = G.hit_slider(L, ry, L.row_h)
				if df ~= nil then
					sel_idx = idx
					r.on_drag(df)
					rows = build_rows()
				end
			elseif r.kind == "choice" and r.on_step ~= nil then
				local step_dir = G.hit_choice(L, ry, L.row_h)
				if step_dir ~= nil then
					sel_idx = idx
					r.on_step(step_dir)
					rows = build_rows()
				elseif clk and r.on_accept ~= nil then
					sel_idx = idx
					r.on_accept()
					rows = build_rows()
				end
			elseif clk and r.on_accept ~= nil then
				sel_idx = idx
				r.on_accept()
				rows = build_rows()
			end
			ry += L.row_h
		end

		local cur = rows[sel_idx]
		if cur ~= nil then
			if cur.kind == "mod" and type(cur.mod_data) == "table" and cur.mod_data.tab ~= nil and cur.mod_data.tab ~= "" and p.alt then
				jump_to_tab(tostring(cur.mod_data.tab))
				rows = build_rows()
				submit_hub_doc(rows, sel_idx, scroll_idx)
				return true
			end
			if (p.left or p.right) and cur.on_step ~= nil then
				cur.on_step(if p.right then 1 else -1)
				rows = build_rows()
			elseif p.accept and cur.on_accept ~= nil then
				cur.on_accept()
				rows = build_rows()
			end
		end

		submit_hub_doc(rows, math.clamp(sel_idx, 1, math.max(1, #rows)), scroll_idx)
		return is_open
	end,
	draw = function(_self: any, _dt: number) end,
}

-- ---------------------------------------------------------------------------
-- Main Tick: F11 Shortcut, Native Settings Registration & State Sync
-- ---------------------------------------------------------------------------
local boot_s = 0.0

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	boot_s += step
	if toast_ttl > 0 then toast_ttl = math.max(0, toast_ttl - step) end

	if ok_gui and type(GameUI) == "table" and type(GameUI.update) == "function" then
		pcall(GameUI.update)
	end

	if not state_ready then
		sync_wait -= step
		if sync_wait <= 0 then
			sync_wait = 2.0
			send_cmd({ op = "refresh" })
		end
	end

	local f11_down = (vise.input ~= nil and vise.input.is_down ~= nil and vise.input.is_down("F11") == true)
	if f11_down and not f11_was_down then
		if is_open then
			close_hub()
			play_snd("back")
		elseif not G.is_other_ui_active("mod_manager_hub") then
			open_hub("f11")
		end
	end
	f11_was_down = f11_down

	if is_open and view_mode == "pause" then
		hub_screen:update(step)
	else
		UI.tick(step)
	end
end)

vise.on_unload(function(reason: string)
	if reason == "shutdown" then return end
	pcall(close_hub)
end)
