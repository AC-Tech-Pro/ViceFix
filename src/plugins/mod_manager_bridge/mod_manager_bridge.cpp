// Mod Manager Bridge v5.0 (mod_manager_bridge.asi)
// Cross-port VISE ABI 1.3..1.11 native plugin providing:
//   1. Portable mod discovery (Native DLLs, VISE plugins, Luau scripts) & live INI/JSON config sync
//   2. Native GTA VI In-Game Ambient Speech Engine (1.0.2.1 verified + cross-port fallback)
//   3. Real-time Win32 Mouse + Scroll Wheel telemetry (`modmgr:mouse`) for all Luau menus
//   4. 100% Native GTA VI Engine Settings Page for `Pause > Mods` (VISE 1.2.0 `settings_page_*`, ABI 1.11)
//      with 3 crisp, debloated tabs (`INSTALLED MODS`, `GAMEPLAY`, `WORLD & LIFE`) & live polling!
//   5. Live `scaleform_platform_xbsx.rpf` (`input_icons.gfx`) Button Extractor -> genuine GTA VI Xbox
//      button sprites rendered inside our 16:9-safe Direct2D TxdStore compositor (`gta6_native_compositor.hpp`)!
//   6. Centralized Native GTA VI Focus-On-NPC & Pet Prompt Coordinator (`leonida_focus:*`) + permanent Idle Cam fix!

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <shellapi.h>
#include <xinput.h>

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

namespace fs = std::filesystem;

static HMODULE g_module = nullptr;
static const vise_host_api_v1* g_host = nullptr;
static vise_handle_t g_sub_cmd{0, 0};
static vise_handle_t g_sub_ui_render{0, 0};
static vise_handle_t g_sub_ui_close{0, 0};
static vise_handle_t g_sub_focus_reg{0, 0};
static vise_handle_t g_sub_focus_unreg{0, 0};
static vise_handle_t g_sub_focus_suppress{0, 0};
static vise_handle_t g_tick_handle{0, 0};
static vise_handle_t g_hud_handle{0, 0};
static vise_handle_t g_pause_entry{0, 0};

static std::atomic<bool> g_pause_page_open{false};
static std::atomic<bool> g_mouse_active{false};
static std::atomic<int> g_wheel_accum{0};
static std::atomic<uint64_t> g_pause_open_ms{0};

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
static fs::path g_settings_ini;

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

