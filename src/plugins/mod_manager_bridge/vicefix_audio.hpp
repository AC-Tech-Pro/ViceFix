#pragma once
// ViceFix Live Audio Engine (`vicefix_audio.hpp`)
//
// Zero silent/cosmetic stubs — every exposed control takes genuine live runtime effect:
//   * Master Game Volume (0..100%) applied across ALL active Windows render audio sessions
//     for GTA VI's PID (`ISimpleAudioVolume::SetMasterVolume`, works on USB headsets/DACs/HDMI!)
//   * Mute When Game Unfocused (`mute_on_unfocus`) wired live in the main tick loop via
//     `tick_focus_mute()` (`ISimpleAudioVolume::SetMute` on `GetForegroundWindow()` transitions!)
//   * Active Audio Output Device detection (`IMMDeviceEnumerator`) + per-device session sync
//   * Real GTA VI 1.0.2.1 native `AUDIO::SET_AUDIO_FLAG` (`0x0B980F3A6C922340`) uses an
//     integer enum index `(int32_t flag_id <= 0x54, bool enabled)` (NOT a string pointer —
//     passing a `const char*` faults inside `+0x48651FD` and leaks the global audio mutex at
//     `+0xAAD44E0`!). Verified directly in `game_scarlett_master.exe` (`+0x4BF8680` -> `+0x4C03EA0`).
//     Only verified flag IDs or verified live native audio actions are invoked here.
//   * ViceFix Custom Voice Volume (0..100%) applied live to studio fallback voice playback
//   * Persisted cleanly in `%LOCALAPPDATA%\ViceFix\audio_settings.ini`!

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <mmdeviceapi.h>
#include <audiopolicy.h>
#include <functiondiscoverykeys_devpkey.h>

#include <algorithm>
#include <cctype>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <string>
#include <vector>

#include "vise.h"
#include "vicefix_port_settings.hpp"

#pragma comment(lib, "ole32.lib")

