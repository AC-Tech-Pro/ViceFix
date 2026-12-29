#pragma once
// ViceFix — 100% Diegetic In-World Vice City Casino Controller (`vicefix_casino_diegetic.hpp`)
//
// ZERO 2D POPUP MODALS — ZERO DRAWN 2D CARDS, WHEELS, REELS OR SAFE DIALS!
//   * All 7 Casino games happen PHYSICALLY IN 3D in the enclosed Vice City Casino interior:
//       - RDR2-grade Texas Hold'em Poker (3D dealt cards on felt, 3D chip stacks, 3D card peek)
//       - Multi-Deck Blackjack (3D dealt cards & chips)
//       - European / American Roulette (spinning 3D numbered wheel rotor & orbiting 3D ivory ball)
//       - 3-Theme Luxury Slot Machines (3 physical spinning 3D reel drums inside the cabinet)
//       - Vice City Craps (2 tumbling 3D ruby casino dice landing face-up on rolled pips)
//       - Punto Banco Baccarat (3D dealt Player/Banker cards & chips)
//       - Wagered 8-Ball Pool (all 16 real GTA VI 3D pool balls + 3D cue on `prop_am_pool_table_01a`)
//   * Controlled exclusively through GTA VI's real native bottom-right button prompts
//     (`HUD::_UI_PROMPT_*` via `vise_gameui_api_v1::prompt_show_for`) + analog/KBM bet & aim!
//   * Renders ONLY a whisper-clean, unobtrusive RDR2-style bottom-left numeric ticker (Pot /
//     Chips / Turn status — pure shadowed typography, ZERO modal box, 98.5% open 3D world!).

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <xinput.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <sstream>
#include <string>
#include <vector>

#include "vise.h"
#include "vicefix_poker_engine.hpp"
#include "vicefix_casino_games.hpp"

namespace vicefix_casino {

enum class ActiveGame : int {
    None      = 0,
    Poker     = 1,
    Blackjack = 2,
    Roulette  = 3,
    Slots     = 4,
    Craps     = 5,
    Baccarat  = 6,
    Pool      = 7,
};

struct CasinoSessionResult {
    bool dirty = false;
    std::string game;
    std::string table_id;
    int64_t chip_delta = 0;
    int64_t jackpot_pool = 1250000;
    bool hit_jackpot = false;
    bool poker_billionaire_win = false;
    bool pool_won = false;
    bool session_closed = false;
};

struct DiegeticPromptSpec {
    uint32_t action = 0; // GTA VI control action hash (ACT_CTX_A, X, Y, B)
    std::string label;
};

using XInputGetStateFn = DWORD(WINAPI*)(DWORD, XINPUT_STATE*);

struct CasinoUiController {
    ActiveGame active = ActiveGame::None;
    PokerEngine poker{};
    BlackjackEngine bj{};
    RouletteEngine roulette{};
    SlotsEngine slots{};
    CrapsEngine craps{};
    BaccaratEngine baccarat{};
    PoolEngine pool{};

    std::vector<PokerEventOut> pending_npc_events;
    CasinoSessionResult pending_result{};

    // Input edge state (smooth KBM + Xbox/DualSense support alongside native prompt triggers)
    XInputGetStateFn xinput_fn = nullptr;
    uint64_t last_ms = 0;
    uint64_t last_scene_emit_ms = 0;
    uint64_t last_scene_sig = 0;
    uint64_t open_ms = 0;
    uint64_t last_action_ms = 0;
    bool prev_l = false, prev_r = false, prev_u = false, prev_d = false;
    bool prev_a = false, prev_b = false, prev_q = false, prev_e = false;
    bool poker_peeking = false;
    float slot_reel_ang[5]{};

    static constexpr uint32_t kActA = 0x5181713Du; // GTA VI 1.0.2.1 INPUT_CONTEXT_A (A / E)
    static constexpr uint32_t kActX = 0xE3BF959Bu; // GTA VI 1.0.2.1 INPUT_CONTEXT_X (X / F)
    static constexpr uint32_t kActY = 0xD51B784Fu; // GTA VI 1.0.2.1 INPUT_CONTEXT_Y (Y / R)
    static constexpr uint32_t kActB = 0x3B24C470u; // GTA VI 1.0.2.1 INPUT_CONTEXT_B (B / Ctrl)

    void mark_opened() {
        open_ms = GetTickCount64();
        last_ms = open_ms;
        last_action_ms = open_ms;
        last_scene_sig = 0;
        last_scene_emit_ms = 0;
        poker_peeking = false;
        for (int i = 0; i < 5; ++i) slot_reel_ang[i] = 0.0f;
        prev_l = prev_r = prev_u = prev_d = false;
        prev_a = prev_b = prev_q = prev_e = true; // prevent open-key bleed!
    }

