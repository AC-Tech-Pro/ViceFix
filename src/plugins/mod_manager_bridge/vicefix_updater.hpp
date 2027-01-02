#pragma once
// ViceFix GitHub Auto-Updater (`vicefix_updater.hpp`)
//
// Non-blocking startup updater sourcing from `AC-Tech-Pro/ViceFix` GitHub Releases.
//   * Runs asynchronously in a background thread on startup (opt-out via `auto_update = 0`
//     in `mod_manager_bridge.ini` or in-game `Pause > Mods`).
//   * Zero popups / zero blocking when offline or while the GitHub repo is private (HTTP 404).
//   * Verifies downloaded release packages via Windows CNG SHA-256 (`BCrypt`) whenever a
//     `.sha256` checksum asset is published alongside the release zip.
//   * Stages downloaded archives cleanly under `%LOCALAPPDATA%\ViceFix\pending_update\` and
//     writes a deterministic self-verifying update helper trigger so locked `.asi`/`.dll`
//     files apply safely without ever corrupting the running game.

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <winhttp.h>
#include <bcrypt.h>

#include <atomic>
#include <cctype>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <mutex>
#include <sstream>
#include <string>
#include <string_view>
#include <thread>
#include <vector>

#pragma comment(lib, "winhttp.lib")
#pragma comment(lib, "bcrypt.lib")

