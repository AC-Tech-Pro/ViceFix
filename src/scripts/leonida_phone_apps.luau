--!strict
-- Leonida 3D Phone Apps Backend (`scripts/leonida_phone_apps.luau`) v6.1
--
-- Powers the exact 5 VicePlus Chromium WebView2 3D Phone Apps hosted via `vicefix_phone.asi`
-- (or seamlessly alongside `rgvi-phone.asi` in coexistence mode — ALL 5 sharing 1:1 original Sunshine UI):
--   1. `sunshine`         ("Sunshine"): Garages, Storage Lots & Stored Vehicles
--   2. `leonida-realty`   ("Realty"):   Homes, Mansions, Walk-In Hotels/Motels & Yard Enclosures
--   3. `leonida-motors`   ("Motors"):   Cars, Trucks, Motorcycles & Buyable/Sleepable RVs
--   4. `leonida-marine`   ("Marine"):   Boats, PWCs & Cabin Superyachts
--   5. `leonida-aviation` ("Aviation"): Private Jets, Prop/Seaplanes & Helicopters
--
-- Features:
--   * Zero duplicate tiles: works natively with standalone `vicefix_phone.asi` AND `rgvi-phone.asi`
--   * Chunked JSON packing (<= 3,800 bytes/piece, matching `real_garages_app.luau`) safely under VISE's 32 KiB event limit
--   * Continuous camera-look lock (`INPUT_LOOK_*`) & smooth Right-Stick scrolling (`leonida.stick`) while any app is open
--   * 1 call per tick fairness so VISE's per-frame step budget is never strained!

local Catalog = require("leonida_catalog")
local Storage = require("leonida_storage")
local I18n = require("leonida_i18n")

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
	{ id = "y_hotel", name = "Y Hotel Ocean Beach", area = "Ocean Beach", tier = "luxury", rate = 850, npc_name = "Julian", desk = { x = 1959.50, y = 1588.50, z = 4.60 }, amenities = "Suite 701 · Real Elevator · Bed & Minibar" },
	{ id = "sweetbay_inn", name = "Sweetbay Coast Inn", area = "Capri", tier = "mid", rate = 290, npc_name = "Derek", desk = { x = -6814.20, y = 145.50, z = 11.40 }, amenities = "Walk-In Queen Room · Bed & Minibar" },
	{ id = "sunlite_motel", name = "Sunlite Motel", area = "Ocean Beach S.", tier = "motel", rate = 110, npc_name = "Brenda", desk = { x = 1926.20, y = 415.20, z = 2.85 }, amenities = "Walk-In Beach Room · Bed & Fridge" },
	{ id = "velvet_palm_motel", name = "Velvet Palm Motel", area = "Tequesta", tier = "motel", rate = 95, npc_name = "Marisol", desk = { x = -1125.80, y = -978.50, z = 2.15 }, amenities = "Walk-In Ground Room · Bed & Fridge" },
	{ id = "manatee_motel", name = "Manatee Motel", area = "Southpoint", tier = "motel", rate = 105, npc_name = "Tammy", desk = { x = -3022.00, y = -4126.20, z = 1.55 }, amenities = "Walk-In Keys Room · Bed & Cooler" },
	{ id = "gellhorn_motel", name = "Starlet Motel", area = "Port Gellhorn", tier = "motel", rate = 120, npc_name = "Charlene", desk = { x = -5353.50, y = 3496.50, z = 65.80 }, amenities = "Walk-In Units 11–16 · Bed & Fridge" },
	{ id = "big_day_motel", name = "Big Day Motel", area = "Ambrosia", tier = "motel", rate = 135, npc_name = "Garrett", desk = { x = -2793.50, y = 4517.20, z = 24.15 }, amenities = "Walk-In Ground Unit · Bed & Fridge" },
}
local hotel_stays: { [string]: number } = {}
local built_enclosures: { [string]: boolean } = {}
local owned_homes: { [string]: boolean } = {}
local main_safehouse_id: string = ""
local vessel_names: { [string]: string } = {}

