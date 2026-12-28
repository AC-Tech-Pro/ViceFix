#pragma once
// ViceFix High-Precision Graphics Benchmark Profiler (`vicefix_benchmark.hpp`)
//
// Measures real DX12 render-thread frame deltas using QueryPerformanceCounter across
// a locked 4-scene deterministic benchmark tour driven by `leonida_benchmark.luau`:
//   Pass 1: Ocean Beach & Vice Strip (Midday Clear)
//   Pass 2: Downtown Vice City Neon (Midnight Rain)
//   Pass 3: Causeway & VCIA Streaming Sweep (Sunset)
//   Pass 4: Grassrivers Wetlands & Water (Overcast Fog)
//
// Computes Average FPS, 1% Low, 0.1% Low, Min/Max FPS, and Avg Frame Time (ms) per pass
// and overall, persists timestamped JSON reports to `scripts/.data/benchmarks/`, and caches
// the latest summary for display directly inside `Pause > Graphics`.

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <ctime>
#include <filesystem>
#include <fstream>
#include <mutex>
#include <sstream>
#include <string>
#include <vector>

namespace vicefix_bench {

namespace fs = std::filesystem;

struct PassStats {
    std::string name;
    int frames = 0;
    double duration_s = 0.0;
    double avg_fps = 0.0;
    double low1_fps = 0.0;
    double low01_fps = 0.0;
    double min_fps = 0.0;
    double max_fps = 0.0;
    double avg_ms = 0.0;
};

struct BenchSummary {
    bool valid = false;
    std::string timestamp;
    int viewport_w = 1920;
    int viewport_h = 1080;
    std::string settings_brief;
    PassStats overall;
    std::vector<PassStats> passes;
    std::string report_file;
};

inline std::string esc_json(const std::string& s) {
    std::string o;
    o.reserve(s.size() + 8);
    for (unsigned char c : s) {
        if (c == '"') o += "\\\"";
        else if (c == '\\') o += "\\\\";
        else if (c >= 0x20) o.push_back(static_cast<char>(c));
    }
    return o;
}

inline PassStats compute_stats(const std::string& name, const std::vector<double>& dt_ms_raw) {
    PassStats st;
    st.name = name;
    if (dt_ms_raw.empty()) return st;
    std::vector<double> s = dt_ms_raw;
    double sum_ms = 0.0;
    for (double v : s) sum_ms += v;
    st.frames = static_cast<int>(s.size());
    st.duration_s = sum_ms / 1000.0;
    st.avg_ms = sum_ms / static_cast<double>(st.frames);
    st.avg_fps = (st.avg_ms > 0.001) ? (1000.0 / st.avg_ms) : 0.0;

    std::sort(s.begin(), s.end()); // ascending ms (fastest first, slowest last)
    double fastest_ms = std::max(0.1, s.front());
    double slowest_ms = std::max(0.1, s.back());
    st.max_fps = 1000.0 / fastest_ms;
    st.min_fps = 1000.0 / slowest_ms;

    // 1% Low = average FPS of the slowest 1% of frames (industry standard)
    size_t n1 = std::max<size_t>(1, (s.size() + 99) / 100);
    double sum1 = 0.0;
    for (size_t i = s.size() - n1; i < s.size(); ++i) sum1 += s[i];
    double avg1_ms = sum1 / static_cast<double>(n1);
    st.low1_fps = (avg1_ms > 0.001) ? (1000.0 / avg1_ms) : 0.0;

    // 0.1% Low = average FPS of the slowest 0.1% of frames
    size_t n01 = std::max<size_t>(1, (s.size() + 999) / 1000);
    double sum01 = 0.0;
    for (size_t i = s.size() - n01; i < s.size(); ++i) sum01 += s[i];
    double avg01_ms = sum01 / static_cast<double>(n01);
    st.low01_fps = (avg01_ms > 0.001) ? (1000.0 / avg01_ms) : 0.0;
    return st;
}

struct Profiler {
    std::mutex mtx;
    bool active = false;
    int current_pass = 0; // 1..4
    int skip_frames = 0;
    int64_t qpc_freq = 1;
    int64_t prev_qpc = 0;
    uint64_t last_live_emit_ms = 0;

