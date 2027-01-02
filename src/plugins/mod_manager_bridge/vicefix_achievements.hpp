#pragma once
// ViceFix Native GTA VI Achievements & Trophies Engine (`vicefix_achievements.hpp`)
//
// Complete Rockstar-native Achievements & Trophies system for GTA VI 1.0.2.1:
//   * Full catalog of all 55 official Xbox + PS5 achievements/trophies:
//       - 1 Platinum (`Vice Got a Price!` — auto-unlocks when all 54 others reach 100%)
//       - 2 Gold + 6 Silver + 46 Bronze (exact 1,000G total across Xbox TitleID 7952987A)
//     plus 10 ViceFix open-world milestones under the clean `ViceFix` tab (zero `[VICEFIX LOCKED]` tags!).
//   * Live watches `<port>\data\7952987A\achievements.json` & `achievements.txt` and merges
//     unlocked/in-progress progress across all installed local ports (LMB, Vodka, LARP, Epoch3).
//   * Overrides/suppresses port-specific overlay toasts cleanly (`[achievements] enabled = false`
//     in `lmb.toml`) so ONLY ViceFix's refined native GTA VI Achievement Unlocked popup & chime fire!
//   * Powers the GTA VI Stats-layout `Pause > Achievements` screen (`mode = "achievements_stats"`).

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <algorithm>
#include <cctype>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <ctime>
#include <filesystem>
#include <fstream>
#include <map>
#include <mutex>
#include <sstream>
#include <string>
#include <vector>

#include "gta6_ui_json.hpp"
#include "vicefix_i18n.hpp"
#include "vicefix_port_settings.hpp"

