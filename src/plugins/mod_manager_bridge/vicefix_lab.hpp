#pragma once
// ViceFix Zero-Focus Background Engine Automation Lab (`vicefix_lab.hpp`)
//
// DEV-ONLY HARNESS — strictly dormant unless `%LOCALAPPDATA%\ViceFix-Workbench\lab_mode.json`
// exists on disk! Never activates for players; zero background threads or pipes when absent.
//
// Capabilities when active:
//   * Local-only Win32 Named Pipe RPC (`\\.\pipe\ViceFixLab`, PIPE_REJECT_REMOTE_CLIENTS)
//   * Zero-Focus Background Window Guard (`HWND_BOTTOM` + `SWP_NOACTIVATE`) — never steals focus!
//   * Per-Process WASAPI Audio Mute (`ISimpleAudioVolume::SetMute`) — silent background runs!
//   * In-Process Unfocused Frame Capture (`PrintWindow(PW_RENDERFULLCONTENT)` -> WIC lossless PNG)
//   * Virtual LT/RMB Focus Coordinator override + native `PAD::SET_CONTROL_VALUE_NEXT_FRAME` queue
//   * Direct 1-frame programmatic control of all ViceFix overlays, Phone, Pause & Luau Lab Agent!

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <audiopolicy.h>
#include <mmdeviceapi.h>
#include <wincodec.h>

#include <algorithm>
#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <filesystem>
#include <fstream>
#include <functional>
#include <memory>
#include <mutex>
#include <sstream>
#include <string>
#include <thread>
#include <vector>

#include "gta6_ui_json.hpp"

namespace vicefix_lab {

namespace fs = std::filesystem;

static constexpr const wchar_t* kPipeName = L"\\\\.\\pipe\\ViceFixLab";

struct ControlPulse {
    uint32_t action_hash = 0;
    float value = 1.0f;
    int frames_left = 1;
};

struct PendingRequest {
    std::string raw_json;
    std::mutex mtx;
    std::condition_variable cv;
    bool done = false;
    std::string reply_json;
};

struct PendingLuauWait {
    std::string req_id;
    std::mutex mtx;
    std::condition_variable cv;
    bool done = false;
    std::string reply_json;
};

inline fs::path lab_config_path() {
    wchar_t buf[MAX_PATH]{};
    DWORD n = GetEnvironmentVariableW(L"LOCALAPPDATA", buf, MAX_PATH);
    fs::path base = (n > 0 && n < MAX_PATH) ? fs::path(buf) : fs::temp_directory_path();
    return base / "ViceFix-Workbench" / "lab_mode.json";
}

inline std::string json_esc(const std::string& s) {
    std::string o;
    o.reserve(s.size() + 8);
    for (unsigned char c : s) {
        if (c == '"') o += "\\\"";
        else if (c == '\\') o += "\\\\";
        else if (c == '\n') o += "\\n";
        else if (c == '\r') o += "\\r";
        else if (c == '\t') o += "\\t";
        else if (c >= 0x20) o.push_back(static_cast<char>(c));
    }
    return o;
}

// Per-process WASAPI mute (mutes ONLY the running GTA VI / larp PID; leaves user's other apps untouched!)
inline bool set_process_audio_mute(bool mute) {
    HRESULT hr_com = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    const DWORD my_pid = GetCurrentProcessId();
    bool changed = false;

    IMMDeviceEnumerator* en = nullptr;
    if (SUCCEEDED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL, IID_PPV_ARGS(&en))) && en) {
        IMMDevice* dev = nullptr;
        if (SUCCEEDED(en->GetDefaultAudioEndpoint(eRender, eConsole, &dev)) && dev) {
            IAudioSessionManager2* mgr = nullptr;
            if (SUCCEEDED(dev->Activate(__uuidof(IAudioSessionManager2), CLSCTX_ALL, nullptr, reinterpret_cast<void**>(&mgr))) && mgr) {
                IAudioSessionEnumerator* sess_en = nullptr;
                if (SUCCEEDED(mgr->GetSessionEnumerator(&sess_en)) && sess_en) {
                    int cnt = 0;
                    if (SUCCEEDED(sess_en->GetCount(&cnt))) {
                        for (int i = 0; i < cnt; ++i) {
                            IAudioSessionControl* sc = nullptr;
                            if (FAILED(sess_en->GetSession(i, &sc)) || !sc) continue;
                            IAudioSessionControl2* sc2 = nullptr;
                            if (SUCCEEDED(sc->QueryInterface(IID_PPV_ARGS(&sc2))) && sc2) {
                                DWORD spid = 0;
                                if (SUCCEEDED(sc2->GetProcessId(&spid)) && spid == my_pid) {
                                    ISimpleAudioVolume* vol = nullptr;
                                    if (SUCCEEDED(sc->QueryInterface(IID_PPV_ARGS(&vol))) && vol) {
                                        if (SUCCEEDED(vol->SetMute(mute ? TRUE : FALSE, nullptr))) changed = true;
                                        vol->Release();
                                    }
                                }
                                sc2->Release();
                            }
                            sc->Release();
                        }
                    }
                    sess_en->Release();
                }
                mgr->Release();
            }
            dev->Release();
        }
        en->Release();
    }
    if (SUCCEEDED(hr_com)) CoUninitialize();
    return changed;
}

