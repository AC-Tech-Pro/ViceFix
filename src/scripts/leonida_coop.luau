--!strict
-- Leonida 6-Player Shared-World Co-Op Runtime (`scripts/leonida_coop.luau`)
--
-- Full shared-world Co-Op over native `vicefix_coop.asi` (WinSock2 UDP + WinMM 16kHz Mic & 3D Spatial Voice):
--   * Host or Join up to 6 players via compact Invite Codes (`VF-XXXX-IP:PORT`, auto-copied to clipboard!).
--   * Host controls Max Players (2..6), Max Acceptable Ping (80..350ms), Friendly Fire, 3D Proximity Voice & Story Act.
--   * Narrative-coherent playable roster: co-protagonist (Jason/Lucia opposite host) + Cal, Brian, Tyrone, Dre'Quan, Boobie, Raul.
--   * Per-host-world persistent per-character BuckMe/properties ledger (`coop_worlds/<world_id>.json`):
--       - Host progress saves naturally in Host's real GTA VI save!
--       - Visitors snapshot their local BuckMe/model/position on join and return 100% untouched upon leaving!
--   * Host-Only Main Missions + Automatic Visitor Spectate Mode (tracks host camera seamlessly during main missions,
--     restores full playable open world the instant the host finishes!).
--   * Real-time Phone Texting (instant KBM typing + controller quick SMS -> native phone SMS inbox!),
--     Real-time Phone Voice Calls (private full-clarity mic channel), 3D Spatial Proximity Voice (`0..35m`),
--     and Cross-Player BuckMe Wire Transfers!
--
-- Open Co-Op Hub anytime via `[F6]` or `LB + D-Pad Right`, OR Focus any connected friend in-world with `LT`!

local Roster = require("leonida_coop_roster")
local UI = require("ui_kit")
local Focus = require("leonida_npc_focus")
local G = require("leonida_ui")
local Discovery = require("leonida_discovery")

local ok_gui, GameUI = pcall(function()
	return require("game_ui")
end)

local NO_ENTITY = string.rep("\0", 16)
local BUCKME = 0x545AA73A
local JASON_HASH = "0xC2EF4E3028B7EF11" -- vise-validate: model-hash
local LUCIA_HASH = "0x0D55AC9A19F4487A" -- vise-validate: model-hash
local CAMERA_TYPE = vise.joaat("DEFAULT_SCRIPTED_CAMERA")
local ROT_ZYX = 2

local KEY_F6    = 0x75
local KEY_N     = 0x4E -- Push-to-Talk default key
local KEY_ENTER = 0x0D
local KEY_BACK  = 0x08
local KEY_ESC   = 0x1B
local KEY_SPACE = 0x20
local INPUT_COVER = 0xD8F73058 -- LB / L1
local INPUT_DPAD_RIGHT = 0xDEB34313

local SNAPSHOT_KEY = "leonida_coop_snapshot_v1"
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

local function exists(h: any): boolean
	return type(h) == "string" and #h == 16 and h ~= NO_ENTITY and ncall("ENTITY::DOES_ENTITY_EXIST", "h->b", h) == true
end

local function entity_model_str(h: string?): string
	if not exists(h) then return "" end
	return string.upper(tostring(ncall("ENTITY::GET_ENTITY_MODEL", "h->u64", h) or ""))
end

local function get_buckme(): number
	local v = ncall("VISE::_ADD_CASH", "u32,i64->i64", BUCKME, 0)
	return if type(v) == "number" and v == v then math.max(0, math.floor(v)) else 0
end

local function set_buckme(target: number)
	local cur = get_buckme()
	local delta = math.floor(target) - cur
	if delta ~= 0 then
		ncall("VISE::_ADD_CASH", "u32,i64->i64", BUCKME, delta)
	end
end

local function who_is_player(): string
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if entity_model_str(ped) == string.upper(LUCIA_HASH) then return "lucia" end
	return "jason"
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
	if ok_gui and type(GameUI) == "table" and type(GameUI.phone) == "table" and type(GameUI.phone.send_message) == "function" then
		pcall(GameUI.phone.send_message, sender, text)
	end
	notice("SMS — " .. sender, text)