namespace vicefix_ach {

namespace fs = std::filesystem;

enum class TrophyGrade : int {
    None     = 0,
    Bronze   = 1,
    Silver   = 2,
    Gold     = 3,
    Platinum = 4,
    ViceFix  = 5,
};

struct AchievementDef {
    int id;                  // 55 = Platinum; 1..54 = official Xbox/PS5 IDs; 101..108 = ViceFix milestones
    const char* name;
    const char* desc;
    int gamerscore;          // Exact 1,000G sum across IDs 1..54
    TrophyGrade grade;       // Exact 1 Platinum, 2 Gold, 6 Silver, 46 Bronze, + 8 ViceFix
    bool secret;
    bool is_vicefix;
    const char* category;    // "Story" | "Exploration" | "Combat & Crime" | "ViceFix"
};

// Complete 55 official GTA VI Xbox + PS5 achievements/trophies (1 Platinum + 2 Gold + 6 Silver + 46 Bronze = 1,000G)
// + 8 ViceFix open-world milestones.
inline const std::vector<AchievementDef>& catalog() {
    static const std::vector<AchievementDef> kCat = {
        // --- Platinum Master Trophy (ID 55, auto-unlocks when all 54 Xbox/PS5 achievements are earned) ---
        { 55, "Vice Got a Price!",           "Congratulations! You're a Leonida Legend. Unlock all other achievements and trophies.", 0,   TrophyGrade::Platinum, false, false, "Exploration" },

        // --- Main Story & Chapters (IDs 1..12) ---
        { 1,  "Just Like Paradise",          "Complete the mission 'Gone Fishing'.",                                          5,   TrophyGrade::Bronze, true,  false, "Story" },
        { 2,  "Paradise Lost",               "Complete Chapter 1.",                                                           15,  TrophyGrade::Bronze, true,  false, "Story" },
        { 3,  "T**s Ass Drug Money",         "Complete Chapter 2.",                                                           15,  TrophyGrade::Bronze, true,  false, "Story" },
        { 4,  "Vice City, Baby!",            "Complete Chapter 3.",                                                           15,  TrophyGrade::Bronze, true,  false, "Story" },
        { 5,  "Top of the World, Ma",        "Complete Chapter 4.",                                                           20,  TrophyGrade::Bronze, true,  false, "Story" },
        { 6,  "You Gotta Know When to Get Off","Complete the final story mission.",                                           50,  TrophyGrade::Gold,   true,  false, "Story" },
        { 7,  "Trust",                       "Complete the mission 'Breakfast Run'.",                                         10,  TrophyGrade::Bronze, true,  false, "Story" },
        { 8,  "Break the Bank",              "Complete 'The Cartel Heist'.",                                                  15,  TrophyGrade::Bronze, true,  false, "Story" },
        { 9,  "Family Matters",              "Complete the mission 'Child's Play'.",                                          15,  TrophyGrade::Bronze, true,  false, "Story" },
        { 10, "DWNFALL",                     "Complete the mission 'Headliners'.",                                            15,  TrophyGrade::Bronze, true,  false, "Story" },
        { 11, "Hi-Jacked",                   "Complete the mission 'VCIA Takedown'.",                                         15,  TrophyGrade::Bronze, true,  false, "Story" },
        { 12, "Snow Storm",                  "Complete the mission 'Operation Savage Glory'.",                                15,  TrophyGrade::Bronze, true,  false, "Story" },

        // --- Completion, Stunts, Activities, Strangers & Collectibles (IDs 13..32) ---
        { 13, "A Long Road",                 "Attain 100% Game Completion across Leonida.",                                  100,  TrophyGrade::Gold,   false, false, "Exploration" },
        { 14, "Cunning Stunts",              "Complete 250 Stunts across the state of Leonida.",                              40,  TrophyGrade::Silver, false, false, "Exploration" },
        { 15, "Master of None",              "Try each type of side activity once.",                                          20,  TrophyGrade::Bronze, false, false, "Exploration" },
        { 16, "The Shootist",                "Earn a Gold Medal in all Shooting Range challenges.",                           40,  TrophyGrade::Silver, false, false, "Combat & Crime" },
        { 17, "Top Fun",                     "Win a Top Fun Drone Race at every location.",                                   15,  TrophyGrade::Bronze, false, false, "Exploration" },
        { 18, "Earn Cash, Not Kudos",        "Win 20 different races across Leonida.",                                        20,  TrophyGrade::Bronze, false, false, "Exploration" },
        { 19, "Baited My Tackle",            "Beat Cal in a fishing challenge.",                                              10,  TrophyGrade::Bronze, false, false, "Exploration" },
        { 20, "Stick Fiddler",               "Complete an arcade game.",                                                      10,  TrophyGrade::Bronze, false, false, "Exploration" },
        { 21, "Strangers & Freaks",          "Complete 8 mission strands for Strangers across Leonida.",                      30,  TrophyGrade::Silver, false, false, "Story" },
        { 22, "Road to Rehabilitation",      "Complete the final mission for Andy.",                                          15,  TrophyGrade::Bronze, true,  false, "Story" },
        { 23, "This Was No Boat Accident",   "Complete the final mission for Kenton.",                                        15,  TrophyGrade::Bronze, true,  false, "Story" },
        { 24, "The Lone Rider",              "Complete the final mission for Billy.",                                         15,  TrophyGrade::Bronze, true,  false, "Story" },
        { 25, "Supply and Demand",           "Complete the final mission for Randy.",                                         15,  TrophyGrade::Bronze, true,  false, "Story" },
        { 26, "Spin On This!",               "Complete the final mission for Tyrone.",                                        15,  TrophyGrade::Bronze, true,  false, "Story" },
        { 27, "Don't Touch My Deck",         "Complete 3 Collectible Card sets.",                                             30,  TrophyGrade::Silver, false, false, "Exploration" },
        { 28, "Fair Game",                   "Hunt a unique animal for Bret.",                                                15,  TrophyGrade::Bronze, true,  false, "Exploration" },
        { 29, "Positive Mental Attitude",    "Meditate at every meditation spot across Leonida.",                             15,  TrophyGrade::Bronze, false, false, "Exploration" },
        { 30, "You WAiNKer!",                "Use WAiNK at 100 different locations.",                                         30,  TrophyGrade::Silver, false, false, "Exploration" },
        { 31, "One Last Thing",              "Complete 50 of the 80 in-game Challenges.",                                     20,  TrophyGrade::Bronze, false, false, "Exploration" },
        { 32, "Maximum Withdrawal",          "Rob 5 Bank Vaults and successfully escape.",                                    40,  TrophyGrade::Silver, false, false, "Combat & Crime" },

        // --- World Discovery, Heists, Combat & Activities (IDs 33..54) ---
        { 33, "A Classic Blitz Play",        "Rob an Armored Truck and escape.",                                              15,  TrophyGrade::Bronze, false, false, "Combat & Crime" },
        { 34, "Sneak Thief",                 "Rob a jewelry store without triggering the alarm.",                             15,  TrophyGrade::Bronze, false, false, "Combat & Crime" },
        { 35, "Hot Together",                "Lose a 4-star wanted level together with your partner.",                        15,  TrophyGrade::Bronze, false, false, "Combat & Crime" },
        { 36, "Retail Therapy",              "Rob 3 shops back-to-back with your partner without losing your wanted level.",  15,  TrophyGrade::Bronze, false, false, "Combat & Crime" },
        { 37, "Gunslinger",                  "Perform 5 quick takedowns in a single use of a combat ability.",                15,  TrophyGrade::Bronze, false, false, "Combat & Crime" },
        { 38, "Catch Me If You Can",         "Steal a passenger jet at VCIA, take off, and fly away from the airport.",       15,  TrophyGrade::Bronze, true,  false, "Combat & Crime" },
        { 39, "Challenging Tank",            "Steal a military tank from Mile Zero Air Station.",                             15,  TrophyGrade::Bronze, true,  false, "Combat & Crime" },
        { 40, "In The Beginning...",         "Buy and drink a cocktail at the Ocean View Rooftop Bar in Ocean Beach.",        10,  TrophyGrade::Bronze, true,  false, "Exploration" },
        { 41, "Capital Offense",             "Clone the key at Sunrise Premium Autos during the day and drive through the glass.", 15, TrophyGrade::Bronze, true, false, "Combat & Crime" },
        { 42, "Whip It Good",                "Discover and scan unique vehicles using the WAiNK app.",                        15,  TrophyGrade::Bronze, false, false, "Exploration" },
        { 43, "Pest Control",                "Clear out an illegal operation from every gang across Leonida.",                15,  TrophyGrade::Bronze, false, false, "Combat & Crime" },
        { 44, "The Goodtime State",          "Explore and uncover the full map of Leonida.",                                  20,  TrophyGrade::Bronze, false, false, "Exploration" },
        { 45, "Little Boxes",                "Discover and complete every neighborhood activity and hideout across Leonida.", 15,  TrophyGrade::Bronze, false, false, "Exploration" },
        { 46, "Let's Go Bowling",            "Score a strike at the bowling alley.",                                          10,  TrophyGrade::Bronze, false, false, "Exploration" },
        { 47, "Personal Best",               "Beat a personal record in a workout or sport challenge.",                       10,  TrophyGrade::Bronze, false, false, "Exploration" },
        { 48, "Actions Speak Louder",        "Make 25 impactful choices during character interactions.",                      10,  TrophyGrade::Bronze, false, false, "Story" },
        { 49, "Bad Luck, I Guess",           "Survive a high-speed crash or freak Leonida hazard.",                           10,  TrophyGrade::Bronze, true,  false, "Exploration" },
        { 50, "The Truth Is Out There",      "Uncover a mysterious Leonida phenomenon.",                                      10,  TrophyGrade::Bronze, true,  false, "Exploration" },
        { 51, "Wrecking Ball",               "Cause massive free-roam destruction across Vice City.",                         10,  TrophyGrade::Bronze, false, false, "Combat & Crime" },
        { 52, "Street Cred",                 "Build top standing across Leonida's underground.",                              10,  TrophyGrade::Bronze, false, false, "Combat & Crime" },
        { 53, "Modding Master",              "Fully customize a vehicle at a workshop.",                                      10,  TrophyGrade::Bronze, false, false, "Exploration" },
        { 54, "Out of Sight",                "Escape a high-heat police pursuit by breaking line of sight.",                  10,  TrophyGrade::Bronze, false, false, "Combat & Crime" },

        // --- VicePlus Career Milestones (IDs 101..110, cleanly under the `VicePlus` tab!) ---
        { 101, "Keys to the City",           "Purchase your first vehicle from any Leonida dealership or phone app.",         0,   TrophyGrade::ViceFix, false, true, "VicePlus" },
        { 102, "Leonida Homeowner",          "Own a residential safehouse with private garage storage.",                      0,   TrophyGrade::ViceFix, false, true, "VicePlus" },
        { 103, "Check-In Regular",           "Rent a walk-in hotel suite or motel room in Leonida.",                          0,   TrophyGrade::ViceFix, false, true, "VicePlus" },
        { 104, "Best Friend",                "Adopt a domestic pet or exotic companion.",                                     0,   TrophyGrade::ViceFix, false, true, "VicePlus" },
        { 105, "Home on Wheels",             "Purchase an RV camper and rest inside it on the open road.",                    0,   TrophyGrade::ViceFix, false, true, "VicePlus" },
        { 106, "Marina Captain",             "Own a boat or superyacht and dock it at a Leonida marina.",                     0,   TrophyGrade::ViceFix, false, true, "VicePlus" },
        { 107, "Benchmarked",                "Complete a full 4-scene standardized Graphics Benchmark.",                      0,   TrophyGrade::ViceFix, false, true, "VicePlus" },
        { 108, "Resort VIP",                 "Purchase a lifetime membership at Tallaloko Lakeside Resort.",                  0,   TrophyGrade::ViceFix, false, true, "VicePlus" },
        { 109, "Sovereign High Roller",      "Win a hand at the Sovereign Billionaires' Poker Table or hit a Casino Jackpot.", 0, TrophyGrade::ViceFix, false, true, "VicePlus" },
        { 110, "Breaking the Bank",          "Crack the Vice City Casino Manager's Reinforced Safe, Cashier Cage, or Security ATMs.", 0, TrophyGrade::ViceFix, false, true, "VicePlus" },
    };
    return kCat;
}

struct AchProgress {
    int percent = 0;         // 0..100
    int64_t unlocked_at = 0; // Unix seconds (0 if unknown / imported)
    bool imported = false;
};

struct UnlockNotification {
    int id = 0;
    std::string title;
    std::string body;
    int gamerscore = 0;
    TrophyGrade grade = TrophyGrade::Bronze;
    bool is_vicefix = false;
};

struct StatsBreakdown {
    int unlocked_official = 0, total_official = 55;
    int gs_earned = 0, gs_total = 1000;
    int plat_got = 0, plat_tot = 1;
    int gold_got = 0, gold_tot = 2;
    int silver_got = 0, silver_tot = 6;
    int bronze_got = 0, bronze_tot = 46;
    int vf_got = 0, vf_tot = 10;
};

struct Manager {
    std::mutex mtx;
    std::map<int, AchProgress> progress;
    bool initialized = false;
    bool show_secrets = false;
    bool cross_port_sync = false;
    bool override_port_toasts = true;
    uint64_t last_poll_ms = 0;
    uint64_t last_file_sig = 0;
    fs::path vicefix_ach_file; // scripts/.data/vicefix_achievements.json
    std::vector<UnlockNotification> pending_toasts;

