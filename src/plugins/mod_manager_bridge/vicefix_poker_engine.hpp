#pragma once
// ViceFix RDR2-Grade No-Limit Texas Hold'em Poker Engine & Billionaire AI
// (`vicefix_poker_engine.hpp`)
//
// Features:
//   * True 52-card Fisher-Yates deck + exact 7-card hand evaluator (Royal Flush down to High Card
//     with exact tie-breaking kickers and Wheel A-2-3-4-5 detection)
//   * Full No-Limit Hold'em rules: Dealer button rotation, Small/Big Blinds, heads-up blind rule,
//     Pre-Flop / Flop / Turn / River / Showdown, exact multi-way All-In Side-Pot splitting
//   * Multi-personality AI (Chen pre-flop formula + post-flop hand strength + flush/straight draw
//     equity + pot odds + SPR + bluffing, slow-playing, check-raising, and Billionaire $100M+ shoves)
//   * RDR2-style hole card peeking, observable character tells, animated thinking pacing, skip-to-end
//     after fold, and structured 3D NPC reaction callbacks to Luau!

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <random>
#include <string>
#include <vector>

namespace vicefix_casino {

// Card representation: rank 2..14 (14 = Ace), suit 0..3 (0=Spades, 1=Hearts, 2=Diamonds, 3=Clubs)
struct Card {
    int rank = 0; // 2..14
    int suit = 0; // 0..3
    bool valid() const { return rank >= 2 && rank <= 14 && suit >= 0 && suit <= 3; }
    std::string short_label() const {
        static constexpr const char* kR[] = {"","","2","3","4","5","6","7","8","9","10","J","Q","K","A"};
        static constexpr const char* kS[] = {"S","H","D","C"};
        if (!valid()) return "??";
        return std::string(kR[rank]) + kS[suit];
    }
};

struct Deck {
    std::array<Card, 52> cards{};
    int cursor = 0;
    std::mt19937_64 rng{0x56494345464958ULL};

    void seed(uint64_t s) { rng.seed(s ? s : 0x56494345464958ULL); }

    void reset_and_shuffle() {
        int idx = 0;
        for (int s = 0; s < 4; ++s) {
            for (int r = 2; r <= 14; ++r) {
                cards[idx++] = {r, s};
            }
        }
        for (int i = 51; i > 0; --i) {
            std::uniform_int_distribution<int> dist(0, i);
            std::swap(cards[i], cards[dist(rng)]);
        }
        cursor = 0;
    }

