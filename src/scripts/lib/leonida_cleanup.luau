--!strict
-- Shared ViceFix Entity Cleanup & Pool Reclamation Library (`lib/leonida_cleanup.luau`)
--
-- Reverse-engineering of GTA VI 1.0.2.1 proved `ENTITY::_DELETE_ENTITY_DEFERRED` (`0x03C353D0`)
-- checks a Rockstar internal script allowlist (`0x2F5AB40` against `@0xAAE3B18`) and silently
-- NO-OPS 100% of the time from VISE — leaking every despawned entity's `CScriptEntityExtension`
-- slot forever until pool exhaustion (`0x80000003` at `+0x00CB5A5B`).
--
-- This library routes every object, vehicle, and ped deletion through GTA VI's real deletion
-- natives PLUS `boat-dealer-helper.asi`'s byte-verified inner CObject (`0x019BB030`), CVehicle
-- (`0x00CB5900` + `DELETE_VEHICLE`), and CPed (`0x01A23380`, with player-ped guard) reclaimers.

local Cleanup = {}

local function ncall(name: string, sig: string, ...: any): any
	local ok, r = pcall(vise.native.call, name, sig, ...)
	return if ok then r else nil
end

local function exists(h: string?): boolean
	return h ~= nil and type(h) == "string" and #h == 16 and ncall("ENTITY::DOES_ENTITY_EXIST", "h->b", h) == true
end

local function hex_handle(h: string): string
	local parts = table.create(16)
	for i = 1, 16 do
		parts[i] = string.format("%02x", string.byte(h, i))
	end
	return table.concat(parts)
end

local function handle_buf(h: string): buffer
	local b = buffer.create(16)
	buffer.writestring(b, 0, h, 16)
	return b
end

function Cleanup.delete_object(h: string?)
	if not exists(h) then return end
	local hs = h :: string
	ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", hs, false)
	ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", hs, 0.0, 0.0, -450.0, false, false, false, 0.0)
	local b = handle_buf(hs)
	ncall("OBJECT::DELETE_OBJECT", "buf->", b)
	if exists(hs) then
		pcall(vise.events.emit, "boat_dealer:delete", hex_handle(hs))
	end
	if exists(hs) then
		local b2 = handle_buf(hs)
		ncall("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", b2)
	end
end

function Cleanup.delete_vehicle(h: string?)
	if not exists(h) then return end
	local hs = h :: string
	ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", hs, false)
	ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", hs, -3900.0, -7200.0, -45.0, false, false, false, 0.0)
	local b = handle_buf(hs)
	ncall("VEHICLE::DELETE_VEHICLE", "buf->", b)
	if exists(hs) then
		pcall(vise.events.emit, "boat_dealer:delete", hex_handle(hs))
	end
	if exists(hs) then
		local b2 = handle_buf(hs)
		ncall("ENTITY::SET_VEHICLE_AS_NO_LONGER_NEEDED", "buf->", b2)
	end
end

function Cleanup.delete_ped(h: string?)
	if not exists(h) then return end
	local hs = h :: string
	local player_ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if player_ped ~= nil and player_ped == hs then return end
	ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", hs, false)
	ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", hs, 0.0, 0.0, -420.0, false, false, false, 0.0)
	local b = handle_buf(hs)
	ncall("PED::DELETE_PED", "buf->", b)
	if exists(hs) then
		pcall(vise.events.emit, "vicefix:delete_ped", hex_handle(hs))
	end
	if exists(hs) then
		local b2 = handle_buf(hs)
		ncall("ENTITY::SET_PED_AS_NO_LONGER_NEEDED", "buf->", b2)
	end
end

function Cleanup.delete_entity(h: string?)
	if not exists(h) then return end
	local hs = h :: string
	if ncall("ENTITY::IS_ENTITY_A_VEHICLE", "h->b", hs) == true then
		Cleanup.delete_vehicle(hs)
	elseif ncall("ENTITY::IS_ENTITY_A_PED", "h->b", hs) == true then
		Cleanup.delete_ped(hs)
	else
		Cleanup.delete_object(hs)
	end
end

return Cleanup
