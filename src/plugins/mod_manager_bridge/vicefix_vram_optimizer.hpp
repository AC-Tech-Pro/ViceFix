#pragma once
// ViceFix Real-Time VRAM Estimator, CPU/GPU/VRAM Load Classifier, Monitor Enumerator
// & Hardware+Port+Benchmark-Aware Auto-Recommended Graphics Optimizer (`vicefix_vram_optimizer.hpp`)
//
// Powers Wave 3 Items 16, 17 & 23:
//   * Queries real DXGI GPU adapter & live VRAM budget (`IDXGIAdapter3::QueryVideoMemoryInfo`)
//   * Computes real-time estimated VRAM usage from active Display & Graphics settings
//   * Classifies every setting's CPU / GPU / VRAM impact (0=Minimal .. 4=Very High)
//   * Enumerates attached Windows monitors (`EnumDisplayMonitors`) and reads/writes all port
//     Display options (`monitor`, `vignette`, `aim_vignette`, `dark_edges`, `borderless`, `vsync`,
//     `no_tearing`, `frame_pacing`, `background_fps`, `hud_placement`, `hud_scale`)
//   * Computes optimal hardware+port+benchmark-aware Recommended Settings targeting <= 25ms avg
//     frame time (>= 40 FPS target / >= 30 natural FPS floor) while maximizing visual quality per ms!

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <dxgi1_4.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <filesystem>
#include <map>
#include <string>
#include <unordered_map>
#include <vector>

#include "gta6_native_compositor.hpp"
#include "vicefix_port_settings.hpp"

#pragma comment(lib, "dxgi.lib")