    void shutdown() {
        active = ActiveGame::None;
        poker_peeking = false;
    }

    static std::string card_code(const Card& c) {
        if (!c.valid()) return "back";
        static constexpr const char* kR[] = {"","","2","3","4","5","6","7","8","9","10","j","q","k","a"};
        static constexpr const char* kS[] = {"s","h","d","c"};
        return std::string(kR[c.rank]) + kS[c.suit];
    }

    static std::string jesc(const std::string& s) {
        std::string o;
        o.reserve(s.size() + 8);
        for (char c : s) {
            if (c == '\\') o += "\\\\";
            else if (c == '"') o += "\\\"";
            else if (c == '\n') o += "\\n";
            else if (static_cast<unsigned char>(c) >= 0x20) o += c;
        }
        return o;
    }

    static const char* roulette_slot_label(int c) {
        if (c == 0) return "0 GREEN (35:1)";
        if (c >= 1 && c <= 36) {
            static thread_local char buf[32];
            std::snprintf(buf, sizeof(buf), "#%d %s (35:1)", c, RouletteEngine::is_red(c) ? "RED" : "BLK");
            return buf;
        }
        switch (c) {
            case 37: return "RED (1:1)";
            case 38: return "BLACK (1:1)";
            case 39: return "EVEN (1:1)";
            case 40: return "ODD (1:1)";
            case 41: return "1-18 LOW (1:1)";
            case 42: return "19-36 HIGH (1:1)";
            case 43: return "1st 12 (2:1)";
            case 44: return "2nd 12 (2:1)";
            case 45: return "3rd 12 (2:1)";
            default: return "RED (1:1)";
        }
    }

    static const char* craps_slot_label(int c) {
        static constexpr const char* kL[7] = {
            "PASS LINE (1:1)", "DON'T PASS (1:1)", "FIELD (2:1)",
            "PLACE 6 (7:6)", "PLACE 8 (7:6)", "ANY 7 (4:1)", "ANY CRAPS (7:1)"
        };
        return kL[std::clamp(c, 0, 6)];
    }

    // Current native GTA VI bottom-right prompts for the active 3D game!
    std::vector<DiegeticPromptSpec> current_prompts() const {
        std::vector<DiegeticPromptSpec> out;
        if (active == ActiveGame::Poker) {
            bool my_turn = poker.is_player_turn();
            if (poker.phase == PokerPhase::Idle || poker.phase == PokerPhase::HandEnd || poker.phase == PokerPhase::Showdown) {
                out.push_back({kActA, "Deal Next Hand"});
            } else if (my_turn) {
                int64_t to_call = std::max<int64_t>(0, poker.current_bet - poker.seats[0].bet_round);
                if (to_call <= 0) out.push_back({kActA, "Check"});
                else out.push_back({kActA, "Call " + PokerEngine::fmt_chips(std::min(to_call, poker.seats[0].stack))});
                out.push_back({kActY, (to_call > 0 ? "Raise " : "Bet ") + PokerEngine::fmt_chips(poker.player_raise_amt)});
                out.push_back({kActX, "Fold"});
            }
            out.push_back({kActB, "Stand Up"});
        } else if (active == ActiveGame::Blackjack) {
            if (bj.phase == 0 || bj.phase == 3) {
                out.push_back({kActA, "Deal (" + PokerEngine::fmt_chips(bj.current_wager) + ")"});
                out.push_back({kActY, "Increase Bet"});
                out.push_back({kActX, "Lower Bet"});
            } else if (bj.phase == 1) {
                out.push_back({kActA, "Hit"});
                out.push_back({kActX, "Stand"});
                if (bj.can_double()) out.push_back({kActY, "Double Down"});
                else if (bj.can_split()) out.push_back({kActY, "Split Pair"});
            }
            out.push_back({kActB, "Stand Up"});
        } else if (active == ActiveGame::Roulette) {
            if (!roulette.spinning) {
                out.push_back({kActA, "Place Chip (" + PokerEngine::fmt_chips(roulette.chip_denom) + ")"});
                if (!roulette.bets.empty()) out.push_back({kActY, "Spin Wheel"});
                out.push_back({kActX, "Next Bet Spot"});
            }
            out.push_back({kActB, "Stand Up"});
        } else if (active == ActiveGame::Slots) {
            if (!slots.spinning) {
                out.push_back({kActA, slots.free_spins > 0 ? "Free Spin" : ("Pull Lever (" + PokerEngine::fmt_chips(slots.bet) + ")")});
                out.push_back({kActY, "Raise Bet"});
                out.push_back({kActX, "Lower Bet"});
            }
            out.push_back({kActB, "Leave Machine"});
        } else if (active == ActiveGame::Craps) {
            if (!craps.rolling) {
                out.push_back({kActA, "Place Bet (" + PokerEngine::fmt_chips(craps.denom) + ")"});
                int64_t tot = 0; for (auto b : craps.bets) tot += b;
                if (tot > 0) out.push_back({kActY, "Roll Dice"});
                out.push_back({kActX, "Next Bet Zone"});
            }
            out.push_back({kActB, "Leave Table"});
        } else if (active == ActiveGame::Baccarat) {
            if (!baccarat.dealing) {
                out.push_back({kActA, "Bet Player + Deal"});
                out.push_back({kActX, "Bet Banker + Deal"});
                out.push_back({kActY, "Bet Tie 8:1 + Deal"});
            }
            out.push_back({kActB, "Stand Up"});
        } else if (active == ActiveGame::Pool) {
            if (pool.phase == 0 || pool.phase == 4) {
                out.push_back({kActA, pool.phase == 4 ? "Rematch" : ("Break Rack (" + PokerEngine::fmt_chips(pool.wager) + ")")});
                out.push_back({kActY, "Raise Wager"});
                out.push_back({kActX, "Lower Wager"});
            } else if (pool.phase == 1 && pool.player_turn) {
                out.push_back({kActA, "Strike Cue Ball"});
                out.push_back({kActY, "More Power"});
                out.push_back({kActX, "Softer Shot"});
            }
            out.push_back({kActB, "Leave Table"});
        }
        return out;
    }

