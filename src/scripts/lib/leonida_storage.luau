--!strict
-- Leonida Physical Multi-Class Vehicle Storage & World Residence (`scripts/lib/leonida_storage.luau`)
--
-- Every owned Car, Bike, Boat, Plane, and Helicopter physically resides in a real world slot:
--   * Free Starter / Dealer Holding Bays (1 pickup slot per class, so first purchase always has a home!)
--   * Buyable Marinas (realistic vessel length limits: 36 ft small dock, 60 ft marina, 100 ft superyacht pier)
--   * Buyable Airfields & Helipads (realistic aircraft limits: 55 ft bush strip vs 75 ft VCIA jet hangar)
--   * Buyable Garages (Vice City Bayside, Pegassi Valet Vault, Gellhorn Track Garage)
--
-- When you walk/drive within 115m of any facility storing your vehicles, they physically spawn in their
-- exact slots so you can walk up and drive/sail/fly away!

local Catalog = require("leonida_catalog")
local World = require("world_helpers")

local Storage = {}

export type SlotDef = {
	label: string,
	accepts: { string }, -- subset of { "car", "boat", "plane", "heli" }
	max_len_ft: number,  -- realistic size cap (e.g. 36 ft small slip vs 100 ft superyacht berth)
	x: number,
	y: number,
	z: number,
	h: number,
}

export type FacilityDef = {
	id: string,
	name: string,
	area: string,
	kind: string,        -- "garage" | "marina" | "hangar" | "helipad" | "holding"
	price: number,       -- 0 = starter / dealer holding lot included free
	starter: boolean,
	icon: string,
	x: number,
	y: number,
	z: number,
	desc: string,
	slots: { SlotDef },
}

export type StoredVehicle = {
	uid: string,
	spec_id: string,
	facility_id: string,
	slot_idx: number,
	paid: number,
}

