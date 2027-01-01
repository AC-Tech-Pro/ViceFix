--!strict
-- Leonida Sleepable RVs, Cabin Yachts & Dockside Marina Boatworks (`scripts/leonida_rv.luau`)
--
-- Brings mobile living & maritime craftsmanship to all 4 buyable RVs (`Moocher`, `Journey`,
-- `Trotter`, `Voyager`) AND all 9 cabin cruisers & superyachts (`Sea Enchantress`, `Rhode`,
-- `Hemming`, `Shasa`, `Marquis`, `Torlan`, `Calder`, `Dibnah`, `Yakuruna`):
--   * ZERO custom HUDs! Uses genuine GTA VI native `GameUI.prompt` & vertical `GameUI.menu`.
--   * Automatically yields RV camper features if `rvcamp.dll` is installed (`vicefix:rvcamp_present`),
--     while keeping Cabin Yachts & Dockside Marina Boatworks active.
--   * Custom Vessel Hull Naming persisted per boat model + Dockside Marina Boatworks at
--     Vice Dock Marina, Manatee Pier, and Key Lento Boatworks (Hull Repair/Wash, verified GTA VI
--     1.0.2.1 Primary Hull Respray via `_ADD_MOD_ITEM_TO_VEHICLE`, On-Deck Scuba Gear installation,
--     Hull Naming, and Boat Anchor toggle)!

local UI = require("ui_kit")
local World = require("world_helpers")
local G = require("leonida_ui")
local I18n = require("leonida_i18n")

local ok_gui, GameUI = pcall(function()
	return require("game_ui")
end)

local NO_ENTITY = string.rep("\0", 16)
local WALLET = 0x96F2DE61
local BUCKME = 0x545AA73A
local SCEN_EAT_SANDWICH = 0xA399EA23
local SCEN_DRINK_COFFEE = 0x03440D83
local SCEN_DRINK_BOTTLE = 0x68AA60CB
local INP_DPAD_RIGHT = vise.joaat("INPUT_FRONTEND_RIGHT")
local INP_LB = vise.joaat("INPUT_FRONTEND_LB")
local INP_RB = vise.joaat("INPUT_FRONTEND_RB")
local VK_L = 0x4C -- Dedicated non-colliding RV/Marina key (off VK_H headlights & VK_K drug stash!)

type CabinSpec = { id: string, name: string, kind: string } -- kind = "rv" | "yacht"

-- All 4 verified 1.0.2.1 RV Campers + 9 verified Cabin Cruisers & Superyachts
local CABIN_MODELS: { [string]: CabinSpec } = {
	-- 4 Buyable & Sleepable RVs
	["0x071F190F26C024CC"] = { id = "moocher",        name = "'83 Moocher Camper",       kind = "rv" }, -- vise-validate: model-hash
	["0x21D5061307A28EDC"] = { id = "journey",        name = "'78 Zirconium Journey",    kind = "rv" }, -- vise-validate: model-hash
	["0x2559BA9E0E35B891"] = { id = "trotter",        name = "'95 Trotter Overland RV",  kind = "rv" }, -- vise-validate: model-hash
	["0x2D3AD15FD56BCBC0"] = { id = "voyager",        name = "Zirconium Voyager Coach",  kind = "rv" }, -- vise-validate: model-hash
	-- 9 Sleepable Cabin Yachts & Cruisers
	["0x1D607A69053F1E1D"] = { id = "seaenchantress", name = "Sea Enchantress",          kind = "yacht" }, -- vise-validate: model-hash
	["0x9B5FFA9D722EF2D7"] = { id = "rhode",          name = "Rugger Rhode 51",          kind = "yacht" }, -- vise-validate: model-hash
	["0x743D62FABE07D567"] = { id = "hemming",        name = "Rugger Hemming",           kind = "yacht" }, -- vise-validate: model-hash
	["0x59428F74A4FF74E6"] = { id = "shasa",          name = "Calder Shasa 39",          kind = "yacht" }, -- vise-validate: model-hash
	["0xBACEFD457E065833"] = { id = "marquis",        name = "Calder Marquis",           kind = "yacht" }, -- vise-validate: model-hash
	["0x132AA45AE110FEDB"] = { id = "torlan",         name = "Calder Torlan 52",         kind = "yacht" }, -- vise-validate: model-hash
	["0x7929BE798B1D0469"] = { id = "calder",         name = "Calder CB69 Catamaran",    kind = "yacht" }, -- vise-validate: model-hash
	["0x253F459366E7DC59"] = { id = "dibnah",         name = "Calder Dibnah 84 Yacht",   kind = "yacht" }, -- vise-validate: model-hash
	["0x13BE53D008CE965F"] = { id = "yakuruna",       name = "Calder Yakuruna Yacht",    kind = "yacht" }, -- vise-validate: model-hash
}

