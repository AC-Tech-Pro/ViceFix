// ViceFix Standalone 3D Phone WebView2 Host Bridge (`vicefix_phone.asi`)
//
// Zero-third-party-mod native C++20 VISE 1.2.0 plugin that renders ViceFix's 4 Chromium
// WebView2 3D Phone Apps (`Sunshine`, `Motors`, `Marine`, `Aviation`) directly onto GTA VI's
// in-game 3D phone screen via an isolated out-of-process renderer (`vicefix_phone_host.exe`).
//
// Design guarantees:
//   1. Seamless Coexistence: If third-party `rgvi-phone.asi` is installed/loaded, yields cleanly
//      with 0 VISE event subscriptions, 0 duplicate tiles, and 0 child processes.
//   2. Minimal VISE Event Footprint: Uses only 2 event slots (`rgvi_phone.reply`, `rgvi_phone.to_page`)
//      well within VISE's 64-callback global event limit, 100% wire-compatible with
//      `leonida_phone_apps.luau` and `leonida_vg_sunshine_bridge.luau`.
//   3. Zero-Deadlock Out-of-Process HiDPI Rendering: Edge WebView2 runs exclusively inside
//      Per-Monitor-V2 DPI-aware `vicefix_phone_host.exe`, streaming double-buffered 540x960
//      RGBA8888 frames through shared memory (`Local\ViceFixPhoneFB_<pid>`) and JSON RPC over
//      `\\.\pipe\ViceFixPhone_<pid>`.
//   4. Full Multi-Input & Control Isolation: Disables conflicting GTA VI camera/phone/combat
//      controls while open, avoids VK_BACK collision (`NR-18`), and supports KBM arrows/Enter/ESC,
//      mouse hover/click/RMB-back/scroll-wheel, and controller D-pad/left-stick/A/B/right-stick.

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <xinput.h>

#include <vise.h>
#include <vise/game_ui.hpp>

#include <algorithm>
#include <atomic>
#include <cctype>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <mutex>
#include <queue>
#include <sstream>
#include <string>
#include <string_view>
#include <thread>
#include <vector>

namespace fs = std::filesystem;