    // Dispatch a pressed native bottom-right GTA VI prompt action (A/X/Y/B)
    void trigger_prompt_action(uint32_t act) {
        uint64_t now = GetTickCount64();
        if (now - last_action_ms < 200u) return;
        last_action_ms = now;

        if (act == kActB) {
            close_and_commit();
            return;
        }
        if (active == ActiveGame::Poker) {
            if (poker.phase == PokerPhase::Idle || poker.phase == PokerPhase::HandEnd || poker.phase == PokerPhase::Showdown) {
                if (act == kActA) poker.start_new_hand();
            } else if (poker.is_player_turn()) {
                if (act == kActA) poker.player_check_or_call();
                else if (act == kActY) poker.player_raise();
                else if (act == kActX) poker.player_fold();
            }
        } else if (active == ActiveGame::Blackjack) {
            if (bj.phase == 0 || bj.phase == 3) {
                if (act == kActA) bj.deal_hand();
                else if (act == kActY) bj.adjust_wager(+1);
                else if (act == kActX) bj.adjust_wager(-1);
            } else if (bj.phase == 1) {
                if (act == kActA) bj.hit();
                else if (act == kActX) bj.stand();
                else if (act == kActY) {
                    if (bj.can_double()) bj.double_down();
                    else if (bj.can_split()) bj.split();
                }
            }
        } else if (active == ActiveGame::Roulette) {
            if (!roulette.spinning) {
                if (act == kActA) roulette.place_bet_at(roulette.cursor);
                else if (act == kActY) roulette.spin();
                else if (act == kActX) {
                    static constexpr int kOrder[] = {37, 38, 39, 40, 43, 44, 45, 0, 7, 17, 23, 32};
                    int cur_i = 0;
                    for (int i = 0; i < 12; ++i) if (kOrder[i] == roulette.cursor) { cur_i = i; break; }
                    roulette.cursor = kOrder[(cur_i + 1) % 12];
                }
            }
        } else if (active == ActiveGame::Slots) {
            if (!slots.spinning) {
                if (act == kActA) slots.spin();
                else if (act == kActY) slots.adjust_bet(+1);
                else if (act == kActX) slots.adjust_bet(-1);
            }
        } else if (active == ActiveGame::Craps) {
            if (!craps.rolling) {
                if (act == kActA) craps.add_bet(craps.cursor);
                else if (act == kActY) craps.roll_dice();
                else if (act == kActX) craps.cursor = (craps.cursor + 1) % 7;
            }
        } else if (active == ActiveGame::Baccarat) {
            if (!baccarat.dealing) {
                baccarat.clear_bets();
                if (act == kActA) { baccarat.add_bet(0); baccarat.deal(); }
                else if (act == kActX) { baccarat.add_bet(1); baccarat.deal(); }
                else if (act == kActY) { baccarat.add_bet(2); baccarat.deal(); }
            }
        } else if (active == ActiveGame::Pool) {
            if (pool.phase == 0 || pool.phase == 4) {
                if (act == kActA) pool.start_match();
                else if (act == kActY) {
                    int64_t step = std::max<int64_t>(500, pool.wager / 4);
                    pool.wager = std::clamp(pool.wager + step, pool.min_bet, std::min(pool.max_bet, std::max(pool.min_bet, pool.chips)));
                } else if (act == kActX) {
                    int64_t step = std::max<int64_t>(500, pool.wager / 4);
                    pool.wager = std::clamp(pool.wager - step, pool.min_bet, std::min(pool.max_bet, std::max(pool.min_bet, pool.chips)));
                }
            } else if (pool.phase == 1 && pool.player_turn) {
                if (act == kActA) pool.shoot(pool.aim_angle, pool.power);
                else if (act == kActY) pool.power = std::clamp(pool.power + 0.12f, 0.15f, 1.0f);
                else if (act == kActX) pool.power = std::clamp(pool.power - 0.12f, 0.15f, 1.0f);
            }
        }
    }