    static const AchievementDef* find_def(int id) {
        for (const auto& a : catalog()) if (a.id == id) return &a;
        return nullptr;
    }

    static std::string read_str(const fs::path& p) {
        std::ifstream in(p, std::ios::binary);
        if (!in) return {};
        std::ostringstream ss;
        ss << in.rdbuf();
        return ss.str();
    }

    static void parse_port_json(const fs::path& p, std::map<int, AchProgress>& into) {
        std::string txt = read_str(p);
        if (txt.empty()) return;
        gta6ui::JVal root;
        gta6ui::JParser parser(txt);
        if (!parser.parse(root) || root.kind != gta6ui::JVal::JOBJ) return;
        const auto* entries = root.get("entries");
        if (!entries || entries->kind != gta6ui::JVal::JOBJ) return;
        for (const auto& kv : entries->obj) {
            int id = std::atoi(kv.first.c_str());
            if (id <= 0 || kv.second.kind != gta6ui::JVal::JOBJ) continue;
            int pct = 0;
            int64_t ts = 0;
            bool imp = false;
            if (const auto* pv = kv.second.get("percent")) pct = std::clamp(static_cast<int>(pv->as_num(0)), 0, 100);
            if (const auto* tv = kv.second.get("unlocked_at"); tv && tv->kind == gta6ui::JVal::JNUM) ts = static_cast<int64_t>(tv->num);
            if (const auto* iv = kv.second.get("imported")) imp = iv->as_bool(false);
            auto& cur = into[id];
            if (pct > cur.percent) {
                cur.percent = pct;
                cur.unlocked_at = ts;
                cur.imported = imp;
            } else if (pct == cur.percent && ts > 0 && (cur.unlocked_at == 0 || ts < cur.unlocked_at)) {
                cur.unlocked_at = ts;
                cur.imported = imp;
            }
        }
    }

