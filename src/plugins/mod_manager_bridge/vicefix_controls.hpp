#pragma once
// ViceFix Controls Overhaul, Desktop-PPI Mouse Sensitivity Calibrator & 100% Customizable
// KBM + Controller Keybind Manager (`vicefix_controls.hpp`)
//
// Powers Wave 3 Items 3 & 4:
//   * Overrides native GTA VI `"Controller"` tab label (`0x35168DB3`) -> `"Controls"` in all 12 languages!
//   * Calibrates default in-game mouse sensitivity to match the player's Windows desktop pixels-per-inch
//     (factoring `SPI_GETMOUSESPEED` pointer curve + monitor physical PPI via `GetDeviceCaps`/`GetDpiForWindow`)
//   * Exposes ALL Keyboard/Mouse settings, Standard + Extended Controller/DualSense settings
//     (triggers, haptics gain, lightbar, trigger rumble/strength, mixed input, button prompt style,
//      vehicle auto-center, invert Y, native aim, menu mouse, pad first-person), AND
//     100% customizable keybinds for BOTH Keyboard/Mouse AND Controller with live Press-to-Rebind!

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <xinput.h>

#include <algorithm>
#include <cctype>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <map>
#include <sstream>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>

#include "vicefix_i18n.hpp"
#include "vicefix_port_settings.hpp"

#pragma comment(lib, "gdi32.lib")

namespace vicefix_ctrl {

namespace fs = std::filesystem;

inline constexpr uint32_t HASH_TAB_CONTROLLER = 0x35168DB3u; // stock "Controller" Settings tab label

inline const char* localized_controls_tab_name(vicefix_i18n::Lang l) {
    static constexpr const char* kNames[12] = {
        "Controls",     // En
        "Commandes",    // Fr
        "Steuerung",    // De
        "Comandi",      // It
        "Controles",    // Es
        "Controles",    // Pt
        "Sterowanie",   // Pl
        "Управление",   // Ru
        "조작",         // Ko
        "操作",         // Ja
        "控制",         // Zh
        "Kontroller"    // Tr
    };
    uint8_t idx = static_cast<uint8_t>(l);
    return (idx < 12) ? kNames[idx] : "Controls";
}

// ---------------------------------------------------------------------------
// Desktop PPI Mouse Sensitivity Calibration (List 4 Item 3)
// Matches the player's Windows desktop pointer speed (pixels/inch at identical DPI)
// ---------------------------------------------------------------------------
struct DesktopMouseMetrics {
    int win_mouse_speed = 10;      // 1..20 (Windows default = 10 -> 1.0x multiplier)
    float win_speed_mult = 1.0f;
    float monitor_ppi = 96.0f;     // Physical pixels-per-inch
    int desktop_w = 1920;
    int desktop_h = 1080;
    float calibrated_sens = 1.0f;  // Ready-to-apply bindings.ini `Sensitivity`
    std::string summary;
};

inline float windows_mouse_speed_multiplier(int spd) {
    // Official Microsoft Windows Pointer Speed scale table (indices 1..20)
    static constexpr float kTable[21] = {
        0.03125f,
        0.03125f, 0.0625f, 0.125f, 0.25f, 0.375f,
        0.50f,    0.625f,  0.75f,  0.875f, 1.00f,
        1.25f,    1.50f,   1.75f,  2.00f,  2.25f,
        2.50f,    2.75f,   3.00f,  3.25f,  3.50f
    };
    return kTable[std::clamp(spd, 1, 20)];
}

inline DesktopMouseMetrics measure_desktop_ppi_sensitivity(HWND hwnd) {
    DesktopMouseMetrics m;
    int spd = 10;
    if (SystemParametersInfoW(SPI_GETMOUSESPEED, 0, &spd, 0)) {
        m.win_mouse_speed = std::clamp(spd, 1, 20);
    }
    m.win_speed_mult = windows_mouse_speed_multiplier(m.win_mouse_speed);

    HDC hdc = GetDC(hwnd);
    if (hdc) {
        int px_w = GetDeviceCaps(hdc, HORZRES);
        int px_h = GetDeviceCaps(hdc, VERTRES);
        int mm_w = GetDeviceCaps(hdc, HORZSIZE);
        int log_dpi = GetDeviceCaps(hdc, LOGPIXELSX);
        ReleaseDC(hwnd, hdc);

        if (px_w > 0) m.desktop_w = px_w;
        if (px_h > 0) m.desktop_h = px_h;
        if (mm_w >= 120 && mm_w <= 2000 && px_w >= 640) {
            m.monitor_ppi = static_cast<float>(px_w) / (static_cast<float>(mm_w) / 25.4f);
        } else if (log_dpi >= 72 && log_dpi <= 300) {
            m.monitor_ppi = static_cast<float>(log_dpi);
        }
    }

    // Calibrate relative to GTA VI's 1.000 baseline (tuned for 1080p @ 96 PPI, Windows speed 10/20):
    // Matching desktop pixels-per-inch at the same hardware DPI scales with:
    //   `win_speed_mult * (96.0 / monitor_ppi) * (1920.0 / desktop_w)^0.35`
    // Quantized cleanly to 0.05 increments inside [0.25, 3.00].
    float ppi_factor = 96.0f / std::clamp(m.monitor_ppi, 65.0f, 240.0f);
    float res_factor = std::pow(1920.0f / static_cast<float>(std::max(1280, m.desktop_w)), 0.35f);
    float raw_sens = m.win_speed_mult * ppi_factor * res_factor;
    raw_sens = std::clamp(raw_sens, 0.25f, 3.00f);
    m.calibrated_sens = std::round(raw_sens * 20.0f) / 20.0f;

    char buf[192];
    std::snprintf(buf, sizeof(buf),
        "Calibrated %.2f (Desktop %dx%d @ %.0f PPI, Windows Pointer %d/20 = %.2fx)",
        m.calibrated_sens, m.desktop_w, m.desktop_h, m.monitor_ppi, m.win_mouse_speed, m.win_speed_mult);
    m.summary = buf;
    return m;
}

// ---------------------------------------------------------------------------
// Keybind & Control Settings Model (KBM + Controller + DualSense)
// ---------------------------------------------------------------------------
struct KeybindEntry {
    std::string key;        // e.g. "MoveUp", "INPUT_RELOAD", "Pad_Jump"
    std::string label;      // Player-friendly name
    std::string category;   // "MOVEMENT & CAMERA" | "COMBAT & WEAPONS" | "VEHICLES & FLIGHT" | "MENU & GENERAL"
    std::string value;      // Current binding (e.g. "W", "Mouse1", "Space, Enter", "A")
    std::string def_value;  // Default binding
    bool is_controller = false;
    bool preserve_none_prefix = false; // e.g. `none, W` in bindings.ini
};

struct ControlsState {
    // KBM Settings (bindings.ini + controls.ini + lmb.toml)
    float sensitivity = 1.0f;
    float aim_sensitivity = 0.85f;
    bool invert_y = false;
    bool native_aim = true;
    bool menu_mouse = true;
    bool kbm_enabled = true;
    bool vehicle_auto_center = false;
    bool wheel_invert = false;