    std::string pass_names[4] = {
        "Ocean Beach & Vice Strip",
        "Downtown Vice City Neon",
        "Causeway & VCIA Sweep",
        "Grassrivers Wetlands"
    };
    std::vector<double> pass_samples[4];
    std::vector<double> recent_window;
    double live_fps = 0.0;
    double live_ms = 0.0;
    double running_avg_fps = 0.0;
    int total_frames = 0;
    double total_ms = 0.0;

    BenchSummary last_summary;

    Profiler() {
        LARGE_INTEGER f{};
        if (QueryPerformanceFrequency(&f) && f.QuadPart > 0) qpc_freq = f.QuadPart;
    }

    void start() {
        std::lock_guard<std::mutex> lk(mtx);
        for (int i = 0; i < 4; ++i) pass_samples[i].clear();
        recent_window.clear();
        active = true;
        current_pass = 1;
        skip_frames = 12; // discard initial camera cut & stream hitch
        prev_qpc = 0;
        live_fps = 0.0;
        live_ms = 0.0;
        running_avg_fps = 0.0;
        total_frames = 0;
        total_ms = 0.0;
        last_live_emit_ms = 0;
    }

    void set_pass(int pass_idx, const std::string& name) {
        std::lock_guard<std::mutex> lk(mtx);
        if (!active) return;
        current_pass = std::clamp(pass_idx, 1, 4);
        if (!name.empty()) pass_names[current_pass - 1] = name;
        skip_frames = 10; // discard cut-frame settle so each pass reflects steady rendering
        prev_qpc = 0;
    }

    // Called from DX12 HUD render callback every rendered frame!
    void record_render_frame() {
        LARGE_INTEGER now{};
        QueryPerformanceCounter(&now);
        std::lock_guard<std::mutex> lk(mtx);
        if (!active) return;
        if (prev_qpc == 0) {
            prev_qpc = now.QuadPart;
            return;
        }
        double dt_ms = static_cast<double>(now.QuadPart - prev_qpc) * 1000.0 / static_cast<double>(qpc_freq);
        prev_qpc = now.QuadPart;
        if (dt_ms <= 0.1 || dt_ms > 2000.0) return;
        if (skip_frames > 0) {
            skip_frames--;
            return;
        }

        int pi = std::clamp(current_pass - 1, 0, 3);
        pass_samples[pi].push_back(dt_ms);
        total_frames++;
        total_ms += dt_ms;
        running_avg_fps = (total_ms > 0.001) ? (static_cast<double>(total_frames) * 1000.0 / total_ms) : 0.0;

        recent_window.push_back(dt_ms);
        if (recent_window.size() > 24) recent_window.erase(recent_window.begin());
        double rsum = 0.0;
        for (double v : recent_window) rsum += v;
        live_ms = rsum / static_cast<double>(recent_window.size());
        live_fps = (live_ms > 0.001) ? (1000.0 / live_ms) : 0.0;
    }

    bool poll_live_json(std::string& out_json) {
        uint64_t now = GetTickCount64();
        std::lock_guard<std::mutex> lk(mtx);
        if (!active || (now - last_live_emit_ms) < 200u) return false;
        last_live_emit_ms = now;
        char buf[256];
        std::snprintf(buf, sizeof(buf),
                      "{\"pass\":%d,\"fps\":%.1f,\"avg_fps\":%.1f,\"ms\":%.2f,\"frames\":%d}",
                      current_pass, live_fps, running_avg_fps, live_ms, total_frames);
        out_json = buf;
        return true;
    }

    void cancel() {
        std::lock_guard<std::mutex> lk(mtx);
        active = false;
        prev_qpc = 0;
    }

