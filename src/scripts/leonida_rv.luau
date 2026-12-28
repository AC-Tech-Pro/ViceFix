--!strict
-- Leonida Sleepable RVs & Cabin Yachts (`scripts/leonida_rv.luau`)
--
-- Brings mobile living to all 4 buyable RVs (`Moocher`, `Journey`, `Trotter`, `Voyager`)
-- AND all 9 cabin cruisers & superyachts (`Sea Enchantress`, `Rhode`, `Hemming`, `Shasa`,
-- `Marquis`, `Torlan`, `Calder`, `Dibnah`, `Yakuruna`):
--   * Approach or park any RV / cabin yacht stationary (`speed < 1.2 m/s`) to access its cabin
--   * Opens GTA VI's native vertical `GameUI.menu` (zero custom boxes, zero overlapping menus!)
--   * Sleep in RV Bed / Yacht Berth -> uses `leonida_sleep`'s real lie-down + clock advance + native bar refill
--     and unlocks ViceFix achievement `Home on Wheels` (`leonida:rv_slept`)!
--   * RV Kitchenette / Yacht Galley -> real GTA VI eat/drink animations + native HUD bar refill
--   * Cabin Freshen Up -> washes off dirt/wetness (`PED::_SET_OUTFIT_DIRT_LEVEL`) and cycles outfit preset!

local UI = require("ui_kit")
local Draw: any = UI.draw
local Look: any = UI.look
local Parts: any = UI.parts
local World = require("world_helpers")
local G = require("leonida_ui")
local I18n = require("leonida_i18n")

local ok_gui, GameUI = pcall(function()
	return require("game_ui")
end)

local NO_ENTITY = string.rep("\0", 16)
local SCEN_EAT_SANDWICH = 0xA399EA23
local SCEN_DRINK_COFFEE = 0x03440D83
local SCEN_DRINK_BOTTLE = 0x68AA60CB
local INP_DPAD_RIGHT = vise.joaat("INPUT_FRONTEND_RIGHT")
local VK_H = 0x48

type CabinSpec = { name: string, kind: string } -- kind = "rv" | "yacht"

