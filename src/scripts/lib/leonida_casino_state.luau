--!strict
-- Vice City Casino — Authoritative Economy, VIP Progression & Heist State
-- (`scripts/lib/leonida_casino_state.luau`)
--
-- SixM Portability & Cross-VM Isolation Contract (`[P0-1]`):
--   * Strictly separates Economy/Gaming storage (`vicefix_casino_v1`, owned exclusively by
--     `leonida_casino.luau`) from Heist/Security storage (`vicefix_casino_heist_v1`, owned
--     exclusively by `leonida_casino_heist.luau`) so two isolated Luau VMs can NEVER
--     clobber each other's persisted chips, VIP passes, rival bankrolls, or heist stats!
--   * Session-local alarm/camera/cooldown timers remain purely in memory (per-session)
--     so cutting the Fuse Box never mutates or wipes persisted player bankrolls on disk.

local CasinoState = {}

export type CasinoSave = {
	chips: number,
	total_won: number,
	total_wagered: number,
	hands_played: number,
	poker_hands_won: number,
	pool_matches_won: number,
	jackpot_pool: number,
	vip_tier: string, -- "guest" | "gold" | "platinum" | "sovereign"
	vip_pass: boolean,
	heists_completed: number,
	heist_loot_total: number,
	alarm_disabled_until: number,
	cameras_disabled_until: number,
	cage_cooldown_until: number,
	safe_cooldown_until: number,
	atm_cooldown_until: number,
	rival_bankrolls: { [string]: number },
}

type EconSave = {
	-- Keep old fields for players who buy chips before their first heist
	-- on a split save. Only the heist script writes the new storage key.
	heists_completed: number?,
	heist_loot_total: number?,
	chips: number,
	total_won: number,
	total_wagered: number,
	hands_played: number,
	poker_hands_won: number,
	pool_matches_won: number,
	jackpot_pool: number,
	vip_tier: string,
	vip_pass: boolean,
	rival_bankrolls: { [string]: number },
}

type HeistSave = {
	heists_completed: number,
	heist_loot_total: number,
}

local ECON_STORAGE_KEY  = "vicefix_casino_v1"
local HEIST_STORAGE_KEY = "vicefix_casino_heist_v1"

local econ_cache: EconSave? = nil
local heist_cache: HeistSave? = nil
local sim_clock = 0.0

-- Runtime-only per-session heist security timers (never persisted into economy blob!)
local rt_alarm_disabled_until = 0.0
local rt_cameras_disabled_until = 0.0
local rt_cage_cooldown_until = 0.0
local rt_safe_cooldown_until = 0.0
local rt_atm_cooldown_until = 0.0

local function compute_vip_tier(e: EconSave): string
	if e.chips >= 10000000 or e.total_wagered >= 25000000 then
		return "sovereign"
	elseif e.chips >= 500000 or e.total_wagered >= 1500000 then
		return "platinum"
	elseif e.chips >= 50000 or e.total_wagered >= 150000 or e.vip_pass then
		return "gold"
	end
	return "guest"
end

local function load_econ(force_refresh: boolean?): EconSave
	if econ_cache ~= nil and force_refresh ~= true then
		return econ_cache
	end
	local def: EconSave = {
		chips = 5000,
		total_won = 0,
		total_wagered = 0,
		hands_played = 0,
		poker_hands_won = 0,
		pool_matches_won = 0,
		jackpot_pool = 1250000,
		vip_tier = "guest",
		vip_pass = false,
		rival_bankrolls = {},
	}
	local ok, raw = pcall(function()
		return vise.storage.get(ECON_STORAGE_KEY)
	end)
	-- A failed read is not a new player. Never overwrite their balance
	-- with the starting stack if storage is temporarily unavailable.
	if not ok and force_refresh then error("Casino balance unavailable") end
	if ok and type(raw) == "table" then
		local r = raw :: { [string]: any }
		if type(r.heists_completed) == "number" then def.heists_completed = r.heists_completed end
		if type(r.heist_loot_total) == "number" then def.heist_loot_total = r.heist_loot_total end
		if type(r.chips) == "number" and r.chips >= 0 then def.chips = math.floor(r.chips) end
		if type(r.total_won) == "number" then def.total_won = math.floor(r.total_won) end
		if type(r.total_wagered) == "number" then def.total_wagered = math.floor(r.total_wagered) end
		if type(r.hands_played) == "number" then def.hands_played = math.floor(r.hands_played) end
		if type(r.poker_hands_won) == "number" then def.poker_hands_won = math.floor(r.poker_hands_won) end
		if type(r.pool_matches_won) == "number" then def.pool_matches_won = math.floor(r.pool_matches_won) end
		if type(r.jackpot_pool) == "number" and r.jackpot_pool >= 1250000 then def.jackpot_pool = math.floor(r.jackpot_pool) end
		if type(r.vip_pass) == "boolean" then def.vip_pass = r.vip_pass end
		if type(r.rival_bankrolls) == "table" then def.rival_bankrolls = r.rival_bankrolls end
	end
	def.vip_tier = compute_vip_tier(def)
	if ok then econ_cache = def end
	return def
