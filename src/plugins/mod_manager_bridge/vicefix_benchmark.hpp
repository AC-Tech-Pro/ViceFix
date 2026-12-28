#pragma once
// ViceFix Standardized Graphics Benchmark Profiler, 10-Run History & Desktop PNG Export (`vicefix_benchmark.hpp`)
//
// Measures exact DX12 render-thread frame deltas using QueryPerformanceCounter across
// a standardized 4-scene deterministic benchmark tour driven by `leonida_benchmark.luau`:
//   Pass 1: Ocean Beach & Vice Strip (Midday Clear — fixed vehicles, coastal GI & ocean water)
//   Pass 2: Downtown Vice City Neon (Midnight Rain — fixed vehicles w/ headlights, wet RT reflections)
//   Pass 3: Bayside Causeway & Skyline (Golden Sunset — fixed traffic showcase, LOD & clouds)
//   Pass 4: Southpoint Marsh & Canopy (Morning Fog — fixed off-road showcase, foliage & volumetrics)
//
// Features:
//   * Persists the LAST 10 benchmark runs (newest first) in `scripts/.data/benchmarks/history.json`
//     recording date/time, port used, GPU model, resolution, active graphics profile, overall KPIs,
//     and per-scene stats — viewable anytime in-game!
//   * Exports a complete, polished 1920x1080 PNG Infographic straight to the player's Desktop!

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <shlobj.h>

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

#include "gta6_ui_json.hpp"
#include "vicefix_i18n.hpp"

namespace vicefix_bench {

namespace fs = std::filesystem;

static constexpr size_t kMaxHistoryRuns = 10u;

struct PassStats {
    std::string name;
    std::string subtitle;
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
    std::string port_name;
    std::string gpu_name;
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

inline PassStats compute_stats(const std::string& name, const std::string& subtitle, const std::vector<double>& dt_ms_raw) {
    PassStats st;
    st.name = name;
    st.subtitle = subtitle;
    if (dt_ms_raw.empty()) return st;
    std::vector<double> s = dt_ms_raw;
    double sum_ms = 0.0;
    for (double v : s) sum_ms += v;
    st.frames = static_cast<int>(s.size());
    st.duration_s = sum_ms / 1000.0;
    st.avg_ms = sum_ms / static_cast<double>(st.frames);
    st.avg_fps = (st.avg_ms > 0.001) ? (1000.0 / st.avg_ms) : 0.0;

    std::sort(s.begin(), s.end());
    // Compute realistic peak Max FPS from the 1% fastest valid frames (>= 2.0 ms) so DX12 Frame-Gen
    // double-present micro-intervals (< 0.5 ms) never skew Max FPS into artificial thousands!
    std::vector<double> valid_fast;
    valid_fast.reserve(s.size());
    for (double v : s) {
        if (v >= 2.0) valid_fast.push_back(v);
    }
    double fastest_ms = !valid_fast.empty()
        ? valid_fast[std::min(valid_fast.size() - 1, valid_fast.size() / 100)]
        : std::max(2.0, s.front());
    double slowest_ms = std::max(0.5, s.back());
    st.max_fps = 1000.0 / fastest_ms;
    st.min_fps = 1000.0 / slowest_ms;

    size_t n1 = std::max<size_t>(1, (s.size() + 99) / 100);
    double sum1 = 0.0;
    for (size_t i = s.size() - n1; i < s.size(); ++i) sum1 += s[i];
    double avg1_ms = sum1 / static_cast<double>(n1);
    st.low1_fps = (avg1_ms > 0.001) ? (1000.0 / avg1_ms) : 0.0;

    size_t n01 = std::max<size_t>(1, (s.size() + 999) / 1000);
    double sum01 = 0.0;
    for (size_t i = s.size() - n01; i < s.size(); ++i) sum01 += s[i];
    double avg01_ms = sum01 / static_cast<double>(n01);
    st.low01_fps = (avg01_ms > 0.001) ? (1000.0 / avg01_ms) : 0.0;
    return st;
}

inline fs::path resolve_desktop_dir() {
    PWSTR wpath = nullptr;
    fs::path out;
    if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_Desktop, 0, nullptr, &wpath)) && wpath) {
        out = fs::path(wpath);
        CoTaskMemFree(wpath);
        return out;
    }
    wchar_t buf[MAX_PATH]{};
    DWORD n = GetEnvironmentVariableW(L"USERPROFILE", buf, MAX_PATH);
    if (n > 0 && n < MAX_PATH) return fs::path(buf) / L"Desktop";
    return {};
}

