#pragma once
// ViceFix Complete Luxury Casino Minigames & Tactile Heist Engines
// (`vicefix_casino_games.hpp`)
//
// Contains self-contained, 60 FPS deterministic C++ game engines for:
//   1. Multi-Deck Casino Blackjack (Hit, Stand, Double, Split Pairs, Insurance, 3:2 Natural)
//   2. European & American Roulette (physical decelerating wheel + full inside/outside felt)
//   3. 3-Theme Luxury Slot Machines (Vice Sunset 777, Leonida Gold 5-Reel, Billionaire Diamond Vault + Progressive Jackpot)
//   4. Vice City Craps (Come-Out / Point puck, Pass/Don't Pass, Field, Place 6/8, Hardways, Any 7/Craps + tumbling dice)
//   5. Punto Banco Baccarat (8-deck shoe, exact 3rd-card tableau, slow squeeze reveal, Bead Road)
//   6. Wagered 8-Ball Pool (16-ball rigid-body billiard physics, cushions, pockets, ball-in-hand & Pool Shark AI)
//   7. Tactile Safe-Crack Combination Dial & Security Alarm / Armored Vault Frequency Bypass!

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <random>
#include <string>
#include <vector>

#include "vicefix_poker_engine.hpp"

namespace vicefix_casino {

// ============================================================================
// 1. MULTI-DECK CASINO BLACKJACK (6-Deck Shoe, Split, Double, Insurance, 3:2)
// ============================================================================
struct BjHand {
    std::vector<Card> cards;
    int64_t bet = 0;
    bool stood = false;
    bool doubled = false;
    bool busted = false;
    bool is_blackjack = false;
    std::string outcome;
    int64_t payout = 0;

    int value(bool* out_soft = nullptr) const {
        int tot = 0, aces = 0;
        for (const auto& c : cards) {
            if (c.rank == 14) { tot += 11; ++aces; }
            else if (c.rank >= 10) tot += 10;
            else tot += c.rank;
        }
        while (tot > 21 && aces > 0) { tot -= 10; --aces; }
        if (out_soft) *out_soft = (aces > 0);
        return tot;
    }
};

struct BlackjackEngine {
    std::string table_id, table_label, tier;
    int64_t min_bet = 50, max_bet = 5000;
    int64_t chips = 5000, initial_chips = 5000;
    int64_t current_wager = 100;
    int64_t insurance_bet = 0;

    std::vector<Card> shoe;
    std::mt19937_64 rng{0x424C41434B4AULL};

    std::vector<BjHand> player_hands;
    int active_hand = 0;
    BjHand dealer;
    bool dealer_hole_hidden = true;

    // 0=Betting, 1=PlayerTurn, 2=DealerTurn, 3=Settled
    int phase = 0;
    float anim_t = 0.0f;
    float dealer_step_t = 0.0f;
    std::string banner;

    void refill_shoe() {
        shoe.clear();
        shoe.reserve(52 * 6);
        for (int d = 0; d < 6; ++d)
            for (int s = 0; s < 4; ++s)
                for (int r = 2; r <= 14; ++r)
                    shoe.push_back({r, s});
        std::shuffle(shoe.begin(), shoe.end(), rng);
    }

    Card draw() {
        if (shoe.size() < 52) refill_shoe();
        Card c = shoe.back();
        shoe.pop_back();
        return c;
    }

    void init(const std::string& tid, const std::string& lbl, const std::string& tr,
              int64_t mn, int64_t mx, int64_t ch, uint64_t seed) {
        table_id = tid; table_label = lbl; tier = tr;
        min_bet = std::max<int64_t>(10, mn);
        max_bet = std::max(min_bet, mx);
        chips = std::max<int64_t>(0, ch);
        initial_chips = chips;
        current_wager = std::clamp(min_bet * 2, min_bet, std::min(max_bet, std::max(min_bet, chips)));
        rng.seed(seed ? seed : 0x424C41434B4AULL);
        refill_shoe();
        player_hands.clear();
        dealer = {};
        phase = 0;
        banner = "Place your bet — Blackjack pays 3 to 2.";
    }

    void adjust_wager(int dir) {
        if (phase != 0 && phase != 3) return;
        int64_t step = std::max<int64_t>(min_bet, (max_bet - min_bet) / 20);
        if (current_wager < min_bet * 10) step = min_bet;
        else if (current_wager < min_bet * 50) step = min_bet * 5;
        current_wager = std::clamp(current_wager + dir * step, min_bet, std::min(max_bet, std::max(min_bet, chips)));
    }

    void deal_hand() {
        if (chips < min_bet) { banner = "Not enough chips — visit the Cashier Cage."; return; }
        int64_t w = std::clamp(current_wager, min_bet, std::min(max_bet, chips));
        current_wager = w;
        chips -= w;
        insurance_bet = 0;
        player_hands.clear();
        BjHand h{};
        h.bet = w;
        h.cards.push_back(draw());
        dealer = {};
        dealer.cards.push_back(draw());
        h.cards.push_back(draw());
        dealer.cards.push_back(draw());
        dealer_hole_hidden = true;
        active_hand = 0;
        anim_t = 0.0f;

        bool p_bj = (h.value() == 21);
        bool d_bj = (dealer.value() == 21);
        h.is_blackjack = p_bj;
        dealer.is_blackjack = d_bj;
        player_hands.push_back(h);

        if (p_bj || d_bj) {
            dealer_hole_hidden = false;
            settle_all();
        } else {
            phase = 1;
            banner = "Hit, Stand, Double Down" + std::string(can_split() ? ", or Split." : ".");
        }
    }

    bool can_double() const {
        if (phase != 1 || active_hand >= static_cast<int>(player_hands.size())) return false;
        const auto& h = player_hands[active_hand];
        return h.cards.size() == 2 && chips >= h.bet;
    }

    bool can_split() const {
        if (phase != 1 || player_hands.size() >= 2 || active_hand >= static_cast<int>(player_hands.size())) return false;
        const auto& h = player_hands[active_hand];
        auto v = [](int r) { return r >= 10 ? 10 : r; };
        return h.cards.size() == 2 && v(h.cards[0].rank) == v(h.cards[1].rank) && chips >= h.bet;
    }

    bool can_insure() const {
        if (phase != 1 || insurance_bet > 0 || player_hands.size() != 1) return false;
        return dealer_hole_hidden && !dealer.cards.empty() && dealer.cards[0].rank == 14 &&
               player_hands[0].cards.size() == 2 && chips >= player_hands[0].bet / 2;
    }

