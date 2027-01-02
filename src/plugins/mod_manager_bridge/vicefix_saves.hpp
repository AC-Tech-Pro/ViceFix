#pragma once
// ViceFix Multi-Port Save Manager (`vicefix_saves.hpp`)
//
// Syncs GTA VI story saves (`SARCnnnn~<16hex>` + `Player~*`) cleanly across multiple PC ports
// (`larp-more-better`, `vodka`, `larp`, `larp-epoch3-frontier`, and any other port under %LOCALAPPDATA%):
//   * Parses exact GTA VI binary slot headers (offset 16 = u32 Unix time, offset 36 = UTF-16LE mission title)
//   * Always creates timestamped safety backups in `<target>\data\7952987A\save-backups\<YYYYMMDD_HHMMSS>\`
//   * Always preserves each target port's own `SettingsProfileSettings*` container when already present!
//   * Supports BOTH one-click manual sync/import AND automatic mirroring whenever GTA VI writes a save!
//   * Powers the native GTA VI Scaleform `Pause > Save Manager` page (`VISE ABI 1.11`).

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <ctime>
#include <filesystem>
#include <fstream>
#include <mutex>
#include <set>
#include <sstream>
#include <string>
#include <vector>

#include "vicefix_port_settings.hpp"

namespace vicefix_saves {

namespace fs = std::filesystem;

static constexpr const char* kSaveUser = "0009000000000001";

struct SaveSlotInfo {
    int slot_num = -1;
    std::string container_name;
    std::string mission_name;
    int64_t saved_unix = 0;
    bool is_autosave = false;
    fs::path container_path;
};

struct SyncReport {
    int ports_synced = 0;
    int containers_copied = 0;
    int failed = 0;
    std::string summary;
};

inline bool is_settings_container(const std::string& name) {
    return vicefix_gfx::lo_str(name).rfind("settingsprofilesettings", 0) == 0;
}

inline bool is_save_container_dir(const fs::path& dir) {
    std::error_code ec;
    if (!fs::is_directory(dir, ec)) return false;
    std::string n = dir.filename().string();
    if (n.find('~') != std::string::npos) return true;
    std::string lo = vicefix_gfx::lo_str(n);
    if (lo.rfind("sarc", 0) == 0 || lo == "player" || is_settings_container(n)) return true;
    return fs::is_regular_file(dir / ".display", ec);
}

inline fs::path find_save_scid_dir(const fs::path& saves_root) {
    std::error_code ec;
    if (!fs::is_directory(saves_root, ec)) return {};
    fs::path user_dir = saves_root / kSaveUser;
    if (!fs::is_directory(user_dir, ec)) {
        for (const auto& u : fs::directory_iterator(saves_root, ec)) {
            if (u.is_directory(ec) && u.path().filename().string().size() == 16) {
                user_dir = u.path();
                break;
            }
        }
    }
    if (!fs::is_directory(user_dir, ec)) return {};
    for (const auto& scid : fs::directory_iterator(user_dir, ec)) {
        if (!scid.is_directory(ec)) continue;
        for (const auto& c : fs::directory_iterator(scid.path(), ec)) {
            if (is_save_container_dir(c.path())) return scid.path();
        }
    }
    // Fallback: return first scid dir if empty
    for (const auto& scid : fs::directory_iterator(user_dir, ec)) {
        if (scid.is_directory(ec)) return scid.path();
    }
    return {};
}

inline std::string utf16le_to_utf8(const uint8_t* data, size_t max_bytes) {
    std::wstring w;
    for (size_t i = 0; i + 1 < max_bytes; i += 2) {
        wchar_t ch = static_cast<wchar_t>(data[i] | (static_cast<uint16_t>(data[i + 1]) << 8));
        if (ch == 0) break;
        w.push_back(ch);
    }
    if (w.empty()) return {};
    int n = WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()), nullptr, 0, nullptr, nullptr);
    if (n <= 0) return {};
    std::string out(static_cast<size_t>(n), '\0');
    WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()), out.data(), n, nullptr, nullptr);
    return vicefix_gfx::trim_sv(out);
}

