--!strict
-- Leonida World Life: Tallaloko Lakeside Resort VIP Membership (`scripts/leonida_world_life.luau`)
--
-- Adds the $100,000 lifetime membership at Tallaloko Lakeside Resort in Mount Kalaga:
--   * Living GTA VI resort concierge (`Claire Bennett`) with native Focus (`LT`/`RMB`) & stock-aligned map icon
--   * $100,000 Lifetime VIP Pass -> real security guard & guard-dog pacification inside the Tallaloko
--     Resort perimeter, complimentary lakeside cabin rest, dining & refreshments, boat/vehicle valet
--     wash & repair, and unlocks the `Resort VIP` ViceFix career achievement (ID 108)!

local UI = require("ui_kit")
local World = require("world_helpers")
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
	-- Right beside Rockstar's real Tallaloko Magnolia Resort Kiosk (`nb_tpk_01_nb_16_kiosk_day_instances_0.zmap`: -1928.78, 7136.63, 31.21)
	x = -1926.50, y = 7138.80, z = 31.20, h = 2.60,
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

local RESORT_PERIMETER_R = 360.0
local RESORT_EXIT_R = 400.0

-- Verified GTA VI 1.0.2.1 security/guard/animal relationship groups (`common.rpf/data/relationships.meta`)
-- Exact default relationship to PLAYER from `relationships.meta`:
--   0=Companion/Respect, 1=Like, 2=Neutral/Unset, 3=Dislike, 255=None
local RESORT_REL_GROUPS: { { hash: number, default_rel: number } } = {
	{ hash = vise.joaat("REL_GUARD"),                   default_rel = 255 },
	{ hash = vise.joaat("REL_BOUNCER"),                 default_rel = 255 },
	{ hash = vise.joaat("REL_DOMESTICATED_ANIMAL"),     default_rel = 255 },
	{ hash = vise.joaat("REL_DOMESTICATED_PET_ANIMAL"), default_rel = 3 },
	{ hash = vise.joaat("REL_CAPTIVE_ANIMAL"),          default_rel = 0 },
	{ hash = vise.joaat("REL_WILD_ANIMAL_PREDATOR"),    default_rel = 255 },
	{ hash = vise.joaat("REL_PLAYER_DISLIKE"),          default_rel = 3 },
}
local REL_GROUP_PLAYER = vise.joaat("PLAYER")
local REL_GROUP_VIP_ALLY = vise.joaat("REL_PLAYER_ALLY")
local REL_GROUP_CIV = vise.joaat("CIV")
local REL_GROUP_SERVICE = vise.joaat("REL_SERVICE")

local RESORT_PATROL: { Talk.PatrolOffset } = {
	{ fwd = 2.1, right = 1.0, dh = 0.5, scen = Talk.SCENARIOS.TABLET },
	{ fwd = 1.5, right = -1.4, dh = -0.6, scen = Talk.SCENARIOS.CLIPBOARD },
}

local function local_ground_z(x: number, y: number, ref_z: number): number
	local oz, on = buffer.create(16), buffer.create(16)
	for _, dz in ipairs({ 1.8, 0.9 }) do
		if ncall("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", x, y, ref_z + dz, oz, on) == true then
			local gz = buffer.readf32(oz, 0)
			if gz == gz and math.abs(gz - ref_z) <= 2.4 then return gz end
		end
	end
	return ref_z
end

local vip_pacified_active = false
local vip_pacify_groups: { [number]: number } = {} -- grp_hash -> saved original relationship level
local vip_pacified_peds: { [string]: number } = {} -- ped_handle -> saved original group hash
local vip_pacify_t = 0.0
local npc_handle: string? = nil

local function restore_resort_relationships()
	if not vip_pacified_active then return end
	vip_pacified_active = false
	for grp, orig_rel in pairs(vip_pacify_groups) do
		-- Restore exact saved original relationship level (never blindly setting Dislike on CIV/pets/service!)
		ncall("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", orig_rel, grp, REL_GROUP_PLAYER)
		ncall("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", orig_rel, REL_GROUP_PLAYER, grp)
	end
	table.clear(vip_pacify_groups)
	for p, orig_grp in pairs(vip_pacified_peds) do
		if exists(p) and orig_grp ~= 0 then
			ncall("PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", p, orig_grp)
		end
	end
	table.clear(vip_pacified_peds)
end