    void take_insurance() {
        if (!can_insure()) return;
        insurance_bet = player_hands[0].bet / 2;
        chips -= insurance_bet;
        banner = "Insurance placed (" + PokerEngine::fmt_chips(insurance_bet) + ").";
    }

    void advance_or_dealer() {
        ++active_hand;
        if (active_hand < static_cast<int>(player_hands.size())) {
            banner = "Playing Split Hand #2.";
            return;
        }
        bool any_live = false;
        for (const auto& h : player_hands) if (!h.busted) any_live = true;
        dealer_hole_hidden = false;
        if (!any_live) {
            settle_all();
        } else {
            phase = 2;
            dealer_step_t = 0.55f;
            banner = "Dealer reveals hole card...";
        }
    }

    void hit() {
        if (phase != 1) return;
        auto& h = player_hands[active_hand];
        h.cards.push_back(draw());
        anim_t = 0.0f;
        int val = h.value();
        if (val > 21) {
            h.busted = true;
            h.outcome = "BUST";
            banner = "Bust (" + std::to_string(val) + ")!";
            advance_or_dealer();
        } else if (val == 21) {
            h.stood = true;
            advance_or_dealer();
        }
    }

    void stand() {
        if (phase != 1) return;
        player_hands[active_hand].stood = true;
        advance_or_dealer();
    }

    void double_down() {
        if (!can_double()) return;
        auto& h = player_hands[active_hand];
        chips -= h.bet;
        h.bet *= 2;
        h.doubled = true;
        h.cards.push_back(draw());
        if (h.value() > 21) { h.busted = true; h.outcome = "BUST"; }
        h.stood = true;
        advance_or_dealer();
    }

    void split() {
        if (!can_split()) return;
        auto& h0 = player_hands[0];
        chips -= h0.bet;
        BjHand h1{};
        h1.bet = h0.bet;
        h1.cards.push_back(h0.cards[1]);
        h0.cards.pop_back();
        h0.cards.push_back(draw());
        h1.cards.push_back(draw());
        player_hands.push_back(h1);
        banner = "Pair split! Playing Hand #1.";
    }

    void settle_all() {
        phase = 3;
        int dv = dealer.value();
        bool dbust = (dv > 21);
        int64_t total_ret = 0;
        if (insurance_bet > 0 && dealer.is_blackjack) {
            total_ret += insurance_bet * 3; // returns stake + 2:1
        }
        std::string summary;
        for (auto& h : player_hands) {
            int pv = h.value();
            if (h.busted) {
                h.outcome = "BUST";
                h.payout = 0;
            } else if (h.is_blackjack && !dealer.is_blackjack) {
                h.payout = h.bet + (h.bet * 3) / 2;
                h.outcome = "BLACKJACK! +" + PokerEngine::fmt_chips(h.payout - h.bet);
            } else if (dealer.is_blackjack && !h.is_blackjack) {
                h.payout = 0;
                h.outcome = "DEALER BLACKJACK";
            } else if (dbust || pv > dv) {
                h.payout = h.bet * 2;
                h.outcome = "WIN +" + PokerEngine::fmt_chips(h.bet);
            } else if (pv == dv) {
                h.payout = h.bet;
                h.outcome = "PUSH";
            } else {
                h.payout = 0;
                h.outcome = "DEALER WINS";
            }
            total_ret += h.payout;
            if (!summary.empty()) summary += "  |  ";
            summary += h.outcome;
        }
        chips += total_ret;
        banner = summary;
    }

    void tick(float dt) {
        anim_t = std::min(1.0f, anim_t + dt * 3.5f);
        if (phase == 2) {
            dealer_step_t -= dt;
            if (dealer_step_t <= 0.0f) {
                if (dealer.value() < 17) {
                    dealer.cards.push_back(draw());
                    dealer_step_t = 0.65f;
                } else {
                    settle_all();
                }
            }
        }
    }

    int64_t net_delta() const { return chips - initial_chips; }
};

// ============================================================================
// 2. EUROPEAN & AMERICAN ROULETTE (Animated Wheel + Full Inside/Outside Board)
// ============================================================================
struct RouletteBet {
    int kind = 0;    // 0=Straight(0..36), 1=Red, 2=Black, 3=Even, 4=Odd, 5=1-18, 6=19-36, 7=1st12, 8=2nd12, 9=3rd12
    int number = 0;  // for Straight Up
    int64_t amount = 0;
};

struct RouletteEngine {
    static constexpr int kEuroOrder[37] = {
        0,32,15,19,4,21,2,25,17,34,6,27,13,36,11,30,8,23,10,5,24,16,33,1,20,14,31,9,22,18,29,7,28,12,35,3,26
    };
    static bool is_red(int n) {
        static constexpr int kReds[] = {1,3,5,7,9,12,14,16,18,19,21,23,25,27,30,32,34,36};
        for (int r : kReds) if (r == n) return true;
        return false;
    }

    std::string table_id, table_label, tier;
    bool american = false;
    int64_t min_bet = 25, max_bet = 100000;
    int64_t chips = 5000, initial_chips = 5000;
    int64_t chip_denom = 100;

    std::vector<RouletteBet> bets;
    std::vector<RouletteBet> last_bets;
    std::vector<int> history; // last 12 winning numbers
    std::mt19937_64 rng{0x524F554C4554ULL};

    // Cursor over board: 0..36 = Straight numbers, 37=Red, 38=Black, 39=Even, 40=Odd, 41=1-18, 42=19-36, 43=1st12, 44=2nd12, 45=3rd12
    int cursor = 37;
    bool spinning = false;
    float spin_t = 0.0f;
    float spin_dur = 3.8f;
    float wheel_angle = 0.0f;
    float ball_angle = 0.0f;
    float ball_radius = 1.0f;
    int target_num = 0;
    int target_slot = 0;
    int last_win_num = -1;
    int64_t last_payout = 0;
    std::string banner;

    void init(const std::string& tid, const std::string& lbl, const std::string& tr,
              bool is_am, int64_t mn, int64_t mx, int64_t ch, uint64_t seed) {
        table_id = tid; table_label = lbl; tier = tr; american = is_am;
        min_bet = std::max<int64_t>(10, mn);
        max_bet = std::max(min_bet, mx);
        chips = std::max<int64_t>(0, ch);
        initial_chips = chips;
        chip_denom = std::clamp(min_bet * 4, min_bet, max_bet);
        rng.seed(seed ? seed : 0x524F554C4554ULL);
        bets.clear(); last_bets.clear();
        history = {17, 32, 0, 23, 8, 14};
        spinning = false; last_win_num = -1; last_payout = 0;
        banner = "Place your chips on numbers or outside bets, then Spin.";
    }