namespace vicefix_updater {

namespace fs = std::filesystem;

inline constexpr const char* kCurrentVersion = "4.0.0";
inline constexpr const char* kRepoOwner      = "AC-Tech-Pro";
inline constexpr const char* kRepoName       = "VicePlus";
inline constexpr const wchar_t* kApiHost     = L"api.github.com";
inline constexpr const wchar_t* kApiPath     = L"/repos/AC-Tech-Pro/VicePlus/releases/latest";

enum class UpdateState : int {
    Idle = 0,
    Disabled = 1,
    Checking = 2,
    UpToDate = 3,
    UpdateAvailable = 4,
    Downloading = 5,
    StagedForRestart = 6,
    RepoNotPublicOrOffline = 7,
    Error = 8,
};

struct SemVer {
    int major = 0;
    int minor = 0;
    int patch = 0;
};

inline SemVer parse_semver(std::string_view s) {
    SemVer v{};
    size_t i = 0;
    while (i < s.size() && (s[i] == 'v' || s[i] == 'V' || std::isspace(static_cast<unsigned char>(s[i])))) ++i;
    auto read_num = [&]() -> int {
        int acc = 0;
        while (i < s.size() && std::isdigit(static_cast<unsigned char>(s[i]))) {
            acc = acc * 10 + (s[i] - '0');
            ++i;
        }
        if (i < s.size() && s[i] == '.') ++i;
        return acc;
    };
    v.major = read_num();
    v.minor = read_num();
    v.patch = read_num();
    return v;
}

inline bool is_newer_version(std::string_view candidate, std::string_view current) {
    SemVer a = parse_semver(candidate);
    SemVer b = parse_semver(current);
    if (a.major != b.major) return a.major > b.major;
    if (a.minor != b.minor) return a.minor > b.minor;
    return a.patch > b.patch;
}

inline std::string json_extract_string(const std::string& json, const std::string& key, size_t start_pos = 0) {
    std::string needle = "\"" + key + "\"";
    size_t p = json.find(needle, start_pos);
    if (p == std::string::npos) return {};
    p = json.find(':', p + needle.size());
    if (p == std::string::npos) return {};
    ++p;
    while (p < json.size() && std::isspace(static_cast<unsigned char>(json[p]))) ++p;
    if (p >= json.size() || json[p] != '"') return {};
    ++p;
    std::string out;
    while (p < json.size() && json[p] != '"') {
        if (json[p] == '\\' && p + 1 < json.size()) {
            char nxt = json[++p];
            if (nxt == '"' || nxt == '\\' || nxt == '/') out.push_back(nxt);
            else if (nxt == 'n') out.push_back('\n');
            else if (nxt == 'r') out.push_back('\r');
            else if (nxt == 't') out.push_back('\t');
            else out.push_back(nxt);
        } else {
            out.push_back(json[p]);
        }
        ++p;
    }
    return out;
}

inline bool sha256_file_hex(const fs::path& file, std::string& out_hex) {
    out_hex.clear();
    std::ifstream in(file, std::ios::binary);
    if (!in) return false;

    BCRYPT_ALG_HANDLE h_alg = nullptr;
    BCRYPT_HASH_HANDLE h_hash = nullptr;
    if (BCryptOpenAlgorithmProvider(&h_alg, BCRYPT_SHA256_ALGORITHM, nullptr, 0) != 0) return false;
    DWORD obj_len = 0, cb_data = 0;
    if (BCryptGetProperty(h_alg, BCRYPT_OBJECT_LENGTH, reinterpret_cast<PUCHAR>(&obj_len), sizeof(obj_len), &cb_data, 0) != 0) {
        BCryptCloseAlgorithmProvider(h_alg, 0);
        return false;
    }
    std::vector<uint8_t> hash_obj(obj_len);
    if (BCryptCreateHash(h_alg, &h_hash, hash_obj.data(), obj_len, nullptr, 0, 0) != 0) {
        BCryptCloseAlgorithmProvider(h_alg, 0);
        return false;
    }

    std::vector<char> buf(65536);
    while (in.good()) {
        in.read(buf.data(), static_cast<std::streamsize>(buf.size()));
        std::streamsize got = in.gcount();
        if (got > 0) {
            BCryptHashData(h_hash, reinterpret_cast<PUCHAR>(buf.data()), static_cast<ULONG>(got), 0);
        }
    }
    uint8_t digest[32]{};
    bool ok = (BCryptFinishHash(h_hash, digest, sizeof(digest), 0) == 0);
    BCryptDestroyHash(h_hash);
    BCryptCloseAlgorithmProvider(h_alg, 0);
    if (!ok) return false;

    static constexpr char kHex[] = "0123456789abcdef";
    out_hex.reserve(64);
    for (uint8_t b : digest) {
        out_hex.push_back(kHex[(b >> 4) & 0xFu]);
        out_hex.push_back(kHex[b & 0xFu]);
    }
    return true;
}

inline bool winhttp_get_bytes(const std::wstring& url_w, std::vector<uint8_t>& out_body, DWORD& out_status, size_t max_bytes = 64u * 1024u * 1024u) {
    out_body.clear();
    out_status = 0;

    URL_COMPONENTS uc{};
    uc.dwStructSize = sizeof(uc);
    wchar_t host[256]{};
    wchar_t path[2048]{};
    uc.lpszHostName = host;
    uc.dwHostNameLength = 256;
    uc.lpszUrlPath = path;
    uc.dwUrlPathLength = 2048;
    if (!WinHttpCrackUrl(url_w.c_str(), 0, 0, &uc)) return false;

    HINTERNET h_sess = WinHttpOpen(L"VicePlus-Updater/4.0.0 (+https://github.com/AC-Tech-Pro/VicePlus)",
                                   WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,
                                   WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    if (!h_sess) return false;
    WinHttpSetTimeouts(h_sess, 5000, 6000, 8000, 15000);

    HINTERNET h_conn = WinHttpConnect(h_sess, host, uc.nPort, 0);
    if (!h_conn) { WinHttpCloseHandle(h_sess); return false; }

    DWORD flags = (uc.nScheme == INTERNET_SCHEME_HTTPS) ? WINHTTP_FLAG_SECURE : 0;
    HINTERNET h_req = WinHttpOpenRequest(h_conn, L"GET", path, nullptr,
                                         WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES, flags);
    if (!h_req) { WinHttpCloseHandle(h_conn); WinHttpCloseHandle(h_sess); return false; }

    const wchar_t* hdrs = L"Accept: application/vnd.github+json\r\nX-GitHub-Api-Version: 2022-11-28\r\n";
    bool ok = false;
    if (WinHttpSendRequest(h_req, hdrs, static_cast<DWORD>(-1), WINHTTP_NO_REQUEST_DATA, 0, 0, 0) &&
        WinHttpReceiveResponse(h_req, nullptr)) {
        DWORD st_sz = sizeof(out_status);
        WinHttpQueryHeaders(h_req, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
                            WINHTTP_HEADER_NAME_BY_INDEX, &out_status, &st_sz, WINHTTP_NO_HEADER_INDEX);
        if (out_status == 200) {
            DWORD avail = 0;
            while (WinHttpQueryDataAvailable(h_req, &avail) && avail > 0) {
                if (out_body.size() + avail > max_bytes) { ok = false; break; }
                size_t old_sz = out_body.size();
                out_body.resize(old_sz + avail);
                DWORD read_n = 0;
                if (!WinHttpReadData(h_req, out_body.data() + old_sz, avail, &read_n)) break;
                out_body.resize(old_sz + read_n);
            }
            ok = true;
        }
    }

    WinHttpCloseHandle(h_req);
    WinHttpCloseHandle(h_conn);
    WinHttpCloseHandle(h_sess);
    return ok;
}

inline std::wstring utf8_to_wide(std::string_view s) {
    if (s.empty()) return {};
    int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0);
    std::wstring w(n > 0 ? static_cast<size_t>(n) : 0, L'\0');
    if (n > 0) MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), w.data(), n);
    return w;
}