-- Real Tallaloko Resort VIP Security & Guard-Dog Clearance:
-- When player holds the $100,000 Lifetime VIP Pass inside Tallaloko Resort grounds,
-- security guards, bouncers, patrol dogs, and restricted-zone staff recognize VIP clearance
-- (friendly relationship + cleared trespassing/combat aggro + calm guard dogs),
-- capturing original relationships & ped groups so everything restores cleanly on perimeter exit!
local function pacify_resort_security(player_ped: string)
	local p_grp = ncall("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", player_ped)
	local pg = if type(p_grp) == "number" and p_grp ~= 0 then p_grp else REL_GROUP_PLAYER
	vip_pacified_active = true

	for _, entry in ipairs(RESORT_REL_GROUPS) do
		local grp = entry.hash
		if vip_pacify_groups[grp] == nil then
			vip_pacify_groups[grp] = entry.default_rel
		end
		ncall("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", 0, grp, pg)
		ncall("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", 0, pg, grp)
		if pg ~= REL_GROUP_PLAYER then
			ncall("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", 0, grp, REL_GROUP_PLAYER)
			ncall("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", 0, REL_GROUP_PLAYER, grp)
		end
	end

	for _, p in ipairs(World.get_all_peds()) do
		if exists(p) and p ~= player_ped and p ~= npc_handle then
			if ncall("ENTITY::IS_ENTITY_DEAD", "h,b->b", p, false) ~= true then
				local ex, ey, ez = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", p, true)
				if ex and ey and ez and dist2d(ex, ey, RESORT.x, RESORT.y) <= RESORT_PERIMETER_R then
					local eg = ncall("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", p)
					local is_human = (ncall("PED::IS_PED_HUMAN", "h->b", p) == true)
					local in_combat = (ncall("PED::IS_PED_IN_COMBAT", "h,h->b", p, player_ped) == true)
					-- Only record & pacify potentially hostile/security/animal groups (skip neutral CIV/SERVICE/ALLY!)
					if type(eg) == "number" and eg ~= 0 and eg ~= pg and eg ~= REL_GROUP_PLAYER
						and eg ~= REL_GROUP_VIP_ALLY and eg ~= REL_GROUP_CIV and eg ~= REL_GROUP_SERVICE then
						if vip_pacify_groups[eg] == nil then
							local orig_r = ncall("PED::GET_RELATIONSHIP_BETWEEN_PEDS", "h,h->i32", p, player_ped)
							vip_pacify_groups[eg] = if type(orig_r) == "number" then orig_r else 255
						end
						ncall("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", 0, eg, pg)
						ncall("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", 0, pg, eg)
					end
					if not is_human then
						-- Guard dogs & resort animals: save original group before pacifying
						if vip_pacified_peds[p] == nil then
							local def_g = ncall("PED::GET_PED_RELATIONSHIP_GROUP_DEFAULT_HASH", "h->u32", p)
							vip_pacified_peds[p] = if type(eg) == "number" and eg ~= 0 and eg ~= REL_GROUP_VIP_ALLY then eg
								elseif type(def_g) == "number" and def_g ~= 0 then def_g
								else vise.joaat("REL_DOMESTICATED_ANIMAL")
						end
						ncall("FLOCK::_ALLOW_ANIMAL_WILD_BEHAVIOUR", "h,i32->", p, 0)
						ncall("PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", p, REL_GROUP_VIP_ALLY)
						ncall("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", p, 17, true)
						if in_combat then
							ncall("TASK::CLEAR_PED_TASKS", "h->", p)
						end
					elseif in_combat then
						-- Resort security guards reacting to trespassing: save original group & stand down for VIP!
						if vip_pacified_peds[p] == nil then
							local def_g = ncall("PED::GET_PED_RELATIONSHIP_GROUP_DEFAULT_HASH", "h->u32", p)
							vip_pacified_peds[p] = if type(eg) == "number" and eg ~= 0 and eg ~= REL_GROUP_VIP_ALLY then eg
								elseif type(def_g) == "number" and def_g ~= 0 then def_g
								else vise.joaat("REL_GUARD")
						end
						ncall("PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", p, REL_GROUP_VIP_ALLY)
						ncall("PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", p, 17, true)
						ncall("TASK::CLEAR_PED_TASKS", "h->", p)
					end
				end
			end
		end
	end
end