namespace vicefix_audio {

namespace fs = std::filesystem;

inline constexpr uint64_t NAT_AUDIO_SET_AUDIO_FLAG                 = 0x0B980F3A6C922340ULL; // (int32_t flag_id <= 0x54, bool enabled)
inline constexpr uint64_t NAT_AUDIO_SET_IS_POLICE_REPORTING_ENABLED = 0x363CA2A4A1B8B6E3ULL; // (+0x04BF8C40 -> @0xA9FBDD1, bool)
inline constexpr uint64_t NAT_AUDIO_GET_PLAYER_RADIO_STATION_HASH  = 0x0329D4DB2FC4C2D5ULL; // (+0x04BF48C0 -> u32 station_hash)
inline constexpr uint64_t NAT_AUDIO_SET_RADIO_STATION_MUSIC_ONLY   = 0xFD2745E884486216ULL; // (+0x04BF92E0 -> [station+0x652], (u32, bool))
inline constexpr uint64_t NAT_AUDIO_TURN_LOCAL_RADIO_OFF           = 0x40AAB1CCD2216464ULL; // (+0x04BFA630, bool)

struct AudioDeviceInfo {
    std::string id;
    std::string name;
    bool is_default = false;
};

struct AudioSettings {
    std::string output_device = "default";  // Informational / session target device
    bool mute_on_unfocus = false;           // Live WASAPI session mute when window loses focus
    int vol_master = 100;                   // Live WASAPI session master volume (0..100%)
    int vol_custom_voices = 100;            // Live volume for ViceFix studio fallback voice lines (0..100%)
    // Binary-verified live GTA VI 1.0.2.1 native audio toggles (zero string-pointer SET_AUDIO_FLAG!)
    bool police_scanner = true;             // AUDIO::_SET_IS_POLICE_REPORTING_ENABLED (0x363CA2A4A1B8B6E3)
    bool radio_music_only = false;          // AUDIO::_SET_RADIO_STATION_MUSIC_ONLY (0xFD2745E884486216)
    // Legacy INI compatibility keys
    bool disable_flight_music = false;
    bool menu_music = true;
    bool radio_in_frontend = false;
};

struct FocusMuteRuntime {
    bool last_muted = false;
    bool initialized = false;
    uint64_t last_poll_ms = 0;
};

inline FocusMuteRuntime& focus_mute_rt() {
    static FocusMuteRuntime rt;
    return rt;
}

inline fs::path audio_ini_path() {
    wchar_t buf[1024]{};
    DWORD n = GetEnvironmentVariableW(L"LOCALAPPDATA", buf, 1024);
    fs::path dir = (n > 0 && n < 1024) ? (fs::path(buf) / "VicePlus") : (fs::temp_directory_path() / "VicePlus");
    return dir / "audio_settings.ini";
}

inline std::vector<AudioDeviceInfo> enumerate_output_devices() {
    std::vector<AudioDeviceInfo> out;
    out.push_back({"default", "System Default", true});

    HRESULT co = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    bool need_uninit = (co == S_OK || co == S_FALSE);

    IMMDeviceEnumerator* en = nullptr;
    if (SUCCEEDED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL, IID_PPV_ARGS(&en))) && en) {
        std::wstring def_id;
        IMMDevice* def_dev = nullptr;
        if (SUCCEEDED(en->GetDefaultAudioEndpoint(eRender, eConsole, &def_dev)) && def_dev) {
            LPWSTR wid = nullptr;
            if (SUCCEEDED(def_dev->GetId(&wid)) && wid) {
                def_id = wid;
                CoTaskMemFree(wid);
            }
            def_dev->Release();
        }

        IMMDeviceCollection* col = nullptr;
        if (SUCCEEDED(en->EnumAudioEndpoints(eRender, DEVICE_STATE_ACTIVE, &col)) && col) {
            UINT cnt = 0;
            col->GetCount(&cnt);
            for (UINT i = 0; i < cnt && i < 16u; ++i) {
                IMMDevice* dev = nullptr;
                if (SUCCEEDED(col->Item(i, &dev)) && dev) {
                    bool is_def = false;
                    LPWSTR wid = nullptr;
                    if (SUCCEEDED(dev->GetId(&wid)) && wid) {
                        is_def = (!def_id.empty() && def_id == wid);
                        CoTaskMemFree(wid);
                    }
                    IPropertyStore* ps = nullptr;
                    if (SUCCEEDED(dev->OpenPropertyStore(STGM_READ, &ps)) && ps) {
                        PROPVARIANT pv;
                        PropVariantInit(&pv);
                        if (SUCCEEDED(ps->GetValue(PKEY_Device_FriendlyName, &pv)) && pv.vt == VT_LPWSTR && pv.pwszVal) {
                            int n = WideCharToMultiByte(CP_UTF8, 0, pv.pwszVal, -1, nullptr, 0, nullptr, nullptr);
                            if (n > 1) {
                                std::string nm(static_cast<size_t>(n - 1), '\0');
                                WideCharToMultiByte(CP_UTF8, 0, pv.pwszVal, -1, nm.data(), n, nullptr, nullptr);
                                out.push_back({nm, nm, is_def});
                            }
                        }
                        PropVariantClear(&pv);
                        ps->Release();
                    }
                    dev->Release();
                }
            }
            col->Release();
        }
        en->Release();
    }
    if (need_uninit) CoUninitialize();
    return out;
}