inline std::vector<SaveSlotInfo> list_save_slots(const fs::path& title_data_dir) {
    std::vector<SaveSlotInfo> out;
    std::error_code ec;
    fs::path scid = find_save_scid_dir(title_data_dir / "saves");
    if (scid.empty()) return out;

    for (const auto& c : fs::directory_iterator(scid, ec)) {
        if (!c.is_directory(ec)) continue;
        std::string cname = c.path().filename().string();
        if (vicefix_gfx::lo_str(cname).rfind("sarc", 0) != 0) continue;

        SaveSlotInfo slot;
        slot.container_name = cname;
        slot.container_path = c.path();
        if (cname.size() >= 8) slot.slot_num = std::atoi(cname.substr(4, 4).c_str());

        // Find highest version directory v<N>
        int best_v = -1;
        fs::path best_vdir;
        for (const auto& sub : fs::directory_iterator(c.path(), ec)) {
            if (!sub.is_directory(ec)) continue;
            std::string sn = sub.path().filename().string();
            if (sn.size() >= 2 && (sn[0] == 'v' || sn[0] == 'V')) {
                int vn = std::atoi(sn.substr(1).c_str());
                if (vn > best_v) { best_v = vn; best_vdir = sub.path(); }
            }
        }
        if (!best_vdir.empty()) {
            // Locate the real "Save Game Header" blob using GTA VI's version `manifest`
            // (VISE `save_data_set` prepends custom script blobs like "Leonida Storage" /
            // "Real Garages VI" before "Save Game Data" & "Save Game Header", shifting the
            // 296-byte header from file "1" to file "2"/"3"/etc.!).
            fs::path hdr;
            {
                std::ifstream mf(best_vdir / "manifest", std::ios::binary);
                if (mf) {
                    std::vector<uint8_t> mb((std::istreambuf_iterator<char>(mf)),
                                            std::istreambuf_iterator<char>());
                    std::vector<std::string> entries;
                    size_t off = 0;
                    while (off + 4 <= mb.size() && entries.size() < 32) {
                        uint32_t slen = 0;
                        std::memcpy(&slen, mb.data() + off, 4);
                        off += 4;
                        if (slen > 256 || off + slen > mb.size()) break;
                        entries.emplace_back(reinterpret_cast<const char*>(mb.data() + off), slen);
                        off += slen;
                    }
                    // First 2 entries are container ID + display name; entries[2 + idx] maps to blob "<idx>".
                    for (size_t i = 2; i < entries.size(); ++i) {
                        if (vicefix_gfx::lo_str(entries[i]) == "save game header") {
                            fs::path cand = best_vdir / std::to_string(i - 2);
                            if (fs::is_regular_file(cand, ec)) { hdr = cand; break; }
                        }
                    }
                }
            }
            // Fallback: scan numbered blobs 0..15 for a 296-byte header with valid Unix timestamp.
            if (hdr.empty()) {
                for (int idx = 0; idx < 16; ++idx) {
                    fs::path cand = best_vdir / std::to_string(idx);
                    if (!fs::is_regular_file(cand, ec)) continue;
                    auto sz = fs::file_size(cand, ec);
                    if (ec || sz < 256 || sz > 512) continue;
                    std::ifstream probe(cand, std::ios::binary);
                    uint8_t pbuf[24]{};
                    if (probe && probe.read(reinterpret_cast<char*>(pbuf), sizeof(pbuf)) && probe.gcount() >= 20) {
                        uint32_t pts = 0;
                        std::memcpy(&pts, pbuf + 16, 4);
                        if (pts > 1500000000u) { hdr = cand; break; }
                    }
                }
            }
            if (hdr.empty()) hdr = best_vdir / "1";

            std::ifstream in(hdr, std::ios::binary);
            if (in) {
                uint8_t buf[300]{};
                in.read(reinterpret_cast<char*>(buf), sizeof(buf));
                size_t got = static_cast<size_t>(in.gcount());
                if (got >= 38) {
                    uint32_t ts = 0;
                    std::memcpy(&ts, buf + 16, 4);
                    if (ts > 1500000000u) slot.saved_unix = static_cast<int64_t>(ts);
                    slot.mission_name = utf16le_to_utf8(buf + 36, std::min<size_t>(256, got - 36));
                }
            }
        }
        if (slot.mission_name.empty()) slot.mission_name = "(Unnamed Save)";
        slot.is_autosave = (slot.mission_name.rfind("(Autosave)", 0) == 0);
        out.push_back(std::move(slot));
    }

    std::sort(out.begin(), out.end(), [](const SaveSlotInfo& a, const SaveSlotInfo& b) {
        if (a.saved_unix != b.saved_unix) return a.saved_unix > b.saved_unix;
        return a.slot_num < b.slot_num;
    });
    return out;
}