    static void parse_port_txt(const fs::path& p, std::map<int, AchProgress>& into) {
        std::string txt = read_str(p);
        if (txt.empty()) return;
        std::istringstream iss(txt);
        std::string line;
        while (std::getline(iss, line)) {
            int id = 0, pct = 0;
            if (std::sscanf(line.c_str(), "%d %d", &id, &pct) == 2 && id > 0) {
                pct = std::clamp(pct, 0, 100);
                auto& cur = into[id];
                if (pct > cur.percent) cur.percent = pct;
            }
        }
    }

    // Automatically check if all 54 Xbox/PS5 achievements (IDs 1..54) are unlocked -> award Platinum ID 55!
    void evaluate_platinum_locked(bool emit_toast) {
        int earned54 = 0;
        for (int id = 1; id <= 54; ++id) {
            auto it = progress.find(id);
            if (it != progress.end() && it->second.percent >= 100) ++earned54;
        }
        auto& plat = progress[55];
        int pct = (earned54 * 100) / 54;
        if (earned54 >= 54) {
            if (plat.percent < 100) {
                plat.percent = 100;
                plat.unlocked_at = static_cast<int64_t>(std::time(nullptr));
                plat.imported = false;
                if (emit_toast) {
                    if (const auto* def = find_def(55)) {
                        pending_toasts.push_back({
                            55,
                            vicefix_i18n::tr_ach_name(55, def->name),
                            vicefix_i18n::tr_ach_desc(55, def->desc),
                            0, TrophyGrade::Platinum, false
                        });
                    }
                }
            }
        } else if (pct > plat.percent) {
            plat.percent = pct;
        }
    }