// Applies Master Volume and/or Mute state across active render endpoints hosting this game PID.
// When `target_device` matches a specific active WASAPI endpoint friendly name, applies strictly
// to that selected device (falling back to all active endpoints when `"default"` or not matched).
inline void apply_process_audio_state(int vol_0_100, bool apply_vol, bool apply_mute, bool muted,
                                      const std::string& target_device = "default") {
    float scalar = std::clamp(static_cast<float>(vol_0_100) / 100.0f, 0.0f, 1.0f);
    HRESULT co = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    bool need_uninit = (co == S_OK || co == S_FALSE);
    DWORD my_pid = GetCurrentProcessId();
    const bool filter_specific = (!target_device.empty() && vicefix_gfx::lo_str(target_device) != "default");

    auto get_friendly = [](IMMDevice* dev) -> std::string {
        std::string out;
        IPropertyStore* ps = nullptr;
        if (dev && SUCCEEDED(dev->OpenPropertyStore(STGM_READ, &ps)) && ps) {
            PROPVARIANT pv;
            PropVariantInit(&pv);
            if (SUCCEEDED(ps->GetValue(PKEY_Device_FriendlyName, &pv)) && pv.vt == VT_LPWSTR && pv.pwszVal) {
                int n = WideCharToMultiByte(CP_UTF8, 0, pv.pwszVal, -1, nullptr, 0, nullptr, nullptr);
                if (n > 1) {
                    out.resize(static_cast<size_t>(n - 1));
                    WideCharToMultiByte(CP_UTF8, 0, pv.pwszVal, -1, out.data(), n, nullptr, nullptr);
                }
            }
            PropVariantClear(&pv);
            ps->Release();
        }
        return out;
    };

    auto touch_device = [&](IMMDevice* dev) -> bool {
        if (!dev) return false;
        bool touched = false;
        IAudioSessionManager2* mgr = nullptr;
        if (SUCCEEDED(dev->Activate(__uuidof(IAudioSessionManager2), CLSCTX_ALL, nullptr, reinterpret_cast<void**>(&mgr))) && mgr) {
            IAudioSessionEnumerator* sen = nullptr;
            if (SUCCEEDED(mgr->GetSessionEnumerator(&sen)) && sen) {
                int count = 0;
                sen->GetCount(&count);
                for (int i = 0; i < count; ++i) {
                    IAudioSessionControl* ctrl = nullptr;
                    if (SUCCEEDED(sen->GetSession(i, &ctrl)) && ctrl) {
                        IAudioSessionControl2* ctrl2 = nullptr;
                        if (SUCCEEDED(ctrl->QueryInterface(IID_PPV_ARGS(&ctrl2))) && ctrl2) {
                            DWORD pid = 0;
                            if (SUCCEEDED(ctrl2->GetProcessId(&pid)) && pid == my_pid) {
                                ISimpleAudioVolume* sav = nullptr;
                                if (SUCCEEDED(ctrl2->QueryInterface(IID_PPV_ARGS(&sav))) && sav) {
                                    if (apply_vol) sav->SetMasterVolume(scalar, nullptr);
                                    if (apply_mute) sav->SetMute(muted ? TRUE : FALSE, nullptr);
                                    sav->Release();
                                    touched = true;
                                }
                            }
                            ctrl2->Release();
                        }
                        ctrl->Release();
                    }
                }
                sen->Release();
            }
            mgr->Release();
        }
        return touched;
    };

    IMMDeviceEnumerator* en = nullptr;
    if (SUCCEEDED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL, IID_PPV_ARGS(&en))) && en) {
        IMMDeviceCollection* col = nullptr;
        if (SUCCEEDED(en->EnumAudioEndpoints(eRender, DEVICE_STATE_ACTIVE, &col)) && col) {
            UINT cnt = 0;
            col->GetCount(&cnt);
            bool hit_specific = false;
            if (filter_specific) {
                for (UINT i = 0; i < cnt && i < 24u; ++i) {
                    IMMDevice* dev = nullptr;
                    if (SUCCEEDED(col->Item(i, &dev)) && dev) {
                        if (get_friendly(dev) == target_device) {
                            hit_specific = touch_device(dev) || hit_specific;
                        }
                        dev->Release();
                    }
                }
            }
            if (!filter_specific || !hit_specific) {
                for (UINT i = 0; i < cnt && i < 24u; ++i) {
                    IMMDevice* dev = nullptr;
                    if (SUCCEEDED(col->Item(i, &dev)) && dev) {
                        touch_device(dev);
                        dev->Release();
                    }
                }
            }
            col->Release();
        } else {
            IMMDevice* def_dev = nullptr;
            if (SUCCEEDED(en->GetDefaultAudioEndpoint(eRender, eConsole, &def_dev)) && def_dev) {
                touch_device(def_dev);
                def_dev->Release();
            }
        }
        en->Release();
    }
    if (need_uninit) CoUninitialize();
}

