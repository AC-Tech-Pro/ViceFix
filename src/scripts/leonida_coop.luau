--!strict
-- Leonida 6-Player Shared-World Co-Op Runtime (`scripts/leonida_coop.luau`)
--
-- Full shared-world Co-Op over native `vicefix_coop.asi` (WinSock2 UDP + WinMM 16kHz Mic & 3D Spatial Voice):
--   * Host or Join up to 6 players via compact Invite Codes (`VF-XXXX-IP:PORT`) with Clipboard Paste & Keyboard Entry.
--   * Host controls Max Players (2..6), Max Acceptable Ping (80..350ms), Friendly Fire (live invincible updates),
--     3D Proximity Voice & Story Act — broadcast live via `SessionRules`!
--   * Story-authentic playable roster (`cs_cal`, `cs_brian_heder`, `cs_tyrone_russo`, `cs_drequan`, `cs_boobie_ike`,
--     `cs_nastydimez_baelux`, `cs_nastydimez_roxyrashad`, `cs_raul`, plus co-protagonist Jason/Lucia opposite Host)
--     with binary-verified `PLAYER::_CHANGE_PLAYER_TO_PED` local visitor ped swap & safe restore on leave!
--   * Full replication: 30 Hz dead-reckoned ped locomotion/aim/shoot tasks, real selected weapon, real weather hash,
--     remote peer vehicles (`vis.veh` async spawn + exact seat sync), and live `friendly_fire` sync!
--   * Per-host-world persistent per-character BuckMe + properties CSV ledger (`coop_worlds/<world_id>.json`,
--     excluding Lucia per PH-13), with full local save/property snapshot & restore for visitors!
--   * Host-Only Main Missions + Smooth Interpolated Visitor Spectate Mode (20 Hz cam sync during missions).
--   * Real-time Phone Texting (`GameUI.phone.message`, instant KBM typing + controller quick SMS),
--     Real-time Phone Voice Calls (`GameUI.phone.call_show`/`call_end` + private PC mic channel),
--     3D Spatial Proximity Voice (`0..35m`, `[N]` PTT via `vise.input.is_key_down`), and BuckMe Wire Transfers!
--
-- Open Co-Op Hub anytime via `[F9]` or `LB + D-Pad Right`, OR Focus any connected friend in-world with `LT`!

local Roster = require("leonida_coop_roster")
local UI = require("ui_kit")
local Focus = require("leonida_npc_focus")
local G = require("leonida_ui")
local Discovery = require("leonida_discovery")
local Cleanup = require("leonida_cleanup")
local Protagonist = require("leonida_protagonist")

local ok_gui, GameUI = pcall(function()
	return require("game_ui")
end)

local NO_ENTITY = string.rep("\0", 16)
local WALLET = 0x96F2DE61
local BUCKME = 0x545AA73A
local JASON_HASH = Protagonist.JASON_MODEL
local LUCIA_HASH = Protagonist.LUCIA_MODEL
local PERSCHAR_JASON = Protagonist.PERSCHAR_JASON
local PERSCHAR_LUCIA = Protagonist.PERSCHAR_LUCIA
local WEAPON_UNARMED = 0xA2719263
local WEAPON_ACQUIRE_REASON = 0xE5191663
local FIRING_PATTERN_FULL_AUTO = 0xC6EE6B4C
local DOOR_FLAGS_PERMANENTLY_LOCKED = 0x01000001
local CAMERA_TYPE = vise.joaat("DEFAULT_SCRIPTED_CAMERA")
local ROT_ZYX = 2
local MAX_MENU_ROWS = 12
local COOP_STORAGE_ORIGIN = "vicefix_coop_vm"
local COOP_EVENT_ORIGIN = "vicefix_coop_net"

-- Non-colliding KBM hotkeys (`F9` avoids `F6` NativeFirstPerson.ini collision!)
local KEY_F9     = 0x78
local KEY_N      = 0x4E -- Push-to-Talk default key
local KEY_ENTER  = 0x0D
local KEY_BACK   = 0x08
local KEY_SHIFT  = 0x10
local KEY_ESC    = 0x1B
local KEY_SPACE  = 0x20
local KEY_OEM_1  = 0xBA -- ';' / ':'
local KEY_OEM_COMMA  = 0xBC -- ','
local KEY_OEM_MINUS  = 0xBD -- '-'
local KEY_OEM_PERIOD = 0xBE -- '.'
local KEY_OEM_2  = 0xBF -- '/' / '?'

local INPUT_COVER      = 0xD8F73058 -- LB / L1
local INPUT_RB         = vise.joaat("INPUT_FRONTEND_RB")
local INPUT_DPAD_RIGHT = 0xDEB34313

local SNAPSHOT_KEY = "leonida_coop_snapshot_v2"
local SETTINGS_KEY = "leonida_coop_settings_v1"

local function ncall(name: string, sig: string, ...: any): any
	local ok, r = pcall(vise.native.call, name, sig, ...)
	return if ok then r else nil
end

local function ncall3(name: string, sig: string, ...: any): (number?, number?, number?)
	local ok, x, y, z = pcall(vise.native.call, name, sig, ...)
	if ok and type(x) == "number" and type(y) == "number" and type(z) == "number" then return x, y, z end
	return nil, nil, nil
end

local function is_key_down(vk: number): boolean
	if vise and vise.input and vise.input.is_key_down then
		local ok, down = pcall(vise.input.is_key_down, vk)
		return ok and down == true
	end
	return false
end

local function exists(h: any): boolean
	return type(h) == "string" and #h == 16 and h ~= NO_ENTITY and ncall("ENTITY::DOES_ENTITY_EXIST", "h->b", h) == true
end

local function entity_model_str(h: string?): string
	if not exists(h) then return "" end
	return string.upper(tostring(ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", h) or ""))
end

local function normalize_model_hex(raw: string): string
	if raw == "" or raw == "0" or raw == "0x0" or raw == "0X0" then return "" end
	local up = string.upper(raw)
	if string.sub(up, 1, 2) == "0X" then
		return "0x" .. string.sub(up, 3)
	end
	return "0x" .. up
end

local function get_cash_account(acct: number): number
	local v = ncall("VISE::_ADD_CASH", "u32,i64->i64", acct, 0)
	return if type(v) == "number" and v == v then math.max(0, math.floor(v)) else 0
end

local function set_cash_account(acct: number, target: number)
	local cur = get_cash_account(acct)
	local delta = math.floor(target) - cur
	if delta ~= 0 then
		ncall("VISE::_ADD_CASH", "u32,i64->i64", acct, delta)
	end
end

local function get_buckme(): number
	return get_cash_account(BUCKME)
end

local function set_buckme(target: number)
	set_cash_account(BUCKME, target)
end

local function get_wallet(): number
	return get_cash_account(WALLET)
end

local function set_wallet(target: number)
	set_cash_account(WALLET, target)
end

local function who_is_player(): string
	return Protagonist.current()
end

local function play_snd(name: string)
	if UI.hooks and UI.hooks.sound then pcall(UI.hooks.sound, string.lower(name)) end
end

local function notice(title: string, body: string)
	if ok_gui and type(GameUI) == "table" and type(GameUI.notice) == "function" then
		pcall(GameUI.notice, "tip", title, body, { seconds = 5 })
	end
end

local function push_sms(sender: string, text: string)
	if ok_gui and type(GameUI) == "table" and type(GameUI.phone) == "table" and type(GameUI.phone.message) == "function" then
		pcall(GameUI.phone.message, { sender = sender, from = sender, title = sender, body = text, text = text })
	end
	notice("SMS — " .. sender, text)
end

local active_phone_call_id: number? = nil

local function show_native_call(caller: string, status_lbl: string, state_str: "ringing" | "connected")
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.phone) == "table") then return end
	if active_phone_call_id ~= nil and type(GameUI.phone.call_update) == "function" then
		pcall(GameUI.phone.call_update, active_phone_call_id, {
			caller = caller, status = status_lbl, state = state_str,
		})
	elseif type(GameUI.phone.call_show) == "function" then
		local okc, cid = pcall(GameUI.phone.call_show, {
			caller = caller, status = status_lbl, state = state_str,
		})
		if okc and type(cid) == "number" then active_phone_call_id = cid end
	end
end

local function end_native_call()
	if active_phone_call_id ~= nil and ok_gui and type(GameUI) == "table" and type(GameUI.phone) == "table"
		and type(GameUI.phone.call_end) == "function" then
		pcall(GameUI.phone.call_end, active_phone_call_id)
	end
	active_phone_call_id = nil
end

local function delete_entity_safe(h: string?)
	if not exists(h) then return end
	local e = h :: string
	Cleanup.delete_entity(e)
end

local function angle_lerp(a: number, b: number, t: number): number
	local diff = ((b - a + math.pi) % (math.pi * 2.0)) - math.pi
	return a + diff * math.clamp(t, 0.0, 1.0)
end

-- ============================================================================
-- Persistent Settings, Guest Properties CSV & Visitor Save Snapshot
-- ============================================================================
type CoopSettings = {
	player_name: string,
	port: number,
	max_players: number,
	max_ping_ms: number,
	friendly_fire: boolean,
	proximity_voice: boolean,
	mic_enabled: boolean,
	ptt_mode: boolean,
	story_stage: number,
	story_stage_override: boolean,
	last_invite: string,
	preferred_char: string,
}

local cfg: CoopSettings = {
	player_name = "VicePlayer",
	port = 27615,
	max_players = 6,
	max_ping_ms = 180,
	friendly_fire = false,
	proximity_voice = true,
	mic_enabled = true,
	ptt_mode = true,
	story_stage = 1,
	story_stage_override = false,
	last_invite = "VF-1000-127.0.0.1:27615",
	preferred_char = "cal",
}

do
	local ok, d = pcall(vise.storage.get, SETTINGS_KEY)
	if ok and type(d) == "table" then
		for k, v in pairs(d) do (cfg :: any)[k] = v end
	end
end

local function save_cfg()
	pcall(vise.storage.set, SETTINGS_KEY, cfg)
end

type VisitorSnapshot = {
	active: boolean,
	buckme: number,
	wallet: number?,
	x: number,
	y: number,
	z: number,
	char_before: string,
	weapon_hash: number?,
	ammo_type: number?,
	ammo_count: number?,
	clip_ammo: number?,
	owned_homes: { [string]: boolean }?,
	storage_v2: string?,
}

local visitor_snap: VisitorSnapshot? = nil
local visitor_orig_ped: string? = nil
local visitor_swap_ped: string? = nil
local guest_mission_guard_active = false
local guest_prev_save_writes: number? = nil
local pending_local_swap: {
	char_id: string,
	model: string,
	fallback: string,
	used_fallback: boolean,
	req_id: number?,
	elapsed: number,
}? = nil

-- Pending reliable BuckMe wires (deducted ONLY on BuckMeAck ok=true!)
type PendingWire = {
	tx_id: number,
	to_peer: number,
	target_name: string,
	amount: number,
	started_t: number,
}
local next_wire_tx_id = math.random(1000, 99999)
local pending_wires: { [number]: PendingWire } = {}

-- Guest-world persistent properties set (serialized as CSV to host WorldLedger, excluding Lucia)
local guest_props_set: { [string]: boolean } = {}

local function broadcast_storage_reload(blob: string, homes_map: { [string]: boolean }?, prev_homes_map: { [string]: boolean }?)
	if not (vise and vise.events and vise.events.emit) then return end
	if string.sub(blob, 1, 3) == "v2|" then
		pcall(vise.events.emit, "leonida:storage_changed", {
			count = 0,
			blob = blob,
			origin = COOP_STORAGE_ORIGIN,
		})
	end
	if homes_map ~= nil then
		local add_ids: { string } = {}
		local sold_ids: { string } = {}
		for hid, on in pairs(homes_map) do
			if on then table.insert(add_ids, hid) end
		end
		if prev_homes_map ~= nil then
			for hid, on in pairs(prev_homes_map) do
				if on and not homes_map[hid] then
					table.insert(sold_ids, hid)
				end
			end
		end
		pcall(vise.events.emit, "leonida:homestead_owned", {
			ids = add_ids,
			sold = sold_ids,
			origin = COOP_STORAGE_ORIGIN,
		})
	end
end

-- Guest-side Host-Only Main Mission & Autosave Suppression Guard (PH-19 & PH-20)
local function set_guest_isolation_guard(enable: boolean)
	if enable then
		if not guest_mission_guard_active then
			guest_mission_guard_active = true
			-- Binary-verified 1.0.2.1 (`0x03E90DF0`): MISC::SET_MISSION_FLAG(true) blocks
			-- ambient story mission trigger coronas AND suppresses automatic freeroam autosaves
			-- while visiting a Host's world!
			ncall("MISC::SET_MISSION_FLAG", "b->", true)
			local wc = ncall("VISE::_STORY_SAVE_WRITE_COUNT", "->u64")
			if type(wc) == "number" then guest_prev_save_writes = wc end
		end
	else
		if guest_mission_guard_active then
			guest_mission_guard_active = false
			-- Restore freeroam mission flag cleanly on leave (only if no native story mission active)
			if ncall("VISE::_IS_MISSION_ACTIVE", "->b") ~= true then
				ncall("MISC::SET_MISSION_FLAG", "b->", false)
			end
			guest_prev_save_writes = nil
		end
	end
end

local function parse_props_csv(csv: string)
	table.clear(guest_props_set)
	for tok in string.gmatch(csv, "[^,]+") do
		local clean = string.match(tok, "^%s*([%w_%-:]+)%s*$")
		if clean ~= nil and #clean > 0 then
			guest_props_set[clean] = true
		end
	end
end

local function collect_guest_props_csv(): string
	-- Merge any property/facility IDs owned in guest session into clean sorted CSV (<= 235 bytes)
	local oh_ok, oh = pcall(vise.storage.get, "owned_homes")
	if oh_ok and type(oh) == "table" then
		for k, v in pairs(oh) do
			if type(k) == "string" and v == true then
				guest_props_set["home:" .. k] = true
			end
		end
	end
	local st_ok, blob = pcall(vise.storage.get, "storage_v2")
	if st_ok and type(blob) == "string" and string.sub(blob, 1, 3) == "v2|" then
		local rest = string.sub(blob, 4)
		local bar = string.find(rest, "|", 1, true)
		local fstr = if bar ~= nil then string.sub(rest, 1, bar - 1) else rest
		for fid in string.gmatch(fstr, "[^,]+") do
			if fid ~= "" then
				guest_props_set["fac:" .. fid] = true
			end
		end
	end

	local list: { string } = {}
	for k, on in pairs(guest_props_set) do
		if on then table.insert(list, k) end
	end
	table.sort(list)
	local out = ""
	for _, item in ipairs(list) do
		local next_s = if out == "" then item else (out .. "," .. item)
		if #next_s > 235 then break end
		out = next_s
	end
	return out
end