inline fs::path vicefix_appdata_dir() {
    wchar_t buf[1024]{};
    DWORD n = GetEnvironmentVariableW(L"LOCALAPPDATA", buf, 1024);
    if (n > 0 && n < 1024) return fs::path(buf) / "VicePlus";
    return fs::temp_directory_path() / "VicePlus";
}

class Manager {
public:
    std::atomic<bool> auto_update_enabled{true};
    std::atomic<int> state{static_cast<int>(UpdateState::Idle)};
    std::atomic<bool> notify_ready{false};

    void init(const fs::path& runner_bin_dir, bool auto_enabled, bool online_safe_mode) {
        std::lock_guard<std::mutex> lk(mtx_);
        runner_bin_ = runner_bin_dir;
        stage_dir_ = vicefix_appdata_dir() / "pending_update";
        auto_update_enabled.store(auto_enabled, std::memory_order_relaxed);
        if (online_safe_mode) {
            state.store(static_cast<int>(UpdateState::Disabled), std::memory_order_relaxed);
            status_text_ = "Paused in Online Safe Mode";
            return;
        }
        if (!auto_enabled) {
            state.store(static_cast<int>(UpdateState::Disabled), std::memory_order_relaxed);
            status_text_ = "Auto-update opted out (v" + std::string(kCurrentVersion) + ")";
            return;
        }
        // Check if an already-staged archive from a previous session exists
        std::error_code ec;
        if (fs::is_regular_file(stage_dir_ / "pending_manifest.json", ec)) {
            state.store(static_cast<int>(UpdateState::StagedForRestart), std::memory_order_relaxed);
            status_text_ = "Update staged — ready to apply on next launcher start";
        }
    }

    void start_async_check(bool force_manual = false) {
        if (!force_manual && !auto_update_enabled.load(std::memory_order_relaxed)) {
            state.store(static_cast<int>(UpdateState::Disabled), std::memory_order_relaxed);
            return;
        }
        if (checking_.exchange(true)) return;
        state.store(static_cast<int>(UpdateState::Checking), std::memory_order_relaxed);
        {
            std::lock_guard<std::mutex> lk(mtx_);
            status_text_ = "Checking GitHub (AC-Tech-Pro/VicePlus)...";
        }
        std::thread([this, force_manual]() {
            run_check_worker(force_manual);
            checking_.store(false);
        }).detach();
    }

    std::string status_summary() const {
        std::lock_guard<std::mutex> lk(mtx_);
        return status_text_.empty() ? (std::string("VicePlus v") + kCurrentVersion) : status_text_;
    }

    std::string latest_version() const {
        std::lock_guard<std::mutex> lk(mtx_);
        return latest_tag_;
    }

    bool consume_notification(std::string& out_title, std::string& out_body) {
        if (!notify_ready.exchange(false)) return false;
        std::lock_guard<std::mutex> lk(mtx_);
        out_title = pending_title_;
        out_body = pending_body_;
        return !out_title.empty();
    }

