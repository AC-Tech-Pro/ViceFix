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
//   3. Zero-Deadlock Out-of-Process Rendering: Edge WebView2 runs exclusively inside
//      `vicefix_phone_host.exe`, streaming double-buffered RGBA8888 frames through shared memory
//      (`Local\ViceFixPhoneFB_<pid>`) and JSON RPC over `\\.\pipe\ViceFixPhone_<pid>`.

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
constexpr uint32_t kFbWidth = 360u;
constexpr uint32_t kFbHeight = 640u;
constexpr size_t   kFbFrameBytes = static_cast<size_t>(kFbWidth) * kFbHeight * 4u;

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
static std::vector<RegisteredApp> g_apps;

static std::atomic<bool>        g_app_open{false};
static std::atomic<uint32_t>    g_active_tile_id{0};
static std::mutex               g_state_mtx;
static std::string              g_active_app_id;
static std::string              g_active_app_label;

// IPC & Shared Memory
static HANDLE                   g_shm_handle = nullptr;
static uint8_t*                 g_shm_view = nullptr;
static HANDLE                   g_pipe = INVALID_HANDLE_VALUE;
static HANDLE                   g_child_proc = nullptr;
static std::atomic<bool>        g_ipc_running{false};
static std::atomic<bool>        g_pipe_connected{false};
static std::thread              g_ipc_thread;
static std::mutex               g_pipe_write_mtx;
static std::mutex               g_incoming_mtx;
static std::queue<std::string>  g_incoming_lines;

// HUD Render State
static uint32_t                 g_canvas_id = 0;
static uint32_t                 g_last_fb_seq = 0;
static bool                     g_has_frame = false;
static std::vector<uint8_t>     g_staging_rgba;

// Input repeat state
struct InputRepeat {
    bool prev = false;
    uint64_t next_ms = 0;
};
static InputRepeat g_in_up, g_in_down, g_in_left, g_in_right;
static bool g_prev_ok = false, g_prev_back = false;
static uint64_t g_open_grace_until_ms = 0;

uint64_t now_ms() noexcept {
    return static_cast<uint64_t>(
        std::chrono::duration_cast<std::chrono::milliseconds>(
            std::chrono::steady_clock::now().time_since_epoch()).count());
}

