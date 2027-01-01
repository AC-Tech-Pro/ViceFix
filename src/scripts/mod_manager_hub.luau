--!strict
-- Leonida Mod Manager Compatibility Bridge (`scripts/mod_manager_hub.luau`)
--
-- Unified Mod Management now lives 100% natively inside GTA VI's `Pause > Mods`
-- (Scaleform native Settings page + Searchable Mod Browser in `mod_manager_bridge.asi`).
-- The legacy unpaused `F11` overlay has been retired so gameplay is never interrupted
-- and zero duplicate menus can ever overlap.

local G = require("leonida_ui")

local synced = false
local retry_s = 0.5

if vise and vise.events and vise.events.on then
	vise.events.on("modmgr:state", function(p: any)
		if type(p) ~= "table" then return end
		synced = true
		if type(p.vp_w) == "number" and type(p.vp_h) == "number" then
			G.set_bridge_viewport(p.vp_w, p.vp_h)
		end
	end)
end

vise.on_tick(function(dt: number)
	if synced then return end
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	retry_s -= step
	if retry_s <= 0.0 then
		retry_s = 3.0
		if vise and vise.events and vise.events.emit then
			pcall(vise.events.emit, "modmgr:cmd", { op = "refresh" })
		end
	end
end)

vise.log("mod_manager_hub: loaded (native Pause > Mods active; legacy unpaused F11 overlay retired)")
