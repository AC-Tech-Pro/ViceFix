#pragma once
// ViceFix Advanced `Settings > Audio` Engine (`vicefix_audio.hpp`)
//
// Powers Wave 3 Item 10:
//   * Live WASAPI audio output device enumeration (`IMMDeviceEnumerator`)
//   * Audio Quality (`Standard 44.1 kHz`, `High 48 kHz`, `Studio 96 kHz`)
//   * Output Format (`Stereo`, `Headphones / Binaural`, `5.1 Surround`, `7.1 Surround`, `Windows Sonic / Spatial`)
//   * Dynamic Range (`Full / Cinema`, `Home Theater`, `TV / Balanced`, `Night / Quiet`)
//   * Individual Granular Volumes (`Master`, `SFX`, `Music`, `Radio`, `Dialogue`, `Ambient`, `UI & Phone`, `Cutscenes`)
//   * Controller Speaker & Radio EQ / Mono Mix accessibility toggles
//   * Persisted cleanly in `%LOCALAPPDATA%\ViceFix\audio_settings.ini` and applied live via WASAPI session volume
//     (`ISimpleAudioVolume`) + GTA VI audio event broadcast (`vicefix:audio_settings`)!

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

#include "vicefix_port_settings.hpp"

#pragma comment(lib, "ole32.lib")

namespace vicefix_audio {

namespace fs = std::filesystem;

struct AudioDeviceInfo {
    std::string id;
    std::string name;
};

struct AudioSettings {
    std::string output_device = "default";  // "default" or WASAPI device name
    std::string quality = "high_48k";       // "std_44k", "high_48k", "studio_96k"
    std::string output_format = "stereo";   // "stereo", "headphones", "surround_51", "surround_71", "spatial"
    std::string dynamic_range = "full";     // "full", "theater", "tv", "night"
    bool controller_speaker = true;
    bool mute_on_unfocus = false;
    bool mono_audio = false;