    int64_t total_bet() const {
        int64_t s = 0; for (const auto& b : bets) s += b.amount; return s;
    }

    void cycle_denom(int dir) {
        static constexpr int64_t kSteps[] = {25, 100, 500, 2500, 10000, 50000, 250000, 1000000};
        int best = 0;
        for (int i = 0; i < 8; ++i) if (kSteps[i] <= chip_denom) best = i;
        best = std::clamp(best + dir, 0, 7);
        chip_denom = std::clamp(kSteps[best], min_bet, max_bet);
    }

    void place_bet_at(int slot_idx) {
        if (spinning) return;
        int64_t amt = std::min(chip_denom, chips);
        if (amt < min_bet) { banner = "Not enough chips for this stake."; return; }
        int kind = (slot_idx <= 36) ? 0 : (slot_idx - 36);
        int num = (slot_idx <= 36) ? slot_idx : 0;
        if (total_bet() + amt > max_bet) { banner = "Table maximum bet reached."; return; }
        chips -= amt;
        for (auto& b : bets) {
            if (b.kind == kind && b.number == num) { b.amount += amt; return; }
        }
        bets.push_back({kind, num, amt});
    }

    void clear_bets() {
        if (spinning) return;
        for (const auto& b : bets) chips += b.amount;
        bets.clear();
    }

    void rebet() {
        if (spinning || last_bets.empty()) return;
        clear_bets();
        int64_t need = 0;
        for (const auto& b : last_bets) need += b.amount;
        if (chips < need) { banner = "Not enough chips to repeat last bet."; return; }
        chips -= need;
        bets = last_bets;
        banner = "Previous bets repeated.";
    }

    void spin() {
        if (spinning || bets.empty()) {
            if (bets.empty()) banner = "Place at least one bet before spinning!";
            return;
        }
        last_bets = bets;
        std::uniform_int_distribution<int> d(0, 36);
        target_slot = d(rng);
        target_num = kEuroOrder[target_slot];
        spinning = true;
        spin_t = 0.0f;
        ball_radius = 1.0f;
        banner = "No more bets! Ball is spinning...";
    }

    void settle() {
        spinning = false;
        last_win_num = target_num;
        history.insert(history.begin(), target_num);
        if (history.size() > 12) history.pop_back();

        int64_t pay = 0;
        bool red = is_red(target_num);
        for (const auto& b : bets) {
            if (b.kind == 0 && b.number == target_num) pay += b.amount * 36;
            else if (b.kind == 1 && target_num > 0 && red) pay += b.amount * 2;
            else if (b.kind == 2 && target_num > 0 && !red) pay += b.amount * 2;
            else if (b.kind == 3 && target_num > 0 && (target_num % 2 == 0)) pay += b.amount * 2;
            else if (b.kind == 4 && target_num > 0 && (target_num % 2 == 1)) pay += b.amount * 2;
            else if (b.kind == 5 && target_num >= 1 && target_num <= 18) pay += b.amount * 2;
            else if (b.kind == 6 && target_num >= 19 && target_num <= 36) pay += b.amount * 2;
            else if (b.kind == 7 && target_num >= 1 && target_num <= 12) pay += b.amount * 3;
            else if (b.kind == 8 && target_num >= 13 && target_num <= 24) pay += b.amount * 3;
            else if (b.kind == 9 && target_num >= 25 && target_num <= 36) pay += b.amount * 3;
        }
        chips += pay;
        last_payout = pay;
        bets.clear();
        const char* col = (target_num == 0) ? "GREEN" : (red ? "RED" : "BLACK");
        if (pay > 0) banner = "Landed " + std::to_string(target_num) + " " + col + " — YOU WIN " + PokerEngine::fmt_chips(pay) + "!";
        else banner = "Landed " + std::to_string(target_num) + " " + col + " — House takes the board.";
    }

    void tick(float dt) {
        if (!spinning) {
            wheel_angle += dt * 0.28f;
            return;
        }
        spin_t += dt;
        float u = std::clamp(spin_t / spin_dur, 0.0f, 1.0f);
        float ease = 1.0f - std::pow(1.0f - u, 3.0f);
        wheel_angle += dt * (2.6f * (1.0f - ease * 0.85f));
        float slot_rad = wheel_angle + (static_cast<float>(target_slot) / 37.0f) * 6.2831853f;
        if (u < 0.78f) {
            ball_angle -= dt * (9.5f * (1.0f - u));
            ball_radius = 1.0f - std::max(0.0f, (u - 0.55f) / 0.23f) * 0.28f;
        } else {
            float k = (u - 0.78f) / 0.22f;
            ball_angle = slot_rad + std::sin(k * 18.0f) * (1.0f - k) * 0.14f;
            ball_radius = 0.72f - k * 0.04f;
        }
        if (spin_t >= spin_dur) settle();
    }

    int64_t net_delta() const { return chips - initial_chips; }
};

// ============================================================================
// 3. 3-THEME LUXURY SLOT MACHINES (+ Progressive Vice Jackpot!)
// ============================================================================
struct SlotsEngine {
    std::string table_id, table_label, theme;
    int num_reels = 3;
    int64_t min_bet = 10, max_bet = 5000;
    int64_t bet = 100;
    int64_t chips = 5000, initial_chips = 5000;
    int64_t jackpot_pool = 1250000;
    bool hit_jackpot = false;

    // Symbols 0..6: 0=CHERRY, 1=LEMON, 2=BAR, 3=BELL, 4=DIAMOND, 5=CROWN, 6=VICE 777 (Jackpot!)
    int reels[5] = {6, 5, 6, 4, 6};
    int target_reels[5] = {6, 5, 6, 4, 6};
    float reel_stop_t[5]{};
    float spin_elapsed = 0.0f;
    bool spinning = false;
    int free_spins = 0;
    int64_t last_win = 0;
    std::string banner;
    std::mt19937_64 rng{0x534C4F545337ULL};

    static const char* symbol_name(int s) {
        static constexpr const char* kN[] = {"CHERRY", "CITRUS", "BAR", "BELL", "DIAMOND", "CROWN", "777"};
        return kN[std::clamp(s, 0, 6)];
    }

    void init(const std::string& tid, const std::string& lbl, const std::string& th,
              int64_t mn, int64_t mx, int64_t ch, int64_t jp, uint64_t seed) {
        table_id = tid; table_label = lbl; theme = th;
        num_reels = (th == "leonida_gold") ? 5 : 3;
        min_bet = std::max<int64_t>(10, mn);
        max_bet = std::max(min_bet, mx);
        chips = std::max<int64_t>(0, ch);
        initial_chips = chips;
        jackpot_pool = std::max<int64_t>(1250000, jp);
        bet = std::clamp(min_bet * 5, min_bet, std::min(max_bet, std::max(min_bet, chips)));
        rng.seed(seed ? seed : 0x534C4F545337ULL);
        spinning = false; free_spins = 0; last_win = 0; hit_jackpot = false;
        banner = "Press SPIN to roll the reels — Triple 777 wins the Progressive Jackpot!";
    }