// Parks game HWND cleanly behind all user windows without activating or minimizing (DX12 stays live!)
inline void park_window_background(HWND hw) {
    if (!hw || !IsWindow(hw)) return;
    if (IsIconic(hw)) {
        ShowWindow(hw, SW_SHOWNOACTIVATE);
    }
    SetWindowPos(hw, HWND_BOTTOM, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
}

// 100% Unfocused Background Frame Capture via DWM `PrintWindow(PW_RENDERFULLCONTENT)` -> WIC PNG!
inline bool capture_hwnd_png_unfocused(HWND hw, const fs::path& out_path, int& out_w, int& out_h, std::string& out_err) {
    out_w = 0; out_h = 0;
    if (!hw || !IsWindow(hw)) { out_err = "no_game_window"; return false; }
    RECT rc{};
    if (!GetWindowRect(hw, &rc)) { out_err = "get_window_rect_failed"; return false; }
    int w = rc.right - rc.left;
    int h = rc.bottom - rc.top;
    if (w < 320 || h < 200 || w > 7680 || h > 4320) { out_err = "invalid_window_dims"; return false; }

    HDC hdc_win = GetDC(hw);
    if (!hdc_win) { out_err = "get_dc_failed"; return false; }
    HDC hdc_mem = CreateCompatibleDC(hdc_win);

    BITMAPINFO bmi{};
    bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    bmi.bmiHeader.biWidth = w;
    bmi.bmiHeader.biHeight = -h; // top-down DIB
    bmi.bmiHeader.biPlanes = 1;
    bmi.bmiHeader.biBitCount = 32;
    bmi.bmiHeader.biCompression = BI_RGB;

    void* bits = nullptr;
    HBITMAP hbmp = CreateDIBSection(hdc_mem, &bmi, DIB_RGB_COLORS, &bits, nullptr, 0);
    if (!hbmp || !bits) {
        if (hbmp) DeleteObject(hbmp);
        DeleteDC(hdc_mem);
        ReleaseDC(hw, hdc_win);
        out_err = "create_dib_failed";
        return false;
    }

    HGDIOBJ old_obj = SelectObject(hdc_mem, hbmp);
    constexpr UINT kPW_RENDERFULLCONTENT = 2u;
    BOOL pw_ok = PrintWindow(hw, hdc_mem, kPW_RENDERFULLCONTENT);
    if (!pw_ok) {
        pw_ok = BitBlt(hdc_mem, 0, 0, w, h, hdc_win, 0, 0, SRCCOPY);
    }
    SelectObject(hdc_mem, old_obj);

    bool saved = false;
    if (pw_ok) {
        // Force opaque alpha so PNG viewer never sees transparent DX12 backbuffer alpha
        uint8_t* px = static_cast<uint8_t*>(bits);
        const size_t n_px = static_cast<size_t>(w) * static_cast<size_t>(h);
        for (size_t i = 0; i < n_px; ++i) px[i * 4 + 3] = 255u;

        std::error_code ec;
        if (out_path.has_parent_path()) fs::create_directories(out_path.parent_path(), ec);

        HRESULT hr_com = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
        IWICImagingFactory* wic = nullptr;
        if (SUCCEEDED(CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&wic))) && wic) {
            IWICStream* strm = nullptr;
            IWICBitmapEncoder* enc = nullptr;
            IWICBitmapFrameEncode* frm = nullptr;
            if (SUCCEEDED(wic->CreateStream(&strm)) && strm &&
                SUCCEEDED(strm->InitializeFromFilename(out_path.c_str(), GENERIC_WRITE)) &&
                SUCCEEDED(wic->CreateEncoder(GUID_ContainerFormatPng, nullptr, &enc)) && enc &&
                SUCCEEDED(enc->Initialize(strm, WICBitmapEncoderNoCache)) &&
                SUCCEEDED(enc->CreateNewFrame(&frm, nullptr)) && frm &&
                SUCCEEDED(frm->Initialize(nullptr)) &&
                SUCCEEDED(frm->SetSize(static_cast<UINT>(w), static_cast<UINT>(h)))) {
                WICPixelFormatGUID pf = GUID_WICPixelFormat32bppBGRA;
                if (SUCCEEDED(frm->SetPixelFormat(&pf)) &&
                    SUCCEEDED(frm->WritePixels(static_cast<UINT>(h), static_cast<UINT>(w * 4),
                                               static_cast<UINT>(n_px * 4), px)) &&
                    SUCCEEDED(frm->Commit()) &&
                    SUCCEEDED(enc->Commit())) {
                    saved = true;
                }
            }
            if (frm) frm->Release();
            if (enc) enc->Release();
            if (strm) strm->Release();
            wic->Release();
        }
        if (SUCCEEDED(hr_com)) CoUninitialize();
        if (!saved) out_err = "wic_png_encode_failed";
    } else {
        out_err = "print_window_failed";
    }

    DeleteObject(hbmp);
    DeleteDC(hdc_mem);
    ReleaseDC(hw, hdc_win);
    if (saved) { out_w = w; out_h = h; }
    return saved;
}