-- ---------------------------------------------------------------------------
-- Physical Storage Facilities Across Leonida (Realistic Limits & World Slots)
-- ---------------------------------------------------------------------------
Storage.FACILITIES = {
	-- Starter / Dealer Holding Bays (included free so you always have realistic initial capacity)
	{
		id = "fac_starter_carport",
		name = "Key Lento Carport & Lot",
		area = "Key Lento",
		kind = "garage",
		price = 0,
		starter = true,
		icon = "garage",
		x = -2344.7, y = -5544.5, z = 2.30,
		desc = "Starter residence driveway & carport holding up to 2 cars, bikes, or RVs.",
		slots = {
			{ label = "Driveway 1", accepts = { "car" }, max_len_ft = 36, x = -2344.71, y = -5544.48, z = 2.30, h = 4.51 },
			{ label = "Driveway 2", accepts = { "car" }, max_len_ft = 36, x = -2350.37, y = -5532.45, z = 2.90, h = 0.08 },
		},
	},
	{
		id = "fac_dealer_pickup_car",
		name = "Pegassi Plaza Pickup Bay",
		area = "Tequesta Retreat",
		kind = "holding",
		price = 0,
		starter = true,
		icon = "luxury_car",
		x = -54.12, y = -956.66, z = 9.73,
		desc = "Complimentary dealership holding bay (1 slot) at Sunrise Autos.",
		slots = {
			{ label = "Pickup Bay", accepts = { "car" }, max_len_ft = 36, x = -54.12, y = -956.66, z = 9.73, h = 1.06 },
		},
	},
	{
		id = "fac_keys_small_dock",
		name = "Key Lento Small-Craft Dock",
		area = "Key Lento",
		kind = "marina",
		price = 0,
		starter = true,
		icon = "boat",
		x = -3238.0, y = -6498.0, z = 0.35,
		desc = "Starter dockside slips (2 slips, max 38 ft) for kayaks, jet skis, skiffs & runabouts.",
		slots = {
			{ label = "Slip A (<=38 ft)", accepts = { "boat" }, max_len_ft = 38, x = -3238.0, y = -6498.0, z = 0.35, h = 5.95 },
			{ label = "Slip B (<=38 ft)", accepts = { "boat" }, max_len_ft = 38, x = -3228.0, y = -6486.0, z = 0.35, h = 5.95 },
		},
	},
	-- Buyable Garages
	{
		id = "fac_bayside_garage",
		name = "Vice Bayside Collector Lot",
		area = "Decor District, Vice City",
		kind = "garage",
		price = 45000,
		starter = false,
		icon = "garage",
		x = -203.78, y = 2027.44, z = 2.29,
		desc = "Private 4-bay Vice City lot for street cars, sports classics, bikes & RVs.",
		slots = {
			{ label = "Bay 1", accepts = { "car" }, max_len_ft = 36, x = -203.78, y = 2027.44, z = 2.29, h = 0.01 },
			{ label = "Bay 2", accepts = { "car" }, max_len_ft = 36, x = -203.68, y = 2036.53, z = 2.34, h = 1.59 },
			{ label = "Bay 3", accepts = { "car" }, max_len_ft = 36, x = -196.50, y = 2027.44, z = 2.29, h = 0.01 },
			{ label = "Bay 4", accepts = { "car" }, max_len_ft = 36, x = -196.50, y = 2036.53, z = 2.34, h = 1.59 },
		},
	},
	{
		id = "fac_ocean_vault",
		name = "Ocean Beach Level 2 Vault",
		area = "Ocean Beach, Vice City",
		kind = "garage",
		price = 165000,
		starter = false,
		icon = "garage",
		x = 1424.09, y = 1349.97, z = 6.80,
		desc = "Gated 6-bay Ocean Beach concrete deck tailored for supercars & luxury exotics.",
		slots = {
			{ label = "Vault 1", accepts = { "car" }, max_len_ft = 24, x = 1417.27, y = 1353.97, z = 6.79, h = 3.26 },
			{ label = "Vault 2", accepts = { "car" }, max_len_ft = 24, x = 1413.59, y = 1353.85, z = 6.79, h = 3.26 },
			{ label = "Vault 3", accepts = { "car" }, max_len_ft = 24, x = 1424.09, y = 1349.97, z = 6.80, h = 1.68 },
			{ label = "Vault 4", accepts = { "car" }, max_len_ft = 24, x = 1433.20, y = 1350.94, z = 6.80, h = 1.68 },
			{ label = "Vault 5", accepts = { "car" }, max_len_ft = 24, x = 1442.32, y = 1351.90, z = 6.79, h = 1.68 },
			{ label = "Vault 6", accepts = { "car" }, max_len_ft = 24, x = 1451.43, y = 1352.87, z = 6.79, h = 1.68 },
		},
	},
	{
		id = "fac_gellhorn_paddock",
		name = "Gellhorn Trackside Paddock",
		area = "Port Gellhorn",
		kind = "garage",
		price = 125000,
		starter = false,
		icon = "moto",
		x = -6712.03, y = 2297.54, z = 18.61,
		desc = "Six trackside paddock bays at Gellhorn Raceway for motorcycles, coupes, race cars & RVs.",
		slots = {
			{ label = "Pit Bay 1", accepts = { "car" }, max_len_ft = 36, x = -6696.60, y = 2316.09, z = 18.61, h = 0.88 },
			{ label = "Pit Bay 2", accepts = { "car" }, max_len_ft = 36, x = -6701.75, y = 2309.91, z = 18.61, h = 0.88 },
			{ label = "Pit Bay 3", accepts = { "car" }, max_len_ft = 36, x = -6712.03, y = 2297.54, z = 18.61, h = 0.88 },
			{ label = "Pit Bay 4", accepts = { "car" }, max_len_ft = 36, x = -6717.17, y = 2291.35, z = 18.61, h = 0.88 },
			{ label = "Pit Bay 5", accepts = { "car" }, max_len_ft = 36, x = -6727.46, y = 2278.98, z = 18.61, h = 0.88 },
			{ label = "Pit Bay 6", accepts = { "car" }, max_len_ft = 36, x = -6732.60, y = 2272.80, z = 18.61, h = 0.88 },
		},
	},
	-- Buyable Boat Marinas & Superyacht Pier
	{
		id = "fac_vicedock_slips",
		name = "Vice Dock Marina Slips",
		area = "Vice City Harbor",
		kind = "marina",
		price = 85000,
		starter = false,
		icon = "yacht",
		x = -46.0, y = 498.0, z = 0.30,
		desc = "Three protected harbor slips (max 60 ft) for speedboats, sportfishers & express yachts.",
		slots = {
			{ label = "Harbor Slip 1 (<=60 ft)", accepts = { "boat" }, max_len_ft = 60, x = -46.0, y = 498.0, z = 0.30, h = 2.35 },
			{ label = "Harbor Slip 2 (<=60 ft)", accepts = { "boat" }, max_len_ft = 60, x = -62.0, y = 516.0, z = 0.30, h = 2.35 },
			{ label = "Harbor Slip 3 (<=60 ft)", accepts = { "boat" }, max_len_ft = 60, x = -78.0, y = 534.0, z = 0.30, h = 2.35 },
		},
	},
	{
		id = "fac_manatee_berths",
		name = "Manatee Superyacht Pier",
		area = "Penmarch Isle",
		kind = "marina",
		price = 260000,
		starter = false,
		icon = "yacht",
		x = 834.0, y = 1757.4, z = 0.30,
		desc = "Two deep-water Admiral Berths (up to 100 ft) required for large luxury yachts & superyachts.",
		slots = {
			{ label = "Admiral Berth 1 (100 ft)", accepts = { "boat" }, max_len_ft = 105, x = 828.36, y = 1755.30, z = 0.30, h = 3.49 },
			{ label = "Admiral Berth 2 (100 ft)", accepts = { "boat" }, max_len_ft = 105, x = 805.00, y = 1782.00, z = 0.30, h = 3.49 },
		},
	},
	-- Buyable Airfields, Hangars & Helipads
	{
		id = "fac_southpoint_hangar",
		name = "Southpoint Strip & Pad",
		area = "Mariana County",
		kind = "hangar",
		price = 190000,
		starter = false,
		icon = "airfield",
		x = -2789.46, y = -4263.93, z = 3.05,
		desc = "Private southern airstrip holding 2 prop/bush planes (<=55 ft) plus 1 helicopter.",
		slots = {
			{ label = "Strip Stand 1 (<=55 ft)", accepts = { "plane", "heli" }, max_len_ft = 55, x = -2789.46, y = -4263.93, z = 3.05, h = 3.73 },
			{ label = "Strip Stand 2 (<=55 ft)", accepts = { "plane", "heli" }, max_len_ft = 55, x = -2805.00, y = -4246.00, z = 3.05, h = 3.73 },
			{ label = "Southpoint Helipad", accepts = { "heli" }, max_len_ft = 55, x = -2776.73, y = -4209.84, z = 3.45, h = 3.14 },
		},
	},
	{
		id = "fac_vcia_hangar",
		name = "VCIA Executive Hangar",
		area = "Vice City Int'l",
		kind = "hangar",
		price = 480000,
		starter = false,
		icon = "plane",
		x = -2750.0, y = -235.0, z = 3.30,
		desc = "Private VCIA corporate hangar holding 2 executive jets (<=75 ft) and 2 VIP helicopters.",
		slots = {
			{ label = "Exec Bay 1 (<=75 ft)", accepts = { "plane" }, max_len_ft = 75, x = -2750.0, y = -235.0, z = 3.30, h = 0.45 },
			{ label = "Exec Bay 2 (<=75 ft)", accepts = { "plane" }, max_len_ft = 75, x = -2778.0, y = -210.0, z = 3.30, h = 0.45 },
			{ label = "VCIA Helipad A", accepts = { "heli" }, max_len_ft = 65, x = -2555.0, y = -105.0, z = 3.30, h = 3.14 },
			{ label = "VCIA Helipad B", accepts = { "heli" }, max_len_ft = 65, x = -2532.0, y = -115.0, z = 3.30, h = 3.14 },
		},
	},
	{
		id = "fac_dealer_pickup_air",
		name = "Southpoint Charter Tie-Down",
		area = "Mariana County",
		kind = "holding",
		price = 0,
		starter = true,
		icon = "airfield",
		x = -2776.73, y = -4209.84, z = 3.45,
		desc = "Starter charter tie-down (1 light plane or scout heli <=36 ft) at Southpoint Airfield.",
		slots = {
			{ label = "Tie-Down 1 (<=36 ft)", accepts = { "plane", "heli" }, max_len_ft = 36, x = -2776.73, y = -4209.84, z = 3.45, h = 3.14 },
		},
	},
} :: { FacilityDef }