    Card deal() {
        if (cursor >= 52) reset_and_shuffle();
        return cards[cursor++];
    }
};

enum class HandCat : int {
    HighCard      = 0,
    OnePair       = 1,
    TwoPair       = 2,
    ThreeOfAKind  = 3,
    Straight      = 4,
    Flush         = 5,
    FullHouse     = 6,
    FourOfAKind   = 7,
    StraightFlush = 8,
    RoyalFlush    = 9
};

struct EvalResult {
    uint32_t score = 0;
    HandCat cat = HandCat::HighCard;
    int primary = 0;
    int secondary = 0;
    std::string label;
};

inline const char* rank_plural(int r) {
    switch (r) {
        case 14: return "Aces"; case 13: return "Kings"; case 12: return "Queens";
        case 11: return "Jacks"; case 10: return "Tens"; case 9: return "Nines";
        case 8: return "Eights"; case 7: return "Sevens"; case 6: return "Sixes";
        case 5: return "Fives"; case 4: return "Fours"; case 3: return "Threes";
        case 2: return "Twos"; default: return "Cards";
    }
}

inline const char* rank_singular(int r) {
    switch (r) {
        case 14: return "Ace"; case 13: return "King"; case 12: return "Queen";
        case 11: return "Jack"; case 10: return "Ten"; case 9: return "Nine";
        case 8: return "Eight"; case 7: return "Seven"; case 6: return "Six";
        case 5: return "Five"; case 4: return "Four"; case 3: return "Three";
        case 2: return "Two"; default: return "Card";
    }
}

inline uint32_t pack_score(HandCat cat, int a, int b = 0, int c = 0, int d = 0, int e = 0) {
    return (static_cast<uint32_t>(cat) << 20) |
           (static_cast<uint32_t>(a & 0xF) << 16) |
           (static_cast<uint32_t>(b & 0xF) << 12) |
           (static_cast<uint32_t>(c & 0xF) << 8) |
           (static_cast<uint32_t>(d & 0xF) << 4) |
           static_cast<uint32_t>(e & 0xF);
}

inline int straight_high_from_mask(uint32_t mask) {
    // Bit r is set if rank r (2..14) exists; also mirror Ace (14) to bit 1 for A-2-3-4-5 wheel!
    if (mask & (1u << 14)) mask |= (1u << 1);
    for (int hi = 14; hi >= 5; --hi) {
        uint32_t need = 0x1Fu << (hi - 4);
        if ((mask & need) == need) return hi;
    }
    return 0;
}

// Exact fast evaluator for 2..7 cards (handles Pre-Flop 2 cards, Flop 5, Turn 6, River 7!)
inline EvalResult evaluate_hand(const std::vector<Card>& cards) {
    EvalResult out{};
    if (cards.empty()) return out;

    int rc[15]{};
    int sc[4]{};
    uint32_t rmask = 0;
    uint32_t smask[4]{};

    for (const auto& c : cards) {
        if (!c.valid()) continue;
        rc[c.rank]++;
        sc[c.suit]++;
        rmask |= (1u << c.rank);
        smask[c.suit] |= (1u << c.rank);
    }

    // 1. Check Flush & Straight Flush / Royal Flush
    int flush_suit = -1;
    for (int s = 0; s < 4; ++s) {
        if (sc[s] >= 5) { flush_suit = s; break; }
    }
    if (flush_suit >= 0) {
        int sf_hi = straight_high_from_mask(smask[flush_suit]);
        if (sf_hi > 0) {
            out.cat = (sf_hi == 14) ? HandCat::RoyalFlush : HandCat::StraightFlush;
            out.primary = sf_hi;
            out.score = pack_score(out.cat, sf_hi);
            out.label = (sf_hi == 14) ? "Royal Flush"
                                      : (std::string("Straight Flush, ") + rank_singular(sf_hi) + " High");
            return out;
        }
    }

    // Collect rank buckets descending
    int quads = 0;
    std::vector<int> trips, pairs, singles;
    for (int r = 14; r >= 2; --r) {
        if (rc[r] == 4) quads = r;
        else if (rc[r] == 3) trips.push_back(r);
        else if (rc[r] == 2) pairs.push_back(r);
        else if (rc[r] == 1) singles.push_back(r);
    }

    // 2. Four of a Kind
    if (quads > 0) {
        int kicker = 0;
        for (int r = 14; r >= 2; --r) if (r != quads && rc[r] > 0) { kicker = r; break; }
        out.cat = HandCat::FourOfAKind;
        out.primary = quads;
        out.secondary = kicker;
        out.score = pack_score(out.cat, quads, kicker);
        out.label = std::string("Four of a Kind, ") + rank_plural(quads);
        return out;
    }

    // 3. Full House
    if (!trips.empty() && (trips.size() >= 2 || !pairs.empty())) {
        int t1 = trips[0];
        int p1 = (trips.size() >= 2) ? trips[1] : pairs[0];
        out.cat = HandCat::FullHouse;
        out.primary = t1;
        out.secondary = p1;
        out.score = pack_score(out.cat, t1, p1);
        out.label = std::string("Full House, ") + rank_plural(t1) + " full of " + rank_plural(p1);
        return out;
    }

    // 4. Flush
    if (flush_suit >= 0) {
        int top[5]{};
        int n = 0;
        for (int r = 14; r >= 2 && n < 5; --r) {
            if (smask[flush_suit] & (1u << r)) top[n++] = r;
        }
        out.cat = HandCat::Flush;
        out.primary = top[0];
        out.score = pack_score(out.cat, top[0], top[1], top[2], top[3], top[4]);
        out.label = std::string(rank_singular(top[0])) + "-High Flush";
        return out;
    }

    // 5. Straight
    int st_hi = straight_high_from_mask(rmask);
    if (st_hi > 0) {
        out.cat = HandCat::Straight;
        out.primary = st_hi;
        out.score = pack_score(out.cat, st_hi);
        out.label = std::string(rank_singular(st_hi)) + "-High Straight";
        return out;
    }

    // 6. Three of a Kind
    if (!trips.empty()) {
        int t1 = trips[0];
        int k1 = singles.size() > 0 ? singles[0] : 0;
        int k2 = singles.size() > 1 ? singles[1] : 0;
        out.cat = HandCat::ThreeOfAKind;
        out.primary = t1;
        out.score = pack_score(out.cat, t1, k1, k2);
        out.label = std::string("Three of a Kind, ") + rank_plural(t1);
        return out;
    }

    // 7. Two Pair
    if (pairs.size() >= 2) {
        int p1 = pairs[0], p2 = pairs[1];
        int k1 = 0;
        for (int r = 14; r >= 2; --r) if (r != p1 && r != p2 && rc[r] > 0) { k1 = r; break; }
        out.cat = HandCat::TwoPair;
        out.primary = p1;
        out.secondary = p2;
        out.score = pack_score(out.cat, p1, p2, k1);
        out.label = std::string("Two Pair, ") + rank_plural(p1) + " & " + rank_plural(p2);
        return out;
    }

    // 8. One Pair
    if (pairs.size() == 1) {
        int p1 = pairs[0];
        int k1 = singles.size() > 0 ? singles[0] : 0;
        int k2 = singles.size() > 1 ? singles[1] : 0;
        int k3 = singles.size() > 2 ? singles[2] : 0;
        out.cat = HandCat::OnePair;
        out.primary = p1;
        out.score = pack_score(out.cat, p1, k1, k2, k3);
        out.label = std::string("Pair of ") + rank_plural(p1);
        return out;
    }

    // 9. High Card
    int top[5]{};
    for (int i = 0; i < 5 && i < static_cast<int>(singles.size()); ++i) top[i] = singles[i];
    out.cat = HandCat::HighCard;
    out.primary = top[0];
    out.score = pack_score(out.cat, top[0], top[1], top[2], top[3], top[4]);
    out.label = std::string(rank_singular(top[0])) + " High";
    return out;
}

// Pre-flop Chen hand strength normalized to 0.0 .. 1.0
inline float chen_preflop_strength(const Card& a, const Card& b) {
    int hi = std::max(a.rank, b.rank);
    int lo = std::min(a.rank, b.rank);
    bool suited = (a.suit == b.suit);
    bool paired = (hi == lo);

    float score = 0.0f;
    if (hi == 14) score = 10.0f;
    else if (hi == 13) score = 8.0f;
    else if (hi == 12) score = 7.0f;
    else if (hi == 11) score = 6.0f;
    else score = static_cast<float>(hi) * 0.5f;

    if (paired) {
        score = std::max(5.0f, score * 2.0f);
    } else {
        if (suited) score += 2.0f;
        int gap = hi - lo - 1;
        if (gap == 1) score -= 1.0f;
        else if (gap == 2) score -= 2.0f;
        else if (gap == 3) score -= 4.0f;
        else if (gap >= 4) score -= 5.0f;
        if (gap <= 1 && hi < 12) score += 1.0f;
    }
    return std::clamp((score + 2.0f) / 22.0f, 0.05f, 1.0f);
}

// Post-flop heuristic strength + flush/straight draw equity (0.0 .. 1.0)
inline float postflop_strength(const Card& h0, const Card& h1, const std::vector<Card>& board) {
    std::vector<Card> all = {h0, h1};
    for (const auto& c : board) all.push_back(c);
    EvalResult ev = evaluate_hand(all);

    float base = 0.15f;
    switch (ev.cat) {
        case HandCat::RoyalFlush:    base = 1.00f; break;
        case HandCat::StraightFlush: base = 0.99f; break;
        case HandCat::FourOfAKind:   base = 0.97f; break;
        case HandCat::FullHouse:     base = 0.93f; break;
        case HandCat::Flush:         base = 0.84f + (ev.primary - 6) * 0.01f; break;
        case HandCat::Straight:      base = 0.78f + (ev.primary - 6) * 0.008f; break;
        case HandCat::ThreeOfAKind:  base = 0.72f + (ev.primary - 2) * 0.006f; break;
        case HandCat::TwoPair:       base = 0.62f + (ev.primary - 2) * 0.008f; break;
        case HandCat::OnePair: {
            // Top pair / overpair vs bottom pair!
            int board_hi = 0;
            for (const auto& c : board) board_hi = std::max(board_hi, c.rank);
            bool uses_hole = (h0.rank == ev.primary || h1.rank == ev.primary);
            if (!uses_hole) base = 0.28f; // board pair only
            else if (ev.primary > board_hi) base = 0.66f; // overpair!
            else if (ev.primary == board_hi) base = 0.56f + (std::max(h0.rank, h1.rank) - 8) * 0.012f;
            else base = 0.40f + (ev.primary - 2) * 0.008f;
            break;
        }
        case HandCat::HighCard:
            base = 0.14f + (std::max(h0.rank, h1.rank) - 2) * 0.014f;
            break;
    }

    // Add flush-draw & open-ended straight-draw equity on Flop / Turn!
    if (board.size() < 5 && ev.cat < HandCat::Straight) {
        int sc[4]{};
        uint32_t mask = 0;
        for (const auto& c : all) { sc[c.suit]++; mask |= (1u << c.rank); }
        bool flush_draw = false;
        for (int s = 0; s < 4; ++s) if (sc[s] == 4) flush_draw = true;
        if (mask & (1u << 14)) mask |= (1u << 1);
        bool oesd = false;
        for (int hi = 13; hi >= 5; --hi) {
            if (((mask >> (hi - 3)) & 0xFu) == 0xFu) { oesd = true; break; }
        }
        float scale = (board.size() == 3) ? 1.0f : 0.55f;
        if (flush_draw) base += 0.18f * scale;
        if (oesd) base += 0.15f * scale;
    }
    return std::clamp(base, 0.05f, 1.0f);
}

enum class PokerPhase : int {
    Idle = 0,
    Dealing,
    PreFlop,
    Flop,
    Turn,
    River,
    Showdown,
    HandEnd
};

struct PokerSeat {
    std::string id;
    std::string name;
    std::string title;
    bool is_player = false;
    bool active = false;      // seated with chips or all-in this hand
    bool folded = false;
    bool all_in = false;
    bool acted_this_round = false;
    int64_t stack = 0;
    int64_t bet_round = 0;    // bet placed in current betting street
    int64_t bet_hand = 0;     // total chips put in this hand (for side pots!)
    Card hole[2]{};
    float aggression = 0.6f;
    float bluff_rate = 0.25f;
    float tightness = 0.55f;
    std::string tell;
    std::string quip_win;
    std::string quip_lose;
    std::string quip_bluff;
    std::string last_action;  // "CHECK", "CALL $500", "RAISE $2,000", "ALL-IN!", "FOLD"
    bool is_winner = false;
    int64_t won_amount = 0;
    EvalResult showdown_eval{};
};

struct PokerEventOut {
    std::string kind;    // "npc_react" | "dealer_speak" | "hand_won" | "hand_lost"
    std::string seat_id;
    std::string mood;    // "cheer" | "bluff" | "fold" | "groan" | "allin"
    std::string line;
    int64_t chip_delta = 0;
};

struct PokerEngine {
    std::string table_id;
    std::string table_label;
    std::string tier;         // "public" | "executive" | "vip" | "billionaire"
    int64_t small_blind = 50;
    int64_t big_blind = 100;
    int64_t min_buyin = 2500;
    int64_t max_buyin = 25000;