class LabServer {
public:
    std::atomic<bool> active{false};
    std::atomic<bool> background_mode{true};
    std::atomic<bool> mute_audio{true};
    std::atomic<bool> stop_flag{false};
    std::atomic<uint64_t> virtual_focus_until_ms{0};
    std::atomic<uint64_t> last_bg_guard_ms{0};
    std::atomic<bool> audio_muted_applied{false};

    std::mutex q_mtx;
    std::deque<std::shared_ptr<PendingRequest>> queue;
    std::vector<ControlPulse> control_pulses;

    std::mutex luau_mtx;
    std::shared_ptr<PendingLuauWait> luau_wait;

    std::thread server_thread;
    std::function<std::string(const std::string&)> sync_capture_fn;

    bool check_and_start(std::function<std::string(const std::string&)> fast_handler = nullptr) {
        if (active.load(std::memory_order_acquire)) return true;
        fs::path cfg = lab_config_path();
        std::error_code ec;
        if (!fs::is_regular_file(cfg, ec)) return false;

        bool bg = true, mute = true;
        {
            std::ifstream in(cfg, std::ios::binary);
            std::ostringstream ss; ss << in.rdbuf();
            gta6ui::JVal root;
            gta6ui::JParser p(ss.str());
            if (p.parse(root) && root.kind == gta6ui::JVal::JOBJ) {
                if (const auto* ev = root.get("enabled"); ev && !ev->as_bool(true)) return false;
                if (const auto* bv = root.get("background")) bg = bv->as_bool(true);
                if (const auto* mv = root.get("mute_audio")) mute = mv->as_bool(true);
            }
        }
        background_mode.store(bg, std::memory_order_release);
        mute_audio.store(mute, std::memory_order_release);
        sync_capture_fn = std::move(fast_handler);
        stop_flag.store(false, std::memory_order_release);
        active.store(true, std::memory_order_release);
        server_thread = std::thread([this]() { pipe_loop(); });
        return true;
    }

    void stop() {
        if (!active.exchange(false, std::memory_order_acq_rel)) return;
        stop_flag.store(true, std::memory_order_release);
        // Unblock ConnectNamedPipe cleanly by opening & closing one client connection
        HANDLE hc = CreateFileW(kPipeName, GENERIC_READ | GENERIC_WRITE, 0, nullptr, OPEN_EXISTING, 0, nullptr);
        if (hc != INVALID_HANDLE_VALUE) CloseHandle(hc);
        if (server_thread.joinable()) server_thread.join();
        if (audio_muted_applied.exchange(false, std::memory_order_acq_rel)) {
            set_process_audio_mute(false);
        }
        std::lock_guard<std::mutex> lk(q_mtx);
        for (auto& r : queue) {
            std::lock_guard<std::mutex> rlk(r->mtx);
            r->reply_json = "{\"ok\":false,\"error\":\"shutdown\"}";
            r->done = true;
            r->cv.notify_all();
        }
        queue.clear();
    }

    void enqueue_control(uint32_t hash, int frames = 2, float val = 1.0f) {
        if (hash == 0u) return;
        std::lock_guard<std::mutex> lk(q_mtx);
        control_pulses.push_back({hash, val, std::clamp(frames, 1, 120)});
    }

    void maintain_background_window(HWND hw) {
        if (!active.load(std::memory_order_relaxed)) return;
        uint64_t now = GetTickCount64();
        uint64_t prev = last_bg_guard_ms.load(std::memory_order_relaxed);
        if (now - prev < 1800u) return;
        last_bg_guard_ms.store(now, std::memory_order_relaxed);

        if (background_mode.load(std::memory_order_relaxed) && hw && IsWindow(hw)) {
            if (GetForegroundWindow() == hw) {
                park_window_background(hw);
            }
        }
        if (mute_audio.load(std::memory_order_relaxed) && !audio_muted_applied.load(std::memory_order_relaxed)) {
            if (set_process_audio_mute(true)) {
                audio_muted_applied.store(true, std::memory_order_release);
            }
        }
    }