local FAC_BY_ID: { [string]: FacilityDef } = {}
for _, f in ipairs(Storage.FACILITIES) do FAC_BY_ID[f.id] = f end

function Storage.facility_by_id(id: string): FacilityDef?
	return FAC_BY_ID[id]
end

function Storage.slot_accepts(slot: SlotDef, spec: Catalog.VehicleSpec): boolean
	local ok_kind = false
	for _, k in ipairs(slot.accepts) do
		if k == spec.kind then ok_kind = true; break end
	end
	if not ok_kind then return false end
	return spec.len_ft <= slot.max_len_ft
end

-- State persisted to storage + story save
local owned_facs: { [string]: boolean } = {}
local vehicles: { StoredVehicle } = {}
local uid_seq = 1
local story_loaded = false
local save_gen = 0
local SAVE_BLOB = "Leonida Storage"
local VM_TAG = string.format("%d_%d", math.random(100000, 999999), math.random(100000, 999999))

local function seed_starters()
	for _, f in ipairs(Storage.FACILITIES) do
		if f.starter then owned_facs[f.id] = true end
	end
end
seed_starters()

function Storage.owns_facility(fid: string): boolean
	return owned_facs[fid] == true
end

function Storage.get_vehicles(): { StoredVehicle }
	return vehicles