-- All 4 verified 1.0.2.1 RV Campers + 9 verified Cabin Cruisers & Superyachts
local CABIN_MODELS: { [string]: CabinSpec } = {
	-- 4 Buyable & Sleepable RVs
	["0x071F190F26C024CC"] = { name = "'83 Moocher Camper",       kind = "rv" }, -- vise-validate: model-hash
	["0x21D5061307A28EDC"] = { name = "'78 Zirconium Journey",    kind = "rv" }, -- vise-validate: model-hash
	["0x2559BA9E0E35B891"] = { name = "'95 Trotter Overland RV",  kind = "rv" }, -- vise-validate: model-hash
	["0x2D3AD15FD56BCBC0"] = { name = "Zirconium Voyager Coach",  kind = "rv" }, -- vise-validate: model-hash
	-- 9 Sleepable Cabin Yachts & Cruisers
	["0x1D607A69053F1E1D"] = { name = "Sea Enchantress",          kind = "yacht" }, -- vise-validate: model-hash
	["0x9B5FFA9D722EF2D7"] = { name = "Rugger Rhode 51",          kind = "yacht" }, -- vise-validate: model-hash
	["0x743D62FABE07D567"] = { name = "Rugger Hemming",           kind = "yacht" }, -- vise-validate: model-hash
	["0x59428F74A4FF74E6"] = { name = "Calder Shasa 39",          kind = "yacht" }, -- vise-validate: model-hash
	["0xBACEFD457E065833"] = { name = "Calder Marquis",           kind = "yacht" }, -- vise-validate: model-hash
	["0x132AA45AE110FEDB"] = { name = "Calder Torlan 52",         kind = "yacht" }, -- vise-validate: model-hash
	["0x7929BE798B1D0469"] = { name = "Calder CB69 Catamaran",    kind = "yacht" }, -- vise-validate: model-hash
	["0x253F459366E7DC59"] = { name = "Calder Dibnah 84 Yacht",   kind = "yacht" }, -- vise-validate: model-hash
	["0x13BE53D008CE965F"] = { name = "Calder Yakuruna Yacht",    kind = "yacht" }, -- vise-validate: model-hash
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

local function play_snd(name: string)
	if UI.hooks and UI.hooks.sound then pcall(UI.hooks.sound, name) end
end

local function is_list_open(): boolean
	return ok_gui and type(GameUI) == "table" and type(GameUI.is_menu_open) == "function" and GameUI.is_menu_open() == true
end

local CABIN_MODELS_UP: { [string]: CabinSpec } = {}
for k, v in pairs(CABIN_MODELS) do
	CABIN_MODELS_UP[string.upper(k)] = v
end

local function model_cabin(veh: string): CabinSpec?
	local m = ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
	if type(m) ~= "string" then return nil end
	return CABIN_MODELS_UP[string.upper(m)]
end

local outfit_preset_idx = 0
local seated_cabin_veh: string? = nil
local seated_cabin_spec: CabinSpec? = nil
local seated_key_was_down = false
local foot_prompt: any = nil
local foot_prompt_key = ""

local function clear_foot_prompt()
	if foot_prompt ~= nil then
		pcall(function() foot_prompt:remove() end)
		foot_prompt = nil
		foot_prompt_key = ""
	end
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

	local labels: { any } = {
		if is_rv then "Sleep in RV Cabin Bed" else "Sleep in Yacht Stateroom Berth",
		if is_rv then "RV Kitchenette — Coffee & Snack" else "Yacht Galley — Refreshments",
		if is_rv then "RV Kitchenette — Hot Camp Meal" else "Yacht Galley — Full Dinner",
		"Freshen Up & Clean Clothes",
		"Cycle Cabin Wardrobe Preset",
	}

	local okm = GameUI.menu(labels, {
		highlight = 1,
		stay_open = false,
		on_select = function(idx: number)
			G.ui_release("rv_cabin")
			local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
			if not exists(ped) then return end
			if idx == 1 then
				-- Hand off cleanly to leonida_sleep's native bed/rest flow
				if is_rv then
					pcall(vise.events.emit, "leonida:rv_slept", { model = spec.name })
				end
				vise.events.emit("leonida:trigger_sleep", {
					title = spec.name,
					x = vx or 0, y = vy or 0, z = vz or 0, h = vh,
				})
			elseif idx == 2 then
				if ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) ~= true then
					ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->",
						ped, if is_rv then SCEN_DRINK_COFFEE else SCEN_DRINK_BOTTLE, 3800, true, 0, -1.0, false)
				end
				G.start_bar_refill(45, true, 1.2)
				play_snd("select")
			elseif idx == 3 then
				if ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) ~= true then
					ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->",
						ped, SCEN_EAT_SANDWICH, 4000, true, 0, -1.0, false)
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
			end
		end,
		on_cancel = function()
			G.ui_release("rv_cabin")
			play_snd("back")
		end,
	})
	if okm then play_snd("select") else G.ui_release("rv_cabin") end
end

-- 1:1 native GTA VI bottom-right keycap hint when parked stationary inside an RV or Cabin Yacht
local _cabin_hud = UI.hud(function()
	local sp = seated_cabin_spec
	if sp == nil or G.is_other_ui_active("rv_cabin") or is_list_open() then return end
	local H = Look.hints
	local right = Draw.width() - H.right
	local base_lbl = if sp.kind == "rv" then I18n.t("rv_cabin") else I18n.t("yacht_cabin")
	local lbl = string.upper(base_lbl)
	if G.input_mode == "xbox" or G.input_mode == "ps" then
		Parts.hints({ { "right", base_lbl } }, right, H.cap_top)
		return
	end
	local btn_d = H.button
	local by = H.button_top
	local ring = Look.u(2)
	local kx = right - btn_d
	Draw.set_alpha(1.0)
	Draw.round_rect(kx, by, btn_d, btn_d, Look.u(5), { 28, 28, 33, 0.96 })
	Draw.round_rect(kx + ring, by + ring, btn_d - ring * 2, btn_d - ring * 2, Look.u(3.5), Look.colors.text)
	Draw.text("H", kx + btn_d * 0.5, by + btn_d * 0.22, {
		size = Draw.cap_size(H.cap * 0.92, "heavy"), face = "heavy",
		color = { 28, 28, 33, 1.0 }, align = "center", capline = true,
	})
	local o = H.outline
	local tx = kx - H.word_gap
	local sz = Draw.cap_size(H.cap, "heavy")
	for _, d in ipairs({ { -o, -o }, { o, -o }, { -o, o }, { o, o } }) do
		Draw.text(lbl, tx + d[1], H.cap_top + d[2], {
			size = sz, face = "heavy", color = Look.colors.outline, align = "right", capline = true, tracking = H.tracking,
		})
	end
	Draw.text(lbl, tx, H.cap_top, {
		size = sz, face = "heavy", color = Look.colors.text, align = "right", capline = true, tracking = H.tracking,
	})
end)