end

local function save_econ(e: EconSave)
	e.vip_tier = compute_vip_tier(e)
	local ok, result = pcall(vise.storage.set, ECON_STORAGE_KEY, e)
	if not ok or result == false then
		econ_cache = nil
		error("Casino balance could not be saved")
	end
	econ_cache = e
end

local function load_heist(force_refresh: boolean?): HeistSave
	if heist_cache ~= nil and force_refresh ~= true then
		return heist_cache
	end
	local def: HeistSave = {
		heists_completed = 0,
		heist_loot_total = 0,
	}
	local ok, raw = pcall(function()
		return vise.storage.get(HEIST_STORAGE_KEY)
	end)
	if not ok and force_refresh then error("Heist history unavailable") end
	if ok and type(raw) == "table" then
		local r = raw :: { [string]: any }
		if type(r.heists_completed) == "number" then def.heists_completed = math.floor(r.heists_completed) end
		if type(r.heist_loot_total) == "number" then def.heist_loot_total = math.floor(r.heist_loot_total) end
	else
		-- One-time read-only migration from legacy unified `vicefix_casino_v1` key (if present)
		local ok_leg, leg = pcall(function()
			return vise.storage.get(ECON_STORAGE_KEY)
		end)
		if not ok_leg and force_refresh then error("Legacy heist history unavailable") end
		if ok_leg and type(leg) == "table" then
			local lr = leg :: { [string]: any }
			if type(lr.heists_completed) == "number" then def.heists_completed = math.floor(lr.heists_completed) end
			if type(lr.heist_loot_total) == "number" then def.heist_loot_total = math.floor(lr.heist_loot_total) end
		end
	end
	heist_cache = def
	return def
end

local function save_heist(h: HeistSave)
	local ok, result = pcall(vise.storage.set, HEIST_STORAGE_KEY, h)
	if not ok or result == false then
		heist_cache = nil
		error("Heist history could not be saved")
	end
	heist_cache = h
end

function CasinoState.tick_clock(dt: number)
	if dt > 0 and dt < 2.0 then
		sim_clock += dt
	end
end

function CasinoState.now(): number
	return sim_clock
end

function CasinoState.load(): CasinoSave
	local e = load_econ(false)
	local h = load_heist(false)
	return {
		chips = e.chips,
		total_won = e.total_won,
		total_wagered = e.total_wagered,
		hands_played = e.hands_played,
		poker_hands_won = e.poker_hands_won,
		pool_matches_won = e.pool_matches_won,
		jackpot_pool = e.jackpot_pool,
		vip_tier = e.vip_tier,
		vip_pass = e.vip_pass,
		heists_completed = h.heists_completed,
		heist_loot_total = h.heist_loot_total,
		alarm_disabled_until = rt_alarm_disabled_until,
		cameras_disabled_until = rt_cameras_disabled_until,
		cage_cooldown_until = rt_cage_cooldown_until,
		safe_cooldown_until = rt_safe_cooldown_until,
		atm_cooldown_until = rt_atm_cooldown_until,
		rival_bankrolls = e.rival_bankrolls,
	}
end

function CasinoState.save()
	save_econ(load_econ(false))
end

local function adjust_chips(e: EconSave, delta: number, wagered: number?, hands: number?)
	local d = math.floor(delta)
	e.chips = math.max(0, e.chips + d)
	if d > 0 and ((wagered or 0) > 0 or (hands or 0) > 0) then
		e.total_won += d
	end
	e.hands_played += if hands and hands > 0 then math.floor(hands) elseif (wagered or 0) > 0 then 1 else 0
	if type(wagered) == "number" and wagered > 0 then
		local w = math.floor(wagered)
		e.total_wagered += w
		e.jackpot_pool = math.min(50000000, e.jackpot_pool + math.max(10, math.floor(w * 0.02)))
	end
end

function CasinoState.add_chips(delta: number, wagered: number?, hands: number?): number
	local e = load_econ(true)
	adjust_chips(e, delta, wagered, hands)
	save_econ(e)
	return e.chips
end

