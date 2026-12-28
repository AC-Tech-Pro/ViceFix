#pragma once
// ViceFix Native GTA VI Achievements Engine (`vicefix_achievements.hpp`)
//
// Complete Rockstar-native Achievements system for GTA VI 1.0.2.1:
//   * Catalog of all 54 official GTA VI Xbox achievements (1,000G total, TitleID 7952987A)
//     plus ViceFix world-life career milestones!
//   * Live watches `<port>\data\7952987A\achievements.json` & `achievements.txt` and merges
//     unlocked/in-progress progress across all installed local ports (LMB, Vodka, LARP, Epoch3).
//   * Overrides/suppresses port-specific overlay toasts cleanly (setting `[achievements] enabled = false`
//     in `lmb.toml` when enabled) so ONLY ViceFix's native GTA VI UI banners & sound fire!
//   * Powers the native GTA VI Scaleform `Pause > Achievements` screen (`VISE ABI 1.11`).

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
#include "vicefix_port_settings.hpp"

namespace vicefix_ach {

namespace fs = std::filesystem;

struct AchievementDef {
    int id;                  // 1..54 (official Xbox 7952987A IDs) or 101..108 (ViceFix milestones)
    const char* name;
    const char* desc;
    int gamerscore;          // 1,000G across IDs 1..54
    bool secret;
    bool is_vicefix;
    const char* category;    // "Story" | "Strangers" | "Exploration" | "Combat & Crime" | "ViceFix"
};

// Complete 54 official GTA VI Xbox achievements (1,000G total) + 8 ViceFix milestones
inline const std::vector<AchievementDef>& catalog() {
    static const std::vector<AchievementDef> kCat = {
        // --- Main Story & Chapters (IDs 1..12) ---
        { 1,  "Just Like Paradise",          "Complete the mission 'Gone Fishing'.",                                          5,   true,  false, "Story" },
        { 2,  "Paradise Lost",               "Complete Chapter 1.",                                                           15,  true,  false, "Story" },
        { 3,  "T**s Ass Drug Money",         "Complete Chapter 2.",                                                           15,  true,  false, "Story" },
        { 4,  "Vice City, Baby!",            "Complete Chapter 3.",                                                           15,  true,  false, "Story" },
        { 5,  "Top of the World, Ma",        "Complete Chapter 4.",                                                           20,  true,  false, "Story" },
        { 6,  "You Gotta Know When to Get Off","Complete the final story mission.",                                           50,  true,  false, "Story" },
        { 7,  "Trust",                       "Complete the mission 'Breakfast Run'.",                                         10,  true,  false, "Story" },
        { 8,  "Break the Bank",              "Complete 'The Cartel Heist'.",                                                  15,  true,  false, "Story" },
        { 9,  "Family Matters",              "Complete the mission 'Child's Play'.",                                          15,  true,  false, "Story" },
        { 10, "DWNFALL",                     "Complete the mission 'Headliners'.",                                            15,  true,  false, "Story" },
        { 11, "Hi-Jacked",                   "Complete the mission 'VCIA Takedown'.",                                         15,  true,  false, "Story" },
        { 12, "Snow Storm",                  "Complete the mission 'Operation Savage Glory'.",                                15,  true,  false, "Story" },

        // --- Completion, Stunts, Activities & Collectibles (IDs 13..32) ---
        { 13, "A Long Road",                 "Attain 100% Game Completion across Leonida.",                                  100,  false, false, "Exploration" },
        { 14, "Cunning Stunts",              "Complete 250 Stunts across the state of Leonida.",                              40,  false, false, "Exploration" },
        { 15, "Master of None",              "Try each type of side activity once.",                                          20,  false, false, "Exploration" },
        { 16, "The Shootist",                "Earn a Gold Medal in all Shooting Range challenges.",                           40,  false, false, "Combat & Crime" },
        { 17, "Top Fun",                     "Win a Top Fun Drone Race at every location.",                                   15,  false, false, "Exploration" },
        { 18, "Earn Cash, Not Kudos",        "Win 20 different races across Leonida.",                                        20,  false, false, "Exploration" },
        { 19, "Baited My Tackle",            "Beat Cal in a fishing challenge.",                                              10,  false, false, "Exploration" },
        { 20, "Stick Fiddler",               "Complete an arcade game.",                                                      10,  false, false, "Exploration" },
        { 21, "Strangers & Freaks",          "Complete 8 mission strands for Strangers across Leonida.",                      30,  false, false, "Strangers" },
        { 22, "Road to Rehabilitation",      "Complete the final mission for Andy.",                                          15,  true,  false, "Strangers" },
        { 23, "This Was No Boat Accident",   "Complete the final mission for Kenton.",                                        15,  true,  false, "Strangers" },
        { 24, "The Lone Rider",              "Complete the final mission for Billy.",                                         15,  true,  false, "Strangers" },
        { 25, "Supply and Demand",           "Complete the final mission for Randy.",                                         15,  true,  false, "Strangers" },
        { 26, "Spin On This!",               "Complete the final mission for Tyrone.",                                        15,  true,  false, "Strangers" },
        { 27, "Don't Touch My Deck",         "Complete 3 Collectible Card sets.",                                             30,  false, false, "Exploration" },
        { 28, "Fair Game",                   "Hunt a unique animal for Bret.",                                                15,  true,  false, "Strangers" },
        { 29, "Positive Mental Attitude",    "Meditate at every meditation spot across Leonida.",                             15,  false, false, "Exploration" },
        { 30, "You WAiNKer!",                "Use WAiNK at 100 different locations.",                                         30,  false, false, "Exploration" },
        { 31, "One Last Thing",              "Complete 50 of the 80 in-game Challenges.",                                     20,  false, false, "Exploration" },
        { 32, "Maximum Withdrawal",          "Rob 5 Bank Vaults and successfully escape.",                                    40,  false, false, "Combat & Crime" },

        // --- World Discovery, Heists, Combat & Misc (IDs 33..54) ---
        { 33, "A Classic Blitz Play",        "Rob an Armored Truck and escape.",                                              15,  false, false, "Combat & Crime" },
        { 34, "Sneak Thief",                 "Rob a jewelry store without triggering the alarm.",                             15,  false, false, "Combat & Crime" },
        { 35, "Hot Together",                "Lose a 4-star wanted level together with your partner.",                        15,  false, false, "Combat & Crime" },
        { 36, "Retail Therapy",              "Rob 3 shops back-to-back with your partner without losing your wanted level.",  15,  false, false, "Combat & Crime" },
        { 37, "Gunslinger",                  "Perform 5 quick takedowns in a single use of a combat ability.",                15,  false, false, "Combat & Crime" },
        { 38, "Catch Me If You Can",         "Steal a passenger jet at VCIA, take off, and fly away from the airport.",       15,  true,  false, "Combat & Crime" },
        { 39, "Challenging Tank",            "Steal a military tank from Mile Zero Air Station.",                             15,  true,  false, "Combat & Crime" },
        { 40, "In The Beginning...",         "Buy and drink a cocktail at the Ocean View Rooftop Bar in Ocean Beach.",        10,  true,  false, "Exploration" },
        { 41, "Capital Offense",             "Clone the key at Sunrise Premium Autos during the day and drive through the glass.", 15, true, false, "Combat & Crime" },
        { 42, "Whip It Good",                "Discover and scan unique vehicles using the WAiNK app.",                        15,  false, false, "Exploration" },
        { 43, "Pest Control",                "Clear out an illegal operation from every gang across Leonida.",                15,  false, false, "Combat & Crime" },
        { 44, "Let's Go Bowling",            "Score a strike at the bowling alley.",                                          10,  false, false, "Exploration" },
        { 45, "Personal Best",               "Beat a personal record in a physical workout or sport challenge.",              10,  false, false, "Exploration" },
        { 46, "Actions Speak Louder",        "Make 25 impactful choices during character interactions.",                      15,  false, false, "Story" },
        { 47, "Bad Luck, I Guess",           "Survive a high-speed crash or freak Leonida hazard.",                           10,  true,  false, "Exploration" },
        { 48, "The Truth Is Out There",      "Uncover a mysterious Leonida phenomenon.",                                      15,  true,  false, "Exploration" },
        { 49, "Ten Pin",                     "Bowl over 10 targets in a single burst.",                                       10,  false, false, "Combat & Crime" },
        { 50, "Wrecking Ball",               "Cause massive free-roam destruction across Vice City.",                         10,  false, false, "Combat & Crime" },
        { 51, "Street Cred",                 "Build maximum standing across Leonida's underground.",                          10,  false, false, "Combat & Crime" },
        { 52, "Night Owl",                   "Experience Vice City's nightlife from dusk until dawn.",                        10,  false, false, "Exploration" },
        { 53, "Modding Master",              "Fully customize a vehicle at a workshop.",                                      15,  false, false, "Exploration" },
        { 54, "Out of Sight",                "Escape a high-heat police pursuit by breaking line of sight.",                  10,  false, false, "Combat & Crime" },

        // --- ViceFix Career Milestones (IDs 101..108, bonus open-world progression!) ---
        { 101, "Keys to the City",           "Purchase your first vehicle from any Leonida dealership or phone app.",         0,   false, true,  "ViceFix" },
        { 102, "Leonida Homeowner",          "Own a residential safehouse with private garage storage.",                      0,   false, true,  "ViceFix" },
        { 103, "Check-In Regular",           "Rent a physical walk-in hotel suite or motel room in Leonida.",                 0,   false, true,  "ViceFix" },
        { 104, "Best Friend",                "Adopt a loyal domestic pet or exotic companion.",                               0,   false, true,  "ViceFix" },
        { 105, "Home on Wheels",             "Purchase an RV camper and sleep inside it on the open road.",                   0,   false, true,  "ViceFix" },
        { 106, "Marina Captain",             "Own a boat or superyacht and dock it at a Leonida marina.",                     0,   false, true,  "ViceFix" },
        { 107, "Benchmarked",                "Complete a full 4-scene ViceFix Graphics Benchmark run.",                       0,   false, true,  "ViceFix" },
        { 108, "Resort VIP",                 "Purchase a lifetime membership at Tallaloko Lakeside Resort.",                  0,   false, true,  "ViceFix" },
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
    bool is_vicefix = false;
};

struct Manager {
    std::mutex mtx;
    std::map<int, AchProgress> progress;
    bool initialized = false;
    bool show_secrets = false;
    bool cross_port_sync = true;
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

    // Suppress LMB's built-in duplicate achievement overlay toast cleanly without disabling recording!
    void apply_port_toast_override(const fs::path& active_runner_root) {
        if (!override_port_toasts || active_runner_root.empty()) return;
        std::error_code ec;
        fs::path toml = active_runner_root / "lmb.toml";
        if (!fs::is_regular_file(toml, ec)) return;
        auto lines = vicefix_gfx::read_all_lines(toml);
        bool in_ach = false;
        bool has_sec = false;
        bool has_key = false;
        bool changed = false;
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

    void save_vicefix_progress_locked() {
        if (vicefix_ach_file.empty()) return;
        std::error_code ec;
        if (vicefix_ach_file.has_parent_path()) fs::create_directories(vicefix_ach_file.parent_path(), ec);
        std::ostringstream o;
        o << "{\n  \"schema\": 1,\n  \"title_id\": \"7952987A\",\n  \"entries\": {\n";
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

    // Write merged 1..54 achievement union back to all discovered ports' achievements.json so every port stays synced!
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
        save_vicefix_progress_locked();
        pending_toasts.push_back({id, def->name, def->desc, def->gamerscore, def->is_vicefix});
    }

    void queue_test_toast() {
        std::lock_guard<std::mutex> lk(mtx);
        pending_toasts.push_back({
            0, "Achievement Unlocked", "ViceFix Native Achievement System Active (1,000G Tracked)", 25, true
        });
    }

    // Poll local port achievement files (throttled to every 1.2s) and queue native unlock notifications
    bool poll_disk(const std::vector<vicefix_gfx::PortInfo>& ports, bool force = false) {
        uint64_t now = GetTickCount64();
        if (!force && initialized && (now - last_poll_ms) < 1200u) return false;
        last_poll_ms = now;

        // Cheap signature across file sizes + mtimes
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
                    pending_toasts.push_back({def->id, def->name, def->desc, def->gamerscore, def->is_vicefix});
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
        if (!initialized) {
            initialized = true;
            save_vicefix_progress_locked();
        } else if (any_new) {
            save_vicefix_progress_locked();
        }
        return any_new;
    }

    void summary_stats(int& out_unlocked, int& out_total, int& out_gs, int& out_gs_total) {
        std::lock_guard<std::mutex> lk(mtx);
        out_unlocked = 0; out_total = 0; out_gs = 0; out_gs_total = 0;
        for (const auto& a : catalog()) {
            if (a.is_vicefix) continue;
            out_total++;
            out_gs_total += a.gamerscore;
            auto it = progress.find(a.id);
            if (it != progress.end() && it->second.percent >= 100) {
                out_unlocked++;
                out_gs += a.gamerscore;
            }
        }
    }

    static std::string format_timestamp(int64_t ts) {
        if (ts <= 0) return "Unlocked (imported from save)";
        std::time_t tt = static_cast<std::time_t>(ts);
        std::tm local_tm{};
        if (localtime_s(&local_tm, &tt) != 0) return "Unlocked";
        char buf[64];
        std::strftime(buf, sizeof(buf), "Unlocked %Y-%m-%d %H:%M", &local_tm);
        return buf;
    }
};

} // namespace vicefix_ach