local function apply_guest_props_to_storage(csv: string)
	parse_props_csv(csv)
	local homes: { [string]: boolean } = {}
	local facs: { string } = {}
	for key, on in pairs(guest_props_set) do
		if on then
			if string.sub(key, 1, 5) == "home:" then
				homes[string.sub(key, 6)] = true
			elseif string.sub(key, 1, 4) == "fac:" then
				table.insert(facs, string.sub(key, 5))
			else
				table.insert(facs, key)
			end
		end
	end
	table.sort(facs)
	local blob = "v2|" .. table.concat(facs, ",") .. "|"
	local prev_homes = if visitor_snap ~= nil then visitor_snap.owned_homes else nil
	pcall(vise.storage.set, "owned_homes", homes)
	pcall(vise.storage.set, "storage_v2", blob)
	-- Hot-reload live RAM caches in `leonida_storage.luau`, `leonida_safehouses.luau`, & `leonida_phone_apps.luau`!
	broadcast_storage_reload(blob, homes, prev_homes)
end

local function clone_bool_map(src: any): { [string]: boolean }?
	if type(src) ~= "table" then return nil end
	local dst: { [string]: boolean } = {}
	for k, v in pairs(src) do
		if type(k) == "string" and type(v) == "boolean" then dst[k] = v end
	end
	return dst
end

local function cancel_pending_local_swap()
	if pending_local_swap ~= nil then
		if pending_local_swap.req_id ~= nil then
			ncall("VISE::_CREATE_RELEASE", "u32->b", pending_local_swap.req_id)
		end
		pending_local_swap = nil
	end
end

local function resolve_perschar_ped(perschar_hash: number): string?
	local ok_ready, ready = pcall(vise.native.call, "PERSCHAR::_IS_PERSISTENT_CHARACTER_ENTITY_READY", "u32->b", perschar_hash)
	if ok_ready and ready == false then return nil end
	local ok_pc, pc = pcall(vise.native.call, "PERSCHAR::_QUERY_PERSCHAR_INDEX_FROM_HASH", "u32->h", perschar_hash)
	if ok_pc and vise.native.handle_valid(pc) then
		local ok_ped, ped = pcall(vise.native.call, "PERSCHAR::_GET_PERSCHAR_PED_INDEX", "h->h", pc)
		if ok_ped and exists(ped) then return ped :: string end
	end
	return nil
end

local function restore_local_player_ped(target_x: number?, target_y: number?, target_z: number?, char_before: string?)
	cancel_pending_local_swap()
	local restore_ped: string? = nil
	if exists(visitor_orig_ped) then
		restore_ped = visitor_orig_ped
	elseif char_before == "lucia" then
		restore_ped = resolve_perschar_ped(PERSCHAR_LUCIA)
	elseif char_before == "jason" then
		restore_ped = resolve_perschar_ped(PERSCHAR_JASON)
	end

	local cur_ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if restore_ped ~= nil and restore_ped ~= cur_ped then
		if target_x ~= nil and target_y ~= nil and target_z ~= nil and (target_x ~= 0.0 or target_y ~= 0.0) then
			ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", restore_ped, target_x, target_y, target_z, false, false, false, 0.0)
		end
		ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", restore_ped, false)
		ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", restore_ped, true)
		ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", restore_ped, false)
		local swapped = ncall("PLAYER::_CHANGE_PLAYER_TO_PED", "i32,h,b,b,b->b", 0, restore_ped, false, false, false)
		if swapped == true and exists(visitor_swap_ped) and visitor_swap_ped ~= restore_ped then
			delete_entity_safe(visitor_swap_ped)
		end
	elseif exists(visitor_swap_ped) and visitor_swap_ped ~= cur_ped then
		delete_entity_safe(visitor_swap_ped)
	end
	visitor_orig_ped = nil
	visitor_swap_ped = nil
end

local function start_local_character_swap(char_id: string)
	cancel_pending_local_swap()
	local ch = Roster.get(char_id)
	if ch == nil then return end

	local cur_ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(cur_ped) then return end
	if entity_model_str(cur_ped) == string.upper(ch.model) then return end

	if visitor_orig_ped == nil then
		visitor_orig_ped = cur_ped :: string
	end

	-- Protagonist Path A fast-path: resolve live partner/perschar ped first
	if ch.is_protagonist and ch.perschar_hash ~= nil then
		local partner = ncall("PLAYER::_GET_PARTNER_PED", "->h")
		local target: string? = nil
		if exists(partner) and entity_model_str(partner) == string.upper(ch.model) then
			target = partner :: string
		else
			target = resolve_perschar_ped(ch.perschar_hash)
		end
		if target ~= nil and target ~= cur_ped then
			local swapped = ncall("PLAYER::_CHANGE_PLAYER_TO_PED", "i32,h,b,b,b->b", 0, target, false, false, false)
			if swapped == true then return end
		end
	end

	-- Story companion / unspawned model: async tracked spawn -> safe PLAYER::_CHANGE_PLAYER_TO_PED
	ncall("STREAMING::REQUEST_MODEL", "u64,b->", ch.model, false)
	pending_local_swap = {
		char_id = char_id,
		model = ch.model,
		fallback = ch.fallback_model,
		used_fallback = false,
		req_id = nil,
		elapsed = 0.0,
	}
end

local function tick_local_character_swap(dt: number)
	local job = pending_local_swap
	if job == nil then return end
	job.elapsed += dt

	local cur_ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(cur_ped) then return end

	if job.req_id == nil then
		local active_mdl = if job.used_fallback then job.fallback else job.model
		if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", active_mdl) == true then
			local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", cur_ped, false)
			local hd = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", cur_ped) or 0.0
			if px and py and pz then
				local req = ncall("VISE::_CREATE_PED_TRACKED", "u64,v3,f32->u32", active_mdl, px + 0.5, py, pz, hd)
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", active_mdl)
				if type(req) == "number" and req ~= 0 then
					job.req_id = req
				else
					pending_local_swap = nil
				end
			end
		elseif job.elapsed > 5.0 then
			ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", active_mdl)
			if not job.used_fallback and job.fallback ~= job.model then
				job.used_fallback = true
				job.elapsed = 0.0
				ncall("STREAMING::REQUEST_MODEL", "u64,b->", job.fallback, false)
			else
				pending_local_swap = nil
			end
		end
	else
		local ok_r, res_code, new_ped = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", job.req_id)
		if ok_r and res_code == 2 and exists(new_ped) then
			ncall("VISE::_CREATE_RELEASE", "u32->b", job.req_id)
			pending_local_swap = nil

			ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", new_ped, true)
			ncall("ENTITY::SET_ENTITY_ALPHA", "h,i32,b->", new_ped, 255, false)
			local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", cur_ped, false)
			local hd = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", cur_ped) or 0.0
			if px and py and pz then
				ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", new_ped, px, py, pz, false, false, false, 0.0)
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", new_ped, hd)
			end
			ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", new_ped, true, true)
			if exists(visitor_orig_ped) then
				ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", visitor_orig_ped, true, true)
			end

			local swapped = ncall("PLAYER::_CHANGE_PLAYER_TO_PED", "i32,h,b,b,b->b", 0, new_ped, false, false, false)
			if swapped == true then
				if exists(visitor_swap_ped) and visitor_swap_ped ~= new_ped and visitor_swap_ped ~= visitor_orig_ped then
					delete_entity_safe(visitor_swap_ped)
				end
				visitor_swap_ped = new_ped :: string
				-- Park original protagonist ped safely hidden & frozen so it never despawns while guesting
				if exists(visitor_orig_ped) and visitor_orig_ped ~= new_ped then
					ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", visitor_orig_ped, false)
					ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", visitor_orig_ped, true)
					ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", visitor_orig_ped, true)
				end
			else
				delete_entity_safe(new_ped :: string)
			end
		elseif ok_r and (res_code == 3 or job.elapsed > 8.0) then
			ncall("VISE::_CREATE_RELEASE", "u32->b", job.req_id)
			pending_local_swap = nil
		end
	end
end

local function save_visitor_snapshot()
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	local px, py, pz = 0.0, 0.0, 0.0
	local snap_weapon: number? = nil
	local snap_ammo_type: number? = nil
	local snap_ammo_count: number? = nil
	local snap_clip_ammo: number? = nil
	if exists(ped) then
		local p = ped :: string
		local x, y, z = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", p, false)
		if x and y and z then px, py, pz = x, y, z end
		if visitor_orig_ped == nil then
			visitor_orig_ped = p
		end
		-- PH-20 / NR-12: Snapshot equipped weapon hash, ammo type, reserve ammo & clip ammo!
		local weap = ncall("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", p)
		if type(weap) == "number" and weap ~= 0 then
			snap_weapon = weap
			if weap ~= WEAPON_UNARMED then
				local guid = buffer.create(16)
				local has_guid = ncall("WEAPON::_GET_CURRENT_PED_WEAPON_GUID", "h,buf->b", p, guid) == true
				local atype: number = 0
				if has_guid then
					atype = tonumber(ncall("WEAPON::_GET_CURRENT_AMMO_TYPE_FROM_GUID", "h,buf->u32", p, guid)) or 0
				end
				if atype == 0 then
					atype = tonumber(ncall("WEAPON::GET_PED_AMMO_TYPE_FROM_WEAPON", "h,u32->u32", p, weap)) or 0
				end
				if atype == 0 then
					atype = tonumber(ncall("WEAPON::_GET_DEFAULT_AMMO_TYPE_FOR_WEAPON", "u32->u32", weap)) or 0
				end
				if atype ~= 0 then
					snap_ammo_type = atype
					local ac = ncall("WEAPON::GET_PED_AMMO_BY_TYPE", "h,u32->i32", p, atype)
					if type(ac) == "number" and ac >= 0 then
						snap_ammo_count = math.floor(ac)
					end
				end
				if has_guid then
					local loaded = buffer.create(4)
					if ncall("WEAPON::GET_AMMO_IN_CLIP_BY_INVENTORY_UID", "h,buf,buf->b", p, loaded, guid) == true then
						local clip_v = buffer.readi32(loaded, 0)
						if clip_v >= 0 then snap_clip_ammo = clip_v end
					end
				end
			end
		end
	end
	local ok_h, oh = pcall(vise.storage.get, "owned_homes")
	local ok_s, st = pcall(vise.storage.get, "storage_v2")
	visitor_snap = {
		active = true,
		buckme = get_buckme(),
		wallet = get_wallet(),
		x = px, y = py, z = pz,
		char_before = who_is_player(),
		weapon_hash = snap_weapon,
		ammo_type = snap_ammo_type,
		ammo_count = snap_ammo_count,
		clip_ammo = snap_clip_ammo,
		owned_homes = if ok_h then clone_bool_map(oh) else nil,
		storage_v2 = if ok_s and type(st) == "string" then st else nil,
	}
	pcall(vise.storage.set, SNAPSHOT_KEY, visitor_snap)
end

local function discard_visitor_snapshot()
	set_guest_isolation_guard(false)
	table.clear(pending_wires)
	visitor_snap = nil
	visitor_orig_ped = nil
	pcall(vise.storage.set, SNAPSHOT_KEY, { active = false })
end

local function restore_visitor_snapshot()
	set_guest_isolation_guard(false)
	table.clear(pending_wires)
	local snap = visitor_snap
	if snap == nil then
		local ok, d = pcall(vise.storage.get, SNAPSHOT_KEY)
		if ok and type(d) == "table" and d.active == true then snap = d end
	end
	if snap ~= nil and snap.active then
		restore_local_player_ped(snap.x, snap.y, snap.z, snap.char_before)
		set_buckme(snap.buckme)
		if type(snap.wallet) == "number" then
			set_wallet(snap.wallet)
		end
		local guest_homes_before: { [string]: boolean }? = nil
		local ok_gh, gh = pcall(vise.storage.get, "owned_homes")
		if ok_gh then guest_homes_before = clone_bool_map(gh) end

		local restore_homes = snap.owned_homes or {}
		local restore_blob = if type(snap.storage_v2) == "string" and string.sub(snap.storage_v2, 1, 3) == "v2|"
			then snap.storage_v2
			else "v2||"
		pcall(vise.storage.set, "owned_homes", restore_homes)
		pcall(vise.storage.set, "storage_v2", restore_blob)
		broadcast_storage_reload(restore_blob, restore_homes, guest_homes_before)

		table.clear(guest_props_set)
		local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
		if exists(ped) then
			local p = ped :: string
			if snap.x ~= 0.0 or snap.y ~= 0.0 then
				ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", p, snap.x, snap.y, snap.z, false, false, false, 0.0)
				ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", p, true)
				ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", p, false)
				ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", p, false)
			end
			-- PH-20 / NR-12: Restore visitor's exact equipped weapon & reserve/clip ammo!
			local rw = snap.weapon_hash
			if type(rw) == "number" and rw ~= 0 then
				if rw ~= WEAPON_UNARMED then
					ncall("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", p, rw, true, 0, false, false, 0)
					local after_w = tonumber(ncall("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", p)) or 0
					if after_w ~= rw then
						local give_n = if type(snap.ammo_count) == "number" and snap.ammo_count >= 0 then math.floor(snap.ammo_count) else 60
						ncall("WEAPON::_GIVE_WEAPON_COLLECTION_TO_PED", "h,u32,u32->", p, rw, give_n)
						ncall("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", p, rw, true, 0, false, false, 0)
					end
					local atype = if type(snap.ammo_type) == "number" then snap.ammo_type else 0
					if atype == 0 then
						atype = tonumber(ncall("WEAPON::GET_PED_AMMO_TYPE_FROM_WEAPON", "h,u32->u32", p, rw)) or 0
					end
					if atype == 0 then
						atype = tonumber(ncall("WEAPON::_GET_DEFAULT_AMMO_TYPE_FOR_WEAPON", "u32->u32", rw)) or 0
					end
					if atype ~= 0 and type(snap.ammo_count) == "number" and snap.ammo_count >= 0 then
						ncall("WEAPON::SET_PED_AMMO_BY_TYPE", "h,u32,i32,u32->", p, atype, math.floor(snap.ammo_count), WEAPON_ACQUIRE_REASON)
					end
					if type(snap.clip_ammo) == "number" and snap.clip_ammo >= 0 then
						local guid = buffer.create(16)
						if ncall("WEAPON::_GET_CURRENT_PED_WEAPON_GUID", "h,buf->b", p, guid) == true then
							ncall("WEAPON::SET_AMMO_IN_CLIP", "h,buf,i32->b", p, guid, math.floor(snap.clip_ammo))
						end
					end
				else
					ncall("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", p, WEAPON_UNARMED, true, 0, false, false, 0)
				end
			end
		end
		visitor_snap = nil
		pcall(vise.storage.set, SNAPSHOT_KEY, { active = false })
		notice("Returned to Local World", "Your personal character, Wallet, BuckMe, weapon/ammo & properties were restored untouched.")
	end
end