end

function Storage.get_owned_facilities(): { FacilityDef }
	local out: { FacilityDef } = {}
	for _, f in ipairs(Storage.FACILITIES) do
		if owned_facs[f.id] then table.insert(out, f) end
	end
	return out
end

function Storage.is_slot_occupied(fid: string, sidx: number): StoredVehicle?
	for _, v in ipairs(vehicles) do
		if v.facility_id == fid and v.slot_idx == sidx then return v end
	end
	return nil
end

function Storage.find_free_slots(spec: Catalog.VehicleSpec): { { facility: FacilityDef, slot_idx: number, slot: SlotDef } }
	local out: { { facility: FacilityDef, slot_idx: number, slot: SlotDef } } = {}
	for _, f in ipairs(Storage.FACILITIES) do
		if owned_facs[f.id] then
			for i, sl in ipairs(f.slots) do
				if Storage.slot_accepts(sl, spec) and Storage.is_slot_occupied(f.id, i) == nil then
					table.insert(out, { facility = f, slot_idx = i, slot = sl })
				end
			end
		end
	end
	return out
end

function Storage.recommended_facility_hint(spec: Catalog.VehicleSpec): string
	if spec.kind == "boat" then
		if spec.len_ft > 60 then return "Buy Manatee Superyacht Pier ($260,000) via Premier Realty or Phone Realty App." end
		if spec.len_ft > 38 then return "Buy Vice Dock Marina Slips ($85,000) via Premier Realty or Phone Realty App." end
		return "All boat slips full! Buy Vice Dock Marina Slips ($85,000) or sell a stored boat."
	elseif spec.kind == "plane" then
		if spec.len_ft > 55 then return "Buy VCIA Executive Hangar ($480,000) via Premier Realty or Phone Realty App." end
		return "Buy Southpoint Strip ($190,000) or VCIA Hangar ($480,000) for more aircraft storage."
	elseif spec.kind == "heli" then
		return "Buy Southpoint Strip ($190,000) or VCIA Executive Hangar ($480,000) for helipad space."
	end
	return "All car bays full! Buy Vice Bayside Lot ($45,000), Gellhorn Paddock ($125,000), or Ocean Vault ($165,000)."
end

function Storage.capacity_summary(kind: string): (number, number)
	local used, total = 0, 0
	for _, f in ipairs(Storage.FACILITIES) do
		if owned_facs[f.id] then
			for i, sl in ipairs(f.slots) do
				local matches = false
				for _, ak in ipairs(sl.accepts) do
					if ak == kind or (kind == "aircraft" and (ak == "plane" or ak == "heli")) then
						matches = true; break
					end
				end
				if matches then
					total += 1
					if Storage.is_slot_occupied(f.id, i) ~= nil then used += 1 end
				end
			end
		end
	end
	return used, total
end

local function serialize_blob(): string
	local fparts: { string } = {}
	for fid, on in pairs(owned_facs) do
		if on then table.insert(fparts, fid) end
	end
	table.sort(fparts)
	local vparts: { string } = {}
	for _, v in ipairs(vehicles) do
		table.insert(vparts, string.format("%s:%s:%s:%d:%d", v.uid, v.spec_id, v.facility_id, v.slot_idx, math.floor(v.paid)))
	end
	return "v2|" .. table.concat(fparts, ",") .. "|" .. table.concat(vparts, ";")
