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
        fs::path saves = tdir / "saves";
        bool has_s = fs::is_regular_file(sini, ec) || fs::is_regular_file(tini, ec);
        bool has_v = fs::is_directory(saves, ec);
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

// Cross-port Video Settings Copier:
// Respects every key/value supported by `dst`, translates equivalent settings cleanly
// (e.g., LMB `dlss-rr` <-> Vodka `dlss` + `ray_reconstruction = on`, `dlss_nr` <-> `neural_rendering`),
// and skips settings that are not modifiable on the target port!
inline CopyReport copy_video_settings_between_ports(const PortInfo& src, const PortInfo& dst) {
    CopyReport rep;
    if (!src.has_settings) { rep.summary = src.display_name + " has no settings.ini"; return rep; }
    if (!dst.has_settings) { rep.summary = dst.display_name + " has no modifiable settings.ini"; return rep; }

    auto src_defs = load_port_settings(src.settings_ini, src.template_ini);
    auto dst_defs = load_port_settings(dst.settings_ini, dst.template_ini);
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
        rep.summary = "Copied " + std::to_string(rep.copied) + " settings" +
                      (rep.translated > 0 ? (" (+" + std::to_string(rep.translated) + " mapped)") : "") +
                      ", skipped " + std::to_string(rep.skipped) + " unsupported on " + dst.display_name + ".";
    } else {
        rep.summary = "Failed writing " + dst.settings_ini.string();
    }
    return rep;
}

// Assign each port settings.ini key to one of 6 clean Rockstar-native Graphics & Display tabs & sections!
// Tabs:
//   0 = DISPLAY
//   1 = HDR
//   2 = UPSCALING
//   3 = LIGHTING & RT
//   4 = TEXTURES & WATER
//   5 = WORLD & BENCHMARK
struct CategoryPlacement {
    int tab = 5;
    const char* section = "ADVANCED";
};

inline CategoryPlacement classify_key(const std::string& k) {
    // Tab 0: DISPLAY
    if (k == "resolution" || k == "display_mode" || k == "frame_rate" || k == "desired_fps" ||
        k == "sync_interval" || k == "gamma" || k == "exposure")
        return {0, "VIDEO OUTPUT"};
    if (k == "hud_placement" || k == "hud_scale" || k == "overlay_style" || k == "perf_overlay" ||
        k == "perf_alerts" || k == "language")
        return {0, "ULTRAWIDE & HUD"};
    if (k == "rain_fix")
        return {0, "DISPLAY FIXES"};

    // Tab 1: HDR
    if (k == "hdr" || k == "hdr_tonemap" || k == "hdr_peak_nits" || k == "hdr_game_nits" ||
        k == "hdr_black_floor" || k == "hdr_vignette")
        return {1, "HDR OUTPUT & CALIBRATION"};
    if (k == "hdr_exposure" || k == "hdr_highlights" || k == "hdr_shadows" || k == "hdr_contrast" ||
        k == "hdr_saturation" || k == "hdr_highlight_saturation" || k == "hdr_blowout" ||
        k == "hdr_hue_correction" || k == "hdr_grade_strength" || k == "hdr_dither")
        return {1, "HDR TONE & GRADING"};
    if (k.rfind("hdr_", 0) == 0)
        return {1, "RENODX ADVANCED"};

    // Tab 2: UPSCALING
    if (k == "upscaler" || k == "upscaler_mode" || k == "upscaler_sharpening" || k == "upscaler_sharpener" ||
        k == "scaling_mode" || k == "taa")
        return {2, "SUPER RESOLUTION"};
    if (k == "ray_reconstruction" || k == "rr_mode" || k == "rr_preset" || k == "rr_raw")
        return {2, "RAY RECONSTRUCTION"};
    if (k == "frame_generation" || k == "frame_generator" || k == "reflex" || k == "frame_warp" || k == "frame_warp_reach")
        return {2, "FRAME GENERATION & LATENCY"};
    if (k.rfind("dlss_nr", 0) == 0 || k.rfind("neural_rendering", 0) == 0)
        return {2, "DLSS 5 NEURAL RENDERING"};

    // Tab 3: LIGHTING & RT
    if (k == "global_illumination_quality" || k == "rt_gi_ultra" || k == "lighting_quality" ||
        k == "bvh_quality" || k == "ssro_sample_count" || k == "timecycle_quality")
        return {3, "RAY TRACING & GLOBAL ILLUMINATION"};
    if (k.rfind("rt_", 0) == 0 || k.find("shadow") != std::string::npos)
        return {3, "SHADOWS"};
    if (k.rfind("volumetrics", 0) == 0)
        return {3, "VOLUMETRICS & ATMOSPHERE"};

    // Tab 4: TEXTURES & WATER
    if (k == "texture_quality" || k == "texture_detail" || k == "texture_streaming_quality" ||
        k == "texture_sharpness" || k == "texture_bias" || k == "manual_mip_bias" ||
        k == "anisotropic_filtering" || k == "vram_limit" || k == "max_tex_upgrades_per_frame" ||
        k == "ped_max_texture_quality" || k == "ped_prop_max_texture_quality" ||
        k == "vehicle_max_texture_quality" || k == "weapon_max_texture_quality" ||
        k == "pom_quality" || k == "decal_quality" || k == "deepsurface_quality")
        return {4, "TEXTURES & VRAM"};
    if (k == "reflection_quality" || k == "full_reflections" || k == "mirror_quality" || k.rfind("water_", 0) == 0)
        return {4, "REFLECTIONS & WATER"};

    // Tab 5: WORLD & BENCHMARK
    if (k == "lod_scale" || k == "draw_scale" || k == "grass_lod" || k == "crowd_density" ||
        k == "traffic_density" || k == "tree_quality" || k == "tree_tessellation_enabled" ||
        k == "imposter_quality" || k == "vehicle_lod_bias" || k == "vehicle_hd_count" ||
        k == "small_cull_threshold" || k == "decoration_resolution_shift" ||
        k.rfind("tex_lod_scale", 0) == 0)
        return {5, "WORLD DETAIL & DENSITY"};
    if (k == "motion_blur" || k == "motion_blur_limit" || k == "motion_blur_scale" ||
        k == "depth_of_field" || k == "vignette" || k == "aim_vignette" || k == "dark_edges" ||
        k == "heat_haze" || k == "lens_flares_screen_res_div_exponent" || k == "sharpen_intensity")
        return {5, "POST-PROCESSING"};

    return {5, "CHARACTERS, GEOMETRY & GPU"};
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

} // namespace vicefix_gfx
