#pragma once
// ViceFix Approved-Source Mod Browser, SHA-256 Installer/Uninstaller & Universal Dynamic INI Configurator.
// - Strictly allowlisted HTTPS hosts (GitHub Releases only) via WinHTTP (winhttp.lib)
// - Cryptographic SHA-256 verification via Windows CNG (bcrypt.lib) before extracting a single byte
// - Safe isolated staging + zip-slip rejection + tracked manifest (`scripts/.data/installed_mods.json`)
// - Safe uninstall of BOTH newly installed and existing non-core mods (handles locked DLL/ASI cleanly!)
// - Universal Dynamic `.ini` Configurator exposing NativeFirstPerson, NativeQuit, Real Garages,
//   ViceGarage, ViceGarageBoats, and ANY newly installed mod's `.ini` directly inside GTA VI Pause > Mods!

#include <windows.h>
#include <winhttp.h>
#include <bcrypt.h>

#include <algorithm>
#include <atomic>
#include <cctype>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <map>
#include <mutex>
#include <set>
#include <sstream>
#include <string>
#include <string_view>
#include <thread>
#include <unordered_map>
#include <vector>

#include "gta6_ui_json.hpp"

namespace vicefix_mods {

namespace fs = std::filesystem;

struct TrustedSource {
    std::string id;
    std::string name;
    std::string host;
    std::string feed_url; // optional custom JSON catalog URL
    std::string description;
    bool is_custom = false;
};

struct CatalogMod {
    std::string id;
    std::string name;
    std::string author;
    std::string source;
    std::string version;
    std::string category;
    std::string description;
    std::string url;
    std::string sha256;
    std::vector<std::string> tags;
    std::vector<std::string> detect_files;
    std::string config_ini;
};

struct InstalledRecord {
    std::string id;
    std::string version;
    std::vector<std::string> files; // relative to vise_root (forward slashes)
};

struct DynamicIniKey {
    std::string file_name;   // e.g. "NativeFirstPerson.ini"
    fs::path file_path;
    std::string section;     // e.g. "[camera]" or ""
    std::string key;
    std::string label;
    std::string help;
    std::string value;
    std::string def_value;
    bool is_bool = false;
    bool is_list = false;
    bool is_json = false;
    bool spaces_around_eq = true;
    std::vector<std::string> raw_vals;
    std::vector<std::string> disp_vals;
};

struct DynamicIniGroup {
    std::string file_name;
    std::string section_title;
    std::vector<DynamicIniKey> keys;
};

struct JobStatus {
    bool busy = false;
    std::string mod_id;
    std::string message;
    bool last_ok = false;
};

static inline std::string to_lo(std::string s) {
    for (auto& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

static inline std::string to_up(std::string s) {
    for (auto& c : s) c = static_cast<char>(std::toupper(static_cast<unsigned char>(c)));
    return s;
}

static inline std::string trm(std::string_view s) {
    size_t a = 0;
    while (a < s.size() && std::isspace(static_cast<unsigned char>(s[a]))) ++a;
    size_t b = s.size();
    while (b > a && std::isspace(static_cast<unsigned char>(s[b - 1]))) --b;
    return std::string(s.substr(a, b - a));
}

static inline std::string nice_key_title(const std::string& key) {
    std::string out;
    bool cap = true;
    for (char ch : key) {
        if (ch == '_' || ch == '-' || ch == ' ') {
            if (!out.empty() && out.back() != ' ') out.push_back(' ');
            cap = true;
        } else {
            out.push_back(cap ? static_cast<char>(std::toupper(static_cast<unsigned char>(ch))) : ch);
            cap = false;
        }
    }
    return out;
}

static inline bool parse_bool_val(const std::string& v, bool& out) {
    std::string lo = to_lo(trm(v));
    if (lo == "true" || lo == "1" || lo == "yes" || lo == "on")  { out = true; return true; }
    if (lo == "false" || lo == "0" || lo == "no" || lo == "off") { out = false; return true; }
    return false;
}

static inline std::string format_bool_like(const std::string& orig, bool val) {
    std::string lo = to_lo(trm(orig));
    if (lo == "on" || lo == "off") return val ? "on" : "off";
    if (lo == "1" || lo == "0")    return val ? "1" : "0";
    if (lo == "yes" || lo == "no") return val ? "yes" : "no";
    return val ? "true" : "false";
}

static inline std::wstring utf8_to_wide(const std::string& s) {
    if (s.empty()) return {};
    int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0);
    if (n <= 0) return {};
    std::wstring w(static_cast<size_t>(n), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), w.data(), n);
    return w;
}

static inline std::string wide_to_utf8(const std::wstring& w) {
    if (w.empty()) return {};
    int n = WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()), nullptr, 0, nullptr, nullptr);
    if (n <= 0) return {};
    std::string s(static_cast<size_t>(n), '\0');
    WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()), s.data(), n, nullptr, nullptr);
    return s;
}

static inline bool is_host_allowlisted(const std::string& host, const std::vector<std::string>& allowlist) {
    std::string hlo = to_lo(host);
    for (const auto& a : allowlist) {
        if (to_lo(a) == hlo) return true;
    }
    return false;
}

static inline bool compute_sha256_hex(const std::vector<uint8_t>& data, std::string& out_hex) {
    BCRYPT_ALG_HANDLE alg = nullptr;
    BCRYPT_HASH_HANDLE h = nullptr;
    if (BCryptOpenAlgorithmProvider(&alg, BCRYPT_SHA256_ALGORITHM, nullptr, 0) != 0) return false;
    DWORD obj_len = 0, cb = 0, hash_len = 0;
    bool ok = (BCryptGetProperty(alg, BCRYPT_OBJECT_LENGTH, reinterpret_cast<PUCHAR>(&obj_len), sizeof(obj_len), &cb, 0) == 0) &&
              (BCryptGetProperty(alg, BCRYPT_HASH_LENGTH, reinterpret_cast<PUCHAR>(&hash_len), sizeof(hash_len), &cb, 0) == 0) &&
              hash_len == 32;
    std::vector<uint8_t> obj(obj_len);
    uint8_t digest[32]{};
    if (ok && BCryptCreateHash(alg, &h, obj.data(), obj_len, nullptr, 0, 0) == 0) {
        if (!data.empty()) {
            ok = (BCryptHashData(h, const_cast<PUCHAR>(data.data()), static_cast<ULONG>(data.size()), 0) == 0);
        }
        if (ok) ok = (BCryptFinishHash(h, digest, sizeof(digest), 0) == 0);
        BCryptDestroyHash(h);
    } else {
        ok = false;
    }
    BCryptCloseAlgorithmProvider(alg, 0);
    if (!ok) return false;
    static const char* kHex = "0123456789abcdef";
    out_hex.clear();
    out_hex.reserve(64);
    for (uint8_t b : digest) {
        out_hex.push_back(kHex[(b >> 4) & 0xF]);
        out_hex.push_back(kHex[b & 0xF]);
    }
    return true;
}

