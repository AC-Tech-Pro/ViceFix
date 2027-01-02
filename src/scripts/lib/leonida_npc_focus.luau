--!strict
-- Leonida Native GTA VI Focus-On-NPC & Pet Interaction Bridge v2.0 (`scripts/lib/leonida_npc_focus.luau`)
--
-- 100% Native Engine Prompts — ZERO Custom Focus Popups!
--   * Delegates ALL focus detection, cross-script arbitration, pet-overlap suppression, and prompt
--     rendering to `mod_manager_bridge.asi`'s single central C++ `FocusCoordinator`.
--   * Renders REAL GTA VI engine prompts (`vise_gameui_api_v1::prompt_show_for` -> `HUD::_UI_PROMPT_*`)
--     using GTA VI's own prompt manager, native fonts, drop-shadows, and auto KBM/PS/Xbox glyphs.
--   * Applies binary-verified 1.0.2.1 suppression on custom human service NPCs:
--       - `PED::_DISABLE_PED_AMBIENT_INTERACTIONS(ped, 0x1F)` (5-bit bitmask, NOT bool!)
--       - `PED::_SET_PLAYER_GREET_DISABLED_FOR_PED(ped, 0, 99999999)`
--       - `PED::SET_PED_CONFIG_FLAG(ped, 634, true)` (`PCF_DisableTalk`)
--       - `PLAYER::_MODIFY_PLAYER_UI_PROMPT_FOR_PED(0, ped, hash, 0, true)` (`mode=0` Stage-1 HIDE)
--     killing all vanilla Greet/Antagonize/Rob clutter while keeping LT/RMB focus smooth.
--   * Domestic dogs & cats set `is_animal = true, keep_native_pet = true`, leaving `INPUT_CONTEXT_A`
--     untouched for GTA VI's real built-in "Pet" prompt & animation (ZERO duplicate "Pet"!).
--   * While focusing any human NPC, C++ automatically blocks nearby pet interactions via
--     `PLAYER::_SET_BLOCK_ENTITY_FOR_PLAYER_INTERACTION` and restores immediately on release (ZERO overlap!).

local Focus = {}

local NO_ENTITY = string.rep("\0", 16)

-- All 11 binary-verified GTA VI 1.0.2.1 vanilla social/ambient ped UI prompt hashes (Stage-1 HIDE mode = 0)
local VANILLA_SOCIAL_PROMPT_HASHES: { number } = {
	0x08DFB354, 0x113C7ECD, 0x19D9669C, 0x3770D4D9,
	0x8EB3E4BD, 0xDB7C11DA, 0xEDFFB99D, 0xF3F291BD,
	0xFFBFCD0E, 0xC37D2F36, 0x007C10A5,
}

export type FocusAction = {
	label: string,
	enabled: boolean?,
	on_press: () -> (),
}

export type FocusTarget = {
	id: string,
	entity: string?,
	pos: { x: number, y: number, z: number }?,
	name: string,
	role: string,
	sub: string?,
	max_dist: number?,
	min_dot: number?,
	z_offset: number?,
	is_animal: boolean?,
	keep_native_pet: boolean?,
	is_object: boolean?,
	allow_armed: boolean?,
	actions: () -> { FocusAction },
}

local targets: { [string]: FocusTarget } = {}
local prepared_peds: { [string]: boolean } = {}
local prepared_objs: { [string]: boolean } = {}
local last_sent_sig: { [string]: string } = {}
local last_suppress: boolean? = nil
local sync_accum = 0.0
local script_owner_id = "focus_" .. tostring(math.random(100000, 999999)) .. "_" .. tostring(math.random(1000, 9999))

local function ncall(name: string, sig: string, ...: any): any
	local ok, r = pcall(vise.native.call, name, sig, ...)
	return if ok then r else nil
end

local function is_valid_ent(h: any): boolean
	return type(h) == "string" and #h == 16 and h ~= NO_ENTITY
		and ncall("ENTITY::DOES_ENTITY_EXIST", "h->b", h) == true
end

local function handle_to_hex(h: string): (string, string)
	local b = buffer.fromstring(h)
	local a0 = buffer.readu32(b, 0)
	local a1 = buffer.readu32(b, 4)
	local b0 = buffer.readu32(b, 8)
	local b1 = buffer.readu32(b, 12)
	return string.format("%08X%08X", a1, a0), string.format("%08X%08X", b1, b0)