inline std::string format_unix_time(int64_t ts) {
    if (ts <= 0) return "Unknown time";
    std::time_t tt = static_cast<std::time_t>(ts);
    std::tm tm_l{};
    if (localtime_s(&tm_l, &tt) != 0) return "Unknown time";
    char buf[48];
    std::strftime(buf, sizeof(buf), "%Y-%m-%d %H:%M", &tm_l);
    return buf;
}

inline std::string make_backup_stamp() {
    std::time_t tt = std::time(nullptr);
    std::tm tm_l{};
    if (localtime_s(&tm_l, &tt) != 0) return "backup";
    char buf[32];
    std::strftime(buf, sizeof(buf), "%Y%m%d_%H%M%S", &tm_l);
    return buf;
}

inline bool copy_tree_overwrite(const fs::path& src, const fs::path& dst) {
    std::error_code ec;
    if (!fs::is_directory(src, ec)) return false;
    fs::create_directories(dst, ec);
    fs::copy(src, dst, fs::copy_options::recursive | fs::copy_options::overwrite_existing, ec);
    return !ec;
}

inline void prune_vicefix_backups(const fs::path& title_data_dir, size_t keep_max = 5) {
    std::error_code ec;
    fs::path root = title_data_dir / "save-backups";
    if (!fs::is_directory(root, ec)) return;
    std::vector<fs::path> dirs;
    for (const auto& e : fs::directory_iterator(root, ec)) {
        if (!e.is_directory(ec)) continue;
        std::string n = e.path().filename().string();
        if (n.rfind("vicefix_", 0) == 0) dirs.push_back(e.path());
    }
    if (dirs.size() <= keep_max) return;
    std::sort(dirs.begin(), dirs.end()); // timestamp suffix sorts oldest-first!
    for (size_t i = 0; i + keep_max < dirs.size(); ++i) {
        fs::remove_all(dirs[i], ec);
    }
}

inline fs::path port_saves_root(const fs::path& title_data_dir, bool is_cnf) {
    return is_cnf ? (title_data_dir / "GameSave") : (title_data_dir / "saves");
}

inline uint64_t save_fnv1a64(const std::string& s) {
    uint64_t h = 14695981039346656037ULL;
    for (unsigned char c : s) { h ^= c; h *= 10995981039346656037ULL ? 1099511628211ULL : 1099511628211ULL; }
    return h;
}

inline std::string save_fnv1a64_hex(const std::string& s) {
    char buf[20]{};
    std::snprintf(buf, sizeof(buf), "%016llx", static_cast<unsigned long long>(save_fnv1a64(s)));
    return buf;
}

struct ParsedManifestBin {
    std::string name;
    std::string display_name;
    std::vector<std::string> blobs;
};