    // Controller & Extended DualSense Settings (options.ini + lmb.toml)
    std::string prompts = "auto";           // auto, xbox, ps5, kbm
    bool mixed_input = true;
    std::string pad_first_person = "off";   // off, lb_view, view, r3
    std::string ds_triggers = "auto";       // auto, on, off
    std::string ds_haptics = "auto";        // auto, on, off
    int ds_haptics_gain = 8;                // 0..10
    std::string ds_lightbar = "game";       // game, off, static
    std::string ds_trigger_rumble = "vibration"; // vibration, off, adaptive
    std::string ds_trigger_strength = "strong";  // off, light, medium, strong
    int stick_deadzone = 10;                // 0..35 (%)
    int trigger_deadzone = 5;               // 0..35 (%)
    std::string response_curve = "standard";// standard, linear, dynamic, precise
    bool vibration = true;
    bool tap_to_sprint = false;

    std::vector<KeybindEntry> kbm_binds;
    std::vector<KeybindEntry> pad_binds;
};

inline fs::path vicefix_controls_ini_path() {
    wchar_t buf[1024]{};
    DWORD n = GetEnvironmentVariableW(L"LOCALAPPDATA", buf, 1024);
    fs::path dir = (n > 0 && n < 1024) ? (fs::path(buf) / "ViceFix") : (fs::temp_directory_path() / "ViceFix");
    return dir / "controls_custom.ini";
}

inline std::vector<KeybindEntry> default_kbm_binds() {
    return {
        // Movement & Camera
        {"MoveUp",               "Move Forward",            "MOVEMENT & CAMERA", "W",        "W",        false, false},
        {"MoveDown",             "Move Backward",           "MOVEMENT & CAMERA", "S",        "S",        false, false},
        {"MoveLeft",             "Strafe Left",             "MOVEMENT & CAMERA", "A",        "A",        false, false},
        {"MoveRight",            "Strafe Right",            "MOVEMENT & CAMERA", "D",        "D",        false, false},
        {"LS",                   "Sprint / Hold Breath",    "MOVEMENT & CAMERA", "Shift",    "Shift",    false, false},
        {"RS",                   "Crouch / Look Behind",    "MOVEMENT & CAMERA", "C, Mouse3","C, Mouse3",false, false},
        {"A",                    "Jump / Accept",           "MOVEMENT & CAMERA", "Space, Enter","Space, Enter",false, false},
        {"INPUT_NEXT_CAMERA",    "Cycle Camera View",       "MOVEMENT & CAMERA", "V",        "V",        false, false},
        // Combat & Weapons
        {"RT",                   "Fire / Attack",           "COMBAT & WEAPONS",  "Mouse1",   "Mouse1",   false, false},
        {"LT",                   "Aim / Focus NPC",         "COMBAT & WEAPONS",  "Mouse2",   "Mouse2",   false, false},
        {"INPUT_RELOAD",         "Reload Weapon",           "COMBAT & WEAPONS",  "R",        "R",        false, false},
        {"LB",                   "Weapon Wheel",            "COMBAT & WEAPONS",  "Tab",      "Tab",      false, false},
        {"RB",                   "Take Cover / Next Tab",   "COMBAT & WEAPONS",  "Q",        "Q",        false, false},
        {"INPUT_SWITCH_SHOULDER","Switch Aim Shoulder",     "COMBAT & WEAPONS",  "X",        "X",        false, false},
        {"INPUT_QUICK_THROW_AIM","Quick Throw / Grenade",   "COMBAT & WEAPONS",  "G",        "G",        false, false},
        // Interaction & Actions
        {"Y",                    "Enter Vehicle / Interact","INTERACTION & MENU","E",        "E",        false, false},
        {"X",                    "Talk / Melee / Action",   "INTERACTION & MENU","F",        "F",        false, false},
        {"B",                    "Back / Cancel / Dodge",   "INTERACTION & MENU","Esc, Backspace","Esc, Backspace",false, false},
        {"Menu",                 "Pause Menu",              "INTERACTION & MENU","Esc, P",   "Esc, P",   false, false},
        {"View",                 "Map / View",              "INTERACTION & MENU","M",        "M",        false, false},
        {"DpadUp",               "Open Phone / D-Pad Up",   "INTERACTION & MENU","Up",       "Up",       false, false},
        {"DpadDown",             "D-Pad Down",              "INTERACTION & MENU","Down",     "Down",     false, false},
        {"DpadLeft",             "D-Pad Left",              "INTERACTION & MENU","Left",     "Left",     false, false},
        {"DpadRight",            "D-Pad Right / Special",   "INTERACTION & MENU","Right",    "Right",    false, false},
        // Vehicles & Flight
        {"INPUT_VEH_ACCELERATE", "Vehicle Accelerate",      "VEHICLES & FLIGHT", "W",        "W",        false, true},
        {"INPUT_VEH_BRAKE",      "Vehicle Brake / Reverse", "VEHICLES & FLIGHT", "S",        "S",        false, true},
        {"INPUT_VEH_HANDBRAKE",  "Vehicle Handbrake",       "VEHICLES & FLIGHT", "Space",    "Space",    false, false},
        {"INPUT_VEH_HEADLIGHT_NEXT","Toggle Headlights",    "VEHICLES & FLIGHT", "H",        "H",        false, false},
        {"INPUT_VEH_NEXT_RADIO", "Next Radio Station",      "VEHICLES & FLIGHT", "0xBE",     "0xBE",     false, false},
        {"INPUT_VEH_PREV_RADIO", "Previous Radio Station",  "VEHICLES & FLIGHT", "0xBC",     "0xBC",     false, false},
    };
}

inline std::vector<KeybindEntry> default_pad_binds() {
    return {
        {"Pad_Fire",      "Fire / Accelerate",         "CONTROLLER COMBAT",   "RT",       "RT",       true, false},
        {"Pad_Aim",       "Aim / Focus / Brake",       "CONTROLLER COMBAT",   "LT",       "LT",       true, false},
        {"Pad_Cover",     "Take Cover / Handbrake",    "CONTROLLER COMBAT",   "RB",       "RB",       true, false},
        {"Pad_Wheel",     "Weapon Wheel / Radio",      "CONTROLLER COMBAT",   "LB",       "LB",       true, false},
        {"Pad_Sprint",    "Sprint / Confirm",          "CONTROLLER MOVEMENT", "A",        "A",        true, false},
        {"Pad_Back",      "Reload / Back / Cancel",    "CONTROLLER MOVEMENT", "B",        "B",        true, false},
        {"Pad_Jump",      "Jump / Melee / Talk",       "CONTROLLER MOVEMENT", "X",        "X",        true, false},
        {"Pad_Interact",  "Enter Vehicle / Interact",  "CONTROLLER MOVEMENT", "Y",        "Y",        true, false},
        {"Pad_Stealth",   "Stealth / Horn (L3)",       "CONTROLLER MOVEMENT", "LS",       "LS",       true, false},
        {"Pad_LookBack",  "Look Behind / Special (R3)","CONTROLLER MOVEMENT", "RS",       "RS",       true, false},
        {"Pad_Phone",     "Open Phone",                "CONTROLLER D-PAD",    "DpadUp",   "DpadUp",   true, false},
        {"Pad_CharSwitch","Character / HUD Down",      "CONTROLLER D-PAD",    "DpadDown", "DpadDown", true, false},
        {"Pad_DpadLeft",  "Accessory / Left",          "CONTROLLER D-PAD",    "DpadLeft", "DpadLeft", true, false},
        {"Pad_DpadRight", "Context / Right",           "CONTROLLER D-PAD",    "DpadRight","DpadRight",true, false},
        {"Pad_Camera",    "Cycle Camera / View",       "CONTROLLER SYSTEM",   "View",     "View",     true, false},
        {"Pad_Pause",     "Pause Menu",                "CONTROLLER SYSTEM",   "Menu",     "Menu",     true, false},
    };
}

// Global ESC Back/Cancel binding enforcement for GTA VI native menus (List 4 Item 18):
// Ensures `Esc` goes back one screen in EVERY GTA VI frontend/map/cursor menu AND closes the root Pause Menu!
inline void ensure_global_esc_back_bindings(const fs::path& port_root) {
    std::error_code ec;
    fs::path bini = port_root / "bindings.ini";
    if (!fs::is_regular_file(bini, ec)) return;
    auto lines = vicefix_gfx::read_all_lines(bini);
    bool changed = false;
    static const char* kCancelKeys[3] = {
        "INPUT_FRONTEND_CANCEL", "INPUT_CURSOR_CANCEL", "INPUT_MAP_MENU_CANCEL"
    };
    for (const char* ck : kCancelKeys) {
        bool found = false;
        for (auto& ln : lines) {
            std::string t = vicefix_gfx::trim_sv(ln);
            if (t.empty() || t[0] == '#' || t[0] == ';') continue;
            size_t eq = t.find('=');
            if (eq != std::string::npos && vicefix_gfx::trim_sv(std::string_view(t).substr(0, eq)) == ck) {
                found = true;
                std::string cur = vicefix_gfx::trim_sv(std::string_view(t).substr(eq + 1));
                std::string lo = vicefix_gfx::lo_str(cur);
                if (lo.find("esc") == std::string::npos) {
                    ln = std::string(ck) + " = Esc, Backspace, " + cur;
                    changed = true;
                }
                break;
            }
        }
        if (!found) {
            lines.push_back(std::string(ck) + " = Esc, Backspace, Mouse2");
            changed = true;
        }
    }
    if (changed) {
        std::ofstream out(bini, std::ios::binary | std::ios::trunc);
        for (const auto& ln : lines) out << ln << "\r\n";
    }
}

// First-install Desktop PPI sensitivity auto-calibration (runs once if user hasn't customized yet!)
inline void apply_first_install_ppi_calibration(const fs::path& port_root, HWND hwnd) {
    std::error_code ec;
    fs::path custom_ini = vicefix_controls_ini_path();
    if (fs::is_regular_file(custom_ini, ec)) return; // already calibrated or user-customized

    auto m = measure_desktop_ppi_sensitivity(hwnd);
    if (custom_ini.has_parent_path()) fs::create_directories(custom_ini.parent_path(), ec);
    {
        std::ofstream out(custom_ini, std::ios::binary | std::ios::trunc);
        out << "[meta]\r\nppi_calibrated = 1\r\n"
            << "calibrated_sensitivity = " << m.calibrated_sens << "\r\n"
            << "desktop_ppi = " << static_cast<int>(std::lround(m.monitor_ppi)) << "\r\n\r\n"
            << "[controls]\r\n"
            << "aim_sensitivity = 0.85\r\n"
            << "stick_deadzone = 10\r\n"
            << "trigger_deadzone = 5\r\n"
            << "response_curve = standard\r\n"
            << "vibration = 1\r\n"
            << "tap_to_sprint = 0\r\n";
    }

    // Apply default calibrated sensitivity to bindings.ini ONLY if bindings.ini is still at stock 1.000
    fs::path bini = port_root / "bindings.ini";
    if (fs::is_regular_file(bini, ec)) {
        auto lines = vicefix_gfx::read_all_lines(bini);
        bool changed = false;
        for (auto& ln : lines) {
            std::string t = vicefix_gfx::trim_sv(ln);
            if (t.rfind("Sensitivity", 0) == 0 && t.find('=') != std::string::npos) {
                std::string cur = vicefix_gfx::trim_sv(std::string_view(t).substr(t.find('=') + 1));
                float cv = static_cast<float>(std::atof(cur.c_str()));
                if (std::fabs(cv - 1.0f) < 0.01f) {
                    char buf[48];
                    std::snprintf(buf, sizeof(buf), "Sensitivity = %.3f", m.calibrated_sens);
                    ln = buf;
                    changed = true;
                }
                break;
            }
        }
        if (changed) {
            std::ofstream out(bini, std::ios::binary | std::ios::trunc);
            for (const auto& ln : lines) out << ln << "\r\n";
        }
    }
}

inline ControlsState load_controls(const fs::path& port_root) {
    ControlsState st;
    st.kbm_binds = default_kbm_binds();
    st.pad_binds = default_pad_binds();
    std::error_code ec;

    // 1. Read bindings.ini
    fs::path bini = port_root / "bindings.ini";
    if (fs::is_regular_file(bini, ec)) {
        std::unordered_map<std::string, std::string> raw;
        for (const auto& ln : vicefix_gfx::read_all_lines(bini)) {
            std::string t = vicefix_gfx::trim_sv(ln);
            if (t.empty() || t[0] == '#' || t[0] == ';') continue;
            size_t eq = t.find('=');
            if (eq == std::string::npos) continue;
            std::string k = vicefix_gfx::trim_sv(std::string_view(t).substr(0, eq));
            std::string v = vicefix_gfx::strip_inline_comment(std::string_view(t).substr(eq + 1));
            raw[k] = v;
        }
        if (raw.count("Sensitivity")) st.sensitivity = std::clamp(static_cast<float>(std::atof(raw["Sensitivity"].c_str())), 0.1f, 5.0f);
        if (raw.count("InvertY"))     st.invert_y = (vicefix_gfx::lo_str(raw["InvertY"]) == "on" || raw["InvertY"] == "1");
        if (raw.count("NativeAim"))   st.native_aim = (vicefix_gfx::lo_str(raw["NativeAim"]) != "off" && raw["NativeAim"] != "0");
        if (raw.count("MenuMouse"))   st.menu_mouse = (vicefix_gfx::lo_str(raw["MenuMouse"]) != "off" && raw["MenuMouse"] != "0");

        for (auto& kb : st.kbm_binds) {
            auto it = raw.find(kb.key);
            if (it != raw.end() && !it->second.empty()) {
                std::string v = it->second;
                if (kb.preserve_none_prefix && vicefix_gfx::lo_str(v).rfind("none,", 0) == 0) {
                    v = vicefix_gfx::trim_sv(std::string_view(v).substr(5));
                }
                kb.value = v;
            }
        }
    }

    // 2. Read controls.ini
    fs::path cini = port_root / "controls.ini";
    if (fs::is_regular_file(cini, ec)) {
        for (const auto& ln : vicefix_gfx::read_all_lines(cini)) {
            std::string t = vicefix_gfx::trim_sv(ln);
            if (t.empty() || t[0] == '#') continue;
            size_t eq = t.find('=');
            if (eq == std::string::npos) continue;
            std::string k = vicefix_gfx::lo_str(vicefix_gfx::trim_sv(std::string_view(t).substr(0, eq)));
            std::string v = vicefix_gfx::lo_str(vicefix_gfx::trim_sv(std::string_view(t).substr(eq + 1)));
            if (k == "enabled") st.kbm_enabled = (v == "1" || v == "true" || v == "on");
            else if (k == "vehicle_auto_center") st.vehicle_auto_center = (v == "1" || v == "true" || v == "on");
        }
    }

    // 3. Read options.ini (DualSense + prompts + mixed_input)
    fs::path oini = port_root / "options.ini";
    if (fs::is_regular_file(oini, ec)) {
        for (const auto& ln : vicefix_gfx::read_all_lines(oini)) {
            std::string t = vicefix_gfx::trim_sv(ln);
            if (t.empty() || t[0] == ';' || t[0] == '#') continue;
            size_t eq = t.find('=');
            if (eq == std::string::npos) continue;
            std::string k = vicefix_gfx::lo_str(vicefix_gfx::trim_sv(std::string_view(t).substr(0, eq)));
            std::string v = vicefix_gfx::lo_str(vicefix_gfx::strip_inline_comment(std::string_view(t).substr(eq + 1)));
            if (k == "prompts") st.prompts = v;
            else if (k == "mixed_input") st.mixed_input = (v == "on" || v == "1" || v == "true");
            else if (k == "ds_triggers") st.ds_triggers = v;
            else if (k == "ds_haptics") st.ds_haptics = v;
            else if (k == "ds_haptics_gain") st.ds_haptics_gain = std::clamp(std::atoi(v.c_str()), 0, 10);
            else if (k == "ds_lightbar") st.ds_lightbar = v;
            else if (k == "ds_trigger_rumble") st.ds_trigger_rumble = v;
            else if (k == "ds_trigger_strength") st.ds_trigger_strength = v;
        }
    }

    // 4. Read ViceFix custom controls & controller keybinds (`controls_custom.ini`)
    fs::path vini = vicefix_controls_ini_path();
    if (fs::is_regular_file(vini, ec)) {
        std::string sec;
        for (const auto& ln : vicefix_gfx::read_all_lines(vini)) {
            std::string t = vicefix_gfx::trim_sv(ln);
            if (t.empty() || t[0] == ';' || t[0] == '#') continue;
            if (t.front() == '[' && t.back() == ']') { sec = vicefix_gfx::lo_str(t); continue; }
            size_t eq = t.find('=');
            if (eq == std::string::npos) continue;
            std::string k = vicefix_gfx::trim_sv(std::string_view(t).substr(0, eq));
            std::string v = vicefix_gfx::trim_sv(std::string_view(t).substr(eq + 1));
            if (sec == "[controls]") {
                std::string kl = vicefix_gfx::lo_str(k);
                if (kl == "aim_sensitivity") st.aim_sensitivity = std::clamp(static_cast<float>(std::atof(v.c_str())), 0.1f, 3.0f);
                else if (kl == "stick_deadzone") st.stick_deadzone = std::clamp(std::atoi(v.c_str()), 0, 35);
                else if (kl == "trigger_deadzone") st.trigger_deadzone = std::clamp(std::atoi(v.c_str()), 0, 35);
                else if (kl == "response_curve") st.response_curve = vicefix_gfx::lo_str(v);
                else if (kl == "vibration") st.vibration = (v == "1" || vicefix_gfx::lo_str(v) == "true");
                else if (kl == "tap_to_sprint") st.tap_to_sprint = (v == "1" || vicefix_gfx::lo_str(v) == "true");
                else if (kl == "wheel_invert") st.wheel_invert = (v == "1" || vicefix_gfx::lo_str(v) == "true");
                else if (kl == "pad_first_person") st.pad_first_person = vicefix_gfx::lo_str(v);
            } else if (sec == "[pad_binds]") {
                for (auto& pb : st.pad_binds) {
                    if (pb.key == k && !v.empty()) { pb.value = v; break; }
                }
            }
        }
    }
    return st;
}

inline void save_controls(const fs::path& port_root, const ControlsState& st) {
    std::error_code ec;

    // 1. Update bindings.ini in-place preserving user comments & custom sections
    fs::path bini = port_root / "bindings.ini";
    if (fs::is_regular_file(bini, ec)) {
        auto lines = vicefix_gfx::read_all_lines(bini);
        auto set_kv = [&](const std::string& key, const std::string& val) {
            for (auto& ln : lines) {
                std::string t = vicefix_gfx::trim_sv(ln);
                if (t.empty() || t[0] == '#' || t[0] == ';') continue;
                size_t eq = t.find('=');
                if (eq != std::string::npos && vicefix_gfx::trim_sv(std::string_view(t).substr(0, eq)) == key) {
                    ln = key + " = " + val;
                    return;
                }
            }
            lines.push_back(key + " = " + val);
        };
        char sb[32];
        std::snprintf(sb, sizeof(sb), "%.3f", st.sensitivity);
        set_kv("Sensitivity", sb);
        set_kv("InvertY", st.invert_y ? "on" : "off");
        set_kv("NativeAim", st.native_aim ? "on" : "off");
        set_kv("MenuMouse", st.menu_mouse ? "on" : "off");
        for (const auto& kb : st.kbm_binds) {
            set_kv(kb.key, kb.preserve_none_prefix ? ("none, " + kb.value) : kb.value);
        }
        std::ofstream out(bini, std::ios::binary | std::ios::trunc);
        for (const auto& ln : lines) out << ln << "\r\n";
    }

    // 2. Update controls.ini
    fs::path cini = port_root / "controls.ini";
    {
        std::ofstream out(cini, std::ios::binary | std::ios::trunc);
        out << "# Mouse & Keyboard controls for larp (managed by ViceFix Settings > Controls)\r\n"
            << "enabled = " << (st.kbm_enabled ? "1" : "0") << "\r\n"
            << "vehicle_auto_center = " << (st.vehicle_auto_center ? "1" : "0") << "\r\n";
    }

    // 3. Update options.ini DualSense + prompts keys
    fs::path oini = port_root / "options.ini";
    if (fs::is_regular_file(oini, ec)) {
        auto lines = vicefix_gfx::read_all_lines(oini);
        std::map<std::string, std::string> upd = {
            {"prompts", st.prompts},
            {"mixed_input", st.mixed_input ? "on" : "off"},
            {"ds_triggers", st.ds_triggers},
            {"ds_haptics", st.ds_haptics},
            {"ds_haptics_gain", std::to_string(st.ds_haptics_gain)},
            {"ds_lightbar", st.ds_lightbar},
            {"ds_trigger_rumble", st.ds_trigger_rumble},
            {"ds_trigger_strength", st.ds_trigger_strength},
        };
        for (const auto& kv : upd) {
            bool found = false;
            for (auto& ln : lines) {
                std::string t = vicefix_gfx::trim_sv(ln);
                if (t.empty() || t[0] == ';' || t[0] == '#') continue;
                size_t eq = t.find('=');
                if (eq != std::string::npos && vicefix_gfx::lo_str(vicefix_gfx::trim_sv(std::string_view(t).substr(0, eq))) == kv.first) {
                    ln = kv.first + " = " + kv.second;
                    found = true;
                    break;
                }
            }
            if (!found) lines.push_back(kv.first + " = " + kv.second);
        }
        std::ofstream out(oini, std::ios::binary | std::ios::trunc);
        for (const auto& ln : lines) out << ln << "\r\n";
    }

    // 4. Update lmb.toml [controls]
    fs::path toml = port_root / "lmb.toml";
    if (fs::is_regular_file(toml, ec)) {
        auto lines = vicefix_gfx::read_all_lines(toml);
        auto set_toml = [&](const std::string& key, const std::string& expr) {
            bool in_sec = false; int sec_end = -1;
            for (int i = 0; i < static_cast<int>(lines.size()); ++i) {
                std::string t = vicefix_gfx::trim_sv(lines[i]);
                if (vicefix_gfx::lo_str(t) == "[controls]") { in_sec = true; sec_end = i + 1; continue; }
                if (in_sec && !t.empty() && t[0] == '[') break;
                if (in_sec) {
                    if (!t.empty()) sec_end = i + 1;
                    size_t eq = t.find('=');
                    if (eq != std::string::npos && vicefix_gfx::lo_str(vicefix_gfx::trim_sv(std::string_view(t).substr(0, eq))) == key) {
                        lines[i] = key + " = " + expr;
                        return;
                    }
                }
            }
            if (sec_end >= 0) lines.insert(lines.begin() + sec_end, key + " = " + expr);
        };
        char sb[32]; std::snprintf(sb, sizeof(sb), "%.2f", st.sensitivity);
        set_toml("sensitivity", sb);
        set_toml("invert_y", st.invert_y ? "true" : "false");
        set_toml("kbm_enabled", st.kbm_enabled ? "true" : "false");
        set_toml("prompts", "\"" + st.prompts + "\"");
        set_toml("vehicle_auto_center", st.vehicle_auto_center ? "\"1\"" : "\"0\"");
        set_toml("wheel_invert", st.wheel_invert ? "true" : "false");
        set_toml("pad_first_person", "\"" + st.pad_first_person + "\"");
        std::ofstream out(toml, std::ios::binary | std::ios::trunc);
        for (const auto& ln : lines) out << ln << "\r\n";
    }

    // 5. Persist ViceFix extended controller settings & 100% custom pad binds
    fs::path vini = vicefix_controls_ini_path();
    if (vini.has_parent_path()) fs::create_directories(vini.parent_path(), ec);
    std::ofstream out(vini, std::ios::binary | std::ios::trunc);
    if (out) {
        out << "[meta]\r\nppi_calibrated = 1\r\n\r\n"
            << "[controls]\r\n"
            << "aim_sensitivity = " << st.aim_sensitivity << "\r\n"
            << "stick_deadzone = " << st.stick_deadzone << "\r\n"
            << "trigger_deadzone = " << st.trigger_deadzone << "\r\n"
            << "response_curve = " << st.response_curve << "\r\n"
            << "vibration = " << (st.vibration ? "1" : "0") << "\r\n"
            << "tap_to_sprint = " << (st.tap_to_sprint ? "1" : "0") << "\r\n"
            << "wheel_invert = " << (st.wheel_invert ? "1" : "0") << "\r\n"
            << "pad_first_person = " << st.pad_first_person << "\r\n\r\n"
            << "[pad_binds]\r\n";
        for (const auto& pb : st.pad_binds) {
            out << pb.key << " = " << pb.value << "\r\n";
        }
    }
}

// Live KBM key capture helper (returns bindings.ini token like "F", "Mouse4", "Tab", "Shift")
inline std::string poll_captured_kbm_key() {
    struct VkToken { int vk; const char* tok; };
    static constexpr VkToken kSpecials[] = {
        {VK_LBUTTON, "Mouse1"}, {VK_RBUTTON, "Mouse2"}, {VK_MBUTTON, "Mouse3"},
        {VK_XBUTTON1, "Mouse4"}, {VK_XBUTTON2, "Mouse5"},
        {VK_SPACE, "Space"}, {VK_TAB, "Tab"}, {VK_SHIFT, "Shift"}, {VK_CONTROL, "Ctrl"},
        {VK_MENU, "Alt"}, {VK_RETURN, "Enter"}, {VK_BACK, "Backspace"}, {VK_CAPITAL, "CapsLock"},
        {VK_UP, "Up"}, {VK_DOWN, "Down"}, {VK_LEFT, "Left"}, {VK_RIGHT, "Right"},
        {VK_INSERT, "Insert"}, {VK_DELETE, "Delete"}, {VK_HOME, "Home"}, {VK_END, "End"},
        {VK_PRIOR, "PageUp"}, {VK_NEXT, "PageDown"},
        {VK_OEM_COMMA, "0xBC"}, {VK_OEM_PERIOD, "0xBE"}, {VK_OEM_MINUS, "Minus"}, {VK_OEM_PLUS, "Equals"},
        {VK_F1, "F1"}, {VK_F2, "F2"}, {VK_F3, "F3"}, {VK_F4, "F4"}, {VK_F5, "F5"}, {VK_F6, "F6"},
        {VK_F7, "F7"}, {VK_F8, "F8"}, {VK_F9, "F9"}, {VK_F12, "F12"},
    };
    for (const auto& sp : kSpecials) {
        if ((GetAsyncKeyState(sp.vk) & 0x8000) != 0) return sp.tok;
    }
    for (int vk = 'A'; vk <= 'Z'; ++vk) {
        if ((GetAsyncKeyState(vk) & 0x8000) != 0) return std::string(1, static_cast<char>(vk));
    }
    for (int vk = '0'; vk <= '9'; ++vk) {
        if ((GetAsyncKeyState(vk) & 0x8000) != 0) return std::string(1, static_cast<char>(vk));
    }
    for (int vk = VK_NUMPAD0; vk <= VK_NUMPAD9; ++vk) {
        if ((GetAsyncKeyState(vk) & 0x8000) != 0) return "Num" + std::to_string(vk - VK_NUMPAD0);
    }
    return {};
}

// Live Controller button capture helper (returns clean controller token like "A", "RB", "LT", "LS")
inline std::string poll_captured_pad_button(const XINPUT_STATE& xs) {
    WORD b = xs.Gamepad.wButtons;
    if (b & XINPUT_GAMEPAD_A) return "A";
    if (b & XINPUT_GAMEPAD_B) return "B";
    if (b & XINPUT_GAMEPAD_X) return "X";
    if (b & XINPUT_GAMEPAD_Y) return "Y";
    if (b & XINPUT_GAMEPAD_LEFT_SHOULDER) return "LB";
    if (b & XINPUT_GAMEPAD_RIGHT_SHOULDER) return "RB";
    if (b & XINPUT_GAMEPAD_LEFT_THUMB) return "LS";
    if (b & XINPUT_GAMEPAD_RIGHT_THUMB) return "RS";
    if (b & XINPUT_GAMEPAD_DPAD_UP) return "DpadUp";
    if (b & XINPUT_GAMEPAD_DPAD_DOWN) return "DpadDown";
    if (b & XINPUT_GAMEPAD_DPAD_LEFT) return "DpadLeft";
    if (b & XINPUT_GAMEPAD_DPAD_RIGHT) return "DpadRight";
    if (b & XINPUT_GAMEPAD_BACK) return "View";
    if (b & XINPUT_GAMEPAD_START) return "Menu";
    if (xs.Gamepad.bLeftTrigger > 128) return "LT";
    if (xs.Gamepad.bRightTrigger > 128) return "RT";
    return {};
}

} // namespace vicefix_ctrl
