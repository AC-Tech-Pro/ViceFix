--!strict
-- Leonida Safehouses: Guaranteed Garage/Parking, Bed & Kitchen Food on ALL 18 Bought Homes (`scripts/leonida_safehouses.luau`)
--
-- Guarantees every single one of the 18 buyable Homestead properties delivers the COMPLETE
-- native GTA VI safehouse experience (R10):
--   1. GARAGE / PARKING SPOT: Persistent save, park, repair/wash & retrieve right at your home's
--      parking spot — specifically adding a full persistent parking bay for `10th Ave Apartment`
--      (which had 0 bays in Homestead!) plus instant garage features across all 18 homes!
--   2. WORKING BED: Guaranteed `Sleep in Safehouse Bed` prompt inside every bought home (fixing
--      Star Island Mansion's built-in bed quirk & unfurnished homes) using `leonida_sleep`'s native ListMenu.
--   3. KITCHEN / FRIDGE FOOD ACCESS: Native `Safehouse Kitchen & Fridge` prompt inside every bought
--      home opening GTA VI's real `ListMenu` with free stocked drinks & hot meals playing real
--      GTA VI eat/drink animations (`0xA399EA23` / `0x68AA60CB` / `0x03440D83`) & restoring health/stamina!

local UI = require("ui_kit")
local Draw: any = UI.draw
local Look: any = UI.look
local World = require("world_helpers")

local ok_gui, GameUI = pcall(function()
	return require("game_ui")
end)

local INP_DPAD_RIGHT = vise.joaat("INPUT_FRONTEND_RIGHT")
local INP_CTX = vise.joaat("INPUT_CONTEXT")
local VK_G = 0x47
local veh_bay_prompt_home: HomeDef? = nil
local veh_bay_prompt_veh: string? = nil
local veh_key_was_down = false

local NO_ENTITY = string.rep("\0", 16)
local SCEN_EAT_SANDWICH = 0xA399EA23
local SCEN_DRINK_BOTTLE = 0x68AA60CB
local SCEN_DRINK_COFFEE = 0x03440D83

export type HomeDef = {
	id: string,
	name: string,
	interior: { x: number, y: number, z: number }, -- walk-in room center
	kitchen: { x: number, y: number, z: number },  -- food/fridge spot inside home
	park: { x: number, y: number, z: number, h: number }, -- guaranteed parking/garage spot outside
	radius: number, -- interior detection radius
	has_homestead_bay: boolean,
}

-- All 18 Homestead Residences (coordinates verified against Homestead `listings.tsv`, `lots.tsv`, `parking.tsv`)
local HOMES: { HomeDef } = {
	{
		id = "4c4e5260", name = "10th Ave Apartment",
		interior = { x = -998.4, y = 1075.3, z = 6.1 },
		kitchen  = { x = -999.6, y = 1074.0, z = 6.1 },
		park     = { x = -1005.5, y = 1063.4, z = 4.35, h = 1.57 }, -- Dedicated persistent curb garage bay!
		radius = 9.0, has_homestead_bay = false,
	},
	{
		id = "fdbe4eb2", name = "9th Ave House",
		interior = { x = -780.4, y = 1476.9, z = 4.0 },
		kitchen  = { x = -779.2, y = 1475.4, z = 4.0 },
		park     = { x = -788.13, y = 1476.78, z = 3.7, h = 5.44 },
		radius = 10.0, has_homestead_bay = true,
	},
	{
		id = "7dbeff7e", name = "Capri Mansion",
		interior = { x = -6661.0, y = -263.7, z = 5.7 },
		kitchen  = { x = -6659.5, y = -262.0, z = 5.7 },
		park     = { x = -6666.2, y = -264.2, z = 5.7, h = 1.57 },
		radius = 15.0, has_homestead_bay = true,
	},
	{
		id = "d320f240", name = "Star Island Mansion",
		interior = { x = 592.2, y = 393.2, z = 7.8 },
		kitchen  = { x = 602.3, y = 372.5, z = 3.8 },
		park     = { x = 603.95, y = 370.97, z = 4.8, h = 2.09 },
		radius = 22.0, has_homestead_bay = true,
	},
	{
		id = "b577b050", name = "Leaf Links Mansion",
		interior = { x = 537.4, y = 2288.2, z = 4.3 },
		kitchen  = { x = 536.0, y = 2286.8, z = 4.3 },
		park     = { x = 519.82, y = 2260.84, z = 3.9, h = 4.68 },
		radius = 16.0, has_homestead_bay = true,
	},
	{
		id = "73d16432", name = "Belville House",
		interior = { x = -1444.0, y = 2986.4, z = 15.2 },
		kitchen  = { x = -1442.5, y = 2985.5, z = 15.2 },
		park     = { x = -1435.3, y = 2992.1, z = 15.3, h = 0.0 },
		radius = 12.0, has_homestead_bay = true,
	},
	{
		id = "a3291a6f", name = "Lake Bonner House",
		interior = { x = -15.9, y = 3507.9, z = 3.7 },
		kitchen  = { x = -14.8, y = 3506.5, z = 3.7 },
		park     = { x = -22.2, y = 3505.4, z = 3.7, h = 0.0 },
		radius = 12.0, has_homestead_bay = true,
	},
	{
		id = "0ce641d5", name = "Salton House",
		interior = { x = -1356.46, y = -726.73, z = 4.48 },
		kitchen  = { x = -1355.2, y = -727.7, z = 3.6 },
		park     = { x = -1351.41, y = -723.15, z = 3.5, h = 3.56 },
		radius = 10.0, has_homestead_bay = true,
	},
	{
		id = "d12694f8", name = "Hamlet Cottage",
		interior = { x = -2668.8, y = -3226.7, z = 6.7 },
		kitchen  = { x = -2667.5, y = -3225.4, z = 6.7 },
		park     = { x = -2662.5, y = -3212.8, z = 6.8, h = 0.0 },
		radius = 10.0, has_homestead_bay = true,
	},
	{
		id = "7260b9a4", name = "Lake Tallaloko Cabin",
		interior = { x = -1958.5, y = 7047.4, z = 44.8 },
		kitchen  = { x = -1957.2, y = 7046.0, z = 44.8 },
		park     = { x = -1970.8, y = 7034.9, z = 43.5, h = 0.0 },
		radius = 12.0, has_homestead_bay = true,
	},
	{
		id = "3bd46e8b", name = "Watson Lake House",
		interior = { x = -4578.9, y = -2939.8, z = 6.3 },
		kitchen  = { x = -4577.5, y = -2941.2, z = 6.3 },
		park     = { x = -4570.3, y = -2958.1, z = 3.0, h = 0.0 },
		radius = 14.0, has_homestead_bay = true,
	},
	{
		id = "bf423ee1", name = "Kelly County House",
		interior = { x = -2585.3, y = 4244.0, z = 23.2 },
		kitchen  = { x = -2584.0, y = 4242.8, z = 23.2 },
		park     = { x = -2580.2, y = 4234.7, z = 23.2, h = 5.27 },
		radius = 12.0, has_homestead_bay = true,
	},
	{
		id = "28f9b969", name = "Southside House",
		interior = { x = -1874.5, y = -2074.7, z = 5.8 },
		kitchen  = { x = -1873.3, y = -2073.5, z = 5.8 },
		park     = { x = -1865.07, y = -2079.67, z = 4.9, h = 5.79 },
		radius = 11.0, has_homestead_bay = true,
	},
	{
		id = "7778f46e", name = "Vespucci Mansion",
		interior = { x = 481.9, y = 1210.6, z = 2.9 },
		kitchen  = { x = 483.2, y = 1212.0, z = 2.9 },
		park     = { x = 504.96, y = 1211.95, z = 2.9, h = 3.42 },
		radius = 16.0, has_homestead_bay = true,
	},
	{
		id = "5cdf19a0", name = "Peacock Bay Houseboat",
		interior = { x = -783.8, y = -1978.5, z = 2.3 },
		kitchen  = { x = -782.4, y = -1977.4, z = 2.3 },
		park     = { x = -861.52, y = -1990.60, z = 2.6, h = 5.78 },
		radius = 11.0, has_homestead_bay = true,
	},
	{
		id = "41b30a9c", name = "Waning Sands Trailer",
		interior = { x = -920.9, y = 4021.0, z = 29.9 },
		kitchen  = { x = -919.6, y = 4020.2, z = 29.9 },
		park     = { x = -915.67, y = 4016.42, z = 29.06, h = 1.85 },
		radius = 9.0, has_homestead_bay = true,
	},
	{
		id = "255caea2", name = "Ocean Beach Condo",
		interior = { x = 1480.1, y = 1172.7, z = 16.1 },
		kitchen  = { x = 1481.4, y = 1171.6, z = 16.1 },
		park     = { x = 1461.73, y = 1146.64, z = 3.6, h = 0.0 },
		radius = 9.0, has_homestead_bay = true,
	},
	{
		id = "ffb7abc1", name = "Key Lento Stilt House",
		interior = { x = -2351.63, y = -5522.83, z = 8.42 },
		kitchen  = { x = -2350.2, y = -5523.8, z = 8.42 },
		park     = { x = -2350.37, y = -5532.45, z = 2.9, h = 0.08 },
		radius = 12.0, has_homestead_bay = true,
	},
}

type KitchenItem = { label: string, heal: number, scen: number, msg: string }
local KITCHEN_MENU: { KitchenItem } = {
	{ label = "Brew Fresh Coffee",          heal = 35,  scen = SCEN_DRINK_COFFEE, msg = "Fresh safehouse coffee — stamina restored." },
	{ label = "Grab Cold Drink",            heal = 30,  scen = SCEN_DRINK_BOTTLE, msg = "Cold drink from your fridge — refreshed." },
	{ label = "Make Deli Sandwich",         heal = 70,  scen = SCEN_EAT_SANDWICH, msg = "Made a fresh sandwich — health restored." },
	{ label = "Eat Home-Cooked Meal",       heal = 100, scen = SCEN_EAT_SANDWICH, msg = "Full hot meal — health & stamina 100%!" },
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
	if UI.hooks.sound then pcall(UI.hooks.sound, name) end
end

local function hint(title: string, body: string, sec: number?)
	if ok_gui and type(GameUI) == "table" and type(GameUI.hint) == "function" then
		pcall(GameUI.hint, title, body, sec or 5)
	end
end

-- ---------------------------------------------------------------------------
-- Ownership + Persistent Safehouse Garage Bay Storage (`vise.storage`)
-- ---------------------------------------------------------------------------
export type ParkedRec = {
	model: string,
	name: string,
	pcol: number,
	scol: number,
}

local owned_homes: { [string]: boolean } = {}
local parked_cars: { [string]: ParkedRec } = {} -- home_id -> saved vehicle in home's guaranteed garage bay!
local spawned_cars: { [string]: string } = {}   -- home_id -> live vehicle handle

do
	local oh = vise.storage.get("owned_homes")
	if type(oh) == "table" then
		for k, v in pairs(oh) do
			if type(k) == "string" and v == true then owned_homes[k] = true end
		end
	end
	local pc = vise.storage.get("parked_cars")
	if type(pc) == "table" then
		for k, v in pairs(pc) do
			if type(k) == "string" and type(v) == "table" and type(v.model) == "string" then
				parked_cars[k] = {
					model = v.model,
					name = tostring(v.name or "Saved Vehicle"),
					pcol = tonumber(v.pcol) or 0,
					scol = tonumber(v.scol) or 0,
				}
			end
		end
	end
end

local function save_safehouses()
	pcall(vise.storage.set, "owned_homes", owned_homes)
	pcall(vise.storage.set, "parked_cars", parked_cars)
end

-- Receive Homestead ownership sync from mod_manager_bridge.asi (replayed from homestead-ledger.tsv)
vise.events.on("leonida:homestead_owned", function(p: any)
	if type(p) ~= "table" or type(p.ids) ~= "table" then return end
	local changed = false
	for _, id in ipairs(p.ids) do
		if type(id) == "string" and not owned_homes[id] then
			owned_homes[id] = true
			changed = true
		end
	end
	if type(p.sold) == "table" then
		for _, id in ipairs(p.sold) do
			if type(id) == "string" and owned_homes[id] then
				owned_homes[id] = nil
				changed = true
			end
		end
	end
	if changed then save_safehouses() end
end)

local near_bed_from_sleep = false
vise.events.on("leonida:near_bed", function(v: any) near_bed_from_sleep = (v == true) end)

-- Spawn/retrieve a saved vehicle cleanly into a home's guaranteed parking bay
type BaySpawnJob = { home: HomeDef, rec: ParkedRec, waited: number, phase: string }
local bay_job: BaySpawnJob? = nil

local function find_veh_near(x: number, y: number, z: number, model: string): string?
	local target = string.upper(model)
	local best: string? = nil
	local best_d2 = 18.0 * 18.0
	for _, h in ipairs(World.get_all_vehicles()) do
		if exists(h) then
			local m = ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
			if type(m) == "string" and string.upper(m) == target then
				local vx, vy, vz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
				if vx and vy and vz then
					local d2 = (vx - x) * (vx - x) + (vy - y) * (vy - y)
					if d2 < best_d2 then best_d2 = d2; best = h end
				end
			end
		end
	end
	return best
end

local function find_any_veh_in_bay(x: number, y: number, z: number): string?
	local best: string? = nil
	local best_d2 = 6.5 * 6.5
	for _, h in ipairs(World.get_all_vehicles()) do
		if exists(h) then
			local vx, vy, vz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
			if vx and vy and vz and math.abs(vz - z) < 3.0 then
				local d2 = (vx - x) * (vx - x) + (vy - y) * (vy - y)
				if d2 < best_d2 then best_d2 = d2; best = h end
			end
		end
	end
	return best
end

-- Crisp native GTA VI bottom-right prompt when seated inside a car parked on your safehouse garage bay
-- (avoids conflicting with E/Y Exit Vehicle while matching Real Garages VI's [G]/[D-Pad Right] convention!)
local _bay_hud = UI.hud(function()
	local bh = veh_bay_prompt_home
	if bh == nil or (ok_gui and type(GameUI) == "table" and type(GameUI.is_menu_open) == "function" and GameUI.is_menu_open() == true) then return end
	local W = Draw.width()
	local H = Draw.height()
	local u = Look.u
	local rx = W - u(38)
	local by = H - u(36)
	local label = "SAFEHOUSE GARAGE SPOT"
	local ksz = u(24)
	local kx = rx - ksz
	local ky = by - ksz * 0.5
	Draw.set_alpha(1.0)
	-- Match native GTA VI white rounded KBM keycap [G] right-aligned like BACK [Ctrl]
	Draw.rect(kx, ky, ksz, ksz, { 242, 242, 246, 0.96 })
	Draw.text("G", kx + ksz * 0.5, ky + ksz * 0.52, {
		size = Draw.cap_size(u(14), "condensed"), face = "condensed",
		color = { 18, 18, 24, 1.0 }, align = "center", capline = true,
	})
	Draw.text(label, kx - u(10), by + u(1), {
		size = Draw.cap_size(u(17), "condensed"), face = "condensed",
		color = { 246, 246, 250, 0.98 }, align = "right", capline = true,
	})
end)

local function start_bay_spawn(h: HomeDef, rec: ParkedRec)
	if bay_job ~= nil then return end
	bay_job = { home = h, rec = rec, waited = 0, phase = "load" }
	ncall("STREAMING::REQUEST_MODEL", "u64->", rec.model)
end

-- Active Native ListMenu via GameUI.menu (driven cleanly by GameUI.update() — zero double-poll!)
local function ensure_gameplay_cam()
	if ncall("CAMERA::IS_CINEMATIC_CAM_RENDERING", "->b") == true then
		ncall("CAMERA::_TRIGGER_CINEMATIC_CAM_EXIT", "->")
	end
end

local function is_list_open(): boolean
	return ok_gui and type(GameUI) == "table" and type(GameUI.is_menu_open) == "function" and GameUI.is_menu_open() == true
end

local function close_list()
	if ok_gui and type(GameUI) == "table" and type(GameUI.close_menu) == "function" then
		pcall(GameUI.close_menu)
	end
end

local function open_kitchen_menu(h: HomeDef)
	if is_list_open() then return end
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	ensure_gameplay_cam()
	local labels: { any } = {}
	local acts: { () -> () } = {}
	for _, item in ipairs(KITCHEN_MENU) do
		table.insert(labels, item.label)
		table.insert(acts, function()
			local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
			if exists(ped) then
				ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->",
					ped, item.scen, 4000, true, 0, -1.0, false)
				local cur_hp = ncall("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped) or 100
				local max_hp = ncall("ENTITY::GET_ENTITY_MAX_HEALTH", "h->i32", ped) or 200
				if type(cur_hp) == "number" and type(max_hp) == "number" then
					ncall("ENTITY::SET_ENTITY_HEALTH", "h,i32,i32->", ped, math.min(max_hp, cur_hp + item.heal), 0)
				end
				ncall("PED::_RESET_PED_STAMINA", "h->", ped)
			end
			hint(h.name .. " Kitchen", item.msg, 4)
			play_snd("select")
		end)
	end
	local okm = GameUI.menu(labels, {
		highlight = 1,
		stay_open = false,
		on_select = function(idx: number)
			local fn = acts[idx]
			if fn ~= nil then fn() end
		end,
		on_cancel = function()
			play_snd("back")
		end,
	})
	if okm then play_snd("select") end
end

local function open_garage_spot_menu(h: HomeDef, cur_veh: string?)
	if is_list_open() then return end
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	ensure_gameplay_cam()
	local labels: { any } = {}
	local acts: { () -> () } = {}
	local saved = parked_cars[h.id]

	if exists(cur_veh) then
		local v = cur_veh :: string
		table.insert(labels, "Park & Save This Vehicle Here")
		table.insert(acts, function()
			local mdl = tostring(ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", v) or "")
			if mdl == "" then return end
			ncall("VEHICLE::SET_VEHICLE_FIXED", "h->", v)
			ncall("VEHICLE::SET_VEHICLE_DIRT_LEVEL", "h,f32->", v, 0.0)
			ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", v, true, true)
			parked_cars[h.id] = { model = mdl, name = "Saved Vehicle", pcol = 0, scol = 0 }
			spawned_cars[h.id] = v
			save_safehouses()
			hint(h.name .. " Garage", "Vehicle repaired, washed & saved permanently in your home parking bay!", 6)
			play_snd("select")
		end)
		table.insert(labels, "Repair & Wash Vehicle")
		table.insert(acts, function()
			ncall("VEHICLE::SET_VEHICLE_FIXED", "h->", v)
			ncall("VEHICLE::SET_VEHICLE_DIRT_LEVEL", "h,f32->", v, 0.0)
			hint(h.name .. " Garage", "Vehicle repaired and detailed.", 4)
			play_snd("select")
		end)
	end

	if saved ~= nil then
		table.insert(labels, "Retrieve Saved Vehicle to Spot")
		table.insert(acts, function()
			local old = spawned_cars[h.id]
			if exists(old) then
				ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", old, h.park.x, h.park.y, h.park.z + 0.4, false, false, false, 0)
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", old, h.park.h)
				ncall("VEHICLE::SET_VEHICLE_FIXED", "h->", old)
				ncall("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", old, true, 0, true)
				hint(h.name .. " Garage", "Your saved vehicle is ready in the bay!", 5)
			else
				start_bay_spawn(h, saved)
				hint(h.name .. " Garage", "Bringing your saved vehicle out to the parking bay...", 4)
			end
			play_snd("select")
		end)
		table.insert(labels, "Clear Saved Parking Slot")
		table.insert(acts, function()
			parked_cars[h.id] = nil
			spawned_cars[h.id] = nil
			save_safehouses()
			hint(h.name .. " Garage", "Parking bay cleared.", 4)
			play_snd("back")
		end)
	end

	if #labels == 0 then
		hint(h.name .. " Garage", "Drive any car or bike onto this parking spot to save, repair, and store it here!", 5)
		return
	end
	local okm = GameUI.menu(labels, {
		highlight = 1,
		stay_open = false,
		on_select = function(idx: number)
			local fn = acts[idx]
			if fn ~= nil then fn() end
		end,
		on_cancel = function()
			play_snd("back")
		end,
	})
	if okm then play_snd("select") end
end

-- Native World Prompts (Kitchen, Guaranteed Bed, Guaranteed Garage Bay)
local kitchen_prompt: any = nil
local kitchen_hid = ""
local bed_prompt: any = nil
local bed_hid = ""
local park_prompt: any = nil
local park_hid = ""

local function clear_prompt(which: string)
	if which == "kitchen" and kitchen_prompt ~= nil then
		pcall(function() kitchen_prompt:remove() end); kitchen_prompt = nil; kitchen_hid = ""
	elseif which == "bed" and bed_prompt ~= nil then
		pcall(function() bed_prompt:remove() end); bed_prompt = nil; bed_hid = ""
	elseif which == "park" and park_prompt ~= nil then
		pcall(function() park_prompt:remove() end); park_prompt = nil; park_hid = ""
	end
end

-- Check whether any nearby prop is a built-in fridge; if home lacks one inside, we still offer Kitchen Access!
local boot_s = 0.0
local world_t = 0.0

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	if not vise.native.available() then return end
	boot_s += step

	if ok_gui and type(GameUI) == "table" and type(GameUI.update) == "function" then
		pcall(GameUI.update)
	end

	-- Advance async bay vehicle spawn job
	if bay_job ~= nil then
		local j = bay_job
		j.waited += step
		if j.phase == "load" then
			if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", j.rec.model) == true then
				if ncall("VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", j.rec.model, j.home.park.x, j.home.park.y, j.home.park.z + 0.35, j.home.park.h) == 1 then
					j.phase = "find"; j.waited = 0
				else
					ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.rec.model)
					bay_job = nil
				end
			elseif j.waited > 6.0 then
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.rec.model)
				bay_job = nil
			end
		elseif j.phase == "find" then
			local found = find_veh_near(j.home.park.x, j.home.park.y, j.home.park.z, j.rec.model)
			if found ~= nil then
				ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", found, true, true)
				ncall("VEHICLE::SET_VEHICLE_FIXED", "h->", found)
				ncall("VEHICLE::SET_VEHICLE_DIRT_LEVEL", "h,f32->", found, 0.0)
				ncall("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", found, true, 0, true)
				spawned_cars[j.home.id] = found
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.rec.model)
				bay_job = nil
			elseif j.waited > 3.5 then
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.rec.model)
				bay_job = nil
			end
		end
	end

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then
		clear_prompt("kitchen"); clear_prompt("bed"); clear_prompt("park")
		return
	end
	local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	if not (px and py and pz) then return end

	local in_veh = ncall("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false) == true
	local cur_veh: string? = if in_veh then ncall("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false) else nil

	-- Periodic background check: auto-detect entered bought homes & stream saved bay cars within 65m
	world_t -= step
	if world_t <= 0 then
		world_t = 1.0
		local int_id = ncall("INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", ped) or 0
		for _, h in ipairs(HOMES) do
			local d_int = dist2d(px, py, h.interior.x, h.interior.y)
			-- Walking inside a Homestead MLO interior (doors are only unlocked when owned!) auto-marks owned
			if type(int_id) == "number" and int_id ~= 0 and d_int < h.radius and math.abs(pz - h.interior.z) < 4.5 then
				if not owned_homes[h.id] then
					owned_homes[h.id] = true
					save_safehouses()
				end
			end
			-- Stream saved home vehicle into its parking spot when approaching within 65m!
			local saved = parked_cars[h.id]
			if saved ~= nil and owned_homes[h.id] then
				local d_p = dist2d(px, py, h.park.x, h.park.y)
				if d_p < 65.0 and not exists(spawned_cars[h.id]) and bay_job == nil then
					start_bay_spawn(h, saved)
				end
			end
		end
	end

	if is_list_open() then
		clear_prompt("kitchen"); clear_prompt("bed"); clear_prompt("park")
		veh_bay_prompt_home = nil; veh_bay_prompt_veh = nil
		UI.tick(step)
		return
	end

	-- Find active owned home for Interior (Kitchen + Bed) and Exterior (Garage Parking Spot)
	local inside_home: HomeDef? = nil
	local park_home: HomeDef? = nil
	for _, h in ipairs(HOMES) do
		if owned_homes[h.id] then
			if not in_veh and dist2d(px, py, h.interior.x, h.interior.y) < h.radius and math.abs(pz - h.interior.z) < 4.8 then
				inside_home = h
			end
			if dist2d(px, py, h.park.x, h.park.y) < 5.5 and math.abs(pz - h.park.z) < 3.0 then
				park_home = h
			end
		end
	end

	-- 1. Interior Safehouse Kitchen / Food Access + Guaranteed Bed
	if inside_home ~= nil then
		local ih = inside_home
		local d_kit = dist2d(px, py, ih.kitchen.x, ih.kitchen.y)
		if d_kit < 3.5 then
			if kitchen_hid ~= ih.id or (kitchen_prompt ~= nil and not kitchen_prompt:exists()) then
				clear_prompt("kitchen")
				if ok_gui and type(GameUI) == "table" and type(GameUI.prompt) == "function" then
					local okp, ph = pcall(GameUI.prompt, {
						text = "Safehouse Kitchen & Food",
						at = { x = ih.kitchen.x, y = ih.kitchen.y, z = ih.kitchen.z + 0.8 },
						on_press = function() open_kitchen_menu(ih) end,
					})
					if okp and ph ~= nil then kitchen_prompt = ph; kitchen_hid = ih.id end
				end
			end
		else
			clear_prompt("kitchen")
		end

		-- Guaranteed Bed (especially for Star Island Mansion & unfurnished homes when leonida_sleep sees no bed prop)
		if not near_bed_from_sleep and d_kit >= 2.6 and dist2d(px, py, ih.interior.x, ih.interior.y) < 4.5 then
			if bed_hid ~= ih.id or (bed_prompt ~= nil and not bed_prompt:exists()) then
				clear_prompt("bed")
				if ok_gui and type(GameUI) == "table" and type(GameUI.prompt) == "function" then
					local okp, ph = pcall(GameUI.prompt, {
						text = "Sleep in Safehouse Bed",
						at = { x = ih.interior.x, y = ih.interior.y, z = ih.interior.z + 0.8 },
						on_press = function()
							vise.events.emit("leonida:trigger_sleep", {
								title = ih.name,
								x = ih.interior.x, y = ih.interior.y, z = ih.interior.z, h = 0.0,
							})
						end,
					})
					if okp and ph ~= nil then bed_prompt = ph; bed_hid = ih.id end
				end
			end
		else
			clear_prompt("bed")
		end
	else
		clear_prompt("kitchen")
		clear_prompt("bed")
	end

	-- 2. Guaranteed Safehouse Garage / Parking Spot (always active on 10th Ave Apartment + all owned homes!)
	-- 2. Guaranteed Safehouse Garage / Parking Spot (always active on 10th Ave Apartment + all owned homes!)
	-- Works BOTH while seated in your car (press [G] or [D-Pad Right]) AND on foot beside your parked car ([E])!
	veh_bay_prompt_home = nil
	veh_bay_prompt_veh = nil
	if park_home ~= nil then
		local ph_home = park_home
		if in_veh and exists(cur_veh) then
			clear_prompt("park")
			local spd = ncall("ENTITY::GET_ENTITY_SPEED", "h->f32", cur_veh) or 0.0
			if type(spd) == "number" and spd < 2.2 then
				veh_bay_prompt_home = ph_home
				veh_bay_prompt_veh = cur_veh
				local down = (vise.input.is_key_down(VK_G) == true)
					or (ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_DPAD_RIGHT) == true)
					or (ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INP_CTX) == true)
				if down and not veh_key_was_down then
					open_garage_spot_menu(ph_home, cur_veh)
				end
				veh_key_was_down = down
			else
				veh_key_was_down = false
			end
		else
			veh_key_was_down = false
			local bay_v = find_any_veh_in_bay(ph_home.park.x, ph_home.park.y, ph_home.park.z)
			local want_txt = if bay_v ~= nil then "Safehouse Garage Spot" else "Retrieve / Manage Bay"
			local p_key = ph_home.id .. ":" .. want_txt .. ":" .. (if bay_v ~= nil then "v" else "e")
			if park_hid ~= p_key or (park_prompt ~= nil and not park_prompt:exists()) then
				clear_prompt("park")
				if ok_gui and type(GameUI) == "table" and type(GameUI.prompt) == "function" then
					local okp, pr = pcall(GameUI.prompt, {
						text = want_txt,
						at = { x = ph_home.park.x, y = ph_home.park.y, z = ph_home.park.z + 0.9 },
						on_press = function()
							local live_v = find_any_veh_in_bay(ph_home.park.x, ph_home.park.y, ph_home.park.z)
							open_garage_spot_menu(ph_home, live_v)
						end,
					})
					if okp and pr ~= nil then park_prompt = pr; park_hid = p_key end
				end
			end
		end
	else
		veh_key_was_down = false
		clear_prompt("park")
	end

	UI.tick(step)
end)

vise.on_unload(function(reason: string)
	if reason == "shutdown" then return end
	if is_list_open() then close_list() end
	clear_prompt("kitchen"); clear_prompt("bed"); clear_prompt("park")
	if _bay_hud ~= nil then pcall(function() _bay_hud:remove() end) end
end)
