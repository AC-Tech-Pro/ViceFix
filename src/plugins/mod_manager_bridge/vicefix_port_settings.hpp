#pragma once
// ViceFix Native Graphics & Display Settings Engine + Cross-Port Video Copier (`vicefix_port_settings.hpp`)
//
// Reads EVERY graphics & display setting offered by the active GTA VI port (`settings.ini` merged
// over `settings-template.ini`), builds a 100% Rockstar-native GTA VI Scaleform `GRAPHICS & DISPLAY`
// screen (`VISE ABI 1.11 settings_page_*`) organized into clean categories with full descriptions,
// commits edits atomically with `settings.ini.lock` (identical to `gamesettings.ps1`), overrides the
// port's F10 settings live, triggers the locked 4-scene Graphics Benchmark, AND copies/imports video
// settings cleanly across all installed ports (LMB, Vodka, LARP, Epoch3) while respecting each port's
// supported keys and allowed values.

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <algorithm>
#include <cctype>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <map>
#include <mutex>
#include <set>
#include <sstream>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

#include "vise.h"
#include "vise/game_ui.hpp"

#pragma comment(lib, "advapi32.lib")

namespace vicefix_gfx {

namespace fs = std::filesystem;

struct PortInfo {
    std::string id;           // e.g. "larp-more-better", "vodka", "larp", "larp-epoch3-frontier"
    std::string display_name; // e.g. "LMB (larp-more-better)", "Vodka", "LARP"
    fs::path root_dir;        // %LOCALAPPDATA%\<port>
    fs::path title_data_dir;  // <root>\data\7952987A
    fs::path settings_ini;    // <root>\data\7952987A\settings.ini
    fs::path template_ini;    // <root>\bin\settings-template.ini (optional)
    bool is_current = false;
    bool has_settings = false;
};

struct SettingDef {
    std::string section; // "[picture]" | "[untested]" | "[layer]"
    std::string key;
    std::string value;
    std::string label;
    std::string about;
    std::string when;
    std::vector<std::string> items; // curated <= 128 allowed values (first is usually "default")
    std::set<std::string> valid_raw; // exact lowercase allowed values (or empty if range/freeform)
    bool is_numeric_range = false;
    double range_min = 0.0;
    double range_max = 0.0;
};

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

inline std::string strip_inline_comment(std::string_view s) {
    size_t p = s.find_first_of(";#");
    if (p != std::string_view::npos) s = s.substr(0, p);
    return trim_sv(s);
}

inline std::string nice_port_name(const std::string& folder) {
    std::string lo = lo_str(folder);
    if (lo == "larp-more-better") return "LMB (larp-more-better)";
    if (lo == "vodka") return "Vodka";
    if (lo == "larp") return "LARP";
    if (lo == "larp-epoch3-frontier") return "LARP Epoch3 Frontier";
    return folder;
}

inline std::string nice_val_label(const std::string& raw) {
    if (raw.empty()) return "Default";
    std::string lo = lo_str(raw);
    if (lo == "default") return "Default";
    if (lo == "off") return "Off";
    if (lo == "on") return "On";
    if (lo == "low") return "Low";
    if (lo == "medium") return "Medium";
    if (lo == "high") return "High";
    if (lo == "ultra") return "Ultra";
    if (lo == "ultra+") return "Ultra+";
    if (lo == "dlss") return "NVIDIA DLSS";
    if (lo == "dlss-rr") return "DLSS + Ray Reconstruction";
    if (lo == "fsr") return "AMD FSR";
    if (lo == "xess") return "Intel XeSS";
    if (lo == "dittosr") return "DittoSR";
    if (lo == "mvfg") return "MVFG";
    if (lo == "skodar") return "Skodar (DLSS)";
    if (lo == "boost") return "On + Boost";
    if (lo == "native") return "Native (DLAA / AA)";
    if (lo == "ultra quality") return "Ultra Quality";
    if (lo == "quality") return "Quality";
    if (lo == "balanced") return "Balanced";
    if (lo == "performance") return "Performance";
    if (lo == "ultra performance") return "Ultra Performance";
    if (lo == "borderless") return "Borderless";
    if (lo == "windowed") return "Windowed";
    if (lo == "unlimited") return "Unlimited";
    if (lo == "screen edges") return "Screen Edges";
    if (lo == "centered") return "Centered 16:9";
    if (lo == "full") return "Full";
    if (lo == "display") return "Display Peak";
    if (lo == "auto") return "Auto";
    if (lo == "none") return "None";
    if (lo == "rcas") return "AMD RCAS";
    if (lo == "cas") return "AMD CAS";
    if (lo == "renodrt") return "RenoDRT";
    if (lo == "renodx") return "RenoDX";
    if (lo == "aces") return "ACES";
    if (lo == "dice") return "DICE";
    if (lo == "reinhard") return "Reinhard";
    if (lo == "psychov") return "PsychoV";
    if (lo == "game") return "Game Native";
    if (lo == "oklab") return "OKLab";
    if (lo == "ictcp") return "ICtCp";
    if (lo == "dtucs") return "Darktable UCS";
    if (lo == "quick") return "Quick";
    if (lo == "classic") return "Classic";
    if (lo == "simple") return "Simple";
    if (lo == "sharp") return "Sharp";
    if (lo == "d" || lo == "e" || lo == "f") {
        std::string up = raw;
        up[0] = static_cast<char>(std::toupper(static_cast<unsigned char>(up[0])));
        return "Preset " + up;
    }
    std::string out = raw;
    if (!out.empty() && out[0] >= 'a' && out[0] <= 'z') {
        out[0] = static_cast<char>(out[0] - 'a' + 'A');
    }
    return out;
}

inline std::vector<std::string> read_all_lines(const fs::path& p) {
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

// Parse one settings.ini / settings-template.ini file extracting Rockstar-grade labels,
// descriptions, allowed values, and live-vs-restart timing directly from port comments.
inline std::vector<SettingDef> parse_settings_file(const fs::path& p) {
    std::vector<SettingDef> out;
    auto lines = read_all_lines(p);
    if (lines.empty()) return out;

    std::string section;
    for (size_t i = 0; i < lines.size(); ++i) {
        std::string l = trim_sv(lines[i]);
        if (l.empty()) continue;
        if (l.size() >= 3 && l.front() == '[' && l.back() == ']') {
            section = l.substr(1, l.size() - 2);
            continue;
        }
        if (l[0] == ';' || l[0] == '#') continue;
        size_t eq = l.find('=');
        if (eq == std::string::npos) continue;

        std::string key = lo_str(trim_sv(std::string_view(l).substr(0, eq)));
        std::string val = strip_inline_comment(std::string_view(l).substr(eq + 1));
        if (key.empty()) continue;

        SettingDef def;
        def.section = section;
        def.key = key;
        def.value = val;
        def.label = key;
        // Fallback nice label from snake_case
        {
            std::string nl = key;
            bool cap = true;
            for (char& ch : nl) {
                if (ch == '_') { ch = ' '; cap = true; }
                else if (cap) { ch = static_cast<char>(std::toupper(static_cast<unsigned char>(ch))); cap = false; }
            }
            def.label = nl;
        }

        // Check preceding two comment lines:
        //   ; Label. About description.
        //   ; Values: default, a, b. When it takes effect.
        std::string c1 = (i >= 2) ? trim_sv(lines[i - 2]) : "";
        std::string c2 = (i >= 1) ? trim_sv(lines[i - 1]) : "";
        if (c2.size() > 9 && c2[0] == ';') {
            std::string body2 = trim_sv(std::string_view(c2).substr(1));
            if (body2.rfind("Values:", 0) == 0) {
                std::string rest = trim_sv(std::string_view(body2).substr(7));
                // Find the sentence period ending the Values list (". Takes effect..." / ". Skodar...")
                size_t end_vals = std::string::npos;
                for (size_t pos = 0; pos + 1 < rest.size(); ++pos) {
                    if (rest[pos] == '.' && rest[pos + 1] == ' ') {
                        char nxt = rest[pos + 2 < rest.size() ? pos + 2 : pos + 1];
                        if (nxt >= 'A' && nxt <= 'Z') { end_vals = pos; break; }
                    }
                }
                std::string vals_part = (end_vals != std::string::npos) ? rest.substr(0, end_vals) : rest;
                if (end_vals != std::string::npos && end_vals + 2 < rest.size()) {
                    def.when = trim_sv(std::string_view(rest).substr(end_vals + 2));
                }
                // Split comma-separated tokens
                std::vector<std::string> raw_items;
                std::istringstream vss(vals_part);
                std::string tok;
                while (std::getline(vss, tok, ',')) {
                    std::string tv = trim_sv(tok);
                    if (!tv.empty()) raw_items.push_back(tv);
                }

                // Expand concise "80 to 500" / "0 to 30" / "0 to 4" range specs or decimate > 120 items
                std::vector<std::string> expanded;
                for (const auto& ri : raw_items) {
                    size_t to_pos = ri.find(" to ");
                    if (to_pos != std::string::npos) {
                        double a = std::atof(ri.substr(0, to_pos).c_str());
                        double b = std::atof(ri.substr(to_pos + 4).c_str());
                        if (b > a) {
                            def.is_numeric_range = true;
                            def.range_min = a;
                            def.range_max = b;
                            double span = b - a;
                            int step = 1;
                            if (span > 100.0) step = 10;
                            else if (span > 50.0) step = 5;
                            for (int v = static_cast<int>(std::round(a)); v <= static_cast<int>(std::round(b)); v += step) {
                                expanded.push_back(std::to_string(v));
                            }
                            if (expanded.empty() || expanded.back() != std::to_string(static_cast<int>(std::round(b))))
                                expanded.push_back(std::to_string(static_cast<int>(std::round(b))));
                        }
                    } else if (ri.find("folder") == std::string::npos) {
                        expanded.push_back(ri);
                    }
                }

                for (const auto& ex : expanded) def.valid_raw.insert(lo_str(ex));

                // Cap VISE_SETTINGS_ROW_LIST to <= 120 options (keeping "default", current value, and clean stride)
                if (expanded.size() > 110) {
                    std::vector<std::string> sampled;
                    size_t stride = (expanded.size() + 89) / 90;
                    for (size_t idx = 0; idx < expanded.size(); ++idx) {
                        if (idx == 0 || idx == expanded.size() - 1 || (idx % stride == 0) ||
                            lo_str(expanded[idx]) == lo_str(val) || expanded[idx] == "1.00" || expanded[idx] == "100") {
                            sampled.push_back(expanded[idx]);
                        }
                    }
                    def.items = std::move(sampled);
                } else {
                    def.items = std::move(expanded);
                }

                // Extract Label + About from c1
                if (c1.size() > 2 && c1[0] == ';') {
                    std::string body1 = trim_sv(std::string_view(c1).substr(1));
                    size_t dot = body1.find(". ");
                    if (dot != std::string::npos) {
                        def.label = trim_sv(std::string_view(body1).substr(0, dot));
                        def.about = trim_sv(std::string_view(body1).substr(dot + 2));
                    } else {
                        if (!body1.empty() && body1.back() == '.') body1.pop_back();
                        def.label = body1;
                    }
                }
            }
        }

        // Fill well-known option sets for uncommented Vodka/LMB keys
        if (def.items.empty()) {
            if (key == "anisotropic_filtering" || key == "full_reflections" || key == "rain_fix" ||
                key == "perf_alerts" || key == "neural_rendering" || key == "frame_warp" ||
                key == "dlss_nr" || key == "rt_gi_ultra" || key == "rr_raw") {
                def.items = {"default", "off", "on"};
            } else if (key == "texture_sharpness") {
                def.items = {"default", "off", "normal", "sharp"};
            } else if (key == "perf_overlay") {
                def.items = {"default", "off", "simple", "full"};
            } else if (key == "neural_rendering_scale") {
                def.items = {"default", "50%", "67%", "75%", "85%", "100%"};
            } else if (key == "frame_warp_reach") {
                def.items = {"default", "low", "medium", "high"};
            } else if (key == "dlss_nr_build") {
                def.items = {"default", "fp8", "fp16"};
            } else if (key == "dlss_nr_intensity" || key == "dlss_nr_structure" || key == "dlss_nr_tone" || key == "dlss_nr_skin") {
                def.items = {"default", "0", "10", "20", "30", "40", "50", "60", "70", "80", "90", "100"};
            }
            for (const auto& it : def.items) def.valid_raw.insert(lo_str(it));
        }

        // Ensure current value is always selectable in the dropdown
        if (!val.empty() && !def.items.empty()) {
            std::string vlo = lo_str(val);
            bool present = false;
            for (const auto& it : def.items) { if (lo_str(it) == vlo) { present = true; break; } }
            if (!present) def.items.push_back(val);
        }

        out.push_back(std::move(def));
    }
    return out;
}

inline std::vector<SettingDef> load_port_settings(const fs::path& settings_ini, const fs::path& template_ini) {
    std::error_code ec;
    auto cur = fs::is_regular_file(settings_ini, ec) ? parse_settings_file(settings_ini) : std::vector<SettingDef>{};
    if (!fs::is_regular_file(template_ini, ec)) return cur;

    auto tmpl = parse_settings_file(template_ini);
    std::unordered_map<std::string, SettingDef> cur_map;
    for (const auto& r : cur) cur_map[r.key] = r;

    std::vector<SettingDef> merged;
    std::set<std::string> seen;
    for (auto& t : tmpl) {
        auto it = cur_map.find(t.key);
        if (it != cur_map.end()) {
            t.value = it->second.value;
            if (!t.value.empty() && !t.items.empty()) {
                std::string vlo = lo_str(t.value);
                bool ok = false;
                for (const auto& x : t.items) if (lo_str(x) == vlo) { ok = true; break; }
                if (!ok) t.items.push_back(t.value);
            }
        }
        seen.insert(t.key);
        merged.push_back(std::move(t));
    }
    for (auto& r : cur) {
        if (!seen.count(r.key)) merged.push_back(std::move(r));
    }
    return merged;
}

// Atomic lockfile write matching `gamesettings.ps1` (`settings.ini.lock` + staged temp + ReplaceFileW)
inline bool write_settings_ini_atomic(const fs::path& settings_ini,
                                      const std::map<std::string, std::string>& updates,
                                      const fs::path& template_ini = {}) {
    if (settings_ini.empty() || updates.empty()) return false;
    std::error_code ec;
    if (settings_ini.has_parent_path()) fs::create_directories(settings_ini.parent_path(), ec);

    // Acquire exclusive lockfile (retry up to 3s)
    fs::path lock_path = settings_ini;
    lock_path += ".lock";
    HANDLE hlock = INVALID_HANDLE_VALUE;
    for (int attempt = 0; attempt < 150; ++attempt) {
        hlock = CreateFileW(lock_path.c_str(), GENERIC_READ | GENERIC_WRITE, 0, nullptr,
                            OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
        if (hlock != INVALID_HANDLE_VALUE) break;
        DWORD err = GetLastError();
        if (err != ERROR_SHARING_VIOLATION && err != ERROR_LOCK_VIOLATION) break;
        Sleep(20);
    }

    auto unlock = [&]() {
        if (hlock != INVALID_HANDLE_VALUE) { CloseHandle(hlock); hlock = INVALID_HANDLE_VALUE; }
    };

    fs::path src = fs::is_regular_file(settings_ini, ec) ? settings_ini : template_ini;
    auto lines = fs::is_regular_file(src, ec) ? read_all_lines(src) : std::vector<std::string>{};

    for (const auto& kv : updates) {
        std::string k_lo = lo_str(kv.first);
        std::string new_line = kv.first + " = " + kv.second;
        bool replaced = false;
        for (int i = static_cast<int>(lines.size()) - 1; i >= 0; --i) {
            std::string t = trim_sv(lines[i]);
            if (t.empty() || t[0] == ';' || t[0] == '#' || t[0] == '[') continue;
            size_t eq = t.find('=');
            if (eq == std::string::npos) continue;
            if (lo_str(trim_sv(std::string_view(t).substr(0, eq))) == k_lo) {
                lines[i] = new_line;
                replaced = true;
                break;
            }
        }
        if (!replaced) {
            if (!lines.empty() && !lines.back().empty()) lines.push_back("");
            lines.push_back(new_line);
        }
    }

    std::ostringstream oss;
    for (const auto& ln : lines) oss << ln << "\r\n";
    std::string data = oss.str();

    fs::path staged = settings_ini;
    staged += ".vicefix.tmp";
    {
        std::ofstream out(staged, std::ios::binary | std::ios::trunc);
        if (!out) { unlock(); return false; }
        out.write(data.data(), static_cast<std::streamsize>(data.size()));
        out.flush();
        if (!out.good()) { unlock(); fs::remove(staged, ec); return false; }
    }

    bool ok = false;
    if (fs::is_regular_file(settings_ini, ec)) {
        ok = (ReplaceFileW(settings_ini.c_str(), staged.c_str(), nullptr, REPLACEFILE_IGNORE_MERGE_ERRORS, nullptr, nullptr) != 0);
    }
    if (!ok) {
        ok = (MoveFileExW(staged.c_str(), settings_ini.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH) != 0);
    }
    if (!ok) fs::remove(staged, ec);
    unlock();
    return ok;
}

// Discover all GTA VI ports installed under %LOCALAPPDATA% (+ active runner root)
inline std::vector<PortInfo> discover_ports(const fs::path& active_runner_root, const fs::path& active_settings_ini) {
    std::vector<PortInfo> out;
    std::set<std::string> seen_paths;
    std::error_code ec;

    auto norm_key = [&](const fs::path& p) {
        std::error_code e2;
        fs::path cp = fs::weakly_canonical(p, e2);
        return lo_str((e2 ? p : cp).string());
    };

    std::string cur_root_k = active_runner_root.empty() ? "" : norm_key(active_runner_root);
    std::string cur_ini_k = active_settings_ini.empty() ? "" : norm_key(active_settings_ini);

    auto consider_root = [&](const fs::path& root, bool force_current) {
        if (root.empty() || !fs::is_directory(root, ec)) return;
        fs::path tdir = root / "data" / "7952987A";
        fs::path sini = tdir / "settings.ini";
        fs::path tini = root / "bin" / "settings-template.ini";
        if (!fs::is_regular_file(tini, ec) && fs::is_regular_file(root / "settings-template.ini", ec)) {
            tini = root / "settings-template.ini";
        }
        fs::path saves = tdir / "saves";
        bool has_s = fs::is_regular_file(sini, ec) || fs::is_regular_file(tini, ec) ||
                     fs::is_regular_file(root / "lmb.toml", ec) || fs::is_regular_file(root / "options.ini", ec);
        bool has_v = fs::is_directory(saves, ec) || fs::is_regular_file(root / "bin" / "vise_core.dll", ec);
        if (!has_s && !has_v && !force_current) return;

        std::string rk = norm_key(root);
        if (seen_paths.count(rk)) return;
        seen_paths.insert(rk);

        PortInfo pi;
        pi.id = root.filename().string();
        pi.display_name = nice_port_name(pi.id);
        pi.root_dir = root;
        pi.title_data_dir = tdir;
        pi.settings_ini = sini;
        if (fs::is_regular_file(tini, ec)) pi.template_ini = tini;
        pi.has_settings = has_s;
        pi.is_current = force_current || (!cur_root_k.empty() && rk == cur_root_k) ||
                        (!cur_ini_k.empty() && norm_key(sini) == cur_ini_k);
        out.push_back(std::move(pi));
    };

    if (!active_runner_root.empty()) consider_root(active_runner_root, true);

    wchar_t local_buf[1024]{};
    DWORD ln = GetEnvironmentVariableW(L"LOCALAPPDATA", local_buf, 1024);
    if (ln > 0 && ln < 1024) {
        fs::path local(local_buf);
        // Check well-known ports first in deterministic order, then scan all %LOCALAPPDATA% subdirs
        for (const char* known : {"larp-more-better", "vodka", "larp", "larp-epoch3-frontier"}) {
            consider_root(local / known, false);
        }
        for (const auto& e : fs::directory_iterator(local, ec)) {
            if (e.is_directory(ec)) consider_root(e.path(), false);
        }
    }

    std::sort(out.begin(), out.end(), [](const PortInfo& a, const PortInfo& b) {
        if (a.is_current != b.is_current) return a.is_current > b.is_current;
        return lo_str(a.id) < lo_str(b.id);
    });
    return out;
}

struct CopyReport {
    int copied = 0;
    int translated = 0;
    int skipped = 0;
    bool ok = false;
    std::string summary;
};

// Forward declarations for LMB lmb.toml + env.ini bidirectional sync
inline void overlay_lmb_toml_values(const fs::path& port_root, std::vector<SettingDef>& defs);
inline void sync_lmb_and_env_config(const fs::path& port_root, const std::map<std::string, std::string>& updates);

// Cross-port Video Settings Copier:
// Respects every key/value supported by `dst`, translates equivalent settings cleanly
// (e.g., LMB `dlss-rr` <-> Vodka `dlss` + `ray_reconstruction = on`, `dlss_nr` <-> `neural_rendering`),
// syncs both settings.ini and lmb.toml/env.ini, and skips settings not modifiable on the target port!
inline CopyReport copy_video_settings_between_ports(const PortInfo& src, const PortInfo& dst) {
    CopyReport rep;
    if (!src.has_settings) { rep.summary = src.display_name + " has no settings.ini"; return rep; }
    if (!dst.has_settings) { rep.summary = dst.display_name + " has no modifiable settings.ini"; return rep; }

    auto src_defs = load_port_settings(src.settings_ini, src.template_ini);
    auto dst_defs = load_port_settings(dst.settings_ini, dst.template_ini);
    overlay_lmb_toml_values(src.root_dir, src_defs);
    overlay_lmb_toml_values(dst.root_dir, dst_defs);
    if (src_defs.empty() || dst_defs.empty()) {
        rep.summary = "Could not parse port settings.ini";
        return rep;
    }

    std::unordered_map<std::string, SettingDef> src_map, dst_map;
    for (const auto& s : src_defs) src_map[s.key] = s;
    for (const auto& d : dst_defs) dst_map[d.key] = d;

    // Never copy port-local filesystem paths or overlay styles across ports
    static const std::set<std::string> NEVER_COPY = {
        "pipeline_cache_dir", "overlay_style", "language", "perf_overlay", "perf_alerts"
    };

    auto val_supported_by_dst = [](const SettingDef& d, const std::string& v) -> bool {
        if (v.empty()) return false;
        std::string vlo = lo_str(v);
        if (d.valid_raw.count(vlo)) return true;
        if (d.is_numeric_range) {
            if (vlo == "default") return true;
            char* endp = nullptr;
            double num = std::strtod(v.c_str(), &endp);
            if (endp && endp != v.c_str() && num >= d.range_min && num <= d.range_max) return true;
        }
        return false;
    };

    std::map<std::string, std::string> updates;
    for (const auto& s : src_defs) {
        if (NEVER_COPY.count(s.key)) continue;
        auto dit = dst_map.find(s.key);
        if (dit != dst_map.end()) {
            const auto& d = dit->second;
            std::string val = s.value;
            // Special translation: LMB `upscaler = dlss-rr` -> Vodka `upscaler = dlss` + `ray_reconstruction = on`
            if (s.key == "upscaler" && lo_str(val) == "dlss-rr" && !val_supported_by_dst(d, "dlss-rr")) {
                if (val_supported_by_dst(d, "dlss")) {
                    updates["upscaler"] = "dlss";
                    auto rrit = dst_map.find("ray_reconstruction");
                    if (rrit != dst_map.end() && val_supported_by_dst(rrit->second, "on")) {
                        updates["ray_reconstruction"] = "on";
                    }
                    rep.translated++;
                    continue;
                }
            }
            // Special translation: Vodka `upscaler = dlss` + `ray_reconstruction = on` -> LMB `upscaler = dlss-rr`
            if (s.key == "upscaler" && lo_str(val) == "dlss" && val_supported_by_dst(d, "dlss-rr")) {
                auto srrit = src_map.find("ray_reconstruction");
                if (srrit != src_map.end() && lo_str(srrit->second.value) == "on") {
                    updates["upscaler"] = "dlss-rr";
                    rep.translated++;
                    continue;
                }
            }
            // Frame rate cap clamping (e.g., LMB `120`/`unlimited` -> Vodka max `60` if `120` unsupported)
            if (s.key == "frame_rate" && !val_supported_by_dst(d, val)) {
                if (val_supported_by_dst(d, "60")) {
                    updates["frame_rate"] = "60";
                    rep.translated++;
                    continue;
                }
            }
            // Frame gen clamping (e.g., LMB `5x`/`6x` -> Vodka max `4x`)
            if (s.key == "frame_generation" && !val_supported_by_dst(d, val)) {
                if ((lo_str(val) == "5x" || lo_str(val) == "6x") && val_supported_by_dst(d, "4x")) {
                    updates["frame_generation"] = "4x";
                    rep.translated++;
                    continue;
                }
            }
            if (val_supported_by_dst(d, val)) {
                updates[s.key] = val;
                rep.copied++;
            } else {
                rep.skipped++;
            }
        } else {
            // Cross-port renamed keys
            if (s.key == "dlss_nr" && dst_map.count("neural_rendering") && val_supported_by_dst(dst_map["neural_rendering"], s.value)) {
                updates["neural_rendering"] = s.value;
                rep.translated++;
            } else if (s.key == "neural_rendering" && dst_map.count("dlss_nr") && val_supported_by_dst(dst_map["dlss_nr"], s.value)) {
                updates["dlss_nr"] = s.value;
                rep.translated++;
            } else {
                rep.skipped++;
            }
        }
    }

    if (updates.empty()) {
        rep.summary = "No compatible settings found to copy to " + dst.display_name;
        return rep;
    }

    rep.ok = write_settings_ini_atomic(dst.settings_ini, updates, dst.template_ini);
    if (rep.ok) {
        sync_lmb_and_env_config(dst.root_dir, updates);
        // UI-19: Also mirror compatible extended display keys from options.ini when present
        std::error_code oec;
        fs::path src_opt = src.root_dir / "options.ini";
        fs::path dst_opt = dst.root_dir / "options.ini";
        if (fs::is_regular_file(src_opt, oec) && fs::is_regular_file(dst_opt, oec)) {
            static const char* kOptDisplayKeys[] = {
                "Monitor", "Vignette", "AimVignette", "DarkEdges", "FramePacing", "NoTearing", "BackgroundFPS"
            };
            std::map<std::string, std::string> src_vals;
            for (const auto& ln : read_all_lines(src_opt)) {
                std::string t = trim_sv(ln);
                if (t.empty() || t[0] == '#' || t[0] == ';' || t[0] == '[') continue;
                size_t eq = t.find('=');
                if (eq == std::string::npos) continue;
                std::string k = trim_sv(std::string_view(t).substr(0, eq));
                std::string v = trim_sv(std::string_view(t).substr(eq + 1));
                for (const char* okk : kOptDisplayKeys) {
                    if (lo_str(k) == lo_str(okk)) { src_vals[okk] = v; break; }
                }
            }
            if (!src_vals.empty()) {
                auto dlines = read_all_lines(dst_opt);
                int opt_copied = 0;
                for (const auto& kv : src_vals) {
                    bool found = false;
                    for (auto& ln : dlines) {
                        std::string t = trim_sv(ln);
                        if (t.empty() || t[0] == '#' || t[0] == ';' || t[0] == '[') continue;
                        size_t eq = t.find('=');
                        if (eq != std::string::npos && lo_str(trim_sv(std::string_view(t).substr(0, eq))) == lo_str(kv.first)) {
                            ln = kv.first + " = " + kv.second;
                            found = true;
                            ++opt_copied;
                            break;
                        }
                    }
                    if (!found) {
                        dlines.push_back(kv.first + " = " + kv.second);
                        ++opt_copied;
                    }
                }
                if (opt_copied > 0) {
                    std::ofstream out(dst_opt, std::ios::binary | std::ios::trunc);
                    for (const auto& ln : dlines) out << ln << "\r\n";
                    rep.copied += opt_copied;
                }
            }
        }
        rep.summary = "Copied " + std::to_string(rep.copied) + " settings" +
                      (rep.translated > 0 ? (" (+" + std::to_string(rep.translated) + " mapped)") : "") +
                      ", skipped " + std::to_string(rep.skipped) + " unsupported on " + dst.display_name + ".";
    } else {
        rep.summary = "Failed writing " + dst.settings_ini.string();
    }
    return rep;
}

inline std::string friendly_label(const std::string& k, const std::string& fallback) {
    if (k == "resolution") return "Screen Resolution";
    if (k == "display_mode") return "Window Mode";
    if (k == "frame_rate") return "Frame Rate Limit";
    if (k == "desired_fps") return "Target Frame Rate";
    if (k == "sync_interval") return "Vertical Sync (V-Sync)";
    if (k == "exposure") return "Screen Brightness (EV)";
    if (k == "gamma") return "Gamma Correction";
    if (k == "hud_placement") return "Ultrawide HUD Placement";
    if (k == "hud_scale") return "HUD & Minimap Size";
    if (k == "hdr") return "High Dynamic Range (HDR)";
    if (k == "hdr_tonemap") return "HDR Tone Mapping";
    if (k == "hdr_peak_nits") return "HDR Peak Brightness";
    if (k == "hdr_game_nits") return "HDR Paper White Brightness";
    if (k == "hdr_black_floor") return "HDR Black Level";
    if (k == "upscaler") return "Resolution Upscaler";
    if (k == "upscaler_mode") return "Upscaling Quality";
    if (k == "upscaler_sharpening") return "Image Sharpness";
    if (k == "ray_reconstruction" || k == "rr_mode") return (k == "rr_mode") ? "Ray Reconstruction Quality" : "DLSS Ray Reconstruction";
    if (k == "rr_preset") return "Ray Reconstruction Model";
    if (k == "frame_generation") return "Frame Generation";
    if (k == "frame_generator") return "Frame Generation Engine";
    if (k == "reflex") return "NVIDIA Reflex Low Latency";
    if (k == "frame_warp") return "Reflex 2 Frame Warp";
    if (k == "dlss_nr" || k == "neural_rendering") return "DLSS 5 Ultra-Realistic Rendering";
    if (k == "dlss_nr_build") return "DLSS 5 Precision Mode";
    if (k == "dlss_nr_intensity") return "DLSS 5 Realism Intensity";
    if (k == "dlss_nr_structure") return "DLSS 5 Surface Detail";
    if (k == "dlss_nr_tone") return "DLSS 5 Lighting & Contrast";
    if (k == "dlss_nr_skin") return "DLSS 5 Character Skin Detail";
    if (k == "neural_rendering_scale") return "DLSS 5 Render Resolution";
    if (k == "global_illumination_quality") return "Global Illumination (RTGI)";
    if (k == "rt_gi_ultra") return "Ultra Ray-Traced Lighting";
    if (k == "bvh_quality") return "Ray Tracing Scene Detail";
    if (k == "rt_directional_shadows") return "Ray-Traced Sun Shadows";
    if (k == "rt_local_shadows") return "Ray-Traced Local Shadows";
    if (k == "rt_dynamic_shadows") return "Ray-Traced Dynamic Shadows";
    if (k == "ssro_sample_count") return "Ambient Reflection Precision";
    if (k == "pom_quality") return "3D Surface Depth (Parallax)";
    if (k == "imposter_quality") return "Distant Scenery Quality";
    if (k == "lod_scale" || k == "draw_scale") return "Draw Distance Scale";
    if (k == "grass_lod") return "Grass & Foliage Distance";
    if (k == "vrs_enabled") return "Variable Rate Shading";
    if (k == "vram_limit") return "Video Memory (VRAM) Limit";
    if (k == "deepsurface_quality") return "Deep Surface & Mud Detail";
    if (k == "subsurface_scatter_quality") return "Skin & Foliage Subsurface Light";
    if (k == "timecycle_quality") return "Sky & Weather Lighting";
    if (k == "map_msaa") return "Pause Map Anti-Aliasing";
    if (k == "async_compute_enabled") return "Async GPU Compute";
    return fallback;
}

inline std::string clean_player_help(const std::string& about, const std::string& when) {
    std::string h = about;
    // Strip internal environment-variable hints like "LARP_XYZ wins over it."
    auto strip_env_note = [](std::string s) {
        size_t p = s.find("LARP_");
        if (p != std::string::npos) {
            size_t end = s.find('.', p);
            if (end != std::string::npos) s.erase(p, end - p + 1);
            else s.erase(p);
        }
        return trim_sv(s);
    };
    h = strip_env_note(h);
    std::string w = strip_env_note(when);
    if (!w.empty()) {
        if (!h.empty()) h += " ";
        if (lo_str(w).find("takes effect at once") != std::string::npos) {
            h += "Applies immediately.";
        } else if (lo_str(w).find("restart") != std::string::npos) {
            h += "Applies after restarting the game.";
        } else {
            h += w;
        }
    }
    if (h.empty()) h = "Adjusts how the game looks and performs on your graphics card.";
    return h;
}

inline std::string detect_gpu_name_short() {
    HKEY hk = nullptr;
    const wchar_t* base = L"SYSTEM\\CurrentControlSet\\Control\\Class\\{4d36e968-e325-11ce-bfc1-08002be10318}";
    if (RegOpenKeyExW(HKEY_LOCAL_MACHINE, base, 0, KEY_READ, &hk) == ERROR_SUCCESS) {
        std::string best;
        for (int i = 0; i < 8; ++i) {
            wchar_t sub[16]{};
            std::swprintf(sub, 16, L"%04d", i);
            HKEY sk = nullptr;
            if (RegOpenKeyExW(hk, sub, 0, KEY_READ, &sk) == ERROR_SUCCESS) {
                wchar_t desc[256]{};
                DWORD cb = sizeof(desc), ty = 0;
                if (RegQueryValueExW(sk, L"DriverDesc", nullptr, &ty, reinterpret_cast<BYTE*>(desc), &cb) == ERROR_SUCCESS && ty == REG_SZ) {
                    int n = WideCharToMultiByte(CP_UTF8, 0, desc, -1, nullptr, 0, nullptr, nullptr);
                    std::string s(n > 1 ? static_cast<size_t>(n - 1) : 0, '\0');
                    if (n > 1) WideCharToMultiByte(CP_UTF8, 0, desc, -1, s.data(), n, nullptr, nullptr);
                    if (lo_str(s).find("nvidia") != std::string::npos || lo_str(s).find("rtx") != std::string::npos ||
                        lo_str(s).find("radeon") != std::string::npos || lo_str(s).find("arc") != std::string::npos) {
                        best = s;
                        RegCloseKey(sk);
                        break;
                    }
                    if (best.empty()) best = s;
                }
                RegCloseKey(sk);
            }
        }
        RegCloseKey(hk);
        if (!best.empty()) return best;
    }
    return "PC GPU";
}

inline bool is_rtx_50_gpu(const std::string& gpu_name) {
    std::string lo = lo_str(gpu_name);
    return lo.find("rtx 50") != std::string::npos || lo.find("rtx pro") != std::string::npos;
}

// Automatically locate and stage the verified FP16/Standard nvngx_dlssnr.dll into the active port's
// native DLSS 5 directory (bin/dlssnr/fp16/ for LMB/LARP, dlssnr/fp16/ for Vodka) — ZERO ReShade needed!
inline bool ensure_dlss5_model_installed(const fs::path& port_root, bool prefer_fp16, std::string& out_status) {
    std::error_code ec;
    const char* sub = prefer_fp16 ? "fp16" : "standard";
    fs::path bin_dir = fs::is_directory(port_root / "bin", ec) ? (port_root / "bin") : port_root;
    fs::path dst_dir = bin_dir / "dlssnr" / sub;
    fs::path dst_dll = dst_dir / "nvngx_dlssnr.dll";
    fs::path dlss_dll = bin_dir / "dlss" / "nvngx_dlssnr.dll";
    auto mirror_to_dlss_dir = [&](const fs::path& src_file) {
        if (!fs::is_directory(bin_dir / "dlss", ec)) fs::create_directories(bin_dir / "dlss", ec);
        if (!fs::is_regular_file(dlss_dll, ec) || fs::file_size(dlss_dll, ec) != fs::file_size(src_file, ec)) {
            std::error_code hec;
            fs::remove(dlss_dll, hec);
            fs::create_hard_link(src_file, dlss_dll, hec);
            if (hec) fs::copy_file(src_file, dlss_dll, fs::copy_options::overwrite_existing, hec);
        }
    };
    if (fs::is_regular_file(dst_dll, ec) && fs::file_size(dst_dll, ec) > 10000000ULL) {
        mirror_to_dlss_dir(dst_dll);
        out_status = std::string("Ready (") + (prefer_fp16 ? "FP16 for RTX 20/30/40" : "Standard FP8 for RTX 50") + ")";
        return true;
    }

    // Check game-dir\dlss5-compat\nvngx_dlssnr.dll (read from lmb.toml or game-dir.txt) and sibling ports
    std::vector<fs::path> candidates;
    auto try_game_dir_file = [&](const fs::path& p) {
        std::ifstream in(p);
        std::string line;
        while (std::getline(in, line)) {
            size_t q = line.find("game_dir");
            if (q != std::string::npos) {
                size_t a = line.find('"', q);
                size_t b = (a != std::string::npos) ? line.find('"', a + 1) : std::string::npos;
                if (a != std::string::npos && b != std::string::npos && b > a + 1) {
                    std::string gd = line.substr(a + 1, b - a - 1);
                    std::string unesc;
                    for (size_t i = 0; i < gd.size(); ++i) {
                        if (gd[i] == '\\' && i + 1 < gd.size() && gd[i + 1] == '\\') { unesc.push_back('\\'); ++i; }
                        else unesc.push_back(gd[i]);
                    }
                    candidates.push_back(fs::path(unesc) / "dlss5-compat" / "nvngx_dlssnr.dll");
                }
            } else if (p.filename() == "game-dir.txt") {
                std::string t = trim_sv(line);
                if (!t.empty()) candidates.push_back(fs::path(t) / "dlss5-compat" / "nvngx_dlssnr.dll");
            }
        }
    };
    if (fs::is_regular_file(port_root / "lmb.toml", ec)) try_game_dir_file(port_root / "lmb.toml");
    if (fs::is_regular_file(port_root / "game-dir.txt", ec)) try_game_dir_file(port_root / "game-dir.txt");

    // Check other installed ports under %LOCALAPPDATA%
    wchar_t local_buf[1024]{};
    DWORD ln = GetEnvironmentVariableW(L"LOCALAPPDATA", local_buf, 1024);
    if (ln > 0 && ln < 1024) {
        fs::path local(local_buf);
        for (const char* p : {"larp-more-better", "vodka", "larp", "larp-epoch3-frontier"}) {
            candidates.push_back(local / p / "bin" / "dlssnr" / sub / "nvngx_dlssnr.dll");
            candidates.push_back(local / p / "dlssnr" / sub / "nvngx_dlssnr.dll");
        }
    }

    for (const auto& cand : candidates) {
        if (fs::is_regular_file(cand, ec) && fs::file_size(cand, ec) > 10000000ULL) {
            fs::create_directories(dst_dir, ec);
            if (fs::copy_file(cand, dst_dll, fs::copy_options::overwrite_existing, ec)) {
                mirror_to_dlss_dir(dst_dll);
                out_status = std::string("Installed & Ready (") + (prefer_fp16 ? "FP16" : "FP8") + ")";
                return true;
            }
        }
    }
    out_status = "Model file missing (place nvngx_dlssnr.dll in bin/dlssnr/fp16)";
    return false;
}

// Overlay live values from LMB's `lmb.toml` ([display], [graphics], [raw_block]) onto SettingDefs
// so the in-game Display & Graphics UI always reflects what `larp-launcher.exe` actively runs!
inline void overlay_lmb_toml_values(const fs::path& port_root, std::vector<SettingDef>& defs) {
    std::error_code ec;
    fs::path toml = port_root / "lmb.toml";
    if (!fs::is_regular_file(toml, ec)) return;

    std::unordered_map<std::string, std::string> raw;
    std::string sec;
    for (const auto& line : read_all_lines(toml)) {
        std::string t = trim_sv(line);
        if (t.empty() || t[0] == '#') continue;
        if (t.front() == '[' && t.back() == ']') { sec = lo_str(t.substr(1, t.size() - 2)); continue; }
        if (sec != "display" && sec != "graphics" && sec != "raw_block") continue;
        size_t eq = t.find('=');
        if (eq == std::string::npos) continue;
        std::string k = lo_str(trim_sv(std::string_view(t).substr(0, eq)));
        std::string v = trim_sv(std::string_view(t).substr(eq + 1));
        if (v.size() >= 2 && v.front() == '"' && v.back() == '"') v = v.substr(1, v.size() - 2);
        raw[k] = v;
    }
    if (raw.empty()) return;

    auto map_val = [](const SettingDef& d, std::string v) -> std::string {
        std::string lo = lo_str(v);
        if (lo == "true" && d.valid_raw.count("on")) return "on";
        if (lo == "false" && d.valid_raw.count("off")) return "off";
        if (lo == "ultra-quality" && d.valid_raw.count("ultra quality")) return "ultra quality";
        if (lo == "reflex_boost" && d.valid_raw.count("boost")) return "boost";
        if (lo == "reflex" && d.valid_raw.count("on")) return "on";
        if (lo == "match_monitor" && d.valid_raw.count("default")) return "default";
        return v;
    };

    for (auto& d : defs) {
        std::string tk = d.key;
        if (d.key == "frame_generation") tk = "fg_multiplier";
        else if (d.key == "frame_generator") tk = "fg_backend";
        else if (d.key == "reflex") tk = "latency_mode";
        else if (d.key == "display_mode") tk = "window_mode";
        else if (d.key == "hdr_game_nits") tk = "hdr_paper_white";
        else if (d.key == "shadow_soft_shadows") tk = "soft_shadows";
        else if (d.key == "tree_tessellation_enabled") tk = "tree_tessellation";

        auto it = raw.find(tk);
        if (it == raw.end() && tk != d.key) it = raw.find(d.key);
        if (it == raw.end()) continue;

        std::string mapped = map_val(d, it->second);
        // Special case: LMB stores upscaler="dlss" + ray_reconstruction=true -> settings.ini "dlss-rr"
        if (d.key == "upscaler" && lo_str(mapped) == "dlss" && d.valid_raw.count("dlss-rr")) {
            auto rrit = raw.find("ray_reconstruction");
            if (rrit != raw.end() && lo_str(rrit->second) == "true") mapped = "dlss-rr";
        }
        if (d.valid_raw.count(lo_str(mapped)) || d.is_numeric_range) {
            d.value = mapped;
        }
    }
}

// Sync ALL updated Display/Graphics/RawBlock/DLSS 5 settings cleanly into LMB's `lmb.toml`
// AND mirror DLSS 5 environment switches into `env.ini` (for launch.ps1 compatibility)!
inline void sync_lmb_and_env_config(const fs::path& port_root, const std::map<std::string, std::string>& updates) {
    if (updates.empty()) return;
    std::error_code ec;

    // 1. Update lmb.toml when present
    fs::path toml = port_root / "lmb.toml";
    if (fs::is_regular_file(toml, ec)) {
        auto lines = read_all_lines(toml);
        bool changed = false;

        auto set_toml_in = [&](const std::string& sec_hdr, const std::string& key, const std::string& val_expr) {
            bool in_sec = false;
            int sec_end = -1;
            for (int i = 0; i < static_cast<int>(lines.size()); ++i) {
                std::string t = trim_sv(lines[i]);
                if (t == sec_hdr) { in_sec = true; sec_end = i + 1; continue; }
                if (in_sec && !t.empty() && t[0] == '[') { in_sec = false; break; }
                if (in_sec) {
                    if (!t.empty()) sec_end = i + 1;
                    size_t eq = t.find('=');
                    if (eq != std::string::npos && lo_str(trim_sv(std::string_view(t).substr(0, eq))) == key) {
                        lines[i] = key + " = " + val_expr;
                        changed = true;
                        return;
                    }
                }
            }
            if (sec_end >= 0) {
                lines.insert(lines.begin() + sec_end, key + " = " + val_expr);
                changed = true;
            } else {
                lines.push_back("");
                lines.push_back(sec_hdr);
                lines.push_back(key + " = " + val_expr);
                changed = true;
            }
        };

        static const std::set<std::string> BOOL_GFX = {
            "dlss_nr", "ray_reconstruction", "rr_raw", "rt_gi_ultra", "rain_fix",
            "weather_fix", "water_disturber_order", "aniso_16", "hair_tile_shadows",
            "tree_tessellation", "vignette", "aim_vignette"
        };
        static const std::set<std::string> BOOL_RAW = {
            "async_compute_enabled", "damage_models_enabled", "map_msaa",
            "rt_dynamic_shadows", "rt_lod_light_shadows", "shadow_alpha_tinted_shadows",
            "shadow_long_shadows", "shadow_particle_shadows", "volumetrics_raymarch_resolution_unclamped",
            "vrs_enabled"
        };
        static const std::set<std::string> GFX_STR_KEYS = {
            "dlss_nr_build", "dlss_nr_intensity", "dlss_nr_structure", "dlss_nr_tone", "dlss_nr_skin",
            "upscaler", "upscaler_mode", "dlss_preset", "fg_backend", "fg_multiplier", "latency_mode",
            "rr_mode", "rr_rt_blend", "rt_ultra", "directional_shadow_quality", "local_shadow_quality",
            "reflection_quality", "soft_shadows", "volumetrics_quality", "water_quality",
            "lod_scale", "taa", "vram_limit", "low_memory", "ui_half"
        };
        static const std::set<std::string> DISP_KEYS = {
            "resolution", "window_mode", "frame_rate", "hdr", "hdr_auto", "hdr_tonemap",
            "hdr_peak_nits", "hdr_paper_white", "hdr_brightness", "gamma", "sync_interval"
        };

        auto as_bool = [](const std::string& v) {
            std::string lo = lo_str(v);
            return (lo == "on" || lo == "true" || lo == "1") ? "true" : "false";
        };
        auto is_int_str = [](const std::string& v) {
            if (v.empty()) return false;
            size_t i = (v[0] == '-') ? 1 : 0;
            if (i >= v.size()) return false;
            for (; i < v.size(); ++i) if (!std::isdigit(static_cast<unsigned char>(v[i]))) return false;
            return true;
        };

        for (const auto& kv : updates) {
            const std::string& k = kv.first;
            std::string v = kv.second;
            std::string vlo = lo_str(v);

            // Special LMB compound mappings
            if (k == "upscaler") {
                if (vlo == "dlss-rr") {
                    set_toml_in("[graphics]", "upscaler", "\"dlss\"");
                    set_toml_in("[graphics]", "ray_reconstruction", "true");
                } else {
                    set_toml_in("[graphics]", "upscaler", "\"" + vlo + "\"");
                    if (vlo != "dlss") set_toml_in("[graphics]", "ray_reconstruction", "false");
                }
                continue;
            }
            if (k == "upscaler_mode") {
                std::string m = (vlo == "ultra quality") ? "ultra-quality" : vlo;
                set_toml_in("[graphics]", "upscaler_mode", "\"" + m + "\"");
                continue;
            }
            if (k == "frame_generation") {
                set_toml_in("[graphics]", "fg_multiplier", "\"" + vlo + "\"");
                continue;
            }
            if (k == "frame_generator") {
                set_toml_in("[graphics]", "fg_backend", "\"" + vlo + "\"");
                continue;
            }
            if (k == "reflex") {
                std::string lm = (vlo == "boost") ? "reflex_boost" : ((vlo == "on") ? "reflex" : "off");
                set_toml_in("[graphics]", "latency_mode", "\"" + lm + "\"");
                continue;
            }
            if (k == "display_mode") {
                set_toml_in("[display]", "window_mode", "\"" + vlo + "\"");
                continue;
            }
            if (k == "hdr_game_nits") {
                if (is_int_str(v)) set_toml_in("[display]", "hdr_paper_white", v);
                continue;
            }
            if (k == "shadow_soft_shadows") {
                set_toml_in("[graphics]", "soft_shadows", "\"" + vlo + "\"");
                continue;
            }
            if (k == "tree_tessellation_enabled") {
                set_toml_in("[graphics]", "tree_tessellation", as_bool(v));
                continue;
            }

            if (BOOL_GFX.count(k)) {
                set_toml_in("[graphics]", k, as_bool(v));
                // FP16 RTX 20/30/40 nvngx_dlssnr.dll is verified by SHA-256 during deploy;
                // set LARP_DLSS_NR_VERIFY = "0" + fg_backend = "dlss_ngx" so Streamline never deadlocks on boot!
                if (k == "dlss_nr" && (vlo == "on" || vlo == "true" || vlo == "1")) {
                    set_toml_in("[graphics]", "fg_backend", "\"dlss_ngx\"");
                    set_toml_in("[overrides]", "LARP_DLSS_NR_VERIFY", "\"0\"");
                }
            } else if (k == "dlss_nr_intensity" || k == "dlss_nr_structure" || k == "dlss_nr_tone" || k == "dlss_nr_skin") {
                set_toml_in("[graphics]", k, is_int_str(v) ? v : ("\"" + v + "\""));
            } else if (GFX_STR_KEYS.count(k)) {
                set_toml_in("[graphics]", k, "\"" + v + "\"");
            } else if (DISP_KEYS.count(k)) {
                if (k == "hdr" || k == "hdr_auto") set_toml_in("[display]", k, as_bool(v));
                else if ((k == "hdr_paper_white" || k == "gamma" || k == "sync_interval") && is_int_str(v)) set_toml_in("[display]", k, v);
                else set_toml_in("[display]", k, "\"" + v + "\"");
            } else if (k == "vignette" || k == "aim_vignette") {
                set_toml_in("[graphics]", k, as_bool(v));
            } else if (k == "frame_pacing" || k == "background_fps") {
                set_toml_in("[display]", k, "\"" + v + "\"");
            } else if (BOOL_RAW.count(k)) {
                set_toml_in("[raw_block]", k, as_bool(v));
            } else if (k != "hud_placement" && k != "hud_scale" && k != "perf_overlay" && k != "desired_fps" &&
                       k != "monitor" && k != "dark_edges" && k != "no_tearing" && k != "borderless" && k != "vsync") {
                set_toml_in("[raw_block]", k, "\"" + v + "\"");
            }
        }
        if (changed) {
            std::ofstream out(toml, std::ios::binary | std::ios::trunc);
            for (const auto& ln : lines) out << ln << "\r\n";
        }
    }

    // 2. Also mirror DLSS 5 env overrides into env.ini when present (for launch.ps1 users)
    fs::path env_ini = port_root / "env.ini";
    if (fs::is_regular_file(env_ini, ec)) {
        std::map<std::string, std::string> env_upd;
        for (const auto& kv : updates) {
            if (kv.first == "dlss_nr") env_upd["LARP_DLSS_NR"] = (lo_str(kv.second) == "on") ? "1" : "0";
            else if (kv.first == "dlss_nr_build") env_upd["LARP_DLSS_NR_BUILD"] = lo_str(kv.second);
            else if (kv.first == "dlss_nr_intensity") env_upd["LARP_DLSS_NR_INTENSITY"] = kv.second;
            else if (kv.first == "dlss_nr_structure") env_upd["LARP_DLSS_NR_STRUCTURE"] = kv.second;
            else if (kv.first == "dlss_nr_tone") env_upd["LARP_DLSS_NR_TONE"] = kv.second;
            else if (kv.first == "dlss_nr_skin") env_upd["LARP_DLSS_NR_SKIN"] = kv.second;
        }
        if (!env_upd.empty()) {
            auto lines = read_all_lines(env_ini);
            for (const auto& ekv : env_upd) {
                bool found = false;
                for (auto& ln : lines) {
                    std::string t = trim_sv(ln);
                    if (t.empty() || t[0] == '#') continue;
                    size_t eq = t.find('=');
                    if (eq != std::string::npos && trim_sv(std::string_view(t).substr(0, eq)) == ekv.first) {
                        ln = ekv.first + " = " + ekv.second;
                        found = true;
                        break;
                    }
                }
                if (!found) lines.push_back(ekv.first + " = " + ekv.second);
            }
            std::ofstream out(env_ini, std::ios::binary | std::ios::trunc);
            for (const auto& ln : lines) out << ln << "\r\n";
        }
    }
}

inline void sync_lmb_dlss5_config(const fs::path& port_root, const std::map<std::string, std::string>& updates) {
    sync_lmb_and_env_config(port_root, updates);
}

// Read current DLSS 5 state & overlay active lmb.toml values, ensuring all DLSS 5 controls are
// always visible in the Graphics menu on NVIDIA RTX GPUs!
inline void ensure_dlss5_settings_present(const fs::path& port_root, std::vector<SettingDef>& defs) {
    overlay_lmb_toml_values(port_root, defs);
    std::set<std::string> have;
    for (const auto& d : defs) have.insert(d.key);

    // Vodka uses neural_rendering + neural_rendering_scale; LMB/LARP uses dlss_nr + dlss_nr_*
    if (have.count("neural_rendering")) return;

    std::string gpu = detect_gpu_name_short();
    bool rtx50 = is_rtx_50_gpu(gpu);
    const char* rec_build = rtx50 ? "fp8" : "fp16";

    // Read existing values from lmb.toml [graphics] if present
    std::map<std::string, std::string> toml_vals;
    std::error_code ec;
    if (fs::is_regular_file(port_root / "lmb.toml", ec)) {
        bool in_gfx = false;
        for (const auto& raw : read_all_lines(port_root / "lmb.toml")) {
            std::string t = trim_sv(raw);
            if (t == "[graphics]") { in_gfx = true; continue; }
            if (in_gfx && !t.empty() && t[0] == '[') break;
            if (!in_gfx) continue;
            size_t eq = t.find('=');
            if (eq == std::string::npos) continue;
            std::string k = lo_str(trim_sv(std::string_view(t).substr(0, eq)));
            std::string v = trim_sv(std::string_view(t).substr(eq + 1));
            if (v.size() >= 2 && v.front() == '"' && v.back() == '"') v = v.substr(1, v.size() - 2);
            if (k.rfind("dlss_nr", 0) == 0) toml_vals[k] = v;
        }
    }

    auto add_def = [&](const char* key, const char* lbl, const char* about,
                       const std::string& def_val, std::vector<std::string> items) {
        if (have.count(key)) return;
        SettingDef d;
        d.section = "picture";
        d.key = key;
        d.label = lbl;
        d.about = about;
        d.when = "Applies immediately when DLSS upscaling is active.";
        d.value = def_val;
        d.items = std::move(items);
        for (const auto& it : d.items) d.valid_raw.insert(lo_str(it));
        defs.push_back(std::move(d));
    };

    std::string nr_on = (toml_vals["dlss_nr"] == "true" || toml_vals["dlss_nr"] == "on") ? "on" : "off";
    std::string nr_bld = toml_vals.count("dlss_nr_build") ? toml_vals["dlss_nr_build"] : std::string(rec_build);
    if (nr_bld == "standard") nr_bld = "fp8";
    auto norm_pct = [&](const char* k, const char* defv) -> std::string {
        auto it = toml_vals.find(k);
        if (it == toml_vals.end() || it->second.empty()) return defv;
        double v = std::atof(it->second.c_str());
        if (v > 0.0 && v <= 1.0 && it->second.find('.') != std::string::npos) {
            int p = std::clamp(static_cast<int>(std::lround(v * 100.0)), 0, 100);
            p = (p / 10) * 10;
            return std::to_string(p);
        }
        return it->second;
    };
    add_def("dlss_nr", "DLSS 5 Ultra-Realistic Rendering",
            "Uses NVIDIA's AI neural renderer to relight and enhance materials and surfaces in real time with no external apps. Requires NVIDIA DLSS upscaling.",
            nr_on, {"off", "on"});
    add_def("dlss_nr_build", "DLSS 5 Precision Mode",
            "Use FP16 on GeForce RTX 20, 30, and 40 cards (recommended for your GPU), or FP8 on GeForce RTX 50 cards.",
            nr_bld, {"fp16", "fp8"});
    add_def("dlss_nr_intensity", "DLSS 5 Realism Intensity",
            "Controls how strongly DLSS 5 blends photorealistic lighting and material shading over the base image (0 to 100).",
            norm_pct("dlss_nr_intensity", "50"),
            {"0", "10", "20", "30", "40", "50", "60", "70", "80", "90", "100"});
    add_def("dlss_nr_structure", "DLSS 5 Surface Detail",
            "Controls how much fine surface texture and material detail DLSS 5 reconstructs (0 to 100).",
            norm_pct("dlss_nr_structure", "50"),
            {"0", "10", "20", "30", "40", "50", "60", "70", "80", "90", "100"});
    add_def("dlss_nr_tone", "DLSS 5 Lighting & Contrast",
            "Controls how strongly DLSS 5 adjusts local lighting bounce, shadows, and contrast (0 to 100).",
            norm_pct("dlss_nr_tone", "50"),
            {"0", "10", "20", "30", "40", "50", "60", "70", "80", "90", "100"});
    add_def("dlss_nr_skin", "DLSS 5 Character Skin Detail",
            "Controls how gently DLSS 5 enhances character skin and faces without altering expressions (0 to 100).",
            norm_pct("dlss_nr_skin", "50"),
            {"0", "10", "20", "30", "40", "50", "60", "70", "80", "90", "100"});
}

// Assign every port setting cleanly into our simplified 2-Tab Settings layout:
//   Tab 0 = DISPLAY  (Screen & Output, Ultrawide & HUD, HDR & Brightness)
//   Tab 1 = GRAPHICS (DLSS 5 Ultra-Realism, Upscaling & Frame Generation, Lighting & Ray Tracing,
//                     Shadows & Reflections, Textures & World Detail)
struct CategoryPlacement {
    int tab = 1;
    const char* section = "TEXTURES & WORLD DETAIL";
};

inline bool is_internal_dev_key(const std::string& k) {
    return k == "pipeline_cache_dir" || k == "overlay_style" || k == "language" ||
           k == "perf_alerts" || k.rfind("tex_lod_scale_slod", 0) == 0 ||
           k == "tex_lod_scale_orphan_hd" || k == "tex_lod_scale_mat_low" ||
           k == "tex_lod_scale_mat_med" || k == "tex_lod_scale_mat_high" ||
           k == "decoration_resolution_shift" || k == "small_cull_threshold" ||
           k == "lens_flares_screen_res_div_exponent";
}

inline CategoryPlacement classify_key(const std::string& k) {
    // Tab 0: DISPLAY
    if (k == "resolution" || k == "display_mode" || k == "frame_rate" || k == "desired_fps" ||
        k == "sync_interval" || k == "gamma" || k == "exposure" || k == "hud_placement" ||
        k == "hud_scale" || k == "perf_overlay" || k == "rain_fix")
        return {0, "SCREEN & OUTPUT"};
    if (k == "hdr" || k.rfind("hdr_", 0) == 0)
        return {0, "HDR & BRIGHTNESS"};

    // Tab 1: GRAPHICS (organized into clean, readable categories!)
    if (k.rfind("dlss_nr", 0) == 0 || k.rfind("neural_rendering", 0) == 0)
        return {1, "DLSS 5 ULTRA-REALISM"};
    if (k == "upscaler" || k == "upscaler_mode" || k == "upscaler_sharpening" || k == "upscaler_sharpener" ||
        k == "scaling_mode" || k == "taa" || k == "ray_reconstruction" || k == "rr_mode" ||
        k == "rr_preset" || k == "rr_raw" || k == "frame_generation" || k == "frame_generator" ||
        k == "reflex" || k == "frame_warp" || k == "frame_warp_reach")
        return {1, "UPSCALING & FRAME GENERATION"};
    if (k == "global_illumination_quality" || k == "rt_gi_ultra" || k == "lighting_quality" ||
        k == "bvh_quality" || k == "ssro_sample_count" || k == "timecycle_quality" ||
        k.rfind("volumetrics", 0) == 0)
        return {1, "LIGHTING & RAY TRACING"};
    if (k.rfind("rt_", 0) == 0 || k.find("shadow") != std::string::npos ||
        k == "reflection_quality" || k == "full_reflections" || k == "mirror_quality" ||
        k.rfind("water_", 0) == 0)
        return {1, "SHADOWS & REFLECTIONS"};

    return {1, "TEXTURES & WORLD DETAIL"};
}

// Quality presets for one-click Graphics tuning
inline std::map<std::string, std::string> build_quality_preset(const std::string& preset_id,
                                                               const std::vector<SettingDef>& cur_defs) {
    std::map<std::string, std::string> out;
    std::set<std::string> avail;
    for (const auto& d : cur_defs) avail.insert(d.key);

    auto set_if = [&](const char* k, const char* v) {
        if (avail.count(k)) out[k] = v;
    };

    if (preset_id == "defaults") {
        for (const auto& d : cur_defs) {
            if (d.key == "resolution" || d.key == "display_mode" || d.key == "hud_placement" || d.key == "language") continue;
            if (d.valid_raw.count("default")) out[d.key] = "default";
        }
        return out;
    }

    const char* q = (preset_id == "ultra") ? "ultra" : ((preset_id == "high") ? "high" : "medium");
    for (const char* qk : {
        "directional_shadow_quality", "global_illumination_quality", "lighting_quality",
        "local_shadow_quality", "mirror_quality", "particle_quality", "reflection_quality",
        "subsurface_scatter_quality", "tessellation", "texture_quality", "volumetrics_quality",
        "water_quality", "alpha_transmission", "bvh_quality", "decal_quality", "deepsurface_quality",
        "fur_display_quality", "hair_gpu_memory_budget", "hair_simulation_quality",
        "texture_streaming_quality", "ped_max_texture_quality", "ped_prop_max_texture_quality",
        "pom_quality", "rt_directional_shadows", "rt_local_shadows", "shadow_alpha_shadow_quality",
        "shadow_grass_shadows", "shadow_soft_shadows", "tree_quality", "imposter_quality",
        "vehicle_max_texture_quality", "volumetrics_lighting_quality", "water_lighting_quality",
        "water_simulation_quality", "water_surface_wave_sim_quality", "water_tessellation_quality",
        "weapon_max_texture_quality", "timecycle_quality"
    }) {
        set_if(qk, q);
    }
    if (preset_id == "balanced") {
        set_if("upscaler_mode", "quality");
        set_if("lod_scale", "1");
        set_if("grass_lod", "1");
        set_if("water_reflection_res_x", "1024");
        set_if("water_reflection_res_y", "512");
        set_if("ssro_sample_count", "4");
    } else if (preset_id == "high") {
        set_if("upscaler_mode", "quality");
        set_if("lod_scale", "1.5");
        set_if("grass_lod", "1.5");
        set_if("water_reflection_res_x", "1024");
        set_if("water_reflection_res_y", "512");
        set_if("ssro_sample_count", "8");
    } else if (preset_id == "ultra") {
        set_if("upscaler_mode", "native");
        set_if("lod_scale", "1.5");
        set_if("grass_lod", "1.5");
        set_if("water_reflection_res_x", "2048");
        set_if("water_reflection_res_y", "1024");
        set_if("ssro_sample_count", "8");
    }
    return out;
}

// ===========================================================================
// First-Install Port Settings Mirroring & New/Updated Port Baseline Sync
// (List 4 Item 26 & Item 11)
//
// - First install of ViceFix: mirrors EVERY active Display & Graphics setting
//   from the running port into `%LOCALAPPDATA%\ViceFix\graphics_baseline.ini`
//   WITHOUT touching or modifying any port config file!
// - Subsequent edits made inside ViceFix Settings: updates the active port AND
//   marks `user_modified = 1` in `graphics_baseline.ini`.
// - Switching to a NEW port or after a port update resets its files: applies
//   ViceFix's saved baseline automatically (respecting target port constraints).
// ===========================================================================
inline fs::path vicefix_baseline_ini_path() {
    wchar_t buf[1024]{};
    DWORD n = GetEnvironmentVariableW(L"LOCALAPPDATA", buf, 1024);
    fs::path dir = (n > 0 && n < 1024) ? (fs::path(buf) / "VicePlus") : (fs::temp_directory_path() / "VicePlus");
    return dir / "graphics_baseline.ini";
}

struct BaselineSnapshot {
    bool exists = false;
    bool user_modified = false;
    std::string origin_port;
    std::map<std::string, std::string> values;
};

inline BaselineSnapshot load_graphics_baseline() {
    BaselineSnapshot b;
    std::error_code ec;
    fs::path p = vicefix_baseline_ini_path();
    if (!fs::is_regular_file(p, ec)) return b;
    b.exists = true;
    std::string sec;
    for (const auto& raw : read_all_lines(p)) {
        std::string t = trim_sv(raw);
        if (t.empty() || t[0] == ';' || t[0] == '#') continue;
        if (t.front() == '[' && t.back() == ']') { sec = lo_str(t.substr(1, t.size() - 2)); continue; }
        size_t eq = t.find('=');
        if (eq == std::string::npos) continue;
        std::string k = lo_str(trim_sv(std::string_view(t).substr(0, eq)));
        std::string v = trim_sv(std::string_view(t).substr(eq + 1));
        if (sec == "meta") {
            if (k == "user_modified") b.user_modified = (v == "1" || lo_str(v) == "true");
            else if (k == "origin_port") b.origin_port = v;
        } else if (sec == "settings" && !k.empty() && !v.empty()) {
            b.values[k] = v;
        }
    }
    return b;
}

inline bool save_graphics_baseline(const BaselineSnapshot& b) {
    std::error_code ec;
    fs::path p = vicefix_baseline_ini_path();
    if (p.has_parent_path()) fs::create_directories(p.parent_path(), ec);
    std::ofstream out(p, std::ios::binary | std::ios::trunc);
    if (!out) return false;
    out << "[meta]\r\n"
        << "user_modified = " << (b.user_modified ? "1" : "0") << "\r\n"
        << "origin_port = " << b.origin_port << "\r\n\r\n"
        << "[settings]\r\n";
    for (const auto& kv : b.values) {
        out << kv.first << " = " << kv.second << "\r\n";
    }
    return out.good();
}

inline std::string compute_port_version_stamp(const PortInfo& port) {
    std::error_code ec;
    uint64_t stamp = 0;
    auto mix_file = [&](const fs::path& f) {
        if (fs::is_regular_file(f, ec)) {
            auto wt = fs::last_write_time(f, ec);
            if (!ec) stamp ^= static_cast<uint64_t>(wt.time_since_epoch().count()) + 0x9E3779B97F4A7C15ULL;
        }
    };
    mix_file(port.template_ini);
    mix_file(port.root_dir / "bin" / "larp.exe");
    mix_file(port.root_dir / "bin" / "vise_core.dll");
    return port.id + ":" + std::to_string(stamp);
}

inline std::string sync_first_install_or_propagate_baseline(const PortInfo& active_port) {
    if (!active_port.has_settings) return "no_settings_file";
    std::error_code ec;
    fs::path marker = active_port.title_data_dir / ".vicefix_port_synced";
    std::string cur_stamp = compute_port_version_stamp(active_port);

    auto cur_defs = load_port_settings(active_port.settings_ini, active_port.template_ini);
    overlay_lmb_toml_values(active_port.root_dir, cur_defs);

    // UI-18: Also capture & propagate extended Display keys from options.ini (`monitor`, `vignette`, etc.)!
    static const std::set<std::string> EXT_OPT_KEYS = {
        "monitor", "vignette", "aim_vignette", "dark_edges", "frame_pacing", "no_tearing", "background_fps"
    };
    auto read_ext_options = [&](const fs::path& proot) -> std::map<std::string, std::string> {
        std::map<std::string, std::string> out;
        std::error_code oec;
        fs::path op = proot / "options.ini";
        if (!fs::is_regular_file(op, oec)) return out;
        for (const auto& raw : read_all_lines(op)) {
            std::string t = trim_sv(raw);
            if (t.empty() || t[0] == ';' || t[0] == '#') continue;
            size_t eq = t.find('=');
            if (eq == std::string::npos) continue;
            std::string k = lo_str(trim_sv(std::string_view(t).substr(0, eq)));
            if (!EXT_OPT_KEYS.count(k)) continue;
            std::string v = strip_inline_comment(std::string_view(t).substr(eq + 1));
            if (!v.empty()) out[k] = v;
        }
        return out;
    };
    auto write_ext_options = [&](const fs::path& proot, const std::map<std::string, std::string>& vals) {
        if (vals.empty()) return;
        std::error_code oec;
        fs::path op = proot / "options.ini";
        std::vector<std::string> lines = fs::is_regular_file(op, oec) ? read_all_lines(op) : std::vector<std::string>{"; Managed by ViceFix"};
        for (const auto& kv : vals) {
            bool rep = false;
            for (auto& ln : lines) {
                std::string t = trim_sv(ln);
                if (t.empty() || t[0] == ';' || t[0] == '#') continue;
                size_t eq = t.find('=');
                if (eq != std::string::npos && lo_str(trim_sv(std::string_view(t).substr(0, eq))) == kv.first) {
                    ln = kv.first + " = " + kv.second;
                    rep = true;
                    break;
                }
            }
            if (!rep) lines.push_back(kv.first + " = " + kv.second);
        }
        std::ofstream out(op, std::ios::binary | std::ios::trunc);
        for (const auto& ln : lines) out << ln << "\r\n";
    };

    BaselineSnapshot base = load_graphics_baseline();
    if (!base.exists) {
        // TRUE FIRST INSTALL: Mirror active port settings cleanly WITHOUT writing to the port!
        base.exists = true;
        base.user_modified = false;
        base.origin_port = active_port.id;
        for (const auto& d : cur_defs) {
            if (!d.key.empty() && !d.value.empty()) base.values[d.key] = d.value;
        }
        for (const auto& ekv : read_ext_options(active_port.root_dir)) {
            base.values[ekv.first] = ekv.second;
        }
        save_graphics_baseline(base);
        fs::create_directories(active_port.title_data_dir, ec);
        std::ofstream m(marker, std::ios::binary | std::ios::trunc);
        m << cur_stamp << "\r\n";
        return "mirrored_first_install (" + std::to_string(base.values.size()) + " keys from " + active_port.display_name + ")";
    }

    // Check whether this port is newly installed or just updated
    std::string prev_stamp;
    if (fs::is_regular_file(marker, ec)) {
        auto lines = read_all_lines(marker);
        if (!lines.empty()) prev_stamp = trim_sv(lines[0]);
    }
    if (prev_stamp == cur_stamp) {
        return "already_synced";
    }

    // New or updated port detected: if the user already configured ViceFix (or switching ports),
    // propagate ViceFix's baseline settings cleanly while respecting target port compatibility!
    if (base.user_modified || lo_str(base.origin_port) != lo_str(active_port.id)) {
        std::unordered_map<std::string, SettingDef> dst_map;
        for (const auto& d : cur_defs) dst_map[d.key] = d;
        static const std::set<std::string> SKIP_KEYS = {
            "pipeline_cache_dir", "overlay_style", "language", "perf_overlay", "perf_alerts"
        };
        std::map<std::string, std::string> to_apply;
        std::map<std::string, std::string> ext_apply;
        for (const auto& kv : base.values) {
            if (SKIP_KEYS.count(kv.first)) continue;
            if (EXT_OPT_KEYS.count(kv.first)) {
                ext_apply[kv.first] = kv.second;
                continue;
            }
            auto it = dst_map.find(kv.first);
            if (it == dst_map.end()) continue;
            const auto& d = it->second;
            std::string vlo = lo_str(kv.second);
            bool valid = d.valid_raw.count(vlo) > 0;
            if (!valid && d.is_numeric_range) {
                char* endp = nullptr;
                double num = std::strtod(kv.second.c_str(), &endp);
                valid = (vlo == "default") || (endp && endp != kv.second.c_str() && num >= d.range_min && num <= d.range_max);
            }
            if (valid && lo_str(d.value) != vlo) {
                to_apply[kv.first] = kv.second;
            }
        }
        if (!to_apply.empty()) {
            write_settings_ini_atomic(active_port.settings_ini, to_apply, active_port.template_ini);
            sync_lmb_and_env_config(active_port.root_dir, to_apply);
        }
        if (!ext_apply.empty()) {
            write_ext_options(active_port.root_dir, ext_apply);
        }
        fs::create_directories(active_port.title_data_dir, ec);
        std::ofstream m(marker, std::ios::binary | std::ios::trunc);
        m << cur_stamp << "\r\n";
        return "propagated_baseline (" + std::to_string(to_apply.size() + ext_apply.size()) + " keys to " + active_port.display_name + ")";
    }

    // Port updated while user has never modified ViceFix yet -> refresh mirrored baseline
    for (const auto& d : cur_defs) {
        if (!d.key.empty() && !d.value.empty()) base.values[d.key] = d.value;
    }
    for (const auto& ekv : read_ext_options(active_port.root_dir)) {
        base.values[ekv.first] = ekv.second;
    }
    save_graphics_baseline(base);
    fs::create_directories(active_port.title_data_dir, ec);
    std::ofstream m(marker, std::ios::binary | std::ios::trunc);
    m << cur_stamp << "\r\n";
    return "refreshed_mirror";
}

inline void record_user_edit_to_baseline(const std::string& active_port_id,
                                         const std::map<std::string, std::string>& updates) {
    if (updates.empty()) return;
    BaselineSnapshot base = load_graphics_baseline();
    base.exists = true;
    base.user_modified = true;
    if (base.origin_port.empty()) base.origin_port = active_port_id;
    for (const auto& kv : updates) {
        base.values[lo_str(kv.first)] = kv.second;
    }
    save_graphics_baseline(base);
}

} // namespace vicefix_gfx