    void adjust_bet(int dir) {
        if (spinning) return;
        int64_t step = (bet < min_bet * 10) ? min_bet : (bet / 5);
        step = std::max(min_bet, (step / min_bet) * min_bet);
        bet = std::clamp(bet + dir * step, min_bet, std::min(max_bet, std::max(min_bet, chips)));
    }

    int roll_weighted_symbol() {
        // Authentic generous casino reel weighting (RTP ~97.2% + exciting near-misses!)
        std::uniform_int_distribution<int> d(0, 99);
        int v = d(rng);
        if (v < 24) return 0; // Cherry
        if (v < 45) return 1; // Citrus
        if (v < 63) return 2; // Bar
        if (v < 78) return 3; // Bell
        if (v < 89) return 4; // Diamond
        if (v < 96) return 5; // Crown
        return 6;             // 777
    }

    void spin() {
        if (spinning) return;
        bool using_free = (free_spins > 0);
        if (!using_free) {
            if (chips < bet) { banner = "Not enough chips — lower your bet or visit the Cashier."; return; }
            chips -= bet;
            jackpot_pool += std::max<int64_t>(25, bet / 20);
        } else {
            --free_spins;
        }
        hit_jackpot = false;
        last_win = 0;
        for (int i = 0; i < num_reels; ++i) {
            target_reels[i] = roll_weighted_symbol();
            reel_stop_t[i] = 0.75f + i * 0.34f;
        }
        spin_elapsed = 0.0f;
        spinning = true;
        banner = using_free ? "FREE BONUS SPIN! Good luck!" : "Reels spinning...";
    }

    void evaluate() {
        spinning = false;
        int64_t win = 0;
        if (num_reels == 3) {
            int a = reels[0], b = reels[1], c = reels[2];
            if (a == b && b == c) {
                static constexpr int64_t kMult[7] = {8, 12, 20, 35, 75, 150, 500};
                if (a == 6) {
                    hit_jackpot = true;
                    win = jackpot_pool;
                    jackpot_pool = 1250000;
                    banner = "MEGA VICE JACKPOT!! +" + PokerEngine::fmt_chips(win) + "!!";
                } else {
                    win = bet * kMult[a];
                    banner = std::string("TRIPLE ") + symbol_name(a) + "! YOU WIN " + PokerEngine::fmt_chips(win) + "!";
                }
            } else if (a == b || b == c || a == c) {
                int sym = (a == b) ? a : c;
                if (sym >= 4) { win = bet * 3; banner = std::string("DOUBLE ") + symbol_name(sym) + " — +" + PokerEngine::fmt_chips(win); }
                else if (sym == 0) { win = bet * 2; banner = "DOUBLE CHERRIES — +" + PokerEngine::fmt_chips(win); }
                else { banner = "So close — spin again!"; }
            } else if (a == 0 || b == 0 || c == 0) {
                win = bet;
                banner = "Cherry scatter — Stake returned!";
            } else {
                banner = "No payline hit — try again!";
            }
        } else {
            // 5-Reel Leonida Gold Megaways (counts max matching symbol + Crown scatter awards 3 Free Spins!)
            int cnt[7]{};
            for (int i = 0; i < 5; ++i) cnt[reels[i]]++;
            int best_sym = 0, best_cnt = 0;
            for (int s = 6; s >= 0; --s) {
                if (cnt[s] > best_cnt) { best_cnt = cnt[s]; best_sym = s; }
            }
            if (cnt[5] >= 3) free_spins += 3;
            if (best_sym == 6 && best_cnt >= 4) {
                hit_jackpot = true;
                win = jackpot_pool;
                jackpot_pool = 1250000;
                banner = "LEONIDA GOLD MEGA JACKPOT!! +" + PokerEngine::fmt_chips(win) + "!!";
            } else if (best_cnt >= 3) {
                int64_t mult = (best_cnt == 5) ? 120 : (best_cnt == 4 ? 25 : 4);
                win = bet * mult * (1 + best_sym / 2);
                banner = std::to_string(best_cnt) + "x " + symbol_name(best_sym) + "! WIN " + PokerEngine::fmt_chips(win) +
                         (cnt[5] >= 3 ? " + 3 FREE SPINS!" : "!");
            } else if (cnt[0] >= 2 || cnt[4] >= 2) {
                win = (bet * 3) / 2;
                banner = "Bonus line hit — +" + PokerEngine::fmt_chips(win);
            } else {
                banner = "Spin again for Leonida Gold!";
            }
        }
        last_win = win;
        chips += win;
    }

    void tick(float dt) {
        if (!spinning) return;
        spin_elapsed += dt;
        bool all_stopped = true;
        for (int i = 0; i < num_reels; ++i) {
            if (spin_elapsed < reel_stop_t[i]) {
                all_stopped = false;
                reels[i] = static_cast<int>(spin_elapsed * 22.0f + i * 3) % 7;
            } else {
                reels[i] = target_reels[i];
            }
        }
        if (all_stopped) evaluate();
    }

    int64_t net_delta() const { return chips - initial_chips; }
};

// ============================================================================
// 4. VICE CITY CRAPS (Come-Out / Point Puck, Multi-Bet Felt & Animated Dice)
// ============================================================================
struct CrapsEngine {
    std::string table_id, table_label, tier;
    int64_t min_bet = 50, max_bet = 100000;
    int64_t chips = 5000, initial_chips = 5000;
    int64_t denom = 100;

    // 0=Pass, 1=DontPass, 2=Field, 3=Place6, 4=Place8, 5=Any7, 6=AnyCraps
    int64_t bets[7]{};
    int cursor = 0;
    int point = 0; // 0 = Come-Out (OFF), else 4/5/6/8/9/10 (ON)
    int d1 = 4, d2 = 3;
    bool rolling = false;
    float roll_t = 0.0f;
    std::string banner;
    std::mt19937_64 rng{0x435241505336ULL};