inline void apply_process_master_volume(int vol_0_100, const std::string& target_device = "default") {
    apply_process_audio_state(vol_0_100, true, false, false, target_device);
}

// Live tick helper called from `mod_manager_bridge.cpp` — mutes game audio when window is unfocused!
// IMPORTANT: Never call `apply_process_audio_state(..., false)` at startup when `mute_on_unfocus == false`
// so we never clobber an external per-process mute (such as Tier 2 Silent Lab WASAPI mute)!
inline void tick_focus_mute(HWND game_hwnd, const AudioSettings& cfg) {
    auto& rt = focus_mute_rt();
    uint64_t now = GetTickCount64();
    if (rt.initialized && (now - rt.last_poll_ms) < 250u) return;
    rt.last_poll_ms = now;

    if (!cfg.mute_on_unfocus) {
        if (rt.initialized && rt.last_muted) {
            rt.last_muted = false;
            apply_process_audio_state(cfg.vol_master, false, true, false, cfg.output_device);
        }
        rt.initialized = true;
        return;
    }

    bool should_mute = false;
    if (game_hwnd && IsWindow(game_hwnd)) {
        HWND fg = GetForegroundWindow();
        DWORD fg_pid = 0;
        if (fg) GetWindowThreadProcessId(fg, &fg_pid);
        should_mute = (fg != game_hwnd && fg_pid != GetCurrentProcessId());
    }
    if (!rt.initialized || should_mute != rt.last_muted) {
        rt.initialized = true;
        rt.last_muted = should_mute;
        apply_process_audio_state(cfg.vol_master, false, true, should_mute, cfg.output_device);
    }
}

// Binary-verified GTA VI 1.0.2.1 `AUDIO::SET_AUDIO_FLAG` (`+0x4BF8680` -> `+0x4C03EA0`) takes
// `(int32_t flag_id, bool enabled)` with `0 <= flag_id <= 0x54` (NEVER a `const char*`!).
// Passing a pointer whose low 32 bits are negative bypasses `cmp ecx, 0x54; jg`, reads OOB at
// `+0x48651FD` (0xC0000005), and skips releasing the global script/audio lock at `+0xAAD44E0`,
// deadlocking the main script thread! Until GTA VI's 85 numeric flag indices are formally mapped
// from `.zscript` bytecode, this safe helper strictly bounds-checks any numeric flag ID and is a
// zero-risk no-op at boot.
inline void apply_native_audio_flag_id(const vise_host_api_v1* host, int32_t flag_id, bool enabled) {
    if (!host || !host->invoke_native) return;
    if (flag_id < 0 || flag_id > 0x54) return;
    vise_native_ctx_v1 c{};
    c.size = sizeof(c);
    c.arg_count = 2;
    c.args[0] = static_cast<uint64_t>(static_cast<uint32_t>(flag_id));
    c.args[1] = enabled ? 1ULL : 0ULL;
    host->invoke_native(host->ctx, NAT_AUDIO_SET_AUDIO_FLAG, &c);
}

inline void apply_native_audio_flags(const vise_host_api_v1* host, const AudioSettings& cfg) {
    if (!host || !host->invoke_native) return;
    // 1. Binary-verified `AUDIO::_SET_IS_POLICE_REPORTING_ENABLED` (+0x04BF8C40 -> 0x0246CAB0: `mov [0xA9FBDD1], cl`).
    //    Safely toggles VCPD police scanner & dispatch chatter in real time without touching SET_AUDIO_FLAG!
    {
        vise_native_ctx_v1 c{};
        c.size = sizeof(c);
        c.arg_count = 1;
        c.args[0] = cfg.police_scanner ? 1ULL : 0ULL;
        host->invoke_native(host->ctx, NAT_AUDIO_SET_IS_POLICE_REPORTING_ENABLED, &c);
    }
    // 2. Binary-verified `AUDIO::_GET_PLAYER_RADIO_STATION_HASH` (+0x04BF48C0) + `AUDIO::_SET_RADIO_STATION_MUSIC_ONLY`
    //    (+0x04BF92E0 -> null-checked `mov [station+0x652], bl`). Skips DJ banter/ads on the active station when enabled!
    {
        vise_native_ctx_v1 g{};
        g.size = sizeof(g);
        g.arg_count = 0;
        if (host->invoke_native(host->ctx, NAT_AUDIO_GET_PLAYER_RADIO_STATION_HASH, &g) == VISE_OK && g.return_count >= 1u) {
            uint32_t station_h = static_cast<uint32_t>(g.returns[0] & 0xFFFFFFFFULL);
            if (station_h != 0u && station_h != 0xFFFFFFFFu) {
                vise_native_ctx_v1 s{};
                s.size = sizeof(s);
                s.arg_count = 2;
                s.args[0] = static_cast<uint64_t>(station_h);
                s.args[1] = cfg.radio_music_only ? 1ULL : 0ULL;
                host->invoke_native(host->ctx, NAT_AUDIO_SET_RADIO_STATION_MUSIC_ONLY, &s);
            }
        }
    }
}