local scan_t = 0.0
local near_veh: string? = nil
local near_spec: CabinSpec? = nil

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	if not vise.native.available() then return end

	if ok_gui and type(GameUI) == "table" and type(GameUI.update) == "function" then
		pcall(GameUI.update)
	end
	G.tick_bar_refill(step)

	if is_list_open() or G.is_other_ui_active("rv_cabin") then
		seated_cabin_veh = nil
		seated_cabin_spec = nil
		clear_foot_prompt()
		return
	end

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then
		seated_cabin_veh = nil; seated_cabin_spec = nil; clear_foot_prompt()
		return
	end

	local in_veh = ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) == true
	if in_veh then
		clear_foot_prompt()
		local veh = ncall("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
		local sp = if exists(veh) then model_cabin(veh :: string) else nil
		local spd = if sp ~= nil then (ncall("ENTITY::GET_ENTITY_SPEED", "h->f32", veh) or 99.0) else 99.0
		if sp ~= nil and type(spd) == "number" and spd < 1.2 then
			seated_cabin_veh = veh :: string
			seated_cabin_spec = sp
			local down = (vise.input.is_key_down(VK_H) == true)
				or (ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_DPAD_RIGHT) == true)
			if down and not seated_key_was_down then
				open_cabin_menu(veh :: string, sp)
			end
			seated_key_was_down = down
		else
			seated_cabin_veh = nil
			seated_cabin_spec = nil
			seated_key_was_down = false
		end
		UI.tick(step)
		return
	end

	-- On foot beside a stationary RV camper or standing on deck of a cabin yacht!
	seated_cabin_veh = nil
	seated_cabin_spec = nil
	seated_key_was_down = false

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
						local spd = ncall("ENTITY::GET_ENTITY_SPEED", "h->f32", vh) or 99.0
						if type(spd) == "number" and spd < 1.2 then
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
		local ptxt = if ns.kind == "rv" then I18n.t("rv_cabin") else I18n.t("yacht_cabin")
		local pk = ns.name .. ":" .. ptxt
		if vx and vy and vz and (foot_prompt_key ~= pk or (foot_prompt ~= nil and not foot_prompt:exists())) then
			clear_foot_prompt()
			if ok_gui and type(GameUI) == "table" and type(GameUI.prompt) == "function" then
				local okp, pr = pcall(GameUI.prompt, {
					text = ptxt,
					at = { x = vx, y = vy, z = vz + 1.2 },
					on_press = function()
						if exists(nv) then open_cabin_menu(nv, ns) end
					end,
				})
				if okp and pr ~= nil then foot_prompt = pr; foot_prompt_key = pk end
			end
		end
	else
		clear_foot_prompt()
	end
	UI.tick(step)
end)

vise.on_unload(function(reason: string)
	if reason == "shutdown" then return end
	clear_foot_prompt()
	G.ui_release("rv_cabin")
	if _cabin_hud ~= nil then pcall(function() _cabin_hud:remove() end) end
end)

vise.log("leonida_rv: loaded (4 sleepable RV campers + 9 cabin yachts)")