    void close_and_commit() {
        if (active == ActiveGame::None) return;
        pending_result = CasinoSessionResult{};
        pending_result.dirty = true;
        pending_result.session_closed = true;
        if (active == ActiveGame::Poker) {
            pending_result.game = "poker";
            pending_result.table_id = poker.table_id;
            pending_result.chip_delta = poker.net_session_delta();
            pending_result.poker_billionaire_win = (poker.tier == "billionaire" && poker.net_session_delta() >= 10000000);
        } else if (active == ActiveGame::Blackjack) {
            pending_result.game = "blackjack";
            pending_result.table_id = bj.table_id;
            pending_result.chip_delta = bj.net_delta();
        } else if (active == ActiveGame::Roulette) {
            roulette.clear_bets();
            pending_result.game = "roulette";
            pending_result.table_id = roulette.table_id;
            pending_result.chip_delta = roulette.net_delta();
        } else if (active == ActiveGame::Slots) {
            pending_result.game = "slots";
            pending_result.table_id = slots.table_id;
            pending_result.chip_delta = slots.net_delta();
            pending_result.jackpot_pool = slots.jackpot_pool;
            pending_result.hit_jackpot = slots.hit_jackpot;
        } else if (active == ActiveGame::Craps) {
            craps.clear_bets();
            pending_result.game = "craps";
            pending_result.table_id = craps.table_id;
            pending_result.chip_delta = craps.net_delta();
        } else if (active == ActiveGame::Baccarat) {
            baccarat.clear_bets();
            pending_result.game = "baccarat";
            pending_result.table_id = baccarat.table_id;
            pending_result.chip_delta = baccarat.net_delta();
        } else if (active == ActiveGame::Pool) {
            pending_result.game = "pool";
            pending_result.table_id = pool.table_id;
            pending_result.chip_delta = pool.net_delta();
            pending_result.pool_won = pool.player_won;
        }
        active = ActiveGame::None;
        poker_peeking = false;
    }

