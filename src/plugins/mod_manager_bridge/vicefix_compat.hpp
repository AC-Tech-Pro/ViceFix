#pragma once
// ViceFix Online Mod / GTA Online / Official SixM Compatibility Coordinator (`vicefix_compat.hpp`)
//
// Ensures ViceFix plays cleanly with:
//   * Single-player Story Mode (full ViceFix immersion, world & native UI engine)
//   * Online mods requiring vanilla settings / zero SP gameplay mods (`Online Safe Mode`)
//   * Future official GTA Online sessions (auto-detected via `NETWORK_IS_SESSION_STARTED` or module scan)
//   * Future official SixM custom multiplayer servers (`SixM Client Mode`: server-authoritative
//     economy/property/NPCs, keeping only client-safe native UX/Controls/Display/Audio layers)
//
// Publishes `%LOCALAPPDATA%\ViceFix\runtime_mode.ini` so ALL native plugins (`classic_mode_vise`,
// `native_first_person`, `native_quit`) AND all Luau scripts (`vicefix:online_mode`) synchronize
// instantaneously without restart!

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <tlhelp32.h>

#include <atomic>
#include <cctype>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <mutex>
#include <string>
#include <vector>

namespace vicefix_compat {

namespace fs = std::filesystem;

enum class CompatPreference : int {
    AutoDetect      = 0, // Automatically switches to Online Safe / SixM when MP or online mod detected
    ForceStory      = 1, // Full Single-Player ViceFix
    ForceOnlineSafe = 2, // Vanilla Passthrough: disables SP hooks, custom scripts, optional default settings
    ForceSixM       = 3, // Official SixM Client: defers economy/world state to SixM server
};

enum class ActiveMode : int {
    Story      = 0,
    OnlineSafe = 1,
    SixM       = 2,
};

inline std::string lo(std::string s) {
    for (auto& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

inline const char* mode_token(ActiveMode m) {
    switch (m) {
        case ActiveMode::OnlineSafe: return "online_safe";
        case ActiveMode::SixM:       return "sixm";
        default:                     return "story";
    }
}

inline const char* pref_label(CompatPreference p) {
    switch (p) {
        case CompatPreference::ForceStory:      return "Story Mode (Full)";
        case CompatPreference::ForceOnlineSafe: return "Online Safe (Vanilla)";
        case CompatPreference::ForceSixM:       return "SixM Client Mode";
        default:                                return "Auto-Detect";
    }
}

inline fs::path runtime_mode_file() {
    wchar_t buf[1024]{};
    DWORD n = GetEnvironmentVariableW(L"LOCALAPPDATA", buf, 1024);
    fs::path dir = (n > 0 && n < 1024) ? (fs::path(buf) / "VicePlus") : (fs::temp_directory_path() / "VicePlus");
    return dir / "runtime_mode.ini";
}

// Inspect loaded modules & environment variables for online mods, GTA Online, or SixM clients
inline ActiveMode detect_environment_mode(bool network_session_active, std::string& out_reason) {
    // 1. Explicit environment variable or command-line override from launcher / online mod
    wchar_t env_buf[64]{};
    if (GetEnvironmentVariableW(L"VICEFIX_MODE", env_buf, 64) > 0) {
        std::wstring ws(env_buf);
        std::string s;
        for (wchar_t c : ws) s.push_back(static_cast<char>(std::tolower(c & 0x7F)));
        if (s == "sixm") { out_reason = "VICEFIX_MODE=sixm"; return ActiveMode::SixM; }
        if (s == "online" || s == "online_safe" || s == "vanilla") {
            out_reason = "VICEFIX_MODE=online_safe";
            return ActiveMode::OnlineSafe;
        }
    }
    if (GetEnvironmentVariableW(L"VICEFIX_ONLINE_SAFE", env_buf, 64) > 0 && env_buf[0] == L'1') {
        out_reason = "VICEFIX_ONLINE_SAFE=1";
        return ActiveMode::OnlineSafe;
    }

    const wchar_t* cmd = GetCommandLineW();
    if (cmd) {
        std::string cl;
        for (const wchar_t* p = cmd; *p; ++p) cl.push_back(static_cast<char>(std::tolower(*p & 0x7F)));
        if (cl.find("--sixm") != std::string::npos || cl.find("-sixm") != std::string::npos) {
            out_reason = "CLI --sixm";
            return ActiveMode::SixM;
        }
        if (cl.find("--online-safe") != std::string::npos || cl.find("--vanilla-online") != std::string::npos) {
            out_reason = "CLI --online-safe";
            return ActiveMode::OnlineSafe;
        }
    }

    // 2. Scan loaded modules in current process for SixM or multiplayer/online mod DLLs
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPMODULE, GetCurrentProcessId());
    if (snap != INVALID_HANDLE_VALUE) {
        MODULEENTRY32W me{};
        me.dwSize = sizeof(me);
        if (Module32FirstW(snap, &me)) {
            do {
                std::string name;
                for (const wchar_t* p = me.szModule; *p; ++p) name.push_back(static_cast<char>(std::tolower(*p & 0x7F)));
                if (name.find("sixm") != std::string::npos || name.find("citizen-resources") != std::string::npos) {
                    CloseHandle(snap);
                    out_reason = "Module " + name;
                    return ActiveMode::SixM;
                }
                if (name.find("gta6online") != std::string::npos || name.find("vionline") != std::string::npos ||
                    name.find("ragemp") != std::string::npos || name.find("altv-client") != std::string::npos ||
                    name.find("coop_mod") != std::string::npos || name.find("multiplayer") != std::string::npos) {
                    CloseHandle(snap);
                    out_reason = "Online mod " + name;
                    return ActiveMode::OnlineSafe;
                }
            } while (Module32NextW(snap, &me));
        }
        CloseHandle(snap);
    }

    // 3. Native GTA VI Online session active
    if (network_session_active) {
        out_reason = "GTA Online session active";
        return ActiveMode::OnlineSafe;
    }

    out_reason = "Single-player story";
    return ActiveMode::Story;
}

class Coordinator {
public:
    std::atomic<int> preference{static_cast<int>(CompatPreference::AutoDetect)};
    std::atomic<int> active_mode{static_cast<int>(ActiveMode::Story)};
    std::atomic<bool> online_use_default_settings{true};

    void set_active_port_settings_paths(const fs::path& settings_ini, const fs::path& template_ini) {
        std::lock_guard<std::mutex> lk(mtx_);
        settings_ini_ = settings_ini;
        template_ini_ = template_ini;
    }

    // Evaluates current mode; returns true when mode changed (so caller can broadcast to Luau & plugins)
    bool update(bool network_session_active) {
        CompatPreference pref = static_cast<CompatPreference>(preference.load(std::memory_order_relaxed));
        std::string reason;
        ActiveMode next = ActiveMode::Story;
        switch (pref) {
            case CompatPreference::ForceStory:
                next = ActiveMode::Story;
                reason = "User preference (Story)";
                break;
            case CompatPreference::ForceOnlineSafe:
                next = ActiveMode::OnlineSafe;
                reason = "User preference (Online Safe)";
                break;
            case CompatPreference::ForceSixM:
                next = ActiveMode::SixM;
                reason = "User preference (SixM)";
                break;
            case CompatPreference::AutoDetect:
            default:
                next = detect_environment_mode(network_session_active, reason);
                break;
        }

        int prev = active_mode.exchange(static_cast<int>(next), std::memory_order_acq_rel);
        {
            std::lock_guard<std::mutex> lk(mtx_);
            last_reason_ = reason;
        }
        if (prev != static_cast<int>(next) || !wrote_once_) {
            wrote_once_ = true;
            apply_default_settings_policy(next);
            write_shared_runtime_file(next, reason);
            return true;
        }
        return false;
    }

    bool is_story() const {
        return active_mode.load(std::memory_order_acquire) == static_cast<int>(ActiveMode::Story);
    }
    bool is_online_safe() const {
        return active_mode.load(std::memory_order_acquire) == static_cast<int>(ActiveMode::OnlineSafe);
    }
    bool is_sixm() const {
        return active_mode.load(std::memory_order_acquire) == static_cast<int>(ActiveMode::SixM);
    }
    ActiveMode current() const {
        return static_cast<ActiveMode>(active_mode.load(std::memory_order_acquire));
    }

    std::string reason() const {
        std::lock_guard<std::mutex> lk(mtx_);
        return last_reason_;
    }

private:
    void write_shared_runtime_file(ActiveMode m, const std::string& reason) {
        std::error_code ec;
        fs::path p = runtime_mode_file();
        if (p.has_parent_path()) fs::create_directories(p.parent_path(), ec);
        std::ofstream out(p, std::ios::binary | std::ios::trunc);
        if (!out) return;
        out << "[runtime]\r\n"
            << "mode = " << mode_token(m) << "\r\n"
            << "disable_sp_hooks = " << (m == ActiveMode::Story ? "0" : "1") << "\r\n"
            << "restore_default_settings = " << ((m == ActiveMode::OnlineSafe && online_use_default_settings.load()) ? "1" : "0") << "\r\n"
            << "reason = " << reason << "\r\n";
    }

    // UI-37: Real `restore_default_settings` implementation — safely backs up the player's Story settings.ini
    // when entering Online Safe mode and restores vanilla defaults (restoring Story settings when returning!).
    void apply_default_settings_policy(ActiveMode m) {
        fs::path s_ini, t_ini;
        {
            std::lock_guard<std::mutex> lk(mtx_);
            s_ini = settings_ini_;
            t_ini = template_ini_;
        }
        if (s_ini.empty()) return;
        fs::path bak = s_ini;
        bak += ".vicefix_story_bak";
        std::error_code ec;
        if (m == ActiveMode::OnlineSafe && online_use_default_settings.load(std::memory_order_acquire)) {
            if (fs::is_regular_file(s_ini, ec) && !fs::is_regular_file(bak, ec)) {
                fs::copy_file(s_ini, bak, fs::copy_options::overwrite_existing, ec);
            }
            if (!t_ini.empty() && fs::is_regular_file(t_ini, ec)) {
                fs::copy_file(t_ini, s_ini, fs::copy_options::overwrite_existing, ec);
            }
        } else if (m == ActiveMode::Story && fs::is_regular_file(bak, ec)) {
            fs::copy_file(bak, s_ini, fs::copy_options::overwrite_existing, ec);
            fs::remove(bak, ec);
        }
    }

    mutable std::mutex mtx_;
    fs::path settings_ini_;
    fs::path template_ini_;
    std::string last_reason_ = "Single-player story";
    bool wrote_once_ = false;
};

} // namespace vicefix_compat