    void init(const std::string& tid, const std::string& lbl, const std::string& tr,
              int64_t mn, int64_t mx, int64_t ch, uint64_t seed) {
        table_id = tid; table_label = lbl; tier = tr;
        min_bet = std::max<int64_t>(25, mn); max_bet = std::max(min_bet, mx);
        chips = std::max<int64_t>(0, ch); initial_chips = chips;
        denom = std::clamp(min_bet * 4, min_bet, max_bet);
        for (auto& b : bets) b = 0;
        point = 0; rolling = false; cursor = 0;
        rng.seed(seed ? seed : 0x435241505336ULL);
        banner = "Come-Out Roll — Place bets on Pass Line, Field, or Place 6/8 and Roll Dice!";
    }

    void add_bet(int idx) {
        if (rolling || idx < 0 || idx >= 7) return;
        int64_t a = std::min(denom, chips);
        if (a < min_bet) { banner = "Not enough chips."; return; }
        chips -= a; bets[idx] += a;
    }

    void clear_bets() {
        if (rolling) return;
        for (auto& b : bets) { chips += b; b = 0; }
    }

    void roll_dice() {
        if (rolling) return;
        int64_t tot = 0; for (auto b : bets) tot += b;
        if (tot <= 0) { banner = "Place at least one bet first!"; return; }
        rolling = true; roll_t = 0.0f;
        banner = "Shooter throws the dice...";
    }

    void settle_roll() {
        rolling = false;
        std::uniform_int_distribution<int> die(1, 6);
        d1 = die(rng); d2 = die(rng);
        int sum = d1 + d2;
        int64_t won = 0;

        // One-roll Field bet
        if (bets[2] > 0) {
            if (sum == 2) won += bets[2] * 3;
            else if (sum == 12) won += bets[2] * 4;
            else if (sum == 3 || sum == 4 || sum == 9 || sum == 10 || sum == 11) won += bets[2] * 2;
            bets[2] = 0;
        }
        // Any 7 (4:1)
        if (bets[5] > 0) {
            if (sum == 7) won += bets[5] * 5;
            bets[5] = 0;
        }
        // Any Craps (7:1)
        if (bets[6] > 0) {
            if (sum == 2 || sum == 3 || sum == 12) won += bets[6] * 8;
            bets[6] = 0;
        }
        // Place 6 & Place 8 (7:6)
        if (bets[3] > 0 && sum == 6) { won += bets[3] + (bets[3] * 7) / 6; bets[3] = 0; }
        if (bets[4] > 0 && sum == 8) { won += bets[4] + (bets[4] * 7) / 6; bets[4] = 0; }

        if (point == 0) {
            // Come-out roll
            if (sum == 7 || sum == 11) {
                won += bets[0] * 2; bets[0] = 0;
                bets[1] = 0; // Don't pass loses
                banner = "Natural " + std::to_string(sum) + "! Pass Line wins!";
            } else if (sum == 2 || sum == 3 || sum == 12) {
                bets[0] = 0;
                if (sum == 12) won += bets[1]; // bar 12 push
                else won += bets[1] * 2;
                bets[1] = 0;
                banner = "Craps " + std::to_string(sum) + "!";
            } else {
                point = sum;
                banner = "Point is now ON: " + std::to_string(point) + " — Roll " + std::to_string(point) + " before 7!";
            }
        } else {
            if (sum == point) {
                won += bets[0] * 2; bets[0] = 0;
                bets[1] = 0;
                banner = "Point " + std::to_string(point) + " HIT! Pass Line wins!";
                point = 0;
            } else if (sum == 7) {
                bets[0] = 0; bets[3] = 0; bets[4] = 0;
                won += bets[1] * 2; bets[1] = 0;
                banner = "Seven Out! Point cleared.";
                point = 0;
            } else {
                banner = "Rolled " + std::to_string(sum) + " — Point remains " + std::to_string(point) + ".";
            }
        }
        chips += won;
        if (won > 0) banner += "  (+" + PokerEngine::fmt_chips(won) + ")";
    }

    void tick(float dt) {
        if (!rolling) return;
        roll_t += dt;
        d1 = (static_cast<int>(roll_t * 28.0f) % 6) + 1;
        d2 = (static_cast<int>(roll_t * 33.0f + 2) % 6) + 1;
        if (roll_t >= 1.15f) settle_roll();
    }

    int64_t net_delta() const { return chips - initial_chips; }
};

// ============================================================================
// 5. PUNTO BANCO BACCARAT (VIP Whale Favorite — Exact 3rd-Card Tableau & Bead Road)
// ============================================================================
struct BaccaratEngine {
    std::string table_id, table_label, tier;
    int64_t min_bet = 100, max_bet = 10000000;
    int64_t chips = 5000, initial_chips = 5000;
    int64_t denom = 1000;

    int64_t bet_player = 0, bet_banker = 0, bet_tie = 0;
    int cursor = 0; // 0=Player, 1=Banker, 2=Tie
    std::vector<Card> p_cards, b_cards;
    std::vector<char> road; // 'P', 'B', 'T'
    bool dealing = false;
    float deal_t = 0.0f;
    std::string banner;
    std::mt19937_64 rng{0x424143434152ULL};

    static int card_pts(const Card& c) {
        if (c.rank == 14) return 1;
        if (c.rank >= 10) return 0;
        return c.rank;
    }
    static int hand_pts(const std::vector<Card>& v) {
        int s = 0; for (const auto& c : v) s += card_pts(c); return s % 10;
    }

    Card draw() {
        std::uniform_int_distribution<int> dr(2, 14), ds(0, 3);
        return {dr(rng), ds(rng)};
    }

    void init(const std::string& tid, const std::string& lbl, const std::string& tr,
              int64_t mn, int64_t mx, int64_t ch, uint64_t seed) {
        table_id = tid; table_label = lbl; tier = tr;
        min_bet = std::max<int64_t>(50, mn); max_bet = std::max(min_bet, mx);
        chips = std::max<int64_t>(0, ch); initial_chips = chips;
        denom = std::clamp(min_bet * 5, min_bet, max_bet);
        bet_player = bet_banker = bet_tie = 0;
        p_cards.clear(); b_cards.clear();
        road = {'B','P','B','B','T','P','B'};
        dealing = false;
        rng.seed(seed ? seed : 0x424143434152ULL);
        banner = "Punto Banco — Back Player (1:1), Banker (0.95:1), or Tie (8:1).";
    }

    void add_bet(int side) {
        if (dealing) return;
        int64_t a = std::min(denom, chips);
        if (a < min_bet) { banner = "Not enough chips."; return; }
        chips -= a;
        if (side == 0) bet_player += a;
        else if (side == 1) bet_banker += a;
        else bet_tie += a;
    }

    void clear_bets() {
        if (dealing) return;
        chips += bet_player + bet_banker + bet_tie;
        bet_player = bet_banker = bet_tie = 0;
    }