-- Verified GTA VI 1.0.2.1 primary hull paint premix hashes (`real_garages_paints.luau`, slot `0xFDB508CB`)
local HULL_PAINTS: { { label: string, hash: number } } = {
	{ label = "Chalk White",       hash = 0xC8265B41 },
	{ label = "Admiral Navy",      hash = 0x502822FE },
	{ label = "Atlantic Blue",     hash = 0x510954B4 },
	{ label = "Capri Turquoise",   hash = 0x7DA5B4AC },
	{ label = "Midnight Ebony",    hash = 0x14970B75 },
	{ label = "Carbon Graphite",   hash = 0x1E861CF6 },
	{ label = "Candy Apple Red",   hash = 0x7729B693 },
	{ label = "Sunset Coral",      hash = 0x1365A79C },
	{ label = "Champagne Gold",    hash = 0xE6A372A0 },
	{ label = "Emerald Isle",      hash = 0x71D5A7C1 },
}

-- Verified GTA VI 1.0.2.1 boat scuba-deck mod items (`real_garages_data.luau`)
local BOAT_SCUBA_PARTS: { [string]: number } = {
	["0x1D607A69053F1E1D"] = 0xE226E309, -- vise-validate: model-hash (seaenchantress)
	["0x9B5FFA9D722EF2D7"] = 0x7B9F883B, -- vise-validate: model-hash (rhode)
	["0x743D62FABE07D567"] = 0x6ED42DF3, -- vise-validate: model-hash (hemming)
	["0x59428F74A4FF74E6"] = 0x998FBFE4, -- vise-validate: model-hash (shasa)
	["0xBACEFD457E065833"] = 0x8D77E025, -- vise-validate: model-hash (marquis)
	["0x132AA45AE110FEDB"] = 0xDA58C4A8, -- vise-validate: model-hash (torlan)
	["0x7929BE798B1D0469"] = 0xEE44D1E3, -- vise-validate: model-hash (calder)
	["0x253F459366E7DC59"] = 0x5D07DE0C, -- vise-validate: model-hash (dibnah)
	["0x13BE53D008CE965F"] = 0x4B907B2D, -- vise-validate: model-hash (yakuruna)
	["0xEED924E131E0F119"] = 0x92E9EF26, -- vise-validate: model-hash (speeder700gt)
}

local HULL_NAME_PRESETS: { string } = {
	"Vice Horizon", "Leonida Queen", "Keys Runner", "Star Island Dream",
	"Sunset Chaser", "Midnight Tide", "Biscayne Belle", "Coral Ghost",
	"Ocean Drive VIP", "La Perla", "Pelican Gold", "Salty Dog",
}

