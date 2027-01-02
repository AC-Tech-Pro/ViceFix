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
local waiting: any = nil
local boat_modules: { [string]: boolean } = {}

-- The native app indexes the source array from zero. Keep those indices
-- even when a setting has two directions or a line is information only.
local function phone_rows(rows: { any }): { any }
	local out = {}
	for i, row in ipairs(rows) do
		if type(row) == "string" then
			table.insert(out, { label = row, index = i-1, key = "" })
		elseif type(row) == "table" then
			local label = tostring(row.label or row.text or row.name or "")
			local function add(key: string, suffix: string)
				table.insert(out, {
					label = label .. suffix, value = row.value, help = row.help or row.note,
					index = i-1, key = key, ask = row.ask,
				})
			end
			local select_label = tostring(row.select or "")
			if row.change then
				if row.slider then
					add("left", "  −")
					add("right", "  +")
				else
					add("right", "")
				end
			end
			if select_label ~= "" and (not row.change or row.slider) then
				add("enter", if row.slider then "  ·  " .. select_label else "")
			elseif not row.change then
				add("", "")
			end
		end
	end
	return out
end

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

-- Drop cached actions as soon as a provider unloads. A later provider
-- with the same identifier may have different pages or a different role.
ev.on("vicegarage.app.gone", function(p: any)
	if type(p) ~= "table" or type(p.mod) ~= "string" then return end
	sections[p.mod] = nil
	boat_modules[p.mod] = nil
end)

-- Collect live section payloads from ViceGarage, Cars (172 Mega-Lots), ViceGarageBoats, ViceGaragePics
ev.on("vicegarage.app.section", function(p: any)
	if type(p) ~= "table" or type(p.mod) ~= "string" or type(p.rows) ~= "table" or tonumber(p.v) ~= 1 then return end
	local identity = string.lower(p.mod .. " " .. tostring(p.title or ""))
	if string.find(identity, "boat", 1, true) or string.find(identity, "marina", 1, true) then
		boat_modules[p.mod] = true
	end
	sections[p.mod] = {
		mod = p.mod,
		title = tostring(p.title or p.mod),
		order = tonumber(p.order) or 0,
		pages = p.pages == true,
		back = p.back == true,
		subtitle = if type(p.subtitle) == "string" then p.subtitle else "",
		page = tostring(p.page or ""),
		rows = phone_rows(p.rows),
	}
end)

-- Build clean sorted snapshot for Sunshine's "Mega-Lots & Marinas" screen
local function build_vg_snapshot(marine: boolean): any
	local list: { any } = {}
	for _, sec in pairs(sections) do
		if not marine or boat_modules[sec.mod] then table.insert(list, sec) end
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

	-- Plugin replies arrive as events. Let the press reach the plugin,
	-- request its updated page, then reply on a subsequent tick.
	if waiting then
		waiting.frames -= 1
		if waiting.frames == 1 then
			request_sections()
		elseif waiting.frames <= 0 then
			local done = waiting
			waiting = nil
			pcall(ev.emit, "rgvi_phone.reply", { id = done.id, ok = true, v = build_vg_snapshot(done.marine) })
		end
		return
	end
	local c = table.remove(queued, 1)
	if not c then return end
	local marine = c.fn == "marine.vg_boats" or c.fn == "marine.vg_press"
	if c.fn == "ssr.vg_state" or c.fn == "marine.vg_boats" then
		-- Home only needs the count of connected providers. Opening a
		-- module explicitly still requests a fresh snapshot.
		if c.fn == "ssr.vg_state" and type(c.args) == "table" and c.args[1] == "summary" then
			local state = build_vg_snapshot(false)
			pcall(ev.emit, "rgvi_phone.reply", { id = c.id, ok = true, v = { count = state.count } })
			return
		end
		waiting = { id = c.id, marine = marine, frames = 2 }
		return
	end

	local args = if type(c.args) == "table" then c.args else {}
	local mod_name = tostring(args[1] or "")
	local sec = sections[mod_name]
	local index, key = tonumber(args[2]), tostring(args[3] or "")
	local valid = false
	if sec and (not marine or boat_modules[mod_name]) and args[4] == sec.page then
		if key == "open" or key == "back" then
			valid = index == 0 and (if key == "open" then sec.pages else sec.back)
		elseif key ~= "" then
			for _, r in ipairs(sec.rows) do
				if r.index == index and r.key == key and r.label == args[5]
					and tostring(r.ask or "") == args[6] then
					valid = true
					break
				end
			end
		end
	end
	if not valid then
		pcall(ev.emit, "rgvi_phone.reply", { id = c.id, ok = false, v = "This page has changed. Reopen it and try again." })
		return
	end
	waiting = { id = c.id, marine = marine, frames = 3 }
	pcall(ev.emit, "vicegarage.app.press", { v = 1, mod = mod_name, row = index, key = key })
end)

vise.on_unload(function()
	pcall(ev.emit, "vicegarage.app.bye", { v = 1, build = MY_BUILD, script = MY_SCRIPT, mod = "Sunshine" })
end)

vise.log("[leonida_vg_sunshine_bridge] Active — ViceGarage & ViceGarageBoats unified inside Sunshine phone app")