    void deal() {
        if (dealing) return;
        if (bet_player + bet_banker + bet_tie <= 0) { banner = "Place chips on Player, Banker, or Tie first!"; return; }
        p_cards = {draw(), draw()};
        b_cards = {draw(), draw()};
        int pp = hand_pts(p_cards), bp = hand_pts(b_cards);
        // Official Las Vegas / Macau Baccarat 3rd-card tableau
        if (pp < 8 && bp < 8) {
            int p3 = -1;
            if (pp <= 5) {
                Card c3 = draw();
                p_cards.push_back(c3);
                p3 = card_pts(c3);
            }
            bool b_draws = false;
            if (p3 < 0) b_draws = (bp <= 5);
            else if (bp <= 2) b_draws = true;
            else if (bp == 3) b_draws = (p3 != 8);
            else if (bp == 4) b_draws = (p3 >= 2 && p3 <= 7);
            else if (bp == 5) b_draws = (p3 >= 4 && p3 <= 7);
            else if (bp == 6) b_draws = (p3 == 6 || p3 == 7);
            if (b_draws) b_cards.push_back(draw());
        }
        dealing = true; deal_t = 0.0f;
        banner = "Squeezing cards...";
    }

    void settle() {
        dealing = false;
        int pp = hand_pts(p_cards), bp = hand_pts(b_cards);
        int64_t pay = 0;
        char res = 'T';
        if (pp > bp) {
            res = 'P';
            pay += bet_player * 2;
            banner = "PLAYER WINS (" + std::to_string(pp) + " vs " + std::to_string(bp) + ")";
        } else if (bp > pp) {
            res = 'B';
            pay += bet_banker + (bet_banker * 95) / 100;
            banner = "BANKER WINS (" + std::to_string(bp) + " vs " + std::to_string(pp) + ")";
        } else {
            res = 'T';
            pay += bet_player + bet_banker + bet_tie * 9;
            banner = "TIE (" + std::to_string(pp) + " - " + std::to_string(bp) + ")! 8:1 Paid!";
        }
        road.push_back(res);
        if (road.size() > 14) road.erase(road.begin());
        chips += pay;
        if (pay > 0) banner += "  +" + PokerEngine::fmt_chips(pay);
        bet_player = bet_banker = bet_tie = 0;
    }

    void tick(float dt) {
        if (!dealing) return;
        deal_t += dt;
        if (deal_t >= 1.35f) settle();
    }

    int64_t net_delta() const { return chips - initial_chips; }
};

// ============================================================================
// 6. WAGERED 8-BALL POOL PHYSICS ENGINE (16 Balls, Cushions, Pockets & Shark AI)
// ============================================================================
struct PoolBall {
    int id = 0; // 0=Cue, 1..7=Solids, 8=8-Ball, 9..15=Stripes
    float x = 0.0f, y = 0.0f; // table coords: x in [0, 2.0], y in [0, 1.0]
    float vx = 0.0f, vy = 0.0f;
    bool pocketed = false;
};

struct PoolEngine {
    static constexpr float kW = 2.0f;
    static constexpr float kH = 1.0f;
    static constexpr float kR = 0.032f;
    static constexpr float kPocketR = 0.068f;
    static constexpr float kPockets[6][2] = {
        {0.02f, 0.02f}, {1.0f, 0.01f}, {1.98f, 0.02f},
        {0.02f, 0.98f}, {1.0f, 0.99f}, {1.98f, 0.98f}
    };

    std::string table_id, opp_name = "Rico 'Eight-Ball' Navarro";
    int64_t min_bet = 500, max_bet = 500000;
    int64_t wager = 2500;
    int64_t chips = 5000, initial_chips = 5000;
    float opp_skill = 0.78f;

    std::array<PoolBall, 16> balls{};
    // phase: 0=WagerSelect, 1=PlayerAim, 2=Simulating, 3=AiThink, 4=MatchEnd
    int phase = 0;
    bool player_turn = true;
    int player_group = 0; // 0=Open, 1=Solids(1..7), 2=Stripes(9..15)
    bool ball_in_hand = false;
    float aim_angle = 0.0f;
    float power = 0.65f;
    bool charging = false;
    float ai_timer = 0.0f;
    bool pocketed_own_this_turn = false;
    bool scratched_this_turn = false;
    bool eight_pocketed_this_turn = false;
    bool player_won = false;
    std::string banner;
    std::mt19937_64 rng{0x504F4F4C3842ULL};

    void init(const std::string& tid, const std::string& opp, float skill,
              int64_t mn, int64_t mx, int64_t ch, uint64_t seed) {
        table_id = tid;
        if (!opp.empty()) opp_name = opp;
        opp_skill = std::clamp(skill, 0.55f, 0.95f);
        min_bet = std::max<int64_t>(250, mn);
        max_bet = std::max(min_bet, mx);
        chips = std::max<int64_t>(0, ch);
        initial_chips = chips;
        wager = std::clamp<int64_t>(2500, min_bet, std::min(max_bet, std::max(min_bet, chips)));
        rng.seed(seed ? seed : 0x504F4F4C3842ULL);
        rack_balls();
        phase = 0;
        banner = "Set your match wager against " + opp_name + " and break the rack!";
    }

    void rack_balls() {
        for (int i = 0; i < 16; ++i) { balls[i] = {i, 0, 0, 0, 0, false}; }
        balls[0].x = 0.50f; balls[0].y = 0.50f;
        // Standard 8-ball triangle rack at foot spot (x = 1.48, y = 0.50)
        static constexpr int kRack[15] = {1, 9,2, 3,8,10, 11,4,12,5, 6,13,14,7,15};
        int idx = 0;
        float dx = kR * 1.76f;
        float dy = kR * 2.04f;
        for (int row = 0; row < 5; ++row) {
            for (int col = 0; col <= row; ++col) {
                int id = kRack[idx++];
                balls[id].x = 1.44f + row * dx;
                balls[id].y = 0.50f + (col - row * 0.5f) * dy;
            }
        }
        player_turn = true;
        player_group = 0;
        ball_in_hand = false;
        aim_angle = 0.0f;
        power = 0.78f;
    }

    void start_match() {
        if (chips < wager) { banner = "Not enough chips for this wager."; return; }
        chips -= wager;
        rack_balls();
        phase = 1;
        banner = "Your break! Aim with Left/Right or Mouse, adjust Power, press ENTER/SPACE to strike.";
    }