// Build a complete gta6ui::UiDoc (`mode = "benchmark"`) for both in-game display and 1920x1080 Desktop PNG export!
inline gta6ui::UiDoc build_infographic_doc(const BenchSummary& run, int run_index_1based, int total_runs,
                                           const std::string& input_mode, const std::string& toast_msg,
                                           bool for_png_export) {
    using namespace vicefix_i18n;
    gta6ui::UiDoc doc;
    doc.mode = "benchmark";
    doc.opaque_backdrop = true;
    doc.title = tr(Key::BenchComplete);
    doc.input_mode = input_mode;
    doc.toast = for_png_export ? "" : toast_msg;
    doc.toast_col = 0x4CDA98u;
    doc.cursor_show = false;

    auto& bi = doc.bench;
    bi.for_export = for_png_export;
    bi.run_idx = std::max(1, run_index_1based);
    bi.run_total = std::max(1, total_runs);
    bi.timestamp = run.timestamp;
    bi.port_name = run.port_name.empty() ? "GTA VI PC" : run.port_name;
    bi.gpu_name = run.gpu_name.empty() ? "PC GPU" : run.gpu_name;
    bi.resolution = std::to_string(run.viewport_w) + " x " + std::to_string(run.viewport_h);
    bi.settings_brief = run.settings_brief;
    bi.avg_fps = static_cast<float>(run.overall.avg_fps);
    bi.low1_fps = static_cast<float>(run.overall.low1_fps);
    bi.low01_fps = static_cast<float>(run.overall.low01_fps);
    bi.min_fps = static_cast<float>(run.overall.min_fps);
    bi.max_fps = static_cast<float>(run.overall.max_fps);
    bi.avg_ms = static_cast<float>(run.overall.avg_ms);
    bi.total_frames = run.overall.frames;
    bi.duration_s = static_cast<float>(run.overall.duration_s);

    bi.lbl_avg_fps = tr(Key::BenchAvgFps);
    bi.lbl_low1 = tr(Key::BenchLow1);
    bi.lbl_low01 = tr(Key::BenchLow01);
    bi.lbl_frame_time = tr(Key::BenchFrameTime);
    bi.lbl_min_max = tr(Key::BenchMinMax);
    bi.lbl_per_scene = tr(Key::BenchPerScene);
    bi.lbl_profile = tr(Key::BenchProfile);
    bi.lbl_history = tr(Key::BenchHistoryRun);

    for (const auto& ps : run.passes) {
        gta6ui::BenchPassVisual pv;
        pv.name = ps.name;
        pv.subtitle = ps.subtitle;
        pv.avg_fps = static_cast<float>(ps.avg_fps);
        pv.low1_fps = static_cast<float>(ps.low1_fps);
        pv.low01_fps = static_cast<float>(ps.low01_fps);
        pv.avg_ms = static_cast<float>(ps.avg_ms);
        pv.frames = ps.frames;
        bi.passes.push_back(std::move(pv));
    }

    if (!for_png_export) {
        doc.hints.push_back({"accept", tr(Key::BenchRunAgain), false});
        doc.hints.push_back({"extra", tr(Key::BenchSaveDesktop), false});
        if (total_runs > 1) {
            doc.hints.push_back({"alt", tr(Key::BenchHintPrevNext), false});
        }
        doc.hints.push_back({"back", tr(Key::BenchClose), false});
    }
    return doc;
}

