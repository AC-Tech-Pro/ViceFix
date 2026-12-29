--!strict
-- Vice City Casino — Authoritative Economy, VIP Progression & Heist State
-- (`scripts/lib/leonida_casino_state.luau`)
--
-- SixM Portability Contract:
--   * Encapsulates every chip transaction, progressive jackpot update, VIP tier calculation,
--     and heist cooldown/security state behind clean atomic methods so migrating to an
--     authoritative SixM server replaces only the persistence adapter.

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
	heists_completed: number,
	heist_loot_total: number,
	alarm_disabled_until: number,
	cameras_disabled_until: number,
	cage_cooldown_until: number,
	safe_cooldown_until: number,
	vault_cooldown_until: number,
	atm_cooldown_until: number,
	truck_cooldown_until: number,
	rival_bankrolls: { [string]: number },
}

local STORAGE_KEY = "vicefix_casino_v1"
local state_cache: CasinoSave? = nil
local sim_clock = 0.0

local function default_save(): CasinoSave
	return {
		chips = 5000,
		total_won = 0,
		total_wagered = 0,
		hands_played = 0,
		poker_hands_won = 0,
		pool_matches_won = 0,
		jackpot_pool = 1250000,
		vip_tier = "guest",
		heists_completed = 0,
		heist_loot_total = 0,
		alarm_disabled_until = 0,
		cameras_disabled_until = 0,
		cage_cooldown_until = 0,
		safe_cooldown_until = 0,
		vault_cooldown_until = 0,
		atm_cooldown_until = 0,
		truck_cooldown_until = 0,
		rival_bankrolls = {},
	}
end

local function compute_vip_tier(st: CasinoSave): string
	if st.chips >= 10000000 or st.total_wagered >= 25000000 then
		return "sovereign"
	elseif st.chips >= 500000 or st.total_wagered >= 1500000 then
		return "platinum"
	elseif st.chips >= 50000 or st.total_wagered >= 150000 then
		return "gold"
	end
	return "guest"
end

function CasinoState.tick_clock(dt: number)
	if dt > 0 and dt < 1.0 then
		sim_clock += dt
	end
end

function CasinoState.now(): number
	return sim_clock
end

function CasinoState.load(): CasinoSave
	if state_cache ~= nil then
		return state_cache
	end
	local def = default_save()
	local ok, raw = pcall(function()
		return vise.storage.get(STORAGE_KEY)
	end)
	if ok and type(raw) == "table" then
		local r = raw :: { [string]: any }
		if type(r.chips) == "number" and r.chips >= 0 then def.chips = math.floor(r.chips) end
		if type(r.total_won) == "number" then def.total_won = math.floor(r.total_won) end
		if type(r.total_wagered) == "number" then def.total_wagered = math.floor(r.total_wagered) end
		if type(r.hands_played) == "number" then def.hands_played = math.floor(r.hands_played) end
		if type(r.poker_hands_won) == "number" then def.poker_hands_won = math.floor(r.poker_hands_won) end
		if type(r.pool_matches_won) == "number" then def.pool_matches_won = math.floor(r.pool_matches_won) end
		if type(r.jackpot_pool) == "number" and r.jackpot_pool >= 1250000 then def.jackpot_pool = math.floor(r.jackpot_pool) end
		if type(r.heists_completed) == "number" then def.heists_completed = math.floor(r.heists_completed) end
		if type(r.heist_loot_total) == "number" then def.heist_loot_total = math.floor(r.heist_loot_total) end
		if type(r.rival_bankrolls) == "table" then def.rival_bankrolls = r.rival_bankrolls end
	end
	def.vip_tier = compute_vip_tier(def)
	state_cache = def
	return def
end

function CasinoState.save()
	local st = CasinoState.load()
	st.vip_tier = compute_vip_tier(st)
	pcall(vise.storage.set, STORAGE_KEY, st)
end

-- Atomic chip adjustment (returns new balance)
function CasinoState.add_chips(delta: number, wagered: number?): number
	local st = CasinoState.load()
	local d = math.floor(delta)
	st.chips = math.max(0, st.chips + d)
	if d > 0 then
		st.total_won += d
	end
	if type(wagered) == "number" and wagered > 0 then
		local w = math.floor(wagered)
		st.total_wagered += w
		st.hands_played += 1
		-- Progressive Vice Jackpot grows by 2% of every wager across the floor!
		st.jackpot_pool = math.min(50000000, st.jackpot_pool + math.max(10, math.floor(w * 0.02)))
	end
	CasinoState.save()
	return st.chips
end

function CasinoState.claim_jackpot(): number
	local st = CasinoState.load()
	local payout = st.jackpot_pool
	st.chips += payout
	st.total_won += payout
	st.jackpot_pool = 1250000
	CasinoState.save()
	return payout
end

function CasinoState.record_poker_win()
	local st = CasinoState.load()
	st.poker_hands_won += 1
	CasinoState.save()
end

function CasinoState.record_pool_win()
	local st = CasinoState.load()
	st.pool_matches_won += 1
	CasinoState.save()
end

function CasinoState.record_heist_loot(amount: number, target_kind: string)
	local st = CasinoState.load()
	st.heists_completed += 1
	st.heist_loot_total += math.max(0, math.floor(amount))
	local t = sim_clock
	if target_kind == "cage" then
		st.cage_cooldown_until = t + 360.0
	elseif target_kind == "safe" then
		st.safe_cooldown_until = t + 480.0
	elseif target_kind == "vault" then
		st.vault_cooldown_until = t + 720.0
	elseif target_kind == "atm" then
		st.atm_cooldown_until = t + 300.0
	elseif target_kind == "truck" then
		st.truck_cooldown_until = t + 420.0
	end
	CasinoState.save()
end

function CasinoState.is_alarm_disabled(): boolean
	local st = CasinoState.load()
	return st.alarm_disabled_until > sim_clock
end

function CasinoState.is_cameras_disabled(): boolean
	local st = CasinoState.load()
	return st.cameras_disabled_until > sim_clock
end

function CasinoState.disable_security(duration_sec: number)
	local st = CasinoState.load()
	st.alarm_disabled_until = sim_clock + duration_sec
	st.cameras_disabled_until = sim_clock + duration_sec
	CasinoState.save()
end

function CasinoState.cooldown_remaining(target_kind: string): number
	local st = CasinoState.load()
	local until_t = 0.0
	if target_kind == "cage" then until_t = st.cage_cooldown_until
	elseif target_kind == "safe" then until_t = st.safe_cooldown_until
	elseif target_kind == "vault" then until_t = st.vault_cooldown_until
	elseif target_kind == "atm" then until_t = st.atm_cooldown_until
	elseif target_kind == "truck" then until_t = st.truck_cooldown_until
	end
	return math.max(0.0, until_t - sim_clock)
end

-- Helper to format dollar/chip amounts cleanly (e.g. "$1,250,000" or "$250M")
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