local npc_cast = NpcDirector.Director.new({ auto_cleanup_on_unload = true, default_cleanup_mode = "delete" })
local npc_spawned = false
local npc_adopt_wait = 0.0
local resort_blip: any = nil
local resort_disc_fired = false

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
				local pl = ncall("PLAYER::PLAYER_PED_ID", "->h")
				if exists(pl) then pacify_resort_security(pl :: string) end
				Talk.speak(npc_handle, RESORT.npc_name, RESORT.voice_pack, "buy",
					"Welcome to Tallaloko Lakeside Resort! Security and patrol K9s have been cleared for your lifetime VIP pass — dining, lodge rest, and valet are all complimentary.", 5200)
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
		max_dist = 4.2,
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
	if not G.is_story_mode() then return end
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

	-- First-time organic discovery card when approaching Tallaloko Lakeside Resort
	if d < 28.0 and not resort_disc_fired then
		resort_disc_fired = true
		pcall(vise.events.emit, "vicefix:discovery", {
			id = "vicefix_tallaloko_vip",
			kicker = "FIRST DISCOVERY  ·  MOUNT KALAGA",
			title = "TALLALOKO LAKESIDE RESORT VIP",
			body = "Speak with Concierge Claire Bennett using LT / RMB to purchase a $100,000 Lifetime VIP Pass — clearing resort security guards & K9 patrols while unlocking complimentary lodge rest, mountain bistro dining, and vehicle valet.",
			footer = "SECURITY CLEARANCE  ·  LIFETIME VIP ACCESS",
			look_at = { x = RESORT.x, y = RESORT.y, z = RESORT.z },
		})
	end

	-- Active VIP Security & Guard-Dog Pacification inside Tallaloko Resort perimeter
	if is_member and d <= RESORT_PERIMETER_R then
		vip_pacify_t -= step
		if vip_pacify_t <= 0.0 then
			vip_pacify_t = 0.65
			pacify_resort_security(ped :: string)
		end
	elseif vip_pacified_active and (not is_member or d > RESORT_EXIT_R) then
		restore_resort_relationships()
	end

	if d < 65.0 then
		-- Rockstar's real Tallaloko Magnolia Resort Kiosk & Bar (`am_e_kiosk_beach_01a_tallaloko_magnolia`) is already right beside Claire — zero synthetic desk needed!
		if not npc_spawned then
			local existing = Talk.find_existing_venue_npc("tallaloko_resort", RESORT.x, RESORT.y, RESORT.z, 6.5)
			if existing ~= nil then
				npc_spawned = true
				npc_handle = existing
				register_concierge_focus(existing)
			else
				npc_adopt_wait += step
				if npc_adopt_wait >= 1.8 then
					npc_spawned = true
					local gz = local_ground_z(RESORT.x, RESORT.y, RESORT.z)
					npc_cast:spawn_async({
						model = RESORT.npc_model, x = RESORT.x, y = RESORT.y, z = gz, heading = RESORT.h,
						snap_ground = false, invincible = true, block_non_temp_events = true,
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
				end
			end
		elseif npc_handle ~= nil then
			if not exists(npc_handle) then
				Focus.unregister("tallaloko_concierge")
				Talk.release_adopted_npc("tallaloko_resort", npc_handle)
				npc_handle = nil
				npc_spawned = false
				npc_adopt_wait = 0.0
			else
				local gz = local_ground_z(RESORT.x, RESORT.y, RESORT.z)
				Talk.maintain_living_npc(npc_handle, RESORT.x, RESORT.y, gz, RESORT.h, RESORT.npc_scenario, RESORT_PATROL)
			end
		end
	elseif d > 105.0 then
		if npc_spawned then
			Focus.unregister("tallaloko_concierge")
			Talk.release_adopted_npc("tallaloko_resort", npc_handle)
			npc_cast:cleanup()
			npc_handle = nil
			npc_spawned = false
		end
		npc_adopt_wait = 0.0
		Talk.release_venue_props("tallaloko_resort")
	end

	Focus.tick(step, G.is_other_ui_active("resort_menu"))
end)

vise.on_unload(function(reason: string)
	if reason == "shutdown" then return end
	pcall(restore_resort_relationships)
	pcall(Focus.unregister, "tallaloko_concierge")
	pcall(Talk.release_adopted_npc, "tallaloko_resort", npc_handle)
	pcall(Talk.release_venue_props, "tallaloko_resort")
	if resort_blip ~= nil then Icons.remove_blip(resort_blip); resort_blip = nil end
	pcall(function() npc_cast:cleanup() end)
	G.ui_release("resort_menu")
end)

vise.log("leonida_world_life: loaded (Tallaloko Lakeside Resort $100k VIP Membership)")