    Deck deck{};
    std::vector<PokerSeat> seats;
    std::vector<Card> board;
    PokerPhase phase = PokerPhase::Idle;

    int dealer_idx = 0;
    int acting_idx = 0;
    int64_t pot = 0;
    int64_t current_bet = 0;
    int64_t min_raise = 100;
    int64_t player_raise_amt = 200; // UI slider value
    int64_t initial_player_stack = 0;
    int hands_played = 0;
    int hands_won = 0;
    int64_t total_wagered = 0;
    bool reveal_hands = false;
    float deal_duration = 0.0f;

    bool peek_cards = false;  // RDR2 hole card peek toggle/hold
    bool fast_forward = false;
    float phase_timer = 0.0f;
    float ai_think_timer = 0.0f;
    float deal_anim = 0.0f;   // 0..1 smooth card slide animation
    std::string status_banner;
    std::string tell_banner;
    std::vector<PokerEventOut> out_events;

    void init_table(const std::string& tid, const std::string& tlabel, const std::string& ttier,
                    int64_t sb, int64_t bb, int64_t min_bi, int64_t max_bi,
                    const std::string& player_name, int64_t player_buyin,
                    const std::vector<PokerSeat>& rivals, uint64_t seed_val) {
        table_id = tid;
        table_label = tlabel;
        tier = ttier;
        small_blind = std::max<int64_t>(10, sb);
        big_blind = std::max<int64_t>(small_blind * 2, bb);
        min_buyin = min_bi;
        max_buyin = max_bi;
        deck.seed(seed_val);

        seats.clear();
        PokerSeat ps{};
        ps.id = "player";
        ps.name = player_name.empty() ? "Jason" : player_name;
        ps.title = (ttier == "billionaire") ? "Sovereign VIP" : "Challenger";
        ps.is_player = true;
        ps.active = true;
        ps.stack = std::max<int64_t>(big_blind * 2, player_buyin);
        seats.push_back(ps);
        initial_player_stack = ps.stack;

        for (auto r : rivals) {
            if (seats.size() >= 6) break;
            r.is_player = false;
            r.active = (r.stack >= big_blind);
            seats.push_back(r);
        }

        dealer_idx = 0;
        hands_played = hands_won = 0;
        total_wagered = 0;
        out_events.clear();
        start_new_hand();
    }