    // UI-29: Suppress duplicate built-in achievement overlay popups across LMB, LARP & Vodka ports
    // cleanly without ever disabling achievement progress recording!
    void apply_port_toast_override(const fs::path& active_runner_root) {
        if (!override_port_toasts || active_runner_root.empty()) return;
        std::error_code ec;

        // 1. lmb.toml ([achievements] enabled = false)
        fs::path toml = active_runner_root / "lmb.toml";
        if (fs::is_regular_file(toml, ec)) {
            auto lines = vicefix_gfx::read_all_lines(toml);
            bool in_ach = false, has_sec = false, has_key = false, changed = false;
            for (auto& ln : lines) {
                std::string t = vicefix_gfx::trim_sv(ln);
                if (t.size() >= 3 && t.front() == '[' && t.back() == ']') {
                    in_ach = (vicefix_gfx::lo_str(t) == "[achievements]");
                    if (in_ach) has_sec = true;
                    continue;
                }
                if (in_ach && t.find('=') != std::string::npos) {
                    size_t eq = t.find('=');
                    std::string k = vicefix_gfx::lo_str(vicefix_gfx::trim_sv(std::string_view(t).substr(0, eq)));
                    if (k == "enabled") {
                        has_key = true;
                        if (vicefix_gfx::lo_str(vicefix_gfx::trim_sv(std::string_view(t).substr(eq + 1))) != "false") {
                            ln = "enabled = false";
                            changed = true;
                        }
                    }
                }
            }
            if (!has_sec) {
                if (!lines.empty() && !lines.back().empty()) lines.push_back("");
                lines.push_back("[achievements]");
                lines.push_back("enabled = false");
                changed = true;
            } else if (!has_key) {
                for (size_t i = 0; i < lines.size(); ++i) {
                    if (vicefix_gfx::lo_str(vicefix_gfx::trim_sv(lines[i])) == "[achievements]") {
                        lines.insert(lines.begin() + static_cast<ptrdiff_t>(i + 1), "enabled = false");
                        changed = true;
                        break;
                    }
                }
            }
            if (changed) {
                std::ostringstream oss;
                for (const auto& ln : lines) oss << ln << "\r\n";
                fs::path tmp = toml; tmp += ".tmp";
                std::ofstream out(tmp, std::ios::binary | std::ios::trunc);
                if (out) {
                    std::string s = oss.str();
                    out.write(s.data(), static_cast<std::streamsize>(s.size()));
                    out.close();
                    MoveFileExW(tmp.c_str(), toml.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH);
                }
            }
        }

        // 2. options.ini (LARP / Vodka / Frontier port toast toggle if present)
        fs::path opt = active_runner_root / "options.ini";
        if (fs::is_regular_file(opt, ec)) {
            auto lines = vicefix_gfx::read_all_lines(opt);
            bool changed = false;
            for (auto& ln : lines) {
                std::string t = vicefix_gfx::trim_sv(ln);
                if (t.empty() || t[0] == ';' || t[0] == '#') continue;
                size_t eq = t.find('=');
                if (eq == std::string::npos) continue;
                std::string k = vicefix_gfx::lo_str(vicefix_gfx::trim_sv(std::string_view(t).substr(0, eq)));
                if (k == "achievements_overlay" || k == "achievement_toasts" || k == "achievement_popups") {
                    std::string v = vicefix_gfx::lo_str(vicefix_gfx::trim_sv(std::string_view(t).substr(eq + 1)));
                    if (v != "off" && v != "false" && v != "0") {
                        ln = k + " = off";
                        changed = true;
                    }
                }
            }
            if (changed) {
                std::ofstream out(opt, std::ios::binary | std::ios::trunc);
                for (const auto& ln : lines) out << ln << "\r\n";
            }
        }
    }