    // Tick simulation + analog/keyboard controls (called every game tick from C++ bridge!)
    void tick(HWND hwnd, std::string& out_scene_json) {
        if (active == ActiveGame::None) return;

        uint64_t now = GetTickCount64();
        float dt = (last_ms > 0) ? std::clamp(static_cast<float>(now - last_ms) / 1000.0f, 0.001f, 0.05f) : 0.016f;
        last_ms = now;

        // Continuous analog controls (Card Peek, Raise slider, Roulette/Craps spot, Pool Aim)
        // Primary A/X/Y/B triggers come straight from GTA VI's native prompt_pressed()!
        bool fg = (!hwnd) || (GetForegroundWindow() == hwnd);
        auto kd = [&](int vk) { return fg && ((GetAsyncKeyState(vk) & 0x8000) != 0); };
        XINPUT_STATE xs{};
        bool has_pad = (xinput_fn && xinput_fn(0, &xs) == ERROR_SUCCESS);
        WORD btn = has_pad ? xs.Gamepad.wButtons : 0;
        float lx = has_pad ? (std::fabs(xs.Gamepad.sThumbLX) > 6500 ? xs.Gamepad.sThumbLX / 32767.0f : 0.0f) : 0.0f;
        float ly = has_pad ? (std::fabs(xs.Gamepad.sThumbLY) > 6500 ? xs.Gamepad.sThumbLY / 32767.0f : 0.0f) : 0.0f;

        bool cur_l = kd(VK_LEFT) || kd('A') || ((btn & XINPUT_GAMEPAD_DPAD_LEFT) != 0);
        bool cur_r = kd(VK_RIGHT) || kd('D') || ((btn & XINPUT_GAMEPAD_DPAD_RIGHT) != 0);
        bool cur_u = kd(VK_UP) || kd('W') || ((btn & XINPUT_GAMEPAD_DPAD_UP) != 0);
        bool cur_d = kd(VK_DOWN) || kd('S') || ((btn & XINPUT_GAMEPAD_DPAD_DOWN) != 0);
        bool cur_q = kd('Q') || ((btn & XINPUT_GAMEPAD_LEFT_SHOULDER) != 0);
        bool cur_e = kd(VK_TAB) || ((btn & XINPUT_GAMEPAD_RIGHT_SHOULDER) != 0);
        bool cur_a = kd(VK_RETURN) || kd(VK_SPACE);
        bool cur_b = kd(VK_ESCAPE) || kd(VK_BACK);

        bool edge_l = cur_l && !prev_l;
        bool edge_r = cur_r && !prev_r;
        bool edge_u = cur_u && !prev_u;
        bool edge_d = cur_d && !prev_d;
        bool edge_q = cur_q && !prev_q;
        bool edge_e = cur_e && !prev_e;
        bool edge_a = cur_a && !prev_a;
        bool edge_b = cur_b && !prev_b;

        if (now - open_ms > 350u) {
            if (edge_b) {
                close_and_commit();
                return;
            }
            if (active == ActiveGame::Poker) {
                // Hold LB or SHIFT to peek 3D hole cards (RDR2-style — never conflicts with GTA VI TAB Weapon Wheel!)
                poker_peeking = kd(VK_SHIFT) || ((btn & XINPUT_GAMEPAD_LEFT_SHOULDER) != 0);
                poker.peek_cards = poker_peeking;
                if (edge_r || edge_u) poker.adjust_raise(+1);
                if (edge_l || edge_d) poker.adjust_raise(-1);
                if (edge_e && !kd(VK_TAB)) poker.set_raise_preset(1.0f); // RB = Pot bet preset
                if (edge_a) trigger_prompt_action(kActA);
            } else if (active == ActiveGame::Blackjack) {
                if (edge_r || edge_u) bj.adjust_wager(+1);
                if (edge_l || edge_d) bj.adjust_wager(-1);
                if (edge_a) trigger_prompt_action(kActA);
            } else if (active == ActiveGame::Roulette) {
                if (edge_r) roulette.cursor = (roulette.cursor + 1) % 46;
                if (edge_l) roulette.cursor = (roulette.cursor + 45) % 46;
                if (edge_u || edge_e) roulette.cycle_denom(+1);
                if (edge_d || edge_q) roulette.cycle_denom(-1);
                if (kd(VK_RETURN) && !prev_a) trigger_prompt_action(kActA);
                if (kd(VK_SPACE) && !prev_a) trigger_prompt_action(kActY);
            } else if (active == ActiveGame::Slots) {
                if (edge_r || edge_u) slots.adjust_bet(+1);
                if (edge_l || edge_d) slots.adjust_bet(-1);
                if (edge_a) trigger_prompt_action(kActA);
            } else if (active == ActiveGame::Craps) {
                if (edge_r) craps.cursor = (craps.cursor + 1) % 7;
                if (edge_l) craps.cursor = (craps.cursor + 6) % 7;
                if (edge_u) craps.denom = std::clamp(craps.denom * 2, craps.min_bet, craps.max_bet);
                if (edge_d) craps.denom = std::clamp(craps.denom / 2, craps.min_bet, craps.max_bet);
                if (kd(VK_RETURN) && !prev_a) trigger_prompt_action(kActA);
                if (kd(VK_SPACE) && !prev_a) trigger_prompt_action(kActY);
            } else if (active == ActiveGame::Baccarat) {
                if (edge_u) baccarat.denom = std::clamp(baccarat.denom * 2, baccarat.min_bet, baccarat.max_bet);
                if (edge_d) baccarat.denom = std::clamp(baccarat.denom / 2, baccarat.min_bet, baccarat.max_bet);
                if (edge_a) trigger_prompt_action(kActA);
            } else if (active == ActiveGame::Pool) {
                if (pool.phase == 1 && pool.player_turn) {
                    float fine = kd(VK_SHIFT) ? 0.35f : 1.0f;
                    float turn = lx + (cur_r ? 1.0f : 0.0f) - (cur_l ? 1.0f : 0.0f);
                    pool.aim_angle += turn * 1.45f * fine * dt;
                    float pdel = -ly + (cur_u ? 1.0f : 0.0f) - (cur_d ? 1.0f : 0.0f);
                    if (std::fabs(pdel) > 0.05f) pool.power = std::clamp(pool.power + pdel * 0.65f * dt, 0.12f, 1.0f);
                }
                if (edge_a) trigger_prompt_action(kActA);
            }
        }

        prev_l = cur_l; prev_r = cur_r; prev_u = cur_u; prev_d = cur_d;
        prev_q = cur_q; prev_e = cur_e; prev_a = cur_a; prev_b = cur_b;

        // Step active simulation engine
        if (active == ActiveGame::Poker) {
            poker.tick(dt);
            if (!poker.out_events.empty()) {
                for (auto& e : poker.out_events) pending_npc_events.push_back(std::move(e));
                poker.out_events.clear();
            }
        } else if (active == ActiveGame::Blackjack) {
            bj.tick(dt);
        } else if (active == ActiveGame::Roulette) {
            roulette.tick(dt);
        } else if (active == ActiveGame::Slots) {
            slots.tick(dt);
            // Smooth physical 3D cylindrical reel drum rotation (8-symbol strip -> 45 deg/symbol)
            for (int i = 0; i < 3; ++i) {
                float target_a = (static_cast<float>(slots.reels[i]) / 8.0f) * 360.0f;
                if (slots.spinning && slots.spin_elapsed < slots.reel_stop_t[i]) {
                    slot_reel_ang[i] = std::fmod(slot_reel_ang[i] + dt * (720.0f + i * 90.0f), 360.0f);
                } else {
                    slot_reel_ang[i] = target_a;
                }
            }
        } else if (active == ActiveGame::Craps) {
            craps.tick(dt);
        } else if (active == ActiveGame::Baccarat) {
            baccarat.tick(dt);
        } else if (active == ActiveGame::Pool) {
            pool.tick(dt);
        }

        // Emit throttled 3D world-sync snapshot to Luau (`vicefix:casino_scene`)!
        bool continuous = (active == ActiveGame::Roulette && roulette.spinning) ||
                          (active == ActiveGame::Slots && slots.spinning) ||
                          (active == ActiveGame::Craps && craps.rolling) ||
                          (active == ActiveGame::Pool && (pool.phase == 1 || pool.phase == 2));
        uint64_t interval = continuous ? 33u : 110u;
        if (now - last_scene_emit_ms >= interval) {
            std::string js = build_scene_json();
            uint64_t sig = 14695981039346656037ULL;
            for (char ch : js) { sig ^= static_cast<uint8_t>(ch); sig *= 1099511628211ULL; }
            if (sig != last_scene_sig) {
                last_scene_sig = sig;
                last_scene_emit_ms = now;
                out_scene_json = std::move(js);
            }
        }
    }