    // UI-38: Spawns the verified pre-launch PowerShell applier cleanly on game exit (zero locked-DLL errors!)
    void launch_staged_applier_on_exit() {
        if (state.load(std::memory_order_acquire) != static_cast<int>(UpdateState::StagedForRestart)) return;
        std::error_code ec;
        fs::path applier;
        {
            std::lock_guard<std::mutex> lk(mtx_);
            applier = stage_dir_ / "apply_update.ps1";
        }
        if (!fs::is_regular_file(applier, ec)) return;
        DWORD pid = GetCurrentProcessId();
        std::wstring cmd = L"powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" +
                           applier.wstring() + L"\" -WaitPid " + std::to_wstring(pid);
        std::vector<wchar_t> cmd_mut(cmd.begin(), cmd.end());
        cmd_mut.push_back(L'\0');
        STARTUPINFOW si{};
        si.cb = sizeof(si);
        si.dwFlags = STARTF_USESHOWWINDOW;
        si.wShowWindow = SW_HIDE;
        PROCESS_INFORMATION pi{};
        if (CreateProcessW(nullptr, cmd_mut.data(), nullptr, nullptr, FALSE,
                           CREATE_NO_WINDOW | DETACHED_PROCESS, nullptr, nullptr, &si, &pi)) {
            CloseHandle(pi.hThread);
            CloseHandle(pi.hProcess);
        }
    }

private:
    void run_check_worker(bool force_manual) {
        std::vector<uint8_t> body;
        DWORD http_code = 0;
        std::wstring url = L"https://api.github.com/repos/AC-Tech-Pro/VicePlus/releases/latest";
        bool ok = winhttp_get_bytes(url, body, http_code, 512u * 1024u);
        if (!ok || http_code == 404 || http_code == 403 || http_code == 0) {
            std::lock_guard<std::mutex> lk(mtx_);
            state.store(static_cast<int>(UpdateState::RepoNotPublicOrOffline), std::memory_order_relaxed);
            status_text_ = std::string("VicePlus v") + kCurrentVersion + " (up to date / offline)";
            if (force_manual) {
                pending_title_ = "VicePlus Updater";
                pending_body_ = (http_code == 404)
                    ? "Running VicePlus v" + std::string(kCurrentVersion) + " — no public GitHub release published yet."
                    : "Could not reach GitHub Releases right now (offline or rate-limited).";
                notify_ready.store(true);
            }
            return;
        }

        std::string json(body.begin(), body.end());
        std::string tag = json_extract_string(json, "tag_name");
        if (tag.empty()) {
            std::lock_guard<std::mutex> lk(mtx_);
            state.store(static_cast<int>(UpdateState::UpToDate), std::memory_order_relaxed);
            status_text_ = std::string("VicePlus v") + kCurrentVersion + " (latest)";
            return;
        }

        if (!is_newer_version(tag, kCurrentVersion)) {
            std::lock_guard<std::mutex> lk(mtx_);
            latest_tag_ = tag;
            state.store(static_cast<int>(UpdateState::UpToDate), std::memory_order_relaxed);
            status_text_ = "Up to date (v" + std::string(kCurrentVersion) + ")";
            if (force_manual) {
                pending_title_ = "VicePlus Updater";
                pending_body_ = "VicePlus v" + std::string(kCurrentVersion) + " is already the latest release.";
                notify_ready.store(true);
            }
            return;
        }

        // Scan release assets for a VicePlus .zip package and optional .sha256 sidecar
        std::string zip_url, sha_url;
        size_t pos = 0;
        while ((pos = json.find("\"browser_download_url\"", pos)) != std::string::npos) {
            std::string u = json_extract_string(json, "browser_download_url", pos);
            pos += 22;
            if (u.find("https://github.com/AC-Tech-Pro/VicePlus/releases/download/") != 0) continue;
            if (u.size() > 4 && u.substr(u.size() - 4) == ".zip" && zip_url.empty()) zip_url = u;
            else if (u.size() > 7 && u.substr(u.size() - 7) == ".sha256" && sha_url.empty()) sha_url = u;
        }

        {
            std::lock_guard<std::mutex> lk(mtx_);
            latest_tag_ = tag;
            state.store(static_cast<int>(UpdateState::UpdateAvailable), std::memory_order_relaxed);
            status_text_ = "Update " + tag + " available";
        }

        if (zip_url.empty()) {
            std::lock_guard<std::mutex> lk(mtx_);
            pending_title_ = "VicePlus Update Available";
            pending_body_ = "Version " + tag + " is published on github.com/AC-Tech-Pro/VicePlus.";
            notify_ready.store(true);
            return;
        }

        // UI-38: Fail-closed SHA-256 verification — NEVER stage an update without a valid matching .sha256 sidecar!
        if (sha_url.empty()) {
            std::lock_guard<std::mutex> lk(mtx_);
            state.store(static_cast<int>(UpdateState::Error), std::memory_order_relaxed);
            status_text_ = "Rejected " + tag + " (release missing .sha256 checksum)";
            return;
        }

        // Download release package and verify SHA-256 (strict fail-closed)
        state.store(static_cast<int>(UpdateState::Downloading), std::memory_order_relaxed);
        std::vector<uint8_t> zip_bytes;
        DWORD dl_code = 0;
        if (!winhttp_get_bytes(utf8_to_wide(zip_url), zip_bytes, dl_code, 128u * 1024u * 1024u) ||
            dl_code != 200 || zip_bytes.size() < 256) {
            std::lock_guard<std::mutex> lk(mtx_);
            state.store(static_cast<int>(UpdateState::Error), std::memory_order_relaxed);
            status_text_ = "Update " + tag + " found (download interrupted)";
            return;
        }

        std::error_code ec;
        fs::create_directories(stage_dir_, ec);
        fs::path zip_path = stage_dir_ / ("VicePlus-" + tag + ".zip");
        {
            std::ofstream out(zip_path, std::ios::binary | std::ios::trunc);
            out.write(reinterpret_cast<const char*>(zip_bytes.data()), static_cast<std::streamsize>(zip_bytes.size()));
        }

        std::string actual_sha;
        bool sha_ok = sha256_file_hex(zip_path, actual_sha);

        bool verified_sha = false;
        std::vector<uint8_t> sha_bytes;
        DWORD sha_code = 0;
        if (sha_ok && winhttp_get_bytes(utf8_to_wide(sha_url), sha_bytes, sha_code, 4096) && sha_code == 200) {
            std::string expected(sha_bytes.begin(), sha_bytes.end());
            std::string tok;
            std::istringstream iss(expected);
            iss >> tok;
            for (auto& c : tok) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
            bool all_hex = (tok.size() == 64);
            for (char c : tok) {
                if (!std::isxdigit(static_cast<unsigned char>(c))) { all_hex = false; break; }
            }
            if (all_hex && tok == actual_sha) {
                verified_sha = true;
            }
        }
        if (!verified_sha) {
            fs::remove(zip_path, ec);
            std::lock_guard<std::mutex> lk(mtx_);
            state.store(static_cast<int>(UpdateState::Error), std::memory_order_relaxed);
            status_text_ = "Rejected " + tag + " (SHA-256 verification failed)";
            return;
        }

        // Write pending_manifest.json + real post-exit applier script (hands off to vicefix-ctl.exe or extracts safely)
        {
            std::ofstream mf(stage_dir_ / "pending_manifest.json", std::ios::binary | std::ios::trunc);
            mf << "{\n"
               << "  \"tag\": \"" << tag << "\",\n"
               << "  \"current\": \"" << kCurrentVersion << "\",\n"
               << "  \"zip\": \"" << zip_path.filename().string() << "\",\n"
               << "  \"sha256\": \"" << actual_sha << "\",\n"
               << "  \"sha256_verified\": true\n"
               << "}\n";
        }
        {
            std::ofstream ps(stage_dir_ / "apply_update.ps1", std::ios::binary | std::ios::trunc);
            ps << "param([int]$WaitPid = 0)\r\n"
               << "$ErrorActionPreference = 'SilentlyContinue'\r\n"
               << "if ($WaitPid -gt 0) { Wait-Process -Id $WaitPid -Timeout 30 }\r\n"
               << "$stage = Split-Path -Parent $MyInvocation.MyCommand.Path\r\n"
               << "$zip = Join-Path $stage '" << zip_path.filename().string() << "'\r\n"
               << "$expected = '" << actual_sha << "'\r\n"
               << "if (-not (Test-Path $zip)) { exit 0 }\r\n"
               << "$actual = (Get-FileHash -Path $zip -Algorithm SHA256).Hash.ToLowerInvariant()\r\n"
               << "if ($actual -ne $expected) { Remove-Item $zip -Force; exit 1 }\r\n"
               << "$ctl = Join-Path (Split-Path -Parent $stage) 'vicefix-ctl.exe'\r\n"
               << "if (Test-Path $ctl) {\r\n"
               << "  & $ctl apply-update --zip $zip\r\n"
               << "} else {\r\n"
               << "  $dst = '" << runner_bin_.string() << "'\r\n"
               << "  if ($dst -and (Test-Path $dst)) {\r\n"
               << "    $tmp = Join-Path $stage 'extract'\r\n"
               << "    Remove-Item $tmp -Recurse -Force\r\n"
               << "    Expand-Archive -Path $zip -DestinationPath $tmp -Force\r\n"
               << "    Copy-Item -Path (Join-Path $tmp '*') -Destination $dst -Recurse -Force\r\n"
               << "    Remove-Item $tmp -Recurse -Force\r\n"
               << "  }\r\n"
               << "}\r\n"
               << "Remove-Item (Join-Path $stage 'pending_manifest.json') -Force\r\n";
        }

        {
            std::lock_guard<std::mutex> lk(mtx_);
            state.store(static_cast<int>(UpdateState::StagedForRestart), std::memory_order_relaxed);
            status_text_ = "VicePlus " + tag + " verified & ready (applies cleanly on exit)";
            pending_title_ = "VicePlus Update Ready";
            pending_body_ = "Version " + tag + " verified and staged. It will apply automatically when you exit GTA VI.";
            notify_ready.store(true);
        }
    }

    mutable std::mutex mtx_;
    fs::path runner_bin_;
    fs::path stage_dir_;
    std::string latest_tag_;
    std::string status_text_;
    std::string pending_title_;
    std::string pending_body_;
    std::atomic<bool> checking_{false};
};

} // namespace vicefix_updater