    void apply_port_toast_override_all(const std::vector<vicefix_gfx::PortInfo>& ports, const fs::path& active_runner_root) {
        apply_port_toast_override(active_runner_root);
        for (const auto& p : ports) {
            if (!p.root_dir.empty() && p.root_dir != active_runner_root) {
                apply_port_toast_override(p.root_dir);
            }
        }
    }

    void save_vicefix_progress_locked() {
        if (vicefix_ach_file.empty()) return;
        std::error_code ec;
        if (vicefix_ach_file.has_parent_path()) fs::create_directories(vicefix_ach_file.parent_path(), ec);
        std::ostringstream o;
        o << "{\n  \"schema\": 2,\n  \"title_id\": \"7952987A\",\n  \"entries\": {\n";
        bool first = true;
        for (const auto& kv : progress) {
            if (!first) o << ",\n";
            first = false;
            o << "    \"" << kv.first << "\": { \"percent\": " << kv.second.percent
              << ", \"unlocked_at\": " << kv.second.unlocked_at
              << ", \"imported\": " << (kv.second.imported ? "true" : "false") << " }";
        }
        o << "\n  }\n}\n";
        fs::path tmp = vicefix_ach_file; tmp += ".tmp";
        std::ofstream out(tmp, std::ios::binary | std::ios::trunc);
        if (out) {
            std::string s = o.str();
            out.write(s.data(), static_cast<std::streamsize>(s.size()));
            out.close();
            MoveFileExW(tmp.c_str(), vicefix_ach_file.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH);
        }
    }

