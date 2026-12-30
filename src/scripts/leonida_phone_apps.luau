--!strict
-- Leonida 3D Phone Apps Backend (`scripts/leonida_phone_apps.luau`) v6.0
--
-- Powers the exact 4 ViceFix Chromium WebView2 3D Phone Apps hosted alongside Sunshine via `rgvi-phone`
-- (matching Real Garages VI's Sunshine alabaster iFruit app architecture 1:1):
--   1. `sunshine`         ("Sunshine"): Garages, Mega-Lots, Marinas & Stored Vehicles (Real Garages VI v0.23.0 + patch)
--   2. `leonida-realty`   ("Realty"):   Homes, Mansions, Hotels & Yard Enclosures
--   3. `leonida-motors`   ("Motors"):   Cars, Trucks, Motorcycles & Buyable/Sleepable RVs
--   4. `leonida-marine`   ("Marine"):   Boats, PWCs & Cabin Superyachts
--   5. `leonida-aviation` ("Aviation"): Private Jets, Prop/Seaplanes & Helicopters
--
-- Features:
--   * Zero duplicate tiles: automatically detects `rgvi-phone` host via `rgvi_phone.host` / `rgvi_phone.call`
--   * Chunked JSON packing (<= 3,800 bytes/piece, matching `real_garages_app.luau`) safely under VISE's 32 KiB event limit
--   * Smooth Right-Stick scrolling (`rgvi_phone.to_page` -> `leonida.stick`) while either app is open
--   * 1 call per tick fairness so VISE's per-frame step budget is never strained!

local Catalog = require("leonida_catalog")
local Storage = require("leonida_storage")

local ev: any = vise.events
local WALLET = 0x96F2DE61
local BUCKME = 0x545AA73A
local PIECE = 3800

local function ncall(name: string, sig: string, ...: any): any
	local ok, r = pcall(vise.native.call, name, sig, ...)
	return if ok then r else nil
end

local function ncall3(name: string, sig: string, ...: any): (number?, number?, number?)
	local ok, x, y, z = pcall(vise.native.call, name, sig, ...)
	if ok and type(x) == "number" and type(y) == "number" and type(z) == "number" then return x, y, z end
	return nil, nil, nil
end

local function get_money(bucket: number): number
	local v = ncall("VISE::_ADD_CASH", "u32,i64->i64", bucket, 0)
	return if type(v) == "number" and v == v then math.max(0, math.floor(v)) else 0
end

local function charge_money(amount: number): boolean
	if amount <= 0 then return true end
	if get_money(BUCKME) >= amount then
		ncall("VISE::_ADD_CASH", "u32,i64->i64", BUCKME, -math.floor(amount))
		return true
	end
	if get_money(WALLET) >= amount then
		ncall("VISE::_ADD_CASH", "u32,i64->i64", WALLET, -math.floor(amount))
		return true
	end
	return false
end

local function add_money(amount: number)
	if amount <= 0 then return end
	ncall("VISE::_ADD_CASH", "u32,i64->i64", BUCKME, math.floor(amount))
end

local function hint(title: string, body: string)
	local g: any = vise.gameui
	if type(g) == "table" and type(g.notice) == "function" then
		pcall(g.notice, "tip", title, body, nil, 5)
	end
end

-- Minimal fast JSON encoder (identical wire format to real_garages_core.json)
local ESC: { [string]: string } = { ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
local function json_encode(v: any): string
	local t = type(v)
	if v == nil then return "null"
	elseif t == "boolean" then return if v then "true" else "false"
	elseif t == "number" then
		if v ~= v or v == math.huge or v == -math.huge then return "0" end
		return if math.floor(v) == v then string.format("%.0f", v) else string.format("%.3f", v)
	elseif t == "string" then
		return '"' .. string.gsub(v, '["\\\n\r\t]', ESC) .. '"'
	elseif t == "table" then
		local n = #v
		local is_arr = n > 0
		if is_arr then
			local out: { string } = {}
			for i = 1, n do out[i] = json_encode(v[i]) end
			return "[" .. table.concat(out, ",") .. "]"
		else
			local out: { string } = {}
			for k, val in pairs(v) do
				if type(k) == "string" then
					table.insert(out, json_encode(k) .. ":" .. json_encode(val))
				end
			end
			if #out == 0 then return "[]" end
			return "{" .. table.concat(out, ",") .. "}"
		end
	end
	return "null"
end

local function pack(v: any): { string }
	local j = json_encode(v)
	local out: { string } = {}
	local at = 1
	while at <= #j do
		local stop = math.min(#j, at + PIECE - 1)
		while stop < #j and stop > at and bit32.band(string.byte(j, stop + 1), 0xC0) == 0x80 do
			stop -= 1
		end
		table.insert(out, string.sub(j, at, stop))
		at = stop + 1
	end
	return out
end

-- Live Cross-Script State
local price_mult = 1.0
local function eff_price(base: number): number
	return math.floor(base * price_mult + 0.5)
end

type HotelItem = {
	id: string, name: string, area: string, tier: string, rate: number,
	npc_name: string, desk: { x: number, y: number, z: number }, amenities: string,
}
local hotels_list: { HotelItem } = {
	{ id = "y_hotel", name = "Y Hotel Ocean Beach", area = "Ocean Beach", tier = "luxury", rate = 850, npc_name = "Julian", desk = { x = 1966.20, y = 1587.57, z = 4.54 }, amenities = "Suite 701 · Real Elevator · Bed & Minibar" },
	{ id = "sweetbay_inn", name = "Sweetbay Coast Inn", area = "Capri", tier = "mid", rate = 290, npc_name = "Derek", desk = { x = -6814.20, y = 145.50, z = 11.40 }, amenities = "Walk-In Queen Room · Bed & Minibar" },
	{ id = "sunlite_motel", name = "Sunlite Motel", area = "Ocean Beach S.", tier = "motel", rate = 110, npc_name = "Brenda", desk = { x = 1926.20, y = 415.20, z = 2.85 }, amenities = "Walk-In Beach Room · Bed & Fridge" },
	{ id = "velvet_palm_motel", name = "Velvet Palm Motel", area = "Tequesta", tier = "motel", rate = 95, npc_name = "Brenda", desk = { x = -1125.80, y = -978.50, z = 2.15 }, amenities = "Walk-In Ground Room · Bed & Fridge" },
	{ id = "manatee_motel", name = "Manatee Motel", area = "Southpoint", tier = "motel", rate = 105, npc_name = "Brenda", desk = { x = -3022.00, y = -4126.20, z = 1.55 }, amenities = "Walk-In Keys Room · Bed & Cooler" },
	{ id = "gellhorn_motel", name = "Starlet Motel", area = "Port Gellhorn", tier = "motel", rate = 120, npc_name = "Brenda", desk = { x = -5352.40, y = 3496.00, z = 66.85 }, amenities = "Walk-In Unit 11 · Bed & Fridge" },
	{ id = "big_day_motel", name = "Big Day Motel", area = "Ambrosia", tier = "motel", rate = 135, npc_name = "Derek", desk = { x = -2793.50, y = 4517.20, z = 24.15 }, amenities = "Walk-In Ground Unit · Bed & Fridge" },
}
local hotel_stays: { [string]: number } = {}
local built_enclosures: { [string]: boolean } = {}
local owned_homes: { [string]: boolean } = {}
local main_safehouse_id: string = ""

local HOME_GARAGE_SPOTS: { [string]: number } = {
	-- Starter / mid apartments -> 1-2 spots; luxury homes -> 3-4 spots; Star Island & mansions -> 6-8 spots
	["d320f240"] = 2, ["e0d8c7a3"] = 2, ["93f1a4b2"] = 1, ["a7c4d109"] = 2,
	["1b8f9c22"] = 3, ["4e2a7d11"] = 3, ["7c55f1e8"] = 4, ["8a19b6c4"] = 4,
	["c2d0e4f7"] = 6, ["f9a1b3c5"] = 6, ["55e8a2d1"] = 8,
}

local ENCLOSURES = {
	{ id = "predator", name = "Reinforced Predator Compound", price = 45000, desc = "Steel-mesh habitat & shaded den for Panthers, Tigers & Bears." },
	{ id = "lagoon",   name = "Waterfront Gator Lagoon",      price = 35000, desc = "Basking deck & marsh pool perimeter for American Alligators." },
	{ id = "stable",   name = "Timber Stable & Paddock",      price = 28000, desc = "Covered wooden stall & fenced paddock for Horses & Boars." },
}

local function owns_enclosure(enc_id: string): boolean
	local suf = ":" .. enc_id
	for k, v in pairs(built_enclosures) do
		if v and string.sub(k, -#suf) == suf then return true end
	end
	return false
end

ev.on("leonida:dealers_cfg", function(p: any)
	if type(p) == "table" and type(p.cfg) == "table" and type(p.cfg.price_multiplier) == "number" then
		price_mult = p.cfg.price_multiplier
	end
end)
ev.on("leonida:hotels_state", function(p: any)
	if type(p) ~= "table" then return end
	if type(p.stays) == "table" then hotel_stays = p.stays end
	if type(p.hotels) == "table" and #p.hotels > 0 then hotels_list = p.hotels end
end)
ev.on("leonida:pets_state", function(p: any)
	if type(p) ~= "table" then return end
	if type(p.enclosures) == "table" then built_enclosures = p.enclosures end
end)
ev.on("leonida:homestead_owned", function(p: any)
	if type(p) ~= "table" then return end
	if type(p.ids) == "table" then
		for _, id in ipairs(p.ids) do owned_homes[string.lower(tostring(id))] = true end
	end
	if type(p.sold) == "table" then
		for _, id in ipairs(p.sold) do owned_homes[string.lower(tostring(id))] = false end
	end
end)
ev.on("leonida:main_safehouse", function(p: any)
	if type(p) == "table" and type(p.id) == "string" then
		main_safehouse_id = string.lower(p.id)
	end
end)

local function player_xy(): (number?, number?)
	local me = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if type(me) == "string" and #me == 16 then
		local px, py = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", me, true)
		return px, py
	end
	return nil, nil
end

-- ---------------------------------------------------------------------------
-- Realty & Motors Status Builders
-- ---------------------------------------------------------------------------
local function build_realty_status(): any
	local px, py = player_xy()
	local props: { any } = {}
	for _, p in ipairs(Catalog.PROPERTIES) do
		if p.cat == "homes" or p.cat == "mansions" then
			local id_lo = string.lower(p.id)
			local gspots = HOME_GARAGE_SPOTS[id_lo] or (if p.cat == "mansions" then 6 elseif p.price >= 250000 then 4 elseif p.price >= 80000 then 2 else 1)
			table.insert(props, {
				id = p.id, name = p.name, area = p.area, tier = p.tier, kind_label = p.kind_label,
				price = p.price, tile = p.tile, has_yard = p.has_yard == true,
				garage_spots = gspots,
				owned = owned_homes[id_lo] == true,
				is_main = (main_safehouse_id ~= "" and main_safehouse_id == id_lo),
				specs = p.specs, stats = p.stats, desc = p.desc, x = p.x, y = p.y,
			})
		end
	end
	table.sort(props, function(a, b) return a.price < b.price end)

	local facs: { any } = {}
	for _, f in ipairs(Storage.FACILITIES) do
		if f.price > 0 then
			local used = 0
			for i = 1, #f.slots do
				if Storage.is_slot_occupied(f.id, i) ~= nil then used += 1 end
			end
			local tile = if f.kind == "boat" then 14 elseif f.kind == "aircraft" then 18 else 19
			local kl = if f.kind == "boat" then "MARINA SLIPS" elseif f.kind == "aircraft" then "AIRFIELD / HANGAR" else "PRIVATE GARAGE"
			table.insert(facs, {
				id = f.id, name = f.name, area = f.area, kind = f.kind, kind_label = kl,
				price = eff_price(f.price), owned = Storage.owns_facility(f.id),
				slots = #f.slots, used = used, tile = tile, desc = f.desc, x = f.x, y = f.y,
			})
		end
	end

	local hots: { any } = {}
	for _, h in ipairs(hotels_list) do
		table.insert(hots, {
			id = h.id, name = h.name, area = h.area, tier = h.tier, rate = h.rate,
			npc_name = h.npc_name or "Front Desk", amenities = h.amenities,
			nights = hotel_stays[h.id] or 0, x = h.desk.x, y = h.desk.y,
		})
	end

	local encs: { any } = {}
	for _, e in ipairs(ENCLOSURES) do
		table.insert(encs, { id = e.id, name = e.name, price = e.price, desc = e.desc, built = owns_enclosure(e.id) })
	end

	return {
		bank = get_money(BUCKME), cash = get_money(WALLET), px = px, py = py, packed = true,
		props = pack(props), facilities = pack(facs), hotels = pack(hots), enclosures = pack(encs),
	}
end

local function build_domain_status(domain: string): any
	-- domain: "motors" (cars/bikes/rvs) | "marine" (boats/yachts) | "aviation" (planes/helis)
	local px, py = player_xy()
	local cap_kind = if domain == "marine" then "boat" elseif domain == "aviation" then "aircraft" else "car"
	local u, t = Storage.capacity_summary(cap_kind)

	local function matches_veh(v: Catalog.VehicleSpec): boolean
		if domain == "marine" then return v.kind == "boat"
		elseif domain == "aviation" then return v.kind == "plane" or v.kind == "heli"
		else return v.kind == "car" end
	end

	local fleet: { any } = {}
	for _, rec in ipairs(Storage.get_vehicles()) do
		local v = Catalog.vehicle_by_id(rec.spec_id)
		local fac = Storage.facility_by_id(rec.facility_id)
		local sl = if fac then fac.slots[rec.slot_idx] else nil
		if v ~= nil and matches_veh(v) then
			table.insert(fleet, {
				uid = rec.uid, spec_id = rec.spec_id, name = v.name, kind = v.kind, cat = v.cat,
				rv = v.rv == true, cabin_sleep = v.cabin_sleep == true,
				atlas = v.atlas, tile = v.tile,
				fac_id = rec.facility_id, fac_name = if fac then fac.name else rec.facility_id,
				slot_label = if sl then sl.label else ("Slot " .. tostring(rec.slot_idx)),
				paid = if rec.paid > 0 then rec.paid else eff_price(v.price),
			})
		end
	end

	local want_sr = if domain == "marine" then "boats" elseif domain == "aviation" then "aircraft" else "cars"
	local srs: { any } = {}
	for _, sr in ipairs(Catalog.SHOWROOMS) do
		if sr.kind == want_sr then
			table.insert(srs, {
				id = sr.id, name = sr.short, sub = "Broker · " .. sr.npc_name,
				kind = sr.kind, x = sr.seller.x, y = sr.seller.y,
			})
		end
	end
	for _, f in ipairs(Storage.get_owned_facilities()) do
		local ok_f = (domain == "marine" and f.kind == "marina")
			or (domain == "aviation" and (f.kind == "hangar" or f.kind == "helipad"))
			or (domain == "motors" and f.kind == "garage")
		if ok_f then
			table.insert(srs, {
				id = "fac_" .. f.id, name = "Storage: " .. f.name, sub = f.area .. " · " .. tostring(#f.slots) .. " Slots",
				kind = want_sr, x = f.x, y = f.y,
			})
		end
	end

	return {
		bank = get_money(BUCKME), cash = get_money(WALLET), px = px, py = py, packed = true,
		cap = { u = u, t = t },
		fleet = pack(fleet), showrooms = pack(srs),
	}
end

local function build_domain_catalog(domain: string, group: string): { string }
	local src = if domain == "marine" then Catalog.BOATS elseif domain == "aviation" then Catalog.AIRCRAFT else Catalog.CARS
	local out: { any } = {}
	for _, v in ipairs(src) do
		local keep = false
		if domain == "motors" then
			if group == "luxury" then keep = (v.tier == "luxury_car")
			elseif group == "street" then keep = (v.tier == "street_car" and v.cat ~= "rvs")
			elseif group == "bikes" then keep = (v.tier == "moto")
			elseif group == "rvs" then keep = (v.cat == "rvs" or v.rv == true)
			else keep = true end
		elseif domain == "marine" then
			if group == "small" then keep = (v.cat == "small")
			elseif group == "sport" then keep = (v.cat == "sport")
			elseif group == "yachts" then keep = (v.cat == "cruisers" or v.cat == "yachts")
			else keep = true end
		elseif domain == "aviation" then
			if group == "jets" then keep = (v.cat == "jets")
			elseif group == "prop" then keep = (v.cat == "prop")
			elseif group == "heli" then keep = (v.cat == "heli" or v.kind == "heli")
			else keep = true end
		end
		if keep then
			table.insert(out, {
				id = v.id, name = v.name, maker = v.maker, kind = v.kind, cat = v.cat,
				class_label = v.class_label, price = eff_price(v.price), atlas = v.atlas, tile = v.tile,
				seats = v.seats, len_ft = v.len_ft, span_ft = v.span_ft, top_str = v.top_str,
				rv = v.rv == true, cabin_sleep = v.cabin_sleep == true,
				owned = Storage.owns_model(v.id),
			})
		end
	end
	table.sort(out, function(a, b) return a.price < b.price end)
	return pack(out)
end

local function build_vehicle_detail(id: string): any
	local v = Catalog.vehicle_by_id(id)
	if v == nil then error("Vehicle not found.") end
	local free: { any } = {}
	local seen_fac: { [string]: boolean } = {}
	for _, fopt in ipairs(Storage.find_free_slots(v)) do
		if not seen_fac[fopt.facility.id] then
			seen_fac[fopt.facility.id] = true
			table.insert(free, {
				id = fopt.facility.id .. "_" .. tostring(fopt.slot_idx),
				fac_id = fopt.facility.id, fac_name = fopt.facility.name,
				slot_idx = fopt.slot_idx, slot_label = fopt.slot.label,
			})
		end
	end
	return {
		packed = true,
		data = pack({
			id = v.id, name = v.name, maker = v.maker, kind = v.kind, class_label = v.class_label,
			price = eff_price(v.price), atlas = v.atlas, tile = v.tile,
			seats = v.seats, len_ft = v.len_ft, span_ft = v.span_ft, top_str = v.top_str,
			rv = v.rv == true, cabin_sleep = v.cabin_sleep == true,
			stats = v.stats, desc = v.desc, free_slots = free,
			hint = Storage.recommended_facility_hint(v),
		}),
	}
end

-- ---------------------------------------------------------------------------
-- rgvi_phone.call Queue & Dispatcher (1 Call / Tick, Safe Reply)
-- ---------------------------------------------------------------------------
local queued: { any } = {}
local app_seen_t = -100.0

local function reply(id: number, ok: boolean, v: any)
	local sent, err = pcall(ev.emit, "rgvi_phone.reply", { id = id, ok = ok, v = v })
	if not sent then
		pcall(ev.emit, "rgvi_phone.reply", { id = id, ok = false, v = tostring(err) })
	end
end

local function handle_call(c: any): (boolean, any)
	local fn = tostring(c.fn or "")
	local args = if type(c.args) == "table" then c.args else {}
	app_seen_t = vise.time.clock()
	Storage.try_load_story()

	if fn == "realty.status" then
		return true, build_realty_status()
	elseif fn == "realty.gps_coord" then
		local x, y = tonumber(args[1]), tonumber(args[2])
		if x == nil or y == nil then return false, "Invalid coordinates." end
		ncall("HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32->", x, y)
		return true, build_realty_status()
	elseif fn == "realty.buy_facility" then
		local fid = tostring(args[1] or "")
		local fac = Storage.facility_by_id(fid)
		if fac == nil then return false, "Facility not found." end
		if Storage.owns_facility(fid) then return false, "You already own " .. fac.name .. "." end
		local cost = eff_price(fac.price)
		if not charge_money(cost) then return false, "Insufficient BuckMe funds (" .. Catalog.fmt_money(cost) .. ")." end
		Storage.unlock_facility(fid)
		hint("Storage Purchased", fac.name .. " is now active on your map!")
		return true, build_realty_status()
	elseif fn == "notify" then
		local msg = tostring(args[1] or "")
		if msg ~= "" then hint("Leonida Phone", msg) end
		return true, true
	elseif fn == "realty.book_hotel" then
		local hid = tostring(args[1] or "")
		local nights = math.clamp(tonumber(args[2]) or 1, 1, 7)
		local rate = 0
		for _, h in ipairs(hotels_list) do
			if h.id == hid then rate = h.rate; break end
		end
		if rate <= 0 then return false, "Hotel not found." end
		local cost = math.floor(rate * nights * (if nights >= 7 then 0.85 else 1.0) + 0.5)
		if get_money(BUCKME) < cost then return false, "Insufficient BuckMe funds (" .. Catalog.fmt_money(cost) .. ")." end
		pcall(ev.emit, "leonida:hotel_book_remote", { id = hid, nights = nights })
		hotel_stays[hid] = (hotel_stays[hid] or 0) + nights
		return true, build_realty_status()
	elseif fn == "realty.checkout_hotel" then
		local hid = tostring(args[1] or "")
		pcall(ev.emit, "leonida:hotel_checkout_remote", { id = hid })
		hotel_stays[hid] = nil
		return true, build_realty_status()
	elseif fn == "realty.build_enclosure" then
		local eid = tostring(args[1] or "")
		if owns_enclosure(eid) then return false, "That enclosure is already built." end
		local cost = 0
		for _, e in ipairs(ENCLOSURES) do
			if e.id == eid then cost = e.price; break end
		end
		if cost <= 0 then return false, "Unknown enclosure type." end
		if get_money(BUCKME) < cost then return false, "Insufficient BuckMe funds (" .. Catalog.fmt_money(cost) .. ")." end
		pcall(ev.emit, "leonida:build_enclosure_remote", { enc_id = eid })
		built_enclosures["d320f240:" .. eid] = true
		return true, build_realty_status()
	end

	-- Unified Vehicle App Handlers (`motors.*`, `marine.*`, `aviation.*`)
	local dot = string.find(fn, ".", 1, true)
	if dot ~= nil then
		local dom = string.sub(fn, 1, dot - 1)
		local act = string.sub(fn, dot + 1)
		if dom == "motors" or dom == "marine" or dom == "aviation" then
			local app_title = if dom == "marine" then "Leonida Marine" elseif dom == "aviation" then "Leonida Aviation" else "Leonida Motors"
			if act == "status" then
				return true, build_domain_status(dom)
			elseif act == "catalog" then
				return true, build_domain_catalog(dom, tostring(args[1] or ""))
			elseif act == "detail" then
				return true, build_vehicle_detail(tostring(args[1] or ""))
			elseif act == "gps_coord" then
				local x, y = tonumber(args[1]), tonumber(args[2])
				if x == nil or y == nil then return false, "Invalid coordinates." end
				ncall("HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32->", x, y)
				return true, build_domain_status(dom)
			elseif act == "buy" then
				local vid = tostring(args[1] or "")
				local fid = tostring(args[2] or "")
				local sidx = tonumber(args[3]) or 1
				local v = Catalog.vehicle_by_id(vid)
				if v == nil then return false, "Vehicle not found." end
				local fac = Storage.facility_by_id(fid)
				if fac == nil or not Storage.owns_facility(fid) then return false, "Storage facility not owned." end
				if Storage.is_slot_occupied(fid, sidx) ~= nil then return false, "That slot is already occupied." end
				local cost = eff_price(v.price)
				if not charge_money(cost) then return false, "Need " .. Catalog.fmt_money(cost) .. " in BuckMe." end
				local rec = Storage.store_new(v, fid, sidx, cost)
				if rec == nil then add_money(cost); return false, "Could not assign storage slot." end
				local sl = fac.slots[sidx]
				if sl ~= nil then ncall("HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32->", sl.x, sl.y) end
				hint(app_title, v.name .. " delivered to " .. fac.name .. ". GPS pinned!")
				return true, build_domain_status(dom)
			elseif act == "gps_vehicle" then
				local uid = tostring(args[1] or "")
				for _, rec in ipairs(Storage.get_vehicles()) do
					if rec.uid == uid then
						local fac = Storage.facility_by_id(rec.facility_id)
						local sl = if fac then fac.slots[rec.slot_idx] else nil
						if sl ~= nil then
							ncall("HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32->", sl.x, sl.y)
							return true, build_domain_status(dom)
						end
					end
				end
				return false, "Vehicle location unavailable."
			elseif act == "move" then
				local uid = tostring(args[1] or "")
				for _, rec in ipairs(Storage.get_vehicles()) do
					if rec.uid == uid then
						local v = Catalog.vehicle_by_id(rec.spec_id)
						if v == nil then return false, "Unknown vehicle." end
						local chosen = nil
						for _, fopt in ipairs(Storage.find_free_slots(v)) do
							if fopt.facility.id ~= rec.facility_id or fopt.slot_idx ~= rec.slot_idx then
								chosen = fopt
								if fopt.facility.id ~= rec.facility_id then break end
							end
						end
						if chosen == nil then return false, "No other compatible free storage slot owned." end
						if Storage.move_vehicle(rec.uid, chosen.facility.id, chosen.slot_idx) then
							return true, build_domain_status(dom)
						end
						return false, "Could not move vehicle."
					end
				end
				return false, "Vehicle not found."
			elseif act == "sell" then
				local uid = tostring(args[1] or "")
				for _, rec in ipairs(Storage.get_vehicles()) do
					if rec.uid == uid then
						local v = Catalog.vehicle_by_id(rec.spec_id)
						local base = if rec.paid > 0 then rec.paid elseif v then v.price else 0
						local refund = math.floor(base * 0.60 + 0.5)
						Storage.despawn_uid(rec.uid)
						Storage.remove_vehicle(rec.uid)
						add_money(refund)
						hint("Vehicle Sold", "Credited " .. Catalog.fmt_money(refund) .. " to BuckMe Checking.")
						return true, build_domain_status(dom)
					end
				end
				return false, "Vehicle not found."
			end
		end
	end
	return false, "Unknown call: " .. fn
end

ev.on("rgvi_phone.call", function(c: any)
	if type(c) ~= "table" or type(c.fn) ~= "string" then return end
	local app = tostring(c.app or "")
	local is_realty = ((app == "sunshine" or app == "leonida-realty" or app == "leonida_realty") and (string.sub(c.fn, 1, 7) == "realty." or (app ~= "sunshine" and c.fn == "notify")))
	local is_motors = ((app == "leonida-motors" or app == "leonida_motors") and (string.sub(c.fn, 1, 7) == "motors." or c.fn == "notify"))
	local is_marine = ((app == "leonida-marine" or app == "leonida_marine") and (string.sub(c.fn, 1, 7) == "marine." or c.fn == "notify"))
	local is_air    = ((app == "leonida-aviation" or app == "leonida_aviation") and (string.sub(c.fn, 1, 9) == "aviation." or c.fn == "notify"))
	if not (is_realty or is_motors or is_marine or is_air) then return end
	table.insert(queued, c)
end)

-- All 10 GTA VI camera-look controls disabled while Realty/Motors is open (matching real_garages_screen.luau!)
local LOOK_CONTROLS: { number } = {}
for _, n in ipairs({
	"INPUT_LOOK_LR", "INPUT_LOOK_UD", "INPUT_LOOK_UP_ONLY", "INPUT_LOOK_DOWN_ONLY",
	"INPUT_LOOK_LEFT_ONLY", "INPUT_LOOK_RIGHT_ONLY", "INPUT_LOOK_UP", "INPUT_LOOK_DOWN",
	"INPUT_LOOK_LEFT", "INPUT_LOOK_RIGHT",
}) do
	table.insert(LOOK_CONTROLS, vise.joaat(n))
end

-- Tick: answer 1 RPC/frame + disable camera look + smooth squared right-stick scroll while Realty/Motors is open!
local sync_requested = false
local last_stick = 0.0
local stick_t = 0.0
local STICK_DEAD = 0.20

vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	if not vise.native.available() then return end
	if not sync_requested then
		sync_requested = true
		pcall(ev.emit, "leonida:request_hotels")
		pcall(ev.emit, "leonida:request_pets")
		pcall(ev.emit, "leonida:request_dealers_cfg")
	end

	-- Answer oldest pending phone RPC
	local c = table.remove(queued, 1)
	if c ~= nil then
		local ok, done, val = pcall(handle_call, c)
		if not ok then
			reply(c.id, false, tostring(done))
		else
			reply(c.id, done == true, val)
		end
	end

	-- Lock camera look & forward smooth squared right-stick scrolling (identical to Sunshine!)
	if vise.time.clock() - app_seen_t < 2.5 then
		local g: any = vise.gameui
		if type(g) == "table" and type(g.phone) == "table" and type(g.phone.is_open) == "function" and g.phone.is_open() then
			for _, ctl in ipairs(LOOK_CONTROLS) do
				ncall("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, ctl, false)
			end
		end
		if vise.input and vise.input.pad_axis then
			local ok, ry = pcall(vise.input.pad_axis, "RY")
			local speed = 0.0
			if ok and type(ry) == "number" and math.abs(ry) >= STICK_DEAD then
				local push = (math.abs(ry) - STICK_DEAD) / (1.0 - STICK_DEAD)
				speed = -math.sign(ry) * push * push
			end
			speed = math.floor(speed * 100 + 0.5) / 100
			stick_t += step
			if speed ~= last_stick or (speed ~= 0 and stick_t >= 0.15) then
				last_stick = speed
				stick_t = 0.0
				pcall(ev.emit, "rgvi_phone.to_page", { name = "leonida.stick", v = speed })
			end
		end
	else
		last_stick = 0.0
	end
end)

vise.log("leonida_phone_apps v5.0 (Sunshine-native Chromium backend + camera lock) loaded")