-- Commit the whole table result together. Slots already contributed on
-- each paid spin, so their final pool replaces the generic contribution.
function CasinoState.settle(delta: number, wagered: number, hands: number, poker_wins: number,
	pool_won: boolean, slot_pool: number?)
	if delta == 0 and wagered <= 0 and hands <= 0 and poker_wins <= 0 and not pool_won and not slot_pool then return end
	local e = load_econ(true)
	adjust_chips(e, delta, wagered, hands)
	if slot_pool and slot_pool >= 1250000 then
		e.jackpot_pool = math.clamp(math.floor(slot_pool), 1250000, 50000000)
	end
	e.poker_hands_won += math.max(0, math.floor(poker_wins))
	if pool_won then e.pool_matches_won += 1 end
	save_econ(e)
end

-- Read and remove the same stack, even if the menu snapshot is stale.
function CasinoState.take_stack(): number
	local e = load_econ(true)
	local amount = e.chips
	if amount > 0 then
		e.chips = 0
		save_econ(e)
	end
	return amount
end

function CasinoState.set_jackpot(v: number)
	if type(v) ~= "number" or v ~= v then return end
	local e = load_econ(true)
	e.jackpot_pool = math.clamp(math.floor(v), 1250000, 50000000)
	save_econ(e)
end

function CasinoState.claim_jackpot(): number
	local e = load_econ(true)
	local payout = e.jackpot_pool
	e.chips += payout
	e.total_won += payout
	e.jackpot_pool = 1250000
	save_econ(e)
	return payout
end

function CasinoState.set_vip_pass(granted: boolean)
	local e = load_econ(true)
	e.vip_pass = granted
	save_econ(e)
end

function CasinoState.has_vip_access(): boolean
	local e = load_econ(false)
	e.vip_tier = compute_vip_tier(e)
	return e.vip_pass or e.vip_tier ~= "guest" or e.chips >= 50000
end

function CasinoState.set_rival_bankroll(id: string, stack: number)
	if type(id) ~= "string" or id == "" or type(stack) ~= "number" or stack ~= stack then return end
	local e = load_econ(true)
	e.rival_bankrolls[id] = math.max(0, math.floor(stack))
	save_econ(e)
end

function CasinoState.record_poker_win(count: number?)
	local e = load_econ(true)
	local n = if type(count) == "number" and count > 0 then math.floor(count) else 1
	e.poker_hands_won += n
	save_econ(e)
end

function CasinoState.record_pool_win()
	local e = load_econ(true)
	e.pool_matches_won += 1
	save_econ(e)
end

-- Heist-owned persistence ONLY (`vicefix_casino_heist_v1`) — NEVER touches `vicefix_casino_v1`!
-- Each breached target counts on the first successful pickup only.
-- Later bundles contribute cash without restarting the cooldown.
function CasinoState.record_heist_loot(amount: number, target_kind: string, additional_bundle: boolean?)
	if amount < 1 or amount ~= math.floor(amount) or amount == math.huge then error("Invalid heist amount") end
	if target_kind ~= "safe" and target_kind ~= "cage" and target_kind ~= "atm" then error("Unknown heist target") end
	local h = load_heist(true)
	if not additional_bundle then h.heists_completed += 1 end
	h.heist_loot_total += amount
	save_heist(h)
	if additional_bundle then return end
	local t = sim_clock
	if target_kind == "cage" then
		rt_cage_cooldown_until = t + 360.0
	elseif target_kind == "safe" then
		rt_safe_cooldown_until = t + 480.0
	elseif target_kind == "atm" then
		rt_atm_cooldown_until = t + 300.0
	end
end

function CasinoState.is_alarm_disabled(): boolean
	return rt_alarm_disabled_until > sim_clock
end

function CasinoState.is_cameras_disabled(): boolean
	return rt_cameras_disabled_until > sim_clock
end

function CasinoState.disable_security(duration_sec: number)
	rt_alarm_disabled_until = sim_clock + duration_sec
	rt_cameras_disabled_until = sim_clock + duration_sec
end

function CasinoState.cooldown_remaining(target_kind: string): number
	local until_t = 0.0
	if target_kind == "cage" then until_t = rt_cage_cooldown_until
	elseif target_kind == "safe" then until_t = rt_safe_cooldown_until
	elseif target_kind == "atm" then until_t = rt_atm_cooldown_until
	end
	return math.max(0.0, until_t - sim_clock)
end

function CasinoState.fmt_money(n: number): string
	local v = math.floor(n + 0.5)
	local sign = if v < 0 then "-" else ""
	v = math.abs(v)
	local s = tostring(v)
	local out = ""
	local len = #s
	for i = 1, len do
		out ..= string.sub(s, i, i)
		local rem = len - i
		if rem > 0 and rem % 3 == 0 then
			out ..= ","
		end
	end
	return sign .. "$" .. out
end

return CasinoState