    // Called from Luau event `vicefix:lab_reply` when `_vicefix_lab_agent.luau` completes a world action!
    void deliver_luau_reply(const std::string& req_id, const std::string& payload_json) {
        std::shared_ptr<PendingLuauWait> w;
        {
            std::lock_guard<std::mutex> lk(luau_mtx);
            if (luau_wait && (req_id.empty() || luau_wait->req_id == req_id)) {
                w = luau_wait;
                luau_wait.reset();
            }
        }
        if (w) {
            std::lock_guard<std::mutex> wlk(w->mtx);
            w->reply_json = payload_json;
            w->done = true;
            w->cv.notify_all();
        }
    }

    std::string wait_for_luau_reply(const std::string& req_id, int timeout_ms, std::function<void()> emit_fn) {
        auto w = std::make_shared<PendingLuauWait>();
        w->req_id = req_id;
        {
            std::lock_guard<std::mutex> lk(luau_mtx);
            luau_wait = w;
        }
        emit_fn();
        std::unique_lock<std::mutex> wlk(w->mtx);
        if (w->cv.wait_for(wlk, std::chrono::milliseconds(std::clamp(timeout_ms, 200, 15000)), [&]() { return w->done || stop_flag.load(); })) {
            return w->reply_json.empty() ? "{\"ok\":true}" : w->reply_json;
        }
        {
            std::lock_guard<std::mutex> lk(luau_mtx);
            if (luau_wait == w) luau_wait.reset();
        }
        return "{\"ok\":false,\"error\":\"luau_agent_timeout\"}";
    }

    std::shared_ptr<PendingRequest> pop_request() {
        std::lock_guard<std::mutex> lk(q_mtx);
        if (queue.empty()) return nullptr;
        auto req = queue.front();
        queue.pop_front();
        return req;
    }

    static void complete_request(const std::shared_ptr<PendingRequest>& req, const std::string& reply) {
        if (!req) return;
        std::lock_guard<std::mutex> rlk(req->mtx);
        req->reply_json = reply;
        req->done = true;
        req->cv.notify_all();
    }

private:
    void pipe_loop() {
        while (!stop_flag.load(std::memory_order_acquire)) {
            HANDLE hp = CreateNamedPipeW(
                kPipeName,
                PIPE_ACCESS_DUPLEX,
                PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT | PIPE_REJECT_REMOTE_CLIENTS,
                4, 65536, 65536, 5000, nullptr);
            if (hp == INVALID_HANDLE_VALUE) {
                Sleep(250);
                continue;
            }
            BOOL connected = ConnectNamedPipe(hp, nullptr) ? TRUE : (GetLastError() == ERROR_PIPE_CONNECTED);
            if (!connected || stop_flag.load(std::memory_order_acquire)) {
                CloseHandle(hp);
                continue;
            }

            std::string buf;
            char tmp[4096];
            DWORD nread = 0;
            while (!stop_flag.load(std::memory_order_acquire) && ReadFile(hp, tmp, sizeof(tmp), &nread, nullptr) && nread > 0) {
                buf.append(tmp, nread);
                size_t nl = 0;
                while ((nl = buf.find('\n')) != std::string::npos) {
                    std::string line = buf.substr(0, nl);
                    buf.erase(0, nl + 1);
                    while (!line.empty() && (line.back() == '\r' || line.back() == ' ')) line.pop_back();
                    if (line.empty()) continue;

                    std::string reply = handle_pipe_line(line);
                    reply.push_back('\n');
                    DWORD nw = 0;
                    WriteFile(hp, reply.data(), static_cast<DWORD>(reply.size()), &nw, nullptr);
                    FlushFileBuffers(hp);
                }
            }
            DisconnectNamedPipe(hp);
            CloseHandle(hp);
        }
    }

    std::string handle_pipe_line(const std::string& line) {
        // Fast off-thread path for commands that don't require the script thread (e.g., unfocused capture, window/audio, world wait)
        if (sync_capture_fn) {
            std::string fast = sync_capture_fn(line);
            if (!fast.empty()) return fast;
        }
        auto req = std::make_shared<PendingRequest>();
        req->raw_json = line;
        {
            std::lock_guard<std::mutex> lk(q_mtx);
            queue.push_back(req);
        }
        std::unique_lock<std::mutex> rlk(req->mtx);
        if (req->cv.wait_for(rlk, std::chrono::milliseconds(5000), [&]() { return req->done || stop_flag.load(); })) {
            return req->reply_json.empty() ? "{\"ok\":true}" : req->reply_json;
        }
        return "{\"ok\":false,\"error\":\"script_thread_timeout\"}";
    }
};

} // namespace vicefix_lab