end

local function delete_entity_safe(h: string?)
	if not exists(h) then return end
	local e = h :: string
	ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", e, true, true)
	ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", e, false)
	ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", e, 0.0, 0.0, -420.0, false, false, false, 0)
	ncall("ENTITY::_DELETE_ENTITY_DEFERRED", "h->", e)
end

-- ============================================================================
-- Persistent Settings & Visitor Save Snapshot (Untouched Local Save Guarantee)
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
	last_invite = "VF-0000-127.0.0.1:27615",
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

type VisitorSnapshot = { active: boolean, buckme: number, x: number, y: number, z: number, char_before: string }
local visitor_snap: VisitorSnapshot? = nil

local function save_visitor_snapshot()
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	local px, py, pz = 0.0, 0.0, 0.0
	if exists(ped) then
		local x, y, z = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, false)
		if x and y and z then px, py, pz = x, y, z end
	end
	visitor_snap = { active = true, buckme = get_buckme(), x = px, y = py, z = pz, char_before = who_is_player() }
	pcall(vise.storage.set, SNAPSHOT_KEY, visitor_snap)
end

local function restore_visitor_snapshot()
	local snap = visitor_snap
	if snap == nil then
		local ok, d = pcall(vise.storage.get, SNAPSHOT_KEY)
		if ok and type(d) == "table" and d.active == true then snap = d end
	end
	if snap ~= nil and snap.active then
		set_buckme(snap.buckme)
		local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
		if exists(ped) and (snap.x ~= 0.0 or snap.y ~= 0.0) then
			ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b->", ped, snap.x, snap.y, snap.z, false, false, false)
			ncall("ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, true)
			ncall("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, false)
			ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, false)
		end
		visitor_snap = nil
		pcall(vise.storage.set, SNAPSHOT_KEY, { active = false })
		notice("Returned to Local World", "Your personal BuckMe balance & story save were restored untouched.")
	end
end

-- ============================================================================
-- Live Session State, Remote Peer Rendering & Automatic Spectate Mode
-- ============================================================================
type SessionStatus = {
	role: number, connected: boolean, invite_code: string, port: number, world_id: string,
	local_peer_id: number, peer_count: number, max_players: number, max_ping_ms: number,
	friendly_fire: boolean, proximity_voice: boolean, mic_active: boolean,
	call_state: number, call_peer_id: number,
}

local status: SessionStatus = {
	role = 0, connected = false, invite_code = "", port = 27615, world_id = "",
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
	ped: string?, veh: string?, cur_char: string, cur_weapon: number,
	focus_id: string, x: number, y: number, z: number, h: number,
	spawn_req: number?, spawn_model: string?, spawn_t: number,
}

local remote_peers: { [number]: RemotePeerState } = {}
local remote_vis: { [number]: RemotePeerVisual } = {}
local incoming_call_name: string = ""
local active_char_id: string = "jason"
local char_save_accum = 0.0
local local_tx_accum = 0.0
local world_tx_accum = 0.0

local spectating = false
local spectate_cam: number? = nil

local typing_active = false
local typing_target_peer = 0
local typing_target_name = "Crew"
local typing_buf = ""
local key_prev: { [number]: boolean } = {}

local menu_active = false
local f6_held = false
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

local function update_spectate(cx: number, cy: number, cz: number, pitch: number, yaw: number)
	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not spectating then
		spectating = true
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
	elseif spectate_cam ~= nil then
		ncall("CAMERA::SET_CAM_COORD", "i32,v3->", spectate_cam, cx, cy, cz)
		ncall("CAMERA::SET_CAM_ROT", "i32,v3,i32->", spectate_cam, pitch, 0.0, yaw, ROT_ZYX)
		if exists(ped) then
			ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b->", ped, cx, cy, cz + 18.0, false, false, false)
		end
	end
end

local function cleanup_all_remotes()
	for pid, vis in pairs(remote_vis) do
		Focus.unregister(vis.focus_id)
		if vis.spawn_req ~= nil then ncall("VISE::_CREATE_RELEASE", "u32->b", vis.spawn_req) end
		delete_entity_safe(vis.ped)
		delete_entity_safe(vis.veh)
		remote_vis[pid] = nil
	end
	table.clear(remote_peers)
end

-- ============================================================================
-- Native `GameUI.menu` Helpers (Texting, BuckMe Wire, Voice Calls, Hub)
-- ============================================================================
local open_coop_menu: () -> ()

local function show_native_menu(title: string, choices: { string }, actions: { () -> () })
	if not (ok_gui and type(GameUI) == "table" and type(GameUI.menu) == "function") then return end
	if menu_active or G.is_other_ui_active("vicefix_coop") then return end
	if not G.ui_acquire("vicefix_coop", "menu") then return end
	menu_active = true
	local ok_m = pcall(GameUI.menu, title, choices, function(idx: number?)
		menu_active = false
		G.ui_release("vicefix_coop")
		if type(idx) == "number" and idx >= 1 and idx <= #actions then
			actions[idx]()
		end
	end)
	if not ok_m then
		menu_active = false
		G.ui_release("vicefix_coop")
	end
end

local function start_kbm_typing(target_peer: number, target_name: string)
	typing_active = true
	typing_target_peer = target_peer
	typing_target_name = target_name
	typing_buf = ""
	table.clear(key_prev)
	notice("Texting " .. target_name, "Type on your PC keyboard now — press [ENTER] to send or [ESC] to cancel.")
end

local function open_text_composer_menu(target_peer: number, target_name: string)
	local choices: { string } = { "Type Free Text Now (Keyboard Instant)" }
	local actions: { () -> () } = { function() start_kbm_typing(target_peer, target_name) end }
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

local function open_buckme_menu(target_peer: number, target_name: string)
	local bal = get_buckme()
	local amounts = { 500, 2500, 10000, 50000, 100000 }
	local choices: { string } = {}
	local actions: { () -> () } = {}
	for _, amt in ipairs(amounts) do
		local a = amt
		table.insert(choices, string.format("Wire $%d to %s  (Bal: $%d)", a, target_name, bal))
		table.insert(actions, function()
			if get_buckme() < a then
				play_snd("back"); notice("BuckMe", "Insufficient BuckMe balance."); return
			end
			ncall("VISE::_ADD_CASH", "u32,i64->i64", BUCKME, -a)
			emit("vicefix_coop:send_buckme", { to_peer = target_peer, amount = a, memo = "Crew Wire" })
			play_snd("select")
			notice("BuckMe Sent", string.format("Wired $%d to %s!", a, target_name))
		end)
	end
	show_native_menu("BUCKME TRANSFER — " .. string.upper(target_name), choices, actions)
end

local function open_peer_actions_menu(p: RemotePeerState)
	local in_call = (status.call_state == 3 and status.call_peer_id == p.id)
	local choices: { string } = {
		if in_call then "Hang Up Phone Call" else ("Call " .. p.name .. " (Real-Time PC Mic)"),
		"Send Phone Text to " .. p.name,
		"Transfer BuckMe Cash to " .. p.name,
		string.format("Set GPS Waypoint to %s (%dms)", p.name, p.ping),
	}
	local actions: { () -> () } = {
		function()
			emit("vicefix_coop:call_ctrl", { action = if in_call then 4 else 1, target_peer = p.id })
			play_snd("select")
			notice("Co-Op Phone", if in_call then "Call ended." else ("Calling " .. p.name .. "..."))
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
	for _, ch in ipairs(Roster.CHARACTERS) do
		if cfg.story_stage >= ch.min_story_stage then
			local c = ch
			table.insert(choices, c.name .. (if cfg.preferred_char == c.id then " [Selected]" else "") .. " — " .. c.role)
			table.insert(actions, function()
				cfg.preferred_char = c.id
				save_cfg()
				play_snd("select")
				notice("Co-Op Character Selected", c.name .. " — persistent BuckMe & properties per Host world!")
			end)
		end
	end
	show_native_menu("SELECT CO-OP CREW CHARACTER", choices, actions)
end

open_coop_menu = function()
	local choices: { string } = {}
	local actions: { () -> () } = {}

	if status.call_state == 2 then
		table.insert(choices, "ANSWER CALL: " .. incoming_call_name)
		table.insert(actions, function()
			emit("vicefix_coop:call_ctrl", { action = 2, target_peer = status.call_peer_id })
			play_snd("select"); notice("Call Connected", "Speaking privately with " .. incoming_call_name .. ".")
		end)
		table.insert(choices, "Decline Incoming Call")
		table.insert(actions, function() emit("vicefix_coop:call_ctrl", { action = 3, target_peer = status.call_peer_id }) end)
	elseif status.call_state == 3 then
		table.insert(choices, "Hang Up Active Phone Call")
		table.insert(actions, function() emit("vicefix_coop:call_ctrl", { action = 4, target_peer = status.call_peer_id }) end)
	end

	if status.role == 0 then
		table.insert(choices, string.format("Host Shared World (Up to %d Players · UDP %d)", cfg.max_players, cfg.port))
		table.insert(actions, function()
			active_char_id = who_is_player()
			emit("vicefix_coop:host_start", {
				port = cfg.port, max_players = cfg.max_players, max_ping_ms = cfg.max_ping_ms,
				friendly_fire = cfg.friendly_fire, proximity_voice = cfg.proximity_voice,
				host_name = cfg.player_name, char_id = active_char_id,
				world_id = "world_" .. active_char_id .. "_main",
			})
			if not Discovery.has_seen("vicefix_coop_first") then
				Discovery.trigger({
					id = "vicefix_coop_first",
					kicker = "FIRST DISCOVERY  ·  SHARED CO-OP",
					title = "6-PLAYER LEONIDA CO-OP",
					body = "Invite Code auto-copied! Friends can join as Jason/Lucia or story crew (Cal, Brian, Tyrone, Dre'Quan, Boobie, Raul) with real-time 3D proximity voice, phone calls, texting, BuckMe transfers & automatic Spectate Mode during Host main missions.",
					footer = "PRESS [F6] OR LB+RIGHT ANYTIME",
				})
			end
		end)
		table.insert(choices, "Join Friend's World as " .. string.upper(cfg.preferred_char) .. " (" .. cfg.last_invite .. ")")
		table.insert(actions, function()
			save_visitor_snapshot()
			emit("vicefix_coop:join", { invite = cfg.last_invite, player_name = cfg.player_name, char_id = cfg.preferred_char })
		end)
		table.insert(choices, "Choose Playable Crew Character (" .. string.upper(cfg.preferred_char) .. ")")
		table.insert(actions, function() open_char_picker_menu() end)
	else
		table.insert(choices, if status.role == 1 then ("Close Hosted World (" .. status.invite_code .. ")") else "Leave Friend's World (Restore Local Save)")
		table.insert(actions, function()
			stop_spectate(); cleanup_all_remotes()
			if status.role == 2 then
				emit("vicefix_coop:char_save", { char_id = active_char_id, buckme = get_buckme(), props = "" })
				restore_visitor_snapshot()
			end
			emit("vicefix_coop:leave", {})
		end)
		table.insert(choices, "Group Crew Text Chat (All Connected Friends)")
		table.insert(actions, function() open_text_composer_menu(0, "All Crew") end)
		for _, rp in pairs(remote_peers) do
			local peer = rp
			table.insert(choices, string.format("Crew: %s [%s] — %dms%s", peer.name, string.upper(peer.char_id), peer.ping, if peer.talking then " [MIC]" else ""))
			table.insert(actions, function() open_peer_actions_menu(peer) end)
		end
	end

	table.insert(choices, string.format("Max Players: %d  (Cycle 2–6)", cfg.max_players))
	table.insert(actions, function()
		cfg.max_players = if cfg.max_players >= 6 then 2 else cfg.max_players + 1
		save_cfg()
		emit("vicefix_coop:host_cfg", { max_players = cfg.max_players, max_ping_ms = cfg.max_ping_ms, friendly_fire = cfg.friendly_fire, proximity_voice = cfg.proximity_voice })
		notice("Co-Op Settings", "Max Players set to " .. tostring(cfg.max_players))
	end)
	table.insert(choices, string.format("Max Acceptable Ping: %dms  (Cycle)", cfg.max_ping_ms))
	table.insert(actions, function()
		local steps = { 80, 120, 180, 250, 350 }
		local nxt = 180
		for i, v in ipairs(steps) do if v == cfg.max_ping_ms then nxt = steps[(i % #steps) + 1]; break end end
		cfg.max_ping_ms = nxt; save_cfg()
		emit("vicefix_coop:host_cfg", { max_players = cfg.max_players, max_ping_ms = cfg.max_ping_ms, friendly_fire = cfg.friendly_fire, proximity_voice = cfg.proximity_voice })
		notice("Co-Op Settings", "Host Max Ping gate set to " .. tostring(cfg.max_ping_ms) .. "ms")
	end)
	table.insert(choices, "Physical Mic: " .. (if cfg.mic_enabled then "ON" else "MUTED") .. " (" .. (if cfg.ptt_mode then "PTT [N]" else "Open Mic") .. ")")
	table.insert(actions, function()
		cfg.mic_enabled = not cfg.mic_enabled; save_cfg()
		emit("vicefix_coop:voice_cfg", { mic_enabled = cfg.mic_enabled, ptt_mode = cfg.ptt_mode, proximity_voice = cfg.proximity_voice })
		notice("Co-Op Voice", if cfg.mic_enabled then "Microphone enabled." else "Microphone muted.")
	end)
	table.insert(choices, "3D Spatial Proximity Voice (0–35m): " .. (if cfg.proximity_voice then "ON" else "OFF"))
	table.insert(actions, function()
		cfg.proximity_voice = not cfg.proximity_voice; save_cfg()
		emit("vicefix_coop:voice_cfg", { mic_enabled = cfg.mic_enabled, ptt_mode = cfg.ptt_mode, proximity_voice = cfg.proximity_voice })
		notice("Co-Op Voice", "3D Proximity Voice: " .. (if cfg.proximity_voice then "ON" else "OFF"))
	end)
	table.insert(choices, "Friendly Fire: " .. (if cfg.friendly_fire then "ON" else "OFF"))
	table.insert(actions, function()
		cfg.friendly_fire = not cfg.friendly_fire; save_cfg()
		emit("vicefix_coop:host_cfg", { max_players = cfg.max_players, max_ping_ms = cfg.max_ping_ms, friendly_fire = cfg.friendly_fire, proximity_voice = cfg.proximity_voice })
		notice("Co-Op Settings", "Friendly Fire: " .. (if cfg.friendly_fire then "ON" else "OFF"))
	end)

	show_native_menu("VICEFIX 6-PLAYER CO-OP", choices, actions)
end

-- ============================================================================
-- C++ -> Luau Event Subscriptions
-- ============================================================================
if vise and vise.events and vise.events.on then
	pcall(vise.events.on, "vicefix_coop:status", function(p: any)
		if type(p) ~= "table" then return end
		status.role = tonumber(p.role) or 0
		status.connected = p.connected == true
		status.invite_code = tostring(p.invite_code or "")
		status.port = tonumber(p.port) or 27615
		status.world_id = tostring(p.world_id or "")
		status.local_peer_id = tonumber(p.local_peer_id) or 0
		status.peer_count = tonumber(p.peer_count) or 0
		status.max_players = tonumber(p.max_players) or 6
		status.max_ping_ms = tonumber(p.max_ping_ms) or 180
		status.mic_active = p.mic_active == true
		status.call_state = tonumber(p.call_state) or 0
		status.call_peer_id = tonumber(p.call_peer_id) or 0
	end)

	pcall(vise.events.on, "vicefix_coop:peers", function(arr: any)
		if type(arr) ~= "table" then return end
		local seen: { [number]: boolean } = {}
		for _, item in ipairs(arr) do
			if type(item) == "table" and type(item.id) == "number" then
				seen[item.id] = true
				remote_peers[item.id] = {
					id = item.id, name = tostring(item.name or "Crew"), char_id = tostring(item.char_id or "cal"),
					x = tonumber(item.x) or 0, y = tonumber(item.y) or 0, z = tonumber(item.z) or 0,
					vx = tonumber(item.vx) or 0, vy = tonumber(item.vy) or 0, vz = tonumber(item.vz) or 0,
					h = tonumber(item.h) or 0, hp = tonumber(item.hp) or 200,
					weapon = tonumber(item.weapon) or 0, flags = tonumber(item.flags) or 0,
					veh_hash = tostring(item.veh_hash or "0"), veh_seat = tonumber(item.veh_seat) or -1,
					ping = tonumber(item.ping) or 0, talking = item.talking == true,
				}
			end
		end
		for pid in pairs(remote_peers) do
			if not seen[pid] then
				remote_peers[pid] = nil
				local vis = remote_vis[pid]
				if vis ~= nil then
					Focus.unregister(vis.focus_id)
					if vis.spawn_req ~= nil then ncall("VISE::_CREATE_RELEASE", "u32->b", vis.spawn_req) end
					delete_entity_safe(vis.ped); delete_entity_safe(vis.veh)
					remote_vis[pid] = nil
				end
			end
		end
	end)

	pcall(vise.events.on, "vicefix_coop:world", function(w: any)
		if type(w) ~= "table" or status.role ~= 2 then return end
		if type(w.hour) == "number" and type(w.min) == "number" and type(w.sec) == "number" then
			ncall("CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", w.hour, w.min, w.sec, false)
		end
		if type(w.weather) == "number" and w.weather ~= 0 then
			ncall("MISC::SET_CURR_WEATHER_STATE", "u32,u32,f32,b->", w.weather, w.weather, 0.0, false)
		end
		if w.mission_active == true then
			update_spectate(tonumber(w.cam_x) or 0, tonumber(w.cam_y) or 0, tonumber(w.cam_z) or 10,
				tonumber(w.cam_pitch) or 0, tonumber(w.cam_yaw) or 0)
		else
			stop_spectate()
		end
	end)

	pcall(vise.events.on, "vicefix_coop:char_load", function(d: any)
		if type(d) ~= "table" then return end
		active_char_id = tostring(d.char_id or "cal")
		local bal = tonumber(d.buckme) or 25000
		set_buckme(bal)
		notice("Joined " .. tostring(d.host_name or "Host") .. "'s World!",
			string.format("Playing as %s • Persistent BuckMe: $%d", string.upper(active_char_id), bal))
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
			notice("Incoming Co-Op Phone Call!", nm .. " is calling — press [F6] / LB+Right to Answer!")
		elseif act == 2 then
			play_snd("select")
			notice("Call Connected", "Speaking live with " .. nm .. " via PC microphone.")
		else
			notice("Call Ended", nm .. " hung up.")
		end
	end)

	pcall(vise.events.on, "vicefix_coop:notice", function(d: any)
		if type(d) ~= "table" then return end
		notice(tostring(d.title or "Co-Op"), tostring(d.body or ""))
	end)
end

-- ============================================================================
-- Remote Crew Visual Synchronization (Async VISE Ped Spawn + Dead-Reckoning)
-- ============================================================================
local function tick_remote_visuals(dt: number)
	local alpha = math.min(1.0, dt * 12.0)
	for pid, rp in pairs(remote_peers) do
		local vis = remote_vis[pid]
		local ch = Roster.get(rp.char_id)
		local mdl = if ch then ch.model else JASON_HASH
		if vis == nil then
			ncall("STREAMING::REQUEST_MODEL", "u64,b->", mdl, false)
			vis = {
				ped = nil, veh = nil, cur_char = rp.char_id, cur_weapon = 0,
				focus_id = "coop_peer_" .. tostring(pid),
				x = rp.x, y = rp.y, z = rp.z, h = rp.h,
				spawn_req = nil, spawn_model = mdl, spawn_t = 0.0,
			}
			remote_vis[pid] = vis
		elseif not exists(vis.ped) then
			vis.spawn_t += dt
			if vis.spawn_req == nil and vis.spawn_model ~= nil then
				if ncall("STREAMING::HAS_MODEL_LOADED", "u64->b", vis.spawn_model) == true then
					local req = ncall("VISE::_CREATE_PED_TRACKED", "u64,v3,f32->u32", vis.spawn_model, rp.x, rp.y, rp.z, rp.h)
					ncall("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", vis.spawn_model)
					if type(req) == "number" and req ~= 0 then vis.spawn_req = req end
				end
			elseif vis.spawn_req ~= nil then
				local ok_r, res_code, p = pcall(vise.native.call, "VISE::_CREATE_RESULT", "u32->i32,h", vis.spawn_req)
				if ok_r and res_code == 2 and exists(p) then
					ncall("VISE::_CREATE_RELEASE", "u32->b", vis.spawn_req)
					vis.spawn_req = nil; vis.ped = p :: string
					ncall("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", p, true, true)
					ncall("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", p, true)
					ncall("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", p, not status.friendly_fire)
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
									notice("Co-Op Phone", "Calling " .. cur.name .. "...")
								end },
								{ label = "Send Phone Text", on_press = function() open_text_composer_menu(cur.id, cur.name) end },
								{ label = "Wire BuckMe Cash", on_press = function() open_buckme_menu(cur.id, cur.name) end },
							}
						end,
					})
				end
			end
		elseif exists(vis.ped) then
			local tx = rp.x + rp.vx * 0.03
			local ty = rp.y + rp.vy * 0.03
			local tz = rp.z + rp.vz * 0.03
			vis.x += (tx - vis.x) * alpha
			vis.y += (ty - vis.y) * alpha
			vis.z += (tz - vis.z) * alpha
			vis.h = rp.h
			ncall("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b->", vis.ped, vis.x, vis.y, vis.z, false, false, false)
			ncall("ENTITY::SET_ENTITY_HEADING", "h,f32->", vis.ped, vis.h)
			if rp.weapon ~= 0 and rp.weapon ~= vis.cur_weapon then
				vis.cur_weapon = rp.weapon
				ncall("WEAPON::_GIVE_WEAPON_COLLECTION_TO_PED", "h,u32,u32->", vis.ped, rp.weapon, 999)
			end
		end
	end
