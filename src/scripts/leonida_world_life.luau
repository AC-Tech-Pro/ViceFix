--!strict
-- Leonida World Life: Tallaloko Lakeside Resort VIP Membership (`scripts/leonida_world_life.luau`)
--
-- Adds the $100,000 lifetime membership at Tallaloko Lakeside Resort in Mount Kalaga:
--   * Living GTA VI resort concierge (`Elena Morales`) with native Focus (`LT`/`RMB`) & stock-aligned map icon
--   * $100,000 Lifetime VIP Pass -> complimentary lakeside cabin rest, dining & refreshments, boat/vehicle
--     valet wash & repair, and unlocks the `Resort VIP` ViceFix career achievement (ID 108)!

local UI = require("ui_kit")
local NpcDirector = require("npc_director")
local Icons = require("leonida_icons")
local Talk = require("leonida_npc_talk")
local Dialogue = require("leonida_dialogue")
local Focus = require("leonida_npc_focus")
local G = require("leonida_ui")

local ok_gui, GameUI = pcall(function()
	return require("game_ui")
end)

local NO_ENTITY = string.rep("\0", 16)
local BUCKME = 0x545AA73A
local WALLET = 0x96F2DE61
local MEMBERSHIP_PRICE = 100000
local SCEN_DRINK_COFFEE = 0x03440D83
local SCEN_EAT_SANDWICH = 0xA399EA23

local RESORT = {
	id = "tallaloko_resort",
	name = "Tallaloko Lakeside Resort",
	npc_name = "Claire Bennett",
	npc_model = "0x1822623CB24EA25D", -- vise-validate: model-hash (s_f_x_aa_shopkeeperjewelryhigh_00)
	npc_scenario = 0x671519D0, -- stand_tablet
	voice_pack = "luxury_realty",
	x = -1944.50, y = 7043.20, z = 44.30, h = 2.65,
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
	if get_money(BUCKME) >= amount then
		ncall("VISE::_ADD_CASH", "u32,i64->i64", BUCKME, -amount)
		return true
	end
	if get_money(WALLET) >= amount then
		ncall("VISE::_ADD_CASH", "u32,i64->i64", WALLET, -amount)
		return true
	end
	return false
end

local is_member = false
do
	local m = vise.storage.get("tallaloko_vip")
	if type(m) == "boolean" then is_member = m end
end

local function set_member(v: boolean)
	is_member = v
	pcall(vise.storage.set, "tallaloko_vip", v)
	pcall(vise.events.emit, "leonida:resort_member", { active = v })
end

local npc_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })
local npc_handle: string? = nil
local npc_spawned = false
local resort_blip: any = nil

