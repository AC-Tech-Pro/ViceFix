#pragma once
// ViceFix Native DLC & Deluxe/Ultimate Edition Entitlement Manager (`vicefix_dlc.hpp`)
//
// Exposes the "Enable All DLCs & Deluxe Editions" toggle natively inside `Settings > Game`.
// Coordinates GTA VI 1.0.2.1's verified Xbox Store add-on entitlement IDs across the active
// port and synced ports:
//   * 9PN4LLBR8RCH — Grand Theft Auto VI: Ultimate / Deluxe Edition (`ultimate_edition`)
//   * 9PLVSSH8849X — Grand Theft Auto VI: Vice City Pack (`vice_city_pack`)
//
// Writes cleanly to:
//   1. `<port_root>\lmb.toml` (`[addons]` `ultimate_edition` / `vice_city_pack`)
//   2. `<port_root>\options.ini` (`owned_addons = 9PN4LLBR8RCH,9PLVSSH8849X`)
//   3. `<port_root>\env.ini` (`LARP_OWNED_ADDONS` if present)
// Only activates official entitlement content already present inside the user's game files.

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <algorithm>
#include <cctype>
#include <filesystem>
#include <fstream>
#include <sstream>
#include <string>
#include <string_view>
#include <vector>

namespace vicefix_dlc {

namespace fs = std::filesystem;

inline constexpr const char* kAllAddonIds = "9PN4LLBR8RCH,9PLVSSH8849X";

inline std::string lo_str(std::string s) {
    for (auto& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

inline std::string trim_sv(std::string_view s) {
    size_t a = 0;
    while (a < s.size() && std::isspace(static_cast<unsigned char>(s[a]))) ++a;
    size_t b = s.size();
    while (b > a && std::isspace(static_cast<unsigned char>(s[b - 1]))) --b;
    return std::string(s.substr(a, b - a));
}

inline std::vector<std::string> read_lines(const fs::path& p) {
    std::vector<std::string> out;
    std::ifstream in(p, std::ios::binary);
    if (!in) return out;
    std::string line;
    while (std::getline(in, line)) {
        if (!line.empty() && line.back() == '\r') line.pop_back();
        out.push_back(std::move(line));
    }
    return out;
}

inline bool write_lines(const fs::path& p, const std::vector<std::string>& lines) {
    std::ofstream out(p, std::ios::binary | std::ios::trunc);
    if (!out) return false;
    for (const auto& ln : lines) out << ln << "\r\n";
    return out.good();
}

struct DlcStatus {
    bool all_enabled = false;
    bool ultimate_edition = false;
    bool vice_city_pack = false;
    std::string summary;
};

inline DlcStatus read_status(const fs::path& port_root) {
    DlcStatus st;
    std::error_code ec;

    // 1. Check lmb.toml [addons]
    fs::path toml = port_root / "lmb.toml";
    if (fs::is_regular_file(toml, ec)) {
        bool in_addons = false;
        for (const auto& raw : read_lines(toml)) {
            std::string t = trim_sv(raw);
            if (t.empty() || t[0] == '#') continue;
            if (t.front() == '[' && t.back() == ']') {
                in_addons = (lo_str(t) == "[addons]");
                continue;
            }
            if (!in_addons) continue;
            size_t eq = t.find('=');
            if (eq == std::string::npos) continue;
            std::string k = lo_str(trim_sv(std::string_view(t).substr(0, eq)));
            std::string v = lo_str(trim_sv(std::string_view(t).substr(eq + 1)));
            bool on = (v == "true" || v == "1" || v == "on");
            if (k == "ultimate_edition") st.ultimate_edition = on;
            else if (k == "vice_city_pack") st.vice_city_pack = on;
        }
    }

    // 2. Check options.ini owned_addons
    fs::path opt = port_root / "options.ini";
    if (fs::is_regular_file(opt, ec)) {
        for (const auto& raw : read_lines(opt)) {
            std::string t = trim_sv(raw);
            if (t.empty() || t[0] == ';' || t[0] == '#') continue;
            size_t eq = t.find('=');
            if (eq == std::string::npos) continue;
            std::string k = lo_str(trim_sv(std::string_view(t).substr(0, eq)));
            if (k == "owned_addons") {
                std::string v = lo_str(trim_sv(std::string_view(t).substr(eq + 1)));
                if (v.find("9pn4llbr8rch") != std::string::npos) st.ultimate_edition = true;
                if (v.find("9plvssh8849x") != std::string::npos) st.vice_city_pack = true;
            }
        }
    }

    st.all_enabled = st.ultimate_edition && st.vice_city_pack;
    if (st.all_enabled) {
        st.summary = "Active: Ultimate / Deluxe Edition + Vice City Pack (9PN4LLBR8RCH, 9PLVSSH8849X)";
    } else if (st.ultimate_edition || st.vice_city_pack) {
        st.summary = st.ultimate_edition ? "Partial: Ultimate Edition only" : "Partial: Vice City Pack only";
    } else {
        st.summary = "Disabled (Standard Edition entitlements only)";
    }
    return st;
}

inline bool set_all_dlcs_enabled(const fs::path& port_root, bool enable, std::string& out_msg) {
    std::error_code ec;
    bool touched = false;

    // 1. Update lmb.toml [addons]
    fs::path toml = port_root / "lmb.toml";
    if (fs::is_regular_file(toml, ec)) {
        auto lines = read_lines(toml);
        auto set_key = [&](const std::string& key, const std::string& val_expr) {
            bool in_sec = false;
            int sec_end = -1;
            for (int i = 0; i < static_cast<int>(lines.size()); ++i) {
                std::string t = trim_sv(lines[i]);
                if (lo_str(t) == "[addons]") { in_sec = true; sec_end = i + 1; continue; }
                if (in_sec && !t.empty() && t[0] == '[') break;
                if (in_sec) {
                    if (!t.empty()) sec_end = i + 1;
                    size_t eq = t.find('=');
                    if (eq != std::string::npos && lo_str(trim_sv(std::string_view(t).substr(0, eq))) == key) {
                        lines[i] = key + " = " + val_expr;
                        return;
                    }
                }
            }
            if (sec_end >= 0) {
                lines.insert(lines.begin() + sec_end, key + " = " + val_expr);
            } else {
                lines.push_back("");
                lines.push_back("[addons]");
                lines.push_back(key + " = " + val_expr);
            }
        };
        set_key("ultimate_edition", enable ? "true" : "false");
        set_key("vice_city_pack", enable ? "true" : "false");
        if (write_lines(toml, lines)) touched = true;
    }

    // 2. Update options.ini owned_addons
    fs::path opt = port_root / "options.ini";
    if (fs::is_regular_file(opt, ec)) {
        auto lines = read_lines(opt);
        bool replaced = false;
        for (auto& ln : lines) {
            std::string t = trim_sv(ln);
            if (t.empty() || t[0] == ';' || t[0] == '#') continue;
            size_t eq = t.find('=');
            if (eq != std::string::npos && lo_str(trim_sv(std::string_view(t).substr(0, eq))) == "owned_addons") {
                ln = std::string("owned_addons = ") + (enable ? kAllAddonIds : "off");
                replaced = true;
                break;
            }
        }
        if (!replaced) {
            lines.push_back("");
            lines.push_back(std::string("owned_addons = ") + (enable ? kAllAddonIds : "off"));
        }
        if (write_lines(opt, lines)) touched = true;
    }

    // 3. Also update env.ini if present
    fs::path env_ini = port_root / "env.ini";
    if (fs::is_regular_file(env_ini, ec)) {
        auto lines = read_lines(env_ini);
        bool replaced = false;
        for (auto& ln : lines) {
            std::string t = trim_sv(ln);
            if (t.empty() || t[0] == '#') continue;
            size_t eq = t.find('=');
            if (eq != std::string::npos && trim_sv(std::string_view(t).substr(0, eq)) == "LARP_OWNED_ADDONS") {
                ln = std::string("LARP_OWNED_ADDONS = ") + (enable ? kAllAddonIds : "");
                replaced = true;
                break;
            }
        }
        if (!replaced && enable) lines.push_back(std::string("LARP_OWNED_ADDONS = ") + kAllAddonIds);
        write_lines(env_ini, lines);
    }

    out_msg = enable
        ? "All DLCs & Deluxe Editions enabled (Ultimate Edition + Vice City Pack). Restart game if first activation."
        : "DLC & Deluxe Edition entitlements disabled (reverts to Standard Edition on next restart).";
    return touched;
}

} // namespace vicefix_dlc