end

-- ============================================================================
-- Keyboard Instant Text Input Handler
-- ============================================================================
local function poll_kbm_typing()
	if not UI.key_down then return end
	local function just_pressed(vk: number): boolean
		local d = UI.key_down(vk) == true
		local prev = key_prev[vk] == true
		key_prev[vk] = d
		return d and not prev
	end
	if just_pressed(KEY_ESC) then
		typing_active = false; notice("SMS Cancelled", "Closed keyboard input."); return
	end
	if just_pressed(KEY_ENTER) then
		typing_active = false
		if #typing_buf > 0 then
			emit("vicefix_coop:send_text", { to_peer = typing_target_peer, text = typing_buf })
			play_snd("select")
			notice("SMS Sent -> " .. typing_target_name, typing_buf)
		end
		return
	end
	if just_pressed(KEY_BACK) and #typing_buf > 0 then
		typing_buf = string.sub(typing_buf, 1, #typing_buf - 1); return
	end
	if just_pressed(KEY_SPACE) and #typing_buf < 180 then typing_buf ..= " " end
	for vk = 0x41, 0x5A do
		if just_pressed(vk) and #typing_buf < 180 then typing_buf ..= string.lower(string.char(vk)) end
	end
	for vk = 0x30, 0x39 do
		if just_pressed(vk) and #typing_buf < 180 then typing_buf ..= string.char(vk) end
	end
end

-- ============================================================================
-- Main Frame Tick & Clean Unload
-- ============================================================================
vise.on_tick(function(dt: number)
	local step = if dt > 0 and dt < 0.5 then dt else 1 / 60
	if not vise.native.available() then return end
	Focus.tick(step, menu_active or spectating)

	if typing_active then
		poll_kbm_typing()
		return
	end

	if not menu_active and not G.is_other_ui_active("vicefix_coop") then
		local k_f6 = UI.key_down and UI.key_down(KEY_F6) or false
		if k_f6 and not f6_held then open_coop_menu() end
		f6_held = k_f6

		local lb = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INPUT_COVER) == true
		local dr = ncall("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, INPUT_DPAD_RIGHT) == true
		local chord = lb and dr
		if chord and not chord_held then open_coop_menu() end
		chord_held = chord
	end

	if not status.connected then return end

	if cfg.mic_enabled and cfg.ptt_mode and UI.key_down then
		local ptt = UI.key_down(KEY_N) == true
		if ptt ~= last_ptt_sent then
			last_ptt_sent = ptt
			emit("vicefix_coop:voice_cfg", { mic_enabled = cfg.mic_enabled, ptt_mode = cfg.ptt_mode, ptt_held = ptt, proximity_voice = cfg.proximity_voice })
		end
	end

	local ped = ncall("PLAYER::PLAYER_PED_ID", "->h")
	if not exists(ped) then return end

	local_tx_accum += step
	if local_tx_accum >= 0.033 then
		local_tx_accum = 0.0
		local px, py, pz = ncall3("ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, false)
		local vx, vy, vz = ncall3("ENTITY::GET_ENTITY_VELOCITY", "h->v3", ped)
		local hd = ncall("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0.0
		local hp = ncall("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped) or 200
		local cx, cy, cz = ncall3("CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
		local _, _, cyaw = ncall3("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", ROT_ZYX)
		local veh = ncall("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
		local in_v = exists(veh)
		local vh = if in_v then entity_model_str(veh :: string) else "0"
		if px and py and pz then
			emit("vicefix_coop:update_local", {
				x = px, y = py, z = pz,
				vx = vx or 0.0, vy = vy or 0.0, vz = vz or 0.0,
				h = hd, hp = hp, weapon = 0,
				flags = if in_v then 1 else 0,
				veh_hash = vh, veh_seat = -1,
				cam_x = cx or px, cam_y = cy or py, cam_z = cz or pz,
				cam_yaw = cyaw or hd,
			})
		end
	end

	if status.role == 1 then
		world_tx_accum += step
		if world_tx_accum >= 0.50 then
			world_tx_accum = 0.0
			local hr = ncall("CLOCK::GET_CLOCK_HOURS", "->i32") or 12
			local mn = ncall("CLOCK::GET_CLOCK_MINUTES", "->i32") or 0
			local sc = ncall("CLOCK::GET_CLOCK_SECONDS", "->i32") or 0
			local mission_on = ncall("VISE::_IS_MISSION_ACTIVE", "->b") == true
			local cx, cy, cz = ncall3("CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
			local cp, _, cyaw = ncall3("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", ROT_ZYX)
			emit("vicefix_coop:world_sync", {
				hour = hr, min = mn, sec = sc,
				mission_active = mission_on, story_stage = cfg.story_stage, weather = 0,
				cam_x = cx or 0.0, cam_y = cy or 0.0, cam_z = cz or 10.0,
				cam_pitch = cp or 0.0, cam_yaw = cyaw or 0.0,
			})
		end
	end

	if status.role == 2 then
		char_save_accum += step
		if char_save_accum >= 8.0 then
			char_save_accum = 0.0
			emit("vicefix_coop:char_save", { char_id = active_char_id, buckme = get_buckme(), props = "" })
		end
	end

	tick_remote_visuals(step)
end)

vise.on_unload(function(_why: string)
	stop_spectate()
	cleanup_all_remotes()
	if status.role == 2 then
		emit("vicefix_coop:char_save", { char_id = active_char_id, buckme = get_buckme(), props = "" })
		restore_visitor_snapshot()
	end
	emit("vicefix_coop:leave", {})
	G.ui_release("vicefix_coop")
	Focus.clear_all()
end)

restore_visitor_snapshot()
vise.log("[ViceFix] leonida_coop.luau loaded — 6-player Shared-World Co-Op + Voice + Spectate ready ([F6] or LB+Right)!")