local function open_resort_menu()
	if G.is_other_ui_active("resort_menu") then return end
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	if not G.ui_acquire("resort_menu", "list") then return end

	local labels: { any } = {}
	local acts: { () -> () } = {}

	if not is_member then
		table.insert(labels, "Purchase Lifetime VIP Membership ($100,000)")
		table.insert(acts, function()
			if charge_money(MEMBERSHIP_PRICE) then
				set_member(true)
				Talk.speak(npc_handle, RESORT.npc_name, RESORT.voice_pack, "buy",
					"Welcome to Tallaloko Lakeside Resort! Your lifetime VIP keycard covers dining, cabins, and valet service.", 4800)
				play_snd("select")
			else
				Talk.speak(npc_handle, RESORT.npc_name, RESORT.voice_pack, "greet",
					"Membership is $100,000 lifetime — come back anytime once you have the balance on BuckMe.", 3800)
				play_snd("back")
			end
		end)
	else
		table.insert(labels, "Rest in VIP Lakeside Lodge Suite")
		table.insert(acts, function()
			vise.events.emit("leonida:trigger_sleep", {
				title = "Tallaloko VIP Suite",
				x = RESORT.x, y = RESORT.y, z = RESORT.z, h = RESORT.h,
			})
		end)
		table.insert(labels, "Complimentary Mountain Bistro Meal")
		table.insert(acts, function()
			local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
			if exists(ped) then
				ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->",
					ped, SCEN_EAT_SANDWICH, 4000, true, 0, -1.0, false)
				G.start_bar_refill(100, true, 1.3)
			end
			play_snd("select")
		end)
		table.insert(labels, "Complimentary Espresso & Refreshments")
		table.insert(acts, function()
			local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
			if exists(ped) then
				ncall("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->",
					ped, SCEN_DRINK_COFFEE, 3800, true, 0, -1.0, false)
				G.start_bar_refill(55, true, 1.1)
			end
			play_snd("select")
		end)
		table.insert(labels, "Valet Wash & Repair Nearest Vehicle")
		table.insert(acts, function()
			local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
			if exists(ped) then
				local lv = ncall("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, true)
				if exists(lv) then
					ncall("VEHICLE::SET_VEHICLE_FIXED", "h->", lv)
					ncall("VEHICLE::SET_VEHICLE_DIRT_LEVEL", "h,f32->", lv, 0.0)
				end
			end
			play_snd("select")
		end)
	end

	local okm = GameUI.menu(labels, {
		highlight = 1,
		stay_open = false,
		on_select = function(idx: number)
			G.ui_release("resort_menu")
			local fn = acts[idx]
			if fn ~= nil then fn() end
		end,
		on_cancel = function()
			G.ui_release("resort_menu")
			play_snd("back")
		end,
	})
	if okm then play_snd("select") else G.ui_release("resort_menu") end
end

local function register_concierge_focus(ped: string)
	Focus.register({
		id = "tallaloko_concierge",
		entity = ped,
		name = RESORT.npc_name,
		role = RESORT.name,
		max_dist = 7.5,
		is_animal = false,
		actions = function()
			return {
				{
					label = if is_member then "VIP Resort Services" else "Tallaloko VIP Membership ($100k)",
					on_press = function() open_resort_menu() end,
				},
				{
					label = "Talk to " .. RESORT.npc_name,
					on_press = function()
						local ch = ncall("CLOCK::GET_CLOCK_HOURS", "->i32") or 12
						local rain = (ncall("MISC::GET_RAIN_LEVEL", "->f32") or 0) > 0.15
						local story = Dialogue.next_story(RESORT.id, {
							protagonist = Talk.get_protagonist(),
							hour = ch,
							raining = rain,
						})
						Talk.play_conversation(ped, RESORT.npc_name, RESORT.voice_pack, story)
					end,
				},
			}
		end,
	})
end

local boot_s = 0.0
local emitted_init = false

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	if not vise.native.available() then return end
	boot_s += step

	if ok_gui and type(GameUI) == "table" and type(GameUI.update) == "function" then
		pcall(GameUI.update)
	end
	G.tick_bar_refill(step)
	npc_cast:tick(step)
	Talk.tick(step)

	if boot_s > 4.5 and resort_blip == nil then
		resort_blip = Icons.add_blip("resort", RESORT.x, RESORT.y, RESORT.z, RESORT.name)
	end
	if not emitted_init and boot_s > 5.0 then
		emitted_init = true
		if is_member then pcall(vise.events.emit, "leonida:resort_member", { active = true }) end
	end

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end
	local px, py = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
	if not (px and py) then return end

	local d = dist2d(px, py, RESORT.x, RESORT.y)
	if d < 65.0 then
		Talk.ensure_venue_props("tallaloko_resort", "exec_pavilion", RESORT.x, RESORT.y, RESORT.z, RESORT.h)
		if not npc_spawned then
			npc_spawned = true
			npc_cast:spawn_async({
				model = RESORT.npc_model, x = RESORT.x, y = RESORT.y, z = RESORT.z, heading = RESORT.h,
				snap_ground = true, invincible = true, block_non_temp_events = true,
				mission_entity = true, behavior = "none", tag = "tallaloko_concierge",
			}, function(p2)
				if p2 ~= nil and exists(p2) then
					npc_handle = p2
					Talk.setup_living_npc(p2, RESORT.npc_scenario, RESORT.h)
					register_concierge_focus(p2)
				else
					npc_spawned = false
				end
			end)
		elseif npc_handle ~= nil then
			if not exists(npc_handle) then
				Focus.unregister("tallaloko_concierge")
				npc_handle = nil
				npc_spawned = false
			else
				Talk.maintain_living_npc(npc_handle, RESORT.x, RESORT.y, RESORT.z, RESORT.h, RESORT.npc_scenario)
			end
		end
	elseif d > 105.0 and npc_spawned then
		Focus.unregister("tallaloko_concierge")
		npc_cast:cleanup("tallaloko_concierge")
		npc_handle = nil
		npc_spawned = false
		Talk.release_venue_props("tallaloko_resort")
	end

	Focus.tick(step, G.is_other_ui_active("resort_menu"))
end)

vise.on_unload(function(reason: string)
	if reason == "shutdown" then return end
	pcall(Focus.unregister, "tallaloko_concierge")
	pcall(Talk.release_venue_props, "tallaloko_resort")
	if resort_blip ~= nil then Icons.remove_blip(resort_blip); resort_blip = nil end
	pcall(function() npc_cast:cleanup() end)
	G.ui_release("resort_menu")
end)

vise.log("leonida_world_life: loaded (Tallaloko Lakeside Resort $100k VIP Membership)")
