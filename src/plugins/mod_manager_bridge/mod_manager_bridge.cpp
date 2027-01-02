// Mod Manager Bridge v4.0.0 (mod_manager_bridge.asi)
// Cross-port VISE ABI 1.3..1.11 native plugin providing:
//   1. Portable mod discovery (Native DLLs, VISE plugins, Luau scripts) & live INI/JSON config sync
//   2. Native GTA VI In-Game Ambient Speech Engine (1.0.2.1 verified + cross-port fallback)
//   3. Real-time Win32 Mouse + Scroll Wheel telemetry (`modmgr:mouse`) for all Luau menus
//   4. 100% Native GTA VI Engine Settings Page for `Pause > Mods` (VISE 1.2.0 `settings_page_*`, ABI 1.11)
//      with 4 crisp tabs (`INSTALLED`, `BROWSE MODS`, `FIRST PERSON & OPTIONS`, `GAMEPLAY`) & live polling!
//   5. Live `scaleform_platform_xbsx.rpf` (`input_icons.gfx`) Button Extractor -> genuine GTA VI Xbox
//      & DualSense button sprites rendered inside our 16:9-safe Direct2D TxdStore compositor (`gta6_native_compositor.hpp`)!
//   6. Centralized Native GTA VI Focus-On-NPC & 3D Object Prompt Coordinator (`leonida_focus:*`) + permanent Idle Cam fix!

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <shellapi.h>
#include <xinput.h>
#include <setupapi.h>
#include <hidsdi.h>

#pragma comment(lib, "setupapi.lib")
#pragma comment(lib, "hid.lib")

#include <algorithm>
#include <atomic>
#include <cctype>
#include <cmath>
#include <condition_variable>
#include <cstddef>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <map>
#include <mutex>
#include <sstream>
#include <string>
#include <string_view>
#include <thread>
#include <unordered_map>
#include <vector>

#include "vise.h"
#include "vise/game_ui.hpp"
#include "vise/game_files.hpp"
#include "vise/swf_raster.hpp"
#include "gta6_native_compositor.hpp"
#include "gta6_ui_json.hpp"
#include "vicefix_ultrawide_fix.hpp"
#include "vicefix_i18n.hpp"
#include "vicefix_pause_menu.hpp"
#include "vicefix_port_settings.hpp"
#include "vicefix_achievements.hpp"
#include "vicefix_saves.hpp"
#include "vicefix_benchmark.hpp"
#include "vicefix_mod_installer.hpp"
#include "vicefix_casino_diegetic.hpp"
#include "vicefix_updater.hpp"
#include "vicefix_compat.hpp"
#include "vicefix_dlc.hpp"
#include "vicefix_vram_optimizer.hpp"
#include "vicefix_controls.hpp"
#include "vicefix_audio.hpp"
#include "vicefix_lab.hpp"

namespace fs = std::filesystem;

static HMODULE g_module = nullptr;
static const vise_host_api_v1* g_host = nullptr;
static vise_handle_t g_sub_cmd{0, 0};
static vise_handle_t g_sub_ui_render{0, 0};
static vise_handle_t g_sub_ui_close{0, 0};
static vise_handle_t g_sub_focus_reg{0, 0};
static vise_handle_t g_sub_focus_unreg{0, 0};
static vise_handle_t g_sub_focus_suppress{0, 0};
static vise_handle_t g_sub_ui_lock{0, 0};
static vise_handle_t g_sub_ach_unlock{0, 0};
static vise_handle_t g_sub_bench_cmd{0, 0};
static vise_handle_t g_sub_casino_open{0, 0};
static vise_handle_t g_sub_casino_close{0, 0};
static vise_handle_t g_sub_disc_card{0, 0};
static vise_handle_t g_sub_lab_reply{0, 0};
static vise_handle_t g_sub_homestead_ledger{0, 0};
static vise_handle_t g_tick_handle{0, 0};
static vise_handle_t g_hud_handle{0, 0};
static vise_handle_t g_pause_entry{0, 0};
static vise_handle_t g_pause_gfx_entry{0, 0};
static vise_handle_t g_pause_ach_entry{0, 0};
static vise_handle_t g_pause_saves_entry{0, 0};

static std::atomic<bool> g_pause_page_open{false};
static std::atomic<bool> g_ach_ui_open{false};
static std::atomic<bool> g_bench_ui_open{false};
static std::atomic<bool> g_bench_ui_from_pause{false};
static std::atomic<bool> g_gfx_ui_open{false};
static std::atomic<bool> g_saves_ui_open{false};
static std::atomic<bool> g_mods_browser_open{false};
static std::atomic<bool> g_casino_ui_open{false};
static std::atomic<bool> g_mouse_active{false};
static std::mutex g_casino_mtx;
static vicefix_casino::CasinoUiController g_casino_ui;
static std::atomic<int> g_wheel_accum{0};
static std::atomic<uint64_t> g_pause_open_ms{0};
static std::atomic<bool> g_bench_launch_requested{false};
static std::atomic<bool> g_gfx_open_requested{false};
static std::atomic<int> g_gfx_open_tab_req{0};
static std::atomic<bool> g_saves_open_requested{false};
static std::atomic<bool> g_mods_browser_open_requested{false};
static std::atomic<bool> g_bench_history_open_requested{false};
static std::atomic<bool> g_settings_opened_via_stock{false};
static std::atomic<bool> g_saves_opened_via_game{false};
static std::atomic<bool> g_allow_vanilla_settings_once{false};
static std::atomic<uint64_t> g_seen_settings_attach{0};
static std::atomic<uint64_t> g_seen_game_attach{0};
static std::atomic<uint64_t> g_mods_page_opened_ms{0};
static std::atomic<uint64_t> g_last_submenu_esc_ms{0};
static std::atomic<bool> g_prev_root_esc{false};
static std::atomic<bool> g_prev_root_b{false};
static std::atomic<bool> g_prev_f10{false};
static std::atomic<bool> g_pause_bg_frozen{false};
static std::atomic<bool> g_bench_safety_applied{false};
static std::atomic<bool> g_online_mode_sent{false};
static std::atomic<bool> g_rvcamp_sent{false};
static std::atomic<bool> g_controls_tab_renamed{false};
static std::atomic<bool> g_skip_intro_enabled{false};
static std::atomic<bool> g_audio_flags_dirty{true};
static std::atomic<bool> g_was_paused_native{false};
static std::string g_glyph_override_ini = "auto";
static bool g_dualsense_hid_connected = false;
static uint64_t g_last_dualsense_probe_ms = 0;

static vicefix_updater::Manager g_updater;
static vicefix_compat::Coordinator g_compat;
static vicefix_lab::LabServer g_lab;

// Native Left-Side First-Time Discovery Editorial Card (List 4 Item 28 — rendered at 60 FPS on DX12 HUD!)
struct ActiveDiscoveryCard {
    std::mutex mtx;
    bool showing = false;
    std::string kicker;
    std::string title;
    std::string body;
    std::string footer;
    std::string input_mode = "kbm";
    uint64_t start_ms = 0;
    uint64_t duration_ms = 7400u;
    uint32_t canvas_id = 0;
    uint32_t cw = 0, ch = 0;
    int last_prog_bucket = -1;
    bool dirty = false;
};
static ActiveDiscoveryCard g_disc_card;

// Refined Native Achievement Unlocked Popup Queue (rendered at 60 FPS on DX12 HUD)
struct ActiveAchPopup {
    std::mutex mtx;
    std::vector<vicefix_ach::UnlockNotification> queue;
    bool showing = false;
    vicefix_ach::UnlockNotification cur;
    uint64_t start_ms = 0;
    uint32_t canvas_id = 0;
    uint32_t cw = 0, ch = 0;
    bool canvas_dirty = false;
};
static ActiveAchPopup g_ach_popup;

// Interactive Stats-Layout Achievements UI & Benchmark Infographic UI state
struct AchStatsUiState {
    std::mutex mtx;
    int tab = 0; // 0=ALL, 1=STORY, 2=EXPLORATION, 3=COMBAT & CRIME, 4=VICEFIX
    int sel = 0;
    int scroll = 0;
    int hover_row = -1;
    int hover_tab = -1;
    std::string toast;
    uint64_t toast_until = 0;
    bool using_pad = false;
    bool prev_up = false, prev_dn = false, prev_tl = false, prev_tr = false;
    bool prev_ok = false, prev_bk = false, prev_alt = false, prev_ext = false;
    bool prev_lmb = false, prev_rmb = false;
    int last_mx = -1, last_my = -1;
    uint64_t opened_ms = 0;
    uint64_t last_sig = 0;
};
static AchStatsUiState g_ach_ui;

struct BenchUiState {
    std::mutex mtx;
    std::vector<vicefix_bench::BenchSummary> runs;
    int run_idx = 0; // 0-based (0 = newest)
    std::string toast;
    uint64_t toast_until = 0;
    bool using_pad = false;
    bool prev_lt = false, prev_rt = false, prev_tl = false, prev_tr = false;
    bool prev_ok = false, prev_bk = false, prev_ext = false, prev_alt = false;
    bool prev_rmb = false;
    uint64_t opened_ms = 0;
    uint64_t last_sig = 0;
};
static BenchUiState g_bench_ui;

struct GfxOverlayState {
    std::mutex mtx;
    std::vector<vicefix_gfx::SettingDef> defs;
    std::vector<vicefix_gfx::PortInfo> other_ports;
    std::vector<vicefix_opt::MonitorItem> monitors;
    vicefix_opt::GpuCaps gpu_caps;
    vicefix_ctrl::ControlsState ctrl;
    vicefix_ctrl::DesktopMouseMetrics ppi_metrics;
    vicefix_audio::AudioSettings audio;
    std::vector<vicefix_audio::AudioDeviceInfo> audio_devices;
    vicefix_dlc::DlcStatus dlc;
    int selected_port = 0;
    int preset_idx = 0; // 0=Choose Preset, 1=Balanced, 2=High, 3=Ultra, 4=Restore Defaults
    int tab = 0; // 0=DISPLAY, 1=GRAPHICS, 2=CONTROLS, 3=AUDIO, 4=GAME
    int sel = 0;
    int scroll = 0;
    int hover_row = -1;
    int hover_tab = -1;
    std::string gpu_name;
    std::string dlss5_status;
    std::string toast;
    uint64_t toast_until = 0;
    bool using_pad = false;
    bool prev_up = false, prev_dn = false, prev_lt = false, prev_rt = false;
    bool prev_tl = false, prev_tr = false, prev_ok = false, prev_bk = false;
    bool prev_lmb = false, prev_rmb = false, prev_del = false;
    int last_mx = -1, last_my = -1;
    uint64_t opened_ms = 0;
    // Live Press-to-Rebind state (Item 4)
    bool rebinding = false;
    bool rebind_is_pad = false;
    int rebind_idx = -1;
    uint64_t rebind_started_ms = 0;
    // Hold-to-Benchmark state (Item 16 — NOT a toggle!)
    uint64_t hold_bench_start_ms = 0;
    float hold_bench_frac = 0.0f;
};
static GfxOverlayState g_gfx_ui;

struct ModsBrowserState {
    std::mutex mtx;
    int tab = 0; // 0=ALL, 1=INSTALLED, 2=VEHICLES, 3=GAMEPLAY, 4=AUDIO & HUD, 5=TRUSTED SOURCES
    int sel = 0;
    int scroll = 0;
    int hover_row = -1;
    int hover_tab = -1;
    std::string search_query;
    bool typing_search = false;
    bool typing_source = false;
    std::string new_source_buf;
    std::string confirm_uninst_id;
    std::string toast;
    uint64_t toast_until = 0;
    bool using_pad = false;
    bool prev_up = false, prev_dn = false, prev_tl = false, prev_tr = false;
    bool prev_ok = false, prev_bk = false, prev_lmb = false, prev_rmb = false;
    bool prev_pad_y = false, prev_pad_x = false;
    int pad_search_preset = 0;
    bool prev_slash = false, prev_keys[256]{};
    int last_mx = -1, last_my = -1;
    uint64_t opened_ms = 0;
};
static ModsBrowserState g_mods_ui;

struct SavesOverlayState {
    std::mutex mtx;
    std::vector<vicefix_gfx::PortInfo> other_ports;
    std::vector<vicefix_saves::SaveSlotInfo> slots;
    int selected_import_port = 0;
    int sel = 0;
    int scroll = 0;
    int hover_row = -1;
    std::string toast;
    uint64_t toast_until = 0;
    bool using_pad = false;
    bool prev_up = false, prev_dn = false, prev_lt = false, prev_rt = false;
    bool prev_ok = false, prev_bk = false, prev_lmb = false, prev_rmb = false;
    int last_mx = -1, last_my = -1;
    uint64_t opened_ms = 0;
};
static SavesOverlayState g_saves_ui;

static HHOOK g_mouse_hook = nullptr;
static DWORD g_game_tid = 0;
static HWND g_game_hwnd = nullptr;
static int g_last_mx = -1;
static int g_last_my = -1;

typedef DWORD(WINAPI* pfn_XInputGetState)(DWORD, XINPUT_STATE*);
static pfn_XInputGetState g_xinput_get_state = nullptr;

typedef int(VISE_CALL* pfn_vise_core_get_gameui_api)(void*, uint32_t);
static vise_gameui_api_v1 g_gui{};
static bool g_gui_ready = false;

static fs::path g_plugins_dir;
static fs::path g_vise_root;
static fs::path g_runner_root;
static fs::path g_native_mods_dir;
static fs::path g_packages_dir;
static fs::path g_scripts_dir;
static fs::path g_data_dir;
static fs::path g_title_data_dir;
static fs::path g_settings_ini;
static fs::path g_settings_template_ini;

static vicefix_ach::Manager g_ach;
static vicefix_saves::Manager g_saves;
static vicefix_bench::Profiler g_bench;
static vicefix_mods::Manager g_mod_installer;

struct QueuedNativeNotice {
    int32_t kind = VISE_GAMEUI_NOTICE_TOAST;
    std::string title;
    std::string body;
    float seconds = 5.0f;
};
static std::mutex g_notice_mtx;
static std::vector<QueuedNativeNotice> g_notice_queue;
static uint64_t g_last_notice_ms = 0;

// Verified GTA VI 1.0.2.1 native hashes (100% cross-checked against profiles/natives.1.0.2.1.json)
static constexpr uint64_t H_DRAW_SCRIPT_SPRITE_UV = 0x9F47B86CD5A28148ULL;
static constexpr uint64_t H_SET_GFX_DRAW_ORDER    = 0xE374C7EB303387C6ULL;
static constexpr uint64_t H_PLAYER_PED_ID         = 0x6471F11FF69D8A77ULL;
static constexpr uint64_t H_DOES_ENTITY_EXIST     = 0xD1F0E9882BD42914ULL;
static constexpr uint64_t H_GET_ENTITY_COORDS     = 0x6C660BB25792A0F9ULL;
static constexpr uint64_t H_IS_PED_IN_ANY_VEH     = 0xE2DA35F466854298ULL;
static constexpr uint64_t H_GET_PAUSE_FLAGS       = 0x720E1FEEB8C2F549ULL;
static constexpr uint64_t H_IS_PHONE_ACTIVE       = 0x7030AF245D52AA90ULL;
static constexpr uint64_t H_IS_PHONE_TASK         = 0x7D0DA88AD501AD08ULL;
static constexpr uint64_t H_IS_FOCUSING           = 0xF8F71B7DE5AE4019ULL;
static constexpr uint64_t H_GET_FOCUS_ENTITY      = 0xC60B3730990C83E4ULL;
static constexpr uint64_t H_GET_PLAYER_TARGET     = 0x6637598F5199C222ULL;
static constexpr uint64_t H_GET_PROMPT_TARGET_ENT = 0x23E1FA79050558B9ULL;
static constexpr uint64_t H_GET_INTERACT_TARGET   = 0x3CD0DB1EC11E0857ULL;
static constexpr uint64_t H_SET_BLOCK_ENT_INTER   = 0xB75562FC1AFDD722ULL;
static constexpr uint64_t H_GET_CAM_COORD         = 0xF467A691A6ACDFDFULL;
static constexpr uint64_t H_GET_CAM_ROT           = 0xA7D6A859FDAD2D4AULL;
static constexpr uint64_t H_IS_CTRL_PRESSED       = 0x6A8DA5B50C5DE432ULL;
static constexpr uint64_t H_DISABLE_CTRL_ACTION   = 0xF863094301664992ULL;
static constexpr uint64_t H_TASK_LOOK_AT_ENTITY   = 0x794E332BFAC1C285ULL;
static constexpr uint64_t H_GET_CUR_WEAP_ENT      = 0x650F4A03C4C6F56CULL;
static constexpr uint64_t H_SET_SHOW_MINIMAP      = 0xA1EA197B49682366ULL;
static constexpr uint64_t H_IS_IDLE_CAM_RENDERING = 0x7A1B32DF74B52D9AULL;
static constexpr uint64_t H_TRIGGER_CIN_CAM_EXIT  = 0x2C3F3E766539A5C9ULL;
static constexpr uint64_t H_SET_TIME_SCALE        = 0xAF7AB7A9697D509FULL;
static constexpr uint64_t H_PAUSE_CLOCK           = 0x6D40C881B2E5A6F3ULL;
static constexpr uint64_t H_PLAYER_ID             = 0xBE0F39BFDF49C015ULL;
static constexpr uint64_t H_SET_ENTITY_INVINCIBLE = 0x3BD903475A3C78C9ULL;
static constexpr uint64_t H_SET_EVERYONE_IGNORE   = 0x76DA47ADCB9CF589ULL;
static constexpr uint64_t H_SET_POLICE_IGNORE     = 0x3CDC5451252F7504ULL;
static constexpr uint64_t H_SET_PED_CAN_RAGDOLL   = 0xA95AB1D54ED7C88FULL;
static constexpr uint64_t H_SET_CONTROL_VALUE     = 0x045C4FA1175DA798ULL;
static constexpr uint64_t H_SET_GAME_PAUSED       = 0xD74E21B50513F772ULL; // MISC::SET_GAME_PAUSED
static constexpr uint64_t H_NET_IS_PLAYER_ACTIVE  = 0x968C1ECA47202CF2ULL; // NETWORK::NETWORK_IS_PLAYER_ACTIVE
static constexpr uint64_t H_NET_IS_TUTORIAL_SESS  = 0x3BCD389ECE902BE9ULL; // NETWORK::NETWORK_IS_IN_TUTORIAL_SESSION

static std::atomic<bool> g_disable_idle_cam{true};
static std::atomic<bool> g_loading_screen_fix{true};

// Centralized Global UI Overlap Mutex: prevents ANY two custom or engine menus/prompts from stacking.
struct GlobalUiLock {
    std::mutex mtx;
    std::unordered_map<std::string, uint64_t> holders; // owner -> last heartbeat ms
    uint64_t release_grace_until_ms = 0;
    bool last_busy = false;
    bool last_engine_busy = false;
    std::string last_owner;
};
static GlobalUiLock g_ui_lock;

// Verified GTA VI 1.0.2.1 control actions
static constexpr uint32_t ACT_CTX_A   = 0x5181713Du; // INPUT_CONTEXT_A
static constexpr uint32_t ACT_CTX_X   = 0xE3BF959Bu; // INPUT_CONTEXT_X
static constexpr uint32_t ACT_CTX_Y   = 0xD51B784Fu; // INPUT_CONTEXT_Y
static constexpr uint32_t ACT_CTX_B   = 0x3B24C470u; // INPUT_CONTEXT_B
static constexpr uint32_t ACT_LOCK_ON = 0xF8982F00u;
static constexpr uint32_t ACT_AIM     = 0xF84FA74Fu;

static vise_str_view_t sv(std::string_view s) { return vise_str_view_t{s.data(), s.size()}; }

static uint32_t joaat_lower(std::string_view s) {
    uint32_t h = 0u;
    for (unsigned char c : s) {
        if (c >= 'A' && c <= 'Z') c = static_cast<unsigned char>(c - 'A' + 'a');
        h += c;
        h += (h << 10);
        h ^= (h >> 6);
    }
    h += (h << 3);
    h ^= (h >> 11);
    h += (h << 15);
    return h;
}

static uint64_t fnv1a_64(std::string_view s) {
    uint64_t h = 14695981039346656037ULL;
    for (unsigned char c : s) { h ^= c; h *= 1099511628211ULL; }
    return h;
}

static uint64_t f32_cell(float v) {
    uint32_t u = 0;
    std::memcpy(&u, &v, 4);
    return static_cast<uint64_t>(u);
}

static float cell_f32(uint64_t c) {
    uint32_t u = static_cast<uint32_t>(c & 0xFFFFFFFFu);
    float f = 0.0f;
    std::memcpy(&f, &u, 4);
    return f;
}

static std::string to_lower(std::string s) {
    for (auto& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

static std::string to_upper(std::string s) {
    for (auto& c : s) c = static_cast<char>(std::toupper(static_cast<unsigned char>(c)));
    return s;
}

static std::string trim(std::string_view s) {
    size_t a = 0;
    while (a < s.size() && std::isspace(static_cast<unsigned char>(s[a]))) ++a;
    size_t b = s.size();
    while (b > a && std::isspace(static_cast<unsigned char>(s[b - 1]))) --b;
    return std::string(s.substr(a, b - a));
}

// Guarantees VISE's strict UTF-8 contract (1..250 bytes, zero control chars, no split UTF-8 sequences).
static std::string sanitize_vise_text(std::string_view s, size_t max_bytes = 250u) {
    std::string clean;
    clean.reserve(std::min(s.size(), max_bytes));
    bool prev_sp = false;
    for (unsigned char c : s) {
        if (c < 0x20u || c == 0x7Fu) {
            if (!clean.empty() && !prev_sp) { clean.push_back(' '); prev_sp = true; }
        } else {
            clean.push_back(static_cast<char>(c));
            prev_sp = (c == ' ');
        }
    }
    clean = trim(clean);
    if (clean.size() > max_bytes) {
        size_t cut = (max_bytes > 3u) ? (max_bytes - 3u) : max_bytes;
        while (cut > 0 && (static_cast<unsigned char>(clean[cut]) & 0xC0u) == 0x80u) --cut;
        clean.resize(cut);
        while (!clean.empty() && clean.back() == ' ') clean.pop_back();
        clean += "...";
    }
    return clean;
}

static void queue_native_notice(int32_t kind, const std::string& title, const std::string& body, float seconds = 5.0f) {
    std::lock_guard<std::mutex> lk(g_notice_mtx);
    if (g_notice_queue.size() >= 12u) g_notice_queue.erase(g_notice_queue.begin());
    g_notice_queue.push_back({kind, sanitize_vise_text(title, 120u), sanitize_vise_text(body, 240u), seconds});
}

static std::string json_escape(std::string_view s) {
    std::string out;
    out.reserve(s.size() + 8);
    for (unsigned char c : s) {
        switch (c) {
        case '"': out += "\\\""; break;
        case '\\': out += "\\\\"; break;
        case '\n': out += "\\n"; break;
        case '\r': out += "\\r"; break;
        case '\t': out += "\\t"; break;
        default:
            if (c < 0x20) { char buf[8]; std::snprintf(buf, sizeof(buf), "\\u%04x", c); out += buf; }
            else out.push_back(static_cast<char>(c));
            break;
        }
    }
    return out;
}

static std::string read_file_str(const fs::path& p) {
    std::ifstream in(p, std::ios::binary);
    if (!in) return {};
    std::ostringstream ss;
    ss << in.rdbuf();
    return ss.str();
}

static bool write_file_atomic(const fs::path& p, const std::string& content) {
    std::error_code ec;
    if (p.has_parent_path()) fs::create_directories(p.parent_path(), ec);
    fs::path tmp = p; tmp += ".tmp";
    {
        std::ofstream out(tmp, std::ios::binary | std::ios::trunc);
        if (!out) return false;
        out.write(content.data(), static_cast<std::streamsize>(content.size()));
        if (!out.good()) return false;
    }
    fs::rename(tmp, p, ec);
    if (ec) {
        std::ofstream out(p, std::ios::binary | std::ios::trunc);
        if (!out) return false;
        out.write(content.data(), static_cast<std::streamsize>(content.size()));
        fs::remove(tmp, ec);
        return out.good();
    }
    return true;
}

static bool json_get_string(std::string_view json, std::string_view key, std::string& out) {
    std::string pat = "\""; pat += key; pat += "\"";
    size_t pos = json.find(pat);
    if (pos == std::string_view::npos) return false;
    pos = json.find(':', pos + pat.size());
    if (pos == std::string_view::npos) return false;
    ++pos;
    while (pos < json.size() && std::isspace(static_cast<unsigned char>(json[pos]))) ++pos;
    if (pos >= json.size()) return false;
    if (json[pos] == '"') {
        ++pos;
        std::string val;
        while (pos < json.size() && json[pos] != '"') {
            if (json[pos] == '\\' && pos + 1 < json.size()) {
                ++pos;
                char esc = json[pos];
                if (esc == 'n') val.push_back('\n');
                else if (esc == 'r') val.push_back('\r');
                else if (esc == 't') val.push_back('\t');
                else val.push_back(esc);
            } else val.push_back(json[pos]);
            ++pos;
        }
        out = val;
        return true;
    }
    size_t end = pos;
    while (end < json.size() && json[end] != ',' && json[end] != '}' && json[end] != ']' &&
           !std::isspace(static_cast<unsigned char>(json[end]))) ++end;
    out = std::string(json.substr(pos, end - pos));
    return !out.empty();
}

static bool str_to_bool(const std::string& s, bool def_val) {
    std::string lo = to_lower(trim(s));
    if (lo == "1" || lo == "true" || lo == "yes" || lo == "on") return true;
    if (lo == "0" || lo == "false" || lo == "no" || lo == "off") return false;
    return def_val;
}

static std::map<std::string, std::string> parse_flat_ini(const fs::path& p) {
    std::map<std::string, std::string> out;
    std::string txt = read_file_str(p);
    std::istringstream iss(txt);
    std::string line;
    while (std::getline(iss, line)) {
        std::string t = trim(line);
        if (t.empty() || t[0] == ';' || t[0] == '#' || t[0] == '[') continue;
        size_t eq = t.find('=');
        if (eq == std::string::npos) continue;
        out[to_lower(trim(std::string_view(t).substr(0, eq)))] = trim(std::string_view(t).substr(eq + 1));
    }
    return out;
}

static bool update_ini_key(const fs::path& p, const std::string& section_header, const std::string& key,
                           const std::string& val, bool spaces_around_eq) {
    std::string txt = read_file_str(p);
    std::vector<std::string> lines;
    {
        std::istringstream iss(txt);
        std::string line;
        while (std::getline(iss, line)) {
            if (!line.empty() && line.back() == '\r') line.pop_back();
            lines.push_back(line);
        }
    }
    std::string key_lo = to_lower(key);
    bool found = false;
    std::string eq = spaces_around_eq ? " = " : "=";
    for (auto& ln : lines) {
        std::string t = trim(ln);
        if (t.empty() || t[0] == ';' || t[0] == '#' || t[0] == '[') continue;
        size_t pos = t.find('=');
        if (pos == std::string::npos) continue;
        if (to_lower(trim(std::string_view(t).substr(0, pos))) == key_lo) {
            ln = key + eq + val;
            found = true;
            break;
        }
    }
    if (!found) {
        if (!section_header.empty()) {
            bool has_sec = false;
            std::string sec_lo = to_lower(section_header);
            for (const auto& ln : lines) { if (to_lower(trim(ln)) == sec_lo) { has_sec = true; break; } }
            if (!has_sec) {
                if (!lines.empty() && !lines.back().empty()) lines.push_back("");
                lines.push_back(section_header);
            }
        }
        lines.push_back(key + eq + val);
    }
    std::ostringstream oss;
    for (const auto& ln : lines) oss << ln << "\r\n";
    return write_file_atomic(p, oss.str());
}

static bool ensure_gameui_api() {
    if (g_gui_ready && g_gui.available) return true;
    HMODULE core = GetModuleHandleW(L"vise_core.dll");
    if (!core) return false;
    auto fn = reinterpret_cast<pfn_vise_core_get_gameui_api>(GetProcAddress(core, "vise_core_get_gameui_api"));
    if (!fn) return false;
    std::memset(&g_gui, 0, sizeof(g_gui));
    if (fn(&g_gui, sizeof(g_gui)) && g_gui.available && g_gui.ctx != nullptr) {
        g_gui_ready = true;
        return true;
    }
    return false;
}

template <typename FieldPtr>
static bool gui_has(FieldPtr field_ptr, size_t field_off) {
    return ensure_gameui_api() && g_gui.size >= field_off + sizeof(FieldPtr) && field_ptr != nullptr;
}

// ---------------------------------------------------------------------------
// Game Window & Win32 Mouse / Scroll Wheel Telemetry
// ---------------------------------------------------------------------------
static BOOL CALLBACK enum_proc_hwnd(HWND hwnd, LPARAM lparam) {
    DWORD pid = 0;
    GetWindowThreadProcessId(hwnd, &pid);
    if (pid != GetCurrentProcessId() || !IsWindowVisible(hwnd)) return TRUE;
    RECT r{};
    if (!GetClientRect(hwnd, &r) || (r.right - r.left) < 400 || (r.bottom - r.top) < 300) return TRUE;
    *reinterpret_cast<HWND*>(lparam) = hwnd;
    return FALSE;
}

static HWND find_game_hwnd() {
    if (g_game_hwnd && IsWindow(g_game_hwnd)) return g_game_hwnd;
    HWND fg = GetForegroundWindow();
    if (fg) {
        DWORD pid = 0;
        GetWindowThreadProcessId(fg, &pid);
        if (pid == GetCurrentProcessId()) {
            RECT r{};
            if (GetClientRect(fg, &r) && (r.right - r.left) >= 400 && (r.bottom - r.top) >= 300) {
                g_game_hwnd = fg;
                return fg;
            }
        }
    }
    HWND found = nullptr;
    EnumWindows(enum_proc_hwnd, reinterpret_cast<LPARAM>(&found));
    if (found) g_game_hwnd = found;
    return g_game_hwnd;
}

static void get_client_dims(int& out_w, int& out_h) {
    HWND hw = find_game_hwnd();
    if (hw) {
        RECT r{};
        if (GetClientRect(hw, &r) && (r.right - r.left) >= 640 && (r.bottom - r.top) >= 480) {
            out_w = r.right - r.left;
            out_h = r.bottom - r.top;
            return;
        }
    }
    out_w = std::max(640, GetSystemMetrics(SM_CXSCREEN));
    out_h = std::max(480, GetSystemMetrics(SM_CYSCREEN));
}

static LRESULT CALLBACK getmsg_mouse_hook(int code, WPARAM wparam, LPARAM lparam) {
    if (code == HC_ACTION && wparam == PM_REMOVE) {
        const bool custom_overlay =
            g_gfx_ui_open.load(std::memory_order_relaxed) ||
            g_ach_ui_open.load(std::memory_order_relaxed) ||
            g_saves_ui_open.load(std::memory_order_relaxed) ||
            g_mods_browser_open.load(std::memory_order_relaxed) ||
            g_bench_ui_open.load(std::memory_order_relaxed);
        const bool want_wheel = custom_overlay ||
            g_mouse_active.load(std::memory_order_relaxed) ||
            g_pause_page_open.load(std::memory_order_relaxed);
        MSG* msg = reinterpret_cast<MSG*>(lparam);
        if (msg) {
            if (want_wheel && msg->message == WM_MOUSEWHEEL) {
                short delta = GET_WHEEL_DELTA_WPARAM(msg->wParam);
                if (delta != 0) g_wheel_accum.fetch_add(delta / WHEEL_DELTA, std::memory_order_relaxed);
            }
            // Swallow keyboard & mouse messages while any VicePlus DX12 overlay is open so
            // Rockstar's underlying Settings (Control Scheme) / Pause screen never mutates!
            // (Our overlays read hardware state via GetAsyncKeyState + XInputGetState directly.)
            if (custom_overlay) {
                switch (msg->message) {
                    case WM_KEYDOWN: case WM_KEYUP: case WM_SYSKEYDOWN: case WM_SYSKEYUP:
                    case WM_CHAR: case WM_DEADCHAR: case WM_INPUT:
                    case WM_LBUTTONDOWN: case WM_LBUTTONUP: case WM_LBUTTONDBLCLK:
                    case WM_RBUTTONDOWN: case WM_RBUTTONUP: case WM_RBUTTONDBLCLK:
                    case WM_MBUTTONDOWN: case WM_MBUTTONUP: case WM_MOUSEWHEEL:
                        msg->message = WM_NULL;
                        break;
                    default: break;
                }
            }
        }
    }
    return CallNextHookEx(g_mouse_hook, code, wparam, lparam);
}

static void ensure_mouse_hook() {
    if (g_mouse_hook) return;
    HWND hw = find_game_hwnd();
    if (!hw) return;
    DWORD tid = GetWindowThreadProcessId(hw, nullptr);
    if (tid == 0) return;
    g_mouse_hook = SetWindowsHookExW(WH_GETMESSAGE, getmsg_mouse_hook, nullptr, tid);
    if (g_mouse_hook) g_game_tid = tid;
}

static void remove_mouse_hook() {
    if (g_mouse_hook) {
        UnhookWindowsHookEx(g_mouse_hook);
        g_mouse_hook = nullptr;
        g_game_tid = 0;
    }
}

// ---------------------------------------------------------------------------
// Native GTA VI In-Engine TxdStore Menu Surface (`GRAPHICS::_DRAW_SCRIPT_SPRITE_WITH_UV`)
// Powers F11 Mod Manager, ALL 9 Dealerships/Brokerages, ALL 6 Hotels, ALL 3 Pet Shops!
// ZERO ImGui calls! Renders inside GTA VI's own engine frame using 2-3 native sprites!
// All Direct2D + DirectWrite rasterization runs asynchronously on a dedicated background
// worker thread so `on_bridge_tick` NEVER stalls or triggers perf hitch warnings!
// ---------------------------------------------------------------------------
struct NativeMenuSurface {
    std::mutex mtx;
    std::condition_variable cv;
    std::thread worker;
    bool worker_started = false;
    bool stop_worker = false;

    bool open = false;
    std::string owner;
    std::string pending_json;
    uint64_t pending_hash = 0;
    uint32_t want_w = 1920, want_h = 1080;

    // Worker-only state
    uint64_t worked_hash = 0;
    uint32_t worked_w = 0, worked_h = 0;

    // Ready rasterized buffers handed from worker -> script thread (fast ~1.2ms upload!)
    bool ready_tiles = false;
    uint64_t ready_hash = 0;
    uint32_t ready_w = 0, ready_h = 0;
    std::vector<uint8_t> ready_left, ready_right;
    uint32_t ready_lw = 0, ready_lh = 0, ready_rw = 0, ready_rh = 0;
    float ready_u0L = 0.0f, ready_u1L = 1.0f, ready_u0R = 0.0f, ready_u1R = 1.0f;
    bool ready_cursor_vis = false;

    bool ready_cur_sprite = false;
    std::vector<uint8_t> ready_cur_px;

    // Script-thread-only GPU texture state
    uint64_t uploaded_hash = 0;
    uint32_t uploaded_w = 0, uploaded_h = 0;
    uint64_t key_L = 0, key_R = 0, key_cur = 0;
    uint32_t hash_L = 0, hash_R = 0, hash_cur = 0;
    float u0_L = 0.0f, u1_L = 1.0f, u0_R = 0.0f, u1_R = 1.0f;
    bool cur_uploaded = false;
    bool cursor_visible = false;
    bool hid_minimap = false;
    float cursor_nx = 0.5f, cursor_ny = 0.5f;
};
static NativeMenuSurface g_menu;

// Shared cache of REAL GTA VI button sprites extracted from `scaleform_platform_xbsx.rpf` (`input_icons.gfx`)
static std::mutex g_native_icons_mtx;
static std::unordered_map<std::string, gta6ui::NativeIconRgba> g_native_icons;
static uint64_t g_native_icons_ver = 0;

static void menu_worker_loop() {
    HRESULT hr_com = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    gta6ui::Gta6Compositor comp;
    comp.set_scripts_dir(g_scripts_dir);
    uint64_t worker_icons_ver = 0;

    {
        std::vector<uint8_t> cpx;
        if (comp.render_cursor_sprite(cpx)) {
            std::lock_guard<std::mutex> lk(g_menu.mtx);
            g_menu.ready_cur_px = std::move(cpx);
            g_menu.ready_cur_sprite = true;
        }
    }

    for (;;) {
        std::string job_json;
        uint64_t job_hash = 0;
        uint32_t job_w = 0, job_h = 0;
        {
            std::unique_lock<std::mutex> lk(g_menu.mtx);
            g_menu.cv.wait(lk, [&]() {
                if (g_menu.stop_worker) return true;
                return g_menu.open && g_menu.pending_hash != 0 &&
                       (g_menu.pending_hash != g_menu.worked_hash ||
                        g_menu.want_w != g_menu.worked_w ||
                        g_menu.want_h != g_menu.worked_h);
            });
            if (g_menu.stop_worker) break;
            job_json = g_menu.pending_json;
            job_hash = g_menu.pending_hash;
            job_w = g_menu.want_w;
            job_h = g_menu.want_h;
            g_menu.worked_hash = job_hash;
            g_menu.worked_w = job_w;
            g_menu.worked_h = job_h;
        }

        {
            std::lock_guard<std::mutex> ilk(g_native_icons_mtx);
            if (g_native_icons_ver != worker_icons_ver && !g_native_icons.empty()) {
                comp.set_native_icons(g_native_icons);
                worker_icons_ver = g_native_icons_ver;
            }
        }

        gta6ui::UiDoc doc;
        if (!gta6ui::parse_ui_doc_json(job_json, doc)) continue;
        doc.cursor_show = false; // cursor drawn as sprite #3 for 0-cost 60+ FPS motion!
        comp.set_scripts_dir(g_scripts_dir);
        std::vector<uint8_t> full;
        if (!comp.render(doc, job_w, job_h, full)) continue;

        std::vector<uint8_t> left_px, right_px;
        uint32_t lw = 0, lh = 0, rw = 0, rh = 0;
        float u0L = 0.0f, u1L = 1.0f, u0R = 0.0f, u1R = 1.0f;
        // 2px overlap gutter across center -> ZERO 1px bilinear seam!
        gta6ui::Gta6Compositor::split_horizontal_half_padded(full, job_w, job_h, false, 2u, left_px, lw, lh, u0L, u1L);
        gta6ui::Gta6Compositor::split_horizontal_half_padded(full, job_w, job_h, true,  2u, right_px, rw, rh, u0R, u1R);

        {
            std::lock_guard<std::mutex> lk(g_menu.mtx);
            if (g_menu.open && g_menu.pending_hash == job_hash) {
                g_menu.ready_left = std::move(left_px);
                g_menu.ready_right = std::move(right_px);
                g_menu.ready_lw = lw; g_menu.ready_lh = lh;
                g_menu.ready_rw = rw; g_menu.ready_rh = rh;
                g_menu.ready_u0L = u0L; g_menu.ready_u1L = u1L;
                g_menu.ready_u0R = u0R; g_menu.ready_u1R = u1R;
                g_menu.ready_hash = job_hash;
                g_menu.ready_w = job_w; g_menu.ready_h = job_h;
                g_menu.ready_cursor_vis = (doc.input_mode == "kbm");
                g_menu.ready_tiles = true;
            }
        }
    }

    comp.shutdown();
    if (SUCCEEDED(hr_com)) CoUninitialize();
}

static void ensure_menu_worker() {
    std::lock_guard<std::mutex> lk(g_menu.mtx);
    if (!g_menu.worker_started) {
        g_menu.stop_worker = false;
        g_menu.worker = std::thread(menu_worker_loop);
        g_menu.worker_started = true;
    }
}

static void stop_menu_worker() {
    std::thread to_join;
    {
        std::lock_guard<std::mutex> lk(g_menu.mtx);
        if (!g_menu.worker_started) return;
        g_menu.stop_worker = true;
        g_menu.worker_started = false;
        to_join = std::move(g_menu.worker);
    }
    g_menu.cv.notify_all();
    if (to_join.joinable()) to_join.join();
}

static void draw_script_sprite(uint64_t dict_key, uint32_t tex_hash,
                               float nx, float ny, float nw, float nh,
                               int a = 255, float u0 = 0.0f, float u1 = 1.0f) {
    if (!g_host || !g_host->invoke_native || dict_key == 0u || tex_hash == 0u) return;
    vise_native_ctx_v1 c{};
    c.size = sizeof(c);
    c.arg_count = 15;
    c.args[0]  = dict_key;
    c.args[1]  = static_cast<uint64_t>(tex_hash);
    c.args[2]  = f32_cell(nx);
    c.args[3]  = f32_cell(ny);
    c.args[4]  = f32_cell(nw);
    c.args[5]  = f32_cell(nh);
    c.args[6]  = f32_cell(0.0f);
    c.args[7]  = 255u;
    c.args[8]  = 255u;
    c.args[9]  = 255u;
    c.args[10] = static_cast<uint64_t>(std::clamp(a, 0, 255));
    c.args[11] = f32_cell(u0);
    c.args[12] = f32_cell(0.0f);
    c.args[13] = f32_cell(u1);
    c.args[14] = f32_cell(1.0f);
    g_host->invoke_native(g_host->ctx, H_DRAW_SCRIPT_SPRITE_UV, &c);
}

static void set_minimap_visible(bool vis) {
    if (!g_host || !g_host->invoke_native) return;
    vise_native_ctx_v1 c{}; c.size = sizeof(c); c.arg_count = 1; c.args[0] = vis ? 1u : 0u;
    g_host->invoke_native(g_host->ctx, H_SET_SHOW_MINIMAP, &c);
}

static void tick_native_menu_surface() {
    if (g_pause_page_open.load(std::memory_order_acquire)) return;

    int cw = 1920, ch = 1080;
    get_client_dims(cw, ch);
    uint32_t comp_h = static_cast<uint32_t>(std::clamp(ch, 540, 1080));
    uint32_t comp_w = static_cast<uint32_t>(std::clamp(static_cast<int>(std::lround(static_cast<double>(comp_h) * cw / std::max(1, ch))), 960, 2556));
    comp_w &= ~1u;

    bool is_open = false;
    bool wake_worker = false;
    std::vector<uint8_t> cur_px, left_px, right_px;
    uint32_t lw = 0, lh = 0, rw = 0, rh = 0;
    float u0L = 0.0f, u1L = 1.0f, u0R = 0.0f, u1R = 1.0f;
    uint64_t rhash = 0;
    uint32_t r_w = 0, r_h = 0;
    bool r_cur_vis = false;

    {
        std::lock_guard<std::mutex> lk(g_menu.mtx);
        is_open = g_menu.open;
        if (!is_open) {
            // Clear stale frame cache on close so switching menus never flashes 1 frame of old menu!
            g_menu.key_L = 0; g_menu.key_R = 0;
            g_menu.uploaded_hash = 0;
            g_menu.worked_hash = 0;
            g_menu.ready_tiles = false;
            g_menu.ready_left.clear();
            g_menu.ready_right.clear();
            if (g_menu.hid_minimap) {
                g_menu.hid_minimap = false;
                set_minimap_visible(true);
            }
            return;
        }
        g_menu.want_w = comp_w;
        g_menu.want_h = comp_h;
        if (g_menu.pending_hash != 0 &&
            (g_menu.pending_hash != g_menu.worked_hash || comp_w != g_menu.worked_w || comp_h != g_menu.worked_h)) {
            wake_worker = true;
        }
        if (!g_menu.cur_uploaded && g_menu.ready_cur_sprite) {
            cur_px = std::move(g_menu.ready_cur_px);
            g_menu.ready_cur_sprite = false;
        }
        if (g_menu.ready_tiles) {
            left_px = std::move(g_menu.ready_left);
            right_px = std::move(g_menu.ready_right);
            lw = g_menu.ready_lw; lh = g_menu.ready_lh;
            rw = g_menu.ready_rw; rh = g_menu.ready_rh;
            u0L = g_menu.ready_u0L; u1L = g_menu.ready_u1L;
            u0R = g_menu.ready_u0R; u1R = g_menu.ready_u1R;
            rhash = g_menu.ready_hash;
            r_w = g_menu.ready_w; r_h = g_menu.ready_h;
            r_cur_vis = g_menu.ready_cursor_vis;
            g_menu.ready_tiles = false;
        }
    }

    ensure_menu_worker();
    if (wake_worker) g_menu.cv.notify_one();

    if (!g_menu.hid_minimap) {
        g_menu.hid_minimap = true;
        set_minimap_visible(false);
    }

    if (!gui_has(g_gui.picture_rgba, offsetof(vise_gameui_api_v1, picture_rgba))) return;

    if (!cur_px.empty() && !g_menu.cur_uploaded) {
        uint64_t ck = 0;
        if (g_gui.picture_rgba(g_gui.ctx, "leonida_ui_cursor", 32, 32, cur_px.data(), cur_px.size(), &ck) == VISE_OK && ck != 0) {
            g_menu.key_cur = ck;
            g_menu.hash_cur = joaat_lower("leonida_ui_cursor");
            g_menu.cur_uploaded = true;
        }
    }

    if (!left_px.empty() && !right_px.empty()) {
        uint64_t kl = 0, kr = 0;
        vise_status_t sl = g_gui.picture_rgba(g_gui.ctx, "leonida_ui_l", lw, lh, left_px.data(), left_px.size(), &kl);
        vise_status_t sr = g_gui.picture_rgba(g_gui.ctx, "leonida_ui_r", rw, rh, right_px.data(), right_px.size(), &kr);
        if (sl == VISE_OK && sr == VISE_OK && kl != 0 && kr != 0) {
            g_menu.key_L = kl;
            g_menu.key_R = kr;
            g_menu.hash_L = joaat_lower("leonida_ui_l");
            g_menu.hash_R = joaat_lower("leonida_ui_r");
            g_menu.u0_L = u0L; g_menu.u1_L = u1L;
            g_menu.u0_R = u0R; g_menu.u1_R = u1R;
            g_menu.uploaded_hash = rhash;
            g_menu.uploaded_w = r_w;
            g_menu.uploaded_h = r_h;
            g_menu.cursor_visible = r_cur_vis;
        }
    }

    if (g_menu.key_L != 0 && g_menu.key_R != 0) {
        if (g_host && g_host->invoke_native) {
            vise_native_ctx_v1 ord{}; ord.size = sizeof(ord); ord.arg_count = 1; ord.args[0] = 4;
            g_host->invoke_native(g_host->ctx, H_SET_GFX_DRAW_ORDER, &ord);
        }
        draw_script_sprite(g_menu.key_L, g_menu.hash_L, 0.25f, 0.50f, 0.50f, 1.00f, 255, g_menu.u0_L, g_menu.u1_L);
        draw_script_sprite(g_menu.key_R, g_menu.hash_R, 0.75f, 0.50f, 0.50f, 1.00f, 255, g_menu.u0_R, g_menu.u1_R);
        if (g_menu.cursor_visible && g_menu.cur_uploaded) {
            float cnw = 32.0f / static_cast<float>(std::max(640, cw));
            float cnh = 32.0f / static_cast<float>(std::max(480, ch));
            draw_script_sprite(g_menu.key_cur, g_menu.hash_cur,
                               g_menu.cursor_nx + cnw * 0.42f, g_menu.cursor_ny + cnh * 0.42f, cnw, cnh, 255);
        }
    }
}

// ---------------------------------------------------------------------------
// Centralized Native GTA VI Focus-On-NPC & Pet Prompt Coordinator
// Uses REAL GTA VI engine prompts (`prompt_show_for` -> `HUD::_UI_PROMPT_*`)!
// ZERO custom focus popups! ZERO dog/NPC overlap! ZERO duplicate "Pet"!
// ---------------------------------------------------------------------------
struct FocusActionSpec {
    std::string label;
    bool enabled = true;
};

struct FocusTargetSpec {
    std::string id;
    uint64_t ent_lo = 0, ent_hi = 0;
    float max_dist = 8.0f;
    float min_dot = 0.84f;
    float z_offset = 0.50f;       // vertical aim center offset above entity/point origin
    bool is_animal = false;       // true for pets
    bool keep_native_pet = false; // true for domestic dogs/cats -> reserve INPUT_CONTEXT_A for native "Pet"!
    bool is_object = false;       // true for 3D Casino tables, slot machines, safes, vault panels, ATMs, etc.
    bool allow_armed = false;     // allow LT focus even when holding a firearm (e.g. heist objects)
    bool has_pos = false;         // optional fixed world coordinates for built-in architectural fixtures
    float fx = 0.0f, fy = 0.0f, fz = 0.0f;
    std::vector<FocusActionSpec> actions;
};

struct ActiveNativePrompt {
    uint32_t id = 0;
    int slot_idx = 0; // 1-based action slot index
    uint32_t action = 0;
    std::string label;
};

struct FocusCoordinator {
    std::mutex mtx;
    std::unordered_map<std::string, FocusTargetSpec> targets;
    std::unordered_map<std::string, bool> suppressors;
    std::string active_id;
    uint64_t active_sig = 0;
    std::vector<ActiveNativePrompt> prompts;
    uint64_t cooldown_until_ms = 0;
    // Track pets we temporarily blocked from interaction while player focuses a human NPC
    std::vector<std::pair<uint64_t, uint64_t>> blocked_pets;
};
static FocusCoordinator g_focus;

static bool native_ent_exists(uint64_t lo, uint64_t hi) {
    if (!g_host || !g_host->invoke_native || (lo == 0 && hi == 0)) return false;
    vise_native_ctx_v1 c{}; c.size = sizeof(c); c.arg_count = 2; c.args[0] = lo; c.args[1] = hi;
    return g_host->invoke_native(g_host->ctx, H_DOES_ENTITY_EXIST, &c) == VISE_OK && c.return_count > 0 && (c.returns[0] & 0xFFu) != 0;
}

static bool native_ent_coords(uint64_t lo, uint64_t hi, float& x, float& y, float& z) {
    if (!g_host || !g_host->invoke_native) return false;
    vise_native_ctx_v1 c{}; c.size = sizeof(c); c.arg_count = 3; c.args[0] = lo; c.args[1] = hi; c.args[2] = 1;
    if (g_host->invoke_native(g_host->ctx, H_GET_ENTITY_COORDS, &c) != VISE_OK || c.return_count < 2) return false;
    x = cell_f32(c.returns[0]);
    y = cell_f32(c.returns[0] >> 32);
    z = cell_f32(c.returns[1]);
    return std::isfinite(x) && std::isfinite(y) && std::isfinite(z);
}

static bool native_player_ped(uint64_t& lo, uint64_t& hi) {
    if (!g_host || !g_host->invoke_native) return false;
    vise_native_ctx_v1 c{}; c.size = sizeof(c); c.arg_count = 0;
    if (g_host->invoke_native(g_host->ctx, H_PLAYER_PED_ID, &c) != VISE_OK || c.return_count < 2) return false;
    lo = c.returns[0]; hi = c.returns[1];
    return (lo != 0 || hi != 0);
}

static bool native_ctrl_pressed(uint32_t hash) {
    if (!g_host || !g_host->invoke_native) return false;
    vise_native_ctx_v1 c{}; c.size = sizeof(c); c.arg_count = 2; c.args[0] = 0; c.args[1] = hash;
    return g_host->invoke_native(g_host->ctx, H_IS_CTRL_PRESSED, &c) == VISE_OK && c.return_count > 0 && (c.returns[0] & 0xFFu) != 0;
}

static void native_set_block_ent_interact(uint64_t lo, uint64_t hi, bool block) {
    if (!g_host || !g_host->invoke_native || (lo == 0 && hi == 0)) return;
    vise_native_ctx_v1 c{}; c.size = sizeof(c); c.arg_count = 4;
    c.args[0] = 0; c.args[1] = lo; c.args[2] = hi; c.args[3] = block ? 1u : 0u;
    g_host->invoke_native(g_host->ctx, H_SET_BLOCK_ENT_INTER, &c);
}

static void focus_restore_blocked_pets() {
    for (const auto& ep : g_focus.blocked_pets) {
        if (native_ent_exists(ep.first, ep.second)) {
            native_set_block_ent_interact(ep.first, ep.second, false);
        }
    }
    g_focus.blocked_pets.clear();
}

static void focus_hide_all_prompts() {
    if (gui_has(g_gui.prompt_hide, offsetof(vise_gameui_api_v1, prompt_hide))) {
        for (const auto& pr : g_focus.prompts) {
            if (pr.id != 0) g_gui.prompt_hide(g_gui.ctx, pr.id);
        }
    }
    g_focus.prompts.clear();
    g_focus.active_id.clear();
    g_focus.active_sig = 0;
    focus_restore_blocked_pets();
}

static bool is_any_native_settings_page_open(); // forward declaration

// UI-06: Single authoritative predicate for ANY active ViceFix overlay or native settings page
static bool is_any_vicefix_overlay_open() {
    return g_gfx_ui_open.load(std::memory_order_acquire) ||
           g_ach_ui_open.load(std::memory_order_acquire) ||
           g_bench_ui_open.load(std::memory_order_acquire) ||
           g_saves_ui_open.load(std::memory_order_acquire) ||
           g_mods_browser_open.load(std::memory_order_acquire) ||
           g_pause_page_open.load(std::memory_order_acquire) ||
           is_any_native_settings_page_open();
}

// UI-09: Live DualSense HID VID 0x054C detector + `g_gfx_ui.ctrl.prompts` / Hub `glyph_override` resolver
static bool probe_dualsense_hid() {
    uint64_t now = GetTickCount64();
    if (g_last_dualsense_probe_ms != 0 && (now - g_last_dualsense_probe_ms) < 5000u) {
        return g_dualsense_hid_connected;
    }
    g_last_dualsense_probe_ms = now;
    bool found = false;
    GUID hid_guid{};
    HidD_GetHidGuid(&hid_guid);
    HDEVINFO hdi = SetupDiGetClassDevsW(&hid_guid, nullptr, nullptr, DIGCF_PRESENT | DIGCF_DEVICEINTERFACE);
    if (hdi != INVALID_HANDLE_VALUE) {
        SP_DEVICE_INTERFACE_DATA did{};
        did.cbSize = sizeof(did);
        for (DWORD idx = 0; SetupDiEnumDeviceInterfaces(hdi, nullptr, &hid_guid, idx, &did); ++idx) {
            DWORD req = 0;
            SetupDiGetDeviceInterfaceDetailW(hdi, &did, nullptr, 0, &req, nullptr);
            if (req == 0 || req > 4096) continue;
            std::vector<uint8_t> buf(req);
            auto* det = reinterpret_cast<SP_DEVICE_INTERFACE_DETAIL_DATA_W*>(buf.data());
            det->cbSize = sizeof(SP_DEVICE_INTERFACE_DETAIL_DATA_W);
            if (SetupDiGetDeviceInterfaceDetailW(hdi, &did, det, req, nullptr, nullptr)) {
                std::wstring path(det->DevicePath);
                for (auto& ch : path) ch = static_cast<wchar_t>(towlower(ch));
                // Sony Interactive Entertainment (VID_054C): DualSense (0CE6), DualSense Edge (0DF2), DualShock 4 (05C4/09CC)
                if (path.find(L"vid_054c&pid_0ce6") != std::wstring::npos ||
                    path.find(L"vid_054c&pid_0df2") != std::wstring::npos ||
                    path.find(L"vid_054c&pid_09cc") != std::wstring::npos ||
                    path.find(L"vid_054c&pid_05c4") != std::wstring::npos) {
                    found = true;
                    break;
                }
            }
        }
        SetupDiDestroyDeviceInfoList(hdi);
    }
    g_dualsense_hid_connected = found;
    return found;
}

static std::string resolve_input_mode(bool using_pad) {
    std::string pref = to_lower(g_gfx_ui.ctrl.prompts);
    if (pref.empty() || pref == "auto") pref = to_lower(g_glyph_override_ini);
    if (pref == "ps5" || pref == "ps" || pref == "dualsense") return "ps";
    if (pref == "xbox") return "xbox";
    if (pref == "kbm") return "kbm";
    if (!using_pad) return "kbm";
    return probe_dualsense_hid() ? "ps" : "xbox";
}

// UI-37: Live GTA VI 1.0.2.1 multiplayer session probe (detects real remote players or tutorial session)
static bool detect_active_mp_session_native() {
    if (!g_host || !g_host->invoke_native) return false;
    {
        vise_native_ctx_v1 c{}; c.size = sizeof(c); c.arg_count = 0;
        if (g_host->invoke_native(g_host->ctx, H_NET_IS_TUTORIAL_SESS, &c) == VISE_OK &&
            c.return_count > 0 && (c.returns[0] & 0xFFu) != 0) {
            return true;
        }
    }
    int active_remote = 0;
    for (uint32_t slot = 1; slot < 32; ++slot) {
        vise_native_ctx_v1 c{}; c.size = sizeof(c); c.arg_count = 1; c.args[0] = slot;
        if (g_host->invoke_native(g_host->ctx, H_NET_IS_PLAYER_ACTIVE, &c) == VISE_OK &&
            c.return_count > 0 && (c.returns[0] & 0xFFu) != 0) {
            ++active_remote;
            if (active_remote >= 1) return true;
        }
    }
    return false;
}

// Detect whether `rvcamp.dll` / `rvcamp.asi` is loaded in process (for world RV Camp coexistence!)
static bool detect_rvcamp_module_loaded() {
    if (GetModuleHandleW(L"rvcamp.dll") || GetModuleHandleW(L"rvcamp.asi") ||
        GetModuleHandleW(L"RVCamp.dll") || GetModuleHandleW(L"RVCamp.asi")) {
        return true;
    }
    std::error_code ec;
    if (!g_native_mods_dir.empty() && fs::is_regular_file(g_native_mods_dir / "rvcamp.dll", ec)) return true;
    if (!g_plugins_dir.empty() && fs::is_regular_file(g_plugins_dir / "rvcamp.asi", ec)) return true;
    return false;
}

static void tick_focus_coordinator() {
    if (!g_host || !g_host->invoke_native) return;

    bool suppressed = is_any_vicefix_overlay_open() ||
                      g_casino_ui_open.load(std::memory_order_acquire) ||
                      g_menu.open;
    uint64_t now_ms = GetTickCount64();
    if (!suppressed) {
        std::lock_guard<std::mutex> ulk(g_ui_lock.mtx);
        if (!g_ui_lock.holders.empty() || now_ms < g_ui_lock.release_grace_until_ms) {
            suppressed = true;
        }
    }
    std::vector<FocusTargetSpec> snap;
    {
        std::lock_guard<std::mutex> lk(g_focus.mtx);
        if (!suppressed) {
            for (const auto& kv : g_focus.suppressors) { if (kv.second) { suppressed = true; break; } }
        }
        if (!suppressed) {
            snap.reserve(g_focus.targets.size());
            for (const auto& kv : g_focus.targets) {
                const auto& target = kv.second;
                // A depleted safe or closed cashier must never win a native
                // lock over its cash. Only consider slots we can display.
                const size_t limit = std::min<size_t>(target.keep_native_pet ? 1 : 4, target.actions.size());
                if (std::any_of(target.actions.begin(), target.actions.begin() + limit,
                                [](const FocusActionSpec& action) { return action.enabled && !action.label.empty(); })) {
                    snap.push_back(target);
                }
            }
        }
    }

    if (suppressed || snap.empty() || now_ms < g_focus.cooldown_until_ms) {
        if (!g_focus.prompts.empty()) focus_hide_all_prompts();
        return;
    }

    // Check player on-foot & not paused / not on phone
    uint64_t me_lo = 0, me_hi = 0;
    if (!native_player_ped(me_lo, me_hi) || !native_ent_exists(me_lo, me_hi)) {
        if (!g_focus.prompts.empty()) focus_hide_all_prompts();
        return;
    }
    {
        vise_native_ctx_v1 c{}; c.size = sizeof(c); c.arg_count = 3; c.args[0] = me_lo; c.args[1] = me_hi; c.args[2] = 0;
        if (g_host->invoke_native(g_host->ctx, H_IS_PED_IN_ANY_VEH, &c) == VISE_OK && c.return_count > 0 && (c.returns[0] & 0xFFu) != 0) {
            if (!g_focus.prompts.empty()) focus_hide_all_prompts();
            return;
        }
        vise_native_ctx_v1 cp{}; cp.size = sizeof(cp); cp.arg_count = 0;
        if (g_host->invoke_native(g_host->ctx, H_GET_PAUSE_FLAGS, &cp) == VISE_OK && cp.return_count > 0 && (cp.returns[0] & 0xFFFFFFFFu) != 0) {
            if (!g_focus.prompts.empty()) focus_hide_all_prompts();
            return;
        }
        vise_native_ctx_v1 cph{}; cph.size = sizeof(cph); cph.arg_count = 2; cph.args[0] = me_lo; cph.args[1] = me_hi;
        if (g_host->invoke_native(g_host->ctx, H_IS_PHONE_ACTIVE, &cph) == VISE_OK && cph.return_count > 0 && (cph.returns[0] & 0xFFu) != 0) {
            if (!g_focus.prompts.empty()) focus_hide_all_prompts();
            return;
        }
        vise_native_ctx_v1 cpt{}; cpt.size = sizeof(cpt); cpt.arg_count = 2; cpt.args[0] = me_lo; cpt.args[1] = me_hi;
        if (g_host->invoke_native(g_host->ctx, H_IS_PHONE_TASK, &cpt) == VISE_OK && cpt.return_count > 0 && (cpt.returns[0] & 0xFFu) != 0) {
            if (!g_focus.prompts.empty()) focus_hide_all_prompts();
            return;
        }
    }

    // Detect Focus input (LT / L2 / RMB / native interactive focusing)
    bool pad_lt = false;
    if (g_xinput_get_state) {
        XINPUT_STATE xs{};
        if (g_xinput_get_state(0, &xs) == ERROR_SUCCESS && xs.Gamepad.bLeftTrigger > 80) pad_lt = true;
    }
    HWND hw = find_game_hwnd();
    bool fg = (!hw) || (GetForegroundWindow() == hw);
    bool kbm_rmb = fg && ((GetAsyncKeyState(VK_RBUTTON) & 0x8000) != 0);
    bool lock_ctrl = native_ctrl_pressed(ACT_LOCK_ON) || native_ctrl_pressed(ACT_AIM);
    bool nat_focus = false;
    {
        vise_native_ctx_v1 cf{}; cf.size = sizeof(cf); cf.arg_count = 1; cf.args[0] = 0;
        if (g_host->invoke_native(g_host->ctx, H_IS_FOCUSING, &cf) == VISE_OK && cf.return_count > 0)
            nat_focus = (cf.returns[0] & 0xFFu) != 0;
    }
    bool lab_focus = (g_lab.virtual_focus_until_ms.load(std::memory_order_relaxed) > now_ms);
    if (!pad_lt && !kbm_rmb && !lock_ctrl && !nat_focus && !lab_focus) {
        if (!g_focus.prompts.empty()) focus_hide_all_prompts();
        return;
    }

    // Check whether player has a drawn firearm (heist objects with allow_armed can still focus!)
    bool player_armed = false;
    if (!nat_focus) {
        vise_native_ctx_v1 cw{}; cw.size = sizeof(cw); cw.arg_count = 3; cw.args[0] = me_lo; cw.args[1] = me_hi; cw.args[2] = 0;
        if (g_host->invoke_native(g_host->ctx, H_GET_CUR_WEAP_ENT, &cw) == VISE_OK && cw.return_count >= 2 &&
            native_ent_exists(cw.returns[0], cw.returns[1])) {
            player_armed = true;
        }
    }

    float px = 0, py = 0, pz = 0;
    if (!native_ent_coords(me_lo, me_hi, px, py, pz)) {
        if (!g_focus.prompts.empty()) focus_hide_all_prompts();
        return;
    }

    auto resolve_pos = [&](const FocusTargetSpec& t, float& out_x, float& out_y, float& out_z) -> bool {
        if ((t.ent_lo || t.ent_hi) && native_ent_exists(t.ent_lo, t.ent_hi) &&
            native_ent_coords(t.ent_lo, t.ent_hi, out_x, out_y, out_z)) {
            return true;
        }
        if (t.has_pos) {
            out_x = t.fx; out_y = t.fy; out_z = t.fz;
            return true;
        }
        return false;
    };

    // Priority 1..4: Query GTA VI's real native focus/target/prompt/interaction entities
    struct EntPair { uint64_t lo, hi; };
    std::vector<EntPair> native_hits;
    {
        alignas(16) uint64_t out_h[2] = {0, 0};
        vise_native_ctx_v1 c{}; c.size = sizeof(c); c.arg_count = 2; c.args[0] = 0; c.args[1] = reinterpret_cast<uint64_t>(out_h);
        if (g_host->invoke_native(g_host->ctx, H_GET_FOCUS_ENTITY, &c) == VISE_OK && c.return_count > 0 && (c.returns[0] & 0xFFu) != 0)
            if (out_h[0] || out_h[1]) native_hits.push_back({out_h[0], out_h[1]});

        out_h[0] = out_h[1] = 0;
        vise_native_ctx_v1 ct{}; ct.size = sizeof(ct); ct.arg_count = 2; ct.args[0] = 0; ct.args[1] = reinterpret_cast<uint64_t>(out_h);
        if (g_host->invoke_native(g_host->ctx, H_GET_PLAYER_TARGET, &ct) == VISE_OK && ct.return_count > 0 && (ct.returns[0] & 0xFFu) != 0)
            if (out_h[0] || out_h[1]) native_hits.push_back({out_h[0], out_h[1]});

        vise_native_ctx_v1 c2{}; c2.size = sizeof(c2); c2.arg_count = 0;
        if (g_host->invoke_native(g_host->ctx, H_GET_PROMPT_TARGET_ENT, &c2) == VISE_OK && c2.return_count >= 2)
            if (c2.returns[0] || c2.returns[1]) native_hits.push_back({c2.returns[0], c2.returns[1]});

        out_h[0] = out_h[1] = 0;
        vise_native_ctx_v1 c3{}; c3.size = sizeof(c3); c3.arg_count = 4;
        c3.args[0] = 0; c3.args[1] = reinterpret_cast<uint64_t>(out_h); c3.args[2] = 1; c3.args[3] = 1;
        if (g_host->invoke_native(g_host->ctx, H_GET_INTERACT_TARGET, &c3) == VISE_OK && c3.return_count > 0 && (c3.returns[0] & 0xFFu) != 0)
            if (out_h[0] || out_h[1]) native_hits.push_back({out_h[0], out_h[1]});
    }

    const FocusTargetSpec* winner = nullptr;
    for (const auto& nh : native_hits) {
        for (const auto& t : snap) {
            if (player_armed && !t.allow_armed) continue;
            if ((t.ent_lo || t.ent_hi) && t.ent_lo == nh.lo && t.ent_hi == nh.hi) {
                float ex = 0, ey = 0, ez = 0;
                if (resolve_pos(t, ex, ey, ez)) {
                    float d = std::sqrt((ex - px)*(ex - px) + (ey - py)*(ey - py) + (ez - pz)*(ez - pz));
                    if (d <= t.max_dist) { winner = &t; break; }
                }
            }
        }
        if (winner) break;
    }

    // Priority 4: Tight camera look-cone fallback (works seamlessly on all 3D Casino tables, machines, safes & NPCs!)
    if (!winner) {
        float cx = 0, cy = 0, cz = 0, rx = 0, rz = 0;
        bool cam_ok = false;
        {
            vise_native_ctx_v1 c1{}; c1.size = sizeof(c1); c1.arg_count = 0;
            vise_native_ctx_v1 c2{}; c2.size = sizeof(c2); c2.arg_count = 1; c2.args[0] = 2;
            if (g_host->invoke_native(g_host->ctx, H_GET_CAM_COORD, &c1) == VISE_OK && c1.return_count >= 2 &&
                g_host->invoke_native(g_host->ctx, H_GET_CAM_ROT, &c2) == VISE_OK && c2.return_count >= 2) {
                cx = cell_f32(c1.returns[0]); cy = cell_f32(c1.returns[0] >> 32); cz = cell_f32(c1.returns[1]);
                rx = cell_f32(c2.returns[0]); rz = cell_f32(c2.returns[1]);
                cam_ok = std::isfinite(cx) && std::isfinite(rx) && std::isfinite(rz);
            }
        }
        if (cam_ok) {
            float fx = -std::sin(rz) * std::cos(rx);
            float fy =  std::cos(rz) * std::cos(rx);
            float fz =  std::sin(rx);
            float best_score = 0.0f;
            for (const auto& t : snap) {
                if (player_armed && !t.allow_armed) continue;
                float ex = 0, ey = 0, ez = 0;
                if (!resolve_pos(t, ex, ey, ez)) continue;
                float pdist = std::sqrt((ex - px)*(ex - px) + (ey - py)*(ey - py) + (ez - pz)*(ez - pz));
                if (pdist > t.max_dist) continue;
                float z_off = t.z_offset;
                float dx = ex - cx, dy = ey - cy, dz = (ez + z_off) - cz;
                float clen = std::sqrt(dx*dx + dy*dy + dz*dz);
                if (clen > 0.20f) {
                    float dot = (dx*fx + dy*fy + dz*fz) / clen;
                    float score = dot - (pdist / std::max(1.0f, t.max_dist)) * 0.05f + (t.is_animal ? 0.0f : 0.015f);
                    if (dot >= t.min_dot && score > best_score) {
                        best_score = score;
                        winner = &t;
                    }
                }
            }
        }
    }

    if (!winner || winner->actions.empty()) {
        if (!g_focus.prompts.empty()) focus_hide_all_prompts();
        return;
    }

    // Natural eye contact while focused on living NPCs / pets (skip for 3D inanimate objects!)
    if (!winner->is_object && (winner->ent_lo || winner->ent_hi) && native_ent_exists(winner->ent_lo, winner->ent_hi)) {
        vise_native_ctx_v1 lk{}; lk.size = sizeof(lk); lk.arg_count = 8;
        lk.args[0] = winner->ent_lo; lk.args[1] = winner->ent_hi;
        lk.args[2] = me_lo; lk.args[3] = me_hi;
        lk.args[4] = 800; lk.args[5] = 0; lk.args[6] = 2; lk.args[7] = 0;
        g_host->invoke_native(g_host->ctx, H_TASK_LOOK_AT_ENTITY, &lk);
    }

    // CRITICAL OVERLAP PREVENTION: When focusing a human service NPC, block EVERY registered pet
    // from emitting native proximity dog prompts until focus releases!
    auto block_all_pets = [&]() {
        for (const auto& t : snap) {
            if (!t.is_animal || !native_ent_exists(t.ent_lo, t.ent_hi)) continue;
            bool already = false;
            for (const auto& ep : g_focus.blocked_pets) {
                if (ep.first == t.ent_lo && ep.second == t.ent_hi) { already = true; break; }
            }
            if (!already) {
                native_set_block_ent_interact(t.ent_lo, t.ent_hi, true);
                g_focus.blocked_pets.push_back({t.ent_lo, t.ent_hi});
            }
        }
    };
    if (!winner->is_animal) {
        block_all_pets();
    } else if (!g_focus.blocked_pets.empty()) {
        focus_restore_blocked_pets();
    }

    // Compute signature of desired native prompt stack so we only recreate when target or labels change
    std::string sig_str = winner->id + (winner->keep_native_pet ? "|1" : "|0");
    for (const auto& a : winner->actions) sig_str += "|" + a.label + (a.enabled ? ":1" : ":0");
    uint64_t want_sig = fnv1a_64(sig_str);

    // Verify existing prompts are still valid in the engine prompt manager
    bool need_rebuild = (g_focus.active_id != winner->id || g_focus.active_sig != want_sig || g_focus.prompts.empty());
    if (!need_rebuild && gui_has(g_gui.prompt_shown, offsetof(vise_gameui_api_v1, prompt_shown))) {
        for (const auto& pr : g_focus.prompts) {
            int32_t shown = 0;
            if (g_gui.prompt_shown(g_gui.ctx, pr.id, &shown) != VISE_OK || shown == 0) {
                need_rebuild = true;
                break;
            }
        }
    }

    if (need_rebuild) {
        focus_hide_all_prompts();
        // Re-apply pet block if human NPC
        if (!winner->is_animal) {
            for (const auto& t : snap) {
                if (t.is_animal && native_ent_exists(t.ent_lo, t.ent_hi)) {
                    native_set_block_ent_interact(t.ent_lo, t.ent_hi, true);
                    g_focus.blocked_pets.push_back({t.ent_lo, t.ent_hi});
                }
            }
        }
        if (!gui_has(g_gui.prompt_show_for, offsetof(vise_gameui_api_v1, prompt_show_for))) return;

        // Domestic dogs/cats preserve ALL built-in GTA VI dog slots (Space=Praise, E=Pet, F=Scold)!
        // Bind our unique Companion Menu / Bring With Me action strictly on B (Ctrl) -> ZERO collision at EVERY distance!
        const uint32_t slots_full[4] = { ACT_CTX_A, ACT_CTX_X, ACT_CTX_Y, ACT_CTX_B };
        const uint32_t slots_pet[1]  = { ACT_CTX_B };
        const uint32_t* slot_acts = winner->keep_native_pet ? slots_pet : slots_full;
        const size_t max_slots = winner->keep_native_pet ? 1u : 4u;

        for (size_t i = 0; i < std::min(max_slots, winner->actions.size()); ++i) {
            const auto& a = winner->actions[i];
            if (!a.enabled || a.label.empty()) continue;
            uint32_t pid = 0;
            if (g_gui.prompt_show_for(g_gui.ctx, a.label.c_str(), slot_acts[i], &pid) == VISE_OK && pid != 0) {
                g_focus.prompts.push_back({pid, static_cast<int>(i + 1), slot_acts[i], a.label});
            }
        }
        g_focus.active_id = winner->id;
        g_focus.active_sig = want_sig;
    }

    // Block melee/attack/jump while focused so tapping a prompt never punches the NPC
    static constexpr uint32_t BLOCK_ACTS[] = { 0x07CE1E61u, 0xB2F377E8u, 0xD9D0E1C0u, 0xCEFD9220u };
    for (uint32_t ba : BLOCK_ACTS) {
        vise_native_ctx_v1 cd{}; cd.size = sizeof(cd); cd.arg_count = 3;
        cd.args[0] = 0; cd.args[1] = ba; cd.args[2] = 0;
        g_host->invoke_native(g_host->ctx, H_DISABLE_CTRL_ACTION, &cd);
    }

    // Poll native GTA VI prompt presses directly from GTA VI's prompt manager!
    if (gui_has(g_gui.prompt_pressed, offsetof(vise_gameui_api_v1, prompt_pressed))) {
        for (const auto& pr : g_focus.prompts) {
            int32_t pressed = 0;
            if (g_gui.prompt_pressed(g_gui.ctx, pr.id, &pressed) == VISE_OK && pressed != 0) {
                std::string tid = g_focus.active_id;
                int slot = pr.slot_idx;
                focus_hide_all_prompts();
                g_focus.cooldown_until_ms = now_ms + 320;
                if (g_host && g_host->emit_event) {
                    char ev[256];
                    std::snprintf(ev, sizeof(ev), "{\"id\":\"%s\",\"slot\":%d}", json_escape(tid).c_str(), slot);
                    g_host->emit_event(g_host->ctx, sv("leonida_focus:pressed"), sv(ev), VISE_EVENT_EMIT_NONE);
                }
                return;
            }
        }
    }
}

// ---------------------------------------------------------------------------
// Native GTA VI In-Game Ambient Speech Engine (1.0.2.1 Verified + Fallback)
// ---------------------------------------------------------------------------
struct PendingNativeSpeech {
    bool active = false;
    uint32_t req_id = 0;
    uint64_t ped_lo = 0, ped_hi = 0;
    std::vector<uint32_t> ctxs;
    size_t ctx_idx = 0;
    int phase = 0;
    int wait_ticks = 0;
};
static std::mutex g_speech_mtx;
static PendingNativeSpeech g_speech_job;

static bool is_build_1021(uintptr_t& out_base) {
    out_base = 0;
    if (!g_host || !g_host->target_image) return false;
    vise_target_image_info_v1 ti{}; ti.size = sizeof(ti);
    if (g_host->target_image(g_host->ctx, &ti) != VISE_OK) return false;
    if (ti.coff_timestamp == 0x6AF783D4u && ti.base_address >= 0x10000u) {
        out_base = static_cast<uintptr_t>(ti.base_address);
        return true;
    }
    return false;
}

static bool seh_play_ambient_speech_1021(uintptr_t base, uint64_t ped_lo, uint64_t ped_hi, uint32_t ctx_hash) {
    alignas(16) uint64_t ped_guid[2] = { ped_lo, ped_hi };
    alignas(16) uint8_t req[0x1E0]{};
    __try {
        auto fn_resolve = reinterpret_cast<void* (__fastcall*)(const void*)>(base + 0x0526E340u);
        auto fn_init    = reinterpret_cast<void (__fastcall*)(void*)>(base + 0x007D1E30u);
        auto fn_params  = reinterpret_cast<void (__fastcall*)(void*, uint32_t)>(base + 0x02A9E610u);
        auto fn_play    = reinterpret_cast<uint64_t (__fastcall*)(void*, void*)>(base + 0x01799750u);
        auto fn_clean   = reinterpret_cast<void (__fastcall*)(void*)>(base + 0x003C9020u);
        auto fn_free    = reinterpret_cast<void (__fastcall*)(void*)>(base + 0x04D9C130u);

        void* cped = fn_resolve(ped_guid);
        if (reinterpret_cast<uintptr_t>(cped) < 0x10000u) return false;
        fn_init(req);
        fn_params(req, 0xF85DD899u);
        *reinterpret_cast<uint32_t*>(req + 0x130) = ctx_hash;
        *reinterpret_cast<int32_t*>(req + 0x154) = -1;
        uint64_t h = fn_play(cped, req);
        fn_clean(req + 0x120);
        uint16_t flag_e2 = *reinterpret_cast<uint16_t*>(req + 0xE2);
        uint64_t ptr_d8  = *reinterpret_cast<uint64_t*>(req + 0xD8);
        if (flag_e2 != 0 && ptr_d8 > 0x10000u) fn_free(reinterpret_cast<void*>(ptr_d8));
        return h != 0;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

static bool invoke_script_native_speech_fallback(uint64_t ped_lo, uint64_t ped_hi, uint32_t ctx_hash) {
    if (!g_host || !g_host->invoke_native) return false;
    alignas(16) uint64_t cells[9] = {
        0ULL, 0ULL, static_cast<uint64_t>(ctx_hash), 0xA7D938A5FFFFFFFFULL,
        0x0000000400000000ULL, 2ULL, 0ULL, 0ULL, 0x0001010100000002ULL
    };
    vise_native_ctx_v1 c{}; c.size = sizeof(c); c.arg_count = 3;
    c.args[0] = ped_lo; c.args[1] = ped_hi; c.args[2] = reinterpret_cast<uint64_t>(&cells[0]);
    if (g_host->invoke_native(g_host->ctx, 0xD72BDB9D71FB0122ULL, &c) != VISE_OK) return false;
    return c.return_count > 0 && c.returns[0] != 0;
}

static bool query_ped_ambient_speech_playing(uint64_t ped_lo, uint64_t ped_hi, uint32_t& out_ctx) {
    out_ctx = 0;
    if (!g_host || !g_host->invoke_native) return false;
    vise_native_ctx_v1 c1{}; c1.size = sizeof(c1); c1.arg_count = 2; c1.args[0] = ped_lo; c1.args[1] = ped_hi;
    if (g_host->invoke_native(g_host->ctx, 0x56C92433B5671DD7ULL, &c1) == VISE_OK && c1.return_count > 0) {
        out_ctx = static_cast<uint32_t>(c1.returns[0] & 0xFFFFFFFFu);
        if (out_ctx != 0) return true;
    }
    vise_native_ctx_v1 c2{}; c2.size = sizeof(c2); c2.arg_count = 2; c2.args[0] = ped_lo; c2.args[1] = ped_hi;
    if (g_host->invoke_native(g_host->ctx, 0x66F840526F8D374BULL, &c2) == VISE_OK && c2.return_count > 0) {
        return (c2.returns[0] & 0xFFu) != 0;
    }
    return false;
}

static void stop_ped_ambient_speech_native(uint64_t ped_lo, uint64_t ped_hi) {
    if (!g_host || !g_host->invoke_native) return;
    vise_native_ctx_v1 c{}; c.size = sizeof(c); c.arg_count = 2; c.args[0] = ped_lo; c.args[1] = ped_hi;
    g_host->invoke_native(g_host->ctx, 0x90F124F047413F35ULL, &c);
}

static void emit_speech_result(uint32_t req_id, bool played, uint32_t ctx_hash) {
    if (!g_host || !g_host->emit_event) return;
    char buf[160];
    std::snprintf(buf, sizeof(buf), "{\"req_id\":%u,\"played\":%s,\"ctx\":\"0x%08X\"}",
                  req_id, played ? "true" : "false", ctx_hash);
    g_host->emit_event(g_host->ctx, sv("modmgr:speech_result"), sv(buf), VISE_EVENT_EMIT_NONE);
}

static void tick_native_speech_queue() {
    PendingNativeSpeech job;
    {
        std::lock_guard<std::mutex> lk(g_speech_mtx);
        if (!g_speech_job.active) return;
        job = g_speech_job;
    }
    if (job.ctx_idx >= job.ctxs.size()) {
        std::lock_guard<std::mutex> lk(g_speech_mtx);
        g_speech_job.active = false;
        emit_speech_result(job.req_id, false, 0);
        return;
    }
    if (job.phase == 0) {
        if (job.ctx_idx == 0) stop_ped_ambient_speech_native(job.ped_lo, job.ped_hi);
        uint32_t ctx = job.ctxs[job.ctx_idx];
        uintptr_t base = 0;
        bool submitted = is_build_1021(base)
            ? seh_play_ambient_speech_1021(base, job.ped_lo, job.ped_hi, ctx)
            : invoke_script_native_speech_fallback(job.ped_lo, job.ped_hi, ctx);
        std::lock_guard<std::mutex> lk(g_speech_mtx);
        if (g_speech_job.active && g_speech_job.req_id == job.req_id) {
            if (submitted) { g_speech_job.phase = 1; g_speech_job.wait_ticks = 5; }
            else { g_speech_job.ctx_idx++; g_speech_job.phase = 0; }
        }
    } else {
        uint32_t live_ctx = 0;
        if (query_ped_ambient_speech_playing(job.ped_lo, job.ped_hi, live_ctx)) {
            { std::lock_guard<std::mutex> lk(g_speech_mtx); if (g_speech_job.req_id == job.req_id) g_speech_job.active = false; }
            emit_speech_result(job.req_id, true, live_ctx ? live_ctx : job.ctxs[job.ctx_idx]);
            return;
        }
        std::lock_guard<std::mutex> lk(g_speech_mtx);
        if (g_speech_job.active && g_speech_job.req_id == job.req_id) {
            if (--g_speech_job.wait_ticks <= 0) { g_speech_job.ctx_idx++; g_speech_job.phase = 0; }
        }
    }
}

static void seh_reset_idle_cam_timer_1021(uintptr_t base) {
    __try {
        // Binary-verified GTA VI 1.0.2.1 (0x14044F2DF):
        //   camGameplayDirector* gp = (base + 0x05073C10)();
        //   elapsed_ms = *(uint32_t*)(base + 0x0A958358) - *(uint32_t*)(gp + 0xA74);
        // Keeping gp->m_LastUserInputTimeMs (+0xA74) synchronized with fwTimer::sm_timeInMilliseconds
        // permanently prevents GTA VI's 30s Idle Camera from ever taking over on foot or in vehicles!
        auto fn_gp = reinterpret_cast<void* (__fastcall*)()>(base + 0x05073C10u);
        void* gp = fn_gp();
        if (reinterpret_cast<uintptr_t>(gp) > 0x10000u) {
            uint32_t now_game_ms = *reinterpret_cast<const uint32_t*>(base + 0x0A958358u);
            if (now_game_ms > 0u) {
                *reinterpret_cast<uint32_t*>(reinterpret_cast<uint8_t*>(gp) + 0xA74u) = now_game_ms;
            }
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) {
    }
}

static void tick_disable_idle_camera() {
    if (!g_disable_idle_cam.load(std::memory_order_relaxed)) return;
    uintptr_t base = 0;
    if (is_build_1021(base)) {
        seh_reset_idle_cam_timer_1021(base);
    }
    // IMPORTANT: NEVER call H_TRIGGER_CIN_CAM_EXIT periodically or when normal/vehicle cam is active
    // (that triggers/cycles cinematic camera!). ONLY exit when GTA VI's AFK idle cam is literally rendering,
    // rate-limited to once per 1.5 seconds so the gameplay camera always stays 100% smooth.
    if (g_host && g_host->invoke_native) {
        static uint64_t s_last_exit_ms = 0;
        uint64_t now = GetTickCount64();
        if (now - s_last_exit_ms >= 1500u) {
            vise_native_ctx_v1 q{}; q.size = sizeof(q); q.arg_count = 0;
            if (g_host->invoke_native(g_host->ctx, H_IS_IDLE_CAM_RENDERING, &q) == VISE_OK &&
                q.return_count > 0 && (q.returns[0] & 0xFFu) != 0) {
                s_last_exit_ms = now;
                vise_native_ctx_v1 ex{}; ex.size = sizeof(ex); ex.arg_count = 0;
                g_host->invoke_native(g_host->ctx, H_TRIGGER_CIN_CAM_EXIT, &ex);
            }
        }
    }
}

// ---------------------------------------------------------------------------
// Live GTA VI 1.0.2.1 `scaleform_platform_xbsx.rpf` (`input_icons.gfx`) Extractor
// Extracts REAL Rockstar Xbox button sprites directly from the already-open RPF in memory!
// ---------------------------------------------------------------------------
namespace xbsx_icons {
static constexpr uint32_t RVA_ARCHIVE_TABLE   = 0x098D4B30u;
static constexpr uint32_t RVA_GET_COLLECTION  = 0x04EFC9F0u;
static constexpr uint32_t RVA_ARCHIVE_VTABLE  = 0x062FD480u;
static constexpr uint32_t RVA_OPEN_INDEX      = 0x015DBD90u;
static constexpr uint32_t FIRST_BLOCK         = 1000u;
static constexpr uint32_t MAX_LATER           = 0xFFFFu - FIRST_BLOCK;

struct ReaderCtx {
    uintptr_t base = 0;
    bool faulted = false;
};

static bool is_our_arch(uintptr_t base, void* arch) noexcept {
    if (!arch) return false;
    return *static_cast<void* const*>(arch) == reinterpret_cast<void*>(base + RVA_ARCHIVE_VTABLE);
}

static void* vfn(void* arch, uint32_t off) noexcept {
    const auto vt = *static_cast<void* const* const*>(arch);
    return vt[off / sizeof(void*)];
}

static bool cb_archive_at(void* user, uint32_t index, void** out_arch) {
    auto* ctx = static_cast<ReaderCtx*>(user);
    *out_arch = nullptr;
    if (!ctx || ctx->faulted) return false;
    __try {
        void* table = nullptr;
        std::memcpy(&table, reinterpret_cast<const void*>(ctx->base + RVA_ARCHIVE_TABLE), sizeof(table));
        if (!table) return false;
        const auto* b = static_cast<const uint8_t*>(table);
        uint32_t first_count = 0, later_used = 0, later_room = 0;
        std::memcpy(&first_count, b + 0x0C, 4);
        std::memcpy(&later_used,  b + 0x18, 4);
        std::memcpy(&later_room,  b + 0x1C, 4);
        first_count = std::min(first_count, FIRST_BLOCK);
        uint32_t later_count = std::min(std::min(later_used, later_room), MAX_LATER);
        uint32_t id = 0, slot = 0;
        void* const* slots = nullptr;
        if (index < first_count) {
            id = index; slot = index;
            slots = *reinterpret_cast<void* const* const*>(b + 0x10);
        } else if (index - first_count < later_count) {
            slot = index - first_count; id = FIRST_BLOCK + slot;
            slots = *reinterpret_cast<void* const* const*>(b + 0x20);
        } else {
            return false;
        }
        if (!slots || !slots[slot]) return true;
        using GetFn = void* (*)(void*, uint32_t);
        void* arch = reinterpret_cast<GetFn>(ctx->base + RVA_GET_COLLECTION)(table, id << 16);
        if (is_our_arch(ctx->base, arch)) *out_arch = arch;
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        ctx->faulted = true;
        return false;
    }
}

static const char* cb_archive_name(void* user, void* arch) {
    auto* ctx = static_cast<ReaderCtx*>(user);
    if (!ctx || ctx->faulted || !is_our_arch(ctx->base, arch)) return nullptr;
    __try {
        using Fn = const char* (*)(void*);
        return reinterpret_cast<Fn>(vfn(arch, 0x1F0u))(arch);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        ctx->faulted = true;
        return nullptr;
    }
}

static int64_t cb_open(void* user, void* arch, const char* entry) {
    auto* ctx = static_cast<ReaderCtx*>(user);
    if (!ctx || ctx->faulted || !is_our_arch(ctx->base, arch) || !entry) return -1;
    __try {
        using Fn = int64_t (*)(void*, const char*, bool);
        return reinterpret_cast<Fn>(vfn(arch, 0x20u))(arch, entry, true);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        ctx->faulted = true;
        return -1;
    }
}

static int64_t cb_size(void* user, void* arch, int64_t handle) {
    auto* ctx = static_cast<ReaderCtx*>(user);
    if (!ctx || ctx->faulted || !is_our_arch(ctx->base, arch)) return -1;
    __try {
        using Fn = int32_t (*)(void*, int64_t);
        return reinterpret_cast<Fn>(vfn(arch, 0x98u))(arch, handle);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        ctx->faulted = true;
        return -1;
    }
}

static int32_t cb_read(void* user, void* arch, int64_t handle, void* buf, int32_t count) {
    auto* ctx = static_cast<ReaderCtx*>(user);
    if (!ctx || ctx->faulted || !is_our_arch(ctx->base, arch)) return -1;
    __try {
        using Fn = int32_t (*)(void*, int64_t, void*, int32_t);
        return reinterpret_cast<Fn>(vfn(arch, 0x50u))(arch, handle, buf, count);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        ctx->faulted = true;
        return -1;
    }
}

static bool cb_close(void* user, void* arch, int64_t handle) {
    auto* ctx = static_cast<ReaderCtx*>(user);
    if (!ctx || ctx->faulted || !is_our_arch(ctx->base, arch)) return false;
    __try {
        using Fn = int32_t (*)(void*, int64_t);
        (void)reinterpret_cast<Fn>(vfn(arch, 0x88u))(arch, handle);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        ctx->faulted = true;
        return false;
    }
}

static bool cb_listed(void* user, void* arch) {
    auto* ctx = static_cast<ReaderCtx*>(user);
    if (!ctx || ctx->faulted || !is_our_arch(ctx->base, arch)) return false;
    __try {
        const auto* b = static_cast<const uint8_t*>(arch);
        const uint8_t* desc = nullptr;
        std::memcpy(&desc, b + 8, sizeof(desc));
        const void* open_now = nullptr;
        if (desc) std::memcpy(&open_now, desc + 0x58, sizeof(open_now));
        return desc && open_now == arch;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        ctx->faulted = true;
        return false;
    }
}

static int64_t cb_file_count(void* user, void* arch) {
    auto* ctx = static_cast<ReaderCtx*>(user);
    if (!ctx || ctx->faulted || !is_our_arch(ctx->base, arch)) return -1;
    __try {
        const auto* b = static_cast<const uint8_t*>(arch);
        const uint8_t* list = nullptr;
        std::memcpy(&list, b + 0x30, sizeof(list));
        if (!list) return -1;
        uint32_t cnt = 0;
        std::memcpy(&cnt, list + 0x24, 4);
        return static_cast<int64_t>(cnt);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        ctx->faulted = true;
        return -1;
    }
}

static int64_t cb_open_index(void* user, void* arch, uint32_t index) {
    auto* ctx = static_cast<ReaderCtx*>(user);
    if (!ctx || ctx->faulted || !is_our_arch(ctx->base, arch)) return -1;
    __try {
        using Fn = void* (*)(void*, uint32_t);
        void* h = reinterpret_cast<Fn>(ctx->base + RVA_OPEN_INDEX)(arch, index);
        return h ? static_cast<int64_t>(reinterpret_cast<intptr_t>(h)) : -1;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        ctx->faulted = true;
        return -1;
    }
}

static bool g_done = false;
static int g_attempts = 0;
static int g_cooldown = 30;

static void tick_extract_once() {
    if (g_done || g_attempts >= 6) return;
    if (--g_cooldown > 0) return;
    g_cooldown = 120;
    uintptr_t base = 0;
    if (!is_build_1021(base)) return;
    g_attempts++;

    ReaderCtx rctx{base, false};
    vise::core::GameArchiveCalls calls{};
    calls.archive_at   = cb_archive_at;
    calls.archive_name = cb_archive_name;
    calls.open         = cb_open;
    calls.size         = cb_size;
    calls.read         = cb_read;
    calls.close        = cb_close;
    calls.listed       = cb_listed;
    calls.file_count   = cb_file_count;
    calls.open_index   = cb_open_index;
    calls.user         = &rctx;

    void* arch = vise::core::find_game_archive(calls, "scaleform_platform_xbsx.rpf");
    if (!arch) return;
    std::vector<uint8_t> movie;
    std::string why, seen;
    if (!vise::core::read_smallest_movie(calls, arch, movie, why, seen) || movie.empty()) return;

    static constexpr struct { const char* key; int num; } kButtons[] = {
        {"btn_a", 30}, {"btn_b", 31}, {"btn_x", 32}, {"btn_y", 33},
        {"btn_lb", 34}, {"btn_lt", 35}, {"btn_rb", 36}, {"btn_rt", 37},
        {"btn_dpad", 9}, {"btn_menu", 38}, {"btn_view", 39},
    };
    std::unordered_map<std::string, gta6ui::NativeIconRgba> parsed;
    for (const auto& b : kButtons) {
        std::string ename = "platform_xbsx.input_icons.Main_Button_" + std::to_string(b.num);
        vise::swf::IconBitmap ib;
        std::string err;
        // Render crisp high-res vector sprite and tightly crop transparent padding so 1:1 proportions match the game's ink box!
        if (vise::swf::render_icon(movie, ename, 84.0 / 1280.0, 2, ib, err) && ib.w > 2 && ib.h > 2 && !ib.rgba.empty()) {
            int x0 = ib.w, y0 = ib.h, x1 = -1, y1 = -1;
            for (int yy = 0; yy < ib.h; ++yy) {
                for (int xx = 0; xx < ib.w; ++xx) {
                    uint8_t a = ib.rgba[(static_cast<size_t>(yy) * ib.w + xx) * 4u + 3u];
                    if (a > 10u) {
                        if (xx < x0) x0 = xx;
                        if (yy < y0) y0 = yy;
                        if (xx > x1) x1 = xx;
                        if (yy > y1) y1 = yy;
                    }
                }
            }
            if (x1 >= x0 && y1 >= y0) {
                uint32_t cw = static_cast<uint32_t>(x1 - x0 + 1);
                uint32_t ch = static_cast<uint32_t>(y1 - y0 + 1);
                std::vector<uint8_t> cropped(static_cast<size_t>(cw) * ch * 4u);
                for (uint32_t yy = 0; yy < ch; ++yy) {
                    std::memcpy(cropped.data() + static_cast<size_t>(yy) * cw * 4u,
                                ib.rgba.data() + (static_cast<size_t>(y0 + yy) * ib.w + x0) * 4u,
                                static_cast<size_t>(cw) * 4u);
                }
                parsed[b.key] = {cw, ch, std::move(cropped)};
            } else {
                parsed[b.key] = {static_cast<uint32_t>(ib.w), static_cast<uint32_t>(ib.h), std::move(ib.rgba)};
            }
        }
    }
    if (!parsed.empty()) {
        size_t cnt = parsed.size();
        {
            std::lock_guard<std::mutex> lk(g_native_icons_mtx);
            g_native_icons = std::move(parsed);
            g_native_icons_ver++;
        }
        g_done = true;
        if (g_host && g_host->log) {
            char msg[192];
            std::snprintf(msg, sizeof(msg),
                          "[ModManagerBridge] Extracted %zu genuine GTA VI Xbox button icons from scaleform_platform_xbsx.rpf (%s)",
                          cnt, seen.c_str());
            g_host->log(g_host->ctx, VISE_LOG_INFO, sv(msg));
        }
    }
}
} // namespace xbsx_icons

// Poll Homestead's `data/homestead-ledger.tsv` so `leonida_safehouses.luau` always knows
// every bought/sold Homestead residence across all 18 homes without needing to enter them first.
static void poll_homestead_ledger() {
    if (!g_host || !g_host->emit_event || g_runner_root.empty()) return;
    static uint64_t s_last_poll_ms = 0;
    static uint64_t s_last_hash = 0;
    static bool s_sent_once = false;
    uint64_t now = GetTickCount64();
    if (s_sent_once && (now - s_last_poll_ms) < 4000) return;
    s_last_poll_ms = now;

    fs::path ledger = g_runner_root / "data" / "homestead-ledger.tsv";
    std::string txt = read_file_str(ledger);
    uint64_t h = fnv1a_64(txt);
    if (s_sent_once && h == s_last_hash) return;
    s_last_hash = h;
    s_sent_once = true;

    std::map<std::string, bool> state;
    std::istringstream iss(txt);
    std::string line;
    while (std::getline(iss, line)) {
        std::string t = trim(line);
        if (t.empty() || t[0] == '#') continue;
        std::vector<std::string> cols;
        std::istringstream ls(t);
        std::string col;
        while (std::getline(ls, col, '\t')) cols.push_back(trim(col));
        // Format: time, save_set, key, item, price, paying_inv, event, transaction
        if (cols.size() >= 7) {
            std::string key = to_lower(cols[2]);
            std::string ev = to_lower(cols[6]);
            if (key.size() == 8) {
                if (ev.find("sell") != std::string::npos || ev.find("sold") != std::string::npos)
                    state[key] = false;
                else if (ev.find("buy") != std::string::npos || ev.find("bought") != std::string::npos || ev.find("own") != std::string::npos)
                    state[key] = true;
            }
        }
    }
    if (state.empty()) return;
    std::ostringstream js;
    js << "{\"ids\":[";
    bool f1 = true;
    for (const auto& kv : state) {
        if (kv.second) { if (!f1) js << ","; f1 = false; js << "\"" << json_escape(kv.first) << "\""; }
    }
    js << "],\"sold\":[";
    bool f2 = true;
    for (const auto& kv : state) {
        if (!kv.second) { if (!f2) js << ","; f2 = false; js << "\"" << json_escape(kv.first) << "\""; }
    }
    js << "]}";
    g_host->emit_event(g_host->ctx, sv("leonida:homestead_owned"), sv(js.str()), VISE_EVENT_EMIT_NONE);
}

static void poll_all_native_settings_pages(); // forward declaration
static bool is_any_native_settings_page_open(); // forward declaration

// The lab pipe starts after port discovery. Never rely on its active flag
// alone to gate startup writes or the background save watcher.
static bool is_lab_session() {
    static const bool lab = [] {
        std::error_code ec;
        return GetEnvironmentVariableW(L"VICEFIX_LAB_SESSION", nullptr, 0) != 0 ||
               fs::is_regular_file(vicefix_lab::lab_config_path(), ec);
    }();
    return lab;
}

static std::vector<vicefix_gfx::PortInfo> get_cached_ports(bool force_refresh = false) {
    static std::mutex s_mtx;
    static std::vector<vicefix_gfx::PortInfo> s_ports;
    static uint64_t s_last_ms = 0;
    uint64_t now = GetTickCount64();
    std::lock_guard<std::mutex> lk(s_mtx);
    if (force_refresh || s_ports.empty() || (now - s_last_ms) > 60000u) {
        s_ports = vicefix_gfx::discover_ports(g_runner_root, g_settings_ini);
        if (is_lab_session()) {
            s_ports.erase(std::remove_if(s_ports.begin(), s_ports.end(),
                [](const auto& port) { return !port.is_current; }), s_ports.end());
        }
        s_last_ms = now;
    }
    return s_ports;
}

// Dedicated low-priority background maintenance thread for disk-heavy port discovery,
// achievement file polling & multi-port save auto-sync -> ZERO script-thread perf hitches!
static std::mutex g_bg_mtx;
static std::condition_variable g_bg_cv;
static std::thread g_bg_thread;
static bool g_bg_running = false;
static bool g_bg_stop = false;

static void start_bg_maintenance_thread() {
    std::lock_guard<std::mutex> lk(g_bg_mtx);
    if (g_bg_running) return;
    g_bg_stop = false;
    g_bg_running = true;
    g_bg_thread = std::thread([]() {
        for (;;) {
            {
                std::unique_lock<std::mutex> lk(g_bg_mtx);
                g_bg_cv.wait_for(lk, std::chrono::milliseconds(2500), []() { return g_bg_stop; });
                if (g_bg_stop) break;
            }
            auto ports = get_cached_ports(false);
            g_ach.poll_disk(ports, false);
            if (!is_lab_session() && !g_title_data_dir.empty()) {
                std::string sync_msg;
                if (g_saves.poll_auto_sync(g_title_data_dir, ports, sync_msg)) {
                    static uint64_t s_last_sync_toast_ms = 0;
                    uint64_t now_s = GetTickCount64();
                    if (s_last_sync_toast_ms == 0 || (now_s - s_last_sync_toast_ms) > 300000u) {
                        s_last_sync_toast_ms = now_s;
                        queue_native_notice(VISE_GAMEUI_NOTICE_TOAST, "SAVES SYNCED", sync_msg, 4.0f);
                    }
                    if (g_host && g_host->log) {
                        std::string lm = "[ViceFix SaveManager] Auto-sync: " + sync_msg;
                        g_host->log(g_host->ctx, VISE_LOG_INFO, sv(lm));
                    }
                }
            }
        }
    });
}

static void stop_bg_maintenance_thread() {
    std::thread to_join;
    {
        std::lock_guard<std::mutex> lk(g_bg_mtx);
        if (!g_bg_running) return;
        g_bg_stop = true;
        g_bg_running = false;
        to_join = std::move(g_bg_thread);
    }
    g_bg_cv.notify_all();
    if (to_join.joinable()) to_join.join();
}

static std::string apply_set_config(const std::string& section, const std::string& key, const std::string& val);
static void open_bench_infographic(int run_idx, bool from_pause);

static bool is_game_paused_native() {
    if (is_any_vicefix_overlay_open()) return true;
    if (!g_host || !g_host->invoke_native) return false;
    vise_native_ctx_v1 cp{}; cp.size = sizeof(cp); cp.arg_count = 0;
    return g_host->invoke_native(g_host->ctx, H_GET_PAUSE_FLAGS, &cp) == VISE_OK &&
           cp.return_count > 0 && (cp.returns[0] & 0xFFFFFFFFu) != 0;
}

static void apply_controls_tab_rename() {
    if (!gui_has(g_gui.text_override, offsetof(vise_gameui_api_v1, text_override))) return;
    const char* lbl = vicefix_ctrl::localized_controls_tab_name(vicefix_i18n::current());
    if (g_gui.text_override(g_gui.ctx, vicefix_ctrl::HASH_TAB_CONTROLLER, lbl) == VISE_OK) {
        g_controls_tab_renamed.store(true, std::memory_order_release);
    }
}

static int32_t VISE_CALL on_pause_mods_select(void* user, vise_handle_t entry);
static int32_t VISE_CALL on_pause_mods_command(void* user, vise_handle_t entry, const vise_pause_command_v1* cmd);
static int32_t VISE_CALL on_pause_ach_select(void* user, vise_handle_t entry);
static int32_t VISE_CALL on_pause_ach_command(void* user, vise_handle_t entry, const vise_pause_command_v1* cmd);

static void poll_game_language() {
    if (!g_host || !g_host->invoke_native) return;
    static uint64_t s_last_ms = 0;
    static bool s_sent = false;
    uint64_t now = GetTickCount64();
    if (!g_controls_tab_renamed.load(std::memory_order_acquire)) {
        apply_controls_tab_rename();
    }
    if (s_sent && (now - s_last_ms) < 2000u) return;
    s_last_ms = now;
    vise_native_ctx_v1 lc{}; lc.size = sizeof(lc); lc.arg_count = 0;
    if (g_host->invoke_native(g_host->ctx, vicefix_i18n::NATIVE_GET_CURRENT_LANGUAGE, &lc) == VISE_OK && lc.return_count > 0) {
        uint32_t raw = static_cast<uint32_t>(lc.returns[0] & 0xFFFFFFFFu);
        bool changed = vicefix_i18n::set_from_native_id(raw);
        if (!s_sent || changed) {
            s_sent = true;
            apply_controls_tab_rename();
            // UI-01: Re-register top-level Pause entries with localized labels when game language changes
            if (changed && g_host->abi_minor >= 5 && g_host->register_pause_entry && g_host->unregister_pause_entry) {
                if (vise_handle_valid(g_pause_entry)) {
                    g_host->unregister_pause_entry(g_host->ctx, g_pause_entry);
                    g_pause_entry = {0, 0};
                }
                if (vise_handle_valid(g_pause_ach_entry)) {
                    g_host->unregister_pause_entry(g_host->ctx, g_pause_ach_entry);
                    g_pause_ach_entry = {0, 0};
                }
                auto reg_loc = [&](const char* lbl, vise_pause_select_fn sel_fn, vise_pause_command_fn cmd_fn, vise_handle_t* out_h) {
                    vise_pause_entry_desc_v1 desc{};
                    desc.size = (g_host->abi_minor >= 9) ? VISE_PAUSE_ENTRY_DESC_ICON_SIZE : VISE_PAUSE_ENTRY_DESC_V15_SIZE;
                    desc.flags = VISE_PAUSE_ENTRY_FLAG_TOP_LEVEL;
                    desc.label = sv(lbl);
                    desc.on_select = sel_fn;
                    desc.on_command = cmd_fn;
                    desc.icon_kind = VISE_PAUSE_ICON_DEFAULT;
                    g_host->register_pause_entry(g_host->ctx, &desc, out_h);
                };
                reg_loc(vicefix_i18n::tr(vicefix_i18n::Key::PauseMods), on_pause_mods_select, on_pause_mods_command, &g_pause_entry);
                reg_loc(vicefix_i18n::tr(vicefix_i18n::Key::PauseAchievements), on_pause_ach_select, on_pause_ach_command, &g_pause_ach_entry);
            }
            if (g_host->emit_event) {
                char ev[64];
                std::snprintf(ev, sizeof(ev), "{\"lang\":\"%s\"}", vicefix_i18n::code(vicefix_i18n::current()));
                g_host->emit_event(g_host->ctx, sv("vicefix:lang"), sv(ev), VISE_EVENT_EMIT_NONE);
            }
        }
    }
}

// Item 12: Stock Settings toggle rows intentionally removed — Settings opens natively into
// our unified 5-tab Rockstar Settings (DISPLAY | GRAPHICS | CONTROLS | AUDIO | GAME)!
static void ensure_stock_settings_rows() {}
static void poll_stock_settings_rows() {}

// Items 7, 9, 18, 19, 20: Background Pause freeze across ALL Start/Pause sub-menus,
// Player Safety during Benchmark, Online/SixM sync, Auto-Updater notices & Global ESC/B close!
static void tick_pause_and_safety_guards() {
    if (!g_host) return;
    uint64_t now = GetTickCount64();

    // 1. Periodic Online / GTA Online / SixM compatibility check & broadcast (UI-37: live MP probe!)
    static uint64_t s_last_compat_ms = 0;
    if (!g_online_mode_sent.load(std::memory_order_relaxed) || (now - s_last_compat_ms) >= 4000u) {
        s_last_compat_ms = now;
        bool mp_active = detect_active_mp_session_native();
        bool changed = g_compat.update(mp_active);
        if ((changed || !g_online_mode_sent.exchange(true, std::memory_order_acq_rel)) && g_host->emit_event) {
            char ev[220];
            std::snprintf(ev, sizeof(ev), "{\"mode\":\"%s\",\"reason\":\"%s\"}",
                          vicefix_compat::mode_token(g_compat.current()),
                          json_escape(g_compat.reason()).c_str());
            g_host->emit_event(g_host->ctx, sv("vicefix:online_mode"), sv(ev), VISE_EVENT_EMIT_NONE);
        }
    }

    // 1b. Emit rvcamp.dll coexistence detection event for world/RV scripts
    if (!g_rvcamp_sent.exchange(true, std::memory_order_acq_rel) && g_host->emit_event) {
        bool rv_present = detect_rvcamp_module_loaded();
        g_host->emit_event(g_host->ctx, sv("vicefix:rvcamp_present"),
                           sv(rv_present ? "{\"present\":true}" : "{\"present\":false}"), VISE_EVENT_EMIT_NONE);
    }

    // 1c. Live WASAPI mute-on-unfocus + native GTA VI AUDIO::SET_AUDIO_FLAG sync (UI-25)
    {
        vicefix_audio::AudioSettings acfg;
        {
            std::lock_guard<std::mutex> alk(g_gfx_ui.mtx);
            acfg = g_gfx_ui.audio;
        }
        vicefix_audio::tick_focus_mute(find_game_hwnd(), acfg);
        if (g_audio_flags_dirty.exchange(false, std::memory_order_acq_rel)) {
            vicefix_audio::apply_native_audio_flags(g_host, acfg);
        }
    }

    // 1d. Track native pause open/close transitions so vicefix_pm::is_at_pause_root() resets cleanly
    if (g_host->invoke_native) {
        vise_native_ctx_v1 cp{}; cp.size = sizeof(cp); cp.arg_count = 0;
        bool nat_paused = (g_host->invoke_native(g_host->ctx, H_GET_PAUSE_FLAGS, &cp) == VISE_OK &&
                           cp.return_count > 0 && (cp.returns[0] & 0xFFFFFFFFu) != 0);
        if (!nat_paused && g_was_paused_native.exchange(false, std::memory_order_acq_rel)) {
            vicefix_pm::notify_pause_closed();
        } else if (nat_paused) {
            g_was_paused_native.store(true, std::memory_order_release);
        }
    }

    // 2. Surface non-blocking GitHub Auto-Updater toast once available
    {
        std::string ut, ub;
        if (g_updater.consume_notification(ut, ub)) {
            queue_native_notice(VISE_GAMEUI_NOTICE_TOAST, ut, ub, 6.0f);
        }
    }

    // 3. UI-04 / Item 20: Freeze simulation, clock, game pause state & player controls whenever
    // ANY ViceFix Settings / Achievements / Saves / Mod Browser / Pause overlay is open!
    bool want_freeze = g_pause_page_open.load(std::memory_order_acquire) ||
                       g_ach_ui_open.load(std::memory_order_acquire) ||
                       (g_bench_ui_open.load(std::memory_order_acquire) && g_bench_ui_from_pause.load(std::memory_order_acquire)) ||
                       g_gfx_ui_open.load(std::memory_order_acquire) ||
                       g_saves_ui_open.load(std::memory_order_acquire) ||
                       g_mods_browser_open.load(std::memory_order_acquire) ||
                       is_any_native_settings_page_open();
    if (g_host->invoke_native) {
        if (want_freeze) {
            vise_native_ctx_v1 gp{}; gp.size = sizeof(gp); gp.arg_count = 1; gp.args[0] = 1u;
            g_host->invoke_native(g_host->ctx, H_SET_GAME_PAUSED, &gp);
            vise_native_ctx_v1 ts{}; ts.size = sizeof(ts); ts.arg_count = 1; ts.args[0] = f32_cell(0.0f);
            g_host->invoke_native(g_host->ctx, H_SET_TIME_SCALE, &ts);
            vise_native_ctx_v1 pc{}; pc.size = sizeof(pc); pc.arg_count = 1; pc.args[0] = 1u;
            g_host->invoke_native(g_host->ctx, H_PAUSE_CLOCK, &pc);
            // Suppress gameplay movement/combat/camera inputs underneath unpaused F10 overlays
            static constexpr uint32_t BLOCK_OVERLAY[] = {
                0x07CE1E61u, 0xF84FA74Fu, 0xB2F377E8u, 0xD9D0E1C0u, 0xCEFD9220u,
                0x4CF871D0u, 0x8CC9CD42u, 0x760A9C6Fu, 0x8FD015D8u, 0xD27782E3u,
                0x7065027Du, 0xB4E465B4u
            };
            for (uint32_t ba : BLOCK_OVERLAY) {
                vise_native_ctx_v1 cd{}; cd.size = sizeof(cd); cd.arg_count = 3;
                cd.args[0] = 0; cd.args[1] = ba; cd.args[2] = 1;
                g_host->invoke_native(g_host->ctx, H_DISABLE_CTRL_ACTION, &cd);
            }
            // When one of OUR DX12 overlays (Settings / Achievements / Saves / Mod Browser / Benchmark)
            // is active, also suppress ALL GTA VI frontend menu inputs so underlying stock Settings
            // (Control Scheme) or Pause rows NEVER mutate from leaked E/Q/Arrow/Gamepad presses!
            bool custom_dx12_open = g_ach_ui_open.load(std::memory_order_acquire) ||
                                    g_gfx_ui_open.load(std::memory_order_acquire) ||
                                    g_saves_ui_open.load(std::memory_order_acquire) ||
                                    g_mods_browser_open.load(std::memory_order_acquire) ||
                                    g_bench_ui_open.load(std::memory_order_acquire);
            if (custom_dx12_open) {
                static const uint32_t BLOCK_FRONTEND[] = {
                    vicefix_i18n::joaat_lower("INPUT_FRONTEND_UP"),
                    vicefix_i18n::joaat_lower("INPUT_FRONTEND_DOWN"),
                    vicefix_i18n::joaat_lower("INPUT_FRONTEND_LEFT"),
                    vicefix_i18n::joaat_lower("INPUT_FRONTEND_RIGHT"),
                    vicefix_i18n::joaat_lower("INPUT_FRONTEND_ACCEPT"),
                    vicefix_i18n::joaat_lower("INPUT_FRONTEND_CANCEL"),
                    vicefix_i18n::joaat_lower("INPUT_FRONTEND_X"),
                    vicefix_i18n::joaat_lower("INPUT_FRONTEND_Y"),
                    vicefix_i18n::joaat_lower("INPUT_FRONTEND_LB"),
                    vicefix_i18n::joaat_lower("INPUT_FRONTEND_RB"),
                    vicefix_i18n::joaat_lower("INPUT_FRONTEND_LT"),
                    vicefix_i18n::joaat_lower("INPUT_FRONTEND_RT"),
                    vicefix_i18n::joaat_lower("INPUT_FRONTEND_LS"),
                    vicefix_i18n::joaat_lower("INPUT_FRONTEND_RS"),
                    vicefix_i18n::joaat_lower("INPUT_FRONTEND_AXIS_X"),
                    vicefix_i18n::joaat_lower("INPUT_FRONTEND_AXIS_Y"),
                    vicefix_i18n::joaat_lower("INPUT_FRONTEND_RIGHT_AXIS_X"),
                    vicefix_i18n::joaat_lower("INPUT_FRONTEND_RIGHT_AXIS_Y"),
                    vicefix_i18n::joaat_lower("INPUT_FRONTEND_PAUSE"),
                    vicefix_i18n::joaat_lower("INPUT_FRONTEND_PAUSE_ALTERNATE"),
                    vicefix_i18n::joaat_lower("INPUT_FRONTEND_SELECT"),
                    vicefix_i18n::joaat_lower("INPUT_FRONTEND_RDOWN"),
                    vicefix_i18n::joaat_lower("INPUT_FRONTEND_RUP"),
                    vicefix_i18n::joaat_lower("INPUT_FRONTEND_RLEFT"),
                    vicefix_i18n::joaat_lower("INPUT_FRONTEND_RRIGHT"),
                };
                for (uint32_t fa : BLOCK_FRONTEND) {
                    for (uint64_t grp : { 0ULL, 2ULL }) {
                        vise_native_ctx_v1 cd{}; cd.size = sizeof(cd); cd.arg_count = 3;
                        cd.args[0] = grp; cd.args[1] = fa; cd.args[2] = 1;
                        g_host->invoke_native(g_host->ctx, H_DISABLE_CTRL_ACTION, &cd);
                    }
                }
            }
            g_pause_bg_frozen.store(true, std::memory_order_release);
        } else if (g_pause_bg_frozen.exchange(false, std::memory_order_acq_rel)) {
            vise_native_ctx_v1 gp{}; gp.size = sizeof(gp); gp.arg_count = 1; gp.args[0] = 0u;
            g_host->invoke_native(g_host->ctx, H_SET_GAME_PAUSED, &gp);
            vise_native_ctx_v1 ts{}; ts.size = sizeof(ts); ts.arg_count = 1; ts.args[0] = f32_cell(1.0f);
            g_host->invoke_native(g_host->ctx, H_SET_TIME_SCALE, &ts);
            vise_native_ctx_v1 pc{}; pc.size = sizeof(pc); pc.arg_count = 1; pc.args[0] = 0u;
            g_host->invoke_native(g_host->ctx, H_PAUSE_CLOCK, &pc);
        }

        // 4. Item 19: Guarantee player invincibility & world-ignore during active Benchmark
        bool bench_on = false;
        { std::lock_guard<std::mutex> blk(g_bench.mtx); bench_on = g_bench.active; }
        if (bench_on || g_bench_safety_applied.load(std::memory_order_acquire)) {
            uint64_t me_lo = 0, me_hi = 0;
            if (native_player_ped(me_lo, me_hi) && native_ent_exists(me_lo, me_hi)) {
                auto set_bool_ent = [&](uint64_t h, bool v) {
                    vise_native_ctx_v1 c{}; c.size = sizeof(c); c.arg_count = 3;
                    c.args[0] = me_lo; c.args[1] = me_hi; c.args[2] = v ? 1u : 0u;
                    g_host->invoke_native(g_host->ctx, h, &c);
                };
                if (bench_on) {
                    set_bool_ent(H_SET_ENTITY_INVINCIBLE, true);
                    set_bool_ent(H_SET_PED_CAN_RAGDOLL, false);
                    set_bool_ent(H_SET_EVERYONE_IGNORE, true);
                    set_bool_ent(H_SET_POLICE_IGNORE, true);
                    g_bench_safety_applied.store(true, std::memory_order_release);
                } else if (g_bench_safety_applied.exchange(false, std::memory_order_acq_rel)) {
                    set_bool_ent(H_SET_ENTITY_INVINCIBLE, false);
                    set_bool_ent(H_SET_PED_CAN_RAGDOLL, true);
                    set_bool_ent(H_SET_EVERYONE_IGNORE, false);
                    set_bool_ent(H_SET_POLICE_IGNORE, false);
                }
            }
        }
    }
}

static void tick_achievements_and_saves_and_notices() {
    if (!g_host) return;

    poll_game_language();
    if (ensure_gameui_api()) {
        vicefix_pm::ensure_icons_uploaded(g_gui);
        // Reserve third-party `art_9b1f17bd` picture key before `vicegarageboats_hoes.luau` loads
        // so its redundant "Boat Hoes" tile cleanly yields to our unified Marine & Sunshine apps!
        static bool s_boathoes_reserved = false;
        if (!s_boathoes_reserved && gui_has(g_gui.picture_rgba, offsetof(vise_gameui_api_v1, picture_rgba))) {
            static const uint8_t kBlank4[4 * 4 * 4] = {};
            uint64_t rk = 0;
            if (g_gui.picture_rgba(g_gui.ctx, "art_9b1f17bd", 4u, 4u, kBlank4, sizeof(kBlank4), &rk) == VISE_OK) {
                s_boathoes_reserved = true;
                if (g_host && g_host->log) {
                    g_host->log(g_host->ctx, VISE_LOG_INFO,
                        sv("[ViceFix Phone] Unified Boat Hoes into Marine/Sunshine (reserved art_9b1f17bd slot)"));
                }
            }
        }
        ensure_stock_settings_rows();
    }

    // UI-06: Open requests (`g_gfx_open_requested`, `g_saves_open_requested`, `g_mods_browser_open_requested`,
    // `g_bench_history_open_requested`) are consumed EXCLUSIVELY on the DX12 HUD thread (`on_pause_hud_draw`)
    // — ZERO cross-thread .exchange(false) race and ZERO duplicate Scaleform pages!

    // 1. Drain any newly unlocked achievements discovered by the background thread -> refined native popup!
    {
        std::vector<vicefix_ach::UnlockNotification> unlocked;
        {
            std::lock_guard<std::mutex> lk(g_ach.mtx);
            if (!g_ach.pending_toasts.empty()) {
                unlocked.swap(g_ach.pending_toasts);
            }
        }
        for (const auto& u : unlocked) {
            {
                std::lock_guard<std::mutex> plk(g_ach_popup.mtx);
                if (g_ach_popup.queue.size() < 16u) g_ach_popup.queue.push_back(u);
            }
            if (g_host->emit_event) {
                char ev[320];
                std::snprintf(ev, sizeof(ev), "{\"id\":%d,\"title\":\"%s\",\"gs\":%d,\"vicefix\":%s}",
                              u.id, json_escape(u.title).c_str(), u.gamerscore, u.is_vicefix ? "true" : "false");
                g_host->emit_event(g_host->ctx, sv("vicefix:achievement_unlocked"), sv(ev), VISE_EVENT_EMIT_NONE);
            }
        }
        // Emit verified story completion & Best-Ending flag (LW-15: Achievement ID 6 "You Gotta Know When to Get Off"
        // + strict latest-active-save Rockstar 13-locale title verification + live GTA VI 1.0.2.1 g_TemperamentMgr
        // relationship/partner state so Tomás ONLY unlocks on a verified Best-Ending save with both partners intact!)
        if (g_host->emit_event && g_ach.initialized) {
            static int s_last_final_done = -1;
            static int s_last_best_end = -1;
            static int s_last_partner_alive = -1;
            static int s_last_rel_broken = -1;
            static uint64_t s_last_story_emit = 0;
            bool final_done = false;
            bool best_ending = false;
            bool partner_alive = true;
            bool rel_broken = false;

            // Live GTA VI 1.0.2.1 g_TemperamentMgr (+0x0A94B7A8) inspection (verified from PLAYER::_GET_PARTNER_PLAYER_CHARACTER_HASH
            // @ 0x045174B0 and classic_mode_vise): +0x138 = partner character hash, +0x190 = relationship_broken bool.
            auto read_mem_safe = [](uintptr_t addr, size_t len) -> bool {
                if (addr < 0x10000u) return false;
                MEMORY_BASIC_INFORMATION mbi{};
                if (VirtualQuery(reinterpret_cast<const void*>(addr), &mbi, sizeof(mbi)) == 0) return false;
                if (mbi.State != MEM_COMMIT || (mbi.Protect & (PAGE_GUARD | PAGE_NOACCESS)) != 0) return false;
                uintptr_t end = reinterpret_cast<uintptr_t>(mbi.BaseAddress) + mbi.RegionSize;
                return end >= addr + len;
            };
            uintptr_t img_base = 0;
            if (is_build_1021(img_base) && read_mem_safe(img_base + 0x0A94B7A8u, sizeof(uintptr_t))) {
                uintptr_t mgr = *reinterpret_cast<const uintptr_t*>(img_base + 0x0A94B7A8u);
                if (mgr != 0u && read_mem_safe(mgr, 0x198u)) {
                    uint32_t partner_hash = *reinterpret_cast<const uint32_t*>(mgr + 0x138u);
                    uint8_t broken_flag = *reinterpret_cast<const uint8_t*>(mgr + 0x190u);
                    partner_alive = (partner_hash != 0u);
                    rel_broken = (broken_flag != 0u);
                }
            }

            {
                std::lock_guard<std::mutex> lk(g_ach.mtx);
                auto it6 = g_ach.progress.find(6);
                if (it6 != g_ach.progress.end() && it6->second.percent >= 100) final_done = true;
            }
            if (final_done && !rel_broken) {
                // Inspect ONLY the single newest valid active save slot (never scan older historical saves,
                // and fail closed to false unless positive post-Best-Ending save evidence is present!).
                auto slots = vicefix_saves::list_save_slots(g_title_data_dir);
                const vicefix_saves::SaveSlotInfo* latest = nullptr;
                for (const auto& sl : slots) {
                    if (sl.saved_unix > 0 && !sl.mission_name.empty() && sl.mission_name != "(Unnamed Save)") {
                        latest = &sl;
                        break;
                    }
                }
                if (latest) {
                    std::string mlo = to_lower(latest->mission_name);
                    if (mlo.rfind("(autosave)", 0) == 0) {
                        mlo = trim(mlo.substr(10));
                    }
                    const bool has_negative =
                        (mlo.find("betray") != std::string::npos || mlo.find("alone") != std::string::npos);
                    // Exact official GTA VI 1.0.2.1 localized strings for `0x070C0C9B` extracted directly from
                    // `data.rpf/data/lang/*_final.rpf/0691181643bace08.zldbmt` across all 13 official locales!
                    static constexpr const char* kBestEndingTitles[] = {
                        "the end of the road",                                             // american (en)
                        "la fin du chemin",                                                // french (fr)
                        "das ende des weges",                                              // german (de)
                        "capolinea",                                                       // italian (it)
                        "el final del camino",                                             // spanish / mexican (es)
                        "fim da estrada",                                                  // brazilian (pt)
                        "koniec drogi",                                                    // polish (pl)
                        "\xd0\xba\xd0\xbe\xd0\xbd\xd0\xb5\xd1\x86 \xd0\xbf\xd1\x83\xd1\x82\xd0\xb8", // russian (ru)
                        "\xec\x97\xac\xec\xa0\x95\xec\x9d\x98 \xeb\x81\x9d",               // korean (ko)
                        "\xe9\x81\x93\xe3\x81\xae\xe6\x9e\x9c\xe3\x81\xa6",               // japanese (ja)
                        "\xe8\xb7\xaf\xe7\x9a\x84\xe5\xb0\xbd\xe5\xa4\xb4",               // chinesesimp (zh-CN)
                        "\xe9\x95\xb7\xe8\xb7\xaf\xe5\xb0\x87\xe7\x9b\xa1",               // chinesetrad (zh-TW)
                        "yolun sonu",                                                      // turkish (tr)
                    };
                    if (!has_negative) {
                        for (const char* title : kBestEndingTitles) {
                            if (mlo == title || mlo.find(title) != std::string::npos) {
                                best_ending = true;
                                break;
                            }
                        }
                    }
                }
            }
            uint64_t now_ms = GetTickCount64();
            if (s_last_final_done != (final_done ? 1 : 0) || s_last_best_end != (best_ending ? 1 : 0) ||
                s_last_partner_alive != (partner_alive ? 1 : 0) || s_last_rel_broken != (rel_broken ? 1 : 0) ||
                now_ms - s_last_story_emit >= 15000u) {
                s_last_final_done = final_done ? 1 : 0;
                s_last_best_end = best_ending ? 1 : 0;
                s_last_partner_alive = partner_alive ? 1 : 0;
                s_last_rel_broken = rel_broken ? 1 : 0;
                s_last_story_emit = now_ms;
                char payload[192];
                std::snprintf(payload, sizeof(payload),
                    "{\"final_mission_done\":%s,\"best_ending\":%s,\"partner_alive\":%s,\"rel_broken\":%s,\"ach_id\":6}",
                    final_done ? "true" : "false", best_ending ? "true" : "false",
                    partner_alive ? "true" : "false", rel_broken ? "true" : "false");
                g_host->emit_event(g_host->ctx, sv("vicefix:story_progress"), sv(payload), VISE_EVENT_EMIT_NONE);
            }
        }
    }

    // 2. Emit live Benchmark FPS telemetry (~5 Hz) while benchmark is running
    if (g_host->emit_event) {
        std::string live_js;
        if (g_bench.poll_live_json(live_js)) {
            g_host->emit_event(g_host->ctx, sv("vicefix:bench_live"), sv(live_js), VISE_EVENT_EMIT_NONE);
        }
    }

    // 3. Launch requested Graphics Benchmark — close Pause Menu cleanly if still open
    if (g_bench_launch_requested.load(std::memory_order_acquire)) {
        if (is_game_paused_native()) {
            static uint64_t s_last_close_try = 0;
            uint64_t now_t = GetTickCount64();
            if (now_t - s_last_close_try >= 400u) {
                s_last_close_try = now_t;
                if (gui_has(g_gui.pause_close, offsetof(vise_gameui_api_v1, pause_close))) {
                    g_gui.pause_close(g_gui.ctx);
                }
            }
        } else if (g_bench_launch_requested.exchange(false, std::memory_order_acq_rel)) {
            if (g_host->emit_event) {
                g_host->emit_event(g_host->ctx, sv("vicefix:bench_start"), sv("{\"source\":\"settings_graphics\"}"), VISE_EVENT_EMIT_NONE);
            }
        }
    }

    // 4. Flush general native GTA VI HUD notices on the script thread (spaced >= 3.8s when unpaused)
    if (!is_game_paused_native() && gui_has(g_gui.notice_show, offsetof(vise_gameui_api_v1, notice_show))) {
        uint64_t now = GetTickCount64();
        if (now - g_last_notice_ms >= 3800u) {
            QueuedNativeNotice next;
            bool has_one = false;
            {
                std::lock_guard<std::mutex> lk(g_notice_mtx);
                if (!g_notice_queue.empty()) {
                    next = std::move(g_notice_queue.front());
                    g_notice_queue.erase(g_notice_queue.begin());
                    has_one = true;
                }
            }
            if (has_one) {
                uint32_t nid = 0;
                g_gui.notice_show(g_gui.ctx, next.kind, next.title.c_str(), next.body.c_str(), 0, next.seconds, nullptr, 0, &nid);
                g_last_notice_ms = now;
            }
        }
    }
}

static void tick_ui_lock_broadcast() {
    if (!g_host || !g_host->emit_event) return;
    uint64_t now_ms = GetTickCount64();
    bool engine_busy = g_pause_page_open.load(std::memory_order_acquire) ||
                       g_ach_ui_open.load(std::memory_order_acquire) ||
                       g_bench_ui_open.load(std::memory_order_acquire) ||
                       g_gfx_ui_open.load(std::memory_order_acquire) ||
                       g_saves_ui_open.load(std::memory_order_acquire) ||
                       g_mods_browser_open.load(std::memory_order_acquire) ||
                       g_casino_ui_open.load(std::memory_order_acquire) ||
                       is_any_native_settings_page_open();
    if (!engine_busy && g_host->invoke_native) {
        vise_native_ctx_v1 cp{}; cp.size = sizeof(cp); cp.arg_count = 0;
        if (g_host->invoke_native(g_host->ctx, H_GET_PAUSE_FLAGS, &cp) == VISE_OK && cp.return_count > 0 && (cp.returns[0] & 0xFFFFFFFFu) != 0)
            engine_busy = true;
        if (!engine_busy) {
            uint64_t me_lo = 0, me_hi = 0;
            if (native_player_ped(me_lo, me_hi) && native_ent_exists(me_lo, me_hi)) {
                vise_native_ctx_v1 cph{}; cph.size = sizeof(cph); cph.arg_count = 2; cph.args[0] = me_lo; cph.args[1] = me_hi;
                if (g_host->invoke_native(g_host->ctx, H_IS_PHONE_ACTIVE, &cph) == VISE_OK && cph.return_count > 0 && (cph.returns[0] & 0xFFu) != 0)
                    engine_busy = true;
                if (!engine_busy) {
                    vise_native_ctx_v1 cpt{}; cpt.size = sizeof(cpt); cpt.arg_count = 2; cpt.args[0] = me_lo; cpt.args[1] = me_hi;
                    if (g_host->invoke_native(g_host->ctx, H_IS_PHONE_TASK, &cpt) == VISE_OK && cpt.return_count > 0 && (cpt.returns[0] & 0xFFu) != 0)
                        engine_busy = true;
                }
            }
        }
    }

    bool busy = engine_busy;
    std::string owner = engine_busy ? "engine" : "";
    {
        std::lock_guard<std::mutex> mlk(g_menu.mtx);
        if (g_menu.open) {
            busy = true;
            if (owner.empty()) owner = g_menu.owner.empty() ? "menu" : g_menu.owner;
        }
    }
    bool emit_now = false;
    {
        std::lock_guard<std::mutex> lk(g_ui_lock.mtx);
        // Expire stale lock holders (> 15s without heartbeat/release) so a crashed script never deadlocks UI
        for (auto it = g_ui_lock.holders.begin(); it != g_ui_lock.holders.end(); ) {
            if (now_ms - it->second > 15000u) it = g_ui_lock.holders.erase(it);
            else ++it;
        }
        if (!g_ui_lock.holders.empty()) {
            busy = true;
            if (owner.empty()) owner = g_ui_lock.holders.begin()->first;
        } else if (now_ms < g_ui_lock.release_grace_until_ms) {
            busy = true;
            if (owner.empty()) owner = "grace";
        }
        if (busy != g_ui_lock.last_busy || engine_busy != g_ui_lock.last_engine_busy || owner != g_ui_lock.last_owner) {
            g_ui_lock.last_busy = busy;
            g_ui_lock.last_engine_busy = engine_busy;
            g_ui_lock.last_owner = owner;
            emit_now = true;
        }
    }
    if (emit_now) {
        char buf[256];
        std::snprintf(buf, sizeof(buf), "{\"busy\":%s,\"engine_busy\":%s,\"owner\":\"%s\"}",
                      busy ? "true" : "false", engine_busy ? "true" : "false", json_escape(owner).c_str());
        g_host->emit_event(g_host->ctx, sv("modmgr:ui_lock_state"), sv(buf), VISE_EVENT_EMIT_NONE);
    }
}

static std::vector<ActiveNativePrompt> g_casino_prompts;
static uint64_t g_casino_prompts_sig = 0;

static void casino_hide_all_prompts() {
    if (gui_has(g_gui.prompt_hide, offsetof(vise_gameui_api_v1, prompt_hide))) {
        for (const auto& pr : g_casino_prompts) {
            if (pr.id != 0) g_gui.prompt_hide(g_gui.ctx, pr.id);
        }
    }
    g_casino_prompts.clear();
    g_casino_prompts_sig = 0;
}

static void tick_casino_bridge() {
    if (!g_host || !g_host->emit_event) return;
    std::vector<vicefix_casino::PokerEventOut> npc_ev;
    vicefix_casino::CasinoSessionResult res{};
    std::vector<vicefix_casino::DiegeticPromptSpec> want_prompts;
    std::string scene_json;
    bool active_now = false;
    {
        std::lock_guard<std::mutex> lk(g_casino_mtx);
        if (g_casino_ui.active != vicefix_casino::ActiveGame::None) {
            g_casino_ui.xinput_fn = g_xinput_get_state;
            g_casino_ui.host = g_host;
            g_casino_ui.tick(find_game_hwnd(), scene_json);
        }
        active_now = (g_casino_ui.active != vicefix_casino::ActiveGame::None);
        if (active_now) {
            want_prompts = g_casino_ui.current_prompts();
        }
        if (!g_casino_ui.pending_npc_events.empty()) {
            npc_ev.swap(g_casino_ui.pending_npc_events);
        }
        if (g_casino_ui.pending_result.dirty) {
            res = g_casino_ui.pending_result;
            g_casino_ui.pending_result.dirty = false;
        }
    }
    g_casino_ui_open.store(active_now, std::memory_order_release);

    if (!scene_json.empty()) {
        g_host->emit_event(g_host->ctx, sv("vicefix:casino_scene"), sv(scene_json), VISE_EVENT_EMIT_NONE);
    }

    if (active_now) {
        if (g_host->invoke_native) {
            // Suppress punch/attack/jump while seated at a 3D casino table
            static constexpr uint32_t BLOCK_CASINO[] = { 0x07CE1E61u, 0xB2F377E8u, 0xD9D0E1C0u, 0xCEFD9220u };
            for (uint32_t ba : BLOCK_CASINO) {
                vise_native_ctx_v1 cd{}; cd.size = sizeof(cd); cd.arg_count = 3;
                cd.args[0] = 0; cd.args[1] = ba; cd.args[2] = 0;
                g_host->invoke_native(g_host->ctx, H_DISABLE_CTRL_ACTION, &cd);
            }
        }
        // Drive GTA VI's real native bottom-right button prompts (`HUD::_UI_PROMPT_*`)!
        std::string psig;
        for (const auto& wp : want_prompts) {
            psig += std::to_string(wp.action) + ":" + wp.label + "|";
        }
        uint64_t sig_h = fnv1a_64(psig);
        bool need_rebuild = (sig_h != g_casino_prompts_sig || g_casino_prompts.size() != want_prompts.size());
        if (!need_rebuild && gui_has(g_gui.prompt_shown, offsetof(vise_gameui_api_v1, prompt_shown))) {
            for (const auto& pr : g_casino_prompts) {
                int32_t shown = 0;
                if (g_gui.prompt_shown(g_gui.ctx, pr.id, &shown) != VISE_OK || shown == 0) {
                    need_rebuild = true;
                    break;
                }
            }
        }
        if (need_rebuild) {
            casino_hide_all_prompts();
            if (gui_has(g_gui.prompt_show_for, offsetof(vise_gameui_api_v1, prompt_show_for))) {
                for (size_t i = 0; i < want_prompts.size(); ++i) {
                    uint32_t pid = 0;
                    if (g_gui.prompt_show_for(g_gui.ctx, want_prompts[i].label.c_str(), want_prompts[i].action, &pid) == VISE_OK && pid != 0) {
                        g_casino_prompts.push_back({pid, static_cast<int>(i + 1), want_prompts[i].action, want_prompts[i].label});
                    }
                }
                g_casino_prompts_sig = sig_h;
            }
        }
        if (gui_has(g_gui.prompt_pressed, offsetof(vise_gameui_api_v1, prompt_pressed))) {
            for (const auto& pr : g_casino_prompts) {
                int32_t pressed = 0;
                if (g_gui.prompt_pressed(g_gui.ctx, pr.id, &pressed) == VISE_OK && pressed != 0) {
                    uint32_t act = pr.action;
                    std::lock_guard<std::mutex> lk(g_casino_mtx);
                    if (g_casino_ui.active != vicefix_casino::ActiveGame::None) {
                        g_casino_ui.trigger_prompt_action(act);
                    }
                    break;
                }
            }
        }
    } else if (!g_casino_prompts.empty()) {
        casino_hide_all_prompts();
    }

    for (const auto& e : npc_ev) {
        std::ostringstream ss;
        ss << "{\"kind\":\"" << json_escape(e.kind)
           << "\",\"seat_id\":\"" << json_escape(e.seat_id)
           << "\",\"mood\":\"" << json_escape(e.mood)
           << "\",\"line\":\"" << json_escape(e.line)
           << "\",\"chip_delta\":" << e.chip_delta << "}";
        g_host->emit_event(g_host->ctx, sv("vicefix:casino_npc_event"), sv(ss.str()), VISE_EVENT_EMIT_NONE);
    }

    if (res.dirty) {
        casino_hide_all_prompts();
        if (res.poker_billionaire_win || res.hit_jackpot) {
            g_ach.unlock_milestone(109); // ViceFix milestone: Sovereign High Roller
        }
        std::ostringstream ss;
        ss << "{\"game\":\"" << json_escape(res.game)
           << "\",\"table_id\":\"" << json_escape(res.table_id)
           << "\",\"chip_delta\":" << res.chip_delta
           << ",\"jackpot_pool\":" << res.jackpot_pool
           << ",\"hit_jackpot\":" << (res.hit_jackpot ? "true" : "false")
           << ",\"poker_billionaire_win\":" << (res.poker_billionaire_win ? "true" : "false")
           << ",\"pool_won\":" << (res.pool_won ? "true" : "false")
           << ",\"total_wagered\":" << res.total_wagered
           << ",\"poker_hands_played\":" << res.poker_hands_played
           << ",\"poker_hands_won\":" << res.poker_hands_won
           << ",\"session_closed\":" << (res.session_closed ? "true" : "false") << "}";
        g_host->emit_event(g_host->ctx, sv("vicefix:casino_result"), sv(ss.str()), VISE_EVENT_EMIT_NONE);
    }
}

struct CachedPhoneAppInfo {
    uint32_t id = 0;
    uint32_t tile_id = 0;
    uint32_t label_hash = 0;
    uint64_t icon_key = 0;
    bool custom = false;
    std::string name;
};
static uint32_t g_phone_settings_clone_id = 0;
static uint32_t g_phone_last_page_index = 0;
static uint32_t g_phone_last_page_count = 1;
static std::string g_phone_settings_label = "Settings";
static std::vector<CachedPhoneAppInfo> g_known_phone_apps;

static void cache_phone_home_apps(const vise_gameui_phone_home_v1& home,
                                  const vise_gameui_phone_grid_v1* grid) {
    for (uint32_t i = 0; i < home.count && i < VISE_GAMEUI_PHONE_HOME_MAX; ++i) {
        const auto& a = home.apps[i];
        uint64_t ik = (grid && a.slot < grid->count) ? grid->tiles[a.slot].icon_key : 0ULL;
        bool updated = false;
        for (auto& k : g_known_phone_apps) {
            if ((a.id != 0u && k.id == a.id) ||
                (!a.custom && !k.custom && a.tile_id != 0u && k.tile_id == a.tile_id)) {
                k.id = a.id;
                k.tile_id = a.tile_id;
                k.label_hash = a.label_hash;
                if (ik != 0ULL) k.icon_key = ik;
                k.custom = (a.custom != 0);
                if (a.display_name[0] != '\0') k.name = a.display_name;
                updated = true;
                break;
            }
        }
        if (!updated && (a.id != 0u || a.tile_id != 0u)) {
            CachedPhoneAppInfo info;
            info.id = a.id;
            info.tile_id = a.tile_id;
            info.label_hash = a.label_hash;
            info.icon_key = ik;
            info.custom = (a.custom != 0);
            info.name = a.display_name;
            g_known_phone_apps.push_back(std::move(info));
        }
    }
}

static bool is_stock_settings_phone_app(const vise_gameui_phone_app_v1& app) {
    if (app.custom) return false;
    std::string nm = to_lower(app.display_name);
    return (app.tile_id == vicefix_pm::STOCK_PHONE_SETTINGS_TILE_ID ||
            app.label_hash == vicefix_pm::STOCK_PHONE_SETTINGS_LBL_HASH ||
            nm == "settings" || nm == "configurações" || nm == "configuraciones" ||
            nm == "paramètres" || nm == "einstellungen" || nm == "impostazioni" ||
            nm == "ustawienia" || nm == "настройки" || nm == "설정" || nm == "設定" ||
            nm == "设置" || nm == "ayarlar");
}

static void tick_phone_settings_order() {
    // Retire duplicate third-party "Boat Hoes" / "ViceGarage" phone tiles so ONLY our exact
    // 4 unified Sunshine-grammar apps (Sunshine, Motors, Marine, Aviation) ever appear on the phone.
    // All ViceGarage / ViceGarageBoats garages & marinas stay 100% live inside Sunshine & Marine!
    auto retire_redundant_phone_apps = [&](const vise_gameui_phone_home_v1& home) -> bool {
        if (!gui_has(g_gui.phone_app_remove, offsetof(vise_gameui_api_v1, phone_app_remove))) return false;
        bool removed_any = false;
        for (uint32_t i = 0; i < home.count && i < VISE_GAMEUI_PHONE_HOME_MAX; ++i) {
            const auto& app = home.apps[i];
            if (!app.custom || app.id == 0u || app.id == g_phone_settings_clone_id) continue;
            std::string nm = to_lower(app.display_name);
            if (nm == "boat hoes" || nm.find("boathoes") != std::string::npos ||
                nm == "vicegarage" || nm == "vice garage" || nm == "realty") {
                if (g_gui.phone_app_remove(g_gui.ctx, app.id) == VISE_OK) {
                    removed_any = true;
                    if (g_host && g_host->log) {
                        char buf[192];
                        std::snprintf(buf, sizeof(buf),
                            "[ViceFix Phone] Retired duplicate third-party tile '%s' (id=0x%08X) — unified inside Sunshine/Marine",
                            app.display_name, app.id);
                        g_host->log(g_host->ctx, VISE_LOG_INFO, sv(buf));
                    }
                }
            }
        }
        return removed_any;
    };

    if (!gui_has(g_gui.phone_screen_state, offsetof(vise_gameui_api_v1, phone_screen_state))) return;
    vise_gameui_phone_state_v1 pst{};
    pst.size = sizeof(pst);
    if (g_gui.phone_screen_state(g_gui.ctx, &pst) != VISE_OK || !pst.home_active) {
        vicefix_pm::g_st.vise_reordered_active = false;
        vicefix_pm::g_st.last_phone_grid_sig = 0;
        return;
    }

    // Drain any launch notifications from our native stock Settings clone so its counter never fills.
    if (g_phone_settings_clone_id != 0u &&
        gui_has(g_gui.phone_app_poll, offsetof(vise_gameui_api_v1, phone_app_poll))) {
        uint32_t opened_clone = 0;
        g_gui.phone_app_poll(g_gui.ctx, g_phone_settings_clone_id, &opened_clone);
    }

    static uint64_t s_last_fill_gen = 0;
    static uint64_t s_last_chg_gen = 0;
    static uint64_t s_last_prune_ms = 0;
    static bool s_logged_settings_tile = false;
    const uint64_t now_ms = GetTickCount64();
    const bool periodic_sync = (now_ms - s_last_prune_ms >= 900u);
    const bool need_scan = periodic_sync ||
                           (pst.home_fill_generation != s_last_fill_gen) ||
                           (pst.home_change_generation != s_last_chg_gen) ||
                           (vicefix_pm::g_st.phone_settings_icon_key.load(std::memory_order_relaxed) == 0);

    if (need_scan &&
        gui_has(g_gui.phone_home_apps, offsetof(vise_gameui_api_v1, phone_home_apps)) &&
        gui_has(g_gui.phone_grid_snapshot, offsetof(vise_gameui_api_v1, phone_grid_snapshot))) {
        s_last_fill_gen = pst.home_fill_generation;
        s_last_chg_gen = pst.home_change_generation;
        if (periodic_sync) s_last_prune_ms = now_ms;

        // Bracket VISE calls with ScopedPhoneGridRestore so VISE's `[stock_count..count)` custom
        // slot invariant is 100% preserved and `phone_home_apps()` / `phone_app_add_clone()` succeed!
        vicefix_pm::ScopedPhoneGridRestore restore_guard;

        vise_gameui_phone_home_v1 home{};
        vise_gameui_phone_grid_v1 grid{};
        grid.size = sizeof(grid);
        if (g_gui.phone_home_apps(g_gui.ctx, &home) == VISE_OK) {
            bool g_ok = (g_gui.phone_grid_snapshot(g_gui.ctx, &grid) == VISE_OK);
            g_phone_last_page_index = home.page_index;
            g_phone_last_page_count = std::max(1u, home.page_count);

            if (retire_redundant_phone_apps(home)) {
                restore_guard.discard();
                if (g_gui.phone_home_apps(g_gui.ctx, &home) == VISE_OK) {
                    g_ok = (g_gui.phone_grid_snapshot(g_gui.ctx, &grid) == VISE_OK);
                    g_phone_last_page_index = home.page_index;
                    g_phone_last_page_count = std::max(1u, home.page_count);
                }
            }
            cache_phone_home_apps(home, g_ok ? &grid : nullptr);

            // Discover stock "Settings" phone tile's exact tile_id, label & icon_key from the live grid
            for (uint32_t i = 0; i < home.count && i < VISE_GAMEUI_PHONE_HOME_MAX; ++i) {
                const auto& app = home.apps[i];
                if (!is_stock_settings_phone_app(app)) continue;
                vicefix_pm::g_st.phone_settings_app_id.store(app.tile_id, std::memory_order_release);
                if (app.display_name[0] != '\0') g_phone_settings_label = app.display_name;
                uint64_t found_icon = 0;
                if (g_ok) {
                    if (app.slot < grid.count) {
                        found_icon = grid.tiles[app.slot].icon_key;
                    } else {
                        for (uint32_t g = 0; g < grid.count; ++g) {
                            if (grid.tiles[g].app_id == app.tile_id && grid.tiles[g].label_hash == app.label_hash) {
                                found_icon = grid.tiles[g].icon_key;
                                break;
                            }
                        }
                    }
                }
                if (found_icon != 0) {
                    vicefix_pm::g_st.phone_settings_icon_key.store(found_icon, std::memory_order_release);
                }
                if (!s_logged_settings_tile && g_host && g_host->log) {
                    s_logged_settings_tile = true;
                    char buf[200];
                    std::snprintf(buf, sizeof(buf),
                        "[ViceFix Phone] Found stock Settings tile (slot=%u/%u, page=%u/%u, tile_id=0x%08X, icon=0x%016llX)",
                        app.slot, home.count, home.page_index + 1u, std::max(1u, home.page_count),
                        app.tile_id, static_cast<unsigned long long>(found_icon));
                    g_host->log(g_host->ctx, VISE_LOG_INFO, sv(buf));
                }
                break;
            }

            // PH-04 Multi-Page Native Clone: when custom apps overflow to Page 2+, register a native
            // VISE stock-app clone of Settings (`0xA4FEB6F7`) at the VERY END of VISE's custom app list!
            // VISE places it natively at the VERY LAST slot of the final page (after Sunshine/Motors/
            // Marine/Aviation), clicking it opens real stock Settings, and Page 2 needs ZERO grid edits!
            if (g_phone_last_page_count > 1u && g_phone_settings_clone_id == 0u &&
                gui_has(g_gui.phone_app_add_clone, offsetof(vise_gameui_api_v1, phone_app_add_clone))) {
                uint32_t stock_tid = vicefix_pm::g_st.phone_settings_app_id.load(std::memory_order_acquire);
                if (stock_tid == 0u) stock_tid = vicefix_pm::STOCK_PHONE_SETTINGS_TILE_ID;
                uint64_t icon_key = vicefix_pm::g_st.phone_settings_icon_key.load(std::memory_order_acquire);
                if (icon_key == 0ULL) icon_key = vicefix_pm::STOCK_PHONE_SETTINGS_ICON_KEY;
                const char* lbl = g_phone_settings_label.empty() ? "Settings" : g_phone_settings_label.c_str();
                uint32_t cid = 0;
                if (g_gui.phone_app_add_clone(g_gui.ctx, "vf_settings_last", lbl, icon_key, stock_tid, &cid) == VISE_OK && cid != 0u) {
                    g_phone_settings_clone_id = cid;
                    vicefix_pm::g_st.phone_settings_clone_id.store(cid, std::memory_order_release);
                    restore_guard.discard(); // VISE synchronously synced multipage on this live open!
                    if (g_host && g_host->log) {
                        char buf[220];
                        std::snprintf(buf, sizeof(buf),
                            "[ViceFix Phone] Registered final-page Settings clone (id=0x%08X, stock=0x%08X, icon=0x%016llX, label='%s')",
                            cid, stock_tid, static_cast<unsigned long long>(icon_key), lbl);
                        g_host->log(g_host->ctx, VISE_LOG_INFO, sv(buf));
                    }
                    if (g_gui.phone_home_apps(g_gui.ctx, &home) == VISE_OK) {
                        g_phone_last_page_index = home.page_index;
                        g_phone_last_page_count = std::max(1u, home.page_count);
                    }
                }
            } else if (g_phone_last_page_count <= 1u && g_phone_settings_clone_id != 0u &&
                       gui_has(g_gui.phone_app_remove, offsetof(vise_gameui_api_v1, phone_app_remove))) {
                g_gui.phone_app_remove(g_gui.ctx, g_phone_settings_clone_id);
                g_phone_settings_clone_id = 0u;
                vicefix_pm::g_st.phone_settings_clone_id.store(0u, std::memory_order_release);
                restore_guard.discard();
            }
        }
    }

    vicefix_pm::tick_phone_settings_order(g_phone_last_page_index, g_phone_last_page_count,
                                          g_phone_settings_clone_id != 0u);
}

static void tick_vicefix_lab() {
    if (!g_lab.active.load(std::memory_order_relaxed)) return;
    g_lab.maintain_background_window(find_game_hwnd());

    // 1. Pump queued native GTA VI control pulses (works 100% unfocused via PAD::SET_CONTROL_VALUE_NEXT_FRAME!)
    if (g_host && g_host->invoke_native) {
        std::vector<vicefix_lab::ControlPulse> run_now;
        {
            std::lock_guard<std::mutex> lk(g_lab.q_mtx);
            for (auto it = g_lab.control_pulses.begin(); it != g_lab.control_pulses.end();) {
                run_now.push_back(*it);
                if (--it->frames_left <= 0) it = g_lab.control_pulses.erase(it);
                else ++it;
            }
        }
        for (const auto& cp : run_now) {
            for (uint64_t pad_idx : { 0ull, 2ull }) {
                vise_native_ctx_v1 c{}; c.size = sizeof(c); c.arg_count = 3;
                c.args[0] = pad_idx;
                c.args[1] = static_cast<uint64_t>(cp.action_hash);
                c.args[2] = f32_cell(cp.value);
                g_host->invoke_native(g_host->ctx, H_SET_CONTROL_VALUE, &c);
            }
        }
    }

    // 2. Process script-thread Lab RPC requests (`phone`, `pause.open`, `control`, `focus`)
    while (auto req = g_lab.pop_request()) {
        gta6ui::JVal root;
        gta6ui::JParser p(req->raw_json);
        if (!p.parse(root) || root.kind != gta6ui::JVal::JOBJ) {
            vicefix_lab::LabServer::complete_request(req, "{\"ok\":false,\"error\":\"bad_json\"}");
            continue;
        }
        auto gs = [&](const char* k, const std::string& def = {}) -> std::string {
            const auto* v = root.get(k); return v ? v->as_str(def) : def;
        };
        auto gi = [&](const char* k, int def = 0) -> int {
            const auto* v = root.get(k); return v ? static_cast<int>(std::llround(v->as_num(def))) : def;
        };

        std::string cmd = to_lower(gs("cmd"));
        std::string op  = to_lower(gs("op"));
        std::ostringstream out;

        if (cmd == "control") {
            uint32_t h = 0;
            std::string act = gs("action");
            if (act.size() > 2 && act[0] == '0' && (act[1] == 'x' || act[1] == 'X')) {
                h = static_cast<uint32_t>(std::strtoul(act.c_str(), nullptr, 16));
            } else if (!act.empty()) {
                h = joaat_lower(act.c_str());
            }
            int frames = std::clamp(gi("frames", 2), 1, 90);
            float val = static_cast<float>(root.get("value") ? root.get("value")->as_num(1.0) : 1.0);
            if (h != 0) g_lab.enqueue_control(h, frames, val);
            out << "{\"ok\":" << (h != 0 ? "true" : "false") << ",\"hash\":\"0x" << std::hex << std::uppercase << h << std::dec << "\",\"frames\":" << frames << "}";
        } else if (cmd == "pause") {
            if (op == "open") {
                g_lab.enqueue_control(joaat_lower("INPUT_FRONTEND_PAUSE"), 2, 1.0f);
                out << "{\"ok\":true,\"op\":\"open\"}";
            } else if (op == "close") {
                bool closed = false;
                if (gui_has(g_gui.pause_close, offsetof(vise_gameui_api_v1, pause_close))) {
                    closed = (g_gui.pause_close(g_gui.ctx) == VISE_OK);
                }
                out << "{\"ok\":" << (closed ? "true" : "false") << ",\"op\":\"close\"}";
            } else {
                uint32_t pflags = 0;
                if (g_host && g_host->invoke_native) {
                    vise_native_ctx_v1 cp{}; cp.size = sizeof(cp); cp.arg_count = 0;
                    if (g_host->invoke_native(g_host->ctx, H_GET_PAUSE_FLAGS, &cp) == VISE_OK && cp.return_count > 0)
                        pflags = static_cast<uint32_t>(cp.returns[0] & 0xFFFFFFFFu);
                }
                out << "{\"ok\":true,\"pause_flags\":" << pflags
                    << ",\"reorders_done\":" << vicefix_pm::g_st.reorders_done
                    << ",\"icons_uploaded\":" << (vicefix_pm::g_st.icons_uploaded.load() ? "true" : "false") << "}";
            }
        } else if (cmd == "phone") {
            if (op == "open") {
                g_lab.enqueue_control(0x4CF871D0u, 4, 1.0f); // INPUT_PHONE
                out << "{\"ok\":true,\"op\":\"open\"}";
            } else if (op == "close") {
                g_lab.enqueue_control(0x308588E6u, 3, 1.0f); // INPUT_GAME_MENU_CANCEL
                out << "{\"ok\":true,\"op\":\"close\"}";
            } else if (op == "page_down") {
                g_lab.enqueue_control(joaat_lower("INPUT_PHONE_DOWN"), 3, 1.0f);
                g_lab.enqueue_control(joaat_lower("INPUT_CELLPHONE_DOWN"), 3, 1.0f);
                g_lab.enqueue_control(0x05CA7C52u, 3, 1.0f); // INPUT_FRONTEND_DOWN
                g_lab.enqueue_control(0x4403F97Fu, 3, 1.0f); // INPUT_GAME_MENU_DOWN
                out << "{\"ok\":true,\"op\":\"page_down\"}";
            } else if (op == "page_next") {
                // GTA VI 3D Phone home grid flips pages on RIGHT past column 4 (single clean 2-frame pulse)
                g_lab.enqueue_control(0x65F9EC5Bu, 2, 1.0f); // INPUT_GAME_MENU_RIGHT
                g_lab.enqueue_control(0xDEB34313u, 2, 1.0f); // INPUT_FRONTEND_RIGHT
                out << "{\"ok\":true,\"op\":\"page_next\"}";
            } else if (op == "open_app") {
                bool ok = false;
                std::string app_s = gs("app");
                uint32_t aid = static_cast<uint32_t>(gi("id", 0));
                if (gui_has(g_gui.phone_open_app, offsetof(vise_gameui_api_v1, phone_open_app))) {
                    // Temporarily restore VISE's pre-reorder grid so phone_open_app's internal
                    // phone_home_apps validation ALWAYS succeeds on both Page 1 and Page 2!
                    vicefix_pm::ScopedPhoneGridRestore restore_guard;
                    if (aid != 0u) {
                        ok = (g_gui.phone_open_app(g_gui.ctx, aid, nullptr) == VISE_OK);
                    }
                    if (!ok && !app_s.empty()) {
                        ok = (g_gui.phone_open_app(g_gui.ctx, 0u, app_s.c_str()) == VISE_OK);
                    }
                    // Also try RGVI (`rgvi_<id>`) and standalone ViceFix (`vf_<id>`) registration names directly!
                    if (!ok && !app_s.empty()) {
                        std::string lo = to_lower(app_s);
                        std::string pref_rgvi = "rgvi_" + lo;
                        std::string pref_vf   = "vf_" + lo;
                        ok = (g_gui.phone_open_app(g_gui.ctx, 0u, pref_rgvi.c_str()) == VISE_OK);
                        if (!ok) ok = (g_gui.phone_open_app(g_gui.ctx, 0u, pref_vf.c_str()) == VISE_OK);
                    }
                    if (!ok && !app_s.empty()) {
                        std::string needle = to_lower(app_s);
                        uint32_t resolved_id = 0;
                        vise_gameui_phone_home_v1 cur_home{};
                        if (gui_has(g_gui.phone_home_apps, offsetof(vise_gameui_api_v1, phone_home_apps)) &&
                            g_gui.phone_home_apps(g_gui.ctx, &cur_home) == VISE_OK) {
                            cache_phone_home_apps(cur_home, nullptr);
                            for (uint32_t i = 0; i < cur_home.count && i < VISE_GAMEUI_PHONE_HOME_MAX; ++i) {
                                if (cur_home.apps[i].custom && cur_home.apps[i].id != 0u &&
                                    to_lower(cur_home.apps[i].display_name).find(needle) != std::string::npos) {
                                    resolved_id = cur_home.apps[i].id;
                                    break;
                                }
                            }
                        }
                        if (resolved_id == 0u) {
                            for (const auto& k : g_known_phone_apps) {
                                if (k.custom && k.id != 0u && to_lower(k.name).find(needle) != std::string::npos) {
                                    resolved_id = k.id;
                                    break;
                                }
                            }
                        }
                        if (resolved_id != 0u) {
                            aid = resolved_id;
                            ok = (g_gui.phone_open_app(g_gui.ctx, resolved_id, nullptr) == VISE_OK);
                        }
                    }
                }
                out << "{\"ok\":" << (ok ? "true" : "false") << ",\"app\":\"" << vicefix_lab::json_esc(app_s) << "\",\"id\":" << aid << "}";
            } else { // list / state
                int32_t is_open = 0;
                if (gui_has(g_gui.phone_is_open, offsetof(vise_gameui_api_v1, phone_is_open))) {
                    g_gui.phone_is_open(g_gui.ctx, &is_open);
                }
                // Capture actual visually rendered tiles BEFORE restoring VISE's pre-reorder layout!
                vicefix_pm::PhoneTileSnapshot live_snaps[32]{};
                uint32_t live_cnt = 0;
                const bool had_reordered = vicefix_pm::g_st.vise_reordered_active;
                const bool have_live = had_reordered && vicefix_pm::read_live_phone_grid_seh(live_snaps, live_cnt);

                vise_gameui_phone_home_v1 home{};
                vise_gameui_phone_grid_v1 grid{}; grid.size = sizeof(grid);
                bool h_ok = false;
                bool g_ok = false;
                {
                    vicefix_pm::ScopedPhoneGridRestore restore_guard;
                    h_ok = gui_has(g_gui.phone_home_apps, offsetof(vise_gameui_api_v1, phone_home_apps)) &&
                           g_gui.phone_home_apps(g_gui.ctx, &home) == VISE_OK;
                    g_ok = gui_has(g_gui.phone_grid_snapshot, offsetof(vise_gameui_api_v1, phone_grid_snapshot)) &&
                           g_gui.phone_grid_snapshot(g_gui.ctx, &grid) == VISE_OK;
                    if (h_ok) {
                        g_phone_last_page_index = home.page_index;
                        g_phone_last_page_count = std::max(1u, home.page_count);
                        cache_phone_home_apps(home, g_ok ? &grid : nullptr);
                    }
                }
                out << "{\"ok\":true,\"phone_open\":" << (is_open ? "true" : "false")
                    << ",\"h_ok\":" << (h_ok ? "true" : "false")
                    << ",\"page_index\":" << (h_ok ? home.page_index : g_phone_last_page_index)
                    << ",\"page_count\":" << (h_ok ? home.page_count : g_phone_last_page_count)
                    << ",\"focused_index\":" << (g_ok ? grid.focused_index : -1)
                    << ",\"phone_reorders_done\":" << vicefix_pm::g_st.phone_reorders_done
                    << ",\"clone_id\":" << g_phone_settings_clone_id
                    << ",\"apps\":[";
                if (h_ok && have_live && live_cnt > 0) {
                    // Report exact visually rendered reordered tiles (e.g. Page 1 with Settings hidden),
                    // enriched with VISE's authoritative id/custom/name/icon metadata!
                    uint32_t emitted = 0;
                    for (uint32_t s = 0; s < live_cnt; ++s) {
                        const auto& lt = live_snaps[s];
                        if (lt.visible == 0 || lt.app_id == 0u) continue;
                        uint32_t aid_out = lt.app_id;
                        uint32_t tid_out = lt.app_id;
                        bool is_cust = false;
                        std::string nm_out;
                        uint64_t ik_out = lt.icon_key;
                        bool matched = false;
                        for (uint32_t i = 0; i < home.count && i < VISE_GAMEUI_PHONE_HOME_MAX; ++i) {
                            const auto& a = home.apps[i];
                            if (a.tile_id == lt.app_id && (a.label_hash == lt.label_hash || a.label_hash == 0u)) {
                                aid_out = a.id;
                                tid_out = a.tile_id;
                                is_cust = (a.custom != 0);
                                nm_out = a.display_name;
                                if (ik_out == 0ULL && g_ok && a.slot < grid.count) ik_out = grid.tiles[a.slot].icon_key;
                                matched = true;
                                break;
                            }
                        }
                        if (!matched) {
                            for (const auto& k : g_known_phone_apps) {
                                if (k.tile_id == lt.app_id || k.id == lt.app_id) {
                                    aid_out = k.id ? k.id : lt.app_id;
                                    tid_out = k.tile_id ? k.tile_id : lt.app_id;
                                    is_cust = k.custom;
                                    nm_out = k.name;
                                    if (ik_out == 0ULL) ik_out = k.icon_key;
                                    break;
                                }
                            }
                        }
                        if (emitted++ > 0) out << ",";
                        char hx[32], ix[32];
                        std::snprintf(hx, sizeof(hx), "0x%08X", aid_out);
                        std::snprintf(ix, sizeof(ix), "0x%016llX", static_cast<unsigned long long>(ik_out));
                        out << "{\"slot\":" << s << ",\"id\":\"" << hx
                            << "\",\"tile_id\":" << tid_out
                            << ",\"custom\":" << (is_cust ? "true" : "false")
                            << ",\"name\":\"" << vicefix_lab::json_esc(nm_out)
                            << "\",\"icon\":\"" << ix << "\"}";
                    }
                } else if (h_ok) {
                    for (uint32_t i = 0; i < home.count && i < VISE_GAMEUI_PHONE_HOME_MAX; ++i) {
                        const auto& a = home.apps[i];
                        uint64_t ik = (g_ok && a.slot < grid.count) ? grid.tiles[a.slot].icon_key : 0ULL;
                        if (i > 0) out << ",";
                        char hx[32], ix[32];
                        std::snprintf(hx, sizeof(hx), "0x%08X", a.id);
                        std::snprintf(ix, sizeof(ix), "0x%016llX", static_cast<unsigned long long>(ik));
                        out << "{\"slot\":" << a.slot << ",\"id\":\"" << hx
                            << "\",\"tile_id\":" << a.tile_id
                            << ",\"custom\":" << (a.custom ? "true" : "false")
                            << ",\"name\":\"" << vicefix_lab::json_esc(a.display_name)
                            << "\",\"icon\":\"" << ix << "\"}";
                    }
                }
                out << "]}";
            }
        } else if (cmd == "focus") {
            if (op == "hold") {
                int ms = std::clamp(gi("ms", 1800), 100, 15000);
                g_lab.virtual_focus_until_ms.store(GetTickCount64() + static_cast<uint64_t>(ms), std::memory_order_release);
                out << "{\"ok\":true,\"op\":\"hold\",\"ms\":" << ms << "}";
            } else if (op == "release") {
                g_lab.virtual_focus_until_ms.store(0u, std::memory_order_release);
                out << "{\"ok\":true,\"op\":\"release\"}";
            } else if (op == "trigger") {
                std::string tid = gs("id");
                int slot = std::max(1, gi("slot", 1));
                if (!tid.empty() && g_host && g_host->emit_event) {
                    std::ostringstream ev;
                    ev << "{\"id\":\"" << vicefix_lab::json_esc(tid) << "\",\"slot\":" << slot << "}";
                    g_host->emit_event(g_host->ctx, sv("leonida_focus:pressed"), sv(ev.str()), VISE_EVENT_EMIT_NONE);
                    out << "{\"ok\":true,\"triggered\":\"" << vicefix_lab::json_esc(tid) << "\",\"slot\":" << slot << "}";
                } else {
                    out << "{\"ok\":false,\"error\":\"missing_id\"}";
                }
            } else { // list all registered focus targets + live distance
                uint64_t me_lo = 0, me_hi = 0;
                float px = 0, py = 0, pz = 0;
                bool has_me = native_player_ped(me_lo, me_hi) && native_ent_coords(me_lo, me_hi, px, py, pz);
                std::lock_guard<std::mutex> flk(g_focus.mtx);
                out << "{\"ok\":true,\"active_id\":\"" << vicefix_lab::json_esc(g_focus.active_id)
                    << "\",\"active_prompts\":" << g_focus.prompts.size() << ",\"targets\":[";
                bool first = true;
                for (const auto& kv : g_focus.targets) {
                    const auto& t = kv.second;
                    float tx = t.fx, ty = t.fy, tz = t.fz;
                    bool has_p = t.has_pos;
                    const bool live_entity = (t.ent_lo || t.ent_hi) && native_ent_exists(t.ent_lo, t.ent_hi)
                        && native_ent_coords(t.ent_lo, t.ent_hi, tx, ty, tz);
                    if (live_entity) {
                        has_p = true;
                    }
                    float dist = (has_me && has_p) ? std::sqrt((tx - px) * (tx - px) + (ty - py) * (ty - py) + (tz - pz) * (tz - pz)) : -1.0f;
                    if (!first) out << ",";
                    first = false;
                    out << "{\"id\":\"" << vicefix_lab::json_esc(t.id) << "\",\"dist\":" << dist
                        << ",\"x\":" << tx << ",\"y\":" << ty << ",\"z\":" << tz
                        << ",\"live_entity\":" << (live_entity ? "true" : "false")
                        << ",\"enabled\":[";
                    for (size_t i = 0; i < t.actions.size(); ++i) {
                        if (i > 0) out << ",";
                        out << (t.actions[i].enabled ? "true" : "false");
                    }
                    out << "],\"actions\":[";
                    for (size_t i = 0; i < t.actions.size(); ++i) {
                        if (i > 0) out << ",";
                        out << "\"" << vicefix_lab::json_esc(t.actions[i].label) << "\"";
                    }
                    out << "]}";
                }
                out << "]}";
            }
        } else if (cmd == "casino") {
            std::string sc_out;
            {
                std::lock_guard<std::mutex> lk(g_casino_mtx);
                if (op == "close") {
                    if (g_casino_ui.active != vicefix_casino::ActiveGame::None) {
                        sc_out = g_casino_ui.build_scene_json();
                        g_casino_ui.close_and_commit();
                    }
                    out << "{\"ok\":true,\"op\":\"close\"}";
                } else if (op == "action") {
                    std::string btn = to_lower(gs("button", "a"));
                    uint32_t act_h = vicefix_casino::CasinoUiController::kActA;
                    if (btn == "x") act_h = vicefix_casino::CasinoUiController::kActX;
                    else if (btn == "y") act_h = vicefix_casino::CasinoUiController::kActY;
                    else if (btn == "b") act_h = vicefix_casino::CasinoUiController::kActB;
                    bool ok_act = (g_casino_ui.active != vicefix_casino::ActiveGame::None);
                    if (ok_act) {
                        g_casino_ui.trigger_prompt_action(act_h);
                        sc_out = g_casino_ui.build_scene_json();
                    }
                    out << "{\"ok\":" << (ok_act ? "true" : "false") << ",\"button\":\"" << vicefix_lab::json_esc(btn) << "\"}";
                } else { // state
                    bool is_act = (g_casino_ui.active != vicefix_casino::ActiveGame::None);
                    std::string tid = g_casino_ui.active_table_id();
                    int gcode = static_cast<int>(g_casino_ui.active);
                    out << "{\"ok\":true,\"active\":" << (is_act ? "true" : "false")
                        << ",\"game_code\":" << gcode
                        << ",\"table_id\":\"" << vicefix_lab::json_esc(tid) << "\"";
                    if (is_act) out << ",\"scene\":" << g_casino_ui.build_scene_json();
                    out << "}";
                }
            }
            if (!sc_out.empty() && g_host && g_host->emit_event) {
                g_host->emit_event(g_host->ctx, sv("vicefix:casino_scene"), sv(sc_out), VISE_EVENT_EMIT_NONE);
            }
        } else {
            out << "{\"ok\":false,\"error\":\"unsupported_cmd:" << vicefix_lab::json_esc(cmd) << "\"}";
        }
        vicefix_lab::LabServer::complete_request(req, out.str());
    }
}

static void VISE_CALL on_bridge_tick(void* /*user*/, double /*dt*/) {
    if (!g_host) return;
    xbsx_icons::tick_extract_once();
    poll_all_native_settings_pages();
    tick_achievements_and_saves_and_notices();
    tick_pause_and_safety_guards();
    tick_phone_settings_order();
    tick_casino_bridge();
    tick_ui_lock_broadcast();
    tick_vicefix_lab();
    poll_homestead_ledger();
    tick_disable_idle_camera();
    tick_native_speech_queue();
    tick_focus_coordinator();
    tick_native_menu_surface();

    if (!g_host->emit_event) return;
    if (!g_mouse_active.load(std::memory_order_relaxed)) return;
    if (g_pause_page_open.load(std::memory_order_relaxed)) return;

    ensure_mouse_hook();
    HWND hw = find_game_hwnd();
    if (!hw) return;

    bool fg = (GetForegroundWindow() == hw);
    RECT cr{}; GetClientRect(hw, &cr);
    int cw = std::max(1, static_cast<int>(cr.right - cr.left));
    int ch = std::max(1, static_cast<int>(cr.bottom - cr.top));

    POINT pt{cw / 2, ch / 2};
    if (GetCursorPos(&pt)) ScreenToClient(hw, &pt);
    int mx = std::clamp(static_cast<int>(pt.x), 0, cw);
    int my = std::clamp(static_cast<int>(pt.y), 0, ch);
    bool moved = (g_last_mx >= 0) && (std::abs(mx - g_last_mx) > 1 || std::abs(my - g_last_my) > 1);
    g_last_mx = mx; g_last_my = my;

    g_menu.cursor_nx = static_cast<float>(mx) / static_cast<float>(cw);
    g_menu.cursor_ny = static_cast<float>(my) / static_cast<float>(ch);

    bool lmb = fg && ((GetAsyncKeyState(VK_LBUTTON) & 0x8000) != 0);
    bool rmb = fg && ((GetAsyncKeyState(VK_RBUTTON) & 0x8000) != 0);
    int wheel = g_wheel_accum.exchange(0, std::memory_order_relaxed);

    char buf[220];
    std::snprintf(buf, sizeof(buf),
        "{\"x\":%d,\"y\":%d,\"w\":%d,\"h\":%d,\"lmb\":%s,\"rmb\":%s,\"wheel\":%d,\"moved\":%s}",
        mx, my, cw, ch, lmb ? "true" : "false", rmb ? "true" : "false", wheel, moved ? "true" : "false");
    g_host->emit_event(g_host->ctx, sv("modmgr:mouse"), sv(buf), VISE_EVENT_EMIT_NONE);
}

// ---------------------------------------------------------------------------
// Mod Metadata & Portable Inventory Scanner
// ---------------------------------------------------------------------------
struct ModMeta {
    const char* title;
    const char* category;
    const char* summary;
    const char* controls;
    const char* config_tab;
    const char* preview_img;
    bool protected_core;
};

static ModMeta lookup_meta(const std::string& file_lo, const std::string& kind) {
    if (file_lo == "homestead.dll")
        return {"Homestead Real Estate", "Real Estate", "18 buyable apartments, houses & mansions, 20 safehouse garages, interior decorating & home yards.", "Walk to For Sale signs or press H on foot (L3+R3 on pad).", "world", "leonida_icons/card_realty.png", false};
    if (file_lo == "mfgunlocker.dll")
        return {"DLSS Multi Frame Gen", "Graphics", "NVIDIA DLSS Multi Frame Generation unlocker (2x/3x/4x).", "Backspace toggles MFG overlay.", "", "", false};
    if (file_lo == "classic_mode_vise.asi")
        return {"Classic Mode & Freedom", "Gameplay", "Draw weapons anywhere indoors, shoot anybody (mission-safe) & Professional profile lock.", "Configure live in Gameplay tab.", "freedom", "leonida_icons/card_dealers.png", false};
    if (file_lo == "freedom_control.luau")
        return {"Criminal Profile & Freedom UI", "Gameplay", "Locks Jason & Lucia Criminal Profile to Professional; live-syncs mission-safe combat.", "Configure live in Gameplay tab or Pause > Mods.", "freedom", "leonida_icons/card_dealers.png", false};
    if (file_lo == "leonida_dealers.luau")
        return {"Leonida Tiered Dealerships", "Dealerships", "9 tiered physical dealerships & realty brokerages with living GTA VI NPCs, native voices & physical vehicle storage.", "Focus on salespeople (LT / Right-Click) at showroom icons.", "world", "leonida_icons/card_dealers.png", false};
    if (file_lo == "leonida_sleep.luau")
        return {"Sleep In Any Bed", "Immersion", "Sleep in any of 74 verified GTA VI bed, bunk & mattress props with smooth rest & stamina recovery.", "Approach any bed and press the native interact prompt.", "world", "leonida_icons/card_hotels.png", false};
    if (file_lo == "leonida_safehouses.luau")
        return {"Leonida Safehouses", "Real Estate", "Multi-bay garages (61 car bays + 7 boat moorings), working beds & stocked kitchens across all 18 Homestead homes.", "Visit your owned homes' parking spots, beds & kitchens.", "world", "leonida_icons/card_realty.png", false};
    if (file_lo == "leonida_rv.luau")
        return {"RV Campers & Cabin Yachts", "Immersion", "Buyable & sleepable RVs (Moocher, Journey, Trotter, Voyager) and cabin superyachts with bed rest, galley snacks & wardrobe.", "Stop in any RV or cabin yacht to access Living Quarters.", "world", "leonida_icons/card_dealers.png", false};
    if (file_lo == "leonida_world_life.luau")
        return {"Tallaloko Resort VIP", "World", "Tallaloko Lakeside Resort $100,000 lifetime VIP membership with concierge rest, resort dining & VIP valet.", "Focus on the Tallaloko Resort concierge NPC.", "world", "leonida_icons/card_hotels.png", false};
    if (file_lo == "leonida_boards.luau")
        return {"Skateboarding & Surfing", "Activities", "Ride street, cruiser & pro skateboards and surf ocean swells across Vice Beach with carve physics & tricks.", "Pick up a board at surf/skate shops or focus on your board.", "world", "", false};
    if (file_lo == "leonida_coop.luau")
        return {"Leonida Co-Op Multiplayer", "Multiplayer", "Up to 6-player shared-world co-op with live peer sync, 3D spatial voice chat & spectate.", "Press F9 (or LB + D-Pad Right) to open Co-Op session controls.", "system", "", false};
    if (file_lo == "leonida_drugs.luau")
        return {"High Estate Grow & Street Trade", "Gameplay", "Buy grow properties, cultivate crops, process stock & manage street-level deals across Leonida.", "Visit High Estate locations or check the map for grow sites.", "world", "", false};
    if (file_lo == "leonida_enhancements.luau")
        return {"Leonida Immersion & World Engine", "Core", "Core VicePlus immersion engine: living NPCs, native focus interactions, voices & world polish.", "Runs automatically in the background.", "world", "", true};
    if (file_lo == "leonida_horses.luau")
        return {"Leonida Horses & Stables", "Companions", "Adopt, stable, bond with, feed, brush & ride horses across Leonida ranches & trails.", "Visit Leonida ranches and focus (LT / Right-Click) on stable hands or horses.", "world", "", false};
    if (file_lo == "leonida_jobs.luau")
        return {"ViceJobs & RydeMe Dispatch", "Jobs", "10 interactive Leonida professions including RydeMe rideshare, taxi, delivery, EMS, tow & bounty work.", "Accept jobs in-world or toggle duty at workplace NPCs.", "world", "", false};
    if (file_lo == "vicefix_coop.asi")
        return {"VicePlus Co-Op Network Bridge", "Core", "UDP peer synchronization & 3D spatial voice mixer for Leonida Co-Op.", "Automatic runtime.", "", "", true};
    if (file_lo == "vicefix_phone.asi")
        return {"VicePlus 3D Phone Host", "Core", "Standalone HiDPI WebView2 host rendering Sunshine, Motors, Marine & Aviation on the 3D phone.", "Automatic runtime.", "", "", true};
    if (file_lo == "leonida_casino.luau")
        return {"Vice City Casino & Games", "Casino", "Full walk-in Vice City Casino with RDR2-grade Billionaire Texas Hold'em Poker, Blackjack, Roulette, Slots, Craps, Baccarat, 8-Ball Pool & VIP Bar.", "Walk into the Vice City Casino west concourse or upper VIP promenade.", "world", "leonida_icons/card_hotels.png", false};
    if (file_lo == "leonida_casino_heist.luau")
        return {"Casino Vault & Armored Route", "Casino", "Live CCTV cameras, disableable alarm, Cashier/ATM/Safe/Vault robberies & scheduled Armored Truck convoy route.", "Scope CCTV, breach the NW Security Office, or intercept the Armored Truck.", "world", "leonida_icons/card_dealers.png", false};
    if (file_lo == "leonida_benchmark.luau")
        return {"Graphics Benchmark Engine", "System", "Locked 4-scene 60-second benchmark tour with live DX12 Avg FPS, 1% Low, 0.1% Low & JSON report logging.", "Launch from Pause > Graphics > Run Graphics Benchmark.", "system", "", true};
    if (file_lo == "leonida_achievements.luau")
        return {"VicePlus Achievements Tracker", "System", "Tracks all 55 GTA VI achievements (1,000G) + 10 VicePlus milestones with native GTA VI notifications.", "View in Pause > Achievements.", "system", "", true};
    if (file_lo == "nativefirstperson.asi")
        return {"Total First Person (NativeFirstPerson)", "Camera", "Native 1P camera, custom KBM/controller shortcuts (F6 / LB+View), independent FOVs (70-150 deg) & cover auto-3P.", "Press F6 (or LB+View / Camera Menu Y); configure in Configs & 1P tab.", "system", "", false};
    if (file_lo == "nativequit.asi")
        return {"Native Quit (Pause > Quit Game)", "System", "Adds GTA VI's native Pause > Quit Game option with full-screen confirmation alert & Save and Quit.", "Open Pause > Quit Game; configure in Configs & 1P tab.", "system", "", false};
    if (file_lo == "leonida_vg_sunshine_bridge.luau")
        return {"Unified Sunshine Garage Bridge", "Garages", "Unifies ViceGarage Mega-Lots & Marinas seamlessly inside the native Sunshine phone app without duplicate tiles.", "Open Jason/Lucia's Phone > Sunshine.", "world", "leonida_icons/card_garages.png", true};
    if (file_lo == "leonida_hotels.luau")
        return {"Leonida Hotels & Motels", "Immersion", "Rent real walk-in hotel suites & motel rooms via front-desk receptionists with paid stays, beds & buyable room food.", "Focus on receptionists (LT / Right-Click) at Hotel icons.", "world", "leonida_icons/card_hotels.png", false};
    if (file_lo == "leonida_pets.luau")
        return {"Leonida Pets & Exotics", "Companions", "Adopt 19 domestic pets & big exotics with follow/defend AI, hunger, native petting & physical yard enclosures.", "Focus on handlers at Pet Pep Vet or Key Lento Exotics.", "world", "leonida_icons/card_realty.png", false};
    if (file_lo == "leonida_phone_apps.luau")
        return {"Leonida 3D Phone Apps", "Phone UI", "WebView2 Chromium 3D iFruit Phone Apps for Leonida Realty & Leonida Motors matching Sunshine Storage.", "Open Jason/Lucia's phone and tap Realty or Motors.", "world", "leonida_icons/card_aircraft.png", false};
    if (file_lo == "mod_manager_hub.luau")
        return {"Leonida Mod Manager", "Core UI", "Unified Mods Hub accessible via Pause > Mods and F11 with full mouse, KBM & controller support.", "Open Pause > Mods or press F11 anytime.", "system", "leonida_icons/card_dealers.png", true};
    if (file_lo == "mod_manager_bridge.asi")
        return {"Mod Manager Native Bridge", "Core UI", "Cross-port native bridge for Pause > Mods, TxdStore native UI, native focus prompts, speech & mouse.", "Runs automatically in background.", "", "", true};
    if (file_lo == "real_garages.luau" || file_lo == "real_garages_vi.luau" || file_lo == "rgvi-loadout.asi")
        return {"Real Garages VI", "Garages", "9 buyable commercial lots, 2 marinas, Southpoint Airfield & Rafi's custom tuning shop.", "Use Phone > Sunshine Storage or visit map icons.", "garages", "leonida_icons/card_garages.png", false};
    if (file_lo == "rgvi-jammer.asi" || file_lo == "rgvi-perf.asi" || file_lo == "rgvi-phone.asi")
        return {"Real Garages VI Helper", "Garages", "Companion module for Sunshine Storage 3D Chromium phone host, armor & performance.", "Works automatically with Real Garages VI.", "garages", "leonida_icons/card_garages.png", false};
    if (file_lo == "vicegarage.asi")
        return {"ViceGarage Mega Lots", "Garages", "4 huge multi-story parking lots (172 car spaces including Pegassi Tower).", "Buy via Phone Realty app or configure in Garages tab.", "garages", "leonida_icons/card_garages.png", false};
    if (file_lo == "vicegarageboats.asi")
        return {"ViceGarageBoats Marinas", "Boats", "4 buyable marinas, Rub 'n' Tug boat registration & 88 dock fuel pumps.", "Visit dock fuel pumps & marinas, or configure in Garages tab.", "garages", "leonida_icons/card_boats.png", false};
    if (file_lo == "vicegaragepics.asi")
        return {"ViceGarage Pics", "Garages", "Adds vehicle thumbnail photos inside ViceGarage phone menus.", "Works automatically with ViceGarage.", "", "leonida_icons/card_garages.png", false};
    if (file_lo == "boat-dealer-helper.asi")
        return {"Vehicle Entity Cleaner", "Dealerships", "Cleanly removes preview/replaced vehicles without entity pool leaks.", "Works automatically with Leonida Dealerships.", "", "", true};
    if (file_lo == "boat_dealer.luau")
        return {"Legacy Boat Shop (Replaced)", "Boats", "Older single-boat script replaced by Leonida Tiered Dealerships.", "Keep disabled to avoid duplicate markers.", "", "leonida_icons/card_boats.png", false};
    if (file_lo == "vise-menu.asi")
        return {"VISE Trainer Menu", "Core UI", "Built-in developer & trainer menu for weather, time, spawner & diagnostics.", "Press Insert or F4 in-game.", "system", "", true};
    if (file_lo == "vise-luau.asi")
        return {"VISE Luau Script Engine", "Core", "Runs all GTA VI Luau gameplay scripts & native UI framework.", "Automatic runtime.", "", "", true};
    if (file_lo == "vise-mnk.asi")
        return {"VISE Mouse & Keyboard", "Input", "Optional virtual gamepad bridge (auto-standbys when native KBM is active).", "Configure in Display tab.", "system", "", false};
    if (file_lo == "vise-textures.asi" || file_lo == "vise-vfs.asi")
        return {"VISE Runtime Module", "Core", "Provides custom PNG texture atlases and streaming VFS overrides.", "Automatic runtime.", "", "", true};

    if (kind == "dll") return {"Native Runner DLL", "Native", "Native DLL mod loaded by the active game runner.", "See mod folder for instructions.", "", "", false};
    if (kind == "asi") return {"VISE Plugin (.asi)", "Plugin", "VISE C ABI plugin loaded from plugins/.", "See plugin documentation.", "", "", false};
    return {"Luau Script (.luau)", "Script", "Portable VISE Luau script loaded from scripts/.", "Runs automatically on tick.", "", "", false};
}

static bool is_core_protected(const std::string& file_lo) {
    return file_lo == "vise-loader.dll" || file_lo == "vise-luau.asi" || file_lo == "vise-menu.asi"
        || file_lo == "vise-textures.asi" || file_lo == "vise-vfs.asi" || file_lo == "boat-dealer-helper.asi"
        || file_lo == "mod_manager_bridge.asi" || file_lo == "mod_manager_hub.luau"
        || file_lo == "leonida_vg_sunshine_bridge.luau" || file_lo == "leonida_enhancements.luau"
        || file_lo == "vicefix_coop.asi" || file_lo == "vicefix_phone.asi";
}

// Hide low-level runtime plumbing libraries from user-facing Installed Mods lists so the UI stays clean & debloated!
static bool is_internal_plumbing(const std::string& file_lo) {
    return file_lo == "vise-loader.dll" || file_lo == "vise-luau.asi" || file_lo == "vise-textures.asi"
        || file_lo == "vise-vfs.asi" || file_lo == "boat-dealer-helper.asi" || file_lo == "mod_manager_bridge.asi"
        || file_lo == "vicefix_coop.asi" || file_lo == "vicefix_phone.asi"
        || file_lo == "rgvi-jammer.asi" || file_lo == "rgvi-perf.asi" || file_lo == "rgvi-phone.asi"
        || file_lo == "rgvi-loadout.asi" || file_lo == "vicegaragepics.asi" || file_lo == "vise-mnk.asi"
        || file_lo == "real_garages_screen.luau" || file_lo == "real_garages_phone.luau"
        || file_lo == "real_garages_garage.luau" || file_lo == "leonida_vg_sunshine_bridge.luau"
        || file_lo == "boat_dealer.luau" || file_lo.rfind("vicegarage_app_", 0) == 0
        || file_lo.rfind("vicegarageboats_", 0) == 0;
}

struct ModRow {
    std::string kind, file;
    bool enabled;
    uint64_t size_kb;
    ModMeta meta;
    int sort_rank;
};

static std::vector<ModRow> scan_all_mods() {
    std::vector<ModRow> rows;
    auto add_dir = [&](const fs::path& dir, const char* kind, const char* ext, bool enabled, int base_rank) {
        std::error_code ec;
        if (!fs::is_directory(dir, ec)) return;
        for (const auto& e : fs::directory_iterator(dir, ec)) {
            if (!e.is_regular_file(ec)) continue;
            std::string fn = e.path().filename().string();
            std::string lo = to_lower(fn);
            if (lo.size() < std::strlen(ext) || lo.substr(lo.size() - std::strlen(ext)) != ext) continue;
            if (lo == "vise-loader.dll" || lo == "photo_studio_capture.luau" || lo.rfind("_", 0) == 0 || is_internal_plumbing(lo)) continue;
            uint64_t sz = e.file_size(ec);
            ModMeta m = lookup_meta(lo, kind);
            int rank = base_rank;
            if (lo == "leonida_dealers.luau") rank = 1;
            else if (lo == "leonida_phone_apps.luau") rank = 2;
            else if (lo == "leonida_pets.luau") rank = 3;
            else if (lo == "leonida_hotels.luau") rank = 4;
            else if (lo == "leonida_safehouses.luau") rank = 5;
            else if (lo == "leonida_sleep.luau") rank = 6;
            else if (lo == "homestead.dll") rank = 7;
            else if (lo == "classic_mode_vise.asi") rank = 8;
            else if (lo == "freedom_control.luau") rank = 9;
            else if (lo == "real_garages.luau" || lo == "real_garages_vi.luau") rank = 10;
            else if (lo == "vicegarage.asi") rank = 11;
            else if (lo == "vicegarageboats.asi") rank = 12;
            else if (lo == "mod_manager_hub.luau") rank = 13;
            else if (lo == "vise-menu.asi") rank = 14;
            else if (lo == "mfgunlocker.dll") rank = 15;
            rows.push_back(ModRow{kind, fn, enabled, (sz + 1023) / 1024, m, rank});
        }
    };
    if (!g_native_mods_dir.empty()) {
        add_dir(g_native_mods_dir, "dll", ".dll", true, 20);
        add_dir(g_native_mods_dir / ".disabled", "dll", ".dll", false, 80);
    }
    add_dir(g_scripts_dir, "luau", ".luau", true, 30);
    add_dir(g_scripts_dir / ".disabled", "luau", ".luau", false, 85);
    add_dir(g_plugins_dir, "asi", ".asi", true, 40);
    add_dir(g_plugins_dir / ".disabled", "asi", ".asi", false, 90);
    std::sort(rows.begin(), rows.end(), [](const ModRow& a, const ModRow& b) {
        if (a.sort_rank != b.sort_rank) return a.sort_rank < b.sort_rank;
        return to_lower(a.file) < to_lower(b.file);
    });
    return rows;
}

static fs::path desktop_manager_path() {
    std::error_code ec;
    if (!g_runner_root.empty()) {
        fs::path p1 = g_runner_root / "VISE-Manager" / "VISE-Manager.exe";
        if (fs::is_regular_file(p1, ec)) return p1;
    }
    wchar_t buf[MAX_PATH]{};
    DWORD n = GetEnvironmentVariableW(L"LOCALAPPDATA", buf, MAX_PATH);
    if (n > 0 && n < MAX_PATH) {
        fs::path p2 = fs::path(buf) / "VISE-Manager" / "VISE-Manager.exe";
        if (fs::is_regular_file(p2, ec)) return p2;
    }
    return {};
}

struct AllConfigs {
    bool lock_profile = true, free_combat = true, kill_essential = true, kill_allies = true;
    bool mission_exception = true, steal_any_car = false, free_karma = false;
    double dl_mult = 1.0;
    bool dl_blips = true, dl_orbit = true, dl_voices = true;
    std::string dl_voice_mode = "native_first";
    bool sleep_enabled = true, sleep_heal = true, pet_hunger = true, pet_combat = true;
    std::string hud_placement = "screen edges", hud_scale = "default";
    std::string rg_mult = "1";
    bool rg_free = false, rg_armor = false;
    std::string vg_cars = "nose out", vg_goto = "lots first";
    std::string vg_p2 = "7500", vg_p3 = "85000", vg_p4 = "350000", vg_p5 = "1000000";
    bool vb_fuel = true;
    std::string vb_reg = "100";
    std::string toggle_vk = "45";
    bool mnk_enabled = true, homestead_enabled = true, disable_idle_cam = true, loading_screen_fix = true;
};

static AllConfigs read_all_configs() {
    AllConfigs c;
    auto cm = parse_flat_ini(g_plugins_dir / "classic_mode_vise.ini");
    auto rg = parse_flat_ini(g_plugins_dir / "real-garages-vi.ini");
    auto vg = parse_flat_ini(g_plugins_dir / "ViceGarage.ini");
    auto vgb = parse_flat_ini(g_plugins_dir / "ViceGarageBoats.ini");
    auto mnk = parse_flat_ini(g_plugins_dir / "vise-mnk.ini");
    auto mb = parse_flat_ini(g_plugins_dir / "mod_manager_bridge.ini");
    auto hud_ini = g_settings_ini.empty() ? std::map<std::string, std::string>{} : parse_flat_ini(g_settings_ini);
    auto get_or = [](const std::map<std::string, std::string>& m, const char* k, const char* def) -> std::string {
        auto it = m.find(k);
        return (it != m.end() && !it->second.empty()) ? it->second : std::string(def);
    };

    c.lock_profile = str_to_bool(get_or(cm, "lock_profile_professional", "1"), true);
    c.free_combat = str_to_bool(get_or(cm, "free_combat", "1"), true);
    c.kill_essential = str_to_bool(get_or(cm, "kill_essential", "1"), true);
    c.kill_allies = str_to_bool(get_or(cm, "kill_allies", "1"), true);
    c.mission_exception = str_to_bool(get_or(cm, "mission_exception", "1"), true);
    c.steal_any_car = str_to_bool(get_or(cm, "steal_any_car", "0"), false);
    c.free_karma = str_to_bool(get_or(cm, "free_karma", "0"), false);

    std::string dl_txt = read_file_str(g_data_dir / "leonida_dealers.json");
    std::string tmp;
    if (json_get_string(dl_txt, "price_multiplier", tmp)) {
        double v = std::atof(tmp.c_str());
        if (v >= 0.25 && v <= 5.0) c.dl_mult = v;
    }
    if (json_get_string(dl_txt, "show_blips", tmp)) c.dl_blips = str_to_bool(tmp, true);
    if (json_get_string(dl_txt, "camera_orbit", tmp)) c.dl_orbit = str_to_bool(tmp, true);
    if (json_get_string(dl_txt, "npc_voices", tmp)) c.dl_voices = str_to_bool(tmp, true);
    if (json_get_string(dl_txt, "voice_mode", tmp) && !tmp.empty()) c.dl_voice_mode = tmp;
    else if (!c.dl_voices) c.dl_voice_mode = "muted";

    std::string sl_txt = read_file_str(g_data_dir / "leonida_sleep.json");
    if (json_get_string(sl_txt, "enabled", tmp)) c.sleep_enabled = str_to_bool(tmp, true);
    if (json_get_string(sl_txt, "restore_health", tmp)) c.sleep_heal = str_to_bool(tmp, true);

    std::string pt_txt = read_file_str(g_data_dir / "leonida_pets.json");
    if (json_get_string(pt_txt, "hunger_enabled", tmp)) c.pet_hunger = str_to_bool(tmp, true);
    if (json_get_string(pt_txt, "combat_enabled", tmp)) c.pet_combat = str_to_bool(tmp, true);

    c.hud_placement = get_or(hud_ini, "hud_placement", "screen edges");
    c.hud_scale = get_or(hud_ini, "hud_scale", "default");
    c.rg_mult = get_or(rg, "price_multiplier", "1");
    c.rg_free = str_to_bool(get_or(rg, "everything_free", "no"), false);
    c.rg_armor = str_to_bool(get_or(rg, "armored_vehicles", "no"), false);
    c.vg_cars = get_or(vg, "cars", "nose out");
    c.vg_goto = get_or(vg, "cars go to", "lots first");
    c.vg_p2 = get_or(vg, "price home 2", "7500");
    c.vg_p3 = get_or(vg, "price home 3", "85000");
    c.vg_p4 = get_or(vg, "price home 4", "350000");
    c.vg_p5 = get_or(vg, "price home 5", "1000000");
    c.vb_fuel = str_to_bool(get_or(vgb, "fuel", "on"), true);
    c.vb_reg = get_or(vgb, "registering", "100");
    if (!c.vb_reg.empty() && c.vb_reg.back() == '%') c.vb_reg.pop_back();

    std::string menu_txt = read_file_str(g_plugins_dir / "vise-menu-settings.json");
    if (json_get_string(menu_txt, "toggle_vk", tmp)) c.toggle_vk = tmp;
    c.mnk_enabled = str_to_bool(get_or(mnk, "enabled", "1"), true);
    c.disable_idle_cam = str_to_bool(get_or(mb, "disable_idle_cam", "1"), true);
    g_disable_idle_cam.store(c.disable_idle_cam, std::memory_order_relaxed);
    c.loading_screen_fix = str_to_bool(get_or(mb, "loading_screen_fix", "1"), true);
    g_loading_screen_fix.store(c.loading_screen_fix, std::memory_order_relaxed);
    vicefix_uw::set_enabled(c.loading_screen_fix);
    std::error_code ec;
    c.homestead_enabled = !g_native_mods_dir.empty() && fs::is_regular_file(g_native_mods_dir / "homestead.dll", ec);
    return c;
}

static std::string build_state_json(const std::string& msg) {
    auto mods = scan_all_mods();
    auto c = read_all_configs();
    bool desktop_ok = !desktop_manager_path().empty();
    bool pause_native = vise_handle_valid(g_pause_entry);
    int vp_w = 1920, vp_h = 1080;
    get_client_dims(vp_w, vp_h);
    char dl_buf[32]; std::snprintf(dl_buf, sizeof(dl_buf), "%.2f", c.dl_mult);

    std::ostringstream o;
    o << "{\"ok\":true,\"vp_w\":" << vp_w << ",\"vp_h\":" << vp_h
      << ",\"pause_native\":" << (pause_native ? "true" : "false")
      << ",\"msg\":\"" << json_escape(msg) << "\""
      << ",\"desktop_ok\":" << (desktop_ok ? "true" : "false")
      << ",\"configs\":{"
      << "\"classic\":{\"lock_profile_professional\":" << (c.lock_profile ? "true" : "false")
      << ",\"free_combat\":" << (c.free_combat ? "true" : "false")
      << ",\"kill_essential\":" << (c.kill_essential ? "true" : "false")
      << ",\"kill_allies\":" << (c.kill_allies ? "true" : "false")
      << ",\"mission_exception\":" << (c.mission_exception ? "true" : "false")
      << ",\"steal_any_car\":" << (c.steal_any_car ? "true" : "false")
      << ",\"free_karma\":" << (c.free_karma ? "true" : "false") << "},"
      << "\"dealers\":{\"price_multiplier\":\"" << dl_buf
      << "\",\"show_blips\":" << (c.dl_blips ? "true" : "false")
      << ",\"camera_orbit\":" << (c.dl_orbit ? "true" : "false")
      << ",\"npc_voices\":" << (c.dl_voices ? "true" : "false")
      << ",\"voice_mode\":\"" << json_escape(c.dl_voice_mode) << "\"},"
      << "\"world\":{\"sleep_enabled\":" << (c.sleep_enabled ? "true" : "false")
      << ",\"sleep_heal\":" << (c.sleep_heal ? "true" : "false")
      << ",\"pet_hunger\":" << (c.pet_hunger ? "true" : "false")
      << ",\"pet_combat\":" << (c.pet_combat ? "true" : "false") << "},"
      << "\"hud\":{\"available\":" << (!g_settings_ini.empty() ? "true" : "false")
      << ",\"hud_placement\":\"" << json_escape(c.hud_placement)
      << "\",\"hud_scale\":\"" << json_escape(c.hud_scale) << "\"},"
      << "\"real_garages\":{\"price_multiplier\":\"" << json_escape(c.rg_mult)
      << "\",\"everything_free\":" << (c.rg_free ? "true" : "false")
      << ",\"armored_vehicles\":" << (c.rg_armor ? "true" : "false") << "},"
      << "\"vicegarage\":{\"cars\":\"" << json_escape(c.vg_cars)
      << "\",\"cars_go_to\":\"" << json_escape(c.vg_goto)
      << "\",\"price_home_2\":\"" << json_escape(c.vg_p2)
      << "\",\"price_home_3\":\"" << json_escape(c.vg_p3)
      << "\",\"price_home_4\":\"" << json_escape(c.vg_p4)
      << "\",\"price_home_5\":\"" << json_escape(c.vg_p5) << "\"},"
      << "\"viceboats\":{\"fuel\":" << (c.vb_fuel ? "true" : "false")
      << ",\"registering\":\"" << json_escape(c.vb_reg) << "\"},"
      << "\"system\":{\"toggle_vk\":\"" << json_escape(c.toggle_vk)
      << "\",\"mnk_enabled\":" << (c.mnk_enabled ? "true" : "false")
      << ",\"homestead_enabled\":" << (c.homestead_enabled ? "true" : "false")
      << ",\"disable_idle_cam\":" << (c.disable_idle_cam ? "true" : "false")
      << ",\"loading_screen_fix\":" << (c.loading_screen_fix ? "true" : "false") << "}"
      << "},\"mods\":[";

    for (size_t i = 0; i < mods.size(); ++i) {
        if (i > 0) o << ",";
        const auto& r = mods[i];
        o << "{\"kind\":\"" << json_escape(r.kind) << "\",\"file\":\"" << json_escape(r.file)
          << "\",\"name\":\"" << json_escape(r.meta.title) << "\",\"cat\":\"" << json_escape(r.meta.category)
          << "\",\"summary\":\"" << json_escape(r.meta.summary) << "\",\"controls\":\"" << json_escape(r.meta.controls)
          << "\",\"tab\":\"" << json_escape(r.meta.config_tab) << "\",\"img\":\"" << json_escape(r.meta.preview_img)
          << "\",\"enabled\":" << (r.enabled ? "true" : "false") << ",\"core\":" << (r.meta.protected_core ? "true" : "false")
          << ",\"kb\":" << r.size_kb << "}";
    }
    o << "]}";
    return o.str();
}

static void emit_state(const std::string& msg) {
    if (!g_host || !g_host->emit_event) return;
    std::string payload = build_state_json(msg);
    if (payload.size() >= VISE_EVENT_MAX_PAYLOAD_BYTES) {
        payload = "{\"ok\":false,\"msg\":\"state payload exceeded 32KB limit\"}";
    }
    g_host->emit_event(g_host->ctx, sv("modmgr:state"), sv(payload), VISE_EVENT_EMIT_DEFERRED);
}

static std::string apply_set_config(const std::string& section, const std::string& key, const std::string& val) {
    if (section == "classic") {
        bool b = str_to_bool(val, false);
        update_ini_key(g_plugins_dir / "classic_mode_vise.ini", "", key, b ? "1" : "0", true);
        auto cm = parse_flat_ini(g_plugins_dir / "classic_mode_vise.ini");
        auto bstr = [&](const char* k, bool def) {
            auto it = cm.find(k);
            return str_to_bool(it != cm.end() ? it->second : "", def) ? "true" : "false";
        };
        std::ostringstream j;
        j << "{\n  \"lock_profile_professional\": " << bstr("lock_profile_professional", true)
          << ",\n  \"free_combat\": " << bstr("free_combat", true)
          << ",\n  \"kill_essential\": " << bstr("kill_essential", true)
          << ",\n  \"kill_allies\": " << bstr("kill_allies", true)
          << ",\n  \"mission_exception\": " << bstr("mission_exception", true)
          << ",\n  \"steal_any_car\": " << bstr("steal_any_car", false)
          << ",\n  \"free_karma\": " << bstr("free_karma", false) << "\n}\n";
        write_file_atomic(g_data_dir / "freedom_control.json", j.str());
        if (g_host && g_host->emit_event) {
            std::string ev = "{\"key\":\"" + json_escape(key) + "\",\"value\":" + (b ? "true" : "false") + "}";
            g_host->emit_event(g_host->ctx, sv("freedom:sync"), sv(ev), VISE_EVENT_EMIT_DEFERRED);
        }
        return "Applied live: " + key + " = " + (b ? "On" : "Off");
    }
    if (section == "dealers") {
        auto c = read_all_configs();
        std::string ev;
        if (key == "price_multiplier") {
            double v = std::clamp(std::atof(val.c_str()), 0.25, 5.0);
            c.dl_mult = v;
            char nb[32]; std::snprintf(nb, sizeof(nb), "%.2f", v);
            ev = std::string("{\"key\":\"price_multiplier\",\"value\":") + nb + "}";
        } else if (key == "voice_mode") {
            c.dl_voice_mode = val;
            c.dl_voices = (val != "muted");
            ev = "{\"key\":\"voice_mode\",\"value\":\"" + json_escape(val) + "\"}";
        } else {
            bool b = str_to_bool(val, true);
            if (key == "show_blips") c.dl_blips = b;
            else if (key == "camera_orbit") c.dl_orbit = b;
            else if (key == "npc_voices") { c.dl_voices = b; c.dl_voice_mode = b ? "native_first" : "muted"; }
            ev = "{\"key\":\"" + json_escape(key) + "\",\"value\":" + (b ? "true" : "false") + "}";
        }
        char nb[32]; std::snprintf(nb, sizeof(nb), "%.2f", c.dl_mult);
        std::ostringstream j;
        j << "{\n  \"price_multiplier\": " << nb
          << ",\n  \"show_blips\": " << (c.dl_blips ? "true" : "false")
          << ",\n  \"camera_orbit\": " << (c.dl_orbit ? "true" : "false")
          << ",\n  \"npc_voices\": " << (c.dl_voices ? "true" : "false")
          << ",\n  \"voice_mode\": \"" << json_escape(c.dl_voice_mode) << "\"\n}\n";
        write_file_atomic(g_data_dir / "leonida_dealers.json", j.str());
        if (g_host && g_host->emit_event && !ev.empty()) {
            g_host->emit_event(g_host->ctx, sv("leonida:config_set"), sv(ev), VISE_EVENT_EMIT_DEFERRED);
        }
        return "Saved Dealerships setting";
    }
    if (section == "world") {
        bool b = str_to_bool(val, true);
        if (key == "sleep_enabled" || key == "sleep_heal") {
            auto c = read_all_configs();
            if (key == "sleep_enabled") c.sleep_enabled = b; else c.sleep_heal = b;
            std::ostringstream j;
            j << "{\n  \"enabled\": " << (c.sleep_enabled ? "true" : "false")
              << ",\n  \"restore_health\": " << (c.sleep_heal ? "true" : "false") << "\n}\n";
            write_file_atomic(g_data_dir / "leonida_sleep.json", j.str());
            if (g_host && g_host->emit_event) {
                std::string ev = "{\"key\":\"" + json_escape(key) + "\",\"value\":" + (b ? "true" : "false") + "}";
                g_host->emit_event(g_host->ctx, sv("leonida_sleep:config_set"), sv(ev), VISE_EVENT_EMIT_DEFERRED);
            }
            return "Saved Sleep setting";
        } else {
            auto c = read_all_configs();
            if (key == "pet_hunger") c.pet_hunger = b; else c.pet_combat = b;
            std::ostringstream j;
            j << "{\n  \"hunger_enabled\": " << (c.pet_hunger ? "true" : "false")
              << ",\n  \"combat_enabled\": " << (c.pet_combat ? "true" : "false") << "\n}\n";
            write_file_atomic(g_data_dir / "leonida_pets.json", j.str());
            if (g_host && g_host->emit_event) {
                std::string ev = "{\"key\":\"" + json_escape(key) + "\",\"value\":" + (b ? "true" : "false") + "}";
                g_host->emit_event(g_host->ctx, sv("leonida_pets:config_set"), sv(ev), VISE_EVENT_EMIT_DEFERRED);
            }
            return "Saved Companion setting";
        }
    }
    if (section == "hud") {
        if (g_settings_ini.empty()) return "Runner settings.ini not present on this port";
        update_ini_key(g_settings_ini, "[picture]", key, val, true);
        return "Saved Display " + key + " = " + val;
    }
    if (section == "real_garages") {
        std::string v = val;
        if (key == "everything_free" || key == "armored_vehicles") v = str_to_bool(val, false) ? "yes" : "no";
        update_ini_key(g_plugins_dir / "real-garages-vi.ini", "[settings]", key, v, false);
        return "Saved Real Garages VI";
    }
    if (section == "vicegarage") {
        update_ini_key(g_plugins_dir / "ViceGarage.ini", "", key, val, true);
        return "Saved ViceGarage";
    }
    if (section == "viceboats") {
        std::string v = val;
        if (key == "fuel") v = str_to_bool(val, true) ? "on" : "off";
        else if (key == "registering" && !v.empty() && v.back() != '%') v += "%";
        update_ini_key(g_plugins_dir / "ViceGarageBoats.ini", "", key, v, true);
        return "Saved ViceGarageBoats";
    }
    if (section == "system") {
        if (key == "toggle_vk") {
            int vk = std::atoi(val.c_str()); if (vk <= 0) vk = 45;
            write_file_atomic(g_plugins_dir / "vise-menu-settings.json", "{\n  \"ui\": {\n    \"toggle_vk\": " + std::to_string(vk) + "\n  }\n}\n");
            return "Saved VISE Trainer hotkey";
        }
        if (key == "mnk_enabled") {
            bool b = str_to_bool(val, true);
            update_ini_key(g_plugins_dir / "vise-mnk.ini", "[vise-mnk]", "enabled", b ? "1" : "0", false);
            return "Saved vise-mnk setting";
        }
        if (key == "disable_idle_cam") {
            bool b = str_to_bool(val, true);
            g_disable_idle_cam.store(b, std::memory_order_relaxed);
            update_ini_key(g_plugins_dir / "mod_manager_bridge.ini", "[camera]", "disable_idle_cam", b ? "1" : "0", true);
            return b ? "Idle Camera disabled permanently" : "Idle Camera restored to GTA VI default";
        }
        if (key == "loading_screen_fix") {
            bool b = str_to_bool(val, true);
            g_loading_screen_fix.store(b, std::memory_order_relaxed);
            vicefix_uw::set_enabled(b);
            update_ini_key(g_plugins_dir / "mod_manager_bridge.ini", "[display]", "loading_screen_fix", b ? "1" : "0", true);
            return b ? "Ultrawide loading screen & modal fix enabled" : "Ultrawide loading screen fix disabled";
        }
        if (key == "homestead_enabled") {
            bool b = str_to_bool(val, true);
            if (!g_native_mods_dir.empty()) {
                fs::path act = g_native_mods_dir / "homestead.dll";
                fs::path dis_dir = g_native_mods_dir / ".disabled";
                fs::path dis = dis_dir / "homestead.dll";
                std::error_code ec;
                if (b && fs::is_regular_file(dis, ec)) { fs::rename(dis, act, ec); return "Enabled Homestead (next launch)"; }
                if (!b && fs::is_regular_file(act, ec)) { fs::create_directories(dis_dir, ec); fs::rename(act, dis, ec); return "Disabled Homestead (next launch)"; }
            }
            return "Homestead unchanged";
        }
    }
    return "Unknown section";
}

static std::string apply_toggle_mod(const std::string& kind, const std::string& file, bool enable) {
    if (file.empty() || file.find('/') != std::string::npos || file.find('\\') != std::string::npos || file.find("..") != std::string::npos)
        return "Invalid mod filename";
    if (!enable && is_core_protected(to_lower(file))) return file + " is a protected VISE core module";
    fs::path base = (kind == "dll") ? g_native_mods_dir : (kind == "asi" ? g_plugins_dir : (kind == "luau" ? g_scripts_dir : fs::path{}));
    if (base.empty()) return "Folder not found";
    fs::path act = base / file, dis_dir = base / ".disabled", dis = dis_dir / file;
    std::error_code ec;
    if (enable) {
        if (!fs::is_regular_file(dis, ec)) return file + " is already enabled";
        fs::rename(dis, act, ec);
        return ec ? ("Could not enable " + file) : ("Enabled " + file);
    } else {
        if (!fs::is_regular_file(act, ec)) return file + " is already disabled";
        fs::create_directories(dis_dir, ec);
        fs::rename(act, dis, ec);
        return ec ? "Close game to disable native DLL/ASI" : ("Disabled " + file);
    }
}

static std::string launch_desktop_manager() {
    fs::path exe = desktop_manager_path();
    std::error_code ec;
    if (exe.empty() || !fs::is_regular_file(exe, ec)) return "Desktop VISE-Manager.exe not installed";
    HINSTANCE res = ShellExecuteW(nullptr, L"open", exe.c_str(), nullptr, exe.parent_path().c_str(), SW_SHOWNORMAL);
    return (reinterpret_cast<intptr_t>(res) > 32) ? "Launched VISE-Manager.exe" : "Failed to launch VISE-Manager.exe";
}

// ---------------------------------------------------------------------------
// 100% REAL GTA VI ENGINE NATIVE SETTINGS PAGE (`Pause > Mods`, VISE 1.2.0 ABI 1.11)
// Renders directly inside Rockstar's own Scaleform Settings screen with genuine GTA VI
// fonts, 16:9 layout proportions, palm backdrop, native Restore Default, and real button icons!
// ---------------------------------------------------------------------------
struct NativeSettingsRowBind {
    uint32_t row_id = 0;
    uint32_t kind = VISE_SETTINGS_ROW_BOOL;
    std::string sec;      // "mod" | "uninstall_mod" | "browser_mod" | "browser_status" | "dyn_ini" | "classic" | "system" | "dealers" | "world" | "action"
    std::string key;
    std::string mod_kind;
    std::string mod_file;
    bool is_core = false;
    std::vector<std::string> opts; // LIST values
    // Dynamic INI & Mod Browser metadata
    fs::path ini_path;
    std::string ini_section;
    std::string orig_val;
    bool ini_spaces = true;
    bool is_json_cfg = false;
    std::string catalog_id;
    bool browser_installed = false;
    bool confirm_armed = false;
};

struct NativeSettingsPageState {
    std::mutex mtx;
    uint32_t page_id = 0;
    uint32_t browser_status_row = 0;
    std::string last_job_status;
    std::vector<NativeSettingsRowBind> rows;
};
static NativeSettingsPageState g_nsp;

// Native GTA VI Scaleform Pages for Graphics & Display, Achievements, and Save Manager
struct GfxRowBind {
    uint32_t row_id = 0;
    uint32_t kind = VISE_SETTINGS_ROW_LIST;
    std::string role; // "port_key" | "vicefix_uw" | "bench_run" | "bench_last" | "preset" | "sync_target" | "sync_copy" | "sync_import"
    std::string key;
    std::vector<std::string> raw_vals;
};
struct GfxPageState {
    std::mutex mtx;
    uint32_t page_id = 0;
    std::vector<GfxRowBind> rows;
    std::vector<vicefix_gfx::PortInfo> other_ports;
    int selected_target_port = 0;
};
static GfxPageState g_gfx_page;

struct AchRowBind {
    uint32_t row_id = 0;
    uint32_t kind = VISE_SETTINGS_ROW_ACTION;
    std::string role; // "opt_override" | "opt_sync" | "opt_secrets" | "act_sync_all" | "act_test_toast" | "info"
};
struct AchPageState {
    std::mutex mtx;
    uint32_t page_id = 0;
    std::vector<AchRowBind> rows;
};
static AchPageState g_ach_page;

struct SaveRowBind {
    uint32_t row_id = 0;
    uint32_t kind = VISE_SETTINGS_ROW_ACTION;
    std::string role; // "auto_sync" | "port_toggle" | "sync_now" | "backup_now" | "import_src" | "import_now" | "info"
    std::string port_id;
};
struct SavePageState {
    std::mutex mtx;
    uint32_t page_id = 0;
    std::vector<SaveRowBind> rows;
    std::vector<vicefix_gfx::PortInfo> other_ports;
    int selected_import_port = 0;
};
static SavePageState g_save_page;

static bool native_settings_api_ready() {
    return gui_has(g_gui.settings_page_create, offsetof(vise_gameui_api_v1, settings_page_create)) &&
           gui_has(g_gui.settings_page_tab_add, offsetof(vise_gameui_api_v1, settings_page_tab_add)) &&
           gui_has(g_gui.settings_page_section_add, offsetof(vise_gameui_api_v1, settings_page_section_add)) &&
           gui_has(g_gui.settings_page_row_add, offsetof(vise_gameui_api_v1, settings_page_row_add)) &&
           gui_has(g_gui.settings_page_row_poll, offsetof(vise_gameui_api_v1, settings_page_row_poll)) &&
           gui_has(g_gui.settings_page_open, offsetof(vise_gameui_api_v1, settings_page_open));
}

static bool is_page_id_open(uint32_t pid) {
    if (pid == 0 || !gui_has(g_gui.settings_page_is_open, offsetof(vise_gameui_api_v1, settings_page_is_open))) return false;
    int32_t open = 0;
    return g_gui.settings_page_is_open(g_gui.ctx, pid, &open) == VISE_OK && open != 0;
}

static bool is_any_native_settings_page_open() {
    uint32_t p1 = 0, p2 = 0, p3 = 0, p4 = 0;
    { std::lock_guard<std::mutex> lk(g_nsp.mtx); p1 = g_nsp.page_id; }
    { std::lock_guard<std::mutex> lk(g_gfx_page.mtx); p2 = g_gfx_page.page_id; }
    { std::lock_guard<std::mutex> lk(g_ach_page.mtx); p3 = g_ach_page.page_id; }
    { std::lock_guard<std::mutex> lk(g_save_page.mtx); p4 = g_save_page.page_id; }
    return is_page_id_open(p1) || is_page_id_open(p2) || is_page_id_open(p3) || is_page_id_open(p4);
}

static void destroy_native_settings_page() {
    std::lock_guard<std::mutex> lk(g_nsp.mtx);
    if (g_nsp.page_id != 0 && gui_has(g_gui.settings_page_destroy, offsetof(vise_gameui_api_v1, settings_page_destroy))) {
        g_gui.settings_page_destroy(g_gui.ctx, g_nsp.page_id);
    }
    g_nsp.page_id = 0;
    g_nsp.rows.clear();
}

static void destroy_gfx_page() {
    std::lock_guard<std::mutex> lk(g_gfx_page.mtx);
    if (g_gfx_page.page_id != 0 && gui_has(g_gui.settings_page_destroy, offsetof(vise_gameui_api_v1, settings_page_destroy))) {
        g_gui.settings_page_destroy(g_gui.ctx, g_gfx_page.page_id);
    }
    g_gfx_page.page_id = 0;
    g_gfx_page.rows.clear();
}

static void destroy_ach_page() {
    std::lock_guard<std::mutex> lk(g_ach_page.mtx);
    if (g_ach_page.page_id != 0 && gui_has(g_gui.settings_page_destroy, offsetof(vise_gameui_api_v1, settings_page_destroy))) {
        g_gui.settings_page_destroy(g_gui.ctx, g_ach_page.page_id);
    }
    g_ach_page.page_id = 0;
    g_ach_page.rows.clear();
}

static void destroy_saves_page() {
    std::lock_guard<std::mutex> lk(g_save_page.mtx);
    if (g_save_page.page_id != 0 && gui_has(g_gui.settings_page_destroy, offsetof(vise_gameui_api_v1, settings_page_destroy))) {
        g_gui.settings_page_destroy(g_gui.ctx, g_save_page.page_id);
    }
    g_save_page.page_id = 0;
    g_save_page.rows.clear();
}

// Keeps VISE's 1024-entry text_key pool ultra-clean by releasing closed sibling pages before opening a fresh one.
static void destroy_all_closed_pages(int keep_slot = -1) {
    if (keep_slot != 0 && !is_page_id_open(g_nsp.page_id))       destroy_native_settings_page();
    if (keep_slot != 1 && !is_page_id_open(g_gfx_page.page_id))  destroy_gfx_page();
    if (keep_slot != 2 && !is_page_id_open(g_ach_page.page_id))  destroy_ach_page();
    if (keep_slot != 3 && !is_page_id_open(g_save_page.page_id)) destroy_saves_page();
}

static void destroy_all_native_settings_pages() {
    destroy_native_settings_page();
    destroy_gfx_page();
    destroy_ach_page();
    destroy_saves_page();
}

static int find_opt_idx0(const std::vector<std::string>& opts, const std::string& cur) {
    std::string lo = to_lower(cur);
    for (int i = 0; i < static_cast<int>(opts.size()); ++i)
        if (to_lower(opts[i]) == lo) return i;
    return 0;
}

static bool ensure_native_settings_page() {
    if (!native_settings_api_ready()) return false;
    std::lock_guard<std::mutex> lk(g_nsp.mtx);
    if (g_nsp.page_id != 0) return true;

    uint32_t pid = 0;
    if (g_gui.settings_page_create(g_gui.ctx, vicefix_i18n::tr(vicefix_i18n::Key::TitleMods), &pid) != VISE_OK || pid == 0) return false;

    auto mods = scan_all_mods();
    auto c = read_all_configs();
    g_mod_installer.reload_catalog();
    g_mod_installer.load_manifest();
    auto dyn_groups = g_mod_installer.scan_dynamic_ini_configs();
    std::vector<NativeSettingsRowBind> binds;
    uint32_t status_row_id = 0;

    auto add_bool = [&](uint32_t sec_id, const std::string& label, const std::string& help, bool val, bool def_v,
                        const char* sec, const char* key, const char* mkind = "", const char* mfile = "", bool core = false) {
        std::string sl = sanitize_vise_text(label, 115u);
        std::string sh = sanitize_vise_text(help, 245u);
        vise_gameui_settings_row_desc_v1 d{};
        d.size = sizeof(d);
        d.kind = VISE_SETTINGS_ROW_BOOL;
        d.label = sl.c_str();
        d.help = sh.c_str();
        d.int_value = val ? 1 : 0;
        d.int_default = def_v ? 1 : 0;
        uint32_t rid = 0;
        if (g_gui.settings_page_row_add(g_gui.ctx, sec_id, &d, &rid) == VISE_OK && rid != 0) {
            NativeSettingsRowBind b{};
            b.row_id = rid; b.kind = VISE_SETTINGS_ROW_BOOL; b.sec = sec; b.key = key;
            b.mod_kind = mkind; b.mod_file = mfile; b.is_core = core;
            binds.push_back(std::move(b));
        }
        return rid;
    };
    auto add_float = [&](uint32_t sec_id, const std::string& label, const std::string& help, float val, float mn, float mx, float stp, float def_v,
                         const char* sec, const char* key) {
        std::string sl = sanitize_vise_text(label, 115u);
        std::string sh = sanitize_vise_text(help, 245u);
        vise_gameui_settings_row_desc_v1 d{};
        d.size = sizeof(d);
        d.kind = VISE_SETTINGS_ROW_FLOAT;
        d.label = sl.c_str();
        d.help = sh.c_str();
        d.float_value = val;
        d.float_min = mn;
        d.float_max = mx;
        d.float_step = stp;
        d.float_default = def_v;
        uint32_t rid = 0;
        if (g_gui.settings_page_row_add(g_gui.ctx, sec_id, &d, &rid) == VISE_OK && rid != 0) {
            NativeSettingsRowBind b{};
            b.row_id = rid; b.kind = VISE_SETTINGS_ROW_FLOAT; b.sec = sec; b.key = key;
            binds.push_back(std::move(b));
        }
        return rid;
    };
    auto add_list = [&](uint32_t sec_id, const std::string& label, const std::string& help,
                        const std::vector<std::string>& disp_labels, const std::vector<std::string>& vals,
                        const std::string& cur, int def_idx, const char* sec, const char* key) {
        if (disp_labels.empty()) return 0u;
        std::string sl = sanitize_vise_text(label, 115u);
        std::string sh = sanitize_vise_text(help, 245u);
        std::vector<std::string> clean_disp;
        clean_disp.reserve(disp_labels.size());
        for (const auto& s : disp_labels) clean_disp.push_back(sanitize_vise_text(s, 64u));
        std::vector<const char*> ptrs;
        ptrs.reserve(clean_disp.size());
        for (const auto& s : clean_disp) ptrs.push_back(s.c_str());

        vise_gameui_settings_row_desc_v1 d{};
        d.size = sizeof(d);
        d.kind = VISE_SETTINGS_ROW_LIST;
        d.label = sl.c_str();
        d.help = sh.c_str();
        d.options = ptrs.data();
        d.option_count = static_cast<uint32_t>(ptrs.size());
        d.int_value = find_opt_idx0(vals, cur);
        d.int_default = std::clamp(def_idx, 0, static_cast<int>(ptrs.size()) - 1);
        uint32_t rid = 0;
        if (g_gui.settings_page_row_add(g_gui.ctx, sec_id, &d, &rid) == VISE_OK && rid != 0) {
            NativeSettingsRowBind b{};
            b.row_id = rid; b.kind = VISE_SETTINGS_ROW_LIST; b.sec = sec; b.key = key; b.opts = vals;
            binds.push_back(std::move(b));
        }
        return rid;
    };
    auto add_action = [&](uint32_t sec_id, const std::string& label, const std::string& help, const char* sec, const char* key) {
        std::string sl = sanitize_vise_text(label, 115u);
        std::string sh = sanitize_vise_text(help, 245u);
        vise_gameui_settings_row_desc_v1 d{};
        d.size = sizeof(d);
        d.kind = VISE_SETTINGS_ROW_ACTION;
        d.label = sl.c_str();
        d.help = sh.c_str();
        uint32_t rid = 0;
        if (g_gui.settings_page_row_add(g_gui.ctx, sec_id, &d, &rid) == VISE_OK && rid != 0) {
            NativeSettingsRowBind b{};
            b.row_id = rid; b.kind = VISE_SETTINGS_ROW_ACTION; b.sec = sec; b.key = key;
            binds.push_back(std::move(b));
        }
        return rid;
    };

    using namespace vicefix_i18n;
    // TAB 1: INSTALLED (Enable/Disable + Full Uninstall of Current & New Mods)
    auto mod_display_title = [](const ModRow& m) -> std::string {
        std::string t = m.meta.title ? m.meta.title : "";
        if (t.empty() || t == "Luau Script (.luau)" || t == "VISE Plugin (.asi)" || t == "Native Runner DLL") {
            return m.file;
        }
        return t;
    };
    uint32_t t_mods = 0, s_mods = 0, s_uninst = 0;
    if (g_gui.settings_page_tab_add(g_gui.ctx, pid, tr(Key::TabInstalledMods), &t_mods) == VISE_OK) {
        if (g_gui.settings_page_section_add(g_gui.ctx, t_mods, "ACTIVE FEATURES & MODS", &s_mods) == VISE_OK) {
            for (const auto& m : mods) {
                std::string disp = mod_display_title(m);
                std::string help = std::string(m.meta.summary) + " " + std::string(m.meta.controls);
                if (m.meta.protected_core) help += " (Essential feature - kept active automatically.)";
                add_bool(s_mods, disp, help, m.enabled, true, "mod", "", m.kind.c_str(), m.file.c_str(), m.meta.protected_core);
            }
        }
        if (g_gui.settings_page_section_add(g_gui.ctx, t_mods, "REMOVE MODS", &s_uninst) == VISE_OK) {
            for (const auto& m : mods) {
                if (m.meta.protected_core) continue;
                std::string disp = mod_display_title(m);
                std::string lbl = "Uninstall: " + disp;
                std::string help = "Remove " + disp + " from your game. Press once to confirm, and press again to uninstall cleanly.";
                uint32_t rid = add_action(s_uninst, lbl, help, "uninstall_mod", "");
                if (rid != 0 && !binds.empty()) {
                    binds.back().mod_kind = m.kind;
                    binds.back().mod_file = m.file;
                }
            }
        }
    }

    // TAB 2: BROWSE MODS (Approved Verified Sources - Install & Uninstall In-Game!)
    uint32_t t_br = 0, s_br_st = 0, s_br_list = 0;
    if (g_gui.settings_page_tab_add(g_gui.ctx, pid, tr(Key::TabModBrowser), &t_br) == VISE_OK) {
        if (g_gui.settings_page_section_add(g_gui.ctx, t_br, "APPROVED MOD CATALOG", &s_br_st) == VISE_OK) {
            auto st = g_mod_installer.status_snapshot();
            std::string st_help = st.message.empty()
                ? "Download, verify, and install curated community mods directly in-game from trusted sources."
                : st.message;
            add_action(s_br_st, "Open Searchable Mod Browser & Trusted Sources",
                       "Opens the full searchable and filterable Mod Browser with category filters and custom Trusted Source management.",
                       "action", "open_mods_browser");
            status_row_id = add_action(s_br_st, "Download Status", st_help, "browser_status", "status");
            add_action(s_br_st, "Refresh Mod List",
                       "Checks the approved mod catalog and refreshes installed status.",
                       "action", "refresh_catalog");
        }
        if (g_gui.settings_page_section_add(g_gui.ctx, t_br, "AVAILABLE MODS", &s_br_list) == VISE_OK) {
            std::vector<vicefix_mods::CatalogMod> cat_snap;
            {
                std::lock_guard<std::mutex> mlk(g_mod_installer.mtx);
                cat_snap = g_mod_installer.catalog;
            }
            if (cat_snap.empty()) {
                add_action(s_br_list, "No Catalog Entries Available",
                           "Check your installation to make sure the approved mod catalog is present.", "browser_status", "empty");
            } else {
                for (const auto& cm : cat_snap) {
                    bool is_inst = false;
                    {
                        std::lock_guard<std::mutex> mlk(g_mod_installer.mtx);
                        is_inst = g_mod_installer.is_catalog_mod_installed(cm);
                    }
                    std::string lbl = (is_inst ? "Uninstall: " : "Install: ") + cm.name + " (v" + cm.version + ")";
                    std::string mdesc = vicefix_i18n::tr_mod_desc(cm.id, cm.description);
                    std::string help = mdesc + " By " + cm.author + "." +
                                       (is_inst ? " Installed. Press twice to remove cleanly."
                                                : " Verified safe download. Press to install automatically.");
                    uint32_t rid = add_action(s_br_list, lbl, help, "browser_mod", cm.id.c_str());
                    if (rid != 0 && !binds.empty()) {
                        binds.back().catalog_id = cm.id;
                        binds.back().browser_installed = is_inst;
                    }
                }
            }
        }
    }

    // TAB 3: FIRST PERSON & OPTIONS (Dynamic Mod Options: First Person, Quit, Garages & Newly Installed Mods)
    uint32_t t_cfg = 0;
    if (g_gui.settings_page_tab_add(g_gui.ctx, pid, tr(Key::TabFirstPersonConfigs), &t_cfg) == VISE_OK) {
        if (dyn_groups.empty()) {
            uint32_t s_empty = 0;
            if (g_gui.settings_page_section_add(g_gui.ctx, t_cfg, "MOD OPTIONS", &s_empty) == VISE_OK) {
                add_action(s_empty, "No Mod Option Files Found",
                           "Install mods from Browse Mods to adjust their options directly here.",
                           "action", "refresh");
            }
        } else {
            for (const auto& grp : dyn_groups) {
                uint32_t sid = 0;
                if (g_gui.settings_page_section_add(g_gui.ctx, t_cfg, grp.section_title.c_str(), &sid) != VISE_OK) continue;
                for (const auto& dk : grp.keys) {
                    uint32_t rid = 0;
                    if (dk.is_bool) {
                        bool bv = false, dv = false;
                        vicefix_mods::parse_bool_val(dk.value, bv);
                        vicefix_mods::parse_bool_val(dk.def_value, dv);
                        rid = add_bool(sid, dk.label, dk.help, bv, dv, "dyn_ini", dk.key.c_str());
                    } else if (dk.is_list && !dk.disp_vals.empty()) {
                        int def_idx = find_opt_idx0(dk.raw_vals, dk.def_value);
                        rid = add_list(sid, dk.label, dk.help, dk.disp_vals, dk.raw_vals, dk.value, def_idx, "dyn_ini", dk.key.c_str());
                    }
                    if (rid != 0 && !binds.empty()) {
                        binds.back().ini_path = dk.file_path;
                        binds.back().ini_section = dk.section;
                        binds.back().orig_val = dk.value;
                        binds.back().ini_spaces = dk.spaces_around_eq;
                        binds.back().is_json_cfg = dk.is_json;
                    }
                }
            }
        }
    }

    // TAB 4: GAMEPLAY (Criminal Profile, Camera & World Life — zero duplicate Save Manager tab!)
    uint32_t t_gp = 0, s_prof = 0, s_cam = 0, s_econ = 0, s_life = 0;
    if (g_gui.settings_page_tab_add(g_gui.ctx, pid, tr(Key::TabGameplay), &t_gp) == VISE_OK) {
        if (g_gui.settings_page_section_add(g_gui.ctx, t_gp, "CRIMINAL PROFILE & COMBAT", &s_prof) == VISE_OK) {
            add_bool(s_prof, "Lock Criminal Profile (Professional)",
                     "Keeps both Jason and Lucia locked at Professional indefinitely without altering their Relationship progression.",
                     c.lock_profile, true, "classic", "lock_profile_professional");
            add_bool(s_prof, "Draw & Use Weapons Anywhere",
                     "Removes interior, club, safehouse, and shop weapon restrictions across Leonida.",
                     c.free_combat, true, "classic", "free_combat");
            add_bool(s_prof, "Shoot Anybody (Free Roam)",
                     "Removes essential and ally invincibility flags in free roam while keeping story missions safe.",
                     c.kill_essential, true, "classic", "shoot_anybody_bundle");
            add_bool(s_prof, "Mission Safety Exception",
                     "Automatically pauses Shoot Anybody during active story missions so objectives never soft-lock.",
                     c.mission_exception, true, "classic", "mission_exception");
            add_bool(s_prof, "Steal Any Neighborhood Car",
                     "Overrides locked neighborhood vehicle restrictions in free roam.",
                     c.steal_any_car, false, "classic", "steal_any_car");
        }
        if (g_gui.settings_page_section_add(g_gui.ctx, t_gp, "CAMERA & INPUT", &s_cam) == VISE_OK) {
            add_bool(s_cam, "Disable Idle Camera Permanently",
                     "Prevents GTA VI's 30-second AFK cinematic idle camera from hijacking the camera or hiding interaction prompts while standing still.",
                     c.disable_idle_cam, true, "system", "disable_idle_cam");
            add_bool(s_cam, "Fix Ultrawide Loading Screen Zoom",
                     "Prevents GTA VI's 16:9 loading screen artwork from zooming and cropping on 21:9/32:9 monitors, and stops full-screen alert modals from stretching horizontally.",
                     c.loading_screen_fix, true, "system", "loading_screen_fix");
            add_list(s_cam, "VISE Trainer Menu Hotkey",
                     "Key that opens VISE's trainer menu. Mod Manager opens via Pause > Mods.",
                     {"Insert", "F4", "F5", "F8", "F9"}, {"45", "115", "116", "119", "120"},
                     c.toggle_vk, 0, "system", "toggle_vk");
        }
        if (g_gui.settings_page_section_add(g_gui.ctx, t_gp, "DEALERSHIPS, SAFEHOUSES & PETS", &s_econ) == VISE_OK) {
            add_float(s_econ, "Dealership & Storage Price Scale",
                      "Scales car, boat, aircraft, and storage facility prices across all showrooms and 3D Phone Apps. 1.00 matches grounded GTA VI progression.",
                      static_cast<float>(c.dl_mult), 0.25f, 5.0f, 0.25f, 1.0f, "dealers", "price_multiplier");
            add_list(s_econ, "NPC Voice Source",
                     "Native First uses Rockstar's built-in GTA VI ambient voices and facial lip-sync first, falling back to studio voice lines only when needed.",
                     {"Native First", "Native Only", "Studio Fallback", "Muted"},
                     {"native_first", "native_only", "studio_custom", "muted"},
                     c.dl_voice_mode, 0, "dealers", "voice_mode");
            add_bool(s_econ, "Showroom 3D Camera Orbit",
                     "Smoothly orbits the live 3D camera around vehicles, pets, and properties while browsing.",
                     c.dl_orbit, true, "dealers", "camera_orbit");
            add_bool(s_econ, "World Map & Venue Icons",
                     "Displays stock-aligned GTA VI icons on the radar and Pause Map for dealerships, brokerages, hotels, pet sanctuaries, and resorts.",
                     c.dl_blips, true, "dealers", "show_blips");
            add_bool(s_econ, "Sleep & Safehouse Rest",
                     "Enables resting in any bed, rented walk-in hotel suite, bought safehouse, RV camper, or cabin yacht to advance time and restore health and stamina.",
                     c.sleep_enabled, true, "world", "sleep_bundle");
            add_bool(s_econ, "Companion Pet Hunger & Defend",
                     "Pets gradually get hungry (neglected pets flee or starve) and guard companions automatically defend you against attackers.",
                     c.pet_hunger, true, "world", "pet_bundle");
            add_action(s_econ, "Rescan Installed Mods & Configs",
                       "Re-scans mods, plugins, scripts, and INI config files from disk without restarting.",
                       "action", "refresh");
        }
    }
    (void)s_life;

    g_nsp.page_id = pid;
    g_nsp.browser_status_row = status_row_id;
    g_nsp.last_job_status.clear();
    g_nsp.rows = std::move(binds);
    if (g_host && g_host->log) {
        char msg[192];
        std::snprintf(msg, sizeof(msg), "[ModManagerBridge] Registered native GTA VI Settings Page 'MODS' (id=%u, %zu rows, 5 tabs)",
                      pid, g_nsp.rows.size());
        g_host->log(g_host->ctx, VISE_LOG_INFO, sv(msg));
    }
    return true;
}

static void sync_native_settings_page_values() {
    if (!gui_has(g_gui.settings_page_row_set_int, offsetof(vise_gameui_api_v1, settings_page_row_set_int))) return;
    auto c = read_all_configs();
    std::lock_guard<std::mutex> lk(g_nsp.mtx);
    if (g_nsp.page_id == 0) return;
    for (const auto& b : g_nsp.rows) {
        if (b.sec == "classic") {
            if (b.key == "lock_profile_professional") g_gui.settings_page_row_set_int(g_gui.ctx, b.row_id, c.lock_profile ? 1 : 0);
            else if (b.key == "free_combat")          g_gui.settings_page_row_set_int(g_gui.ctx, b.row_id, c.free_combat ? 1 : 0);
            else if (b.key == "shoot_anybody_bundle") g_gui.settings_page_row_set_int(g_gui.ctx, b.row_id, c.kill_essential ? 1 : 0);
            else if (b.key == "mission_exception")    g_gui.settings_page_row_set_int(g_gui.ctx, b.row_id, c.mission_exception ? 1 : 0);
            else if (b.key == "steal_any_car")        g_gui.settings_page_row_set_int(g_gui.ctx, b.row_id, c.steal_any_car ? 1 : 0);
        } else if (b.sec == "system") {
            if (b.key == "disable_idle_cam")          g_gui.settings_page_row_set_int(g_gui.ctx, b.row_id, c.disable_idle_cam ? 1 : 0);
            else if (b.key == "loading_screen_fix")   g_gui.settings_page_row_set_int(g_gui.ctx, b.row_id, c.loading_screen_fix ? 1 : 0);
            else if (b.key == "toggle_vk")            g_gui.settings_page_row_set_int(g_gui.ctx, b.row_id, find_opt_idx0(b.opts, c.toggle_vk));
        } else if (b.sec == "dealers") {
            if (b.key == "price_multiplier" && gui_has(g_gui.settings_page_row_set_float, offsetof(vise_gameui_api_v1, settings_page_row_set_float)))
                g_gui.settings_page_row_set_float(g_gui.ctx, b.row_id, static_cast<float>(c.dl_mult));
            else if (b.key == "voice_mode")           g_gui.settings_page_row_set_int(g_gui.ctx, b.row_id, find_opt_idx0(b.opts, c.dl_voice_mode));
            else if (b.key == "camera_orbit")         g_gui.settings_page_row_set_int(g_gui.ctx, b.row_id, c.dl_orbit ? 1 : 0);
            else if (b.key == "show_blips")           g_gui.settings_page_row_set_int(g_gui.ctx, b.row_id, c.dl_blips ? 1 : 0);
        } else if (b.sec == "world") {
            if (b.key == "sleep_bundle")              g_gui.settings_page_row_set_int(g_gui.ctx, b.row_id, c.sleep_enabled ? 1 : 0);
            else if (b.key == "pet_bundle")           g_gui.settings_page_row_set_int(g_gui.ctx, b.row_id, c.pet_hunger ? 1 : 0);
        } else if (b.sec == "viceboats" && b.key == "fuel") {
            g_gui.settings_page_row_set_int(g_gui.ctx, b.row_id, c.vb_fuel ? 1 : 0);
        } else if (b.sec == "vicegarage" && b.key == "cars") {
            g_gui.settings_page_row_set_int(g_gui.ctx, b.row_id, find_opt_idx0(b.opts, c.vg_cars));
        }
    }
}

static void poll_native_settings_page() {
    if (!gui_has(g_gui.settings_page_row_poll, offsetof(vise_gameui_api_v1, settings_page_row_poll))) return;
    std::lock_guard<std::mutex> lk(g_nsp.mtx);
    if (g_nsp.page_id == 0 || g_nsp.rows.empty()) return;

    auto set_help = [&](uint32_t rid, const std::string& h) {
        if (rid != 0 && gui_has(g_gui.settings_page_row_set_help, offsetof(vise_gameui_api_v1, settings_page_row_set_help))) {
            std::string sh = sanitize_vise_text(h, 245u);
            g_gui.settings_page_row_set_help(g_gui.ctx, rid, sh.c_str());
        }
    };

    // Live-update Mod Browser download/verification progress banner while Pause > Mods stays open!
    if (g_nsp.browser_status_row != 0) {
        auto jst = g_mod_installer.status_snapshot();
        if (!jst.message.empty() && jst.message != g_nsp.last_job_status) {
            g_nsp.last_job_status = jst.message;
            set_help(g_nsp.browser_status_row, jst.message);
            if (!jst.busy && jst.last_ok) {
                queue_native_notice(VISE_GAMEUI_NOTICE_TOAST, "MOD INSTALLED", jst.message, 5.0f);
            }
        }
    }

    bool any_changed = false;
    std::string last_msg;
    for (auto& b : g_nsp.rows) {
        int32_t iv = 0, chg = 0;
        float fv = 0.0f;
        if (g_gui.settings_page_row_poll(g_gui.ctx, b.row_id, &iv, &fv, &chg) != VISE_OK || chg == 0) continue;
        any_changed = true;
        if (b.sec == "mod") {
            if (b.is_core) {
                if (iv == 0 && gui_has(g_gui.settings_page_row_set_int, offsetof(vise_gameui_api_v1, settings_page_row_set_int)))
                    g_gui.settings_page_row_set_int(g_gui.ctx, b.row_id, 1);
                last_msg = b.mod_file + " is a protected core component";
            } else {
                last_msg = apply_toggle_mod(b.mod_kind, b.mod_file, iv != 0);
            }
        } else if (b.sec == "uninstall_mod") {
            if (!b.confirm_armed) {
                b.confirm_armed = true;
                set_help(b.row_id, "CONFIRM UNINSTALL: Press again to permanently remove " + b.mod_file + ".");
                last_msg = "Press again to confirm uninstalling " + b.mod_file;
            } else {
                b.confirm_armed = false;
                std::string umsg;
                g_mod_installer.uninstall_single_file(b.mod_kind, b.mod_file, umsg);
                set_help(b.row_id, umsg + " (Reopen Pause > Mods to refresh list.)");
                last_msg = umsg;
            }
        } else if (b.sec == "browser_mod") {
            if (b.browser_installed) {
                if (!b.confirm_armed) {
                    b.confirm_armed = true;
                    set_help(b.row_id, "CONFIRM UNINSTALL: Press again to remove all tracked files for " + b.catalog_id + ".");
                    last_msg = "Press again to confirm uninstall";
                } else {
                    b.confirm_armed = false;
                    std::string umsg;
                    if (g_mod_installer.uninstall_catalog_mod(b.catalog_id, umsg)) {
                        b.browser_installed = false;
                    }
                    set_help(b.row_id, umsg + " (Reopen Pause > Mods to refresh list.)");
                    if (g_nsp.browser_status_row != 0) set_help(g_nsp.browser_status_row, umsg);
                    last_msg = umsg;
                }
            } else {
                std::string imsg;
                g_mod_installer.start_install_async(b.catalog_id, imsg);
                set_help(b.row_id, imsg);
                if (g_nsp.browser_status_row != 0) set_help(g_nsp.browser_status_row, imsg);
                last_msg = imsg;
            }
        } else if (b.sec == "save_opt") {
            if (b.key == "auto_sync") {
                { std::lock_guard<std::mutex> slk(g_saves.mtx); g_saves.auto_sync = (iv != 0); }
                update_ini_key(g_plugins_dir / "mod_manager_bridge.ini", "[saves]", "auto_sync_saves", iv ? "1" : "0", true);
                last_msg = iv ? "Auto-sync saves enabled" : "Auto-sync saves disabled";
            } else if (b.key == "import_src") {
                std::lock_guard<std::mutex> slk(g_save_page.mtx);
                g_save_page.selected_import_port = std::clamp(iv, 0, std::max(0, static_cast<int>(g_save_page.other_ports.size()) - 1));
            }
        } else if (b.sec == "save_port") {
            {
                std::lock_guard<std::mutex> slk(g_saves.mtx);
                if (iv != 0) g_saves.enabled_targets.insert(b.key);
                else g_saves.enabled_targets.erase(b.key);
            }
            update_ini_key(g_plugins_dir / "mod_manager_bridge.ini", "[saves]", "sync_save_ports", g_saves.serialize_targets(), true);
            last_msg = "Updated save sync target: " + b.key;
        } else if (b.sec == "save_act") {
            if (b.key == "sync_now") {
                auto ports = get_cached_ports(true);
                auto rep = g_saves.sync_to_enabled_ports(g_title_data_dir, ports);
                set_help(b.row_id, rep.summary);
                last_msg = rep.summary;
            } else if (b.key == "backup_now") {
                std::string bpath;
                bool okb = vicefix_saves::backup_port_saves(g_title_data_dir, bpath);
                set_help(b.row_id, okb ? "Safety backup created cleanly in data/7952987A/save-backups/." : "Backup failed.");
                last_msg = okb ? "Save backup created" : "Backup failed";
            } else if (b.key == "import_now") {
                std::vector<vicefix_gfx::PortInfo> others;
                int sel_i = 0;
                { std::lock_guard<std::mutex> slk(g_save_page.mtx); others = g_save_page.other_ports; sel_i = g_save_page.selected_import_port; }
                if (!others.empty()) {
                    const auto& src = others[std::clamp(sel_i, 0, static_cast<int>(others.size()) - 1)];
                    int cnt = 0;
                    if (vicefix_saves::sync_saves_one_way(src.title_data_dir, g_title_data_dir, cnt)) {
                        { std::lock_guard<std::mutex> slk(g_saves.mtx); g_saves.baseline_sig = vicefix_saves::compute_saves_signature(g_title_data_dir); }
                        set_help(b.row_id, "Imported " + std::to_string(cnt) + " save container(s) from " + src.display_name + " (backup saved). Load via Pause > Game > Load Game.");
                    } else {
                        set_help(b.row_id, "No story saves found in " + src.display_name + " to import.");
                    }
                }
            }
        } else if (b.sec == "browser_status") {
            if (b.key == "status") {
                auto jst = g_mod_installer.status_snapshot();
                if (!jst.message.empty()) set_help(b.row_id, jst.message);
            }
        } else if (b.sec == "dyn_ini") {
            std::string new_val;
            if (b.kind == VISE_SETTINGS_ROW_BOOL) {
                new_val = b.is_json_cfg ? (iv ? "true" : "false") : vicefix_mods::format_bool_like(b.orig_val, iv != 0);
            } else if (b.kind == VISE_SETTINGS_ROW_LIST && iv >= 0 && iv < static_cast<int32_t>(b.opts.size())) {
                new_val = b.opts[iv];
            }
            if (!new_val.empty() && !b.ini_path.empty()) {
                bool saved = b.is_json_cfg
                    ? vicefix_mods::Manager::save_dynamic_json_key(b.ini_path, b.key, new_val)
                    : update_ini_key(b.ini_path, b.ini_section, b.key, new_val, b.ini_spaces);
                if (saved) {
                    b.orig_val = new_val;
                    last_msg = "Saved " + b.ini_path.filename().string() + ": " + b.key + " = " + new_val;
                }
            }
        } else if (b.sec == "classic" && b.key == "shoot_anybody_bundle") {
            last_msg = apply_set_config("classic", "kill_essential", iv ? "true" : "false");
            apply_set_config("classic", "kill_allies", iv ? "true" : "false");
        } else if (b.sec == "world" && b.key == "sleep_bundle") {
            last_msg = apply_set_config("world", "sleep_enabled", iv ? "true" : "false");
            apply_set_config("world", "sleep_heal", iv ? "true" : "false");
        } else if (b.sec == "world" && b.key == "pet_bundle") {
            last_msg = apply_set_config("world", "pet_hunger", iv ? "true" : "false");
            apply_set_config("world", "pet_combat", iv ? "true" : "false");
        } else if (b.sec == "action" && b.key == "open_mods_browser") {
            g_mods_browser_open_requested.store(true, std::memory_order_release);
            last_msg = "Opened Searchable Mod Browser";
        } else if (b.sec == "action" && b.key == "refresh_catalog") {
            g_mod_installer.reload_catalog();
            g_mod_installer.load_manifest();
            std::string fmsg;
            g_mod_installer.fetch_remote_catalogs_async(fmsg);
            set_help(b.row_id, fmsg);
            last_msg = fmsg;
        } else if (b.sec == "action" && b.key == "refresh") {
            last_msg = "Rescanned all installed mods & configs";
        } else if (b.kind == VISE_SETTINGS_ROW_FLOAT) {
            char nb[32]; std::snprintf(nb, sizeof(nb), "%.2f", fv);
            last_msg = apply_set_config(b.sec, b.key, nb);
        } else if (b.kind == VISE_SETTINGS_ROW_LIST) {
            if (iv >= 0 && iv < static_cast<int32_t>(b.opts.size()))
                last_msg = apply_set_config(b.sec, b.key, b.opts[iv]);
        } else if (b.kind == VISE_SETTINGS_ROW_BOOL) {
            last_msg = apply_set_config(b.sec, b.key, iv ? "true" : "false");
        }
    }
    if (any_changed) emit_state(last_msg.empty() ? "Synced" : last_msg);
}

// ---------------------------------------------------------------------------
// Native GTA VI Scaleform Page: Pause > Graphics (`GRAPHICS & DISPLAY`)
// Dynamically exposes ALL active port F10 graphics/display/HDR/upscaling/RT
// settings, ViceFix Ultrawide Loading Screen fix, 4-Scene Graphics Benchmark,
// Quality Presets, and Cross-Port Video Settings Copier/Importer!
// ---------------------------------------------------------------------------
static std::string build_active_gfx_brief() {
    auto defs = vicefix_gfx::load_port_settings(g_settings_ini, g_settings_template_ini);
    vicefix_gfx::ensure_dlss5_settings_present(g_runner_root, defs);
    std::unordered_map<std::string, std::string> kv;
    for (const auto& d : defs) kv[d.key] = d.value;
    auto get = [&](const char* k) -> std::string {
        auto it = kv.find(k);
        return (it != kv.end() && !it->second.empty()) ? it->second : "";
    };
    std::ostringstream o;
    int cw = 1920, ch = 1080; get_client_dims(cw, ch);
    o << cw << "x" << ch;
    std::string up = get("upscaler");
    if (!up.empty() && up != "default") {
        o << "  ·  " << vicefix_gfx::nice_val_label(up);
        std::string um = get("upscaler_mode");
        if (!um.empty() && um != "default") o << " (" << vicefix_gfx::nice_val_label(um) << ")";
    }
    std::string nr = get("dlss_nr");
    if (nr.empty()) nr = get("neural_rendering");
    if (vicefix_gfx::lo_str(nr) == "on" || vicefix_gfx::lo_str(nr) == "true") {
        o << "  ·  DLSS 5 On";
    }
    std::string fg = get("frame_generation");
    if (!fg.empty() && fg != "default" && fg != "off") o << "  ·  Frame Gen " << fg;
    std::string gi = get("global_illumination_quality");
    if (!gi.empty() && gi != "default") o << "  ·  RTGI " << vicefix_gfx::nice_val_label(gi);
    return sanitize_vise_text(o.str(), 200u);
}

static bool rebuild_and_open_gfx_page() {
    if (!native_settings_api_ready()) return false;
    destroy_all_closed_pages(-1);

    using namespace vicefix_i18n;
    std::lock_guard<std::mutex> lk(g_gfx_page.mtx);
    uint32_t pid = 0;
    if (g_gui.settings_page_create(g_gui.ctx, tr(Key::TitleDisplayGraphics), &pid) != VISE_OK || pid == 0) return false;

    auto defs = vicefix_gfx::load_port_settings(g_settings_ini, g_settings_template_ini);
    vicefix_gfx::ensure_dlss5_settings_present(g_runner_root, defs);
    auto ports = get_cached_ports(true);
    g_gfx_page.other_ports.clear();
    for (const auto& p : ports) {
        if (!p.is_current && p.has_settings) g_gfx_page.other_ports.push_back(p);
    }
    if (g_gfx_page.selected_target_port >= static_cast<int>(g_gfx_page.other_ports.size()))
        g_gfx_page.selected_target_port = 0;

    std::vector<GfxRowBind> binds;
    uint32_t tab_ids[2]{};
    g_gui.settings_page_tab_add(g_gui.ctx, pid, tr(Key::TabDisplay),  &tab_ids[0]);
    g_gui.settings_page_tab_add(g_gui.ctx, pid, tr(Key::TabGraphics), &tab_ids[1]);

    // Group settings cleanly into 2 tabs (DISPLAY | GRAPHICS) with player-friendly ordered categories
    struct SecBucket {
        std::string key_id;
        std::string title;
        std::vector<vicefix_gfx::SettingDef> items;
    };
    std::vector<SecBucket> buckets[2];
    buckets[0].push_back({"SCREEN & OUTPUT", tr(Key::SecDisplayScreen), {}});
    buckets[0].push_back({"HDR & BRIGHTNESS", tr(Key::SecHdrBrightness), {}});
    buckets[1].push_back({"DLSS 5 ULTRA-REALISM", tr(Key::SecDlss5Realism), {}});
    buckets[1].push_back({"UPSCALING & FRAME GENERATION", tr(Key::SecUpscalingFg), {}});
    buckets[1].push_back({"LIGHTING & RAY TRACING", tr(Key::SecLightingRt), {}});
    buckets[1].push_back({"SHADOWS & REFLECTIONS", tr(Key::SecShadowsReflections), {}});
    buckets[1].push_back({"TEXTURES & WORLD DETAIL", tr(Key::SecTexturesWorld), {}});

    auto get_bucket = [&](int tab, const char* sec_key) -> SecBucket& {
        tab = std::clamp(tab, 0, 1);
        for (auto& b : buckets[tab]) if (b.key_id == sec_key) return b;
        return buckets[tab].back();
    };
    for (const auto& d : defs) {
        if (vicefix_gfx::is_internal_dev_key(d.key)) continue;
        if (d.items.size() < 2u) continue;
        auto cp = vicefix_gfx::classify_key(d.key);
        get_bucket(cp.tab, cp.section).items.push_back(d);
    }

    auto add_action_row = [&](uint32_t sec_id, const std::string& lbl, const std::string& help, const char* role) {
        std::string sl = sanitize_vise_text(lbl, 120u);
        std::string sh = sanitize_vise_text(help, 245u);
        vise_gameui_settings_row_desc_v1 d{};
        d.size = sizeof(d);
        d.kind = VISE_SETTINGS_ROW_ACTION;
        d.label = sl.c_str();
        d.help = sh.c_str();
        uint32_t rid = 0;
        if (g_gui.settings_page_row_add(g_gui.ctx, sec_id, &d, &rid) == VISE_OK && rid != 0) {
            binds.push_back({rid, VISE_SETTINGS_ROW_ACTION, role, "", {}});
        }
    };
    auto add_bool_row = [&](uint32_t sec_id, const std::string& lbl, const std::string& help, bool val, bool def_v, const char* role) {
        std::string sl = sanitize_vise_text(lbl, 120u);
        std::string sh = sanitize_vise_text(help, 245u);
        vise_gameui_settings_row_desc_v1 d{};
        d.size = sizeof(d);
        d.kind = VISE_SETTINGS_ROW_BOOL;
        d.label = sl.c_str();
        d.help = sh.c_str();
        d.int_value = val ? 1 : 0;
        d.int_default = def_v ? 1 : 0;
        uint32_t rid = 0;
        if (g_gui.settings_page_row_add(g_gui.ctx, sec_id, &d, &rid) == VISE_OK && rid != 0) {
            binds.push_back({rid, VISE_SETTINGS_ROW_BOOL, role, "", {}});
        }
    };
    auto add_list_row = [&](uint32_t sec_id, const std::string& lbl, const std::string& help,
                            const std::vector<std::string>& disp_opts, const std::vector<std::string>& raw_vals,
                            int cur_idx, int def_idx, const char* role, const std::string& key) {
        if (disp_opts.empty() || disp_opts.size() > 128u) return;
        std::string sl = sanitize_vise_text(lbl, 120u);
        std::string sh = sanitize_vise_text(help, 245u);
        std::vector<std::string> clean_opts;
        clean_opts.reserve(disp_opts.size());
        for (const auto& o : disp_opts) clean_opts.push_back(sanitize_vise_text(o, 64u));
        std::vector<const char*> ptrs;
        ptrs.reserve(clean_opts.size());
        for (const auto& o : clean_opts) ptrs.push_back(o.c_str());

        vise_gameui_settings_row_desc_v1 d{};
        d.size = sizeof(d);
        d.kind = VISE_SETTINGS_ROW_LIST;
        d.label = sl.c_str();
        d.help = sh.c_str();
        d.options = ptrs.data();
        d.option_count = static_cast<uint32_t>(ptrs.size());
        d.int_value = std::clamp(cur_idx, 0, static_cast<int>(ptrs.size()) - 1);
        d.int_default = std::clamp(def_idx, 0, static_cast<int>(ptrs.size()) - 1);
        uint32_t rid = 0;
        if (g_gui.settings_page_row_add(g_gui.ctx, sec_id, &d, &rid) == VISE_OK && rid != 0) {
            binds.push_back({rid, VISE_SETTINGS_ROW_LIST, role, key, raw_vals});
        }
    };
    auto add_port_def = [&](uint32_t sec_id, const vicefix_gfx::SettingDef& sd) {
        std::vector<std::string> disp;
        disp.reserve(sd.items.size());
        int cur_idx = 0;
        std::string vlo = to_lower(sd.value);
        for (size_t i = 0; i < sd.items.size(); ++i) {
            disp.push_back(vicefix_gfx::nice_val_label(sd.items[i]));
            if (to_lower(sd.items[i]) == vlo) cur_idx = static_cast<int>(i);
        }
        std::string lbl = vicefix_i18n::tr_setting_label(sd.key, vicefix_gfx::friendly_label(sd.key, sd.label));
        std::string help = vicefix_i18n::tr_setting_desc(sd.key, vicefix_gfx::clean_player_help(sd.about, sd.when));
        add_list_row(sec_id, lbl, help, disp, sd.items, cur_idx, 0, "port_key", sd.key);
    };

    // TAB 0: DISPLAY (Screen & Output + Ultrawide Fit + HDR & Brightness + Import/Copy From Port)
    if (tab_ids[0] != 0) {
        for (const auto& b : buckets[0]) {
            uint32_t sid = 0;
            if (g_gui.settings_page_section_add(g_gui.ctx, tab_ids[0], b.title.c_str(), &sid) != VISE_OK) continue;
            if (b.key_id == "SCREEN & OUTPUT") {
                add_bool_row(sid, tr(Key::SettingsUltrawideFix), tr(Key::SettingsUltrawideFixHelp),
                             g_loading_screen_fix.load(std::memory_order_relaxed), true, "vicefix_uw");
            }
            for (const auto& sd : b.items) add_port_def(sid, sd);
        }
        uint32_t s_sync = 0;
        if (g_gui.settings_page_section_add(g_gui.ctx, tab_ids[0], tr(Key::SecPortSync), &s_sync) == VISE_OK) {
            if (!g_gfx_page.other_ports.empty()) {
                std::vector<std::string> pnames, pids;
                for (const auto& p : g_gfx_page.other_ports) { pnames.push_back(p.display_name); pids.push_back(p.id); }
                add_list_row(s_sync, "Other Installed Version",
                             "Choose another installed version on this PC to import settings from or copy your settings to.",
                             pnames, pids, g_gfx_page.selected_target_port, 0, "sync_target", "");
                add_action_row(s_sync, tr(Key::RowImportFromPort), tr(Key::RowImportFromPortHelp), "sync_import");
                add_action_row(s_sync, tr(Key::RowCopyToPort),     tr(Key::RowCopyToPortHelp),     "sync_copy");
            } else {
                add_action_row(s_sync, "No Other Versions Found",
                               "When another GTA VI PC version is installed on this computer, you can import or copy settings here.",
                               "bench_last");
            }
        }
    }

    // TAB 1: GRAPHICS (Benchmark + Quality Presets + DLSS 5 + Upscaling + Lighting + Shadows + Textures)
    if (tab_ids[1] != 0) {
        uint32_t s_bench = 0;
        if (g_gui.settings_page_section_add(g_gui.ctx, tab_ids[1], tr(Key::SecBenchmarkTools), &s_bench) == VISE_OK) {
            add_action_row(s_bench, tr(Key::RowRunBenchmark),     tr(Key::RowRunBenchmarkHelp),     "bench_run");
            add_action_row(s_bench, tr(Key::RowBenchmarkHistory), g_bench.last_brief_text(),        "bench_history");
        }
        uint32_t s_pre = 0;
        if (g_gui.settings_page_section_add(g_gui.ctx, tab_ids[1], tr(Key::SecQualityPresets), &s_pre) == VISE_OK) {
            add_list_row(s_pre, "Graphics Quality Preset",
                         "Applies a balanced set of visual quality settings in one step.",
                         {"Choose Preset", "Balanced", "High", "Ultra", "Restore Defaults"},
                         {"none", "balanced", "high", "ultra", "defaults"},
                         0, 0, "preset", "");
        }
        for (const auto& b : buckets[1]) {
            if (b.items.empty()) continue;
            uint32_t sid = 0;
            if (g_gui.settings_page_section_add(g_gui.ctx, tab_ids[1], b.title.c_str(), &sid) != VISE_OK) continue;
            for (const auto& sd : b.items) add_port_def(sid, sd);
        }
    }

    g_gfx_page.page_id = pid;
    g_gfx_page.rows = std::move(binds);
    if (g_host && g_host->log) {
        char msg[180];
        std::snprintf(msg, sizeof(msg), "[ViceFix] Opened native 2-tab 'DISPLAY & GRAPHICS' page (id=%u, %zu rows)",
                      pid, g_gfx_page.rows.size());
        g_host->log(g_host->ctx, VISE_LOG_INFO, sv(msg));
    }
    return g_gui.settings_page_open(g_gui.ctx, pid) == VISE_OK;
}

static void refresh_live_gfx_rows_locked() {
    if (!gui_has(g_gui.settings_page_row_set_int, offsetof(vise_gameui_api_v1, settings_page_row_set_int))) return;
    auto defs = vicefix_gfx::load_port_settings(g_settings_ini, g_settings_template_ini);
    vicefix_gfx::ensure_dlss5_settings_present(g_runner_root, defs);
    std::unordered_map<std::string, std::string> cur_vals;
    for (const auto& d : defs) cur_vals[d.key] = d.value;
    for (const auto& r : g_gfx_page.rows) {
        if (r.role == "port_key") {
            auto it = cur_vals.find(r.key);
            if (it != cur_vals.end()) {
                int idx = find_opt_idx0(r.raw_vals, it->second);
                g_gui.settings_page_row_set_int(g_gui.ctx, r.row_id, idx);
            }
        }
    }
}

static void poll_gfx_page() {
    if (!gui_has(g_gui.settings_page_row_poll, offsetof(vise_gameui_api_v1, settings_page_row_poll))) return;
    std::lock_guard<std::mutex> lk(g_gfx_page.mtx);
    if (g_gfx_page.page_id == 0 || g_gfx_page.rows.empty()) return;

    auto set_help = [&](uint32_t rid, const std::string& h) {
        if (gui_has(g_gui.settings_page_row_set_help, offsetof(vise_gameui_api_v1, settings_page_row_set_help))) {
            std::string sh = sanitize_vise_text(h, 245u);
            g_gui.settings_page_row_set_help(g_gui.ctx, rid, sh.c_str());
        }
    };

    for (const auto& r : g_gfx_page.rows) {
        int32_t iv = 0, chg = 0;
        float fv = 0.0f;
        if (g_gui.settings_page_row_poll(g_gui.ctx, r.row_id, &iv, &fv, &chg) != VISE_OK || chg == 0) continue;

        if (r.role == "port_key") {
            if (iv >= 0 && iv < static_cast<int32_t>(r.raw_vals.size())) {
                std::string chosen = r.raw_vals[iv];
                std::map<std::string, std::string> upd{{r.key, chosen}};
                if (r.key == "dlss_nr" && to_lower(chosen) == "on") {
                    std::string gpu = vicefix_gfx::detect_gpu_name_short();
                    std::string st;
                    vicefix_gfx::ensure_dlss5_model_installed(g_runner_root, !vicefix_gfx::is_rtx_50_gpu(gpu), st);
                    upd["upscaler"] = "dlss";
                    set_help(r.row_id, "DLSS 5 Ultra-Realistic Rendering enabled (" + st + "). Active with NVIDIA DLSS upscaling.");
                }
                vicefix_gfx::write_settings_ini_atomic(g_settings_ini, upd, g_settings_template_ini);
                vicefix_gfx::sync_lmb_and_env_config(g_runner_root, upd);
            }
        } else if (r.role == "vicefix_uw") {
            apply_set_config("system", "loading_screen_fix", iv ? "true" : "false");
        } else if (r.role == "bench_run") {
            g_bench_launch_requested.store(true, std::memory_order_release);
            if (gui_has(g_gui.pause_close, offsetof(vise_gameui_api_v1, pause_close))) {
                g_gui.pause_close(g_gui.ctx);
            }
            return;
        } else if (r.role == "bench_history") {
            auto hist = g_bench.history_snapshot();
            if (hist.empty()) {
                set_help(r.row_id, "No past benchmark runs saved yet. Run the Standardized Benchmark first to generate your infographic.");
            } else {
                open_bench_infographic(0, true);
            }
        } else if (r.role == "bench_last") {
            set_help(r.row_id, g_bench.last_brief_text());
        } else if (r.role == "preset") {
            if (iv > 0 && iv < static_cast<int32_t>(r.raw_vals.size())) {
                auto cur_defs = vicefix_gfx::load_port_settings(g_settings_ini, g_settings_template_ini);
                vicefix_gfx::ensure_dlss5_settings_present(g_runner_root, cur_defs);
                auto upd = vicefix_gfx::build_quality_preset(r.raw_vals[iv], cur_defs);
                if (!upd.empty() && vicefix_gfx::write_settings_ini_atomic(g_settings_ini, upd, g_settings_template_ini)) {
                    vicefix_gfx::sync_lmb_and_env_config(g_runner_root, upd);
                    refresh_live_gfx_rows_locked();
                    set_help(r.row_id, "Applied '" + vicefix_gfx::nice_val_label(r.raw_vals[iv]) + "' preset (" +
                                       std::to_string(upd.size()) + " graphics settings updated live).");
                }
                if (gui_has(g_gui.settings_page_row_set_int, offsetof(vise_gameui_api_v1, settings_page_row_set_int)))
                    g_gui.settings_page_row_set_int(g_gui.ctx, r.row_id, 0);
            }
        } else if (r.role == "sync_target") {
            g_gfx_page.selected_target_port = std::clamp(iv, 0, std::max(0, static_cast<int>(g_gfx_page.other_ports.size()) - 1));
        } else if (r.role == "sync_copy" || r.role == "sync_import") {
            if (!g_gfx_page.other_ports.empty()) {
                const auto& other = g_gfx_page.other_ports[std::clamp(g_gfx_page.selected_target_port, 0, static_cast<int>(g_gfx_page.other_ports.size()) - 1)];
                auto ports = get_cached_ports(false);
                vicefix_gfx::PortInfo cur_pi;
                cur_pi.id = g_runner_root.filename().string();
                cur_pi.display_name = vicefix_gfx::nice_port_name(cur_pi.id);
                cur_pi.root_dir = g_runner_root;
                cur_pi.title_data_dir = g_title_data_dir;
                cur_pi.settings_ini = g_settings_ini;
                cur_pi.template_ini = g_settings_template_ini;
                cur_pi.is_current = true;
                cur_pi.has_settings = !g_settings_ini.empty();
                for (const auto& p : ports) if (p.is_current) { cur_pi = p; break; }

                auto rep = (r.role == "sync_copy")
                    ? vicefix_gfx::copy_video_settings_between_ports(cur_pi, other)
                    : vicefix_gfx::copy_video_settings_between_ports(other, cur_pi);
                if (r.role == "sync_import" && rep.ok) refresh_live_gfx_rows_locked();
                set_help(r.row_id, rep.summary);
                if (g_host && g_host->log) {
                    std::string lm = "[ViceFix VideoSync] " + rep.summary;
                    g_host->log(g_host->ctx, VISE_LOG_INFO, sv(lm));
                }
            }
        }
    }
}

static int32_t VISE_CALL on_pause_gfx_select(void* /*user*/, vise_handle_t /*entry*/) {
    return rebuild_and_open_gfx_page() ? 0 : 1;
}

static void close_ach_stats_ui() {
    if (!g_ach_ui_open.exchange(false, std::memory_order_acq_rel)) return;
    g_last_submenu_esc_ms.store(GetTickCount64(), std::memory_order_release);
    g_wheel_accum.store(0, std::memory_order_relaxed);
    vicefix_pm::drain_gameinput_briefly(220u);
    if (g_host && vise_handle_valid(g_pause_ach_entry)) {
        if (g_host->return_to_pause_entry) g_host->return_to_pause_entry(g_host->ctx, g_pause_ach_entry);
        if (g_host->set_pause_page_active) g_host->set_pause_page_active(g_host->ctx, g_pause_ach_entry, 0);
    }
}

static int32_t VISE_CALL on_pause_ach_select(void* /*user*/, vise_handle_t entry) {
    if (!g_host) return 0;
    auto ports = get_cached_ports(true);
    g_ach.poll_disk(ports, true);
    {
        std::lock_guard<std::mutex> lk(g_ach_ui.mtx);
        g_ach_ui.tab = 0;
        g_ach_ui.sel = 0;
        g_ach_ui.scroll = 0;
        g_ach_ui.hover_row = -1;
        g_ach_ui.hover_tab = -1;
        g_ach_ui.toast.clear();
        g_ach_ui.opened_ms = GetTickCount64();
        g_ach_ui.last_sig = 0;
        g_ach_ui.prev_ok = true; g_ach_ui.prev_bk = true; g_ach_ui.prev_lmb = true;
    }
    g_wheel_accum.store(0, std::memory_order_relaxed);
    if (g_host->set_pause_page_active) g_host->set_pause_page_active(g_host->ctx, entry, 1);
    g_ach_ui_open.store(true, std::memory_order_release);
    if (g_host->log) g_host->log(g_host->ctx, VISE_LOG_INFO, sv("[ViceFix] Opened native Stats-layout Achievements screen (55 official + 10 ViceFix)"));
    return 1;
}

static int32_t VISE_CALL on_pause_ach_command(void* /*user*/, vise_handle_t /*entry*/, const vise_pause_command_v1* /*cmd*/) {
    return g_ach_ui_open.load(std::memory_order_acquire) ? 1 : 0;
}

static void open_bench_infographic(int run_idx, bool from_pause) {
    auto runs = g_bench.history_snapshot();
    if (runs.empty()) return;
    {
        std::lock_guard<std::mutex> lk(g_bench_ui.mtx);
        g_bench_ui.runs = std::move(runs);
        g_bench_ui.run_idx = std::clamp(run_idx, 0, static_cast<int>(g_bench_ui.runs.size()) - 1);
        g_bench_ui.toast.clear();
        g_bench_ui.opened_ms = GetTickCount64();
        g_bench_ui.last_sig = 0;
        g_bench_ui.prev_ok = true; g_bench_ui.prev_bk = true; g_bench_ui.prev_ext = true; g_bench_ui.prev_alt = true;
    }
    g_bench_ui_from_pause.store(from_pause, std::memory_order_release);
    g_bench_ui_open.store(true, std::memory_order_release);
}

static void close_bench_infographic() {
    g_last_submenu_esc_ms.store(GetTickCount64(), std::memory_order_release);
    g_bench_ui_open.store(false, std::memory_order_release);
    vicefix_pm::drain_gameinput_briefly(220u);
}

// ---------------------------------------------------------------------------
// Native GTA VI Scaleform Page: Save Manager (`SAVE MANAGER`)
// Multi-port save syncing with automatic safety backups & clean player copy!
// ---------------------------------------------------------------------------
static bool rebuild_and_open_saves_page() {
    if (!native_settings_api_ready()) return false;
    destroy_all_closed_pages(-1);

    using namespace vicefix_i18n;
    auto ports = get_cached_ports(true);
    auto slots = vicefix_saves::list_save_slots(g_title_data_dir);

    std::lock_guard<std::mutex> lk(g_save_page.mtx);
    uint32_t pid = 0;
    if (g_gui.settings_page_create(g_gui.ctx, tr(Key::TitleSaveManager), &pid) != VISE_OK || pid == 0) return false;

    g_save_page.other_ports.clear();
    for (const auto& p : ports) if (!p.is_current) g_save_page.other_ports.push_back(p);
    if (g_save_page.selected_import_port >= static_cast<int>(g_save_page.other_ports.size()))
        g_save_page.selected_import_port = 0;

    bool auto_on = true;
    std::set<std::string> targets;
    {
        std::lock_guard<std::mutex> slk(g_saves.mtx);
        auto_on = g_saves.auto_sync;
        targets = g_saves.enabled_targets;
    }

    std::vector<SaveRowBind> binds;
    auto add_bool = [&](uint32_t sec_id, const std::string& lbl, const std::string& help, bool val, bool def_v, const char* role, const std::string& port_id = "") {
        std::string sl = sanitize_vise_text(lbl, 115u);
        std::string sh = sanitize_vise_text(help, 245u);
        vise_gameui_settings_row_desc_v1 d{};
        d.size = sizeof(d);
        d.kind = VISE_SETTINGS_ROW_BOOL;
        d.label = sl.c_str();
        d.help = sh.c_str();
        d.int_value = val ? 1 : 0;
        d.int_default = def_v ? 1 : 0;
        uint32_t rid = 0;
        if (g_gui.settings_page_row_add(g_gui.ctx, sec_id, &d, &rid) == VISE_OK && rid != 0) {
            binds.push_back({rid, VISE_SETTINGS_ROW_BOOL, role, port_id});
        }
    };
    auto add_act = [&](uint32_t sec_id, const std::string& lbl, const std::string& help, const char* role) {
        std::string sl = sanitize_vise_text(lbl, 115u);
        std::string sh = sanitize_vise_text(help, 245u);
        vise_gameui_settings_row_desc_v1 d{};
        d.size = sizeof(d);
        d.kind = VISE_SETTINGS_ROW_ACTION;
        d.label = sl.c_str();
        d.help = sh.c_str();
        uint32_t rid = 0;
        if (g_gui.settings_page_row_add(g_gui.ctx, sec_id, &d, &rid) == VISE_OK && rid != 0) {
            binds.push_back({rid, VISE_SETTINGS_ROW_ACTION, role, ""});
        }
    };

    // TAB 1: SAVE & SYNC
    uint32_t t_sync = 0;
    if (g_gui.settings_page_tab_add(g_gui.ctx, pid, tr(Key::TabSaveSync), &t_sync) == VISE_OK) {
        uint32_t s_auto = 0, s_act = 0;
        if (g_gui.settings_page_section_add(g_gui.ctx, t_sync, tr(Key::SecQuickSave), &s_act) == VISE_OK) {
            add_act(s_act, tr(Key::RowSaveNowAllPorts), tr(Key::RowSaveNowAllPortsHelp), "sync_now");
            add_bool(s_act, tr(Key::RowAutoSyncSaves), tr(Key::RowAutoSyncSavesHelp), auto_on, true, "auto_sync");
            add_act(s_act, tr(Key::RowCreateBackup), tr(Key::RowCreateBackupHelp), "backup_now");
        }
        if (g_gui.settings_page_section_add(g_gui.ctx, t_sync, tr(Key::SecTargetPorts), &s_auto) == VISE_OK) {
            if (g_save_page.other_ports.empty()) {
                add_act(s_auto, "No Other Versions Detected",
                        "When another GTA VI PC version is installed on this computer, it will appear here for automatic save syncing.",
                        "info");
            } else {
                for (const auto& op : g_save_page.other_ports) {
                    std::string id_lo = to_lower(op.id);
                    bool en = targets.count(id_lo) > 0;
                    auto oslots = vicefix_saves::list_save_slots(op.title_data_dir);
                    std::string help = "Keep " + op.display_name + " (" + std::to_string(oslots.size()) +
                                       " save slot(s)) automatically in sync whenever you save your game.";
                    add_bool(s_auto, "Sync to " + op.display_name, help, en, true, "port_toggle", id_lo);
                }
            }
        }
    }

    // TAB 2: BACKUPS & IMPORT
    uint32_t t_imp = 0;
    if (g_gui.settings_page_tab_add(g_gui.ctx, pid, tr(Key::TabSaveBackups), &t_imp) == VISE_OK) {
        uint32_t s_im = 0, s_sl = 0;
        if (!g_save_page.other_ports.empty() && g_gui.settings_page_section_add(g_gui.ctx, t_imp, tr(Key::SecImportSaves), &s_im) == VISE_OK) {
            std::vector<std::string> clean_opts;
            std::vector<const char*> ptrs;
            for (const auto& op : g_save_page.other_ports) {
                auto os = vicefix_saves::list_save_slots(op.title_data_dir);
                clean_opts.push_back(sanitize_vise_text(op.display_name + " (" + std::to_string(os.size()) + " slots)", 64u));
            }
            for (const auto& o : clean_opts) ptrs.push_back(o.c_str());
            vise_gameui_settings_row_desc_v1 d{};
            d.size = sizeof(d);
            d.kind = VISE_SETTINGS_ROW_LIST;
            d.label = "Choose Source Version";
            d.help = "Select which installed version you want to import story saves from.";
            d.options = ptrs.data();
            d.option_count = static_cast<uint32_t>(ptrs.size());
            d.int_value = g_save_page.selected_import_port;
            d.int_default = 0;
            uint32_t rid = 0;
            if (g_gui.settings_page_row_add(g_gui.ctx, s_im, &d, &rid) == VISE_OK && rid != 0) {
                binds.push_back({rid, VISE_SETTINGS_ROW_LIST, "import_src", ""});
            }
            add_act(s_im, "Import Story Saves Now",
                    "Backs up your current saves automatically, then brings in story saves from the chosen version without changing your display settings.",
                    "import_now");
        }
        if (g_gui.settings_page_section_add(g_gui.ctx, t_imp, "CURRENT STORY SAVES", &s_sl) == VISE_OK) {
            if (slots.empty()) {
                add_act(s_sl, "No Story Saves Yet",
                        "Use Pause > Game > Save Game or complete a mission autosave to see your save slots here.",
                        "info");
            } else {
                for (const auto& s : slots) {
                    char lbl[128];
                    if (s.slot_num >= 0) std::snprintf(lbl, sizeof(lbl), "Slot %02d: %s", s.slot_num, s.mission_name.c_str());
                    else std::snprintf(lbl, sizeof(lbl), "%s", s.mission_name.c_str());
                    std::string help = "Saved " + vicefix_saves::format_unix_time(s.saved_unix) +
                                       ". Load any slot anytime from Pause > Game > Load Game.";
                    add_act(s_sl, lbl, help, "info");
                }
            }
        }
    }

    g_save_page.page_id = pid;
    g_save_page.rows = std::move(binds);
    return g_gui.settings_page_open(g_gui.ctx, pid) == VISE_OK;
}

static void poll_saves_page() {
    if (!gui_has(g_gui.settings_page_row_poll, offsetof(vise_gameui_api_v1, settings_page_row_poll))) return;
    std::lock_guard<std::mutex> lk(g_save_page.mtx);
    if (g_save_page.page_id == 0 || g_save_page.rows.empty()) return;

    auto set_help = [&](uint32_t rid, const std::string& h) {
        if (gui_has(g_gui.settings_page_row_set_help, offsetof(vise_gameui_api_v1, settings_page_row_set_help))) {
            std::string sh = sanitize_vise_text(h, 245u);
            g_gui.settings_page_row_set_help(g_gui.ctx, rid, sh.c_str());
        }
    };

    for (const auto& r : g_save_page.rows) {
        int32_t iv = 0, chg = 0;
        float fv = 0.0f;
        if (g_gui.settings_page_row_poll(g_gui.ctx, r.row_id, &iv, &fv, &chg) != VISE_OK || chg == 0) continue;

        if (r.role == "auto_sync") {
            { std::lock_guard<std::mutex> slk(g_saves.mtx); g_saves.auto_sync = (iv != 0); }
            update_ini_key(g_plugins_dir / "mod_manager_bridge.ini", "[saves]", "auto_sync_saves", iv ? "1" : "0", true);
        } else if (r.role == "port_toggle") {
            {
                std::lock_guard<std::mutex> slk(g_saves.mtx);
                if (iv != 0) g_saves.enabled_targets.insert(r.port_id);
                else g_saves.enabled_targets.erase(r.port_id);
            }
            update_ini_key(g_plugins_dir / "mod_manager_bridge.ini", "[saves]", "sync_save_ports", g_saves.serialize_targets(), true);
        } else if (r.role == "sync_now") {
            auto ports = get_cached_ports(true);
            auto rep = g_saves.sync_to_enabled_ports(g_title_data_dir, ports);
            set_help(r.row_id, rep.summary);
        } else if (r.role == "backup_now") {
            std::string bpath;
            if (vicefix_saves::backup_port_saves(g_title_data_dir, bpath)) {
                set_help(r.row_id, "Safety backup created cleanly in data/7952987A/save-backups/.");
            } else {
                set_help(r.row_id, "Backup failed: active saves folder not accessible.");
            }
        } else if (r.role == "import_src") {
            g_save_page.selected_import_port = std::clamp(iv, 0, std::max(0, static_cast<int>(g_save_page.other_ports.size()) - 1));
        } else if (r.role == "import_now" && !g_save_page.other_ports.empty()) {
            const auto& src = g_save_page.other_ports[std::clamp(g_save_page.selected_import_port, 0, static_cast<int>(g_save_page.other_ports.size()) - 1)];
            int cnt = 0;
            if (vicefix_saves::sync_saves_one_way(src.title_data_dir, g_title_data_dir, cnt)) {
                { std::lock_guard<std::mutex> slk(g_saves.mtx); g_saves.baseline_sig = vicefix_saves::compute_saves_signature(g_title_data_dir); }
                set_help(r.row_id, "Imported " + std::to_string(cnt) + " save container(s) from " + src.display_name +
                                   " (safety backup created). Use Pause > Game > Load Game to load.");
            } else {
                set_help(r.row_id, "No story saves found in " + src.display_name + " to import.");
            }
        }
    }
}

static int32_t VISE_CALL on_pause_saves_select(void* /*user*/, vise_handle_t /*entry*/) {
    return rebuild_and_open_saves_page() ? 0 : 1;
}

static void poll_all_native_settings_pages() {
    poll_stock_settings_rows();
    poll_native_settings_page();
}

// ---------------------------------------------------------------------------
// Fallback 16:9-Safe Direct2D Pause > Mods Renderer (used ONLY if ABI < 1.11)
// ---------------------------------------------------------------------------
struct PauseUiState {
    std::mutex mtx;
    std::vector<ModRow> mods;
    AllConfigs cfg;
    int tab = 0; // 0=INSTALLED MODS, 1=GAMEPLAY, 2=WORLD & LIFE
    int sel = 0;
    int scroll = 0;
    int hover_row = -1;
    int hover_tab = -1;
    std::string toast;
    uint64_t toast_until = 0;
    bool using_pad = false;
    bool prev_up = false, prev_dn = false, prev_lt = false, prev_rt = false;
    bool prev_tl = false, prev_tr = false, prev_ok = false, prev_bk = false, prev_rst = false;
    bool prev_lmb = false, prev_rmb = false;
    int last_mx = -1, last_my = -1;

    // Direct2D compositor 3x1 tile canvas cache (each tile strictly <= 1024x1024 to satisfy VISE kMaxLiveCanvasDim=1024!)
    gta6ui::Gta6Compositor comp;
    uint64_t icons_ver = 0;
    uint32_t page_cid[3] = {0, 0, 0};
    uint32_t page_w = 0, page_h = 0;
    uint32_t cur_cid = 0;
    uint64_t last_sig = 0;
};
static PauseUiState g_pui;

static void close_pause_mods_page() {
    if (!g_pause_page_open.exchange(false, std::memory_order_acq_rel)) return;
    g_last_submenu_esc_ms.store(GetTickCount64(), std::memory_order_release);
    g_wheel_accum.store(0, std::memory_order_relaxed);
    if (g_host && vise_handle_valid(g_pause_entry)) {
        if (g_host->return_to_pause_entry) g_host->return_to_pause_entry(g_host->ctx, g_pause_entry);
        if (g_host->set_pause_page_active) g_host->set_pause_page_active(g_host->ctx, g_pause_entry, 0);
    }
}

static int32_t VISE_CALL on_pause_mods_select(void* /*user*/, vise_handle_t /*entry*/) {
    if (!g_host) return 0;
    // Always rebuild fresh so newly installed/uninstalled mods & dynamic .ini/.json files show up immediately!
    destroy_all_closed_pages(-1);
    // Prefer GTA VI's LITERAL native Scaleform Settings screen (VISE 1.2.0 ABI 1.11)!
    if (ensure_native_settings_page()) {
        sync_native_settings_page_values();
        g_mods_page_opened_ms.store(GetTickCount64(), std::memory_order_release);
        if (g_gui.settings_page_open(g_gui.ctx, g_nsp.page_id) == VISE_OK) {
            if (g_host->log) g_host->log(g_host->ctx, VISE_LOG_INFO, sv("[ModManagerBridge] Pause > Mods opened via native GTA VI Settings Page"));
            return 0; // PauseRouteScope passthrough opens GTA VI's real Settings UI!
        }
    }
    // Fallback for hosts without Scaleform Settings Page API: open unified Searchable Mod Browser!
    g_mods_browser_open_requested.store(true, std::memory_order_release);
    if (g_host->log) g_host->log(g_host->ctx, VISE_LOG_INFO, sv("[ModManagerBridge] Pause > Mods opened via Mod Browser fallback"));
    return 1;
}

static int32_t VISE_CALL on_pause_mods_command(void* /*user*/, vise_handle_t /*entry*/, const vise_pause_command_v1* /*cmd*/) {
    return g_pause_page_open.load(std::memory_order_acquire) ? 1 : 0;
}

enum PauseRowKind { ROW_HEADER = -1, ROW_MOD = 0, ROW_TOGGLE = 1, ROW_CHOICE = 2, ROW_SLIDER = 3, ROW_ACTION = 4 };

struct PauseRowItem {
    std::string label, desc, controls, file, preview_img;
    PauseRowKind kind = ROW_TOGGLE;
    bool bool_val = false, is_core = false;
    std::string val_text;
    int choice_idx = 1, choice_tot = 1;
    float slider_frac = 0.0f;
    double slider_min = 0.0, slider_max = 1.0, slider_step = 0.25;
    std::string sec, key, mod_kind, def_val;
};

static int find_idx(const std::vector<std::string>& opts, const std::string& cur) {
    std::string lo = to_lower(cur);
    for (int i = 0; i < static_cast<int>(opts.size()); ++i)
        if (to_lower(opts[i]) == lo) return i + 1;
    return 1;
}

static std::vector<PauseRowItem> build_pause_rows(const PauseUiState& st) {
    std::vector<PauseRowItem> out;
    const auto& c = st.cfg;
    auto add_hdr = [&](const char* h) {
        PauseRowItem r; r.label = h; r.kind = ROW_HEADER; out.push_back(std::move(r));
    };
    auto add_tog = [&](const char* lbl, const char* desc, const char* ctrl, const char* file, const char* img,
                       const char* sec, const char* k, bool v, const char* defv) {
        PauseRowItem r;
        r.label = lbl; r.desc = desc; r.controls = ctrl; r.file = file; r.preview_img = img;
        r.kind = ROW_TOGGLE; r.bool_val = v; r.sec = sec; r.key = k; r.def_val = defv;
        out.push_back(std::move(r));
    };

    if (st.tab == 0) {
        add_hdr("INSTALLED MODS");
        for (const auto& m : st.mods) {
            PauseRowItem r;
            r.label = m.meta.title; r.desc = m.meta.summary; r.controls = m.meta.controls;
            r.file = m.file + "  (" + std::to_string(m.size_kb) + " KB)";
            r.preview_img = m.meta.preview_img;
            r.kind = ROW_MOD; r.bool_val = m.enabled; r.is_core = m.meta.protected_core; r.mod_kind = m.kind;
            out.push_back(std::move(r));
        }
    } else if (st.tab == 1) {
        add_hdr("CRIMINAL PROFILE & FREEDOM");
        add_tog("Lock Criminal Profile (Professional)",
                "Keeps both Jason and Lucia's **Criminal Profile** locked at Professional indefinitely without altering their Relationship meter.",
                "Applies live the moment you resume gameplay.", "classic_mode_vise.ini", "",
                "classic", "lock_profile_professional", c.lock_profile, "true");
        add_tog("Draw & Use Weapons Anywhere",
                "Removes interior, safehouse, club, shop, and calm-zone weapon draw restrictions across all of Leonida.",
                "Applies live immediately.", "classic_mode_vise.ini", "",
                "classic", "free_combat", c.free_combat, "true");
        add_tog("Shoot Anybody (Free Roam)",
                "Removes essential and invincibility flags from NPCs in free roam so you can engage anyone freely.",
                "Applies live; respects Mission Safety Exception.", "classic_mode_vise.ini", "",
                "classic", "kill_essential", c.kill_essential, "true");
        add_tog("Shoot Friendly & Ally NPCs",
                "Allows targeting companions and friendly NPCs outside of active story missions.",
                "Applies live.", "classic_mode_vise.ini", "",
                "classic", "kill_allies", c.kill_allies, "true");
        add_tog("Mission Safety Exception",
                "Automatically suspends Shoot Anybody during active story missions so story scripts and objectives never break.",
                "Recommended On.", "classic_mode_vise.ini", "",
                "classic", "mission_exception", c.mission_exception, "true");
        add_hdr("WORLD RULES");
        add_tog("Steal Any Neighborhood Car",
                "Overrides locked neighborhood vehicle restrictions from vanilla GTA VI.",
                "Applies live.", "classic_mode_vise.ini", "",
                "classic", "steal_any_car", c.steal_any_car, "false");
        add_tog("Lock Protagonist Relationship",
                "Optional: prevents negative Jason/Lucia relationship shifts. Keep Off to leave vanilla Relationship changes untouched.",
                "Applies live.", "classic_mode_vise.ini", "",
                "classic", "free_karma", c.free_karma, "false");
    } else if (st.tab == 2) {
        add_hdr("DEALERSHIPS & DIALOGUE");
        {
            PauseRowItem r;
            r.label = "Dealership & Storage Price Scale";
            r.desc = "Scales car, boat, aircraft, and physical storage prices across all **9 tiered dealerships** and **3D Phone Apps**. 1.00x is balanced for single-player progression.";
            r.controls = "Use Left / Right or drag the slider bar.";
            r.file = "leonida_dealers.json"; r.kind = ROW_SLIDER;
            char nb[32]; std::snprintf(nb, sizeof(nb), "%.2fx", c.dl_mult);
            r.val_text = nb; r.slider_min = 0.25; r.slider_max = 5.00; r.slider_step = 0.25;
            r.slider_frac = static_cast<float>((c.dl_mult - 0.25) / (5.00 - 0.25));
            r.sec = "dealers"; r.key = "price_multiplier"; r.def_val = "1.00";
            out.push_back(std::move(r));
        }
        {
            PauseRowItem r;
            r.label = "NPC Voice Source";
            r.desc = "**Native First** prioritizes Rockstar's built-in GTA VI ambient voice database and facial viseme lip-sync on every service NPC, using mastered 44.1 kHz studio audio only as fallback.";
            r.controls = "Applies live at all dealerships, hotels & pet sanctuaries.";
            r.file = "leonida_dealers.json"; r.kind = ROW_CHOICE;
            std::vector<std::string> vm_ids = {"native_first", "native_only", "studio_custom", "muted"};
            std::vector<std::string> vm_lbl = {"Native First", "Native Only", "Studio Custom", "Muted"};
            r.choice_idx = find_idx(vm_ids, c.dl_voice_mode); r.choice_tot = 4;
            r.val_text = vm_lbl[r.choice_idx - 1];
            r.sec = "dealers"; r.key = "voice_mode"; r.def_val = "native_first";
            out.push_back(std::move(r));
        }
        add_tog("Custom Map & Minimap Icons",
                "Displays custom 128x128 GTA VI icons for all 9 dealerships, 7 walk-in hotels, 3 pet shops & storage facilities, grouped under Pause Map filter rows.",
                "Applies live on resume.", "leonida_dealers.json", "",
                "dealers", "show_blips", c.dl_blips, "true");
        add_tog("Showroom 3D Camera Orbit",
                "Slowly orbits the cinematic presentation camera around showroom vehicles while you browse specs.",
                "Applies live at all physical showrooms.", "leonida_dealers.json", "",
                "dealers", "camera_orbit", c.dl_orbit, "true");
        add_hdr("IMMERSION, SLEEP & COMPANIONS");
        add_tog("Sleep In Any Bed",
                "Detects all 74 verified GTA VI bed, bunk, hospital bed & mattress props anywhere across Leonida so you can rest and advance time.",
                "Approach any bed in any interior and interact.", "leonida_sleep.json", "",
                "world", "sleep_enabled", c.sleep_enabled, "true");
        add_tog("Sleep Restores Health & Stamina",
                "Fully replenishes health and stamina after resting in any bed or rented hotel suite.",
                "Applies live.", "leonida_sleep.json", "",
                "world", "sleep_heal", c.sleep_heal, "true");
        add_tog("Companion Pet Hunger & Feeding",
                "Active domestic pets and big exotic companions gradually get hungry; feeding treats builds Bond and heals them.",
                "Focus on your pet (LT / Right-Click) for native options.", "leonida_pets.json", "",
                "world", "pet_hunger", c.pet_hunger, "true");
        add_tog("Companion Pet Auto-Defend AI",
                "Combat-capable companions (Shepherds, Rottweilers, Panthers, Tigers, Bears, Alligators) automatically defend you against attackers.",
                "Applies live.", "leonida_pets.json", "",
                "world", "pet_combat", c.pet_combat, "true");
    } else if (st.tab == 3) {
        add_hdr("REAL GARAGES VI & SUNSHINE");
        {
            PauseRowItem r;
            r.label = "Real Garages Price Scale";
            r.desc = "Scales pricing for Sunshine's 9 commercial lots, 2 marinas, Southpoint Airfield, and Rafi's custom tuning services.";
            r.controls = "Saved to plugins/real-garages-vi.ini (active next launch).";
            r.file = "real-garages-vi.ini"; r.kind = ROW_SLIDER;
            double v = std::clamp(std::atof(c.rg_mult.c_str()), 0.5, 3.0);
            char nb[32]; std::snprintf(nb, sizeof(nb), "%.2fx", v);
            r.val_text = nb; r.slider_min = 0.5; r.slider_max = 3.0; r.slider_step = 0.25;
            r.slider_frac = static_cast<float>((v - 0.5) / 2.5);
            r.sec = "real_garages"; r.key = "price_multiplier"; r.def_val = "1.00";
            out.push_back(std::move(r));
        }
        add_tog("Real Garages Everything Free",
                "Makes Sunshine lots, deliveries and Rafi's garage upgrades free. Keep Off for realistic progression.",
                "Saved to plugins/real-garages-vi.ini.", "real-garages-vi.ini", "",
                "real_garages", "everything_free", c.rg_free, "false");
        add_tog("Armored Vehicles at Rafi's",
                "Unlocks heavy armor plating and bulletproof glass installations at Rafi's Garage.",
                "Saved to plugins/real-garages-vi.ini.", "real-garages-vi.ini", "",
                "real_garages", "armored_vehicles", c.rg_armor, "false");
        add_hdr("VICEGARAGE, MARINAS & HOMESTEAD");
        {
            PauseRowItem r;
            r.label = "Mega-Lot Parking Direction";
            r.desc = "Sets whether vehicles stored in ViceGarage's 172 multi-story bays park nose-out or nose-in.";
            r.controls = "Saved to plugins/ViceGarage.ini.";
            r.file = "ViceGarage.ini"; r.kind = ROW_CHOICE;
            std::vector<std::string> opts = {"nose out", "nose in"};
            r.choice_idx = find_idx(opts, c.vg_cars); r.choice_tot = 2;
            r.val_text = (r.choice_idx == 1) ? "Nose Out" : "Nose In";
            r.sec = "vicegarage"; r.key = "cars"; r.def_val = "nose out";
            out.push_back(std::move(r));
        }
        {
            PauseRowItem r;
            r.label = "Mega-Lot Auto-Store Priority";
            r.desc = "Controls whether newly stored cars route to ViceGarage mega-lots first or whichever owned garage is closest.";
            r.controls = "Saved to plugins/ViceGarage.ini.";
            r.file = "ViceGarage.ini"; r.kind = ROW_CHOICE;
            std::vector<std::string> opts = {"lots first", "nearest"};
            r.choice_idx = find_idx(opts, c.vg_goto); r.choice_tot = 2;
            r.val_text = (r.choice_idx == 1) ? "Lots First" : "Nearest";
            r.sec = "vicegarage"; r.key = "cars go to"; r.def_val = "lots first";
            out.push_back(std::move(r));
        }
        add_tog("ViceGarageBoats Fuel System",
                "Enables realistic boat fuel consumption and refueling at 88 Leonida dock pumps.",
                "Saved to plugins/ViceGarageBoats.ini.", "ViceGarageBoats.ini", "",
                "viceboats", "fuel", c.vb_fuel, "true");
        {
            PauseRowItem r;
            r.label = "Boat Registration Fee";
            r.desc = "Percentage fee charged when registering vessels at Rub 'n' Tug marinas.";
            r.controls = "Use Left / Right or drag slider (0% - 200%).";
            r.file = "ViceGarageBoats.ini"; r.kind = ROW_SLIDER;
            int v = std::clamp(std::atoi(c.vb_reg.c_str()), 0, 200);
            r.val_text = std::to_string(v) + "%";
            r.slider_min = 0.0; r.slider_max = 200.0; r.slider_step = 25.0;
            r.slider_frac = static_cast<float>(v / 200.0);
            r.sec = "viceboats"; r.key = "registering"; r.def_val = "100";
            out.push_back(std::move(r));
        }
        add_tog("Homestead Real Estate (Native DLL)",
                "18 buyable apartments, houses & Star Island mansions with 20 safehouse garages and interior decorating.",
                "Requires game restart to toggle; owned homes stay safely saved.", "homestead.dll", "",
                "system", "homestead_enabled", c.homestead_enabled, "true");
    } else {
        add_hdr("ULTRAWIDE & DISPLAY ADAPTATION");
        {
            PauseRowItem r;
            r.label = "Ultrawide HUD & Canvas Placement";
            r.desc = "Places GTA VI's minimap, Pause Menu, Map and HUD across full **21:9 / 32:9 ultrawide** edges instead of a centered 16:9 box.";
            r.controls = "Writes hud_placement to settings.ini (paired with Virtual Ultrawide UI).";
            r.file = "settings.ini"; r.kind = ROW_CHOICE;
            std::vector<std::string> opts = {"screen edges", "centered", "default"};
            std::vector<std::string> lbls = {"Screen Edges", "Centered 16:9", "Default"};
            r.choice_idx = find_idx(opts, c.hud_placement); r.choice_tot = 3;
            r.val_text = lbls[r.choice_idx - 1];
            r.sec = "hud"; r.key = "hud_placement"; r.def_val = "screen edges";
            out.push_back(std::move(r));
        }
        {
            PauseRowItem r;
            r.label = "Native HUD Scale";
            r.desc = "Adjusts GTA VI's HUD & minimap scale for ultrawide monitors (2560x1080 or 3440x1440).";
            r.controls = "Writes hud_scale to settings.ini.";
            r.file = "settings.ini"; r.kind = ROW_CHOICE;
            std::vector<std::string> opts = {"default", "50%", "75%", "100%", "125%"};
            r.choice_idx = find_idx(opts, c.hud_scale); r.choice_tot = 5;
            r.val_text = opts[r.choice_idx - 1];
            r.sec = "hud"; r.key = "hud_scale"; r.def_val = "default";
            out.push_back(std::move(r));
        }
        add_hdr("SYSTEM & INPUT");
        add_tog("Disable Idle Camera Permanently",
                "Prevents GTA VI's 30-second AFK cinematic idle camera from taking over your camera or hiding interaction menus while standing still.",
                "Applies live immediately on foot and in vehicles.", "mod_manager_bridge.ini", "",
                "system", "disable_idle_cam", c.disable_idle_cam, "true");
        {
            PauseRowItem r;
            r.label = "VISE Trainer Menu Hotkey";
            r.desc = "Key that opens VISE's developer trainer menu. Mod Manager always opens via **Pause > Mods** or **F11**.";
            r.controls = "Saved to plugins/vise-menu-settings.json.";
            r.file = "vise-menu-settings.json"; r.kind = ROW_CHOICE;
            std::vector<std::string> opts = {"45", "115", "116", "119", "120"};
            std::vector<std::string> lbls = {"Insert", "F4", "F5", "F8", "F9"};
            r.choice_idx = find_idx(opts, c.toggle_vk); r.choice_tot = 5;
            r.val_text = lbls[r.choice_idx - 1];
            r.sec = "system"; r.key = "toggle_vk"; r.def_val = "45";
            out.push_back(std::move(r));
        }
        add_tog("vise-mnk Virtual Gamepad Bridge",
                "Auto-standbys whenever native KBM or controller is active; keeps mods portable across runners without native KBM.",
                "Saved to plugins/vise-mnk.ini.", "vise-mnk.ini", "",
                "system", "mnk_enabled", c.mnk_enabled, "true");
        {
            PauseRowItem r;
            r.label = "Rescan All Installed Mods & Configs";
            r.desc = "Immediately re-scans native mods/, plugins/, scripts/ and all INI/JSON config files.";
            r.controls = "Press Enter / A or Click to rescan.";
            r.file = "All mod directories"; r.kind = ROW_ACTION;
            r.val_text = "RESCAN"; r.sec = "action"; r.key = "refresh";
            out.push_back(std::move(r));
        }
    }
    return out;
}

static bool row_selectable(const PauseRowItem& r) { return r.kind != ROW_HEADER; }

static void fix_pause_sel(PauseUiState& st, const std::vector<PauseRowItem>& rows, int dir) {
    int n = static_cast<int>(rows.size());
    if (n == 0) { st.sel = 0; return; }
    st.sel = std::clamp(st.sel, 0, n - 1);
    for (int k = 0; k < n; ++k) {
        if (row_selectable(rows[st.sel])) return;
        st.sel = (st.sel + dir + n) % n;
    }
}

static std::string cycle_str(const std::vector<std::string>& opts, const std::string& cur, int dir) {
    int idx = 0;
    std::string lo = to_lower(cur);
    for (int i = 0; i < static_cast<int>(opts.size()); ++i)
        if (to_lower(opts[i]) == lo) { idx = i; break; }
    int n = static_cast<int>(opts.size());
    return opts[(idx + dir + n) % n];
}

static void pause_set_slider_frac(PauseUiState& st, const PauseRowItem& r, float frac) {
    double raw = r.slider_min + std::clamp(static_cast<double>(frac), 0.0, 1.0) * (r.slider_max - r.slider_min);
    double stepped = std::round((raw - r.slider_min) / r.slider_step) * r.slider_step + r.slider_min;
    stepped = std::clamp(stepped, r.slider_min, r.slider_max);
    char nb[32];
    if (r.slider_step >= 1.0) std::snprintf(nb, sizeof(nb), "%d", static_cast<int>(std::round(stepped)));
    else std::snprintf(nb, sizeof(nb), "%.2f", stepped);
    std::string msg = apply_set_config(r.sec, r.key, nb);
    st.cfg = read_all_configs();
    st.toast = msg; st.toast_until = GetTickCount64() + 2500;
    emit_state(msg);
}

static void pause_activate_row(PauseUiState& st, const PauseRowItem& r, int dir) {
    std::string msg;
    if (r.kind == ROW_MOD) {
        if (r.is_core) msg = r.label + " is a protected VISE core module";
        else msg = apply_toggle_mod(r.mod_kind, r.file.substr(0, r.file.find("  (")), !r.bool_val);
    } else if (r.kind == ROW_TOGGLE) {
        msg = apply_set_config(r.sec, r.key, r.bool_val ? "false" : "true");
    } else if (r.kind == ROW_SLIDER) {
        int d = (dir == 0) ? 1 : dir;
        double cur = r.slider_min + r.slider_frac * (r.slider_max - r.slider_min);
        double nv = std::clamp(std::round(((cur + d * r.slider_step) - r.slider_min) / r.slider_step) * r.slider_step + r.slider_min, r.slider_min, r.slider_max);
        char nb[32];
        if (r.slider_step >= 1.0) std::snprintf(nb, sizeof(nb), "%d", static_cast<int>(std::round(nv)));
        else std::snprintf(nb, sizeof(nb), "%.2f", nv);
        msg = apply_set_config(r.sec, r.key, nb);
    } else if (r.kind == ROW_CHOICE) {
        int d = (dir == 0) ? 1 : dir;
        if (r.sec == "dealers" && r.key == "voice_mode")
            msg = apply_set_config("dealers", "voice_mode", cycle_str({"native_first", "native_only", "studio_custom", "muted"}, st.cfg.dl_voice_mode, d));
        else if (r.sec == "vicegarage" && r.key == "cars")
            msg = apply_set_config("vicegarage", "cars", cycle_str({"nose out", "nose in"}, st.cfg.vg_cars, d));
        else if (r.sec == "vicegarage" && r.key == "cars go to")
            msg = apply_set_config("vicegarage", "cars go to", cycle_str({"lots first", "nearest"}, st.cfg.vg_goto, d));
        else if (r.sec == "hud" && r.key == "hud_placement")
            msg = apply_set_config("hud", "hud_placement", cycle_str({"screen edges", "centered", "default"}, st.cfg.hud_placement, d));
        else if (r.sec == "hud" && r.key == "hud_scale")
            msg = apply_set_config("hud", "hud_scale", cycle_str({"default", "50%", "75%", "100%", "125%"}, st.cfg.hud_scale, d));
        else if (r.sec == "system" && r.key == "toggle_vk")
            msg = apply_set_config("system", "toggle_vk", cycle_str({"45", "115", "116", "119", "120"}, st.cfg.toggle_vk, d));
    } else if (r.kind == ROW_ACTION && r.key == "refresh") {
        msg = "Rescanned all installed mods & configs";
    }
    st.mods = scan_all_mods();
    st.cfg = read_all_configs();
    st.toast = msg;
    st.toast_until = GetTickCount64() + 3000;
    emit_state(msg);
}

static const char* grade_label_localized(vicefix_ach::TrophyGrade g) {
    using namespace vicefix_i18n;
    switch (g) {
    case vicefix_ach::TrophyGrade::Platinum: return tr(Key::AchPlatinum);
    case vicefix_ach::TrophyGrade::Gold:     return tr(Key::AchGold);
    case vicefix_ach::TrophyGrade::Silver:   return tr(Key::AchSilver);
    case vicefix_ach::TrophyGrade::Bronze:   return tr(Key::AchBronze);
    case vicefix_ach::TrophyGrade::ViceFix:  return tr(Key::TabViceFix);
    default:                                 return "";
    }
}

static void render_3tile_doc(const vise_draw_api_v1* d, const gta6ui::UiDoc& doc, uint64_t sig_hash,
                             float sw, float sh, uint32_t rw, uint32_t rh, bool show_cur, float mx, float my) {
    uint32_t tw = rw / 3u;
    if (g_pui.page_cid[0] == 0 || g_pui.page_cid[1] == 0 || g_pui.page_cid[2] == 0 || g_pui.page_w != rw || g_pui.page_h != rh) {
        for (int i = 0; i < 3; ++i) {
            if (g_pui.page_cid[i] != 0 && d->destroy_canvas) d->destroy_canvas(d->ctx, g_pui.page_cid[i]);
            g_pui.page_cid[i] = d->create_canvas(d->ctx, tw, rh);
        }
        g_pui.page_w = rw; g_pui.page_h = rh;
        g_pui.last_sig = 0;
    }
    if (g_pui.cur_cid == 0) {
        std::vector<uint8_t> cpx;
        if (g_pui.comp.render_cursor_sprite(cpx)) {
            uint32_t cid = d->create_canvas(d->ctx, 32, 32);
            if (cid != 0 && d->update_canvas(d->ctx, cid, cpx.data(), cpx.size(), 32 * 4) != 0)
                g_pui.cur_cid = cid;
        }
    }
    if (g_pui.page_cid[0] != 0 && g_pui.page_cid[1] != 0 && g_pui.page_cid[2] != 0 && g_pui.last_sig != sig_hash) {
        std::vector<uint8_t> rgba;
        if (g_pui.comp.render(doc, rw, rh, rgba)) {
            const size_t tile_row = static_cast<size_t>(tw) * 4u;
            const size_t full_row = static_cast<size_t>(rw) * 4u;
            std::vector<uint8_t> tile_px(tile_row * rh);
            bool all_ok = true;
            for (int t = 0; t < 3; ++t) {
                const size_t x_off = static_cast<size_t>(t) * tile_row;
                for (uint32_t y = 0; y < rh; ++y) {
                    std::memcpy(tile_px.data() + static_cast<size_t>(y) * tile_row,
                                rgba.data() + static_cast<size_t>(y) * full_row + x_off, tile_row);
                }
                if (d->update_canvas(d->ctx, g_pui.page_cid[t], tile_px.data(), tile_px.size(), static_cast<uint32_t>(tile_row)) == 0)
                    all_ok = false;
            }
            if (all_ok) g_pui.last_sig = sig_hash;
        }
    }
    if (g_pui.page_cid[0] != 0 && g_pui.page_cid[1] != 0 && g_pui.page_cid[2] != 0) {
        float w0 = std::floor(sw / 3.0f);
        float w1 = std::floor(sw / 3.0f);
        float w2 = sw - w0 - w1;
        d->draw_canvas(d->ctx, g_pui.page_cid[0], 0.0f,     0.0f, w0, sh, 1.0f, 1.0f, 1.0f, 1.0f);
        d->draw_canvas(d->ctx, g_pui.page_cid[1], w0,       0.0f, w1, sh, 1.0f, 1.0f, 1.0f, 1.0f);
        d->draw_canvas(d->ctx, g_pui.page_cid[2], w0 + w1,  0.0f, w2, sh, 1.0f, 1.0f, 1.0f, 1.0f);
    }
    if (show_cur && g_pui.cur_cid != 0) {
        float cx = mx * (sw / static_cast<float>(rw));
        float cy = my * (sh / static_cast<float>(rh));
        d->draw_canvas(d->ctx, g_pui.cur_cid, cx - 3.0f, cy - 3.0f, 32.0f, 32.0f, 1.0f, 1.0f, 1.0f, 1.0f);
    }
}

static void draw_active_ach_popup(const vise_draw_api_v1* d) {
    if (!d || !d->draw_canvas || !d->create_canvas || !d->update_canvas) return;
    uint64_t now = GetTickCount64();
    bool need_render = false;
    vicefix_ach::UnlockNotification cur_copy;
    uint64_t elapsed = 0;

    {
        // Drain any newly unlocked/preview achievements directly on the render thread too
        // (so Preview Popup appears instantaneously even while the script thread is paused!)
        std::vector<vicefix_ach::UnlockNotification> pending;
        {
            std::lock_guard<std::mutex> alk(g_ach.mtx);
            if (!g_ach.pending_toasts.empty()) pending.swap(g_ach.pending_toasts);
        }
        std::lock_guard<std::mutex> lk(g_ach_popup.mtx);
        for (auto& u : pending) {
            if (g_ach_popup.queue.size() < 16u) g_ach_popup.queue.push_back(std::move(u));
        }
        if (g_ach_popup.showing) {
            elapsed = now - g_ach_popup.start_ms;
            if (elapsed >= 5500u) {
                g_ach_popup.showing = false;
            }
        }
        if (!g_ach_popup.showing && !g_ach_popup.queue.empty()) {
            g_ach_popup.cur = std::move(g_ach_popup.queue.front());
            g_ach_popup.queue.erase(g_ach_popup.queue.begin());
            g_ach_popup.showing = true;
            g_ach_popup.start_ms = now;
            g_ach_popup.canvas_dirty = true;
            elapsed = 0;
        }
        if (!g_ach_popup.showing) return;
        cur_copy = g_ach_popup.cur;
        need_render = g_ach_popup.canvas_dirty || (g_ach_popup.canvas_id == 0);
    }

    if (need_render) {
        uint32_t pw = 0, ph = 0;
        std::vector<uint8_t> px;
        std::string banner = vicefix_i18n::tr(vicefix_i18n::Key::AchUnlockedBanner);
        std::string glbl = grade_label_localized(cur_copy.grade);
        if (g_pui.comp.render_achievement_toast(banner, cur_copy.title, cur_copy.body, cur_copy.gamerscore,
                                                static_cast<int>(cur_copy.grade), glbl, pw, ph, px)) {
            if (g_ach_popup.canvas_id == 0 || g_ach_popup.cw != pw || g_ach_popup.ch != ph) {
                if (g_ach_popup.canvas_id != 0 && d->destroy_canvas) d->destroy_canvas(d->ctx, g_ach_popup.canvas_id);
                g_ach_popup.canvas_id = d->create_canvas(d->ctx, pw, ph);
                g_ach_popup.cw = pw; g_ach_popup.ch = ph;
            }
            if (g_ach_popup.canvas_id != 0 && d->update_canvas(d->ctx, g_ach_popup.canvas_id, px.data(), px.size(), pw * 4u) != 0) {
                std::lock_guard<std::mutex> lk(g_ach_popup.mtx);
                g_ach_popup.canvas_dirty = false;
            }
        }
    }

    if (g_ach_popup.canvas_id == 0) return;

    // Smooth cubic ease-out slide in (0..320ms), hold (320..5150ms), ease-in slide out (5150..5500ms)
    float t_vis = 1.0f;
    float slide_y = 0.0f;
    if (elapsed < 320u) {
        float t = static_cast<float>(elapsed) / 320.0f;
        float e = 1.0f - (1.0f - t) * (1.0f - t) * (1.0f - t);
        t_vis = e;
        slide_y = (1.0f - e) * -36.0f;
    } else if (elapsed > 5150u) {
        float t = std::clamp(static_cast<float>(elapsed - 5150u) / 350.0f, 0.0f, 1.0f);
        float e = 1.0f - t * t;
        t_vis = e;
        slide_y = -t * t * 28.0f;
    }

    float sw = std::max(640.0f, d->viewport_width);
    float sh = std::max(480.0f, d->viewport_height);
    float u = std::clamp(sh / 1080.0f, 0.72f, 2.0f);
    float dw = static_cast<float>(g_ach_popup.cw) * u;
    float dh = static_cast<float>(g_ach_popup.ch) * u;
    float dx = (sw - dw) * 0.5f;
    float dy = 44.0f * u + slide_y * u;
    d->draw_canvas(d->ctx, g_ach_popup.canvas_id, dx, dy, dw, dh, 1.0f, 1.0f, 1.0f, t_vis);
}

static void draw_active_discovery_card(const vise_draw_api_v1* d) {
    if (!d || !d->draw_canvas || !d->create_canvas || !d->update_canvas) return;
    // UI-06: Suppress Discovery Card whenever ANY ViceFix overlay, native settings page, or Luau menu is active!
    if (is_any_vicefix_overlay_open() || g_menu.open || g_casino_ui_open.load(std::memory_order_acquire)) return;
    {
        std::lock_guard<std::mutex> ulk(g_ui_lock.mtx);
        if (g_ui_lock.last_busy) return;
    }
    uint64_t now = GetTickCount64();
    std::string kicker, title, body, footer, mode;
    uint64_t elapsed = 0, dur = 7400u;
    bool need_render = false;
    float rem = 1.0f;

    {
        std::lock_guard<std::mutex> lk(g_disc_card.mtx);
        if (!g_disc_card.showing) return;
        elapsed = now - g_disc_card.start_ms;
        dur = std::max<uint64_t>(1500u, g_disc_card.duration_ms);
        if (elapsed >= dur + 360u) {
            g_disc_card.showing = false;
            return;
        }
        rem = 1.0f - std::clamp(static_cast<float>(elapsed) / static_cast<float>(dur), 0.0f, 1.0f);
        int bucket = static_cast<int>(rem * 40.0f);
        if (g_disc_card.dirty || g_disc_card.canvas_id == 0 || bucket != g_disc_card.last_prog_bucket) {
            need_render = true;
            g_disc_card.last_prog_bucket = bucket;
            kicker = g_disc_card.kicker; title = g_disc_card.title;
            body = g_disc_card.body; footer = g_disc_card.footer; mode = g_disc_card.input_mode;
        }
    }

    if (need_render) {
        uint32_t pw = 0, ph = 0;
        std::vector<uint8_t> px;
        if (g_pui.comp.render_discovery_card(kicker, title, body, footer, mode, rem, pw, ph, px)) {
            if (g_disc_card.canvas_id == 0 || g_disc_card.cw != pw || g_disc_card.ch != ph) {
                if (g_disc_card.canvas_id != 0 && d->destroy_canvas) d->destroy_canvas(d->ctx, g_disc_card.canvas_id);
                g_disc_card.canvas_id = d->create_canvas(d->ctx, pw, ph);
                g_disc_card.cw = pw; g_disc_card.ch = ph;
            }
            if (g_disc_card.canvas_id != 0 && d->update_canvas(d->ctx, g_disc_card.canvas_id, px.data(), px.size(), pw * 4u) != 0) {
                std::lock_guard<std::mutex> lk(g_disc_card.mtx);
                g_disc_card.dirty = false;
            }
        }
    }

    if (g_disc_card.canvas_id == 0) return;

    float alpha = 1.0f, slide_x = 0.0f;
    if (elapsed < 280u) {
        float t = static_cast<float>(elapsed) / 280.0f;
        float e = 1.0f - (1.0f - t) * (1.0f - t) * (1.0f - t);
        alpha = e;
        slide_x = (1.0f - e) * -32.0f;
    } else if (elapsed > dur) {
        float t = std::clamp(static_cast<float>(elapsed - dur) / 360.0f, 0.0f, 1.0f);
        alpha = 1.0f - t * t;
        slide_x = -t * t * 24.0f;
    }

    float sw = std::max(640.0f, d->viewport_width);
    float sh = std::max(480.0f, d->viewport_height);
    float u = std::clamp(sh / 1080.0f, 0.72f, 2.0f);
    float safe_w = std::min(sw, sh * (16.0f / 9.0f));
    float safe_x = (sw - safe_w) * 0.5f;
    float dw = static_cast<float>(g_disc_card.cw) * u;
    float dh = static_cast<float>(g_disc_card.ch) * u;
    float dx = safe_x + (40.0f + slide_x) * u;
    float dy = sh * 0.27f;
    d->draw_canvas(d->ctx, g_disc_card.canvas_id, dx, dy, dw, dh, 1.0f, 1.0f, 1.0f, alpha);
}

static void draw_ach_stats_overlay(const vise_draw_api_v1* d) {
    ensure_mouse_hook();
    float sw = std::max(640.0f, d->viewport_width);
    float sh = std::max(480.0f, d->viewport_height);
    uint32_t rh = static_cast<uint32_t>(std::clamp(static_cast<int>(sh), 480, 1024));
    uint32_t rw = static_cast<uint32_t>(std::clamp(static_cast<int>(std::lround(static_cast<double>(rh) * sw / sh)), 960, 3072));
    rw = (rw / 3u) * 3u;

    HWND hw = find_game_hwnd();
    bool fg = (!hw) || (GetForegroundWindow() == hw);
    auto kdown = [&](int vk) { return fg && ((GetAsyncKeyState(vk) & 0x8000) != 0); };

    float mx = rw * 0.5f, my = rh * 0.5f;
    bool lmb = false, rmb = false;
    if (hw) {
        RECT cr{}; GetClientRect(hw, &cr);
        int cw = std::max(1, static_cast<int>(cr.right - cr.left));
        int ch = std::max(1, static_cast<int>(cr.bottom - cr.top));
        POINT pt{cw / 2, ch / 2};
        if (GetCursorPos(&pt)) ScreenToClient(hw, &pt);
        mx = std::clamp(static_cast<float>(pt.x) * (static_cast<float>(rw) / cw), 0.0f, static_cast<float>(rw));
        my = std::clamp(static_cast<float>(pt.y) * (static_cast<float>(rh) / ch), 0.0f, static_cast<float>(rh));
        lmb = kdown(VK_LBUTTON);
        rmb = kdown(VK_RBUTTON);
    }
    int wheel = g_wheel_accum.exchange(0, std::memory_order_relaxed);

    bool p_up = false, p_dn = false, p_tl = false, p_tr = false, p_ok = false, p_bk = false, p_alt = false, p_ext = false;
    if (g_xinput_get_state) {
        XINPUT_STATE xs{};
        if (g_xinput_get_state(0, &xs) == ERROR_SUCCESS) {
            WORD b = xs.Gamepad.wButtons;
            p_up = (b & XINPUT_GAMEPAD_DPAD_UP) || xs.Gamepad.sThumbLY > 18000;
            p_dn = (b & XINPUT_GAMEPAD_DPAD_DOWN) || xs.Gamepad.sThumbLY < -18000;
            p_tl = (b & XINPUT_GAMEPAD_LEFT_SHOULDER) != 0;
            p_tr = (b & XINPUT_GAMEPAD_RIGHT_SHOULDER) != 0;
            p_ok = (b & XINPUT_GAMEPAD_A) != 0;
            p_bk = (b & XINPUT_GAMEPAD_B) != 0;
            p_alt = (b & XINPUT_GAMEPAD_X) != 0;
            p_ext = (b & XINPUT_GAMEPAD_Y) != 0;
        }
    }

    bool k_up = kdown(VK_UP) || kdown('W'), k_dn = kdown(VK_DOWN) || kdown('S');
    bool k_tl = kdown('Q') || kdown(VK_LEFT), k_tr = kdown('E') || kdown(VK_RIGHT);
    bool k_ok = kdown(VK_RETURN) || kdown(VK_SPACE);
    bool k_bk = kdown(VK_ESCAPE);
    bool k_alt = kdown('T');
    bool k_ext = kdown('F');

    uint64_t now_ms = GetTickCount64();
    bool should_close = false;
    int cur_tab = 0, cur_sel = 0, cur_scroll = 0, cur_hrow = -1, cur_htab = -1;
    bool using_pad = false;
    std::string toast_now;

    std::vector<const vicefix_ach::AchievementDef*> list;
    {
        std::lock_guard<std::mutex> lk(g_ach_ui.mtx);
        bool settled = (now_ms - g_ach_ui.opened_ms) > 240u;
        bool up = k_up || p_up, dn = k_dn || p_dn, tl = k_tl || p_tl, tr = k_tr || p_tr;
        bool ok = k_ok || p_ok, bk = k_bk || p_bk, alt = k_alt || p_alt, ext = k_ext || p_ext;
        if (p_up || p_dn || p_tl || p_tr || p_ok || p_bk || p_alt || p_ext) g_ach_ui.using_pad = true;
        if (k_up || k_dn || k_tl || k_tr || k_ok || k_bk || k_alt || k_ext || lmb || rmb || wheel != 0) g_ach_ui.using_pad = false;
        bool moved = (g_ach_ui.last_mx >= 0) && (std::abs(static_cast<int>(mx) - g_ach_ui.last_mx) > 1 || std::abs(static_cast<int>(my) - g_ach_ui.last_my) > 1);
        if (moved) g_ach_ui.using_pad = false;
        g_ach_ui.last_mx = static_cast<int>(mx); g_ach_ui.last_my = static_cast<int>(my);

        bool e_up = up && !g_ach_ui.prev_up, e_dn = dn && !g_ach_ui.prev_dn;
        bool e_tl = tl && !g_ach_ui.prev_tl, e_tr = tr && !g_ach_ui.prev_tr;
        bool e_ok = settled && ok && !g_ach_ui.prev_ok;
        bool e_bk = settled && ((bk && !g_ach_ui.prev_bk) || (rmb && !g_ach_ui.prev_rmb));
        bool e_alt = settled && alt && !g_ach_ui.prev_alt;
        bool e_ext = settled && ext && !g_ach_ui.prev_ext;
        bool e_lmb = settled && lmb && !g_ach_ui.prev_lmb;
        g_ach_ui.prev_up = up; g_ach_ui.prev_dn = dn; g_ach_ui.prev_tl = tl; g_ach_ui.prev_tr = tr;
        g_ach_ui.prev_ok = ok; g_ach_ui.prev_bk = bk; g_ach_ui.prev_alt = alt; g_ach_ui.prev_ext = ext;
        g_ach_ui.prev_lmb = lmb; g_ach_ui.prev_rmb = rmb;

        if (e_bk) {
            should_close = true;
        } else {
            if (e_tl) { g_ach_ui.tab = (g_ach_ui.tab + 4) % 5; g_ach_ui.sel = 0; g_ach_ui.scroll = 0; }
            if (e_tr) { g_ach_ui.tab = (g_ach_ui.tab + 1) % 5; g_ach_ui.sel = 0; g_ach_ui.scroll = 0; }
            // Mouse hover/click on the 5 centered top-bar tabs (`bar_h = 88*k`)
            {
                float k_tab = static_cast<float>(rh) / 1041.0f;
                g_ach_ui.hover_tab = -1;
                if (!g_ach_ui.using_pad && my >= 12.0f * k_tab && my <= 84.0f * k_tab) {
                    float bar_x0 = std::max(320.0f * k_tab, static_cast<float>(rw) * 0.24f);
                    float bar_w = static_cast<float>(rw) - bar_x0 * 2.0f;
                    if (mx >= bar_x0 && mx <= bar_x0 + bar_w && bar_w > 100.0f) {
                        int ti = std::clamp(static_cast<int>((mx - bar_x0) / (bar_w / 5.0f)), 0, 4);
                        g_ach_ui.hover_tab = ti;
                        if (e_lmb && g_ach_ui.tab != ti) {
                            g_ach_ui.tab = ti;
                            g_ach_ui.sel = 0;
                            g_ach_ui.scroll = 0;
                        }
                    }
                }
            }
            list = g_ach.list_for_tab(g_ach_ui.tab);
            int n = static_cast<int>(list.size());
            float u = std::clamp(static_cast<float>(rh) / 1080.0f, 0.72f, 2.2f);
            float k = static_cast<float>(rh) / 1041.0f;
            float sh_top = 88.0f * k + 102.0f * u;
            float sh_bot = static_cast<float>(rh) - 116.0f * u;
            float sh_pitch = 54.0f * k;
            int room = std::max(1, static_cast<int>((sh_bot - sh_top) / sh_pitch));

            if (n > 0) {
                if (e_up) g_ach_ui.sel = (g_ach_ui.sel - 1 + n) % n;
                if (e_dn) g_ach_ui.sel = (g_ach_ui.sel + 1) % n;
                if (wheel != 0) g_ach_ui.sel = std::clamp(g_ach_ui.sel + (wheel > 0 ? -1 : 1), 0, n - 1);
                g_ach_ui.sel = std::clamp(g_ach_ui.sel, 0, n - 1);
                if (g_ach_ui.sel < g_ach_ui.scroll) g_ach_ui.scroll = g_ach_ui.sel;
                if (g_ach_ui.sel >= g_ach_ui.scroll + room) g_ach_ui.scroll = g_ach_ui.sel - room + 1;
                g_ach_ui.scroll = std::clamp(g_ach_ui.scroll, 0, std::max(0, n - room));

            // Mouse hover/click on right Stats sheet rows (16:9 safe frame!)
            float safe_w = std::min(static_cast<float>(rw), static_cast<float>(rh) * (16.0f / 9.0f));
            float safe_x0 = (static_cast<float>(rw) - safe_w) * 0.5f;
            float sheet_w = std::min(740.0f * u, std::max(540.0f * u, safe_w * 0.42f));
            float sheet_r = safe_x0 + safe_w - 48.0f * u;
            float sheet_x = sheet_r - sheet_w;
                g_ach_ui.hover_row = -1;
                if (!g_ach_ui.using_pad && mx >= sheet_x && mx <= sheet_r && my >= sh_top && my <= sh_bot) {
                    int idx = g_ach_ui.scroll + static_cast<int>((my - sh_top) / sh_pitch);
                    if (idx >= 0 && idx < n) {
                        g_ach_ui.hover_row = idx;
                        if (moved || e_lmb) g_ach_ui.sel = idx;
                    }
                }
            }
            if (e_ext) {
                bool ns = false;
                { std::lock_guard<std::mutex> alk(g_ach.mtx); g_ach.show_secrets = !g_ach.show_secrets; ns = g_ach.show_secrets; }
                update_ini_key(g_plugins_dir / "mod_manager_bridge.ini", "[achievements]", "show_secrets", ns ? "1" : "0", true);
                g_ach_ui.toast = ns ? "Secret achievement descriptions revealed" : "Secret achievement descriptions hidden";
                g_ach_ui.toast_until = now_ms + 2800u;
            }
            if (e_alt) {
                auto ports = get_cached_ports(true);
                int synced = g_ach.sync_to_all_ports(ports);
                g_ach_ui.toast = "Synced achievements across " + std::to_string(synced) + " installed version(s)";
                g_ach_ui.toast_until = now_ms + 3000u;
            }
            if (e_ok) {
                g_ach.queue_test_toast();
                g_ach_ui.toast = "Preview popup triggered!";
                g_ach_ui.toast_until = now_ms + 2400u;
            }
        }
        cur_tab = g_ach_ui.tab;
        cur_sel = g_ach_ui.sel;
        cur_scroll = g_ach_ui.scroll;
        cur_hrow = g_ach_ui.hover_row;
        cur_htab = g_ach_ui.hover_tab;
        using_pad = g_ach_ui.using_pad;
        if (now_ms < g_ach_ui.toast_until) toast_now = g_ach_ui.toast;
    }

    if (should_close) { close_ach_stats_ui(); return; }

    using namespace vicefix_i18n;
    auto sb = g_ach.compute_breakdown();
    std::map<int, vicefix_ach::AchProgress> snap;
    bool show_sec = false;
    {
        std::lock_guard<std::mutex> alk(g_ach.mtx);
        snap = g_ach.progress;
        show_sec = g_ach.show_secrets;
    }

    gta6ui::UiDoc doc;
    doc.mode = "achievements_stats";
    doc.opaque_backdrop = true;
    doc.title = tr(Key::TitleAchievements);
    doc.tabs = { tr(Key::TabAll), tr(Key::TabStory), tr(Key::TabExploration), tr(Key::TabCombatCrime), tr(Key::TabViceFix) };
    doc.tab_idx = cur_tab;
    doc.tab_hover = cur_htab;
    doc.section_head = doc.tabs[std::clamp(cur_tab, 0, 4)];
    doc.sel_idx = cur_sel;
    doc.scroll_idx = cur_scroll;
    doc.hover_idx = cur_hrow;
    doc.sel_num = list.empty() ? 0 : (cur_sel + 1);
    doc.total_items = static_cast<int>(list.size());
    doc.input_mode = resolve_input_mode(using_pad);
    doc.toast = toast_now;
    doc.toast_col = 0xFD8AB4u;
    doc.cursor_show = false;

    auto& as = doc.ach_stats;
    as.unlocked_official = sb.unlocked_official; as.total_official = sb.total_official;
    as.gs_earned = sb.gs_earned; as.gs_total = sb.gs_total;
    as.plat_got = sb.plat_got; as.plat_tot = sb.plat_tot;
    as.gold_got = sb.gold_got; as.gold_tot = sb.gold_tot;
    as.silver_got = sb.silver_got; as.silver_tot = sb.silver_tot;
    as.bronze_got = sb.bronze_got; as.bronze_tot = sb.bronze_tot;
    as.vf_got = sb.vf_got; as.vf_tot = sb.vf_tot;
    as.show_secrets = show_sec;
    as.lbl_completion = tr(Key::AchCompletion);
    as.lbl_gamerscore = tr(Key::AchGamerscore);
    as.lbl_trophies   = tr(Key::AchTrophies);
    as.lbl_plat       = tr(Key::AchPlatinum);
    as.lbl_gold       = tr(Key::AchGold);
    as.lbl_silver     = tr(Key::AchSilver);
    as.lbl_bronze     = tr(Key::AchBronze);

    std::ostringstream sig;
    sig << "ach|" << rw << "x" << rh << "|" << static_cast<int>(vicefix_i18n::current())
        << "|t" << cur_tab << "|s" << cur_sel << "|sc" << cur_scroll << "|hr" << cur_hrow
        << "|sec" << (show_sec ? 1 : 0) << "|p" << (using_pad ? 1 : 0) << "|" << toast_now;

    for (size_t i = 0; i < list.size(); ++i) {
        const auto* a = list[i];
        auto it = snap.find(a->id);
        int pct = (it != snap.end()) ? it->second.percent : 0;
        bool done = (pct >= 100);
        bool hide = a->secret && !done && !show_sec;

        std::string ach_name = hide ? std::string(tr(Key::AchSecretTitle)) : vicefix_i18n::tr_ach_name(a->id, a->name);
        std::string ach_desc = hide ? std::string(tr(Key::AchSecretHint))  : vicefix_i18n::tr_ach_desc(a->id, a->desc);

        gta6ui::UiRow ur;
        ur.kind = "ach";
        ur.label = ach_name;
        ur.grade = static_cast<int>(a->grade);
        ur.progress = pct;
        ur.unlocked = done;
        if (done) {
            ur.val_text = (a->gamerscore > 0) ? (std::to_string(a->gamerscore) + "G  ✓") : "✓";
        } else if (pct > 0) {
            ur.val_text = std::to_string(pct) + "%";
        } else if (a->gamerscore > 0) {
            ur.val_text = std::to_string(a->gamerscore) + "G";
        } else {
            ur.val_text = "";
        }
        doc.rows.push_back(std::move(ur));
        sig << "|" << a->id << ":" << pct;

        if (static_cast<int>(i) == cur_sel) {
            doc.detail.title = ach_name;
            doc.detail.body  = ach_desc;
            as.sel_grade = static_cast<int>(a->grade);
            as.sel_grade_label = grade_label_localized(a->grade);
            as.sel_progress = pct;
            as.sel_unlocked = done;
            as.sel_gs = a->gamerscore;
            if (done) {
                int64_t ts = (it != snap.end()) ? it->second.unlocked_at : 0;
                as.sel_status = vicefix_ach::Manager::format_timestamp(ts);
            } else if (pct > 0) {
                as.sel_status = tr(Key::AchStatusInProgress);
            } else {
                as.sel_status = tr(Key::AchStatusLocked);
            }
        }
    }

    doc.hints.push_back({"accept", tr(Key::HintPreviewPopup), false});
    doc.hints.push_back({"extra", tr(Key::AchShowSecrets), false});
    doc.hints.push_back({"alt", tr(Key::HintSyncPorts), false});
    doc.hints.push_back({"back", tr(Key::BenchHintBack), false});

    render_3tile_doc(d, doc, fnv1a_64(sig.str()), sw, sh, rw, rh, !using_pad, mx, my);
}

static void draw_bench_infographic_overlay(const vise_draw_api_v1* d) {
    ensure_mouse_hook();
    float sw = std::max(640.0f, d->viewport_width);
    float sh = std::max(480.0f, d->viewport_height);
    uint32_t rh = static_cast<uint32_t>(std::clamp(static_cast<int>(sh), 480, 1024));
    uint32_t rw = static_cast<uint32_t>(std::clamp(static_cast<int>(std::lround(static_cast<double>(rh) * sw / sh)), 960, 3072));
    rw = (rw / 3u) * 3u;

    HWND hw = find_game_hwnd();
    bool fg = (!hw) || (GetForegroundWindow() == hw);
    auto kdown = [&](int vk) { return fg && ((GetAsyncKeyState(vk) & 0x8000) != 0); };

    bool p_lt = false, p_rt = false, p_tl = false, p_tr = false, p_ok = false, p_bk = false, p_ext = false, p_alt = false;
    if (g_xinput_get_state) {
        XINPUT_STATE xs{};
        if (g_xinput_get_state(0, &xs) == ERROR_SUCCESS) {
            WORD b = xs.Gamepad.wButtons;
            p_lt = (b & XINPUT_GAMEPAD_DPAD_LEFT) || xs.Gamepad.sThumbLX < -18000;
            p_rt = (b & XINPUT_GAMEPAD_DPAD_RIGHT) || xs.Gamepad.sThumbLX > 18000;
            p_tl = (b & XINPUT_GAMEPAD_LEFT_SHOULDER) != 0;
            p_tr = (b & XINPUT_GAMEPAD_RIGHT_SHOULDER) != 0;
            p_ok = (b & XINPUT_GAMEPAD_A) != 0;
            p_bk = (b & XINPUT_GAMEPAD_B) != 0;
            p_alt = (b & XINPUT_GAMEPAD_X) != 0;
            p_ext = (b & XINPUT_GAMEPAD_Y) != 0;
        }
    }
    bool k_lt = kdown(VK_LEFT) || kdown('A'), k_rt = kdown(VK_RIGHT) || kdown('D');
    bool k_tl = kdown('Q'), k_tr = kdown('E');
    bool k_ok = kdown(VK_RETURN) || kdown(VK_SPACE);
    bool k_bk = kdown(VK_ESCAPE);
    bool k_ext = kdown('F');
    bool k_alt = kdown('T');
    bool rmb = kdown(VK_RBUTTON);

    uint64_t now_ms = GetTickCount64();
    bool should_close = false, should_rerun = false, should_export = false;
    vicefix_bench::BenchSummary run_copy;
    int run_idx = 0, run_total = 1;
    bool using_pad = false;
    std::string toast_now;

    {
        std::lock_guard<std::mutex> lk(g_bench_ui.mtx);
        if (g_bench_ui.runs.empty()) { should_close = true; }
        else {
            bool settled = (now_ms - g_bench_ui.opened_ms) > 260u;
            bool lt = k_lt || p_lt, rt = k_rt || p_rt, tl = k_tl || p_tl, tr = k_tr || p_tr;
            bool ok = k_ok || p_ok, bk = k_bk || p_bk, ext = k_ext || p_ext, alt = k_alt || p_alt;
            if (p_lt || p_rt || p_tl || p_tr || p_ok || p_bk || p_ext || p_alt) g_bench_ui.using_pad = true;
            if (k_lt || k_rt || k_tl || k_tr || k_ok || k_bk || k_ext || k_alt || rmb) g_bench_ui.using_pad = false;

            bool e_lt = (lt && !g_bench_ui.prev_lt) || (tl && !g_bench_ui.prev_tl);
            bool e_rt = (rt && !g_bench_ui.prev_rt) || (tr && !g_bench_ui.prev_tr) || (settled && alt && !g_bench_ui.prev_alt);
            bool e_ok = settled && ok && !g_bench_ui.prev_ok;
            bool e_bk = settled && ((bk && !g_bench_ui.prev_bk) || (rmb && !g_bench_ui.prev_rmb));
            bool e_ext = settled && ext && !g_bench_ui.prev_ext;
            g_bench_ui.prev_lt = lt; g_bench_ui.prev_rt = rt; g_bench_ui.prev_tl = tl; g_bench_ui.prev_tr = tr;
            g_bench_ui.prev_ok = ok; g_bench_ui.prev_bk = bk; g_bench_ui.prev_ext = ext; g_bench_ui.prev_alt = alt;
            g_bench_ui.prev_rmb = rmb;

            int tot = static_cast<int>(g_bench_ui.runs.size());
            if (e_bk) should_close = true;
            else if (e_ok) { should_close = true; should_rerun = true; }
            else {
                if (e_lt && tot > 1) g_bench_ui.run_idx = (g_bench_ui.run_idx - 1 + tot) % tot;
                if (e_rt && tot > 1) g_bench_ui.run_idx = (g_bench_ui.run_idx + 1) % tot;
                if (e_ext) should_export = true;
            }
            g_bench_ui.run_idx = std::clamp(g_bench_ui.run_idx, 0, tot - 1);
            run_copy = g_bench_ui.runs[g_bench_ui.run_idx];
            run_idx = g_bench_ui.run_idx;
            run_total = tot;
            using_pad = g_bench_ui.using_pad;
            if (now_ms < g_bench_ui.toast_until) toast_now = g_bench_ui.toast;
        }
    }

    if (should_export) {
        std::thread([run_copy, run_idx, run_total]() {
            HRESULT hr = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
            std::string saved;
            bool ok = vicefix_bench::export_infographic_png_to_desktop(run_copy, run_idx + 1, run_total, saved);
            if (SUCCEEDED(hr)) CoUninitialize();
            std::lock_guard<std::mutex> lk(g_bench_ui.mtx);
            g_bench_ui.toast = ok ? vicefix_i18n::tr(vicefix_i18n::Key::BenchSavedDesktop)
                                  : "Could not save image to Desktop.";
            g_bench_ui.toast_until = GetTickCount64() + 4000u;
            g_bench_ui.last_sig = 0;
        }).detach();
    }

    if (should_close) {
        close_bench_infographic();
        if (should_rerun) {
            g_bench_launch_requested.store(true, std::memory_order_release);
            if (g_bench_ui_from_pause.load(std::memory_order_acquire) &&
                gui_has(g_gui.pause_close, offsetof(vise_gameui_api_v1, pause_close))) {
                g_gui.pause_close(g_gui.ctx);
            }
        }
        return;
    }

    gta6ui::UiDoc doc = vicefix_bench::build_infographic_doc(
        run_copy, run_idx + 1, run_total, resolve_input_mode(using_pad), toast_now, false);
    std::ostringstream sig;
    sig << "bench|" << rw << "x" << rh << "|" << static_cast<int>(vicefix_i18n::current())
        << "|r" << run_idx << "/" << run_total << "|" << run_copy.timestamp
        << "|p" << (using_pad ? 1 : 0) << "|" << toast_now;
    render_3tile_doc(d, doc, fnv1a_64(sig.str()), sw, sh, rw, rh, false, 0.0f, 0.0f);
}

// ---------------------------------------------------------------------------
// 1:1 Native Rockstar 5-Tab Settings (`DISPLAY | GRAPHICS | CONTROLS | AUDIO | GAME`)
// + Unified Save Manager + Dedicated Searchable & Filterable Mods Browser!
// Covers List 4 Items 3, 4, 7, 9, 10, 12, 16, 17, 18, 21, 23, 25, 26 natively.
// ---------------------------------------------------------------------------
static std::string read_clipboard_utf8() {
    if (!OpenClipboard(nullptr)) return {};
    std::string res;
    HANDLE h = GetClipboardData(CF_UNICODETEXT);
    if (h) {
        const wchar_t* ws = static_cast<const wchar_t*>(GlobalLock(h));
        if (ws) {
            int n = WideCharToMultiByte(CP_UTF8, 0, ws, -1, nullptr, 0, nullptr, nullptr);
            if (n > 1) {
                res.resize(static_cast<size_t>(n - 1));
                WideCharToMultiByte(CP_UTF8, 0, ws, -1, res.data(), n, nullptr, nullptr);
            }
            GlobalUnlock(h);
        }
    }
    CloseClipboard();
    return trim(res);
}

static void open_gfx_settings_overlay(int initial_tab = 0, bool via_stock_settings = false) {
    std::lock_guard<std::mutex> lk(g_gfx_ui.mtx);
    g_gfx_ui.defs = vicefix_gfx::load_port_settings(g_settings_ini, g_settings_template_ini);
    vicefix_gfx::ensure_dlss5_settings_present(g_runner_root, g_gfx_ui.defs);
    vicefix_opt::inject_extended_display_settings(g_runner_root, g_gfx_ui.defs);
    auto ports = get_cached_ports(true);
    g_gfx_ui.other_ports.clear();
    for (const auto& p : ports) {
        if (!p.is_current && p.has_settings) g_gfx_ui.other_ports.push_back(p);
    }
    if (g_gfx_ui.selected_port >= static_cast<int>(g_gfx_ui.other_ports.size())) g_gfx_ui.selected_port = 0;
    g_gfx_ui.gpu_caps = vicefix_opt::query_hardware_caps();
    g_gfx_ui.gpu_name = g_gfx_ui.gpu_caps.name;
    g_gfx_ui.monitors = vicefix_opt::enumerate_monitors();
    vicefix_gfx::ensure_dlss5_model_installed(g_runner_root, !vicefix_gfx::is_rtx_50_gpu(g_gfx_ui.gpu_name), g_gfx_ui.dlss5_status);
    g_gfx_ui.ctrl = vicefix_ctrl::load_controls(g_runner_root);
    g_gfx_ui.ppi_metrics = vicefix_ctrl::measure_desktop_ppi_sensitivity(find_game_hwnd());
    g_gfx_ui.audio = vicefix_audio::load_audio();
    g_gfx_ui.audio_devices = vicefix_audio::enumerate_output_devices();
    g_gfx_ui.dlc = vicefix_dlc::read_status(g_runner_root);
    g_gfx_ui.selected_port = std::clamp(g_gfx_ui.selected_port, 0, std::max(0, static_cast<int>(g_gfx_ui.other_ports.size()) - 1));
    g_gfx_ui.preset_idx = 0;
    g_gfx_ui.tab = std::clamp(initial_tab, 0, 4);
    g_gfx_ui.sel = 0;
    g_gfx_ui.scroll = 0;
    g_gfx_ui.hover_row = -1;
    g_gfx_ui.hover_tab = -1;
    g_gfx_ui.rebinding = false;
    g_gfx_ui.rebind_idx = -1;
    g_gfx_ui.hold_bench_start_ms = 0;
    g_gfx_ui.hold_bench_frac = 0.0f;
    g_gfx_ui.toast.clear();
    g_gfx_ui.opened_ms = GetTickCount64();
    g_gfx_ui.prev_ok = true; g_gfx_ui.prev_bk = true; g_gfx_ui.prev_lmb = true; g_gfx_ui.prev_del = true;
    g_wheel_accum.store(0, std::memory_order_relaxed);
    g_settings_opened_via_stock.store(via_stock_settings, std::memory_order_release);
    g_gfx_ui_open.store(true, std::memory_order_release);
    if (g_host && g_host->log) {
        char buf[196];
        std::snprintf(buf, sizeof(buf), "[ViceFix] Opened unified 5-tab Settings (tab=%d, %zu gfx/disp, GPU: %s, VRAM %.0f MB)",
                      g_gfx_ui.tab, g_gfx_ui.defs.size(), g_gfx_ui.gpu_name.c_str(), g_gfx_ui.gpu_caps.os_budget_mb);
        g_host->log(g_host->ctx, VISE_LOG_INFO, sv(buf));
    }
}

static void open_mods_browser_overlay() {
    g_mod_installer.reload_catalog();
    g_mod_installer.load_manifest();
    std::lock_guard<std::mutex> lk(g_mods_ui.mtx);
    g_mods_ui.tab = 0;
    g_mods_ui.sel = 0;
    g_mods_ui.scroll = 0;
    g_mods_ui.hover_row = -1;
    g_mods_ui.hover_tab = -1;
    g_mods_ui.typing_search = false;
    g_mods_ui.typing_source = false;
    g_mods_ui.new_source_buf.clear();
    g_mods_ui.confirm_uninst_id.clear();
    g_mods_ui.toast.clear();
    g_mods_ui.opened_ms = GetTickCount64();
    g_mods_ui.prev_ok = true; g_mods_ui.prev_bk = true; g_mods_ui.prev_lmb = true;
    std::memset(g_mods_ui.prev_keys, 0, sizeof(g_mods_ui.prev_keys));
    g_wheel_accum.store(0, std::memory_order_relaxed);
    g_mods_browser_open.store(true, std::memory_order_release);
}

static void open_saves_overlay(bool via_pause_game = false) {
    std::lock_guard<std::mutex> lk(g_saves_ui.mtx);
    auto ports = get_cached_ports(true);
    g_saves_ui.other_ports.clear();
    for (const auto& p : ports) if (!p.is_current) g_saves_ui.other_ports.push_back(p);
    if (g_saves_ui.selected_import_port >= static_cast<int>(g_saves_ui.other_ports.size())) g_saves_ui.selected_import_port = 0;
    g_saves_ui.slots = vicefix_saves::list_save_slots(g_title_data_dir);
    g_saves_ui.sel = 0;
    g_saves_ui.scroll = 0;
    g_saves_ui.hover_row = -1;
    g_saves_ui.toast.clear();
    g_saves_ui.opened_ms = GetTickCount64();
    g_saves_ui.prev_ok = true; g_saves_ui.prev_bk = true; g_saves_ui.prev_lmb = true;
    g_wheel_accum.store(0, std::memory_order_relaxed);
    g_saves_opened_via_game.store(via_pause_game, std::memory_order_release);
    g_saves_ui_open.store(true, std::memory_order_release);
    if (g_host && g_host->log) {
        g_host->log(g_host->ctx, VISE_LOG_INFO, sv("[ViceFix] Opened unified Save Manager overlay"));
    }
}

static void draw_gfx_settings_overlay(const vise_draw_api_v1* d) {
    ensure_mouse_hook();
    float sw = std::max(640.0f, d->viewport_width);
    float sh = std::max(480.0f, d->viewport_height);
    uint32_t rh = static_cast<uint32_t>(std::clamp(static_cast<int>(sh), 480, 1024));
    uint32_t rw = static_cast<uint32_t>(std::clamp(static_cast<int>(std::lround(static_cast<double>(rh) * sw / sh)), 960, 3072));
    rw = (rw / 3u) * 3u;

    gta6ui::UiLayout L = gta6ui::compute_layout(static_cast<float>(rw), static_cast<float>(rh), false, false);
    using namespace vicefix_i18n;
    const std::vector<std::string> TAB_NAMES = {
        tr(Key::TabDisplay), tr(Key::TabGraphics), tr(Key::TabControls), tr(Key::TabAudio), tr(Key::TabGame)
    };

    HWND hw = find_game_hwnd();
    bool fg = (!hw) || (GetForegroundWindow() == hw);
    auto kdown = [&](int vk) { return fg && ((GetAsyncKeyState(vk) & 0x8000) != 0); };

    float mx = rw * 0.5f, my = rh * 0.5f;
    bool lmb = false, rmb = false;
    int client_w = 1920, client_h = 1080;
    get_client_dims(client_w, client_h);
    if (hw) {
        POINT pt{client_w / 2, client_h / 2};
        if (GetCursorPos(&pt)) ScreenToClient(hw, &pt);
        mx = std::clamp(static_cast<float>(pt.x) * (static_cast<float>(rw) / std::max(1, client_w)), 0.0f, static_cast<float>(rw));
        my = std::clamp(static_cast<float>(pt.y) * (static_cast<float>(rh) / std::max(1, client_h)), 0.0f, static_cast<float>(rh));
        lmb = kdown(VK_LBUTTON); rmb = kdown(VK_RBUTTON);
    }
    int wheel = g_wheel_accum.exchange(0, std::memory_order_relaxed);

    XINPUT_STATE xs{};
    bool pad_ok = (g_xinput_get_state && g_xinput_get_state(0, &xs) == ERROR_SUCCESS);
    bool p_up = false, p_dn = false, p_lt = false, p_rt = false, p_tl = false, p_tr = false, p_ok = false, p_bk = false, p_hold_b = false, p_del = false;
    if (pad_ok) {
        WORD b = xs.Gamepad.wButtons;
        p_up = (b & XINPUT_GAMEPAD_DPAD_UP) || xs.Gamepad.sThumbLY > 18000;
        p_dn = (b & XINPUT_GAMEPAD_DPAD_DOWN) || xs.Gamepad.sThumbLY < -18000;
        p_lt = (b & XINPUT_GAMEPAD_DPAD_LEFT) || xs.Gamepad.sThumbLX < -18000;
        p_rt = (b & XINPUT_GAMEPAD_DPAD_RIGHT) || xs.Gamepad.sThumbLX > 18000;
        p_tl = (b & XINPUT_GAMEPAD_LEFT_SHOULDER) != 0;
        p_tr = (b & XINPUT_GAMEPAD_RIGHT_SHOULDER) != 0;
        p_ok = (b & XINPUT_GAMEPAD_A) != 0;
        p_bk = (b & XINPUT_GAMEPAD_B) != 0;
        p_hold_b = (b & XINPUT_GAMEPAD_X) != 0;
        p_del = (b & XINPUT_GAMEPAD_Y) != 0;
    }
    bool k_up = kdown(VK_UP) || kdown('W'), k_dn = kdown(VK_DOWN) || kdown('S');
    bool k_lt = kdown(VK_LEFT) || kdown('A'), k_rt = kdown(VK_RIGHT) || kdown('D');
    bool k_tl = kdown('Q'), k_tr = kdown('E');
    bool k_ok = kdown(VK_RETURN) || kdown(VK_SPACE);
    bool k_bk = kdown(VK_ESCAPE);
    bool k_hold_b = kdown('R');
    bool k_del = kdown(VK_DELETE);

    struct SetRow {
        std::string kind; // "header" | "toggle" | "choice" | "slider" | "action"
        std::string role;
        std::string key;
        std::string label;
        std::string desc;
        std::string controls;
        std::string val_text;
        bool bool_val = false;
        int choice_idx = 0;
        int choice_tot = 0;
        float slider_frac = 0.0f;
        int sub_idx = -1;
        std::vector<std::string> raw_vals;
    };

    std::vector<float> tab_xs, tab_ws;
    g_pui.comp.measure_tabs(L, TAB_NAMES, tab_xs, tab_ws);

    uint64_t now_ms = GetTickCount64();
    bool should_close = false, launch_bench = false, open_hist = false, reveal_vanilla = false;
    std::vector<SetRow> rows;
    int cur_tab = 0, cur_sel = 0, cur_scroll = 0, cur_hrow = -1, cur_htab = -1;
    bool using_pad = false, is_rebinding = false;
    float hold_frac_out = 0.0f;
    float est_vram_mb = 0.0f, budget_vram_mb = 8192.0f;
    std::string gpu_label_out, toast_now;

    {
        std::lock_guard<std::mutex> lk(g_gfx_ui.mtx);
        bool settled = (now_ms - g_gfx_ui.opened_ms) > 240u;

        // Live Press-to-Rebind Capture Mode (Item 4 — 100% customizable KBM + Controller keybinds!)
        vicefix_ctrl::set_xinput_rebind_bypass(g_gfx_ui.rebinding);
        if (g_gfx_ui.rebinding) {
            if (now_ms - g_gfx_ui.rebind_started_ms > 220u) {
                if (kdown(VK_ESCAPE) || (g_gfx_ui.rebind_is_pad && pad_ok && (xs.Gamepad.wButtons & XINPUT_GAMEPAD_BACK) != 0 && (xs.Gamepad.wButtons & XINPUT_GAMEPAD_START) != 0)) {
                    g_gfx_ui.rebinding = false;
                    vicefix_ctrl::set_xinput_rebind_bypass(false);
                    g_gfx_ui.toast = "Rebind cancelled.";
                    g_gfx_ui.toast_until = now_ms + 2200u;
                } else if (!g_gfx_ui.rebind_is_pad) {
                    std::string cap = vicefix_ctrl::poll_captured_kbm_key();
                    if (!cap.empty() && g_gfx_ui.rebind_idx >= 0 && g_gfx_ui.rebind_idx < static_cast<int>(g_gfx_ui.ctrl.kbm_binds.size())) {
                        auto& kb = g_gfx_ui.ctrl.kbm_binds[g_gfx_ui.rebind_idx];
                        kb.value = cap;
                        vicefix_ctrl::save_controls(g_runner_root, g_gfx_ui.ctrl);
                        g_gfx_ui.toast = "Bound '" + kb.label + "' to " + vicefix_ctrl::nice_key_display(cap);
                        g_gfx_ui.toast_until = now_ms + 3000u;
                        g_gfx_ui.rebinding = false;
                        vicefix_ctrl::set_xinput_rebind_bypass(false);
                    }
                } else if (pad_ok) {
                    std::string cap = vicefix_ctrl::poll_captured_pad_button(xs);
                    if (!cap.empty() && g_gfx_ui.rebind_idx >= 0 && g_gfx_ui.rebind_idx < static_cast<int>(g_gfx_ui.ctrl.pad_binds.size())) {
                        auto& pb = g_gfx_ui.ctrl.pad_binds[g_gfx_ui.rebind_idx];
                        pb.value = cap;
                        vicefix_ctrl::save_controls(g_runner_root, g_gfx_ui.ctrl);
                        vicefix_ctrl::update_live_controls(g_gfx_ui.ctrl);
                        g_gfx_ui.toast = "Bound controller '" + pb.label + "' to " + cap;
                        g_gfx_ui.toast_until = now_ms + 3000u;
                        g_gfx_ui.rebinding = false;
                        vicefix_ctrl::set_xinput_rebind_bypass(false);
                    }
                }
            }
            // Swallow regular navigation edges while waiting for the new key
            g_gfx_ui.prev_up = true; g_gfx_ui.prev_dn = true; g_gfx_ui.prev_lt = true; g_gfx_ui.prev_rt = true;
            g_gfx_ui.prev_ok = true; g_gfx_ui.prev_bk = true; g_gfx_ui.prev_lmb = true;
        }

        bool up = !g_gfx_ui.rebinding && (k_up || p_up), dn = !g_gfx_ui.rebinding && (k_dn || p_dn);
        bool lt = !g_gfx_ui.rebinding && (k_lt || p_lt), rt = !g_gfx_ui.rebinding && (k_rt || p_rt);
        bool tab_l = !g_gfx_ui.rebinding && (k_tl || p_tl), tab_r = !g_gfx_ui.rebinding && (k_tr || p_tr);
        bool ok = !g_gfx_ui.rebinding && (k_ok || p_ok), bk = !g_gfx_ui.rebinding && (k_bk || p_bk);
        bool del_p = !g_gfx_ui.rebinding && (k_del || p_del);

        if (p_up || p_dn || p_lt || p_rt || p_tl || p_tr || p_ok || p_bk || p_hold_b) g_gfx_ui.using_pad = true;
        if (k_up || k_dn || k_lt || k_rt || k_tl || k_tr || k_ok || k_bk || k_hold_b || lmb || rmb || wheel != 0) g_gfx_ui.using_pad = false;
        bool moved = (g_gfx_ui.last_mx >= 0) && (std::abs(static_cast<int>(mx) - g_gfx_ui.last_mx) > 1 || std::abs(static_cast<int>(my) - g_gfx_ui.last_my) > 1);
        if (moved) g_gfx_ui.using_pad = false;
        g_gfx_ui.last_mx = static_cast<int>(mx); g_gfx_ui.last_my = static_cast<int>(my);

        bool e_up = up && !g_gfx_ui.prev_up, e_dn = dn && !g_gfx_ui.prev_dn;
        bool e_lt = lt && !g_gfx_ui.prev_lt, e_rt = rt && !g_gfx_ui.prev_rt;
        bool e_tl = tab_l && !g_gfx_ui.prev_tl, e_tr = tab_r && !g_gfx_ui.prev_tr;
        bool e_ok = settled && ok && !g_gfx_ui.prev_ok;
        bool e_bk = settled && ((bk && !g_gfx_ui.prev_bk) || (!g_gfx_ui.rebinding && rmb && !g_gfx_ui.prev_rmb));
        bool e_lmb = settled && !g_gfx_ui.rebinding && lmb && !g_gfx_ui.prev_lmb;
        bool e_del = settled && del_p && !g_gfx_ui.prev_del;
        g_gfx_ui.prev_up = up; g_gfx_ui.prev_dn = dn; g_gfx_ui.prev_lt = lt; g_gfx_ui.prev_rt = rt;
        g_gfx_ui.prev_tl = tab_l; g_gfx_ui.prev_tr = tab_r; g_gfx_ui.prev_ok = ok; g_gfx_ui.prev_bk = bk;
        g_gfx_ui.prev_lmb = lmb; g_gfx_ui.prev_rmb = rmb; g_gfx_ui.prev_del = del_p;

        // Item 16: Hold [R] / Hold [X] for 0.85s on GRAPHICS tab to launch Benchmark (NOT a toggle!)
        if (g_gfx_ui.tab == 1 && !g_gfx_ui.rebinding && settled && (k_hold_b || p_hold_b)) {
            if (g_gfx_ui.hold_bench_start_ms == 0) g_gfx_ui.hold_bench_start_ms = now_ms;
            float hf = std::clamp(static_cast<float>(now_ms - g_gfx_ui.hold_bench_start_ms) / 850.0f, 0.0f, 1.0f);
            g_gfx_ui.hold_bench_frac = hf;
            if (hf >= 1.0f) {
                g_gfx_ui.hold_bench_start_ms = 0;
                g_gfx_ui.hold_bench_frac = 0.0f;
                should_close = true;
                launch_bench = true;
            }
        } else {
            g_gfx_ui.hold_bench_start_ms = 0;
            g_gfx_ui.hold_bench_frac = 0.0f;
        }

        if (e_bk) {
            should_close = true;
        } else if (!should_close) {
            bool switched_tab = false;
            if (e_tl) { g_gfx_ui.tab = (g_gfx_ui.tab + 4) % 5; g_gfx_ui.sel = 0; g_gfx_ui.scroll = 0; switched_tab = true; }
            if (e_tr) { g_gfx_ui.tab = (g_gfx_ui.tab + 1) % 5; g_gfx_ui.sel = 0; g_gfx_ui.scroll = 0; switched_tab = true; }
            g_gfx_ui.hover_tab = -1;
            for (size_t i = 0; i < tab_xs.size(); ++i) {
                if (!g_gfx_ui.using_pad && mx >= tab_xs[i] && mx <= tab_xs[i] + tab_ws[i] && my >= L.tab_y && my <= L.tab_y + L.tab_h) {
                    g_gfx_ui.hover_tab = static_cast<int>(i);
                    if (e_lmb && g_gfx_ui.tab != static_cast<int>(i)) {
                        g_gfx_ui.tab = static_cast<int>(i); g_gfx_ui.sel = 0; g_gfx_ui.scroll = 0; switched_tab = true;
                    }
                }
            }
            if (switched_tab) {
                e_ok = false; e_lt = false; e_rt = false; e_lmb = false; e_del = false;
            }

            auto add_hdr = [&](const std::string& h) { SetRow r; r.kind = "header"; r.label = h; rows.push_back(std::move(r)); };
            auto add_port_def = [&](const vicefix_gfx::SettingDef& sd) {
                SetRow r;
                r.role = "port_key"; r.key = sd.key;
                r.label = vicefix_i18n::tr_setting_label(sd.key, vicefix_gfx::friendly_label(sd.key, sd.label));
                r.desc = vicefix_i18n::tr_setting_desc(sd.key, vicefix_gfx::clean_player_help(sd.about, sd.when));
                r.controls = (sd.key == "dlss_nr")
                    ? ("GPU: " + g_gfx_ui.gpu_name + "  ·  " + g_gfx_ui.dlss5_status)
                    : "Use Left / Right or Enter to adjust.";
                r.raw_vals = sd.items;
                bool is_onoff = (sd.items.size() == 2 &&
                    ((to_lower(sd.items[0]) == "off" && to_lower(sd.items[1]) == "on") ||
                     (to_lower(sd.items[0]) == "on" && to_lower(sd.items[1]) == "off")));
                if (is_onoff) {
                    r.kind = "toggle";
                    r.bool_val = (to_lower(sd.value) == "on" || to_lower(sd.value) == "true");
                    r.val_text = r.bool_val ? tr(Key::WordOn) : tr(Key::WordOff);
                } else {
                    r.kind = "choice";
                    int idx = 0;
                    for (size_t i = 0; i < sd.items.size(); ++i)
                        if (to_lower(sd.items[i]) == to_lower(sd.value)) { idx = static_cast<int>(i); break; }
                    r.choice_idx = idx + 1; r.choice_tot = static_cast<int>(sd.items.size());
                    if (sd.key == "monitor" && idx < static_cast<int>(g_gfx_ui.monitors.size()))
                        r.val_text = g_gfx_ui.monitors[idx].label;
                    else
                        r.val_text = vicefix_gfx::nice_val_label(sd.items[idx]);
                }
                rows.push_back(std::move(r));
            };

            if (g_gfx_ui.tab == 0) {
                // TAB 0: DISPLAY (Monitor, Vignette Removal, Widescreen, Resolution, VSync, HDR, Port Sync)
                struct Bucket { std::string id, title; std::vector<const vicefix_gfx::SettingDef*> items; };
                std::vector<Bucket> bks = {
                    {"SCREEN & OUTPUT", tr(Key::SecDisplayScreen), {}},
                    {"HDR & BRIGHTNESS", tr(Key::SecHdrBrightness), {}},
                };
                for (const auto& sd : g_gfx_ui.defs) {
                    if (vicefix_gfx::is_internal_dev_key(sd.key) || sd.items.size() < 2u) continue;
                    if (sd.section == "display_ext") { bks[0].items.push_back(&sd); continue; }
                    auto cp = vicefix_gfx::classify_key(sd.key);
                    if (cp.tab == 0) {
                        for (auto& b : bks) if (b.id == cp.section) { b.items.push_back(&sd); break; }
                    }
                }
                for (const auto& b : bks) {
                    add_hdr(b.title);
                    if (b.id == "SCREEN & OUTPUT") {
                        SetRow uw; uw.kind = "toggle"; uw.role = "vicefix_uw";
                        uw.label = tr(Key::SettingsUltrawideFix); uw.desc = tr(Key::SettingsUltrawideFixHelp);
                        uw.controls = "Fixes 21:9 & 32:9 loading screen zoom and stretched modals immediately.";
                        uw.bool_val = g_loading_screen_fix.load(std::memory_order_relaxed);
                        uw.val_text = uw.bool_val ? tr(Key::WordOn) : tr(Key::WordOff);
                        rows.push_back(std::move(uw));
                    }
                    for (const auto* sd : b.items) add_port_def(*sd);
                }
                add_hdr(tr(Key::SecPortSync));
                if (!g_gfx_ui.other_ports.empty()) {
                    const auto& sp = g_gfx_ui.other_ports[std::clamp(g_gfx_ui.selected_port, 0, static_cast<int>(g_gfx_ui.other_ports.size()) - 1)];
                    SetRow r0; r0.kind = "choice"; r0.role = "sync_target";
                    r0.label = tr(Key::RowOtherVersion);
                    r0.desc = "Select another GTA VI PC version on this computer to import settings from or copy your settings to.";
                    r0.controls = "Use Left / Right to switch versions.";
                    r0.choice_idx = g_gfx_ui.selected_port + 1; r0.choice_tot = static_cast<int>(g_gfx_ui.other_ports.size());
                    r0.val_text = sp.display_name;
                    rows.push_back(std::move(r0));

                    SetRow r1; r1.kind = "action"; r1.role = "sync_import";
                    r1.label = tr(Key::RowImportFromPort); r1.desc = tr(Key::RowImportFromPortHelp);
                    r1.controls = "Press Enter to import from " + sp.display_name + "."; r1.val_text = tr(Key::BtnImport);
                    rows.push_back(std::move(r1));

                    SetRow r2; r2.kind = "action"; r2.role = "sync_copy";
                    r2.label = tr(Key::RowCopyToPort); r2.desc = tr(Key::RowCopyToPortHelp);
                    r2.controls = "Press Enter to copy to " + sp.display_name + "."; r2.val_text = tr(Key::BtnCopy);
                    rows.push_back(std::move(r2));
                }
                SetRow rc; rc.kind = "action"; rc.role = "open_vanilla";
                rc.label = tr(Key::RowConsoleCalib);
                rc.desc = "Temporarily reveals GTA VI's built-in console calibration screen for HDR peak luminance and safezone borders.";
                rc.controls = "Press Enter to open built-in calibration."; rc.val_text = tr(Key::BtnOpen);
                rows.push_back(std::move(rc));
            } else if (g_gfx_ui.tab == 1) {
                // TAB 1: GRAPHICS (Auto-Recommended, Benchmark Infographic, Hold-to-Benchmark, Presets, DLSS 5, RT, Textures)
                add_hdr(tr(Key::SecOptBenchmark));
                {
                    SetRow r; r.kind = "action"; r.role = "auto_recommend";
                    r.label = tr(Key::RowApplyRecommended);
                    r.desc = "Calculates the best visual quality balance for your graphics card (" + g_gfx_ui.gpu_name +
                             "), resolution, and latest benchmark results — targeting smooth 40+ FPS comfortably inside video memory.";
                    r.controls = "Run a Benchmark first for measured calibration, or select now to apply.";
                    r.val_text = tr(Key::BtnOptimize);
                    rows.push_back(std::move(r));
                }
                {
                    SetRow r; r.kind = "action"; r.role = "bench_history";
                    r.label = tr(Key::RowBenchmarkHistory);
                    r.desc = g_bench.last_brief_text() + "  Hold the Benchmark button at the bottom-right to start a new 4-scene performance test.";
                    r.controls = "Select to view your visual Benchmark Infographic and export an image to Desktop.";
                    r.val_text = tr(Key::BtnView);
                    rows.push_back(std::move(r));
                }
                {
                    static const char* kPresetDisp[5] = {"Choose Preset", "Balanced", "High", "Ultra", "Restore Defaults"};
                    int pi = std::clamp(g_gfx_ui.preset_idx, 0, 4);
                    SetRow r; r.kind = "choice"; r.role = "preset";
                    r.label = tr(Key::RowGfxPreset);
                    r.desc = "Applies a complete Balanced, High, or Ultra graphics profile in one step, or restores default graphics settings.";
                    r.controls = "Use Left / Right to choose a preset and apply it immediately.";
                    r.raw_vals = {"none", "balanced", "high", "ultra", "defaults"};
                    r.choice_idx = pi + 1; r.choice_tot = 5; r.val_text = kPresetDisp[pi];
                    rows.push_back(std::move(r));
                }
                struct Bucket { std::string id, title; std::vector<const vicefix_gfx::SettingDef*> items; };
                std::vector<Bucket> bks = {
                    {"DLSS 5 ULTRA-REALISM", tr(Key::SecDlss5Realism), {}},
                    {"UPSCALING & FRAME GENERATION", tr(Key::SecUpscalingFg), {}},
                    {"LIGHTING & RAY TRACING", tr(Key::SecLightingRt), {}},
                    {"SHADOWS & REFLECTIONS", tr(Key::SecShadowsReflections), {}},
                    {"TEXTURES & WORLD DETAIL", tr(Key::SecTexturesWorld), {}},
                };
                for (const auto& sd : g_gfx_ui.defs) {
                    if (vicefix_gfx::is_internal_dev_key(sd.key) || sd.items.size() < 2u || sd.section == "display_ext") continue;
                    auto cp = vicefix_gfx::classify_key(sd.key);
                    if (cp.tab == 1) {
                        for (auto& b : bks) if (b.id == cp.section) { b.items.push_back(&sd); break; }
                    }
                }
                for (const auto& b : bks) {
                    if (b.items.empty()) continue;
                    add_hdr(b.title);
                    for (const auto* sd : b.items) add_port_def(*sd);
                }
            } else if (g_gfx_ui.tab == 2) {
                // TAB 2: CONTROLS (Desktop PPI Calibration + KBM + Extended Controller/DualSense + 100% Keybinds!)
                const auto& c = g_gfx_ui.ctrl;
                auto add_ctog = [&](const char* role, const char* lbl, const char* desc, bool v) {
                    SetRow r; r.kind = "toggle"; r.role = role; r.label = lbl; r.desc = desc;
                    r.controls = "Applies and saves to port controls configuration."; r.bool_val = v; r.val_text = v ? tr(Key::WordOn) : tr(Key::WordOff);
                    rows.push_back(std::move(r));
                };
                auto add_cchoice = [&](const char* role, const char* lbl, const char* desc, const std::vector<std::string>& vals, const std::string& cur) {
                    SetRow r; r.kind = "choice"; r.role = role; r.label = lbl; r.desc = desc;
                    r.controls = "Use Left / Right to adjust."; r.raw_vals = vals;
                    int idx = find_opt_idx0(vals, cur);
                    r.choice_idx = idx + 1; r.choice_tot = static_cast<int>(vals.size());
                    r.val_text = vicefix_gfx::nice_val_label(vals[idx]);
                    rows.push_back(std::move(r));
                };
                auto add_cslider = [&](const char* role, const char* lbl, const char* desc, float frac, const std::string& vt) {
                    SetRow r; r.kind = "slider"; r.role = role; r.label = lbl; r.desc = desc;
                    r.controls = "Use Left / Right to fine-tune."; r.slider_frac = std::clamp(frac, 0.0f, 1.0f); r.val_text = vt;
                    rows.push_back(std::move(r));
                };

                add_hdr(tr(Key::SecControlsKbm));
                {
                    SetRow r; r.kind = "action"; r.role = "ctrl_ppi_cal";
                    r.label = tr(Key::RowCalibrateMouse);
                    r.desc = "Matches in-game mouse look speed to your Windows desktop pointer feel. Measured: **" + g_gfx_ui.ppi_metrics.summary + "**.";
                    r.controls = "Select to apply calibrated mouse sensitivity."; r.val_text = tr(Key::BtnCalibrate);
                    rows.push_back(std::move(r));
                }
                {
                    char sb[32]; std::snprintf(sb, sizeof(sb), "%.2f", c.sensitivity);
                    add_cslider("ctrl_sens", tr(Key::RowMouseSens),
                                "Controls camera turn speed with mouse. Calibrated by default to your desktop pixels-per-inch.",
                                (c.sensitivity - 0.25f) / 2.75f, sb);
                }
                {
                    char sb[32]; std::snprintf(sb, sizeof(sb), "%.2f", c.aim_sensitivity);
                    add_cslider("ctrl_aim_sens", tr(Key::RowAimSens),
                                "Controls fine aiming sensitivity while holding Aim.",
                                (c.aim_sensitivity - 0.10f) / 2.90f, sb);
                }
                add_ctog("ctrl_kbm_en", "Native Mouse & Keyboard Input", "Enables full raw mouse look and keyboard input across gameplay and menus.", c.kbm_enabled);
                add_ctog("ctrl_inv_y", "Invert Mouse Y-Axis", "Inverts vertical look axis for mouse camera.", c.invert_y);
                add_ctog("ctrl_nat_aim", "Raw Hardware Mouse Aim", "Uses direct unaccelerated mouse deltas for crisp 1:1 aiming.", c.native_aim);
                add_ctog("ctrl_menu_m", "Mouse Cursor in Menus", "Enables direct mouse hover, clicking, and scroll wheel in Pause and Settings menus.", c.menu_mouse);
                add_ctog("ctrl_veh_ac", "Vehicle Camera Auto-Center", "Automatically recenters the camera behind vehicles while steering with mouse.", c.vehicle_auto_center);
                add_ctog("ctrl_whl_inv", "Invert Weapon Wheel Scroll", "Reverses mouse wheel direction when cycling weapons or radio stations.", c.wheel_invert);

                add_hdr(tr(Key::SecControlsPad));
                add_cchoice("ctrl_prompts", tr(Key::RowPrompts), "Choose automatic detection or force Xbox, DualSense (PS5), or Keyboard & Mouse button prompts across all menus.", {"auto", "xbox", "ps5", "kbm"}, c.prompts);
                add_ctog("ctrl_mixed", "Simultaneous Controller + Mouse", "Allows using controller movement and mouse aim seamlessly without input lockout.", c.mixed_input);
                add_cslider("ctrl_dz_stk", tr(Key::RowStickDz), "Inner deadzone percentage to eliminate stick drift on controllers (live runtime hook).", c.stick_deadzone / 35.0f, std::to_string(c.stick_deadzone) + "%");
                add_cslider("ctrl_dz_trg", tr(Key::RowTriggerDz), "Minimum trigger pull before accelerating or aiming registers (live runtime hook).", c.trigger_deadzone / 35.0f, std::to_string(c.trigger_deadzone) + "%");
                add_cchoice("ctrl_curve", tr(Key::RowAimCurve), "Adjusts right-stick aim ramp live: Linear for raw feel, Precise for micro-aiming, Dynamic S-curve, or Rockstar Standard.", {"standard", "linear", "dynamic", "precise"}, c.response_curve);
                add_ctog("ctrl_vib", tr(Key::RowVibration), "Enables or mutes controller rumble feedback live during gunfire, collisions, and explosions.", c.vibration);
                add_ctog("ctrl_tap_spr", tr(Key::RowTapSprint), "Tap Sprint once while moving instead of holding or mashing while running on foot.", c.tap_to_sprint);
                add_cchoice("ctrl_ds_trg", "DualSense Adaptive Triggers", "Enables progressive trigger resistance on PS5 DualSense controllers for weapons and braking.", {"auto", "on", "off"}, c.ds_triggers);
                add_cchoice("ctrl_ds_hap", "DualSense Haptic Feedback", "Enables high-definition DualSense haptics for road textures and weather.", {"auto", "on", "off"}, c.ds_haptics);
                add_cslider("ctrl_ds_gain", "DualSense Haptics Gain", "Scales haptic intensity on DualSense controllers (0 - 10).", c.ds_haptics_gain / 10.0f, std::to_string(c.ds_haptics_gain));
                add_cchoice("ctrl_ds_lbar", "DualSense Lightbar Mode", "Syncs DualSense lightbar with wanted stars and protagonist accent color.", {"game", "static", "off"}, c.ds_lightbar);
                add_cchoice("ctrl_ds_trmb", "DualSense Trigger Rumble", "Maps rumble events to adaptive trigger vibration motors.", {"vibration", "adaptive", "off"}, c.ds_trigger_rumble);
                add_cchoice("ctrl_ds_tstr", "DualSense Trigger Resistance", "Controls physical resistance tension on L2 / R2 adaptive triggers.", {"off", "light", "medium", "strong"}, c.ds_trigger_strength);

                add_hdr(tr(Key::SecControlsKbmBinds));
                for (int i = 0; i < static_cast<int>(c.kbm_binds.size()); ++i) {
                    const auto& kb = c.kbm_binds[i];
                    std::string disp_cur = vicefix_ctrl::nice_key_display(kb.value);
                    std::string disp_def = vicefix_ctrl::nice_key_display(kb.def_value);
                    SetRow r; r.kind = "action"; r.role = "rebind_kbm"; r.sub_idx = i;
                    r.label = kb.label;
                    r.desc = "Category: **" + kb.category + "** · Default: **" + disp_def + "**. Select to bind any keyboard key or mouse button, or press Delete to restore default.";
                    r.controls = (g_gfx_ui.rebinding && !g_gfx_ui.rebind_is_pad && g_gfx_ui.rebind_idx == i)
                        ? "WAITING FOR KEY / MOUSE BUTTON... (Press ESC to cancel)"
                        : "Select: Rebind  ·  Delete: Reset Default";
                    r.val_text = (g_gfx_ui.rebinding && !g_gfx_ui.rebind_is_pad && g_gfx_ui.rebind_idx == i)
                        ? "PRESS KEY..." : disp_cur;
                    rows.push_back(std::move(r));
                }

                add_hdr(tr(Key::SecControlsPadBinds));
                for (int i = 0; i < static_cast<int>(c.pad_binds.size()); ++i) {
                    const auto& pb = c.pad_binds[i];
                    SetRow r; r.kind = "action"; r.role = "rebind_pad"; r.sub_idx = i;
                    r.label = pb.label;
                    r.desc = "Category: **" + pb.category + "** · Default: **" + pb.def_value + "**. Select and press any controller button to remap live, or press Y / Delete to reset.";
                    r.controls = (g_gfx_ui.rebinding && g_gfx_ui.rebind_is_pad && g_gfx_ui.rebind_idx == i)
                        ? "WAITING FOR CONTROLLER BUTTON... (Press ESC to cancel)"
                        : "Select: Rebind  ·  Reset: Default";
                    r.val_text = (g_gfx_ui.rebinding && g_gfx_ui.rebind_is_pad && g_gfx_ui.rebind_idx == i)
                        ? "PRESS BTN..." : pb.value;
                    rows.push_back(std::move(r));
                }
            } else if (g_gfx_ui.tab == 3) {
                // TAB 3: AUDIO (UI-25: ZERO silent cosmetic stubs! Every control applies live via Windows Audio Session!)
                const auto& a = g_gfx_ui.audio;
                add_hdr(tr(Key::SecAudioLevels));
                {
                    SetRow r; r.kind = "slider"; r.role = "vol_master";
                    r.label = tr(Key::RowMasterVol);
                    r.desc = "Adjusts overall GTA VI audio output volume live on the selected Windows playback device.";
                    r.controls = "Applies immediately (5% steps).";
                    r.slider_frac = a.vol_master / 100.0f;
                    r.val_text = std::to_string(a.vol_master) + "%";
                    rows.push_back(std::move(r));
                }
                {
                    SetRow r; r.kind = "slider"; r.role = "vol_custom_voices";
                    r.label = tr(Key::RowVoiceVol);
                    r.desc = "Controls playback volume for optional VicePlus studio character voice lines.";
                    r.controls = "Applies immediately (5% steps).";
                    r.slider_frac = a.vol_custom_voices / 100.0f;
                    r.val_text = std::to_string(a.vol_custom_voices) + "%";
                    rows.push_back(std::move(r));
                }
                {
                    SetRow r; r.kind = "toggle"; r.role = "aud_mute_bg";
                    r.label = tr(Key::RowMuteUnfocus);
                    r.desc = "Automatically mutes game audio whenever you Alt-Tab or switch to another window, and unmutes when you return.";
                    r.controls = "Applies live immediately.";
                    r.bool_val = a.mute_on_unfocus;
                    r.val_text = a.mute_on_unfocus ? tr(Key::WordOn) : tr(Key::WordOff);
                    rows.push_back(std::move(r));
                }
                {
                    SetRow r; r.kind = "choice"; r.role = "aud_dev";
                    r.label = tr(Key::RowAudioDevices);
                    r.desc = "Select System Default or a specific active Windows audio output device for live Master Volume and Unfocus Mute control.";
                    r.controls = "Use Left / Right to target a specific playback device.";
                    int idx = 0;
                    for (size_t i = 0; i < g_gfx_ui.audio_devices.size(); ++i) {
                        r.raw_vals.push_back(g_gfx_ui.audio_devices[i].id);
                        if (g_gfx_ui.audio_devices[i].id == a.output_device) idx = static_cast<int>(i);
                    }
                    r.choice_idx = idx + 1; r.choice_tot = std::max(1, static_cast<int>(g_gfx_ui.audio_devices.size()));
                    r.val_text = !g_gfx_ui.audio_devices.empty() ? g_gfx_ui.audio_devices[idx].name : "System Default";
                    rows.push_back(std::move(r));
                }

                add_hdr(tr(Key::SecAudioBehavior));
                {
                    SetRow r; r.kind = "toggle"; r.role = "aud_police_scan";
                    r.label = tr(Key::RowPoliceScanner);
                    r.desc = "Enables or mutes GTA VI's native VCPD police scanner and crime dispatch radio chatter in real time.";
                    r.controls = "Applies immediately via native GTA VI audio engine.";
                    r.bool_val = a.police_scanner;
                    r.val_text = a.police_scanner ? tr(Key::WordOn) : tr(Key::WordOff);
                    rows.push_back(std::move(r));
                }
                {
                    SetRow r; r.kind = "toggle"; r.role = "aud_radio_music";
                    r.label = tr(Key::RowRadioMusicOnly);
                    r.desc = "Plays uninterrupted music tracks on your currently tuned radio station, skipping DJ chatter and commercials.";
                    r.controls = "Applies immediately to the active radio station.";
                    r.bool_val = a.radio_music_only;
                    r.val_text = a.radio_music_only ? tr(Key::WordOn) : tr(Key::WordOff);
                    rows.push_back(std::move(r));
                }
                {
                    SetRow rc; rc.kind = "action"; rc.role = "open_vanilla";
                    rc.label = tr(Key::RowRockstarAudioMix);
                    rc.desc = "Opens GTA VI's built-in Audio tab directly for per-channel SFX, Music, Radio, and Dialogue sliders, speaker layout, and radio options.";
                    rc.controls = "Select to open GTA VI's native Audio settings."; rc.val_text = tr(Key::BtnOpen);
                    rows.push_back(std::move(rc));
                }
            } else {
                // TAB 4: GAME (DLCs & Editions, Online/SixM Compat, Auto-Updater, Rockstar Console Settings — UI-27: Save Manager lives strictly in Pause > Game!)
                add_hdr(tr(Key::SecGameGeneral));
                {
                    SetRow r; r.kind = "toggle"; r.role = "game_dlc";
                    r.label = tr(Key::RowEnableDlc);
                    r.desc = "Activates all official GTA VI Deluxe / Ultimate Edition and Vice City Pack add-on content included in your installation. Current: " + g_gfx_ui.dlc.summary;
                    r.controls = "Saved cleanly to your active game installation.";
                    r.bool_val = g_gfx_ui.dlc.all_enabled;
                    r.val_text = r.bool_val ? tr(Key::WordOn) : tr(Key::WordOff);
                    rows.push_back(std::move(r));
                }

                add_hdr(tr(Key::SecGameOnline));
                {
                    SetRow r; r.kind = "choice"; r.role = "game_compat";
                    r.label = tr(Key::RowCompatMode);
                    r.desc = "**Auto-Detect** runs full VicePlus in Story Mode and automatically switches to clean vanilla passthrough for online sessions, or server-authoritative **SixM Client Mode** for SixM servers. Active: **" +
                             std::string(vicefix_compat::mode_token(g_compat.current())) + "** (" + g_compat.reason() + ").";
                    r.controls = "Synchronizes live across all game features.";
                    r.raw_vals = {"auto", "story", "online_safe", "sixm"};
                    int pi = std::clamp(g_compat.preference.load(std::memory_order_relaxed), 0, 3);
                    r.choice_idx = pi + 1; r.choice_tot = 4;
                    r.val_text = vicefix_compat::pref_label(static_cast<vicefix_compat::CompatPreference>(pi));
                    rows.push_back(std::move(r));
                }
                {
                    bool def_on = g_compat.online_use_default_settings.load(std::memory_order_relaxed);
                    SetRow r; r.kind = "toggle"; r.role = "game_online_def";
                    r.label = tr(Key::RowOnlineDefaults);
                    r.desc = "Safely backs up your Story video settings and restores clean default settings whenever Online Safe Mode is active, restoring your Story settings automatically when you return.";
                    r.controls = "Recommended On for online compatibility.";
                    r.bool_val = def_on; r.val_text = def_on ? tr(Key::WordOn) : tr(Key::WordOff);
                    rows.push_back(std::move(r));
                }

                add_hdr(tr(Key::SecGameUpdates));
                {
                    bool au = g_updater.auto_update_enabled.load(std::memory_order_relaxed);
                    SetRow r; r.kind = "toggle"; r.role = "game_autoupd";
                    r.label = tr(Key::RowAutoUpdate);
                    r.desc = "Checks official VicePlus releases silently in the background on startup and verifies every download before applying on exit. Status: **" + g_updater.status_summary() + "**.";
                    r.controls = "Turn Off to opt out of automatic startup checks.";
                    r.bool_val = au; r.val_text = au ? tr(Key::WordOn) : tr(Key::WordOff);
                    rows.push_back(std::move(r));
                }
                {
                    SetRow r; r.kind = "action"; r.role = "game_checkupd";
                    r.label = tr(Key::RowCheckUpdate);
                    r.desc = "Checks for a newer VicePlus release in the background without interrupting gameplay. Current: **" + g_updater.status_summary() + "**.";
                    r.controls = "Select to check for updates now."; r.val_text = tr(Key::BtnCheck);
                    rows.push_back(std::move(r));
                }
                {
                    SetRow r; r.kind = "action"; r.role = "open_vanilla";
                    r.label = tr(Key::RowOpenRockstarSettings);
                    r.desc = "Opens GTA VI's built-in Camera, Subtitles, Accessibility, and Language screens underneath.";
                    r.controls = "Select to switch to Rockstar built-in Settings."; r.val_text = tr(Key::BtnOpen);
                    rows.push_back(std::move(r));
                }
            }

            int n = static_cast<int>(rows.size());
            auto fix_sel = [&](int dir) {
                if (n <= 0) { g_gfx_ui.sel = 0; return; }
                g_gfx_ui.sel = std::clamp(g_gfx_ui.sel, 0, n - 1);
                for (int k = 0; k < n; ++k) {
                    if (rows[g_gfx_ui.sel].kind != "header") return;
                    g_gfx_ui.sel = (g_gfx_ui.sel + dir + n) % n;
                }
            };
            fix_sel(1);

            if (e_up && n > 0) { g_gfx_ui.sel = (g_gfx_ui.sel - 1 + n) % n; fix_sel(-1); }
            if (e_dn && n > 0) { g_gfx_ui.sel = (g_gfx_ui.sel + 1) % n; fix_sel(1); }
            if (wheel != 0 && n > 0) {
                g_gfx_ui.sel = std::clamp(g_gfx_ui.sel + (wheel > 0 ? -1 : 1), 0, n - 1);
                fix_sel(wheel > 0 ? -1 : 1);
            }
            if (g_gfx_ui.sel < g_gfx_ui.scroll) g_gfx_ui.scroll = g_gfx_ui.sel;
            if (g_gfx_ui.sel >= g_gfx_ui.scroll + L.max_rows) g_gfx_ui.scroll = g_gfx_ui.sel - L.max_rows + 1;
            g_gfx_ui.scroll = std::clamp(g_gfx_ui.scroll, 0, std::max(0, n - L.max_rows));

            // UI-02: Walk cumulative row heights (L.hdr_h vs L.row_h) so mouse hover/click NEVER drifts off rows!
            g_gfx_ui.hover_row = -1;
            bool click_activate = false;
            int click_dir = 0;
            if (!g_gfx_ui.using_pad && mx >= L.list_x && mx <= L.list_x + L.list_w && my >= L.list_y && my <= L.list_bot) {
                float ry_hit = L.list_y;
                for (int idx = g_gfx_ui.scroll; idx < n; ++idx) {
                    float rh_i = (rows[idx].kind == "header") ? L.hdr_h : L.row_h;
                    if (ry_hit + rh_i > L.list_bot + 1.0f) break;
                    if (my >= ry_hit && my < ry_hit + rh_i) {
                        if (rows[idx].kind != "header") {
                            g_gfx_ui.hover_row = idx;
                            if (moved || e_lmb) g_gfx_ui.sel = idx;
                            if (e_lmb) {
                                click_activate = true;
                                click_dir = (mx < L.list_x + L.list_w - 80.0f * L.u) ? -1 : 1;
                            }
                        }
                        break;
                    }
                    ry_hit += rh_i;
                }
            }

            int dir = e_lt ? -1 : (e_rt ? 1 : (click_activate ? click_dir : 0));
            bool act = e_ok || e_lt || e_rt || click_activate;
            std::string active_pid = g_runner_root.empty() ? "larp-more-better" : g_runner_root.filename().string();

            if ((act || e_del) && g_gfx_ui.sel >= 0 && g_gfx_ui.sel < n && rows[g_gfx_ui.sel].kind != "header") {
                const auto& r = rows[g_gfx_ui.sel];
                if (r.role == "port_key" && !r.raw_vals.empty() && act) {
                    int cur_i = 0;
                    for (auto& sd : g_gfx_ui.defs) {
                        if (sd.key != r.key) continue;
                        for (size_t i = 0; i < r.raw_vals.size(); ++i)
                            if (to_lower(r.raw_vals[i]) == to_lower(sd.value)) { cur_i = static_cast<int>(i); break; }
                        int step = (dir == 0) ? 1 : dir;
                        int next_i = (cur_i + step + static_cast<int>(r.raw_vals.size())) % static_cast<int>(r.raw_vals.size());
                        std::string chosen = r.raw_vals[next_i];
                        sd.value = chosen;
                        std::map<std::string, std::string> upd{{sd.key, chosen}};
                        if (sd.key == "dlss_nr" && to_lower(chosen) == "on") {
                            vicefix_gfx::ensure_dlss5_model_installed(g_runner_root, !vicefix_gfx::is_rtx_50_gpu(g_gfx_ui.gpu_name), g_gfx_ui.dlss5_status);
                            // UI-15: Preserve dlss-rr if already active; only switch to dlss if upscaler wasn't DLSS!
                            std::string cur_up;
                            for (const auto& sd2 : g_gfx_ui.defs) if (sd2.key == "upscaler") { cur_up = to_lower(sd2.value); break; }
                            if (cur_up != "dlss" && cur_up != "dlss-rr") {
                                upd["upscaler"] = "dlss";
                                for (auto& sd2 : g_gfx_ui.defs) if (sd2.key == "upscaler") sd2.value = "dlss";
                            }
                            g_gfx_ui.toast = "DLSS 5 enabled (" + g_gfx_ui.dlss5_status + ")";
                        } else {
                            g_gfx_ui.toast = r.label + " set to " + vicefix_gfx::nice_val_label(chosen);
                        }
                        if (sd.section == "display_ext") {
                            vicefix_opt::sync_extended_display_to_options_ini(g_runner_root, upd);
                        } else {
                            vicefix_gfx::write_settings_ini_atomic(g_settings_ini, upd, g_settings_template_ini);
                            vicefix_gfx::sync_lmb_and_env_config(g_runner_root, upd);
                        }
                        vicefix_gfx::record_user_edit_to_baseline(active_pid, upd);
                        g_gfx_ui.toast_until = now_ms + 3000u;
                        break;
                    }
                } else if (r.role == "vicefix_uw" && act) {
                    bool nv = !g_loading_screen_fix.load(std::memory_order_relaxed);
                    apply_set_config("system", "loading_screen_fix", nv ? "true" : "false");
                    g_gfx_ui.toast = nv ? "Ultrawide Loading & Dialog Fit enabled" : "Ultrawide Loading & Dialog Fit disabled";
                    g_gfx_ui.toast_until = now_ms + 2800u;
                } else if (r.role == "auto_recommend" && (e_ok || click_activate)) {
                    float last_ms = 0.0f, last_fps = 0.0f;
                    {
                        std::lock_guard<std::mutex> blk(g_bench.mtx);
                        if (g_bench.last_summary.valid) {
                            last_ms = static_cast<float>(g_bench.last_summary.overall.avg_ms);
                            last_fps = static_cast<float>(g_bench.last_summary.overall.avg_fps);
                        }
                    }
                    auto rec = vicefix_opt::compute_recommended_settings(
                        g_gfx_ui.defs, g_gfx_ui.gpu_caps, active_pid, client_w, client_h, last_ms, last_fps);
                    if (!rec.updates.empty()) {
                        vicefix_gfx::write_settings_ini_atomic(g_settings_ini, rec.updates, g_settings_template_ini);
                        vicefix_gfx::sync_lmb_and_env_config(g_runner_root, rec.updates);
                        vicefix_gfx::record_user_edit_to_baseline(active_pid, rec.updates);
                        g_gfx_ui.defs = vicefix_gfx::load_port_settings(g_settings_ini, g_settings_template_ini);
                        vicefix_gfx::ensure_dlss5_settings_present(g_runner_root, g_gfx_ui.defs);
                        vicefix_opt::inject_extended_display_settings(g_runner_root, g_gfx_ui.defs);
                    }
                    g_gfx_ui.toast = rec.summary;
                    g_gfx_ui.toast_until = now_ms + 4500u;
                } else if (r.role == "bench_history" && (e_ok || click_activate)) {
                    auto hist = g_bench.history_snapshot();
                    if (hist.empty()) {
                        g_gfx_ui.toast = "No past runs yet — Hold [R] / [X] to run the Graphics Benchmark!";
                        g_gfx_ui.toast_until = now_ms + 3200u;
                    } else {
                        should_close = true;
                        open_hist = true;
                    }
                } else if (r.role == "preset" && act) {
                    // UI-14: Properly cycle across ALL 5 presets (`Choose Preset`, `Balanced`, `High`, `Ultra`, `Restore Defaults`)!
                    static const char* kPresetIds[5] = {"none", "balanced", "high", "ultra", "defaults"};
                    int step = (dir == 0) ? 1 : dir;
                    int next_p = (g_gfx_ui.preset_idx + step + 5) % 5;
                    if (next_p == 0) next_p = (step > 0) ? 1 : 4;
                    g_gfx_ui.preset_idx = next_p;
                    std::string pid = kPresetIds[next_p];
                    auto upd = vicefix_gfx::build_quality_preset(pid, g_gfx_ui.defs);
                    if (!upd.empty()) {
                        vicefix_gfx::write_settings_ini_atomic(g_settings_ini, upd, g_settings_template_ini);
                        vicefix_gfx::sync_lmb_and_env_config(g_runner_root, upd);
                        vicefix_gfx::record_user_edit_to_baseline(active_pid, upd);
                        g_gfx_ui.defs = vicefix_gfx::load_port_settings(g_settings_ini, g_settings_template_ini);
                        vicefix_gfx::ensure_dlss5_settings_present(g_runner_root, g_gfx_ui.defs);
                        vicefix_opt::inject_extended_display_settings(g_runner_root, g_gfx_ui.defs);
                        g_gfx_ui.toast = "Applied '" + vicefix_gfx::nice_val_label(pid) + "' preset (" + std::to_string(upd.size()) + " settings)";
                        g_gfx_ui.toast_until = now_ms + 3200u;
                    }
                } else if (r.role == "sync_target" && !g_gfx_ui.other_ports.empty() && act) {
                    int step = (dir == 0) ? 1 : dir;
                    int np = static_cast<int>(g_gfx_ui.other_ports.size());
                    g_gfx_ui.selected_port = (g_gfx_ui.selected_port + step + np) % np;
                } else if ((r.role == "sync_import" || r.role == "sync_copy") && (e_ok || click_activate) && !g_gfx_ui.other_ports.empty()) {
                    const auto& other = g_gfx_ui.other_ports[std::clamp(g_gfx_ui.selected_port, 0, static_cast<int>(g_gfx_ui.other_ports.size()) - 1)];
                    auto ports = get_cached_ports(false);
                    vicefix_gfx::PortInfo cur_pi;
                    cur_pi.id = active_pid; cur_pi.display_name = vicefix_gfx::nice_port_name(cur_pi.id);
                    cur_pi.root_dir = g_runner_root; cur_pi.title_data_dir = g_title_data_dir;
                    cur_pi.settings_ini = g_settings_ini; cur_pi.template_ini = g_settings_template_ini;
                    cur_pi.is_current = true; cur_pi.has_settings = !g_settings_ini.empty();
                    for (const auto& p : ports) if (p.is_current) { cur_pi = p; break; }
                    auto rep = (r.role == "sync_copy")
                        ? vicefix_gfx::copy_video_settings_between_ports(cur_pi, other)
                        : vicefix_gfx::copy_video_settings_between_ports(other, cur_pi);
                    if (r.role == "sync_import" && rep.ok) {
                        g_gfx_ui.defs = vicefix_gfx::load_port_settings(g_settings_ini, g_settings_template_ini);
                        vicefix_gfx::ensure_dlss5_settings_present(g_runner_root, g_gfx_ui.defs);
                        vicefix_opt::inject_extended_display_settings(g_runner_root, g_gfx_ui.defs);
                    }
                    g_gfx_ui.toast = rep.summary;
                    g_gfx_ui.toast_until = now_ms + 3800u;
                } else if (r.role == "open_vanilla" && (e_ok || click_activate)) {
                    should_close = true;
                    reveal_vanilla = true;
                } else if (r.role == "game_dlc" && act) {
                    bool nv = !g_gfx_ui.dlc.all_enabled;
                    std::string dmsg;
                    vicefix_dlc::set_all_dlcs_enabled(g_runner_root, nv, dmsg);
                    g_gfx_ui.dlc = vicefix_dlc::read_status(g_runner_root);
                    g_gfx_ui.toast = dmsg; g_gfx_ui.toast_until = now_ms + 4000u;
                } else if (r.role == "game_compat" && act) {
                    int step = (dir == 0) ? 1 : dir;
                    int np = (g_compat.preference.load(std::memory_order_relaxed) + step + 4) % 4;
                    g_compat.preference.store(np, std::memory_order_relaxed);
                    g_compat.update(false);
                    g_online_mode_sent.store(false, std::memory_order_relaxed);
                    update_ini_key(g_plugins_dir / "mod_manager_bridge.ini", "[compat]", "compat_mode", std::to_string(np), true);
                    g_gfx_ui.toast = std::string("Compatibility Mode: ") + vicefix_compat::pref_label(static_cast<vicefix_compat::CompatPreference>(np));
                    g_gfx_ui.toast_until = now_ms + 3200u;
                } else if (r.role == "game_online_def" && act) {
                    bool nv = !g_compat.online_use_default_settings.load(std::memory_order_relaxed);
                    g_compat.online_use_default_settings.store(nv, std::memory_order_relaxed);
                    g_compat.update(false);
                    update_ini_key(g_plugins_dir / "mod_manager_bridge.ini", "[compat]", "online_default_settings", nv ? "1" : "0", true);
                    g_gfx_ui.toast = nv ? "Online Safe will enforce default vanilla settings" : "Online Safe keeps your custom video settings";
                    g_gfx_ui.toast_until = now_ms + 3000u;
                } else if (r.role == "game_autoupd" && act) {
                    bool nv = !g_updater.auto_update_enabled.load(std::memory_order_relaxed);
                    g_updater.auto_update_enabled.store(nv, std::memory_order_relaxed);
                    update_ini_key(g_plugins_dir / "mod_manager_bridge.ini", "[updater]", "auto_update", nv ? "1" : "0", true);
                    g_gfx_ui.toast = nv ? "GitHub auto-updates enabled on startup" : "GitHub auto-updates opted out";
                    g_gfx_ui.toast_until = now_ms + 3000u;
                } else if (r.role == "game_checkupd" && (e_ok || click_activate)) {
                    g_updater.start_async_check(true);
                    g_gfx_ui.toast = "Checking github.com/AC-Tech-Pro/VicePlus Releases...";
                    g_gfx_ui.toast_until = now_ms + 3200u;
                } else if (r.role.rfind("ctrl_", 0) == 0 && act) {
                    auto& c = g_gfx_ui.ctrl;
                    int step = (dir == 0) ? 1 : dir;
                    if (r.role == "ctrl_ppi_cal") {
                        g_gfx_ui.ppi_metrics = vicefix_ctrl::measure_desktop_ppi_sensitivity(hw);
                        c.sensitivity = g_gfx_ui.ppi_metrics.calibrated_sens;
                        g_gfx_ui.toast = g_gfx_ui.ppi_metrics.summary;
                    } else if (r.role == "ctrl_sens")    { c.sensitivity = std::clamp(std::round((c.sensitivity + step * 0.05f) * 20.0f) / 20.0f, 0.25f, 3.00f); }
                    else if (r.role == "ctrl_aim_sens")  { c.aim_sensitivity = std::clamp(std::round((c.aim_sensitivity + step * 0.05f) * 20.0f) / 20.0f, 0.10f, 3.00f); }
                    else if (r.role == "ctrl_kbm_en")    { c.kbm_enabled = !c.kbm_enabled; }
                    else if (r.role == "ctrl_inv_y")     { c.invert_y = !c.invert_y; }
                    else if (r.role == "ctrl_nat_aim")   { c.native_aim = !c.native_aim; }
                    else if (r.role == "ctrl_menu_m")    { c.menu_mouse = !c.menu_mouse; }
                    else if (r.role == "ctrl_veh_ac")    { c.vehicle_auto_center = !c.vehicle_auto_center; }
                    else if (r.role == "ctrl_whl_inv")   { c.wheel_invert = !c.wheel_invert; }
                    else if (r.role == "ctrl_prompts")   { c.prompts = cycle_str({"auto", "xbox", "ps5", "kbm"}, c.prompts, step); }
                    else if (r.role == "ctrl_mixed")     { c.mixed_input = !c.mixed_input; }
                    else if (r.role == "ctrl_pad_1p")    { c.pad_first_person = cycle_str({"off", "lb_view", "view", "r3"}, c.pad_first_person, step); }
                    else if (r.role == "ctrl_dz_stk")    { c.stick_deadzone = std::clamp(c.stick_deadzone + step * 1, 0, 35); }
                    else if (r.role == "ctrl_dz_trg")    { c.trigger_deadzone = std::clamp(c.trigger_deadzone + step * 1, 0, 35); }
                    else if (r.role == "ctrl_curve")     { c.response_curve = cycle_str({"standard", "linear", "dynamic", "precise"}, c.response_curve, step); }
                    else if (r.role == "ctrl_vib")       { c.vibration = !c.vibration; }
                    else if (r.role == "ctrl_tap_spr")   { c.tap_to_sprint = !c.tap_to_sprint; }
                    else if (r.role == "ctrl_ds_trg")    { c.ds_triggers = cycle_str({"auto", "on", "off"}, c.ds_triggers, step); }
                    else if (r.role == "ctrl_ds_hap")    { c.ds_haptics = cycle_str({"auto", "on", "off"}, c.ds_haptics, step); }
                    else if (r.role == "ctrl_ds_gain")   { c.ds_haptics_gain = std::clamp(c.ds_haptics_gain + step, 0, 10); }
                    else if (r.role == "ctrl_ds_lbar")   { c.ds_lightbar = cycle_str({"game", "static", "off"}, c.ds_lightbar, step); }
                    else if (r.role == "ctrl_ds_trmb")   { c.ds_trigger_rumble = cycle_str({"vibration", "adaptive", "off"}, c.ds_trigger_rumble, step); }
                    else if (r.role == "ctrl_ds_tstr")   { c.ds_trigger_strength = cycle_str({"off", "light", "medium", "strong"}, c.ds_trigger_strength, step); }
                    vicefix_ctrl::save_controls(g_runner_root, c);
                    vicefix_ctrl::update_live_controls(c);
                    if (r.role != "ctrl_ppi_cal") g_gfx_ui.toast = "Saved " + r.label;
                    g_gfx_ui.toast_until = now_ms + 2800u;
                } else if (r.role == "rebind_kbm" || r.role == "rebind_pad") {
                    bool is_pad_b = (r.role == "rebind_pad");
                    if (e_del) {
                        if (!is_pad_b && r.sub_idx >= 0 && r.sub_idx < static_cast<int>(g_gfx_ui.ctrl.kbm_binds.size())) {
                            auto& kb = g_gfx_ui.ctrl.kbm_binds[r.sub_idx];
                            kb.value = kb.def_value;
                            vicefix_ctrl::save_controls(g_runner_root, g_gfx_ui.ctrl);
                            g_gfx_ui.toast = "Reset '" + kb.label + "' to " + vicefix_ctrl::nice_key_display(kb.def_value);
                            g_gfx_ui.toast_until = now_ms + 2500u;
                        } else if (is_pad_b && r.sub_idx >= 0 && r.sub_idx < static_cast<int>(g_gfx_ui.ctrl.pad_binds.size())) {
                            auto& pb = g_gfx_ui.ctrl.pad_binds[r.sub_idx];
                            pb.value = pb.def_value;
                            vicefix_ctrl::save_controls(g_runner_root, g_gfx_ui.ctrl);
                            vicefix_ctrl::update_live_controls(g_gfx_ui.ctrl);
                            g_gfx_ui.toast = "Reset '" + pb.label + "' to " + pb.def_value;
                            g_gfx_ui.toast_until = now_ms + 2500u;
                        }
                    } else if (e_ok || click_activate) {
                        g_gfx_ui.rebinding = true;
                        g_gfx_ui.rebind_is_pad = is_pad_b;
                        g_gfx_ui.rebind_idx = r.sub_idx;
                        g_gfx_ui.rebind_started_ms = now_ms;
                        g_gfx_ui.toast = is_pad_b ? "Press any controller button... (ESC cancels)" : "Press any key or mouse button... (ESC cancels)";
                        g_gfx_ui.toast_until = now_ms + 10000u;
                    }
                } else if ((r.role.rfind("aud_", 0) == 0 || r.role.rfind("vol_", 0) == 0) && act) {
                    auto& a = g_gfx_ui.audio;
                    int step = (dir == 0) ? 1 : dir;
                    if (r.role == "aud_dev" && !g_gfx_ui.audio_devices.empty()) {
                        int idx = 0;
                        for (size_t i = 0; i < g_gfx_ui.audio_devices.size(); ++i)
                            if (g_gfx_ui.audio_devices[i].id == a.output_device) { idx = static_cast<int>(i); break; }
                        int nd = static_cast<int>(g_gfx_ui.audio_devices.size());
                        a.output_device = g_gfx_ui.audio_devices[(idx + step + nd) % nd].id;
                    } else if (r.role == "aud_mute_bg")       a.mute_on_unfocus = !a.mute_on_unfocus;
                    else if (r.role == "aud_flight_mus")      { a.disable_flight_music = !a.disable_flight_music; g_audio_flags_dirty.store(true, std::memory_order_release); }
                    else if (r.role == "aud_police_scan")     { a.police_scanner = !a.police_scanner; g_audio_flags_dirty.store(true, std::memory_order_release); }
                    else if (r.role == "aud_radio_music")     { a.radio_music_only = !a.radio_music_only; g_audio_flags_dirty.store(true, std::memory_order_release); }
                    else if (r.role == "aud_menu_mus")        { a.menu_music = !a.menu_music; g_audio_flags_dirty.store(true, std::memory_order_release); }
                    else if (r.role == "aud_fe_radio")        { a.radio_in_frontend = !a.radio_in_frontend; g_audio_flags_dirty.store(true, std::memory_order_release); }
                    else if (r.role == "vol_master")          a.vol_master = std::clamp(a.vol_master + step * 5, 0, 100);
                    else if (r.role == "vol_custom_voices")   a.vol_custom_voices = std::clamp(a.vol_custom_voices + step * 5, 0, 100);
                    vicefix_audio::save_audio(a);
                    g_gfx_ui.toast = "Audio setting updated: " + r.label;
                    g_gfx_ui.toast_until = now_ms + 2400u;
                }
            }
        }
        cur_tab = g_gfx_ui.tab; cur_sel = g_gfx_ui.sel; cur_scroll = g_gfx_ui.scroll;
        cur_hrow = g_gfx_ui.hover_row; cur_htab = g_gfx_ui.hover_tab; using_pad = g_gfx_ui.using_pad;
        is_rebinding = g_gfx_ui.rebinding;
        hold_frac_out = g_gfx_ui.hold_bench_frac;
        if (cur_tab == 1) {
            est_vram_mb = vicefix_opt::estimate_vram_mb(g_gfx_ui.defs, client_w, client_h, g_gfx_ui.gpu_caps);
            budget_vram_mb = g_gfx_ui.gpu_caps.os_budget_mb;
            gpu_label_out = g_gfx_ui.gpu_caps.name;
        }
        if (now_ms < g_gfx_ui.toast_until) toast_now = g_gfx_ui.toast;
    }

    if (should_close) {
        bool via_stock = g_settings_opened_via_stock.exchange(false, std::memory_order_acq_rel);
        g_gfx_ui_open.store(false, std::memory_order_release);
        g_last_submenu_esc_ms.store(GetTickCount64(), std::memory_order_release);
        if (reveal_vanilla) {
            g_allow_vanilla_settings_once.store(true, std::memory_order_release);
            vicefix_pm::set_settings_passthrough(true);
            return;
        }
        if (launch_bench) {
            vicefix_pm::set_game_input_blocked(false);
            g_bench_launch_requested.store(true, std::memory_order_release);
            if (gui_has(g_gui.pause_close, offsetof(vise_gameui_api_v1, pause_close))) g_gui.pause_close(g_gui.ctx);
        } else if (open_hist) {
            open_bench_infographic(0, true);
        } else if (via_stock) {
            // Single clean hardware-independent GameInput B press exits Rockstar's untouched
            // settings_main straight back to root Pause Menu (zero SendInput, zero popup!)
            vicefix_pm::notify_pause_back_pressed();
            vicefix_pm::trigger_clean_gameinput_back();
        } else {
            vicefix_pm::drain_gameinput_briefly(220u);
        }
        return;
    }

    gta6ui::UiDoc doc;
    doc.mode = "settings";
    doc.opaque_backdrop = true;
    doc.title = tr(Key::TitleSettings);
    doc.tabs = TAB_NAMES;
    doc.tab_idx = cur_tab;
    doc.tab_hover = cur_htab;
    doc.sel_idx = cur_sel;
    doc.scroll_idx = cur_scroll;
    doc.hover_idx = cur_hrow;
    doc.input_mode = resolve_input_mode(using_pad);
    doc.toast = toast_now;
    doc.toast_col = 0xFD8AB4u;
    doc.cursor_show = false;

    if (cur_tab == 1) {
        doc.vram_bar.show = true;
        doc.vram_bar.label = vicefix_i18n::tr(vicefix_i18n::Key::LblVideoMemory);
        doc.vram_bar.used_mb = est_vram_mb;
        doc.vram_bar.budget_mb = budget_vram_mb;
        doc.vram_bar.gpu_label = gpu_label_out;
    }

    std::ostringstream sig;
    sig << "set5|" << rw << "x" << rh << "|t" << cur_tab << "|s" << cur_sel << "|sc" << cur_scroll
        << "|hr" << cur_hrow << "|ht" << cur_htab << "|im" << doc.input_mode
        << "|rb" << (is_rebinding ? 1 : 0) << "|hb" << static_cast<int>(hold_frac_out * 50.0f)
        << "|vr" << static_cast<int>(est_vram_mb) << "|" << toast_now;

    int sel_num = 0, tot_items = 0;
    for (int i = 0; i < static_cast<int>(rows.size()); ++i) {
        const auto& r = rows[i];
        gta6ui::UiRow ur;
        ur.kind = r.kind; ur.label = r.label; ur.val_text = r.val_text;
        ur.bool_val = r.bool_val; ur.choice_idx = r.choice_idx; ur.choice_tot = r.choice_tot;
        ur.slider_frac = r.slider_frac;
        doc.rows.push_back(std::move(ur));
        if (r.kind != "header") {
            ++tot_items;
            if (i == cur_sel) sel_num = tot_items;
        }
        sig << "|" << r.val_text << (r.bool_val ? "1" : "0");
        if (i == cur_sel) {
            doc.detail.title = r.label;
            doc.detail.body = r.desc;
            doc.detail.extra_label = "STATUS & CONTROLS";
            doc.detail.extra_text = r.controls;
            if ((cur_tab == 0 || cur_tab == 1) && r.role == "port_key") {
                doc.load_impact = vicefix_opt::classify_setting_load(r.key);
                std::lock_guard<std::mutex> dlk(g_gfx_ui.mtx);
                doc.load_impact.vram_delta_mb = vicefix_opt::estimate_setting_vram_delta_mb(
                    g_gfx_ui.defs, r.key, static_cast<int>(sw), static_cast<int>(sh), g_gfx_ui.gpu_caps);
            }
        }
    }
    doc.sel_num = sel_num;
    doc.total_items = tot_items;

    if (cur_tab == 1) {
        doc.hints.push_back({"hold_bench", tr(Key::HintHoldBench), false, hold_frac_out, "R"});
    }
    doc.hints.push_back({"accept", is_rebinding ? "Press New Key" : tr(Key::HintChangeSelect), false});
    doc.hints.push_back({"back", tr(Key::BenchHintBack), false});

    render_3tile_doc(d, doc, fnv1a_64(sig.str()), sw, sh, rw, rh, !using_pad, mx, my);
}

// ---------------------------------------------------------------------------
// Dedicated Searchable & Filterable Mods Browser + Custom Trusted Sources (Item 25)
// ---------------------------------------------------------------------------
static void draw_mods_browser_overlay(const vise_draw_api_v1* d) {
    ensure_mouse_hook();
    float sw = std::max(640.0f, d->viewport_width);
    float sh = std::max(480.0f, d->viewport_height);
    uint32_t rh = static_cast<uint32_t>(std::clamp(static_cast<int>(sh), 480, 1024));
    uint32_t rw = static_cast<uint32_t>(std::clamp(static_cast<int>(std::lround(static_cast<double>(rh) * sw / sh)), 960, 3072));
    rw = (rw / 3u) * 3u;
    gta6ui::UiLayout L = gta6ui::compute_layout(static_cast<float>(rw), static_cast<float>(rh), false, true);

    using vicefix_i18n::Key;
    using vicefix_i18n::tr;
    const std::vector<std::string> TAB_NAMES = {
        tr(Key::BrowserAll), tr(Key::BrowserInstalled), tr(Key::BrowserVehicles),
        tr(Key::BrowserGameplay), tr(Key::BrowserAudioHud), tr(Key::BrowserSources)
    };
    static constexpr const char* kCatFilters[6] = { "all", "all", "vehicles", "gameplay", "audio_hud", "" };

    HWND hw = find_game_hwnd();
    bool fg = (!hw) || (GetForegroundWindow() == hw);
    auto kdown = [&](int vk) { return fg && ((GetAsyncKeyState(vk) & 0x8000) != 0); };

    float mx = rw * 0.5f, my = rh * 0.5f;
    bool lmb = false, rmb = false;
    int cw = 1920, ch = 1080; get_client_dims(cw, ch);
    if (hw) {
        POINT pt{cw / 2, ch / 2};
        if (GetCursorPos(&pt)) ScreenToClient(hw, &pt);
        mx = std::clamp(static_cast<float>(pt.x) * (static_cast<float>(rw) / std::max(1, cw)), 0.0f, static_cast<float>(rw));
        my = std::clamp(static_cast<float>(pt.y) * (static_cast<float>(rh) / std::max(1, ch)), 0.0f, static_cast<float>(rh));
        lmb = kdown(VK_LBUTTON); rmb = kdown(VK_RBUTTON);
    }
    int wheel = g_wheel_accum.exchange(0, std::memory_order_relaxed);

    bool p_up = false, p_dn = false, p_tl = false, p_tr = false, p_ok = false, p_bk = false, p_y = false, p_x = false;
    if (g_xinput_get_state) {
        XINPUT_STATE xs{};
        if (g_xinput_get_state(0, &xs) == ERROR_SUCCESS) {
            WORD b = xs.Gamepad.wButtons;
            p_up = (b & XINPUT_GAMEPAD_DPAD_UP) || xs.Gamepad.sThumbLY > 18000;
            p_dn = (b & XINPUT_GAMEPAD_DPAD_DOWN) || xs.Gamepad.sThumbLY < -18000;
            p_tl = (b & XINPUT_GAMEPAD_LEFT_SHOULDER) != 0;
            p_tr = (b & XINPUT_GAMEPAD_RIGHT_SHOULDER) != 0;
            p_ok = (b & XINPUT_GAMEPAD_A) != 0;
            p_bk = (b & XINPUT_GAMEPAD_B) != 0;
            p_y  = (b & XINPUT_GAMEPAD_Y) != 0;
            p_x  = (b & XINPUT_GAMEPAD_X) != 0;
        }
    }

    struct BRow { std::string kind, role, id, label, desc, ctrl, val; bool inst = false; };
    std::vector<BRow> rows;
    std::vector<float> tab_xs, tab_ws;
    g_pui.comp.measure_tabs(L, TAB_NAMES, tab_xs, tab_ws);

    uint64_t now_ms = GetTickCount64();
    bool should_close = false;
    int cur_tab = 0, cur_sel = 0, cur_scroll = 0, cur_hrow = -1, cur_htab = -1;
    bool using_pad = false, typing_any = false;
    std::string search_shown, filter_badge, toast_now;

    {
        std::lock_guard<std::mutex> lk(g_mods_ui.mtx);
        bool settled = (now_ms - g_mods_ui.opened_ms) > 240u;

        // Live text capture for Search Bar or Add Custom Trusted Source
        if (g_mods_ui.typing_search || g_mods_ui.typing_source) {
            std::string& buf = g_mods_ui.typing_source ? g_mods_ui.new_source_buf : g_mods_ui.search_query;
            auto edge_vk = [&](int vk) -> bool {
                bool dn = kdown(vk);
                bool res = dn && !g_mods_ui.prev_keys[vk & 0xFF];
                g_mods_ui.prev_keys[vk & 0xFF] = dn;
                return res;
            };
            bool ctrl_held = kdown(VK_CONTROL);
            if (ctrl_held && edge_vk('V')) {
                std::string clip = read_clipboard_utf8();
                for (char ch_c : clip) {
                    if (ch_c >= 0x20 && ch_c < 0x7F && buf.size() < 96u) buf.push_back(ch_c);
                }
            }
            if (edge_vk(VK_ESCAPE)) {
                g_mods_ui.typing_search = false;
                g_mods_ui.typing_source = false;
            } else if (edge_vk(VK_RETURN)) {
                if (g_mods_ui.typing_source) {
                    std::string amsg;
                    g_mod_installer.add_trusted_source(g_mods_ui.new_source_buf, "", amsg);
                    g_mods_ui.toast = amsg; g_mods_ui.toast_until = now_ms + 3600u;
                    g_mods_ui.new_source_buf.clear();
                    g_mods_ui.typing_source = false;
                } else {
                    g_mods_ui.typing_search = false;
                }
            } else {
                if (edge_vk(VK_BACK) && !buf.empty()) buf.pop_back();
                if (!ctrl_held) {
                    bool shift = kdown(VK_SHIFT);
                    for (int vk = 'A'; vk <= 'Z'; ++vk) {
                        if (edge_vk(vk) && buf.size() < 96u) buf.push_back(static_cast<char>(shift ? vk : (vk + 32)));
                    }
                    for (int vk = '0'; vk <= '9'; ++vk) {
                        if (edge_vk(vk) && buf.size() < 96u) buf.push_back(static_cast<char>(vk));
                    }
                    if (edge_vk(VK_SPACE) && !g_mods_ui.typing_source && buf.size() < 96u) buf.push_back(' ');
                    if (edge_vk(VK_OEM_PERIOD) && buf.size() < 96u) buf.push_back('.');
                    if (edge_vk(VK_OEM_MINUS) && buf.size() < 96u) buf.push_back(shift ? '_' : '-');
                    if (edge_vk(VK_OEM_2) && g_mods_ui.typing_source && buf.size() < 96u) buf.push_back('/');
                    if (edge_vk(VK_OEM_1) && shift && g_mods_ui.typing_source && buf.size() < 96u) buf.push_back(':');
                }
            }
            g_mods_ui.prev_bk = true; g_mods_ui.prev_ok = true;
        } else {
            bool slash = kdown(VK_OEM_2) || kdown(VK_TAB);
            if (settled && slash && !g_mods_ui.prev_slash && g_mods_ui.tab < 5) {
                g_mods_ui.typing_search = true;
                std::memset(g_mods_ui.prev_keys, 1, sizeof(g_mods_ui.prev_keys));
            }
            g_mods_ui.prev_slash = slash;

            bool k_up = kdown(VK_UP) || kdown('W'), k_dn = kdown(VK_DOWN) || kdown('S');
            bool k_tl = kdown('Q'), k_tr = kdown('E');
            bool k_ok = kdown(VK_RETURN) || kdown(VK_SPACE);
            bool k_bk = kdown(VK_ESCAPE); // NR-18: NEVER bind VK_BACK (collides with MFG Unlocker!)
            bool k_ref = kdown('R');
            bool up = k_up || p_up, dn = k_dn || p_dn, tl = k_tl || p_tl, tr = k_tr || p_tr, ok = k_ok || p_ok, bk = k_bk || p_bk;
            if (p_up || p_dn || p_tl || p_tr || p_ok || p_bk || p_y || p_x) g_mods_ui.using_pad = true;
            if (k_up || k_dn || k_tl || k_tr || k_ok || k_bk || k_ref || lmb || rmb || wheel != 0) g_mods_ui.using_pad = false;
            bool moved = (g_mods_ui.last_mx >= 0) && (std::abs(static_cast<int>(mx) - g_mods_ui.last_mx) > 1 || std::abs(static_cast<int>(my) - g_mods_ui.last_my) > 1);
            if (moved) g_mods_ui.using_pad = false;
            g_mods_ui.last_mx = static_cast<int>(mx); g_mods_ui.last_my = static_cast<int>(my);

            bool e_up = up && !g_mods_ui.prev_up, e_dn = dn && !g_mods_ui.prev_dn;
            bool e_tl = tl && !g_mods_ui.prev_tl, e_tr = tr && !g_mods_ui.prev_tr;
            bool e_ok = settled && ok && !g_mods_ui.prev_ok;
            bool e_bk = settled && ((bk && !g_mods_ui.prev_bk) || (rmb && !g_mods_ui.prev_rmb));
            bool e_lmb = settled && lmb && !g_mods_ui.prev_lmb;
            bool e_py = settled && p_y && !g_mods_ui.prev_pad_y;
            bool e_ref = settled && (p_x || k_ref) && !g_mods_ui.prev_pad_x;
            g_mods_ui.prev_up = up; g_mods_ui.prev_dn = dn; g_mods_ui.prev_tl = tl; g_mods_ui.prev_tr = tr;
            g_mods_ui.prev_ok = ok; g_mods_ui.prev_bk = bk; g_mods_ui.prev_lmb = lmb; g_mods_ui.prev_rmb = rmb;
            g_mods_ui.prev_pad_y = p_y; g_mods_ui.prev_pad_x = (p_x || k_ref);

            // UI-32: Controller quick-filter preset cycling (Y / Triangle) when no keyboard is attached!
            if (e_py && g_mods_ui.tab < 5) {
                static constexpr const char* kPadPresets[] = { "", "garage", "radio", "shop", "race", "police", "gps", "estate" };
                g_mods_ui.pad_search_preset = (g_mods_ui.pad_search_preset + 1) % 8;
                g_mods_ui.search_query = kPadPresets[g_mods_ui.pad_search_preset];
                g_mods_ui.sel = 0; g_mods_ui.scroll = 0;
                g_mods_ui.toast = g_mods_ui.search_query.empty() ? "Search filter cleared" : ("Filter: " + g_mods_ui.search_query);
                g_mods_ui.toast_until = now_ms + 2200u;
            }
            if (e_ref) {
                std::string fmsg;
                g_mod_installer.fetch_remote_catalogs_async(fmsg);
                g_mods_ui.toast = fmsg; g_mods_ui.toast_until = now_ms + 3200u;
            }

            if (e_bk) {
                if (!g_mods_ui.search_query.empty()) {
                    g_mods_ui.search_query.clear();
                    g_mods_ui.sel = 0; g_mods_ui.scroll = 0;
                } else {
                    should_close = true;
                }
            } else {
                if (e_tl) { g_mods_ui.tab = (g_mods_ui.tab + 5) % 6; g_mods_ui.sel = 0; g_mods_ui.scroll = 0; }
                if (e_tr) { g_mods_ui.tab = (g_mods_ui.tab + 1) % 6; g_mods_ui.sel = 0; g_mods_ui.scroll = 0; }
                g_mods_ui.hover_tab = -1;
                for (size_t i = 0; i < tab_xs.size(); ++i) {
                    if (!g_mods_ui.using_pad && mx >= tab_xs[i] && mx <= tab_xs[i] + tab_ws[i] && my >= L.tab_y && my <= L.tab_y + L.tab_h) {
                        g_mods_ui.hover_tab = static_cast<int>(i);
                        if (e_lmb && g_mods_ui.tab != static_cast<int>(i)) {
                            g_mods_ui.tab = static_cast<int>(i); g_mods_ui.sel = 0; g_mods_ui.scroll = 0;
                        }
                    }
                }

                // Populate rows
                if (g_mods_ui.tab == 5) {
                    rows.push_back({"header", "", "", "ADD CUSTOM TRUSTED SOURCE", "", "", ""});
                    rows.push_back({"action", "add_src", "", "Add Custom Trusted Source Domain / URL",
                                    "Add any trusted HTTPS domain (e.g. `mods.example.com`) or direct JSON catalog URL. Press **Enter**, type or **Ctrl+V** paste, then press **Enter** to save.",
                                    "Saved locally to your VicePlus trusted sources list.", "+ ADD"});
                    rows.push_back({"action", "sync_feeds", "", "Refresh Online Mod Catalogs",
                                    "Fetches the latest verified mod lists from every configured custom HTTPS JSON catalog feed.",
                                    "Press Enter or R / X to refresh feeds.", "REFRESH"});
                    rows.push_back({"header", "", "", "VERIFIED MAINSTREAM & CUSTOM SOURCES", "", "", ""});
                    std::vector<vicefix_mods::TrustedSource> tss;
                    { std::lock_guard<std::mutex> mlk(g_mod_installer.mtx); tss = g_mod_installer.trusted_sources; }
                    for (const auto& ts : tss) {
                        rows.push_back({"action", ts.is_custom ? "rem_src" : "info_src", ts.id, ts.name,
                                        ts.description + " Host: **" + ts.host + "**.",
                                        ts.is_custom ? "Press Enter to remove this custom source." : "Built-in mainstream GTA VI mod source (HTTPS allowlisted).",
                                        ts.is_custom ? "REMOVE" : "TRUSTED"});
                    }
                } else {
                    std::vector<vicefix_mods::CatalogMod> list;
                    std::vector<bool> inst_flags;
                    {
                        std::lock_guard<std::mutex> mlk(g_mod_installer.mtx);
                        list = g_mod_installer.filter_catalog(g_mods_ui.search_query, kCatFilters[g_mods_ui.tab], g_mods_ui.tab == 1);
                        for (const auto& cm : list) inst_flags.push_back(g_mod_installer.is_catalog_mod_installed(cm));
                    }
                    rows.push_back({"header", "", "", TAB_NAMES[g_mods_ui.tab] + " (" + std::to_string(list.size()) + ")", "", "", ""});
                    if (list.empty()) {
                        rows.push_back({"action", "clear_q", "", "No Mods Match Current Filter",
                                        "Try clearing your search query or switching to the ALL MODS tab.",
                                        "Press Enter to clear search.", "CLEAR"});
                    } else {
                        for (size_t i = 0; i < list.size(); ++i) {
                            const auto& cm = list[i];
                            bool ins = inst_flags[i];
                            rows.push_back({"action", "mod_item", cm.id, cm.name + "  (v" + cm.version + ")",
                                            vicefix_i18n::tr_mod_desc(cm.id, cm.description) + "  By **" + cm.author + "** · " + vicefix_i18n::tr_mod_cat(cm.id, cm.category) + " · **" + cm.source + "**.",
                                            ins ? "Installed — press twice to uninstall cleanly." : "Press Enter to download, SHA-256 verify & install automatically.",
                                            ins ? "INSTALLED" : "INSTALL", ins});
                        }
                    }
                }

                int n = static_cast<int>(rows.size());
                auto fix = [&](int dir) {
                    if (n <= 0) { g_mods_ui.sel = 0; return; }
                    g_mods_ui.sel = std::clamp(g_mods_ui.sel, 0, n - 1);
                    for (int k = 0; k < n; ++k) { if (rows[g_mods_ui.sel].kind != "header") return; g_mods_ui.sel = (g_mods_ui.sel + dir + n) % n; }
                };
                fix(1);
                if (e_up && n > 0) { g_mods_ui.sel = (g_mods_ui.sel - 1 + n) % n; fix(-1); }
                if (e_dn && n > 0) { g_mods_ui.sel = (g_mods_ui.sel + 1) % n; fix(1); }
                if (wheel != 0 && n > 0) { g_mods_ui.sel = std::clamp(g_mods_ui.sel + (wheel > 0 ? -1 : 1), 0, n - 1); fix(wheel > 0 ? -1 : 1); }
                if (g_mods_ui.sel < g_mods_ui.scroll) g_mods_ui.scroll = g_mods_ui.sel;
                if (g_mods_ui.sel >= g_mods_ui.scroll + L.max_rows) g_mods_ui.scroll = g_mods_ui.sel - L.max_rows + 1;
                g_mods_ui.scroll = std::clamp(g_mods_ui.scroll, 0, std::max(0, n - L.max_rows));

                g_mods_ui.hover_row = -1;
                bool click_ok = false;
                if (!g_mods_ui.using_pad && mx >= L.list_x && mx <= L.list_x + L.list_w && my >= L.list_y && my <= L.list_bot) {
                    float ry = L.list_y;
                    for (int idx = g_mods_ui.scroll; idx < n; ++idx) {
                        float rh_i = (rows[idx].kind == "header") ? L.hdr_h : L.row_h;
                        if (ry + rh_i > L.list_bot + 1.0f) break;
                        if (my >= ry && my < ry + rh_i) {
                            if (rows[idx].kind != "header") {
                                g_mods_ui.hover_row = idx;
                                if (moved || e_lmb) g_mods_ui.sel = idx;
                                if (e_lmb) click_ok = true;
                            }
                            break;
                        }
                        ry += rh_i;
                    }
                }

                if ((e_ok || click_ok) && g_mods_ui.sel >= 0 && g_mods_ui.sel < n && rows[g_mods_ui.sel].kind != "header") {
                    const auto& r = rows[g_mods_ui.sel];
                    if (r.role == "add_src") {
                        g_mods_ui.typing_source = true;
                        g_mods_ui.new_source_buf.clear();
                        std::memset(g_mods_ui.prev_keys, 1, sizeof(g_mods_ui.prev_keys));
                    } else if (r.role == "sync_feeds") {
                        std::string fmsg;
                        g_mod_installer.fetch_remote_catalogs_async(fmsg);
                        g_mods_ui.toast = fmsg; g_mods_ui.toast_until = now_ms + 3400u;
                    } else if (r.role == "rem_src") {
                        std::string rm;
                        g_mod_installer.remove_trusted_source(r.id, rm);
                        g_mods_ui.toast = rm; g_mods_ui.toast_until = now_ms + 3200u;
                    } else if (r.role == "clear_q") {
                        g_mods_ui.search_query.clear(); g_mods_ui.sel = 0; g_mods_ui.scroll = 0;
                    } else if (r.role == "mod_item") {
                        if (r.inst) {
                            if (g_mods_ui.confirm_uninst_id != r.id) {
                                g_mods_ui.confirm_uninst_id = r.id;
                                g_mods_ui.toast = "Press Enter again to confirm uninstalling " + r.id;
                                g_mods_ui.toast_until = now_ms + 4000u;
                            } else {
                                g_mods_ui.confirm_uninst_id.clear();
                                std::string um;
                                g_mod_installer.uninstall_catalog_mod(r.id, um);
                                g_mods_ui.toast = um; g_mods_ui.toast_until = now_ms + 4000u;
                            }
                        } else {
                            std::string im;
                            g_mod_installer.start_install_async(r.id, im);
                            g_mods_ui.toast = im; g_mods_ui.toast_until = now_ms + 4000u;
                        }
                    }
                }
            }
        }

        // Also rebuild rows if typing so list updates live on every keystroke!
        if (rows.empty() && !should_close) {
            if (g_mods_ui.tab == 5) {
                rows.push_back({"header", "", "", "ADD CUSTOM TRUSTED SOURCE", "", "", ""});
                rows.push_back({"action", "add_src", "", "Type Domain / HTTPS URL (or Ctrl+V Paste)",
                                "Press **Enter** to add `" + g_mods_ui.new_source_buf + "` to your trusted sources list, or **ESC** to cancel.",
                                "Typing custom trusted source...", g_mods_ui.new_source_buf.empty() ? "TYPE..." : g_mods_ui.new_source_buf});
            } else {
                std::vector<vicefix_mods::CatalogMod> list;
                { std::lock_guard<std::mutex> mlk(g_mod_installer.mtx); list = g_mod_installer.filter_catalog(g_mods_ui.search_query, kCatFilters[g_mods_ui.tab], g_mods_ui.tab == 1); }
                rows.push_back({"header", "", "", TAB_NAMES[g_mods_ui.tab] + " (" + std::to_string(list.size()) + ")", "", "", ""});
                for (const auto& cm : list) rows.push_back({"action", "mod_item", cm.id, cm.name, vicefix_i18n::tr_mod_desc(cm.id, cm.description), "", "INSTALL"});
            }
        }

        cur_tab = g_mods_ui.tab; cur_sel = g_mods_ui.sel; cur_scroll = g_mods_ui.scroll;
        cur_hrow = g_mods_ui.hover_row; cur_htab = g_mods_ui.hover_tab; using_pad = g_mods_ui.using_pad;
        typing_any = g_mods_ui.typing_search || g_mods_ui.typing_source;
        search_shown = g_mods_ui.typing_source ? g_mods_ui.new_source_buf : g_mods_ui.search_query;
        filter_badge = g_mods_ui.typing_source ? "ADD SOURCE" : TAB_NAMES[cur_tab];
        auto jst = g_mod_installer.status_snapshot();
        if (now_ms < g_mods_ui.toast_until) toast_now = g_mods_ui.toast;
        else if (!jst.message.empty() && jst.busy) toast_now = jst.message;
    }

    if (should_close) {
        g_mods_browser_open.store(false, std::memory_order_release);
        g_last_submenu_esc_ms.store(GetTickCount64(), std::memory_order_release);
        vicefix_pm::drain_gameinput_briefly(220u);
        return;
    }

    using namespace vicefix_i18n;
    gta6ui::UiDoc doc;
    doc.mode = "settings"; doc.opaque_backdrop = true;
    doc.title = tr(Key::TabModBrowser);
    doc.tabs = TAB_NAMES; doc.tab_idx = cur_tab; doc.tab_hover = cur_htab;
    doc.sel_idx = cur_sel; doc.scroll_idx = cur_scroll; doc.hover_idx = cur_hrow;
    doc.input_mode = resolve_input_mode(using_pad);
    doc.toast = toast_now; doc.toast_col = 0xFD8AB4u;
    doc.search_bar.show = true;
    doc.search_bar.prefix = vicefix_i18n::tr(vicefix_i18n::Key::LblSearchPrefix);
    doc.search_bar.typing = typing_any;
    doc.search_bar.query = search_shown;
    doc.search_bar.placeholder = (cur_tab == 5)
        ? "Press Enter on Add Source to type domain or Ctrl+V..."
        : (using_pad ? "Press Y / Triangle to cycle quick filters..." : "Press / or TAB to search mods by name, author, tag...");
    doc.search_bar.filter_badge = filter_badge;

    std::ostringstream sig;
    sig << "modbr|" << rw << "x" << rh << "|t" << cur_tab << "|s" << cur_sel << "|sc" << cur_scroll
        << "|hr" << cur_hrow << "|im" << doc.input_mode << "|q" << search_shown << "|ty" << (typing_any ? 1 : 0) << "|" << toast_now;
    int sel_num = 0, tot_items = 0;
    for (int i = 0; i < static_cast<int>(rows.size()); ++i) {
        const auto& r = rows[i];
        gta6ui::UiRow ur; ur.kind = r.kind; ur.label = r.label; ur.val_text = r.val;
        doc.rows.push_back(std::move(ur));
        if (r.kind != "header") {
            ++tot_items;
            if (i == cur_sel) sel_num = tot_items;
        }
        sig << "|" << r.id << ":" << r.val;
        if (i == cur_sel) {
            doc.detail.title = r.label; doc.detail.body = r.desc;
            doc.detail.extra_label = "ACTION"; doc.detail.extra_text = r.ctrl;
        }
    }
    doc.sel_num = sel_num;
    doc.total_items = tot_items;
    if (cur_tab < 5) doc.hints.push_back({using_pad ? "extra" : "search", tr(Key::HintSearch), false, 0.0f, "/"});
    doc.hints.push_back({"alt", tr(Key::HintRefreshCatalog), false});
    doc.hints.push_back({"accept", typing_any ? tr(Key::BenchHintSelect) : tr(Key::HintChangeSelect), false});
    doc.hints.push_back({"back", typing_any ? tr(Key::BenchClose) : tr(Key::BenchHintBack), false});

    render_3tile_doc(d, doc, fnv1a_64(sig.str()), sw, sh, rw, rh, !using_pad, mx, my);
}

static void draw_saves_overlay(const vise_draw_api_v1* d) {
    ensure_mouse_hook();
    float sw = std::max(640.0f, d->viewport_width);
    float sh = std::max(480.0f, d->viewport_height);
    uint32_t rh = static_cast<uint32_t>(std::clamp(static_cast<int>(sh), 480, 1024));
    uint32_t rw = static_cast<uint32_t>(std::clamp(static_cast<int>(std::lround(static_cast<double>(rh) * sw / sh)), 960, 3072));
    rw = (rw / 3u) * 3u;
    gta6ui::UiLayout L = gta6ui::compute_layout(static_cast<float>(rw), static_cast<float>(rh), false, false);

    HWND hw = find_game_hwnd();
    bool fg = (!hw) || (GetForegroundWindow() == hw);
    auto kdown = [&](int vk) { return fg && ((GetAsyncKeyState(vk) & 0x8000) != 0); };

    float mx = rw * 0.5f, my = rh * 0.5f;
    bool lmb = false, rmb = false;
    int cw = 1920, ch = 1080; get_client_dims(cw, ch);
    if (hw) {
        POINT pt{cw / 2, ch / 2};
        if (GetCursorPos(&pt)) ScreenToClient(hw, &pt);
        mx = std::clamp(static_cast<float>(pt.x) * (static_cast<float>(rw) / std::max(1, cw)), 0.0f, static_cast<float>(rw));
        my = std::clamp(static_cast<float>(pt.y) * (static_cast<float>(rh) / std::max(1, ch)), 0.0f, static_cast<float>(rh));
        lmb = kdown(VK_LBUTTON); rmb = kdown(VK_RBUTTON);
    }
    int wheel = g_wheel_accum.exchange(0, std::memory_order_relaxed);

    bool p_up = false, p_dn = false, p_lt = false, p_rt = false, p_ok = false, p_bk = false;
    if (g_xinput_get_state) {
        XINPUT_STATE xs{};
        if (g_xinput_get_state(0, &xs) == ERROR_SUCCESS) {
            WORD b = xs.Gamepad.wButtons;
            p_up = (b & XINPUT_GAMEPAD_DPAD_UP) || xs.Gamepad.sThumbLY > 18000;
            p_dn = (b & XINPUT_GAMEPAD_DPAD_DOWN) || xs.Gamepad.sThumbLY < -18000;
            p_lt = (b & XINPUT_GAMEPAD_DPAD_LEFT) || xs.Gamepad.sThumbLX < -18000;
            p_rt = (b & XINPUT_GAMEPAD_DPAD_RIGHT) || xs.Gamepad.sThumbLX > 18000;
            p_ok = (b & XINPUT_GAMEPAD_A) != 0; p_bk = (b & XINPUT_GAMEPAD_B) != 0;
        }
    }
    bool k_up = kdown(VK_UP) || kdown('W'), k_dn = kdown(VK_DOWN) || kdown('S');
    bool k_lt = kdown(VK_LEFT) || kdown('A'), k_rt = kdown(VK_RIGHT) || kdown('D');
    bool k_ok = kdown(VK_RETURN) || kdown(VK_SPACE);
    bool k_bk = kdown(VK_ESCAPE); // NR-18: NEVER bind VK_BACK (collides with MFG Unlocker!)

    using namespace vicefix_i18n;
    struct SaveRow { std::string kind, role, key, label, desc, val; bool bv = false; int ci = 0, ct = 0; };
    std::vector<SaveRow> rows;
    uint64_t now_ms = GetTickCount64();
    bool should_close = false, open_rockstar_game = false;
    int cur_sel = 0, cur_scroll = 0, cur_hrow = -1;
    bool using_pad = false;
    std::string toast_now;

    {
        std::lock_guard<std::mutex> lk(g_saves_ui.mtx);
        bool settled = (now_ms - g_saves_ui.opened_ms) > 240u;
        bool up = k_up || p_up, dn = k_dn || p_dn, lt = k_lt || p_lt, rt = k_rt || p_rt;
        bool ok = k_ok || p_ok, bk = k_bk || p_bk;
        if (p_up || p_dn || p_lt || p_rt || p_ok || p_bk) g_saves_ui.using_pad = true;
        if (k_up || k_dn || k_lt || k_rt || k_ok || k_bk || lmb || rmb || wheel != 0) g_saves_ui.using_pad = false;
        bool moved = (g_saves_ui.last_mx >= 0) && (std::abs(static_cast<int>(mx) - g_saves_ui.last_mx) > 1 || std::abs(static_cast<int>(my) - g_saves_ui.last_my) > 1);
        if (moved) g_saves_ui.using_pad = false;
        g_saves_ui.last_mx = static_cast<int>(mx); g_saves_ui.last_my = static_cast<int>(my);

        bool e_up = up && !g_saves_ui.prev_up, e_dn = dn && !g_saves_ui.prev_dn;
        bool e_lt = lt && !g_saves_ui.prev_lt, e_rt = rt && !g_saves_ui.prev_rt;
        bool e_ok = settled && ok && !g_saves_ui.prev_ok;
        bool e_bk = settled && ((bk && !g_saves_ui.prev_bk) || (rmb && !g_saves_ui.prev_rmb));
        bool e_lmb = settled && lmb && !g_saves_ui.prev_lmb;
        g_saves_ui.prev_up = up; g_saves_ui.prev_dn = dn; g_saves_ui.prev_lt = lt; g_saves_ui.prev_rt = rt;
        g_saves_ui.prev_ok = ok; g_saves_ui.prev_bk = bk; g_saves_ui.prev_lmb = lmb; g_saves_ui.prev_rmb = rmb;

        if (e_bk) { should_close = true; }
        else {
            bool auto_on = true;
            std::set<std::string> tgts;
            { std::lock_guard<std::mutex> slk(g_saves.mtx); auto_on = g_saves.auto_sync; tgts = g_saves.enabled_targets; }
            rows.push_back({"header", "", "", tr(Key::SecQuickSave), "", ""});
            if (g_saves_opened_via_game.load(std::memory_order_acquire)) {
                rows.push_back({"action", "rockstar_game", "", tr(Key::RowOpenRockstarSaveLoad),
                                "Open GTA VI's built-in Game screen to Load Game, Save Game, Replay Mission, or start a New Game.",
                                "OPEN"});
            }
            rows.push_back({"toggle", "auto_sync", "", tr(Key::RowAutoSyncSaves),
                            tr(Key::RowAutoSyncSavesHelp),
                            auto_on ? "On" : "Off", auto_on});
            rows.push_back({"action", "sync_now", "", tr(Key::RowSaveNowAllPorts),
                            tr(Key::RowSaveNowAllPortsHelp),
                            "SYNC NOW"});
            rows.push_back({"action", "backup_now", "", tr(Key::RowCreateBackup),
                            tr(Key::RowCreateBackupHelp),
                            "BACKUP"});
            if (!g_saves_ui.other_ports.empty()) {
                rows.push_back({"header", "", "", tr(Key::SecTargetPorts), "", ""});
                for (const auto& p : g_saves_ui.other_ports) {
                    bool en = tgts.count(vicefix_gfx::lo_str(p.id)) != 0;
                    rows.push_back({"toggle", "port", vicefix_gfx::lo_str(p.id), "Sync to " + p.display_name,
                                    "Mirror story saves into " + p.display_name + " automatically.",
                                    en ? "On" : "Off", en});
                }
                const auto& imp = g_saves_ui.other_ports[std::clamp(g_saves_ui.selected_import_port, 0, static_cast<int>(g_saves_ui.other_ports.size()) - 1)];
                rows.push_back({"header", "", "", tr(Key::SecImportSaves), "", ""});
                rows.push_back({"choice", "imp_port", "", "Import Source Version",
                                "Choose which installed version to import story saves from.",
                                imp.display_name, false, g_saves_ui.selected_import_port + 1, static_cast<int>(g_saves_ui.other_ports.size())});
                rows.push_back({"action", "imp_now", "", "Import Saves From " + imp.display_name,
                                "Safely backs up your current saves and copies story saves from " + imp.display_name + ". Load them from Pause > Game > Load Game.",
                                "IMPORT"});
            }
            if (!g_saves_ui.slots.empty()) {
                rows.push_back({"header", "", "", "STORY SAVE SLOTS", "", ""});
                for (const auto& sl : g_saves_ui.slots) {
                    std::string slot_lbl = sl.is_autosave ? "Autosave" : ("Slot " + std::to_string(sl.slot_num));
                    rows.push_back({"action", "slot_info", "", sl.mission_name,
                                    slot_lbl + "  ·  Last saved " + vicefix_saves::format_unix_time(sl.saved_unix) + ". Load any slot from Rockstar Save / Load Menu above.",
                                    sl.is_autosave ? "AUTO" : ("SLOT " + std::to_string(sl.slot_num))});
                }
            }
            int n = static_cast<int>(rows.size());
            auto fix = [&](int dir) {
                g_saves_ui.sel = std::clamp(g_saves_ui.sel, 0, std::max(0, n - 1));
                for (int k = 0; k < n; ++k) { if (rows[g_saves_ui.sel].kind != "header") return; g_saves_ui.sel = (g_saves_ui.sel + dir + n) % n; }
            };
            fix(1);
            if (e_up) { g_saves_ui.sel = (g_saves_ui.sel - 1 + n) % n; fix(-1); }
            if (e_dn) { g_saves_ui.sel = (g_saves_ui.sel + 1) % n; fix(1); }
            if (wheel != 0 && n > 0) { g_saves_ui.sel = std::clamp(g_saves_ui.sel + (wheel > 0 ? -1 : 1), 0, n - 1); fix(wheel > 0 ? -1 : 1); }
            if (g_saves_ui.sel < g_saves_ui.scroll) g_saves_ui.scroll = g_saves_ui.sel;
            if (g_saves_ui.sel >= g_saves_ui.scroll + L.max_rows) g_saves_ui.scroll = g_saves_ui.sel - L.max_rows + 1;
            g_saves_ui.scroll = std::clamp(g_saves_ui.scroll, 0, std::max(0, n - L.max_rows));

            g_saves_ui.hover_row = -1;
            bool click_ok = false;
            if (!g_saves_ui.using_pad && mx >= L.list_x && mx <= L.list_x + L.list_w && my >= L.list_y && my <= L.list_bot) {
                float ry = L.list_y;
                for (int idx = g_saves_ui.scroll; idx < n; ++idx) {
                    float rh_i = (rows[idx].kind == "header") ? L.hdr_h : L.row_h;
                    if (ry + rh_i > L.list_bot + 1.0f) break;
                    if (my >= ry && my < ry + rh_i) {
                        if (rows[idx].kind != "header") {
                            g_saves_ui.hover_row = idx;
                            if (moved || e_lmb) g_saves_ui.sel = idx;
                            if (e_lmb) click_ok = true;
                        }
                        break;
                    }
                    ry += rh_i;
                }
            }

            if ((e_ok || click_ok || e_lt || e_rt) && g_saves_ui.sel >= 0 && g_saves_ui.sel < n) {
                const auto& r = rows[g_saves_ui.sel];
                if (r.role == "rockstar_game" && (e_ok || click_ok)) {
                    should_close = true;
                    open_rockstar_game = true;
                } else if (r.role == "auto_sync") {
                    bool nv = !r.bv;
                    { std::lock_guard<std::mutex> slk(g_saves.mtx); g_saves.auto_sync = nv; }
                    update_ini_key(g_plugins_dir / "mod_manager_bridge.ini", "[saves]", "auto_sync_saves", nv ? "1" : "0", true);
                    g_saves_ui.toast = nv ? "Automatic save sync enabled" : "Automatic save sync disabled";
                    g_saves_ui.toast_until = now_ms + 2800u;
                } else if (r.role == "port") {
                    bool nv = !r.bv;
                    { std::lock_guard<std::mutex> slk(g_saves.mtx); if (nv) g_saves.enabled_targets.insert(r.key); else g_saves.enabled_targets.erase(r.key); }
                    update_ini_key(g_plugins_dir / "mod_manager_bridge.ini", "[saves]", "sync_save_ports", g_saves.serialize_targets(), true);
                    g_saves_ui.toast = (nv ? "Enabled sync to " : "Disabled sync to ") + r.key;
                    g_saves_ui.toast_until = now_ms + 2800u;
                } else if (r.role == "sync_now" && (e_ok || click_ok)) {
                    auto rep = g_saves.sync_to_enabled_ports(g_title_data_dir, get_cached_ports(true));
                    g_saves_ui.toast = rep.summary; g_saves_ui.toast_until = now_ms + 3800u;
                } else if (r.role == "backup_now" && (e_ok || click_ok)) {
                    std::string bp;
                    bool okb = vicefix_saves::backup_port_saves(g_title_data_dir, bp);
                    g_saves_ui.toast = okb ? "Safety backup created cleanly!" : "Backup failed.";
                    g_saves_ui.toast_until = now_ms + 3200u;
                } else if (r.role == "imp_port" && !g_saves_ui.other_ports.empty()) {
                    int np = static_cast<int>(g_saves_ui.other_ports.size());
                    g_saves_ui.selected_import_port = (g_saves_ui.selected_import_port + (e_lt ? -1 : 1) + np) % np;
                } else if (r.role == "imp_now" && (e_ok || click_ok) && !g_saves_ui.other_ports.empty()) {
                    const auto& src = g_saves_ui.other_ports[std::clamp(g_saves_ui.selected_import_port, 0, static_cast<int>(g_saves_ui.other_ports.size()) - 1)];
                    int cnt = 0;
                    if (vicefix_saves::sync_saves_one_way(src.title_data_dir, g_title_data_dir, cnt)) {
                        g_saves.baseline_sig = vicefix_saves::compute_saves_signature(g_title_data_dir);
                        g_saves_ui.slots = vicefix_saves::list_save_slots(g_title_data_dir);
                        g_saves_ui.toast = "Imported " + std::to_string(cnt) + " save(s) from " + src.display_name;
                    } else {
                        g_saves_ui.toast = "No story saves found in " + src.display_name;
                    }
                    g_saves_ui.toast_until = now_ms + 3800u;
                }
            }
        }
        cur_sel = g_saves_ui.sel; cur_scroll = g_saves_ui.scroll; cur_hrow = g_saves_ui.hover_row; using_pad = g_saves_ui.using_pad;
        if (now_ms < g_saves_ui.toast_until) toast_now = g_saves_ui.toast;
    }

    if (should_close) {
        bool via_game = g_saves_opened_via_game.exchange(false, std::memory_order_acq_rel);
        g_saves_ui_open.store(false, std::memory_order_release);
        g_last_submenu_esc_ms.store(GetTickCount64(), std::memory_order_release);
        if (open_rockstar_game) {
            // Reveal the underlying native GTA VI Pause > Game screen cleanly!
            vicefix_pm::set_game_menu_passthrough(true);
            vicefix_pm::set_game_input_blocked(false);
        } else if (via_game) {
            // Back straight out of Pause > Game to root Pause Menu via clean GameInput B edge!
            vicefix_pm::notify_pause_back_pressed();
            vicefix_pm::trigger_clean_gameinput_back();
        } else {
            vicefix_pm::drain_gameinput_briefly(220u);
        }
        return;
    }

    gta6ui::UiDoc doc;
    doc.mode = "settings"; doc.opaque_backdrop = true;
    doc.title = tr(Key::TitleSaveManager);
    doc.tabs = { tr(Key::TabSaveSync) };
    doc.tab_idx = 0; doc.sel_idx = cur_sel; doc.scroll_idx = cur_scroll; doc.hover_idx = cur_hrow;
    doc.input_mode = resolve_input_mode(using_pad);
    doc.toast = toast_now; doc.toast_col = 0xFD8AB4u;
    std::ostringstream sig;
    sig << "saves|" << rw << "x" << rh << "|s" << cur_sel << "|sc" << cur_scroll << "|hr" << cur_hrow
        << "|im" << doc.input_mode << "|" << toast_now;
    int sel_num = 0, tot_items = 0;
    for (int i = 0; i < static_cast<int>(rows.size()); ++i) {
        const auto& r = rows[i];
        gta6ui::UiRow ur; ur.kind = r.kind; ur.label = r.label; ur.val_text = r.val;
        ur.bool_val = r.bv; ur.choice_idx = r.ci; ur.choice_tot = r.ct;
        doc.rows.push_back(std::move(ur));
        if (r.kind != "header") {
            ++tot_items;
            if (i == cur_sel) sel_num = tot_items;
        }
        sig << "|" << r.val;
        if (i == cur_sel) { doc.detail.title = r.label; doc.detail.body = r.desc; }
    }
    doc.sel_num = sel_num;
    doc.total_items = tot_items;
    doc.hints.push_back({"accept", tr(Key::HintChangeSelect), false});
    doc.hints.push_back({"back", tr(Key::BenchHintBack), false});
    render_3tile_doc(d, doc, fnv1a_64(sig.str()), sw, sh, rw, rh, !using_pad, mx, my);
}

static void VISE_CALL on_pause_hud_draw(void* /*user*/, const vise_draw_api_v1* d) {
    // High-precision DX12 render-thread frame timing for Graphics Benchmark
    g_bench.record_render_frame();
    // Poll GTA VI's real native Settings Pages & Stock Settings switches while Pause Menu is active!
    poll_all_native_settings_pages();

    // Immediately respond to Pause > Settings or Pause > Game attach on the render thread
    {
        uint64_t seen_att = vicefix_pm::g_st.settings_attach_count.load(std::memory_order_acquire);
        if (seen_att != g_seen_settings_attach.load(std::memory_order_relaxed)) {
            g_seen_settings_attach.store(seen_att, std::memory_order_relaxed);
            uint64_t now_att = GetTickCount64();
            bool just_opened_mods = (now_att - g_mods_page_opened_ms.load(std::memory_order_acquire)) < 1500u;
            if (!just_opened_mods && !is_any_native_settings_page_open() && !g_gfx_ui_open.load(std::memory_order_acquire)) {
                if (g_allow_vanilla_settings_once.exchange(false, std::memory_order_acq_rel)) {
                    vicefix_pm::set_settings_passthrough(false);
                    vicefix_pm::set_game_input_blocked(false);
                } else {
                    open_gfx_settings_overlay(0, true);
                }
            } else {
                vicefix_pm::set_game_input_blocked(false);
            }
        }
        // UI-27: Hook Pause > Game (SCRN_GameMenu / Save screen) cleanly so the SINGLE Unified Save Manager lives inside Pause > Game!
        uint64_t seen_game = vicefix_pm::g_st.game_attach_count.load(std::memory_order_acquire);
        if (seen_game != g_seen_game_attach.load(std::memory_order_relaxed)) {
            g_seen_game_attach.store(seen_game, std::memory_order_relaxed);
            if (!is_any_vicefix_overlay_open()) {
                open_saves_overlay(true);
            }
        }
        // Keep GameInput isolation strictly synchronized with active VicePlus DX12 overlays!
        const bool any_custom_dx12 =
            g_gfx_ui_open.load(std::memory_order_acquire) ||
            g_ach_ui_open.load(std::memory_order_acquire) ||
            g_saves_ui_open.load(std::memory_order_acquire) ||
            g_mods_browser_open.load(std::memory_order_acquire) ||
            g_bench_ui_open.load(std::memory_order_acquire);
        vicefix_pm::set_game_input_blocked(any_custom_dx12);
    }

    // F10 hotkey opens our unified 5-tab Settings screen cleanly (replaces raw port F10 overlays)
    {
        HWND hw = find_game_hwnd();
        bool fg = (!hw) || (GetForegroundWindow() == hw);
        bool f10 = fg && ((GetAsyncKeyState(VK_F10) & 0x8000) != 0);
        if (f10 && !g_prev_f10.exchange(true, std::memory_order_acq_rel)) {
            if (g_gfx_ui_open.load(std::memory_order_acquire)) {
                g_gfx_ui_open.store(false, std::memory_order_release);
                g_last_submenu_esc_ms.store(GetTickCount64(), std::memory_order_release);
            } else if (!is_any_vicefix_overlay_open()) {
                open_gfx_settings_overlay(1, false);
            }
        } else if (!f10) {
            g_prev_f10.store(false, std::memory_order_relaxed);
        }

        // UI-03: ONLY call pause_close() when genuinely at the root Pause Menu list (never inside vanilla Map/Game/Photo/Settings/Quit submenus!)
        bool any_vf_ui = is_any_vicefix_overlay_open();
        bool esc = fg && ((GetAsyncKeyState(VK_ESCAPE) & 0x8000) != 0);
        if (esc && !g_prev_root_esc.exchange(true, std::memory_order_acq_rel)) {
            uint64_t now_e = GetTickCount64();
            if (!any_vf_ui && !g_allow_vanilla_settings_once.load(std::memory_order_acquire) &&
                (now_e - g_last_submenu_esc_ms.load(std::memory_order_acquire)) > 340u) {
                if (vicefix_pm::is_at_pause_root()) {
                    if (gui_has(g_gui.pause_close, offsetof(vise_gameui_api_v1, pause_close))) {
                        if (g_gui.pause_close(g_gui.ctx) == VISE_OK) {
                            g_last_submenu_esc_ms.store(now_e, std::memory_order_release);
                            vicefix_pm::notify_pause_closed();
                        }
                    }
                } else {
                    // Inside a vanilla submenu — let GTA VI step back one level instead of force-closing Pause!
                    vicefix_pm::notify_pause_back_pressed();
                }
            }
        } else if (!esc) {
            g_prev_root_esc.store(false, std::memory_order_relaxed);
        }
    }

    if (g_gfx_open_requested.exchange(false, std::memory_order_acq_rel)) {
        open_gfx_settings_overlay(g_gfx_open_tab_req.load(std::memory_order_relaxed), false);
    }
    if (g_saves_open_requested.exchange(false, std::memory_order_acq_rel)) {
        open_saves_overlay(false);
    }
    if (g_mods_browser_open_requested.exchange(false, std::memory_order_acq_rel)) {
        open_mods_browser_overlay();
    }
    if (g_bench_history_open_requested.exchange(false, std::memory_order_acq_rel)) {
        open_bench_infographic(0, true);
    }

    if (!d || !d->draw_canvas || !d->create_canvas || !d->update_canvas) return;

    {
        std::lock_guard<std::mutex> ilk(g_native_icons_mtx);
        if (g_native_icons_ver != g_pui.icons_ver && !g_native_icons.empty()) {
            g_pui.comp.set_native_icons(g_native_icons);
            g_pui.icons_ver = g_native_icons_ver;
            g_pui.last_sig = 0;
        }
    }

    // 1. Visual Benchmark Infographic overlay (10-run history + Desktop PNG export)
    if (g_bench_ui_open.load(std::memory_order_acquire)) {
        draw_bench_infographic_overlay(d);
        draw_active_ach_popup(d);
        return;
    }

    // 2. Dedicated Searchable & Filterable Mods Browser + Trusted Sources overlay
    if (g_mods_browser_open.load(std::memory_order_acquire)) {
        draw_mods_browser_overlay(d);
        draw_active_ach_popup(d);
        return;
    }

    // 3. Native 5-Tab Settings overlay (`DISPLAY | GRAPHICS | CONTROLS | AUDIO | GAME`)
    if (g_gfx_ui_open.load(std::memory_order_acquire)) {
        draw_gfx_settings_overlay(d);
        draw_active_ach_popup(d);
        return;
    }

    // 4. Unified Save Manager overlay (`Pause > Game`)
    if (g_saves_ui_open.load(std::memory_order_acquire)) {
        draw_saves_overlay(d);
        draw_active_ach_popup(d);
        return;
    }

    // 5. Native GTA VI Stats-layout Achievements screen (`Pause > Achievements`)
    if (g_ach_ui_open.load(std::memory_order_acquire)) {
        draw_ach_stats_overlay(d);
        draw_active_ach_popup(d);
        return;
    }

    // CA-04 / NR-01: Zero invented casino whisper HUD! Casino games are 100% physical 3D + native Focus.

    // 6. Native Custom 64x64 Pause Menu Icons (`Mods` cube & `Achievements` trophy)
    if (!is_any_vicefix_overlay_open()) {
        vicefix_pm::draw_custom_icons(d);
    }

    // 7. Refined Native Achievement Unlocked Popup + First-Time Discovery Editorial Card (gameplay HUD!)
    draw_active_ach_popup(d);
    draw_active_discovery_card(d);
}

// ---------------------------------------------------------------------------
// Luau Event Subscriptions (Commands, Native Menu Surface, Native Focus Prompts)
// ---------------------------------------------------------------------------
static void VISE_CALL on_ui_render_event(void* /*user*/, vise_str_view_t /*name*/, vise_str_view_t payload) {
    std::string_view j(payload.data ? payload.data : "", payload.len);
    if (j.empty()) return;
    std::string owner;
    json_get_string(j, "owner", owner);
    uint64_t h = fnv1a_64(j);
    bool notify = false;
    {
        std::lock_guard<std::mutex> lk(g_menu.mtx);
        // Never allow a second interface to overwrite or stack on top of an already-active owner!
        if (g_menu.open && !g_menu.owner.empty() && !owner.empty() && g_menu.owner != owner) {
            return;
        }
        g_menu.open = true;
        g_menu.owner = owner;
        if (g_menu.pending_hash != h) {
            g_menu.pending_json.assign(j.data(), j.size());
            g_menu.pending_hash = h;
            notify = true;
        }
    }
    if (notify) g_menu.cv.notify_one();
}

static void VISE_CALL on_ui_close_event(void* /*user*/, vise_str_view_t /*name*/, vise_str_view_t payload) {
    std::string_view j(payload.data ? payload.data : "", payload.len);
    std::string owner;
    json_get_string(j, "owner", owner);
    {
        std::lock_guard<std::mutex> lk(g_menu.mtx);
        if (owner.empty() || g_menu.owner == owner) {
            g_menu.open = false;
            g_menu.owner.clear();
        }
    }
    if (!owner.empty()) {
        std::lock_guard<std::mutex> ulk(g_ui_lock.mtx);
        g_ui_lock.holders.erase(owner);
        g_ui_lock.release_grace_until_ms = GetTickCount64() + 260u;
    }
}

static void VISE_CALL on_ui_lock_event(void* /*user*/, vise_str_view_t /*name*/, vise_str_view_t payload) {
    std::string_view j(payload.data ? payload.data : "", payload.len);
    std::string owner, open_s;
    if (!json_get_string(j, "owner", owner) || owner.empty()) return;
    json_get_string(j, "open", open_s);
    bool on = str_to_bool(open_s, false);
    uint64_t now_ms = GetTickCount64();
    std::lock_guard<std::mutex> lk(g_ui_lock.mtx);
    if (on) {
        g_ui_lock.holders[owner] = now_ms;
    } else {
        g_ui_lock.holders.erase(owner);
        g_ui_lock.release_grace_until_ms = now_ms + 260u;
    }
}

static void VISE_CALL on_focus_reg_event(void* /*user*/, vise_str_view_t /*name*/, vise_str_view_t payload) {
    std::string_view j(payload.data ? payload.data : "", payload.len);
    gta6ui::JVal root;
    gta6ui::JParser p(j);
    if (!p.parse(root) || root.kind != gta6ui::JVal::JOBJ) return;

    const auto* idv = root.get("id");
    if (!idv || idv->kind != gta6ui::JVal::JSTR || idv->str.empty()) return;

    FocusTargetSpec spec;
    spec.id = idv->str;
    if (const auto* lov = root.get("lo")) spec.ent_lo = std::strtoull(lov->as_str().c_str(), nullptr, 16);
    if (const auto* hiv = root.get("hi")) spec.ent_hi = std::strtoull(hiv->as_str().c_str(), nullptr, 16);
    if (const auto* dv  = root.get("max_dist")) spec.max_dist = static_cast<float>(dv->as_num(8.0));
    if (const auto* mv  = root.get("min_dot"))  spec.min_dot  = static_cast<float>(mv->as_num(0.84));
    if (const auto* av  = root.get("is_animal")) spec.is_animal = av->as_bool(false);
    if (const auto* kv  = root.get("keep_native_pet")) spec.keep_native_pet = kv->as_bool(false);
    if (const auto* ov  = root.get("is_object")) spec.is_object = ov->as_bool(false);
    if (const auto* awv = root.get("allow_armed")) spec.allow_armed = awv->as_bool(false);
    if (const auto* zv  = root.get("z_offset")) spec.z_offset = static_cast<float>(zv->as_num(spec.is_animal ? 0.25 : 0.50));
    else spec.z_offset = spec.is_animal ? 0.25f : (spec.is_object ? 0.85f : 0.50f);
    if (const auto* pv  = root.get("pos"); pv && pv->kind == gta6ui::JVal::JOBJ) {
        spec.has_pos = true;
        if (const auto* vx = pv->get("x")) spec.fx = static_cast<float>(vx->as_num(0.0));
        if (const auto* vy = pv->get("y")) spec.fy = static_cast<float>(vy->as_num(0.0));
        if (const auto* vz = pv->get("z")) spec.fz = static_cast<float>(vz->as_num(0.0));
    }
    if (const auto* acts = root.get("actions"); acts && acts->kind == gta6ui::JVal::JARR) {
        for (const auto& ao : acts->arr) {
            if (ao.kind != gta6ui::JVal::JOBJ) continue;
            FocusActionSpec a;
            if (const auto* lv = ao.get("label")) a.label = lv->as_str();
            if (const auto* ev = ao.get("enabled")) a.enabled = ev->as_bool(true);
            if (!a.label.empty()) spec.actions.push_back(std::move(a));
        }
    }

    std::lock_guard<std::mutex> lk(g_focus.mtx);
    g_focus.targets[spec.id] = std::move(spec);
}

static void VISE_CALL on_focus_unreg_event(void* /*user*/, vise_str_view_t /*name*/, vise_str_view_t payload) {
    std::string_view j(payload.data ? payload.data : "", payload.len);
    std::string id;
    if (!json_get_string(j, "id", id) || id.empty()) return;
    std::lock_guard<std::mutex> lk(g_focus.mtx);
    g_focus.targets.erase(id);
}

static void VISE_CALL on_focus_suppress_event(void* /*user*/, vise_str_view_t /*name*/, vise_str_view_t payload) {
    std::string_view j(payload.data ? payload.data : "", payload.len);
    std::string owner, on_s;
    if (!json_get_string(j, "owner", owner) || owner.empty()) return;
    json_get_string(j, "on", on_s);
    std::lock_guard<std::mutex> lk(g_focus.mtx);
    if (str_to_bool(on_s, false)) g_focus.suppressors[owner] = true;
    else g_focus.suppressors.erase(owner);
}

static void VISE_CALL on_ach_unlock_event(void* /*user*/, vise_str_view_t /*name*/, vise_str_view_t payload) {
    std::string_view j(payload.data ? payload.data : "", payload.len);
    std::string id_s;
    if (!json_get_string(j, "id", id_s)) return;
    int id = std::atoi(id_s.c_str());
    if (id > 0) g_ach.unlock_milestone(id);
}

static void VISE_CALL on_casino_open_event(void* /*user*/, vise_str_view_t /*name*/, vise_str_view_t payload) {
    std::string_view j(payload.data ? payload.data : "", payload.len);
    gta6ui::JVal root;
    gta6ui::JParser p(j);
    if (!p.parse(root) || root.kind != gta6ui::JVal::JOBJ) return;

    auto gs = [&](const char* k, const std::string& def = {}) -> std::string {
        const auto* v = root.get(k); return v ? v->as_str(def) : def;
    };
    auto gi64 = [&](const char* k, int64_t def = 0) -> int64_t {
        const auto* v = root.get(k); return v ? static_cast<int64_t>(std::llround(v->as_num(static_cast<double>(def)))) : def;
    };
    auto gf = [&](const char* k, float def = 0.75f) -> float {
        const auto* v = root.get(k); return v ? static_cast<float>(v->as_num(def)) : def;
    };

    std::string game = to_lower(gs("game"));
    std::string tid  = gs("table_id", "table");
    std::string lbl  = gs("label", "Vice City Casino");
    std::string tier = gs("tier", "public");
    int64_t chips    = gi64("chips", 5000);
    int64_t min_bet  = gi64("min_bet", 50);
    int64_t max_bet  = gi64("max_bet", 50000);
    uint64_t seed    = GetTickCount64() ^ fnv1a_64(tid + "|" + lbl);

    std::lock_guard<std::mutex> lk(g_casino_mtx);
    g_casino_ui.pending_npc_events.clear();
    g_casino_ui.pending_result = vicefix_casino::CasinoSessionResult{};
    g_casino_ui.xinput_fn = g_xinput_get_state;

    if (game == "poker") {
        std::vector<vicefix_casino::PokerSeat> rivals;
        if (const auto* arr = root.get("opponents"); arr && arr->kind == gta6ui::JVal::JARR) {
            for (const auto& o : arr->arr) {
                if (o.kind != gta6ui::JVal::JOBJ) continue;
                vicefix_casino::PokerSeat s{};
                if (const auto* v = o.get("id"))         s.id = v->as_str();
                if (const auto* v = o.get("name"))       s.name = v->as_str();
                if (const auto* v = o.get("title"))      s.title = v->as_str();
                if (const auto* v = o.get("stack"))      s.stack = static_cast<int64_t>(std::llround(v->as_num(50000.0)));
                if (const auto* v = o.get("aggression")) s.aggression = static_cast<float>(v->as_num(0.6));
                if (const auto* v = o.get("bluff_rate")) s.bluff_rate = static_cast<float>(v->as_num(0.25));
                if (const auto* v = o.get("tightness"))  s.tightness = static_cast<float>(v->as_num(0.55));
                if (const auto* v = o.get("tell"))       s.tell = v->as_str();
                if (const auto* v = o.get("quip_win"))   s.quip_win = v->as_str();
                if (const auto* v = o.get("quip_lose"))  s.quip_lose = v->as_str();
                if (const auto* v = o.get("quip_bluff")) s.quip_bluff = v->as_str();
                rivals.push_back(std::move(s));
            }
        }
        g_casino_ui.poker.init_table(
            tid, lbl, tier,
            gi64("sb", 50), gi64("bb", 100),
            gi64("min_buyin", 2500), gi64("max_buyin", 25000),
            gs("player_name", "Jason"), chips, rivals, seed);
        g_casino_ui.active = vicefix_casino::ActiveGame::Poker;
    } else if (game == "blackjack") {
        g_casino_ui.bj.init(tid, lbl, tier, min_bet, max_bet, chips, seed);
        g_casino_ui.active = vicefix_casino::ActiveGame::Blackjack;
    } else if (game == "roulette") {
        bool is_am = (gs("variant", "european") == "american");
        g_casino_ui.roulette.init(tid, lbl, tier, is_am, min_bet, max_bet, chips, seed);
        g_casino_ui.active = vicefix_casino::ActiveGame::Roulette;
    } else if (game == "slots") {
        g_casino_ui.slots.init(tid, lbl, gs("theme", "sunset777"), min_bet, max_bet, chips, gi64("jackpot", 1250000), seed);
        g_casino_ui.active = vicefix_casino::ActiveGame::Slots;
    } else if (game == "craps") {
        g_casino_ui.craps.init(tid, lbl, tier, min_bet, max_bet, chips, seed);
        g_casino_ui.active = vicefix_casino::ActiveGame::Craps;
    } else if (game == "baccarat") {
        g_casino_ui.baccarat.init(tid, lbl, tier, min_bet, max_bet, chips, seed);
        g_casino_ui.active = vicefix_casino::ActiveGame::Baccarat;
    } else if (game == "pool") {
        g_casino_ui.pool.init(tid, gs("opp_name", "Rico 'Eight-Ball' Navarro"), gf("opp_skill", 0.78f), min_bet, max_bet, chips, seed);
        g_casino_ui.active = vicefix_casino::ActiveGame::Pool;
    } else {
        return;
    }

    g_casino_ui.mark_opened();
    g_casino_ui_open.store(true, std::memory_order_release);
}

static void VISE_CALL on_casino_close_event(void* /*user*/, vise_str_view_t /*name*/, vise_str_view_t /*payload*/) {
    std::lock_guard<std::mutex> lk(g_casino_mtx);
    if (g_casino_ui.active != vicefix_casino::ActiveGame::None) {
        g_casino_ui.close_and_commit();
    }
    g_casino_ui_open.store(false, std::memory_order_release);
}

static void VISE_CALL on_disc_card_event(void* /*user*/, vise_str_view_t /*name*/, vise_str_view_t payload) {
    std::string_view j(payload.data ? payload.data : "", payload.len);
    gta6ui::JVal root;
    gta6ui::JParser p(j);
    if (!p.parse(root) || root.kind != gta6ui::JVal::JOBJ) return;
    bool show = root.get("show") ? root.get("show")->as_bool(true) : true;
    std::lock_guard<std::mutex> lk(g_disc_card.mtx);
    if (!show) {
        g_disc_card.showing = false;
        return;
    }
    g_disc_card.kicker = root.get("kicker") ? root.get("kicker")->as_str("FIRST DISCOVERY") : "FIRST DISCOVERY";
    g_disc_card.title  = root.get("title")  ? root.get("title")->as_str("DISCOVERY") : "DISCOVERY";
    g_disc_card.body   = root.get("body")   ? root.get("body")->as_str("") : "";
    g_disc_card.footer = root.get("footer") ? root.get("footer")->as_str("") : "";
    g_disc_card.input_mode = root.get("input_mode") ? root.get("input_mode")->as_str("kbm") : "kbm";
    g_disc_card.duration_ms = static_cast<uint64_t>(std::clamp(root.get("duration_ms") ? root.get("duration_ms")->as_num(7400.0) : 7400.0, 1500.0, 20000.0));
    g_disc_card.start_ms = GetTickCount64();
    g_disc_card.last_prog_bucket = -1;
    g_disc_card.dirty = true;
    g_disc_card.showing = true;
}

static void VISE_CALL on_lab_reply_event(void* /*user*/, vise_str_view_t /*name*/, vise_str_view_t payload) {
    std::string s(payload.data ? payload.data : "", payload.len);
    std::string req_id;
    json_get_string(s, "req_id", req_id);
    g_lab.deliver_luau_reply(req_id, s);
}

// LW-13: Persist walk-up property purchases from `leonida_safehouses.luau` into Homestead's
// `data/homestead-ledger.tsv` cleanly outside VISE's Luau sandbox (ONLY when Homestead is installed).
static void VISE_CALL on_homestead_ledger_append_event(void* /*user*/, vise_str_view_t /*name*/, vise_str_view_t payload) {
    if (g_runner_root.empty() || !payload.data || payload.len == 0) return;
    std::error_code ec;
    fs::path ledger = g_runner_root / "data" / "homestead-ledger.tsv";
    const bool has_homestead =
        (!g_native_mods_dir.empty() && fs::is_regular_file(g_native_mods_dir / "homestead.dll", ec)) ||
        fs::is_regular_file(ledger, ec);
    if (!has_homestead) return;

    std::string raw(payload.data, payload.len);
    gta6ui::JVal root;
    gta6ui::JParser p(raw);
    if (!p.parse(root) || root.kind != gta6ui::JVal::JOBJ) return;

    auto clean_tsv = [](std::string s, size_t max_len) -> std::string {
        std::string out;
        out.reserve(std::min(s.size(), max_len));
        for (char c : s) {
            if (c == '\t' || c == '\r' || c == '\n') c = ' ';
            if (static_cast<unsigned char>(c) < 0x20u) continue;
            out.push_back(c);
            if (out.size() >= max_len) break;
        }
        return trim(out);
    };
    auto gs_any = [&](std::initializer_list<const char*> keys, const std::string& def = {}) -> std::string {
        for (const char* k : keys) {
            if (const auto* v = root.get(k)) {
                std::string s = v->as_str();
                if (!s.empty()) return s;
            }
        }
        return def;
    };

    std::string id = clean_tsv(gs_any({"id", "home_id", "key"}), 32);
    if (id.empty()) return;
    for (char c : id) {
        if (!std::isalnum(static_cast<unsigned char>(c)) && c != '_' && c != '-') return;
    }
    std::string hname    = clean_tsv(gs_any({"name", "home_name", "item"}, id), 96);
    std::string save_set = clean_tsv(gs_any({"save_set"}, "default"), 32);
    std::string pay_inv  = clean_tsv(gs_any({"paying_inv", "account"}, "BuckMe"), 32);
    std::string ev_kind  = clean_tsv(gs_any({"event", "action"}, "buy"), 24);
    std::string tx       = clean_tsv(gs_any({"transaction", "tx"}, "vf_walkup"), 48);
    int64_t price = 0;
    if (const auto* pv = root.get("price")) price = std::max<int64_t>(0, static_cast<int64_t>(std::llround(pv->as_num(0.0))));
    int64_t ts_ms = static_cast<int64_t>(std::time(nullptr)) * 1000LL;
    if (const auto* tv = root.get("time_ms")) {
        int64_t t = static_cast<int64_t>(std::llround(tv->as_num(0.0)));
        if (t > 0) ts_ms = t;
    }

    static std::mutex s_ledger_mtx;
    std::lock_guard<std::mutex> lk(s_ledger_mtx);
    fs::create_directories(ledger.parent_path(), ec);
    std::ofstream ofs(ledger, std::ios::binary | std::ios::app);
    if (!ofs) return;
    ofs << ts_ms << '\t' << save_set << '\t' << id << '\t' << hname << '\t'
        << price << '\t' << pay_inv << '\t' << ev_kind << '\t' << tx << '\n';
    ofs.flush();
    if (g_host && g_host->log) {
        char buf[220];
        std::snprintf(buf, sizeof(buf),
            "[ViceFix Homestead] Appended ledger entry: id=%s event=%s price=%lld",
            id.c_str(), ev_kind.c_str(), static_cast<long long>(price));
        g_host->log(g_host->ctx, VISE_LOG_INFO, sv(buf));
    }
}

// Fast off-thread Lab RPC handler: runs IMMEDIATELY even while GTA VI is paused (zero deadlock, zero focus steal!)
static std::string handle_lab_fast_request(const std::string& raw_json) {
    gta6ui::JVal root;
    gta6ui::JParser p(raw_json);
    if (!p.parse(root) || root.kind != gta6ui::JVal::JOBJ) return "{\"ok\":false,\"error\":\"bad_json\"}";
    auto gs = [&](const char* k, const std::string& def = {}) -> std::string {
        const auto* v = root.get(k); return v ? v->as_str(def) : def;
    };
    auto gi = [&](const char* k, int def = 0) -> int {
        const auto* v = root.get(k); return v ? static_cast<int>(std::llround(v->as_num(def))) : def;
    };

    std::string cmd = to_lower(gs("cmd"));
    std::string op  = to_lower(gs("op"));

    if (cmd == "ping") {
        HWND hw = find_game_hwnd();
        std::string ov = g_gfx_ui_open.load() ? "settings"
            : (g_ach_ui_open.load() ? "achievements"
            : (g_mods_browser_open.load() ? "mods_browser"
            : (g_saves_ui_open.load() ? "saves"
            : (g_bench_ui_open.load() ? "benchmark"
            : (g_pause_page_open.load() ? "pause_mods" : "none")))));
        std::ostringstream ss;
        ss << "{\"ok\":true,\"pid\":" << GetCurrentProcessId()
           << ",\"has_hwnd\":" << (hw ? "true" : "false")
           << ",\"foreground\":" << ((hw && GetForegroundWindow() == hw) ? "true" : "false")
           << ",\"port_isolation\":" << (is_lab_session() ? "true" : "false")
           << ",\"background_mode\":" << (g_lab.background_mode.load() ? "true" : "false")
           << ",\"muted\":" << (g_lab.audio_muted_applied.load() ? "true" : "false")
           << ",\"overlay\":\"" << ov << "\""
           << ",\"pause_reorders\":" << vicefix_pm::g_st.reorders_done
           << ",\"phone_reorders\":" << vicefix_pm::g_st.phone_reorders_done
           << ",\"discovery_showing\":" << (g_disc_card.showing ? "true" : "false") << "}";
        return ss.str();
    }

    if (cmd == "capture") {
        std::string out_p = gs("path");
        if (out_p.empty()) {
            out_p = (vicefix_lab::lab_config_path().parent_path() / "captures" / "lab_frame.png").string();
        }
        int w = 0, h = 0;
        std::string err;
        bool ok = vicefix_lab::capture_hwnd_png_unfocused(find_game_hwnd(), fs::path(out_p), w, h, err);
        std::ostringstream ss;
        ss << "{\"ok\":" << (ok ? "true" : "false") << ",\"path\":\"" << vicefix_lab::json_esc(out_p)
           << "\",\"w\":" << w << ",\"h\":" << h;
        if (!ok) ss << ",\"error\":\"" << vicefix_lab::json_esc(err) << "\"";
        ss << "}";
        return ss.str();
    }

    if (cmd == "window") {
        HWND hw = find_game_hwnd();
        if (op == "background") {
            g_lab.background_mode.store(true, std::memory_order_release);
            vicefix_lab::park_window_background(hw);
        } else if (op == "normal") {
            g_lab.background_mode.store(false, std::memory_order_release);
        } else if (op == "mute") {
            g_lab.mute_audio.store(true, std::memory_order_release);
            g_lab.audio_muted_applied.store(vicefix_lab::set_process_audio_mute(true), std::memory_order_release);
        } else if (op == "unmute") {
            g_lab.mute_audio.store(false, std::memory_order_release);
            vicefix_lab::set_process_audio_mute(false);
            g_lab.audio_muted_applied.store(false, std::memory_order_release);
        }
        return "{\"ok\":true,\"op\":\"" + vicefix_lab::json_esc(op) + "\"}";
    }

    if (cmd == "title_enter") {
        HWND hw = find_game_hwnd();
        if (hw && IsWindow(hw)) {
            PostMessageW(hw, WM_KEYDOWN, VK_RETURN, 0x001C0001);
            Sleep(55);
            PostMessageW(hw, WM_KEYUP, VK_RETURN, static_cast<LPARAM>(0xC01C0001u));
        }
        g_lab.enqueue_control(joaat_lower("INPUT_FRONTEND_ACCEPT"), 4, 1.0f);
        return "{\"ok\":true,\"cmd\":\"title_enter\"}";
    }

    if (cmd == "pause" && op == "close") {
        bool closed = false;
        if (gui_has(g_gui.pause_close, offsetof(vise_gameui_api_v1, pause_close))) {
            closed = (g_gui.pause_close(g_gui.ctx) == VISE_OK);
        }
        return std::string("{\"ok\":") + (closed ? "true" : "false") + ",\"op\":\"close\"}";
    }

    if (cmd == "pause" && (op == "state" || op.empty())) {
        std::ostringstream ss;
        ss << "{\"ok\":true,\"reorders_done\":" << vicefix_pm::g_st.reorders_done
           << ",\"icons_uploaded\":" << (vicefix_pm::g_st.icons_uploaded.load() ? "true" : "false") << "}";
        return ss.str();
    }

    if (cmd == "discovery") {
        if (op == "hide") {
            std::lock_guard<std::mutex> lk(g_disc_card.mtx);
            g_disc_card.showing = false;
            return "{\"ok\":true,\"showing\":false}";
        } else if (op == "show") {
            std::lock_guard<std::mutex> lk(g_disc_card.mtx);
            g_disc_card.kicker = gs("kicker", "FIRST DISCOVERY");
            g_disc_card.title  = gs("title", "VICEPLUS FEATURE");
            g_disc_card.body   = gs("body", "");
            g_disc_card.footer = gs("footer", "");
            g_disc_card.input_mode = gs("input_mode", "kbm");
            g_disc_card.duration_ms = static_cast<uint64_t>(std::clamp(gi("duration_ms", 7400), 1500, 20000));
            g_disc_card.start_ms = GetTickCount64();
            g_disc_card.last_prog_bucket = -1;
            g_disc_card.dirty = true;
            g_disc_card.showing = true;
            return "{\"ok\":true,\"showing\":true}";
        } else {
            std::lock_guard<std::mutex> lk(g_disc_card.mtx);
            return std::string("{\"ok\":true,\"showing\":") + (g_disc_card.showing ? "true" : "false") +
                   ",\"title\":\"" + vicefix_lab::json_esc(g_disc_card.title) + "\"}";
        }
    }

    if (cmd == "ui") {
        if (op == "close") {
            g_gfx_ui_open.store(false, std::memory_order_release);
            g_ach_ui_open.store(false, std::memory_order_release);
            g_mods_browser_open.store(false, std::memory_order_release);
            g_saves_ui_open.store(false, std::memory_order_release);
            g_bench_ui_open.store(false, std::memory_order_release);
            g_pause_page_open.store(false, std::memory_order_release);
            return "{\"ok\":true,\"closed\":true}";
        } else if (op == "open") {
            std::string scr = to_lower(gs("screen", "settings"));
            int tab = gi("tab", 0);
            // Close others cleanly first so zero overlap
            g_gfx_ui_open.store(false, std::memory_order_release);
            g_ach_ui_open.store(false, std::memory_order_release);
            g_mods_browser_open.store(false, std::memory_order_release);
            g_saves_ui_open.store(false, std::memory_order_release);
            g_bench_ui_open.store(false, std::memory_order_release);
            if (scr == "settings") {
                g_gfx_open_tab_req.store(std::clamp(tab, 0, 4), std::memory_order_release);
                g_gfx_open_requested.store(true, std::memory_order_release);
            } else if (scr == "achievements") {
                auto ports = get_cached_ports(true);
                g_ach.poll_disk(ports, true);
                {
                    std::lock_guard<std::mutex> lk(g_ach_ui.mtx);
                    g_ach_ui.tab = std::clamp(tab, 0, 4); g_ach_ui.sel = 0; g_ach_ui.scroll = 0;
                    g_ach_ui.opened_ms = GetTickCount64();
                }
                g_ach_ui_open.store(true, std::memory_order_release);
            } else if (scr == "mods_browser") {
                g_mods_browser_open_requested.store(true, std::memory_order_release);
                if (tab > 0) {
                    std::lock_guard<std::mutex> lk(g_mods_ui.mtx);
                    g_mods_ui.tab = std::clamp(tab, 0, 5); g_mods_ui.sel = 0; g_mods_ui.scroll = 0;
                }
            } else if (scr == "saves") {
                g_saves_open_requested.store(true, std::memory_order_release);
            } else {
                return "{\"ok\":false,\"error\":\"unknown_screen\"}";
            }
            return "{\"ok\":true,\"screen\":\"" + vicefix_lab::json_esc(scr) + "\",\"tab\":" + std::to_string(tab) + "}";
        } else if (op == "tab") {
            int tab = gi("tab", 0);
            if (g_gfx_ui_open.load()) {
                std::lock_guard<std::mutex> lk(g_gfx_ui.mtx);
                g_gfx_ui.tab = std::clamp(tab, 0, 4); g_gfx_ui.sel = 0; g_gfx_ui.scroll = 0;
            } else if (g_ach_ui_open.load()) {
                std::lock_guard<std::mutex> lk(g_ach_ui.mtx);
                g_ach_ui.tab = std::clamp(tab, 0, 4); g_ach_ui.sel = 0; g_ach_ui.scroll = 0;
            } else if (g_mods_browser_open.load()) {
                std::lock_guard<std::mutex> lk(g_mods_ui.mtx);
                g_mods_ui.tab = std::clamp(tab, 0, 5); g_mods_ui.sel = 0; g_mods_ui.scroll = 0;
            }
            return "{\"ok\":true,\"tab\":" + std::to_string(tab) + "}";
        } else if (op == "select") {
            int row = std::max(0, gi("row", 0));
            if (g_gfx_ui_open.load()) {
                std::lock_guard<std::mutex> lk(g_gfx_ui.mtx);
                g_gfx_ui.sel = row;
            } else if (g_ach_ui_open.load()) {
                std::lock_guard<std::mutex> lk(g_ach_ui.mtx);
                g_ach_ui.sel = row;
            } else if (g_mods_browser_open.load()) {
                std::lock_guard<std::mutex> lk(g_mods_ui.mtx);
                g_mods_ui.sel = row;
            }
            return "{\"ok\":true,\"row\":" + std::to_string(row) + "}";
        } else { // state
            std::ostringstream ss;
            int tab = 0, sel = 0;
            std::string scr = "none";
            if (g_gfx_ui_open.load()) { std::lock_guard<std::mutex> lk(g_gfx_ui.mtx); scr = "settings"; tab = g_gfx_ui.tab; sel = g_gfx_ui.sel; }
            else if (g_ach_ui_open.load()) { std::lock_guard<std::mutex> lk(g_ach_ui.mtx); scr = "achievements"; tab = g_ach_ui.tab; sel = g_ach_ui.sel; }
            else if (g_mods_browser_open.load()) { std::lock_guard<std::mutex> lk(g_mods_ui.mtx); scr = "mods_browser"; tab = g_mods_ui.tab; sel = g_mods_ui.sel; }
            else if (g_saves_ui_open.load()) { scr = "saves"; }
            ss << "{\"ok\":true,\"screen\":\"" << scr << "\",\"tab\":" << tab << ",\"sel\":" << sel << "}";
            return ss.str();
        }
    }

    if (cmd == "world") {
        if (!g_host || !g_host->emit_event) return "{\"ok\":false,\"error\":\"no_event_bus\"}";
        static std::atomic<uint64_t> s_seq{1};
        std::string req_id = "lab_" + std::to_string(s_seq.fetch_add(1, std::memory_order_relaxed));
        // Inject req_id into raw_json object cleanly
        std::string fwd = raw_json;
        size_t pos = fwd.find('{');
        if (pos != std::string::npos) {
            fwd.insert(pos + 1, "\"req_id\":\"" + req_id + "\",");
        }
        int timeout_ms = std::clamp(gi("timeout_ms", 5000), 300, 15000);
        return g_lab.wait_for_luau_reply(req_id, timeout_ms, [&]() {
            g_host->emit_event(g_host->ctx, sv("vicefix:lab_action"), sv(fwd), VISE_EVENT_EMIT_DEFERRED);
        });
    }

    // Defer script-thread-only commands (`phone`, `pause.open`, `control`, `focus`) to `tick_vicefix_lab()`!
    return {};
}

static void VISE_CALL on_bench_cmd_event(void* /*user*/, vise_str_view_t /*name*/, vise_str_view_t payload) {
    std::string_view j(payload.data ? payload.data : "", payload.len);
    std::string op;
    if (!json_get_string(j, "op", op)) return;
    if (op == "start") {
        g_bench.start();
    } else if (op == "pass") {
        std::string ps, nm, sub;
        json_get_string(j, "pass", ps);
        json_get_string(j, "name", nm);
        json_get_string(j, "subtitle", sub);
        g_bench.set_pass(std::atoi(ps.c_str()), nm, sub);
    } else if (op == "cancel") {
        g_bench.cancel();
    } else if (op == "stop") {
        int cw = 1920, ch = 1080;
        get_client_dims(cw, ch);
        std::string port_name = g_runner_root.empty() ? "GTA VI PC" : vicefix_gfx::nice_port_name(g_runner_root.filename().string());
        std::string gpu_name  = vicefix_gfx::detect_gpu_name_short();
        auto sum = g_bench.finish_and_save(g_data_dir, cw, ch, port_name, gpu_name, build_active_gfx_brief());
        if (sum.valid) {
            g_ach.unlock_milestone(107); // ViceFix milestone: "Benchmarked"
            open_bench_infographic(0, false);
        }
        if (g_host && g_host->emit_event) {
            std::string js = vicefix_bench::Profiler::to_json(sum);
            g_host->emit_event(g_host->ctx, sv("vicefix:bench_result"), sv(js), VISE_EVENT_EMIT_NONE);
        }
    }
}

static void VISE_CALL on_cmd_event(void* /*user*/, vise_str_view_t /*name*/, vise_str_view_t payload) {
    std::string_view j(payload.data ? payload.data : "", payload.len);
    std::string op;
    if (!json_get_string(j, "op", op)) op = "refresh";

    if (op == "mouse") {
        std::string act; json_get_string(j, "active", act);
        bool on = str_to_bool(act, false);
        g_mouse_active.store(on, std::memory_order_release);
        if (!on) { g_wheel_accum.store(0, std::memory_order_relaxed); g_last_mx = -1; g_last_my = -1; }
        return;
    }
    if (op == "pause_close") {
        close_pause_mods_page();
        if (gui_has(g_gui.pause_close, offsetof(vise_gameui_api_v1, pause_close))) g_gui.pause_close(g_gui.ctx);
        return;
    }
    if (op == "open_ach") {
        auto ports = get_cached_ports(true);
        g_ach.poll_disk(ports, true);
        {
            std::lock_guard<std::mutex> lk(g_ach_ui.mtx);
            g_ach_ui.tab = 0; g_ach_ui.sel = 0; g_ach_ui.scroll = 0;
            g_ach_ui.opened_ms = GetTickCount64();
            g_ach_ui.prev_ok = true; g_ach_ui.prev_bk = true;
        }
        g_ach_ui_open.store(true, std::memory_order_release);
        return;
    }
    if (op == "open_mods_browser") {
        g_mods_browser_open_requested.store(true, std::memory_order_release);
        return;
    }
    if (op == "open_saves") {
        g_saves_open_requested.store(true, std::memory_order_release);
        return;
    }
    if (op == "open_settings") {
        std::string ts; json_get_string(j, "tab", ts);
        g_gfx_open_tab_req.store(std::clamp(std::atoi(ts.c_str()), 0, 4), std::memory_order_release);
        g_gfx_open_requested.store(true, std::memory_order_release);
        return;
    }
    if (op == "prompt_snapshot") {
        if (gui_has(g_gui.prompt_stack_snapshot, offsetof(vise_gameui_api_v1, prompt_stack_snapshot))) {
            vise_gameui_prompt_stack_v1 ps{}; ps.size = sizeof(ps);
            if (g_gui.prompt_stack_snapshot(g_gui.ctx, 500, &ps) == VISE_OK && g_host && g_host->log) {
                std::ostringstream ss;
                ss << "[FocusDiag] winner=" << (g_focus.active_id.empty() ? "none" : g_focus.active_id)
                   << " custom_prompts=" << g_focus.prompts.size()
                   << " blocked_pets=" << g_focus.blocked_pets.size()
                   << " engine_prompts=" << ps.count << " hashes=[";
                for (uint32_t i = 0; i < ps.count; ++i) {
                    char hb[16]; std::snprintf(hb, sizeof(hb), "%s0x%08X", i ? "," : "", ps.hashes[i]);
                    ss << hb;
                }
                ss << "]";
                g_host->log(g_host->ctx, VISE_LOG_INFO, sv(ss.str()));
            }
        }
        return;
    }
    if (op == "native_speech") {
        std::string s_id, s_lo, s_hi, s_ctxs;
        json_get_string(j, "req_id", s_id); json_get_string(j, "lo", s_lo);
        json_get_string(j, "hi", s_hi); json_get_string(j, "ctxs", s_ctxs);
        uint32_t req_id = static_cast<uint32_t>(std::strtoul(s_id.c_str(), nullptr, 10));
        uint64_t lo = std::strtoull(s_lo.c_str(), nullptr, 16);
        uint64_t hi = std::strtoull(s_hi.c_str(), nullptr, 16);
        std::vector<uint32_t> ctxs;
        std::istringstream css(s_ctxs); std::string tok;
        while (std::getline(css, tok, ',')) {
            std::string t = trim(tok);
            if (!t.empty()) { uint32_t h = static_cast<uint32_t>(std::strtoul(t.c_str(), nullptr, 16)); if (h != 0) ctxs.push_back(h); }
        }
        if ((lo == 0 && hi == 0) || ctxs.empty()) { emit_speech_result(req_id, false, 0); return; }
        std::lock_guard<std::mutex> lk(g_speech_mtx);
        g_speech_job = { true, req_id, lo, hi, std::move(ctxs), 0, 0, 0 };
        return;
    }

    std::string msg;
    if (op == "refresh") msg = "Synced";
    else if (op == "set_config") {
        std::string sec, key, val;
        json_get_string(j, "section", sec); json_get_string(j, "key", key); json_get_string(j, "value", val);
        msg = apply_set_config(sec, key, val);
        sync_native_settings_page_values();
    } else if (op == "toggle_mod") {
        std::string kind, file, en;
        json_get_string(j, "kind", kind); json_get_string(j, "file", file); json_get_string(j, "enable", en);
        msg = apply_toggle_mod(kind, file, str_to_bool(en, true));
    } else if (op == "launch_desktop") msg = launch_desktop_manager();
    else msg = "Unknown command";
    emit_state(msg);
}

static bool dir_looks_like_native_dll_mods(const fs::path& dir) {
    std::error_code ec;
    if (!fs::is_directory(dir, ec)) return false;
    if (fs::is_directory(dir / "common", ec) || fs::is_directory(dir / "stream", ec)) return false;
    for (const auto& e : fs::directory_iterator(dir, ec)) {
        if (e.is_regular_file(ec)) {
            std::string lo = to_lower(e.path().extension().string());
            if (lo == ".dll" || lo == ".so") return true;
        }
    }
    return fs::is_directory(dir / ".disabled", ec);
}

static void resolve_dirs() {
    std::error_code ec;
    wchar_t buf[1024]{};
    if (GetModuleFileNameW(g_module, buf, 1024) == 0) return;
    g_plugins_dir = fs::path(buf).parent_path();
    g_vise_root = g_plugins_dir.parent_path();

    wchar_t env_root[1024]{};
    DWORD en = GetEnvironmentVariableW(L"VISE_ROOT_DIR", env_root, 1024);
    if (en > 0 && en < 1024 && fs::is_directory(fs::path(env_root), ec)) g_vise_root = fs::path(env_root);

    g_scripts_dir = g_vise_root / "scripts";
    auto vini = parse_flat_ini(g_vise_root / "vise.ini");
    auto sit = vini.find("scripts_dir");
    if (sit != vini.end() && !sit->second.empty()) {
        fs::path sp(sit->second);
        g_scripts_dir = sp.is_absolute() ? sp : (g_vise_root / sp);
    }
    g_data_dir = g_scripts_dir / ".data";
    g_packages_dir = g_vise_root / "packages";

    fs::path parent = g_vise_root.parent_path();
    if (dir_looks_like_native_dll_mods(parent / "mods")) { g_runner_root = parent; g_native_mods_dir = parent / "mods"; }
    else if (dir_looks_like_native_dll_mods(g_vise_root / "mods")) { g_runner_root = g_vise_root; g_native_mods_dir = g_vise_root / "mods"; }
    else g_runner_root = parent.empty() ? g_vise_root : parent;

    std::vector<fs::path> data_roots;
    wchar_t larp_data[1024]{};
    if (GetEnvironmentVariableW(L"LARP_DATA_DIR", larp_data, 1024) > 0) data_roots.push_back(fs::path(larp_data));
    if (!g_runner_root.empty()) data_roots.push_back(g_runner_root / "data");
    data_roots.push_back(g_vise_root / "data");
    for (const auto& dr : data_roots) {
        if (!fs::is_directory(dr, ec)) continue;
        for (const auto& e : fs::directory_iterator(dr, ec)) {
            if (!e.is_directory(ec)) continue;
            fs::path cand = e.path() / "settings.ini";
            if (fs::is_regular_file(cand, ec)) { g_settings_ini = cand; g_title_data_dir = e.path(); break; }
        }
        if (!g_settings_ini.empty()) break;
    }
    if (g_title_data_dir.empty() && !g_runner_root.empty()) {
        fs::path cand_td = g_runner_root / "data" / "7952987A";
        if (fs::is_directory(cand_td, ec)) g_title_data_dir = cand_td;
    }
    if (g_settings_ini.empty() && !g_title_data_dir.empty()) {
        g_settings_ini = g_title_data_dir / "settings.ini";
    }
    for (const auto& tcand : { g_vise_root / "settings-template.ini", g_runner_root / "bin" / "settings-template.ini" }) {
        if (fs::is_regular_file(tcand, ec)) { g_settings_template_ini = tcand; break; }
    }
}

static void resolve_xinput() {
    HMODULE xm = GetModuleHandleW(L"xinput1_4.dll");
    if (!xm) xm = LoadLibraryW(L"xinput9_1_0.dll");
    if (xm) g_xinput_get_state = reinterpret_cast<pfn_XInputGetState>(GetProcAddress(xm, "XInputGetState"));
}

BOOL WINAPI DllMain(HINSTANCE hinst, DWORD reason, LPVOID) {
    if (reason == DLL_PROCESS_ATTACH) { g_module = hinst; DisableThreadLibraryCalls(hinst); }
    return TRUE;
}

VISE_PLUGIN_ENTRY(const vise_host_api_v1* host, vise_plugin_info_v1* info) {
    if (!host || !info || host->abi_major != 1 || host->abi_minor < 3) return VISE_ERR_ABI_MISMATCH;
    g_host = host;
    resolve_dirs();
    resolve_xinput();
    g_pui.comp.set_scripts_dir(g_scripts_dir);
    vicefix_i18n::set_pack_dir(g_plugins_dir / "i18n");
    {
        auto mb = parse_flat_ini(g_plugins_dir / "mod_manager_bridge.ini");
        auto it = mb.find("disable_idle_cam");
        g_disable_idle_cam.store(it != mb.end() ? str_to_bool(it->second, true) : true, std::memory_order_relaxed);
        auto it_uw = mb.find("loading_screen_fix");
        bool uw_on = (it_uw != mb.end()) ? str_to_bool(it_uw->second, true) : true;
        g_loading_screen_fix.store(uw_on, std::memory_order_relaxed);

        // UI-18: Read all 4 ViceFix Hub mod_manager_bridge.ini keys!
        if (auto it_go = mb.find("glyph_override"); it_go != mb.end() && !it_go->second.empty()) {
            g_glyph_override_ini = to_lower(it_go->second);
        }
        bool ppi_cal_on = true;
        if (auto it_pm = mb.find("desktop_mouse_calibration"); it_pm != mb.end()) {
            ppi_cal_on = str_to_bool(it_pm->second, true);
        }
        if (auto it_si = mb.find("skip_intro"); it_si != mb.end()) {
            g_skip_intro_enabled.store(str_to_bool(it_si->second, false), std::memory_order_relaxed);
        }
        if (auto it_lg = mb.find("language"); it_lg != mb.end() && !it_lg->second.empty()) {
            vicefix_i18n::set_override_code(it_lg->second);
        }

        uintptr_t base = 0;
        if (is_build_1021(base)) {
            std::string uw_status;
            vicefix_uw::install_1021(base, uw_on, uw_status);
            bool pm_ok = vicefix_pm::install(host, static_cast<uint64_t>(base));
            if (host->log) {
                std::string m = "[ModManagerBridge] Ultrawide fix: " + uw_status +
                                " | Pause Menu reorder & custom icons: " + (pm_ok ? "active" : "skipped");
                host->log(host->ctx, VISE_LOG_INFO, sv(m));
            }
        }

        // Load saved 10-run benchmark history & ensure DLSS 5 FP16 model is staged if available locally
        g_bench.load_history(g_data_dir);
        {
            std::string gpu = vicefix_gfx::detect_gpu_name_short();
            std::string d5_st;
            vicefix_gfx::ensure_dlss5_model_installed(g_runner_root, !vicefix_gfx::is_rtx_50_gpu(gpu), d5_st);
            if (host->log) {
                std::string dm = "[ModManagerBridge] GPU: " + gpu + " | DLSS 5 Neural Rendering: " + d5_st;
                host->log(host->ctx, VISE_LOG_INFO, sv(dm));
            }
        }

        // Initialize Achievements & Multi-Port Save Manager state
        auto ports = get_cached_ports(true);
        g_ach.vicefix_ach_file = g_data_dir / "vicefix_achievements.json";
        if (auto it_ov = mb.find("override_port_toasts"); it_ov != mb.end())
            g_ach.override_port_toasts = str_to_bool(it_ov->second, true);
        if (auto it_xs = mb.find("cross_port_sync"); it_xs != mb.end())
            g_ach.cross_port_sync = str_to_bool(it_xs->second, true);
        if (auto it_ss = mb.find("show_secrets"); it_ss != mb.end())
            g_ach.show_secrets = str_to_bool(it_ss->second, false);
        g_ach.apply_port_toast_override_all(ports, g_runner_root);
        g_ach.poll_disk(ports, true);

        g_saves.load_from_ini(mb, ports);
        if (is_lab_session()) {
            g_saves.auto_sync = false;
            g_saves.enabled_targets.clear();
            if (host->log) host->log(host->ctx, VISE_LOG_INFO, sv("[ViceFix SaveManager] Lab isolation enabled, cross-port writes disabled."));
        }
        if (!g_title_data_dir.empty()) {
            g_saves.baseline_sig = vicefix_saves::compute_saves_signature(g_title_data_dir);
        }
        g_mod_installer.init(g_plugins_dir, g_vise_root, g_runner_root, g_scripts_dir, g_data_dir, g_native_mods_dir);

        // Item 7 / UI-37: Online / GTA Online / Official SixM Compatibility Coordinator
        g_compat.set_active_port_settings_paths(g_settings_ini, g_settings_template_ini);
        if (auto it_cm = mb.find("compat_mode"); it_cm != mb.end())
            g_compat.preference.store(std::clamp(std::atoi(it_cm->second.c_str()), 0, 3), std::memory_order_relaxed);
        if (auto it_od = mb.find("online_default_settings"); it_od != mb.end())
            g_compat.online_use_default_settings.store(str_to_bool(it_od->second, true), std::memory_order_relaxed);
        g_compat.update(false);

        // UI-23 & UI-25: Load persisted Controls & Audio settings and install live XInput IAT hook
        {
            std::lock_guard<std::mutex> glk(g_gfx_ui.mtx);
            g_gfx_ui.ctrl = vicefix_ctrl::load_controls(g_runner_root);
            g_gfx_ui.audio = vicefix_audio::load_audio();
            vicefix_ctrl::update_live_controls(g_gfx_ui.ctrl);
        }
        // UI-23: Skip installing XInput IAT hook when running under scripted/virtual gamepad Lab mode
        // so virtual input drivers are never intercepted; otherwise install live XInput remap/deadzone hook!
        if (!g_lab.background_mode.load(std::memory_order_acquire) && GetEnvironmentVariableW(L"LARP_INPUT_SCRIPT", nullptr, 0) == 0) {
            vicefix_ctrl::install_xinput_hook();
        }

        // Items 3, 10 & 26: First-Install Port Settings Mirroring + Desktop PPI Calibration + Audio Master Volume
        if (!g_compat.is_online_safe()) {
            vicefix_gfx::PortInfo cur_pi;
            cur_pi.id = g_runner_root.empty() ? "larp-more-better" : g_runner_root.filename().string();
            cur_pi.display_name = vicefix_gfx::nice_port_name(cur_pi.id);
            cur_pi.root_dir = g_runner_root;
            cur_pi.title_data_dir = g_title_data_dir;
            cur_pi.settings_ini = g_settings_ini;
            cur_pi.template_ini = g_settings_template_ini;
            cur_pi.is_current = true;
            cur_pi.has_settings = !g_settings_ini.empty();
            for (const auto& p : ports) if (p.is_current) { cur_pi = p; break; }
            std::string b_status = vicefix_gfx::sync_first_install_or_propagate_baseline(cur_pi);
            if (ppi_cal_on) vicefix_ctrl::apply_first_install_ppi_calibration(g_runner_root, find_game_hwnd());
            vicefix_ctrl::ensure_global_esc_back_bindings(g_runner_root);
            auto aud = vicefix_audio::load_audio();
            if (aud.vol_master < 100) vicefix_audio::apply_process_master_volume(aud.vol_master);
            if (host->log) {
                std::string bm = "[ViceFix] Baseline sync: " + b_status +
                                 " | Compat: " + vicefix_compat::mode_token(g_compat.current());
                host->log(host->ctx, VISE_LOG_INFO, sv(bm));
            }
        }

        // Item 9: Non-blocking GitHub Releases Auto-Updater (AC-Tech-Pro/ViceFix, opt-out supported)
        bool auto_upd = true;
        if (auto it_au = mb.find("auto_update"); it_au != mb.end()) auto_upd = str_to_bool(it_au->second, true);
        g_updater.init(g_vise_root, auto_upd, g_compat.is_online_safe());
        g_updater.start_async_check(false);
    }

    info->size = sizeof(vise_plugin_info_v1);
    info->abi_major = 1;
    info->abi_minor = (host->abi_minor >= 11) ? 11 : ((host->abi_minor >= 10) ? 10 : ((host->abi_minor >= 9) ? 9 : ((host->abi_minor >= 5) ? 5 : 3)));
    info->name = sv("ModManagerBridge");
    info->version = sv("4.0.0");
    info->author = sv("AC Tech / VicePlus");

    if (host->subscribe_event) {
        host->subscribe_event(host->ctx, sv("modmgr:cmd"), on_cmd_event, nullptr, &g_sub_cmd);
        host->subscribe_event(host->ctx, sv("leonida_ui:render"), on_ui_render_event, nullptr, &g_sub_ui_render);
        host->subscribe_event(host->ctx, sv("leonida_ui:close"), on_ui_close_event, nullptr, &g_sub_ui_close);
        host->subscribe_event(host->ctx, sv("leonida_focus:reg"), on_focus_reg_event, nullptr, &g_sub_focus_reg);
        host->subscribe_event(host->ctx, sv("leonida_focus:unreg"), on_focus_unreg_event, nullptr, &g_sub_focus_unreg);
        host->subscribe_event(host->ctx, sv("leonida_focus:suppress"), on_focus_suppress_event, nullptr, &g_sub_focus_suppress);
        host->subscribe_event(host->ctx, sv("modmgr:ui_lock"), on_ui_lock_event, nullptr, &g_sub_ui_lock);
        host->subscribe_event(host->ctx, sv("vicefix:ach_unlock"), on_ach_unlock_event, nullptr, &g_sub_ach_unlock);
        host->subscribe_event(host->ctx, sv("vicefix:bench_cmd"), on_bench_cmd_event, nullptr, &g_sub_bench_cmd);
        host->subscribe_event(host->ctx, sv("vicefix:casino_open"), on_casino_open_event, nullptr, &g_sub_casino_open);
        host->subscribe_event(host->ctx, sv("vicefix:casino_close"), on_casino_close_event, nullptr, &g_sub_casino_close);
        host->subscribe_event(host->ctx, sv("vicefix:discovery_card"), on_disc_card_event, nullptr, &g_sub_disc_card);
        host->subscribe_event(host->ctx, sv("vicefix:lab_reply"), on_lab_reply_event, nullptr, &g_sub_lab_reply);
        host->subscribe_event(host->ctx, sv("vicefix:homestead_ledger_append"), on_homestead_ledger_append_event, nullptr, &g_sub_homestead_ledger);
    }
    if (g_lab.check_and_start(handle_lab_fast_request) && host->log) {
        host->log(host->ctx, VISE_LOG_INFO,
            sv("[ViceFix Lab] Zero-focus background automation pipe active on \\\\.\\pipe\\ViceFixLab"));
    }
    if (host->register_tick) host->register_tick(host->ctx, on_bridge_tick, nullptr, &g_tick_handle);
    if (host->abi_minor >= 4 && host->register_hud) host->register_hud(host->ctx, on_pause_hud_draw, nullptr, &g_hud_handle);

    if (host->abi_minor >= 5 && host->register_pause_entry) {
        int32_t has_pause = 0;
        if (!host->query_capability ||
            (host->query_capability(host->ctx, sv("pause_menu"), &has_pause) == VISE_OK && has_pause)) {
            auto reg_entry = [&](const char* lbl, vise_pause_select_fn sel_fn, vise_pause_command_fn cmd_fn,
                                 uint32_t icon_kind, uint32_t icon_idx, vise_handle_t* out_h) {
                vise_pause_entry_desc_v1 desc{};
                desc.size = (host->abi_minor >= 9) ? VISE_PAUSE_ENTRY_DESC_ICON_SIZE : VISE_PAUSE_ENTRY_DESC_V15_SIZE;
                desc.flags = VISE_PAUSE_ENTRY_FLAG_TOP_LEVEL;
                desc.label = sv(lbl);
                desc.on_select = sel_fn;
                desc.on_command = cmd_fn;
                desc.user = nullptr;
                desc.icon_kind = icon_kind;
                desc.icon_index = icon_idx;
                desc.icon_key = 0;
                host->register_pause_entry(host->ctx, &desc, out_h);
            };
            // Register strictly 2 top-level Pause entries (`Mods` and `Achievements`) in exact order.
            // `vicefix_pm` automatically swaps their icons to crisp 64x64 Rockstar-style icons and arranges
            // the Pause Menu to: Map, Game, Store, Photo Studio, Mods, Settings, Achievements, Help, Quit Game!
            // Display & Graphics live natively inside Stock `Settings` (no extra top-level Graphics item!).
            reg_entry(vicefix_i18n::tr(vicefix_i18n::Key::PauseMods),         on_pause_mods_select, on_pause_mods_command, VISE_PAUSE_ICON_DEFAULT, 0u, &g_pause_entry);
            reg_entry(vicefix_i18n::tr(vicefix_i18n::Key::PauseAchievements), on_pause_ach_select,  on_pause_ach_command,  VISE_PAUSE_ICON_DEFAULT, 0u, &g_pause_ach_entry);
        }
    }
    start_bg_maintenance_thread();
    if (host->log) {
        host->log(host->ctx, VISE_LOG_INFO, sv("[ModManagerBridge] v4.0.0 ready (12-Language Native Expansion | Pause Order + Icons | Phone Settings-Last | Unified Settings & Save Manager | Stats Achievements + Benchmark)"));
    }
    return VISE_OK;
}

VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1* host) {
    g_mouse_active.store(false, std::memory_order_release);
    g_pause_page_open.store(false, std::memory_order_release);
    g_ach_ui_open.store(false, std::memory_order_release);
    g_bench_ui_open.store(false, std::memory_order_release);
    g_gfx_ui_open.store(false, std::memory_order_release);
    g_saves_ui_open.store(false, std::memory_order_release);
    g_mods_browser_open.store(false, std::memory_order_release);
    g_casino_ui_open.store(false, std::memory_order_release);
    {
        std::lock_guard<std::mutex> clk(g_casino_mtx);
        g_casino_ui.shutdown();
    }
    g_lab.stop();
    if (g_phone_settings_clone_id != 0u && gui_has(g_gui.phone_app_remove, offsetof(vise_gameui_api_v1, phone_app_remove))) {
        vicefix_pm::ScopedPhoneGridRestore restore_guard;
        g_gui.phone_app_remove(g_gui.ctx, g_phone_settings_clone_id);
        restore_guard.discard();
        g_phone_settings_clone_id = 0u;
    }
    stop_bg_maintenance_thread();
    g_bench.cancel();
    vicefix_ctrl::shutdown_xinput_hook();
    vicefix_pm::shutdown(host);
    vicefix_uw::shutdown();
    g_updater.launch_staged_applier_on_exit();
    destroy_all_native_settings_pages();
    remove_mouse_hook();
    stop_menu_worker();
    g_pui.comp.shutdown();
    if (host) {
        if (host->unregister_hud && vise_handle_valid(g_hud_handle)) { host->unregister_hud(host->ctx, g_hud_handle); g_hud_handle = {0, 0}; }
        if (host->unregister_pause_entry) {
            auto unreg_p = [&](vise_handle_t& h) { if (vise_handle_valid(h)) { host->unregister_pause_entry(host->ctx, h); h = {0, 0}; } };
            unreg_p(g_pause_entry); unreg_p(g_pause_gfx_entry); unreg_p(g_pause_ach_entry); unreg_p(g_pause_saves_entry);
        }
        if (host->unregister_tick && vise_handle_valid(g_tick_handle)) { host->unregister_tick(host->ctx, g_tick_handle); g_tick_handle = {0, 0}; }
        if (host->unsubscribe_event) {
            auto unsub = [&](vise_handle_t& h) { if (vise_handle_valid(h)) { host->unsubscribe_event(host->ctx, h); h = {0, 0}; } };
            unsub(g_sub_cmd); unsub(g_sub_ui_render); unsub(g_sub_ui_close);
            unsub(g_sub_focus_reg); unsub(g_sub_focus_unreg); unsub(g_sub_focus_suppress); unsub(g_sub_ui_lock);
            unsub(g_sub_ach_unlock); unsub(g_sub_bench_cmd);
            unsub(g_sub_casino_open); unsub(g_sub_casino_close);
            unsub(g_sub_disc_card); unsub(g_sub_lab_reply); unsub(g_sub_homestead_ledger);
        }
    }
    g_host = nullptr;
}