    int count_funded_seats() const {
        int c = 0;
        for (const auto& s : seats) if (s.stack > 0) ++c;
        return c;
    }

    int count_in_hand() const {
        int c = 0;
        for (const auto& s : seats) if (s.active && !s.folded) ++c;
        return c;
    }

    int count_can_act() const {
        int c = 0;
        for (const auto& s : seats) if (s.active && !s.folded && !s.all_in) ++c;
        return c;
    }

    int next_active_seat(int from, bool require_can_act) const {
        int n = static_cast<int>(seats.size());
        if (n <= 0) return -1;
        for (int k = 1; k <= n; ++k) {
            int i = (from + k) % n;
            const auto& s = seats[i];
            if (!s.active || s.folded) continue;
            if (require_can_act && s.all_in) continue;
            return i;
        }
        return -1;
    }

    void post_chips(int idx, int64_t amt) {
        auto& s = seats[idx];
        int64_t pay = std::min(s.stack, std::max<int64_t>(0, amt));
        s.stack -= pay;
        s.bet_round += pay;
        s.bet_hand += pay;
        pot += pay;
        if (s.is_player) total_wagered += pay;
        if (s.stack == 0) s.all_in = true;
    }

    void reset_player_slider() {
        if (seats.empty()) return;
        const auto& p = seats[0];
        int64_t to_call = std::max<int64_t>(0, current_bet - p.bet_round);
        int64_t min_total = current_bet + std::max(big_blind, min_raise);
        int64_t max_total = p.bet_round + p.stack;
        if (max_total <= current_bet) {
            player_raise_amt = max_total;
        } else {
            player_raise_amt = std::clamp(min_total, std::min(max_total, current_bet + big_blind), max_total);
        }
        (void)to_call;
    }

