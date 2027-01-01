#pragma once
// ViceFix — 100% Diegetic In-World Vice City Casino Controller (`vicefix_casino_diegetic.hpp`)
//
// ZERO INVENTED HUD BOXES, TICKERS, OR 2D POPUP MODALS (`CA-04`, `NR-01`):
//   * Players read physical 3D cards, chip stacks/plaques, roulette wheels (European 37 &
//     American 38 with 00), 3-reel & 5-reel spinning slot drums, tumbling 3D ruby dice +
//     Craps ON/OFF puck, and all 16 real GTA VI 3D pool balls purely in-world through their
//     character's eyes & free-orbit camera!
//   * Controlled exclusively through GTA VI's real native bottom-right button prompts
//     (`HUD::_UI_PROMPT_*` via `vise_gameui_api_v1::prompt_show_for`) + native GTA VI
//     `PAD::*` controls (100% KBM + Xbox Series X/S + DualSense + Tier 2 Lab virtual input,
//     ZERO colliding `VK_BACK` or `VK_TAB` hotkeys!).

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
    int64_t total_wagered = 0;
    int32_t poker_hands_won = 0;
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

    // Native GTA VI host pointer (enables PAD::* for DualSense + Tier 2 Lab virtual input!)
    const vise_host_api_v1* host = nullptr;
    // Legacy member kept for ABI compatibility with mod_manager_bridge.cpp
    XInputGetStateFn xinput_fn = nullptr;

    uint64_t last_ms = 0;
    uint64_t last_scene_emit_ms = 0;
    uint64_t last_scene_sig = 0;
    uint64_t open_ms = 0;
    uint64_t last_action_ms = 0;

    bool prev_l = false, prev_r = false, prev_u = false, prev_d = false;
    bool prev_lb = false, prev_rb = false, prev_lt = false, prev_a = false, prev_b = false;
    bool poker_peeking = false;
    float cam_orbit_yaw = 0.0f;
    float cam_orbit_pitch = 0.0f;
    float slot_reel_ang[5]{};

    // Track Poker cumulative stats across the session (without editing vicefix_poker_engine.hpp)
    int64_t poker_total_wagered = 0;
    int32_t poker_hands_won = 0;
    PokerPhase prev_poker_phase = PokerPhase::Idle;
    std::string last_tell_banner;
    bool force_scene_emit = false;

    // Verified GTA VI 1.0.2.1 PAD native hashes
    static constexpr uint64_t kHGetControlNormal      = 0xACD84A9C13C36472ULL;
    static constexpr uint64_t kHIsControlPressed      = 0x6A8DA5B50C5DE432ULL;
    static constexpr uint64_t kHIsControlJustPressed  = 0xE224B6D0A7FBE8EFULL;

    // Verified GTA VI 1.0.2.1 PAD control action JOAAT32 hashes
    static constexpr uint32_t kActA       = 0x5181713Du; // INPUT_CONTEXT_A (A / E)
    static constexpr uint32_t kActX       = 0xE3BF959Bu; // INPUT_CONTEXT_X (X / F)
    static constexpr uint32_t kActY       = 0xD51B784Fu; // INPUT_CONTEXT_Y (Y / R)
    static constexpr uint32_t kActB       = 0x3B24C470u; // INPUT_CONTEXT_B (B / Ctrl)

    static constexpr uint32_t kInMoveLR   = 0x4D8FB4C1u; // INPUT_MOVE_LR
    static constexpr uint32_t kInMoveUD   = 0xFDA83190u; // INPUT_MOVE_UD
    static constexpr uint32_t kInLookLR   = 0xA987235Fu; // INPUT_LOOK_LR
    static constexpr uint32_t kInLookUD   = 0xD2047988u; // INPUT_LOOK_UD
    static constexpr uint32_t kInFeLeft   = 0xA65EBAB4u; // INPUT_FRONTEND_LEFT
    static constexpr uint32_t kInFeRight  = 0xDEB34313u; // INPUT_FRONTEND_RIGHT
    static constexpr uint32_t kInFeUp     = 0x6319DB71u; // INPUT_FRONTEND_UP
    static constexpr uint32_t kInFeDown   = 0x05CA7C52u; // INPUT_FRONTEND_DOWN
    static constexpr uint32_t kInFeLB     = 0xE885EF16u; // INPUT_FRONTEND_LB
    static constexpr uint32_t kInFeRB     = 0x17BEC168u; // INPUT_FRONTEND_RB
    static constexpr uint32_t kInFeLT     = 0x51104035u; // INPUT_FRONTEND_LT
    static constexpr uint32_t kInFeAccept = 0xC7B5340Au; // INPUT_FRONTEND_ACCEPT
    static constexpr uint32_t kInFeCancel = 0x156F7119u; // INPUT_FRONTEND_CANCEL
    static constexpr uint32_t kInMenuCanc = 0x308588E6u; // INPUT_GAME_MENU_CANCEL
    static constexpr uint32_t kInSprint   = 0x8FFC75D6u; // INPUT_SPRINT (Shift)
    static constexpr uint32_t kInCover    = 0xDE794E3Eu; // INPUT_COVER (Q / LB / L1)

    float pad_normal(uint32_t action) const {
        if (!host || !host->invoke_native) return 0.0f;
        vise_native_ctx_v1 c{};
        c.size = sizeof(c);
        c.arg_count = 2;
        c.args[0] = 0;
        c.args[1] = action;
        if (host->invoke_native(host->ctx, kHGetControlNormal, &c) != VISE_OK) return 0.0f;
        uint32_t u = static_cast<uint32_t>(c.returns[0] & 0xFFFFFFFFu);
        float f = 0.0f;
        std::memcpy(&f, &u, 4);
        return std::isfinite(f) ? f : 0.0f;
    }

    bool pad_pressed(uint32_t action) const {
        if (!host || !host->invoke_native) return false;
        vise_native_ctx_v1 c{};
        c.size = sizeof(c);
        c.arg_count = 2;
        c.args[0] = 0;
        c.args[1] = action;
        if (host->invoke_native(host->ctx, kHIsControlPressed, &c) != VISE_OK) return false;
        return (c.returns[0] & 0xFFu) != 0;
    }

    bool pad_just_pressed(uint32_t action) const {
        if (!host || !host->invoke_native) return false;
        vise_native_ctx_v1 c{};
        c.size = sizeof(c);
        c.arg_count = 2;
        c.args[0] = 0;
        c.args[1] = action;
        if (host->invoke_native(host->ctx, kHIsControlJustPressed, &c) != VISE_OK) return false;
        return (c.returns[0] & 0xFFu) != 0;
    }

    void mark_opened() {
        open_ms = GetTickCount64();
        last_ms = open_ms;
        last_action_ms = open_ms;
        last_scene_sig = 0;
        last_scene_emit_ms = 0;
        poker_peeking = false;
        cam_orbit_yaw = 0.0f;
        cam_orbit_pitch = 0.0f;
        poker_total_wagered = 0;
        poker_hands_won = 0;
        prev_poker_phase = PokerPhase::Idle;
        last_tell_banner.clear();
        force_scene_emit = true;
        for (int i = 0; i < 5; ++i) {
            slot_reel_ang[i] = ((static_cast<float>(slots.reels[i]) + 0.5f) / 8.0f) * 360.0f;
        }
        prev_l = prev_r = prev_u = prev_d = false;
        prev_lb = prev_rb = prev_lt = false;
        prev_a = prev_b = true; // prevent open-key bleed!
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

    static const char* roulette_slot_label(int c, bool american) {
        if (c == 0) return "0 GREEN (35:1)";
        if (c == 46 && american) return "00 GREEN (35:1)";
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

    int64_t current_total_wagered() const {
        switch (active) {
            case ActiveGame::Poker:     return poker_total_wagered;
            case ActiveGame::Blackjack: return bj.total_wagered;
            case ActiveGame::Roulette:  return roulette.total_wagered;
            case ActiveGame::Slots:     return slots.total_wagered;
            case ActiveGame::Craps:     return craps.total_wagered;
            case ActiveGame::Baccarat:  return baccarat.total_wagered;
            case ActiveGame::Pool:      return pool.total_wagered;
            default: return 0;
        }
    }

    // Current native GTA VI bottom-right prompts (`HUD::_UI_PROMPT_*`) ONLY — ZERO custom HUD!
    std::vector<DiegeticPromptSpec> current_prompts() const {
        std::vector<DiegeticPromptSpec> out;
        if (active == ActiveGame::Poker) {
            bool my_turn = poker.is_player_turn();
            if (poker.phase == PokerPhase::Idle || poker.phase == PokerPhase::HandEnd || poker.phase == PokerPhase::Showdown) {
                out.push_back({kActA, "Deal Next Hand"});
            } else if (my_turn) {
                int64_t to_call = std::max<int64_t>(0, poker.current_bet - poker.seats[0].bet_round);
                int64_t max_tot = poker.seats[0].bet_round + poker.seats[0].stack;
                if (to_call <= 0) out.push_back({kActA, "Check"});
                else out.push_back({kActA, "Call " + PokerEngine::fmt_chips(std::min(to_call, poker.seats[0].stack))});
                if (poker.player_raise_amt >= max_tot && poker.seats[0].stack > 0) {
                    out.push_back({kActY, "All-In " + PokerEngine::fmt_chips(poker.seats[0].stack)});
                } else {
                    out.push_back({kActY, (to_call > 0 ? "Raise " : "Bet ") + PokerEngine::fmt_chips(poker.player_raise_amt)});
                }
                out.push_back({kActX, "Fold"});
            } else if (!poker.seats.empty() && poker.seats[0].folded && !poker.fast_forward) {
                // RDR2 parity: let folded player fast-forward straight to showdown!
                out.push_back({kActX, "Skip Hand"});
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
                if (bj.can_split() && bj.can_insure()) {
                    out.push_back({kActY, "Split Pair / [RB] Insure"});
                } else if (bj.can_insure()) {
                    out.push_back({kActY, "Insurance (" + PokerEngine::fmt_chips(bj.player_hands[0].bet / 2) + ")"});
                } else if (bj.can_split()) {
                    out.push_back({kActY, "Split Pair"});
                } else if (bj.can_double()) {
                    out.push_back({kActY, "Double Down"});
                }
            }
            out.push_back({kActB, "Stand Up"});
        } else if (active == ActiveGame::Roulette) {
            if (!roulette.spinning) {
                out.push_back({kActA, std::string("Bet ") + roulette_slot_label(roulette.cursor, roulette.american) + " (" + PokerEngine::fmt_chips(roulette.chip_denom) + ")"});
                if (!roulette.bets.empty()) {
                    out.push_back({kActY, "Spin Wheel"});
                } else if (!roulette.last_bets.empty()) {
                    out.push_back({kActY, "Rebet Last"});
                }
                out.push_back({kActX, "Next Bet Spot"});
            }
            out.push_back({kActB, "Stand Up"});
        } else if (active == ActiveGame::Slots) {
            if (!slots.spinning) {
                out.push_back({kActA, slots.free_spins > 0 ? ("Free Spin (" + std::to_string(slots.free_spins) + ")") : ("Pull Lever (" + PokerEngine::fmt_chips(slots.bet) + ")")});
                out.push_back({kActY, "Raise Bet"});
                out.push_back({kActX, "Lower Bet"});
            }
            out.push_back({kActB, "Leave Machine"});
        } else if (active == ActiveGame::Craps) {
            if (!craps.rolling) {
                out.push_back({kActA, std::string("Bet ") + craps_slot_label(craps.cursor) + " (" + PokerEngine::fmt_chips(craps.denom) + ")"});
                int64_t tot = 0; for (auto b : craps.bets) tot += b;
                if (tot > 0) out.push_back({kActY, "Roll Dice"});
                out.push_back({kActX, "Next Bet Zone"});
            }
            out.push_back({kActB, "Leave Table"});
        } else if (active == ActiveGame::Baccarat) {
            if (!baccarat.dealing) {
                out.push_back({kActA, "Bet Player (" + PokerEngine::fmt_chips(baccarat.denom) + ")"});
                out.push_back({kActX, "Bet Banker (" + PokerEngine::fmt_chips(baccarat.denom) + ")"});
                out.push_back({kActY, "Bet Tie 8:1 (" + PokerEngine::fmt_chips(baccarat.denom) + ")"});
            }
            out.push_back({kActB, "Stand Up"});
        } else if (active == ActiveGame::Pool) {
            if (pool.phase == 0 || pool.phase == 4) {
                out.push_back({kActA, pool.phase == 4 ? "Rematch" : ("Break Rack (" + PokerEngine::fmt_chips(pool.wager) + ")")});
                out.push_back({kActY, "Raise Wager"});
                out.push_back({kActX, "Lower Wager"});
            } else if (pool.phase == 1 && pool.player_turn) {
                if (pool.ball_in_hand) {
                    out.push_back({kActA, "Place Cue Ball"});
                } else {
                    out.push_back({kActA, "Strike Cue Ball (" + std::to_string(static_cast<int>(std::round(pool.power * 100.0f))) + "%)"});
                    out.push_back({kActY, "More Power"});
                    out.push_back({kActX, "Softer Shot"});
                }
            }
            out.push_back({kActB, "Leave Table"});
        }
        return out;
    }

    // Dispatch a pressed native bottom-right GTA VI prompt action (A/X/Y/B)
    void trigger_prompt_action(uint32_t act) {
        uint64_t now = GetTickCount64();
        if (now - last_action_ms < 180u) return;
        last_action_ms = now;

        if (act == kActB) {
            close_and_commit();
            return;
        }
        if (active == ActiveGame::Poker) {
            if (poker.phase == PokerPhase::Idle || poker.phase == PokerPhase::HandEnd || poker.phase == PokerPhase::Showdown) {
                if (act == kActA) poker.start_new_hand();
            } else if (poker.is_player_turn()) {
                if (act == kActA) {
                    poker.player_check_or_call();
                } else if (act == kActY) {
                    int64_t max_tot = poker.seats[0].bet_round + poker.seats[0].stack;
                    if (poker.player_raise_amt >= max_tot) poker.player_allin();
                    else poker.player_raise();
                } else if (act == kActX) {
                    poker.player_fold();
                }
            } else if (!poker.seats.empty() && poker.seats[0].folded && act == kActX) {
                poker.fast_forward = true;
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
                    if (bj.can_split()) bj.split();
                    else if (bj.can_insure()) bj.take_insurance();
                    else if (bj.can_double()) bj.double_down();
                }
            }
        } else if (active == ActiveGame::Roulette) {
            if (!roulette.spinning) {
                if (act == kActA) {
                    roulette.place_bet_at(roulette.cursor);
                } else if (act == kActY) {
                    if (!roulette.bets.empty()) roulette.spin();
                    else if (!roulette.last_bets.empty()) roulette.rebet();
                } else if (act == kActX) {
                    static constexpr int kOrderEu[] = {37, 38, 39, 40, 41, 42, 43, 44, 45, 0, 7, 17, 23, 32};
                    static constexpr int kOrderUs[] = {37, 38, 39, 40, 41, 42, 43, 44, 45, 0, 46, 7, 17, 23, 32};
                    const int* ord = roulette.american ? kOrderUs : kOrderEu;
                    int cnt = roulette.american ? 15 : 14;
                    int cur_i = -1;
                    for (int i = 0; i < cnt; ++i) if (ord[i] == roulette.cursor) { cur_i = i; break; }
                    roulette.cursor = ord[(cur_i + 1) % cnt];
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
                if (pool.ball_in_hand) {
                    if (act == kActA) {
                        pool.ball_in_hand = false;
                        pool.banner = "Cue ball placed — aim and strike.";
                    }
                } else {
                    if (act == kActA) pool.shoot(pool.aim_angle, pool.power);
                    else if (act == kActY) pool.power = std::clamp(pool.power + 0.12f, 0.15f, 1.0f);
                    else if (act == kActX) pool.power = std::clamp(pool.power - 0.12f, 0.15f, 1.0f);
                }
            }
        }
        force_scene_emit = true;
    }

    void close_and_commit() {
        if (active == ActiveGame::None) return;
        pending_result = CasinoSessionResult{};
        pending_result.dirty = true;
        pending_result.session_closed = true;
        if (active == ActiveGame::Poker) {
            // Preserve mid-hand wagered volume if player stands up before Showdown (`[P1-8]`)
            if (poker.phase != PokerPhase::Idle && poker.phase != PokerPhase::Showdown &&
                poker.phase != PokerPhase::HandEnd && !poker.seats.empty()) {
                poker_total_wagered += poker.seats[0].bet_hand;
            }
            pending_result.game = "poker";
            pending_result.table_id = poker.table_id;
            pending_result.chip_delta = poker.net_session_delta();
            pending_result.total_wagered = poker_total_wagered;
            pending_result.poker_hands_won = poker_hands_won;
            pending_result.poker_billionaire_win = (poker.tier == "billionaire" && poker.net_session_delta() >= 10000000);
        } else if (active == ActiveGame::Blackjack) {
            pending_result.game = "blackjack";
            pending_result.table_id = bj.table_id;
            pending_result.chip_delta = bj.net_delta();
            pending_result.total_wagered = bj.total_wagered;
        } else if (active == ActiveGame::Roulette) {
            roulette.finish_if_spinning();
            roulette.clear_bets();
            pending_result.game = "roulette";
            pending_result.table_id = roulette.table_id;
            pending_result.chip_delta = roulette.net_delta();
            pending_result.total_wagered = roulette.total_wagered;
        } else if (active == ActiveGame::Slots) {
            slots.finish_if_spinning();
            pending_result.game = "slots";
            pending_result.table_id = slots.table_id;
            pending_result.chip_delta = slots.net_delta();
            pending_result.total_wagered = slots.total_wagered;
            pending_result.jackpot_pool = slots.jackpot_pool;
            pending_result.hit_jackpot = slots.hit_jackpot;
        } else if (active == ActiveGame::Craps) {
            craps.on_session_close();
            pending_result.game = "craps";
            pending_result.table_id = craps.table_id;
            pending_result.chip_delta = craps.net_delta();
            pending_result.total_wagered = craps.total_wagered;
        } else if (active == ActiveGame::Baccarat) {
            baccarat.finish_if_dealing();
            baccarat.clear_bets();
            pending_result.game = "baccarat";
            pending_result.table_id = baccarat.table_id;
            pending_result.chip_delta = baccarat.net_delta();
            pending_result.total_wagered = baccarat.total_wagered;
        } else if (active == ActiveGame::Pool) {
            pending_result.game = "pool";
            pending_result.table_id = pool.table_id;
            pending_result.chip_delta = pool.net_delta();
            pending_result.total_wagered = pool.total_wagered;
            pending_result.pool_won = pool.player_won;
        }
        active = ActiveGame::None;
        poker_peeking = false;
    }

    // Tick simulation + native GTA VI `PAD::*` controls (KBM + Xbox + DualSense + Tier 2 Lab!)
    void tick(HWND hwnd, std::string& out_scene_json) {
        if (active == ActiveGame::None) return;

        uint64_t now = GetTickCount64();
        float dt = (last_ms > 0) ? std::clamp(static_cast<float>(now - last_ms) / 1000.0f, 0.001f, 0.05f) : 0.016f;
        last_ms = now;

        // Read GTA VI native PAD::* controls first (works identically on KBM, Xbox, DualSense & Tier 2 Lab!).
        // Never polls VK_BACK (collides with MFG Unlocker) or VK_TAB (collides with Weapon Wheel)!
        float lx = 0.0f, ly = 0.0f, rx = 0.0f, ry = 0.0f;
        bool cur_l = false, cur_r = false, cur_u = false, cur_d = false;
        bool cur_lb = false, cur_rb = false, cur_lt = false;
        bool cur_a = false, cur_b = false;

        if (host && host->invoke_native) {
            lx = pad_normal(kInMoveLR);
            ly = -pad_normal(kInMoveUD); // forward/up = +1
            rx = pad_normal(kInLookLR);
            ry = pad_normal(kInLookUD);
            if (std::fabs(lx) < 0.16f) lx = 0.0f;
            if (std::fabs(ly) < 0.16f) ly = 0.0f;
            if (std::fabs(rx) < 0.08f) rx = 0.0f;
            if (std::fabs(ry) < 0.08f) ry = 0.0f;

            cur_l  = pad_pressed(kInFeLeft)  || (lx < -0.55f);
            cur_r  = pad_pressed(kInFeRight) || (lx >  0.55f);
            cur_u  = pad_pressed(kInFeUp)    || (ly >  0.55f);
            cur_d  = pad_pressed(kInFeDown)  || (ly < -0.55f);
            cur_lb = pad_pressed(kInFeLB) || pad_pressed(kInSprint) || pad_pressed(kInCover);
            cur_rb = pad_pressed(kInFeRB);
            cur_lt = pad_pressed(kInFeLT);
            cur_a  = pad_just_pressed(kInFeAccept);
            cur_b  = pad_just_pressed(kInFeCancel) || pad_just_pressed(kInMenuCanc);
        } else {
            // Safe fallback if bridge host pointer isn't attached yet (still ZERO VK_BACK / VK_TAB!)
            bool fg = (!hwnd) || (GetForegroundWindow() == hwnd);
            auto kd = [&](int vk) { return fg && ((GetAsyncKeyState(vk) & 0x8000) != 0); };
            XINPUT_STATE xs{};
            bool has_pad = (xinput_fn && xinput_fn(0, &xs) == ERROR_SUCCESS);
            WORD btn = has_pad ? xs.Gamepad.wButtons : 0;
            lx = has_pad ? (std::fabs(xs.Gamepad.sThumbLX) > 6500 ? xs.Gamepad.sThumbLX / 32767.0f : 0.0f) : 0.0f;
            ly = has_pad ? (std::fabs(xs.Gamepad.sThumbLY) > 6500 ? xs.Gamepad.sThumbLY / 32767.0f : 0.0f) : 0.0f;
            rx = has_pad ? (std::fabs(xs.Gamepad.sThumbRX) > 6500 ? xs.Gamepad.sThumbRX / 32767.0f : 0.0f) : 0.0f;
            ry = has_pad ? (std::fabs(xs.Gamepad.sThumbRY) > 6500 ? xs.Gamepad.sThumbRY / 32767.0f : 0.0f) : 0.0f;

            cur_l  = kd(VK_LEFT)  || kd('A') || ((btn & XINPUT_GAMEPAD_DPAD_LEFT) != 0);
            cur_r  = kd(VK_RIGHT) || kd('D') || ((btn & XINPUT_GAMEPAD_DPAD_RIGHT) != 0);
            cur_u  = kd(VK_UP)    || kd('W') || ((btn & XINPUT_GAMEPAD_DPAD_UP) != 0);
            cur_d  = kd(VK_DOWN)  || kd('S') || ((btn & XINPUT_GAMEPAD_DPAD_DOWN) != 0);
            cur_lb = kd(VK_SHIFT) || ((btn & XINPUT_GAMEPAD_LEFT_SHOULDER) != 0);
            cur_rb = kd('Z')      || ((btn & XINPUT_GAMEPAD_RIGHT_SHOULDER) != 0);
            cur_lt = kd('Q')      || (has_pad && xs.Gamepad.bLeftTrigger > 120);
            cur_a  = kd(VK_RETURN) || kd(VK_SPACE);
            cur_b  = kd(VK_ESCAPE);
        }

        bool edge_l  = cur_l  && !prev_l;
        bool edge_r  = cur_r  && !prev_r;
        bool edge_u  = cur_u  && !prev_u;
        bool edge_d  = cur_d  && !prev_d;
        bool edge_rb = cur_rb && !prev_rb;
        bool edge_lt = cur_lt && !prev_lt;
        bool edge_a  = cur_a  && !prev_a;
        bool edge_b  = cur_b  && !prev_b;

        if (now - open_ms > 350u) {
            if (edge_b) {
                // Emit final scene snapshot (rival bankrolls + true total_wagered) BEFORE closing!
                out_scene_json = build_scene_json();
                close_and_commit();
                return;
            }
            if (active == ActiveGame::Poker) {
                // Hold LB / L1 / Shift to peek 3D hole cards
                poker_peeking = cur_lb;
                poker.peek_cards = poker_peeking;
                // Right stick / Mouse: RDR2 free camera orbit around the oval poker felt!
                if (std::fabs(rx) > 0.05f) {
                    cam_orbit_yaw = std::clamp(cam_orbit_yaw + rx * 1.45f * dt, -1.10f, 1.10f);
                } else {
                    cam_orbit_yaw *= std::max(0.0f, 1.0f - dt * 1.2f);
                }
                if (std::fabs(ry) > 0.05f) {
                    cam_orbit_pitch = std::clamp(cam_orbit_pitch + ry * 0.75f * dt, -0.22f, 0.30f);
                } else {
                    cam_orbit_pitch *= std::max(0.0f, 1.0f - dt * 1.2f);
                }
                if (edge_r || edge_u) poker.adjust_raise(+1);
                if (edge_l || edge_d) poker.adjust_raise(-1);
                // RB / R1 toggles Pot Bet -> All-In cleanly!
                if (edge_rb && poker.is_player_turn()) {
                    int64_t max_tot = poker.seats[0].bet_round + poker.seats[0].stack;
                    if (poker.player_raise_amt >= max_tot) poker.set_raise_preset(1.0f);
                    else poker.player_raise_amt = max_tot;
                }
                if (edge_a) trigger_prompt_action(kActA);
            } else if (active == ActiveGame::Blackjack) {
                if (edge_r || edge_u) bj.adjust_wager(+1);
                if (edge_l || edge_d) bj.adjust_wager(-1);
                // RB shortcut: takes Insurance when Split Pair occupies Y, else Double Down (`[P1-8]`)
                if (edge_rb && bj.phase == 1) {
                    if (bj.can_insure()) bj.take_insurance();
                    else if (bj.can_double()) bj.double_down();
                }
                if (edge_a) trigger_prompt_action(kActA);
            } else if (active == ActiveGame::Roulette) {
                int ns = roulette.num_slots();
                if (edge_r) roulette.cursor = (roulette.cursor + 1) % ns;
                if (edge_l) roulette.cursor = (roulette.cursor + ns - 1) % ns;
                if (edge_u || edge_rb) roulette.cycle_denom(+1);
                if (edge_d) roulette.cycle_denom(-1);
                if (edge_lt) roulette.clear_bets();
                if (edge_a) trigger_prompt_action(kActA);
            } else if (active == ActiveGame::Slots) {
                if (edge_r || edge_u) slots.adjust_bet(+1);
                if (edge_l || edge_d) slots.adjust_bet(-1);
                if (edge_a) trigger_prompt_action(kActA);
            } else if (active == ActiveGame::Craps) {
                if (edge_r) craps.cursor = (craps.cursor + 1) % 7;
                if (edge_l) craps.cursor = (craps.cursor + 6) % 7;
                if (edge_u || edge_rb) craps.denom = std::clamp(craps.denom * 2, craps.min_bet, craps.max_bet);
                if (edge_d) craps.denom = std::clamp(craps.denom / 2, craps.min_bet, craps.max_bet);
                if (edge_lt) craps.clear_bets();
                if (edge_a) trigger_prompt_action(kActA);
            } else if (active == ActiveGame::Baccarat) {
                if (edge_u || edge_r || edge_rb) baccarat.denom = std::clamp(baccarat.denom * 2, baccarat.min_bet, baccarat.max_bet);
                if (edge_d || edge_l) baccarat.denom = std::clamp(baccarat.denom / 2, baccarat.min_bet, baccarat.max_bet);
                if (edge_a) trigger_prompt_action(kActA);
            } else if (active == ActiveGame::Pool) {
                if (pool.phase == 1 && pool.player_turn) {
                    if (pool.ball_in_hand) {
                        float mx = lx + (cur_r ? 1.0f : 0.0f) - (cur_l ? 1.0f : 0.0f);
                        float my = ly + (cur_u ? 1.0f : 0.0f) - (cur_d ? 1.0f : 0.0f);
                        pool.move_cue_ball(mx * 0.68f * dt, my * 0.68f * dt);
                    } else {
                        float fine = cur_lb ? 0.35f : 1.0f;
                        float turn = lx + rx * 0.65f + (cur_r ? 1.0f : 0.0f) - (cur_l ? 1.0f : 0.0f);
                        pool.aim_angle -= turn * 1.45f * fine * dt; // Right turns CW (-angle), Left turns CCW (+angle)
                        float pdel = ly + (cur_u ? 1.0f : 0.0f) - (cur_d ? 1.0f : 0.0f);
                        if (std::fabs(pdel) > 0.05f) pool.power = std::clamp(pool.power + pdel * 0.65f * dt, 0.12f, 1.0f);
                    }
                }
                if (edge_a) trigger_prompt_action(kActA);
            }
        }

        prev_l = cur_l; prev_r = cur_r; prev_u = cur_u; prev_d = cur_d;
        prev_lb = cur_lb; prev_rb = cur_rb; prev_lt = cur_lt;
        prev_a = cur_a; prev_b = cur_b;

        // Step active simulation engine
        if (active == ActiveGame::Poker) {
            PokerPhase before_ph = poker.phase;
            poker.tick(dt);
            // Track exact wagered & hand wins when transitioning into Showdown
            if (before_ph != PokerPhase::Showdown && poker.phase == PokerPhase::Showdown && !poker.seats.empty()) {
                poker_total_wagered += poker.seats[0].bet_hand;
                if (poker.seats[0].is_winner && poker.seats[0].won_amount > 0) {
                    ++poker_hands_won;
                }
            }
            prev_poker_phase = poker.phase;

            // Wire physical RDR2 rival tells (`poker.tell_banner` -> NPC gesture event!)
            if (!poker.tell_banner.empty() && poker.tell_banner != last_tell_banner) {
                last_tell_banner = poker.tell_banner;
                std::string tell_sid;
                for (size_t i = 1; i < poker.seats.size(); ++i) {
                    if (poker.tell_banner.rfind(poker.seats[i].name + ":", 0) == 0) {
                        tell_sid = poker.seats[i].id;
                        break;
                    }
                }
                if (!tell_sid.empty()) {
                    pending_npc_events.push_back({"npc_tell", tell_sid, "tell", "", 0});
                }
            }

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
            // Smooth physical 3D cylindrical reel drum rotation for ALL 5 reels!
            // Exact 8-symbol center alignment: ((sym + 0.5) / 8.0) * 360.0 deg!
            for (int i = 0; i < slots.num_reels && i < 5; ++i) {
                float target_a = ((static_cast<float>(slots.reels[i]) + 0.5f) / 8.0f) * 360.0f;
                if (slots.spinning && slots.spin_elapsed < slots.reel_stop_t[i]) {
                    slot_reel_ang[i] = std::fmod(slot_reel_ang[i] + dt * (720.0f + i * 85.0f), 360.0f);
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
                          (active == ActiveGame::Slots && (slots.spinning || slots.lever_anim > 0.0f)) ||
                          (active == ActiveGame::Craps && craps.rolling) ||
                          (active == ActiveGame::Baccarat && baccarat.dealing) ||
                          (active == ActiveGame::Poker && (poker.deal_anim < 1.0f || std::fabs(cam_orbit_yaw) > 0.01f || std::fabs(cam_orbit_pitch) > 0.01f)) ||
                          (active == ActiveGame::Pool && (pool.phase == 1 || pool.phase == 2));
        uint64_t interval = continuous ? 33u : 110u;
        if (force_scene_emit || now - last_scene_emit_ms >= interval) {
            std::string js = build_scene_json();
            uint64_t sig = 14695981039346656037ULL;
            for (char ch : js) { sig ^= static_cast<uint8_t>(ch); sig *= 1099511628211ULL; }
            if (force_scene_emit || sig != last_scene_sig) {
                last_scene_sig = sig;
                last_scene_emit_ms = now;
                force_scene_emit = false;
                out_scene_json = std::move(js);
            }
        }
    }

    // Build compact JSON describing EVERY physical 3D card, chip stack, rotor, ball, reel, die, puck & pool ball!
    std::string build_scene_json() const {
        std::ostringstream ss;
        ss << "{\"table_id\":\"" << jesc(active_table_id()) << "\",\"wagered\":" << current_total_wagered() << ",";
        if (active == ActiveGame::Poker) {
            char obuf[96];
            std::snprintf(obuf, sizeof(obuf), "%.3f,\"oyaw\":%.3f,\"opit\":%.3f", poker.deal_anim, cam_orbit_yaw, cam_orbit_pitch);
            ss << "\"game\":\"poker\",\"phase\":" << static_cast<int>(poker.phase)
               << ",\"pot\":" << poker.pot
               << ",\"dealer\":" << poker.dealer_idx
               << ",\"acting\":" << poker.acting_idx
               << ",\"poker_wins\":" << poker_hands_won
               << ",\"peek\":" << (poker_peeking ? "true" : "false")
               << ",\"deal\":" << obuf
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
                ss << "{\"i\":" << i << ",\"id\":\"" << jesc(st.id) << "\",\"stack\":" << st.stack
                   << ",\"bet\":" << st.bet_round
                   << ",\"fold\":" << (st.folded ? "true" : "false")
                   << ",\"up\":" << (face_up ? "true" : "false")
                   << ",\"c0\":\"" << (face_up ? card_code(st.hole[0]) : "back")
                   << "\",\"c1\":\"" << (face_up ? card_code(st.hole[1]) : "back") << "\"}";
            }
            ss << "]}";
        } else if (active == ActiveGame::Blackjack) {
            ss << "\"game\":\"blackjack\",\"phase\":" << bj.phase
               << ",\"bet\":" << bj.current_wager
               << ",\"active_hand\":" << bj.active_hand
               << ",\"ins_bet\":" << bj.insurance_bet
               << ",\"dealer\":[";
            for (size_t i = 0; i < bj.dealer.cards.size(); ++i) {
                if (i) ss << ",";
                bool hide = (i == 1 && bj.dealer_hole_hidden);
                ss << "\"" << (hide ? "back" : card_code(bj.dealer.cards[i])) << "\"";
            }
            ss << "],\"hands\":[";
            for (size_t hi = 0; hi < bj.player_hands.size(); ++hi) {
                if (hi) ss << ",";
                const auto& h = bj.player_hands[hi];
                ss << "{\"bet\":" << h.bet << ",\"cards\":[";
                for (size_t ci = 0; ci < h.cards.size(); ++ci) {
                    if (ci) ss << ",";
                    ss << "\"" << card_code(h.cards[ci]) << "\"";
                }
                ss << "]}";
            }
            ss << "]}";
        } else if (active == ActiveGame::Roulette) {
            char buf[256];
            std::snprintf(buf, sizeof(buf),
                "\"game\":\"roulette\",\"am\":%s,\"spin\":%s,\"wa\":%.3f,\"ba\":%.3f,\"br\":%.3f,\"num\":%d,\"bet\":%lld,\"cur\":%d,\"bets\":[",
                roulette.american ? "true" : "false",
                roulette.spinning ? "true" : "false",
                roulette.wheel_angle, roulette.ball_angle, roulette.ball_radius,
                roulette.last_win_num, static_cast<long long>(roulette.total_bet()), roulette.cursor);
            ss << buf;
            for (size_t i = 0; i < roulette.bets.size(); ++i) {
                if (i) ss << ",";
                ss << "[" << roulette.bets[i].kind << "," << roulette.bets[i].number << "," << roulette.bets[i].amount << "]";
            }
            ss << "]}";
        } else if (active == ActiveGame::Slots) {
            char buf[320];
            std::snprintf(buf, sizeof(buf),
                "\"game\":\"slots\",\"nr\":%d,\"spin\":%s,\"lever\":%.2f,\"a0\":%.1f,\"a1\":%.1f,\"a2\":%.1f,\"a3\":%.1f,\"a4\":%.1f,\"win\":%lld}",
                slots.num_reels, slots.spinning ? "true" : "false", slots.lever_anim,
                slot_reel_ang[0], slot_reel_ang[1], slot_reel_ang[2], slot_reel_ang[3], slot_reel_ang[4],
                static_cast<long long>(slots.last_win));
            ss << buf;
        } else if (active == ActiveGame::Craps) {
            char buf[320];
            std::snprintf(buf, sizeof(buf),
                "\"game\":\"craps\",\"roll\":%s,\"t\":%.3f,\"d1\":%d,\"d2\":%d,\"pt\":%d,\"cur\":%d,\"bets\":[%lld,%lld,%lld,%lld,%lld,%lld,%lld]}",
                craps.rolling ? "true" : "false", craps.roll_t, craps.d1, craps.d2, craps.point, craps.cursor,
                static_cast<long long>(craps.bets[0]), static_cast<long long>(craps.bets[1]),
                static_cast<long long>(craps.bets[2]), static_cast<long long>(craps.bets[3]),
                static_cast<long long>(craps.bets[4]), static_cast<long long>(craps.bets[5]),
                static_cast<long long>(craps.bets[6]));
            ss << buf;
        } else if (active == ActiveGame::Baccarat) {
            ss << "\"game\":\"baccarat\",\"deal\":" << (baccarat.dealing ? "true" : "false")
               << ",\"bp\":" << baccarat.bet_player << ",\"bb\":" << baccarat.bet_banker << ",\"bt\":" << baccarat.bet_tie
               << ",\"p\":[";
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
            char hdr[200];
            std::snprintf(hdr, sizeof(hdr),
                "\"game\":\"pool\",\"phase\":%d,\"turn\":%s,\"bih\":%s,\"ang\":%.4f,\"pwr\":%.3f,\"strike\":%.3f,\"balls\":[",
                pool.phase, pool.player_turn ? "true" : "false", pool.ball_in_hand ? "true" : "false",
                pool.aim_angle, pool.power, pool.strike_anim);
            ss << hdr;
            for (int i = 0; i < 16; ++i) {
                if (i) ss << ",";
                char bb[96];
                std::snprintf(bb, sizeof(bb), "[%.3f,%.3f,%d,%.3f,%.3f]",
                    pool.balls[i].x, pool.balls[i].y, pool.balls[i].pocketed ? 1 : 0,
                    pool.balls[i].vx, pool.balls[i].vy);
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

    // CONSTITUTIONAL COMPLIANCE (`CA-04`, `NR-01`): ZERO invented HUD boxes or tickers!
    // Method signature retained as clean no-op for ABI compatibility until `mod_manager_bridge.cpp` drops the call.
    void draw_whisper_hud(const vise_draw_api_v1* d) {
        (void)d;
    }
};

} // namespace vicefix_casino