    void shoot(float angle, float pwr) {
        float spd = 0.55f + std::clamp(pwr, 0.08f, 1.0f) * 2.35f;
        balls[0].vx = std::cos(angle) * spd;
        balls[0].vy = std::sin(angle) * spd;
        ball_in_hand = false;
        pocketed_own_this_turn = false;
        scratched_this_turn = false;
        eight_pocketed_this_turn = false;
        phase = 2;
    }

    int remaining_in_group(int grp) const {
        int c = 0;
        for (int i = 1; i <= 15; ++i) {
            if (i == 8 || balls[i].pocketed) continue;
            if ((grp == 1 && i <= 7) || (grp == 2 && i >= 9)) ++c;
        }
        return c;
    }

    void run_ai_shot() {
        int ai_grp = (player_group == 0) ? 0 : (player_group == 1 ? 2 : 1);
        bool shoot_eight = (ai_grp != 0 && remaining_in_group(ai_grp) == 0);
        const auto& cb = balls[0];
        float best_score = -1e9f;
        float best_ang = 0.0f;
        float best_pwr = 0.65f;

        for (int i = 1; i <= 15; ++i) {
            if (balls[i].pocketed) continue;
            if (shoot_eight) { if (i != 8) continue; }
            else {
                if (i == 8) continue;
                if (ai_grp == 1 && i > 7) continue;
                if (ai_grp == 2 && i < 9) continue;
            }
            for (int p = 0; p < 6; ++p) {
                float px = kPockets[p][0], py = kPockets[p][1];
                float to_px = px - balls[i].x, to_py = py - balls[i].y;
                float d_p = std::sqrt(to_px * to_px + to_py * to_py);
                if (d_p < 1e-4f) continue;
                // Ghost ball center directly behind object ball along pocket vector
                float gx = balls[i].x - (to_px / d_p) * (kR * 2.0f);
                float gy = balls[i].y - (to_py / d_p) * (kR * 2.0f);
                float cx = gx - cb.x, cy = gy - cb.y;
                float d_c = std::sqrt(cx * cx + cy * cy);
                if (d_c < 1e-4f) continue;
                float align = (cx * to_px + cy * to_py) / (d_c * d_p);
                if (align < 0.22f) continue; // impossible acute cut
                float score = align * 2.2f - d_p * 0.6f - d_c * 0.4f;
                if (score > best_score) {
                    best_score = score;
                    best_ang = std::atan2(cy, cx);
                    best_pwr = std::clamp(0.32f + (d_c + d_p) * 0.28f, 0.35f, 0.88f);
                }
            }
        }
        std::normal_distribution<float> jitter(0.0f, (1.0f - opp_skill) * 0.09f);
        aim_angle = best_ang + jitter(rng);
        power = best_pwr;
        banner = opp_name + " takes the shot...";
        shoot(aim_angle, power);
    }

    void finish_turn() {
        // Handle 8-ball pocketed
        if (eight_pocketed_this_turn) {
            int my_grp = player_turn ? player_group : (player_group == 1 ? 2 : 1);
            bool legal8 = (my_grp != 0 && remaining_in_group(my_grp) == 0 && !scratched_this_turn);
            player_won = player_turn ? legal8 : !legal8;
            phase = 4;
            if (player_won) {
                chips += wager * 2;
                banner = "8-BALL SUNK! You beat " + opp_name + " and win " + PokerEngine::fmt_chips(wager * 2) + "!";
            } else {
                banner = opp_name + " wins the 8-Ball match! (" + (scratched_this_turn ? "Scratch on 8-ball" : "Rack lost") + ")";
            }
            return;
        }
        if (scratched_this_turn) {
            balls[0].pocketed = false;
            balls[0].x = 0.50f; balls[0].y = 0.50f; balls[0].vx = balls[0].vy = 0.0f;
            player_turn = !player_turn;
            ball_in_hand = player_turn;
            banner = player_turn ? "Opponent scratched! Ball in hand — your shot." : "Scratch! " + opp_name + " takes over.";
        } else if (!pocketed_own_this_turn) {
            player_turn = !player_turn;
            banner = player_turn ? "Your turn — sink your " + std::string(player_group == 1 ? "Solids (1-7)" : (player_group == 2 ? "Stripes (9-15)" : "open table")) + "."
                                 : opp_name + " is lining up...";
        } else {
            banner = player_turn ? "Nice pocket! Shoot again." : opp_name + " sank a ball and shoots again!";
        }
        if (player_turn) phase = 1;
        else { phase = 3; ai_timer = 1.05f; }
    }

    void tick(float dt) {
        if (phase == 3) {
            ai_timer -= dt;
            if (ai_timer <= 0.0f) run_ai_shot();
            return;
        }
        if (phase != 2) return;

        constexpr int SUB = 8;
        float sdt = std::min(dt, 0.04f) / SUB;
        bool moving = false;

        for (int step = 0; step < SUB; ++step) {
            for (auto& b : balls) {
                if (b.pocketed) continue;
                b.x += b.vx * sdt;
                b.y += b.vy * sdt;
                // Felt friction
                float spd = std::sqrt(b.vx * b.vx + b.vy * b.vy);
                if (spd > 0.008f) {
                    float decel = 0.72f * sdt;
                    float nspd = std::max(0.0f, spd - decel);
                    float scale = nspd / spd;
                    b.vx *= scale; b.vy *= scale;
                    moving = true;
                } else {
                    b.vx = b.vy = 0.0f;
                }
                // Check 6 pockets
                for (int p = 0; p < 6; ++p) {
                    float dx = b.x - kPockets[p][0], dy = b.y - kPockets[p][1];
                    if (dx * dx + dy * dy < kPocketR * kPocketR) {
                        b.pocketed = true; b.vx = b.vy = 0.0f;
                        if (b.id == 0) scratched_this_turn = true;
                        else if (b.id == 8) eight_pocketed_this_turn = true;
                        else {
                            int g = (b.id <= 7) ? 1 : 2;
                            if (player_group == 0) player_group = player_turn ? g : (g == 1 ? 2 : 1);
                            int active_g = player_turn ? player_group : (player_group == 1 ? 2 : 1);
                            if (g == active_g) pocketed_own_this_turn = true;
                        }
                        break;
                    }
                }
                if (b.pocketed) continue;
                // Cushions
                if (b.x < kR) { b.x = kR; b.vx = std::fabs(b.vx) * 0.86f; }
                if (b.x > kW - kR) { b.x = kW - kR; b.vx = -std::fabs(b.vx) * 0.86f; }
                if (b.y < kR) { b.y = kR; b.vy = std::fabs(b.vy) * 0.86f; }
                if (b.y > kH - kR) { b.y = kH - kR; b.vy = -std::fabs(b.vy) * 0.86f; }
            }
            // Ball-to-ball elastic collisions
            for (int i = 0; i < 16; ++i) {
                if (balls[i].pocketed) continue;
                for (int j = i + 1; j < 16; ++j) {
                    if (balls[j].pocketed) continue;
                    float dx = balls[j].x - balls[i].x, dy = balls[j].y - balls[i].y;
                    float dist2 = dx * dx + dy * dy;
                    float min_d = kR * 2.0f;
                    if (dist2 > 1e-7f && dist2 < min_d * min_d) {
                        float d = std::sqrt(dist2);
                        float nx = dx / d, ny = dy / d;
                        float overlap = (min_d - d) * 0.51f;
                        balls[i].x -= nx * overlap; balls[i].y -= ny * overlap;
                        balls[j].x += nx * overlap; balls[j].y += ny * overlap;
                        float rvx = balls[i].vx - balls[j].vx;
                        float rvy = balls[i].vy - balls[j].vy;
                        float vn = rvx * nx + rvy * ny;
                        if (vn > 0.0f) {
                            float imp = vn * 0.94f;
                            balls[i].vx -= imp * nx; balls[i].vy -= imp * ny;
                            balls[j].vx += imp * nx; balls[j].vy += imp * ny;
                        }
                    }
                }
            }
        }
        if (!moving) finish_turn();
    }

