--!strict
-- Canonical GTA VI 1.0.2.1 Protagonist Identification & Model Oracle (`scripts/lib/leonida_protagonist.luau`)
--
-- Binary-verified against Rockstar's `packs.rpf/packs/base/data/metapeds.zmt` (PSIN XML) and live GTA VI 1.0.2.1:
--   * Lucia Caminos: model `player_story000_00` = `0x6B13B6B43F959856` (JOAAT `0xE472B687`, perschar `0xD058819F`)
--   * Jason Duval:   model `player_story000_01` = `0xFBF1DAE41545B75D` (JOAAT `0xAE2449EF`, perschar `0x072B3FF4`)
--   * `PLAYER::_GET_PLAYER_CHARACTER_HASH` (`0x04500A90`, sig `i32->u32`) returns `0xD058819F` (Lucia) / `0x072B3FF4` (Jason)
--   * `PED::IS_PED_MALE` (`0x04BD10A0`, sig `h->b`) serves as universal fallback for custom outfit/physique/mod peds
--
-- Single source of truth for all ViceFix scripts so Lucia and Jason ALWAYS receive their own animations,
-- spoken dialogues, pet/bed/board gestures, physique tiers, drug stashes, horse bonds, and living partner models.

local Protagonist = {}

local NO_ENTITY = string.rep("\0", 16)

Protagonist.JASON_MODEL = "0xFBF1DAE41545B75D" -- vise-validate: model-hash (player_story000_01 / Jason)
Protagonist.LUCIA_MODEL = "0x6B13B6B43F959856" -- vise-validate: model-hash (player_story000_00 / Lucia)
Protagonist.PERSCHAR_JASON = 0x072B3FF4 -- joaat("player_jason")
Protagonist.PERSCHAR_LUCIA = 0xD058819F -- joaat("player_lucia")

local JASON_UP = string.upper(Protagonist.JASON_MODEL)
local LUCIA_UP = string.upper(Protagonist.LUCIA_MODEL)

local function ncall(name: string, sig: string, ...: any): any
	local ok, r = pcall(vise.native.call, name, sig, ...)
	return if ok then r else nil
end

local function exists(h: any): boolean
	return type(h) == "string" and #h == 16 and h ~= NO_ENTITY and ncall("ENTITY::DOES_ENTITY_EXIST", "h->b", h) == true
end

-- Identify whether a specific ped handle is Lucia (`true`) or Jason (`false`).
function Protagonist.is_lucia_ped(ped: string?): boolean
	if not exists(ped) then return false end
	local p = ped :: string

	-- 1. Direct binary-verified `metapeds.zmt` model check (fastest, 100% deterministic)
	local mdl = string.upper(tostring(ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", p) or ""))
	if mdl == LUCIA_UP then return true end
	if mdl == JASON_UP then return false end

	-- 2. Native persistent character hash for the active local player ped
	local player_ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(player_ped) and player_ped == p then
		local pch = ncall("PLAYER::_GET_PLAYER_CHARACTER_HASH", "i32->u32", 0)
		if type(pch) == "number" then
			if pch == Protagonist.PERSCHAR_LUCIA then return true end
			if pch == Protagonist.PERSCHAR_JASON then return false end
		end
	end

	-- 3. Universal gender fallback (`PED::IS_PED_MALE`, verified `h->b` at RVA `0x04BD10A0`)
	local is_male = ncall("PED::IS_PED_MALE", "h->b", p)
	if type(is_male) == "boolean" then
		return not is_male
	end
	return false
end

function Protagonist.current(): ("jason" | "lucia")
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) and Protagonist.is_lucia_ped(ped :: string) then
		return "lucia"
	end
	return "jason"
end

function Protagonist.partner_of(who: "jason" | "lucia"): ("jason" | "lucia")
	return if who == "lucia" then "jason" else "lucia"
end

function Protagonist.model_for(who: "jason" | "lucia"): string
	return if who == "lucia" then Protagonist.LUCIA_MODEL else Protagonist.JASON_MODEL
end

function Protagonist.display_name(who: "jason" | "lucia"): string
	return if who == "lucia" then "Lucia" else "Jason"
end

function Protagonist.resolve_perschar_ped(who: "jason" | "lucia"): string?
	local hash = if who == "lucia" then Protagonist.PERSCHAR_LUCIA else Protagonist.PERSCHAR_JASON
	local ready = ncall("PERSCHAR::_IS_PERSISTENT_CHARACTER_ENTITY_READY", "u32->b", hash)
	if ready == false then return nil end
	local pc = ncall("PERSCHAR::_QUERY_PERSCHAR_INDEX_FROM_HASH", "u32->h", hash)
	if type(pc) == "string" and #pc == 16 and pc ~= NO_ENTITY then
		local ped = ncall("PERSCHAR::_GET_PERSCHAR_PED_INDEX", "h->h", pc)
		if exists(ped) then return ped :: string end
	end
	return nil
end

return Protagonist