local HOME_GARAGE_SPOTS: { [string]: number } = {
	-- Exact Homestead residence & standalone garage IDs -> physical car parking bay counts (matching leonida_safehouses.luau)
	["4c4e5260"] = 1, -- 10th Ave Apartment
	["fdbe4eb2"] = 2, -- 9th Ave House
	["7dbeff7e"] = 3, -- Capri Mansion
	["d320f240"] = 7, -- Star Island Mansion (7 car bays + 2 boat moorings)
	["b577b050"] = 5, -- Leaf Links Mansion
	["73d16432"] = 2, -- Belville House
	["a3291a6f"] = 2, -- Lake Bonner House
	["0ce641d5"] = 2, -- Salton House
	["d12694f8"] = 1, -- Hamlet Cottage
	["7260b9a4"] = 3, -- Lake Tallaloko Cabin
	["3bd46e8b"] = 5, -- Watson Lake House (5 car bays + 1 boat mooring)
	["bf423ee1"] = 2, -- Kelly County House
	["28f9b969"] = 2, -- Southside House
	["7778f46e"] = 4, -- Vespucci Mansion (4 car bays + 1 boat mooring)
	["5cdf19a0"] = 2, -- Peacock Bay Houseboat
	["41b30a9c"] = 3, -- Waning Sands Trailer
	["255caea2"] = 1, -- Ocean Beach Condo
	["ffb7abc1"] = 3, -- Key Lento Stilt House (3 car bays + 3 boat moorings)
	-- Standalone Homestead Garages
	["05ed16a9"] = 2, ["42185437"] = 2, ["0c91daf5"] = 1, ["299521c5"] = 1,
	["5eebe2fe"] = 1, ["c00677c7"] = 1, ["db6118b4"] = 1, ["f4b14cd5"] = 1,
	["f9a969e8"] = 1, ["1a31c7f5"] = 1, ["9eb155fe"] = 1, ["b1d2df11"] = 1,
}

local ENCLOSURES = {
	{ id = "predator", name = "Reinforced Predator Compound", price = 45000, desc = "Steel-mesh habitat & shaded den for Panthers, Tigers & Bears." },
	{ id = "lagoon",   name = "Waterfront Gator Lagoon",      price = 35000, desc = "Basking deck & marsh pool perimeter for American Alligators." },
	{ id = "stable",   name = "Timber Stable & Paddock",      price = 28000, desc = "Covered wooden stall & fenced paddock for Horses & Boars." },
}

local function find_owned_yard_home_id(preferred_id: string?): string?
	local pref_lo = if type(preferred_id) == "string" and preferred_id ~= "" then string.lower(preferred_id) else ""
	local fallback: string? = nil
	local main_match: string? = nil
	for _, p in ipairs(Catalog.PROPERTIES) do
		if p.has_yard == true then
			local id_lo = string.lower(p.id)
			if owned_homes[id_lo] == true then
				if pref_lo ~= "" and id_lo == pref_lo then
					return p.id
				end
				if main_safehouse_id ~= "" and id_lo == main_safehouse_id then
					main_match = p.id
				end
				if fallback == nil then
					fallback = p.id
				end
			end
		end
	end
	return main_match or fallback
end