    void start_new_hand() {
        // Rebuy broke NPC rivals automatically at high-stakes tables so the table stays alive!
        for (size_t i = 1; i < seats.size(); ++i) {
            if (seats[i].stack < big_blind * 2) {
                seats[i].stack = std::max(min_buyin * 4, big_blind * 100);
            }
        }
        if (seats.empty() || seats[0].stack <= 0) {
            phase = PokerPhase::Idle;
            status_banner = "Out of chips! Visit the Cashier Cage to rebuy.";
            return;
        }

        deck.reset_and_shuffle();
        board.clear();
        pot = 0;
        current_bet = 0;
        min_raise = big_blind;
        fast_forward = false;
        peek_cards = false;
        reveal_hands = false;
        deal_anim = 0.0f;
        tell_banner.clear();

        for (auto& s : seats) {
            s.active = (s.stack > 0);
            s.folded = !s.active;
            s.all_in = false;
            s.acted_this_round = false;
            s.bet_round = 0;
            s.bet_hand = 0;
            s.last_action.clear();
            s.is_winner = false;
            s.won_amount = 0;
            s.showdown_eval = EvalResult{};
            s.hole[0] = {};
            s.hole[1] = {};
        }

        int n = static_cast<int>(seats.size());
        if (hands_played > 0) {
            dealer_idx = next_active_seat(dealer_idx, false);
            if (dealer_idx < 0) dealer_idx = 0;
        }
        ++hands_played;

        // Deal 2 hole cards to each active seat
        for (int c = 0; c < 2; ++c) {
            for (int k = 1; k <= n; ++k) {
                int idx = (dealer_idx + k) % n;
                if (seats[idx].active) seats[idx].hole[c] = deck.deal();
            }
        }

        // Blinds (heads-up rule: dealer posts SB!)
        int in_cnt = count_in_hand();
        int sb_idx = (in_cnt == 2) ? dealer_idx : next_active_seat(dealer_idx, false);
        int bb_idx = next_active_seat(sb_idx, false);
        if (sb_idx >= 0) {
            post_chips(sb_idx, small_blind);
            seats[sb_idx].last_action = "SB";
        }
        if (bb_idx >= 0) {
            post_chips(bb_idx, big_blind);
            seats[bb_idx].last_action = "BB";
            current_bet = seats[bb_idx].bet_round;
        }

        acting_idx = next_active_seat(bb_idx >= 0 ? bb_idx : dealer_idx, true);
        phase = PokerPhase::Dealing;
        // Two passes, one card every 160 ms, plus time for the last slide.
        deal_duration = (2 * in_cnt - 1) * 0.16f + 0.38f;
        phase_timer = deal_duration;
        ai_think_timer = 0.75f;
        status_banner = "New hand dealt — Blinds posted.";
        reset_player_slider();

        out_events.push_back({"dealer_speak", "dealer", "deal", "Cards are in the air.", 0});
    }

    static std::string fmt_chips(int64_t v) {
        if (v >= 1000000000LL) {
            char b[48]; std::snprintf(b, sizeof(b), "$%.2fB", v / 1e9); return b;
        }
        if (v >= 1000000LL) {
            char b[48]; std::snprintf(b, sizeof(b), "$%.2fM", v / 1e6); return b;
        }
        std::string s = std::to_string(std::llabs(v));
        std::string o;
        for (size_t i = 0; i < s.size(); ++i) {
            if (i > 0 && ((s.size() - i) % 3 == 0)) o.push_back(',');
            o.push_back(s[i]);
        }
        return (v < 0 ? "-$" : "$") + o;
    }

    bool can_raise(int idx) const {
        const auto& s = seats[idx];
        // A short all-in does not reopen betting to players who have acted
        // until the cumulative increase is at least one full raise.
        return s.active && !s.folded && !s.all_in && count_can_act() > 1 &&
               s.bet_round + s.stack > current_bet &&
               (!s.acted_this_round || current_bet - s.bet_round >= min_raise);
    }

    bool betting_round_complete() const {
        if (count_in_hand() <= 1) return true;
        const bool lone = count_can_act() <= 1;
        for (const auto& s : seats) {
            if (!s.active || s.folded || s.all_in) continue;
            if (s.bet_round < current_bet || (!lone && !s.acted_this_round)) return false;
        }
        return true;
    }