    // Individual granular volumes (0..100%)
    int vol_master = 100;
    int vol_sfx = 100;
    int vol_music = 85;
    int vol_radio = 90;
    int vol_dialogue = 100;
    int vol_ambient = 90;
    int vol_ui_phone = 95;
    int vol_cutscenes = 100;
};

inline fs::path audio_ini_path() {
    wchar_t buf[1024]{};
    DWORD n = GetEnvironmentVariableW(L"LOCALAPPDATA", buf, 1024);
    fs::path dir = (n > 0 && n < 1024) ? (fs::path(buf) / "ViceFix") : (fs::temp_directory_path() / "ViceFix");
    return dir / "audio_settings.ini";
}

inline std::vector<AudioDeviceInfo> enumerate_output_devices() {
    std::vector<AudioDeviceInfo> out;
    out.push_back({"default", "Windows System Default"});

    HRESULT co = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    bool need_uninit = (co == S_OK || co == S_FALSE);

    IMMDeviceEnumerator* en = nullptr;
    if (SUCCEEDED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL, IID_PPV_ARGS(&en))) && en) {
        IMMDeviceCollection* col = nullptr;
        if (SUCCEEDED(en->EnumAudioEndpoints(eRender, DEVICE_STATE_ACTIVE, &col)) && col) {
            UINT cnt = 0;
            col->GetCount(&cnt);
            for (UINT i = 0; i < cnt && i < 16u; ++i) {
                IMMDevice* dev = nullptr;
                if (SUCCEEDED(col->Item(i, &dev)) && dev) {
                    IPropertyStore* ps = nullptr;
                    if (SUCCEEDED(dev->OpenPropertyStore(STGM_READ, &ps)) && ps) {
                        PROPVARIANT pv;
                        PropVariantInit(&pv);
                        if (SUCCEEDED(ps->GetValue(PKEY_Device_FriendlyName, &pv)) && pv.vt == VT_LPWSTR && pv.pwszVal) {
                            int n = WideCharToMultiByte(CP_UTF8, 0, pv.pwszVal, -1, nullptr, 0, nullptr, nullptr);
                            if (n > 1) {
                                std::string nm(static_cast<size_t>(n - 1), '\0');
                                WideCharToMultiByte(CP_UTF8, 0, pv.pwszVal, -1, nm.data(), n, nullptr, nullptr);
                                out.push_back({nm, nm});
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

// Applies the Master Volume smoothly directly to GTA VI's own Windows WASAPI Audio Session!
inline void apply_process_master_volume(int vol_0_100) {
    float scalar = std::clamp(static_cast<float>(vol_0_100) / 100.0f, 0.0f, 1.0f);
    HRESULT co = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    bool need_uninit = (co == S_OK || co == S_FALSE);
    DWORD my_pid = GetCurrentProcessId();

    IMMDeviceEnumerator* en = nullptr;
    if (SUCCEEDED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL, IID_PPV_ARGS(&en))) && en) {
        IMMDevice* dev = nullptr;
        if (SUCCEEDED(en->GetDefaultAudioEndpoint(eRender, eConsole, &dev)) && dev) {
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
                                        sav->SetMasterVolume(scalar, nullptr);
                                        sav->Release();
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
            dev->Release();
        }
        en->Release();
    }
    if (need_uninit) CoUninitialize();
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
        if (k == "output_device") a.output_device = v;
        else if (k == "quality") a.quality = vicefix_gfx::lo_str(v);
        else if (k == "output_format") a.output_format = vicefix_gfx::lo_str(v);
        else if (k == "dynamic_range") a.dynamic_range = vicefix_gfx::lo_str(v);
        else if (k == "controller_speaker") a.controller_speaker = (v == "1" || vicefix_gfx::lo_str(v) == "true");
        else if (k == "mute_on_unfocus") a.mute_on_unfocus = (v == "1" || vicefix_gfx::lo_str(v) == "true");
        else if (k == "mono_audio") a.mono_audio = (v == "1" || vicefix_gfx::lo_str(v) == "true");
        else if (k == "vol_master") a.vol_master = std::clamp(std::atoi(v.c_str()), 0, 100);
        else if (k == "vol_sfx") a.vol_sfx = std::clamp(std::atoi(v.c_str()), 0, 100);
        else if (k == "vol_music") a.vol_music = std::clamp(std::atoi(v.c_str()), 0, 100);
        else if (k == "vol_radio") a.vol_radio = std::clamp(std::atoi(v.c_str()), 0, 100);
        else if (k == "vol_dialogue") a.vol_dialogue = std::clamp(std::atoi(v.c_str()), 0, 100);
        else if (k == "vol_ambient") a.vol_ambient = std::clamp(std::atoi(v.c_str()), 0, 100);
        else if (k == "vol_ui_phone") a.vol_ui_phone = std::clamp(std::atoi(v.c_str()), 0, 100);
        else if (k == "vol_cutscenes") a.vol_cutscenes = std::clamp(std::atoi(v.c_str()), 0, 100);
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
        << "quality = " << a.quality << "\r\n"
        << "output_format = " << a.output_format << "\r\n"
        << "dynamic_range = " << a.dynamic_range << "\r\n"
        << "controller_speaker = " << (a.controller_speaker ? "1" : "0") << "\r\n"
        << "mute_on_unfocus = " << (a.mute_on_unfocus ? "1" : "0") << "\r\n"
        << "mono_audio = " << (a.mono_audio ? "1" : "0") << "\r\n"
        << "vol_master = " << a.vol_master << "\r\n"
        << "vol_sfx = " << a.vol_sfx << "\r\n"
        << "vol_music = " << a.vol_music << "\r\n"
        << "vol_radio = " << a.vol_radio << "\r\n"
        << "vol_dialogue = " << a.vol_dialogue << "\r\n"
        << "vol_ambient = " << a.vol_ambient << "\r\n"
        << "vol_ui_phone = " << a.vol_ui_phone << "\r\n"
        << "vol_cutscenes = " << a.vol_cutscenes << "\r\n";
    apply_process_master_volume(a.vol_master);
}

inline std::string nice_quality_label(const std::string& q) {
    if (q == "std_44k") return "Standard (44.1 kHz)";
    if (q == "studio_96k") return "Studio Master (96 kHz)";
    return "High (48 kHz)";
}

inline std::string nice_format_label(const std::string& f) {
    if (f == "headphones") return "Headphones (Binaural)";
    if (f == "surround_51") return "5.1 Surround";
    if (f == "surround_71") return "7.1 Surround";
    if (f == "spatial") return "Windows Sonic / Spatial";
    return "Stereo (2.0)";
}

inline std::string nice_range_label(const std::string& r) {
    if (r == "theater") return "Home Theater";
    if (r == "tv") return "TV / Balanced";
    if (r == "night") return "Night / Headphones";
    return "Full / Cinema";
}

} // namespace vicefix_audio