    // Build compact JSON describing EVERY physical 3D card, chip stack, rotor, ball, reel, die & pool ball!
    std::string build_scene_json() const {
        std::ostringstream ss;
        ss << "{\"table_id\":\"" << jesc(active_table_id()) << "\",";
        if (active == ActiveGame::Poker) {
            ss << "\"game\":\"poker\",\"phase\":" << static_cast<int>(poker.phase)
               << ",\"pot\":" << poker.pot
               << ",\"dealer\":" << poker.dealer_idx
               << ",\"acting\":" << poker.acting_idx
               << ",\"peek\":" << (poker_peeking ? "true" : "false")
               << ",\"board\":[";
            for (size_t i = 0; i < poker.board.size(); ++i) {
                if (i) ss << ",";
                ss << "\"" << card_code(poker.board[i]) << "\"";
            }
            ss << "],\"seats\":[";
            bool show_all = (poker.phase == PokerPhase::Showdown || poker.phase == PokerPhase::HandEnd);
            for (size_t i = 0; i < poker.seats.size(); ++i) {
                if (i) ss << ",";
                const auto& st = poker.seats[i];
                bool face_up = (i == 0 && poker_peeking) || (show_all && !st.folded);
                ss << "{\"i\":" << i << ",\"stack\":" << st.stack << ",\"bet\":" << st.bet_round
                   << ",\"fold\":" << (st.folded ? "true" : "false")
                   << ",\"up\":" << (face_up ? "true" : "false")
                   << ",\"c0\":\"" << (face_up ? card_code(st.hole[0]) : "back")
                   << "\",\"c1\":\"" << (face_up ? card_code(st.hole[1]) : "back") << "\"}";
            }
            ss << "]}";
        } else if (active == ActiveGame::Blackjack) {
            ss << "\"game\":\"blackjack\",\"phase\":" << bj.phase
               << ",\"bet\":" << bj.current_wager
               << ",\"dealer\":[";
            for (size_t i = 0; i < bj.dealer.cards.size(); ++i) {
                if (i) ss << ",";
                bool hide = (i == 1 && bj.dealer_hole_hidden);
                ss << "\"" << (hide ? "back" : card_code(bj.dealer.cards[i])) << "\"";
            }
            ss << "],\"player\":[";
            if (!bj.player_hands.empty()) {
                const auto& h = bj.player_hands[0];
                for (size_t i = 0; i < h.cards.size(); ++i) {
                    if (i) ss << ",";
                    ss << "\"" << card_code(h.cards[i]) << "\"";
                }
            }
            ss << "]}";
        } else if (active == ActiveGame::Roulette) {
            char buf[256];
            std::snprintf(buf, sizeof(buf),
                "\"game\":\"roulette\",\"spin\":%s,\"wa\":%.3f,\"ba\":%.3f,\"br\":%.3f,\"num\":%d,\"bet\":%lld,\"cur\":%d}",
                roulette.spinning ? "true" : "false",
                roulette.wheel_angle, roulette.ball_angle, roulette.ball_radius,
                roulette.last_win_num, static_cast<long long>(roulette.total_bet()), roulette.cursor);
            ss << buf;
        } else if (active == ActiveGame::Slots) {
            char buf[256];
            std::snprintf(buf, sizeof(buf),
                "\"game\":\"slots\",\"spin\":%s,\"a0\":%.1f,\"a1\":%.1f,\"a2\":%.1f,\"win\":%lld}",
                slots.spinning ? "true" : "false",
                slot_reel_ang[0], slot_reel_ang[1], slot_reel_ang[2],
                static_cast<long long>(slots.last_win));
            ss << buf;
        } else if (active == ActiveGame::Craps) {
            char buf[256];
            std::snprintf(buf, sizeof(buf),
                "\"game\":\"craps\",\"roll\":%s,\"t\":%.3f,\"d1\":%d,\"d2\":%d,\"pt\":%d}",
                craps.rolling ? "true" : "false", craps.roll_t, craps.d1, craps.d2, craps.point);
            ss << buf;
        } else if (active == ActiveGame::Baccarat) {
            ss << "\"game\":\"baccarat\",\"deal\":" << (baccarat.dealing ? "true" : "false") << ",\"p\":[";
            for (size_t i = 0; i < baccarat.p_cards.size(); ++i) {
                if (i) ss << ",";
                ss << "\"" << card_code(baccarat.p_cards[i]) << "\"";
            }
            ss << "],\"b\":[";
            for (size_t i = 0; i < baccarat.b_cards.size(); ++i) {
                if (i) ss << ",";
                ss << "\"" << card_code(baccarat.b_cards[i]) << "\"";
            }
            ss << "]}";
        } else if (active == ActiveGame::Pool) {
            char hdr[160];
            std::snprintf(hdr, sizeof(hdr),
                "\"game\":\"pool\",\"phase\":%d,\"turn\":%s,\"ang\":%.4f,\"pwr\":%.3f,\"balls\":[",
                pool.phase, pool.player_turn ? "true" : "false", pool.aim_angle, pool.power);
            ss << hdr;
            for (int i = 0; i < 16; ++i) {
                if (i) ss << ",";
                char bb[64];
                std::snprintf(bb, sizeof(bb), "[%.3f,%.3f,%d]", pool.balls[i].x, pool.balls[i].y, pool.balls[i].pocketed ? 1 : 0);
                ss << bb;
            }
            ss << "]}";
        } else {
            ss << "\"game\":\"none\"}";
        }
        return ss.str();
    }