void log_msg(vise_log_level_t lvl, std::string_view msg) {
    if (g_host && g_host->log) {
        g_host->log(g_host->ctx, lvl, {msg.data(), msg.size()});
    }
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

std::string json_escape(std::string_view s) {
    std::string out;
    out.reserve(s.size() + 8);
    for (char c : s) {
        switch (c) {
        case '"':  out += "\\\""; break;
        case '\\': out += "\\\\"; break;
        case '\n': out += "\\n";  break;
        case '\r': out += "\\r";  break;
        case '\t': out += "\\t";  break;
        default:
            if (static_cast<unsigned char>(c) >= 0x20) out.push_back(c);
            break;
        }
    }
    return out;
}

std::string j_get_str(std::string_view j, std::string_view key, std::string_view def = "") {
    std::string needle = "\"" + std::string(key) + "\"";
    auto pos = j.find(needle);
    if (pos == std::string_view::npos) return std::string(def);
    pos = j.find(':', pos + needle.size());
    if (pos == std::string_view::npos) return std::string(def);
    ++pos;
    while (pos < j.size() && (j[pos] == ' ' || j[pos] == '\t' || j[pos] == '\r' || j[pos] == '\n')) ++pos;
    if (pos >= j.size() || j[pos] != '"') return std::string(def);
    ++pos;
    std::string res;
    while (pos < j.size() && j[pos] != '"') {
        if (j[pos] == '\\' && pos + 1 < j.size()) {
            ++pos;
            res.push_back(j[pos]);
        } else {
            res.push_back(j[pos]);
        }
        ++pos;
    }
    return res;
}

std::string to_file_url(const fs::path& p) {
    std::string s = p.generic_u8string().empty() ? p.generic_string() : std::string(
        reinterpret_cast<const char*>(p.generic_u8string().c_str()));
    std::string out = "file:///";
    for (unsigned char c : s) {
        if (c == ' ') out += "%20";
        else if (c == '#') out += "%23";
        else out.push_back(static_cast<char>(c));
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
    ensure_shm();
    if (!g_ipc_running.load()) {
        g_ipc_running.store(true);
        g_ipc_thread = std::thread(ipc_worker_loop);
    }
    if (g_child_proc != nullptr) {
        DWORD code = 0;
        if (GetExitCodeProcess(g_child_proc, &code) && code == STILL_ACTIVE) return;
        CloseHandle(g_child_proc);
        g_child_proc = nullptr;
    }
    auto exe = find_host_exe();
    if (exe.empty()) {
        log_msg(VISE_LOG_WARN, "[vicefix-phone] vicefix_phone_host.exe not found next to vicefix_phone.asi");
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
        log_msg(VISE_LOG_INFO, "[vicefix-phone] launched out-of-process WebView2 host");
    } else {
        log_msg(VISE_LOG_WARN, "[vicefix-phone] failed to launch vicefix_phone_host.exe");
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

    // Preferred tile order on the 3D phone home grid
    const std::vector<std::string> preferred = {
        "sunshine", "leonida-motors", "leonida-marine", "leonida-aviation"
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
            // Skip retired duplicates if leftover
            if (id == "leonida-realty" || id == "vicegarageboats_hoes" || id == "vicegarageboats_shop") continue;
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
}

void open_phone_app(const RegisteredApp& app) {
    ensure_host_running();
    {
        std::lock_guard<std::mutex> lk(g_state_mtx);
        g_active_app_id = app.id;
        g_active_app_label = app.label;
    }
    g_active_tile_id.store(app.tile_id);
    g_app_open.store(true);
    g_has_frame = false;
    g_open_grace_until_ms = now_ms() + 350u;

    if (gui_has(g_gui.phone_overlay_set, offsetof(vise_gameui_api_v1, phone_overlay_set))) {
        g_gui.phone_overlay_set(g_gui.ctx, app.tile_id, 1, app.label.c_str());
    }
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
    send_pipe_line("{\"cmd\":\"hide\"}");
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
// Input Polling for Active Phone App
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

    // Only accept OS keyboard input when our game window is foreground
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
        bk = ((GetAsyncKeyState(VK_BACK) & 0x8000) != 0) || ((GetAsyncKeyState(VK_ESCAPE) & 0x8000) != 0);
    }

    XINPUT_STATE xs{};
    if (XInputGetState(0, &xs) == ERROR_SUCCESS) {
        WORD b = xs.Gamepad.wButtons;
        up = up || (b & XINPUT_GAMEPAD_DPAD_UP) || (xs.Gamepad.sThumbLY > 16000);
        dn = dn || (b & XINPUT_GAMEPAD_DPAD_DOWN) || (xs.Gamepad.sThumbLY < -16000);
        lt = lt || (b & XINPUT_GAMEPAD_DPAD_LEFT) || (xs.Gamepad.sThumbLX < -16000);
        rt = rt || (b & XINPUT_GAMEPAD_DPAD_RIGHT) || (xs.Gamepad.sThumbLX > 16000);
        ok = ok || ((b & XINPUT_GAMEPAD_A) != 0);
        bk = bk || ((b & XINPUT_GAMEPAD_B) != 0);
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
    if (g_yield_to_rgvi) return;

    if (!g_initialized_standalone) {
        if (check_rgvi_coexistence()) {
            g_yield_to_rgvi = true;
            log_msg(VISE_LOG_INFO, "[vicefix-phone] rgvi-phone.asi detected; yielding cleanly for coexistence (0 slots used)");
            return;
        }
        if (!ensure_gameui()) return;
        g_initialized_standalone = true;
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

    // Monitor active phone overlay lifecycle & input
    if (g_app_open.load()) {
        int32_t is_open = 1;
        if (gui_has(g_gui.phone_is_open, offsetof(vise_gameui_api_v1, phone_is_open))) {
            g_gui.phone_is_open(g_gui.ctx, &is_open);
        }
        if (is_open == 0) {
            close_phone_app();
        } else {
            poll_phone_input();
        }
    }
}

// ---------------------------------------------------------------------------
// Overlay Render Thread (Draws WebView2 Frame Onto Exact 3D Phone Screen Rect)
// ---------------------------------------------------------------------------
void VISE_CALL on_hud_draw(void*, const vise_draw_api_v1* draw) {
    if (g_yield_to_rgvi || !g_app_open.load() || !draw) return;

    float px = 0.0f, py = 0.0f, pw = 0.0f, ph = 0.0f;
    bool got_rect = false;
    if (g_gui_ready && g_gui.size >= offsetof(vise_gameui_api_v1, phone_screen_rect) + sizeof(void*)
        && g_gui.phone_screen_rect != nullptr) {
        if (g_gui.phone_screen_rect(g_gui.ctx, &px, &py, &pw, &ph) == VISE_OK && pw > 40.0f && ph > 60.0f) {
            got_rect = true;
        }
    }
    if (!got_rect) {
        // Fallback standard right-side GTA VI phone placement
        pw = std::max(260.0f, draw->viewport_height * 0.28f);
        ph = pw * (static_cast<float>(kFbHeight) / static_cast<float>(kFbWidth));
        px = draw->viewport_width - pw - draw->viewport_width * 0.045f;
        py = draw->viewport_height - ph - draw->viewport_height * 0.06f;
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
                    if (g_canvas_id == 0) {
                        g_canvas_id = draw->create_canvas(draw->ctx, kFbWidth, kFbHeight);
                    }
                    if (g_canvas_id != 0) {
                        draw->update_canvas(draw->ctx, g_canvas_id, g_staging_rgba.data(),
                                            kFbFrameBytes, kFbWidth * 4u);
                        g_last_fb_seq = seq1;
                        g_has_frame = true;
                    }
                }
            }
        }
    }

    if (g_has_frame && g_canvas_id != 0 && draw->draw_canvas) {
        draw->draw_canvas(draw->ctx, g_canvas_id, px, py, pw, ph, 1.0f, 1.0f, 1.0f, 1.0f);
    } else if (draw->draw_rect) {
        // Warm-alabaster + navy header + sunset stripe splash during initial ~150ms WebView2 boot
        draw->draw_rect(draw->ctx, px, py, pw, ph, 0.91f, 0.90f, 0.89f, 1.0f, 8.0f);
        float hdr_h = ph * 0.11f;
        draw->draw_rect(draw->ctx, px, py, pw, hdr_h, 0.12f, 0.11f, 0.23f, 1.0f, 0.0f);
        draw->draw_rect(draw->ctx, px, py + hdr_h, pw, 3.0f, 1.00f, 0.71f, 0.15f, 1.0f, 0.0f);
        draw->draw_rect(draw->ctx, px, py + hdr_h + 3.0f, pw, 3.0f, 0.96f, 0.48f, 0.13f, 1.0f, 0.0f);
        draw->draw_rect(draw->ctx, px, py + hdr_h + 6.0f, pw, 3.0f, 0.88f, 0.27f, 0.48f, 1.0f, 0.0f);
        if (draw->draw_text) {
            std::string title;
            {
                std::lock_guard<std::mutex> lk(g_state_mtx);
                title = g_active_app_label.empty() ? "ViceFix Phone" : g_active_app_label;
            }
            draw->draw_text(draw->ctx, px + 14.0f, py + hdr_h * 0.35f,
                            {title.data(), title.size()}, 1.05f, 1.0f, 1.0f, 1.0f, 1.0f, VISE_TEXT_ALIGN_LEFT);
            const char* sub = "Loading...";
            draw->draw_text(draw->ctx, px + pw * 0.5f, py + ph * 0.48f,
                            {sub, 10}, 0.95f, 0.42f, 0.41f, 0.45f, 1.0f, VISE_TEXT_ALIGN_CENTER);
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
    info->version = {"1.0.0", 5};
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
    log_msg(VISE_LOG_INFO, "[vicefix-phone] standalone 3D phone host ready");
    return VISE_OK;
}

VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1* host) {
    close_phone_app();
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