end

-- Prepare an NPC or Animal with binary-verified 1.0.2.1 flags
function Focus.prepare_ped(ped: string?, is_animal: boolean?)
	if not is_valid_ent(ped) then return end
	local p = ped :: string
	if prepared_peds[p] then return end
	prepared_peds[p] = true

	-- Enable smooth LT / RMB lock-on targeting for friendly peds & companions
	ncall("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", p, 724, false) -- PCF_DisablePlayerLockon = false
	ncall("PED::SET_ALLOW_LOCKON_TO_PED_IF_FRIENDLY", "h,b->", p, true)

	if not is_animal then
		-- Kill ALL vanilla ambient Greet / Antagonize / Rob / Social prompts on custom human NPCs!
		-- Verified 1.0.2.1: `_DISABLE_PED_AMBIENT_INTERACTIONS` takes a 5-bit i32 bitmask (0x1F), NOT a bool!
		ncall("PED::_DISABLE_PED_AMBIENT_INTERACTIONS", "h,i32->", p, 0x1F)
		ncall("PED::_SET_PLAYER_GREET_DISABLED_FOR_PED", "h,i32,i32->", p, 0, 99999999)
		ncall("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", p, 634, true) -- PCF_DisableTalk = true
		for _, h in ipairs(VANILLA_SOCIAL_PROMPT_HASHES) do
			-- mode = 0 is Stage-1 HIDE (completely removes prompt from stack)
			ncall("PLAYER::_MODIFY_PLAYER_UI_PROMPT_FOR_PED", "i32,h,u32,i32,b->", 0, p, h, 0, true)
		end
	end
end

-- Prepare a 3D Object entity with binary-verified 1.0.2.1 native Focus & Interaction Lock-On!
function Focus.prepare_object(obj: string?, max_dist: number?)
	if not is_valid_ent(obj) then return end
	local o = obj :: string
	if prepared_objs[o] then return end
	prepared_objs[o] = true
	ncall("ENTITY::_SET_ENTITY_IS_FOCUS_TARGET", "h,b->", o, true)
	ncall("ENTITY::_SET_ENTITY_INTERACTION_LOCKON_MODE", "h,i32->", o, 1)
	ncall("ENTITY::_SET_ENTITY_INTERACTION_TRIGGER_DISTANCE", "h,f32->", o, max_dist or 5.5)
end