static inline bool download_https_allowlisted(const std::string& url,
                                              const std::vector<std::string>& allowlist,
                                              std::vector<uint8_t>& out_bytes,
                                              std::string& out_err) {
    static constexpr size_t kMaxBytes = 64u * 1024u * 1024u; // 64 MB safety cap
    std::string cur_url = url;
    HINTERNET hSession = WinHttpOpen(L"ViceFix-ModInstaller/1.0",
                                     WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,
                                     WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    if (!hSession) { out_err = "WinHTTP session init failed"; return false; }
    WinHttpSetTimeouts(hSession, 10000, 15000, 15000, 30000);

    bool success = false;
    for (int hop = 0; hop < 6; ++hop) {
        std::wstring wurl = utf8_to_wide(cur_url);
        URL_COMPONENTSW uc{};
        uc.dwStructSize = sizeof(uc);
        wchar_t host_buf[256]{};
        wchar_t path_buf[2048]{};
        uc.lpszHostName = host_buf; uc.dwHostNameLength = 255;
        uc.lpszUrlPath  = path_buf; uc.dwUrlPathLength  = 2047;
        if (!WinHttpCrackUrl(wurl.c_str(), 0, 0, &uc)) { out_err = "Invalid release URL"; break; }
        if (uc.nScheme != INTERNET_SCHEME_HTTPS) { out_err = "Rejected non-HTTPS URL"; break; }
        std::string host_utf8 = wide_to_utf8(std::wstring(uc.lpszHostName, uc.dwHostNameLength));
        if (!is_host_allowlisted(host_utf8, allowlist)) {
            out_err = "Blocked unapproved host: " + host_utf8;
            break;
        }
        std::wstring full_path(uc.lpszUrlPath, uc.dwUrlPathLength);
        if (uc.lpszExtraInfo && uc.dwExtraInfoLength > 0)
            full_path.append(uc.lpszExtraInfo, uc.dwExtraInfoLength);

        HINTERNET hConn = WinHttpConnect(hSession, host_buf, uc.nPort, 0);
        if (!hConn) { out_err = "Could not connect to " + host_utf8; break; }
        HINTERNET hReq = WinHttpOpenRequest(hConn, L"GET", full_path.c_str(), nullptr,
                                            WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES,
                                            WINHTTP_FLAG_SECURE);
        if (!hReq) { WinHttpCloseHandle(hConn); out_err = "HTTP request open failed"; break; }

        // Disable auto-redirect so EVERY redirect target host is checked against allowlist!
        DWORD redir_policy = WINHTTP_OPTION_REDIRECT_POLICY_NEVER;
        WinHttpSetOption(hReq, WINHTTP_OPTION_REDIRECT_POLICY, &redir_policy, sizeof(redir_policy));

        bool sent = WinHttpSendRequest(hReq, WINHTTP_NO_ADDITIONAL_HEADERS, 0, WINHTTP_NO_REQUEST_DATA, 0, 0, 0) &&
                    WinHttpReceiveResponse(hReq, nullptr);
        if (!sent) {
            WinHttpCloseHandle(hReq); WinHttpCloseHandle(hConn);
            out_err = "Network request failed (check internet connection)";
            break;
        }
        DWORD status = 0, slen = sizeof(status);
        WinHttpQueryHeaders(hReq, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
                            WINHTTP_HEADER_NAME_BY_INDEX, &status, &slen, WINHTTP_NO_HEADER_INDEX);

        if (status == 301 || status == 302 || status == 303 || status == 307 || status == 308) {
            DWORD lsz = 0;
            WinHttpQueryHeaders(hReq, WINHTTP_QUERY_LOCATION, WINHTTP_HEADER_NAME_BY_INDEX, nullptr, &lsz, WINHTTP_NO_HEADER_INDEX);
            std::wstring loc(lsz / sizeof(wchar_t) + 1, L'\0');
            if (lsz > 0 && WinHttpQueryHeaders(hReq, WINHTTP_QUERY_LOCATION, WINHTTP_HEADER_NAME_BY_INDEX, loc.data(), &lsz, WINHTTP_NO_HEADER_INDEX)) {
                loc.resize(wcslen(loc.c_str()));
                cur_url = wide_to_utf8(loc);
                WinHttpCloseHandle(hReq); WinHttpCloseHandle(hConn);
                continue;
            }
            WinHttpCloseHandle(hReq); WinHttpCloseHandle(hConn);
            out_err = "Redirect missing Location header";
            break;
        }
        if (status != 200) {
            WinHttpCloseHandle(hReq); WinHttpCloseHandle(hConn);
            out_err = "Download failed (HTTP " + std::to_string(status) + ")";
            break;
        }

        out_bytes.clear();
        bool read_ok = true;
        for (;;) {
            DWORD avail = 0;
            if (!WinHttpQueryDataAvailable(hReq, &avail)) { read_ok = false; break; }
            if (avail == 0) break;
            if (out_bytes.size() + avail > kMaxBytes) { out_err = "Archive exceeds 64 MB safety limit"; read_ok = false; break; }
            size_t old_sz = out_bytes.size();
            out_bytes.resize(old_sz + avail);
            DWORD got = 0;
            if (!WinHttpReadData(hReq, out_bytes.data() + old_sz, avail, &got)) { read_ok = false; break; }
            out_bytes.resize(old_sz + got);
        }
        WinHttpCloseHandle(hReq);
        WinHttpCloseHandle(hConn);
        if (read_ok && !out_bytes.empty()) {
            success = true;
        } else if (out_err.empty()) {
            out_err = "Truncated download stream";
        }
        break;
    }
    WinHttpCloseHandle(hSession);
    return success;
}

static inline bool extract_zip_via_system_tar(const fs::path& zip_path, const fs::path& stage_dir, std::string& out_err) {
    std::error_code ec;
    fs::create_directories(stage_dir, ec);
    wchar_t sysdir[MAX_PATH]{};
    UINT n = GetSystemDirectoryW(sysdir, MAX_PATH);
    fs::path tar_exe = (n > 0) ? (fs::path(sysdir) / L"tar.exe") : fs::path(L"C:\\Windows\\System32\\tar.exe");
    if (!fs::is_regular_file(tar_exe, ec)) {
        out_err = "System32\\tar.exe not found";
        return false;
    }
    std::wstring cmd = L"\"" + tar_exe.wstring() + L"\" -xf \"" + zip_path.wstring() + L"\" -C \"" + stage_dir.wstring() + L"\"";
    STARTUPINFOW si{}; si.cb = sizeof(si);
    PROCESS_INFORMATION pi{};
    std::vector<wchar_t> cmd_mut(cmd.begin(), cmd.end());
    cmd_mut.push_back(L'\0');
    if (!CreateProcessW(tar_exe.c_str(), cmd_mut.data(), nullptr, nullptr, FALSE,
                        CREATE_NO_WINDOW, nullptr, stage_dir.c_str(), &si, &pi)) {
        out_err = "Could not launch tar.exe to extract archive";
        return false;
    }
    DWORD wres = WaitForSingleObject(pi.hProcess, 25000);
    DWORD exit_code = 1;
    if (wres == WAIT_OBJECT_0) GetExitCodeProcess(pi.hProcess, &exit_code);
    else TerminateProcess(pi.hProcess, 1);
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
    if (wres != WAIT_OBJECT_0 || exit_code != 0) {
        out_err = "ZIP extraction failed (code " + std::to_string(exit_code) + ")";
        return false;
    }
    return true;
}

static inline bool is_safe_mod_ext(const std::string& ext_lo) {
    static const std::set<std::string> kAllowed = {
        ".asi", ".dll", ".luau", ".lua", ".ini", ".json", ".toml", ".cfg", ".tsv", ".csv",
        ".txt", ".md", ".html", ".css", ".js", ".png", ".jpg", ".jpeg", ".webp", ".svg",
        ".wav", ".ogg", ".mp3", ".bin", ".dat", ".pdb", ".xml", ".font", ".ttf", ".otf"
    };
    return kAllowed.count(ext_lo) > 0;
}

// Moves locked loaded DLLs/ASIs out of active scan folders and schedules reboot cleanup + startup sweep!
static inline bool safe_remove_file_or_defer(const fs::path& p, const fs::path& pending_dir, bool& out_deferred) {
    out_deferred = false;
    std::error_code ec;
    if (!fs::exists(p, ec)) return true;
    if (fs::remove(p, ec) && !ec) return true;
    // File is likely an in-use DLL/ASI: rename out of active plugins/ folder into .uninstall_pending/
    fs::create_directories(pending_dir, ec);
    std::string unique = p.filename().string() + "." + std::to_string(GetTickCount64()) + ".del";
    fs::path moved = pending_dir / unique;
    if (MoveFileExW(p.c_str(), moved.c_str(), MOVEFILE_REPLACE_EXISTING)) {
        MoveFileExW(moved.c_str(), nullptr, MOVEFILE_DELAY_UNTIL_REBOOT);
        out_deferred = true;
        return true;
    }
    return false;
}

class Manager {
public:
    std::mutex mtx;
    fs::path plugins_dir;
    fs::path vise_root;
    fs::path runner_root;
    fs::path scripts_dir;
    fs::path data_dir;
    fs::path native_mods_dir;

    std::vector<std::string> allowlisted_hosts;
    std::vector<TrustedSource> trusted_sources;
    std::vector<CatalogMod> catalog;
    std::map<std::string, InstalledRecord> installed;
    JobStatus job;
    std::thread worker;

    ~Manager() {
        if (worker.joinable()) worker.join();
    }

    void init(const fs::path& p_plugins, const fs::path& p_vise_root, const fs::path& p_runner_root,
              const fs::path& p_scripts, const fs::path& p_data, const fs::path& p_native_mods) {
        {
            std::lock_guard<std::mutex> lk(mtx);
            plugins_dir = p_plugins;
            vise_root = p_vise_root;
            runner_root = p_runner_root;
            scripts_dir = p_scripts;
            data_dir = p_data;
            native_mods_dir = p_native_mods;
        }
        sweep_pending_uninstalls();
        reload_catalog();
        load_manifest();
    }

    void sweep_pending_uninstalls() {
        std::error_code ec;
        for (const auto& base : {plugins_dir, native_mods_dir}) {
            if (base.empty()) continue;
            fs::path pdir = base / ".uninstall_pending";
            if (!fs::is_directory(pdir, ec)) continue;
            for (const auto& e : fs::directory_iterator(pdir, ec)) {
                fs::remove(e.path(), ec);
            }
        }
    }

    static fs::path custom_sources_path() {
        wchar_t buf[1024]{};
        DWORD n = GetEnvironmentVariableW(L"LOCALAPPDATA", buf, 1024);
        fs::path dir = (n > 0 && n < 1024) ? (fs::path(buf) / "VicePlus") : (fs::temp_directory_path() / "VicePlus");
        return dir / "trusted_sources.json";
    }

    static std::string extract_clean_host(const std::string& raw) {
        std::string s = to_lo(trm(raw));
        if (s.rfind("https://", 0) == 0) s = s.substr(8);
        else if (s.rfind("http://", 0) == 0) s = s.substr(7);
        size_t slash = s.find('/');
        if (slash != std::string::npos) s = s.substr(0, slash);
        size_t colon = s.find(':');
        if (colon != std::string::npos) s = s.substr(0, colon);
        if (s.size() < 4 || s.size() > 128 || s.find('.') == std::string::npos) return {};
        for (char c : s) {
            if (!(std::isalnum(static_cast<unsigned char>(c)) || c == '.' || c == '-')) return {};
        }
        return s;
    }

    void load_custom_sources_locked() {
        fs::path cp = custom_sources_path();
        std::ifstream in(cp, std::ios::binary);
        if (!in) return;
        std::ostringstream ss; ss << in.rdbuf();
        gta6ui::JVal root;
        gta6ui::JParser p(ss.str());
        if (!p.parse(root) || root.kind != gta6ui::JVal::JOBJ) return;
        const auto* arr = root.get("sources");
        if (!arr || arr->kind != gta6ui::JVal::JARR) return;
        for (const auto& item : arr->arr) {
            if (item.kind != gta6ui::JVal::JOBJ) continue;
            TrustedSource ts;
            ts.is_custom = true;
            if (const auto* v = item.get("id")) ts.id = v->as_str();
            if (const auto* v = item.get("name")) ts.name = v->as_str();
            if (const auto* v = item.get("host")) ts.host = extract_clean_host(v->as_str());
            if (const auto* v = item.get("feed_url")) ts.feed_url = v->as_str();
            if (const auto* v = item.get("description")) ts.description = v->as_str();
            if (ts.host.empty()) continue;
            if (ts.id.empty()) ts.id = "custom-" + ts.host;
            if (ts.name.empty()) ts.name = ts.host;
            if (!is_host_allowlisted(ts.host, allowlisted_hosts)) allowlisted_hosts.push_back(ts.host);
            trusted_sources.push_back(std::move(ts));
        }
    }

    void save_custom_sources_locked() const {
        std::error_code ec;
        fs::path cp = custom_sources_path();
        if (cp.has_parent_path()) fs::create_directories(cp.parent_path(), ec);
        auto esc = [](const std::string& s) {
            std::string o;
            for (char c : s) {
                if (c == '\\' || c == '"') { o.push_back('\\'); o.push_back(c); }
                else if (static_cast<unsigned char>(c) >= 0x20) o.push_back(c);
            }
            return o;
        };
        std::ostringstream o;
        o << "{\n  \"schema\": 1,\n  \"sources\": [\n";
        bool first = true;
        for (const auto& ts : trusted_sources) {
            if (!ts.is_custom) continue;
            if (!first) o << ",\n";
            first = false;
            o << "    {\"id\":\"" << esc(ts.id) << "\",\"name\":\"" << esc(ts.name)
              << "\",\"host\":\"" << esc(ts.host) << "\",\"feed_url\":\"" << esc(ts.feed_url)
              << "\",\"description\":\"" << esc(ts.description) << "\"}";
        }
        o << "\n  ]\n}\n";
        std::ofstream out(cp, std::ios::binary | std::ios::trunc);
        out << o.str();
    }

    bool add_trusted_source(const std::string& host_or_url, const std::string& friendly_name, std::string& out_msg) {
        std::string host = extract_clean_host(host_or_url);
        if (host.empty()) {
            out_msg = "Enter a valid HTTPS domain (e.g. mods.example.com or https://mods.example.com/catalog.json).";
            return false;
        }
        std::lock_guard<std::mutex> lk(mtx);
        for (const auto& ts : trusted_sources) {
            if (to_lo(ts.host) == host) {
                out_msg = host + " is already in your trusted sources list.";
                return false;
            }
        }
        TrustedSource ts;
        ts.id = "custom-" + host;
        ts.host = host;
        ts.name = friendly_name.empty() ? host : friendly_name;
        if (to_lo(trm(host_or_url)).rfind("https://", 0) == 0 && host_or_url.find(".json") != std::string::npos) {
            ts.feed_url = trm(host_or_url);
        }
        ts.description = "User-added trusted HTTPS mod repository (" + host + ").";
        ts.is_custom = true;
        trusted_sources.push_back(std::move(ts));
        if (!is_host_allowlisted(host, allowlisted_hosts)) allowlisted_hosts.push_back(host);
        save_custom_sources_locked();
        out_msg = "Added trusted source: " + host;
        return true;
    }

    // UI-32: Real WinHTTP JSON catalog fetch for custom & built-in TrustedSource::feed_url entries!
    bool fetch_remote_catalogs_async(std::string& out_msg) {
        std::vector<TrustedSource> feeds;
        std::vector<std::string> hosts;
        {
            std::lock_guard<std::mutex> lk(mtx);
            if (job.busy) {
                out_msg = "Another download or catalog sync is already in progress.";
                return false;
            }
            for (const auto& ts : trusted_sources) {
                if (!ts.feed_url.empty()) feeds.push_back(ts);
            }
            if (feeds.empty()) {
                out_msg = "Local approved catalog refreshed (no custom JSON feeds configured).";
                return true;
            }
            hosts = allowlisted_hosts;
            job = {true, "catalog-sync", "Fetching " + std::to_string(feeds.size()) + " remote mod catalog(s)...", false};
        }

        if (worker.joinable()) worker.join();
        worker = std::thread([this, feeds, hosts]() {
            int added = 0;
            int failed = 0;
            std::string last_err;
            for (const auto& ts : feeds) {
                std::vector<uint8_t> bytes;
                std::string err;
                if (!download_https_allowlisted(ts.feed_url, hosts, bytes, err)) {
                    ++failed;
                    last_err = ts.name + ": " + err;
                    continue;
                }
                std::string txt(bytes.begin(), bytes.end());
                gta6ui::JVal root;
                gta6ui::JParser parser(txt);
                if (!parser.parse(root) || root.kind != gta6ui::JVal::JOBJ) {
                    ++failed;
                    last_err = ts.name + ": invalid JSON catalog";
                    continue;
                }
                const auto* ms = root.get("mods");
                if (!ms || ms->kind != gta6ui::JVal::JARR) continue;
                std::lock_guard<std::mutex> lk(mtx);
                for (const auto& m : ms->arr) {
                    if (m.kind != gta6ui::JVal::JOBJ) continue;
                    CatalogMod cm;
                    if (const auto* v = m.get("id")) cm.id = v->as_str();
                    if (const auto* v = m.get("name")) cm.name = v->as_str();
                    if (const auto* v = m.get("author")) cm.author = v->as_str();
                    cm.source = ts.id;
                    if (const auto* v = m.get("version")) cm.version = v->as_str();
                    if (const auto* v = m.get("category")) cm.category = v->as_str();
                    if (const auto* v = m.get("description")) cm.description = v->as_str();
                    if (const auto* v = m.get("url")) cm.url = v->as_str();
                    if (const auto* v = m.get("sha256")) cm.sha256 = to_lo(v->as_str());
                    if (const auto* v = m.get("config_ini")) cm.config_ini = v->as_str();
                    if (const auto* tg = m.get("tags"); tg && tg->kind == gta6ui::JVal::JARR) {
                        for (const auto& d : tg->arr) if (d.kind == gta6ui::JVal::JSTR && !d.str.empty()) cm.tags.push_back(d.str);
                    }
                    if (const auto* df = m.get("detect_files"); df && df->kind == gta6ui::JVal::JARR) {
                        for (const auto& d : df->arr) if (d.kind == gta6ui::JVal::JSTR && !d.str.empty()) cm.detect_files.push_back(d.str);
                    }
                    if (cm.id.empty() || cm.url.empty() || cm.sha256.size() != 64u) continue;
                    bool dup = false;
                    for (auto& ex : catalog) {
                        if (ex.id == cm.id) { ex = cm; dup = true; break; }
                    }
                    if (!dup) {
                        catalog.push_back(std::move(cm));
                        ++added;
                    }
                }
            }
            std::lock_guard<std::mutex> lk(mtx);
            job.busy = false;
            job.last_ok = (failed == 0 || added > 0);
            if (added > 0) {
                job.message = "Synced remote feeds: +" + std::to_string(added) + " mod(s) added.";
            } else if (failed > 0) {
                job.message = "Remote feed sync partial/failed (" + last_err + ").";
            } else {
                job.message = "Remote feeds synced (catalog already up to date).";
            }
        });
        out_msg = "Syncing remote trusted mod catalogs...";
        return true;
    }

    static bool save_dynamic_json_key(const fs::path& file_path, const std::string& key, const std::string& new_val) {
        std::ifstream in(file_path, std::ios::binary);
        if (!in) return false;
        std::ostringstream ss; ss << in.rdbuf();
        std::string txt = ss.str();
        in.close();

        std::string needle = "\"" + key + "\"";
        size_t pos = txt.find(needle);
        if (pos == std::string::npos) return false;
        size_t colon = txt.find(':', pos + needle.size());
        if (colon == std::string::npos) return false;
        size_t vstart = colon + 1;
        while (vstart < txt.size() && std::isspace(static_cast<unsigned char>(txt[vstart]))) ++vstart;
        if (vstart >= txt.size()) return false;

        size_t vend = vstart;
        bool was_quoted = (txt[vstart] == '"');
        if (was_quoted) {
            ++vend;
            while (vend < txt.size() && txt[vend] != '"') {
                if (txt[vend] == '\\' && vend + 1 < txt.size()) vend += 2;
                else ++vend;
            }
            if (vend < txt.size()) ++vend;
        } else {
            while (vend < txt.size() && txt[vend] != ',' && txt[vend] != '}' && txt[vend] != '\r' && txt[vend] != '\n') ++vend;
            while (vend > vstart && std::isspace(static_cast<unsigned char>(txt[vend - 1]))) --vend;
        }

        std::string repl = was_quoted ? ("\"" + new_val + "\"") : new_val;
        txt.replace(vstart, vend - vstart, repl);

        std::ofstream out(file_path, std::ios::binary | std::ios::trunc);
        if (!out) return false;
        out << txt;
        return out.good();
    }

    bool remove_trusted_source(const std::string& host_or_id, std::string& out_msg) {
        std::lock_guard<std::mutex> lk(mtx);
        std::string needle = to_lo(host_or_id);
        for (auto it = trusted_sources.begin(); it != trusted_sources.end(); ++it) {
            if (to_lo(it->id) == needle || to_lo(it->host) == needle) {
                if (!it->is_custom) {
                    out_msg = it->name + " is a built-in mainstream source.";
                    return false;
                }
                std::string removed_host = it->host;
                trusted_sources.erase(it);
                save_custom_sources_locked();
                out_msg = "Removed custom trusted source: " + removed_host;
                return true;
            }
        }
        out_msg = "Trusted source not found.";
        return false;
    }

    std::vector<CatalogMod> filter_catalog(const std::string& search_query,
                                           const std::string& category_filter,
                                           bool installed_only) const {
        std::string q = to_lo(trm(search_query));
        std::string cat = to_lo(trm(category_filter));
        std::vector<CatalogMod> out;
        for (const auto& cm : catalog) {
            if (installed_only && !is_catalog_mod_installed(cm)) continue;
            if (!cat.empty() && cat != "all") {
                std::string c_lo = to_lo(cm.category);
                if (cat == "vehicles") {
                    if (c_lo.find("vehicle") == std::string::npos && c_lo.find("garage") == std::string::npos && c_lo.find("tuning") == std::string::npos) continue;
                } else if (cat == "gameplay") {
                    if (c_lo.find("navigation") == std::string::npos && c_lo.find("activit") == std::string::npos && c_lo.find("roleplay") == std::string::npos && c_lo.find("world") == std::string::npos) continue;
                } else if (cat == "audio_hud") {
                    if (c_lo.find("audio") == std::string::npos && c_lo.find("radio") == std::string::npos && c_lo.find("hud") == std::string::npos && c_lo.find("combat") == std::string::npos) continue;
                } else if (c_lo.find(cat) == std::string::npos) {
                    continue;
                }
            }
            if (!q.empty()) {
                std::string hay = to_lo(cm.name + " " + cm.author + " " + cm.category + " " + cm.description + " " + cm.source);
                for (const auto& tg : cm.tags) { hay.push_back(' '); hay += to_lo(tg); }
                if (hay.find(q) == std::string::npos) continue;
            }
            out.push_back(cm);
        }
        return out;
    }

    void reload_catalog() {
        std::lock_guard<std::mutex> lk(mtx);
        allowlisted_hosts = {"github.com", "objects.githubusercontent.com",
                             "release-assets.githubusercontent.com", "raw.githubusercontent.com",
                             "gta6-mods.fr", "www.gta6-mods.fr",
                             "www.nexusmods.com", "api.nexusmods.com", "files.nexus-cdn.com",
                             "vise.run", "mods.vise.run",
                             "www.gta5-mods.com", "files.gta5-mods.com"};
        trusted_sources.clear();
        catalog.clear();
        fs::path cat_path = plugins_dir / "approved_sources.json";
        std::ifstream in(cat_path, std::ios::binary);
        if (!in) {
            load_custom_sources_locked();
            return;
        }
        std::ostringstream ss; ss << in.rdbuf();
        std::string txt = ss.str();

        gta6ui::JVal root;
        gta6ui::JParser parser(txt);
        if (!parser.parse(root) || root.kind != gta6ui::JVal::JOBJ) {
            load_custom_sources_locked();
            return;
        }

        if (const auto* ah = root.get("allowlisted_hosts"); ah && ah->kind == gta6ui::JVal::JARR) {
            std::vector<std::string> hosts;
            for (const auto& h : ah->arr) if (h.kind == gta6ui::JVal::JSTR && !h.str.empty()) hosts.push_back(h.str);
            if (!hosts.empty()) allowlisted_hosts = std::move(hosts);
        }
        if (const auto* tsa = root.get("trusted_sources"); tsa && tsa->kind == gta6ui::JVal::JARR) {
            for (const auto& s : tsa->arr) {
                if (s.kind != gta6ui::JVal::JOBJ) continue;
                TrustedSource ts;
                if (const auto* v = s.get("id")) ts.id = v->as_str();
                if (const auto* v = s.get("name")) ts.name = v->as_str();
                if (const auto* v = s.get("host")) ts.host = v->as_str();
                if (const auto* v = s.get("description")) ts.description = v->as_str();
                ts.is_custom = false;
                if (!ts.host.empty()) trusted_sources.push_back(std::move(ts));
            }
        }
        if (const auto* ms = root.get("mods"); ms && ms->kind == gta6ui::JVal::JARR) {
            for (const auto& m : ms->arr) {
                if (m.kind != gta6ui::JVal::JOBJ) continue;
                CatalogMod cm;
                if (const auto* v = m.get("id")) cm.id = v->as_str();
                if (const auto* v = m.get("name")) cm.name = v->as_str();
                if (const auto* v = m.get("author")) cm.author = v->as_str();
                if (const auto* v = m.get("source")) cm.source = v->as_str();
                if (cm.source.empty()) cm.source = "github-releases";
                if (const auto* v = m.get("version")) cm.version = v->as_str();
                if (const auto* v = m.get("category")) cm.category = v->as_str();
                if (const auto* v = m.get("description")) cm.description = v->as_str();
                if (const auto* v = m.get("url")) cm.url = v->as_str();
                if (const auto* v = m.get("sha256")) cm.sha256 = to_lo(v->as_str());
                if (const auto* v = m.get("config_ini")) cm.config_ini = v->as_str();
                if (const auto* tg = m.get("tags"); tg && tg->kind == gta6ui::JVal::JARR) {
                    for (const auto& d : tg->arr) if (d.kind == gta6ui::JVal::JSTR && !d.str.empty()) cm.tags.push_back(d.str);
                }
                if (const auto* df = m.get("detect_files"); df && df->kind == gta6ui::JVal::JARR) {
                    for (const auto& d : df->arr) if (d.kind == gta6ui::JVal::JSTR && !d.str.empty()) cm.detect_files.push_back(d.str);
                }
                if (!cm.id.empty() && !cm.url.empty() && cm.sha256.size() == 64u) {
                    catalog.push_back(std::move(cm));
                }
            }
        }
        load_custom_sources_locked();
    }

    void load_manifest() {
        std::lock_guard<std::mutex> lk(mtx);
        installed.clear();
        fs::path mp = data_dir / "installed_mods.json";
        std::ifstream in(mp, std::ios::binary);
        if (!in) return;
        std::ostringstream ss; ss << in.rdbuf();
        gta6ui::JVal root;
        gta6ui::JParser p(ss.str());
        if (!p.parse(root) || root.kind != gta6ui::JVal::JOBJ) return;
        const auto* arr = root.get("mods");
        if (!arr || arr->kind != gta6ui::JVal::JARR) return;
        for (const auto& item : arr->arr) {
            if (item.kind != gta6ui::JVal::JOBJ) continue;
            InstalledRecord rec;
            if (const auto* v = item.get("id")) rec.id = v->as_str();
            if (const auto* v = item.get("version")) rec.version = v->as_str();
            if (const auto* fl = item.get("files"); fl && fl->kind == gta6ui::JVal::JARR) {
                for (const auto& f : fl->arr) if (f.kind == gta6ui::JVal::JSTR && !f.str.empty()) rec.files.push_back(f.str);
            }
            if (!rec.id.empty()) installed[rec.id] = std::move(rec);
        }
    }

    void save_manifest_locked() const {
        std::error_code ec;
        fs::create_directories(data_dir, ec);
        std::ostringstream o;
        o << "{\n  \"schema\": 1,\n  \"mods\": [\n";
        bool first = true;
        for (const auto& kv : installed) {
            if (!first) o << ",\n";
            first = false;
            o << "    {\"id\":\"" << kv.second.id << "\",\"version\":\"" << kv.second.version << "\",\"files\":[";
            for (size_t i = 0; i < kv.second.files.size(); ++i) {
                if (i) o << ",";
                o << "\"";
                for (char ch : kv.second.files[i]) {
                    if (ch == '\\') o << "/";
                    else if (ch == '"') o << "\\\"";
                    else o << ch;
                }
                o << "\"";
            }
            o << "]}";
        }
        o << "\n  ]\n}\n";
        fs::path mp = data_dir / "installed_mods.json";
        fs::path tmp = mp; tmp += ".tmp";
        {
            std::ofstream out(tmp, std::ios::binary | std::ios::trunc);
            out << o.str();
        }
        fs::rename(tmp, mp, ec);
        if (ec) {
            std::ofstream out(mp, std::ios::binary | std::ios::trunc);
            out << o.str();
            fs::remove(tmp, ec);
        }
    }

    bool is_catalog_mod_installed(const CatalogMod& cm) const {
        if (installed.count(cm.id) > 0) return true;
        std::error_code ec;
        for (const auto& rel : cm.detect_files) {
            if (fs::is_regular_file(vise_root / rel, ec)) return true;
        }
        return false;
    }

    JobStatus status_snapshot() {
        std::lock_guard<std::mutex> lk(mtx);
        return job;
    }

    bool start_install_async(const std::string& mod_id, std::string& out_msg) {
        CatalogMod target;
        std::vector<std::string> hosts;
        fs::path vroot, pdir, sdir;
        {
            std::lock_guard<std::mutex> lk(mtx);
            if (job.busy) {
                out_msg = "Another mod install is already in progress (" + job.mod_id + ").";
                return false;
            }
            bool found = false;
            for (const auto& cm : catalog) {
                if (cm.id == mod_id) { target = cm; found = true; break; }
            }
            if (!found) { out_msg = "Mod not found in approved catalog."; return false; }
            hosts = allowlisted_hosts;
            vroot = vise_root; pdir = plugins_dir; sdir = scripts_dir;
            job = {true, target.id, "Downloading " + target.name + " v" + target.version + "...", false};
        }
        if (worker.joinable()) worker.join();
        worker = std::thread([this, target, hosts, vroot, pdir, sdir]() {
            auto set_status = [&](bool busy, bool ok, const std::string& msg) {
                std::lock_guard<std::mutex> lk(mtx);
                job.busy = busy;
                job.mod_id = target.id;
                job.last_ok = ok;
                job.message = msg;
            };

            std::vector<uint8_t> bytes;
            std::string err;
            if (!download_https_allowlisted(target.url, hosts, bytes, err)) {
                set_status(false, false, "Install failed: " + err);
                return;
            }
            set_status(true, false, "Verifying SHA-256 signature for " + target.name + "...");
            std::string actual_sha;
            if (!compute_sha256_hex(bytes, actual_sha) || actual_sha != target.sha256) {
                set_status(false, false, "Security block: SHA-256 checksum mismatch for " + target.name + "!");
                return;
            }

            set_status(true, false, "Extracting verified archive for " + target.name + "...");
            std::error_code ec;
            fs::path temp_root = fs::temp_directory_path(ec) / ("vicefix_mod_" + target.id + "_" + std::to_string(GetTickCount64()));
            fs::path zip_file = temp_root / "pkg.zip";
            fs::path stage_dir = temp_root / "stage";
            fs::create_directories(stage_dir, ec);
            {
                std::ofstream zo(zip_file, std::ios::binary | std::ios::trunc);
                zo.write(reinterpret_cast<const char*>(bytes.data()), static_cast<std::streamsize>(bytes.size()));
            }
            if (!extract_zip_via_system_tar(zip_file, stage_dir, err)) {
                fs::remove_all(temp_root, ec);
                set_status(false, false, "Extract failed: " + err);
                return;
            }

            // Unwrap single top-level directory inside archive if present
            fs::path content_root = stage_dir;
            {
                std::vector<fs::path> top_dirs, top_files;
                for (const auto& e : fs::directory_iterator(stage_dir, ec)) {
                    if (e.is_directory(ec)) top_dirs.push_back(e.path());
                    else if (e.is_regular_file(ec)) top_files.push_back(e.path());
                }
                if (top_files.empty() && top_dirs.size() == 1u) {
                    std::string dn = to_lo(top_dirs[0].filename().string());
                    if (dn != "plugins" && dn != "scripts" && dn != "mods") {
                        content_root = top_dirs[0];
                    }
                }
            }

            fs::path canon_root = fs::weakly_canonical(content_root, ec);
            std::vector<std::string> copied_rel;
            bool need_restart = false;

            for (const auto& e : fs::recursive_directory_iterator(content_root, ec)) {
                if (e.is_symlink(ec) || !e.is_regular_file(ec)) continue;
                fs::path cp = fs::weakly_canonical(e.path(), ec);
                std::string cp_s = cp.string(), cr_s = canon_root.string();
                if (cp_s.size() < cr_s.size() || cp_s.compare(0, cr_s.size(), cr_s) != 0) continue; // zip-slip guard
                std::string ext = to_lo(e.path().extension().string());
                if (!is_safe_mod_ext(ext)) continue;

                fs::path rel = fs::relative(e.path(), content_root, ec);
                std::string rel_generic = rel.generic_string();
                if (rel_generic.find("..") != std::string::npos) continue;
                std::string rel_lo = to_lo(rel_generic);

                fs::path dst;
                if (rel_lo.rfind("plugins/", 0) == 0) {
                    dst = vroot / rel;
                } else if (rel_lo.rfind("scripts/", 0) == 0) {
                    dst = vroot / rel;
                } else if (rel_lo.rfind("mods/", 0) == 0) {
                    dst = vroot / rel;
                } else if (ext == ".asi" || ext == ".ini" || ext == ".toml" || ext == ".dll") {
                    dst = pdir / rel.filename();
                } else if (ext == ".luau" || ext == ".lua") {
                    dst = sdir / rel.filename();
                } else {
                    continue; // ignore archive READMEs/licenses at root
                }

                // Preserve existing user INI config when updating an already-configured mod
                if (ext == ".ini" && fs::is_regular_file(dst, ec)) {
                    fs::path r_rel = fs::relative(dst, vroot, ec);
                    copied_rel.push_back(r_rel.generic_string());
                    continue;
                }
                fs::create_directories(dst.parent_path(), ec);
                if (!fs::copy_file(e.path(), dst, fs::copy_options::overwrite_existing, ec) || ec) {
                    // Active DLL/ASI locked -> stage side-by-side swap via .uninstall_pending
                    bool def = false;
                    if (safe_remove_file_or_defer(dst, pdir / ".uninstall_pending", def)) {
                        ec.clear();
                        fs::copy_file(e.path(), dst, fs::copy_options::overwrite_existing, ec);
                    }
                }
                if (!ec) {
                    if (ext == ".asi" || ext == ".dll") need_restart = true;
                    fs::path r_rel = fs::relative(dst, vroot, ec);
                    copied_rel.push_back(r_rel.generic_string());
                }
            }
            fs::remove_all(temp_root, ec);

            if (copied_rel.empty()) {
                set_status(false, false, "Archive contained no installable VISE plugin/script files.");
                return;
            }
            {
                std::lock_guard<std::mutex> lk(mtx);
                installed[target.id] = {target.id, target.version, copied_rel};
                save_manifest_locked();
            }
            std::string ok_msg = "Installed " + target.name + " v" + target.version + " (" +
                                 std::to_string(copied_rel.size()) + " file(s))." +
                                 (need_restart ? " Restart GTA VI to load new native plugin." : " Active now!");
            set_status(false, true, ok_msg);
        });
        out_msg = "Downloading & verifying " + target.name + " v" + target.version + "...";
        return true;
    }

    bool uninstall_catalog_mod(const std::string& mod_id, std::string& out_msg) {
        std::lock_guard<std::mutex> lk(mtx);
        if (job.busy) { out_msg = "Wait for current download to finish first."; return false; }

        std::vector<std::string> files;
        auto it = installed.find(mod_id);
        if (it != installed.end()) {
            files = it->second.files;
        }
        for (const auto& cm : catalog) {
            if (cm.id == mod_id) {
                for (const auto& df : cm.detect_files) {
                    if (std::find(files.begin(), files.end(), df) == files.end()) files.push_back(df);
                }
                break;
            }
        }
        if (files.empty()) {
            out_msg = "No tracked files found to uninstall for " + mod_id + ".";
            return false;
        }

        int removed = 0;
        bool any_deferred = false;
        for (const auto& rel : files) {
            if (rel.find("..") != std::string::npos) continue;
            fs::path full = vise_root / rel;
            bool def = false;
            if (safe_remove_file_or_defer(full, plugins_dir / ".uninstall_pending", def)) {
                removed++;
                if (def) any_deferred = true;
            }
        }
        installed.erase(mod_id);
        save_manifest_locked();
        out_msg = "Uninstalled " + mod_id + " (" + std::to_string(removed) + " file(s))." +
                  (any_deferred ? " Loaded plugin moved to pending cleanup for next launch." : "");
        return true;
    }

    bool uninstall_single_file(const std::string& kind, const std::string& file, std::string& out_msg) {
        std::lock_guard<std::mutex> lk(mtx);
        if (file.empty() || file.find('/') != std::string::npos || file.find('\\') != std::string::npos ||
            file.find("..") != std::string::npos) {
            out_msg = "Invalid filename.";
            return false;
        }
        fs::path base = (kind == "dll") ? native_mods_dir : (kind == "asi" ? plugins_dir : (kind == "luau" ? scripts_dir : fs::path{}));
        if (base.empty()) { out_msg = "Mod directory unavailable."; return false; }

        bool def1 = false, def2 = false;
        std::error_code ec;
        bool existed = fs::exists(base / file, ec) || fs::exists(base / ".disabled" / file, ec);
        if (!existed) { out_msg = file + " is already removed."; return false; }

        bool ok1 = safe_remove_file_or_defer(base / file, base / ".uninstall_pending", def1);
        bool ok2 = safe_remove_file_or_defer(base / ".disabled" / file, base / ".uninstall_pending", def2);
        if (!ok1 && !ok2) { out_msg = "Could not remove " + file + "."; return false; }

        out_msg = "Uninstalled " + file + ((def1 || def2) ? " (completes cleanly on next launch)." : ".");
        return true;
    }

    // Scans plugins/*.ini dynamically so NativeFirstPerson, NativeQuit, Real Garages, ViceGarage,
    // and ANY newly installed mod's INI can be configured 100% inside GTA VI Pause > Mods!
    std::vector<DynamicIniGroup> scan_dynamic_ini_configs() const {
        std::vector<DynamicIniGroup> groups;
        std::error_code ec;
        if (plugins_dir.empty() || !fs::is_directory(plugins_dir, ec)) return groups;

        // Collect all .ini files, prioritizing NativeFirstPerson.ini and NativeQuit.ini first!
        std::vector<fs::path> files;
        for (const auto& e : fs::directory_iterator(plugins_dir, ec)) {
            if (!e.is_regular_file(ec)) continue;
            if (to_lo(e.path().extension().string()) != ".ini") continue;
            std::string fn_lo = to_lo(e.path().filename().string());
            // Skip files already exposed in dedicated Gameplay tabs
            if (fn_lo == "classic_mode_vise.ini" || fn_lo == "mod_manager_bridge.ini") continue;
            files.push_back(e.path());
        }
        auto prio = [](const fs::path& p) {
            std::string lo = to_lo(p.filename().string());
            if (lo == "nativefirstperson.ini") return 0;
            if (lo == "nativequit.ini")        return 1;
            if (lo == "real-garages-vi.ini")   return 2;
            if (lo == "vicegarage.ini")        return 3;
            if (lo == "vicegarageboats.ini")   return 4;
            if (lo == "vise-mnk.ini")          return 5;
            return 10;
        };
        std::sort(files.begin(), files.end(), [&](const fs::path& a, const fs::path& b) {
            int pa = prio(a), pb = prio(b);
            return (pa != pb) ? (pa < pb) : (to_lo(a.filename().string()) < to_lo(b.filename().string()));
        });

        for (const auto& fp : files) {
            std::ifstream in(fp, std::ios::binary);
            if (!in) continue;
            std::ostringstream ss; ss << in.rdbuf();
            std::string txt = ss.str();
            if (txt.size() > 65536u) continue;

            std::string fname = fp.filename().string();
            std::string fn_lo = to_lo(fname);
            DynamicIniGroup grp;
            grp.file_name = fname;
            if (fn_lo == "nativefirstperson.ini")    grp.section_title = "TOTAL FIRST PERSON (NATIVEFIRSTPERSON)";
            else if (fn_lo == "nativequit.ini")      grp.section_title = "NATIVE QUIT (PAUSE > QUIT GAME)";
            else if (fn_lo == "real-garages-vi.ini") grp.section_title = "REAL GARAGES VI (SUNSHINE)";
            else if (fn_lo == "vicegarage.ini")      grp.section_title = "VICEGARAGE (MEGA-LOTS)";
            else if (fn_lo == "vicegarageboats.ini") grp.section_title = "VICEGARAGEBOATS (MARINAS)";
            else if (fn_lo == "vise-mnk.ini")        grp.section_title = "VISE-MNK (KEYBOARD & MOUSE BRIDGE)";
            else grp.section_title = to_up(fp.stem().string()) + " CONFIG";

            std::istringstream iss(txt);
            std::string line, cur_sec, last_comment;
            while (std::getline(iss, line)) {
                if (!line.empty() && line.back() == '\r') line.pop_back();
                std::string t = trm(line);
                if (t.empty()) { last_comment.clear(); continue; }
                if (t[0] == ';' || t[0] == '#') {
                    std::string cm = trm(std::string_view(t).substr(1));
                    if (!cm.empty() && cm.find("---") == std::string::npos) {
                        if (!last_comment.empty()) last_comment += " ";
                        last_comment += cm;
                    }
                    continue;
                }
                if (t.front() == '[' && t.back() == ']') {
                    cur_sec = t;
                    last_comment.clear();
                    continue;
                }
                size_t eq = t.find('=');
                if (eq == std::string::npos) { last_comment.clear(); continue; }
                std::string k = trm(std::string_view(t).substr(0, eq));
                std::string raw_v = trm(std::string_view(t).substr(eq + 1));
                size_t icm = raw_v.find_first_of(";#");
                if (icm != std::string::npos) raw_v = trm(std::string_view(raw_v).substr(0, icm));
                if (k.empty()) { last_comment.clear(); continue; }

                DynamicIniKey dk;
                dk.file_name = fname;
                dk.file_path = fp;
                dk.section = cur_sec;
                dk.key = k;
                dk.label = nice_key_title(k);
                dk.value = raw_v;
                dk.def_value = raw_v;
                dk.help = last_comment.empty() ? ("Config key '" + k + "' in plugins/" + fname + ".") : last_comment;
                dk.spaces_around_eq = (t.find(" = ") != std::string::npos);
                last_comment.clear();

                std::string klo = to_lo(k);
                bool bv = false;

                // Curated rich option lists for NativeFirstPerson, NativeQuit & known mods!
                if (fn_lo == "nativefirstperson.ini" && klo == "toggle_key") {
                    dk.is_list = true;
                    dk.label = "First-Person Quick-Toggle Key";
                    dk.raw_vals  = {"F6", "F7", "F8", "CapsLock", "Mouse4", "Mouse5", "Numpad0", "V", "off"};
                    dk.disp_vals = {"F6 (Default)", "F7", "F8", "Caps Lock", "Mouse 4", "Mouse 5", "Numpad 0", "V", "Disabled"};
                    dk.def_value = "F6";
                } else if (fn_lo == "nativefirstperson.ini" && klo == "controller_shortcut") {
                    dk.is_list = true;
                    dk.label = "First-Person Controller Chord";
                    dk.raw_vals  = {"lb_back", "lb_r3", "rb_r3", "off"};
                    dk.disp_vals = {"LB + View / Share", "LB + R3", "RB + R3", "Camera Menu Y Only"};
                    dk.def_value = "lb_back";
                } else if (fn_lo == "nativefirstperson.ini" &&
                           (klo == "fov_on_foot" || klo == "fov_in_vehicle" ||
                            klo == "fov_third_person" || klo == "fov_third_person_vehicle")) {
                    dk.is_list = true;
                    dk.raw_vals  = {"default", "75", "80", "85", "90", "95", "100", "105", "110", "115", "120", "130", "140"};
                    dk.disp_vals = {"Default", "75 deg", "80 deg", "85 deg", "90 deg", "95 deg", "100 deg", "105 deg", "110 deg", "115 deg", "120 deg", "130 deg", "140 deg"};
                    dk.def_value = (klo.find("third") != std::string::npos) ? "default" : "90";
                } else if (fn_lo == "nativequit.ini" && klo == "alert_background") {
                    dk.is_list = true;
                    dk.raw_vals  = {"0", "1", "2", "3", "4", "5", "6"};
                    dk.disp_vals = {"None", "Art 1", "Art 2", "Art 3", "Art 4", "Art 5", "Art 6"};
                    dk.def_value = "2";
                } else if (fn_lo == "nativequit.ini" && klo == "language") {
                    dk.is_list = true;
                    dk.raw_vals  = {"auto", "en", "pt", "es", "fr", "de", "it", "pl", "ru", "ko", "ja", "zh", "tr"};
                    dk.disp_vals = {"Auto (Game)", "English", "Português", "Español", "Français", "Deutsch", "Italiano", "Polski", "Русский", "한국어", "日本語", "中文", "Türkçe"};
                    dk.def_value = "auto";
                } else if (fn_lo == "real-garages-vi.ini" && klo == "price_multiplier") {
                    dk.is_list = true;
                    dk.raw_vals  = {"0.5", "0.75", "1.0", "1.25", "1.5", "2.0", "3.0"};
                    dk.disp_vals = {"0.50x", "0.75x", "1.00x", "1.25x", "1.50x", "2.00x", "3.00x"};
                    dk.def_value = "1.0";
                } else if (fn_lo == "vicegarage.ini" && klo == "cars") {
                    dk.is_list = true;
                    dk.raw_vals  = {"nose out", "nose in"};
                    dk.disp_vals = {"Nose Out", "Nose In"};
                } else if (fn_lo == "vicegarage.ini" && klo == "cars go to") {
                    dk.is_list = true;
                    dk.raw_vals  = {"lots first", "nearest"};
                    dk.disp_vals = {"Lots First", "Nearest Garage"};
                } else if (parse_bool_val(raw_v, bv)) {
                    dk.is_bool = true;
                } else {
                    // Check numeric integer/float value -> generate clean surrounding stepped list
                    char* endp = nullptr;
                    std::string num_s = raw_v;
                    bool pct = (!num_s.empty() && num_s.back() == '%');
                    if (pct) num_s.pop_back();
                    double dv = std::strtod(num_s.c_str(), &endp);
                    if (endp && endp != num_s.c_str() && *endp == '\0') {
                        dk.is_list = true;
                        if (pct) {
                            dk.raw_vals  = {"0%", "25%", "50%", "75%", "100%", "125%", "150%", "200%"};
                            dk.disp_vals = dk.raw_vals;
                        } else if (num_s.find('.') != std::string::npos) {
                            dk.raw_vals  = {"0.25", "0.50", "0.75", "1.00", "1.25", "1.50", "2.00", "3.00"};
                            dk.disp_vals = dk.raw_vals;
                        } else {
                            int iv = static_cast<int>(dv);
                            int step = (std::abs(iv) >= 100) ? 25 : ((std::abs(iv) >= 20) ? 5 : 1);
                            int lo_v = std::max(0, iv - step * 3);
                            for (int i = 0; i < 8; ++i) {
                                std::string s = std::to_string(lo_v + i * step);
                                dk.raw_vals.push_back(s);
                                dk.disp_vals.push_back(s);
                            }
                        }
                        if (std::find(dk.raw_vals.begin(), dk.raw_vals.end(), raw_v) == dk.raw_vals.end()) {
                            dk.raw_vals.insert(dk.raw_vals.begin(), raw_v);
                            dk.disp_vals.insert(dk.disp_vals.begin(), raw_v);
                        }
                    } else {
                        continue; // skip opaque free-text path/URL keys
                    }
                }
                grp.keys.push_back(std::move(dk));
            }
            if (!grp.keys.empty()) groups.push_back(std::move(grp));
        }

        // UI-31: Also scan plugins/*.json and scripts/*.json mod config files dynamically!
        static const std::set<std::string> kSkipJson = {
            "approved_sources.json", "installed_mods.json", "trusted_sources.json",
            "vicefix_achievements.json", "achievements.json", "history.json",
            "lab_mode.json", "package.json", "manifest.json", "pending_manifest.json"
        };
        std::vector<fs::path> json_files;
        for (const auto& dir : {plugins_dir, scripts_dir}) {
            if (dir.empty() || !fs::is_directory(dir, ec)) continue;
            for (const auto& e : fs::directory_iterator(dir, ec)) {
                if (!e.is_regular_file(ec)) continue;
                if (to_lo(e.path().extension().string()) != ".json") continue;
                std::string fn_lo = to_lo(e.path().filename().string());
                if (kSkipJson.count(fn_lo) || fn_lo.rfind("vicefix_", 0) == 0) continue;
                json_files.push_back(e.path());
            }
        }
        std::sort(json_files.begin(), json_files.end(), [](const fs::path& a, const fs::path& b) {
            return to_lo(a.filename().string()) < to_lo(b.filename().string());
        });
        for (const auto& jp : json_files) {
            std::ifstream in(jp, std::ios::binary);
            if (!in) continue;
            std::ostringstream ss; ss << in.rdbuf();
            std::string txt = ss.str();
            if (txt.size() > 65536u) continue;
            gta6ui::JVal root;
            gta6ui::JParser parser(txt);
            if (!parser.parse(root) || root.kind != gta6ui::JVal::JOBJ) continue;

            DynamicIniGroup grp;
            grp.file_name = jp.filename().string();
            grp.section_title = to_up(jp.stem().string()) + " (JSON CONFIG)";
            for (const auto& kv : root.obj) {
                const std::string& k = kv.first;
                const auto& val = kv.second;
                if (k.empty() || k == "schema" || k == "version" || k == "$schema") continue;
                DynamicIniKey dk;
                dk.file_name = grp.file_name;
                dk.file_path = jp;
                dk.key = k;
                dk.label = nice_key_title(k);
                dk.help = "Mod configuration option '" + k + "' (" + grp.file_name + ").";
                dk.is_json = true;
                if (val.kind == gta6ui::JVal::JBOOL) {
                    dk.is_bool = true;
                    dk.value = val.b ? "true" : "false";
                    dk.def_value = dk.value;
                } else if (val.kind == gta6ui::JVal::JNUM) {
                    dk.is_list = true;
                    char nb[48];
                    bool is_int = (std::fabs(val.num - std::round(val.num)) < 1e-6);
                    if (is_int) std::snprintf(nb, sizeof(nb), "%lld", static_cast<long long>(std::llround(val.num)));
                    else std::snprintf(nb, sizeof(nb), "%.2f", val.num);
                    dk.value = nb;
                    dk.def_value = nb;
                    if (is_int) {
                        int iv = static_cast<int>(std::llround(val.num));
                        int step = (std::abs(iv) >= 100) ? 25 : ((std::abs(iv) >= 20) ? 5 : 1);
                        int lo_v = std::max(0, iv - step * 3);
                        for (int i = 0; i < 8; ++i) {
                            std::string s = std::to_string(lo_v + i * step);
                            dk.raw_vals.push_back(s);
                            dk.disp_vals.push_back(s);
                        }
                    } else {
                        dk.raw_vals = {"0.25", "0.50", "0.75", "1.00", "1.25", "1.50", "2.00", "3.00"};
                        dk.disp_vals = dk.raw_vals;
                    }
                    if (std::find(dk.raw_vals.begin(), dk.raw_vals.end(), dk.value) == dk.raw_vals.end()) {
                        dk.raw_vals.insert(dk.raw_vals.begin(), dk.value);
                        dk.disp_vals.insert(dk.disp_vals.begin(), dk.value);
                    }
                } else {
                    continue;
                }
                grp.keys.push_back(std::move(dk));
            }
            if (!grp.keys.empty()) groups.push_back(std::move(grp));
        }
        return groups;
    }
};

} // namespace vicefix_mods