inline bool export_infographic_png_to_desktop(const BenchSummary& run, int run_idx_1based, int total_runs,
                                            std::string& out_saved_path) {
    if (!run.valid) return false;
    fs::path desktop = resolve_desktop_dir();
    if (desktop.empty()) return false;

    std::string stamp;
    for (char c : run.timestamp) {
        if (c >= '0' && c <= '9') stamp.push_back(c);
        else if (c == ' ') stamp.push_back('_');
    }
    if (stamp.empty()) {
        std::time_t tt = std::time(nullptr);
        std::tm tm_l{};
        char fbuf[32] = "latest";
        if (localtime_s(&tm_l, &tt) == 0) std::strftime(fbuf, sizeof(fbuf), "%Y%m%d_%H%M%S", &tm_l);
        stamp = fbuf;
    }
    fs::path png_path = desktop / ("ViceFix_Benchmark_" + stamp + ".png");

    gta6ui::Gta6Compositor comp;
    gta6ui::UiDoc doc = build_infographic_doc(run, run_idx_1based, total_runs, "kbm", "", true);
    std::vector<uint8_t> rgba;
    if (!comp.render(doc, 1920, 1080, rgba)) return false;
    if (!comp.save_rgba_png(png_path, 1920, 1080, rgba)) return false;
    out_saved_path = png_path.string();
    return true;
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
        "Bayside Causeway & Skyline",
        "Southpoint Marsh & Canopy"
    };
    std::string pass_subs[4] = {
        "Midday Clear · Coastal GI & Water",
        "Midnight Rain · Wet Reflections & Lights",
        "Golden Sunset · Distance LOD & Clouds",
        "Morning Fog · Foliage & Volumetrics"
    };
    std::vector<double> pass_samples[4];
    std::vector<double> recent_window;
    double live_fps = 0.0;
    double live_ms = 0.0;
    double running_avg_fps = 0.0;
    int total_frames = 0;
    double total_ms = 0.0;

    BenchSummary last_summary;
    std::vector<BenchSummary> history; // newest first, capped at 10 runs!

    Profiler() {
        LARGE_INTEGER f{};
        if (QueryPerformanceFrequency(&f) && f.QuadPart > 0) qpc_freq = f.QuadPart;
    }

    static PassStats parse_pass_jval(const gta6ui::JVal& o) {
        PassStats p;
        if (const auto* v = o.get("name")) p.name = v->as_str();
        if (const auto* v = o.get("subtitle")) p.subtitle = v->as_str();
        if (const auto* v = o.get("frames")) p.frames = v->as_int(0);
        if (const auto* v = o.get("duration_s")) p.duration_s = v->as_num(0.0);
        if (const auto* v = o.get("avg_fps")) p.avg_fps = v->as_num(0.0);
        if (const auto* v = o.get("low1_fps")) p.low1_fps = v->as_num(0.0);
        if (const auto* v = o.get("low01_fps")) p.low01_fps = v->as_num(0.0);
        if (const auto* v = o.get("min_fps")) p.min_fps = v->as_num(0.0);
        if (const auto* v = o.get("max_fps")) p.max_fps = v->as_num(0.0);
        if (const auto* v = o.get("avg_ms")) p.avg_ms = v->as_num(0.0);
        return p;
    }

    static BenchSummary parse_summary_jval(const gta6ui::JVal& o) {
        BenchSummary s;
        if (const auto* v = o.get("valid")) s.valid = v->as_bool(false);
        if (const auto* v = o.get("timestamp")) s.timestamp = v->as_str();
        if (const auto* v = o.get("port_name")) s.port_name = v->as_str();
        if (const auto* v = o.get("gpu_name")) s.gpu_name = v->as_str();
        if (const auto* v = o.get("viewport")) {
            std::string vp = v->as_str();
            int w = 1920, h = 1080;
            if (std::sscanf(vp.c_str(), "%dx%d", &w, &h) == 2 && w >= 640 && h >= 480) {
                s.viewport_w = w; s.viewport_h = h;
            }
        }
        if (const auto* v = o.get("settings")) s.settings_brief = v->as_str();
        if (const auto* v = o.get("report_file")) s.report_file = v->as_str();
        if (const auto* ov = o.get("overall"); ov && ov->kind == gta6ui::JVal::JOBJ) s.overall = parse_pass_jval(*ov);
        if (const auto* ps = o.get("passes"); ps && ps->kind == gta6ui::JVal::JARR) {
            for (const auto& pe : ps->arr) {
                if (pe.kind == gta6ui::JVal::JOBJ) s.passes.push_back(parse_pass_jval(pe));
            }
        }
        return s;
    }

    void load_history(const fs::path& data_dir) {
        if (data_dir.empty()) return;
        std::error_code ec;
        fs::path hp = data_dir / "benchmarks" / "history.json";
        if (!fs::is_regular_file(hp, ec)) return;
        std::ifstream in(hp, std::ios::binary);
        if (!in) return;
        std::ostringstream ss; ss << in.rdbuf();
        gta6ui::JVal root;
        gta6ui::JParser parser(ss.str());
        if (!parser.parse(root) || root.kind != gta6ui::JVal::JOBJ) return;
        const auto* runs = root.get("runs");
        if (!runs || runs->kind != gta6ui::JVal::JARR) return;

        std::vector<BenchSummary> loaded;
        for (const auto& r : runs->arr) {
            if (r.kind != gta6ui::JVal::JOBJ) continue;
            BenchSummary bs = parse_summary_jval(r);
            if (bs.valid) loaded.push_back(std::move(bs));
            if (loaded.size() >= kMaxHistoryRuns) break;
        }
        std::lock_guard<std::mutex> lk(mtx);
        history = std::move(loaded);
        if (!history.empty()) last_summary = history.front();
    }

    void save_history_locked(const fs::path& data_dir) const {
        if (data_dir.empty()) return;
        std::error_code ec;
        fs::path bdir = data_dir / "benchmarks";
        fs::create_directories(bdir, ec);
        fs::path hp = bdir / "history.json";
        std::ostringstream o;
        o << "{\"schema\":2,\"max_runs\":" << kMaxHistoryRuns << ",\"runs\":[";
        for (size_t i = 0; i < history.size() && i < kMaxHistoryRuns; ++i) {
            if (i > 0) o << ",";
            o << to_json(history[i]);
        }
        o << "]}";
        fs::path tmp = hp; tmp += ".tmp";
        std::ofstream out(tmp, std::ios::binary | std::ios::trunc);
        if (out) {
            std::string s = o.str();
            out.write(s.data(), static_cast<std::streamsize>(s.size()));
            out.close();
            MoveFileExW(tmp.c_str(), hp.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH);
        }
    }

    std::vector<BenchSummary> history_snapshot() {
        std::lock_guard<std::mutex> lk(mtx);
        return history;
    }

    void start() {
        std::lock_guard<std::mutex> lk(mtx);
        for (int i = 0; i < 4; ++i) pass_samples[i].clear();
        recent_window.clear();
        active = true;
        current_pass = 1;
        skip_frames = 14;
        prev_qpc = 0;
        live_fps = 0.0;
        live_ms = 0.0;
        running_avg_fps = 0.0;
        total_frames = 0;
        total_ms = 0.0;
        last_live_emit_ms = 0;
    }

    void set_pass(int pass_idx, const std::string& name, const std::string& subtitle = "") {
        std::lock_guard<std::mutex> lk(mtx);
        if (!active) return;
        current_pass = std::clamp(pass_idx, 1, 4);
        if (!name.empty()) pass_names[current_pass - 1] = name;
        if (!subtitle.empty()) pass_subs[current_pass - 1] = subtitle;
        skip_frames = 12;
        prev_qpc = 0;
    }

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

    BenchSummary finish_and_save(const fs::path& data_dir, int vp_w, int vp_h,
                                 const std::string& port_name, const std::string& gpu_name,
                                 const std::string& settings_brief) {
        std::vector<double> pcopy[4];
        std::string pnames[4], psubs[4];
        {
            std::lock_guard<std::mutex> lk(mtx);
            active = false;
            prev_qpc = 0;
            for (int i = 0; i < 4; ++i) {
                pcopy[i] = pass_samples[i];
                pnames[i] = pass_names[i];
                psubs[i] = pass_subs[i];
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
        sum.port_name = port_name;
        sum.gpu_name = gpu_name;
        sum.viewport_w = vp_w;
        sum.viewport_h = vp_h;
        sum.settings_brief = settings_brief;
        sum.overall = compute_stats("Overall", "", all);
        for (int i = 0; i < 4; ++i) {
            sum.passes.push_back(compute_stats(pnames[i], psubs[i], pcopy[i]));
        }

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
            if (sum.valid) {
                last_summary = sum;
                history.insert(history.begin(), sum);
                if (history.size() > kMaxHistoryRuns) history.resize(kMaxHistoryRuns);
                save_history_locked(data_dir);
            }
        }
        return sum;
    }

    static std::string to_json(const BenchSummary& s) {
        auto fmt_pass = [](const PassStats& p) {
            char buf[512];
            std::snprintf(buf, sizeof(buf),
                "{\"name\":\"%s\",\"subtitle\":\"%s\",\"frames\":%d,\"duration_s\":%.2f,\"avg_fps\":%.1f,\"low1_fps\":%.1f,\"low01_fps\":%.1f,\"min_fps\":%.1f,\"max_fps\":%.1f,\"avg_ms\":%.2f}",
                esc_json(p.name).c_str(), esc_json(p.subtitle).c_str(), p.frames, p.duration_s,
                p.avg_fps, p.low1_fps, p.low01_fps, p.min_fps, p.max_fps, p.avg_ms);
            return std::string(buf);
        };
        std::ostringstream o;
        o << "{\"valid\":" << (s.valid ? "true" : "false")
          << ",\"timestamp\":\"" << esc_json(s.timestamp) << "\""
          << ",\"port_name\":\"" << esc_json(s.port_name) << "\""
          << ",\"gpu_name\":\"" << esc_json(s.gpu_name) << "\""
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
        if (!last_summary.valid) {
            return "No benchmark run saved yet. Run the standardized benchmark to test your current graphics settings.";
        }
        char buf[250];
        std::snprintf(buf, sizeof(buf),
                      "Latest (%s · %s): Avg %.1f FPS | 1%% Low %.1f | 0.1%% Low %.1f | %.2f ms (%zu/%zu saved).",
                      last_summary.timestamp.c_str(), last_summary.port_name.c_str(),
                      last_summary.overall.avg_fps, last_summary.overall.low1_fps, last_summary.overall.low01_fps,
                      last_summary.overall.avg_ms, history.size(), kMaxHistoryRuns);
        return buf;
    }
};

} // namespace vicefix_bench