local function emit_target(spec: FocusTarget, force: boolean)
	local has_ent = is_valid_ent(spec.entity)
	if not has_ent and spec.pos == nil then return end
	local lo, hi = "0000000000000000", "0000000000000000"
	if has_ent then
		lo, hi = handle_to_hex(spec.entity :: string)
	end
	local acts = spec.actions()
	local max_slots = if spec.keep_native_pet then 3 else 4
	local clean_acts: { { label: string, enabled: boolean } } = {}
	local z_off = spec.z_offset or (if spec.is_animal then 0.25 elseif spec.is_object then 0.85 else 0.50)
	local pos_sig = if spec.pos ~= nil then string.format("%.2f,%.2f,%.2f", spec.pos.x, spec.pos.y, spec.pos.z) else ""
	local sig_parts = {
		lo, hi, pos_sig,
		tostring(spec.max_dist or 8.0),
		tostring(spec.min_dot or 0.84),
		tostring(z_off),
		if spec.is_animal then "1" else "0",
		if spec.keep_native_pet then "1" else "0",
		if spec.is_object then "1" else "0",
		if spec.allow_armed then "1" else "0",
	}
	for i = 1, math.min(max_slots, #acts) do
		local a = acts[i]
		local en = (a.enabled ~= false)
		table.insert(clean_acts, { label = a.label, enabled = en })
		table.insert(sig_parts, a.label .. (if en then ":1" else ":0"))
	end
	local sig = table.concat(sig_parts, "|")
	if not force and last_sent_sig[spec.id] == sig then return end
	last_sent_sig[spec.id] = sig

	if vise and vise.events and vise.events.emit then
		local payload: { [string]: any } = {
			id = spec.id,
			lo = lo,
			hi = hi,
			max_dist = spec.max_dist or 8.0,
			min_dot = spec.min_dot or 0.84,
			z_offset = z_off,
			is_animal = spec.is_animal == true,
			keep_native_pet = spec.keep_native_pet == true,
			is_object = spec.is_object == true,
			allow_armed = spec.allow_armed == true,
			actions = clean_acts,
		}
		if spec.pos ~= nil then
			payload.pos = { x = spec.pos.x, y = spec.pos.y, z = spec.pos.z }
		end
		pcall(vise.events.emit, "leonida_focus:reg", payload)
	end
end

function Focus.register(spec: FocusTarget)
	local prev = targets[spec.id]
	targets[spec.id] = spec
	local has_ent = is_valid_ent(spec.entity)
	if has_ent or spec.pos ~= nil then
		if has_ent then
			if spec.is_object then
				Focus.prepare_object(spec.entity, spec.max_dist)
			else
				Focus.prepare_ped(spec.entity, spec.is_animal == true)
			end
		end
		local ent_changed = (prev == nil) or (prev.entity ~= spec.entity)
		emit_target(spec, ent_changed)
	end
end

function Focus.set_entity(id: string, ent: string?)
	local spec = targets[id]
	if spec == nil or not is_valid_ent(ent) then return end
	spec.entity = ent
	if spec.is_object then
		Focus.prepare_object(ent, spec.max_dist)
	else
		Focus.prepare_ped(ent, spec.is_animal == true)
	end
	emit_target(spec, true)
end

function Focus.unregister(id: string)
	targets[id] = nil
	last_sent_sig[id] = nil
	if vise and vise.events and vise.events.emit then
		pcall(vise.events.emit, "leonida_focus:unreg", { id = id })
	end
end

function Focus.clear_all()
	for id in pairs(targets) do
		if vise and vise.events and vise.events.emit then
			pcall(vise.events.emit, "leonida_focus:unreg", { id = id })
		end
	end
	table.clear(targets)
	table.clear(last_sent_sig)
	if last_suppress == true and vise and vise.events and vise.events.emit then
		pcall(vise.events.emit, "leonida_focus:suppress", { owner = script_owner_id, on = false })
	end
	last_suppress = false
end

function Focus.is_focusing(): boolean
	return false
end

function Focus.focused_id(): string?
	return nil
end

-- Receive native prompt press events dispatched by C++ `FocusCoordinator`
if vise and vise.events and vise.events.on then
	pcall(vise.events.on, "leonida_focus:pressed", function(p: any)
		if type(p) ~= "table" or type(p.id) ~= "string" or type(p.slot) ~= "number" then return end
		local t = targets[p.id]
		if t == nil then return end
		local acts = t.actions()
		local act = acts[p.slot]
		if act ~= nil and act.enabled ~= false and type(act.on_press) == "function" then
			local ok, err = pcall(act.on_press)
			if not ok then
				vise.log("[Focus] action error on " .. p.id .. ": " .. tostring(err))
			end
			-- Callbacks can consume a pickup or replace the entire target. Never
			-- publish the old spec again after its unregister event.
			if targets[p.id] == t then emit_target(t, false) end
		end
	end)
end

-- Periodic lightweight sync: updates suppression flag & refreshes dynamic labels every 0.45s
function Focus.tick(dt: number, suppress: boolean?)
	local sup = suppress == true
	if sup ~= last_suppress then
		last_suppress = sup
		if vise and vise.events and vise.events.emit then
			pcall(vise.events.emit, "leonida_focus:suppress", { owner = script_owner_id, on = sup })
		end
	end

	sync_accum += dt
	if sync_accum < 0.45 then return end
	sync_accum = 0.0

	for id, spec in pairs(targets) do
		local has_ent = is_valid_ent(spec.entity)
		if has_ent or spec.pos ~= nil then
			if has_ent then
				if spec.is_object then
					Focus.prepare_object(spec.entity, spec.max_dist)
				else
					Focus.prepare_ped(spec.entity, spec.is_animal == true)
				end
			end
			emit_target(spec, false)
		elseif last_sent_sig[id] ~= nil then
			last_sent_sig[id] = nil
			if vise and vise.events and vise.events.emit then
				pcall(vise.events.emit, "leonida_focus:unreg", { id = id })
			end
		end
	end
end

return Focus