end

local function deserialize_blob(blob: string)
	if string.sub(blob, 1, 3) ~= "v2|" then return end
	local rest = string.sub(blob, 4)
	local bar = string.find(rest, "|", 1, true)
	if bar == nil then return end
	local fstr = string.sub(rest, 1, bar - 1)
	local vstr = string.sub(rest, bar + 1)
	seed_starters()
	for fid in string.gmatch(fstr, "[^,]+") do
		if FAC_BY_ID[fid] ~= nil then owned_facs[fid] = true end
	end
	table.clear(vehicles)
	for entry in string.gmatch(vstr, "[^;]+") do
		local p: { string } = {}
		for tok in string.gmatch(entry, "[^:]+") do table.insert(p, tok) end
		if #p >= 4 then
			local uid, sid, fid, sidx = p[1], p[2], p[3], tonumber(p[4]) or 1
			local paid = tonumber(p[5]) or 0
			if Catalog.vehicle_by_id(sid) ~= nil and FAC_BY_ID[fid] ~= nil then
				table.insert(vehicles, { uid = uid, spec_id = sid, facility_id = fid, slot_idx = sidx, paid = paid })
				local num = tonumber(string.match(uid, "%d+"))
				if num and num >= uid_seq then uid_seq = num + 1 end
			end
		end
	end
end