    // Write merged 1..54 achievement union back to all discovered ports' achievements.json
    int sync_to_all_ports(const std::vector<vicefix_gfx::PortInfo>& ports) {
        std::map<int, AchProgress> snap;
        {
            std::lock_guard<std::mutex> lk(mtx);
            snap = progress;
        }
        int synced = 0;
        for (const auto& p : ports) {
            if (p.title_data_dir.empty()) continue;
            std::error_code ec;
            if (!fs::is_directory(p.title_data_dir, ec)) continue;
            fs::path aj = p.title_data_dir / "achievements.json";
            std::map<int, AchProgress> merged = snap;
            parse_port_json(aj, merged);
            std::ostringstream o;
            o << "{\n  \"schema\": 1,\n  \"title_id\": \"7952987A\",\n  \"seeded_quiet_import\": true,\n  \"entries\": {\n";
            bool first = true;
            for (const auto& kv : merged) {
                if (kv.first < 1 || kv.first > 54) continue;
                if (!first) o << ",\n";
                first = false;
                o << "    \"" << kv.first << "\": { \"percent\": " << kv.second.percent << ", \"unlocked_at\": ";
                if (kv.second.unlocked_at > 0) o << kv.second.unlocked_at;
                else o << "null";
                o << ", \"imported\": " << (kv.second.imported ? "true" : "false") << " }";
            }
            o << "\n  }\n}\n";
            fs::path tmp = aj; tmp += ".tmp";
            std::ofstream out(tmp, std::ios::binary | std::ios::trunc);
            if (out) {
                std::string s = o.str();
                out.write(s.data(), static_cast<std::streamsize>(s.size()));
                out.close();
                if (MoveFileExW(tmp.c_str(), aj.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) synced++;
            }
        }
        return synced;
    }

    void unlock_milestone(int id) {
        const auto* def = find_def(id);
        if (!def) return;
        std::lock_guard<std::mutex> lk(mtx);
        auto& cur = progress[id];
        if (cur.percent >= 100) return;
        cur.percent = 100;
        cur.unlocked_at = static_cast<int64_t>(std::time(nullptr));
        cur.imported = false;
        evaluate_platinum_locked(true);
        save_vicefix_progress_locked();
        pending_toasts.push_back({
            id,
            vicefix_i18n::tr_ach_name(id, def->name),
            vicefix_i18n::tr_ach_desc(id, def->desc),
            def->gamerscore, def->grade, def->is_vicefix
        });
    }

    void queue_test_toast() {
        std::lock_guard<std::mutex> lk(mtx);
        pending_toasts.push_back({
            13,
            vicefix_i18n::tr_ach_name(13, "A Long Road"),
            vicefix_i18n::tr_ach_desc(13, "Attain 100% Game Completion across Leonida."),
            100, TrophyGrade::Gold, false
        });
    }

    bool poll_disk(const std::vector<vicefix_gfx::PortInfo>& ports, bool force = false) {
        uint64_t now = GetTickCount64();
        if (!force && initialized && (now - last_poll_ms) < 1200u) return false;
        last_poll_ms = now;

        uint64_t sig = 14695981039346656037ULL;
        auto mix_file = [&](const fs::path& p) {
            std::error_code ec;
            if (!fs::is_regular_file(p, ec)) return;
            auto sz = fs::file_size(p, ec);
            auto mt = fs::last_write_time(p, ec).time_since_epoch().count();
            sig ^= static_cast<uint64_t>(sz); sig *= 1099511628211ULL;
            sig ^= static_cast<uint64_t>(mt); sig *= 1099511628211ULL;
        };
        mix_file(vicefix_ach_file);
        for (const auto& p : ports) {
            if (!cross_port_sync && !p.is_current) continue;
            mix_file(p.title_data_dir / "achievements.json");
            mix_file(p.title_data_dir / "achievements.txt");
        }
        if (!force && initialized && sig == last_file_sig) return false;
        last_file_sig = sig;

        std::map<int, AchProgress> fresh;
        parse_port_json(vicefix_ach_file, fresh);
        for (const auto& p : ports) {
            if (!cross_port_sync && !p.is_current) continue;
            parse_port_json(p.title_data_dir / "achievements.json", fresh);
            parse_port_txt(p.title_data_dir / "achievements.txt", fresh);
        }

        bool any_new = false;
        std::lock_guard<std::mutex> lk(mtx);
        for (const auto& kv : fresh) {
            auto& old = progress[kv.first];
            if (initialized && old.percent < 100 && kv.second.percent >= 100) {
                if (const auto* def = find_def(kv.first)) {
                    pending_toasts.push_back({
                        def->id,
                        vicefix_i18n::tr_ach_name(def->id, def->name),
                        vicefix_i18n::tr_ach_desc(def->id, def->desc),
                        def->gamerscore, def->grade, def->is_vicefix
                    });
                    any_new = true;
                }
            }
            if (kv.second.percent > old.percent) {
                old = kv.second;
                any_new = true;
            } else if (kv.second.percent == old.percent && kv.second.unlocked_at > 0 && old.unlocked_at == 0) {
                old.unlocked_at = kv.second.unlocked_at;
                old.imported = kv.second.imported;
            }
        }
        evaluate_platinum_locked(initialized);
        if (!initialized) {
            initialized = true;
            save_vicefix_progress_locked();
        } else if (any_new) {
            save_vicefix_progress_locked();
        }
        return any_new;
    }

    StatsBreakdown compute_breakdown() {
        std::lock_guard<std::mutex> lk(mtx);
        StatsBreakdown sb{};
        sb.total_official = 0; sb.gs_total = 0;
        sb.plat_tot = 0; sb.gold_tot = 0; sb.silver_tot = 0; sb.bronze_tot = 0; sb.vf_tot = 0;
        for (const auto& a : catalog()) {
            auto it = progress.find(a.id);
            bool done = (it != progress.end() && it->second.percent >= 100);
            if (a.is_vicefix) {
                sb.vf_tot++;
                if (done) sb.vf_got++;
                continue;
            }
            sb.total_official++;
            sb.gs_total += a.gamerscore;
            if (done) {
                sb.unlocked_official++;
                sb.gs_earned += a.gamerscore;
            }
            if (a.grade == TrophyGrade::Platinum) { sb.plat_tot++; if (done) sb.plat_got++; }
            else if (a.grade == TrophyGrade::Gold) { sb.gold_tot++; if (done) sb.gold_got++; }
            else if (a.grade == TrophyGrade::Silver) { sb.silver_tot++; if (done) sb.silver_got++; }
            else if (a.grade == TrophyGrade::Bronze) { sb.bronze_tot++; if (done) sb.bronze_got++; }
        }
        return sb;
    }

    std::vector<const AchievementDef*> list_for_tab(int tab_idx) const {
        // Tabs: 0=ALL, 1=STORY, 2=EXPLORATION, 3=COMBAT & CRIME, 4=VICEFIX
        std::vector<const AchievementDef*> out;
        for (const auto& a : catalog()) {
            if (tab_idx == 0) {
                if (!a.is_vicefix) out.push_back(&a);
            } else if (tab_idx == 1) {
                if (!a.is_vicefix && std::string(a.category) == "Story") out.push_back(&a);
            } else if (tab_idx == 2) {
                if (!a.is_vicefix && std::string(a.category) == "Exploration") out.push_back(&a);
            } else if (tab_idx == 3) {
                if (!a.is_vicefix && std::string(a.category) == "Combat & Crime") out.push_back(&a);
            } else {
                if (a.is_vicefix) out.push_back(&a);
            }
        }
        return out;
    }

    static std::string format_timestamp(int64_t ts) {
        if (ts <= 0) return vicefix_i18n::tr(vicefix_i18n::Key::AchStatusUnlocked);
        std::time_t tt = static_cast<std::time_t>(ts);
        std::tm local_tm{};
        if (localtime_s(&local_tm, &tt) != 0) return vicefix_i18n::tr(vicefix_i18n::Key::AchStatusUnlocked);
        char buf[64];
        std::strftime(buf, sizeof(buf), "%Y-%m-%d  %H:%M", &local_tm);
        return std::string(vicefix_i18n::tr(vicefix_i18n::Key::AchStatusUnlocked)) + "  ·  " + buf;
    }
};

} // namespace vicefix_ach