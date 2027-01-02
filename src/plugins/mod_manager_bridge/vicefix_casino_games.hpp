#pragma once
// ViceFix Complete Luxury Casino Minigames Engine Suite (`vicefix_casino_games.hpp`)
//
// Contains self-contained, 60 FPS deterministic C++ game engines for:
//   1. Multi-Deck Casino Blackjack (6-Deck Shoe, Hit, Stand, Double, Split Pairs, Insurance, 3:2 Natural)
//   2. European (37) & American (38: 0 + 00) Roulette (calibrated decelerating wheel + full multi-bet felt)
//   3. 3-Theme Luxury Slot Machines (8-symbol synchronized reel strip: Vice Sunset 777, Leonida Gold 5-Reel,
//      Billionaire Diamond Vault + Progressive Jackpot)
//   4. Vice City Craps (Come-Out / Point ON-OFF puck, Pass/Don't Pass, Field, Place 6/8, Any 7/Craps + tumbling dice)
//   5. Punto Banco Baccarat (true 416-card 8-deck shoe, exact 3rd-card tableau, Bead Road)
//   6. Wagered 8-Ball Pool (16-ball rigid-body billiard physics, cushions, pockets, ball-in-hand & Pool Shark AI)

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
    int64_t total_wagered = 0;
    int64_t current_wager = 100;
    int64_t insurance_bet = 0;

    std::vector<Card> shoe;
    std::mt19937_64 rng{0x424C41434B4AULL};

    std::vector<BjHand> player_hands;
    int active_hand = 0;
    BjHand dealer;
    bool dealer_hole_hidden = true;

    // 0=Betting, 1=PlayerTurn, 2=DealerTurn, 3=Settled, 4=Insurance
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
        insurance_bet = 0;
        active_hand = 0;
        dealer_hole_hidden = true;
        total_wagered = 0;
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
        if (phase != 0 && phase != 3) return;
        if (chips < min_bet) { banner = "Not enough chips — visit the Cashier Cage."; return; }
        int64_t w = std::clamp(current_wager, min_bet, std::min(max_bet, chips));
        current_wager = w;
        chips -= w;
        total_wagered += w;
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

        // Offer the same decision for *every* eligible ace up. Settling a
        // natural first meant insurance could only be bought on losing bets.
        if (dealer.cards[0].rank == 14 && chips >= w / 2) {
            phase = 4;
            return;
        }
        resolve_opening();
    }

    void resolve_opening() {
        if (player_hands[0].is_blackjack || dealer.is_blackjack) {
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

    void decide_insurance(bool accept) {
        if (phase != 4) return;
        if (accept) {
            insurance_bet = player_hands[0].bet / 2;
            chips -= insurance_bet;
            total_wagered += insurance_bet;
        }
        resolve_opening();
    }

    // Leaving is stand on all remaining hands, including split hands.
    // Finish the pending draw before the bridge reads the session ledger.
    void finish_round() {
        if (phase == 4) decide_insurance(false);
        while (phase == 1) stand();
        while (phase == 2) tick(1.f);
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
        total_wagered += h.bet;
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
        total_wagered += h0.bet;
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
        if (phase == 3) return;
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
    int kind = 0;    // 0=Straight(0..36 or 37="00"), 1=Red, 2=Black, 3=Even, 4=Odd, 5=1-18, 6=19-36, 7=1st12, 8=2nd12, 9=3rd12
    int number = 0;  // for Straight Up (37 == "00" on American tables)
    int64_t amount = 0;
};

struct RouletteEngine {
    static constexpr int kEuroOrder[37] = {
        0,32,15,19,4,21,2,25,17,34,6,27,13,36,11,30,8,23,10,5,24,16,33,1,20,14,31,9,22,18,29,7,28,12,35,3,26
    };
    // Exact Las Vegas American 38-pocket order matching `vf_cas_tex_roulette_us` (37 == "00")!
    static constexpr int kAmerOrder[38] = {
        0,28,9,26,30,11,7,20,32,17,5,22,34,15,3,24,36,13,1,37,27,10,25,29,12,8,19,31,18,6,21,33,16,4,23,35,14,2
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
    int64_t total_wagered = 0;
    int64_t chip_denom = 100;

    std::vector<RouletteBet> bets;
    std::vector<RouletteBet> last_bets;
    std::vector<int> history; // last 12 winning numbers (37 == "00")
    std::mt19937_64 rng{0x524F554C4554ULL};

    // Cursor over board: 0..36 = Straight numbers, 37=Red, 38=Black, 39=Even, 40=Odd,
    // 41=1-18, 42=19-36, 43=1st12, 44=2nd12, 45=3rd12, 46="00" (American tables only!)
    int cursor = 37;
    bool spinning = false;
    float spin_t = 0.0f;
    float spin_dur = 3.8f;
    float wheel_angle = 0.0f;
    float ball_angle = 0.0f;
    float ball_radius = 1.0f;
    float launch_wheel = 0.0f;
    float relative_travel = 0.0f;
    int target_num = 0;
    int target_slot = 0;
    int last_win_num = -1;
    int64_t last_payout = 0;
    std::string banner;

    int num_slots() const { return american ? 47 : 46; }

    float pocket_world_angle(int slot) const {
        const float n = american ? 38.0f : 37.0f;
        // Exact inverse of gen_textures.py (-90° + (i+0.5)*360/N CW) mapped onto gen_meshes.py (+Y top-cap CCW)
        return wheel_angle + 1.5707963f - ((static_cast<float>(slot) + 0.5f) / n) * 6.2831853f;
    }

    void init(const std::string& tid, const std::string& lbl, const std::string& tr,
              bool is_am, int64_t mn, int64_t mx, int64_t ch, uint64_t seed) {
        table_id = tid; table_label = lbl; tier = tr; american = is_am;
        min_bet = std::max<int64_t>(10, mn);
        max_bet = std::max(min_bet, mx);
        chips = std::max<int64_t>(0, ch);
        initial_chips = chips;
        total_wagered = 0;
        chip_denom = std::clamp(min_bet * 4, min_bet, max_bet);
        rng.seed(seed ? seed : 0x524F554C4554ULL);
        bets.clear(); last_bets.clear();
        history.clear();
        spin_t = wheel_angle = ball_angle = 0.0f;
        ball_radius = 1.0f;
        spinning = false; last_win_num = -1; last_payout = 0;
        cursor = 37;
        banner = american ? "American Roulette (0 & 00) — Place your chips and Spin."
                          : "European Roulette — Place your chips and Spin.";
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

    void step_cursor(int dir) {
        if (spinning) return;
        // Outside bets, green pockets, then each column of the numbered felt.
        if (dir > 0) {
            if (cursor == 45) cursor = 0;
            else if (american && cursor == 0) cursor = 46;
            else if (cursor == 46) cursor = 1;
            else ++cursor;
        } else {
            if (cursor == 0) cursor = 45;
            else if (american && cursor == 1) cursor = 46;
            else if (cursor == 46) cursor = 0;
            else --cursor;
        }
    }

    void place_bet_at(int slot_idx) {
        if (spinning || slot_idx < 0 || slot_idx >= num_slots()) return;
        int64_t amt = std::min(chip_denom, chips);
        if (amt < min_bet) { banner = "Not enough chips for this stake."; return; }
        int kind = 0;
        int num = 0;
        if (slot_idx == 46 && american) {
            kind = 0; num = 37; // Straight Up "00"!
        } else if (slot_idx <= 36) {
            kind = 0; num = std::clamp(slot_idx, 0, 36);
        } else {
            kind = std::clamp(slot_idx - 36, 1, 9);
            num = 0;
        }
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
        total_wagered += total_bet();
        if (american) {
            std::uniform_int_distribution<int> d(0, 37);
            target_slot = d(rng);
            target_num = kAmerOrder[target_slot];
        } else {
            std::uniform_int_distribution<int> d(0, 36);
            target_slot = d(rng);
            target_num = kEuroOrder[target_slot];
        }
        spinning = true;
        spin_t = 0.0f;
        // Plan the path relative to the moving rotor. The ball starts at
        // its last azimuth and brakes into the chosen pocket without a cut.
        constexpr float turn = 6.283185307f;
        launch_wheel = std::fmod(wheel_angle, turn);
        wheel_angle = launch_wheel;
        float offset = std::fmod(ball_angle - pocket_world_angle(target_slot), turn);
        relative_travel = 3.0f * turn + (offset < 0.0f ? offset + turn : offset);
        ball_radius = 1.0f;
        banner = "No more bets! Ball is spinning...";
    }

    void settle() {
        spinning = false;
        last_win_num = target_num;
        ball_angle = pocket_world_angle(target_slot);
        ball_radius = 0.68f;
        history.insert(history.begin(), target_num);
        if (history.size() > 12) history.pop_back();

        int64_t pay = 0;
        bool is_green = (target_num == 0 || target_num == 37);
        bool red = (!is_green) && is_red(target_num);
        for (const auto& b : bets) {
            if (b.kind == 0 && b.number == target_num) pay += b.amount * 36;
            else if (b.kind == 1 && !is_green && red) pay += b.amount * 2;
            else if (b.kind == 2 && !is_green && !red) pay += b.amount * 2;
            else if (b.kind == 3 && !is_green && (target_num % 2 == 0)) pay += b.amount * 2;
            else if (b.kind == 4 && !is_green && (target_num % 2 == 1)) pay += b.amount * 2;
            else if (b.kind == 5 && !is_green && target_num >= 1 && target_num <= 18) pay += b.amount * 2;
            else if (b.kind == 6 && !is_green && target_num >= 19 && target_num <= 36) pay += b.amount * 2;
            else if (b.kind == 7 && !is_green && target_num >= 1 && target_num <= 12) pay += b.amount * 3;
            else if (b.kind == 8 && !is_green && target_num >= 13 && target_num <= 24) pay += b.amount * 3;
            else if (b.kind == 9 && !is_green && target_num >= 25 && target_num <= 36) pay += b.amount * 3;
        }
        chips += pay;
        last_payout = pay;
        bets.clear();
        const std::string num_s = (target_num == 37) ? "00" : std::to_string(target_num);
        const char* col = is_green ? "GREEN" : (red ? "RED" : "BLACK");
        if (pay > 0) banner = "Landed " + num_s + " " + col + " — YOU WIN " + PokerEngine::fmt_chips(pay) + "!";
        else banner = "Landed " + num_s + " " + col + " — House takes the board.";
    }

    void finish_if_spinning() {
        if (spinning) settle();
    }

    void tick(float dt) {
        if (!spinning) {
            wheel_angle += dt * 0.28f;
            if (last_win_num >= 0) {
                ball_angle = pocket_world_angle(target_slot);
                ball_radius = 0.68f;
            }
            return;
        }
        spin_t += dt;
        float u = std::clamp(spin_t / spin_dur, 0.0f, 1.0f);
        const float v = 1.0f - u;
        // Integrate rotor speed analytically so a dropped frame cannot
        // change the landing. Ball rolls against the wheel, then rattles
        // between the two dividers of one pocket before coming to rest.
        wheel_angle = launch_wheel + spin_dur * 2.6f *
            (0.15f * u + 0.2125f * (1.0f - v*v*v*v));
        const float pocket = pocket_world_angle(target_slot);
        const float coast = std::max(0.0f, 1.0f - u / 0.80f);
        const float drop = std::clamp((u - 0.52f) / 0.36f, 0.0f, 1.0f);
        const float bounce = std::max(0.0f, (u - 0.80f) * 5.0f);
        const float envelope = (1.0f - bounce) * (1.0f - bounce);
        ball_angle = pocket + relative_travel * coast * coast
            + 0.065f * std::sin(bounce * 21.0f) * envelope;
        ball_radius = 1.0f - 0.32f * drop * drop * (3.0f - 2.0f * drop)
            + 0.036f * std::abs(std::sin(bounce * 16.0f)) * envelope;
        if (spin_t >= spin_dur) settle();
    }

    int64_t net_delta() const { return chips - initial_chips; }
};

// ============================================================================
// 3. 3-THEME LUXURY SLOT MACHINES (8-Symbol Synchronized Strip + Progressive Jackpot!)
// ============================================================================
struct SlotsEngine {
    std::string table_id, table_label, theme;
    int num_reels = 3;
    int64_t min_bet = 10, max_bet = 5000;
    int64_t bet = 100;
    int64_t chips = 5000, initial_chips = 5000;
    int64_t total_wagered = 0;
    int64_t jackpot_pool = 1250000;
    bool hit_jackpot = false;

    // EXACT 1:1 8-symbol reel order matching `tools/casino_assets/gen_textures.py`:
    //   0=CHERRY, 1=PALM, 2=BAR, 3=BELL, 4=DIAMOND, 5=CROWN, 6=777 (Jackpot!), 7=WILD!
    int reels[5] = {6, 5, 6, 4, 6};
    int target_reels[5] = {6, 5, 6, 4, 6};
    int launch_reels[5]{};
    float reel_stop_t[5]{};
    float spin_elapsed = 0.0f;
    float lever_anim = 0.0f;
    bool spinning = false;
    int free_spins = 0;
    int64_t last_win = 0;
    std::string banner;
    std::mt19937_64 rng{0x534C4F545337ULL};

    static const char* symbol_name(int s) {
        static constexpr const char* kN[8] = {"CHERRY", "PALM", "BAR", "BELL", "DIAMOND", "CROWN", "777", "WILD"};
        return kN[std::clamp(s, 0, 7)];
    }

    void init(const std::string& tid, const std::string& lbl, const std::string& th,
              int64_t mn, int64_t mx, int64_t ch, int64_t jp, uint64_t seed) {
        table_id = tid; table_label = lbl; theme = th;
        num_reels = (th == "leonida_gold") ? 5 : 3;
        min_bet = std::max<int64_t>(10, mn);
        max_bet = std::max(min_bet, mx);
        chips = std::max<int64_t>(0, ch);
        initial_chips = chips;
        total_wagered = 0;
        jackpot_pool = std::max<int64_t>(1250000, jp);
        bet = std::clamp(min_bet * 5, min_bet, std::min(max_bet, std::max(min_bet, chips)));
        rng.seed(seed ? seed : 0x534C4F545337ULL);
        spinning = false; free_spins = 0; last_win = 0; hit_jackpot = false; lever_anim = 0.0f;
        banner = "Pull the lever — Triple 777 wins the Progressive Jackpot!";
    }

    void adjust_bet(int dir) {
        // A bonus sequence uses the original stake, even if the balance
        // fell below it after the qualifying spin.
        if (spinning || free_spins > 0) return;
        int64_t step = (bet < min_bet * 10) ? min_bet : (bet / 5);
        step = std::max(min_bet, (step / min_bet) * min_bet);
        bet = std::clamp(bet + dir * step, min_bet, std::min(max_bet, std::max(min_bet, chips)));
    }

    // Positive pitch centres strip band s at (s + .5) * 45 degrees.
    // Choose complete turns before launch, then integrate a trapezoidal
    // velocity profile with zero speed on both ends of each drum's travel.
    float drum_degrees(int i) const {
        if (!spinning || i >= num_reels) return (reels[i] + 0.5f) * 45.0f;
        const float duration = reel_stop_t[i];
        if (spin_elapsed >= duration) return (target_reels[i] + 0.5f) * 45.0f;
        constexpr float accel = 0.13f, brake = 0.28f;
        const float travel_time = duration - (accel + brake) * 0.5f;
        const float offset = ((target_reels[i] - launch_reels[i] + 8) % 8) * 45.0f;
        const float turns = std::max(1.0f, std::round((travel_time * 900.0f - offset) / 360.0f));
        const float left = duration - spin_elapsed;
        const float area = spin_elapsed < accel ? spin_elapsed * spin_elapsed / (2 * accel) :
            left < brake ? travel_time - left * left / (2 * brake) : spin_elapsed - accel * .5f;
        const float deg = (launch_reels[i] + .5f) * 45.0f + (turns * 360.0f + offset) * (area / travel_time);
        return std::fmod(deg, 360.0f);
    }

    int roll_weighted_symbol() {
        // Draw from the eight symbols in the physical reel strip.
        std::uniform_int_distribution<int> d(0, 99);
        int v = d(rng);
        if (v < 22) return 0; // Cherry
        if (v < 42) return 1; // Palm
        if (v < 59) return 2; // Bar
        if (v < 74) return 3; // Bell
        if (v < 85) return 4; // Diamond
        if (v < 92) return 5; // Crown
        if (v < 97) return 6; // 777 (Jackpot!)
        return 7;             // WILD (Substitutes!)
    }

    void spin() {
        if (spinning) return;
        bool using_free = (free_spins > 0);
        if (!using_free) {
            if (chips < bet) { banner = "Not enough chips — lower your bet or visit the Cashier."; return; }
            chips -= bet;
            total_wagered += bet;
            jackpot_pool += std::max<int64_t>(25, bet / 20);
        } else {
            --free_spins;
        }
        // hit_jackpot is a session achievement, committed on leaving.
        last_win = 0;
        lever_anim = 1.0f;
        for (int i = 0; i < num_reels; ++i) {
            launch_reels[i] = reels[i];
            target_reels[i] = roll_weighted_symbol();
            reel_stop_t[i] = 0.72f + i * 0.30f;
        }
        spin_elapsed = 0.0f;
        spinning = true;
        banner = using_free ? "FREE BONUS SPIN! Good luck!" : "Reels spinning...";
    }

    void evaluate() {
        spinning = false;
        int64_t win = 0;
        if (num_reels == 3) {
            int r0 = reels[0], r1 = reels[1], r2 = reels[2];
            int wilds = (r0 == 7) + (r1 == 7) + (r2 == 7);
            if (wilds == 3) {
                win = bet * 250;
                banner = "TRIPLE WILD! YOU WIN " + PokerEngine::fmt_chips(win) + "!";
            } else {
                // Check exact triple (or triple with WILD substituting for non-777 symbols)
                int non_wild = -1;
                bool all_match_non7 = true;
                for (int r : {r0, r1, r2}) {
                    if (r == 7) continue;
                    if (non_wild < 0) non_wild = r;
                    else if (non_wild != r) all_match_non7 = false;
                }
                if (r0 == 6 && r1 == 6 && r2 == 6) {
                    hit_jackpot = true;
                    win = jackpot_pool;
                    jackpot_pool = 1250000;
                    banner = "MEGA VICE JACKPOT!! +" + PokerEngine::fmt_chips(win) + "!!";
                } else if (all_match_non7 && non_wild >= 0 && non_wild != 6) {
                    static constexpr int64_t kMult[8] = {8, 12, 20, 35, 75, 150, 200, 250};
                    win = bet * kMult[non_wild];
                    banner = std::string("TRIPLE ") + symbol_name(non_wild) + "! YOU WIN " + PokerEngine::fmt_chips(win) + "!";
                } else if (r0 == r1 || r1 == r2 || r0 == r2 || wilds > 0) {
                    int sym = (r0 == r1 && r0 != 7) ? r0 : ((r1 == r2 && r1 != 7) ? r1 : ((r0 == r2 && r0 != 7) ? r0 : std::max({r0 == 7 ? -1 : r0, r1 == 7 ? -1 : r1, r2 == 7 ? -1 : r2})));
                    if (wilds > 0 && sym >= 4) { win = bet * 5; banner = std::string("WILD ") + symbol_name(sym) + " — +" + PokerEngine::fmt_chips(win); }
                    else if (sym >= 4) { win = bet * 3; banner = std::string("DOUBLE ") + symbol_name(sym) + " — +" + PokerEngine::fmt_chips(win); }
                    else if (sym == 0 || wilds > 0) { win = bet * 2; banner = "BONUS MATCH — +" + PokerEngine::fmt_chips(win); }
                    else { banner = "So close — spin again!"; }
                } else if (r0 == 0 || r1 == 0 || r2 == 0) {
                    win = bet;
                    banner = "Cherry scatter — Stake returned!";
                } else {
                    banner = "No payline hit — try again!";
                }
            }
        } else {
            // 5-Reel Leonida Gold Megaways (8-symbol synchronized + WILD substitution + Crown Free Spins!)
            int cnt[8]{};
            for (int i = 0; i < 5; ++i) cnt[std::clamp(reels[i], 0, 7)]++;
            int wilds = cnt[7];
            const bool bonus = cnt[5] + wilds >= 3 && cnt[5] >= 2;
            if (bonus) free_spins += 3;
            if (cnt[6] >= 4) {
                hit_jackpot = true;
                win = jackpot_pool;
                jackpot_pool = 1250000;
                banner = "LEONIDA GOLD MEGA JACKPOT!! +" + PokerEngine::fmt_chips(win) + "!!";
            } else {
                int best_sym = 0, best_cnt = 0;
                for (int s = 6; s >= 0; --s) {
                    int eff = cnt[s] + (s == 6 ? 0 : wilds);
                    if (eff > best_cnt) { best_cnt = eff; best_sym = s; }
                }
                if (wilds >= 4) { best_sym = 7; best_cnt = wilds; }
                if (best_cnt >= 3) {
                    int64_t mult = (best_cnt >= 5) ? 120 : (best_cnt == 4 ? 25 : 4);
                    win = bet * mult * (1 + best_sym / 2);
                    banner = std::to_string(best_cnt) + "x " + symbol_name(best_sym) + "! WIN " + PokerEngine::fmt_chips(win) +
                             (bonus ? " + 3 FREE SPINS!" : "!");
                } else if (cnt[0] >= 2 || cnt[4] >= 2 || wilds >= 1) {
                    win = (bet * 3) / 2;
                    banner = "Bonus line hit — +" + PokerEngine::fmt_chips(win);
                } else {
                    banner = "Spin again for Leonida Gold!";
                }
            }
        }
        last_win = win;
        chips += win;
    }

    void finish_if_spinning() {
        if (spinning) {
            for (int i = 0; i < num_reels; ++i) reels[i] = target_reels[i];
            evaluate();
        }
    }

    void tick(float dt) {
        if (lever_anim > 0.0f) lever_anim = std::max(0.0f, lever_anim - dt * 2.5f);
        if (!spinning) return;
        spin_elapsed += dt;
        bool all_stopped = true;
        for (int i = 0; i < num_reels; ++i) {
            if (spin_elapsed < reel_stop_t[i]) {
                all_stopped = false;
                reels[i] = static_cast<int>(drum_degrees(i) / 45.0f) % 8;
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
    int64_t total_wagered = 0;
    int64_t denom = 100;

    // 0=Pass, 1=DontPass, 2=Field, 3=Place6, 4=Place8, 5=Any7, 6=AnyCraps
    int64_t bets[7]{};
    int cursor = 0;
    int point = 0; // 0 = Come-Out (OFF), else 4/5/6/8/9/10 (ON)
    int d1 = 4, d2 = 3, from1 = 4, from2 = 3;
    int side = -1;
    bool inspecting = false;
    int64_t fresh[7]{}; // chips awaiting their first working roll
    bool rolling = false;
    float roll_t = 0.0f;
    std::string banner;
    std::mt19937_64 rng{0x435241505336ULL};

    void init(const std::string& tid, const std::string& lbl, const std::string& tr,
              int64_t mn, int64_t mx, int64_t ch, uint64_t seed) {
        table_id = tid; table_label = lbl; tier = tr;
        min_bet = std::max<int64_t>(25, mn); max_bet = std::max(min_bet, mx);
        chips = std::max<int64_t>(0, ch); initial_chips = chips;
        total_wagered = 0;
        denom = std::clamp(min_bet * 4, min_bet, max_bet);
        for (auto& b : bets) b = 0;
        for (auto& b : fresh) b = 0;
        point = 0; rolling = inspecting = false; cursor = 0;
        roll_t = 0; side = -1; d1 = from1 = 4; d2 = from2 = 3;
        rng.seed(seed ? seed : 0x435241505336ULL);
        banner = "Come-Out Roll — Place bets on Pass Line, Field, or Place 6/8 and Roll Dice!";
    }

    int64_t on_felt() const {
        int64_t total = 0;
        for (auto b : bets) total += b;
        return total;
    }

    bool contracted() const { return point && (bets[0] || bets[1]); }

    void step_cursor(int dir) {
        if (rolling) return;
        const int first = point ? 2 : 0;
        const int n = 7 - first;
        cursor = first + (cursor - first + n + (dir < 0 ? -1 : 1)) % n;
    }

    int64_t quote(int idx) const {
        if (rolling || idx < (point ? 2 : 0) || idx >= 7) return 0;
        const auto room = std::min(chips, max_bet - on_felt());
        auto amount = std::min(denom, room);
        // Never short-pay the advertised 7:6. Prefer the next multiple
        // when rounding down would drop us below the table minimum.
        if (idx == 3 || idx == 4) {
            amount -= amount % 6;
            if (amount < min_bet && amount + 6 <= room) amount += 6;
        }
        return amount >= min_bet ? amount : 0;
    }

    void add_bet(int idx) {
        const auto a = quote(idx);
        if (!a) return;
        chips -= a; bets[idx] += a; fresh[idx] += a;
    }

    void clear_bets() {
        if (rolling) return;
        for (int i = point ? 2 : 0; i < 7; ++i) {
            chips += bets[i];
            bets[i] = fresh[i] = 0;
        }
    }

    void on_session_close() {
        if (rolling) settle_roll();
        clear_bets();
        // Finish a locked line with the same throws as a player staying
        // at the table. All removable stakes have already been returned.
        while (contracted()) { roll_dice(); settle_roll(); }
    }

    bool can_roll() const { return !rolling && (point || on_felt()); }

    void roll_dice() {
        if (!can_roll()) return;
        for (int i = 0; i < 7; ++i) {
            if (!point && (i == 3 || i == 4)) continue; // place bets are off on come-out
            total_wagered += fresh[i];
            fresh[i] = 0;
        }
        std::uniform_int_distribution<int> die(1, 6);
        from1 = d1; from2 = d2; side = -side;
        d1 = die(rng); d2 = die(rng);
        inspecting = false;
        rolling = true; roll_t = 0.0f;
        banner = "Shooter throws the dice...";
    }

    void settle_roll() {
        if (!rolling) return;
        rolling = false;
        roll_t = 1.15f;
        const int previous_point = point;
        const int sum = d1 + d2;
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
        if (point && bets[3] > 0 && sum == 6) { won += bets[3] + (bets[3] * 7) / 6; bets[3] = 0; }
        if (point && bets[4] > 0 && sum == 8) { won += bets[4] + (bets[4] * 7) / 6; bets[4] = 0; }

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
        if (point && cursor < 2) cursor = 2;
        if (previous_point && !point) cursor = 0;
        chips += won;
        if (won > 0) banner += "  (+" + PokerEngine::fmt_chips(won) + ")";
    }

    void tick(float dt) {
        if (!rolling) return;
        roll_t += dt;
        if (roll_t >= 1.15f) settle_roll();
    }

    int64_t net_delta() const { return chips - initial_chips; }
};

// ============================================================================
// 5. PUNTO BANCO BACCARAT (True 416-Card 8-Deck Shoe & Exact 3rd-Card Tableau)
// ============================================================================
struct BaccaratEngine {
    std::string table_id, table_label, tier;
    int64_t min_bet = 100, max_bet = 10000000;
    int64_t chips = 5000, initial_chips = 5000;
    int64_t total_wagered = 0;
    int64_t denom = 1000;

    int64_t bet_player = 0, bet_banker = 0, bet_tie = 0;
    int cursor = 0; // 0=Player, 1=Banker, 2=Tie
    std::vector<Card> shoe;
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

    void refill_shoe() {
        shoe.clear();
        shoe.reserve(52 * 8);
        for (int d = 0; d < 8; ++d)
            for (int s = 0; s < 4; ++s)
                for (int r = 2; r <= 14; ++r)
                    shoe.push_back({r, s});
        std::shuffle(shoe.begin(), shoe.end(), rng);
    }

    Card draw() {
        Card c = shoe.back();
        shoe.pop_back();
        return c;
    }

    void init(const std::string& tid, const std::string& lbl, const std::string& tr,
              int64_t mn, int64_t mx, int64_t ch, uint64_t seed) {
        table_id = tid; table_label = lbl; tier = tr;
        min_bet = std::max<int64_t>(50, mn); max_bet = std::max(min_bet, mx);
        chips = std::max<int64_t>(0, ch); initial_chips = chips;
        total_wagered = 0;
        denom = std::clamp(min_bet * 5, min_bet, max_bet);
        bet_player = bet_banker = bet_tie = 0;
        p_cards.clear(); b_cards.clear();
        road.clear();
        dealing = false; deal_t = 0;
        rng.seed(seed ? seed : 0x424143434152ULL);
        refill_shoe();
        banner = "Punto Banco — Back Player (1:1), Banker (0.95:1), or Tie (8:1).";
    }

    int64_t quote() const {
        return std::min({denom, chips, max_bet - bet_player - bet_banker - bet_tie});
    }

    void add_bet(int side) {
        if (dealing || side < 0 || side > 2) return;
        const auto a = quote();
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

    void finish_if_dealing() {
        if (dealing) settle();
    }

    void deal() {
        if (dealing) return;
        int64_t tot = bet_player + bet_banker + bet_tie;
        if (tot <= 0) { banner = "Place chips on Player, Banker, or Tie first!"; return; }
        total_wagered += tot;
        // Cut between coups only. The two opening passes alternate
        // Player and Banker in the same order as the physical deal.
        if (shoe.size() < 52) refill_shoe();
        p_cards.clear(); b_cards.clear();
        for (int pass = 0; pass < 2; ++pass) {
            p_cards.push_back(draw());
            b_cards.push_back(draw());
        }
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
        if (!dealing) return;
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
        // Allow the last card to turn fully before collecting chips.
        if (deal_t >= .52f + .44f * float(p_cards.size() + b_cards.size())) settle();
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
    float pocket_x = 0.0f, pocket_y = 0.0f;
    float pocket_drop = 0.0f; // 0.0 = lip -> 1.0 = dropped smoothly into ball return!
};

struct PoolAimPreview {
    float gx = 0.5f, gy = 0.5f;   // ghost cue-ball impact center
    int hit_id = -1;              // 1..15 object ball hit, or -1 for cushion bank
    float ox = 0.5f, oy = 0.5f;   // start of post-impact guide (object ball or rail contact)
    float tx = 0.5f, ty = 0.5f;   // end of post-impact deflection / bank guide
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
    int64_t total_wagered = 0;
    float opp_skill = 0.78f;

    std::array<PoolBall, 16> balls{};
    // phase: 0=WagerSelect, 1=PlayerAim, 2=Simulating, 3=AiThink, 4=MatchEnd
    int phase = 0;
    bool player_turn = true;
    int player_group = 0; // 0=Open, 1=Solids(1..7), 2=Stripes(9..15)
    bool ball_in_hand = false;
    float aim_angle = 0.0f;
    float power = 0.65f;
    float spin_y = 0.0f; // -1.0=Draw/Backspin, 0.0=Center, +1.0=Follow/Topspin
    bool cue_spin_applied = false;
    float shot_dx = 1.0f, shot_dy = 0.0f;
    float strike_anim = 0.0f; // 1.0 -> 0.0 physical forward cue strike thrust!
    bool charging = false;
    float ai_timer = 0.0f;
    bool pocketed_own_this_turn = false;
    bool scratched_this_turn = false;
    bool eight_pocketed_this_turn = false;
    bool player_won = false;
    std::string banner;
    std::mt19937_64 rng{0x504F4F4C3842ULL};

    bool any_pocket_dropping() const {
        for (const auto& b : balls) {
            if (b.pocketed && b.pocket_drop < 0.999f) return true;
        }
        return false;
    }

    PoolAimPreview compute_aim_preview() const {
        PoolAimPreview out{};
        const auto& cb = balls[0];
        float dx = std::cos(aim_angle);
        float dy = std::sin(aim_angle);

        // 1. Earliest cushion rail contact for cue-ball center
        float t_rail = 4.0f;
        bool hit_x_rail = false;
        if (dx > 1e-5f) {
            float tx = (kW - kR - cb.x) / dx;
            if (tx > 0.0f && tx < t_rail) { t_rail = tx; hit_x_rail = true; }
        } else if (dx < -1e-5f) {
            float tx = (kR - cb.x) / dx;
            if (tx > 0.0f && tx < t_rail) { t_rail = tx; hit_x_rail = true; }
        }
        if (dy > 1e-5f) {
            float ty = (kH - kR - cb.y) / dy;
            if (ty > 0.0f && ty < t_rail) { t_rail = ty; hit_x_rail = false; }
        } else if (dy < -1e-5f) {
            float ty = (kR - cb.y) / dy;
            if (ty > 0.0f && ty < t_rail) { t_rail = ty; hit_x_rail = false; }
        }

        // 2. Earliest sphere-ray contact against all unpocketed object balls (radius = 2*kR)
        float t_best = t_rail;
        int hit_id = -1;
        const float r_sum = kR * 2.0f;
        const float r_sum2 = r_sum * r_sum;
        for (int i = 1; i < 16; ++i) {
            if (balls[i].pocketed) continue;
            float ocx = balls[i].x - cb.x;
            float ocy = balls[i].y - cb.y;
            float proj = ocx * dx + ocy * dy;
            if (proj <= 0.0f) continue;
            float perp2 = (ocx * ocx + ocy * ocy) - proj * proj;
            if (perp2 >= r_sum2) continue;
            float thc = std::sqrt(std::max(0.0f, r_sum2 - perp2));
            float t_hit = proj - thc;
            if (t_hit > 0.002f && t_hit < t_best) {
                t_best = t_hit;
                hit_id = i;
            }
        }

        out.gx = std::clamp(cb.x + dx * t_best, kR, kW - kR);
        out.gy = std::clamp(cb.y + dy * t_best, kR, kH - kR);
        out.hit_id = hit_id;

        if (hit_id > 0) {
            const auto& ob = balls[hit_id];
            float nx = ob.x - out.gx;
            float ny = ob.y - out.gy;
            float nl = std::sqrt(nx * nx + ny * ny);
            if (nl > 1e-5f) { nx /= nl; ny /= nl; }
            out.ox = ob.x;
            out.oy = ob.y;
            float seg = 0.50f;
            if (nx > 1e-5f) seg = std::min(seg, (kW - kR - ob.x) / nx);
            else if (nx < -1e-5f) seg = std::min(seg, (kR - ob.x) / nx);
            if (ny > 1e-5f) seg = std::min(seg, (kH - kR - ob.y) / ny);
            else if (ny < -1e-5f) seg = std::min(seg, (kR - ob.y) / ny);
            seg = std::clamp(seg, 0.08f, 0.50f);
            out.tx = std::clamp(ob.x + nx * seg, kR, kW - kR);
            out.ty = std::clamp(ob.y + ny * seg, kR, kH - kR);
        } else {
            // Bank reflection preview off cushion
            float rx = hit_x_rail ? -dx : dx;
            float ry = hit_x_rail ? dy : -dy;
            out.ox = out.gx;
            out.oy = out.gy;
            float seg = 0.36f;
            if (rx > 1e-5f) seg = std::min(seg, (kW - kR - out.gx) / rx);
            else if (rx < -1e-5f) seg = std::min(seg, (kR - out.gx) / rx);
            if (ry > 1e-5f) seg = std::min(seg, (kH - kR - out.gy) / ry);
            else if (ry < -1e-5f) seg = std::min(seg, (kR - out.gy) / ry);
            seg = std::clamp(seg, 0.06f, 0.36f);
            out.tx = std::clamp(out.gx + rx * seg, kR, kW - kR);
            out.ty = std::clamp(out.gy + ry * seg, kR, kH - kR);
        }
        return out;
    }

    void init(const std::string& tid, const std::string& opp, float skill,
              int64_t mn, int64_t mx, int64_t ch, uint64_t seed) {
        table_id = tid;
        if (!opp.empty()) opp_name = opp;
        opp_skill = std::clamp(skill, 0.55f, 0.95f);
        min_bet = std::max<int64_t>(250, mn);
        max_bet = std::max(min_bet, mx);
        chips = std::max<int64_t>(0, ch);
        initial_chips = chips;
        total_wagered = 0;
        wager = std::clamp<int64_t>(2500, min_bet, std::min(max_bet, std::max(min_bet, chips)));
        rng.seed(seed ? seed : 0x504F4F4C3842ULL);
        rack_balls();
        phase = 0;
        strike_anim = 0.0f;
        banner = "Set your match wager against " + opp_name + " and break the rack!";
    }

    void move_cue_ball(float dx, float dy) {
        if (!ball_in_hand || phase != 1 || !player_turn) return;
        float nx = std::clamp(balls[0].x + dx, kR * 1.6f, kW - kR * 1.6f);
        float ny = std::clamp(balls[0].y + dy, kR * 1.6f, kH - kR * 1.6f);
        // Reject overlaps with any live object ball
        for (int i = 1; i < 16; ++i) {
            if (balls[i].pocketed) continue;
            float ox = nx - balls[i].x, oy = ny - balls[i].y;
            if (ox * ox + oy * oy < (kR * 2.15f) * (kR * 2.15f)) return;
        }
        balls[0].x = nx;
        balls[0].y = ny;
    }

    void rack_balls() {
        for (int i = 0; i < 16; ++i) { balls[i] = {i, 0, 0, 0, 0, false, 0.0f, 0.0f, 0.0f}; }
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
        spin_y = 0.0f;
        cue_spin_applied = false;
    }

    void start_match() {
        if (chips < wager) { banner = "Not enough chips for this wager."; return; }
        chips -= wager;
        total_wagered += wager;
        rack_balls();
        phase = 1;
        banner = "Your break! Aim and strike the cue ball.";
    }

    void shoot(float angle, float pwr) {
        float spd = 0.55f + std::clamp(pwr, 0.08f, 1.0f) * 2.35f;
        shot_dx = std::cos(angle);
        shot_dy = std::sin(angle);
        balls[0].vx = shot_dx * spd;
        balls[0].vy = shot_dy * spd;
        ball_in_hand = false;
        cue_spin_applied = false;
        strike_anim = 1.0f;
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
            balls[0].pocket_drop = 0.0f;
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
        if (strike_anim > 0.0f) strike_anim = std::max(0.0f, strike_anim - dt * 4.5f);
        // Smooth pocket-drop descent animation for all pocketed balls (`CA-08`)
        for (auto& b : balls) {
            if (b.pocketed && b.pocket_drop < 1.0f) {
                b.pocket_drop = std::min(1.0f, b.pocket_drop + dt * 2.4f);
            }
        }
        if (phase == 3) {
            ai_timer -= dt;
            if (ai_timer <= 0.0f) {
                spin_y = 0.0f;
                run_ai_shot();
            }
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
                        b.pocketed = true;
                        b.pocket_x = kPockets[p][0];
                        b.pocket_y = kPockets[p][1];
                        b.pocket_drop = 0.02f;
                        b.vx = b.vy = 0.0f;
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
            // Ball-to-ball elastic collisions (+ authentic cue-ball Follow/Draw English!)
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
                            if (i == 0 && !cue_spin_applied && std::fabs(spin_y) > 0.05f) {
                                cue_spin_applied = true;
                                float sp_imp = spin_y * vn * 0.42f;
                                balls[0].vx += shot_dx * sp_imp;
                                balls[0].vy += shot_dy * sp_imp;
                            }
                        }
                    }
                }
            }
        }
        if (!moving && !any_pocket_dropping()) finish_turn();
    }

    int64_t net_delta() const { return chips - initial_chips; }
};

} // namespace vicefix_casino