function Storage.save()
	local blob = serialize_blob()
	pcall(vise.storage.set, "storage_v2", blob)
	local gameui = (vise :: any).gameui
	if type(gameui) == "table" and type(gameui.save_set) == "function" then
		save_gen += 1
		pcall(gameui.save_set, SAVE_BLOB, save_gen, blob)
	end
	pcall(vise.events.emit, "leonida:storage_changed", { count = #vehicles, blob = blob, origin = VM_TAG })
end

function Storage.load_local()
	seed_starters()
	local b = vise.storage.get("storage_v2")
	if type(b) == "string" and b ~= "" then
		deserialize_blob(b)
	end
end

function Storage.try_load_story()
	if story_loaded then return end
	local gameui = (vise :: any).gameui
	if type(gameui) ~= "table" or type(gameui.save_get) ~= "function" then return end
	local ok, data = pcall(gameui.save_get, SAVE_BLOB)
	if not ok then return end
	story_loaded = true
	if type(data) == "string" and string.sub(data, 1, 3) == "v2|" then
		deserialize_blob(data)
		pcall(vise.storage.set, "storage_v2", data)
		pcall(vise.events.emit, "leonida:storage_changed", { count = #vehicles, blob = data, origin = VM_TAG })
	end
end

function Storage.unlock_facility(fid: string): boolean
	if FAC_BY_ID[fid] == nil then return false end
	owned_facs[fid] = true
	Storage.save()
	return true
end

function Storage.store_new(spec: Catalog.VehicleSpec, fid: string, slot_idx: number, paid: number): StoredVehicle?
	local fac = FAC_BY_ID[fid]
	if fac == nil or not owned_facs[fid] then return nil end
	local sl = fac.slots[slot_idx]
	if sl == nil or not Storage.slot_accepts(sl, spec) then return nil end
	if Storage.is_slot_occupied(fid, slot_idx) ~= nil then return nil end
	local uid = "v" .. tostring(uid_seq)
	uid_seq += 1
	local rec: StoredVehicle = {
		uid = uid,
		spec_id = spec.id,
		facility_id = fid,
		slot_idx = slot_idx,
		paid = paid,
	}
	table.insert(vehicles, rec)
	Storage.save()
	return rec
end

function Storage.move_vehicle(uid: string, fid: string, slot_idx: number): boolean
	local fac = FAC_BY_ID[fid]
	if fac == nil or not owned_facs[fid] then return false end
	local sl = fac.slots[slot_idx]
	if sl == nil then return false end
	for _, v in ipairs(vehicles) do
		if v.uid == uid then
			local spec = Catalog.vehicle_by_id(v.spec_id)
			if spec == nil or not Storage.slot_accepts(sl, spec) then return false end
			if Storage.is_slot_occupied(fid, slot_idx) ~= nil then return false end
			v.facility_id = fid
			v.slot_idx = slot_idx
			Storage.save()
			return true
		end
	end
	return false
end

function Storage.remove_vehicle(uid: string): StoredVehicle?
	for i, v in ipairs(vehicles) do
		if v.uid == uid then
			table.remove(vehicles, i)
			Storage.save()
			return v
		end
	end
	return nil
end

function Storage.owns_model(spec_id: string): boolean
	for _, v in ipairs(vehicles) do
		if v.spec_id == spec_id then return true end
	end
	return false
end

-- ---------------------------------------------------------------------------
-- Physical World Spawner (Vehicles physically sit in their assigned slots!)
-- ---------------------------------------------------------------------------
local NO_ENTITY = string.rep("\0", 16)
local spawned: { [string]: string } = {} -- uid -> entity handle
local driven_out: { [string]: boolean } = {} -- uid currently driven away by player
local spawn_q: { uid: string, spec: Catalog.VehicleSpec, slot: SlotDef, phase: string, waited: number, asked: number }? = nil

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

local function water_z(x: number, y: number, near_z: number): number?
	local out = buffer.create(16)
	if ncall("WATER::GET_WATER_HEIGHT", "v3,buf->b", x, y, near_z + 5.0, out) == true then
		local z = buffer.readf32(out, 0)
		if z == z and math.abs(z - near_z) < 60 then return z end
	end
	return nil
end

local function ground_z(x: number, y: number, start_z: number): number?
	local oz, on = buffer.create(16), buffer.create(16)
	if ncall("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", x, y, start_z, oz, on) == true then
		local z = buffer.readf32(oz, 0)
		if z == z then return z end
	end
	return nil
end

local function despawn_uid(uid: string)
	local h = spawned[uid]
	if h ~= nil and exists(h) then
		ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false)
		ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", h, -3900.0, -7200.0, -45.0, false, false, false, 0)
		ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", h)
	end
	spawned[uid] = nil
	driven_out[uid] = nil
end

function Storage.despawn_uid(uid: string)
	despawn_uid(uid)
end

function Storage.mark_active_handle(uid: string, h: string)
	spawned[uid] = h
	driven_out[uid] = true
end

function Storage.cleanup_world()
	if spawn_q ~= nil then
		ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", spawn_q.spec.model)
		spawn_q = nil
	end
	local keys: { string } = {}
	for uid in pairs(spawned) do table.insert(keys, uid) end
	for _, uid in ipairs(keys) do despawn_uid(uid) end
end

-- Call every tick from leonida_dealers.luau when world is active & no menu is blocking spawn
function Storage.tick_world(dt: number, px: number, py: number, menu_open: boolean)
	-- 1. Advance active physical slot spawn job
	if spawn_q ~= nil then
		local j = spawn_q
		j.waited += dt
		if j.phase == "load" then
			if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", j.spec.model) == true then
				local z = j.slot.z
				if j.spec.kind == "boat" then
					z = (water_z(j.slot.x, j.slot.y, j.slot.z) or j.slot.z) + 0.40
				else
					local gz = ground_z(j.slot.x, j.slot.y, j.slot.z + 2.0)
					if gz ~= nil and math.abs(gz - j.slot.z) <= 3.0 then z = gz + 0.35 end
				end
				if ncall("VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", j.spec.model, j.slot.x, j.slot.y, z, j.slot.h) == 1 then
					j.phase = "find"
					j.waited = 0
				else
					ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.spec.model)
					spawn_q = nil
				end
			elseif j.waited > 6.0 then
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.spec.model)
				spawn_q = nil
			elseif j.waited - j.asked >= 1.2 then
				j.asked = j.waited
				ncall("STREAMING::REQUEST_MODEL", "u64->", j.spec.model)
			end
		elseif j.phase == "find" then
			local target = string.upper(j.spec.model)
			local found: string? = nil
			local best_d2 = 30.0 * 30.0
			for _, h in ipairs(World.get_all_vehicles()) do
				if exists(h) then
					local m = ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
					if type(m) == "string" and string.upper(m) == target then
						local vx, vy, vz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
						if vx and vy and vz then
							local dx, dy = vx - j.slot.x, vy - j.slot.y
							local d2 = dx * dx + dy * dy
							if d2 < best_d2 then best_d2 = d2; found = h end
						end
					end
				end
			end
			if found ~= nil then
				ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", found, true, true)
				ncall("VEHICLE::SET_VEHICLE_DIRT_LEVEL", "h,f32->", found, 0.0)
				if j.spec.kind == "boat" then
					ncall("VEHICLE::SET_BOAT_ANCHOR", "h,b->", found, true)
				else
					ncall("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", found, true, 0, true)
				end
				spawned[j.uid] = found
				driven_out[j.uid] = false
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.spec.model)
				spawn_q = nil
			elseif j.waited > 3.0 then
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", j.spec.model)
				spawn_q = nil
			end
		end
	end

	-- 2. Track parked vs driven-out vehicles & stream physical vehicles in/out around player!
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	local ped_veh = if exists(ped) then ncall("PED::GET_VEHICLE_PED_IS_USING", "h->h", ped) else nil

	for _, v in ipairs(vehicles) do
		local fac = FAC_BY_ID[v.facility_id]
		if fac ~= nil then
			local sl = fac.slots[v.slot_idx]
			if sl ~= nil then
				local h = spawned[v.uid]
				if h ~= nil then
					if not exists(h) then
						spawned[v.uid] = nil
						driven_out[v.uid] = nil
					else
						if ped_veh ~= nil and ped_veh == h then
							if not driven_out[v.uid] then
								driven_out[v.uid] = true
								-- Release boat anchor automatically when player boards!
								local sp = Catalog.vehicle_by_id(v.spec_id)
								if sp ~= nil and sp.kind == "boat" then
									ncall("VEHICLE::SET_BOAT_ANCHOR", "h,b->", h, false)
								end
							end
						elseif not driven_out[v.uid] then
							local d = dist2d(px, py, sl.x, sl.y)
							if d > 155.0 then
								despawn_uid(v.uid)
							end
						end
					end
				elseif not menu_open and spawn_q == nil then
					local d = dist2d(px, py, sl.x, sl.y)
					if d < 110.0 then
						local spec = Catalog.vehicle_by_id(v.spec_id)
						if spec ~= nil then
							-- Avoid spawning on top of a vehicle already parked right in that slot
							local blocked = false
							for _, eh in ipairs(World.get_all_vehicles()) do
								if exists(eh) then
									local vx, vy = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", eh, true)
									if vx and vy and dist2d(vx, vy, sl.x, sl.y) < 4.5 then
										blocked = true; break
									end
								end
							end
							if not blocked then
								spawn_q = { uid = v.uid, spec = spec, slot = sl, phase = "load", waited = 0, asked = 0 }
								ncall("STREAMING::REQUEST_MODEL", "u64->", spec.model)
							end
						end
					end
				end
			end
		end
	end