local function owns_enclosure(enc_id: string): boolean
	local suf = ":" .. enc_id
	local has_home_state = (next(owned_homes) ~= nil)
	for k, v in pairs(built_enclosures) do
		if v and string.sub(k, -#suf) == suf then
			if not has_home_state then
				return true
			end
			local pid = string.lower(string.sub(k, 1, #k - #suf))
			if owned_homes[pid] == true then
				return true
			end
		end
	end
	return false
end

local function vessel_display_name(v: Catalog.VehicleSpec): (string, string?)
	local custom: string? = nil
	if type(v.model) == "string" and v.model ~= "" then
		local nm = vessel_names[string.upper(v.model)]
		if type(nm) == "string" and nm ~= "" then custom = nm end
	end
	if custom == nil then
		local nm = vessel_names[string.lower(v.id)]
		if type(nm) == "string" and nm ~= "" then custom = nm end
	end
	if custom ~= nil then
		return custom .. " (" .. v.name .. ")", custom
	end
	return v.name, nil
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
	if type(p.spots) == "table" then
		for id, count in pairs(p.spots) do
			local n = tonumber(count)
			if type(n) == "number" and n > 0 then
				HOME_GARAGE_SPOTS[string.lower(tostring(id))] = math.floor(n)
			end
		end
	end
end)
ev.on("leonida:main_safehouse", function(p: any)
	if type(p) == "table" and type(p.id) == "string" then
		main_safehouse_id = string.lower(p.id)
	end
end)
ev.on("leonida:vessel_names", function(p: any)
	if type(p) ~= "table" then return end
	local src = if type(p.names) == "table" then p.names else p
	local next_map: { [string]: string } = {}
	for k, v in pairs(src) do
		if type(k) == "string" and type(v) == "string" and v ~= "" then
			next_map[string.upper(k)] = v
			next_map[string.lower(k)] = v
		end
	end
	vessel_names = next_map
end)

local function player_xy(): (number?, number?)
	local me = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if type(me) == "string" and #me == 16 then
		local px, py = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", me, true)
		return px, py
	end
	return nil, nil
end

local function facility_matches_domain(f: Storage.FacilityDef, domain: string): boolean
	local k = string.lower(tostring(f.kind or ""))
	if domain == "marine" then
		if k == "marina" or k == "boat" then return true end
	elseif domain == "aviation" then
		if k == "hangar" or k == "helipad" or k == "aircraft" then return true end
	elseif domain == "motors" then
		if k == "garage" or k == "car" then return true end
	end
	if k == "holding" and type(f.slots) == "table" then
		for _, sl in ipairs(f.slots) do
			for _, acc in ipairs(sl.accepts) do
				if domain == "marine" and acc == "boat" then return true
				elseif domain == "aviation" and (acc == "plane" or acc == "heli") then return true
				elseif domain == "motors" and acc == "car" then return true end
			end
		end
	end
	return false
end

local function build_all_stored_fleet(): { any }
	local fleet: { any } = {}
	for _, rec in ipairs(Storage.get_vehicles()) do
		local v = Catalog.vehicle_by_id(rec.spec_id)
		local fac = Storage.facility_by_id(rec.facility_id)
		local sl = if fac then fac.slots[rec.slot_idx] else nil
		if v ~= nil then
			local disp_name, custom_hull = vessel_display_name(v)
			table.insert(fleet, {
				uid = rec.uid, spec_id = rec.spec_id, name = disp_name, model_name = v.name,
				custom_name = custom_hull, maker = v.maker,
				kind = v.kind, cat = v.cat, class_label = v.class_label,
				rv = v.rv == true, cabin_sleep = v.cabin_sleep == true,
				atlas = v.atlas, tile = v.tile,
				fac_id = rec.facility_id, fac_name = if fac then fac.name else rec.facility_id,
				fac_area = if fac then fac.area else "",
				slot_idx = rec.slot_idx,
				slot_label = if sl then sl.label else ("Slot " .. tostring(rec.slot_idx)),
				x = if sl then sl.x elseif fac then fac.x else nil,
				y = if sl then sl.y elseif fac then fac.y else nil,
				paid = if rec.paid > 0 then rec.paid else eff_price(v.price),
			})
		end
	end
	return fleet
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
			local gspots = HOME_GARAGE_SPOTS[id_lo] or (if p.cat == "mansions" then 5 elseif p.price >= 250000 then 4 elseif p.price >= 80000 then 2 else 1)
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
		if f.price > 0 or f.starter then
			local used = 0
			for i = 1, #f.slots do
				if Storage.is_slot_occupied(f.id, i) ~= nil then used += 1 end
			end
			local is_marina = (f.kind == "marina" or f.kind == "boat")
			local is_air = (f.kind == "hangar" or f.kind == "helipad" or f.kind == "aircraft")
			local tile = if is_marina then 14 elseif is_air then 18 else 19
			local kl = if is_marina then "MARINA SLIPS" elseif is_air then "AIRFIELD / HANGAR" elseif f.kind == "holding" then "DEALER PICKUP BAY" else "PRIVATE GARAGE"
			table.insert(facs, {
				id = f.id, name = f.name, area = f.area, kind = f.kind, kind_label = kl,
				price = eff_price(f.price), owned = Storage.owns_facility(f.id), starter = f.starter == true,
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

	local fleet = build_all_stored_fleet()

	return {
		bank = get_money(BUCKME), cash = get_money(WALLET), px = px, py = py, packed = true,
		lang = I18n.get_lang(),
		props = pack(props), facilities = pack(facs), hotels = pack(hots), enclosures = pack(encs),
		fleet = pack(fleet),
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
			local disp_name, custom_hull = vessel_display_name(v)
			table.insert(fleet, {
				uid = rec.uid, spec_id = rec.spec_id, name = disp_name, model_name = v.name,
				custom_name = custom_hull, kind = v.kind, cat = v.cat,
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
	local facs: { any } = {}
	for _, f in ipairs(Storage.get_owned_facilities()) do
		if facility_matches_domain(f, domain) then
			local used_f = 0
			for i = 1, #f.slots do
				if Storage.is_slot_occupied(f.id, i) ~= nil then used_f += 1 end
			end
			table.insert(facs, {
				id = f.id, name = f.name, area = f.area, kind = f.kind,
				slots = #f.slots, used = used_f, x = f.x, y = f.y,
			})
			table.insert(srs, {
				id = "fac_" .. f.id, name = "Storage: " .. f.name, sub = f.area .. " · " .. tostring(#f.slots) .. " Slots",
				kind = want_sr, x = f.x, y = f.y,
			})
		end
	end

	return {
		bank = get_money(BUCKME), cash = get_money(WALLET), px = px, py = py, packed = true,
		lang = I18n.get_lang(),
		cap = { u = u, t = t },
		fleet = pack(fleet), facilities = pack(facs), showrooms = pack(srs),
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
	elseif fn == "realty.fleet" then
		return true, { packed = true, fleet = pack(build_all_stored_fleet()) }
	elseif fn == "realty.gps_vehicle" then
		local uid = tostring(args[1] or "")
		for _, rec in ipairs(Storage.get_vehicles()) do
			if rec.uid == uid then
				local fac = Storage.facility_by_id(rec.facility_id)
				local sl = if fac then fac.slots[rec.slot_idx] else nil
				if sl ~= nil then
					ncall("HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32->", sl.x, sl.y)
					return true, build_realty_status()
				end
			end
		end
		return false, "Vehicle location unavailable."
	elseif fn == "realty.move_vehicle" then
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
					return true, build_realty_status()
				end
				return false, "Could not move vehicle."
			end
		end
		return false, "Vehicle not found."
	elseif fn == "realty.sell_vehicle" then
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
				return true, build_realty_status()
			end
		end
		return false, "Vehicle not found."
	elseif fn == "realty.gps_coord" then
		local x, y = tonumber(args[1]), tonumber(args[2])
		if x == nil or y == nil then return false, "Invalid coordinates." end
		ncall("HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32->", x, y)
		return true, build_realty_status()
	elseif fn == "realty.buy_property" then
		local pid = tostring(args[1] or "")
		local pid_lo = string.lower(pid)
		local target: Catalog.PropertySpec? = nil
		for _, p in ipairs(Catalog.PROPERTIES) do
			if string.lower(p.id) == pid_lo then target = p; break end
		end
		if target == nil then return false, "Property not found." end
		local prop = target :: Catalog.PropertySpec
		if owned_homes[pid_lo] == true then return false, "You already own " .. prop.name .. "." end
		local cost = prop.price
		if get_money(BUCKME) + get_money(WALLET) < cost then
			return false, "Insufficient funds (" .. Catalog.fmt_money(cost) .. ")."
		end
		pcall(ev.emit, "leonida:buy_property_remote", { id = prop.id, price = cost })
		owned_homes[pid_lo] = true
		if main_safehouse_id == "" then main_safehouse_id = pid_lo end
		return true, build_realty_status()
	elseif fn == "realty.set_main_safehouse" then
		local pid = tostring(args[1] or "")
		local pid_lo = string.lower(pid)
		if owned_homes[pid_lo] ~= true then return false, "You must own this property first." end
		main_safehouse_id = pid_lo
		pcall(ev.emit, "leonida:set_main_safehouse_remote", { id = pid })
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
		local req_pid = if type(args[2]) == "string" and args[2] ~= "" then args[2] else nil
		local target_pid = find_owned_yard_home_id(req_pid)
		if target_pid == nil then
			return false, "Buy a house or mansion with a private yard first before building an enclosure."
		end
		if owns_enclosure(eid) then return false, "That enclosure is already built." end
		local cost = 0
		for _, e in ipairs(ENCLOSURES) do
			if e.id == eid then cost = e.price; break end
		end
		if cost <= 0 then return false, "Unknown enclosure type." end
		if get_money(BUCKME) < cost then return false, "Insufficient BuckMe funds (" .. Catalog.fmt_money(cost) .. ")." end
		-- Emit authoritative build request to leonida_pets.luau with the verified owned yard residence ID.
		-- Do NOT optimistically mutate built_enclosures — wait for leonida:pets_state confirmation!
		pcall(ev.emit, "leonida:build_enclosure_remote", { enc_id = eid, prop_id = target_pid })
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

local any_phone_app_open = false
local vf_phone_host_open = false

ev.on("vicefix_phone:state", function(p: any)
	if type(p) ~= "table" then return end
	vf_phone_host_open = (p.open == true)
	if vf_phone_host_open then
		any_phone_app_open = true
		app_seen_t = vise.time.clock()
	else
		any_phone_app_open = false
	end
end)

ev.on("rgvi_phone.call", function(c: any)
	if type(c) ~= "table" or type(c.fn) ~= "string" then return end
	local app = tostring(c.app or "")
	-- Track ANY active Sunshine / ViceFix Chromium phone app (including RGVI ssr.* calls!) so camera lock never drops!
	if app == "sunshine" or app == "leonida-realty" or app == "leonida_realty"
		or app == "leonida-motors" or app == "leonida_motors"
		or app == "leonida-marine" or app == "leonida_marine"
		or app == "leonida-aviation" or app == "leonida_aviation" then
		any_phone_app_open = true
		app_seen_t = vise.time.clock()
	end
	local is_realty = ((app == "sunshine" or app == "leonida-realty" or app == "leonida_realty") and (string.sub(c.fn, 1, 7) == "realty." or (app ~= "sunshine" and c.fn == "notify")))
	local is_motors = ((app == "leonida-motors" or app == "leonida_motors") and (string.sub(c.fn, 1, 7) == "motors." or c.fn == "notify"))
	local is_marine = ((app == "leonida-marine" or app == "leonida_marine") and (string.sub(c.fn, 1, 7) == "marine." or c.fn == "notify"))
	local is_air    = ((app == "leonida-aviation" or app == "leonida_aviation") and (string.sub(c.fn, 1, 9) == "aviation." or c.fn == "notify"))
	if not (is_realty or is_motors or is_marine or is_air) then return end
	table.insert(queued, c)
end)

-- Safely query whether GTA VI's 3D phone is open without ever throwing on missing API methods
local function is_phone_open_safe(): boolean
	local g: any = vise.gameui
	if type(g) == "table" and type(g.phone) == "table" and type(g.phone.is_open) == "function" then
		local ok, v = pcall(g.phone.is_open)
		if ok then return v == true end
	end
	return vf_phone_host_open
end

-- All 10 GTA VI camera-look controls disabled continuously while ANY ViceFix/Sunshine phone app is open!
local LOOK_CONTROLS: { number } = {}
for _, n in ipairs({
	"INPUT_LOOK_LR", "INPUT_LOOK_UD", "INPUT_LOOK_UP_ONLY", "INPUT_LOOK_DOWN_ONLY",
	"INPUT_LOOK_LEFT_ONLY", "INPUT_LOOK_RIGHT_ONLY", "INPUT_LOOK_UP", "INPUT_LOOK_DOWN",
	"INPUT_LOOK_LEFT", "INPUT_LOOK_RIGHT",
}) do
	table.insert(LOOK_CONTROLS, vise.joaat(n))
end

-- Tick: answer 1 RPC/frame + continuous camera look lock + smooth squared right-stick scroll while any phone app is open!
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

	-- Check live phone open state: clear active flag immediately once the player closes the phone
	local phone_open = is_phone_open_safe()
	if not phone_open then
		any_phone_app_open = false
		last_stick = 0.0
		return
	end

	-- Lock camera look continuously while ANY ViceFix/Sunshine phone app is open (never expires after 2.5s!)
	local app_active = vf_phone_host_open or any_phone_app_open or (vise.time.clock() - app_seen_t < 2.5)
	if app_active then
		for _, ctl in ipairs(LOOK_CONTROLS) do
			ncall("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, ctl, false)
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

vise.log("leonida_phone_apps v6.1 (4-App Sunshine Chromium backend + stored fleet + continuous camera lock) loaded")
