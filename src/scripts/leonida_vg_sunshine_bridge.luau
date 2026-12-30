--!strict
-- Unified Sunshine + ViceGarage Phone App Bridge (`scripts/leonida_vg_sunshine_bridge.luau`)
--
-- Eliminates the duplicate "ViceGarage" phone tile cleanly in pure Luau (ZERO `.asi` patches!):
--   1. Wins ViceGarage's built-in peer election (`vicegarage.app.hello`, `build = 999`) so
--      `vicegarage_app_*.luau` gracefully surrenders ownership and removes the redundant tile.
--   2. Subscribes to `vicegarage.app.section` from ViceGarage.asi, ViceGarageBoats.asi &
--      ViceGaragePics.asi, collecting live Cars/Mega-Lots (172 bays), Marinas & settings.
--   3. Answers `ssr.vg_state` and `ssr.vg_press` RPC calls from `real_garages_phone/apps/sunshine/index.html`
--      so ALL garages, mega-lots, and marinas live seamlessly inside ONE unified Sunshine phone app!

local ev: any = vise.events
local MY_SCRIPT = "aaa_sunshine_vg_bridge"
local MY_BUILD = 999

local sections: { [string]: any } = {}
local queued: { any } = {}

local function emit_hello(is_answer: boolean)
	pcall(ev.emit, "vicegarage.app.hello", {
		v = 1,
		build = MY_BUILD,
		script = MY_SCRIPT,
		mod = "Sunshine",
		answer = is_answer,
	})
end

local function request_sections()
	pcall(ev.emit, "vicegarage.app.ask", { v = 1 })
end

-- Win ViceGarage peer election on every hello broadcast so zero duplicate phone tile appears!
ev.on("vicegarage.app.hello", function(p: any)
	if type(p) ~= "table" then return end
	if p.script == MY_SCRIPT then return end
	if p.answer ~= true then
		emit_hello(true)
	end
end)

-- Collect live section payloads from ViceGarage, Cars (172 Mega-Lots), ViceGarageBoats, ViceGaragePics
ev.on("vicegarage.app.section", function(p: any)
	if type(p) ~= "table" or type(p.mod) ~= "string" then return end
	sections[p.mod] = {
		mod = p.mod,
		title = tostring(p.title or p.mod),
		order = tonumber(p.order) or 0,
		pages = p.pages == true,
		back = p.back == true,
		subtitle = if type(p.subtitle) == "string" then p.subtitle else "",
		rows = if type(p.rows) == "table" then p.rows else {},
	}
end)

-- Build clean sorted snapshot for Sunshine's "Mega-Lots & Marinas" screen
local function build_vg_snapshot(): any
	local list: { any } = {}
	for _, sec in pairs(sections) do
		table.insert(list, sec)
	end
	table.sort(list, function(a, b)
		if a.order ~= b.order then return a.order < b.order end
		return tostring(a.mod) < tostring(b.mod)
	end)
	return { sections = list, count = #list }
end

-- Intercept `ssr.vg_state` / `ssr.vg_press` for Sunshine AND `marine.vg_boats` / `marine.vg_press` for Leonida Marine
ev.on("rgvi_phone.call", function(c: any)
	if type(c) ~= "table" or type(c.fn) ~= "string" then return end
	if c.app == "sunshine" and (c.fn == "ssr.vg_state" or c.fn == "ssr.vg_press") then
		table.insert(queued, c)
	elseif (c.app == "leonida-marine" or c.app == "leonida_marine") and (c.fn == "marine.vg_boats" or c.fn == "marine.vg_press") then
		table.insert(queued, c)
	end
end)

local boot_t = 0.0
local hello_count = 0

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	boot_t += step

	-- Broadcast election claim cleanly during startup so every ViceGarage plugin sees it
	if hello_count == 0 and boot_t >= 0.4 then
		hello_count = 1
		emit_hello(false)
		request_sections()
	elseif hello_count == 1 and boot_t >= 2.5 then
		hello_count = 2
		emit_hello(false)
		request_sections()
	elseif hello_count == 2 and boot_t >= 6.0 then
		hello_count = 3
		emit_hello(false)
		request_sections()
	end

	local c = table.remove(queued, 1)
	if c ~= nil then
		if c.fn == "ssr.vg_state" or c.fn == "marine.vg_boats" then
			request_sections()
			local snap = build_vg_snapshot()
			if c.fn == "marine.vg_boats" then
				local boat_only: { any } = {}
				for _, sec in ipairs(snap.sections) do
					if string.find(string.lower(tostring(sec.mod or "")), "boat", 1, true) ~= nil
						or string.find(string.lower(tostring(sec.title or "")), "boat", 1, true) ~= nil
						or string.find(string.lower(tostring(sec.title or "")), "marina", 1, true) ~= nil then
						table.insert(boat_only, sec)
					end
				end
				snap = { sections = boat_only, count = #boat_only }
			end
			pcall(ev.emit, "rgvi_phone.reply", { id = c.id, ok = true, v = snap })
		elseif c.fn == "ssr.vg_press" or c.fn == "marine.vg_press" then
			local args = if type(c.args) == "table" then c.args else {}
			local mod_name = tostring(args[1] or "")
			local row0 = math.floor(tonumber(args[2]) or 0)
			local key = tostring(args[3] or "enter")
			if mod_name ~= "" then
				pcall(ev.emit, "vicegarage.app.press", {
					v = 1,
					mod = mod_name,
					row = row0,
					key = key,
				})
				request_sections()
			end
			pcall(ev.emit, "rgvi_phone.reply", { id = c.id, ok = true, v = build_vg_snapshot() })
		end
	end
end)

vise.log("[leonida_vg_sunshine_bridge] Active — ViceGarage & ViceGarageBoats unified inside Sunshine phone app")