local MARINA_SERVICES: { { id: string, name: string, x: number, y: number, z: number } } = {
	{ id = "marina_vicedock",  name = "Vice Dock Boatworks",     x = -46.0,   y = 498.0,   z = 0.30 },
	{ id = "marina_manatee",   name = "Manatee Pier Boatworks",  x = 828.36,  y = 1755.30, z = 0.30 },
	{ id = "marina_keylento",  name = "Key Lento Boatworks",     x = -3238.0, y = -6498.0, z = 0.35 },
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

local function dist2d(x1: number, y1: number, x2: number, y2: number): number
	local dx, dy = x1 - x2, y1 - y2
	return math.sqrt(dx * dx + dy * dy)
end

local function play_snd(name: string)
	if UI.hooks and UI.hooks.sound then pcall(UI.hooks.sound, name) end
end

local function get_money(bucket: number): number
	local v = ncall("VISE::_ADD_CASH", "u32,i64->i64", bucket, 0)
	return if type(v) == "number" and v == v then math.max(0, math.floor(v)) else 0
end

local function charge_money(amount: number): boolean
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

local function hint(title: string, body: string)
	if ok_gui and type(GameUI) == "table" and type(GameUI.notice) == "function" then
		pcall(GameUI.notice, "tip", title, body, { seconds = 5 })
	end
end

local function is_list_open(): boolean
	return ok_gui and type(GameUI) == "table" and type(GameUI.is_menu_open) == "function" and GameUI.is_menu_open() == true
end

-- Auto-yield RV handling when external `rvcamp.dll` is detected by `mod_manager_bridge.asi`
local rvcamp_present = false
if vise and vise.events and vise.events.on then
	pcall(vise.events.on, "vicefix:rvcamp_present", function(p: any)
		if type(p) == "boolean" then
			rvcamp_present = p
		elseif type(p) == "table" and type(p.present) == "boolean" then
			rvcamp_present = p.present
		end
	end)
end

-- Persisted custom hull names (`model_upper` -> custom name) & paint cycle index
local boat_names: { [string]: string } = {}
local boat_paint_idx: { [string]: number } = {}
local boat_anchored: { [string]: boolean } = {}
do
	local saved = vise.storage.get("boat_names_v1")
	if type(saved) == "table" then
		for k, v in pairs(saved) do
			if type(k) == "string" and type(v) == "string" and v ~= "" then
				boat_names[k] = v
			end
		end
	end
end

local function save_boat_names()
	pcall(vise.storage.set, "boat_names_v1", boat_names)
	pcall(vise.events.emit, "leonida:boat_names_changed", { names = boat_names })
	pcall(vise.events.emit, "leonida:vessel_names", { names = boat_names })
end
-- Emit persisted custom vessel hull names once at boot so Phone apps sync immediately
pcall(vise.events.emit, "leonida:vessel_names", { names = boat_names })

local CABIN_MODELS_UP: { [string]: CabinSpec } = {}
for k, v in pairs(CABIN_MODELS) do
	CABIN_MODELS_UP[string.upper(k)] = v
end

local BOAT_SCUBA_UP: { [string]: number } = {}
for k, v in pairs(BOAT_SCUBA_PARTS) do
	BOAT_SCUBA_UP[string.upper(k)] = v
end

local function veh_model_up(veh: string): string
	local m = ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
	return if type(m) == "string" then string.upper(m) else ""
end

local function model_cabin(veh: string): CabinSpec?
	local sp = CABIN_MODELS_UP[veh_model_up(veh)]
	if sp ~= nil and sp.kind == "rv" and rvcamp_present then return nil end
	return sp
end

local function vessel_display_name(veh: string, fallback: string): string
	local m = veh_model_up(veh)
	local custom = boat_names[m]
	if type(custom) == "string" and custom ~= "" then return custom end
	return fallback
end

local function cycle_vessel_name(veh: string, fallback: string): string
	local m = veh_model_up(veh)
	local cur = boat_names[m] or ""
	local next_idx = 1
	for i, nm in ipairs(HULL_NAME_PRESETS) do
		if nm == cur then next_idx = (i % #HULL_NAME_PRESETS) + 1; break end
	end
	local chosen = HULL_NAME_PRESETS[next_idx]
	boat_names[m] = chosen
	save_boat_names()
	return chosen
end

local outfit_preset_idx = 0
local seated_key_was_down = false
local seated_hint_key = ""
local active_prompt: any = nil
local active_prompt_key = ""
local rv_disc_fired = false
local yacht_disc_fired = false

local function clear_prompt()
	if active_prompt ~= nil then
		pcall(function() active_prompt:remove() end)
		active_prompt = nil
		active_prompt_key = ""
	end
end

local function open_marina_boatworks_menu(veh: string, marina_name: string)
	if is_list_open() or G.is_other_ui_active("rv_cabin") then return end
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	if ncall("CAMERA::IS_CINEMATIC_IDLE_CAM_RENDERING", "->b") == true then
		ncall("CAMERA::_TRIGGER_CINEMATIC_CAM_EXIT", "->")
	end
	if not G.ui_acquire("rv_cabin", "list") then return end

	local m = veh_model_up(veh)
	local cur_nm = vessel_display_name(veh, "Vessel")
	local next_p = ((boat_paint_idx[m] or 0) % #HULL_PAINTS) + 1
	local scuba_hash = BOAT_SCUBA_UP[m]
	local anchored = boat_anchored[veh] == true

	local labels: { any } = {
		"Hull Repair & Saltwater Wash ($250)",
		string.format("Respray Hull: %s ($800)", HULL_PAINTS[next_p].label),
		string.format("Rename Vessel Hull [%s]", cur_nm),
		if anchored then "Raise Boat Anchor" else "Drop Boat Anchor",
	}
	if scuba_hash ~= nil then
		table.insert(labels, "Install On-Deck Scuba Gear ($1,500)")
	end

	local okm = GameUI.menu(labels, {
		highlight = 1,
		stay_open = false,
		on_select = function(idx: number)
			G.ui_release("rv_cabin")
			if not exists(veh) then return end
			if idx == 1 then
				if charge_money(250) then
					ncall("VEHICLE::SET_VEHICLE_FIXED", "h->", veh)
					ncall("VEHICLE::SET_VEHICLE_DIRT_LEVEL", "h,f32->", veh, 0.0)
					play_snd("select")
					hint(marina_name, cur_nm .. " hull repaired and washed clean.")
				else
					play_snd("back")
					hint(marina_name, "Need $250 for hull repair & wash.")
				end
			elseif idx == 2 then
				if charge_money(800) then
					local pspec = HULL_PAINTS[next_p]
					boat_paint_idx[m] = next_p
					ncall("VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE", "h,u32,b->", veh, pspec.hash, false)
					play_snd("select")
					hint(marina_name, cur_nm .. " repainted in " .. pspec.label .. ".")
				else
					play_snd("back")
					hint(marina_name, "Need $800 for marine hull respray.")
				end
			elseif idx == 3 then
				local new_nm = cycle_vessel_name(veh, cur_nm)
				play_snd("select")
				hint("VESSEL RENAMED", "Hull christened \"" .. new_nm .. "\".")
			elseif idx == 4 then
				local next_a = not anchored
				boat_anchored[veh] = next_a
				ncall("VEHICLE::SET_BOAT_ANCHOR", "h,b->", veh, next_a)
				play_snd("select")
				hint(cur_nm, if next_a then "Anchor dropped." else "Anchor raised — clear to depart.")
			elseif idx == 5 and scuba_hash ~= nil then
				if charge_money(1500) then
					ncall("VEHICLE::_ADD_MOD_ITEM_TO_VEHICLE", "h,u32,b->", veh, scuba_hash, false)
					play_snd("select")
					hint(marina_name, "On-deck scuba gear installed on " .. cur_nm .. ".")
				else
					play_snd("back")
					hint(marina_name, "Need $1,500 for on-deck scuba rig.")
				end
			end
		end,
		on_cancel = function()
			G.ui_release("rv_cabin")
			play_snd("back")
		end,
	})
	if okm then play_snd("select") else G.ui_release("rv_cabin") end
end

local function open_cabin_menu(veh: string, spec: CabinSpec)
	if is_list_open() or G.is_other_ui_active("rv_cabin") then return end
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	if ncall("CAMERA::IS_CINEMATIC_IDLE_CAM_RENDERING", "->b") == true then
		ncall("CAMERA::_TRIGGER_CINEMATIC_CAM_EXIT", "->")
	end
	if not G.ui_acquire("rv_cabin", "list") then return end

	local vx, vy, vz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", veh, true)
	local vh = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", veh) or 0.0
	local is_rv = (spec.kind == "rv")
	local disp = if is_rv then spec.name else vessel_display_name(veh, spec.name)

	local labels: { any } = {
		if is_rv then "Sleep in RV Cabin Bed" else ("Sleep in " .. disp .. " Berth"),
		if is_rv then "RV Kitchenette — Coffee & Snack" else "Yacht Galley — Refreshments",
		if is_rv then "RV Kitchenette — Hot Camp Meal" else "Yacht Galley — Full Dinner",
		"Freshen Up & Clean Clothes",
		"Cycle Cabin Wardrobe Preset",
	}
	if not is_rv then
		table.insert(labels, "Rename Vessel Hull [" .. disp .. "]")
		local anchored = boat_anchored[veh] == true
		table.insert(labels, if anchored then "Raise Boat Anchor" else "Drop Boat Anchor")
	end

	local okm = GameUI.menu(labels, {
		highlight = 1,
		stay_open = false,
		on_select = function(idx: number)
			G.ui_release("rv_cabin")
			local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
			if not exists(ped) then return end
			local in_v = (ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) == true)
			if idx == 1 then
				if is_rv then
					pcall(vise.events.emit, "leonida:rv_slept", { model = spec.name })
				end
				vise.events.emit("leonida:trigger_sleep", {
					title = disp,
					x = vx or 0, y = vy or 0, z = vz or 0, h = vh,
				})
			elseif idx == 2 then
				-- Play authentic drink animation (and gesture when seated inside cabin!)
				if not in_v then
					ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->",
						ped, if is_rv then SCEN_DRINK_COFFEE else SCEN_DRINK_BOTTLE, 3800, true, 0, -1.0, false)
				else
					ncall("PED::_PED_APPLY_SPEECH_GESTURES", "h,u32->", ped, vise.joaat("GENERIC_YES"))
				end
				G.start_bar_refill(45, true, 1.2)
				play_snd("select")
			elseif idx == 3 then
				if not in_v then
					ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->",
						ped, SCEN_EAT_SANDWICH, 4000, true, 0, -1.0, false)
				else
					ncall("PED::_PED_APPLY_SPEECH_GESTURES", "h,u32->", ped, vise.joaat("GENERIC_YES"))
				end
				G.start_bar_refill(100, true, 1.4)
				play_snd("select")
			elseif idx == 4 then
				ncall("PED::_SET_OUTFIT_DIRT_LEVEL", "h,f32->", ped, 0.0)
				ncall("PED::_SET_OUTFIT_WETNESS_LEVEL", "h,f32->", ped, 0.0)
				G.start_bar_refill(25, true, 0.9)
				play_snd("select")
			elseif idx == 5 then
				outfit_preset_idx = (outfit_preset_idx + 1) % 4
				ncall("PED::_SET_PRESET_OUTFIT_FOR_PED", "h,u32->b", ped, outfit_preset_idx)
				ncall("PED::_SET_OUTFIT_DIRT_LEVEL", "h,f32->", ped, 0.0)
				play_snd("select")
			elseif idx == 6 and not is_rv and exists(veh) then
				local new_nm = cycle_vessel_name(veh, disp)
				play_snd("select")
				hint("VESSEL RENAMED", "Hull christened \"" .. new_nm .. "\".")
			elseif idx == 7 and not is_rv and exists(veh) then
				local next_a = not (boat_anchored[veh] == true)
				boat_anchored[veh] = next_a
				ncall("VEHICLE::SET_BOAT_ANCHOR", "h,b->", veh, next_a)
				play_snd("select")
			end
		end,
		on_cancel = function()
			G.ui_release("rv_cabin")
			play_snd("back")
		end,
	})
	if okm then play_snd("select") else G.ui_release("rv_cabin") end