end

Storage.load_local()

-- Automatic Cross-VM Synchronization (keeps Dealerships & 3D Phone Apps 100% in sync!)
if vise and vise.events and vise.events.on then
	vise.events.on("leonida:storage_changed", function(p: any)
		if type(p) ~= "table" or p.origin == VM_TAG then return end
		if type(p.blob) == "string" and string.sub(p.blob, 1, 3) == "v2|" then
			local old_map: { [string]: string } = {}
			for _, v in ipairs(vehicles) do
				old_map[v.uid] = v.facility_id .. ":" .. tostring(v.slot_idx)
			end
			deserialize_blob(p.blob)
			pcall(vise.storage.set, "storage_v2", p.blob)
			local new_map: { [string]: string } = {}
			for _, v in ipairs(vehicles) do
				new_map[v.uid] = v.facility_id .. ":" .. tostring(v.slot_idx)
			end
			for uid, loc in pairs(old_map) do
				if new_map[uid] ~= loc then
					despawn_uid(uid)
				end
			end
		end
	end)
	vise.events.on("leonida:storage_sync_req", function(p: any)
		if type(p) == "table" and p.origin == VM_TAG then return end
		if story_loaded or #vehicles > 0 then
			pcall(vise.events.emit, "leonida:storage_changed", { count = #vehicles, blob = serialize_blob(), origin = VM_TAG })
		end
	end)
	pcall(vise.events.emit, "leonida:storage_sync_req", { origin = VM_TAG })
end

return Storage