-- ============================================================================
-- Live Session State, Remote Peer Rendering & Smooth Spectate Mode
-- ============================================================================
type SessionStatus = {
	role: number, connected: boolean, invite_code: string, lan_invite_code: string,
	wan_ready: boolean, wan_ip: string, wan_port: number, upnp_mapped: boolean,
	port: number, world_id: string,
	host_char: string, story_stage: number,
	local_peer_id: number, peer_count: number, max_players: number, max_ping_ms: number,
	friendly_fire: boolean, proximity_voice: boolean, mic_active: boolean,
	call_state: number, call_peer_id: number,
}

local status: SessionStatus = {
	role = 0, connected = false, invite_code = "", lan_invite_code = "",
	wan_ready = false, wan_ip = "", wan_port = 0, upnp_mapped = false,
	port = 27615, world_id = "",
	host_char = "jason", story_stage = 1,
	local_peer_id = 0, peer_count = 0, max_players = 6, max_ping_ms = 180,
	friendly_fire = false, proximity_voice = true, mic_active = false,
	call_state = 0, call_peer_id = 0,
}

type RemotePeerState = {
	id: number, name: string, char_id: string,
	x: number, y: number, z: number, vx: number, vy: number, vz: number,
	h: number, hp: number, weapon: number, flags: number,
	veh_hash: string, veh_seat: number, ping: number, talking: boolean,
}

type RemotePeerVisual = {
	ped: string?,
	veh: string?,
	veh_model: string,
	veh_spawn_req: number?,
	veh_spawn_t: number,
	veh_seat: number,
	cur_char: string,
	cur_weapon: number,
	focus_id: string,
	x: number, y: number, z: number, h: number,
	spawn_req: number?,
	spawn_model: string?,
	fallback_model: string?,
	used_fallback: boolean,
	spawn_t: number,
	task_accum: number,
	combat_accum: number,
	last_invincible: boolean?,
}

local remote_peers: { [number]: RemotePeerState } = {}
local remote_vis: { [number]: RemotePeerVisual } = {}
local incoming_call_name: string = ""
local active_char_id: string = "jason"
local char_save_accum = 0.0
local local_tx_accum = 0.0
local world_tx_accum = 0.0
local last_synced_weather = 0
local pending_paste_auto_join = false

-- PH-12: Auto-detected Host story stage state (manual override still supported in Host Rules!)
local auto_story_stage: number = 1
local story_ach_stage: number = 0
local story_final_mission_done: boolean = false
local story_probe_accum: number = 13.5 -- probe shortly after entering world, then every 15s

-- PH-10 / PH-14: Shared World GameEvent state (wanted, casino alarm, shared doors, weather/clock)
type SharedDoorRec = { x: number, y: number, z: number, label: string, unlocked_local: boolean }
local shared_unlocked_doors: { [string]: SharedDoorRec } = {}
local last_local_wanted: number = 0
local wanted_poll_accum: number = 0.0
local wanted_suppress_t: number = 0.0
local last_host_weather: number = 0
local last_host_clock_min: number = -1
local last_guest_synced_buckme: number = -1

-- PH-14 / PH-16: Real 3D Phone Contacts registry for connected Co-Op peers
type PeerContactRec = {
	mode: "gameui" | "bridge",
	id: number,
	name: string,
	subtitle: string,
}
local peer_contacts: { [number]: PeerContactRec } = {}
local contact_sync_accum: number = 0.0

local spectating = false
local spectate_cam: number? = nil
local spec_tgt_x, spec_tgt_y, spec_tgt_z = 0.0, 0.0, 10.0
local spec_tgt_p, spec_tgt_yaw = 0.0, 0.0
local spec_cur_x, spec_cur_y, spec_cur_z = 0.0, 0.0, 10.0
local spec_cur_p, spec_cur_yaw = 0.0, 0.0

local typing_active = false
local typing_mode: "sms" | "invite" = "sms"
local typing_target_peer = 0
local typing_target_name = "Crew"
local typing_buf = ""
local key_prev: { [number]: boolean } = {}
local last_typing_preview_len = -1

local menu_active = false
local f9_held = false
local chord_held = false
local last_ptt_sent = false

local function emit(ev_name: string, payload: { [string]: any })
	if vise and vise.events and vise.events.emit then
		-- Multiplex all vicefix_coop:* commands through 1 single VISE C++ event callback slot!
		local op = string.match(ev_name, "^vicefix_coop:(.+)$")
		if op ~= nil then
			payload.op = op
			pcall(vise.events.emit, "vicefix_coop:cmd", payload)
		else
			pcall(vise.events.emit, ev_name, payload)
		end
	end
end

local function sync_remote_friendly_fire()
	local inv = not status.friendly_fire
	for _, vis in pairs(remote_vis) do
		if exists(vis.ped) and vis.last_invincible ~= inv then
			vis.last_invincible = inv
			ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", vis.ped, inv)
		end
	end
end

-- ============================================================================
-- PH-12: Auto-Detected Host Story Stage (`prologue` / `midgame` / `endgame` / `epilogue`)
-- ============================================================================
local function apply_detected_story_stage(stage: number)
	local clamped = math.clamp(math.floor(stage), 0, 3)
	auto_story_stage = clamped
	if not cfg.story_stage_override and cfg.story_stage ~= clamped then
		cfg.story_stage = clamped
		save_cfg()
		if status.role == 1 and status.connected then
			emit("vicefix_coop:host_cfg", {
				max_players = cfg.max_players,
				max_ping_ms = cfg.max_ping_ms,
				friendly_fire = cfg.friendly_fire,
				proximity_voice = cfg.proximity_voice,
				story_stage = cfg.story_stage,
			})
		end
	end
end

local function probe_gta_story_stage()
	local best = story_ach_stage
	if story_final_mission_done then
		best = 3
	end
	if best < 3 then
		-- Probe native GTA VI 1.0.2.1 story progression signals (all binary-verified & pcall-safe!)
		local j_unlk = ncall("PLAYER::_IS_STORY_CHARACTER_UNLOCKED", "u32->b", PERSCHAR_JASON) == true
		local l_unlk = ncall("PLAYER::_IS_STORY_CHARACTER_UNLOCKED", "u32->b", PERSCHAR_LUCIA) == true
		local partner = ncall("PLAYER::_GET_PARTNER_PED", "->h")
		if (j_unlk and l_unlk) or exists(partner) then
			best = math.max(best, 1)
		end
		-- Count unlocked mission news stories across story progression (AUDIO::IS_MISSION_NEWS_STORY_UNLOCKED)
		local unlocked_news = 0
		for idx = 0, 24 do
			if ncall("AUDIO::IS_MISSION_NEWS_STORY_UNLOCKED", "i32->b", idx) == true then
				unlocked_news += 1
			end
		end
		if unlocked_news >= 18 then
			best = math.max(best, 3)
		elseif unlocked_news >= 10 then
			best = math.max(best, 2)
		elseif unlocked_news >= 3 then
			best = math.max(best, 1)
		end
	end
	apply_detected_story_stage(best)
end

-- ============================================================================
-- PH-10 / PH-14: Safe Shared Door Unlock Helper (NR-17 Compliant!)
-- ============================================================================
local function try_unlock_shared_door_near(x: number, y: number, z: number): boolean
	if x == 0.0 and y == 0.0 and z == 0.0 then return false end
	local ok, did = pcall(vise.native.call, "VISE::_DOOR_FIND_NEAREST", "f32,f32,f32,f32->u64", x, y, z, 10.0)
	if ok and type(did) == "string" and did ~= "" and did ~= "0x0" and did ~= "0x0000000000000000" then
		local ok2, found, flags = pcall(vise.native.call, "VISE::_DOOR_GET_INFO", "u64->b,u32,f32,f32", did)
		if ok2 and found == true and flags ~= DOOR_FLAGS_PERMANENTLY_LOCKED then
			ncall("OBJECT::_REQUEST_SET_DOOR_FLAGS", "u64,b,i32,i32,i32->", did, true, 1, 0, 0)
			return true
		end
	end
	return false
end

-- ============================================================================
-- PH-14 / PH-16: Real 3D Phone Contacts Integration for Live Crew Calling
-- ============================================================================
local open_peer_actions_menu: (RemotePeerState) -> ()

local function dial_or_answer_peer(pid: number)
	local p = remote_peers[pid]
	if p == nil or not status.connected then
		notice("Co-Op Phone", "Crew member is no longer connected.")
		return
	end
	if status.call_state == 2 and status.call_peer_id == pid then
		emit("vicefix_coop:call_ctrl", { action = 2, target_peer = pid })
		show_native_call(p.name, "Connected (PC Mic)", "connected")
		play_snd("select")
		notice("Call Connected", "Speaking live with " .. p.name .. " via PC microphone.")
	elseif status.call_state == 3 and status.call_peer_id == pid then
		emit("vicefix_coop:call_ctrl", { action = 4, target_peer = pid })
		end_native_call()
		play_snd("back")
		notice("Co-Op Phone", "Call with " .. p.name .. " ended.")
	else
		emit("vicefix_coop:call_ctrl", { action = 1, target_peer = pid })
		show_native_call(p.name, "Calling...", "ringing")
		play_snd("select")
		notice("Co-Op Phone", "Dialing " .. p.name .. "...")
	end
end

local function bridge_phone_api(): any
	local gui = (vise :: any).gameui
	if type(gui) ~= "table" then return nil end
	if type(gui.available) == "function" then
		local ok_av, av = pcall(gui.available)
		if not (ok_av and av == true) then return nil end
	end
	if type(gui.phone) == "table" then return gui.phone end
	return nil
end

local function remove_peer_phone_contact(pid: number)
	local rec = peer_contacts[pid]
	if rec == nil then return end
	peer_contacts[pid] = nil
	if rec.mode == "gameui" then
		if ok_gui and type(GameUI) == "table" and type(GameUI.phone) == "table" and type(GameUI.phone.remove) == "function" then
			pcall(GameUI.phone.remove, "contact", rec.id)
		end
	else
		local bp = bridge_phone_api()
		if bp ~= nil and type(bp.contact_remove) == "function" then
			pcall(bp.contact_remove, rec.id)
		end
	end
end

local function clear_all_peer_phone_contacts()
	local ids: { number } = {}
	for pid in pairs(peer_contacts) do table.insert(ids, pid) end
	for _, pid in ipairs(ids) do
		remove_peer_phone_contact(pid)
	end
end

local function register_peer_phone_contact(p: RemotePeerState)
	local ch = Roster.get(p.char_id)
	local subtitle = "Co-Op · " .. (if ch ~= nil then ch.name else string.upper(p.char_id))
	local existing = peer_contacts[p.id]
	if existing ~= nil then
		if existing.name == p.name and existing.subtitle == subtitle then return end
		remove_peer_phone_contact(p.id)
	end

	local pid_cap = p.id
	-- Path 1: Canonical VISE `GameUI.phone.contact(...)` facade
	if ok_gui and type(GameUI) == "table" and type(GameUI.phone) == "table" and type(GameUI.phone.contact) == "function" then
		local ok_c, cid = pcall(GameUI.phone.contact, {
			name = p.name,
			subtitle = subtitle,
			on_call = function(_contact_id: number)
				dial_or_answer_peer(pid_cap)
			end,
		})
		if ok_c and type(cid) == "number" and cid > 0 then
			peer_contacts[p.id] = { mode = "gameui", id = cid, name = p.name, subtitle = subtitle }
			return
		end
	end

	-- Path 2: Direct VISE native phone bridge (`vise.gameui.phone.contact_add` / `contact_poll`)
	local bp = bridge_phone_api()
	if bp ~= nil and type(bp.contact_add) == "function" then
		local ok_b, cid = pcall(bp.contact_add, p.name, subtitle, nil, nil, true)
		if ok_b and type(cid) == "number" and cid > 0 then
			peer_contacts[p.id] = { mode = "bridge", id = cid, name = p.name, subtitle = subtitle }
		end
	end
end

local function tick_peer_phone_contacts(dt: number)
	if not status.connected then
		if next(peer_contacts) ~= nil then clear_all_peer_phone_contacts() end
		return
	end
	contact_sync_accum += dt
	if contact_sync_accum >= 1.5 then
		contact_sync_accum = 0.0
		for pid, rp in pairs(remote_peers) do
			if peer_contacts[pid] == nil then
				register_peer_phone_contact(rp)
			end
		end
		for pid in pairs(peer_contacts) do
			if remote_peers[pid] == nil then
				remove_peer_phone_contact(pid)
			end
		end
	end

	-- Poll direct-bridge contacts (`gameui` contacts are already polled inside `GameUI.update()`)
	local bp = bridge_phone_api()
	if bp == nil or type(bp.contact_poll) ~= "function" then return end
	for pid, rec in pairs(peer_contacts) do
		if rec.mode == "bridge" then
			local ok_p, ev = pcall(bp.contact_poll, rec.id)
			if ok_p and type(ev) == "table" then
				if ev.kind == "call" then
					dial_or_answer_peer(pid)
				elseif ev.kind == "select" then
					local rp = remote_peers[pid]
					if rp ~= nil and not menu_active then
						open_peer_actions_menu(rp)
					end
				end
			end
		end
	end
end

local function stop_spectate()
	if not spectating then return end
	spectating = false
	if spectate_cam ~= nil then
		ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, true, 600, true, false, 0)
		ncall("CAMERA::DESTROY_CAM", "i32,b->", spectate_cam, false)
		spectate_cam = nil
	end
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) then
		ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, true)
		ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, false)
		ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, false)
	end
	notice("Main Mission Complete", "Returned to playable shared open world!")
end

local function update_spectate_target(cx: number, cy: number, cz: number, pitch: number, yaw: number)
	spec_tgt_x, spec_tgt_y, spec_tgt_z = cx, cy, cz
	spec_tgt_p, spec_tgt_yaw = pitch, yaw

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not spectating then
		spectating = true
		spec_cur_x, spec_cur_y, spec_cur_z = cx, cy, cz
		spec_cur_p, spec_cur_yaw = pitch, yaw
		if exists(ped) then
			ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true)
			ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, false)
			ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true)
		end
		local cam = ncall("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
			CAMERA_TYPE, cx, cy, cz, pitch, 0.0, yaw, 55.0, true, ROT_ZYX)
		if type(cam) == "number" and cam ~= 0 then
			spectate_cam = cam
			ncall("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 700, true, false, 0)
		end
		notice("Host Started Main Mission", "Watching Host in Spectate Mode — you'll resume play when the mission ends.")
	end
end

local function tick_spectate_interp(dt: number)
	if not spectating or spectate_cam == nil then return end
	local a = math.min(1.0, dt * 10.0)
	spec_cur_x += (spec_tgt_x - spec_cur_x) * a
	spec_cur_y += (spec_tgt_y - spec_cur_y) * a
	spec_cur_z += (spec_tgt_z - spec_cur_z) * a
	spec_cur_p += (spec_tgt_p - spec_cur_p) * a
	spec_cur_yaw = angle_lerp(spec_cur_yaw, spec_tgt_yaw, a)

	-- Binary-verified GTA VI 1.0.2.1 signatures (trailing bool false + 6-arg coords)
	ncall("CAMERA::SET_CAM_COORD", "i32,v3,b->", spectate_cam, spec_cur_x, spec_cur_y, spec_cur_z, false)
	ncall("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", spectate_cam, spec_cur_p, 0.0, spec_cur_yaw, ROT_ZYX, false)
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if exists(ped) then
		ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, spec_cur_x, spec_cur_y, spec_cur_z + 18.0, false, false, false, 0.0)
	end