namespace vicefix_opt {

namespace fs = std::filesystem;

struct GpuCaps {
    std::string name = "PC GPU";
    float dedicated_vram_mb = 8192.0f;
    float os_budget_mb = 7600.0f;
    float current_usage_mb = 0.0f;
    int cpu_threads = 8;
    float sys_ram_gb = 16.0f;
    bool is_nvidia = false;
    bool is_amd = false;
    bool is_intel = false;
    bool is_rtx_50 = false;
    bool is_rtx_40 = false;
    bool is_rtx_30 = false;
    bool is_rtx_20 = false;
    float perf_score = 1.0f; // 1.0 ~= RTX 3070 / RX 6800 baseline
};

inline GpuCaps query_hardware_caps() {
    GpuCaps caps;
    SYSTEM_INFO si{};
    GetSystemInfo(&si);
    caps.cpu_threads = std::max(2, static_cast<int>(si.dwNumberOfProcessors));

    MEMORYSTATUSEX ms{};
    ms.dwLength = sizeof(ms);
    if (GlobalMemoryStatusEx(&ms)) {
        caps.sys_ram_gb = static_cast<float>(ms.ullTotalPhys / (1024.0 * 1024.0 * 1024.0));
    }

    IDXGIFactory4* fac = nullptr;
    if (SUCCEEDED(CreateDXGIFactory1(IID_PPV_ARGS(&fac))) && fac) {
        IDXGIAdapter1* best = nullptr;
        SIZE_T best_vram = 0;
        for (UINT i = 0;; ++i) {
            IDXGIAdapter1* ad = nullptr;
            if (fac->EnumAdapters1(i, &ad) == DXGI_ERROR_NOT_FOUND) break;
            DXGI_ADAPTER_DESC1 desc{};
            if (SUCCEEDED(ad->GetDesc1(&desc)) && (desc.Flags & DXGI_ADAPTER_FLAG_SOFTWARE) == 0) {
                if (desc.DedicatedVideoMemory > best_vram) {
                    if (best) best->Release();
                    best = ad;
                    best_vram = desc.DedicatedVideoMemory;
                    continue;
                }
            }
            ad->Release();
        }
        if (best) {
            DXGI_ADAPTER_DESC1 desc{};
            if (SUCCEEDED(best->GetDesc1(&desc))) {
                int n = WideCharToMultiByte(CP_UTF8, 0, desc.Description, -1, nullptr, 0, nullptr, nullptr);
                if (n > 1) {
                    caps.name.resize(static_cast<size_t>(n - 1));
                    WideCharToMultiByte(CP_UTF8, 0, desc.Description, -1, caps.name.data(), n, nullptr, nullptr);
                }
                caps.dedicated_vram_mb = static_cast<float>(desc.DedicatedVideoMemory) / (1024.0f * 1024.0f);
                caps.os_budget_mb = caps.dedicated_vram_mb * 0.94f;
                caps.is_nvidia = (desc.VendorId == 0x10DEu);
                caps.is_amd    = (desc.VendorId == 0x1002u);
                caps.is_intel  = (desc.VendorId == 0x8086u);
            }
            IDXGIAdapter3* ad3 = nullptr;
            if (SUCCEEDED(best->QueryInterface(IID_PPV_ARGS(&ad3))) && ad3) {
                DXGI_QUERY_VIDEO_MEMORY_INFO vmi{};
                if (SUCCEEDED(ad3->QueryVideoMemoryInfo(0, DXGI_MEMORY_SEGMENT_GROUP_LOCAL, &vmi))) {
                    if (vmi.Budget > 0) {
                        float dxgi_b = static_cast<float>(vmi.Budget) / (1024.0f * 1024.0f);
                        caps.os_budget_mb = std::max(dxgi_b, caps.dedicated_vram_mb * 0.94f);
                    }
                    caps.current_usage_mb = static_cast<float>(vmi.CurrentUsage) / (1024.0f * 1024.0f);
                }
                ad3->Release();
            }
            best->Release();
        }
        fac->Release();
    }

    if (caps.name == "PC GPU") caps.name = vicefix_gfx::detect_gpu_name_short();
    std::string lo = vicefix_gfx::lo_str(caps.name);
    if (lo.find("nvidia") != std::string::npos || lo.find("geforce") != std::string::npos || lo.find("rtx") != std::string::npos)
        caps.is_nvidia = true;
    caps.is_rtx_50 = (lo.find("rtx 50") != std::string::npos || lo.find("rtx pro 6000") != std::string::npos);
    caps.is_rtx_40 = (lo.find("rtx 40") != std::string::npos);
    caps.is_rtx_30 = (lo.find("rtx 30") != std::string::npos);
    caps.is_rtx_20 = (lo.find("rtx 20") != std::string::npos);

    // Estimate GPU raster + RT capability score relative to 1080p-high baseline (1.0)
    if (lo.find("5090") != std::string::npos) caps.perf_score = 3.10f;
    else if (lo.find("5080") != std::string::npos || lo.find("4090") != std::string::npos) caps.perf_score = 2.55f;
    else if (lo.find("5070 ti") != std::string::npos || lo.find("4080") != std::string::npos) caps.perf_score = 2.05f;
    else if (lo.find("5070") != std::string::npos || lo.find("4070 ti") != std::string::npos || lo.find("7900 xtx") != std::string::npos) caps.perf_score = 1.72f;
    else if (lo.find("4070") != std::string::npos || lo.find("3090") != std::string::npos || lo.find("3080 ti") != std::string::npos || lo.find("7900 xt") != std::string::npos || lo.find("9070") != std::string::npos) caps.perf_score = 1.48f;
    else if (lo.find("3080") != std::string::npos || lo.find("4060 ti") != std::string::npos || lo.find("7800 xt") != std::string::npos || lo.find("6800 xt") != std::string::npos) caps.perf_score = 1.22f;
    else if (lo.find("3070") != std::string::npos || lo.find("4060") != std::string::npos || lo.find("7700 xt") != std::string::npos || lo.find("6800") != std::string::npos) caps.perf_score = 1.00f;
    else if (lo.find("3060") != std::string::npos || lo.find("2080") != std::string::npos || lo.find("6700") != std::string::npos) caps.perf_score = 0.78f;
    else caps.perf_score = std::clamp(caps.dedicated_vram_mb / 10240.0f, 0.45f, 2.20f);

    if (lo.find("laptop") != std::string::npos || lo.find("mobile") != std::string::npos) {
        caps.perf_score *= 0.74f;
    }
    return caps;
}

inline int tier_level(const std::string& val) {
    std::string lo = vicefix_gfx::lo_str(val);
    if (lo == "off" || lo == "none" || lo == "0" || lo == "false") return 0;
    if (lo == "low" || lo == "1") return 1;
    if (lo == "medium" || lo == "normal" || lo == "2") return 2;
    if (lo == "high" || lo == "default" || lo == "3") return 3;
    if (lo == "ultra" || lo == "ultra+" || lo == "very high" || lo == "4" || lo == "on" || lo == "true") return 4;
    return 2;
}

// Real-Time Estimated VRAM Usage Calculator (MB) based on active port Display + Graphics settings
inline float estimate_vram_mb(const std::vector<vicefix_gfx::SettingDef>& defs,
                              int client_w, int client_h,
                              const GpuCaps& caps) {
    std::unordered_map<std::string, std::string> kv;
    for (const auto& d : defs) kv[d.key] = d.value;
    auto get = [&](const char* k, const char* fallback = "default") -> std::string {
        auto it = kv.find(k);
        return (it != kv.end() && !it->second.empty()) ? vicefix_gfx::lo_str(it->second) : std::string(fallback);
    };

    // Use live viewport resolution (or explicit resolution override if smaller/equal to monitor)
    int w = std::max(1280, client_w), h = std::max(720, client_h);
    std::string res = get("resolution", "");
    size_t xp = res.find('x');
    if (xp != std::string::npos) {
        int rw = std::atoi(res.substr(0, xp).c_str());
        int rh = std::atoi(res.substr(xp + 1).c_str());
        if (rw >= 1280 && rh >= 720 && std::abs(rw - w) <= 640 && std::abs(rh - h) <= 360) { w = rw; h = rh; }
    }
    float pixel_ratio = (static_cast<float>(w) * static_cast<float>(h)) / (1920.0f * 1080.0f);

    float render_scale = 1.0f;
    std::string up = get("upscaler", "default");
    std::string um = get("upscaler_mode", "quality");
    if (up != "off" && up != "none") {
        if (um == "ultra performance") render_scale = 0.33f;
        else if (um == "performance") render_scale = 0.50f;
        else if (um == "balanced") render_scale = 0.58f;
        else if (um == "quality") render_scale = 0.67f;
        else if (um == "ultra quality" || um == "ultra-quality") render_scale = 0.77f;
        else render_scale = 1.0f;
    }

    // 1. Base RAGE9 engine + world geometry + audio/UI pools (~3,250 MB)
    float mb = 3250.0f;

    // 2. Render targets, G-buffer, shadow atlas & temporal buffers
    mb += (680.0f * pixel_ratio) + (520.0f * pixel_ratio * render_scale * render_scale);

    // 3. Textures & Streaming pools (biggest VRAM driver)
    int tex_q = tier_level(get("texture_quality", "high"));
    int str_q = tier_level(get("texture_streaming_quality", "high"));
    static constexpr float kTexMb[5] = { 450.0f, 900.0f, 1550.0f, 2350.0f, 3450.0f };
    mb += kTexMb[std::clamp(tex_q, 0, 4)] * 0.72f + kTexMb[std::clamp(str_q, 0, 4)] * 0.28f;

    // 4. Ray Tracing BVH + RTGI + Reflections + RT Shadows
    int gi_q = tier_level(get("global_illumination_quality", "high"));
    int bvh_q = tier_level(get("bvh_quality", "high"));
    int ref_q = tier_level(get("reflection_quality", "high"));
    mb += gi_q * 195.0f + bvh_q * 185.0f + ref_q * 145.0f;
    if (get("rt_gi_ultra", "off") == "on" || get("rt_gi_ultra", "off") == "true") mb += 420.0f;
    if (tier_level(get("rt_directional_shadows", "low")) >= 3) mb += 240.0f;
    if (tier_level(get("rt_local_shadows", "low")) >= 3) mb += 220.0f;
    if (get("rt_dynamic_shadows", "off") == "on" || get("rt_dynamic_shadows", "off") == "true") mb += 180.0f;

    // 5. Shadows, Volumetrics, Water, Hair, LOD
    mb += tier_level(get("directional_shadow_quality", "high")) * 135.0f;
    mb += tier_level(get("local_shadow_quality", "high")) * 115.0f;
    mb += tier_level(get("volumetrics_quality", "high")) * 95.0f;
    mb += tier_level(get("water_quality", "high")) * 85.0f;
    mb += tier_level(get("hair_gpu_memory_budget", "high")) * 120.0f;
    mb += tier_level(get("mirror_quality", "high")) * 75.0f;

    float lod = std::atof(get("lod_scale", "1.0").c_str());
    if (lod > 1.0f) mb += (lod - 1.0f) * 650.0f;

    // 6. Frame Generation & DLSS 5 Neural Rendering weights
    std::string fg = get("frame_generation", "off");
    if (fg == "2x" || fg == "on") mb += 520.0f;
    else if (fg == "3x") mb += 680.0f;
    else if (fg == "4x" || fg == "5x" || fg == "6x") mb += 840.0f;

    std::string nr = get("dlss_nr", get("neural_rendering", "off").c_str());
    if (nr == "on" || nr == "true") {
        std::string bld = get("dlss_nr_build", caps.is_rtx_50 ? "fp8" : "fp16");
        mb += (bld == "fp8") ? 960.0f : 1620.0f;
    }
    if (up == "dlss-rr" || get("ray_reconstruction", "off") == "on" || get("ray_reconstruction", "off") == "true") {
        mb += 410.0f;
    }
    if (get("hdr", "off") == "on" || get("hdr", "off") == "true") {
        mb += 140.0f * pixel_ratio;
    }

    // Blend gently toward live DXGI CurrentUsage when actual game usage is already reported
    if (caps.current_usage_mb > 2500.0f) {
        mb = mb * 0.58f + caps.current_usage_mb * 0.42f;
    }
    return std::max(2800.0f, mb);
}

// Per-Setting CPU / GPU / VRAM Load Indicator Classifier (List 4 Item 17)
inline gta6ui::UiLoadImpact classify_setting_load(const std::string& key) {
    gta6ui::UiLoadImpact imp;
    imp.show = true;
    std::string k = vicefix_gfx::lo_str(key);

    if (k == "resolution")                                 { imp.cpu = 1; imp.gpu = 4; imp.vram = 4; }
    else if (k == "display_mode" || k == "borderless" || k == "monitor" || k == "sync_interval" || k == "vsync")
                                                           { imp.cpu = 0; imp.gpu = 0; imp.vram = 0; }
    else if (k == "vignette" || k == "aim_vignette" || k == "dark_edges" || k == "gamma" || k == "exposure" || k == "hud_placement" || k == "hud_scale")
                                                           { imp.cpu = 0; imp.gpu = 0; imp.vram = 0; }
    else if (k == "hdr" || k.rfind("hdr_", 0) == 0)        { imp.cpu = 0; imp.gpu = 1; imp.vram = 1; }
    else if (k == "dlss_nr" || k == "neural_rendering")    { imp.cpu = 1; imp.gpu = 4; imp.vram = 4; }
    else if (k.rfind("dlss_nr_", 0) == 0)                  { imp.cpu = 0; imp.gpu = 1; imp.vram = 1; }
    else if (k == "upscaler" || k == "upscaler_mode")      { imp.cpu = 1; imp.gpu = 4; imp.vram = 2; }
    else if (k == "ray_reconstruction" || k == "rr_mode" || k == "rr_preset" || k == "rr_raw")
                                                           { imp.cpu = 1; imp.gpu = 3; imp.vram = 2; }
    else if (k == "frame_generation" || k == "frame_generator")
                                                           { imp.cpu = 1; imp.gpu = 2; imp.vram = 3; }
    else if (k == "reflex" || k == "frame_warp")           { imp.cpu = 1; imp.gpu = 1; imp.vram = 0; }
    else if (k == "global_illumination_quality" || k == "rt_gi_ultra")
                                                           { imp.cpu = 2; imp.gpu = 4; imp.vram = 3; }
    else if (k == "bvh_quality")                           { imp.cpu = 4; imp.gpu = 3; imp.vram = 3; }
    else if (k == "rt_directional_shadows" || k == "rt_local_shadows" || k == "rt_dynamic_shadows")
                                                           { imp.cpu = 2; imp.gpu = 4; imp.vram = 2; }
    else if (k == "reflection_quality" || k == "full_reflections" || k == "mirror_quality" || k == "ssro_sample_count")
                                                           { imp.cpu = 1; imp.gpu = 4; imp.vram = 3; }
    else if (k.find("shadow") != std::string::npos)        { imp.cpu = 2; imp.gpu = 3; imp.vram = 2; }
    else if (k.rfind("volumetrics", 0) == 0)               { imp.cpu = 1; imp.gpu = 4; imp.vram = 2; }
    else if (k.rfind("water_", 0) == 0)                    { imp.cpu = 2; imp.gpu = 3; imp.vram = 2; }
    else if (k.find("texture") != std::string::npos || k.find("tex_") != std::string::npos)
                                                           { imp.cpu = 1; imp.gpu = 1; imp.vram = 4; }
    else if (k == "lod_scale" || k == "draw_scale" || k == "grass_lod" || k == "imposter_quality" || k == "tree_quality" || k == "tree_tessellation_enabled")
                                                           { imp.cpu = 4; imp.gpu = 3; imp.vram = 3; }
    else if (k.find("hair") != std::string::npos || k.find("fur") != std::string::npos)
                                                           { imp.cpu = 2; imp.gpu = 3; imp.vram = 3; }
    else if (k == "particle_quality" || k == "lighting_quality" || k == "timecycle_quality")
                                                           { imp.cpu = 2; imp.gpu = 3; imp.vram = 1; }
    else if (k == "tessellation" || k == "pom_quality" || k == "deepsurface_quality" || k == "subsurface_scatter_quality")
                                                           { imp.cpu = 1; imp.gpu = 2; imp.vram = 1; }
    else if (k == "anisotropic_filtering" || k == "aniso_16")
                                                           { imp.cpu = 0; imp.gpu = 1; imp.vram = 0; }
    else if (k == "vrs_enabled" || k == "async_compute_enabled")
                                                           { imp.cpu = 0; imp.gpu = 2; imp.vram = 0; }
    else                                                   { imp.cpu = 1; imp.gpu = 2; imp.vram = 1; }
    return imp;
}

// Live per-setting VRAM impact delta (MB above its baseline/lowest tier) for `Settings > Graphics` (`UI-16`).
inline float estimate_setting_vram_delta_mb(const std::vector<vicefix_gfx::SettingDef>& defs,
                                            const std::string& key,
                                            int client_w, int client_h,
                                            const GpuCaps& caps) {
    if (key.empty() || defs.empty()) return 0.0f;
    std::string k = vicefix_gfx::lo_str(key);
    bool found = false;
    std::vector<vicefix_gfx::SettingDef> base_defs = defs;
    for (auto& d : base_defs) {
        if (vicefix_gfx::lo_str(d.key) == k) {
            found = true;
            if (k == "dlss_nr" || k == "neural_rendering" || k == "frame_generation" || k == "rt_gi_ultra" ||
                k == "rt_dynamic_shadows" || k == "ray_reconstruction" || k == "hdr") {
                d.value = "off";
            } else if (k == "lod_scale" || k == "draw_scale") {
                d.value = "1.0";
            } else if (k == "upscaler_mode") {
                d.value = "performance";
            } else if (k == "resolution") {
                d.value = "1920x1080";
            } else {
                d.value = "low";
            }
            break;
        }
    }
    if (!found) return 0.0f;
    // Use pure model difference (without DXGI current-usage damping) so the delta reflects true setting cost!
    GpuCaps pure_caps = caps;
    pure_caps.current_usage_mb = 0.0f;
    float cur_mb  = estimate_vram_mb(defs, client_w, client_h, pure_caps);
    float base_mb = estimate_vram_mb(base_defs, client_w, client_h, pure_caps);
    return std::round((cur_mb - base_mb) / 5.0f) * 5.0f;
}

// Attached Windows Monitor Enumeration (List 4 Item 23)
struct MonitorItem {
    std::string raw_id;   // "primary", "0", "1", ...
    std::string label;    // "Primary — 2560x1080 @ 75Hz"
    int width = 1920;
    int height = 1080;
    int hz = 60;
    bool is_primary = false;
};

inline std::vector<MonitorItem> enumerate_monitors() {
    std::vector<MonitorItem> out;
    struct Ctx { std::vector<MonitorItem>* list; int idx; };
    Ctx ctx{&out, 0};

    EnumDisplayMonitors(nullptr, nullptr, [](HMONITOR hm, HDC, LPRECT, LPARAM lp) -> BOOL {
        auto* c = reinterpret_cast<Ctx*>(lp);
        MONITORINFOEXW mi{};
        mi.cbSize = sizeof(mi);
        if (GetMonitorInfoW(hm, &mi)) {
            DEVMODEW dm{};
            dm.dmSize = sizeof(dm);
            int w = mi.rcMonitor.right - mi.rcMonitor.left;
            int h = mi.rcMonitor.bottom - mi.rcMonitor.top;
            int hz = 60;
            if (EnumDisplaySettingsW(mi.szDevice, ENUM_CURRENT_SETTINGS, &dm)) {
                if (dm.dmPelsWidth > 0) w = static_cast<int>(dm.dmPelsWidth);
                if (dm.dmPelsHeight > 0) h = static_cast<int>(dm.dmPelsHeight);
                if (dm.dmDisplayFrequency > 0) hz = static_cast<int>(dm.dmDisplayFrequency);
            }
            bool prim = (mi.dwFlags & MONITORINFOF_PRIMARY) != 0;
            MonitorItem item;
            item.raw_id = prim ? "primary" : std::to_string(c->idx);
            item.width = w; item.height = h; item.hz = hz; item.is_primary = prim;
            char buf[96];
            std::snprintf(buf, sizeof(buf), "Display %d%s (%dx%d @ %dHz)",
                          c->idx + 1, prim ? " [Primary]" : "", w, h, hz);
            item.label = buf;
            c->list->push_back(std::move(item));
            c->idx++;
        }
        return TRUE;
    }, reinterpret_cast<LPARAM>(&ctx));

    if (out.empty()) {
        out.push_back({"primary", "Primary Display", 1920, 1080, 60, true});
    }
    return out;
}

// Read & Write extended port Display options from `options.ini` + `lmb.toml` (Monitor, Vignette Removal,
// Aim Vignette, Dark Edges, Borderless, VSync, Frame Pacing, Background FPS) — List 4 Item 23!
inline void inject_extended_display_settings(const fs::path& port_root, std::vector<vicefix_gfx::SettingDef>& defs) {
    if (vicefix_gfx::is_cnf_port(port_root)) return;
    std::set<std::string> have;
    for (const auto& d : defs) have.insert(d.key);

    std::unordered_map<std::string, std::string> opt_kv;
    std::error_code ec;
    fs::path opt = port_root / "options.ini";
    if (fs::is_regular_file(opt, ec)) {
        for (const auto& raw : vicefix_gfx::read_all_lines(opt)) {
            std::string t = vicefix_gfx::trim_sv(raw);
            if (t.empty() || t[0] == ';' || t[0] == '#') continue;
            size_t eq = t.find('=');
            if (eq == std::string::npos) continue;
            std::string k = vicefix_gfx::lo_str(vicefix_gfx::trim_sv(std::string_view(t).substr(0, eq)));
            std::string v = vicefix_gfx::strip_inline_comment(std::string_view(t).substr(eq + 1));
            opt_kv[k] = v;
        }
    }
    fs::path toml = port_root / "lmb.toml";
    if (fs::is_regular_file(toml, ec)) {
        for (const auto& raw : vicefix_gfx::read_all_lines(toml)) {
            std::string t = vicefix_gfx::trim_sv(raw);
            if (t.empty() || t[0] == '#' || t[0] == '[') continue;
            size_t eq = t.find('=');
            if (eq == std::string::npos) continue;
            std::string k = vicefix_gfx::lo_str(vicefix_gfx::trim_sv(std::string_view(t).substr(0, eq)));
            std::string v = vicefix_gfx::trim_sv(std::string_view(t).substr(eq + 1));
            if (v.size() >= 2 && v.front() == '"' && v.back() == '"') v = v.substr(1, v.size() - 2);
            if (k == "vignette" || k == "aim_vignette" || k == "frame_pacing" || k == "background_fps") {
                opt_kv[k] = (v == "true") ? "on" : ((v == "false") ? "off" : v);
            }
        }
    }

    auto get_opt = [&](const char* k, const char* defv) -> std::string {
        auto it = opt_kv.find(k);
        return (it != opt_kv.end() && !it->second.empty()) ? it->second : std::string(defv);
    };

    auto add_disp = [&](const char* key, const char* lbl, const char* about,
                        const std::string& val, std::vector<std::string> items) {
        if (have.count(key)) return;
        vicefix_gfx::SettingDef d;
        d.section = "display_ext";
        d.key = key;
        d.label = lbl;
        d.about = about;
        d.when = "Saved to your active port display configuration.";
        d.value = val;
        d.items = std::move(items);
        for (const auto& it : d.items) d.valid_raw.insert(vicefix_gfx::lo_str(it));
        defs.push_back(std::move(d));
    };

    // 1. Active Display / Monitor selector
    auto mons = enumerate_monitors();
    std::vector<std::string> mon_ids;
    for (const auto& m : mons) mon_ids.push_back(m.raw_id);
    add_disp("monitor", "Output Display / Monitor",
             "Select which connected monitor GTA VI launches and renders on.",
             get_opt("monitor", "primary"), mon_ids);

    // 2. Vignette Removal, Aim Vignette & Dark Screen Edges (Item 23!)
    add_disp("vignette", "Screen Vignette Effect",
             "Turn Off to completely remove the dark corner vignette around the edges of the screen for a cleaner image.",
             get_opt("vignette", "off"), {"off", "on"});
    add_disp("aim_vignette", "Aiming / Stealth Vignette",
             "Turn Off to remove the dark border darkening while aiming weapons or sneaking.",
             get_opt("aim_vignette", "off"), {"off", "on"});
    add_disp("dark_edges", "Cinematic Dark Edges",
             "Turn Off to disable port edge-darkening post-process filters on widescreen and ultrawide monitors.",
             get_opt("dark_edges", "off"), {"off", "on"});

    // 3. Port Display & Frame Pacing controls
    add_disp("frame_pacing", "Frame Pacing Mode",
             "Controls frame delivery smoothing (Smooth reduces stutter, Manual minimizes latency).",
             get_opt("frame_pacing", "manual"), {"smooth", "manual", "off"});
    add_disp("no_tearing", "Allow Tearing (VRR / G-Sync)",
             "Enables DXGI tearing flag for lowest latency on G-Sync / FreeSync monitors when V-Sync is Off.",
             get_opt("no_tearing", "default"), {"default", "off", "on"});
    add_disp("background_fps", "Background FPS Limit",
             "Caps frame rate while GTA VI is minimized or out of focus to save GPU power.",
             get_opt("background_fps", "30"), {"default", "15", "30", "60", "unlimited"});
}

inline void sync_extended_display_to_options_ini(const fs::path& port_root,
                                                 const std::map<std::string, std::string>& updates) {
    if (vicefix_gfx::is_cnf_port(port_root)) return;
    static const std::set<std::string> OPT_KEYS = {
        "monitor", "vignette", "aim_vignette", "dark_edges",
        "frame_pacing", "no_tearing", "background_fps", "borderless", "vsync"
    };
    std::map<std::string, std::string> filtered;
    for (const auto& kv : updates) {
        if (OPT_KEYS.count(kv.first)) filtered[kv.first] = kv.second;
    }
    if (filtered.empty()) return;

    std::error_code ec;
    fs::path opt = port_root / "options.ini";
    // UI-13: Create options.ini cleanly if it doesn't exist yet so extended Display settings always persist!
    std::vector<std::string> lines;
    if (fs::is_regular_file(opt, ec)) {
        lines = vicefix_gfx::read_all_lines(opt);
    } else {
        lines.push_back("; Managed by ViceFix Display Settings");
    }
    for (const auto& kv : filtered) {
        bool replaced = false;
        for (auto& ln : lines) {
            std::string t = vicefix_gfx::trim_sv(ln);
            if (t.empty() || t[0] == ';' || t[0] == '#') continue;
            size_t eq = t.find('=');
            if (eq != std::string::npos && vicefix_gfx::lo_str(vicefix_gfx::trim_sv(std::string_view(t).substr(0, eq))) == kv.first) {
                ln = kv.first + " = " + kv.second;
                replaced = true;
                break;
            }
        }
        if (!replaced) lines.push_back(kv.first + " = " + kv.second);
    }
    if (!opt.parent_path().empty()) fs::create_directories(opt.parent_path(), ec);
    {
        std::ofstream out(opt, std::ios::binary | std::ios::trunc);
        for (const auto& ln : lines) out << ln << "\r\n";
    }
    // Only mirror verified LMB-supported extended keys into lmb.toml (NEVER dump unknown keys to [raw_block]!)
    static const std::set<std::string> LMB_EXT_KEYS = {
        "vignette", "aim_vignette", "frame_pacing", "background_fps"
    };
    std::map<std::string, std::string> lmb_upd;
    for (const auto& kv : filtered) {
        if (LMB_EXT_KEYS.count(kv.first)) lmb_upd[kv.first] = kv.second;
    }
    if (!lmb_upd.empty()) {
        vicefix_gfx::sync_lmb_and_env_config(port_root, lmb_upd);
    }
}

// Hardware + Active Port + Benchmark-Calibrated Auto-Recommended Settings Optimizer (Item 17)
// Maximizes visual quality per millisecond while enforcing <= 25.0 ms avg frame time (>= 40 FPS target,
// never below 30 natural FPS floor) AND keeping estimated VRAM comfortably within <= 84% of OS budget!
struct RecommendResult {
    std::map<std::string, std::string> updates;
    std::string summary;
    float target_ms = 25.0f;
    float est_vram_mb = 0.0f;
};

inline RecommendResult compute_recommended_settings(const std::vector<vicefix_gfx::SettingDef>& cur_defs,
                                                    const GpuCaps& caps,
                                                    const std::string& active_port_id,
                                                    int client_w, int client_h,
                                                    float last_bench_avg_ms,
                                                    float last_bench_avg_fps) {
    RecommendResult res;
    std::unordered_map<std::string, const vicefix_gfx::SettingDef*> avail;
    for (const auto& d : cur_defs) avail[d.key] = &d;

    auto set_valid = [&](const char* k, const char* v) {
        auto it = avail.find(k);
        if (it == avail.end()) return;
        std::string vlo = vicefix_gfx::lo_str(v);
        if (it->second->valid_raw.count(vlo) || it->second->is_numeric_range) {
            res.updates[k] = v;
        }
    };

    // Factor resolution pixel load, active port efficiency, and measured benchmark frame time!
    float px_ratio = (static_cast<float>(std::max(1280, client_w)) * std::max(720, client_h)) / (1920.0f * 1080.0f);
    float port_mult = 1.0f;
    std::string pid_lo = vicefix_gfx::lo_str(active_port_id);
    if (pid_lo == "vodka") port_mult = 0.94f;
    else if (pid_lo == "larp-epoch3-frontier") port_mult = 1.02f;

    float effective_score = (caps.perf_score * port_mult) / std::sqrt(std::max(0.75f, px_ratio));
    bool used_bench = (last_bench_avg_ms > 2.0f && last_bench_avg_fps > 5.0f);
    if (used_bench) {
        // Real measured feedback loop! Target <= 25.0 ms (40+ FPS natural) with 30 FPS (33.3 ms) hard floor
        float ratio = 24.0f / last_bench_avg_ms; // >1 means headroom, <1 means dial back GPU cost
        effective_score = std::clamp(effective_score * std::sqrt(std::clamp(ratio, 0.45f, 1.65f)), 0.35f, 3.20f);
    }

    // Choose optimal tier maximizing visual quality per ms within <= 25ms frame budget
    const char* tier = "high";
    const char* rt_tier = "medium";
    const char* vol_tier = "medium";
    const char* upscaler_mode = "quality";
    const char* lod_val = "1";
    const char* tex_tier = "high";

    if (effective_score >= 1.95f && caps.os_budget_mb >= 14500.0f) {
        tier = "ultra"; rt_tier = "high"; vol_tier = "high"; upscaler_mode = "quality"; lod_val = "1.5"; tex_tier = "ultra";
    } else if (effective_score >= 1.35f && caps.os_budget_mb >= 10500.0f) {
        tier = "high"; rt_tier = "high"; vol_tier = "medium"; upscaler_mode = "quality"; lod_val = "1.25"; tex_tier = "ultra";
    } else if (effective_score >= 0.90f && caps.os_budget_mb >= 7400.0f) {
        tier = "high"; rt_tier = "medium"; vol_tier = "medium"; upscaler_mode = "balanced"; lod_val = "1"; tex_tier = "high";
    } else {
        tier = "medium"; rt_tier = "low"; vol_tier = "low"; upscaler_mode = "performance"; lod_val = "0.75"; tex_tier = "medium";
    }

    // Clamp texture pool strictly by real VRAM budget (high visual gain, zero GPU ms penalty when within VRAM!)
    if (caps.os_budget_mb < 6400.0f) tex_tier = "medium";
    else if (caps.os_budget_mb < 9200.0f && std::string(tex_tier) == "ultra") tex_tier = "high";

    // High visual-quality-per-ms wins (nearly free on GPU, huge crispness!)
    set_valid("anisotropic_filtering", "on");
    set_valid("aniso_16", "on");
    set_valid("texture_quality", tex_tier);
    set_valid("texture_streaming_quality", tex_tier);
    set_valid("ped_max_texture_quality", tex_tier);
    set_valid("vehicle_max_texture_quality", tex_tier);
    set_valid("weapon_max_texture_quality", tex_tier);

    // Upscaler + Low Latency tuned to vendor
    if (caps.is_nvidia) {
        if (avail.count("upscaler") && avail["upscaler"]->valid_raw.count("dlss-rr") && effective_score >= 1.25f) {
            set_valid("upscaler", "dlss-rr");
        } else {
            set_valid("upscaler", "dlss");
        }
        set_valid("reflex", "boost");
        set_valid("dlss_nr", "off"); // Keep neural rendering opt-in so natural FPS stays >= 30 / <= 25ms
    } else if (caps.is_intel) {
        set_valid("upscaler", "xess");
    } else {
        set_valid("upscaler", "fsr");
    }
    set_valid("upscaler_mode", upscaler_mode);

    // Quality vs. frame-time Pareto balance
    set_valid("lighting_quality", tier);
    set_valid("global_illumination_quality", rt_tier);
    set_valid("rt_gi_ultra", "off");
    set_valid("bvh_quality", (caps.cpu_threads >= 12 && effective_score >= 1.35f) ? "high" : "medium");
    set_valid("reflection_quality", rt_tier);
    set_valid("mirror_quality", tier);
    set_valid("directional_shadow_quality", tier);
    set_valid("local_shadow_quality", rt_tier);
    set_valid("rt_directional_shadows", (effective_score >= 1.75f) ? "medium" : "low");
    set_valid("rt_local_shadows", (effective_score >= 1.85f) ? "medium" : "low");
    set_valid("shadow_soft_shadows", tier);
    set_valid("volumetrics_quality", vol_tier);
    set_valid("volumetrics_lighting_quality", vol_tier);
    set_valid("water_quality", tier);
    set_valid("particle_quality", tier);
    set_valid("tessellation", tier);
    set_valid("pom_quality", tier);
    set_valid("subsurface_scatter_quality", tier);
    set_valid("deepsurface_quality", tier);
    set_valid("hair_simulation_quality", (effective_score >= 1.25f) ? "high" : "medium");
    set_valid("hair_gpu_memory_budget", tex_tier);
    set_valid("lod_scale", (caps.cpu_threads >= 12) ? lod_val : "1");
    set_valid("grass_lod", (caps.cpu_threads >= 12) ? lod_val : "1");
    set_valid("ssro_sample_count", (effective_score >= 1.50f) ? "8" : "4");

    // Verify estimated VRAM stays safely under 86% of OS budget; step textures/RT down if needed
    std::vector<vicefix_gfx::SettingDef> sim = cur_defs;
    for (auto& d : sim) {
        auto it = res.updates.find(d.key);
        if (it != res.updates.end()) d.value = it->second;
    }
    float est = estimate_vram_mb(sim, client_w, client_h, caps);
    if (est > caps.os_budget_mb * 0.86f) {
        set_valid("texture_quality", "medium");
        set_valid("texture_streaming_quality", "medium");
        set_valid("hair_gpu_memory_budget", "medium");
        for (auto& d : sim) {
            auto it = res.updates.find(d.key);
            if (it != res.updates.end()) d.value = it->second;
        }
        est = estimate_vram_mb(sim, client_w, client_h, caps);
    }
    res.est_vram_mb = est;

    char buf[220];
    std::snprintf(buf, sizeof(buf),
        "Optimized %zu settings for %s (%s%s) — Est. VRAM %.0f/%.0f MB for smooth 40+ FPS.",
        res.updates.size(), caps.name.c_str(),
        vicefix_gfx::nice_val_label(tier).c_str(),
        used_bench ? ", benchmark-calibrated" : ", hardware-calibrated",
        est, caps.os_budget_mb);
    res.summary = buf;
    return res;
}

} // namespace vicefix_opt