    BenchSummary finish_and_save(const fs::path& data_dir, int vp_w, int vp_h, const std::string& settings_brief) {
        std::vector<double> pcopy[4];
        std::string pnames[4];
        {
            std::lock_guard<std::mutex> lk(mtx);
            active = false;
            prev_qpc = 0;
            for (int i = 0; i < 4; ++i) {
                pcopy[i] = pass_samples[i];
                pnames[i] = pass_names[i];
            }
        }

        std::vector<double> all;
        for (int i = 0; i < 4; ++i) all.insert(all.end(), pcopy[i].begin(), pcopy[i].end());

        std::time_t tt = std::time(nullptr);
        std::tm tm_l{};
        char tbuf[48] = "now";
        char fbuf[48] = "latest";
        if (localtime_s(&tm_l, &tt) == 0) {
            std::strftime(tbuf, sizeof(tbuf), "%Y-%m-%d %H:%M:%S", &tm_l);
            std::strftime(fbuf, sizeof(fbuf), "%Y%m%d_%H%M%S", &tm_l);
        }

        BenchSummary sum;
        sum.valid = !all.empty();
        sum.timestamp = tbuf;
        sum.viewport_w = vp_w;
        sum.viewport_h = vp_h;
        sum.settings_brief = settings_brief;
        sum.overall = compute_stats("Overall", all);
        for (int i = 0; i < 4; ++i) {
            sum.passes.push_back(compute_stats(pnames[i], pcopy[i]));
        }

        // Write timestamped JSON report
        if (!data_dir.empty() && sum.valid) {
            std::error_code ec;
            fs::path bdir = data_dir / "benchmarks";
            fs::create_directories(bdir, ec);
            fs::path rpath = bdir / (std::string("bench_") + fbuf + ".json");
            std::ofstream out(rpath, std::ios::binary | std::ios::trunc);
            if (out) {
                std::string js = to_json(sum);
                out.write(js.data(), static_cast<std::streamsize>(js.size()));
                sum.report_file = rpath.filename().string();
            }
        }

        {
            std::lock_guard<std::mutex> lk(mtx);
            last_summary = sum;
        }
        return sum;
    }

    static std::string to_json(const BenchSummary& s) {
        auto fmt_pass = [](const PassStats& p) {
            char buf[384];
            std::snprintf(buf, sizeof(buf),
                "{\"name\":\"%s\",\"frames\":%d,\"duration_s\":%.2f,\"avg_fps\":%.1f,\"low1_fps\":%.1f,\"low01_fps\":%.1f,\"min_fps\":%.1f,\"max_fps\":%.1f,\"avg_ms\":%.2f}",
                esc_json(p.name).c_str(), p.frames, p.duration_s, p.avg_fps, p.low1_fps, p.low01_fps, p.min_fps, p.max_fps, p.avg_ms);
            return std::string(buf);
        };
        std::ostringstream o;
        o << "{\"valid\":" << (s.valid ? "true" : "false")
          << ",\"timestamp\":\"" << esc_json(s.timestamp) << "\""
          << ",\"viewport\":\"" << s.viewport_w << "x" << s.viewport_h << "\""
          << ",\"settings\":\"" << esc_json(s.settings_brief) << "\""
          << ",\"report_file\":\"" << esc_json(s.report_file) << "\""
          << ",\"overall\":" << fmt_pass(s.overall)
          << ",\"passes\":[";
        for (size_t i = 0; i < s.passes.size(); ++i) {
            if (i > 0) o << ",";
            o << fmt_pass(s.passes[i]);
        }
        o << "]}";
        return o.str();
    }

    std::string last_brief_text() {
        std::lock_guard<std::mutex> lk(mtx);
        if (!last_summary.valid) return "No benchmark completed yet. Select 'Run Graphics Benchmark' to test current video settings across 4 locked scenes.";
        char buf[240];
        std::snprintf(buf, sizeof(buf),
                      "Last run (%s, %dx%d): Avg %.1f FPS | 1%% Low %.1f FPS | 0.1%% Low %.1f FPS | Avg %.2f ms (%d frames).",
                      last_summary.timestamp.c_str(), last_summary.viewport_w, last_summary.viewport_h,
                      last_summary.overall.avg_fps, last_summary.overall.low1_fps, last_summary.overall.low01_fps,
                      last_summary.overall.avg_ms, last_summary.overall.frames);
        return buf;
    }
};

} // namespace vicefix_bench