end

local function cleanup_remote_visual(pid: number)
	remove_peer_phone_contact(pid)
	local vis = remote_vis[pid]
	if vis == nil then return end
	Focus.unregister(vis.focus_id)
	if vis.spawn_req ~= nil then ncall("VISE::_CREATE_RELEASE", "u32->b", vis.spawn_req) end
	if vis.veh_spawn_req ~= nil then ncall("VISE::_CREATE_RELEASE", "u32->b", vis.veh_spawn_req) end
	delete_entity_safe(vis.ped)
	delete_entity_safe(vis.veh)
	remote_vis[pid] = nil
end

local function cleanup_all_remotes()
	clear_all_peer_phone_contacts()
	for pid in pairs(remote_vis) do
		cleanup_remote_visual(pid)
	end
	table.clear(remote_peers)
	table.clear(shared_unlocked_doors)
	last_local_wanted = 0
	wanted_suppress_t = 0.0
	last_host_weather = 0
	last_host_clock_min = -1
	last_guest_synced_buckme = -1
end

-- ============================================================================
-- Native 2-Arg `GameUI.menu` Helpers (Strict <= 12 Rows & Zero UI Deadlock!)
-- ============================================================================
local open_coop_menu: () -> ()

local function show_native_menu(_title: string, choices: { string }, actions: { () -> () })
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	if menu_active or G.is_other_ui_active("vicefix_coop") then return end
	if #choices == 0 then return end
	if not G.ui_acquire("vicefix_coop", "menu") then return end

	-- GTA VI hides ListMenu rows if cinematic cam is rendering; exit once ONLY when active!
	if ncall("CAMERA::IS_CINEMATIC_CAM_RENDERING", "->b") == true then
		ncall("CAMERA::_TRIGGER_CINEMATIC_CAM_EXIT", "->")
	end

	-- Hard cap at MAX_MENU_ROWS (12) per `game_ui.luau:612`
	local rows: { string } = {}
	local act_cap: { () -> () } = {}
	local count = math.min(#choices, MAX_MENU_ROWS)
	for i = 1, count do
		rows[i] = choices[i]
		act_cap[i] = actions[i]
	end

	menu_active = true
	local ok_call, ok_open = pcall(GameUI.menu, rows, {
		highlight = 1,
		stay_open = false,
		on_select = function(idx: number)
			menu_active = false
			G.ui_release("vicefix_coop")
			if type(idx) == "number" and idx >= 1 and idx <= #act_cap and type(act_cap[idx]) == "function" then
				act_cap[idx]()
			end
		end,
		on_cancel = function()
			menu_active = false
			G.ui_release("vicefix_coop")
			play_snd("back")
		end,
	})
	if not (ok_call and ok_open == true) then
		menu_active = false
		G.ui_release("vicefix_coop")
	else
		play_snd("select")
	end
end

local function start_kbm_typing(mode: "sms" | "invite", target_peer: number, target_name: string)
	typing_active = true
	typing_mode = mode
	typing_target_peer = target_peer
	typing_target_name = target_name
	typing_buf = if mode == "invite" then "VF-" else ""
	last_typing_preview_len = -1
	table.clear(key_prev)
	-- Seed ENTER/ESC as already held so the key that selected the menu doesn't instantly submit!
	key_prev[KEY_ENTER] = true
	key_prev[KEY_ESC] = true
	if mode == "invite" then
		notice("Enter Invite Code", "Type VF-XXXX-IP:PORT on keyboard (starting with VF-) — [ENTER] Join, [ESC] Cancel.")
	else
		notice("Texting " .. target_name, "Type on your PC keyboard now — [ENTER] Send, [ESC] Cancel.")
	end
end

-- Controller-friendly Free-Text Character Composer & Phrase Builder (`PH-17`:
-- lets gamepad players compose arbitrary custom messages & invite codes via native
-- D-Pad `GameUI.menu` screens <= 12 rows alongside instant KBM free-texting!)
local open_text_composer_menu: (number, string) -> ()
local open_join_invite_menu: () -> ()
local open_controller_phrase_builder: (number, string, string) -> ()
local open_controller_freetext_composer: ("sms" | "invite", number, string, string, boolean) -> ()

local function open_char_group_submenu(
	mode: "sms" | "invite",
	target_peer: number,
	target_name: string,
	draft: string,
	uppercase: boolean,
	group_id: string
)
	local max_len = if mode == "invite" then 40 else 180
	local grp: any = nil
	for _, g in ipairs(Roster.CHAR_GROUPS) do
		if g.id == group_id then grp = g; break end
	end
	if grp == nil then
		open_controller_freetext_composer(mode, target_peer, target_name, draft, uppercase)
		return
	end

	local choices: { string } = {}
	local actions: { () -> () } = {}
	local is_letter_group = (group_id == "af" or group_id == "gl" or group_id == "mr" or group_id == "sz")
	for _, raw_ch in ipairs(grp.chars) do
		local ch_add = if is_letter_group and not uppercase and mode == "sms"
			then string.lower(raw_ch)
			else raw_ch
		table.insert(choices, "Insert [ " .. ch_add .. " ]")
		table.insert(actions, function()
			local next_d = if #draft < max_len then (draft .. ch_add) else draft
			play_snd("select")
			notice("Draft -> " .. target_name, if #next_d > 0 then next_d else "(empty)")
			open_controller_freetext_composer(mode, target_peer, target_name, next_d, uppercase)
		end)
	end

	-- Keep every submenu strictly <= 12 rows (`MAX_MENU_ROWS`)
	if group_id == "num" then
		table.insert(choices, "Symbols (! ? . , - : $ /)")
		table.insert(actions, function()
			open_char_group_submenu(mode, target_peer, target_name, draft, uppercase, "sym")
		end)
	elseif group_id == "sym" then
		table.insert(choices, "Numbers (0 – 9)")
		table.insert(actions, function()
			open_char_group_submenu(mode, target_peer, target_name, draft, uppercase, "num")
		end)
		table.insert(choices, "Backspace")
		table.insert(actions, function()
			local next_d = if #draft > 0 then string.sub(draft, 1, #draft - 1) else ""
			play_snd("back")
			open_controller_freetext_composer(mode, target_peer, target_name, next_d, uppercase)
		end)
	else
		if mode == "sms" then
			table.insert(choices, "Insert [ Space ]")
			table.insert(actions, function()
				local next_d = if #draft < max_len then (draft .. " ") else draft
				play_snd("select")
				open_controller_freetext_composer(mode, target_peer, target_name, next_d, uppercase)
			end)
		end
		table.insert(choices, "Backspace")
		table.insert(actions, function()
			local next_d = if #draft > 0 then string.sub(draft, 1, #draft - 1) else ""
			play_snd("back")
			open_controller_freetext_composer(mode, target_peer, target_name, next_d, uppercase)
		end)
	end

	table.insert(choices, "Back to Composer")
	table.insert(actions, function()
		open_controller_freetext_composer(mode, target_peer, target_name, draft, uppercase)
	end)
	show_native_menu(grp.label .. " — " .. (if #draft > 0 then draft else "(empty)"), choices, actions)
end

open_controller_freetext_composer = function(
	mode: "sms" | "invite",
	target_peer: number,
	target_name: string,
	draft: string,
	uppercase: boolean
)
	local max_len = if mode == "invite" then 40 else 180
	local preview = if #draft > 34 then ("..." .. string.sub(draft, #draft - 31)) else draft
	local send_lbl = if #draft > 0
		then ((if mode == "invite" then "JOIN: \"" else "SEND: \"") .. preview .. "\"")
		else "Draft: (empty — pick letters below)"

	-- Strictly 11 rows <= MAX_MENU_ROWS (12)!
	local choices: { string } = {
		send_lbl,
		"Letters A – F",
		"Letters G – L",
		"Letters M – R",
		"Letters S – Z",
		"Numbers & Symbols (0–9 ! ? . : -)",
		if mode == "invite" then "Insert Dash [ - ] / Colon [ : ]" else "Space",
		"Backspace",
		"Case: " .. (if uppercase or mode == "invite" then "UPPERCASE" else "lowercase") .. " (Toggle)",
		"Clear Draft",
		"Back",
	}
	local actions: { () -> () } = {
		function()
			if #draft == 0 then
				open_char_group_submenu(mode, target_peer, target_name, draft, uppercase, "af")
				return
			end
			if mode == "invite" then
				local code = string.upper(draft)
				cfg.last_invite = code
				save_cfg()
				save_visitor_snapshot()
				emit("vicefix_coop:join", {
					invite = code,
					player_name = cfg.player_name,
					char_id = cfg.preferred_char,
					buckme = get_buckme(),
				})
				play_snd("select")
				notice("Joining Invite Code", code)
			else
				emit("vicefix_coop:send_text", { to_peer = target_peer, text = draft })
				play_snd("select")
				notice("SMS Sent -> " .. target_name, draft)
			end
		end,
		function() open_char_group_submenu(mode, target_peer, target_name, draft, uppercase, "af") end,
		function() open_char_group_submenu(mode, target_peer, target_name, draft, uppercase, "gl") end,
		function() open_char_group_submenu(mode, target_peer, target_name, draft, uppercase, "mr") end,
		function() open_char_group_submenu(mode, target_peer, target_name, draft, uppercase, "sz") end,
		function() open_char_group_submenu(mode, target_peer, target_name, draft, uppercase, "num") end,
		function()
			if mode == "invite" then
				open_char_group_submenu(mode, target_peer, target_name, draft, uppercase, "sym")
			else
				local next_d = if #draft < max_len then (draft .. " ") else draft
				play_snd("select")
				open_controller_freetext_composer(mode, target_peer, target_name, next_d, uppercase)
			end
		end,
		function()
			local next_d = if #draft > 0 then string.sub(draft, 1, #draft - 1) else ""
			play_snd("back")
			open_controller_freetext_composer(mode, target_peer, target_name, next_d, uppercase)
		end,
		function()
			open_controller_freetext_composer(mode, target_peer, target_name, draft, not uppercase)
		end,
		function()
			local reset_d = if mode == "invite" then "VF-" else ""
			open_controller_freetext_composer(mode, target_peer, target_name, reset_d, uppercase)
		end,
		function()
			if mode == "invite" then
				open_join_invite_menu()
			else
				open_text_composer_menu(target_peer, target_name)
			end
		end,
	}
	local hdr = (if mode == "invite" then "D-PAD INVITE: " else "D-PAD TEXT: ")
		.. (if #preview > 0 then preview else string.upper(target_name))
	show_native_menu(hdr, choices, actions)
end

local function open_phrase_pack_menu(target_peer: number, target_name: string, draft: string, pack_key: "actions" | "locations" | "crew", title: string)
	local pack: { string } = (Roster.PHRASE_PACKS :: any)[pack_key] or {}
	local choices: { string } = {}
	local actions: { () -> () } = {}
	for _, phrase in ipairs(pack) do
		local ph = phrase
		table.insert(choices, "+ " .. ph)
		table.insert(actions, function()
			local next_draft = if #draft == 0 then ph else (draft .. " " .. ph)
			if #next_draft > 180 then next_draft = string.sub(next_draft, 1, 180) end
			play_snd("select")
			open_controller_phrase_builder(target_peer, target_name, next_draft)
		end)
	end
	table.insert(choices, "Back to Phrase Builder")
	table.insert(actions, function()
		open_controller_phrase_builder(target_peer, target_name, draft)
	end)
	show_native_menu(title, choices, actions)
end

open_controller_phrase_builder = function(target_peer: number, target_name: string, draft: string)
	local preview = if #draft > 0 then draft else "(empty draft — pick phrases below)"
	local choices: { string } = {
		if #draft > 0 then ("SEND: \"" .. preview .. "\"") else "Draft: (pick Action / Location / Crew)",
		"Add Action Phrase (On my way, Follow me, Need backup...)",
		"Add Location Phrase (Ocean Beach, Casino, Y Hotel, VCIA...)",
		"Add Crew / Heist Detail (Cops hot, Bring guns, Sending BuckMe...)",
		"Clear Draft",
		"Back to Quick Replies",
	}
	local actions: { () -> () } = {
		function()
			if #draft > 0 then
				emit("vicefix_coop:send_text", { to_peer = target_peer, text = draft })
				play_snd("select")
				notice("SMS Sent -> " .. target_name, draft)
			else
				open_phrase_pack_menu(target_peer, target_name, draft, "actions", "PICK ACTION PHRASE")
			end
		end,
		function() open_phrase_pack_menu(target_peer, target_name, draft, "actions", "PICK ACTION PHRASE") end,
		function() open_phrase_pack_menu(target_peer, target_name, draft, "locations", "PICK LOCATION PHRASE") end,
		function() open_phrase_pack_menu(target_peer, target_name, draft, "crew", "PICK CREW / HEIST DETAIL") end,
		function() open_controller_phrase_builder(target_peer, target_name, "") end,
		function() open_text_composer_menu(target_peer, target_name) end,
	}
	show_native_menu("PHRASE BUILDER — " .. string.upper(target_name), choices, actions)
end

local function open_more_quick_texts_menu(target_peer: number, target_name: string)
	local choices: { string } = {}
	local actions: { () -> () } = {}
	for _, qt in ipairs(Roster.EXTRA_QUICK_TEXTS) do
		local msg = qt
		table.insert(choices, msg)
		table.insert(actions, function()
			emit("vicefix_coop:send_text", { to_peer = target_peer, text = msg })
			play_snd("select")
			notice("SMS Sent -> " .. target_name, msg)
		end)
	end
	table.insert(choices, "Build Custom Phrase (Controller Builder)")
	table.insert(actions, function() open_controller_phrase_builder(target_peer, target_name, "") end)
	table.insert(choices, "Back to Quick Replies")
	table.insert(actions, function() open_text_composer_menu(target_peer, target_name) end)
	show_native_menu("MORE QUICK REPLIES — " .. string.upper(target_name), choices, actions)
end

open_text_composer_menu = function(target_peer: number, target_name: string)
	-- Strictly 12 rows (1 KBM + 1 D-Pad Free-Text + 1 Phrase Picker + 1 More Replies + 8 Quick Texts = 12 == MAX_MENU_ROWS)
	local choices: { string } = {
		"Type Free Text Now (PC Keyboard Instant)",
		"Controller Free-Text Composer (A–Z / 0–9)",
		"Controller Phrase Builder (Actions / Places)",
		"More Quick Replies (Page 2 ->)",
	}
	local actions: { () -> () } = {
		function() start_kbm_typing("sms", target_peer, target_name) end,
		function() open_controller_freetext_composer("sms", target_peer, target_name, "", true) end,
		function() open_controller_phrase_builder(target_peer, target_name, "") end,
		function() open_more_quick_texts_menu(target_peer, target_name) end,
	}
	for _, qt in ipairs(Roster.QUICK_TEXTS) do
		local msg = qt
		table.insert(choices, msg)
		table.insert(actions, function()
			emit("vicefix_coop:send_text", { to_peer = target_peer, text = msg })
			play_snd("select")
			notice("SMS Sent -> " .. target_name, msg)
		end)
	end
	show_native_menu("CO-OP PHONE TEXT — " .. string.upper(target_name), choices, actions)
end

local function pending_buckme_reserved(): number
	local sum = 0
	for _, w in pairs(pending_wires) do sum += w.amount end
	return sum
end

local function open_buckme_menu(target_peer: number, target_name: string)
	local bal = get_buckme()
	local reserved = pending_buckme_reserved()
	local avail = math.max(0, bal - reserved)
	local amounts = { 500, 2500, 10000, 50000, 100000 }
	local choices: { string } = {}
	local actions: { () -> () } = {}
	for _, amt in ipairs(amounts) do
		local a = amt
		table.insert(choices, string.format("Wire $%d to %s  (Avail: $%d)", a, target_name, avail))
		table.insert(actions, function()
			local cur_avail = math.max(0, get_buckme() - pending_buckme_reserved())
			if cur_avail < a then
				play_snd("back"); notice("BuckMe", "Insufficient available BuckMe balance."); return
			end
			-- Sync latest balance to Host before wire so Host-authoritative check reflects earned cash
			if status.role == 2 and pending_buckme_reserved() == 0 then
				local live_bal = get_buckme()
				if live_bal ~= last_guest_synced_buckme then
					last_guest_synced_buckme = live_bal
					emit("vicefix_coop:char_save", {
						char_id = active_char_id,
						buckme = live_bal,
						props = if active_char_id ~= "lucia" then collect_guest_props_csv() else "",
					})
				end
			end
			-- Atomic pending transfer (PH-15): do NOT deduct cash until BuckMeAck confirms delivery!
			next_wire_tx_id += 1
			local tx = next_wire_tx_id
			pending_wires[tx] = {
				tx_id = tx,
				to_peer = target_peer,
				target_name = target_name,
				amount = a,
				started_t = vise.time.clock(),
			}
			emit("vicefix_coop:send_buckme", { tx_id = tx, to_peer = target_peer, amount = a, memo = "Crew Wire" })
			play_snd("select")
			notice("BuckMe Pending...", string.format("Sending $%d to %s (awaiting confirmation)...", a, target_name))
		end)
	end
	show_native_menu("BUCKME TRANSFER — " .. string.upper(target_name), choices, actions)
end

open_peer_actions_menu = function(p: RemotePeerState)
	local in_call = (status.call_state == 3 and status.call_peer_id == p.id)
	local choices: { string } = {
		if in_call then "Hang Up Phone Call" else ("Call " .. p.name .. " (Real-Time PC Mic)"),
		"Send Phone Text to " .. p.name,
		"Transfer BuckMe Cash to " .. p.name,
		string.format("Set GPS Waypoint to %s (%dms)", p.name, p.ping),
	}
	local actions: { () -> () } = {
		function()
			dial_or_answer_peer(p.id)
		end,
		function() open_text_composer_menu(p.id, p.name) end,
		function() open_buckme_menu(p.id, p.name) end,
		function()
			ncall("HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32->", p.x, p.y)
			notice("GPS Set", "Navigating to " .. p.name .. ".")
		end,
	}
	show_native_menu(string.upper(p.name) .. " (" .. string.upper(p.char_id) .. ")", choices, actions)
end

local function open_char_picker_menu()
	local choices: { string } = {}
	local actions: { () -> () } = {}
	local effective_stage = if status.connected then status.story_stage else cfg.story_stage
	local host_ch = if status.role == 2 then status.host_char else ""
	local avail = Roster.available_for_stage(effective_stage, host_ch)
	for _, ch in ipairs(avail) do
		local c = ch
		local sel_tag = if cfg.preferred_char == c.id then " [Selected]" else ""
		table.insert(choices, c.name .. sel_tag .. " — " .. c.role)
		table.insert(actions, function()
			cfg.preferred_char = c.id
			save_cfg()
			play_snd("select")
			local ledger_note = if c.persist_ledger
				then "persistent BuckMe & properties per Host world!"
				else "uses live co-protagonist session (no separate guest ledger)."
			notice("Co-Op Character Selected", c.name .. " — " .. ledger_note)
		end)
	end
	show_native_menu("SELECT CO-OP CREW CHARACTER", choices, actions)
end

local function open_crew_list_menu()
	local choices: { string } = {}
	local actions: { () -> () } = {}
	for _, rp in pairs(remote_peers) do
		local peer = rp
		table.insert(choices, string.format("%s [%s] — %dms%s", peer.name, string.upper(peer.char_id), peer.ping, if peer.talking then " [MIC]" else ""))
		table.insert(actions, function() open_peer_actions_menu(peer) end)
	end
	if #choices == 0 then
		table.insert(choices, "No friends connected yet — share Invite Code!")
		table.insert(actions, function()
			if status.role == 1 then emit("vicefix_coop:copy_invite", {}) end
		end)
	end
	table.insert(choices, "Back to Co-Op Hub")
	table.insert(actions, function() open_coop_menu() end)
	show_native_menu("CONNECTED CO-OP CREW", choices, actions)
end

open_join_invite_menu = function()
	local choices: { string } = {
		"Paste Invite Code from Clipboard & Join",
		"Type Invite Code (PC Keyboard): VF-XXXX-IP:PORT",
		"Enter Invite Code (Controller D-Pad)",
		"Join Last Invite (" .. cfg.last_invite .. ")",
		"Back to Co-Op Hub",
	}
	local actions: { () -> () } = {
		function()
			pending_paste_auto_join = true
			emit("vicefix_coop:paste_invite", { auto_join = false })
		end,
		function()
			start_kbm_typing("invite", 0, "Invite Code")
		end,
		function()
			open_controller_freetext_composer("invite", 0, "Invite Code", "VF-", true)
		end,
		function()
			save_visitor_snapshot()
			emit("vicefix_coop:join", {
				invite = cfg.last_invite,
				player_name = cfg.player_name,
				char_id = cfg.preferred_char,
				buckme = get_buckme(),
			})
		end,
		function() open_coop_menu() end,
	}
	show_native_menu("JOIN FRIEND'S SHARED WORLD", choices, actions)
end

local function open_rules_and_voice_menu()
	local st_lbl = Roster.stage_label(cfg.story_stage) .. (if cfg.story_stage_override then " [Manual]" else " [Auto]")
	local choices: { string } = {
		string.format("Max Players: %d  (Cycle 2–6)", cfg.max_players),
		string.format("Max Acceptable Ping: %dms  (Cycle)", cfg.max_ping_ms),
		"Host Story Stage: " .. st_lbl,
		"Friendly Fire: " .. (if cfg.friendly_fire then "ON" else "OFF"),
		"Physical Mic: " .. (if cfg.mic_enabled then "ON" else "MUTED"),
		"Mic Mode: " .. (if cfg.ptt_mode then "Push-to-Talk [N]" else "Open Mic"),
		"3D Spatial Proximity Voice (0–35m): " .. (if cfg.proximity_voice then "ON" else "OFF"),
		"Back to Co-Op Hub",
	}
	local actions: { () -> () } = {
		function()
			cfg.max_players = if cfg.max_players >= 6 then 2 else cfg.max_players + 1
			save_cfg()
			emit("vicefix_coop:host_cfg", {
				max_players = cfg.max_players, max_ping_ms = cfg.max_ping_ms,
				friendly_fire = cfg.friendly_fire, proximity_voice = cfg.proximity_voice,
				story_stage = cfg.story_stage,
			})
			notice("Co-Op Rules", "Max Players set to " .. tostring(cfg.max_players))
		end,
		function()
			local steps = { 80, 120, 180, 250, 350 }
			local nxt = 180
			for i, v in ipairs(steps) do if v == cfg.max_ping_ms then nxt = steps[(i % #steps) + 1]; break end end
			cfg.max_ping_ms = nxt; save_cfg()
			emit("vicefix_coop:host_cfg", {
				max_players = cfg.max_players, max_ping_ms = cfg.max_ping_ms,
				friendly_fire = cfg.friendly_fire, proximity_voice = cfg.proximity_voice,
				story_stage = cfg.story_stage,
			})
			notice("Co-Op Rules", "Host Max Ping gate set to " .. tostring(cfg.max_ping_ms) .. "ms")
		end,
		function()
			-- Cycle cleanly: Auto -> Prologue (0) -> Midgame (1) -> Endgame (2) -> Epilogue (3) -> Auto
			if not cfg.story_stage_override then
				cfg.story_stage_override = true
				cfg.story_stage = 0
			elseif cfg.story_stage < 3 then
				cfg.story_stage += 1
			else
				cfg.story_stage_override = false
				cfg.story_stage = auto_story_stage
			end
			save_cfg()
			emit("vicefix_coop:host_cfg", {
				max_players = cfg.max_players, max_ping_ms = cfg.max_ping_ms,
				friendly_fire = cfg.friendly_fire, proximity_voice = cfg.proximity_voice,
				story_stage = cfg.story_stage,
			})
			local mode_tag = if cfg.story_stage_override then "Manual Override" else "Auto-Detected"
			notice("Co-Op Roster Stage (" .. mode_tag .. ")", Roster.stage_label(cfg.story_stage))
		end,
		function()
			cfg.friendly_fire = not cfg.friendly_fire; save_cfg()
			status.friendly_fire = cfg.friendly_fire
			sync_remote_friendly_fire()
			emit("vicefix_coop:host_cfg", {
				max_players = cfg.max_players, max_ping_ms = cfg.max_ping_ms,
				friendly_fire = cfg.friendly_fire, proximity_voice = cfg.proximity_voice,
				story_stage = cfg.story_stage,
			})
			notice("Co-Op Rules", "Friendly Fire: " .. (if cfg.friendly_fire then "ON" else "OFF"))
		end,
		function()
			cfg.mic_enabled = not cfg.mic_enabled; save_cfg()
			emit("vicefix_coop:voice_cfg", { mic_enabled = cfg.mic_enabled, ptt_mode = cfg.ptt_mode, proximity_voice = cfg.proximity_voice })
			notice("Co-Op Voice", if cfg.mic_enabled then "Microphone enabled." else "Microphone muted.")
		end,
		function()
			cfg.ptt_mode = not cfg.ptt_mode; save_cfg()
			emit("vicefix_coop:voice_cfg", { mic_enabled = cfg.mic_enabled, ptt_mode = cfg.ptt_mode, proximity_voice = cfg.proximity_voice })
			notice("Co-Op Voice", if cfg.ptt_mode then "Push-to-Talk [N] active." else "Open Mic active.")
		end,
		function()
			cfg.proximity_voice = not cfg.proximity_voice; save_cfg()
			emit("vicefix_coop:voice_cfg", { mic_enabled = cfg.mic_enabled, ptt_mode = cfg.ptt_mode, proximity_voice = cfg.proximity_voice })
			notice("Co-Op Voice", "3D Proximity Voice: " .. (if cfg.proximity_voice then "ON" else "OFF"))
		end,
		function() open_coop_menu() end,
	}
	show_native_menu("CO-OP SESSION RULES & VOICE", choices, actions)
end

open_coop_menu = function()
	local choices: { string } = {}
	local actions: { () -> () } = {}

	-- Incoming/active call rows (at most 2 rows)
	if status.call_state == 2 then
		table.insert(choices, "ANSWER CALL: " .. incoming_call_name)
		table.insert(actions, function()
			emit("vicefix_coop:call_ctrl", { action = 2, target_peer = status.call_peer_id })
			show_native_call(incoming_call_name, "Connected", "connected")
			play_snd("select"); notice("Call Connected", "Speaking privately with " .. incoming_call_name .. ".")
		end)
		table.insert(choices, "Decline Incoming Call")
		table.insert(actions, function()
			emit("vicefix_coop:call_ctrl", { action = 3, target_peer = status.call_peer_id })
			end_native_call()
		end)
	elseif status.call_state == 3 then
		table.insert(choices, "Hang Up Active Phone Call")
		table.insert(actions, function()
			emit("vicefix_coop:call_ctrl", { action = 4, target_peer = status.call_peer_id })
			end_native_call()
		end)
	end

	if status.role == 0 then
		table.insert(choices, string.format("Host Shared World (Up to %d Players · UDP %d)", cfg.max_players, cfg.port))
		table.insert(actions, function()
			active_char_id = who_is_player()
			probe_gta_story_stage()
			emit("vicefix_coop:host_start", {
				port = cfg.port, max_players = cfg.max_players, max_ping_ms = cfg.max_ping_ms,
				friendly_fire = cfg.friendly_fire, proximity_voice = cfg.proximity_voice,
				story_stage = cfg.story_stage,
				host_name = cfg.player_name, char_id = active_char_id,
				world_id = "world_" .. active_char_id .. "_main",
				buckme = get_buckme(),
			})
			if not Discovery.has_seen("vicefix_coop_first") then
				Discovery.trigger({
					id = "vicefix_coop_first",
					kicker = "FIRST DISCOVERY  ·  SHARED CO-OP",
					title = "6-PLAYER LEONIDA CO-OP",
					body = "Invite Code auto-copied! Friends can join as Jason/Lucia or story crew (Cal, Brian, Tyrone, Dre'Quan, Boobie, Bae-Luxe, Roxy, Raul) with real-time 3D proximity voice, phone calls, texting, BuckMe transfers & smooth Spectate Mode during Host main missions.",
					footer = "PRESS [F9] OR LB+RIGHT ANYTIME",
				})
			end
		end)
		table.insert(choices, "Paste Invite Code from Clipboard & Join (" .. string.upper(cfg.preferred_char) .. ")")
		table.insert(actions, function()
			pending_paste_auto_join = true
			emit("vicefix_coop:paste_invite", { auto_join = false })
		end)
		table.insert(choices, "Join / Enter Invite Code Manually")
		table.insert(actions, function() open_join_invite_menu() end)
		table.insert(choices, "Choose Playable Crew Character (" .. string.upper(cfg.preferred_char) .. ")")
		table.insert(actions, function() open_char_picker_menu() end)
		table.insert(choices, "Session Rules & Voice Settings")
		table.insert(actions, function() open_rules_and_voice_menu() end)
	else
		local remote_cnt = 0
		for _ in pairs(remote_peers) do remote_cnt += 1 end

		table.insert(choices, if status.role == 1 then ("Close Hosted World (" .. status.invite_code .. ")") else "Leave Friend's World (Restore Local Save)")
		table.insert(actions, function()
			stop_spectate(); end_native_call(); cleanup_all_remotes()
			if status.role == 2 then
				if active_char_id ~= "lucia" then
					emit("vicefix_coop:char_save", {
						char_id = active_char_id, buckme = get_buckme(), props = collect_guest_props_csv(),
					})
				end
				restore_visitor_snapshot()
			end
			emit("vicefix_coop:leave", {})
		end)
		table.insert(choices, string.format("Connected Crew & Actions (%d / %d Players)", status.peer_count, status.max_players))
		table.insert(actions, function() open_crew_list_menu() end)
		table.insert(choices, "Group Crew Text Chat (" .. tostring(remote_cnt) .. " Friends)")
		table.insert(actions, function() open_text_composer_menu(0, "All Crew") end)
		if status.role == 1 then
			local net_tag = if status.wan_ready then (if status.upnp_mapped then "WAN+UPnP" else "WAN") else "LAN"
			table.insert(choices, "Copy Invite Code [" .. net_tag .. "] (" .. status.invite_code .. ")")
			table.insert(actions, function() emit("vicefix_coop:copy_invite", {}) end)
		end
		table.insert(choices, "Session Rules & Voice Settings")
		table.insert(actions, function() open_rules_and_voice_menu() end)
	end

	show_native_menu("VICEPLUS 6-PLAYER CO-OP", choices, actions)
end

-- ============================================================================
-- C++ -> Luau Event Subscriptions
-- ============================================================================
if vise and vise.events and vise.events.on then
	pcall(vise.events.on, "vicefix_coop:status", function(p: any)
		if type(p) ~= "table" then return end
		local prev_ff = status.friendly_fire
		status.role = tonumber(p.role) or 0
		status.connected = p.connected == true
		status.invite_code = tostring(p.invite_code or "")
		status.lan_invite_code = tostring(p.lan_invite_code or "")
		status.wan_ready = p.wan_ready == true
		status.wan_ip = tostring(p.wan_ip or "")
		status.wan_port = tonumber(p.wan_port) or 0
		status.upnp_mapped = p.upnp_mapped == true
		status.port = tonumber(p.port) or 27615
		status.world_id = tostring(p.world_id or "")
		status.host_char = tostring(p.host_char or status.host_char)
		status.story_stage = tonumber(p.story_stage) or status.story_stage
		status.local_peer_id = tonumber(p.local_peer_id) or 0
		status.peer_count = tonumber(p.peer_count) or 0
		status.max_players = tonumber(p.max_players) or 6
		status.max_ping_ms = tonumber(p.max_ping_ms) or 180
		status.friendly_fire = p.friendly_fire == true
		status.proximity_voice = p.proximity_voice ~= false
		status.mic_active = p.mic_active == true
		status.call_state = tonumber(p.call_state) or 0
		status.call_peer_id = tonumber(p.call_peer_id) or 0
		if status.friendly_fire ~= prev_ff then
			sync_remote_friendly_fire()
		end
	end)

	pcall(vise.events.on, "vicefix_coop:clipboard_invite", function(d: any)
		if type(d) ~= "table" then return end
		local want_join = pending_paste_auto_join
		pending_paste_auto_join = false
		if d.valid == true and type(d.invite) == "string" and d.invite ~= "" then
			cfg.last_invite = d.invite
			save_cfg()
			if want_join then
				save_visitor_snapshot()
				emit("vicefix_coop:join", {
					invite = cfg.last_invite,
					player_name = cfg.player_name,
					char_id = cfg.preferred_char,
					buckme = get_buckme(),
				})
			end
		end
	end)

	pcall(vise.events.on, "vicefix_coop:join_denied", function(_d: any)
		if status.role == 2 and not status.connected then
			discard_visitor_snapshot()
		end
	end)

	pcall(vise.events.on, "vicefix_coop:join_timeout", function(_d: any)
		if status.role == 2 and not status.connected then
			discard_visitor_snapshot()
		end
	end)

	pcall(vise.events.on, "vicefix_coop:host_closed", function(_d: any)
		stop_spectate()
		end_native_call()
		cleanup_all_remotes()
		restore_visitor_snapshot()
	end)

	pcall(vise.events.on, "vicefix_coop:peers", function(arr: any)
		if type(arr) ~= "table" then return end
		local seen: { [number]: boolean } = {}
		for _, item in ipairs(arr) do
			if type(item) == "table" and type(item.id) == "number" then
				seen[item.id] = true
				local rp: RemotePeerState = {
					id = item.id, name = tostring(item.name or "Crew"), char_id = tostring(item.char_id or "cal"),
					x = tonumber(item.x) or 0, y = tonumber(item.y) or 0, z = tonumber(item.z) or 0,
					vx = tonumber(item.vx) or 0, vy = tonumber(item.vy) or 0, vz = tonumber(item.vz) or 0,
					h = tonumber(item.h) or 0, hp = tonumber(item.hp) or 200,
					weapon = tonumber(item.weapon) or 0, flags = tonumber(item.flags) or 0,
					veh_hash = tostring(item.veh_hash or "0"), veh_seat = tonumber(item.veh_seat) or -1,
					ping = tonumber(item.ping) or 0, talking = item.talking == true,
				}
				remote_peers[item.id] = rp
				-- PH-14 / PH-16: Keep active peer registered in GTA VI's real 3D Phone Contacts app!
				register_peer_phone_contact(rp)
			end
		end
		for pid in pairs(remote_peers) do
			if not seen[pid] then
				remote_peers[pid] = nil
				cleanup_remote_visual(pid)
			end
		end
	end)

	pcall(vise.events.on, "vicefix_coop:world", function(w: any)
		if type(w) ~= "table" or status.role ~= 2 then return end
		if type(w.hour) == "number" and type(w.min) == "number" and type(w.sec) == "number" then
			ncall("CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", w.hour, w.min, w.sec, false)
		end
		if type(w.weather) == "number" and w.weather ~= 0 and w.weather ~= last_synced_weather then
			last_synced_weather = w.weather
			ncall("MISC::SET_CURR_WEATHER_STATE", "u32,u32,f32,b->", w.weather, w.weather, 0.0, false)
		end
		if w.mission_active == true then
			update_spectate_target(tonumber(w.cam_x) or 0, tonumber(w.cam_y) or 0, tonumber(w.cam_z) or 10,
				tonumber(w.cam_pitch) or 0, tonumber(w.cam_yaw) or 0)
		else
			stop_spectate()
		end
	end)

	pcall(vise.events.on, "vicefix_coop:char_load", function(d: any)
		if type(d) ~= "table" then return end
		active_char_id = tostring(d.char_id or "cal")
		local props_csv = tostring(d.props_csv or "")
		-- Activate Host-Only Main Mission + Autosave Isolation Guard while visiting!
		set_guest_isolation_guard(true)
		if active_char_id ~= "lucia" then
			local bal = tonumber(d.buckme) or 25000
			set_buckme(bal)
			last_guest_synced_buckme = bal
			apply_guest_props_to_storage(props_csv)
			notice("Joined " .. tostring(d.host_name or "Host") .. "'s World!",
				string.format("Playing as %s • Persistent BuckMe: $%d", string.upper(active_char_id), bal))
		else
			table.clear(guest_props_set)
			last_guest_synced_buckme = get_buckme()
			notice("Joined " .. tostring(d.host_name or "Host") .. "'s World!",
				"Playing as LUCIA alongside " .. tostring(d.host_name or "Host") .. "!")
		end
		-- Swap local visitor character ped cleanly via GTA VI 1.0.2.1 Path A `_CHANGE_PLAYER_TO_PED`
		start_local_character_swap(active_char_id)
	end)

	pcall(vise.events.on, "leonida:storage_changed", function(p: any)
		if type(p) == "table" and p.origin == COOP_STORAGE_ORIGIN then return end
		if status.role == 2 and status.connected and active_char_id ~= "lucia" then
			emit("vicefix_coop:char_save", {
				char_id = active_char_id,
				buckme = get_buckme(),
				props = collect_guest_props_csv(),
			})
		end
	end)

	pcall(vise.events.on, "vicefix_coop:buckme_ack", function(d: any)
		if type(d) ~= "table" then return end
		local tx = tonumber(d.tx_id) or 0
		local w = pending_wires[tx]
		if w == nil then return end
		pending_wires[tx] = nil
		if d.ok == true then
			-- Confirmed delivered by recipient -> settle sender deduction now!
			local deduct = math.min(w.amount, get_buckme())
			if deduct > 0 then
				ncall("VISE::_ADD_CASH", "u32,i64->i64", BUCKME, -deduct)
			end
			play_snd("select")
			notice("BuckMe Confirmed!", string.format("Wired $%d to %s (delivery verified).", w.amount, w.target_name))
		else
			play_snd("back")
			notice("BuckMe Transfer Failed", tostring(d.reason or "Delivery not confirmed — your cash was NOT deducted."))
		end
	end)

	pcall(vise.events.on, "vicefix_coop:text_rx", function(d: any)
		if type(d) ~= "table" then return end
		play_snd("select")
		push_sms(tostring(d.from_name or "Crew"), tostring(d.text or ""))
	end)

	pcall(vise.events.on, "vicefix_coop:buckme_rx", function(d: any)
		if type(d) ~= "table" then return end
		local amt = math.floor(tonumber(d.amount) or 0)
		if amt > 0 then
			ncall("VISE::_ADD_CASH", "u32,i64->i64", BUCKME, amt)
			play_snd("select")
			notice("BuckMe Received!", string.format("+$%d from %s (%s)", amt, tostring(d.from_name or "Crew"), tostring(d.memo or "Transfer")))
		end
	end)

	pcall(vise.events.on, "vicefix_coop:call_rx", function(d: any)
		if type(d) ~= "table" then return end
		local act = tonumber(d.action) or 4
		local nm = tostring(d.from_name or "Crew")
		if act == 1 then
			incoming_call_name = nm
			play_snd("select")
			show_native_call(nm, "Incoming Call — [F9] / LB+Right", "ringing")
			notice("Incoming Co-Op Phone Call!", nm .. " is calling — press [F9] / LB+Right to Answer!")
		elseif act == 2 then
			play_snd("select")
			show_native_call(nm, "Connected (PC Mic)", "connected")
			notice("Call Connected", "Speaking live with " .. nm .. " via PC microphone.")
		else
			end_native_call()
			notice("Call Ended", nm .. " hung up.")
		end
	end)

	pcall(vise.events.on, "vicefix_coop:notice", function(d: any)
		if type(d) ~= "table" then return end
		notice(tostring(d.title or "Co-Op"), tostring(d.body or ""))
	end)

	-- PH-12: Auto-detect Host story stage dynamically from `vicefix:story_progress` & achievements!
	pcall(vise.events.on, "vicefix:story_progress", function(p: any)
		if type(p) ~= "table" then return end
		if p.final_mission_done == true or p.best_ending == true then
			story_final_mission_done = true
			story_ach_stage = 3
			apply_detected_story_stage(3)
			return
		end
		if type(p.stage) == "string" then
			local st = Roster.stage_from_name(p.stage)
			if st ~= nil then
				story_ach_stage = math.max(story_ach_stage, st)
				apply_detected_story_stage(story_ach_stage)
				return
			end
		elseif type(p.stage) == "number" then
			story_ach_stage = math.max(story_ach_stage, math.clamp(math.floor(p.stage), 0, 3))
			apply_detected_story_stage(story_ach_stage)
			return
		elseif type(p.chapter) == "number" then
			local ch_n = math.floor(p.chapter)
			local mapped = if ch_n >= 5 then 3 elseif ch_n == 4 then 2 elseif ch_n >= 2 then 1 else 0
			story_ach_stage = math.max(story_ach_stage, mapped)
			apply_detected_story_stage(story_ach_stage)
		end
	end)

	pcall(vise.events.on, "vicefix:achievement_unlocked", function(p: any)
		if type(p) ~= "table" or type(p.id) ~= "number" then return end
		local id = math.floor(p.id)
		-- Official GTA VI story chapter & milestone achievement IDs (`vicefix_achievements.hpp` IDs 1..12)
		if id == 6 then
			story_final_mission_done = true
			story_ach_stage = 3
		elseif id == 5 or id == 11 or id == 12 then
			story_ach_stage = math.max(story_ach_stage, 2)
		elseif id == 3 or id == 4 or id == 8 or id == 9 or id == 10 then
			story_ach_stage = math.max(story_ach_stage, 1)
		end
		if story_ach_stage > auto_story_stage then
			apply_detected_story_stage(story_ach_stage)
		end
	end)

	-- PH-10 / PH-14: Outbound Shared World Event capture (Casino/Heist Alarms & Door Unlocks)
	local function forward_alarm_event(p: any, default_tag: string)
		if not status.connected then return end
		if type(p) == "table" and p.origin == COOP_EVENT_ORIGIN then return end
		local active = if type(p) == "table" and p.active ~= nil then (p.active == true) else true
		local silent = type(p) == "table" and p.silent == true
		local stars = if type(p) == "table" and type(p.star_target) == "number" then math.clamp(math.floor(p.star_target), 0, 5) else (if active then 3 else 0)
		local flags = (if active then 1 else 0) + (if silent then 2 else 0)
		local px, py, pz = 0.0, 0.0, 0.0
		local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
		if exists(ped) then
			local x, y, z = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, false)
			if x and y and z then px, py, pz = x, y, z end
		end
		emit("vicefix_coop:game_event", {
			kind = "casino_alarm",
			flags = flags,
			iarg1 = stars,
			x = px, y = py, z = pz,
			tag = if type(p) == "table" and type(p.source) == "string" then p.source else default_tag,
		})
	end

	pcall(vise.events.on, "vicefix:casino_alarm_state", function(p: any) forward_alarm_event(p, "casino_alarm") end)
	pcall(vise.events.on, "vicefix:casino_alarm", function(p: any) forward_alarm_event(p, "casino_alarm") end)
	pcall(vise.events.on, "leonida:heist_alarm", function(p: any) forward_alarm_event(p, "heist_alarm") end)

	local function forward_door_unlock_event(p: any, fallback_label: string)
		if not status.connected then return end
		if type(p) == "table" and (p.origin == COOP_EVENT_ORIGIN or p.origin == COOP_STORAGE_ORIGIN) then return end
		local dx, dy, dz = 0.0, 0.0, 0.0
		if type(p) == "table" and type(p.x) == "number" and type(p.y) == "number" and type(p.z) == "number" then
			dx, dy, dz = p.x, p.y, p.z
		else
			local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
			if exists(ped) then
				local x, y, z = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, false)
				if x and y and z then dx, dy, dz = x, y, z end
			end
		end
		if dx == 0.0 and dy == 0.0 and dz == 0.0 then return end
		local lbl = fallback_label
		if type(p) == "table" then
			if type(p.name) == "string" and #p.name > 0 then lbl = p.name
			elseif type(p.id) == "string" and #p.id > 0 then lbl = p.id end
		end
		emit("vicefix_coop:game_event", {
			kind = "door_unlock",
			flags = 1,
			x = dx, y = dy, z = dz,
			tag = lbl,
		})
	end

	pcall(vise.events.on, "leonida:hotel_checked_in", function(p: any) forward_door_unlock_event(p, "Hotel Suite") end)
	pcall(vise.events.on, "leonida:homestead_owned", function(p: any)
		if type(p) == "table" and type(p.ids) == "table" and #p.ids > 0 then
			forward_door_unlock_event(p, "Safehouse")
		end
	end)
	pcall(vise.events.on, "leonida:door_unlock", function(p: any) forward_door_unlock_event(p, "Shared Door") end)
	pcall(vise.events.on, "vicefix:door_unlock", function(p: any) forward_door_unlock_event(p, "Shared Door") end)

	-- PH-10 / PH-14: Inbound Shared World GameEvent handler (from Host / Peers)
	pcall(vise.events.on, "vicefix_coop:game_event", function(ev: any)
		if type(ev) ~= "table" or not status.connected then return end
		local kind = tostring(ev.kind or "")
		local from_nm = tostring(ev.from_name or "Crew")
		local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")

		if kind == "wanted" then
			local stars = math.clamp(math.floor(tonumber(ev.iarg1) or 0), 0, 5)
			local is_clear = bit32.band(tonumber(ev.flags) or 0, 1) ~= 0
			if exists(ped) then
				local cur_w = tonumber(ncall("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", ped)) or 0
				if is_clear and stars == 0 then
					wanted_suppress_t = 2.0
					last_local_wanted = 0
					ncall("PLAYER::CLEAR_PLAYER_WANTED_LEVEL", "h->", ped)
					notice("Co-Op Wanted Cleared", from_nm .. " shook VCPD — crew wanted level cleared.")
				elseif stars > cur_w then
					wanted_suppress_t = 2.0
					last_local_wanted = stars
					ncall("PLAYER::SET_PLAYER_WANTED_LEVEL", "h,i32->", ped, stars)
					notice("Crew Wanted Escalation!", string.format("%s triggered %d-Star VCPD heat!", from_nm, stars))
				end
			end
		elseif kind == "casino_alarm" then
			local fl = tonumber(ev.flags) or 0
			local active = bit32.band(fl, 1) ~= 0
			local silent = bit32.band(fl, 2) ~= 0
			local stars = math.clamp(math.floor(tonumber(ev.iarg1) or 3), 0, 5)
			local payload = {
				active = active,
				silent = silent,
				star_target = stars,
				origin = COOP_EVENT_ORIGIN,
				from_name = from_nm,
			}
			pcall(vise.events.emit, "vicefix:casino_alarm_state", payload)
			pcall(vise.events.emit, "vicefix:casino_alarm", payload)
			pcall(vise.events.emit, "leonida:heist_alarm", payload)
			if active then
				if not silent and stars > 0 and exists(ped) then
					local cur_w = tonumber(ncall("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", ped)) or 0
					if stars > cur_w then
						wanted_suppress_t = 2.0
						last_local_wanted = stars
						ncall("PLAYER::SET_PLAYER_WANTED_LEVEL", "h,i32->", ped, stars)
					end
				end
				notice("Co-Op Heist Alarm!", from_nm .. (if silent then " tripped silent heist security!" else " triggered the Casino/Heist Alarm!"))
			end
		elseif kind == "door_unlock" then
			local dx = tonumber(ev.x) or 0.0
			local dy = tonumber(ev.y) or 0.0
			local dz = tonumber(ev.z) or 0.0
			local lbl = tostring(ev.tag or "Shared Door")
			if dx ~= 0.0 or dy ~= 0.0 or dz ~= 0.0 then
				local key = string.format("%d_%d_%d", math.floor(dx), math.floor(dy), math.floor(dz))
				local done_now = try_unlock_shared_door_near(dx, dy, dz)
				shared_unlocked_doors[key] = { x = dx, y = dy, z = dz, label = lbl, unlocked_local = done_now }
				notice("Shared Door Unlocked", from_nm .. " unlocked " .. lbl .. " for the crew.")
			end
		elseif kind == "weather_clock" and status.role == 2 then
			local hr = math.clamp(math.floor(tonumber(ev.iarg1) or 12), 0, 23)
			local mn = math.clamp(math.floor(tonumber(ev.iarg2) or 0), 0, 59)
			local sc = math.clamp(math.floor(tonumber(ev.flags) or 0), 0, 59)
			local wh = math.floor(tonumber(ev.uarg1) or 0)
			ncall("CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", hr, mn, sc, false)
			if wh ~= 0 and wh ~= last_synced_weather then
				last_synced_weather = wh
				ncall("MISC::SET_CURR_WEATHER_STATE", "u32,u32,f32,b->", wh, wh, 0.0, false)
			end
		end
	end)
end

-- ============================================================================
-- Remote Crew Visual Synchronization (Async Ped + Vehicle + Tasks + Weapon!)
-- ============================================================================
local function tick_remote_vehicle(vis: RemotePeerVisual, rp: RemotePeerState, dt: number, alpha: number)
	local target_veh_mdl = normalize_model_hex(rp.veh_hash)
	local want_veh = target_veh_mdl ~= ""

	if not want_veh then
		if vis.veh_spawn_req ~= nil then
			ncall("VISE::_CREATE_RELEASE", "u32->b", vis.veh_spawn_req)
			vis.veh_spawn_req = nil
		end
		if exists(vis.veh) then
			if exists(vis.ped) and ncall("PED::IS_PED_IN_VEHICLE", "h,h,b->b", vis.ped, vis.veh, false) == true then
				ncall("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", vis.ped, false, false)
			end
			delete_entity_safe(vis.veh)
			vis.veh = nil
		end
		vis.veh_model = ""
		vis.veh_seat = -1
		return
	end

	-- Model changed? Tear down old vehicle cleanly
	if vis.veh_model ~= target_veh_mdl then
		if vis.veh_spawn_req ~= nil then
			ncall("VISE::_CREATE_RELEASE", "u32->b", vis.veh_spawn_req)
			vis.veh_spawn_req = nil
		end
		delete_entity_safe(vis.veh)
		vis.veh = nil
		vis.veh_model = target_veh_mdl
		vis.veh_spawn_t = 0.0
		ncall("STREAMING::REQUEST_MODEL", "u64,b->", target_veh_mdl, false)
	end

	-- Async tracked vehicle spawn
	if not exists(vis.veh) then
		vis.veh_spawn_t += dt
		if vis.veh_spawn_req == nil then
			if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", target_veh_mdl) == true then
				local req = ncall("VISE::_CREATE_VEHICLE_TRACKED", "u64,v3,f32->u32", target_veh_mdl, rp.x, rp.y, rp.z, rp.h)
				ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", target_veh_mdl)
				if type(req) == "number" and req ~= 0 then
					vis.veh_spawn_req = req
				end
			end
		else
			local ok_r, res_code, v = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", vis.veh_spawn_req)
			if ok_r and res_code == 2 and exists(v) then
				ncall("VISE::_CREATE_RELEASE", "u32->b", vis.veh_spawn_req)
				vis.veh_spawn_req = nil
				vis.veh = v :: string
				ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", v, true, true)
				ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", v, rp.x, rp.y, rp.z, false, false, false, 0.0)
				ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", v, rp.h)
				if exists(vis.ped) then
					local seat = if rp.veh_seat >= -1 and rp.veh_seat <= 6 then rp.veh_seat else -1
					ncall("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", vis.ped, v, seat)
					vis.veh_seat = seat
				end
			elseif ok_r and (res_code == 3 or vis.veh_spawn_t > 8.0) then
				ncall("VISE::_CREATE_RELEASE", "u32->b", vis.veh_spawn_req)
				vis.veh_spawn_req = nil
			end
		end
		return
	end

	-- Replicate remote vehicle kinematics & ensure remote ped stays in its exact seat
	local tx = rp.x + rp.vx * 0.04
	local ty = rp.y + rp.vy * 0.04
	local tz = rp.z + rp.vz * 0.04
	vis.x += (tx - vis.x) * alpha
	vis.y += (ty - vis.y) * alpha
	vis.z += (tz - vis.z) * alpha
	vis.h = angle_lerp(vis.h, rp.h, alpha)

	ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", vis.veh, vis.x, vis.y, vis.z, false, false, false, 0.0)
	ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", vis.veh, vis.h)
	ncall("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", vis.veh, rp.vx, rp.vy, rp.vz)

	if exists(vis.ped) then
		local seat = if rp.veh_seat >= -1 and rp.veh_seat <= 6 then rp.veh_seat else -1
		if vis.veh_seat ~= seat or ncall("PED::IS_PED_IN_VEHICLE", "h,h,b->b", vis.ped, vis.veh, false) ~= true then
			ncall("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", vis.ped, vis.veh, seat)
			vis.veh_seat = seat
		end
	end
end

local function tick_remote_visuals(dt: number)
	local alpha = math.min(1.0, dt * 12.0)
	for pid, rp in pairs(remote_peers) do
		local vis = remote_vis[pid]
		local ch = Roster.get(rp.char_id)
		local mdl = if ch then ch.model else JASON_HASH
		local fb_mdl = if ch then ch.fallback_model else JASON_HASH

		if vis == nil then
			ncall("STREAMING::REQUEST_MODEL", "u64,b->", mdl, false)
			vis = {
				ped = nil,
				veh = nil,
				veh_model = "",
				veh_spawn_req = nil,
				veh_spawn_t = 0.0,
				veh_seat = -1,
				cur_char = rp.char_id,
				cur_weapon = 0,
				focus_id = "coop_peer_" .. tostring(pid),
				x = rp.x, y = rp.y, z = rp.z, h = rp.h,
				spawn_req = nil,
				spawn_model = mdl,
				fallback_model = fb_mdl,
				used_fallback = false,
				spawn_t = 0.0,
				task_accum = 0.0,
				combat_accum = 0.0,
				last_invincible = nil,
			}
			remote_vis[pid] = vis
		elseif not exists(vis.ped) then
			vis.spawn_t += dt
			if vis.spawn_req == nil and vis.spawn_model ~= nil then
				local active_mdl = if vis.used_fallback and vis.fallback_model ~= nil then vis.fallback_model else vis.spawn_model
				if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", active_mdl) == true then
					local req = ncall("VISE::_CREATE_PED_TRACKED", "u64,v3,f32->u32", active_mdl, rp.x, rp.y, rp.z, rp.h)
					ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", active_mdl)
					if type(req) == "number" and req ~= 0 then vis.spawn_req = req end
				elseif vis.spawn_t > 5.0 and not vis.used_fallback and vis.fallback_model ~= nil and vis.fallback_model ~= vis.spawn_model then
					ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", active_mdl)
					vis.used_fallback = true
					vis.spawn_t = 0.0
					ncall("STREAMING::REQUEST_MODEL", "u64,b->", vis.fallback_model, false)
				end
			elseif vis.spawn_req ~= nil then
				local ok_r, res_code, p = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", vis.spawn_req)
				if ok_r and res_code == 2 and exists(p) then
					ncall("VISE::_CREATE_RELEASE", "u32->b", vis.spawn_req)
					vis.spawn_req = nil
					vis.ped = p :: string
					local inv = not status.friendly_fire
					vis.last_invincible = inv
					ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", p, true)
					ncall("ENTITY::SET_ENTITY_ALPHA", "h,i32,b->", p, 255, false)
					ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", p, true, true)
					ncall("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", p, true)
					ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", p, inv)
					local peer_id_cap = pid
					Focus.register({
						id = vis.focus_id, entity = p :: string, name = rp.name,
						role = (if ch then ch.name else rp.char_id) .. " • Co-Op Crew", max_dist = 7.0,
						actions = function()
							local cur = remote_peers[peer_id_cap]
							if cur == nil then return {} end
							return {
								{ label = "Call " .. cur.name .. " (Voice)", on_press = function()
									emit("vicefix_coop:call_ctrl", { action = 1, target_peer = cur.id })
									show_native_call(cur.name, "Calling...", "ringing")
									notice("Co-Op Phone", "Calling " .. cur.name .. "...")
								end },
								{ label = "Send Phone Text", on_press = function() open_text_composer_menu(cur.id, cur.name) end },
								{ label = "Wire BuckMe Cash", on_press = function() open_buckme_menu(cur.id, cur.name) end },
							}
						end,
					})
				elseif ok_r and (res_code == 3 or vis.spawn_t > 8.0) then
					ncall("VISE::_CREATE_RELEASE", "u32->b", vis.spawn_req)
					vis.spawn_req = nil
				end
			end
		elseif exists(vis.ped) then
			-- Keep live friendly_fire invincibility synchronized
			local inv = not status.friendly_fire
			if vis.last_invincible ~= inv then
				vis.last_invincible = inv
				ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", vis.ped, inv)
			end

			-- Replicate equipped weapon
			if rp.weapon ~= 0 and rp.weapon ~= vis.cur_weapon then
				vis.cur_weapon = rp.weapon
				if rp.weapon ~= WEAPON_UNARMED then
					ncall("WEAPON::_GIVE_WEAPON_COLLECTION_TO_PED", "h,u32,u32->", vis.ped, rp.weapon, 999)
				end
				ncall("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", vis.ped, rp.weapon, true, 0, false, false, 0)
			end

			-- Replicate vehicle spawn & seating if remote peer is in a vehicle
			local target_veh_mdl = normalize_model_hex(rp.veh_hash)
			if target_veh_mdl ~= "" then
				tick_remote_vehicle(vis, rp, dt, alpha)
			else
				if exists(vis.veh) or vis.veh_spawn_req ~= nil then
					tick_remote_vehicle(vis, rp, dt, alpha)
				end

				-- On-foot smooth locomotion + aim + shoot task replication!
				local tx = rp.x + rp.vx * 0.04
				local ty = rp.y + rp.vy * 0.04
				local tz = rp.z + rp.vz * 0.04
				vis.x += (tx - vis.x) * alpha
				vis.y += (ty - vis.y) * alpha
				vis.z += (tz - vis.z) * alpha
				vis.h = angle_lerp(vis.h, rp.h, alpha)

				local cur_x, cur_y, cur_z = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", vis.ped, false)
				local err_d = if cur_x and cur_y and cur_z
					then math.sqrt((tx - cur_x) ^ 2 + (ty - cur_y) ^ 2 + (tz - cur_z) ^ 2)
					else 99.0
				local spd = math.sqrt(rp.vx * rp.vx + rp.vy * rp.vy)
				local aiming = bit32.band(rp.flags, 2) ~= 0
				local shooting = bit32.band(rp.flags, 16) ~= 0

				vis.task_accum += dt
				vis.combat_accum += dt

				if err_d > 4.5 then
					-- Large teleport / lag correction: 6-arg verified signature
					ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", vis.ped, tx, ty, tz, false, false, false, 0.0)
					ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", vis.ped, vis.h)
				elseif shooting or aiming then
					-- Aim/shoot forward along remote peer heading (radians: forward = (-sin h, cos h))
					local ax = vis.x - math.sin(vis.h) * 24.0
					local ay = vis.y + math.cos(vis.h) * 24.0
					local az = vis.z + 0.35
					if err_d > 0.9 then
						ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", vis.ped, vis.x, vis.y, vis.z, false, false, false, 0.0)
					end
					if vis.combat_accum >= 0.22 then
						vis.combat_accum = 0.0
						if shooting then
							ncall("TASK::_TASK_FORCE_SHOOT_AT_COORD_WHILE_AIMING", "h,v3,i32,u32,b->",
								vis.ped, ax, ay, az, 350, FIRING_PATTERN_FULL_AUTO, true)
						else
							ncall("TASK::TASK_TURN_PED_TO_FACE_COORD", "h,v3,i32->", vis.ped, ax, ay, az, 350)
						end
					end
				elseif spd > 0.35 then
					-- Authentic GTA VI walk/run/sprint locomotion task instead of rigid sliding
					if vis.task_accum >= 0.25 then
						vis.task_accum = 0.0
						local blend = if spd > 4.2 then 3.0 elseif spd > 2.2 then 2.0 else 1.0
						local lx = tx + rp.vx * 0.35
						local ly = ty + rp.vy * 0.35
						ncall("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->",
							vis.ped, lx, ly, tz, blend, NO_ENTITY, false, 0, -1.0)
					end
					if err_d > 1.35 then
						ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", vis.ped, vis.x, vis.y, vis.z, false, false, false, 0.0)
					end
				else
					-- Stationary settle onto exact synced coords & heading
					ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", vis.ped, vis.x, vis.y, vis.z, false, false, false, 0.0)
					ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", vis.ped, vis.h)
				end
			end
		end
	end
end

-- ============================================================================
-- Keyboard Instant Input Handler (SMS Free Text & Invite Code Entry)
-- ============================================================================
local function poll_kbm_typing()
	local function just_pressed(vk: number): boolean
		local d = is_key_down(vk)
		local prev = key_prev[vk] == true
		key_prev[vk] = d
		return d and not prev
	end

	local shift = is_key_down(KEY_SHIFT)

	if just_pressed(KEY_ESC) then
		typing_active = false
		notice(if typing_mode == "invite" then "Invite Cancelled" else "SMS Cancelled", "Closed keyboard input.")
		return
	end
	if just_pressed(KEY_ENTER) then
		typing_active = false
		if #typing_buf > 0 then
			if typing_mode == "invite" then
				local code = string.upper(typing_buf)
				cfg.last_invite = code
				save_cfg()
				save_visitor_snapshot()
				emit("vicefix_coop:join", {
					invite = code,
					player_name = cfg.player_name,
					char_id = cfg.preferred_char,
					buckme = get_buckme(),
				})
				play_snd("select")
				notice("Joining Invite Code", code)
			else
				emit("vicefix_coop:send_text", { to_peer = typing_target_peer, text = typing_buf })
				play_snd("select")
				notice("SMS Sent -> " .. typing_target_name, typing_buf)
			end
		end
		return
	end
	if just_pressed(KEY_BACK) and #typing_buf > 0 then
		typing_buf = string.sub(typing_buf, 1, #typing_buf - 1)
	end

	local max_len = if typing_mode == "invite" then 40 else 180
	if #typing_buf < max_len then
		if typing_mode == "sms" and just_pressed(KEY_SPACE) then
			typing_buf ..= " "
		end
		for vk = 0x41, 0x5A do
			if just_pressed(vk) then
				local ch = string.char(vk)
				typing_buf ..= if (shift or typing_mode == "invite") then ch else string.lower(ch)
			end
		end
		for vk = 0x30, 0x39 do
			if just_pressed(vk) then
				if shift and vk == 0x31 and typing_mode == "sms" then
					typing_buf ..= "!"
				else
					typing_buf ..= string.char(vk)
				end
			end
		end
		if just_pressed(KEY_OEM_MINUS) then typing_buf ..= "-" end
		if just_pressed(KEY_OEM_PERIOD) then typing_buf ..= "." end
		if just_pressed(KEY_OEM_1) then typing_buf ..= if (shift or typing_mode == "invite") then ":" else ";" end
		if typing_mode == "sms" then
			if just_pressed(KEY_OEM_COMMA) then typing_buf ..= "," end
			if just_pressed(KEY_OEM_2) then typing_buf ..= if shift then "?" else "/" end
		end
	end

	if #typing_buf ~= last_typing_preview_len then
		last_typing_preview_len = #typing_buf
		local hdr = if typing_mode == "invite" then "Invite Code ([ENTER] Join · [ESC] Cancel)" else ("Text -> " .. typing_target_name .. " ([ENTER] Send)")
		notice(hdr, if #typing_buf > 0 then typing_buf else "(type on keyboard...)")
	end
end

-- ============================================================================
-- Helper: Detect Local Player Exact Vehicle Seat (-1 = Driver, 0..N = Passenger)
-- ============================================================================
local function detect_ped_vehicle_seat(ped: string, veh: string): number
	local max_p = ncall("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS", "h->i32", veh)
	local hi = if type(max_p) == "number" and max_p >= 0 then math.min(max_p, 8) else 4
	for seat = -1, hi - 1 do
		local occ = ncall("VEHICLE::GET_PED_IN_VEHICLE_SEAT", "h,i32->h", veh, seat)
		if occ == ped then return seat end
	end
	return -1
end

-- ============================================================================
-- Main Frame Tick & Clean Unload
-- ============================================================================
vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	if not vise.native.available() then return end

	-- Drive GameUI.menu / ListMenu callbacks every tick!
	if ok_gui and type(GameUI) == "table" and type(GameUI.update) == "function" then
		pcall(GameUI.update)
	end

	Focus.tick(step, menu_active or spectating)
	tick_local_character_swap(step)
	tick_spectate_interp(step)
	tick_peer_phone_contacts(step)

	-- PH-12: Periodically auto-detect Host story stage (when offline or hosting)
	if status.role ~= 2 then
		story_probe_accum += step
		if story_probe_accum >= 15.0 then
			story_probe_accum = 0.0
			probe_gta_story_stage()
		end
	end

	if typing_active then
		poll_kbm_typing()
		return
	end

	if not menu_active and not G.is_other_ui_active("vicefix_coop") then
		local k_f9 = is_key_down(KEY_F9)
		if k_f9 and not f9_held then open_coop_menu() end
		f9_held = k_f9

		local lb = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INPUT_COVER) == true
		local rb = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INPUT_RB) == true
		local dr = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INPUT_DPAD_RIGHT) == true
		local chord = lb and (not rb) and dr
		if chord and not chord_held then open_coop_menu() end
		chord_held = chord
	end

	if not status.connected then return end

	if cfg.mic_enabled and cfg.ptt_mode then
		local ptt = is_key_down(KEY_N)
		if ptt ~= last_ptt_sent then
			last_ptt_sent = ptt
			emit("vicefix_coop:voice_cfg", {
				mic_enabled = cfg.mic_enabled, ptt_mode = cfg.ptt_mode,
				ptt_held = ptt, proximity_voice = cfg.proximity_voice,
			})
		end
	end

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end

	local_tx_accum += step
	if local_tx_accum >= 0.033 then
		local_tx_accum = 0.0
		local veh = ncall("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
		local in_v = exists(veh)
		local pose_ent = if in_v then (veh :: string) else (ped :: string)

		local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", pose_ent, false)
		local vx, vy, vz = ncall3("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", pose_ent, 0)
		local hd = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", pose_ent) or 0.0
		local hp = ncall("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped) or 200
		local weap = ncall("WEAPON::GET_SELECTED_PED_WEAPON", "h->u32", ped) or 0
		local cx, cy, cz = ncall3("CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
		local _, _, cyaw = ncall3("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", ROT_ZYX)

		local aiming = (ncall("PLAYER::IS_PLAYER_FREE_AIMING", "i32->b", 0) == true)
			or (ncall("PLAYER::_IS_PLAYER_THIRD_PERSON_AIMING", "->b") == true)
		local shooting = ncall("PED::IS_PED_SHOOTING", "h->b", ped) == true
		local speed_xy = if vx and vy then math.sqrt(vx * vx + vy * vy) else 0.0

		local flags = 0
		if in_v then flags += 1 end
		if aiming then flags += 2 end
		if hp <= 0 then flags += 4 end
		if shooting then flags += 16 end
		if not in_v and speed_xy > 4.2 then flags += 32 end

		local vh = if in_v then entity_model_str(veh :: string) else "0"
		local vseat = if in_v then detect_ped_vehicle_seat(ped :: string, veh :: string) else -1

		if px and py and pz then
			emit("vicefix_coop:update_local", {
				x = px, y = py, z = pz,
				vx = vx or 0.0, vy = vy or 0.0, vz = vz or 0.0,
				h = hd, hp = hp, weapon = weap,
				flags = flags,
				veh_hash = vh, veh_seat = vseat,
				cam_x = cx or px, cam_y = cy or py, cam_z = cz or pz,
				cam_yaw = cyaw or hd,
				buckme = get_buckme(),
			})
		end
	end

	-- PH-10 / PH-14: Poll local wanted-level escalation & apply shared unlocked doors in range
	if wanted_suppress_t > 0.0 then
		wanted_suppress_t = math.max(0.0, wanted_suppress_t - step)
	end
	wanted_poll_accum += step
	if wanted_poll_accum >= 0.50 then
		wanted_poll_accum = 0.0
		local cur_w = tonumber(ncall("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", ped)) or 0
		if wanted_suppress_t <= 0.0 then
			if cur_w > last_local_wanted then
				emit("vicefix_coop:game_event", {
					kind = "wanted",
					flags = 0,
					iarg1 = cur_w,
					tag = "wanted_escalate",
				})
			elseif status.role == 1 and cur_w == 0 and last_local_wanted > 0 then
				emit("vicefix_coop:game_event", {
					kind = "wanted",
					flags = 1,
					iarg1 = 0,
					tag = "wanted_clear",
				})
			end
		end
		last_local_wanted = cur_w

		-- Re-apply any shared crew unlocked doors when streaming into 32m range
		if next(shared_unlocked_doors) ~= nil then
			local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, false)
			if px and py and pz then
				for _, drec in pairs(shared_unlocked_doors) do
					if not drec.unlocked_local then
						local d2 = (px - drec.x) ^ 2 + (py - drec.y) ^ 2
						if d2 <= 32.0 * 32.0 then
							if try_unlock_shared_door_near(drec.x, drec.y, drec.z) then
								drec.unlocked_local = true
							end
						end
					end
				end
			end
		end
	end

	if status.role == 1 then
		local mission_on = ncall("VISE::_IS_MISSION_ACTIVE", "->b") == true
		local world_interval = if mission_on then 0.05 else 0.50
		world_tx_accum += step
		if world_tx_accum >= world_interval then
			world_tx_accum = 0.0
			local hr = ncall("CLOCK::GET_CLOCK_HOURS", "->i32") or 12
			local mn = ncall("CLOCK::GET_CLOCK_MINUTES", "->i32") or 0
			local sc = ncall("CLOCK::GET_CLOCK_SECONDS", "->i32") or 0
			local weather_hash = ncall("MISC::GET_PREV_WEATHER_TYPE_HASH_NAME", "->u32") or 0
			local cx, cy, cz = ncall3("CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
			local cp, _, cyaw = ncall3("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", ROT_ZYX)
			emit("vicefix_coop:world_sync", {
				hour = hr, min = mn, sec = sc,
				mission_active = mission_on, story_stage = cfg.story_stage,
				weather = weather_hash,
				cam_x = cx or 0.0, cam_y = cy or 0.0, cam_z = cz or 10.0,
				cam_pitch = cp or 0.0, cam_yaw = cyaw or 0.0,
			})

			-- PH-10 / PH-14: Broadcast immediate `GameEvent` on live weather changes or significant clock jumps (>= 20m)
			local total_min = (hr :: number) * 60 + (mn :: number)
			local min_jump = if last_host_clock_min >= 0 then math.abs(total_min - last_host_clock_min) else 0
			if min_jump > 720 then min_jump = 1440 - min_jump end
			if (weather_hash ~= 0 and last_host_weather ~= 0 and weather_hash ~= last_host_weather) or min_jump >= 20 then
				emit("vicefix_coop:game_event", {
					kind = "weather_clock",
					flags = sc,
					iarg1 = hr,
					iarg2 = mn,
					uarg1 = weather_hash,
					tag = "world_transition",
				})
			end
			if weather_hash ~= 0 then last_host_weather = weather_hash :: number end
			last_host_clock_min = total_min
		end
	end

	if status.role == 2 then
		-- Continuously enforce Host-Only Main Mission & Autosave Isolation Guard while visiting!
		if not guest_mission_guard_active then
			set_guest_isolation_guard(true)
		else
			ncall("MISC::SET_MISSION_FLAG", "b->", true)
		end
		-- Safety watchdog: expire any orphaned pending BuckMe wire after 8s with zero cash deducted
		local now_t = vise.time.clock()
		for tx, w in pairs(pending_wires) do
			if now_t - w.started_t > 8.0 then
				pending_wires[tx] = nil
				notice("BuckMe Transfer Timed Out", string.format("No confirmation from %s — your $%d was kept safe.", w.target_name, w.amount))
			end
		end
		-- Sync guest balance & properties periodically (Host persists non-Lucia to JSON & tracks Lucia in RAM only per PH-13!)
		char_save_accum += step
		if char_save_accum >= 8.0 then
			char_save_accum = 0.0
			local cur_bal = get_buckme()
			last_guest_synced_buckme = cur_bal
			emit("vicefix_coop:char_save", {
				char_id = active_char_id,
				buckme = cur_bal,
				props = if active_char_id ~= "lucia" then collect_guest_props_csv() else "",
			})
		end
	elseif status.role == 1 then
		-- Host-side pending BuckMe safety watchdog
		local now_t = vise.time.clock()
		for tx, w in pairs(pending_wires) do
			if now_t - w.started_t > 8.0 then
				pending_wires[tx] = nil
				notice("BuckMe Transfer Timed Out", string.format("No confirmation from %s — your $%d was kept safe.", w.target_name, w.amount))
			end
		end
	end

	tick_remote_visuals(step)
end)

vise.on_unload(function(_why: string)
	set_guest_isolation_guard(false)
	cancel_pending_local_swap()
	stop_spectate()
	end_native_call()
	cleanup_all_remotes()
	if status.role == 2 then
		if active_char_id ~= "lucia" then
			emit("vicefix_coop:char_save", {
				char_id = active_char_id,
				buckme = get_buckme(),
				props = collect_guest_props_csv(),
			})
		end
		restore_visitor_snapshot()
	end
	emit("vicefix_coop:leave", {})
	G.ui_release("vicefix_coop")
	Focus.clear_all()
end)

restore_visitor_snapshot()
vise.log("[ViceFix] leonida_coop.luau loaded — 6-player Shared-World Co-Op + Voice + Spectate ready ([F9] or LB+Right)!")