    void advance_street() {
        for (auto& s : seats) {
            s.bet_round = 0;
            s.acted_this_round = false;
            if (!s.folded && !s.all_in) s.last_action.clear();
        }
        current_bet = 0;
        min_raise = big_blind;

        if (count_in_hand() <= 1) {
            resolve_showdown(false);
            return;
        }

        if (phase == PokerPhase::PreFlop) {
            board.push_back(deck.deal());
            board.push_back(deck.deal());
            board.push_back(deck.deal());
            phase = PokerPhase::Flop;
            status_banner = "The Flop is dealt.";
        } else if (phase == PokerPhase::Flop) {
            board.push_back(deck.deal());
            phase = PokerPhase::Turn;
            status_banner = "The Turn card hits the felt.";
        } else if (phase == PokerPhase::Turn) {
            board.push_back(deck.deal());
            phase = PokerPhase::River;
            status_banner = "The River — final betting round.";
        } else if (phase == PokerPhase::River) {
            resolve_showdown(true);
            return;
        }

        deal_anim = 0.0f;
        if (count_can_act() <= 1) {
            // Run out the remaining board automatically for All-In drama!
            phase_timer = fast_forward ? 0.25f : 1.05f;
            acting_idx = -1;
        } else {
            acting_idx = next_active_seat(dealer_idx, true);
            ai_think_timer = fast_forward ? 0.12f : 0.85f;
            reset_player_slider();
        }
    }

    // Exact multi-way All-In side-pot settlement!
    void resolve_showdown(bool reveal_cards) {
        if (phase == PokerPhase::Showdown || phase == PokerPhase::HandEnd) return;
        reveal_hands = reveal_cards && count_in_hand() > 1;
        phase = PokerPhase::Showdown;
        phase_timer = 4.2f;
        acting_idx = -1;

        // Evaluate every non-folded hand
        for (auto& s : seats) {
            if (s.active && !s.folded) {
                std::vector<Card> all = {s.hole[0], s.hole[1]};
                for (const auto& c : board) all.push_back(c);
                s.showdown_eval = evaluate_hand(all);
            }
        }

        // Gather unique contribution tiers to compute Main Pot + Side Pots cleanly
        std::vector<int64_t> levels;
        for (const auto& s : seats) {
            if (s.bet_hand > 0) levels.push_back(s.bet_hand);
        }
        std::sort(levels.begin(), levels.end());
        levels.erase(std::unique(levels.begin(), levels.end()), levels.end());

        int64_t prev = 0;
        int64_t player_won = 0;
        std::string winner_summary;

        for (int64_t lvl : levels) {
            int64_t slice = lvl - prev;
            if (slice <= 0) continue;
            int64_t sub_pot = 0;
            std::vector<int> eligible;
            for (int i = 0; i < static_cast<int>(seats.size()); ++i) {
                if (seats[i].bet_hand >= lvl) {
                    sub_pot += slice;
                    if (seats[i].active && !seats[i].folded) eligible.push_back(i);
                } else if (seats[i].bet_hand > prev) {
                    sub_pot += (seats[i].bet_hand - prev);
                }
            }
            prev = lvl;
            if (sub_pot <= 0 || eligible.empty()) continue;

            uint32_t best = 0;
            for (int idx : eligible) best = std::max(best, seats[idx].showdown_eval.score);
            std::vector<int> winners;
            for (int idx : eligible) if (seats[idx].showdown_eval.score == best) winners.push_back(idx);

            // Award odd chips clockwise from the button, one per tied winner.
            auto first = std::upper_bound(winners.begin(), winners.end(), dealer_idx);
            std::rotate(winners.begin(), first, winners.end());
            int64_t share = sub_pot / static_cast<int64_t>(winners.size());
            int64_t rem = sub_pot % static_cast<int64_t>(winners.size());
            for (size_t wi = 0; wi < winners.size(); ++wi) {
                int widx = winners[wi];
                int64_t add = share + (wi < static_cast<size_t>(rem) ? 1 : 0);
                seats[widx].stack += add;
                seats[widx].is_winner = true;
                seats[widx].won_amount += add;
                if (widx == 0) player_won += add;
            }
        }

        // Compose clean RDR2-style showdown headline & NPC reactions
        int main_winner = -1;
        int64_t max_win = 0;
        for (int i = 0; i < static_cast<int>(seats.size()); ++i) {
            if (seats[i].won_amount > max_win) { max_win = seats[i].won_amount; main_winner = i; }
        }
        if (main_winner >= 0) {
            const auto& ws = seats[main_winner];
            if (reveal_cards && count_in_hand() > 1) {
                winner_summary = ws.name + " wins " + fmt_chips(ws.won_amount) + " with " + ws.showdown_eval.label + "!";
            } else {
                winner_summary = ws.name + " takes the pot (" + fmt_chips(ws.won_amount) + ")!";
            }
            if (main_winner == 0) {
                // Player won — rivals react!
                out_events.push_back({"hand_won", "player", "cheer", winner_summary, player_won});
                for (size_t i = 1; i < seats.size(); ++i) {
                    if (seats[i].bet_hand > big_blind * 2 && !seats[i].quip_lose.empty()) {
                        out_events.push_back({"npc_react", seats[i].id, "groan", seats[i].quip_lose, 0});
                        break;
                    }
                }
            } else {
                out_events.push_back({"hand_lost", ws.id, "cheer", ws.quip_win.empty() ? winner_summary : ws.quip_win, 0});
            }
        }
        // Settlement can occur in a player action or the AI tick. Count it
        // here exactly once, excluding pushes and uncalled chips returned.
        if (!seats.empty() && player_won > seats[0].bet_hand) ++hands_won;
        status_banner = winner_summary;
        pot = 0;
    }