namespace {

constexpr uint32_t kFbMagic = 0x56465048u; // "VFPH"
constexpr uint32_t kFbWidth = 540u;        // 1.5x HiDPI over 360x640 phone CSS layout
constexpr uint32_t kFbHeight = 960u;
constexpr size_t   kFbFrameBytes = static_cast<size_t>(kFbWidth) * kFbHeight * 4u;

// Verified GTA VI 1.0.2.1 native hashes (`profiles/natives.1.0.2.1.json`)
constexpr uint64_t kHashDisableControlAction       = 0xF863094301664992ULL; // PAD::DISABLE_CONTROL_ACTION
constexpr uint64_t kHashPlayerPedId                = 0x6471F11FF69D8A77ULL; // PLAYER::PLAYER_PED_ID
constexpr uint64_t kHashGetPhoneModelForPed        = 0xC9C4698B309482AEULL; // MOBILE::_GET_MOBILE_PHONE_MODEL_FOR_PED
constexpr uint64_t kHashGetEntAttachedRightHand    = 0x562E4C2A72A20A2FULL; // ENTITY::_GET_ENTITY_ATTACHED_TO_PED_RIGHT_HAND
constexpr uint64_t kHashGetEntAttachedLeftHand     = 0xECDA45FE2912BC38ULL; // ENTITY::_GET_ENTITY_ATTACHED_TO_PED_LEFT_HAND
constexpr uint64_t kHashGetEntityModel             = 0x6DEF2C9A2589560CULL; // ENTITY::GET_ENTITY_MODEL
constexpr uint64_t kHashDoesEntityExist            = 0xD1F0E9882BD42914ULL; // ENTITY::DOES_ENTITY_EXIST
constexpr uint64_t kHashGetEntityRenderTargetId    = 0x05DB53CE80F94EE6ULL; // HUD::_GET_ENTITY_RENDER_TARGET_ID
constexpr uint64_t kHashGetDefaultScriptRtId       = 0x92C93F43E72CA7D7ULL; // HUD::GET_DEFAULT_SCRIPT_RENDERTARGET_RENDER_ID
constexpr uint64_t kHashSetTextRenderId            = 0xD72A98A81AAF321EULL; // HUD::SET_TEXT_RENDER_ID
constexpr uint64_t kHashAllocateRenderTarget       = 0x1C97BB4B57671734ULL; // GRAPHICS::_ALLOCATE_RENDER_TARGET
constexpr uint64_t kHashDeallocateRenderTarget     = 0xB349B42239365CDFULL; // GRAPHICS::_DEALLOCATE_RENDER_TARGET
constexpr uint64_t kHashUpdateRenderTargetOnEntity = 0x8322B5196D98C143ULL; // GRAPHICS::_UPDATE_RENDER_TARGET_ON_ENTITY
constexpr uint64_t kHashDrawScriptSpriteWithUv     = 0x9F47B86CD5A28148ULL; // GRAPHICS::_DRAW_SCRIPT_SPRITE_WITH_UV

struct EntHandle {
    uint64_t lo = 0;
    uint64_t hi = 0;
    bool valid() const noexcept { return lo != 0 || hi != 0; }
    bool operator==(const EntHandle& o) const noexcept { return lo == o.lo && hi == o.hi; }
    bool operator!=(const EntHandle& o) const noexcept { return !(*this == o); }
};

inline uint64_t f32_cell(float v) noexcept {
    uint32_t bits = 0;
    std::memcpy(&bits, &v, sizeof(bits));
    return static_cast<uint64_t>(bits);
}

struct PhoneFbHeader {
    uint32_t magic;
    uint32_t width;
    uint32_t height;
    std::atomic<uint32_t> seq;
    uint32_t active_slot;
    uint32_t reserved[3];
};

constexpr size_t kFbTotalBytes = sizeof(PhoneFbHeader) + kFbFrameBytes * 2u;

typedef int (VISE_CALL* pfn_vise_core_get_gameui_api)(void*, uint32_t);

struct RegisteredApp {
    std::string id;
    std::string label;
    std::string entry_abs;
    std::string icon_rel;
    uint64_t    icon_key = 0;
    uint32_t    tile_id = 0;
    bool        registered = false;
};

struct PhoneScreenRect {
    float x = 0.0f;
    float y = 0.0f;
    float w = 0.0f;
    float h = 0.0f;
    float vp_w = 1920.0f;
    float vp_h = 1080.0f;
    bool  valid = false;
};

static HMODULE                  g_module = nullptr;
static const vise_host_api_v1*  g_host = nullptr;
static vise_gameui_api_v1       g_gui{};
static bool                     g_gui_ready = false;

static vise_handle_t            g_tick_handle{0, 0};
static vise_handle_t            g_hud_handle{0, 0};
static vise_handle_t            g_sub_reply{0, 0};
static vise_handle_t            g_sub_to_page{0, 0};

static bool                     g_yield_to_rgvi = false;
static bool                     g_initialized_standalone = false;
static bool                     g_apps_scanned = false;
static std::atomic<bool>        g_shutting_down{false};
static std::vector<RegisteredApp> g_apps;

static std::atomic<bool>        g_app_open{false};
static std::atomic<uint32_t>    g_active_tile_id{0};
static std::mutex               g_state_mtx;
static std::string              g_active_app_id;
static std::string              g_active_app_label;
static std::string              g_host_error;

// Phone Screen Rect shared between render thread and script tick input thread
static std::mutex               g_rect_mtx;
static PhoneScreenRect          g_screen_rect{};

// Win32 Mouse Wheel Hook (same safe pattern as mod_manager_bridge)
static HHOOK                    g_mouse_hook = nullptr;
static std::atomic<int>         g_wheel_accum{0};

// IPC & Shared Memory
static HANDLE                   g_shm_handle = nullptr;
static uint8_t*                 g_shm_view = nullptr;
static HANDLE                   g_pipe = INVALID_HANDLE_VALUE;
static HANDLE                   g_child_proc = nullptr;
static uint64_t                 g_last_host_spawn_ms = 0;
static int                      g_host_respawns = 0;
static std::atomic<bool>        g_ipc_running{false};
static std::atomic<bool>        g_pipe_connected{false};
static std::thread              g_ipc_thread;
static std::mutex               g_pipe_write_mtx;
static std::mutex               g_incoming_mtx;
static std::queue<std::string>  g_incoming_lines;

// HUD Render State & Native 3D Handset Render-Target State (renders directly on the physical 3D phone glass!)
static std::atomic<uint32_t>    g_canvas_id{0};
static uint32_t                 g_last_fb_seq = 0;
static bool                     g_has_frame = false;
static std::vector<uint8_t>     g_staging_rgba;

struct HandsetRtState {
    int32_t   rt_id = 0;
    int32_t   orig_rt = 0;
    EntHandle entity{};
    bool      attached = false;
    bool      confirmed = false;
    bool      closing = false;
    bool      restoring = false;
    int       draws = 0;
    uint64_t  settle_until_ms = 0;
    uint64_t  give_back_start_ms = 0;
    uint64_t  pic_key = 0;
    uint32_t  pic_hash = 0;
    uint32_t  uploaded_seq = 0;
    bool      has_uploaded_frame = false;
    std::vector<uint8_t> upload_rgba;
};
static HandsetRtState           g_rt{};
static std::atomic<bool>        g_handset_3d_attached{false};

// Input repeat & pointer state
struct InputRepeat {
    bool prev = false;
    uint64_t next_ms = 0;
};
static InputRepeat g_in_up, g_in_down, g_in_left, g_in_right;
static bool g_prev_ok = false, g_prev_back = false;
static bool g_prev_lmb = false, g_prev_rmb = false;
static float g_last_ptr_nx = -1.0f, g_last_ptr_ny = -1.0f;
static uint64_t g_last_ptr_move_ms = 0;
static float g_last_rstick = 0.0f;
static uint64_t g_last_rstick_ms = 0;
static uint64_t g_open_grace_until_ms = 0;

// Conflicting GTA VI controls disabled every tick while our phone app overlay is open
static std::vector<uint32_t>    g_blocked_controls;

uint64_t now_ms() noexcept {
    return static_cast<uint64_t>(
        std::chrono::duration_cast<std::chrono::milliseconds>(
            std::chrono::steady_clock::now().time_since_epoch()).count());
}

uint32_t joaat_lower(const char* s) noexcept {
    uint32_t h = 0;
    if (!s) return 0;
    while (*s) {
        unsigned char c = static_cast<unsigned char>(*s++);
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

void init_blocked_controls() {
    if (!g_blocked_controls.empty()) return;
    static const char* const kNames[] = {
        // All 10 camera-look controls
        "INPUT_LOOK_LR", "INPUT_LOOK_UD", "INPUT_LOOK_UP_ONLY", "INPUT_LOOK_DOWN_ONLY",
        "INPUT_LOOK_LEFT_ONLY", "INPUT_LOOK_RIGHT_ONLY", "INPUT_LOOK_UP", "INPUT_LOOK_DOWN",
        "INPUT_LOOK_LEFT", "INPUT_LOOK_RIGHT",
        // Phone & UI nav controls (prevent inputs bleeding into phone grid / closing whole phone!)
        "INPUT_PHONE", "INPUT_PHONE_UP", "INPUT_PHONE_DOWN", "INPUT_PHONE_LEFT", "INPUT_PHONE_RIGHT",
        "INPUT_PHONE_SELECT", "INPUT_PHONE_CANCEL", "INPUT_PHONE_OPTION", "INPUT_PHONE_EXTRA_OPTION",
        "INPUT_FRONTEND_UP", "INPUT_FRONTEND_DOWN", "INPUT_FRONTEND_LEFT", "INPUT_FRONTEND_RIGHT",
        "INPUT_FRONTEND_ACCEPT", "INPUT_FRONTEND_CANCEL",
        "INPUT_GAME_MENU_UP", "INPUT_GAME_MENU_DOWN", "INPUT_GAME_MENU_LEFT", "INPUT_GAME_MENU_RIGHT",
        "INPUT_GAME_MENU_ACCEPT", "INPUT_GAME_MENU_CANCEL",
        // Mouse/combat/wheel conflicts while clicking or scrolling inside phone app
        "INPUT_ATTACK", "INPUT_ATTACK2", "INPUT_AIM",
        "INPUT_MELEE_ATTACK_LIGHT", "INPUT_MELEE_ATTACK_HEAVY", "INPUT_MELEE_ATTACK_ALTERNATE",
        "INPUT_SELECT_WEAPON", "INPUT_WEAPON_WHEEL_NEXT", "INPUT_WEAPON_WHEEL_PREV",
        "INPUT_NEXT_WEAPON", "INPUT_PREV_WEAPON",
    };
    g_blocked_controls.reserve(sizeof(kNames) / sizeof(kNames[0]));
    for (const char* name : kNames) {
        g_blocked_controls.push_back(joaat_lower(name));
    }
}

void disable_conflicting_game_controls() {
    if (!g_host || !g_host->invoke_native) return;
    init_blocked_controls();
    for (uint32_t ctl : g_blocked_controls) {
        vise_native_ctx_v1 c{};
        c.size = sizeof(c);
        c.arg_count = 3;
        c.args[0] = 0u;   // padIndex = 0 (PLAYER_CONTROL)
        c.args[1] = ctl;  // control hash
        c.args[2] = 0u;   // disableRelatedActions = false
        g_host->invoke_native(g_host->ctx, kHashDisableControlAction, &c);
    }
}

void log_msg(vise_log_level_t lvl, std::string_view msg) {
    if (g_host && g_host->log) {
        g_host->log(g_host->ctx, lvl, {msg.data(), msg.size()});
    }
}

void emit_phone_state_event(bool open, const std::string& app_id) {
    if (!g_host || !g_host->emit_event) return;
    std::string payload = std::string("{\"open\":") + (open ? "true" : "false")
        + ",\"app\":\"" + app_id + "\"}";
    g_host->emit_event(
        g_host->ctx,
        {"vicefix_phone:state", 19},
        {payload.data(), payload.size()},
        VISE_EVENT_EMIT_NONE);
}

bool ensure_gameui() {
    if (g_gui_ready && g_gui.available) return true;
    HMODULE core = GetModuleHandleW(L"vise_core.dll");
    if (!core) return false;
    auto fn = reinterpret_cast<pfn_vise_core_get_gameui_api>(
        GetProcAddress(core, "vise_core_get_gameui_api"));
    if (!fn) return false;
    std::memset(&g_gui, 0, sizeof(g_gui));
    if (fn(&g_gui, sizeof(g_gui)) && g_gui.available && g_gui.ctx != nullptr) {
        g_gui_ready = true;
        return true;
    }
    return false;
}

template <typename FieldPtr>
bool gui_has(FieldPtr field_ptr, size_t field_off) {
    return ensure_gameui() && g_gui.size >= field_off + sizeof(FieldPtr) && field_ptr != nullptr;
}

fs::path get_module_dir() {
    wchar_t buf[MAX_PATH]{};
    DWORD n = GetModuleFileNameW(g_module, buf, MAX_PATH);
    if (n == 0 || n >= MAX_PATH) return {};
    return fs::path(buf).parent_path();
}

// ---------------------------------------------------------------------------
// Win32 Mouse Wheel Hook (Thread-local WH_GETMESSAGE on Game Window Thread)
// ---------------------------------------------------------------------------
struct FindHwndCtx {
    DWORD pid = 0;
    HWND  best = nullptr;
    LONG  best_area = 0;
};

BOOL CALLBACK enum_game_hwnd(HWND hwnd, LPARAM lp) {
    auto* ctx = reinterpret_cast<FindHwndCtx*>(lp);
    DWORD pid = 0;
    GetWindowThreadProcessId(hwnd, &pid);
    if (pid != ctx->pid || !IsWindowVisible(hwnd)) return TRUE;
    RECT rc{};
    if (GetClientRect(hwnd, &rc)) {
        LONG area = (rc.right - rc.left) * (rc.bottom - rc.top);
        if (area > ctx->best_area && (rc.right - rc.left) >= 320 && (rc.bottom - rc.top) >= 240) {
            ctx->best_area = area;
            ctx->best = hwnd;
        }
    }
    return TRUE;
}

HWND find_game_hwnd() {
    FindHwndCtx ctx{GetCurrentProcessId(), nullptr, 0};
    EnumWindows(enum_game_hwnd, reinterpret_cast<LPARAM>(&ctx));
    return ctx.best;
}

LRESULT CALLBACK phone_mouse_hook_proc(int code, WPARAM wparam, LPARAM lparam) {
    if (code == HC_ACTION && wparam == PM_REMOVE && g_app_open.load(std::memory_order_relaxed)) {
        const MSG* msg = reinterpret_cast<const MSG*>(lparam);
        if (msg && msg->message == WM_MOUSEWHEEL) {
            short delta = GET_WHEEL_DELTA_WPARAM(msg->wParam);
            if (delta != 0) {
                g_wheel_accum.fetch_add(delta / WHEEL_DELTA, std::memory_order_relaxed);
            }
        }
    }
    return CallNextHookEx(g_mouse_hook, code, wparam, lparam);
}

void ensure_mouse_hook() {
    if (g_mouse_hook) return;
    HWND hw = find_game_hwnd();
    if (!hw) return;
    DWORD tid = GetWindowThreadProcessId(hw, nullptr);
    if (tid == 0) return;
    g_mouse_hook = SetWindowsHookExW(WH_GETMESSAGE, phone_mouse_hook_proc, nullptr, tid);
}

void remove_mouse_hook() {
    if (g_mouse_hook) {
        UnhookWindowsHookEx(g_mouse_hook);
        g_mouse_hook = nullptr;
    }
}

// ---------------------------------------------------------------------------
// RFC 8259 Top-Level JSON String Extraction & UTF-8 Percent-Encoded file:/// URL
// ---------------------------------------------------------------------------
std::string json_escape(std::string_view s) {
    std::string out;
    out.reserve(s.size() + 8);
    for (unsigned char c : s) {
        switch (c) {
        case '"':  out += "\\\""; break;
        case '\\': out += "\\\\"; break;
        case '\b': out += "\\b";  break;
        case '\f': out += "\\f";  break;
        case '\n': out += "\\n";  break;
        case '\r': out += "\\r";  break;
        case '\t': out += "\\t";  break;
        default:
            if (c >= 0x20) {
                out.push_back(static_cast<char>(c));
            } else {
                char hex[8];
                std::snprintf(hex, sizeof(hex), "\\u%04x", static_cast<unsigned>(c));
                out += hex;
            }
            break;
        }
    }
    return out;
}

void append_utf8(std::string& out, uint32_t cp) {
    if (cp <= 0x7Fu) {
        out.push_back(static_cast<char>(cp));
    } else if (cp <= 0x7FFu) {
        out.push_back(static_cast<char>(0xC0u | (cp >> 6)));
        out.push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
    } else if (cp <= 0xFFFFu) {
        out.push_back(static_cast<char>(0xE0u | (cp >> 12)));
        out.push_back(static_cast<char>(0x80u | ((cp >> 6) & 0x3Fu)));
        out.push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
    } else if (cp <= 0x10FFFFu) {
        out.push_back(static_cast<char>(0xF0u | (cp >> 18)));
        out.push_back(static_cast<char>(0x80u | ((cp >> 12) & 0x3Fu)));
        out.push_back(static_cast<char>(0x80u | ((cp >> 6) & 0x3Fu)));
        out.push_back(static_cast<char>(0x80u | (cp & 0x3Fu)));
    }
}

bool parse_hex4(std::string_view j, size_t pos, uint32_t& out) {
    if (pos + 4 > j.size()) return false;
    uint32_t v = 0;
    for (size_t i = 0; i < 4; ++i) {
        char c = j[pos + i];
        uint32_t d = 0;
        if (c >= '0' && c <= '9') d = static_cast<uint32_t>(c - '0');
        else if (c >= 'a' && c <= 'f') d = static_cast<uint32_t>(10 + c - 'a');
        else if (c >= 'A' && c <= 'F') d = static_cast<uint32_t>(10 + c - 'A');
        else return false;
        v = (v << 4) | d;
    }
    out = v;
    return true;
}

void skip_ws(std::string_view j, size_t& i) {
    while (i < j.size() && (j[i] == ' ' || j[i] == '\t' || j[i] == '\r' || j[i] == '\n')) ++i;
}

bool parse_json_string(std::string_view j, size_t& i, std::string& out) {
    if (i >= j.size() || j[i] != '"') return false;
    ++i;
    out.clear();
    while (i < j.size()) {
        char c = j[i++];
        if (c == '"') return true;
        if (c == '\\') {
            if (i >= j.size()) return false;
            char esc = j[i++];
            switch (esc) {
            case '"':  out.push_back('"');  break;
            case '\\': out.push_back('\\'); break;
            case '/':  out.push_back('/');  break;
            case 'b':  out.push_back('\b'); break;
            case 'f':  out.push_back('\f'); break;
            case 'n':  out.push_back('\n'); break;
            case 'r':  out.push_back('\r'); break;
            case 't':  out.push_back('\t'); break;
            case 'u': {
                uint32_t cp = 0;
                if (!parse_hex4(j, i, cp)) return false;
                i += 4;
                // Handle UTF-16 surrogate pair (\uD800..\uDBFF followed by \uDC00..\uDFFF)
                if (cp >= 0xD800u && cp <= 0xDBFFu && i + 6 <= j.size() && j[i] == '\\' && j[i + 1] == 'u') {
                    uint32_t lo = 0;
                    if (parse_hex4(j, i + 2, lo) && lo >= 0xDC00u && lo <= 0xDFFFu) {
                        i += 6;
                        cp = 0x10000u + (((cp - 0xD800u) << 10) | (lo - 0xDC00u));
                    }
                }
                append_utf8(out, cp);
                break;
            }
            default:
                out.push_back(esc);
                break;
            }
        } else {
            out.push_back(c);
        }
    }
    return false;
}

bool skip_json_value(std::string_view j, size_t& i) {
    skip_ws(j, i);
    if (i >= j.size()) return false;
    char c = j[i];
    if (c == '"') {
        std::string tmp;
        return parse_json_string(j, i, tmp);
    }
    if (c == '{' || c == '[') {
        char open = c;
        char close = (open == '{') ? '}' : ']';
        int depth = 1;
        ++i;
        while (i < j.size() && depth > 0) {
            char ch = j[i];
            if (ch == '"') {
                std::string tmp;
                if (!parse_json_string(j, i, tmp)) return false;
                continue;
            }
            if (ch == open) ++depth;
            else if (ch == close) --depth;
            ++i;
        }
        return depth == 0;
    }
    while (i < j.size() && j[i] != ',' && j[i] != '}' && j[i] != ']'
           && j[i] != ' ' && j[i] != '\t' && j[i] != '\r' && j[i] != '\n') {
        ++i;
    }
    return true;
}

// Extracts a top-level string field from a JSON object (ignores nested objects/strings).
std::string j_get_str(std::string_view j, std::string_view key, std::string_view def = "") {
    size_t i = 0;
    skip_ws(j, i);
    if (i >= j.size() || j[i] != '{') return std::string(def);
    ++i;
    while (i < j.size()) {
        skip_ws(j, i);
        if (i >= j.size() || j[i] == '}') break;
        std::string k;
        if (!parse_json_string(j, i, k)) break;
        skip_ws(j, i);
        if (i >= j.size() || j[i] != ':') break;
        ++i;
        skip_ws(j, i);
        if (k == key) {
            if (i < j.size() && j[i] == '"') {
                std::string val;
                if (parse_json_string(j, i, val)) return val;
            }
            return std::string(def);
        }
        if (!skip_json_value(j, i)) break;
        skip_ws(j, i);
        if (i < j.size() && j[i] == ',') ++i;
    }
    return std::string(def);
}

std::string wstring_to_utf8(const std::wstring& ws) {
    if (ws.empty()) return {};
    int needed = WideCharToMultiByte(CP_UTF8, 0, ws.data(), static_cast<int>(ws.size()), nullptr, 0, nullptr, nullptr);
    if (needed <= 0) return {};
    std::string out(static_cast<size_t>(needed), '\0');
    WideCharToMultiByte(CP_UTF8, 0, ws.data(), static_cast<int>(ws.size()), out.data(), needed, nullptr, nullptr);
    return out;
}

std::string to_file_url(const fs::path& p) {
    std::string s = wstring_to_utf8(p.wstring());
    for (char& ch : s) {
        if (ch == '\\') ch = '/';
    }
    // Strip Windows extended path prefix `//?/` if present
    if (s.rfind("//?/", 0) == 0) {
        s.erase(0, 4);
    }
    std::string out = "file:///";
    out.reserve(s.size() + 24);
    static const char kHex[] = "0123456789ABCDEF";
    for (size_t idx = 0; idx < s.size(); ++idx) {
        unsigned char c = static_cast<unsigned char>(s[idx]);
        bool is_drive_colon = (idx == 1 && c == ':' && std::isalpha(static_cast<unsigned char>(s[0])));
        bool is_unreserved = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')
            || c == '-' || c == '_' || c == '.' || c == '~' || c == '/';
        if (is_unreserved || is_drive_colon) {
            out.push_back(static_cast<char>(c));
        } else {
            // Percent-encode space, '#', '?', '%', '&', '+', and all non-ASCII UTF-8 bytes (>= 0x80)
            out.push_back('%');
            out.push_back(kHex[(c >> 4) & 0x0Fu]);
            out.push_back(kHex[c & 0x0Fu]);
        }
    }
    return out;
}

bool check_rgvi_coexistence() {
    if (GetModuleHandleW(L"rgvi-phone.asi") != nullptr) return true;
    auto mod_dir = get_module_dir();
    if (!mod_dir.empty()) {
        std::error_code ec;
        if (fs::exists(mod_dir / "rgvi-phone.asi", ec)) return true;
        if (fs::exists(mod_dir / "rgvi-phone" / "rgvi-phone.asi", ec)) return true;
    }
    return false;
}

// ---------------------------------------------------------------------------
// Out-of-process WebView2 Host IPC (`vicefix_phone_host.exe`)
// ---------------------------------------------------------------------------
std::wstring pipe_name_w() {
    return L"\\\\.\\pipe\\ViceFixPhone_" + std::to_wstring(GetCurrentProcessId());
}

std::wstring shm_name_w() {
    return L"Local\\ViceFixPhoneFB_" + std::to_wstring(GetCurrentProcessId());
}

void send_pipe_line(const std::string& json_line) {
    std::lock_guard<std::mutex> lk(g_pipe_write_mtx);
    if (g_pipe == INVALID_HANDLE_VALUE || !g_pipe_connected.load()) return;
    std::string msg = json_line + "\n";
    DWORD written = 0;
    WriteFile(g_pipe, msg.data(), static_cast<DWORD>(msg.size()), &written, nullptr);
}

bool ensure_shm() {
    if (g_shm_view != nullptr) return true;
    auto name = shm_name_w();
    g_shm_handle = CreateFileMappingW(
        INVALID_HANDLE_VALUE, nullptr, PAGE_READWRITE, 0,
        static_cast<DWORD>(kFbTotalBytes), name.c_str());
    if (!g_shm_handle) return false;
    g_shm_view = static_cast<uint8_t*>(
        MapViewOfFile(g_shm_handle, FILE_MAP_ALL_ACCESS, 0, 0, kFbTotalBytes));
    if (!g_shm_view) {
        CloseHandle(g_shm_handle);
        g_shm_handle = nullptr;
        return false;
    }
    auto* hdr = reinterpret_cast<PhoneFbHeader*>(g_shm_view);
    hdr->magic = kFbMagic;
    hdr->width = kFbWidth;
    hdr->height = kFbHeight;
    hdr->seq.store(0, std::memory_order_relaxed);
    hdr->active_slot = 0;
    return true;
}

fs::path find_host_exe() {
    auto mod_dir = get_module_dir();
    std::error_code ec;
    const fs::path candidates[] = {
        mod_dir / "vicefix_phone_host.exe",
        mod_dir / "vicefix_phone" / "vicefix_phone_host.exe",
        mod_dir.parent_path() / "vicefix_phone_host.exe",
    };
    for (const auto& c : candidates) {
        if (!c.empty() && fs::exists(c, ec)) return c;
    }
    return {};
}

void set_host_error(std::string msg) {
    std::lock_guard<std::mutex> lk(g_state_mtx);
    g_host_error = std::move(msg);
}

void ipc_worker_loop() {
    auto pname = pipe_name_w();
    while (g_ipc_running.load()) {
        HANDLE h = CreateNamedPipeW(
            pname.c_str(),
            PIPE_ACCESS_DUPLEX,
            PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT,
            1, 65536, 65536, 0, nullptr);
        if (h == INVALID_HANDLE_VALUE) {
            Sleep(250);
            continue;
        }
        BOOL ok = ConnectNamedPipe(h, nullptr) ? TRUE : (GetLastError() == ERROR_PIPE_CONNECTED);
        if (!ok || !g_ipc_running.load()) {
            CloseHandle(h);
            continue;
        }
        {
            std::lock_guard<std::mutex> lk(g_pipe_write_mtx);
            g_pipe = h;
            g_pipe_connected.store(true);
        }

        // If an app is already open when host connects, push open command right away
        {
            std::lock_guard<std::mutex> lk(g_state_mtx);
            if (g_app_open.load() && !g_active_app_id.empty()) {
                for (const auto& a : g_apps) {
                    if (a.id == g_active_app_id) {
                        std::string cmd = "{\"cmd\":\"open\",\"app\":\"" + json_escape(a.id)
                            + "\",\"url\":\"" + json_escape(to_file_url(fs::path(a.entry_abs))) + "\"}";
                        send_pipe_line(cmd);
                        break;
                    }
                }
            }
        }

        std::string accum;
        char buf[4096];
        while (g_ipc_running.load()) {
            DWORD avail = 0;
            if (!PeekNamedPipe(h, nullptr, 0, nullptr, &avail, nullptr)) break;
            if (avail == 0) {
                Sleep(6);
                continue;
            }
            DWORD got = 0;
            if (!ReadFile(h, buf, sizeof(buf), &got, nullptr) || got == 0) break;
            accum.append(buf, got);
            size_t nl = 0;
            while ((nl = accum.find('\n')) != std::string::npos) {
                std::string line = accum.substr(0, nl);
                if (!line.empty() && line.back() == '\r') line.pop_back();
                accum.erase(0, nl + 1);
                if (!line.empty()) {
                    std::lock_guard<std::mutex> lk(g_incoming_mtx);
                    g_incoming_lines.push(std::move(line));
                }
            }
        }

        {
            std::lock_guard<std::mutex> lk(g_pipe_write_mtx);
            g_pipe_connected.store(false);
            g_pipe = INVALID_HANDLE_VALUE;
        }
        DisconnectNamedPipe(h);
        CloseHandle(h);
    }
}

void ensure_host_running() {
    if (!ensure_shm()) {
        set_host_error("Shared framebuffer init failed");
        log_msg(VISE_LOG_ERROR, "[vicefix-phone] failed to create shared framebuffer");
        return;
    }
    if (!g_ipc_running.load()) {
        g_ipc_running.store(true);
        g_ipc_thread = std::thread(ipc_worker_loop);
    }
    if (g_child_proc != nullptr) {
        DWORD code = 0;
        if (GetExitCodeProcess(g_child_proc, &code) && code == STILL_ACTIVE) return;
        CloseHandle(g_child_proc);
        g_child_proc = nullptr;
        g_host_respawns += 1;
        log_msg(VISE_LOG_WARN, "[vicefix-phone] vicefix_phone_host.exe exited unexpectedly (code " + std::to_string(code) + ")");
        if (g_host_respawns > 3) {
            set_host_error("WebView2 host crashed — install Microsoft Edge WebView2 Runtime");
            return;
        }
    }

    uint64_t t = now_ms();
    if (g_last_host_spawn_ms != 0 && (t - g_last_host_spawn_ms) < 1500u) return;
    g_last_host_spawn_ms = t;

    auto exe = find_host_exe();
    if (exe.empty()) {
        set_host_error("vicefix_phone_host.exe missing in plugins/");
        log_msg(VISE_LOG_ERROR, "[vicefix-phone] vicefix_phone_host.exe not found next to vicefix_phone.asi");
        return;
    }
    std::wstring cmd = L"\"" + exe.wstring() + L"\" --pipe \"" + pipe_name_w()
        + L"\" --shm \"" + shm_name_w() + L"\" --pid " + std::to_wstring(GetCurrentProcessId())
        + L" --w " + std::to_wstring(kFbWidth) + L" --h " + std::to_wstring(kFbHeight);
    STARTUPINFOW si{};
    si.cb = sizeof(si);
    si.dwFlags = STARTF_USESHOWWINDOW;
    si.wShowWindow = SW_HIDE;
    PROCESS_INFORMATION pi{};
    std::vector<wchar_t> cmd_mut(cmd.begin(), cmd.end());
    cmd_mut.push_back(L'\0');
    if (CreateProcessW(exe.c_str(), cmd_mut.data(), nullptr, nullptr, FALSE,
                       CREATE_NO_WINDOW | DETACHED_PROCESS, nullptr,
                       exe.parent_path().c_str(), &si, &pi)) {
        CloseHandle(pi.hThread);
        g_child_proc = pi.hProcess;
        set_host_error("");
        log_msg(VISE_LOG_INFO, "[vicefix-phone] launched out-of-process HiDPI WebView2 host (540x960)");
    } else {
        set_host_error("Failed to launch vicefix_phone_host.exe");
        log_msg(VISE_LOG_ERROR, "[vicefix-phone] failed to launch vicefix_phone_host.exe");
    }
}

// ---------------------------------------------------------------------------
// App Scanning & VISE Tile Registration
// ---------------------------------------------------------------------------
void scan_and_register_apps() {
    if (g_apps_scanned) return;
    if (!gui_has(g_gui.picture_load, offsetof(vise_gameui_api_v1, picture_load)) ||
        !gui_has(g_gui.phone_app_add, offsetof(vise_gameui_api_v1, phone_app_add))) {
        return;
    }
    auto mod_dir = get_module_dir();
    if (mod_dir.empty()) return;
    fs::path bin_dir = mod_dir.parent_path();
    fs::path scripts_dir = bin_dir / "scripts";

    const std::string roots[] = {
        "real_garages_phone/apps",
        "vicefix_phone/apps",
    };

    // Exact 5-app order on the 3D phone home grid (Garages, Properties, Motors, Marine, Aviation)
    const std::vector<std::string> preferred = {
        "sunshine", "leonida-realty", "leonida-motors", "leonida-marine", "leonida-aviation"
    };

    std::vector<RegisteredApp> found;
    auto seen_id = [&](const std::string& id) {
        for (const auto& a : found) if (a.id == id) return true;
        return false;
    };

    std::error_code ec;
    for (const auto& rel_root : roots) {
        fs::path dir = scripts_dir / rel_root;
        if (!fs::exists(dir, ec) || !fs::is_directory(dir, ec)) continue;
        for (const auto& ent : fs::directory_iterator(dir, ec)) {
            if (!ent.is_directory(ec)) continue;
            std::string id = ent.path().filename().string();
            if (id.empty() || id[0] == '.' || seen_id(id)) continue;
            // Skip retired boat-shop duplicates if leftover
            if (id == "vicegarageboats_hoes" || id == "vicegarageboats_shop") continue;
            fs::path manifest = ent.path() / "app.json";
            if (!fs::exists(manifest, ec)) continue;

            std::ifstream f(manifest);
            std::stringstream ss;
            ss << f.rdbuf();
            std::string txt = ss.str();

            std::string label = j_get_str(txt, "label", id);
            std::string entry = j_get_str(txt, "entry", "index.html");
            std::string icon  = j_get_str(txt, "icon", "icon.png");
            fs::path entry_p = ent.path() / entry;
            fs::path icon_p  = ent.path() / icon;
            if (!fs::exists(entry_p, ec) || !fs::exists(icon_p, ec)) continue;

            RegisteredApp app;
            app.id = id;
            app.label = label;
            app.entry_abs = fs::absolute(entry_p, ec).string();
            app.icon_rel = rel_root + "/" + id + "/" + icon;
            found.push_back(std::move(app));
        }
    }

    auto rank = [&](const std::string& id) -> int {
        for (size_t i = 0; i < preferred.size(); ++i) {
            if (preferred[i] == id) return static_cast<int>(i);
        }
        return 100;
    };
    std::sort(found.begin(), found.end(), [&](const RegisteredApp& a, const RegisteredApp& b) {
        int ra = rank(a.id), rb = rank(b.id);
        if (ra != rb) return ra < rb;
        return a.id < b.id;
    });

    for (auto& app : found) {
        std::string key_name = "vf_phone_" + app.id;
        uint64_t key = 0;
        vise_status_t st = g_gui.picture_load(g_gui.ctx, app.icon_rel.c_str(), key_name.c_str(), &key);
        if (st != VISE_OK || key == 0) {
            log_msg(VISE_LOG_WARN, "[vicefix-phone] picture_load failed for " + app.icon_rel);
            continue;
        }
        app.icon_key = key;
        uint32_t tile_id = 0;
        st = g_gui.phone_app_add(g_gui.ctx, app.id.c_str(), app.label.c_str(), app.icon_key, &tile_id);
        if ((st == VISE_OK || st == VISE_ERR_UNAVAILABLE) && tile_id != 0) {
            app.tile_id = tile_id;
            app.registered = true;
            log_msg(VISE_LOG_INFO, "[vicefix-phone] registered 3D phone tile '" + app.label + "' (" + app.id + ")");
        }
    }

    g_apps = std::move(found);
    g_apps_scanned = true;
    // Pre-warm out-of-process HiDPI WebView2 host in background so app launches render instantly (<80ms)!
    if (!g_apps.empty()) {
        ensure_host_running();
    }
}

// ---------------------------------------------------------------------------
// Native 3D Handset Screen Render-Target Driver (Script Thread)
// Draws our 540x960 WebView2 RGBA8888 texture directly onto GTA VI's physical
// 3D handset glass (perspective-correct, thumb/hand in front, 16:9 & 21:9!).
// ---------------------------------------------------------------------------
static bool native_ent_exists(EntHandle e) {
    if (!e.valid() || !g_host || !g_host->invoke_native) return false;
    vise_native_ctx_v1 c{}; c.size = sizeof(c); c.arg_count = 2;
    c.args[0] = e.lo; c.args[1] = e.hi;
    return g_host->invoke_native(g_host->ctx, kHashDoesEntityExist, &c) == VISE_OK
        && c.return_count > 0 && (c.returns[0] & 0xFFu) != 0;
}

static EntHandle find_handset_entity() {
    if (!g_host || !g_host->invoke_native) return {};
    vise_native_ctx_v1 cp{}; cp.size = sizeof(cp); cp.arg_count = 0;
    if (g_host->invoke_native(g_host->ctx, kHashPlayerPedId, &cp) != VISE_OK || cp.return_count < 2) return {};
    EntHandle ped{cp.returns[0], cp.returns[1]};
    if (!native_ent_exists(ped)) return {};

    vise_native_ctx_v1 cm{}; cm.size = sizeof(cm); cm.arg_count = 2;
    cm.args[0] = ped.lo; cm.args[1] = ped.hi;
    if (g_host->invoke_native(g_host->ctx, kHashGetPhoneModelForPed, &cm) != VISE_OK || cm.return_count == 0) return {};
    uint32_t phone_model = static_cast<uint32_t>(cm.returns[0] & 0xFFFFFFFFu);
    if (phone_model == 0) return {};

    for (uint64_t nh : { kHashGetEntAttachedRightHand, kHashGetEntAttachedLeftHand }) {
        vise_native_ctx_v1 ce{}; ce.size = sizeof(ce); ce.arg_count = 2;
        ce.args[0] = ped.lo; ce.args[1] = ped.hi;
        if (g_host->invoke_native(g_host->ctx, nh, &ce) == VISE_OK && ce.return_count >= 2) {
            EntHandle e{ce.returns[0], ce.returns[1]};
            if (!native_ent_exists(e)) continue;
            vise_native_ctx_v1 gm{}; gm.size = sizeof(gm); gm.arg_count = 2;
            gm.args[0] = e.lo; gm.args[1] = e.hi;
            if (g_host->invoke_native(g_host->ctx, kHashGetEntityModel, &gm) == VISE_OK && gm.return_count > 0) {
                if (static_cast<uint32_t>(gm.returns[0] & 0xFFFFFFFFu) == phone_model) return e;
            }
        }
    }
    return {};
}

static int32_t get_entity_rt_id(EntHandle e) {
    vise_native_ctx_v1 c{}; c.size = sizeof(c); c.arg_count = 3;
    c.args[0] = e.lo; c.args[1] = e.hi; c.args[2] = 0u;
    if (g_host->invoke_native(g_host->ctx, kHashGetEntityRenderTargetId, &c) == VISE_OK && c.return_count > 0) {
        return static_cast<int32_t>(c.returns[0] & 0xFFFFFFFFu);
    }
    return 0;
}

static void set_entity_rt_id(EntHandle e, int32_t rt_id) {
    vise_native_ctx_v1 c{}; c.size = sizeof(c); c.arg_count = 4;
    c.args[0] = e.lo; c.args[1] = e.hi; c.args[2] = 0u; c.args[3] = static_cast<uint64_t>(static_cast<uint32_t>(rt_id));
    g_host->invoke_native(g_host->ctx, kHashUpdateRenderTargetOnEntity, &c);
}

static void build_splash_rgba(std::vector<uint8_t>& out) {
    out.resize(kFbFrameBytes);
    const uint32_t hdr_h = static_cast<uint32_t>(kFbHeight * 0.10f);
    for (uint32_t y = 0; y < kFbHeight; ++y) {
        uint8_t r = 232, g = 230, b = 226; // #E8E6E2 warm alabaster
        if (y < hdr_h) { r = 30; g = 27; b = 58; } // #1E1B3A navy
        else if (y < hdr_h + 4) { r = 255; g = 182; b = 39; } // #FFB627 sun
        else if (y < hdr_h + 8) { r = 244; g = 123; b = 32; } // #F47B20 orange
        else if (y < hdr_h + 12) { r = 224; g = 69; b = 123; } // #E0457B pink
        uint8_t* row = out.data() + static_cast<size_t>(y) * kFbWidth * 4u;
        for (uint32_t x = 0; x < kFbWidth; ++x) {
            row[x * 4 + 0] = r; row[x * 4 + 1] = g; row[x * 4 + 2] = b; row[x * 4 + 3] = 255;
        }
    }
}

static void upload_latest_frame_to_txd() {
    if (!gui_has(g_gui.picture_rgba, offsetof(vise_gameui_api_v1, picture_rgba))) return;
    static const char* kTexName = "vf_phone_live";
    if (g_rt.pic_hash == 0) g_rt.pic_hash = joaat_lower(kTexName);

    bool pulled = false;
    if (g_shm_view != nullptr) {
        auto* hdr = reinterpret_cast<PhoneFbHeader*>(g_shm_view);
        if (hdr->magic == kFbMagic && hdr->width == kFbWidth && hdr->height == kFbHeight) {
            uint32_t seq1 = hdr->seq.load(std::memory_order_acquire);
            if (seq1 != 0 && (seq1 & 1u) == 0 && seq1 != g_rt.uploaded_seq) {
                uint32_t slot = hdr->active_slot & 1u;
                const uint8_t* src = g_shm_view + sizeof(PhoneFbHeader) + slot * kFbFrameBytes;
                if (g_rt.upload_rgba.size() != kFbFrameBytes) g_rt.upload_rgba.resize(kFbFrameBytes);
                std::memcpy(g_rt.upload_rgba.data(), src, kFbFrameBytes);
                uint32_t seq2 = hdr->seq.load(std::memory_order_acquire);
                if (seq1 == seq2) {
                    uint64_t key = 0;
                    if (g_gui.picture_rgba(g_gui.ctx, kTexName, kFbWidth, kFbHeight,
                                           g_rt.upload_rgba.data(), kFbFrameBytes, &key) == VISE_OK && key != 0) {
                        g_rt.pic_key = key;
                        g_rt.uploaded_seq = seq1;
                        g_rt.has_uploaded_frame = true;
                        pulled = true;
                    }
                }
            }
        }
    }
    if (!pulled && g_rt.pic_key == 0) {
        build_splash_rgba(g_rt.upload_rgba);
        uint64_t key = 0;
        if (g_gui.picture_rgba(g_gui.ctx, kTexName, kFbWidth, kFbHeight,
                               g_rt.upload_rgba.data(), kFbFrameBytes, &key) == VISE_OK && key != 0) {
            g_rt.pic_key = key;
        }
    }
}

static void tick_handset_rt_give_back() {
    if (g_rt.rt_id <= 0 || !g_host || !g_host->invoke_native) {
        g_rt.closing = false;
        g_handset_3d_attached.store(false, std::memory_order_release);
        return;
    }
    uint64_t now = now_ms();
    if (g_rt.give_back_start_ms == 0) g_rt.give_back_start_ms = now;
    bool overdue = (now - g_rt.give_back_start_ms) > 1800u;

    if (g_rt.attached && native_ent_exists(g_rt.entity) && !overdue) {
        int32_t cur = get_entity_rt_id(g_rt.entity);
        if (!g_rt.restoring && g_rt.orig_rt > 0) {
            set_entity_rt_id(g_rt.entity, g_rt.orig_rt);
            g_rt.restoring = true;
            cur = get_entity_rt_id(g_rt.entity);
        }
        if (g_rt.restoring && cur != g_rt.orig_rt) return;
    }
    if (g_rt.settle_until_ms == 0) {
        g_rt.settle_until_ms = now + 450u;
        return;
    }
    if (now < g_rt.settle_until_ms) return;

    vise_native_ctx_v1 cd{}; cd.size = sizeof(cd); cd.arg_count = 1;
    cd.args[0] = static_cast<uint64_t>(static_cast<uint32_t>(g_rt.rt_id));
    g_host->invoke_native(g_host->ctx, kHashDeallocateRenderTarget, &cd);
    g_rt.rt_id = 0;
    g_rt.orig_rt = 0;
    g_rt.entity = {};
    g_rt.attached = false;
    g_rt.confirmed = false;
    g_rt.closing = false;
    g_rt.restoring = false;
    g_rt.draws = 0;
    g_rt.settle_until_ms = 0;
    g_rt.give_back_start_ms = 0;
    g_handset_3d_attached.store(false, std::memory_order_release);
}

static void tick_handset_rt_render() {
    if (!g_host || !g_host->invoke_native) return;
    if (g_rt.closing) {
        tick_handset_rt_give_back();
        return;
    }
    if (!g_app_open.load(std::memory_order_acquire)) return;

    upload_latest_frame_to_txd();
    if (g_rt.pic_key == 0) return;

    EntHandle e = find_handset_entity();
    if (!e.valid()) return;

    if (g_rt.entity.valid() && g_rt.entity != e) {
        if (g_rt.attached && native_ent_exists(g_rt.entity) && g_rt.orig_rt > 0) {
            set_entity_rt_id(g_rt.entity, g_rt.orig_rt);
        }
        g_rt.entity = e;
        g_rt.orig_rt = 0;
        g_rt.attached = false;
        g_rt.confirmed = false;
        g_rt.draws = 0;
        g_handset_3d_attached.store(false, std::memory_order_release);
    }

    if (g_rt.rt_id <= 0) {
        vise_native_ctx_v1 ca{}; ca.size = sizeof(ca); ca.arg_count = 4;
        ca.args[0] = kFbWidth;
        ca.args[1] = kFbHeight;
        ca.args[2] = 28u; // RGBA8888 render target format
        ca.args[3] = 0u;
        if (g_host->invoke_native(g_host->ctx, kHashAllocateRenderTarget, &ca) == VISE_OK && ca.return_count > 0) {
            int32_t id = static_cast<int32_t>(ca.returns[0] & 0xFFFFFFFFu);
            if (id > 0) {
                g_rt.rt_id = id;
                g_rt.entity = e;
                g_rt.draws = 0;
            }
        }
    }
    if (g_rt.rt_id <= 0) return;

    if (g_rt.draws >= 3) {
        if (!g_rt.attached) {
            int32_t orig = get_entity_rt_id(e);
            if (orig > 0 && orig != g_rt.rt_id) {
                g_rt.orig_rt = orig;
                g_rt.attached = true;
                set_entity_rt_id(e, g_rt.rt_id);
                g_handset_3d_attached.store(true, std::memory_order_release);
            }
        } else {
            int32_t cur = get_entity_rt_id(e);
            if (cur == g_rt.rt_id) {
                g_rt.confirmed = true;
                g_handset_3d_attached.store(true, std::memory_order_release);
            }
        }
    }

    // Draw our TxdStore WebView2 texture directly into the 3D handset's own render target!
    int32_t def_rt = 1;
    {
        vise_native_ctx_v1 cd{}; cd.size = sizeof(cd); cd.arg_count = 0;
        if (g_host->invoke_native(g_host->ctx, kHashGetDefaultScriptRtId, &cd) == VISE_OK && cd.return_count > 0) {
            def_rt = static_cast<int32_t>(cd.returns[0] & 0xFFFFFFFFu);
        }
    }
    {
        vise_native_ctx_v1 cs{}; cs.size = sizeof(cs); cs.arg_count = 1;
        cs.args[0] = static_cast<uint64_t>(static_cast<uint32_t>(g_rt.rt_id));
        g_host->invoke_native(g_host->ctx, kHashSetTextRenderId, &cs);
    }
    {
        // GRAPHICS::_DRAW_SCRIPT_SPRITE_WITH_UV("u64,u32,f32,f32,f32,f32,f32,i32,i32,i32,i32,f32,f32,f32,f32->")
        vise_native_ctx_v1 sp{}; sp.size = sizeof(sp); sp.arg_count = 15;
        sp.args[0]  = g_rt.pic_key;
        sp.args[1]  = static_cast<uint64_t>(g_rt.pic_hash);
        sp.args[2]  = f32_cell(0.5f);
        sp.args[3]  = f32_cell(0.5f);
        sp.args[4]  = f32_cell(1.0f);
        sp.args[5]  = f32_cell(1.0f);
        sp.args[6]  = f32_cell(0.0f);
        sp.args[7]  = 255u;
        sp.args[8]  = 255u;
        sp.args[9]  = 255u;
        sp.args[10] = 255u;
        sp.args[11] = f32_cell(0.0f);
        sp.args[12] = f32_cell(0.0f);
        sp.args[13] = f32_cell(1.0f);
        sp.args[14] = f32_cell(1.0f);
        g_host->invoke_native(g_host->ctx, kHashDrawScriptSpriteWithUv, &sp);
    }
    {
        vise_native_ctx_v1 cr{}; cr.size = sizeof(cr); cr.arg_count = 1;
        cr.args[0] = static_cast<uint64_t>(static_cast<uint32_t>(def_rt));
        g_host->invoke_native(g_host->ctx, kHashSetTextRenderId, &cr);
    }
    ++g_rt.draws;
}

void open_phone_app(const RegisteredApp& app) {
    ensure_mouse_hook();
    g_host_respawns = 0;
    ensure_host_running();
    {
        std::lock_guard<std::mutex> lk(g_state_mtx);
        g_active_app_id = app.id;
        g_active_app_label = app.label;
    }
    g_active_tile_id.store(app.tile_id);
    g_app_open.store(true);
    g_has_frame = false;
    g_rt.closing = false;
    g_rt.restoring = false;
    g_rt.settle_until_ms = 0;
    g_rt.give_back_start_ms = 0;
    g_rt.uploaded_seq = 0;
    g_rt.has_uploaded_frame = false;
    g_wheel_accum.store(0, std::memory_order_relaxed);
    g_prev_lmb = (GetAsyncKeyState(VK_LBUTTON) & 0x8000) != 0;
    g_prev_rmb = (GetAsyncKeyState(VK_RBUTTON) & 0x8000) != 0;
    g_prev_ok = (GetAsyncKeyState(VK_RETURN) & 0x8000) != 0;
    g_prev_back = (GetAsyncKeyState(VK_ESCAPE) & 0x8000) != 0;
    g_open_grace_until_ms = now_ms() + 300u;

    if (gui_has(g_gui.phone_overlay_set, offsetof(vise_gameui_api_v1, phone_overlay_set))) {
        g_gui.phone_overlay_set(g_gui.ctx, app.tile_id, 1, app.label.c_str());
    }
    emit_phone_state_event(true, app.id);

    std::string cmd = "{\"cmd\":\"open\",\"app\":\"" + json_escape(app.id)
        + "\",\"url\":\"" + json_escape(to_file_url(fs::path(app.entry_abs))) + "\"}";
    send_pipe_line(cmd);
}

void close_phone_app() {
    if (!g_app_open.exchange(false)) return;
    uint32_t tid = g_active_tile_id.exchange(0);
    if (tid != 0 && gui_has(g_gui.phone_overlay_set, offsetof(vise_gameui_api_v1, phone_overlay_set))) {
        g_gui.phone_overlay_set(g_gui.ctx, tid, 0, "");
    }
    emit_phone_state_event(false, "");
    send_pipe_line("{\"cmd\":\"hide\"}");
    if (g_rt.rt_id > 0) {
        g_rt.closing = true;
        g_rt.give_back_start_ms = now_ms();
    }
    g_wheel_accum.store(0, std::memory_order_relaxed);
    g_last_rstick = 0.0f;
    std::lock_guard<std::mutex> lk(g_state_mtx);
    g_active_app_id.clear();
    g_active_app_label.clear();
}

// ---------------------------------------------------------------------------
// VISE Event Subscribers (ONLY 2 slots total!)
// ---------------------------------------------------------------------------
void VISE_CALL on_rgvi_reply(void*, vise_str_view_t, vise_str_view_t payload) {
    if (!g_app_open.load() || payload.len == 0) return;
    std::string cmd = "{\"cmd\":\"reply\",\"payload\":";
    cmd.append(payload.data, payload.len);
    cmd.push_back('}');
    send_pipe_line(cmd);
}

void VISE_CALL on_rgvi_to_page(void*, vise_str_view_t, vise_str_view_t payload) {
    if (!g_app_open.load() || payload.len == 0) return;
    std::string cmd = "{\"cmd\":\"to_page\",\"payload\":";
    cmd.append(payload.data, payload.len);
    cmd.push_back('}');
    send_pipe_line(cmd);
}

// ---------------------------------------------------------------------------
// Multi-Input Polling for Active Phone App (KBM, Mouse Pointer/Wheel, Gamepad + Right-Stick)
// ---------------------------------------------------------------------------
bool fire_repeat(InputRepeat& st, bool down, uint64_t t) {
    if (!down) {
        st.prev = false;
        st.next_ms = 0;
        return false;
    }
    if (!st.prev) {
        st.prev = true;
        st.next_ms = t + 340u;
        return true;
    }
    if (t >= st.next_ms) {
        st.next_ms = t + 110u;
        return true;
    }
    return false;
}

void poll_phone_input() {
    uint64_t t = now_ms();
    if (t < g_open_grace_until_ms) return;

    // Only accept OS keyboard/mouse input when our game window is foreground
    HWND fg = GetForegroundWindow();
    DWORD fg_pid = 0;
    if (fg) GetWindowThreadProcessId(fg, &fg_pid);
    bool kbd_ok = (fg_pid == GetCurrentProcessId());

    bool up = false, dn = false, lt = false, rt = false, ok = false, bk = false;
    if (kbd_ok) {
        up = (GetAsyncKeyState(VK_UP) & 0x8000) != 0;
        dn = (GetAsyncKeyState(VK_DOWN) & 0x8000) != 0;
        lt = (GetAsyncKeyState(VK_LEFT) & 0x8000) != 0;
        rt = (GetAsyncKeyState(VK_RIGHT) & 0x8000) != 0;
        ok = (GetAsyncKeyState(VK_RETURN) & 0x8000) != 0;
        // NR-18: NEVER bind VK_BACK (collides with MFGUnlocker.dll); use ESC + RMB + B/Circle!
        bk = (GetAsyncKeyState(VK_ESCAPE) & 0x8000) != 0;

        // Mouse Pointer Hover, Click, RMB-Back, and Wheel Scroll
        bool lmb = (GetAsyncKeyState(VK_LBUTTON) & 0x8000) != 0;
        bool rmb = (GetAsyncKeyState(VK_RBUTTON) & 0x8000) != 0;
        int wheel = g_wheel_accum.exchange(0, std::memory_order_relaxed);

        PhoneScreenRect sr{};
        {
            std::lock_guard<std::mutex> lk(g_rect_mtx);
            sr = g_screen_rect;
        }
        if (sr.valid && sr.w > 10.0f && sr.h > 10.0f && fg != nullptr) {
            POINT pt{};
            RECT rc{};
            if (GetCursorPos(&pt) && ScreenToClient(fg, &pt) && GetClientRect(fg, &rc)) {
                float cw = static_cast<float>(std::max<LONG>(1, rc.right - rc.left));
                float ch = static_cast<float>(std::max<LONG>(1, rc.bottom - rc.top));
                float mx = static_cast<float>(pt.x) * (sr.vp_w / cw);
                float my = static_cast<float>(pt.y) * (sr.vp_h / ch);
                bool inside = (mx >= sr.x && mx <= sr.x + sr.w && my >= sr.y && my <= sr.y + sr.h);
                if (inside) {
                    float nx = std::clamp((mx - sr.x) / sr.w, 0.0f, 1.0f);
                    float ny = std::clamp((my - sr.y) / sr.h, 0.0f, 1.0f);
                    if ((std::fabs(nx - g_last_ptr_nx) > 0.006f || std::fabs(ny - g_last_ptr_ny) > 0.006f)
                        && (t - g_last_ptr_move_ms) >= 33u) {
                        g_last_ptr_nx = nx;
                        g_last_ptr_ny = ny;
                        g_last_ptr_move_ms = t;
                        char pbuf[128];
                        std::snprintf(pbuf, sizeof(pbuf),
                                      "{\"cmd\":\"pointer\",\"type\":\"move\",\"x\":%.4f,\"y\":%.4f}", nx, ny);
                        send_pipe_line(pbuf);
                    }
                    if (lmb && !g_prev_lmb) {
                        char pbuf[128];
                        std::snprintf(pbuf, sizeof(pbuf),
                                      "{\"cmd\":\"pointer\",\"type\":\"click\",\"x\":%.4f,\"y\":%.4f}", nx, ny);
                        send_pipe_line(pbuf);
                    }
                }
            }
        }
        if (wheel != 0) {
            char wbuf[96];
            // Positive wheel = scroll up (negative dy); 72 CSS px per notch
            std::snprintf(wbuf, sizeof(wbuf), "{\"cmd\":\"pointer\",\"type\":\"wheel\",\"dy\":%d}", -wheel * 72);
            send_pipe_line(wbuf);
        }
        if (rmb && !g_prev_rmb) {
            bk = true;
        }
        g_prev_lmb = lmb;
        g_prev_rmb = rmb;
    }

    // XInput Controller (D-pad, Left-Stick, A/B, and smooth Right-Stick scrolling)
    XINPUT_STATE xs{};
    if (XInputGetState(0, &xs) == ERROR_SUCCESS) {
        WORD b = xs.Gamepad.wButtons;
        up = up || (b & XINPUT_GAMEPAD_DPAD_UP) || (xs.Gamepad.sThumbLY > 16000);
        dn = dn || (b & XINPUT_GAMEPAD_DPAD_DOWN) || (xs.Gamepad.sThumbLY < -16000);
        lt = lt || (b & XINPUT_GAMEPAD_DPAD_LEFT) || (xs.Gamepad.sThumbLX < -16000);
        rt = rt || (b & XINPUT_GAMEPAD_DPAD_RIGHT) || (xs.Gamepad.sThumbLX > 16000);
        ok = ok || ((b & XINPUT_GAMEPAD_A) != 0);
        bk = bk || ((b & XINPUT_GAMEPAD_B) != 0);

        float ry = std::clamp(static_cast<float>(xs.Gamepad.sThumbRY) / 32767.0f, -1.0f, 1.0f);
        constexpr float kDead = 0.20f;
        float speed = 0.0f;
        if (std::fabs(ry) >= kDead) {
            float push = (std::fabs(ry) - kDead) / (1.0f - kDead);
            speed = (ry > 0.0f ? -1.0f : 1.0f) * push * push;
        }
        speed = std::round(speed * 100.0f) / 100.0f;
        if (speed != 0.0f && (t - g_last_rstick_ms) >= 32u) {
            g_last_rstick_ms = t;
            g_last_rstick = speed;
            char sbuf[128];
            std::snprintf(sbuf, sizeof(sbuf), "{\"cmd\":\"scroll\",\"dy\":%.2f}", speed * 26.0f);
            send_pipe_line(sbuf);
            std::snprintf(sbuf, sizeof(sbuf),
                          "{\"cmd\":\"to_page\",\"payload\":{\"name\":\"leonida.stick\",\"v\":%.2f}}", speed);
            send_pipe_line(sbuf);
        } else if (speed == 0.0f && g_last_rstick != 0.0f) {
            g_last_rstick = 0.0f;
            send_pipe_line("{\"cmd\":\"to_page\",\"payload\":{\"name\":\"leonida.stick\",\"v\":0}}");
        }
    }

    if (fire_repeat(g_in_up, up, t))    send_pipe_line("{\"cmd\":\"nav\",\"dir\":\"up\"}");
    if (fire_repeat(g_in_down, dn, t))  send_pipe_line("{\"cmd\":\"nav\",\"dir\":\"down\"}");
    if (fire_repeat(g_in_left, lt, t))  send_pipe_line("{\"cmd\":\"nav\",\"dir\":\"left\"}");
    if (fire_repeat(g_in_right, rt, t)) send_pipe_line("{\"cmd\":\"nav\",\"dir\":\"right\"}");

    if (ok && !g_prev_ok)   send_pipe_line("{\"cmd\":\"nav\",\"dir\":\"ok\"}");
    if (bk && !g_prev_back) send_pipe_line("{\"cmd\":\"nav\",\"dir\":\"back\"}");
    g_prev_ok = ok;
    g_prev_back = bk;
}

// ---------------------------------------------------------------------------
// Script Thread Tick
// ---------------------------------------------------------------------------
void VISE_CALL on_tick(void*, double) {
    if (g_yield_to_rgvi || g_shutting_down.load()) return;

    if (!g_initialized_standalone) {
        if (check_rgvi_coexistence()) {
            g_yield_to_rgvi = true;
            log_msg(VISE_LOG_INFO, "[vicefix-phone] rgvi-phone.asi detected; yielding cleanly for coexistence (0 slots used)");
            return;
        }
        if (!ensure_gameui()) return;
        g_initialized_standalone = true;
        init_blocked_controls();
        if (g_host && g_host->subscribe_event) {
            g_host->subscribe_event(g_host->ctx, {"rgvi_phone.reply", 16}, on_rgvi_reply, nullptr, &g_sub_reply);
            g_host->subscribe_event(g_host->ctx, {"rgvi_phone.to_page", 18}, on_rgvi_to_page, nullptr, &g_sub_to_page);
        }
        scan_and_register_apps();
    }

    if (!g_apps_scanned) {
        scan_and_register_apps();
    }

    // Drain messages from out-of-process WebView2 host
    for (;;) {
        std::string line;
        {
            std::lock_guard<std::mutex> lk(g_incoming_mtx);
            if (g_incoming_lines.empty()) break;
            line = std::move(g_incoming_lines.front());
            g_incoming_lines.pop();
        }
        std::string ev = j_get_str(line, "ev", "");
        if (ev == "call") {
            if (g_host && g_host->emit_event) {
                g_host->emit_event(
                    g_host->ctx,
                    {"rgvi_phone.call", 15},
                    {line.data(), line.size()},
                    VISE_EVENT_EMIT_NONE);
            }
        } else if (ev == "close") {
            close_phone_app();
        } else if (ev == "ready") {
            set_host_error("");
            log_msg(VISE_LOG_INFO, "[vicefix-phone] WebView2 host ready");
        } else if (ev == "error") {
            std::string msg = j_get_str(line, "msg", "WebView2 initialization failed");
            set_host_error(msg);
            log_msg(VISE_LOG_ERROR, "[vicefix-phone:host] " + msg);
        } else if (ev == "log") {
            log_msg(VISE_LOG_INFO, "[vicefix-phone:web] " + j_get_str(line, "msg", ""));
        }
    }

    // Poll app launches on the 3D phone home grid
    if (gui_has(g_gui.phone_app_poll, offsetof(vise_gameui_api_v1, phone_app_poll))) {
        for (const auto& app : g_apps) {
            if (!app.registered || app.tile_id == 0) continue;
            uint32_t opened_id = 0;
            if (g_gui.phone_app_poll(g_gui.ctx, app.tile_id, &opened_id) == VISE_OK && opened_id != 0) {
                open_phone_app(app);
                break;
            }
        }
    }

    // Monitor active phone overlay lifecycle, block conflicting controls & process input
    if (g_app_open.load()) {
        int32_t is_open = 1;
        if (gui_has(g_gui.phone_is_open, offsetof(vise_gameui_api_v1, phone_is_open))) {
            g_gui.phone_is_open(g_gui.ctx, &is_open);
        }
        if (is_open == 0) {
            close_phone_app();
        } else {
            // Auto-recover if host process died mid-session
            if (g_child_proc != nullptr) {
                DWORD code = 0;
                if (GetExitCodeProcess(g_child_proc, &code) && code != STILL_ACTIVE) {
                    ensure_host_running();
                }
            }
            disable_conflicting_game_controls();
            poll_phone_input();
        }
    }
    // Always pump native 3D phone handset render-target drawing or clean give-back on script thread!
    tick_handset_rt_render();
}

// ---------------------------------------------------------------------------
// Overlay Render Thread (Fallback ONLY if 3D handset RT has not attached yet;
// also keeps normalized 0..1 phone_screen_rect updated for mouse hit-testing)
// ---------------------------------------------------------------------------
void VISE_CALL on_hud_draw(void*, const vise_draw_api_v1* draw) {
    if (g_yield_to_rgvi || !draw) return;

    // Destroy GPU canvas cleanly on render thread whenever app closes, 3D handset RT takes over, or plugin shuts down
    if (g_shutting_down.load() || !g_app_open.load()) {
        uint32_t cid = g_canvas_id.exchange(0);
        if (cid != 0 && draw->size >= offsetof(vise_draw_api_v1, destroy_canvas) + sizeof(void*)
            && draw->destroy_canvas) {
            draw->destroy_canvas(draw->ctx, cid);
        }
        g_has_frame = false;
        g_last_fb_seq = 0;
        return;
    }

    float px = 0.0f, py = 0.0f, pw = 0.0f, ph = 0.0f;
    bool got_rect = false;
    if (g_gui_ready && g_gui.size >= offsetof(vise_gameui_api_v1, phone_screen_rect) + sizeof(void*)
        && g_gui.phone_screen_rect != nullptr) {
        if (g_gui.phone_screen_rect(g_gui.ctx, &px, &py, &pw, &ph) == VISE_OK && pw > 0.01f && ph > 0.01f) {
            // `phone_screen_rect` returns normalized 0..1 coordinates; convert to viewport pixels!
            if (pw <= 1.5f && ph <= 1.5f) {
                px *= draw->viewport_width;
                py *= draw->viewport_height;
                pw *= draw->viewport_width;
                ph *= draw->viewport_height;
            }
            got_rect = (pw > 40.0f && ph > 60.0f);
        }
    }
    if (!got_rect) {
        // Fallback aligned to GTA VI's centered 16:9 safe frame (works on both 16:9 and 21:9 ultrawide!)
        float safe_w = std::min(draw->viewport_width, draw->viewport_height * (16.0f / 9.0f));
        float safe_x = (draw->viewport_width - safe_w) * 0.5f;
        pw = safe_w * 0.175f;
        ph = draw->viewport_height * 0.555f;
        px = safe_x + safe_w * 0.595f;
        py = draw->viewport_height * 0.255f;
    }

    {
        std::lock_guard<std::mutex> lk(g_rect_mtx);
        g_screen_rect = PhoneScreenRect{px, py, pw, ph, draw->viewport_width, draw->viewport_height, true};
    }

    // When native 3D handset screen RT is attached, GTA VI draws our frame directly on the 3D phone glass!
    if (g_handset_3d_attached.load(std::memory_order_acquire)) {
        uint32_t cid = g_canvas_id.exchange(0);
        if (cid != 0 && draw->size >= offsetof(vise_draw_api_v1, destroy_canvas) + sizeof(void*)
            && draw->destroy_canvas) {
            draw->destroy_canvas(draw->ctx, cid);
        }
        return;
    }

    // Pull latest completed RGBA8888 frame from shared memory if changed
    if (g_shm_view != nullptr && draw->size >= offsetof(vise_draw_api_v1, destroy_canvas) + sizeof(void*)
        && draw->create_canvas && draw->update_canvas && draw->draw_canvas) {
        auto* hdr = reinterpret_cast<PhoneFbHeader*>(g_shm_view);
        if (hdr->magic == kFbMagic && hdr->width == kFbWidth && hdr->height == kFbHeight) {
            uint32_t seq1 = hdr->seq.load(std::memory_order_acquire);
            if (seq1 != 0 && (seq1 & 1u) == 0 && seq1 != g_last_fb_seq) {
                uint32_t slot = hdr->active_slot & 1u;
                const uint8_t* src = g_shm_view + sizeof(PhoneFbHeader) + slot * kFbFrameBytes;
                if (g_staging_rgba.size() != kFbFrameBytes) g_staging_rgba.resize(kFbFrameBytes);
                std::memcpy(g_staging_rgba.data(), src, kFbFrameBytes);
                uint32_t seq2 = hdr->seq.load(std::memory_order_acquire);
                if (seq1 == seq2) {
                    uint32_t cid = g_canvas_id.load();
                    if (cid == 0) {
                        cid = draw->create_canvas(draw->ctx, kFbWidth, kFbHeight);
                        g_canvas_id.store(cid);
                    }
                    if (cid != 0) {
                        draw->update_canvas(draw->ctx, cid, g_staging_rgba.data(),
                                            kFbFrameBytes, kFbWidth * 4u);
                        g_last_fb_seq = seq1;
                        g_has_frame = true;
                    }
                }
            }
        }
    }

    uint32_t cid = g_canvas_id.load();
    if (g_has_frame && cid != 0 && draw->draw_canvas) {
        draw->draw_canvas(draw->ctx, cid, px, py, pw, ph, 1.0f, 1.0f, 1.0f, 1.0f);
    } else if (draw->draw_rect) {
        // Warm-alabaster + navy header + sunset stripe splash during initial ~150ms WebView2 boot or error
        draw->draw_rect(draw->ctx, px, py, pw, ph, 0.91f, 0.90f, 0.89f, 1.0f, 8.0f);
        float hdr_h = ph * 0.11f;
        draw->draw_rect(draw->ctx, px, py, pw, hdr_h, 0.12f, 0.11f, 0.23f, 1.0f, 0.0f);
        draw->draw_rect(draw->ctx, px, py + hdr_h, pw, 3.0f, 1.00f, 0.71f, 0.15f, 1.0f, 0.0f);
        draw->draw_rect(draw->ctx, px, py + hdr_h + 3.0f, pw, 3.0f, 0.96f, 0.48f, 0.13f, 1.0f, 0.0f);
        draw->draw_rect(draw->ctx, px, py + hdr_h + 6.0f, pw, 3.0f, 0.88f, 0.27f, 0.48f, 1.0f, 0.0f);
        if (draw->draw_text) {
            std::string title;
            std::string err;
            {
                std::lock_guard<std::mutex> lk(g_state_mtx);
                title = g_active_app_label.empty() ? "VicePlus Phone" : g_active_app_label;
                err = g_host_error;
            }
            draw->draw_text(draw->ctx, px + 14.0f, py + hdr_h * 0.35f,
                            {title.data(), title.size()}, 1.05f, 1.0f, 1.0f, 1.0f, 1.0f, VISE_TEXT_ALIGN_LEFT);
            if (!err.empty()) {
                draw->draw_text(draw->ctx, px + pw * 0.5f, py + ph * 0.46f,
                                {err.data(), err.size()}, 0.85f, 0.65f, 0.15f, 0.20f, 1.0f, VISE_TEXT_ALIGN_CENTER);
            } else {
                const char* sub = "Loading...";
                draw->draw_text(draw->ctx, px + pw * 0.5f, py + ph * 0.48f,
                                {sub, 10}, 0.95f, 0.42f, 0.41f, 0.45f, 1.0f, VISE_TEXT_ALIGN_CENTER);
            }
        }
    }
}

} // namespace

BOOL WINAPI DllMain(HINSTANCE hinst, DWORD reason, LPVOID) {
    if (reason == DLL_PROCESS_ATTACH) {
        g_module = hinst;
        DisableThreadLibraryCalls(hinst);
    }
    return TRUE;
}

VISE_PLUGIN_ENTRY(const vise_host_api_v1* host, vise_plugin_info_v1* info) {
    if (!host || !info) return VISE_ERR_INVALID_ARG;
    g_host = host;

    info->size = sizeof(*info);
    info->abi_major = VISE_ABI_MAJOR;
    info->abi_minor = VISE_ABI_MINOR;
    info->name = {"ViceFix Phone Host", 18};
    info->version = {"1.1.0", 5};
    info->author = {"AC Tech", 7};

    if (check_rgvi_coexistence()) {
        g_yield_to_rgvi = true;
        log_msg(VISE_LOG_INFO, "[vicefix-phone] rgvi-phone.asi present; running in passive coexistence mode");
        return VISE_OK;
    }

    if (host->register_tick) {
        host->register_tick(host->ctx, on_tick, nullptr, &g_tick_handle);
    }
    if (host->register_hud) {
        host->register_hud(host->ctx, on_hud_draw, nullptr, &g_hud_handle);
    }
    log_msg(VISE_LOG_INFO, "[vicefix-phone] standalone HiDPI 3D phone host ready");
    return VISE_OK;
}

VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1* host) {
    g_shutting_down.store(true);
    close_phone_app();
    remove_mouse_hook();

    // Give the overlay render thread up to ~60ms to invoke destroy_canvas cleanly before unregistering HUD
    for (int i = 0; i < 6 && g_canvas_id.load() != 0; ++i) {
        Sleep(10);
    }

    send_pipe_line("{\"cmd\":\"quit\"}");
    g_ipc_running.store(false);

    {
        std::lock_guard<std::mutex> lk(g_pipe_write_mtx);
        if (g_pipe != INVALID_HANDLE_VALUE) {
            CancelIoEx(g_pipe, nullptr);
        }
    }
    if (g_ipc_thread.joinable()) {
        // Wake ConnectNamedPipe by connecting briefly
        auto pname = pipe_name_w();
        HANDLE wake = CreateFileW(pname.c_str(), GENERIC_READ | GENERIC_WRITE, 0, nullptr, OPEN_EXISTING, 0, nullptr);
        if (wake != INVALID_HANDLE_VALUE) CloseHandle(wake);
        g_ipc_thread.join();
    }
    if (g_child_proc) {
        if (WaitForSingleObject(g_child_proc, 400) == WAIT_TIMEOUT) {
            TerminateProcess(g_child_proc, 0);
        }
        CloseHandle(g_child_proc);
        g_child_proc = nullptr;
    }
    if (g_shm_view) {
        UnmapViewOfFile(g_shm_view);
        g_shm_view = nullptr;
    }
    if (g_shm_handle) {
        CloseHandle(g_shm_handle);
        g_shm_handle = nullptr;
    }
    if (host) {
        if (vise_handle_valid(g_sub_reply) && host->unsubscribe_event) host->unsubscribe_event(host->ctx, g_sub_reply);
        if (vise_handle_valid(g_sub_to_page) && host->unsubscribe_event) host->unsubscribe_event(host->ctx, g_sub_to_page);
        if (vise_handle_valid(g_hud_handle) && host->unregister_hud) host->unregister_hud(host->ctx, g_hud_handle);
        if (vise_handle_valid(g_tick_handle) && host->unregister_tick) host->unregister_tick(host->ctx, g_tick_handle);
    }
}