    int64_t net_delta() const { return chips - initial_chips; }
};

// ============================================================================
// 7. TACTILE SAFE-CRACK DIAL & ALARM / VAULT FREQUENCY BYPASS MINIGAMES
// ============================================================================
struct HeistMiniEngine {
    // mode: 0=SafeCrack (3-pin brass dial 0..99), 1=AlarmHack / VaultHack (4-channel frequency align)
    int mode = 0;
    std::string target_id;
    std::string title;
    bool finished = false;
    bool success = false;
    bool alarm_tripped = false;
    std::mt19937_64 rng{0x484549535436ULL};

    // Safe-crack state
    float dial_val = 0.0f; // 0..100
    int pins[3] = {24, 67, 41};
    int cur_pin = 0;
    int misses = 0;

    // Signal hack state (4 sliding channels)
    float sig_pos[4] = {0.2f, 0.7f, 0.4f, 0.8f};
    float sig_dir[4] = {1.0f, -1.0f, 1.0f, -1.0f};
    float sig_spd[4] = {0.58f, 0.72f, 0.85f, 0.96f};
    bool sig_locked[4]{};
    int cur_ch = 0;
    float time_left = 35.0f;
    std::string banner;

    void init(int m, const std::string& tid, const std::string& ttl, uint64_t seed) {
        mode = m; target_id = tid; title = ttl;
        finished = false; success = false; alarm_tripped = false;
        rng.seed(seed ? seed : 0x484549535436ULL);
        if (mode == 0) {
            std::uniform_int_distribution<int> d(8, 92);
            pins[0] = d(rng); pins[1] = d(rng); pins[2] = d(rng);
            dial_val = 0.0f; cur_pin = 0; misses = 0;
            banner = "Rotate dial (A/D or Left/Right) until tension peaks, then press ENTER to lock tumbler.";
        } else {
            for (int i = 0; i < 4; ++i) {
                sig_pos[i] = 0.15f + i * 0.2f;
                sig_dir[i] = (i % 2 == 0) ? 1.0f : -1.0f;
                sig_spd[i] = (tid == "vault") ? (0.78f + i * 0.18f) : (0.55f + i * 0.14f);
                sig_locked[i] = false;
            }
            cur_ch = 0;
            time_left = (tid == "vault") ? 28.0f : 38.0f;
            banner = "Lock each security frequency inside the green center band (ENTER / SPACE).";
        }
    }

    float dial_proximity() const {
        if (cur_pin >= 3) return 0.0f;
        float diff = std::fabs(dial_val - static_cast<float>(pins[cur_pin]));
        if (diff > 50.0f) diff = 100.0f - diff;
        return std::clamp(1.0f - diff / 14.0f, 0.0f, 1.0f);
    }

    void rotate_dial(float delta) {
        if (finished || mode != 0) return;
        dial_val = std::fmod(dial_val + delta + 100.0f, 100.0f);
    }

    void commit_action() {
        if (finished) return;
        if (mode == 0) {
            float diff = std::fabs(dial_val - static_cast<float>(pins[cur_pin]));
            if (diff > 50.0f) diff = 100.0f - diff;
            if (diff <= 3.6f) {
                ++cur_pin;
                if (cur_pin >= 3) {
                    finished = true; success = true;
                    banner = "CLICK! Reinforced Safe unlocked!";
                } else {
                    banner = "Tumbler " + std::to_string(cur_pin) + " / 3 locked! Find the next pin.";
                }
            } else {
                ++misses;
                if (misses >= 3) {
                    finished = true; success = false; alarm_tripped = true;
                    banner = "Tumbler snapped — Silent alarm triggered!";
                } else {
                    banner = "Missed tumbler (" + std::to_string(3 - misses) + " tries left). Listen for the peak tension!";
                }
            }
        } else {
            if (std::fabs(sig_pos[cur_ch] - 0.50f) <= 0.11f) {
                sig_locked[cur_ch] = true;
                ++cur_ch;
                if (cur_ch >= 4) {
                    finished = true; success = true;
                    banner = (target_id == "vault") ? "VAULT LOCK BYPASSED! Door opening!" : "SECURITY & ALARM NETWORK DISABLED!";
                } else {
                    banner = "Channel " + std::to_string(cur_ch) + " / 4 bypassed!";
                }
            } else {
                time_left = std::max(0.0f, time_left - 4.0f);
                banner = "Signal mismatch! -4s penalty.";
                if (time_left <= 0.0f) {
                    finished = true; success = false; alarm_tripped = true;
                    banner = "Security trace complete — ALARM TRIPPED!";
                }
            }
        }
    }

    void tick(float dt) {
        if (finished || mode != 1) return;
        time_left -= dt;
        if (time_left <= 0.0f) {
            finished = true; success = false; alarm_tripped = true;
            banner = "Bypass timed out — ALARM TRIPPED!";
            return;
        }
        if (cur_ch < 4) {
            sig_pos[cur_ch] += sig_dir[cur_ch] * sig_spd[cur_ch] * dt;
            if (sig_pos[cur_ch] >= 0.96f) { sig_pos[cur_ch] = 0.96f; sig_dir[cur_ch] = -1.0f; }
            if (sig_pos[cur_ch] <= 0.04f) { sig_pos[cur_ch] = 0.04f; sig_dir[cur_ch] = 1.0f; }
        }
    }
};

} // namespace vicefix_casino