end

local function show_native_prompt(key: string, text: string, x: number, y: number, z: number, on_press: () -> ())
	if active_prompt_key ~= key or (active_prompt ~= nil and not active_prompt:exists()) then
		clear_prompt()
		if ok_gui and type(GameUI) == "table" and type(GameUI.prompt) == "function" then
			local okp, pr = pcall(GameUI.prompt, {
				text = text,
				at = { x = x, y = y, z = z },
				on_press = on_press,
			})
			if okp and pr ~= nil then
				active_prompt = pr
				active_prompt_key = key
			end
		end
	end
end

local function find_nearby_marina(x: number, y: number): { id: string, name: string, x: number, y: number, z: number }?
	for _, m in ipairs(MARINA_SERVICES) do
		if dist2d(x, y, m.x, m.y) <= 22.0 then
			return m
		end
	end
	return nil
end

local scan_t = 0.0
local near_veh: string? = nil
local near_spec: CabinSpec? = nil

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	if not vise.native.available() then return end
	if not G.is_story_mode() then clear_prompt(); return end

	if ok_gui and type(GameUI) == "table" and type(GameUI.update) == "function" then
		pcall(GameUI.update)
	end
	G.tick_bar_refill(step)

	if is_list_open() or G.is_other_ui_active("rv_cabin") then
		clear_prompt()
		return
	end

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then
		clear_prompt()
		return
	end

	local in_veh = ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) == true
	if in_veh then
		local veh = ncall("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
		if not exists(veh) then clear_prompt(); seated_key_was_down = false; return end
		local vh = veh :: string
		local spd = tonumber(ncall("ENTITY::GET_ENTITY_SPEED", "h->f32", vh)) or 99.0
		local vx, vy, vz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", vh, true)

		-- 1. Dockside Marina Service & Boatworks when moored/stopped in ANY boat near a marina slip!
		-- Zero in-vehicle GameUI.prompt (`[Y]`/`[E]` Exit-Vehicle collision): use `[L]` / `D-Pad Right` + single native hint!
		local mdl_raw = ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", vh)
		local is_boat = (type(mdl_raw) == "string" and ncall("VEHICLE::IS_THIS_MODEL_A_BOAT", "u64->b", mdl_raw) == true)
		if is_boat and spd < 1.5 and vx and vy and vz then
			local marina = find_nearby_marina(vx, vy)
			if marina ~= nil then
				clear_prompt()
				if not yacht_disc_fired then
					yacht_disc_fired = true
					pcall(vise.events.emit, "vicefix:discovery", {
						id = "vicefix_cabin_yachts",
						kicker = "FIRST DISCOVERY  ·  MARINA & YACHTS",
						title = "CABIN YACHTS & BOATWORKS",
						body = "Pull any boat up to Vice Dock, Manatee Pier, or Key Lento Boatworks for hull repairs, marine resprays, custom hull naming, and scuba rigs — or sleep & dine aboard any cabin cruiser.",
						footer = "PRESS L OR D-PAD RIGHT WHEN MOORED",
						slow_mo = false,
					})
				end
				local hk = "marina:" .. marina.id
				if seated_hint_key ~= hk then
					seated_hint_key = hk
					hint(marina.name, "Press [L] or D-Pad Right for hull repair, marine respray, naming & scuba rig.")
				end
				local mod_held = (ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_LB) == true)
					or (ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_RB) == true)
				local down = (vise.input.is_key_down(VK_L) == true)
					or ((not mod_held) and ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_DPAD_RIGHT) == true)
				if down and not seated_key_was_down then open_marina_boatworks_menu(vh, marina.name) end
				seated_key_was_down = down
				UI.tick(step)
				return
			end
		end

		-- 2. Stationary inside RV Camper or Cabin Yacht -> non-colliding [L] / D-Pad Right (zero [Y] Exit-Vehicle collision!)
		local sp = model_cabin(vh)
		if sp ~= nil and spd < 1.2 and vx and vy and vz then
			clear_prompt()
			if sp.kind == "rv" and not rv_disc_fired then
				rv_disc_fired = true
				pcall(vise.events.emit, "vicefix:discovery", {
					id = "vicefix_rv_campers",
					kicker = "FIRST DISCOVERY  ·  MOBILE LIVING",
					title = "SLEEPABLE RV CAMPERS",
					body = "Park your Moocher, Journey, Trotter, or Voyager anywhere across Leonida to sleep in the cabin bed, cook at the kitchenette, wash up, or change outfits.",
					footer = "PRESS L OR D-PAD RIGHT WHEN STOPPED",
					slow_mo = false,
				})
			elseif sp.kind == "yacht" and not yacht_disc_fired then
				yacht_disc_fired = true
				pcall(vise.events.emit, "vicefix:discovery", {
					id = "vicefix_cabin_yachts",
					kicker = "FIRST DISCOVERY  ·  MARINA & YACHTS",
					title = "CABIN YACHTS & BOATWORKS",
					body = "Drop anchor aboard any cabin cruiser or superyacht to sleep below deck, dine in the galley, christen your hull, or customize paint & scuba gear at marinas.",
					footer = "PRESS L OR D-PAD RIGHT WHEN STOPPED",
					slow_mo = false,
				})
			end
			local hk = "seated:" .. sp.id
			if seated_hint_key ~= hk then
				seated_hint_key = hk
				local title = if sp.kind == "rv" then I18n.t("rv_cabin") else (vessel_display_name(vh, sp.name) .. " — Cabin")
				hint(title, "Press [L] or D-Pad Right to access cabin bed, galley & wardrobe.")
			end
			local mod_held = (ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_LB) == true)
				or (ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_RB) == true)
			local down = (vise.input.is_key_down(VK_L) == true)
				or ((not mod_held) and ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_DPAD_RIGHT) == true)
			if down and not seated_key_was_down then
				open_cabin_menu(vh, sp)
			end
			seated_key_was_down = down
		else
			clear_prompt()
			seated_key_was_down = false
			seated_hint_key = ""
		end
		UI.tick(step)
		return
	end

	-- On foot beside a stationary RV camper or standing on deck of a cabin yacht!
	seated_key_was_down = false
	seated_hint_key = ""

	scan_t -= step
	if scan_t <= 0 then
		scan_t = 0.45
		near_veh = nil
		near_spec = nil
		local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
		if px and py and pz then
			local best_d2 = 7.5 * 7.5
			for _, vh in ipairs(World.get_all_vehicles()) do
				if exists(vh) then
					local sp = model_cabin(vh)
					if sp ~= nil then
						local spd = tonumber(ncall("ENTITY::GET_ENTITY_SPEED", "h->f32", vh)) or 99.0
						if spd < 1.2 then
							local vx, vy, vz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", vh, true)
							if vx and vy and vz and math.abs(vz - pz) < 4.5 then
								local dx, dy = vx - px, vy - py
								local d2 = dx * dx + dy * dy
								local max_r = if sp.kind == "yacht" then 6.5 else 3.4
								if d2 < max_r * max_r and d2 < best_d2 then
									best_d2 = d2
									near_veh = vh
									near_spec = sp
								end
							end
						end
					end
				end
			end
		end
	end

	if near_veh ~= nil and near_spec ~= nil and exists(near_veh) then
		local nv = near_veh :: string
		local ns = near_spec :: CabinSpec
		local vx, vy, vz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", nv, true)
		local ptxt = if ns.kind == "rv" then I18n.t("rv_cabin") else (vessel_display_name(nv, ns.name) .. " — Cabin")
		if vx and vy and vz then
			show_native_prompt("foot:" .. ns.id .. ":" .. ptxt, ptxt, vx, vy, vz + 1.2, function()
				if exists(nv) then open_cabin_menu(nv, ns) end
			end)
		end
	else
		clear_prompt()
	end
	UI.tick(step)
end)

vise.on_unload(function(reason: string)
	if reason == "shutdown" then return end
	clear_prompt()
	G.ui_release("rv_cabin")
end)

vise.log("leonida_rv: loaded (4 sleepable RVs + 9 cabin yachts + dockside marina boatworks)")