inline bool parse_manifest_bin(const fs::path& p, bool is_cnf, ParsedManifestBin& out) {
    std::ifstream in(p, std::ios::binary);
    if (!in) return false;
    std::vector<uint8_t> data((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
    size_t off = 0;
    auto read_u32 = [&](uint32_t& v) -> bool {
        if (off + 4 > data.size()) return false;
        v = static_cast<uint32_t>(data[off]) | (static_cast<uint32_t>(data[off + 1]) << 8) |
            (static_cast<uint32_t>(data[off + 2]) << 16) | (static_cast<uint32_t>(data[off + 3]) << 24);
        off += 4;
        return true;
    };
    auto read_str = [&](std::string& s) -> bool {
        uint32_t n = 0;
        if (!read_u32(n) || off + n > data.size()) return false;
        s.assign(reinterpret_cast<const char*>(data.data() + off), n);
        off += n;
        return true;
    };
    out = {};
    if (!read_str(out.name) || !read_str(out.display_name)) return false;
    if (is_cnf) {
        uint32_t cnt = 0;
        if (!read_u32(cnt) || cnt > 256) return false;
        for (uint32_t i = 0; i < cnt; ++i) {
            std::string b;
            if (!read_str(b)) return false;
            out.blobs.push_back(std::move(b));
        }
        return off == data.size();
    }
    while (off < data.size()) {
        std::string b;
        if (!read_str(b)) return false;
        out.blobs.push_back(std::move(b));
    }
    return true;
}

inline bool write_manifest_bin(const fs::path& p, const ParsedManifestBin& m, bool is_cnf) {
    std::vector<uint8_t> out;
    auto push_u32 = [&](uint32_t v) {
        out.push_back(static_cast<uint8_t>(v & 0xFF));
        out.push_back(static_cast<uint8_t>((v >> 8) & 0xFF));
        out.push_back(static_cast<uint8_t>((v >> 16) & 0xFF));
        out.push_back(static_cast<uint8_t>((v >> 24) & 0xFF));
    };
    auto push_str = [&](const std::string& s) {
        push_u32(static_cast<uint32_t>(s.size()));
        out.insert(out.end(), s.begin(), s.end());
    };
    push_str(m.name);
    push_str(m.display_name);
    if (is_cnf) push_u32(static_cast<uint32_t>(m.blobs.size()));
    for (const auto& b : m.blobs) push_str(b);
    std::ofstream f(p, std::ios::binary | std::ios::trunc);
    if (!f) return false;
    f.write(reinterpret_cast<const char*>(out.data()), static_cast<std::streamsize>(out.size()));
    return f.good();
}

inline fs::path find_scid_for_layout(const fs::path& saves_root, bool is_cnf) {
    std::error_code ec;
    if (fs::is_directory(saves_root, ec)) {
        for (const auto& u : fs::directory_iterator(saves_root, ec)) {
            if (!u.is_directory(ec)) continue;
            for (const auto& s : fs::directory_iterator(u.path(), ec)) {
                if (!s.is_directory(ec)) continue;
                std::string sn = vicefix_gfx::lo_str(s.path().filename().string());
                if (is_cnf == (sn.rfind("scid-", 0) == 0)) return s.path();
            }
        }
    }
    return is_cnf
        ? (saves_root / "000900002C4E0001" / "scid-00000000-0000-0000-0000-00007952987a")
        : (saves_root / kSaveUser / "00000000-0000-0000-0000-00007952987a");
}

inline bool backup_port_saves(const fs::path& title_data_dir, std::string& out_backup_path, bool is_cnf = false) {
    std::error_code ec;
    fs::path saves_dir = port_saves_root(title_data_dir, is_cnf);
    if (!fs::is_directory(saves_dir, ec)) return true; // nothing to back up yet
    fs::path bdir = title_data_dir / "save-backups" / ("vicefix_" + make_backup_stamp());
    fs::create_directories(bdir, ec);
    if (ec) return false;
    bool ok = copy_tree_overwrite(saves_dir, bdir / (is_cnf ? "GameSave" : "saves"));
    if (ok) {
        out_backup_path = bdir.string();
        prune_vicefix_backups(title_data_dir, 5);
    }
    return ok;
}

inline bool sync_saves_cross_layout(const fs::path& src_title_dir, bool src_is_cnf,
                                    const fs::path& dst_title_dir, bool dst_is_cnf,
                                    int& out_copied, bool create_backup = true) {
    out_copied = 0;
    std::error_code ec;
    if (GetEnvironmentVariableW(L"VICEFIX_LAB_SESSION", nullptr, 0) != 0) return false;
    fs::path src_scid = find_scid_for_layout(port_saves_root(src_title_dir, src_is_cnf), src_is_cnf);
    if (!fs::is_directory(src_scid, ec)) return false;

    if (create_backup) {
        std::string bpath;
        if (!backup_port_saves(dst_title_dir, bpath, dst_is_cnf)) return false;
    }

    fs::path dst_scid = find_scid_for_layout(port_saves_root(dst_title_dir, dst_is_cnf), dst_is_cnf);
    fs::create_directories(dst_scid, ec);
    if (ec) return false;

    for (const auto& c : fs::directory_iterator(src_scid, ec)) {
        if (!c.is_directory(ec)) continue;
        // Find highest v<N> subdir with manifest
        uint64_t best_v = 0;
        fs::path best_vdir;
        for (const auto& v : fs::directory_iterator(c.path(), ec)) {
            if (!v.is_directory(ec)) continue;
            std::string vn = v.path().filename().string();
            if (vn.size() >= 2 && (vn[0] == 'v' || vn[0] == 'V') && fs::is_regular_file(v.path() / "manifest", ec)) {
                uint64_t num = std::strtoull(vn.c_str() + 1, nullptr, 10);
                if (best_vdir.empty() || num >= best_v) { best_v = num; best_vdir = v.path(); }
            }
        }
        if (best_vdir.empty()) continue;
        ParsedManifestBin m;
        if (!parse_manifest_bin(best_vdir / "manifest", src_is_cnf, m)) continue;

        std::string hex = save_fnv1a64_hex(m.name);
        std::string dst_cname = dst_is_cnf ? hex : (m.name + "~" + hex);
        fs::path dst_cdir = dst_scid / dst_cname;
        if (is_settings_container(m.name) && fs::is_directory(dst_cdir, ec)) continue;

        fs::remove_all(dst_cdir, ec);
        fs::path dst_vdir = dst_cdir / ("v" + std::to_string(best_v));
        fs::create_directories(dst_vdir, ec);
        if (!write_manifest_bin(dst_vdir / "manifest", m, dst_is_cnf)) continue;

        for (size_t i = 0; i < m.blobs.size(); ++i) {
            fs::path sb = best_vdir / std::to_string(i);
            if (fs::is_regular_file(sb, ec)) {
                fs::copy_file(sb, dst_vdir / std::to_string(i), fs::copy_options::overwrite_existing, ec);
            }
        }
        out_copied++;
    }
    return out_copied > 0;
}

// Mirror all gameplay save containers (SARC* + Player~*) from `src` to `dst`,
// safely backing up `dst` first (optional during rapid auto-sync after first session backup)
// and ALWAYS preserving `dst`'s own `SettingsProfileSettings*`!
inline bool sync_saves_one_way(const fs::path& src_title_dir, const fs::path& dst_title_dir,
                               int& out_copied, bool create_backup = true) {
    out_copied = 0;
    std::error_code ec;
    // Also guard manual import/export callers outside the menu coordinator.
    if (GetEnvironmentVariableW(L"VICEFIX_LAB_SESSION", nullptr, 0) != 0) return false;
    fs::path src_scid = find_save_scid_dir(src_title_dir / "saves");
    if (src_scid.empty()) return false;

    std::string scid_name = src_scid.filename().string();
    fs::path dst_scid = find_save_scid_dir(dst_title_dir / "saves");
    if (dst_scid.empty()) {
        dst_scid = dst_title_dir / "saves" / kSaveUser / scid_name;
    }

    // 1. Create safety backup of target port's current saves (capped at 5 rolling snapshots!)
    if (create_backup) {
        std::string bpath;
        if (!backup_port_saves(dst_title_dir, bpath)) return false;
    }

    // 2. Check if target already has its own SettingsProfileSettings*
    bool dst_has_settings = false;
    if (fs::is_directory(dst_scid, ec)) {
        for (const auto& c : fs::directory_iterator(dst_scid, ec)) {
            if (c.is_directory(ec) && is_settings_container(c.path().filename().string())) {
                dst_has_settings = true;
                break;
            }
        }
    } else {
        fs::create_directories(dst_scid, ec);
        if (ec) return false;
    }

    // 3. Remove old SARC* / Player~* containers in dst before writing clean snapshot (preserving SettingsProfileSettings*)
    for (const auto& c : fs::directory_iterator(dst_scid, ec)) {
        if (!c.is_directory(ec)) continue;
        std::string cname = c.path().filename().string();
        if (is_settings_container(cname)) continue;
        if (is_save_container_dir(c.path())) {
            fs::remove_all(c.path(), ec);
        }
    }

    // 4. Copy every SARC* / Player~* container (plus SettingsProfileSettings* ONLY if dst had none!)
    for (const auto& c : fs::directory_iterator(src_scid, ec)) {
        if (!c.is_directory(ec) || !is_save_container_dir(c.path())) continue;
        std::string cname = c.path().filename().string();
        if (is_settings_container(cname) && dst_has_settings) continue;
        if (copy_tree_overwrite(c.path(), dst_scid / cname)) {
            out_copied++;
        }
    }
    return out_copied > 0;
}

// Computes a fast recursive signature of the active port's `saves/` directory so we detect
// story manual saves & autosaves reliably across ALL ports!
// Computes a fast recursive signature of the active port's `SARC*` story save containers
// (ignoring transient `Player~*` profile heartbeats that GTA VI touches frequently) so auto-sync
// fires strictly once per actual manual save or autosave!
inline uint64_t compute_saves_signature(const fs::path& title_data_dir) {
    std::error_code ec;
    fs::path scid = find_save_scid_dir(title_data_dir / "saves");
    if (scid.empty()) return 0;
    std::vector<std::string> entries;
    for (const auto& c : fs::directory_iterator(scid, ec)) {
        if (!c.is_directory(ec)) continue;
        std::string cname = c.path().filename().string();
        if (cname.rfind("SARC", 0) != 0) continue; // only trigger on actual SARC* story saves!
        for (const auto& e : fs::recursive_directory_iterator(c.path(), ec)) {
            if (!e.is_regular_file(ec)) continue;
            auto sz = e.file_size(ec);
            auto mt = e.last_write_time(ec).time_since_epoch().count();
            entries.push_back(cname + "/" + e.path().filename().string() + ":" +
                              std::to_string(sz) + ":" + std::to_string(mt));
        }
    }
    if (entries.empty()) return 0;
    std::sort(entries.begin(), entries.end());
    uint64_t h = 14695981039346656037ULL;
    for (const auto& s : entries) {
        for (unsigned char ch : s) { h ^= ch; h *= 1099511628211ULL; }
    }
    return h;
}

struct Manager {
    std::mutex mtx;
    bool auto_sync = false;
    std::set<std::string> enabled_targets; // lowercase port folder ids (e.g. "vodka", "larp")
    uint64_t baseline_sig = 0;
    uint64_t pending_sig = 0;
    uint64_t pending_since_ms = 0;
    uint64_t last_scan_ms = 0;
    uint64_t last_sync_done_ms = 0;
    bool session_backup_done = false;
    std::string last_status = "Ready";

    void load_from_ini(const std::map<std::string, std::string>& ini, const std::vector<vicefix_gfx::PortInfo>& ports) {
        std::lock_guard<std::mutex> lk(mtx);
        auto it_a = ini.find("auto_sync_saves");
        if (it_a != ini.end()) {
            std::string lo = vicefix_gfx::lo_str(it_a->second);
            auto_sync = (lo == "1" || lo == "true" || lo == "on");
        }
        enabled_targets.clear();
        auto it_t = ini.find("sync_save_ports");
        if (it_t != ini.end()) {
            std::istringstream ss(it_t->second);
            std::string tok;
            while (std::getline(ss, tok, ',')) {
                std::string k = vicefix_gfx::lo_str(vicefix_gfx::trim_sv(tok));
                if (!k.empty()) enabled_targets.insert(k);
            }
        } else {
            // Default: auto-select every other discovered port (cross-layout LMB/Vodka <-> CNF 2.0 is fully converted!)
            for (const auto& p : ports) {
                if (!p.is_current) enabled_targets.insert(vicefix_gfx::lo_str(p.id));
            }
        }
    }

    std::string serialize_targets() {
        std::lock_guard<std::mutex> lk(mtx);
        std::ostringstream o;
        bool first = true;
        for (const auto& t : enabled_targets) {
            if (!first) o << ",";
            first = false;
            o << t;
        }
        return o.str();
    }

    SyncReport sync_to_enabled_ports(const fs::path& active_title_dir, const std::vector<vicefix_gfx::PortInfo>& ports,
                                     bool force_backup = true) {
        SyncReport rep;
        std::set<std::string> tgts;
        bool do_bak = force_backup;
        {
            std::lock_guard<std::mutex> lk(mtx);
            tgts = enabled_targets;
            if (!force_backup && !session_backup_done) {
                do_bak = true;
                session_backup_done = true;
            }
        }
        if (active_title_dir.empty()) {
            rep.summary = "Active port saves directory not found";
            return rep;
        }
        if (tgts.empty()) {
            rep.summary = "No target ports enabled for save sync";
            return rep;
        }
        bool cur_is_cnf = false;
        for (const auto& p : ports) {
            if (p.is_current) { cur_is_cnf = p.is_cnf; break; }
        }
        for (const auto& p : ports) {
            if (p.is_current) continue;
            if (!tgts.count(vicefix_gfx::lo_str(p.id))) continue;
            int cnt = 0;
            bool ok = (p.is_cnf != cur_is_cnf)
                ? sync_saves_cross_layout(active_title_dir, cur_is_cnf, p.title_data_dir, p.is_cnf, cnt, do_bak)
                : sync_saves_one_way(active_title_dir, p.title_data_dir, cnt, do_bak);
            if (ok) {
                rep.ports_synced++;
                rep.containers_copied += cnt;
            } else {
                rep.failed++;
            }
        }
        if (rep.ports_synced > 0) {
            rep.summary = "Synced " + std::to_string(rep.containers_copied) + " save container(s) to " +
                          std::to_string(rep.ports_synced) + " port(s)" +
                          (rep.failed > 0 ? (" (" + std::to_string(rep.failed) + " skipped)") : "") + ".";
        } else {
            rep.summary = "Could not sync saves (check target port folders).";
        }
        {
            std::lock_guard<std::mutex> lk(mtx);
            last_status = rep.summary;
        }
        return rep;
    }

    // Called from tick: watches active port's `saves/` for new writes and auto-mirrors after 1.5s settle!
    bool poll_auto_sync(const fs::path& active_title_dir,
                        const std::vector<vicefix_gfx::PortInfo>& ports,
                        std::string& out_synced_msg) {
        if (active_title_dir.empty()) return false;
        uint64_t now = GetTickCount64();
        if (now - last_scan_ms < 1500u) return false;
        last_scan_ms = now;

        bool do_auto = false;
        {
            std::lock_guard<std::mutex> lk(mtx);
            do_auto = auto_sync && !enabled_targets.empty();
        }
        uint64_t sig = compute_saves_signature(active_title_dir);
        if (sig == 0) return false;
        if (baseline_sig == 0) { baseline_sig = sig; return false; }

        if (sig != baseline_sig) {
            if (sig != pending_sig) {
                pending_sig = sig;
                pending_since_ms = now;
                return false;
            }
            // Wait 2.5s settle + 45s cooldown after prior auto-sync so autosaves coalesce cleanly without spamming
            if (now - pending_since_ms >= 2500u && (last_sync_done_ms == 0 || now - last_sync_done_ms >= 45000u)) {
                baseline_sig = sig;
                pending_sig = 0;
                if (do_auto) {
                    auto rep = sync_to_enabled_ports(active_title_dir, ports, false);
                    last_sync_done_ms = GetTickCount64();
                    if (rep.ports_synced > 0) {
                        out_synced_msg = rep.summary;
                        return true;
                    }
                }
            }
        }
        return false;
    }
};

} // namespace vicefix_saves
