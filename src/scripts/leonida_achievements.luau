--!strict
-- ViceFix Career Achievements Tracker & Native Unlock Audio (`scripts/leonida_achievements.luau`)
--
-- Tracks ViceFix open-world milestones (IDs 101..110) cleanly from ViceFix storage & events,
-- forwards unlocks to `mod_manager_bridge.asi` (`vicefix:ach_unlock`), and plays GTA VI's native
-- crisp UI confirmation sound whenever ANY official GTA VI achievement or ViceFix milestone unlocks!

local UI = require("ui_kit")
local Storage = require("leonida_storage")

local unlocked_cache: { [number]: boolean } = {}
local check_timer = 0.0

local function trigger_milestone(id: number)
	if unlocked_cache[id] then return end
	unlocked_cache[id] = true
	pcall(vise.events.emit, "vicefix:ach_unlock", { id = id })
end

local function scan_storage_milestones()
	local st = Storage.load()
	-- 101: Keys to the City (own any vehicle from dealership or phone app)
	if type(st.owned) == "table" and #st.owned > 0 then
		trigger_milestone(101)
		-- 106: Marina Captain (own any boat or superyacht)
		for _, rec in ipairs(st.owned) do
			if type(rec) == "table" and rec.kind == "boat" then
				trigger_milestone(106)
				break
			end
		end
	end
	-- 102: Leonida Homeowner (own any residential safehouse)
	if type(st.owned_props) == "table" and #st.owned_props > 0 then
		trigger_milestone(102)
	end
	-- 104: Best Friend (adopt any domestic pet or exotic companion)
	if type(st.pets) == "table" and #st.pets > 0 then
		trigger_milestone(104)
	end
end

-- Play GTA VI's crisp native UI confirmation sound when any achievement unlocks
vise.events.on("vicefix:achievement_unlocked", function(p: any)
	if type(p) == "table" and type(p.id) == "number" then
		unlocked_cache[p.id] = true
	end
	if UI and UI.hooks and UI.hooks.sound then
		pcall(UI.hooks.sound, "select")
	end
end)

-- Event-driven milestone triggers
vise.events.on("leonida:homestead_owned", function(p: any)
	if type(p) == "table" and type(p.ids) == "table" and #p.ids > 0 then
		trigger_milestone(102)
	end
end)

vise.events.on("leonida:hotels_state", function(p: any)
	if type(p) == "table" and type(p.active_stays) == "number" and p.active_stays > 0 then
		trigger_milestone(103)
	end
end)

vise.events.on("leonida:hotel_checked_in", function(_p: any)
	trigger_milestone(103)
end)

vise.events.on("leonida:rv_slept", function(_p: any)
	trigger_milestone(105)
end)

vise.events.on("leonida:resort_member", function(p: any)
	if p == true or (type(p) == "table" and p.active == true) then
		trigger_milestone(108)
	end
end)

vise.events.on("vicefix:casino_milestone", function(p: any)
	if type(p) == "table" and type(p.id) == "number" then
		trigger_milestone(p.id)
	end
end)

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	check_timer += step
	if check_timer >= 6.0 then
		check_timer = 0.0
		pcall(scan_storage_milestones)
	end
end)

vise.log("leonida_achievements: loaded (tracking ViceFix milestones 101..110 + native unlock chime)")