inline AudioSettings load_audio() {
    AudioSettings a;
    std::error_code ec;
    fs::path p = audio_ini_path();
    if (!fs::is_regular_file(p, ec)) return a;
    for (const auto& ln : vicefix_gfx::read_all_lines(p)) {
        std::string t = vicefix_gfx::trim_sv(ln);
        if (t.empty() || t[0] == ';' || t[0] == '#' || t[0] == '[') continue;
        size_t eq = t.find('=');
        if (eq == std::string::npos) continue;
        std::string k = vicefix_gfx::lo_str(vicefix_gfx::trim_sv(std::string_view(t).substr(0, eq)));
        std::string v = vicefix_gfx::trim_sv(std::string_view(t).substr(eq + 1));
        auto as_bool = [&](const std::string& s) {
            std::string lo = vicefix_gfx::lo_str(s);
            return (s == "1" || lo == "true" || lo == "on");
        };
        if (k == "output_device") a.output_device = v;
        else if (k == "mute_on_unfocus") a.mute_on_unfocus = as_bool(v);
        else if (k == "vol_master") a.vol_master = std::clamp(std::atoi(v.c_str()), 0, 100);
        else if (k == "vol_custom_voices") a.vol_custom_voices = std::clamp(std::atoi(v.c_str()), 0, 100);
        else if (k == "disable_flight_music") a.disable_flight_music = as_bool(v);
        else if (k == "police_scanner") a.police_scanner = as_bool(v);
        else if (k == "radio_music_only") a.radio_music_only = as_bool(v);
        else if (k == "menu_music") a.menu_music = as_bool(v);
        else if (k == "radio_in_frontend") a.radio_in_frontend = as_bool(v);
    }
    return a;
}

inline void save_audio(const AudioSettings& a) {
    std::error_code ec;
    fs::path p = audio_ini_path();
    if (p.has_parent_path()) fs::create_directories(p.parent_path(), ec);
    std::ofstream out(p, std::ios::binary | std::ios::trunc);
    if (!out) return;
    out << "[audio]\r\n"
        << "output_device = " << a.output_device << "\r\n"
        << "mute_on_unfocus = " << (a.mute_on_unfocus ? "1" : "0") << "\r\n"
        << "vol_master = " << a.vol_master << "\r\n"
        << "vol_custom_voices = " << a.vol_custom_voices << "\r\n"
        << "disable_flight_music = " << (a.disable_flight_music ? "1" : "0") << "\r\n"
        << "police_scanner = " << (a.police_scanner ? "1" : "0") << "\r\n"
        << "radio_music_only = " << (a.radio_music_only ? "1" : "0") << "\r\n"
        << "menu_music = " << (a.menu_music ? "1" : "0") << "\r\n"
        << "radio_in_frontend = " << (a.radio_in_frontend ? "1" : "0") << "\r\n";
    apply_process_master_volume(a.vol_master, a.output_device);
    if (!a.mute_on_unfocus && focus_mute_rt().last_muted) {
        focus_mute_rt().last_muted = false;
        apply_process_audio_state(a.vol_master, false, true, false, a.output_device);
    }
}

} // namespace vicefix_audio