static std::atomic<bool> g_disable_idle_cam{true};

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
    if (code == HC_ACTION && wparam == PM_REMOVE &&
        (g_mouse_active.load(std::memory_order_relaxed) || g_pause_page_open.load(std::memory_order_relaxed))) {
        const MSG* msg = reinterpret_cast<const MSG*>(lparam);
        if (msg && msg->message == WM_MOUSEWHEEL) {
            short delta = GET_WHEEL_DELTA_WPARAM(msg->wParam);
            if (delta != 0) g_wheel_accum.fetch_add(delta / WHEEL_DELTA, std::memory_order_relaxed);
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
    bool is_animal = false;       // true for pets
    bool keep_native_pet = false; // true for domestic dogs/cats -> reserve INPUT_CONTEXT_A for native "Pet"!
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

static void tick_focus_coordinator() {
    if (!g_host || !g_host->invoke_native) return;

    bool suppressed = g_pause_page_open.load(std::memory_order_acquire) || g_menu.open;
    std::vector<FocusTargetSpec> snap;
    {
        std::lock_guard<std::mutex> lk(g_focus.mtx);
        if (!suppressed) {
            for (const auto& kv : g_focus.suppressors) { if (kv.second) { suppressed = true; break; } }
        }
        if (!suppressed) {
            snap.reserve(g_focus.targets.size());
            for (const auto& kv : g_focus.targets) snap.push_back(kv.second);
        }
    }

    uint64_t now_ms = GetTickCount64();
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
    if (!pad_lt && !kbm_rmb && !lock_ctrl && !nat_focus) {
        if (!g_focus.prompts.empty()) focus_hide_all_prompts();
        return;
    }

    // Don't hijack aiming a drawn firearm unless engine itself entered interactive focus
    if (!nat_focus) {
        vise_native_ctx_v1 cw{}; cw.size = sizeof(cw); cw.arg_count = 3; cw.args[0] = me_lo; cw.args[1] = me_hi; cw.args[2] = 0;
        if (g_host->invoke_native(g_host->ctx, H_GET_CUR_WEAP_ENT, &cw) == VISE_OK && cw.return_count >= 2 &&
            native_ent_exists(cw.returns[0], cw.returns[1])) {
            if (!g_focus.prompts.empty()) focus_hide_all_prompts();
            return;
        }
    }

    float px = 0, py = 0, pz = 0;
    if (!native_ent_coords(me_lo, me_hi, px, py, pz)) {
        if (!g_focus.prompts.empty()) focus_hide_all_prompts();
        return;
    }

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
            if (t.ent_lo == nh.lo && t.ent_hi == nh.hi && native_ent_exists(t.ent_lo, t.ent_hi)) {
                float ex = 0, ey = 0, ez = 0;
                if (native_ent_coords(t.ent_lo, t.ent_hi, ex, ey, ez)) {
                    float d = std::sqrt((ex - px)*(ex - px) + (ey - py)*(ey - py) + (ez - pz)*(ez - pz));
                    if (d <= t.max_dist) { winner = &t; break; }
                }
            }
        }
        if (winner) break;
    }

    // Priority 4: Tight camera look-cone fallback (if engine didn't populate focus target yet)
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
                if (!native_ent_exists(t.ent_lo, t.ent_hi)) continue;
                float ex = 0, ey = 0, ez = 0;
                if (!native_ent_coords(t.ent_lo, t.ent_hi, ex, ey, ez)) continue;
                float pdist = std::sqrt((ex - px)*(ex - px) + (ey - py)*(ey - py) + (ez - pz)*(ez - pz));
                if (pdist > t.max_dist) continue;
                float z_off = t.is_animal ? 0.25f : 0.50f;
                float dx = ex - cx, dy = ey - cy, dz = (ez + z_off) - cz;
                float clen = std::sqrt(dx*dx + dy*dy + dz*dz);
                if (clen > 0.25f) {
                    float dot = (dx*fx + dy*fy + dz*fz) / clen;
                    float score = dot - (pdist / std::max(1.0f, t.max_dist)) * 0.04f + (t.is_animal ? 0.0f : 0.015f);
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

    // Natural eye contact while focused
    {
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
        if (vise::swf::render_icon(movie, ename, 56.0 / 1280.0, 2, ib, err) && ib.w > 2 && ib.h > 2 && !ib.rgba.empty()) {
            parsed[b.key] = {static_cast<uint32_t>(ib.w), static_cast<uint32_t>(ib.h), std::move(ib.rgba)};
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

static void poll_native_settings_page(); // forward declaration

static void VISE_CALL on_bridge_tick(void* /*user*/, double /*dt*/) {
    if (!g_host) return;
    xbsx_icons::tick_extract_once();
    poll_native_settings_page();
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
        return {"Leonida Safehouses", "Real Estate", "Guarantees persistent garage parking, working bed rest & kitchen food/drinks at all 18 bought Homestead homes.", "Visit your owned homes' parking spots, beds & kitchens.", "world", "leonida_icons/card_realty.png", false};
    if (file_lo == "leonida_vg_sunshine_bridge.luau")
        return {"Unified Sunshine Garage Bridge", "Garages", "Unifies ViceGarage Mega-Lots & Marinas seamlessly inside the native Sunshine phone app without duplicate tiles.", "Open Jason/Lucia's Phone > Sunshine.", "world", "leonida_icons/card_garages.png", true};
    if (file_lo == "leonida_hotels.luau")
        return {"Leonida Hotels & Motels", "Immersion", "Rent real walk-in hotel suites & motel rooms via front-desk receptionists with paid stays, beds & buyable room food.", "Focus on receptionists (LT / Right-Click) at Hotel icons.", "world", "leonida_icons/card_hotels.png", false};
    if (file_lo == "leonida_safehouses.luau")
        return {"Leonida Safehouses", "Real Estate", "Guarantees a persistent garage parking spot, working bed & stocked kitchen food menu on all 18 bought Homestead homes.", "Visit your owned home's parking spot, bed or kitchen inside.", "world", "leonida_icons/card_realty.png", false};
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
        || file_lo == "leonida_vg_sunshine_bridge.luau";
}

// Hide low-level runtime plumbing libraries from user-facing Installed Mods lists so the UI stays clean & debloated!
static bool is_internal_plumbing(const std::string& file_lo) {
    return file_lo == "vise-loader.dll" || file_lo == "vise-luau.asi" || file_lo == "vise-textures.asi"
        || file_lo == "vise-vfs.asi" || file_lo == "boat-dealer-helper.asi" || file_lo == "mod_manager_bridge.asi"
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
    bool mnk_enabled = true, homestead_enabled = true, disable_idle_cam = true;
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
      << ",\"disable_idle_cam\":" << (c.disable_idle_cam ? "true" : "false") << "}"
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
    std::string sec;
    std::string key;
    std::string mod_kind;
    std::string mod_file;
    bool is_core = false;
    std::vector<std::string> opts; // LIST values
};

struct NativeSettingsPageState {
    std::mutex mtx;
    uint32_t page_id = 0;
    std::vector<NativeSettingsRowBind> rows;
};
static NativeSettingsPageState g_nsp;

static bool native_settings_api_ready() {
    return gui_has(g_gui.settings_page_create, offsetof(vise_gameui_api_v1, settings_page_create)) &&
           gui_has(g_gui.settings_page_tab_add, offsetof(vise_gameui_api_v1, settings_page_tab_add)) &&
           gui_has(g_gui.settings_page_section_add, offsetof(vise_gameui_api_v1, settings_page_section_add)) &&
           gui_has(g_gui.settings_page_row_add, offsetof(vise_gameui_api_v1, settings_page_row_add)) &&
           gui_has(g_gui.settings_page_row_poll, offsetof(vise_gameui_api_v1, settings_page_row_poll)) &&
           gui_has(g_gui.settings_page_open, offsetof(vise_gameui_api_v1, settings_page_open));
}

static void destroy_native_settings_page() {
    std::lock_guard<std::mutex> lk(g_nsp.mtx);
    if (g_nsp.page_id != 0 && gui_has(g_gui.settings_page_destroy, offsetof(vise_gameui_api_v1, settings_page_destroy))) {
        g_gui.settings_page_destroy(g_gui.ctx, g_nsp.page_id);
    }
    g_nsp.page_id = 0;
    g_nsp.rows.clear();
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
    if (g_gui.settings_page_create(g_gui.ctx, "MODS", &pid) != VISE_OK || pid == 0) return false;

    auto mods = scan_all_mods();
    auto c = read_all_configs();
    std::vector<NativeSettingsRowBind> binds;

    auto add_bool = [&](uint32_t sec_id, const char* label, const char* help, bool val, bool def_v,
                        const char* sec, const char* key, const char* mkind = "", const char* mfile = "", bool core = false) {
        vise_gameui_settings_row_desc_v1 d{};
        d.size = sizeof(d);
        d.kind = VISE_SETTINGS_ROW_BOOL;
        d.label = label;
        d.help = help;
        d.int_value = val ? 1 : 0;
        d.int_default = def_v ? 1 : 0;
        uint32_t rid = 0;
        if (g_gui.settings_page_row_add(g_gui.ctx, sec_id, &d, &rid) == VISE_OK && rid != 0) {
            binds.push_back({rid, VISE_SETTINGS_ROW_BOOL, sec, key, mkind, mfile, core, {}});
        }
    };
    auto add_float = [&](uint32_t sec_id, const char* label, const char* help, float val, float mn, float mx, float stp, float def_v,
                         const char* sec, const char* key) {
        vise_gameui_settings_row_desc_v1 d{};
        d.size = sizeof(d);
        d.kind = VISE_SETTINGS_ROW_FLOAT;
        d.label = label;
        d.help = help;
        d.float_value = val;
        d.float_min = mn;
        d.float_max = mx;
        d.float_step = stp;
        d.float_default = def_v;
        uint32_t rid = 0;
        if (g_gui.settings_page_row_add(g_gui.ctx, sec_id, &d, &rid) == VISE_OK && rid != 0) {
            binds.push_back({rid, VISE_SETTINGS_ROW_FLOAT, sec, key, "", "", false, {}});
        }
    };
    auto add_list = [&](uint32_t sec_id, const char* label, const char* help,
                        const std::vector<const char*>& labels, const std::vector<std::string>& vals,
                        const std::string& cur, int def_idx, const char* sec, const char* key) {
        vise_gameui_settings_row_desc_v1 d{};
        d.size = sizeof(d);
        d.kind = VISE_SETTINGS_ROW_LIST;
        d.label = label;
        d.help = help;
        d.options = labels.data();
        d.option_count = static_cast<uint32_t>(labels.size());
        d.int_value = find_opt_idx0(vals, cur);
        d.int_default = def_idx;
        uint32_t rid = 0;
        if (g_gui.settings_page_row_add(g_gui.ctx, sec_id, &d, &rid) == VISE_OK && rid != 0) {
            binds.push_back({rid, VISE_SETTINGS_ROW_LIST, sec, key, "", "", false, vals});
        }
    };
    auto add_action = [&](uint32_t sec_id, const char* label, const char* help, const char* sec, const char* key) {
        vise_gameui_settings_row_desc_v1 d{};
        d.size = sizeof(d);
        d.kind = VISE_SETTINGS_ROW_ACTION;
        d.label = label;
        d.help = help;
        uint32_t rid = 0;
        if (g_gui.settings_page_row_add(g_gui.ctx, sec_id, &d, &rid) == VISE_OK && rid != 0) {
            binds.push_back({rid, VISE_SETTINGS_ROW_ACTION, sec, key, "", "", false, {}});
        }
    };

    // TAB 1: INSTALLED MODS
    uint32_t t_mods = 0, s_mods = 0;
    if (g_gui.settings_page_tab_add(g_gui.ctx, pid, "INSTALLED MODS", &t_mods) == VISE_OK &&
        g_gui.settings_page_section_add(g_gui.ctx, t_mods, "ACTIVE MODS", &s_mods) == VISE_OK) {
        for (const auto& m : mods) {
            std::string help = std::string(m.meta.summary) + " " + std::string(m.meta.controls);
            if (m.meta.protected_core) help += " (Core runtime component — kept active.)";
            add_bool(s_mods, m.meta.title, help.c_str(), m.enabled, true, "mod", "", m.kind.c_str(), m.file.c_str(), m.meta.protected_core);
        }
    }

    // TAB 2: GAMEPLAY
    uint32_t t_gp = 0, s_prof = 0, s_cam = 0;
    if (g_gui.settings_page_tab_add(g_gui.ctx, pid, "GAMEPLAY", &t_gp) == VISE_OK) {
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
            add_list(s_cam, "VISE Trainer Menu Hotkey",
                     "Key that opens VISE's developer trainer menu. Mod Manager always opens via Pause > Mods or F11.",
                     {"Insert", "F4", "F5", "F8", "F9"}, {"45", "115", "116", "119", "120"},
                     c.toggle_vk, 0, "system", "toggle_vk");
        }
    }

    // TAB 3: WORLD & LIFE
    uint32_t t_wl = 0, s_econ = 0, s_life = 0, s_gar = 0;
    if (g_gui.settings_page_tab_add(g_gui.ctx, pid, "WORLD & LIFE", &t_wl) == VISE_OK) {
        if (g_gui.settings_page_section_add(g_gui.ctx, t_wl, "DEALERSHIPS & PRESENTATION", &s_econ) == VISE_OK) {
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
                     "Displays custom GTA VI icons on the radar and Pause Map for dealerships, brokerages, hotels, pet sanctuaries, and storage.",
                     c.dl_blips, true, "dealers", "show_blips");
        }
        if (g_gui.settings_page_section_add(g_gui.ctx, t_wl, "IMMERSION, SAFEHOUSES & PETS", &s_life) == VISE_OK) {
            add_bool(s_life, "Sleep & Safehouse Rest",
                     "Enables resting in any bed, rented walk-in hotel suite, or bought safehouse to advance time and restore health and stamina.",
                     c.sleep_enabled, true, "world", "sleep_bundle");
            add_bool(s_life, "Companion Pet Hunger & Defend",
                     "Pets gradually get hungry (feed to bond and heal) and guard companions automatically defend you against attackers.",
                     c.pet_hunger, true, "world", "pet_bundle");
        }
        if (g_gui.settings_page_section_add(g_gui.ctx, t_wl, "GARAGES & MARINAS", &s_gar) == VISE_OK) {
            add_bool(s_gar, "Boat Fuel & Dock Pumps",
                     "Enables realistic marine fuel consumption and refueling at 88 dock pumps across Leonida.",
                     c.vb_fuel, true, "viceboats", "fuel");
            add_list(s_gar, "Mega-Lot Parking Direction",
                     "Controls whether cars stored inside multi-story garages park nose-out for quick exit or nose-in.",
                     {"Nose Out", "Nose In"}, {"nose out", "nose in"},
                     c.vg_cars, 0, "vicegarage", "cars");
            add_action(s_gar, "Rescan Installed Mods & Configs",
                       "Re-scans mods, plugins, scripts, and INI config files from disk without restarting.",
                       "action", "refresh");
        }
    }

    g_nsp.page_id = pid;
    g_nsp.rows = std::move(binds);
    if (g_host && g_host->log) {
        char msg[160];
        std::snprintf(msg, sizeof(msg), "[ModManagerBridge] Registered native GTA VI Settings Page 'MODS' (id=%u, %zu rows, 3 tabs)",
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
    std::vector<NativeSettingsRowBind> snap;
    {
        std::lock_guard<std::mutex> lk(g_nsp.mtx);
        if (g_nsp.page_id == 0 || g_nsp.rows.empty()) return;
        snap = g_nsp.rows;
    }
    bool any_changed = false;
    std::string last_msg;
    for (const auto& b : snap) {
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
        } else if (b.sec == "classic" && b.key == "shoot_anybody_bundle") {
            last_msg = apply_set_config("classic", "kill_essential", iv ? "true" : "false");
            apply_set_config("classic", "kill_allies", iv ? "true" : "false");
        } else if (b.sec == "world" && b.key == "sleep_bundle") {
            last_msg = apply_set_config("world", "sleep_enabled", iv ? "true" : "false");
            apply_set_config("world", "sleep_heal", iv ? "true" : "false");
        } else if (b.sec == "world" && b.key == "pet_bundle") {
            last_msg = apply_set_config("world", "pet_hunger", iv ? "true" : "false");
            apply_set_config("world", "pet_combat", iv ? "true" : "false");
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
    g_wheel_accum.store(0, std::memory_order_relaxed);
    if (g_host && vise_handle_valid(g_pause_entry)) {
        if (g_host->return_to_pause_entry) g_host->return_to_pause_entry(g_host->ctx, g_pause_entry);
        if (g_host->set_pause_page_active) g_host->set_pause_page_active(g_host->ctx, g_pause_entry, 0);
    }
}

static int32_t VISE_CALL on_pause_mods_select(void* /*user*/, vise_handle_t entry) {
    if (!g_host) return 0;
    // Prefer GTA VI's LITERAL native Scaleform Settings screen (VISE 1.2.0 ABI 1.11)!
    if (ensure_native_settings_page()) {
        sync_native_settings_page_values();
        if (g_gui.settings_page_open(g_gui.ctx, g_nsp.page_id) == VISE_OK) {
            if (g_host->log) g_host->log(g_host->ctx, VISE_LOG_INFO, sv("[ModManagerBridge] Pause > Mods opened via native GTA VI Settings Page"));
            return 0; // PauseRouteScope passthrough opens GTA VI's real Settings UI!
        }
    }
    {
        std::lock_guard<std::mutex> lk(g_pui.mtx);
        g_pui.mods = scan_all_mods();
        g_pui.cfg = read_all_configs();
        g_pui.tab = 0; g_pui.sel = 1; g_pui.scroll = 0;
        g_pui.hover_row = -1; g_pui.hover_tab = -1;
        g_pui.toast.clear();
        g_pui.last_sig = 0;
        g_pui.prev_ok = true; g_pui.prev_bk = true; g_pui.prev_lmb = true;
    }
    g_wheel_accum.store(0, std::memory_order_relaxed);
    g_pause_open_ms.store(GetTickCount64(), std::memory_order_release);
    if (g_host->set_pause_page_active) g_host->set_pause_page_active(g_host->ctx, entry, 1);
    g_pause_page_open.store(true, std::memory_order_release);
    if (g_host->log) g_host->log(g_host->ctx, VISE_LOG_INFO, sv("[ModManagerBridge] Pause > Mods opened (D2D fallback)"));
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

static void VISE_CALL on_pause_hud_draw(void* /*user*/, const vise_draw_api_v1* d) {
    // Poll GTA VI's real native Settings Page while Pause Menu is active (script ticks are paused!)
    poll_native_settings_page();

    if (!d || !d->draw_canvas || !d->create_canvas || !d->update_canvas || !g_pause_page_open.load(std::memory_order_acquire))
        return;

    {
        std::lock_guard<std::mutex> ilk(g_native_icons_mtx);
        if (g_native_icons_ver != g_pui.icons_ver && !g_native_icons.empty()) {
            g_pui.comp.set_native_icons(g_native_icons);
            g_pui.icons_ver = g_native_icons_ver;
            g_pui.last_sig = 0;
        }
    }

    ensure_mouse_hook();
    float sw = std::max(640.0f, d->viewport_width);
    float sh = std::max(480.0f, d->viewport_height);
    // Keep exact aspect ratio with height <= 1024 and width divisible by 3 (each of 3 tiles <= 1024x1024 = VISE cap!)
    uint32_t rh = static_cast<uint32_t>(std::clamp(static_cast<int>(sh), 480, 1024));
    uint32_t rw = static_cast<uint32_t>(std::clamp(static_cast<int>(std::lround(static_cast<double>(rh) * sw / sh)), 960, 3072));
    rw = (rw / 3u) * 3u;

    gta6ui::UiLayout L = gta6ui::compute_layout(static_cast<float>(rw), static_cast<float>(rh), false, false);
    const std::vector<std::string> TAB_NAMES = {
        "INSTALLED MODS", "GAMEPLAY", "WORLD & IMMERSION", "GARAGES & HOMES", "DISPLAY & SYSTEM"
    };

    // Poll Keyboard + Mouse + XInput Controller at 60 FPS while paused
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

    bool p_up = false, p_dn = false, p_lt = false, p_rt = false;
    bool p_tl = false, p_tr = false, p_ok = false, p_bk = false, p_rst = false;
    if (g_xinput_get_state) {
        XINPUT_STATE xs{};
        if (g_xinput_get_state(0, &xs) == ERROR_SUCCESS) {
            WORD b = xs.Gamepad.wButtons;
            p_up = (b & XINPUT_GAMEPAD_DPAD_UP) || xs.Gamepad.sThumbLY > 18000;
            p_dn = (b & XINPUT_GAMEPAD_DPAD_DOWN) || xs.Gamepad.sThumbLY < -18000;
            p_lt = (b & XINPUT_GAMEPAD_DPAD_LEFT) || xs.Gamepad.sThumbLX < -18000;
            p_rt = (b & XINPUT_GAMEPAD_DPAD_RIGHT) || xs.Gamepad.sThumbLX > 18000;
            p_tl = (b & XINPUT_GAMEPAD_LEFT_SHOULDER) != 0;
            p_tr = (b & XINPUT_GAMEPAD_RIGHT_SHOULDER) != 0;
            p_ok = (b & XINPUT_GAMEPAD_A) != 0;
            p_bk = (b & XINPUT_GAMEPAD_B) != 0;
            p_rst = (b & XINPUT_GAMEPAD_X) != 0;
        }
    }

    bool k_up = kdown(VK_UP) || kdown('W'), k_dn = kdown(VK_DOWN) || kdown('S');
    bool k_lt = kdown(VK_LEFT) || kdown('A'), k_rt = kdown(VK_RIGHT) || kdown('D');
    bool k_tl = kdown('Q'), k_tr = kdown('E');
    bool k_ok = kdown(VK_RETURN) || kdown(VK_SPACE);
    bool k_bk = kdown(VK_ESCAPE) || kdown(VK_BACK) || kdown(VK_CONTROL);
    bool k_rst = kdown('R');

    bool should_close = false;
    uint64_t now_ms = GetTickCount64();
    bool settled = (now_ms - g_pause_open_ms.load(std::memory_order_acquire)) > 240;

    std::vector<PauseRowItem> rows;
    int cur_tab = 0, cur_sel = 0, cur_scroll = 0, cur_hrow = -1, cur_htab = -1;
    bool using_pad = false;
    std::string toast_now;

    std::vector<float> tab_xs, tab_ws;
    g_pui.comp.set_scripts_dir(g_scripts_dir);
    g_pui.comp.measure_tabs(L, TAB_NAMES, tab_xs, tab_ws);

    {
        std::lock_guard<std::mutex> lk(g_pui.mtx);
        bool up = k_up || p_up, dn = k_dn || p_dn, lt = k_lt || p_lt, rt = k_rt || p_rt;
        bool tl = k_tl || p_tl, tr = k_tr || p_tr, ok = k_ok || p_ok, bk = k_bk || p_bk, rst = k_rst || p_rst;
        if (p_up || p_dn || p_lt || p_rt || p_tl || p_tr || p_ok || p_bk || p_rst) g_pui.using_pad = true;
        if (k_up || k_dn || k_lt || k_rt || k_tl || k_tr || k_ok || k_bk || k_rst || lmb || rmb || wheel != 0) g_pui.using_pad = false;
        bool m_moved = (g_pui.last_mx >= 0) && (std::abs(static_cast<int>(mx) - g_pui.last_mx) > 1 || std::abs(static_cast<int>(my) - g_pui.last_my) > 1);
        if (m_moved) g_pui.using_pad = false;
        g_pui.last_mx = static_cast<int>(mx); g_pui.last_my = static_cast<int>(my);

        bool e_up = up && !g_pui.prev_up, e_dn = dn && !g_pui.prev_dn;
        bool e_lt = lt && !g_pui.prev_lt, e_rt = rt && !g_pui.prev_rt;
        bool e_tl = tl && !g_pui.prev_tl, e_tr = tr && !g_pui.prev_tr;
        bool e_ok = settled && ok && !g_pui.prev_ok;
        bool e_bk = settled && ((bk && !g_pui.prev_bk) || (rmb && !g_pui.prev_rmb));
        bool e_rst = settled && rst && !g_pui.prev_rst;
        bool e_lmb = settled && lmb && !g_pui.prev_lmb;
        g_pui.prev_up = up; g_pui.prev_dn = dn; g_pui.prev_lt = lt; g_pui.prev_rt = rt;
        g_pui.prev_tl = tl; g_pui.prev_tr = tr; g_pui.prev_ok = ok; g_pui.prev_bk = bk; g_pui.prev_rst = rst;
        g_pui.prev_lmb = lmb; g_pui.prev_rmb = rmb;

        if (e_bk) {
            should_close = true;
        } else {
            if (e_tl) { g_pui.tab = (g_pui.tab + 4) % 5; g_pui.sel = 0; g_pui.scroll = 0; }
            if (e_tr) { g_pui.tab = (g_pui.tab + 1) % 5; g_pui.sel = 0; g_pui.scroll = 0; }
            g_pui.hover_tab = -1;
            for (size_t i = 0; i < tab_xs.size(); ++i) {
                if (!g_pui.using_pad && mx >= tab_xs[i] && mx <= tab_xs[i] + tab_ws[i] && my >= L.tab_y && my <= L.tab_y + L.tab_h) {
                    g_pui.hover_tab = static_cast<int>(i);
                    if (e_lmb) { g_pui.tab = static_cast<int>(i); g_pui.sel = 0; g_pui.scroll = 0; }
                }
            }

            rows = build_pause_rows(g_pui);
            int n = static_cast<int>(rows.size());
            fix_pause_sel(g_pui, rows, 1);

            if (n > 0) {
                if (e_up) { g_pui.sel = (g_pui.sel - 1 + n) % n; fix_pause_sel(g_pui, rows, -1); }
                if (e_dn) { g_pui.sel = (g_pui.sel + 1) % n; fix_pause_sel(g_pui, rows, 1); }
                if (wheel != 0) {
                    int step = (wheel > 0) ? -1 : 1;
                    g_pui.sel = std::clamp(g_pui.sel + step, 0, n - 1);
                    fix_pause_sel(g_pui, rows, step);
                }

                float room = L.list_bot - L.list_y;
                auto span_h = [&](int a, int b) {
                    float h = 0.0f;
                    for (int k = a; k <= b && k < n; ++k) h += (rows[k].kind == ROW_HEADER) ? L.hdr_h : L.row_h;
                    return h;
                };
                if (g_pui.sel < g_pui.scroll) g_pui.scroll = g_pui.sel;
                if (g_pui.scroll == g_pui.sel && g_pui.sel > 0 && rows[g_pui.sel - 1].kind == ROW_HEADER)
                    g_pui.scroll = g_pui.sel - 1;
                while (g_pui.scroll < g_pui.sel && span_h(g_pui.scroll, g_pui.sel) > room)
                    g_pui.scroll++;

                g_pui.hover_row = -1;
                float ry = L.list_y;
                for (int idx = g_pui.scroll; idx < n; ++idx) {
                    float rh_i = (rows[idx].kind == ROW_HEADER) ? L.hdr_h : L.row_h;
                    if (ry + rh_i > L.list_bot + 1.0f) break;
                    if (row_selectable(rows[idx])) {
                        bool hov = !g_pui.using_pad && (mx >= L.list_x && mx <= L.list_x + L.list_w && my >= ry && my <= ry + rh_i);
                        if (hov) g_pui.hover_row = idx;
                        if (hov && m_moved) g_pui.sel = idx;
                        if (rows[idx].kind == ROW_SLIDER && lmb && settled) {
                            float sl_w = 186.0f * L.u;
                            float sx = L.list_x + L.list_w - 28.0f * L.u - 86.0f * L.u - sl_w;
                            if (mx >= sx - 8.0f * L.u && mx <= sx + sl_w + 8.0f * L.u && my >= ry && my <= ry + rh_i) {
                                g_pui.sel = idx;
                                pause_set_slider_frac(g_pui, rows[idx], (mx - sx) / sl_w);
                                rows = build_pause_rows(g_pui);
                            }
                        } else if (hov && e_lmb) {
                            g_pui.sel = idx;
                            int dir = 1;
                            if (rows[idx].kind == ROW_CHOICE && mx >= L.list_x + L.list_w - 86.0f * L.u && mx <= L.list_x + L.list_w - 46.0f * L.u) dir = -1;
                            pause_activate_row(g_pui, rows[idx], dir);
                            rows = build_pause_rows(g_pui);
                        }
                    }
                    ry += rh_i;
                }

                if (g_pui.sel >= 0 && g_pui.sel < static_cast<int>(rows.size()) && row_selectable(rows[g_pui.sel])) {
                    const auto& sr = rows[g_pui.sel];
                    if (e_ok) { pause_activate_row(g_pui, sr, 1); rows = build_pause_rows(g_pui); }
                    else if (e_lt && (sr.kind == ROW_TOGGLE || sr.kind == ROW_CHOICE || sr.kind == ROW_SLIDER)) {
                        pause_activate_row(g_pui, sr, -1); rows = build_pause_rows(g_pui);
                    } else if (e_rt && (sr.kind == ROW_TOGGLE || sr.kind == ROW_CHOICE || sr.kind == ROW_SLIDER)) {
                        pause_activate_row(g_pui, sr, 1); rows = build_pause_rows(g_pui);
                    } else if (e_rst && !sr.def_val.empty()) {
                        std::string m = apply_set_config(sr.sec, sr.key, sr.def_val);
                        g_pui.cfg = read_all_configs();
                        g_pui.toast = "Restored default: " + sr.label;
                        g_pui.toast_until = now_ms + 3000;
                        emit_state(m);
                        rows = build_pause_rows(g_pui);
                    }
                }
            }
        }
        cur_tab = g_pui.tab;
        cur_sel = std::clamp(g_pui.sel, 0, std::max(0, static_cast<int>(rows.size()) - 1));
        cur_scroll = g_pui.scroll;
        cur_hrow = g_pui.hover_row;
        cur_htab = g_pui.hover_tab;
        using_pad = g_pui.using_pad;
        if (now_ms < g_pui.toast_until) toast_now = g_pui.toast;
    }

    if (should_close) { close_pause_mods_page(); return; }

    // Build UiDoc + hash to re-rasterize ONLY when state changes!
    gta6ui::UiDoc doc;
    doc.mode = "settings";
    doc.opaque_backdrop = true;
    doc.title = "MODS";
    doc.tabs = TAB_NAMES;
    doc.tab_idx = cur_tab;
    doc.tab_hover = cur_htab;
    doc.sel_idx = cur_sel;
    doc.scroll_idx = cur_scroll;
    doc.hover_idx = cur_hrow;
    doc.input_mode = using_pad ? "xbox" : "kbm";
    doc.toast = toast_now;
    doc.cursor_show = false;

    int sel_num = 0, tot_items = 0;
    std::ostringstream sig;
    sig << rw << "x" << rh << "|t" << cur_tab << "|s" << cur_sel << "|sc" << cur_scroll
        << "|hr" << cur_hrow << "|ht" << cur_htab << "|p" << (using_pad ? 1 : 0) << "|" << toast_now;

    for (size_t i = 0; i < rows.size(); ++i) {
        const auto& r = rows[i];
        gta6ui::UiRow ur;
        ur.label = r.label;
        ur.bool_val = r.bool_val;
        ur.locked = r.is_core;
        ur.val_text = r.is_core ? "CORE" : r.val_text;
        ur.slider_frac = r.slider_frac;
        ur.choice_idx = r.choice_idx;
        ur.choice_tot = r.choice_tot;
        if (r.kind == ROW_HEADER) ur.kind = "header";
        else if (r.kind == ROW_MOD) ur.kind = "mod";
        else if (r.kind == ROW_TOGGLE) ur.kind = "toggle";
        else if (r.kind == ROW_SLIDER) ur.kind = "slider";
        else if (r.kind == ROW_CHOICE) ur.kind = "choice";
        else ur.kind = "action";
        doc.rows.push_back(std::move(ur));
        if (row_selectable(r)) {
            tot_items++;
            if (static_cast<int>(i) == cur_sel) sel_num = tot_items;
        }
        sig << "|" << r.label << ":" << r.bool_val << ":" << r.val_text << ":" << static_cast<int>(r.slider_frac * 100);
    }
    doc.sel_num = sel_num;
    doc.total_items = tot_items;

    if (cur_sel >= 0 && cur_sel < static_cast<int>(rows.size()) && row_selectable(rows[cur_sel])) {
        const auto& cur = rows[cur_sel];
        doc.detail.title = cur.label;
        doc.detail.body = cur.desc;
        if (!cur.controls.empty()) { doc.detail.extra_label = "IN-GAME USAGE"; doc.detail.extra_text = cur.controls; }
        if (!cur.preview_img.empty()) {
            doc.detail.box_image = cur.preview_img;
            doc.detail.box_heading = "FILE:  " + cur.file;
            doc.detail.box_text = "Managed live by Leonida Mod Manager (Pause > Mods / F11).";
        } else if (!cur.file.empty()) {
            doc.detail.extra_text += (doc.detail.extra_text.empty() ? "" : "\n\n") + std::string("Config: ") + cur.file;
        }
    }

    doc.hints.push_back({"accept", "Select", false});
    if (cur_sel >= 0 && cur_sel < static_cast<int>(rows.size()) && !rows[cur_sel].def_val.empty())
        doc.hints.push_back({using_pad ? "alt" : "restore", "Restore Default", false});
    doc.hints.push_back({"back", "Back", false});

    uint64_t h = fnv1a_64(sig.str());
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
    if (g_pui.page_cid[0] != 0 && g_pui.page_cid[1] != 0 && g_pui.page_cid[2] != 0 && g_pui.last_sig != h) {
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
            if (all_ok) g_pui.last_sig = h;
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
    if (!using_pad && g_pui.cur_cid != 0) {
        float cx = mx * (sw / static_cast<float>(rw));
        float cy = my * (sh / static_cast<float>(rh));
        d->draw_canvas(d->ctx, g_pui.cur_cid, cx - 3.0f, cy - 3.0f, 32.0f, 32.0f, 1.0f, 1.0f, 1.0f, 1.0f);
    }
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
    std::lock_guard<std::mutex> lk(g_menu.mtx);
    if (owner.empty() || g_menu.owner == owner) {
        g_menu.open = false;
        g_menu.owner.clear();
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
    if (op == "pause_close") { close_pause_mods_page(); return; }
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
            if (fs::is_regular_file(cand, ec)) { g_settings_ini = cand; break; }
        }
        if (!g_settings_ini.empty()) break;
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
    {
        auto mb = parse_flat_ini(g_plugins_dir / "mod_manager_bridge.ini");
        auto it = mb.find("disable_idle_cam");
        g_disable_idle_cam.store(it != mb.end() ? str_to_bool(it->second, true) : true, std::memory_order_relaxed);
    }

    info->size = sizeof(vise_plugin_info_v1);
    info->abi_major = 1;
    info->abi_minor = (host->abi_minor >= 11) ? 11 : ((host->abi_minor >= 10) ? 10 : ((host->abi_minor >= 9) ? 9 : ((host->abi_minor >= 5) ? 5 : 3)));
    info->name = sv("ModManagerBridge");
    info->version = sv("5.0.0");
    info->author = sv("Leonida Suite");

    if (host->subscribe_event) {
        host->subscribe_event(host->ctx, sv("modmgr:cmd"), on_cmd_event, nullptr, &g_sub_cmd);
        host->subscribe_event(host->ctx, sv("leonida_ui:render"), on_ui_render_event, nullptr, &g_sub_ui_render);
        host->subscribe_event(host->ctx, sv("leonida_ui:close"), on_ui_close_event, nullptr, &g_sub_ui_close);
        host->subscribe_event(host->ctx, sv("leonida_focus:reg"), on_focus_reg_event, nullptr, &g_sub_focus_reg);
        host->subscribe_event(host->ctx, sv("leonida_focus:unreg"), on_focus_unreg_event, nullptr, &g_sub_focus_unreg);
        host->subscribe_event(host->ctx, sv("leonida_focus:suppress"), on_focus_suppress_event, nullptr, &g_sub_focus_suppress);
    }
    if (host->register_tick) host->register_tick(host->ctx, on_bridge_tick, nullptr, &g_tick_handle);
    if (host->abi_minor >= 4 && host->register_hud) host->register_hud(host->ctx, on_pause_hud_draw, nullptr, &g_hud_handle);

    if (host->abi_minor >= 5 && host->register_pause_entry) {
        int32_t has_pause = 0;
        if (!host->query_capability ||
            (host->query_capability(host->ctx, sv("pause_menu"), &has_pause) == VISE_OK && has_pause)) {
            vise_pause_entry_desc_v1 desc{};
            desc.size = (host->abi_minor >= 9) ? VISE_PAUSE_ENTRY_DESC_ICON_SIZE : VISE_PAUSE_ENTRY_DESC_V15_SIZE;
            desc.flags = VISE_PAUSE_ENTRY_FLAG_TOP_LEVEL;
            desc.label = sv("Mods");
            desc.on_select = on_pause_mods_select;
            desc.on_command = on_pause_mods_command;
            desc.user = nullptr;
            desc.icon_kind = VISE_PAUSE_ICON_DEFAULT;
            desc.icon_index = 0;
            desc.icon_key = 0;
            host->register_pause_entry(host->ctx, &desc, &g_pause_entry);
        }
    }
    if (host->log) {
        host->log(host->ctx, VISE_LOG_INFO, sv("[ModManagerBridge] v5.0.0 ready (ABI 1.11 Native Scaleform Pause>Mods + RPF Xbox Button Extractor + 16:9 Safe Compositor + Focus Coordinator)"));
    }
    return VISE_OK;
}

VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1* host) {
    g_mouse_active.store(false, std::memory_order_release);
    g_pause_page_open.store(false, std::memory_order_release);
    destroy_native_settings_page();
    remove_mouse_hook();
    stop_menu_worker();
    g_pui.comp.shutdown();
    if (host) {
        if (host->unregister_hud && vise_handle_valid(g_hud_handle)) { host->unregister_hud(host->ctx, g_hud_handle); g_hud_handle = {0, 0}; }
        if (host->unregister_pause_entry && vise_handle_valid(g_pause_entry)) { host->unregister_pause_entry(host->ctx, g_pause_entry); g_pause_entry = {0, 0}; }
        if (host->unregister_tick && vise_handle_valid(g_tick_handle)) { host->unregister_tick(host->ctx, g_tick_handle); g_tick_handle = {0, 0}; }
        if (host->unsubscribe_event) {
            auto unsub = [&](vise_handle_t& h) { if (vise_handle_valid(h)) { host->unsubscribe_event(host->ctx, h); h = {0, 0}; } };
            unsub(g_sub_cmd); unsub(g_sub_ui_render); unsub(g_sub_ui_close);
            unsub(g_sub_focus_reg); unsub(g_sub_focus_unreg); unsub(g_sub_focus_suppress);
        }
    }
    g_host = nullptr;
}