    void apply_action(int idx, const std::string& act, int64_t target_total = 0) {
        if (idx < 0 || idx >= static_cast<int>(seats.size())) return;
        auto& s = seats[idx];
        if (idx != acting_idx || !s.active || s.folded || s.all_in) return;
        const bool may_raise = can_raise(idx);
        s.acted_this_round = true;

        if (act == "fold") {
            s.folded = true;
            s.last_action = "FOLD";
            if (!s.is_player) out_events.push_back({"npc_react", s.id, "fold", "", 0});
        } else if (act == "check" || act == "call" || !may_raise) {
            int64_t need = std::max<int64_t>(0, current_bet - s.bet_round);
            if (need == 0) {
                s.last_action = "CHECK";
            } else {
                post_chips(idx, need);
                s.last_action = s.all_in ? ("ALL-IN " + fmt_chips(s.bet_round)) : ("CALL " + fmt_chips(need));
            }
        } else if (act == "raise" || act == "allin") {
            int64_t max_tot = s.bet_round + s.stack;
            int64_t wanted = (act == "allin") ? max_tot : std::clamp(target_total, std::min(current_bet + min_raise, max_tot), max_tot);
            int64_t delta = std::max<int64_t>(0, wanted - s.bet_round);
            int64_t raise_size = wanted - current_bet;
            post_chips(idx, delta);
            if (s.bet_round > current_bet) {
                if (raise_size >= min_raise) min_raise = raise_size;
                current_bet = s.bet_round;
                // Keep previous action flags. Outstanding calls are detected by
                // bet_round and can_raise() handles full and cumulative raises.
            }
            s.last_action = s.all_in ? ("ALL-IN " + fmt_chips(s.bet_round)) : ("RAISE " + fmt_chips(s.bet_round));
            if (!s.is_player && s.all_in) {
                out_events.push_back({"npc_react", s.id, "allin", s.quip_bluff, 0});
            }
        }

        if (count_in_hand() <= 1) {
            resolve_showdown(false);
            return;
        }
        if (betting_round_complete()) {
            advance_street();
            return;
        }
        acting_idx = next_active_seat(idx, true);
        if (acting_idx < 0) {
            advance_street();
        } else {
            ai_think_timer = fast_forward ? 0.10f : 0.78f;
            if (acting_idx == 0) reset_player_slider();
        }
    }

    // Multi-personality Billionaire & Shark Poker AI
    void run_ai_turn(int idx) {
        auto& s = seats[idx];
        std::uniform_real_distribution<float> u01(0.0f, 1.0f);
        float rnd = u01(deck.rng);

        float strength = (phase == PokerPhase::PreFlop)
            ? chen_preflop_strength(s.hole[0], s.hole[1])
            : postflop_strength(s.hole[0], s.hole[1], board);

        int64_t to_call = std::max<int64_t>(0, current_bet - s.bet_round);
        float pot_odds = (to_call > 0) ? static_cast<float>(to_call) / static_cast<float>(std::max<int64_t>(1, pot + to_call)) : 0.0f;

        // Effective threshold adjusted by tightness & personality
        float eff = strength + (0.5f - s.tightness) * 0.18f + (rnd - 0.5f) * 0.14f;

        // Occasional observable RDR2 tell when holding a monster or firing a bold bluff!
        bool is_bluff = (strength < 0.34f && u01(deck.rng) < s.bluff_rate * 0.55f);
        if ((strength >= 0.80f || is_bluff) && !s.tell.empty() && u01(deck.rng) < 0.42f) {
            tell_banner = s.name + ": " + s.tell;
        }

        if (to_call == 0) {
            // Can check or bet!
            if (eff >= 0.64f || is_bluff) {
                // Slow-play monsters occasionally on Flop
                if (strength >= 0.88f && phase == PokerPhase::Flop && u01(deck.rng) < 0.30f) {
                    apply_action(idx, "check");
                    return;
                }
                float frac = (eff >= 0.86f) ? (0.75f + u01(deck.rng) * 0.65f) : (0.45f + u01(deck.rng) * 0.40f);
                int64_t bet = std::max(big_blind, static_cast<int64_t>((pot * frac) / big_blind) * big_blind);
                if (tier == "billionaire" && eff >= 0.91f && u01(deck.rng) < 0.32f) {
                    // Dramatic Billionaire huge pressure raise ($10M–$100M+!)
                    bet = std::min(s.stack, std::max(bet * 3, big_blind * 25));
                }
                if (bet >= s.stack * 0.82) apply_action(idx, "allin");
                else apply_action(idx, "raise", s.bet_round + bet);
            } else {
                apply_action(idx, "check");
            }
        } else {
            // Facing a bet or raise
            if (eff >= 0.78f && u01(deck.rng) < s.aggression && current_bet < s.stack) {
                int64_t r_sz = std::max(min_raise, static_cast<int64_t>((pot * (0.65f + u01(deck.rng) * 0.6f)) / big_blind) * big_blind);
                int64_t tot = current_bet + r_sz;
                if (tot >= s.bet_round + s.stack * 0.80) apply_action(idx, "allin");
                else apply_action(idx, "raise", tot);
            } else if (is_bluff && to_call <= pot && u01(deck.rng) < 0.45f) {
                int64_t tot = current_bet + std::max(min_raise, pot / 2);
                if (tot >= s.bet_round + s.stack * 0.80) apply_action(idx, "allin");
                else apply_action(idx, "raise", tot);
            } else if (eff >= pot_odds + 0.14f || (to_call <= big_blind && eff >= 0.28f)) {
                apply_action(idx, "call");
            } else {
                apply_action(idx, "fold");
            }
        }
    }