    std::string active_table_id() const {
        switch (active) {
            case ActiveGame::Poker:     return poker.table_id;
            case ActiveGame::Blackjack: return bj.table_id;
            case ActiveGame::Roulette:  return roulette.table_id;
            case ActiveGame::Slots:     return slots.table_id;
            case ActiveGame::Craps:     return craps.table_id;
            case ActiveGame::Baccarat:  return baccarat.table_id;
            case ActiveGame::Pool:      return pool.table_id;
            default: return "";
        }
    }

    // Whisper-clean RDR2-style bottom-left diegetic ticker ONLY (ZERO modal box! 98.5% open 3D screen!)
    void draw_whisper_hud(const vise_draw_api_v1* d) {
        if (!d || active == ActiveGame::None) return;

        std::string top_line, bot_line;
        if (active == ActiveGame::Poker) {
            int64_t my_stack = poker.seats.empty() ? 0 : poker.seats[0].stack;
            top_line = "POT " + PokerEngine::fmt_chips(poker.pot) + "   |   YOUR CHIPS " + PokerEngine::fmt_chips(my_stack);
            if (!poker.seats.empty() && poker.seats[0].hole[0].valid() && poker_peeking) {
                auto ev = poker.player_live_eval();
                bot_line = poker.seats[0].hole[0].short_label() + " " + poker.seats[0].hole[1].short_label() +
                           "  -  " + ev.label + "   |   " + poker.status_banner;
            } else {
                bot_line = poker.status_banner + "   |   [SHIFT / LB] Peek Cards";
            }
        } else if (active == ActiveGame::Blackjack) {
            top_line = "BLACKJACK   |   BET " + PokerEngine::fmt_chips(bj.current_wager) +
                       "   |   CHIPS " + PokerEngine::fmt_chips(bj.chips);
            if (bj.phase == 1 && !bj.player_hands.empty()) {
                bot_line = "Your Hand: " + std::to_string(bj.player_hands[0].value()) +
                           "   |   Dealer: " + (bj.dealer.cards.empty() ? "?" : bj.dealer.cards[0].short_label());
            } else {
                bot_line = bj.banner;
            }
        } else if (active == ActiveGame::Roulette) {
            top_line = std::string("ROULETTE   |   ") + roulette_slot_label(roulette.cursor) +
                       "   |   ON BOARD " + PokerEngine::fmt_chips(roulette.total_bet()) +
                       "   |   CHIPS " + PokerEngine::fmt_chips(roulette.chips);
            bot_line = roulette.banner;
        } else if (active == ActiveGame::Slots) {
            top_line = "VICE SUNSET 777   |   BET " + PokerEngine::fmt_chips(slots.bet) +
                       "   |   JACKPOT " + PokerEngine::fmt_chips(slots.jackpot_pool) +
                       "   |   CHIPS " + PokerEngine::fmt_chips(slots.chips);
            bot_line = slots.banner;
        } else if (active == ActiveGame::Craps) {
            top_line = std::string("CRAPS   |   ") + craps_slot_label(craps.cursor) +
                       (craps.point > 0 ? ("   |   POINT " + std::to_string(craps.point)) : "   |   COME-OUT") +
                       "   |   CHIPS " + PokerEngine::fmt_chips(craps.chips);
            bot_line = craps.banner;
        } else if (active == ActiveGame::Baccarat) {
            top_line = "PUNTO BANCO   |   STAKE " + PokerEngine::fmt_chips(baccarat.denom) +
                       "   |   CHIPS " + PokerEngine::fmt_chips(baccarat.chips);
            bot_line = baccarat.banner;
        } else if (active == ActiveGame::Pool) {
            std::string grp = (pool.player_group == 1) ? "SOLIDS (1-7)" : (pool.player_group == 2 ? "STRIPES (9-15)" : "OPEN TABLE");
            top_line = "8-BALL POOL (" + PokerEngine::fmt_chips(pool.wager) + ")   |   " + grp +
                       "   |   POWER " + std::to_string(static_cast<int>(std::round(pool.power * 100.0f))) + "%";
            bot_line = pool.banner;
        }

        float sh = std::max(480.0f, d->viewport_height);
        float s = sh / 1080.0f;
        float x0 = 42.0f * s;
        float h = 68.0f * s;
        float y0 = sh - h - 42.0f * s;

        bool has_px = (d->size >= offsetof(vise_draw_api_v1, measure_text_px) + sizeof(void*)) && d->draw_text_px;
        vise_str_view_t vt{top_line.data(), top_line.size()};
        vise_str_view_t vb{bot_line.data(), bot_line.size()};

        float w_top = 420.0f * s, w_bot = 420.0f * s, dummy = 0.0f;
        if (has_px && d->measure_text_px) {
            d->measure_text_px(d->ctx, vt, 18.0f * s, VISE_TEXT_WEIGHT_BOLD, &w_top, &dummy);
            d->measure_text_px(d->ctx, vb, 15.0f * s, VISE_TEXT_WEIGHT_REGULAR, &w_bot, &dummy);
        }
        float strip_w = std::clamp(std::max(w_top, w_bot) + 36.0f * s, 320.0f * s, d->viewport_width * 0.52f);

        if (d->draw_rect) {
            d->draw_rect(d->ctx, x0, y0, strip_w, h, 0.03f, 0.03f, 0.04f, 0.52f, 2.0f * s);
            d->draw_rect(d->ctx, x0, y0, 3.5f * s, h, 0.94f, 0.78f, 0.36f, 0.96f, 0.0f);
        }
        if (has_px) {
            d->draw_text_px(d->ctx, x0 + 16.0f * s + 1.0f, y0 + 11.0f * s + 1.0f, vt, 18.0f * s, VISE_TEXT_WEIGHT_BOLD, 0.0f, 0.0f, 0.0f, 0.72f, 0);
            d->draw_text_px(d->ctx, x0 + 16.0f * s,        y0 + 11.0f * s,        vt, 18.0f * s, VISE_TEXT_WEIGHT_BOLD, 0.96f, 0.82f, 0.40f, 1.0f, 0);
            d->draw_text_px(d->ctx, x0 + 16.0f * s + 1.0f, y0 + 38.0f * s + 1.0f, vb, 15.0f * s, VISE_TEXT_WEIGHT_REGULAR, 0.0f, 0.0f, 0.0f, 0.72f, 0);
            d->draw_text_px(d->ctx, x0 + 16.0f * s,        y0 + 38.0f * s,        vb, 15.0f * s, VISE_TEXT_WEIGHT_REGULAR, 0.96f, 0.95f, 0.92f, 0.96f, 0);
        } else if (d->draw_text) {
            d->draw_text(d->ctx, x0 + 16.0f * s, y0 + 11.0f * s, vt, 1.05f * s, 0.96f, 0.82f, 0.40f, 1.0f, 0);
            d->draw_text(d->ctx, x0 + 16.0f * s, y0 + 38.0f * s, vb, 0.92f * s, 0.96f, 0.95f, 0.92f, 0.96f, 0);
        }
    }
};

} // namespace vicefix_casino