    // Player actions from UI
    void player_fold()  { if (is_player_turn()) apply_action(0, "fold"); }
    void player_check_or_call() { if (is_player_turn()) apply_action(0, (current_bet > seats[0].bet_round) ? "call" : "check"); }
    void player_raise() { if (is_player_turn()) apply_action(0, "raise", player_raise_amt); }
    void player_allin() { if (is_player_turn()) apply_action(0, "allin"); }

    void adjust_raise(int64_t delta_steps) {
        if (seats.empty()) return;
        const auto& p = seats[0];
        int64_t lo = std::min(p.bet_round + p.stack, current_bet + std::max(big_blind, min_raise));
        int64_t hi = p.bet_round + p.stack;
        int64_t step = std::max(big_blind, (hi - lo) / 25);
        step = std::max<int64_t>(big_blind, (step / big_blind) * big_blind);
        player_raise_amt = std::clamp(player_raise_amt + delta_steps * step, lo, hi);
    }

    void set_raise_preset(float pot_mult) {
        if (seats.empty()) return;
        const auto& p = seats[0];
        int64_t lo = std::min(p.bet_round + p.stack, current_bet + std::max(big_blind, min_raise));
        int64_t hi = p.bet_round + p.stack;
        int64_t target = current_bet + static_cast<int64_t>(std::max<double>(big_blind, pot * pot_mult));
        target = (target / big_blind) * big_blind;
        player_raise_amt = std::clamp(target, lo, hi);
    }

    bool is_player_turn() const {
        return (phase == PokerPhase::PreFlop || phase == PokerPhase::Flop ||
                phase == PokerPhase::Turn || phase == PokerPhase::River) &&
               deal_anim >= 1.0f && acting_idx == 0 && !seats.empty() && seats[0].active && !seats[0].folded && !seats[0].all_in;
    }

    EvalResult player_live_eval() const {
        if (seats.empty() || !seats[0].hole[0].valid()) return {};
        std::vector<Card> all = {seats[0].hole[0], seats[0].hole[1]};
        for (const auto& c : board) all.push_back(c);
        return evaluate_hand(all);
    }

    void tick(float dt) {
        const float duration = (phase == PokerPhase::Dealing) ? deal_duration :
                               (phase == PokerPhase::Flop ? 0.72f : 0.40f);
        deal_anim = std::min(1.0f, deal_anim + dt / std::max(0.01f, duration));
        if (phase == PokerPhase::Dealing) {
            phase_timer -= dt;
            if (phase_timer <= 0.0f) {
                phase = PokerPhase::PreFlop;
                deal_anim = 1.0f;
                if (betting_round_complete()) { advance_street(); return; }
                if (acting_idx == 0) status_banner = "Your turn — Peek your cards or act.";
                else if (acting_idx > 0) status_banner = seats[acting_idx].name + " is thinking...";
            }
            return;
        }
        if (phase == PokerPhase::Showdown) {
            phase_timer -= dt;
            if (phase_timer <= 0.0f) {
                phase = PokerPhase::HandEnd;
            }
            return;
        }
        if (phase == PokerPhase::PreFlop || phase == PokerPhase::Flop ||
            phase == PokerPhase::Turn || phase == PokerPhase::River) {
            if (acting_idx < 0) {
                // All-in board runout
                phase_timer -= dt;
                if (phase_timer <= 0.0f) advance_street();
                return;
            }
            if (acting_idx > 0) {
                ai_think_timer -= dt;
                if (ai_think_timer <= 0.0f) {
                    status_banner = seats[acting_idx].name + " acts...";
                    run_ai_turn(acting_idx);
                }
            }
        }
    }

    int64_t net_session_delta() const {
        return seats.empty() ? 0 : (seats[0].stack - initial_player_stack);
    }
};

} // namespace vicefix_casino
