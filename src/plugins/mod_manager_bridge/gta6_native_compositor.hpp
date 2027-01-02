#pragma once
// GTA VI Native Direct2D + DirectWrite Vector Menu Compositor (`gta6_native_compositor.hpp`)
//
// Renders 100% pixel-faithful GTA VI 1.0.2.1 Settings & Pay 'n' Spray UI screens to straight RGBA8
// buffers for direct upload into:
//   1. GTA VI's own native engine `TxdStore` (`vise_gameui_api_v1::picture_rgba`) drawn inside
//      the game's own frame via `GRAPHICS::_DRAW_SCRIPT_SPRITE_WITH_UV` (ZERO ImGui overlay!), AND
//   2. `Pause > Mods` 60 FPS canvas when the game's Pause Menu freezes script threads.
//
// Visual fidelity matched 1:1 against GTA VI 1.0.2.1 Settings (`ui_kit_look.luau`, `kit_atlas.cpp`):
//   * Exact 5x4 bilinear measured GTA VI Settings magenta-plum gradient + dark-plum palm silhouettes
//   * True Direct2D anti-aliased slanted parallelogram tabs (`L1/LB/Q` .. active white .. `R1/RB/E`)
//   * True DirectWrite condensed bold uppercase display typography (`Arial Nova Cond` / `Bahnschrift`)
//     and crisp regular geometric sans (`Arial Nova` / `Bahnschrift`) with `**bold**` inline runs
//   * Smooth 3-stop white-to-translucent sweeping row highlight, crisp 1px hairline row dividers
//   * Authentic GTA VI rose-pink sliders (`#F478A8`) with taller vertical notch thumb, pink pill toggle
//     switches with circular white knob, vector `<` `>` choice chevrons, trackless thin scrollbar
//   * Open right editorial column with fading rose-pink rule & optional Settings-style photo info_box
//   * Native Pay 'n' Spray dark-slate left curtain + transparent center for live 3D orbiting vehicles
//   * Authentic vector PlayStation (△ □ ○ ×) / Xbox (A B X Y) / KBM button glyphs & vector arrow cursor

#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <d2d1.h>
#include <dwrite.h>
#include <dwrite_3.h>
#include <wincodec.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <filesystem>
#include <string>
#include <unordered_map>
#include <vector>

#pragma comment(lib, "d2d1.lib")
#pragma comment(lib, "dwrite.lib")
#pragma comment(lib, "windowscodecs.lib")
#pragma comment(lib, "ole32.lib")

namespace gta6ui {

struct UiBar {
    std::string label;
    float value = 0.0f; // 0..100
    std::string text;
    uint32_t color = 0xFD8AB4u;
};

struct UiRow {
    // "header" | "toggle" | "slider" | "choice" | "action" | "item" | "mod" | "ach"
    std::string kind = "action";
    std::string label;
    std::string sub;       // optional second line (showrooms/hotels/pets)
    std::string val_text;  // right text ("On", "$185,000", "Standard", "1.00x", "CORE", "100G")
    uint32_t val_col = 0u; // 0 = default white/ink
    uint32_t accent = 0u;  // optional thin left bar (e.g. owned pink stripe)
    bool bool_val = false;
    bool locked = false;
    float slider_frac = 0.0f;
    int choice_idx = 1;
    int choice_tot = 1;
    int grade = 0;         // 0=none, 1=Bronze, 2=Silver, 3=Gold, 4=Platinum, 5=ViceFix
    int progress = 0;      // 0..100
    bool unlocked = false;
};

struct AchStatsSummary {
    int unlocked_official = 0, total_official = 55;
    int gs_earned = 0, gs_total = 1000;
    int plat_got = 0, plat_tot = 1;
    int gold_got = 0, gold_tot = 2;
    int silver_got = 0, silver_tot = 6;
    int bronze_got = 0, bronze_tot = 46;
    int vf_got = 0, vf_tot = 10;
    bool show_secrets = false;
    int sel_grade = 0;
    int sel_progress = 0;
    bool sel_unlocked = false;
    int sel_gs = 0;
    std::string sel_status;
    std::string sel_grade_label;
    std::string lbl_completion = "COMPLETION";
    std::string lbl_gamerscore = "GAMERSCORE";
    std::string lbl_trophies   = "TROPHIES";
    std::string lbl_plat       = "PLATINUM";
    std::string lbl_gold       = "GOLD";
    std::string lbl_silver     = "SILVER";
    std::string lbl_bronze     = "BRONZE";
};

struct BenchPassVisual {
    std::string name;
    std::string subtitle;
    float avg_fps = 0.0f;
    float low1_fps = 0.0f;
    float low01_fps = 0.0f;
    float avg_ms = 0.0f;
    int frames = 0;
};

struct BenchInfographic {
    bool for_export = false;
    int run_idx = 1;
    int run_total = 1;
    std::string timestamp;
    std::string port_name;
    std::string gpu_name;
    std::string resolution;
    std::string settings_brief;
    float avg_fps = 0.0f;
    float low1_fps = 0.0f;
    float low01_fps = 0.0f;
    float min_fps = 0.0f;
    float max_fps = 0.0f;
    float avg_ms = 0.0f;
    int total_frames = 0;
    float duration_s = 0.0f;
    std::string lbl_avg_fps    = "AVERAGE FPS";
    std::string lbl_low1       = "1% LOW";
    std::string lbl_low01      = "0.1% LOW";
    std::string lbl_frame_time = "AVG FRAME TIME";
    std::string lbl_min_max    = "MIN / MAX FPS";
    std::string lbl_per_scene  = "SCENE BREAKDOWN";
    std::string lbl_profile    = "GRAPHICS PROFILE & HARDWARE";
    std::string lbl_history    = "RUN HISTORY";
    std::vector<BenchPassVisual> passes;
};

struct UiDetail {
    std::string title;
    std::string body; // supports **bold** inline words
    std::string extra_label;
    std::string extra_text;
    std::string box_image;   // path relative to scripts/
    std::string box_heading;
    std::string box_text;
    // Showroom compact bottom-right spec card fields
    std::string price_text;
    std::string maker_line;
    std::string spec_line1;
    std::string spec_line2;
    uint32_t spec_line2_col = 0x4CDA98u;
    std::vector<UiBar> bars;
};

struct UiHint {
    std::string action;       // "accept" | "back" | "alt" | "extra" | "restore" | "hold_bench" | "search"
    std::string label;
    bool disabled = false;
    float hold_frac = 0.0f;   // 0..1 circular hold progress ring (e.g. Hold-to-Benchmark!)
    std::string key_override; // optional KBM keycap override (e.g. "R", "/", "TAB")
};

struct UiVramBar {
    bool show = false;
    float used_mb = 0.0f;
    float budget_mb = 8192.0f;
    std::string label = "VIDEO MEMORY";
    std::string gpu_label;
    std::string status_note;
};

struct UiSearchBar {
    bool show = false;
    bool typing = false;
    std::string prefix = "SEARCH:";
    std::string query;
    std::string placeholder = "Press / to search mods...";
    std::string filter_badge;
};

struct UiLoadImpact {
    bool show = false;
    int cpu = 0;  // 0=Minimal, 1=Low, 2=Medium, 3=High, 4=Very High
    int gpu = 0;
    int vram = 0;
    float vram_delta_mb = 0.0f;
};

struct UiDoc {
    std::string mode = "settings"; // "settings" | "showroom"
    bool opaque_backdrop = false;  // true for Pause > Mods; false = translucent over HUD_PauseMenu blur
    float anim_alpha = 1.0f;
    std::string title;
    std::vector<std::string> tabs;
    int tab_idx = 0;
    int tab_hover = -1;
    std::string section_head;      // optional header directly above list
    std::string sub_banner;        // optional pink micro-label above list (e.g. storage slots)

    std::vector<UiRow> rows;
    int sel_idx = 0;
    int scroll_idx = 0;
    int hover_idx = -1;
    int sel_num = 0;               // 1-based selectable item number for `1 / N`
    int total_items = 0;

    bool has_balance = false;
    std::string buckme_str;
    std::string cash_str;
    bool pay_buckme = true;

    UiDetail detail;
    UiVramBar vram_bar;
    UiSearchBar search_bar;
    UiLoadImpact load_impact;
    AchStatsSummary ach_stats;
    BenchInfographic bench;
    std::string toast;
    uint32_t toast_col = 0xFD8AB4u;
    std::string footnote;
    std::vector<UiHint> hints;

    std::string input_mode = "kbm"; // "kbm" | "xbox" | "ps"
    bool cursor_show = false;
    float cursor_x = 0.0f;
    float cursor_y = 0.0f;
};

// Shared layout metrics so hit-testing (C++ & Luau) and rendering match to the exact pixel!
// Pixel-measured from GTA VI 1.0.2.1 native screenshots (1920x1080, 2560x1081, 3440x1440):
// GTA VI ALWAYS renders Settings, Pause, and Pay 'n' Spray UI inside a centered 16:9 safe frame
// (`safe_w = min(sw, sh * 1.7604)`), letting only full-screen backdrops bleed across 21:9 wings.
struct UiLayout {
    float sw = 1920.0f, sh = 1080.0f, u = 1.0f;
    float safe_x0 = 0.0f, safe_w = 1920.0f;
    float panel_x = 0.0f, panel_w = 540.0f;
    float list_x = 32.0f, list_y = 138.0f, list_w = 929.0f, list_bot = 920.0f;
    float row_h = 64.0f, hdr_h = 72.0f;
    float tab_y = 74.0f, tab_h = 34.0f;
    float detail_x = 1170.0f, detail_w = 690.0f;
    float hints_right = 1880.0f;
    int max_rows = 10;
};

struct NativeIconRgba {
    uint32_t w = 0u, h = 0u;
    std::vector<uint8_t> rgba; // straight RGBA8
};

inline UiLayout compute_layout(float sw, float sh, bool is_showroom, bool has_sub_rows) {
    UiLayout L;
    L.sw = std::max(640.0f, sw);
    L.sh = std::max(480.0f, sh);
    // Exact Rockstar GTA VI 1.0.2.1 layout geometry (verified side-by-side against live native Scaleform
    // Pause > Mods on 2560x1081 ultrawide & 1920x1080 16:9):
    //   * All widget sizes, row heights & fonts scale strictly by `u = sh / 1080.0` (never stretched by sw!)
    //   * Left column & showroom curtain anchor flush to left edge (`x = 32 * u`), keeping ultrawide 3D view huge
    //   * Right detail column, spec card & button hints anchor flush to right edge (`sw - 38 * u`)!
    L.u = std::clamp(L.sh / 1080.0f, 0.72f, 2.2f);
    const float u = L.u;

    if (is_showroom) {
        L.safe_x0 = 0.0f;
        L.safe_w = L.sw;
        L.hints_right = L.sw - 38.0f * u;
        L.panel_x = 0.0f;
        L.panel_w = std::min(540.0f * u, L.sw * 0.34f);
        L.list_x = 32.0f * u;
        L.list_w = L.panel_w - 64.0f * u;
        L.tab_y = 74.0f * u;
        L.tab_h = 33.0f * u;
        L.list_y = 158.0f * u;
        L.row_h = 64.0f * u;
        L.hdr_h = 54.0f * u;
        L.list_bot = L.sh - 144.0f * u;
        L.max_rows = std::clamp(static_cast<int>((L.list_bot - L.list_y) / L.row_h), 5, 11);
        L.detail_w = std::min(430.0f * u, L.sw * 0.28f);
        L.detail_x = L.hints_right - L.detail_w;
    } else {
        // UI-11: Center Settings, Mods, Saves, Achievements & Benchmark cleanly inside a 16:9 safe frame
        // on 21:9 / 32:9 ultrawide displays while letting the plum backdrop + Vice palms bleed edge-to-edge!
        L.safe_w = std::min(L.sw, L.sh * (16.0f / 9.0f));
        L.safe_x0 = (L.sw - L.safe_w) * 0.5f;
        L.hints_right = L.safe_x0 + L.safe_w - 38.0f * u;
        L.panel_x = L.safe_x0;
        L.panel_w = L.safe_w;
        L.list_x = L.safe_x0 + 32.0f * u;
        L.list_w = std::min(928.0f * u, std::max(560.0f * u, L.safe_w * 0.484f));
        L.tab_y = 74.0f * u;
        L.tab_h = 34.0f * u;
        L.list_y = has_sub_rows ? (184.0f * u) : (138.0f * u);
        L.row_h = has_sub_rows ? (66.0f * u) : (62.0f * u);
        L.hdr_h = 72.0f * u;
        L.list_bot = L.sh - 150.0f * u;
        L.max_rows = std::clamp(static_cast<int>((L.list_bot - L.list_y) / L.row_h), 6, 12);
        L.detail_w = std::min(660.0f * u, std::max(280.0f * u, (L.safe_w - 32.0f * u - L.list_w - 138.0f * u)));
        L.detail_x = L.safe_x0 + L.safe_w - 70.0f * u - L.detail_w;
    }
    return L;
}

class Gta6Compositor {
public:
    Gta6Compositor() = default;
    ~Gta6Compositor() { shutdown(); }

    void set_scripts_dir(const std::filesystem::path& dir) { scripts_dir_ = dir; }

    // Supplies genuine GTA VI button sprites extracted from `scaleform_platform_xbsx.rpf` (`input_icons.gfx`).
    // Normalizes every icon's drawn dimensions against `btn_a`'s exact opaque pixel height (matching `ui_kit_draw.luau`
    // `Draw.button_size`: `bw = icon.w * (30*k) / btn_a.h`, `bh = icon.h * (30*k) / btn_a.h` -> 1:1 proportions!).
    void set_native_icons(const std::unordered_map<std::string, NativeIconRgba>& icons) {
        if (icons.empty()) return;
        native_icons_rgba_ = icons;
        ref_btn_a_h_ = 0.0f;
        auto ait = native_icons_rgba_.find("btn_a");
        if (ait != native_icons_rgba_.end() && ait->second.h > 4u) {
            ref_btn_a_h_ = static_cast<float>(ait->second.h);
        }
        for (auto& kv : native_icons_d2d_) {
            if (kv.second) kv.second->Release();
        }
        native_icons_d2d_.clear();
    }

    bool ensure_init() {
        if (ready_) return true;
        HRESULT hr = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
        com_inited_ = (hr == S_OK || hr == S_FALSE);

        if (FAILED(CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER,
                                    IID_PPV_ARGS(&wic_))) || !wic_) {
            shutdown();
            return false;
        }
        if (FAILED(D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, &d2d_)) || !d2d_) {
            shutdown();
            return false;
        }
        if (FAILED(DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED, __uuidof(IDWriteFactory),
                                       reinterpret_cast<IUnknown**>(&dwrite_))) || !dwrite_) {
            shutdown();
            return false;
        }

        // UI-10: Load bundled ViceFix TTF fonts (`font_cond.ttf`, `font_body.ttf`, etc.) into a DirectWrite
        // private font collection so typography is 100% consistent across every Windows machine!
        load_bundled_fonts();
        if (cond_family_.empty()) {
            cond_family_ = pick_font_family({L"Arial Nova Cond", L"Bahnschrift", L"Arial Narrow", L"Segoe UI"});
        }
        if (body_family_.empty()) {
            body_family_ = pick_font_family({L"Arial Nova", L"Bahnschrift", L"Segoe UI", L"Arial"});
        }
        ready_ = true;
        return true;
    }

    void shutdown() {
        clear_target();
        for (auto& kv : wic_cache_) {
            if (kv.second) kv.second->Release();
        }
        wic_cache_.clear();
        if (grad_src_wic_) { grad_src_wic_->Release(); grad_src_wic_ = nullptr; }
        if (font_coll_) { font_coll_->Release(); font_coll_ = nullptr; }
        if (dwrite_) { dwrite_->Release(); dwrite_ = nullptr; }
        if (d2d_) { d2d_->Release(); d2d_ = nullptr; }
        if (wic_) { wic_->Release(); wic_ = nullptr; }
        if (com_inited_) { CoUninitialize(); com_inited_ = false; }
        ready_ = false;
    }

    // Renders `doc` to straight RGBA8 at target resolution `w x h`.
    bool render(const UiDoc& doc, uint32_t w, uint32_t h, std::vector<uint8_t>& out_rgba) {
        if (w < 320 || h < 200 || w > 3840 || h > 2160) return false;
        if (!ensure_init()) return false;
        if (!ensure_target(w, h)) return false;

        const bool is_showroom  = (doc.mode == "showroom");
        const bool is_ach_stats = (doc.mode == "achievements_stats");
        const bool is_benchmark = (doc.mode == "benchmark");
        bool has_sub_rows = doc.search_bar.show;
        for (const auto& r : doc.rows) {
            if (!r.sub.empty()) { has_sub_rows = true; break; }
        }
        const UiLayout L = compute_layout(static_cast<float>(w), static_cast<float>(h), is_showroom, has_sub_rows);
        const float u = L.u;
        const float ea = std::clamp(doc.anim_alpha, 0.0f, 1.0f);

        rt_->BeginDraw();
        rt_->SetAntialiasMode(D2D1_ANTIALIAS_MODE_PER_PRIMITIVE);
        rt_->SetTextAntialiasMode(D2D1_TEXT_ANTIALIAS_MODE_GRAYSCALE);
        rt_->Clear(D2D1::ColorF(0.0f, 0.0f, 0.0f, 0.0f));

        if (is_ach_stats) {
            draw_achievements_stats(L, doc, ea);
            if (!doc.toast.empty()) {
                draw_text_outlined_cond(utf8_to_w(doc.toast), 44.0f * u, L.sh - 56.0f * u, 18.0f * u,
                                        col_hex(doc.toast_col, ea), L.sw * 0.55f, DWRITE_TEXT_ALIGNMENT_LEADING);
            }
            if (!doc.hints.empty()) draw_hints(L, doc.hints, doc.input_mode, ea);
            if (doc.cursor_show && doc.input_mode == "kbm") draw_vector_cursor(doc.cursor_x, doc.cursor_y, u);
        } else if (is_benchmark) {
            draw_benchmark_infographic(L, doc, ea);
            if (!doc.toast.empty()) {
                draw_text_outlined_cond(utf8_to_w(doc.toast), 48.0f * u, L.sh - 56.0f * u, 18.0f * u,
                                        col_hex(doc.toast_col, ea), L.sw * 0.55f, DWRITE_TEXT_ALIGNMENT_LEADING);
            }
            if (!doc.hints.empty() && !doc.bench.for_export) draw_hints(L, doc.hints, doc.input_mode, ea);
            if (doc.cursor_show && doc.input_mode == "kbm" && !doc.bench.for_export) draw_vector_cursor(doc.cursor_x, doc.cursor_y, u);
        } else {
            // 1. Backdrop
            if (is_showroom) {
                draw_showroom_curtain(L, ea);
            } else {
                draw_settings_backdrop(L, doc.opaque_backdrop ? 1.0f : (0.90f * ea));
            }

            // 2. Top-Left Condensed Title
            draw_text_cond(to_upper_w(doc.title), L.list_x, 24.0f * u, 34.0f * u,
                           DWRITE_FONT_WEIGHT_BOLD, col_f(249, 249, 249, ea),
                           L.sw * 0.62f, DWRITE_TEXT_ALIGNMENT_LEADING);

            // 2B. Optional Top-Right Native GTA-Style Real-Time VRAM Budget Bar (Settings > Graphics)
            if (doc.vram_bar.show) {
                draw_vram_bar(L, doc.vram_bar, ea);
            }

            // 3. Top-Right Native Shadowed BuckMe / Cash Balance
            if (doc.has_balance) {
                draw_balance(L, doc.buckme_str, doc.cash_str, doc.pay_buckme, ea);
            }

            // 4. Slanted Parallelogram Tab Bar (`[L1/LB/Q]` .. tabs .. `[R1/RB/E]`)
            if (!doc.tabs.empty()) {
                draw_tabs(L, doc.tabs, doc.tab_idx, doc.tab_hover, doc.input_mode, ea);
            }

            // 4B. Optional Native Search Bar directly under Tabs (Dedicated Mods Browser)
            if (doc.search_bar.show) {
                draw_search_bar(L, doc.search_bar, ea);
            }

            // 5. Optional Top Section Heading or Micro-Banner above list
            if (!doc.section_head.empty()) {
                draw_text_cond(to_upper_w(doc.section_head), L.list_x, L.list_y - 44.0f * u, 24.5f * u,
                               DWRITE_FONT_WEIGHT_BOLD, col_f(249, 249, 249, ea),
                               L.list_w + 120.0f * u, DWRITE_TEXT_ALIGNMENT_LEADING);
            } else if (!doc.sub_banner.empty()) {
                draw_text_cond(to_upper_w(doc.sub_banner), L.list_x, L.list_y - 30.0f * u, 16.5f * u,
                               DWRITE_FONT_WEIGHT_BOLD, col_f(253, 138, 180, ea),
                               L.list_w, DWRITE_TEXT_ALIGNMENT_LEADING);
            }

            // 6. Left Column List (Section headers, sweeping white-to-translucent highlight, sliders, switches, choices)
            draw_list(L, doc, ea);

            // 7. Right Editorial Detail Column OR Compact Bottom-Right Showroom Vehicle Spec Box
            if (is_showroom) {
                draw_showroom_card(L, doc.detail, ea);
            } else {
                draw_editorial_detail(L, doc.detail, doc.load_impact, ea);
            }

            // 8. Toast notification near bottom-left
            if (!doc.toast.empty()) {
                draw_text_outlined_cond(utf8_to_w(doc.toast), L.list_x + 4.0f * u, L.sh - 56.0f * u, 18.0f * u,
                                        col_hex(doc.toast_col, ea), L.list_w + 220.0f * u, DWRITE_TEXT_ALIGNMENT_LEADING);
            }

            // 9. Bottom-Right Authentic Outlined Rockstar Button Hints
            if (!doc.hints.empty()) {
                draw_hints(L, doc.hints, doc.input_mode, ea);
            }

            // 10. Crisp Vector Pointer Cursor (KBM Mouse Mode)
            if (doc.cursor_show && doc.input_mode == "kbm") {
                draw_vector_cursor(doc.cursor_x, doc.cursor_y, u);
            }
        }

        HRESULT hr = rt_->EndDraw();
        if (FAILED(hr)) {
            if (hr == D2DERR_RECREATE_TARGET) clear_target();
            return false;
        }

        // Copy premultiplied BGRA from WIC bitmap -> straight RGBA8
        return copy_unpremultiplied_rgba(w, h, out_rgba);
    }

    // Splits a full-width straight RGBA8 buffer into left or right half with `pad` pixels of
    // horizontal overlap across the center seam so GPU bilinear filtering has ZERO 1px seam!
    static void split_horizontal_half_padded(const std::vector<uint8_t>& full, uint32_t fw, uint32_t fh,
                                             bool right_half, uint32_t pad,
                                             std::vector<uint8_t>& out, uint32_t& out_w, uint32_t& out_h,
                                             float& out_u0, float& out_u1) {
        uint32_t mid = fw / 2u;
        uint32_t p = std::min(pad, std::min(mid, fw - mid));
        uint32_t x0 = right_half ? (mid - p) : 0u;
        uint32_t x1 = right_half ? fw : (mid + p);
        out_w = x1 - x0;
        out_h = fh;
        out_u0 = right_half ? (static_cast<float>(p) / static_cast<float>(out_w)) : 0.0f;
        out_u1 = right_half ? 1.0f : (static_cast<float>(mid) / static_cast<float>(out_w));
        out.resize(static_cast<size_t>(out_w) * out_h * 4u);
        for (uint32_t y = 0; y < fh; ++y) {
            const uint8_t* src = full.data() + (static_cast<size_t>(y) * fw + x0) * 4u;
            uint8_t* dst = out.data() + static_cast<size_t>(y) * out_w * 4u;
            std::memcpy(dst, src, static_cast<size_t>(out_w) * 4u);
        }
    }

    // Renders a crisp standalone 32x32 vector arrow cursor once (drawn as sprite #3 for 0-cost smooth mouse motion!)
    bool render_cursor_sprite(std::vector<uint8_t>& out_rgba) {
        if (!ensure_init()) return false;
        IWICBitmap* cbmp = nullptr;
        ID2D1RenderTarget* crt = nullptr;
        ID2D1SolidColorBrush* cbr = nullptr;
        if (FAILED(wic_->CreateBitmap(32, 32, GUID_WICPixelFormat32bppPBGRA, WICBitmapCacheOnDemand, &cbmp)) || !cbmp)
            return false;
        D2D1_RENDER_TARGET_PROPERTIES props = D2D1::RenderTargetProperties(
            D2D1_RENDER_TARGET_TYPE_SOFTWARE,
            D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED), 96.0f, 96.0f);
        bool ok = false;
        if (SUCCEEDED(d2d_->CreateWicBitmapRenderTarget(cbmp, props, &crt)) && crt &&
            SUCCEEDED(crt->CreateSolidColorBrush(D2D1::ColorF(1, 1, 1, 1), &cbr)) && cbr) {
            crt->BeginDraw();
            crt->SetAntialiasMode(D2D1_ANTIALIAS_MODE_PER_PRIMITIVE);
            crt->Clear(D2D1::ColorF(0, 0, 0, 0));
            ID2D1PathGeometry* geo = nullptr;
            if (SUCCEEDED(d2d_->CreatePathGeometry(&geo)) && geo) {
                ID2D1GeometrySink* sink = nullptr;
                if (SUCCEEDED(geo->Open(&sink)) && sink) {
                    sink->BeginFigure(D2D1::Point2F(3.0f, 3.0f), D2D1_FIGURE_BEGIN_FILLED);
                    sink->AddLine(D2D1::Point2F(3.0f, 24.0f));
                    sink->AddLine(D2D1::Point2F(8.8f, 19.0f));
                    sink->AddLine(D2D1::Point2F(13.0f, 27.5f));
                    sink->AddLine(D2D1::Point2F(16.4f, 25.8f));
                    sink->AddLine(D2D1::Point2F(12.2f, 17.5f));
                    sink->AddLine(D2D1::Point2F(19.0f, 17.2f));
                    sink->EndFigure(D2D1_FIGURE_END_CLOSED);
                    sink->Close();
                    sink->Release();
                }
                cbr->SetColor(col_f(14, 14, 22, 0.94f));
                crt->DrawGeometry(geo, cbr, 2.8f);
                cbr->SetColor(col_f(249, 249, 249, 1.0f));
                crt->FillGeometry(geo, cbr);
                geo->Release();
            }
            if (SUCCEEDED(crt->EndDraw())) {
                WICRect rc{0, 0, 32, 32};
                IWICBitmapLock* lock = nullptr;
                if (SUCCEEDED(cbmp->Lock(&rc, WICBitmapLockRead, &lock)) && lock) {
                    UINT stride = 0, bsz = 0; BYTE* src = nullptr;
                    if (SUCCEEDED(lock->GetStride(&stride)) && SUCCEEDED(lock->GetDataPointer(&bsz, &src)) && src) {
                        out_rgba.resize(32u * 32u * 4u);
                        for (uint32_t y = 0; y < 32; ++y) {
                            const uint8_t* s = src + y * stride;
                            uint8_t* d = out_rgba.data() + y * 32u * 4u;
                            for (uint32_t x = 0; x < 32; ++x) {
                                uint8_t bp = s[0], gp = s[1], rp = s[2], a = s[3];
                                if (a == 0) { d[0] = d[1] = d[2] = d[3] = 0; }
                                else if (a == 255) { d[0] = rp; d[1] = gp; d[2] = bp; d[3] = 255; }
                                else {
                                    uint32_t h = a >> 1;
                                    d[0] = static_cast<uint8_t>(std::min<uint32_t>(255u, (rp * 255u + h) / a));
                                    d[1] = static_cast<uint8_t>(std::min<uint32_t>(255u, (gp * 255u + h) / a));
                                    d[2] = static_cast<uint8_t>(std::min<uint32_t>(255u, (bp * 255u + h) / a));
                                    d[3] = a;
                                }
                                s += 4; d += 4;
                            }
                        }
                        ok = true;
                    }
                    lock->Release();
                }
            }
        }
        if (cbr) cbr->Release();
        if (crt) crt->Release();
        if (cbmp) cbmp->Release();
        return ok;
    }

    // Saves a straight RGBA8 buffer cleanly to disk as a lossless PNG using Windows WIC!
    bool save_rgba_png(const std::filesystem::path& out_path, uint32_t w, uint32_t h, const std::vector<uint8_t>& rgba) {
        if (w == 0 || h == 0 || rgba.size() < static_cast<size_t>(w) * h * 4u) return false;
        if (!ensure_init()) return false;
        std::error_code ec;
        if (out_path.has_parent_path()) std::filesystem::create_directories(out_path.parent_path(), ec);

        // Convert straight RGBA -> BGRA for WIC PNG encoder
        std::vector<uint8_t> bgra(static_cast<size_t>(w) * h * 4u);
        for (size_t i = 0; i < static_cast<size_t>(w) * h; ++i) {
            bgra[i * 4 + 0] = rgba[i * 4 + 2];
            bgra[i * 4 + 1] = rgba[i * 4 + 1];
            bgra[i * 4 + 2] = rgba[i * 4 + 0];
            bgra[i * 4 + 3] = rgba[i * 4 + 3];
        }

        IWICStream* stream = nullptr;
        IWICBitmapEncoder* enc = nullptr;
        IWICBitmapFrameEncode* frame = nullptr;
        bool ok = false;
        if (SUCCEEDED(wic_->CreateStream(&stream)) && stream) {
            if (SUCCEEDED(stream->InitializeFromFilename(out_path.c_str(), GENERIC_WRITE))) {
                if (SUCCEEDED(wic_->CreateEncoder(GUID_ContainerFormatPng, nullptr, &enc)) && enc) {
                    if (SUCCEEDED(enc->Initialize(stream, WICBitmapEncoderNoCache)) &&
                        SUCCEEDED(enc->CreateNewFrame(&frame, nullptr)) && frame) {
                        if (SUCCEEDED(frame->Initialize(nullptr)) &&
                            SUCCEEDED(frame->SetSize(w, h))) {
                            WICPixelFormatGUID pf = GUID_WICPixelFormat32bppBGRA;
                            if (SUCCEEDED(frame->SetPixelFormat(&pf)) &&
                                SUCCEEDED(frame->WritePixels(h, w * 4u, static_cast<UINT>(bgra.size()), bgra.data())) &&
                                SUCCEEDED(frame->Commit()) &&
                                SUCCEEDED(enc->Commit())) {
                                ok = true;
                            }
                        }
                        frame->Release();
                    }
                    enc->Release();
                }
            }
            stream->Release();
        }
        return ok;
    }

    // Renders a refined Rockstar-native GTA VI Achievement Unlocked popup card (560x112 straight RGBA8)
    bool render_achievement_toast(const std::string& banner_lbl, const std::string& title, const std::string& body,
                                  int gamerscore, int grade, const std::string& grade_lbl,
                                  uint32_t& out_w, uint32_t& out_h, std::vector<uint8_t>& out_rgba) {
        out_w = 560u;
        out_h = 112u;
        if (!ensure_init()) return false;
        if (!ensure_target(out_w, out_h)) return false;

        const float W = static_cast<float>(out_w);
        const float H = static_cast<float>(out_h);
        const uint32_t accent = grade_color_hex(grade, true);

        rt_->BeginDraw();
        rt_->SetAntialiasMode(D2D1_ANTIALIAS_MODE_PER_PRIMITIVE);
        rt_->SetTextAntialiasMode(D2D1_TEXT_ANTIALIAS_MODE_GRAYSCALE);
        rt_->Clear(D2D1::ColorF(0, 0, 0, 0));

        // Soft dark-slate GTA VI HUD surface (`#1E1E2C` @ 95%) with subtle outer rim & left/top grade accent
        D2D1_ROUNDED_RECT bg_rr = D2D1::RoundedRect(D2D1::RectF(2.0f, 2.0f, W - 2.0f, H - 2.0f), 6.0f, 6.0f);
        brush_->SetColor(col_f(24, 24, 36, 0.95f));
        rt_->FillRoundedRectangle(bg_rr, brush_);
        brush_->SetColor(col_f(255, 255, 255, 0.14f));
        rt_->DrawRoundedRectangle(bg_rr, brush_, 1.2f);

        // Left vertical grade accent bar + top subtle fading gradient glow
        brush_->SetColor(col_hex(accent, 0.98f));
        rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(2.0f, 2.0f, 7.5f, H - 2.0f), 3.0f, 3.0f), brush_);
        D2D1_GRADIENT_STOP gstops[2] = {
            {0.0f, col_hex(accent, 0.24f)},
            {1.0f, col_hex(accent, 0.00f)},
        };
        ID2D1GradientStopCollection* gsc = nullptr;
        if (SUCCEEDED(rt_->CreateGradientStopCollection(gstops, 2, &gsc)) && gsc) {
            ID2D1LinearGradientBrush* glg = nullptr;
            if (SUCCEEDED(rt_->CreateLinearGradientBrush(
                    D2D1::LinearGradientBrushProperties(D2D1::Point2F(7.0f, 0.0f), D2D1::Point2F(220.0f, 0.0f)),
                    gsc, &glg)) && glg) {
                rt_->FillRectangle(D2D1::RectF(7.0f, 3.0f, 220.0f, H - 3.0f), glg);
                glg->Release();
            }
            gsc->Release();
        }

        // Left circular trophy medallion
        const float mcx = 58.0f, mcy = H * 0.5f, mr = 32.0f;
        brush_->SetColor(col_f(16, 16, 26, 0.95f));
        rt_->FillEllipse(D2D1::Ellipse(D2D1::Point2F(mcx, mcy), mr + 2.0f, mr + 2.0f), brush_);
        brush_->SetColor(col_hex(accent, 0.85f));
        rt_->DrawEllipse(D2D1::Ellipse(D2D1::Point2F(mcx, mcy), mr, mr), brush_, 2.2f);
        draw_trophy_emblem(mcx, mcy, mr * 0.68f, grade, true, 1.0f);

        // Right-aligned Gamerscore / Grade badge pill
        float right_room = 18.0f;
        if (gamerscore > 0 || !grade_lbl.empty()) {
            std::string badge_top = (gamerscore > 0) ? (std::to_string(gamerscore) + "G") : (grade == 5 ? "V+" : grade_lbl);
            std::string badge_sub = (gamerscore > 0) ? grade_lbl : "VICEPLUS";
            const float bw = 96.0f, bh = 54.0f;
            const float bx = W - bw - 18.0f, by = (H - bh) * 0.5f;
            brush_->SetColor(col_f(255, 255, 255, 0.07f));
            rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(bx, by, bx + bw, by + bh), 4.0f, 4.0f), brush_);
            brush_->SetColor(col_hex(accent, 0.45f));
            rt_->DrawRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(bx, by, bx + bw, by + bh), 4.0f, 4.0f), brush_, 1.0f);
            draw_text_cond(to_upper_w(badge_top), bx + bw * 0.5f, by + 6.0f, 20.0f, DWRITE_FONT_WEIGHT_BOLD,
                           col_hex(accent, 1.0f), bw - 6.0f, DWRITE_TEXT_ALIGNMENT_CENTER);
            draw_text_cond(to_upper_w(badge_sub), bx + bw * 0.5f, by + 31.0f, 12.0f, DWRITE_FONT_WEIGHT_BOLD,
                           col_f(218, 218, 228, 0.82f), bw - 6.0f, DWRITE_TEXT_ALIGNMENT_CENTER);
            right_room = bw + 32.0f;
        }

        // Center text stack: localized "ACHIEVEMENT UNLOCKED" + Bold Title + Clean Subtitle
        const float tx = 108.0f;
        const float tw = W - tx - right_room;
        draw_text_cond(to_upper_w(banner_lbl), tx, 15.0f, 13.5f, DWRITE_FONT_WEIGHT_BOLD,
                       col_f(253, 138, 180, 0.98f), tw, DWRITE_TEXT_ALIGNMENT_LEADING);
        const float title_sz = (title.size() > 24u) ? 16.5f : ((title.size() > 19u) ? 19.5f : 23.0f);
        draw_text_cond(to_upper_w(title), tx, 36.0f, title_sz, DWRITE_FONT_WEIGHT_BOLD,
                       col_f(249, 249, 249, 1.0f), tw, DWRITE_TEXT_ALIGNMENT_LEADING);
        if (!body.empty()) {
            draw_text_body(utf8_to_w(body), tx, 67.0f, 14.5f, DWRITE_FONT_WEIGHT_REGULAR,
                           col_f(216, 216, 226, 0.90f), tw, DWRITE_TEXT_ALIGNMENT_LEADING);
        }

        HRESULT hr = rt_->EndDraw();
        if (FAILED(hr)) {
            if (hr == D2DERR_RECREATE_TARGET) clear_target();
            return false;
        }
        return copy_unpremultiplied_rgba(out_w, out_h, out_rgba);
    }

    // Renders Rockstar's authentic GTA VI Left-Side First-Time Discovery Editorial Card (480x272 RGBA8)
    // Used live on the DX12 HUD (`vicefix:discovery_card`) AND headlessly in `vicefix_headless_lab.exe`!
    bool render_discovery_card(const std::string& kicker, const std::string& title, const std::string& body,
                               const std::string& footer, const std::string& input_mode, float progress_rem,
                               uint32_t& out_w, uint32_t& out_h, std::vector<uint8_t>& out_rgba) {
        out_w = 480u;
        out_h = 272u;
        if (!ensure_init()) return false;
        if (!ensure_target(out_w, out_h)) return false;

        const float W = static_cast<float>(out_w);
        const float H = static_cast<float>(out_h);
        const float pad_x = 24.0f;

        rt_->BeginDraw();
        rt_->SetAntialiasMode(D2D1_ANTIALIAS_MODE_PER_PRIMITIVE);
        rt_->SetTextAntialiasMode(D2D1_TEXT_ANTIALIAS_MODE_GRAYSCALE);
        rt_->Clear(D2D1::ColorF(0, 0, 0, 0));

        // Translucent dark obsidian card (`HUD_BACKGROUND_DARK`) with crisp hairline border
        D2D1_ROUNDED_RECT bg_rr = D2D1::RoundedRect(D2D1::RectF(1.0f, 1.0f, W - 1.0f, H - 1.0f), 4.0f, 4.0f);
        brush_->SetColor(col_f(17, 16, 26, 0.93f));
        rt_->FillRoundedRectangle(bg_rr, brush_);
        brush_->SetColor(col_f(255, 255, 255, 0.14f));
        rt_->DrawRoundedRectangle(bg_rr, brush_, 1.0f);

        // Top subtle plum title gradient band
        D2D1_GRADIENT_STOP stops[2] = {
            {0.0f, col_f(72, 34, 82, 0.62f)},
            {1.0f, col_f(32, 20, 44, 0.12f)},
        };
        ID2D1GradientStopCollection* gsc = nullptr;
        if (SUCCEEDED(rt_->CreateGradientStopCollection(stops, 2, &gsc)) && gsc) {
            ID2D1LinearGradientBrush* lg = nullptr;
            if (SUCCEEDED(rt_->CreateLinearGradientBrush(
                    D2D1::LinearGradientBrushProperties(D2D1::Point2F(5.0f, 0.0f), D2D1::Point2F(W, 0.0f)),
                    gsc, &lg)) && lg) {
                rt_->FillRectangle(D2D1::RectF(5.0f, 2.0f, W - 2.0f, 78.0f), lg);
                lg->Release();
            }
            gsc->Release();
        }

        // Signature 4.5px Vice Rose left vertical accent stripe
        brush_->SetColor(col_f(253, 138, 180, 0.98f));
        rt_->FillRectangle(D2D1::RectF(1.0f, 1.0f, 5.5f, H - 1.0f), brush_);
        // Subtle divider below title
        brush_->SetColor(col_f(253, 138, 180, 0.42f));
        rt_->FillRectangle(D2D1::RectF(pad_x, 78.0f, W - pad_x, 79.5f), brush_);

        // Kicker & condensed bold Title
        draw_text_cond(to_upper_w(kicker.empty() ? "FIRST DISCOVERY" : kicker), pad_x, 14.0f, 13.5f,
                       DWRITE_FONT_WEIGHT_BOLD, col_f(253, 138, 180, 0.98f), W - pad_x * 2.0f,
                       DWRITE_TEXT_ALIGNMENT_LEADING);
        draw_text_cond(to_upper_w(title), pad_x, 34.0f, 25.0f,
                       DWRITE_FONT_WEIGHT_BOLD, col_f(249, 249, 250, 1.0f), W - pad_x * 2.0f,
                       DWRITE_TEXT_ALIGNMENT_LEADING);

        // Wrapped body prose
        IDWriteTextFormat* bfmt = nullptr;
        if (SUCCEEDED(dwrite_->CreateTextFormat(body_family_.c_str(), nullptr, DWRITE_FONT_WEIGHT_REGULAR,
                DWRITE_FONT_STYLE_NORMAL, DWRITE_FONT_STRETCH_NORMAL, 15.8f, L"en-us", &bfmt)) && bfmt) {
            bfmt->SetWordWrapping(DWRITE_WORD_WRAPPING_WRAP);
            bfmt->SetTextAlignment(DWRITE_TEXT_ALIGNMENT_LEADING);
            std::wstring wb = utf8_to_w(body);
            brush_->SetColor(col_f(232, 233, 240, 0.96f));
            rt_->DrawText(wb.c_str(), static_cast<UINT32>(wb.size()), bfmt,
                          D2D1::RectF(pad_x, 90.0f, W - pad_x, 198.0f), brush_);
            bfmt->Release();
        }

        // Optional highlighted footer line
        if (!footer.empty()) {
            draw_text_cond(to_upper_w(footer), pad_x, 200.0f, 14.5f, DWRITE_FONT_WEIGHT_BOLD,
                           col_f(253, 138, 180, 0.95f), W - pad_x * 2.0f, DWRITE_TEXT_ALIGNMENT_LEADING);
        }

        // UI-09: Real native KBM / Xbox / DualSense glyphs on Discovery Card (ZERO raw ASCII `[ENTER]/[ESC]`!)
        {
            const float cy_p = H - 28.0f;
            const float btn_d = 21.0f;
            float rx = W - pad_x;
            const bool is_ps = (input_mode == "ps");
            const bool is_xb = (input_mode == "xbox");

            auto draw_dc_disc = [&](float cx, float cy, bool is_back) {
                const float r_out = btn_d * 0.5f;
                brush_->SetColor(col_f(28, 28, 33, 0.96f));
                rt_->FillEllipse(D2D1::Ellipse(D2D1::Point2F(cx, cy), r_out, r_out), brush_);
                brush_->SetColor(col_f(249, 249, 249, 0.98f));
                rt_->FillEllipse(D2D1::Ellipse(D2D1::Point2F(cx, cy), r_out - 1.6f, r_out - 1.6f), brush_);
                if (is_ps) {
                    const float r = btn_d * 0.24f;
                    brush_->SetColor(col_f(28, 28, 33, 1.0f));
                    if (is_back) {
                        rt_->DrawEllipse(D2D1::Ellipse(D2D1::Point2F(cx, cy), r, r), brush_, 1.8f);
                    } else {
                        rt_->DrawLine(D2D1::Point2F(cx - r * 0.85f, cy - r * 0.85f), D2D1::Point2F(cx + r * 0.85f, cy + r * 0.85f), brush_, 1.8f);
                        rt_->DrawLine(D2D1::Point2F(cx + r * 0.85f, cy - r * 0.85f), D2D1::Point2F(cx - r * 0.85f, cy + r * 0.85f), brush_, 1.8f);
                    }
                } else {
                    draw_text_cond(is_back ? L"B" : L"A", cx, cy - 8.0f, 13.5f, DWRITE_FONT_WEIGHT_BOLD,
                                   col_f(28, 28, 33, 1.0f), btn_d, DWRITE_TEXT_ALIGNMENT_CENTER);
                }
            };

            if (is_xb || is_ps) {
                if (!(is_xb && draw_native_xbox_icon("btn_b", rx - btn_d * 0.5f, cy_p, btn_d, 0.98f))) {
                    draw_dc_disc(rx - btn_d * 0.5f, cy_p, true);
                }
                rx -= btn_d + 6.0f;
                draw_text_cond(L"/", rx, cy_p - 8.0f, 13.0f, DWRITE_FONT_WEIGHT_BOLD,
                               col_f(188, 190, 204, 0.78f), 12.0f, DWRITE_TEXT_ALIGNMENT_TRAILING);
                rx -= 12.0f;
                if (!(is_xb && draw_native_xbox_icon("btn_a", rx - btn_d * 0.5f, cy_p, btn_d, 0.98f))) {
                    draw_dc_disc(rx - btn_d * 0.5f, cy_p, false);
                }
                rx -= btn_d + 10.0f;
            } else {
                const float kh = 21.0f;
                const float w_esc = 36.0f;
                draw_key_pill(rx - w_esc, cy_p - kh * 0.5f, w_esc, kh, L"ESC", 0.85f, 0.98f);
                rx -= w_esc + 6.0f;
                draw_text_cond(L"/", rx, cy_p - 8.0f, 13.0f, DWRITE_FONT_WEIGHT_BOLD,
                               col_f(188, 190, 204, 0.78f), 12.0f, DWRITE_TEXT_ALIGNMENT_TRAILING);
                rx -= 12.0f;
                const float w_ent = 52.0f;
                draw_key_pill(rx - w_ent, cy_p - kh * 0.5f, w_ent, kh, L"ENTER", 0.85f, 0.98f);
                rx -= w_ent + 10.0f;
            }
            draw_text_cond(L"CONTINUE", rx, cy_p - 8.5f, 13.5f, DWRITE_FONT_WEIGHT_BOLD,
                           col_f(232, 234, 244, 0.94f), 140.0f, DWRITE_TEXT_ALIGNMENT_TRAILING);
        }

        // Smooth bottom progress bar
        float rem = std::clamp(progress_rem, 0.0f, 1.0f);
        brush_->SetColor(col_f(255, 255, 255, 0.10f));
        rt_->FillRectangle(D2D1::RectF(5.5f, H - 5.0f, W - 1.0f, H - 1.0f), brush_);
        brush_->SetColor(col_f(253, 138, 180, 0.94f));
        rt_->FillRectangle(D2D1::RectF(5.5f, H - 5.0f, 5.5f + (W - 6.5f) * rem, H - 1.0f), brush_);

        HRESULT hr = rt_->EndDraw();
        if (FAILED(hr)) {
            if (hr == D2DERR_RECREATE_TARGET) clear_target();
            return false;
        }
        return copy_unpremultiplied_rgba(out_w, out_h, out_rgba);
    }

    // Computes exact slanted tab X/W bounds matching `draw_tabs` (for pixel-accurate mouse click hit-testing!)
    void measure_tabs(const UiLayout& L, const std::vector<std::string>& tabs,
                      std::vector<float>& out_x, std::vector<float>& out_w) {
        out_x.clear(); out_w.clear();
        if (tabs.empty() || !ensure_init()) return;
        const float u = L.u;
        const float k = L.sh / 1041.0f;
        const bool multi = tabs.size() > 1;
        float cx = L.list_x + (multi ? (46.0f * k) : 0.0f);
        const float tab_px = 19.5f * u;
        for (const auto& t : tabs) {
            float tw = measure_text(to_upper_w(t), cond_family_, tab_px, DWRITE_FONT_WEIGHT_BOLD, DWRITE_FONT_STRETCH_CONDENSED) + 32.0f * u;
            out_x.push_back(cx);
            out_w.push_back(tw);
            cx += tw + 5.0f * u;
        }
    }

private:
    bool ready_ = false;
    bool com_inited_ = false;
    std::filesystem::path scripts_dir_;
    IWICImagingFactory* wic_ = nullptr;
    ID2D1Factory* d2d_ = nullptr;
    IDWriteFactory* dwrite_ = nullptr;
    IDWriteFontCollection1* font_coll_ = nullptr;
    IWICBitmap* target_wic_ = nullptr;
    ID2D1RenderTarget* rt_ = nullptr;
    ID2D1SolidColorBrush* brush_ = nullptr;
    uint32_t target_w_ = 0u, target_h_ = 0u;

    IWICBitmap* grad_src_wic_ = nullptr;
    ID2D1Bitmap* grad_d2d_ = nullptr;
    std::unordered_map<std::string, IWICBitmapSource*> wic_cache_;
    std::unordered_map<std::string, ID2D1Bitmap*> d2d_cache_;
    std::unordered_map<std::string, NativeIconRgba> native_icons_rgba_;
    std::unordered_map<std::string, ID2D1Bitmap*> native_icons_d2d_;
    float ref_btn_a_h_ = 0.0f;

    std::wstring cond_family_;
    std::wstring body_family_;

    void load_bundled_fonts() {
        if (!dwrite_) return;
        IDWriteFactory5* dw5 = nullptr;
        if (FAILED(dwrite_->QueryInterface(__uuidof(IDWriteFactory5), reinterpret_cast<void**>(&dw5))) || !dw5) {
            return;
        }
        std::vector<std::filesystem::path> dirs;
        if (!scripts_dir_.empty()) {
            dirs.push_back(scripts_dir_ / "leonida_icons");
            dirs.push_back(scripts_dir_.parent_path() / "assets" / "icons");
            dirs.push_back(scripts_dir_ / "assets" / "icons");
        }
        // Fallback for standalone headless lab or local dev runs
        std::error_code ec;
        std::filesystem::path cwd = std::filesystem::current_path(ec);
        if (!cwd.empty()) {
            dirs.push_back(cwd / "src" / "assets" / "icons");
            dirs.push_back(cwd / "leonida_icons");
        }
        std::filesystem::path font_dir;
        for (const auto& d : dirs) {
            if (std::filesystem::is_regular_file(d / "font_cond.ttf", ec) ||
                std::filesystem::is_regular_file(d / "font_body.ttf", ec)) {
                font_dir = d;
                break;
            }
        }
        if (font_dir.empty()) { dw5->Release(); return; }

        IDWriteFontSetBuilder1* builder = nullptr;
        if (FAILED(dw5->CreateFontSetBuilder(&builder)) || !builder) {
            dw5->Release();
            return;
        }

        auto add_ttf = [&](const wchar_t* fname) -> std::wstring {
            std::filesystem::path fp = font_dir / fname;
            if (!std::filesystem::is_regular_file(fp, ec)) return {};
            IDWriteFontFile* ff = nullptr;
            if (FAILED(dw5->CreateFontFileReference(fp.c_str(), nullptr, &ff)) || !ff) return {};
            std::wstring family;
            if (SUCCEEDED(builder->AddFontFile(ff))) {
                IDWriteFontSetBuilder1* probe_b = nullptr;
                if (SUCCEEDED(dw5->CreateFontSetBuilder(&probe_b)) && probe_b) {
                    if (SUCCEEDED(probe_b->AddFontFile(ff))) {
                        IDWriteFontSet* fs = nullptr;
                        if (SUCCEEDED(probe_b->CreateFontSet(&fs)) && fs && fs->GetFontCount() > 0) {
                            IDWriteLocalizedStrings* strs = nullptr;
                            BOOL exists = FALSE;
                            if (SUCCEEDED(fs->GetPropertyValues(0, DWRITE_FONT_PROPERTY_ID_WIN32_FAMILY_NAME, &exists, &strs)) && exists && strs) {
                                UINT32 len = 0;
                                if (SUCCEEDED(strs->GetStringLength(0, &len)) && len > 0) {
                                    family.resize(len);
                                    strs->GetString(0, family.data(), len + 1);
                                }
                                strs->Release();
                            }
                            if (family.empty() && SUCCEEDED(fs->GetPropertyValues(0, DWRITE_FONT_PROPERTY_ID_FAMILY_NAME, &exists, &strs)) && exists && strs) {
                                UINT32 len = 0;
                                if (SUCCEEDED(strs->GetStringLength(0, &len)) && len > 0) {
                                    family.resize(len);
                                    strs->GetString(0, family.data(), len + 1);
                                }
                                strs->Release();
                            }
                            fs->Release();
                        }
                    }
                    probe_b->Release();
                }
            }
            ff->Release();
            return family;
        };

        std::wstring f_cond  = add_ttf(L"font_cond.ttf");
        std::wstring f_heavy = add_ttf(L"font_heavy.ttf");
        std::wstring f_body  = add_ttf(L"font_body.ttf");
        std::wstring f_bold  = add_ttf(L"font_bold.ttf");
        std::wstring f_reg   = add_ttf(L"font_reg.ttf");

        IDWriteFontSet* font_set = nullptr;
        if (SUCCEEDED(builder->CreateFontSet(&font_set)) && font_set && font_set->GetFontCount() > 0) {
            if (SUCCEEDED(dw5->CreateFontCollectionFromFontSet(font_set, &font_coll_)) && font_coll_) {
                if (!f_cond.empty()) cond_family_ = f_cond;
                else if (!f_heavy.empty()) cond_family_ = f_heavy;
                if (!f_body.empty()) body_family_ = f_body;
                else if (!f_reg.empty()) body_family_ = f_reg;
                else if (!f_bold.empty()) body_family_ = f_bold;
            }
            font_set->Release();
        }
        builder->Release();
        dw5->Release();
    }

    void clear_target() {
        for (auto& kv : d2d_cache_) {
            if (kv.second) kv.second->Release();
        }
        d2d_cache_.clear();
        for (auto& kv : native_icons_d2d_) {
            if (kv.second) kv.second->Release();
        }
        native_icons_d2d_.clear();
        if (grad_d2d_) { grad_d2d_->Release(); grad_d2d_ = nullptr; }
        if (brush_) { brush_->Release(); brush_ = nullptr; }
        if (rt_) { rt_->Release(); rt_ = nullptr; }
        if (target_wic_) { target_wic_->Release(); target_wic_ = nullptr; }
        target_w_ = target_h_ = 0u;
    }

    bool ensure_target(uint32_t w, uint32_t h) {
        if (rt_ && target_w_ == w && target_h_ == h) return true;
        clear_target();
        if (FAILED(wic_->CreateBitmap(w, h, GUID_WICPixelFormat32bppPBGRA, WICBitmapCacheOnDemand, &target_wic_)) || !target_wic_)
            return false;
        D2D1_RENDER_TARGET_PROPERTIES props = D2D1::RenderTargetProperties(
            D2D1_RENDER_TARGET_TYPE_SOFTWARE,
            D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED),
            96.0f, 96.0f);
        if (FAILED(d2d_->CreateWicBitmapRenderTarget(target_wic_, props, &rt_)) || !rt_) {
            clear_target();
            return false;
        }
        if (FAILED(rt_->CreateSolidColorBrush(D2D1::ColorF(1, 1, 1, 1), &brush_)) || !brush_) {
            clear_target();
            return false;
        }
        target_w_ = w;
        target_h_ = h;
        return true;
    }

    std::wstring pick_font_family(const std::vector<std::wstring>& candidates) {
        IDWriteFontCollection* coll = nullptr;
        if (FAILED(dwrite_->GetSystemFontCollection(&coll)) || !coll) return candidates.back();
        std::wstring picked = candidates.back();
        for (const auto& name : candidates) {
            UINT32 idx = 0;
            BOOL exists = FALSE;
            if (SUCCEEDED(coll->FindFamilyName(name.c_str(), &idx, &exists)) && exists) {
                picked = name;
                break;
            }
        }
        coll->Release();
        return picked;
    }

    static std::wstring utf8_to_w(const std::string& s) {
        if (s.empty()) return {};
        int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0);
        if (n <= 0) return {};
        std::wstring w(static_cast<size_t>(n), L'\0');
        MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), w.data(), n);
        return w;
    }

    static std::wstring to_upper_w(const std::string& s) {
        std::wstring w = utf8_to_w(s);
        if (!w.empty()) {
            CharUpperBuffW(w.data(), static_cast<DWORD>(w.size()));
        }
        return w;
    }

    static D2D1_COLOR_F col_f(int r, int g, int b, float a = 1.0f) {
        return D2D1::ColorF(r / 255.0f, g / 255.0f, b / 255.0f, a);
    }

    static D2D1_COLOR_F col_hex(uint32_t hex, float a = 1.0f) {
        return col_f((hex >> 16) & 0xFF, (hex >> 8) & 0xFF, hex & 0xFF, a);
    }

    ID2D1Bitmap* get_bitmap(const std::string& rel_path) {
        if (rel_path.empty() || !rt_ || !wic_) return nullptr;
        auto it = d2d_cache_.find(rel_path);
        if (it != d2d_cache_.end()) return it->second;

        IWICBitmapSource* src = nullptr;
        auto wit = wic_cache_.find(rel_path);
        if (wit != wic_cache_.end()) {
            src = wit->second;
        } else {
            std::filesystem::path full = std::filesystem::path(rel_path);
            if (full.is_relative() && !scripts_dir_.empty()) full = scripts_dir_ / full;
            std::error_code ec;
            if (std::filesystem::is_regular_file(full, ec)) {
                IWICBitmapDecoder* dec = nullptr;
                IWICBitmapFrameDecode* frame = nullptr;
                IWICFormatConverter* conv = nullptr;
                if (SUCCEEDED(wic_->CreateDecoderFromFilename(full.c_str(), nullptr, GENERIC_READ,
                                                              WICDecodeMetadataCacheOnLoad, &dec)) && dec) {
                    if (SUCCEEDED(dec->GetFrame(0, &frame)) && frame) {
                        if (SUCCEEDED(wic_->CreateFormatConverter(&conv)) && conv) {
                            if (SUCCEEDED(conv->Initialize(frame, GUID_WICPixelFormat32bppPBGRA,
                                                           WICBitmapDitherTypeNone, nullptr, 0.0, WICBitmapPaletteTypeCustom))) {
                                src = conv;
                                src->AddRef();
                            }
                            conv->Release();
                        }
                        frame->Release();
                    }
                    dec->Release();
                }
            }
            wic_cache_[rel_path] = src; // cache nullptr too so missing files don't re-hit disk
        }

        ID2D1Bitmap* bmp = nullptr;
        if (src) {
            rt_->CreateBitmapFromWicBitmap(src, nullptr, &bmp);
        }
        d2d_cache_[rel_path] = bmp;
        return bmp;
    }

    // Exact 5x4 bilinear GTA VI Settings plum-magenta gradient (`kit_atlas.cpp`)
    ID2D1Bitmap* get_gta_backdrop_bitmap() {
        if (grad_d2d_) return grad_d2d_;
        if (!grad_src_wic_) {
            static constexpr uint8_t pts[4][5][3] = {
                {{97, 61, 104}, {115, 68, 115}, {133, 76, 127}, {144, 80, 134}, {144, 80, 134}},
                {{82, 52, 91},  {93, 58, 101},  {109, 66, 112}, {127, 73, 123}, {144, 80, 134}},
                {{69, 44, 81},  {79, 50, 88},   {89, 56, 98},   {104, 63, 108}, {121, 71, 119}},
                {{66, 42, 78},  {66, 42, 78},   {76, 48, 86},   {86, 54, 94},   {95, 60, 102}},
            };
            constexpr UINT gw = 64, gh = 36;
            std::vector<uint8_t> px(gw * gh * 4u);
            for (UINT y = 0; y < gh; ++y) {
                float fy = (static_cast<float>(y) / (gh - 1)) * 3.0f;
                int y0 = std::min(2, static_cast<int>(fy));
                float ty = fy - y0;
                for (UINT x = 0; x < gw; ++x) {
                    float fx = (static_cast<float>(x) / (gw - 1)) * 4.0f;
                    int x0 = std::min(3, static_cast<int>(fx));
                    float tx = fx - x0;
                    auto sample = [&](int ch) -> uint8_t {
                        float a = pts[y0][x0][ch] * (1 - tx) + pts[y0][x0 + 1][ch] * tx;
                        float b = pts[y0 + 1][x0][ch] * (1 - tx) + pts[y0 + 1][x0 + 1][ch] * tx;
                        return static_cast<uint8_t>(std::clamp(std::lround(a * (1 - ty) + b * ty), 0L, 255L));
                    };
                    size_t i = (static_cast<size_t>(y) * gw + x) * 4u;
                    px[i + 0] = sample(2); // B
                    px[i + 1] = sample(1); // G
                    px[i + 2] = sample(0); // R
                    px[i + 3] = 255u;      // A
                }
            }
            wic_->CreateBitmapFromMemory(gw, gh, GUID_WICPixelFormat32bppPBGRA, gw * 4u,
                                         static_cast<UINT>(px.size()), px.data(), &grad_src_wic_);
        }
        if (grad_src_wic_ && rt_) {
            rt_->CreateBitmapFromWicBitmap(grad_src_wic_, nullptr, &grad_d2d_);
        }
        return grad_d2d_;
    }

    ID2D1Bitmap* get_native_icon_bitmap(const std::string& name) {
        if (name.empty() || !rt_) return nullptr;
        auto it = native_icons_d2d_.find(name);
        if (it != native_icons_d2d_.end()) return it->second;
        auto rit = native_icons_rgba_.find(name);
        if (rit == native_icons_rgba_.end() || rit->second.w == 0 || rit->second.h == 0 ||
            rit->second.rgba.size() < static_cast<size_t>(rit->second.w) * rit->second.h * 4u) {
            native_icons_d2d_[name] = nullptr;
            return nullptr;
        }
        const uint32_t iw = rit->second.w, ih = rit->second.h;
        std::vector<uint8_t> pbgra(static_cast<size_t>(iw) * ih * 4u);
        const uint8_t* src = rit->second.rgba.data();
        for (size_t i = 0; i < static_cast<size_t>(iw) * ih; ++i) {
            uint8_t r = src[i * 4 + 0], g = src[i * 4 + 1], b = src[i * 4 + 2], a = src[i * 4 + 3];
            pbgra[i * 4 + 0] = static_cast<uint8_t>((b * a + 127u) / 255u);
            pbgra[i * 4 + 1] = static_cast<uint8_t>((g * a + 127u) / 255u);
            pbgra[i * 4 + 2] = static_cast<uint8_t>((r * a + 127u) / 255u);
            pbgra[i * 4 + 3] = a;
        }
        ID2D1Bitmap* bmp = nullptr;
        D2D1_BITMAP_PROPERTIES props = D2D1::BitmapProperties(
            D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED));
        rt_->CreateBitmap(D2D1::SizeU(iw, ih), pbgra.data(), iw * 4u, &props, &bmp);
        native_icons_d2d_[name] = bmp;
        return bmp;
    }

    // Draws a genuine GTA VI icon at 1:1 game-measured proportions (`ui_kit_draw.luau`: `Draw.button_size`).
    // When `use_ref_a` is true (default), sizes every icon proportionally to `btn_a` == `ref_h` (e.g. `30*k`),
    // so circular face buttons render at `30*k x 30*k` and LB/RB shoulder pills render at `30*k x 17*k`!
    bool draw_native_xbox_icon(const std::string& name, float cx, float cy, float ref_h, float alpha,
                               float* out_w = nullptr, float* out_h = nullptr, bool clamp_pill = false) {
        ID2D1Bitmap* bmp = get_native_icon_bitmap(name);
        if (!bmp) return false;
        D2D1_SIZE_F sz = bmp->GetSize();
        if (sz.width < 1.0f || sz.height < 1.0f) return false;
        float dw = 0.0f, dh = 0.0f;
        if (clamp_pill) {
            // Exact `ui_kit_look.luau` Look.page pill_w = u(30), pill_h = u(17)
            const float target_w = ref_h;
            const float target_h = ref_h * (17.0f / 30.0f);
            float sx = target_w / sz.width;
            float sy = target_h / sz.height;
            float sc = std::min(sx, sy);
            dw = sz.width * sc;
            dh = sz.height * sc;
        } else if (ref_btn_a_h_ > 4.0f) {
            float sc = ref_h / ref_btn_a_h_;
            dw = sz.width * sc;
            dh = sz.height * sc;
        } else {
            dh = ref_h;
            dw = ref_h * (sz.width / sz.height);
        }
        if (out_w) *out_w = dw;
        if (out_h) *out_h = dh;
        rt_->DrawBitmap(bmp, D2D1::RectF(cx - dw * 0.5f, cy - dh * 0.5f, cx + dw * 0.5f, cy + dh * 0.5f),
                        alpha, D2D1_BITMAP_INTERPOLATION_MODE_LINEAR);
        return true;
    }

    void draw_settings_backdrop(const UiLayout& L, float alpha) {
        ID2D1Bitmap* bg = get_gta_backdrop_bitmap();
        if (alpha >= 0.99f) {
            brush_->SetColor(col_f(54, 34, 68, 1.0f));
            rt_->FillRectangle(D2D1::RectF(0, 0, L.sw, L.sh), brush_);
        }
        if (bg) {
            rt_->DrawBitmap(bg, D2D1::RectF(0, 0, L.sw, L.sh), alpha, D2D1_BITMAP_INTERPOLATION_MODE_LINEAR);
        } else {
            brush_->SetColor(col_f(92, 54, 102, alpha));
            rt_->FillRectangle(D2D1::RectF(0, 0, L.sw, L.sh), brush_);
        }
        // Subtle Vice City palm-tree silhouettes anchored cleanly to right edge of 16:9 safe frame
        ID2D1Bitmap* palms = get_bitmap("leonida_icons/vice_palms.png");
        if (palms) {
            float pw = L.sh * 0.96f;
            float ph = pw * 0.50f;
            float pr = L.safe_x0 + L.safe_w + L.sh * 0.04f;
            rt_->DrawBitmap(palms,
                            D2D1::RectF(pr - pw, L.sh - ph + L.sh * 0.01f,
                                        pr, L.sh + L.sh * 0.01f),
                            0.84f * alpha, D2D1_BITMAP_INTERPOLATION_MODE_LINEAR);
        }
    }

    void draw_showroom_curtain(const UiLayout& L, float alpha) {
        // Exact GTA VI Pay 'n' Spray / Mod Shop dark `#20202C` @ 94% left side-panel inside 16:9 safe frame
        float panel_r = L.panel_x + L.panel_w;
        float fade_w = std::min(160.0f * L.u, L.safe_w * 0.09f);
        if (L.panel_x > 1.0f) {
            // Subtle dark wing feather on 21:9 ultrawide so left wing blends naturally into the 16:9 panel
            D2D1_GRADIENT_STOP wstops[2] = {
                {0.0f, col_f(32, 32, 44, 0.52f * alpha)},
                {1.0f, col_f(32, 32, 44, 0.94f * alpha)},
            };
            ID2D1GradientStopCollection* wsc = nullptr;
            if (SUCCEEDED(rt_->CreateGradientStopCollection(wstops, 2, &wsc)) && wsc) {
                ID2D1LinearGradientBrush* wlg = nullptr;
                if (SUCCEEDED(rt_->CreateLinearGradientBrush(
                        D2D1::LinearGradientBrushProperties(D2D1::Point2F(0, 0), D2D1::Point2F(L.panel_x, 0)),
                        wsc, &wlg)) && wlg) {
                    rt_->FillRectangle(D2D1::RectF(0, 0, L.panel_x, L.sh), wlg);
                    wlg->Release();
                }
                wsc->Release();
            }
        }
        brush_->SetColor(col_f(32, 32, 44, 0.94f * alpha));
        rt_->FillRectangle(D2D1::RectF(L.panel_x, 0, panel_r, L.sh), brush_);

        D2D1_GRADIENT_STOP stops[2] = {
            {0.0f, col_f(32, 32, 44, 0.94f * alpha)},
            {1.0f, col_f(32, 32, 44, 0.0f)},
        };
        ID2D1GradientStopCollection* sc = nullptr;
        if (SUCCEEDED(rt_->CreateGradientStopCollection(stops, 2, &sc)) && sc) {
            ID2D1LinearGradientBrush* lg = nullptr;
            if (SUCCEEDED(rt_->CreateLinearGradientBrush(
                    D2D1::LinearGradientBrushProperties(D2D1::Point2F(panel_r, 0), D2D1::Point2F(panel_r + fade_w, 0)),
                    sc, &lg)) && lg) {
                rt_->FillRectangle(D2D1::RectF(panel_r, 0, panel_r + fade_w, L.sh), lg);
                lg->Release();
            }
            sc->Release();
        }
    }

    IDWriteTextFormat* make_format(const std::wstring& fam, float px, DWRITE_FONT_WEIGHT weight,
                                   DWRITE_FONT_STRETCH stretch, DWRITE_TEXT_ALIGNMENT align, bool wrap = false) {
        IDWriteTextFormat* fmt = nullptr;
        IDWriteFontCollection* use_coll = nullptr;
        if (font_coll_) {
            UINT32 idx = 0;
            BOOL exists = FALSE;
            if (SUCCEEDED(font_coll_->FindFamilyName(fam.c_str(), &idx, &exists)) && exists) {
                use_coll = font_coll_;
            }
        }
        if (FAILED(dwrite_->CreateTextFormat(fam.c_str(), use_coll, weight, DWRITE_FONT_STYLE_NORMAL,
                                             stretch, px, L"en-us", &fmt)) || !fmt) {
            return nullptr;
        }
        fmt->SetTextAlignment(align);
        fmt->SetParagraphAlignment(DWRITE_PARAGRAPH_ALIGNMENT_NEAR);
        fmt->SetWordWrapping(wrap ? DWRITE_WORD_WRAPPING_WRAP : DWRITE_WORD_WRAPPING_NO_WRAP);
        if (!wrap) {
            DWRITE_TRIMMING trim{DWRITE_TRIMMING_GRANULARITY_CHARACTER, 0, 0};
            IDWriteInlineObject* ell = nullptr;
            if (SUCCEEDED(dwrite_->CreateEllipsisTrimmingSign(fmt, &ell)) && ell) {
                fmt->SetTrimming(&trim, ell);
                ell->Release();
            }
        }
        return fmt;
    }

    float measure_text(const std::wstring& txt, const std::wstring& fam, float px,
                       DWRITE_FONT_WEIGHT weight, DWRITE_FONT_STRETCH stretch) {
        if (txt.empty()) return 0.0f;
        IDWriteTextFormat* fmt = make_format(fam, px, weight, stretch, DWRITE_TEXT_ALIGNMENT_LEADING, false);
        if (!fmt) return static_cast<float>(txt.size()) * px * 0.5f;
        IDWriteTextLayout* lay = nullptr;
        float w = 0.0f;
        if (SUCCEEDED(dwrite_->CreateTextLayout(txt.c_str(), static_cast<UINT32>(txt.size()), fmt, 4096.0f, px * 2.0f, &lay)) && lay) {
            DWRITE_TEXT_METRICS m{};
            if (SUCCEEDED(lay->GetMetrics(&m))) w = m.widthIncludingTrailingWhitespace;
            lay->Release();
        }
        fmt->Release();
        return w;
    }

    void draw_text_raw(const std::wstring& txt, float x, float y, float max_w, float max_h,
                       const std::wstring& fam, float px, DWRITE_FONT_WEIGHT weight,
                       DWRITE_FONT_STRETCH stretch, D2D1_COLOR_F col, DWRITE_TEXT_ALIGNMENT align) {
        if (txt.empty() || max_w <= 2.0f) return;
        IDWriteTextFormat* fmt = make_format(fam, px, weight, stretch, align, false);
        if (!fmt) return;
        brush_->SetColor(col);
        float x0 = (align == DWRITE_TEXT_ALIGNMENT_TRAILING) ? (x - max_w)
                 : (align == DWRITE_TEXT_ALIGNMENT_CENTER)   ? (x - max_w * 0.5f) : x;
        rt_->DrawText(txt.c_str(), static_cast<UINT32>(txt.size()), fmt,
                      D2D1::RectF(x0, y, x0 + max_w, y + max_h), brush_, D2D1_DRAW_TEXT_OPTIONS_CLIP);
        fmt->Release();
    }

    void draw_text_cond(const std::wstring& txt, float x, float y, float px, DWRITE_FONT_WEIGHT weight,
                        D2D1_COLOR_F col, float max_w, DWRITE_TEXT_ALIGNMENT align) {
        draw_text_raw(txt, x, y, max_w, px * 1.45f, cond_family_, px, weight, DWRITE_FONT_STRETCH_CONDENSED, col, align);
    }

    void draw_text_body(const std::wstring& txt, float x, float y, float px, DWRITE_FONT_WEIGHT weight,
                        D2D1_COLOR_F col, float max_w, DWRITE_TEXT_ALIGNMENT align) {
        draw_text_raw(txt, x, y, max_w, px * 1.45f, body_family_, px, weight, DWRITE_FONT_STRETCH_NORMAL, col, align);
    }

    void draw_text_outlined_cond(const std::wstring& txt, float x, float y, float px,
                                 D2D1_COLOR_F col, float max_w, DWRITE_TEXT_ALIGNMENT align) {
        const float o = std::max(1.2f, px * 0.085f);
        D2D1_COLOR_F sh = col_f(2, 2, 5, 0.94f * col.a);
        const float offs[4][2] = {{-o, -o}, {o, -o}, {-o, o}, {o, o}};
        for (auto& d : offs) {
            draw_text_cond(txt, x + d[0], y + d[1], px, DWRITE_FONT_WEIGHT_BOLD, sh, max_w, align);
        }
        draw_text_cond(txt, x, y, px, DWRITE_FONT_WEIGHT_BOLD, col, max_w, align);
    }

    // Draws rich wrapped paragraph with `**bold**` inline runs, returns rendered pixel height
    float draw_wrapped_rich(const std::string& raw, float x, float y, float max_w, float px, float line_h, D2D1_COLOR_F col) {
        if (raw.empty() || max_w <= 20.0f) return 0.0f;
        std::wstring clean;
        std::vector<DWRITE_TEXT_RANGE> bold_ranges;
        bool in_bold = false;
        UINT32 bstart = 0;
        std::wstring wraw = utf8_to_w(raw);
        for (size_t i = 0; i < wraw.size(); ++i) {
            if (i + 1 < wraw.size() && wraw[i] == L'*' && wraw[i + 1] == L'*') {
                if (!in_bold) { in_bold = true; bstart = static_cast<UINT32>(clean.size()); }
                else {
                    in_bold = false;
                    if (clean.size() > bstart) bold_ranges.push_back({bstart, static_cast<UINT32>(clean.size()) - bstart});
                }
                ++i;
            } else {
                clean.push_back(wraw[i]);
            }
        }
        IDWriteTextFormat* fmt = make_format(body_family_, px, DWRITE_FONT_WEIGHT_REGULAR,
                                             DWRITE_FONT_STRETCH_NORMAL, DWRITE_TEXT_ALIGNMENT_LEADING, true);
        if (!fmt) return 0.0f;
        fmt->SetLineSpacing(DWRITE_LINE_SPACING_METHOD_UNIFORM, line_h, px * 0.82f);
        IDWriteTextLayout* lay = nullptr;
        float used_h = 0.0f;
        if (SUCCEEDED(dwrite_->CreateTextLayout(clean.c_str(), static_cast<UINT32>(clean.size()), fmt, max_w, 2000.0f, &lay)) && lay) {
            for (const auto& rg : bold_ranges) lay->SetFontWeight(DWRITE_FONT_WEIGHT_BOLD, rg);
            brush_->SetColor(col);
            rt_->DrawTextLayout(D2D1::Point2F(x, y), lay, brush_);
            DWRITE_TEXT_METRICS m{};
            if (SUCCEEDED(lay->GetMetrics(&m))) used_h = m.height;
            lay->Release();
        }
        fmt->Release();
        return used_h;
    }

    // True Direct2D anti-aliased slanted parallelogram
    void draw_parallelogram(float x, float y, float w, float h, float skew,
                            D2D1_COLOR_F fill, bool stroke, D2D1_COLOR_F edge) {
        ID2D1PathGeometry* geo = nullptr;
        if (FAILED(d2d_->CreatePathGeometry(&geo)) || !geo) return;
        ID2D1GeometrySink* sink = nullptr;
        if (SUCCEEDED(geo->Open(&sink)) && sink) {
            sink->BeginFigure(D2D1::Point2F(x + skew, y), D2D1_FIGURE_BEGIN_FILLED);
            sink->AddLine(D2D1::Point2F(x + w + skew, y));
            sink->AddLine(D2D1::Point2F(x + w, y + h));
            sink->AddLine(D2D1::Point2F(x, y + h));
            sink->EndFigure(D2D1_FIGURE_END_CLOSED);
            sink->Close();
            sink->Release();
        }
        brush_->SetColor(fill);
        rt_->FillGeometry(geo, brush_);
        if (stroke) {
            brush_->SetColor(edge);
            rt_->DrawGeometry(geo, brush_, 1.15f);
        }
        geo->Release();
    }

    void draw_key_pill(float x, float y, float w, float h, const std::wstring& sym, float k, float alpha) {
        // Exact GTA VI 1.0.2.1 dark-ringed white keycap / shoulder pill (`ring = 1.5*k`..`2.0*k`)
        const float ring = std::max(1.5f, 1.85f * k);
        const float r_in = std::min(4.2f * k, h * 0.28f);
        D2D1_ROUNDED_RECT outer = D2D1::RoundedRect(D2D1::RectF(x, y, x + w, y + h), r_in + ring * 0.45f, r_in + ring * 0.45f);
        brush_->SetColor(col_f(22, 22, 28, 0.96f * alpha));
        rt_->FillRoundedRectangle(outer, brush_);
        D2D1_ROUNDED_RECT inner = D2D1::RoundedRect(D2D1::RectF(x + ring, y + ring, x + w - ring, y + h - ring), r_in, r_in);
        brush_->SetColor(col_f(249, 249, 249, alpha));
        rt_->FillRoundedRectangle(inner, brush_);
        float fpx = std::clamp(h * 0.56f, 10.5f * k, 15.0f * k);
        draw_text_cond(sym, x + w * 0.5f, y + (h - fpx * 1.18f) * 0.5f, fpx, DWRITE_FONT_WEIGHT_BOLD,
                       col_f(28, 28, 33, alpha), w - ring * 2.0f, DWRITE_TEXT_ALIGNMENT_CENTER);
    }

    void draw_tabs(const UiLayout& L, const std::vector<std::string>& tabs, int active, int hover,
                   const std::string& input_mode, float ea) {
        // Exact `ui_kit_look.luau` Look.page scale (`REF_H = 1041`): pill_w = 30*k, pill_h = 17*k
        const float u = L.u;
        const float k = L.sh / 1041.0f;
        const float y = L.tab_y;
        const float h = L.tab_h;
        const float skew = 3.2f * k;
        const bool multi = tabs.size() > 1;
        float cx = L.list_x;

        if (multi) {
            const float pw = 30.0f * k;
            const float ph = 17.0f * k;
            bool drawn = false;
            if (input_mode == "xbox") {
                float iw = pw, ih = ph;
                drawn = draw_native_xbox_icon("btn_lb", cx + pw * 0.5f, y + h * 0.5f, 30.0f * k, ea, &iw, &ih, true);
            }
            if (!drawn) {
                std::wstring lb = (input_mode == "ps") ? L"L1" : ((input_mode == "xbox") ? L"LB" : L"Q");
                draw_key_pill(cx, y + (h - ph) * 0.5f, pw, ph, lb, k, ea);
            }
            cx += pw + 16.0f * k;
        }

        const float tab_px = 19.5f * u;
        // Pre-measure total strip width so we can paint ONE unified borderless GTA VI translucent ribbon
        // behind all tabs (UI-02: NO individual bordered boxes around inactive tabs!).
        std::vector<float> tws;
        tws.reserve(tabs.size());
        float strip_w = 0.0f;
        for (size_t i = 0; i < tabs.size(); ++i) {
            float tw = measure_text(to_upper_w(tabs[i]), cond_family_, tab_px, DWRITE_FONT_WEIGHT_BOLD, DWRITE_FONT_STRETCH_CONDENSED) + 32.0f * u;
            tws.push_back(tw);
            strip_w += tw + (i + 1 < tabs.size() ? 5.0f * u : 0.0f);
        }
        if (strip_w > 4.0f) {
            draw_parallelogram(cx, y, strip_w, h, skew, col_f(22, 18, 34, 0.34f * ea), false, col_f(0, 0, 0, 0));
        }
        for (int i = 0; i < static_cast<int>(tabs.size()); ++i) {
            std::wstring lbl = to_upper_w(tabs[i]);
            float tw = tws[i];
            bool on = (i == active);
            bool hov = (i == hover && !on);
            if (on) {
                draw_parallelogram(cx, y + 1.0f, tw, h - 2.0f, skew, col_f(249, 249, 249, ea), false, col_f(0, 0, 0, 0));
                draw_text_cond(lbl, cx + tw * 0.5f + skew * 0.5f, y + (h - tab_px * 1.18f) * 0.5f, tab_px,
                               DWRITE_FONT_WEIGHT_BOLD, col_f(30, 28, 40, ea), tw, DWRITE_TEXT_ALIGNMENT_CENTER);
            } else {
                if (hov) {
                    draw_parallelogram(cx, y + 1.0f, tw, h - 2.0f, skew,
                                       col_f(255, 255, 255, 0.14f * ea), false, col_f(0, 0, 0, 0));
                }
                draw_text_cond(lbl, cx + tw * 0.5f + skew * 0.5f, y + (h - tab_px * 1.18f) * 0.5f, tab_px,
                               DWRITE_FONT_WEIGHT_BOLD, col_f(249, 249, 249, (hov ? 1.0f : 0.86f) * ea), tw, DWRITE_TEXT_ALIGNMENT_CENTER);
            }
            cx += tw + 5.0f * u;
        }

        if (multi) {
            cx += 13.0f * k;
            const float pw = 30.0f * k;
            const float ph = 17.0f * k;
            bool drawn = false;
            if (input_mode == "xbox") {
                float iw = pw, ih = ph;
                drawn = draw_native_xbox_icon("btn_rb", cx + pw * 0.5f, y + h * 0.5f, 30.0f * k, ea, &iw, &ih, true);
            }
            if (!drawn) {
                std::wstring rb = (input_mode == "ps") ? L"R1" : ((input_mode == "xbox") ? L"RB" : L"E");
                draw_key_pill(cx, y + (h - ph) * 0.5f, pw, ph, rb, k, ea);
            }
        }
    }

    void draw_balance(const UiLayout& L, const std::string& buckme, const std::string& cash, bool pay_bm, float ea) {
        const float u = L.u;
        const float rx = L.hints_right;
        // Sit cleanly below any top-right FPS/GPU overlay (~96px tall) so balance is always 100% readable
        const float ty = 108.0f * u;
        const std::string& act = pay_bm ? buckme : cash;
        const std::string& alt = pay_bm ? cash : buckme;

        // Crisp lilac/emerald BuckMe or Cash badge circle on far right
        float badge = 28.0f * u;
        float bx = rx - badge;
        float by = ty + 3.0f * u;
        D2D1_ELLIPSE outer = D2D1::Ellipse(D2D1::Point2F(bx + badge * 0.5f, by + badge * 0.5f), badge * 0.5f + 1.5f, badge * 0.5f + 1.5f);
        brush_->SetColor(col_f(8, 8, 12, 0.90f * ea));
        rt_->FillEllipse(outer, brush_);
        D2D1_ELLIPSE inner = D2D1::Ellipse(D2D1::Point2F(bx + badge * 0.5f, by + badge * 0.5f), badge * 0.5f, badge * 0.5f);
        brush_->SetColor(pay_bm ? col_f(196, 140, 255, ea) : col_f(76, 218, 152, ea));
        rt_->FillEllipse(inner, brush_);
        draw_text_cond(pay_bm ? L"B" : L"$", bx + badge * 0.5f, by + 5.0f * u, 16.5f * u, DWRITE_FONT_WEIGHT_BOLD,
                       col_f(22, 20, 30, ea), badge, DWRITE_TEXT_ALIGNMENT_CENTER);

        draw_text_outlined_cond(utf8_to_w(act), bx - 12.0f * u, ty, 28.0f * u, col_f(249, 249, 249, ea),
                                320.0f * u, DWRITE_TEXT_ALIGNMENT_TRAILING);

        std::string sub_str = (pay_bm ? "BUCKME   ·   CASH " : "CASH   ·   BUCKME ") + alt;
        draw_text_outlined_cond(utf8_to_w(sub_str), rx, ty + 36.0f * u, 14.5f * u, col_f(220, 218, 228, 0.90f * ea),
                                420.0f * u, DWRITE_TEXT_ALIGNMENT_TRAILING);
    }

    // Sweeping white-to-translucent GTA VI selected row bar (`media_1798396213532_14f39e8c.jpg`)
    void draw_row_highlight(float x, float y, float w, float h, float ea) {
        D2D1_GRADIENT_STOP stops[3] = {
            {0.00f, col_f(249, 249, 249, 0.99f * ea)},
            {0.44f, col_f(249, 249, 249, 0.98f * ea)},
            {1.00f, col_f(165, 140, 170, 0.50f * ea)},
        };
        ID2D1GradientStopCollection* sc = nullptr;
        if (SUCCEEDED(rt_->CreateGradientStopCollection(stops, 3, &sc)) && sc) {
            ID2D1LinearGradientBrush* lg = nullptr;
            if (SUCCEEDED(rt_->CreateLinearGradientBrush(
                    D2D1::LinearGradientBrushProperties(D2D1::Point2F(x, y), D2D1::Point2F(x + w, y)),
                    sc, &lg)) && lg) {
                rt_->FillRectangle(D2D1::RectF(x, y, x + w, y + h - 1.0f), lg);
                lg->Release();
            }
            sc->Release();
        }
    }

    // Authentic GTA VI pink toggle switch (`On [pink pill w/ circular white knob]`)
    void draw_toggle(float right_x, float mid_y, bool on, bool selected, float u, float ea) {
        float pw = 58.0f * u, ph = 26.0f * u;
        float sx = right_x - pw, sy = mid_y - ph * 0.5f, rad = ph * 0.5f;
        brush_->SetColor(col_f(37, 34, 47, ea));
        rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(sx, sy, sx + pw, sy + ph), rad, rad), brush_);
        if (on) {
            brush_->SetColor(col_f(248, 126, 174, ea));
            rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(sx + 1.8f, sy + 1.8f, sx + pw - 1.8f, sy + ph - 1.8f), rad - 1.8f, rad - 1.8f), brush_);
        } else {
            brush_->SetColor(col_f(255, 255, 255, 0.25f * ea));
            rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(sx + 1.8f, sy + 1.8f, sx + pw - 1.8f, sy + ph - 1.8f), rad - 1.8f, rad - 1.8f), brush_);
            brush_->SetColor(col_f(37, 34, 47, ea));
            rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(sx + 3.6f, sy + 3.6f, sx + pw - 3.6f, sy + ph - 3.6f), rad - 3.6f, rad - 3.6f), brush_);
        }
        float kr = 9.2f * u;
        float kx = on ? (right_x - 14.5f * u) : (sx + 14.5f * u);
        brush_->SetColor(col_f(37, 34, 47, ea));
        rt_->FillEllipse(D2D1::Ellipse(D2D1::Point2F(kx, mid_y), kr + 1.3f, kr + 1.3f), brush_);
        brush_->SetColor(col_f(249, 249, 249, ea));
        rt_->FillEllipse(D2D1::Ellipse(D2D1::Point2F(kx, mid_y), kr, kr), brush_);

        D2D1_COLOR_F tc = selected ? col_f(30, 28, 40, ea) : col_f(249, 249, 249, ea);
        float px = 19.0f * u;
        draw_text_body(on ? L"On" : L"Off", sx - 20.0f * u, mid_y - px * 0.62f, px, DWRITE_FONT_WEIGHT_REGULAR,
                       tc, 80.0f * u, DWRITE_TEXT_ALIGNMENT_TRAILING);
    }

    // Exact GTA VI pink slider with taller vertical notch thumb (`Horizontal Look Sensitivity`)
    void draw_slider(float right_x, float mid_y, float frac, const std::string& val_str, bool selected, float u, float ea) {
        float sl_w = 186.0f * u, sl_h = 11.5f * u;
        float sx = right_x - 86.0f * u - sl_w, sy = mid_y - sl_h * 0.5f;
        float f = std::clamp(frac, 0.0f, 1.0f);

        brush_->SetColor(col_f(37, 34, 47, ea));
        rt_->FillRectangle(D2D1::RectF(sx, sy, sx + sl_w, sy + sl_h), brush_);
        brush_->SetColor(col_f(185, 178, 195, 0.34f * ea));
        rt_->FillRectangle(D2D1::RectF(sx + 1.3f, sy + 1.3f, sx + sl_w - 1.3f, sy + sl_h - 1.3f), brush_);
        float fill = (sl_w - 2.6f) * f;
        if (fill > 0.5f) {
            brush_->SetColor(col_f(248, 126, 174, ea));
            rt_->FillRectangle(D2D1::RectF(sx + 1.3f, sy + 1.3f, sx + 1.3f + fill, sy + sl_h - 1.3f), brush_);
        }
        float nw = 5.5f * u, nh = 19.0f * u;
        float nx = std::clamp(sx + 1.3f + fill - nw * 0.5f, sx, sx + sl_w - nw);
        brush_->SetColor(col_f(37, 34, 47, ea));
        rt_->FillRectangle(D2D1::RectF(nx - 1.0f, mid_y - nh * 0.5f - 1.0f, nx + nw + 1.0f, mid_y + nh * 0.5f + 1.0f), brush_);
        brush_->SetColor(col_f(249, 249, 249, 0.96f * ea));
        rt_->FillRectangle(D2D1::RectF(nx + 0.6f, mid_y - nh * 0.5f + 0.6f, nx + nw - 0.6f, mid_y + nh * 0.5f - 0.6f), brush_);

        D2D1_COLOR_F tc = selected ? col_f(30, 28, 40, ea) : col_f(249, 249, 249, ea);
        float px = 19.0f * u;
        draw_text_body(utf8_to_w(val_str), right_x - 14.0f * u, mid_y - px * 0.62f, px, DWRITE_FONT_WEIGHT_REGULAR,
                       tc, 80.0f * u, DWRITE_TEXT_ALIGNMENT_TRAILING);
    }

    // Crisp vector `<` / `>` chevrons + `Standard   1 / 4`
    void draw_choice(float right_x, float mid_y, const std::string& val_str, int idx, int tot, bool selected, float u, float ea) {
        D2D1_COLOR_F tc = selected ? col_f(30, 28, 40, ea) : col_f(249, 249, 249, ea);
        D2D1_COLOR_F sc = selected ? col_f(68, 64, 80, 0.85f * ea) : col_f(249, 249, 249, 0.58f * ea);
        float ch_h = 5.5f * u, ch_w = 5.0f * u;
        float rx_r = right_x - 8.0f * u;
        float rx_l = right_x - 36.0f * u;
        brush_->SetColor(tc);
        // Right chevron `>`
        rt_->DrawLine(D2D1::Point2F(rx_r - ch_w, mid_y - ch_h), D2D1::Point2F(rx_r, mid_y), brush_, 1.7f * u);
        rt_->DrawLine(D2D1::Point2F(rx_r, mid_y), D2D1::Point2F(rx_r - ch_w, mid_y + ch_h), brush_, 1.7f * u);
        // Left chevron `<`
        rt_->DrawLine(D2D1::Point2F(rx_l + ch_w, mid_y - ch_h), D2D1::Point2F(rx_l, mid_y), brush_, 1.7f * u);
        rt_->DrawLine(D2D1::Point2F(rx_l, mid_y), D2D1::Point2F(rx_l + ch_w, mid_y + ch_h), brush_, 1.7f * u);

        char cnt[32];
        std::snprintf(cnt, sizeof(cnt), "%d  /  %d", idx, std::max(1, tot));
        std::wstring wcnt = utf8_to_w(cnt);
        float px = 18.5f * u;
        float cw = measure_text(wcnt, body_family_, px, DWRITE_FONT_WEIGHT_REGULAR, DWRITE_FONT_STRETCH_NORMAL);
        draw_text_body(wcnt, right_x - 64.0f * u, mid_y - px * 0.62f, px, DWRITE_FONT_WEIGHT_REGULAR,
                       sc, 90.0f * u, DWRITE_TEXT_ALIGNMENT_TRAILING);
        draw_text_body(utf8_to_w(val_str), right_x - 64.0f * u - cw - 18.0f * u, mid_y - px * 0.62f, px,
                       DWRITE_FONT_WEIGHT_REGULAR, tc, 220.0f * u, DWRITE_TEXT_ALIGNMENT_TRAILING);
    }

    void draw_list(const UiLayout& L, const UiDoc& doc, float ea) {
        const float u = L.u;
        const int n = static_cast<int>(doc.rows.size());
        float total_h = 0.0f, before_h = 0.0f;
        for (int i = 0; i < n; ++i) {
            float rh = (doc.rows[i].kind == "header") ? L.hdr_h : L.row_h;
            if (i < doc.scroll_idx) before_h += rh;
            total_h += rh;
        }

        float ry = L.list_y;
        float drawn_bottom = L.list_y;
        for (int idx = doc.scroll_idx; idx < n; ++idx) {
            const auto& r = doc.rows[idx];
            float rh = (r.kind == "header") ? L.hdr_h : L.row_h;
            if (ry + rh > L.list_bot + 1.0f) break;

            if (r.kind == "header") {
                draw_text_cond(to_upper_w(r.label), L.list_x, ry + rh - 36.0f * u, 24.5f * u,
                               DWRITE_FONT_WEIGHT_BOLD, col_f(249, 249, 249, ea), L.list_w, DWRITE_TEXT_ALIGNMENT_LEADING);
                ry += rh;
                drawn_bottom = ry;
                continue;
            }

            bool on = (idx == doc.sel_idx);
            bool hov = (idx == doc.hover_idx && !on);
            float mid = ry + rh * 0.5f;

            if (on) {
                draw_row_highlight(L.list_x, ry, L.list_w, rh, ea);
            } else {
                if (hov) {
                    brush_->SetColor(col_f(255, 255, 255, 0.065f * ea));
                    rt_->FillRectangle(D2D1::RectF(L.list_x, ry, L.list_x + L.list_w, ry + rh - 1.0f), brush_);
                }
                brush_->SetColor(col_f(255, 255, 255, 0.19f * ea));
                rt_->FillRectangle(D2D1::RectF(L.list_x, ry + rh - 1.5f, L.list_x + L.list_w, ry + rh - 0.5f), brush_);
            }
            if (r.accent != 0u) {
                brush_->SetColor(col_hex(r.accent, ea));
                rt_->FillRectangle(D2D1::RectF(L.list_x, ry, L.list_x + 4.0f * u, ry + rh - 1.0f), brush_);
            }

            D2D1_COLOR_F fg = on ? col_f(28, 26, 38, ea) : (r.locked ? col_f(175, 173, 182, ea) : col_f(249, 249, 249, ea));
            D2D1_COLOR_F sfg = on ? col_f(68, 66, 82, 0.90f * ea) : col_f(192, 190, 204, 0.85f * ea);
            float lbl_x = L.list_x + 18.0f * u;
            float right_x = L.list_x + L.list_w - 28.0f * u;
            float lbl_room = L.list_w - (r.kind == "slider" ? 310.0f * u : 210.0f * u);

            if (!r.sub.empty()) {
                draw_text_body(utf8_to_w(r.label), lbl_x, ry + 10.0f * u, 19.5f * u,
                               DWRITE_FONT_WEIGHT_REGULAR, fg, lbl_room, DWRITE_TEXT_ALIGNMENT_LEADING);
                draw_text_body(utf8_to_w(r.sub), lbl_x, ry + 36.0f * u, 15.0f * u,
                               DWRITE_FONT_WEIGHT_REGULAR, sfg, lbl_room, DWRITE_TEXT_ALIGNMENT_LEADING);
            } else {
                float px = 20.0f * u;
                draw_text_body(utf8_to_w(r.label), lbl_x, mid - px * 0.62f, px,
                               DWRITE_FONT_WEIGHT_REGULAR, fg, lbl_room, DWRITE_TEXT_ALIGNMENT_LEADING);
            }

            if (r.kind == "toggle" || (r.kind == "mod" && !r.locked)) {
                draw_toggle(right_x, mid, r.bool_val, on, u, ea);
            } else if (r.kind == "slider") {
                draw_slider(right_x, mid, r.slider_frac, r.val_text, on, u, ea);
            } else if (r.kind == "choice") {
                draw_choice(right_x, mid, r.val_text, r.choice_idx, r.choice_tot, on, u, ea);
            } else if (!r.val_text.empty()) {
                D2D1_COLOR_F vc = on ? col_f(28, 26, 38, ea) : (r.val_col ? col_hex(r.val_col, ea) : col_f(249, 249, 249, ea));
                float vpx = 18.0f * u;
                draw_text_cond(to_upper_w(r.val_text), right_x, mid - vpx * 0.60f, vpx, DWRITE_FONT_WEIGHT_BOLD,
                               vc, 170.0f * u, DWRITE_TEXT_ALIGNMENT_TRAILING);
            }
            ry += rh;
            drawn_bottom = ry;
        }

        if (n == 0) {
            draw_text_body(L"No entries in this category yet.", L.list_x + 12.0f * u, L.list_y + 20.0f * u, 19.5f * u,
                           DWRITE_FONT_WEIGHT_REGULAR, col_f(185, 182, 196, ea), L.list_w - 24.0f * u, DWRITE_TEXT_ALIGNMENT_LEADING);
        }

        // Trackless thin rounded vertical scrollbar thumb (matches `media_1798396213532_14f39e8c.jpg`!)
        float room = L.list_bot - L.list_y;
        if (total_h > room + 1.0f) {
            float sb_x = L.list_x + L.list_w + 14.0f * u;
            float sb_top = L.list_y + 10.0f * u;
            float sb_h = std::max(80.0f * u, room - 20.0f * u);
            float th = std::max(40.0f * u, sb_h * (room / total_h));
            float ty = sb_top + (sb_h - th) * std::clamp(before_h / std::max(1.0f, total_h - room), 0.0f, 1.0f);
            float sbw = 5.5f * u;
            brush_->SetColor(col_f(255, 255, 255, 0.34f * ea));
            rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(sb_x, ty, sb_x + sbw, ty + th), sbw * 0.5f, sbw * 0.5f), brush_);
        }

        // Bottom-left `1  /  19` counter
        float cy = std::min(L.sh - 122.0f * u, std::max(drawn_bottom + 24.0f * u, L.list_y + 220.0f * u));
        if (doc.total_items > 0) {
            std::wstring a = std::to_wstring(doc.sel_num);
            float cpx = 18.5f * u;
            float aw = measure_text(a, body_family_, cpx, DWRITE_FONT_WEIGHT_REGULAR, DWRITE_FONT_STRETCH_NORMAL);
            draw_text_body(a, L.list_x + 4.0f * u, cy, cpx, DWRITE_FONT_WEIGHT_REGULAR, col_f(249, 249, 249, ea), 80.0f * u, DWRITE_TEXT_ALIGNMENT_LEADING);
            draw_text_body(L"/   " + std::to_wstring(doc.total_items), L.list_x + 4.0f * u + aw + 12.0f * u, cy, cpx,
                           DWRITE_FONT_WEIGHT_REGULAR, col_f(255, 255, 255, 0.45f * ea), 140.0f * u, DWRITE_TEXT_ALIGNMENT_LEADING);
        }
        if (!doc.footnote.empty()) {
            float fy = cy + 34.0f * u;
            brush_->SetColor(col_f(255, 255, 255, 0.18f * ea));
            rt_->FillRectangle(D2D1::RectF(L.list_x, fy - 8.0f * u, L.list_x + L.list_w, fy - 7.0f * u), brush_);
            draw_wrapped_rich(doc.footnote, L.list_x + 4.0f * u, fy, L.list_w - 8.0f * u, 15.5f * u, 21.0f * u, col_f(220, 218, 228, 0.86f * ea));
        }
    }

    // Open Right Editorial Detail Column (NO outer box! Matches `media_1798396213532_14f39e8c.jpg`)
    void draw_vram_bar(const UiLayout& L, const UiVramBar& vb, float ea) {
        const float u = L.u;
        const float bw = std::min(520.0f * u, L.detail_w);
        const float bx = L.hints_right - bw;
        const float by = 18.0f * u;
        const float ratio = (vb.budget_mb > 1.0f) ? (vb.used_mb / vb.budget_mb) : 0.0f;
        const bool over = (ratio > 1.0f);
        const bool warn = (ratio > 0.84f && !over);
        uint32_t bar_col = over ? 0xFF6B78u : (warn ? 0xF5C758u : 0x4CDA98u);
        uint32_t txt_col = over ? 0xFF9AA4u : (warn ? 0xFFE184u : 0x7CF0BAu);

        // Subtle dark glass capsule so top-right telemetry pops with crisp contrast on any backdrop
        const float pad = 12.0f * u;
        brush_->SetColor(col_f(14, 12, 24, 0.56f * ea));
        rt_->FillRoundedRectangle(D2D1::RoundedRect(
            D2D1::RectF(bx - pad, by - 6.0f * u, bx + bw + pad, by + 56.0f * u), 5.0f * u, 5.0f * u), brush_);
        brush_->SetColor(col_f(255, 255, 255, 0.10f * ea));
        rt_->DrawRoundedRectangle(D2D1::RoundedRect(
            D2D1::RectF(bx - pad, by - 6.0f * u, bx + bw + pad, by + 56.0f * u), 5.0f * u, 5.0f * u), brush_, 1.0f);

        char top_r[96];
        std::snprintf(top_r, sizeof(top_r), "%.0f / %.0f MB", vb.used_mb, vb.budget_mb);
        draw_text_cond(utf8_to_w(vb.label.empty() ? "VIDEO MEMORY" : vb.label), bx, by, 14.5f * u, DWRITE_FONT_WEIGHT_BOLD,
                       col_f(240, 240, 248, 0.96f * ea), bw * 0.50f, DWRITE_TEXT_ALIGNMENT_LEADING);
        draw_text_cond(utf8_to_w(top_r), bx + bw, by, 15.0f * u, DWRITE_FONT_WEIGHT_BOLD,
                       col_hex(txt_col, ea), bw * 0.55f, DWRITE_TEXT_ALIGNMENT_TRAILING);

        const float ty = by + 21.0f * u;
        const float th = 9.0f * u;
        brush_->SetColor(col_f(20, 18, 30, 0.88f * ea));
        rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(bx, ty, bx + bw, ty + th), 2.5f, 2.5f), brush_);
        brush_->SetColor(col_f(255, 255, 255, 0.18f * ea));
        rt_->DrawRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(bx, ty, bx + bw, ty + th), 2.5f, 2.5f), brush_, 1.0f);
        float fw = bw * std::clamp(ratio, 0.0f, 1.0f);
        if (fw > 1.5f) {
            brush_->SetColor(col_hex(bar_col, 0.98f * ea));
            rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(bx + 1.0f, ty + 1.0f, bx + fw - 1.0f, ty + th - 1.0f), 2.0f, 2.0f), brush_);
        }
        if (!vb.gpu_label.empty() || !vb.status_note.empty()) {
            std::string sub = vb.gpu_label;
            if (!vb.status_note.empty()) sub += (sub.empty() ? "" : "  ·  ") + vb.status_note;
            draw_text_body(utf8_to_w(sub), bx, ty + 14.0f * u, 13.5f * u, DWRITE_FONT_WEIGHT_REGULAR,
                           col_f(220, 218, 232, 0.90f * ea), bw, DWRITE_TEXT_ALIGNMENT_LEADING);
        }
    }

    void draw_search_bar(const UiLayout& L, const UiSearchBar& sb, float ea) {
        const float u = L.u;
        const float bx = L.list_x;
        const float by = L.tab_y + L.tab_h + 14.0f * u;
        const float bw = L.list_w;
        const float bh = 36.0f * u;
        brush_->SetColor(sb.typing ? col_f(249, 249, 249, 0.96f * ea) : col_f(24, 22, 34, 0.84f * ea));
        rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(bx, by, bx + bw, by + bh), 3.0f, 3.0f), brush_);
        brush_->SetColor(sb.typing ? col_f(253, 138, 180, ea) : col_f(255, 255, 255, 0.24f * ea));
        rt_->DrawRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(bx, by, bx + bw, by + bh), 3.0f, 3.0f), brush_, sb.typing ? 1.8f : 1.0f);
        std::string txt = sb.query.empty() ? (sb.typing ? "|" : sb.placeholder) : (sb.query + (sb.typing ? "|" : ""));
        D2D1_COLOR_F fg = sb.typing ? col_f(26, 24, 36, ea) : (sb.query.empty() ? col_f(184, 182, 198, 0.86f * ea) : col_f(249, 249, 249, ea));
        std::string pfx = sb.prefix.empty() ? "SEARCH:" : sb.prefix;
        draw_text_body(utf8_to_w(pfx + "  " + txt), bx + 14.0f * u, by + 7.5f * u, 16.5f * u,
                       sb.typing ? DWRITE_FONT_WEIGHT_SEMI_BOLD : DWRITE_FONT_WEIGHT_REGULAR,
                       fg, bw - 180.0f * u, DWRITE_TEXT_ALIGNMENT_LEADING);
        if (!sb.filter_badge.empty()) {
            draw_text_cond(to_upper_w(sb.filter_badge), bx + bw - 14.0f * u, by + 9.0f * u, 14.5f * u,
                           DWRITE_FONT_WEIGHT_BOLD, sb.typing ? col_f(68, 62, 82, ea) : col_f(253, 138, 180, 0.95f * ea),
                           160.0f * u, DWRITE_TEXT_ALIGNMENT_TRAILING);
        }
    }

    void draw_load_impact_strip(float x, float y, float w, const UiLoadImpact& imp, float u, float ea) {
        static constexpr const char* kTierNames[5] = {"MINIMAL", "LOW", "MEDIUM", "HIGH", "VERY HIGH"};
        static constexpr uint32_t kTierCols[5] = {0x9EA2B4u, 0x4CDA98u, 0x67D8EFu, 0xF5C758u, 0xEC4E58u};
        struct Item { const char* name; int lvl; };
        Item items[3] = {{"CPU LOAD", imp.cpu}, {"GPU LOAD", imp.gpu}, {"VRAM LOAD", imp.vram}};
        const float gap = 12.0f * u;
        const float cw = (w - gap * 2.0f) / 3.0f;
        const float ch = 58.0f * u;
        for (int i = 0; i < 3; ++i) {
            int lv = std::clamp(items[i].lvl, 0, 4);
            float cx = x + i * (cw + gap);
            brush_->SetColor(col_f(22, 20, 32, 0.80f * ea));
            rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(cx, y, cx + cw, y + ch), 3.0f, 3.0f), brush_);
            brush_->SetColor(col_f(255, 255, 255, 0.10f * ea));
            rt_->DrawRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(cx, y, cx + cw, y + ch), 3.0f, 3.0f), brush_, 1.0f);
            draw_text_cond(utf8_to_w(items[i].name), cx + 10.0f * u, y + 7.0f * u, 12.5f * u, DWRITE_FONT_WEIGHT_BOLD,
                           col_f(192, 190, 204, 0.88f * ea), cw * 0.54f, DWRITE_TEXT_ALIGNMENT_LEADING);
            // UI-16: Show live real-time VRAM MB cost delta on the VRAM LOAD card when non-zero!
            std::string rval = kTierNames[lv];
            uint32_t rcol = kTierCols[lv];
            if (i == 2 && std::fabs(imp.vram_delta_mb) >= 15.0f) {
                char dbuf[32];
                int dmb = static_cast<int>(std::lround(imp.vram_delta_mb));
                std::snprintf(dbuf, sizeof(dbuf), "%+d MB", dmb);
                rval = dbuf;
                rcol = (dmb > 450) ? 0xEC4E58u : (dmb > 0 ? 0xF5C758u : 0x4CDA98u);
            }
            draw_text_cond(utf8_to_w(rval), cx + cw - 10.0f * u, y + 7.0f * u, 12.5f * u, DWRITE_FONT_WEIGHT_BOLD,
                           col_hex(rcol, ea), cw * 0.56f, DWRITE_TEXT_ALIGNMENT_TRAILING);
            // 4 crisp segmented load pips
            const float pip_y = y + 34.0f * u;
            const float pip_h = 8.0f * u;
            const float pip_gap = 4.0f * u;
            const float pip_w = (cw - 20.0f * u - pip_gap * 3.0f) * 0.25f;
            for (int p = 0; p < 4; ++p) {
                float px = cx + 10.0f * u + p * (pip_w + pip_gap);
                bool lit = (p < lv);
                brush_->SetColor(lit ? col_hex(kTierCols[lv], 0.96f * ea) : col_f(255, 255, 255, 0.14f * ea));
                rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(px, pip_y, px + pip_w, pip_y + pip_h), 1.5f, 1.5f), brush_);
            }
        }
    }

    void draw_editorial_detail(const UiLayout& L, const UiDetail& det, const UiLoadImpact& imp, float ea) {
        if (det.title.empty() || L.detail_w < 240.0f * L.u) return;
        const float u = L.u;
        const float x = L.detail_x;
        const float w = L.detail_w;
        float dy = L.list_y + 38.0f * u;
        if (!det.box_image.empty() || imp.show) dy = L.list_y + 18.0f * u;

        draw_text_cond(to_upper_w(det.title), x, dy, 25.5f * u, DWRITE_FONT_WEIGHT_BOLD,
                       col_f(249, 249, 249, ea), w, DWRITE_TEXT_ALIGNMENT_LEADING);

        // Signature GTA VI fading rose-pink hairline rule
        float rule_y = dy + 38.0f * u;
        D2D1_GRADIENT_STOP stops[3] = {
            {0.00f, col_f(248, 126, 174, 0.78f * ea)},
            {0.38f, col_f(248, 126, 174, 0.65f * ea)},
            {1.00f, col_f(248, 126, 174, 0.00f)},
        };
        ID2D1GradientStopCollection* sc = nullptr;
        if (SUCCEEDED(rt_->CreateGradientStopCollection(stops, 3, &sc)) && sc) {
            ID2D1LinearGradientBrush* lg = nullptr;
            if (SUCCEEDED(rt_->CreateLinearGradientBrush(
                    D2D1::LinearGradientBrushProperties(D2D1::Point2F(x, rule_y), D2D1::Point2F(x + w, rule_y)),
                    sc, &lg)) && lg) {
                rt_->FillRectangle(D2D1::RectF(x, rule_y, x + w, rule_y + 2.0f), lg);
                lg->Release();
            }
            sc->Release();
        }

        float cur_y = rule_y + 22.0f * u;
        if (!det.body.empty()) {
            cur_y += draw_wrapped_rich(det.body, x, cur_y, w, 19.5f * u, 28.0f * u, col_f(249, 249, 249, 0.95f * ea)) + 20.0f * u;
        }
        if (imp.show) {
            draw_load_impact_strip(x, cur_y, w, imp, u, ea);
            cur_y += 72.0f * u;
        }
        if (!det.extra_label.empty() && !det.extra_text.empty()) {
            draw_text_cond(to_upper_w(det.extra_label), x, cur_y, 15.5f * u, DWRITE_FONT_WEIGHT_BOLD,
                           col_f(248, 126, 174, 0.95f * ea), w, DWRITE_TEXT_ALIGNMENT_LEADING);
            cur_y += 22.0f * u + draw_wrapped_rich(det.extra_text, x, cur_y + 22.0f * u, w, 17.0f * u, 24.0f * u, col_f(224, 222, 232, 0.92f * ea)) + 20.0f * u;
        }

        // Optional live meter bars (e.g., Companion Hunger & Bond)
        if (!det.bars.empty()) {
            for (const auto& b : det.bars) {
                draw_stat_bar(x, cur_y, w, b, u, ea);
                cur_y += 52.0f * u;
            }
        }

        // Optional Settings > Account-style dark info_box with crisp photo
        if (!det.box_image.empty() && cur_y + 180.0f * u < L.sh - 86.0f * u) {
            ID2D1Bitmap* bmp = get_bitmap(det.box_image);
            float pad = 14.0f * u;
            float iw = w - pad * 2.0f;
            float ih = bmp ? std::min(iw * 0.45f, 198.0f * u) : 0.0f;
            float bh = ih + (bmp ? 94.0f * u : 92.0f * u);
            brush_->SetColor(col_f(24, 22, 34, 0.88f * ea));
            rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(x, cur_y, x + w, cur_y + bh), 2.0f, 2.0f), brush_);
            brush_->SetColor(col_f(255, 255, 255, 0.16f * ea));
            rt_->FillRectangle(D2D1::RectF(x, cur_y, x + w, cur_y + 1.0f), brush_);
            float ty = cur_y + pad;
            if (bmp) {
                D2D1_SIZE_F bs = bmp->GetSize();
                float want = iw / std::max(1.0f, ih);
                float have = bs.width / std::max(1.0f, bs.height);
                D2D1_RECT_F srect = D2D1::RectF(0, 0, bs.width, bs.height);
                if (have > want) {
                    float sw_c = bs.height * want;
                    srect.left = (bs.width - sw_c) * 0.5f;
                    srect.right = srect.left + sw_c;
                } else {
                    float sh_c = bs.width / want;
                    srect.top = (bs.height - sh_c) * 0.5f;
                    srect.bottom = srect.top + sh_c;
                }
                rt_->DrawBitmap(bmp, D2D1::RectF(x + pad, ty, x + pad + iw, ty + ih), ea,
                                D2D1_BITMAP_INTERPOLATION_MODE_LINEAR, &srect);
                ty += ih + 12.0f * u;
            }
            if (!det.box_heading.empty()) {
                draw_text_cond(to_upper_w(det.box_heading), x + pad, ty, 15.0f * u, DWRITE_FONT_WEIGHT_BOLD,
                               col_f(248, 126, 174, 0.96f * ea), iw, DWRITE_TEXT_ALIGNMENT_LEADING);
                ty += 22.0f * u;
            }
            if (!det.box_text.empty()) {
                draw_wrapped_rich(det.box_text, x + pad, ty, iw, 15.0f * u, 20.5f * u,
                                  col_f(236, 234, 242, 0.92f * ea));
            }
        }
    }

    // Compact bottom-right GTA VI Pay 'n' Spray / Mod Shop vehicle spec card (center 3D vehicle unobstructed!)
    void draw_showroom_card(const UiLayout& L, const UiDetail& det, float ea) {
        if (det.title.empty()) return;
        const float u = L.u;
        const float bw = L.detail_w;
        const float bx = L.detail_x;
        const float bh = 428.0f * u;
        const float by = L.sh - 88.0f * u - bh;
        const float pad = 16.0f * u;
        const float iw = bw - pad * 2.0f;

        brush_->SetColor(col_f(24, 24, 34, 0.92f * ea));
        rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(bx, by, bx + bw, by + bh), 2.0f, 2.0f), brush_);
        brush_->SetColor(col_f(248, 126, 174, ea));
        rt_->FillRectangle(D2D1::RectF(bx, by, bx + bw, by + 2.5f * u), brush_);

        float cy = by + pad;
        if (!det.box_image.empty()) {
            ID2D1Bitmap* bmp = get_bitmap(det.box_image);
            float ih = std::min(iw * 0.50f, 166.0f * u);
            if (bmp) {
                D2D1_SIZE_F bs = bmp->GetSize();
                float want = iw / std::max(1.0f, ih);
                float have = bs.width / std::max(1.0f, bs.height);
                D2D1_RECT_F srect = D2D1::RectF(0, 0, bs.width, bs.height);
                if (have > want) {
                    float sw_c = bs.height * want;
                    srect.left = (bs.width - sw_c) * 0.5f;
                    srect.right = srect.left + sw_c;
                } else {
                    float sh_c = bs.width / want;
                    srect.top = (bs.height - sh_c) * 0.5f;
                    srect.bottom = srect.top + sh_c;
                }
                rt_->DrawBitmap(bmp, D2D1::RectF(bx + pad, cy, bx + pad + iw, cy + ih), ea,
                                D2D1_BITMAP_INTERPOLATION_MODE_LINEAR, &srect);
            }
            cy += ih + 12.0f * u;
        }
        draw_text_cond(to_upper_w(det.title), bx + pad, cy, 24.5f * u, DWRITE_FONT_WEIGHT_BOLD,
                       col_f(249, 249, 249, ea), iw - 125.0f * u, DWRITE_TEXT_ALIGNMENT_LEADING);
        if (!det.price_text.empty()) {
            draw_text_cond(to_upper_w(det.price_text), bx + bw - pad, cy + 4.0f * u, 20.0f * u, DWRITE_FONT_WEIGHT_BOLD,
                           col_f(248, 126, 174, ea), 125.0f * u, DWRITE_TEXT_ALIGNMENT_TRAILING);
        }
        cy += 30.0f * u;
        if (!det.maker_line.empty()) {
            draw_text_cond(to_upper_w(det.maker_line), bx + pad, cy, 15.0f * u, DWRITE_FONT_WEIGHT_BOLD,
                           col_f(170, 168, 180, ea), iw, DWRITE_TEXT_ALIGNMENT_LEADING);
            cy += 24.0f * u;
        }
        // 2x2 crisp stat bars
        float half = (iw - 16.0f * u) * 0.5f;
        for (size_t i = 0; i < std::min<size_t>(4, det.bars.size()); ++i) {
            float sx = bx + pad + ((i % 2) ? (half + 16.0f * u) : 0.0f);
            float sy = cy + ((i >= 2) ? 40.0f * u : 0.0f);
            draw_stat_bar(sx, sy, half, det.bars[i], u, ea);
        }
        cy += 84.0f * u;
        if (!det.spec_line1.empty()) {
            draw_text_cond(to_upper_w(det.spec_line1), bx + pad, cy, 14.5f * u, DWRITE_FONT_WEIGHT_BOLD,
                           col_f(240, 240, 246, ea), iw, DWRITE_TEXT_ALIGNMENT_LEADING);
            cy += 22.0f * u;
        }
        if (!det.spec_line2.empty()) {
            draw_text_cond(to_upper_w(det.spec_line2), bx + pad, cy, 14.5f * u, DWRITE_FONT_WEIGHT_BOLD,
                           col_hex(det.spec_line2_col, ea), iw, DWRITE_TEXT_ALIGNMENT_LEADING);
        }
    }

    void draw_stat_bar(float x, float y, float w, const UiBar& b, float u, float ea) {
        draw_text_cond(to_upper_w(b.label), x, y, 14.0f * u, DWRITE_FONT_WEIGHT_BOLD,
                       col_f(232, 230, 240, 0.92f * ea), w * 0.65f, DWRITE_TEXT_ALIGNMENT_LEADING);
        if (!b.text.empty()) {
            draw_text_cond(to_upper_w(b.text), x + w, y, 14.0f * u, DWRITE_FONT_WEIGHT_BOLD,
                           col_f(249, 249, 249, ea), w * 0.45f, DWRITE_TEXT_ALIGNMENT_TRAILING);
        }
        float by = y + 19.0f * u;
        float bh = 7.0f * u;
        brush_->SetColor(col_f(255, 255, 255, 0.22f * ea));
        rt_->FillRectangle(D2D1::RectF(x, by, x + w, by + bh), brush_);
        float fw = w * std::clamp(b.value / 100.0f, 0.0f, 1.0f);
        if (fw > 0.5f) {
            brush_->SetColor(col_hex(b.color ? b.color : 0xFD8AB4u, ea));
            rt_->FillRectangle(D2D1::RectF(x, by, x + fw, by + bh), brush_);
        }
    }

    static uint32_t grade_color_hex(int grade, bool unlocked) {
        if (!unlocked) return 0x767584u; // Subdued Rockstar gunmetal for locked trophies
        switch (grade) {
        case 4: return 0xDCE6F2u; // Brushed Platinum silver-ice
        case 3: return 0xDFC178u; // Brushed Champagne Gold (understated, never neon yellow)
        case 2: return 0xC6CEDAu; // Brushed Titanium Silver
        case 1: return 0xC8916Du; // Brushed Antique Bronze
        case 5: return 0xF284B0u; // ViceFix Satin Rose
        default: return 0xE6E6EEu;
        }
    }

    // UI-29: Refined Rockstar-Grade Circular Art Deco Trophy Medallions (NO generic polygons!)
    // Layered metallic circular crest with concentric double bezel, specular highlight rim, and
    // authentic console-native trophy/crest iconography per tier (Platinum / Gold / Silver / Bronze / ViceFix).
    void draw_trophy_emblem(float cx, float cy, float r, int grade, bool unlocked, float ea) {
        const uint32_t hex = grade_color_hex(grade, unlocked);
        const float sw = std::max(1.1f, r * 0.085f);
        const float plate_r = r * 0.96f;

        // 1. Brushed circular dark obsidian medallion with concentric metallic bevel ring
        D2D1_GRADIENT_STOP pstops[2] = {
            {0.0f, unlocked ? col_f(48, 44, 66, 0.97f * ea) : col_f(30, 30, 42, 0.86f * ea)},
            {1.0f, unlocked ? col_f(18, 17, 28, 0.99f * ea) : col_f(16, 16, 24, 0.90f * ea)},
        };
        ID2D1GradientStopCollection* psc = nullptr;
        if (SUCCEEDED(rt_->CreateGradientStopCollection(pstops, 2, &psc)) && psc) {
            ID2D1LinearGradientBrush* plg = nullptr;
            if (SUCCEEDED(rt_->CreateLinearGradientBrush(
                    D2D1::LinearGradientBrushProperties(D2D1::Point2F(cx - plate_r * 0.6f, cy - plate_r),
                                                        D2D1::Point2F(cx + plate_r * 0.6f, cy + plate_r)),
                    psc, &plg)) && plg) {
                rt_->FillEllipse(D2D1::Ellipse(D2D1::Point2F(cx, cy), plate_r, plate_r), plg);
                plg->Release();
            }
            psc->Release();
        }
        // Subtle radial accent wash + Art Deco specular top-left rim gleam inside unlocked medallions
        if (unlocked) {
            brush_->SetColor(col_hex(hex, 0.15f * ea));
            rt_->FillEllipse(D2D1::Ellipse(D2D1::Point2F(cx, cy), plate_r * 0.86f, plate_r * 0.86f), brush_);
            // Brushed top-left metallic sheen highlight
            brush_->SetColor(col_f(255, 255, 255, 0.12f * ea));
            rt_->FillEllipse(D2D1::Ellipse(D2D1::Point2F(cx - plate_r * 0.24f, cy - plate_r * 0.30f),
                                           plate_r * 0.42f, plate_r * 0.24f), brush_);
        }
        // Outer metallic rim + recessed inner pinstripe bezel + 4 cardinal Art Deco micro-ticks on large medallions
        brush_->SetColor(col_hex(hex, unlocked ? (0.94f * ea) : (0.38f * ea)));
        rt_->DrawEllipse(D2D1::Ellipse(D2D1::Point2F(cx, cy), plate_r, plate_r), brush_, sw * 1.18f);
        brush_->SetColor(col_hex(hex, unlocked ? (0.38f * ea) : (0.16f * ea)));
        rt_->DrawEllipse(D2D1::Ellipse(D2D1::Point2F(cx, cy), plate_r * 0.82f, plate_r * 0.82f), brush_, sw * 0.65f);
        if (unlocked && r >= 15.0f) {
            brush_->SetColor(col_hex(hex, 0.62f * ea));
            for (int ti = 0; ti < 4; ++ti) {
                float a = static_cast<float>(ti) * 1.5707963f;
                float x0 = cx + std::cos(a) * (plate_r * 0.83f);
                float y0 = cy + std::sin(a) * (plate_r * 0.83f);
                float x1 = cx + std::cos(a) * (plate_r * 0.94f);
                float y1 = cy + std::sin(a) * (plate_r * 0.94f);
                rt_->DrawLine(D2D1::Point2F(x0, y0), D2D1::Point2F(x1, y1), brush_, sw * 0.85f);
            }
        }

        // 2. Locked state: crisp minimal Rockstar hairline padlock
        if (!unlocked) {
            brush_->SetColor(col_f(156, 156, 172, 0.74f * ea));
            float bw = r * 0.52f, bh = r * 0.42f;
            rt_->DrawRoundedRectangle(D2D1::RoundedRect(
                D2D1::RectF(cx - bw * 0.5f, cy - r * 0.03f, cx + bw * 0.5f, cy - r * 0.03f + bh),
                r * 0.07f, r * 0.07f), brush_, sw);
            ID2D1PathGeometry* arch = nullptr;
            if (SUCCEEDED(d2d_->CreatePathGeometry(&arch)) && arch) {
                ID2D1GeometrySink* s = nullptr;
                if (SUCCEEDED(arch->Open(&s)) && s) {
                    float sr = r * 0.17f;
                    s->BeginFigure(D2D1::Point2F(cx - sr, cy - r * 0.03f), D2D1_FIGURE_BEGIN_HOLLOW);
                    s->AddLine(D2D1::Point2F(cx - sr, cy - r * 0.22f));
                    s->AddArc(D2D1::ArcSegment(D2D1::Point2F(cx + sr, cy - r * 0.22f),
                                               D2D1::SizeF(sr, sr), 0.0f, D2D1_SWEEP_DIRECTION_CLOCKWISE, D2D1_ARC_SIZE_SMALL));
                    s->AddLine(D2D1::Point2F(cx + sr, cy - r * 0.03f));
                    s->EndFigure(D2D1_FIGURE_END_OPEN);
                    s->Close();
                    s->Release();
                }
                rt_->DrawGeometry(arch, brush_, sw);
                arch->Release();
            }
            return;
        }

        // 3. Unlocked state: brushed metallic gradient Rockstar trophy/crest art per tier
        D2D1_GRADIENT_STOP mstops[2] = {
            {0.0f, col_f(255, 255, 255, 0.98f * ea)},
            {1.0f, col_hex(hex, 0.96f * ea)},
        };
        ID2D1GradientStopCollection* msc = nullptr;
        ID2D1LinearGradientBrush* mlg = nullptr;
        if (SUCCEEDED(rt_->CreateGradientStopCollection(mstops, 2, &msc)) && msc) {
            rt_->CreateLinearGradientBrush(
                D2D1::LinearGradientBrushProperties(D2D1::Point2F(cx - r * 0.5f, cy - r * 0.6f), D2D1::Point2F(cx + r * 0.5f, cy + r * 0.6f)),
                msc, &mlg);
            msc->Release();
        }
        ID2D1Brush* fill_br = mlg ? static_cast<ID2D1Brush*>(mlg) : static_cast<ID2D1Brush*>(brush_);
        brush_->SetColor(col_hex(hex, ea));

        auto draw_chalice = [&](float scale, bool with_crown) {
            const float s = r * scale;
            // Tapered trophy cup bowl
            ID2D1PathGeometry* cup = nullptr;
            if (SUCCEEDED(d2d_->CreatePathGeometry(&cup)) && cup) {
                ID2D1GeometrySink* gk = nullptr;
                if (SUCCEEDED(cup->Open(&gk)) && gk) {
                    gk->BeginFigure(D2D1::Point2F(cx - s * 0.42f, cy - s * 0.46f), D2D1_FIGURE_BEGIN_FILLED);
                    gk->AddLine(D2D1::Point2F(cx + s * 0.42f, cy - s * 0.46f));
                    gk->AddLine(D2D1::Point2F(cx + s * 0.30f, cy + s * 0.04f));
                    gk->AddLine(D2D1::Point2F(cx + s * 0.10f, cy + s * 0.22f));
                    gk->AddLine(D2D1::Point2F(cx - s * 0.10f, cy + s * 0.22f));
                    gk->AddLine(D2D1::Point2F(cx - s * 0.30f, cy + s * 0.04f));
                    gk->EndFigure(D2D1_FIGURE_END_CLOSED);
                    gk->Close();
                    gk->Release();
                }
                rt_->FillGeometry(cup, fill_br);
                cup->Release();
            }
            // Swept cup handles
            rt_->DrawEllipse(D2D1::Ellipse(D2D1::Point2F(cx - s * 0.44f, cy - s * 0.22f), s * 0.15f, s * 0.19f), fill_br, sw * 1.05f);
            rt_->DrawEllipse(D2D1::Ellipse(D2D1::Point2F(cx + s * 0.44f, cy - s * 0.22f), s * 0.15f, s * 0.19f), fill_br, sw * 1.05f);
            // Stem + pedestal base
            rt_->DrawLine(D2D1::Point2F(cx, cy + s * 0.20f), D2D1::Point2F(cx, cy + s * 0.48f), fill_br, sw * 1.6f);
            rt_->FillRoundedRectangle(D2D1::RoundedRect(
                D2D1::RectF(cx - s * 0.34f, cy + s * 0.44f, cx + s * 0.34f, cy + s * 0.58f), s * 0.05f, s * 0.05f), fill_br);
            if (with_crown) {
                // Radiating crown star above chalice
                rt_->DrawLine(D2D1::Point2F(cx, cy - s * 0.72f), D2D1::Point2F(cx, cy - s * 0.54f), fill_br, sw * 1.15f);
                rt_->DrawLine(D2D1::Point2F(cx - s * 0.22f, cy - s * 0.66f), D2D1::Point2F(cx - s * 0.12f, cy - s * 0.54f), fill_br, sw);
                rt_->DrawLine(D2D1::Point2F(cx + s * 0.22f, cy - s * 0.66f), D2D1::Point2F(cx + s * 0.12f, cy - s * 0.54f), fill_br, sw);
            }
        };

        if (grade == 4) {
            // Platinum: Crowned Championship Chalice with luminous crest
            draw_chalice(0.92f, true);
        } else if (grade == 3) {
            // Gold: Classic Championship Trophy Cup
            draw_chalice(0.88f, false);
        } else if (grade == 2) {
            // Silver: Heraldic Crest Shield with twin precision chevrons
            ID2D1PathGeometry* sh = nullptr;
            if (SUCCEEDED(d2d_->CreatePathGeometry(&sh)) && sh) {
                ID2D1GeometrySink* s = nullptr;
                if (SUCCEEDED(sh->Open(&s)) && s) {
                    s->BeginFigure(D2D1::Point2F(cx, cy - r * 0.54f), D2D1_FIGURE_BEGIN_FILLED);
                    s->AddLine(D2D1::Point2F(cx + r * 0.44f, cy - r * 0.32f));
                    s->AddLine(D2D1::Point2F(cx + r * 0.36f, cy + r * 0.22f));
                    s->AddLine(D2D1::Point2F(cx, cy + r * 0.56f));
                    s->AddLine(D2D1::Point2F(cx - r * 0.36f, cy + r * 0.22f));
                    s->AddLine(D2D1::Point2F(cx - r * 0.44f, cy - r * 0.32f));
                    s->EndFigure(D2D1_FIGURE_END_CLOSED);
                    s->Close();
                    s->Release();
                }
                rt_->DrawGeometry(sh, fill_br, sw * 1.25f);
                sh->Release();
            }
            rt_->DrawLine(D2D1::Point2F(cx - r * 0.22f, cy + r * 0.02f), D2D1::Point2F(cx, cy - r * 0.22f), fill_br, sw * 1.2f);
            rt_->DrawLine(D2D1::Point2F(cx, cy - r * 0.22f), D2D1::Point2F(cx + r * 0.22f, cy + r * 0.02f), fill_br, sw * 1.2f);
            rt_->DrawLine(D2D1::Point2F(cx - r * 0.18f, cy + r * 0.24f), D2D1::Point2F(cx, cy + r * 0.04f), fill_br, sw * 1.15f);
            rt_->DrawLine(D2D1::Point2F(cx, cy + r * 0.04f), D2D1::Point2F(cx + r * 0.18f, cy + r * 0.24f), fill_br, sw * 1.15f);
        } else if (grade == 5) {
            // ViceFix: Art Deco Vice City Sunset & Crest Star
            rt_->FillEllipse(D2D1::Ellipse(D2D1::Point2F(cx, cy - r * 0.06f), r * 0.34f, r * 0.34f), fill_br);
            brush_->SetColor(col_f(24, 22, 36, 0.95f * ea));
            rt_->FillRectangle(D2D1::RectF(cx - r * 0.42f, cy + r * 0.04f, cx + r * 0.42f, cy + r * 0.12f), brush_);
            rt_->FillRectangle(D2D1::RectF(cx - r * 0.42f, cy + r * 0.18f, cx + r * 0.42f, cy + r * 0.25f), brush_);
            rt_->DrawLine(D2D1::Point2F(cx - r * 0.46f, cy + r * 0.36f), D2D1::Point2F(cx + r * 0.46f, cy + r * 0.36f), fill_br, sw * 1.2f);
        } else {
            // Bronze: Crisp Rockstar 5-Point Star Medallion
            ID2D1PathGeometry* star = nullptr;
            if (SUCCEEDED(d2d_->CreatePathGeometry(&star)) && star) {
                ID2D1GeometrySink* s = nullptr;
                if (SUCCEEDED(star->Open(&s)) && s) {
                    const float ro = r * 0.54f, ri = r * 0.22f;
                    for (int i = 0; i < 10; ++i) {
                        float ang = -1.5707963f + static_cast<float>(i) * (6.2831853f / 10.0f);
                        float rad = (i % 2 == 0) ? ro : ri;
                        D2D1_POINT_2F pt = D2D1::Point2F(cx + rad * std::cos(ang), cy + rad * std::sin(ang));
                        if (i == 0) s->BeginFigure(pt, D2D1_FIGURE_BEGIN_FILLED);
                        else s->AddLine(pt);
                    }
                    s->EndFigure(D2D1_FIGURE_END_CLOSED);
                    s->Close();
                    s->Release();
                }
                rt_->FillGeometry(star, fill_br);
                star->Release();
            }
        }
        if (mlg) mlg->Release();
    }

    // Draws a fading Vice-pink horizontal hairline rule (`Look.map.rule` / `Look.page.rule`)
    void draw_fading_pink_rule(float x, float y, float w, float h, float ea) {
        D2D1_GRADIENT_STOP stops[3] = {
            {0.00f, col_f(253, 138, 180, 0.86f * ea)},
            {0.42f, col_f(253, 138, 180, 0.72f * ea)},
            {1.00f, col_f(253, 138, 180, 0.00f)},
        };
        ID2D1GradientStopCollection* sc = nullptr;
        if (SUCCEEDED(rt_->CreateGradientStopCollection(stops, 3, &sc)) && sc) {
            ID2D1LinearGradientBrush* lg = nullptr;
            if (SUCCEEDED(rt_->CreateLinearGradientBrush(
                    D2D1::LinearGradientBrushProperties(D2D1::Point2F(x, y), D2D1::Point2F(x + w, y)),
                    sc, &lg)) && lg) {
                rt_->FillRectangle(D2D1::RectF(x, y, x + w, y + h), lg);
                lg->Release();
            }
            sc->Release();
        }
    }

    // Exact GTA VI Stats Screen Layout (`Look.map` in `ui_kit_look.luau` + `ui_kit_cards.luau`):
    //   * Top dark bar (`bar_h = 88*k`) with centered LB/RB pills and pink-underlined uppercase tabs
    //   * Left showcase column: circular Completion Donut + Platinum/Gold/Silver/Bronze trophy strip +
    //     Selected Achievement Spotlight card
    //   * Right Stats Sheet (`sheet_pitch = 54*k`, hairline dividers, sweeping white highlight on selected row,
    //     right-aligned Gamerscore & trophy icon, faded bottom overflow row, trackless thin scroll thumb)
    void draw_achievements_stats(const UiLayout& L, const UiDoc& doc, float ea) {
        const float u = L.u;
        const float k = L.sh / 1041.0f;

        // 1. Native GTA VI Settings plum-magenta gradient + Vice palms backdrop
        draw_settings_backdrop(L, 0.985f * ea);
        // Subtle dark atmospheric veil matching GTA VI Stats screen depth
        brush_->SetColor(col_f(16, 15, 24, 0.42f * ea));
        rt_->FillRectangle(D2D1::RectF(0, 0, L.sw, L.sh), brush_);

        // 2. Top dark bar (`Look.map`: bar_h = 88*k, bar_fill = rgb(31,32,44, 0.85), bottom 1px line)
        const float bar_h = 88.0f * k;
        brush_->SetColor(col_f(31, 32, 44, 0.88f * ea));
        rt_->FillRectangle(D2D1::RectF(0, 0, L.sw, bar_h), brush_);
        brush_->SetColor(col_f(255, 255, 255, 0.10f * ea));
        rt_->FillRectangle(D2D1::RectF(0, bar_h, L.sw, bar_h + 1.0f), brush_);

        // Top-left subtle screen title anchored inside 16:9 safe frame
        draw_text_cond(to_upper_w(doc.title), L.safe_x0 + 42.0f * k, 28.0f * k, 26.0f * k, DWRITE_FONT_WEIGHT_BOLD,
                       col_f(249, 249, 249, 0.95f * ea), 340.0f * k, DWRITE_TEXT_ALIGNMENT_LEADING);

        // Centered tab strip (`LB` .. `ALL | STORY | EXPLORATION | COMBAT & CRIME | VICEFIX` .. `RB`)
        if (!doc.tabs.empty()) {
            const float tab_px = 23.0f * k;
            const float tab_gap = 44.0f * k;
            const float pill_w = 30.0f * k, pill_h = 17.0f * k;
            const float pill_gap = 38.0f * k;
            std::vector<float> tws;
            float total_w = 0.0f;
            for (const auto& t : doc.tabs) {
                float w = measure_text(to_upper_w(t), cond_family_, tab_px, DWRITE_FONT_WEIGHT_BOLD, DWRITE_FONT_STRETCH_CONDENSED);
                tws.push_back(w);
                total_w += w;
            }
            total_w += tab_gap * std::max<int>(0, static_cast<int>(doc.tabs.size()) - 1);
            float strip_w = pill_w * 2.0f + pill_gap * 2.0f + total_w;
            float cx = (L.sw - strip_w) * 0.5f;
            // Shift slightly right if narrow window so it never crowds top-left title
            if (cx < 320.0f * k) cx = 320.0f * k;

            bool lb_ok = false;
            if (doc.input_mode == "xbox")
                lb_ok = draw_native_xbox_icon("btn_lb", cx + pill_w * 0.5f, 44.0f * k, 30.0f * k, ea, nullptr, nullptr, true);
            if (!lb_ok) {
                std::wstring lb = (doc.input_mode == "ps") ? L"L1" : ((doc.input_mode == "xbox") ? L"LB" : L"Q");
                draw_key_pill(cx, 35.5f * k, pill_w, pill_h, lb, k, ea);
            }
            cx += pill_w + pill_gap;

            for (int i = 0; i < static_cast<int>(doc.tabs.size()); ++i) {
                bool on = (i == doc.tab_idx);
                bool hov = (i == doc.tab_hover && !on);
                D2D1_COLOR_F tc = on ? col_f(253, 138, 180, ea) : (hov ? col_f(255, 255, 255, ea) : col_f(228, 228, 236, 0.88f * ea));
                draw_text_cond(to_upper_w(doc.tabs[i]), cx, 31.0f * k, tab_px, DWRITE_FONT_WEIGHT_BOLD, tc, tws[i] + 12.0f * k, DWRITE_TEXT_ALIGNMENT_LEADING);
                if (on) {
                    // Centered fading pink underline (`Look.map.underline_y = 68*k`)
                    float ux0 = cx - 8.0f * k, uw = tws[i] + 16.0f * k, uy = 68.0f * k;
                    D2D1_GRADIENT_STOP us[3] = {
                        {0.0f, col_f(253, 138, 180, 0.0f)},
                        {0.5f, col_f(253, 138, 180, 0.90f * ea)},
                        {1.0f, col_f(253, 138, 180, 0.0f)},
                    };
                    ID2D1GradientStopCollection* usc = nullptr;
                    if (SUCCEEDED(rt_->CreateGradientStopCollection(us, 3, &usc)) && usc) {
                        ID2D1LinearGradientBrush* ulg = nullptr;
                        if (SUCCEEDED(rt_->CreateLinearGradientBrush(
                                D2D1::LinearGradientBrushProperties(D2D1::Point2F(ux0, uy), D2D1::Point2F(ux0 + uw, uy)),
                                usc, &ulg)) && ulg) {
                            rt_->FillRectangle(D2D1::RectF(ux0, uy, ux0 + uw, uy + 2.5f * k), ulg);
                            ulg->Release();
                        }
                        usc->Release();
                    }
                }
                cx += tws[i] + tab_gap;
            }
            cx += pill_gap - tab_gap;
            bool rb_ok = false;
            if (doc.input_mode == "xbox")
                rb_ok = draw_native_xbox_icon("btn_rb", cx + pill_w * 0.5f, 44.0f * k, 30.0f * k, ea, nullptr, nullptr, true);
            if (!rb_ok) {
                std::wstring rb = (doc.input_mode == "ps") ? L"R1" : ((doc.input_mode == "xbox") ? L"RB" : L"E");
                draw_key_pill(cx, 35.5f * k, pill_w, pill_h, rb, k, ea);
            }
        }

        // 3. Two-column geometry matching GTA VI's Stats screen inside 16:9 safe frame on ultrawide!
        const float sheet_w = std::min(740.0f * u, std::max(540.0f * u, L.safe_w * 0.42f));
        const float sheet_r = L.safe_x0 + L.safe_w - 48.0f * u;
        const float sheet_x = sheet_r - sheet_w;
        const float left_x  = L.safe_x0 + 48.0f * u;
        const float left_w  = std::max(420.0f * u, sheet_x - left_x - 68.0f * u);
        const float top_y   = bar_h + 44.0f * u;

        // 3A. Left Top Panel: Overall Completion Ring + Gamerscore + Trophy Grade Counters
        const auto& as = doc.ach_stats;
        const float sum_h = 250.0f * u;
        brush_->SetColor(col_f(24, 24, 36, 0.84f * ea));
        rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(left_x, top_y, left_x + left_w, top_y + sum_h), 4.0f, 4.0f), brush_);
        brush_->SetColor(col_f(255, 255, 255, 0.12f * ea));
        rt_->DrawRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(left_x, top_y, left_x + left_w, top_y + sum_h), 4.0f, 4.0f), brush_, 1.0f);
        draw_fading_pink_rule(left_x, top_y, left_w, 2.5f * u, ea);

        // Circular completion ring on left side of summary card
        const float ring_r = 68.0f * u;
        const float rcx = left_x + 104.0f * u;
        const float rcy = top_y + sum_h * 0.5f;
        const float pct = (as.total_official > 0) ? (static_cast<float>(as.unlocked_official) / static_cast<float>(as.total_official)) : 0.0f;
        brush_->SetColor(col_f(255, 255, 255, 0.13f * ea));
        rt_->DrawEllipse(D2D1::Ellipse(D2D1::Point2F(rcx, rcy), ring_r, ring_r), brush_, 10.0f * u);
        if (pct > 0.005f) {
            // Draw completion arc via path geometry
            ID2D1PathGeometry* arc_g = nullptr;
            if (SUCCEEDED(d2d_->CreatePathGeometry(&arc_g)) && arc_g) {
                ID2D1GeometrySink* s = nullptr;
                if (SUCCEEDED(arc_g->Open(&s)) && s) {
                    float sweep = std::min(0.998f, pct) * 6.2831853f;
                    float a0 = -1.5707963f;
                    float a1 = a0 + sweep;
                    s->BeginFigure(D2D1::Point2F(rcx + ring_r * std::cos(a0), rcy + ring_r * std::sin(a0)), D2D1_FIGURE_BEGIN_HOLLOW);
                    s->AddArc(D2D1::ArcSegment(
                        D2D1::Point2F(rcx + ring_r * std::cos(a1), rcy + ring_r * std::sin(a1)),
                        D2D1::SizeF(ring_r, ring_r), 0.0f,
                        D2D1_SWEEP_DIRECTION_CLOCKWISE,
                        (sweep > 3.1415926f) ? D2D1_ARC_SIZE_LARGE : D2D1_ARC_SIZE_SMALL));
                    s->EndFigure(D2D1_FIGURE_END_OPEN);
                    s->Close();
                    s->Release();
                }
                brush_->SetColor(col_f(253, 138, 180, ea));
                rt_->DrawGeometry(arc_g, brush_, 10.0f * u);
                arc_g->Release();
            }
        }
        char pct_buf[24];
        std::snprintf(pct_buf, sizeof(pct_buf), "%d%%", static_cast<int>(std::lround(pct * 100.0f)));
        draw_text_cond(utf8_to_w(pct_buf), rcx, rcy - 22.0f * u, 32.0f * u, DWRITE_FONT_WEIGHT_BOLD,
                       col_f(249, 249, 249, ea), ring_r * 1.9f, DWRITE_TEXT_ALIGNMENT_CENTER);
        draw_text_cond(to_upper_w(as.lbl_completion), rcx, rcy + 14.0f * u, 12.5f * u, DWRITE_FONT_WEIGHT_BOLD,
                       col_f(192, 190, 204, 0.85f * ea), ring_r * 1.9f, DWRITE_TEXT_ALIGNMENT_CENTER);

        // Right side of summary card: Unlocked / Gamerscore + 4 Trophy Grade badges
        const float sx0 = left_x + 206.0f * u;
        const float sw_in = left_w - 230.0f * u;
        char unlocked_line[64], gs_line[64];
        std::snprintf(unlocked_line, sizeof(unlocked_line), "%d  /  %d", as.unlocked_official, as.total_official);
        std::snprintf(gs_line, sizeof(gs_line), "%d  /  %d G", as.gs_earned, as.gs_total);

        draw_text_cond(to_upper_w(as.lbl_trophies), sx0, top_y + 24.0f * u, 14.0f * u, DWRITE_FONT_WEIGHT_BOLD,
                       col_f(253, 138, 180, 0.95f * ea), sw_in * 0.5f, DWRITE_TEXT_ALIGNMENT_LEADING);
        draw_text_cond(utf8_to_w(unlocked_line), sx0, top_y + 44.0f * u, 30.0f * u, DWRITE_FONT_WEIGHT_BOLD,
                       col_f(249, 249, 249, ea), sw_in * 0.5f, DWRITE_TEXT_ALIGNMENT_LEADING);

        draw_text_cond(to_upper_w(as.lbl_gamerscore), sx0 + sw_in * 0.50f, top_y + 24.0f * u, 14.0f * u, DWRITE_FONT_WEIGHT_BOLD,
                       col_f(245, 199, 88, 0.95f * ea), sw_in * 0.5f, DWRITE_TEXT_ALIGNMENT_LEADING);
        draw_text_cond(utf8_to_w(gs_line), sx0 + sw_in * 0.50f, top_y + 44.0f * u, 30.0f * u, DWRITE_FONT_WEIGHT_BOLD,
                       col_f(249, 249, 249, ea), sw_in * 0.5f, DWRITE_TEXT_ALIGNMENT_LEADING);

        // 4 Trophy Grade pills (Platinum, Gold, Silver, Bronze)
        struct GradeTile { int grade; const std::string* lbl; int got; int tot; };
        GradeTile gtiles[4] = {
            {4, &as.lbl_plat,   as.plat_got,   as.plat_tot},
            {3, &as.lbl_gold,   as.gold_got,   as.gold_tot},
            {2, &as.lbl_silver, as.silver_got, as.silver_tot},
            {1, &as.lbl_bronze, as.bronze_got, as.bronze_tot},
        };
        const float tile_gap = 10.0f * u;
        const float tile_w = (sw_in - tile_gap * 3.0f) * 0.25f;
        const float tile_y = top_y + 114.0f * u;
        const float tile_h = 106.0f * u;
        for (int i = 0; i < 4; ++i) {
            float tx = sx0 + i * (tile_w + tile_gap);
            brush_->SetColor(col_f(255, 255, 255, 0.055f * ea));
            rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(tx, tile_y, tx + tile_w, tile_y + tile_h), 4.0f, 4.0f), brush_);
            draw_trophy_emblem(tx + tile_w * 0.5f, tile_y + 30.0f * u, 16.0f * u, gtiles[i].grade, true, ea);
            char gcnt[32];
            std::snprintf(gcnt, sizeof(gcnt), "%d/%d", gtiles[i].got, gtiles[i].tot);
            draw_text_cond(utf8_to_w(gcnt), tx + tile_w * 0.5f, tile_y + 56.0f * u, 20.0f * u, DWRITE_FONT_WEIGHT_BOLD,
                           col_f(249, 249, 249, ea), tile_w - 6.0f * u, DWRITE_TEXT_ALIGNMENT_CENTER);
            draw_text_cond(to_upper_w(*gtiles[i].lbl), tx + tile_w * 0.5f, tile_y + 82.0f * u, 11.5f * u, DWRITE_FONT_WEIGHT_BOLD,
                           col_hex(grade_color_hex(gtiles[i].grade, true), 0.90f * ea), tile_w - 6.0f * u, DWRITE_TEXT_ALIGNMENT_CENTER);
        }

        // 3B. Left Bottom Panel: Selected Achievement Spotlight Card
        const float spot_y = top_y + sum_h + 24.0f * u;
        const float spot_h = std::max(260.0f * u, L.sh - 96.0f * u - spot_y);
        brush_->SetColor(col_f(24, 24, 36, 0.86f * ea));
        rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(left_x, spot_y, left_x + left_w, spot_y + spot_h), 4.0f, 4.0f), brush_);
        brush_->SetColor(col_f(255, 255, 255, 0.12f * ea));
        rt_->DrawRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(left_x, spot_y, left_x + left_w, spot_y + spot_h), 4.0f, 4.0f), brush_, 1.0f);

        if (!doc.detail.title.empty()) {
            const float pad = 28.0f * u;
            const float mcx = left_x + pad + 42.0f * u;
            const float mcy = spot_y + pad + 44.0f * u;
            const uint32_t gcol = grade_color_hex(as.sel_grade, as.sel_unlocked);

            brush_->SetColor(col_f(16, 16, 26, 0.95f * ea));
            rt_->FillEllipse(D2D1::Ellipse(D2D1::Point2F(mcx, mcy), 40.0f * u, 40.0f * u), brush_);
            brush_->SetColor(col_hex(gcol, as.sel_unlocked ? 0.92f * ea : 0.45f * ea));
            rt_->DrawEllipse(D2D1::Ellipse(D2D1::Point2F(mcx, mcy), 38.0f * u, 38.0f * u), brush_, 2.4f * u);
            draw_trophy_emblem(mcx, mcy, 25.0f * u, as.sel_grade, as.sel_unlocked, ea);

            const float tx = left_x + pad + 104.0f * u;
            const float tw = left_w - pad * 2.0f - 104.0f * u;
            // Grade + Gamerscore micro-badge
            std::string meta = as.sel_grade_label;
            if (as.sel_gs > 0) meta += "   ·   " + std::to_string(as.sel_gs) + "G";
            draw_text_cond(to_upper_w(meta), tx, spot_y + pad + 4.0f * u, 15.0f * u, DWRITE_FONT_WEIGHT_BOLD,
                           col_hex(gcol, 0.96f * ea), tw, DWRITE_TEXT_ALIGNMENT_LEADING);
            draw_text_cond(to_upper_w(doc.detail.title), tx, spot_y + pad + 26.0f * u, 28.0f * u, DWRITE_FONT_WEIGHT_BOLD,
                           col_f(249, 249, 249, ea), tw, DWRITE_TEXT_ALIGNMENT_LEADING);

            float rule_y = spot_y + pad + 96.0f * u;
            draw_fading_pink_rule(left_x + pad, rule_y, left_w - pad * 2.0f, 2.0f * u, ea);

            float body_y = rule_y + 22.0f * u;
            body_y += draw_wrapped_rich(doc.detail.body, left_x + pad, body_y, left_w - pad * 2.0f,
                                        19.5f * u, 28.0f * u, col_f(242, 242, 248, 0.95f * ea)) + 22.0f * u;

            // Progress bar & Status line cleanly pinned near bottom of spotlight card
            float stat_y = std::max(body_y, spot_y + spot_h - 86.0f * u);
            if (as.sel_progress > 0 && as.sel_progress < 100) {
                UiBar pb;
                pb.label = as.sel_status;
                pb.value = static_cast<float>(as.sel_progress);
                pb.text = std::to_string(as.sel_progress) + "%";
                pb.color = 0xFD8AB4u;
                draw_stat_bar(left_x + pad, stat_y, left_w - pad * 2.0f, pb, u, ea);
            } else if (!as.sel_status.empty()) {
                D2D1_COLOR_F sc = as.sel_unlocked ? col_f(76, 218, 152, ea) : col_f(184, 182, 198, 0.85f * ea);
                draw_text_cond(to_upper_w(as.sel_status), left_x + pad, stat_y + 10.0f * u, 16.5f * u,
                               DWRITE_FONT_WEIGHT_BOLD, sc, left_w - pad * 2.0f, DWRITE_TEXT_ALIGNMENT_LEADING);
            }
        }

        // 4. Right Stats Sheet (EXACT pixel grammar of `Look.map` sheet in `ui_kit_cards.luau`!)
        const float sh_title_y = top_y + 8.0f * u;
        const float sh_rule_y  = sh_title_y + 40.0f * u;
        const float sh_top     = sh_rule_y + 10.0f * u;
        const float sh_pitch   = 54.0f * k;
        const float sh_bottom  = L.sh - 116.0f * u;
        const int room = std::max(1, static_cast<int>((sh_bottom - sh_top) / sh_pitch));

        draw_text_cond(to_upper_w(doc.section_head.empty() ? doc.title : doc.section_head),
                       sheet_x, sh_title_y, 26.0f * u, DWRITE_FONT_WEIGHT_BOLD,
                       col_f(249, 249, 249, ea), sheet_w, DWRITE_TEXT_ALIGNMENT_LEADING);
        draw_fading_pink_rule(sheet_x, sh_rule_y, sheet_w, 2.0f * u, ea);

        const int n = static_cast<int>(doc.rows.size());
        int first = std::clamp(doc.scroll_idx, 0, std::max(0, n - room));
        int last = std::min(n - 1, first + room); // include 1 extra faded row when more follow!

        float ry = sh_top;
        for (int i = first; i <= last; ++i) {
            const auto& r = doc.rows[i];
            bool extra = (i == first + room);
            if (extra && ry + sh_pitch > L.sh - 62.0f * u) break;

            float ra = extra ? (0.42f * ea) : ea;
            bool on = (!extra && i == doc.sel_idx);
            bool hov = (!extra && i == doc.hover_idx && !on);
            float mid = ry + sh_pitch * 0.5f;

            if (on) {
                draw_row_highlight(sheet_x, ry, sheet_w, sh_pitch, ea);
            } else {
                if (hov) {
                    brush_->SetColor(col_f(255, 255, 255, 0.065f * ea));
                    rt_->FillRectangle(D2D1::RectF(sheet_x, ry, sheet_x + sheet_w, ry + sh_pitch - 1.0f), brush_);
                }
                if (!extra) {
                    brush_->SetColor(col_f(255, 255, 255, 0.14f * ea));
                    rt_->FillRectangle(D2D1::RectF(sheet_x, ry + sh_pitch - 1.0f, sheet_x + sheet_w, ry + sh_pitch), brush_);
                }
            }

            // Small crisp trophy grade emblem on left of row
            draw_trophy_emblem(sheet_x + 22.0f * u, mid, 11.0f * u, r.grade, r.unlocked, on ? ea : ra);

            D2D1_COLOR_F fg = on ? col_f(26, 24, 36, ea) : (r.unlocked ? col_f(246, 246, 250, ra) : col_f(195, 194, 206, ra));
            float val_room = 148.0f * u;
            draw_text_cond(to_upper_w(r.label), sheet_x + 44.0f * u, mid - 10.5f * u, 18.5f * u,
                           DWRITE_FONT_WEIGHT_BOLD, fg, sheet_w - 56.0f * u - val_room, DWRITE_TEXT_ALIGNMENT_LEADING);

            // Right-aligned value (Gamerscore / Unlock status)
            D2D1_COLOR_F vc = on ? col_f(26, 24, 36, ea)
                              : (r.unlocked ? col_f(76, 218, 152, ra) : col_f(184, 182, 198, 0.85f * ra));
            draw_text_cond(to_upper_w(r.val_text), sheet_x + sheet_w - 14.0f * u, mid - 9.5f * u, 17.0f * u,
                           DWRITE_FONT_WEIGHT_BOLD, vc, val_room, DWRITE_TEXT_ALIGNMENT_TRAILING);

            ry += sh_pitch;
        }

        // Right thin rounded scroll thumb (`Look.map.thumb_x`)
        if (n > room) {
            float tbx = sheet_r + 12.0f * u;
            float ttop = sh_top + 6.0f * u;
            float th_all = std::max(80.0f * u, (sh_bottom - sh_top) - 12.0f * u);
            float th = std::max(36.0f * u, th_all * (static_cast<float>(room) / static_cast<float>(n)));
            float frac = static_cast<float>(first) / static_cast<float>(std::max(1, n - room));
            float ty = ttop + (th_all - th) * std::clamp(frac, 0.0f, 1.0f);
            brush_->SetColor(col_f(255, 255, 255, 0.28f * ea));
            rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(tbx, ty, tbx + 5.0f * u, ty + th), 2.5f * u, 2.5f * u), brush_);
        }
    }

    // Complete, Magazine-Grade Standardized Graphics Benchmark Infographic (`mode = "benchmark"`)
    // Renders identically in-game AND when saved as a 1920x1080 PNG to the player's Desktop!
    void draw_benchmark_infographic(const UiLayout& L, const UiDoc& doc, float ea) {
        const float u = L.u;
        const auto& B = doc.bench;

        // 1. GTA VI plum-magenta twilight backdrop + Vice palms + deep editorial contrast scrim
        draw_settings_backdrop(L, 1.0f * ea);
        brush_->SetColor(col_f(16, 15, 26, 0.56f * ea));
        rt_->FillRectangle(D2D1::RectF(0, 0, L.sw, L.sh), brush_);

        const float mx = L.safe_x0 + 52.0f * u;
        const float cw = L.safe_w - 104.0f * u;

        // 2. Top Header Bar
        draw_text_cond(to_upper_w(doc.title), mx, 30.0f * u, 38.0f * u, DWRITE_FONT_WEIGHT_BOLD,
                       col_f(249, 249, 249, ea), cw * 0.52f, DWRITE_TEXT_ALIGNMENT_LEADING);

        std::string sub_meta = "GRAND THEFT AUTO VI  ·  " + B.port_name + "  ·  " + B.timestamp;
        draw_text_cond(to_upper_w(sub_meta), mx, 76.0f * u, 16.0f * u, DWRITE_FONT_WEIGHT_BOLD,
                       col_f(253, 138, 180, 0.96f * ea), cw * 0.65f, DWRITE_TEXT_ALIGNMENT_LEADING);

        // Top-right Run History + GPU/Resolution badge
        char run_buf[64];
        std::snprintf(run_buf, sizeof(run_buf), "%s  %d / %d", B.lbl_history.c_str(), B.run_idx, std::max(1, B.run_total));
        draw_text_cond(to_upper_w(run_buf), mx + cw, 34.0f * u, 20.0f * u, DWRITE_FONT_WEIGHT_BOLD,
                       col_f(249, 249, 249, ea), 360.0f * u, DWRITE_TEXT_ALIGNMENT_TRAILING);
        std::string hw_badge = B.gpu_name + "   ·   " + B.resolution;
        draw_text_cond(to_upper_w(hw_badge), mx + cw, 64.0f * u, 16.5f * u, DWRITE_FONT_WEIGHT_BOLD,
                       col_f(210, 212, 224, 0.90f * ea), cw * 0.55f, DWRITE_TEXT_ALIGNMENT_TRAILING);

        draw_fading_pink_rule(mx, 108.0f * u, cw, 2.5f * u, ea);

        // 3. Five Hero KPI Tiles across the upper band
        const float kpi_y = 128.0f * u;
        const float kpi_h = 132.0f * u;
        const float kpi_gap = 18.0f * u;
        const float kpi_w = (cw - kpi_gap * 4.0f) * 0.20f;

        char v_avg[32], v_l1[32], v_l01[32], v_ms[32], v_mm[48];
        std::snprintf(v_avg, sizeof(v_avg), "%.1f", B.avg_fps);
        std::snprintf(v_l1,  sizeof(v_l1),  "%.1f", B.low1_fps);
        std::snprintf(v_l01, sizeof(v_l01), "%.1f", B.low01_fps);
        std::snprintf(v_ms,  sizeof(v_ms),  "%.2f ms", B.avg_ms);
        std::snprintf(v_mm,  sizeof(v_mm),  "%.0f / %.0f", B.min_fps, B.max_fps);

        struct KpiCard { const std::string* lbl; const char* val; const char* unit; uint32_t col; };
        KpiCard kpis[5] = {
            {&B.lbl_avg_fps,    v_avg, "FPS",     0xFD8AB4u},
            {&B.lbl_low1,       v_l1,  "FPS",     0x4CDA98u},
            {&B.lbl_low01,      v_l01, "FPS",     0xF5C758u},
            {&B.lbl_frame_time, v_ms,  "AVERAGE", 0x67D8EFu},
            {&B.lbl_min_max,    v_mm,  "FPS",     0xC49BFFu},
        };
        for (int i = 0; i < 5; ++i) {
            float kx = mx + i * (kpi_w + kpi_gap);
            brush_->SetColor(col_f(24, 24, 38, 0.88f * ea));
            rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(kx, kpi_y, kx + kpi_w, kpi_y + kpi_h), 5.0f, 5.0f), brush_);
            brush_->SetColor(col_hex(kpis[i].col, 0.96f * ea));
            rt_->FillRectangle(D2D1::RectF(kx, kpi_y, kx + kpi_w, kpi_y + 4.0f * u), brush_);
            brush_->SetColor(col_f(255, 255, 255, 0.10f * ea));
            rt_->DrawRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(kx, kpi_y, kx + kpi_w, kpi_y + kpi_h), 5.0f, 5.0f), brush_, 1.0f);

            draw_text_cond(to_upper_w(*kpis[i].lbl), kx + 18.0f * u, kpi_y + 16.0f * u, 14.5f * u,
                           DWRITE_FONT_WEIGHT_BOLD, col_f(214, 214, 226, 0.90f * ea), kpi_w - 36.0f * u, DWRITE_TEXT_ALIGNMENT_LEADING);
            draw_text_cond(utf8_to_w(kpis[i].val), kx + 18.0f * u, kpi_y + 46.0f * u, (i == 0 ? 44.0f : 38.0f) * u,
                           DWRITE_FONT_WEIGHT_BOLD, col_f(249, 249, 249, ea), kpi_w - 36.0f * u, DWRITE_TEXT_ALIGNMENT_LEADING);
            draw_text_cond(utf8_to_w(kpis[i].unit), kx + kpi_w - 18.0f * u, kpi_y + kpi_h - 28.0f * u, 13.0f * u,
                           DWRITE_FONT_WEIGHT_BOLD, col_hex(kpis[i].col, 0.92f * ea), 100.0f * u, DWRITE_TEXT_ALIGNMENT_TRAILING);
        }

        // 4. Visual 4-Scene Standardized Horizontal Bar Chart
        const float chart_y = kpi_y + kpi_h + 24.0f * u;
        const float chart_h = 468.0f * u;
        brush_->SetColor(col_f(24, 24, 38, 0.88f * ea));
        rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(mx, chart_y, mx + cw, chart_y + chart_h), 5.0f, 5.0f), brush_);
        brush_->SetColor(col_f(255, 255, 255, 0.10f * ea));
        rt_->DrawRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(mx, chart_y, mx + cw, chart_y + chart_h), 5.0f, 5.0f), brush_, 1.0f);

        const float pad = 26.0f * u;
        draw_text_cond(to_upper_w(B.lbl_per_scene), mx + pad, chart_y + 18.0f * u, 21.0f * u, DWRITE_FONT_WEIGHT_BOLD,
                       col_f(249, 249, 249, ea), 460.0f * u, DWRITE_TEXT_ALIGNMENT_LEADING);

        // Legend on top-right of chart card
        float leg_x = mx + cw - pad;
        draw_text_cond(to_upper_w(B.lbl_low1), leg_x, chart_y + 21.0f * u, 14.0f * u, DWRITE_FONT_WEIGHT_BOLD,
                       col_f(216, 218, 228, 0.92f * ea), 120.0f * u, DWRITE_TEXT_ALIGNMENT_TRAILING);
        float l1w = measure_text(to_upper_w(B.lbl_low1), cond_family_, 14.0f * u, DWRITE_FONT_WEIGHT_BOLD, DWRITE_FONT_STRETCH_CONDENSED);
        brush_->SetColor(col_f(76, 218, 152, ea));
        rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(leg_x - l1w - 26.0f * u, chart_y + 25.0f * u, leg_x - l1w - 8.0f * u, chart_y + 35.0f * u), 2.0f, 2.0f), brush_);

        float avg_rx = leg_x - l1w - 46.0f * u;
        draw_text_cond(to_upper_w(B.lbl_avg_fps), avg_rx, chart_y + 21.0f * u, 14.0f * u, DWRITE_FONT_WEIGHT_BOLD,
                       col_f(216, 218, 228, 0.92f * ea), 140.0f * u, DWRITE_TEXT_ALIGNMENT_TRAILING);
        float avw = measure_text(to_upper_w(B.lbl_avg_fps), cond_family_, 14.0f * u, DWRITE_FONT_WEIGHT_BOLD, DWRITE_FONT_STRETCH_CONDENSED);
        brush_->SetColor(col_f(253, 138, 180, ea));
        rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(avg_rx - avw - 26.0f * u, chart_y + 25.0f * u, avg_rx - avw - 8.0f * u, chart_y + 35.0f * u), 2.0f, 2.0f), brush_);

        // Compute clean scale ceiling (multiple of 30 >= max FPS)
        float max_v = std::max(60.0f, B.avg_fps);
        for (const auto& ps : B.passes) max_v = std::max(max_v, ps.avg_fps);
        float scale_max = std::ceil(max_v / 30.0f) * 30.0f;
        if (scale_max < 60.0f) scale_max = 60.0f;

        const float name_w  = std::min(400.0f * u, cw * 0.27f);
        const float stat_w  = 255.0f * u;
        const float bar_x0  = mx + pad + name_w + 16.0f * u;
        const float bar_w   = std::max(220.0f * u, cw - pad * 2.0f - name_w - stat_w - 32.0f * u);
        const float rows_y0 = chart_y + 66.0f * u;
        const float row_h   = 92.0f * u;

        // Vertical gridlines (0, 25%, 50%, 75%, 100%)
        for (int g = 0; g <= 4; ++g) {
            float frac = static_cast<float>(g) * 0.25f;
            float gx = bar_x0 + bar_w * frac;
            brush_->SetColor(col_f(255, 255, 255, g == 0 ? 0.22f * ea : 0.08f * ea));
            rt_->DrawLine(D2D1::Point2F(gx, rows_y0 - 6.0f * u), D2D1::Point2F(gx, rows_y0 + row_h * 4.0f - 10.0f * u), brush_, 1.0f);
            char glbl[24];
            std::snprintf(glbl, sizeof(glbl), "%.0f", scale_max * frac);
            draw_text_cond(utf8_to_w(glbl), gx, rows_y0 + row_h * 4.0f - 4.0f * u, 13.0f * u, DWRITE_FONT_WEIGHT_BOLD,
                           col_f(180, 180, 196, 0.78f * ea), 46.0f * u, DWRITE_TEXT_ALIGNMENT_CENTER);
        }

        // Draw each of the 4 standardized scenes
        for (size_t i = 0; i < std::min<size_t>(4, B.passes.size()); ++i) {
            const auto& ps = B.passes[i];
            float py = rows_y0 + static_cast<float>(i) * row_h;

            if (i > 0) {
                brush_->SetColor(col_f(255, 255, 255, 0.07f * ea));
                rt_->FillRectangle(D2D1::RectF(mx + pad, py - 8.0f * u, mx + cw - pad, py - 7.0f * u), brush_);
            }
            char snum[80];
            std::snprintf(snum, sizeof(snum), "0%zu  %s", i + 1, ps.name.c_str());
            draw_text_cond(to_upper_w(snum), mx + pad, py + 12.0f * u, 18.5f * u, DWRITE_FONT_WEIGHT_BOLD,
                           col_f(249, 249, 249, ea), name_w, DWRITE_TEXT_ALIGNMENT_LEADING);
            if (!ps.subtitle.empty()) {
                draw_text_body(utf8_to_w(ps.subtitle), mx + pad, py + 40.0f * u, 14.0f * u, DWRITE_FONT_WEIGHT_REGULAR,
                               col_f(192, 190, 206, 0.85f * ea), name_w, DWRITE_TEXT_ALIGNMENT_LEADING);
            }

            // Dual horizontal bars (Average FPS + 1% Low)
            float avg_bw = bar_w * std::clamp(ps.avg_fps / scale_max, 0.0f, 1.0f);
            float l1_bw  = bar_w * std::clamp(ps.low1_fps / scale_max, 0.0f, 1.0f);
            // Track backgrounds
            brush_->SetColor(col_f(255, 255, 255, 0.08f * ea));
            rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(bar_x0, py + 14.0f * u, bar_x0 + bar_w, py + 36.0f * u), 3.0f, 3.0f), brush_);
            rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(bar_x0, py + 44.0f * u, bar_x0 + bar_w, py + 60.0f * u), 3.0f, 3.0f), brush_);
            if (avg_bw > 2.0f) {
                brush_->SetColor(col_f(253, 138, 180, 0.96f * ea));
                rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(bar_x0, py + 14.0f * u, bar_x0 + avg_bw, py + 36.0f * u), 3.0f, 3.0f), brush_);
            }
            if (l1_bw > 2.0f) {
                brush_->SetColor(col_f(76, 218, 152, 0.94f * ea));
                rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(bar_x0, py + 44.0f * u, bar_x0 + l1_bw, py + 60.0f * u), 3.0f, 3.0f), brush_);
            }

            // Right-aligned metrics for this scene
            char s_top[64], s_bot[64];
            std::snprintf(s_top, sizeof(s_top), "%.1f FPS", ps.avg_fps);
            std::snprintf(s_bot, sizeof(s_bot), "1%%  %.1f FPS   ·   %.2f ms", ps.low1_fps, ps.avg_ms);
            draw_text_cond(utf8_to_w(s_top), mx + cw - pad, py + 12.0f * u, 22.0f * u, DWRITE_FONT_WEIGHT_BOLD,
                           col_f(249, 249, 249, ea), stat_w, DWRITE_TEXT_ALIGNMENT_TRAILING);
            draw_text_cond(utf8_to_w(s_bot), mx + cw - pad, py + 42.0f * u, 14.5f * u, DWRITE_FONT_WEIGHT_BOLD,
                           col_f(198, 200, 214, 0.88f * ea), stat_w, DWRITE_TEXT_ALIGNMENT_TRAILING);
        }

        // 5. Bottom Hardware & Graphics Profile Strip
        const float foot_y = chart_y + chart_h + 22.0f * u;
        const float foot_h = std::max(118.0f * u, L.sh - (B.for_export ? 44.0f : 94.0f) * u - foot_y);
        brush_->SetColor(col_f(24, 24, 38, 0.88f * ea));
        rt_->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(mx, foot_y, mx + cw, foot_y + foot_h), 5.0f, 5.0f), brush_);
        brush_->SetColor(col_f(255, 255, 255, 0.10f * ea));
        rt_->DrawRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(mx, foot_y, mx + cw, foot_y + foot_h), 5.0f, 5.0f), brush_, 1.0f);

        draw_text_cond(to_upper_w(B.lbl_profile), mx + pad, foot_y + 16.0f * u, 15.0f * u, DWRITE_FONT_WEIGHT_BOLD,
                       col_f(253, 138, 180, 0.96f * ea), cw * 0.65f, DWRITE_TEXT_ALIGNMENT_LEADING);
        std::string prof_body = B.settings_brief;
        if (prof_body.empty()) prof_body = B.resolution;
        draw_text_body(utf8_to_w(prof_body), mx + pad, foot_y + 44.0f * u, 18.0f * u, DWRITE_FONT_WEIGHT_REGULAR,
                       col_f(245, 245, 250, 0.95f * ea), cw - pad * 2.0f - 280.0f * u, DWRITE_TEXT_ALIGNMENT_LEADING);

        char frames_buf[96];
        std::snprintf(frames_buf, sizeof(frames_buf), "%d FRAMES  ·  %.1fs  ·  VICEPLUS", B.total_frames, B.duration_s);
        draw_text_cond(utf8_to_w(frames_buf), mx + cw - pad, foot_y + 46.0f * u, 16.0f * u, DWRITE_FONT_WEIGHT_BOLD,
                       col_f(204, 206, 220, 0.86f * ea), 320.0f * u, DWRITE_TEXT_ALIGNMENT_TRAILING);
    }

    // Authentic 1:1 GTA VI button hints (`ui_kit_look.luau` Look.hints @ REF_H = 1041):
    //   * `right = sw - 39*k`, `button = 30*k` (`26px` white disc in `2px` dark ring), `cap = 17*k`,
    //     `word_gap = 10.5*k`, `pair_gap = 17*k`, `outline = 1.5*k`!
    //   * Xbox: REAL tightly-cropped `scaleform_platform_xbsx.rpf` (`input_icons.gfx`) sprites scaled 1:1 to `30*k`!
    //   * DualSense: exact `30*k` Rockstar white disc in `2*k` dark ring with crisp dark PS symbol (1:1 proportion & texture harmony)!
    //   * KBM: exact `26*k`..`30*k` GTA VI white rounded keycap in `2*k` dark ring with bold condensed dark glyph!
    void draw_hints(const UiLayout& L, const std::vector<UiHint>& hints, const std::string& input_mode, float ea) {
        const float k = L.sh / 1041.0f;
        float hx = L.hints_right;
        const float btn_d = 30.0f * k;
        const float mid_y = 999.5f * k; // Look.hints.button_top (985) + 15 = 1000 @ REF_H=1041
        const float cap_top = 991.0f * k;
        const float hpx = 23.0f * k;    // cap height = 17*k in Arial Nova Cond Bold
        const float word_gap = 10.5f * k;
        const float pair_gap = 17.0f * k;
        const bool is_ps = (input_mode == "ps");
        const bool is_xb = (input_mode == "xbox");

        for (int i = static_cast<int>(hints.size()) - 1; i >= 0; --i) {
            const auto& h = hints[i];
            float ha = h.disabled ? (0.45f * ea) : ea;
            D2D1_COLOR_F fg = h.disabled ? col_f(103, 103, 103, ea) : col_f(249, 249, 249, ea);

            float icon_cx = hx - btn_d * 0.5f;
            float icon_w = btn_d;
            if (is_xb) {
                std::string icon_key = (h.action == "back") ? "btn_b"
                    : ((h.action == "alt" || h.action == "restore" || h.action == "hold_bench") ? "btn_x"
                    : ((h.action == "extra" || h.action == "search") ? "btn_y" : "btn_a"));
                float drawn_w = btn_d, drawn_h = btn_d;
                if (draw_native_xbox_icon(icon_key, hx - btn_d * 0.5f, mid_y, btn_d, ha, &drawn_w, &drawn_h, false)) {
                    icon_cx = hx - drawn_w * 0.5f;
                    icon_w = drawn_w;
                    hx -= drawn_w + word_gap;
                } else {
                    const float r_out = btn_d * 0.5f;
                    const float ring = 2.0f * k;
                    const float cx = hx - r_out;
                    brush_->SetColor(col_f(28, 28, 33, 0.96f * ha));
                    rt_->FillEllipse(D2D1::Ellipse(D2D1::Point2F(cx, mid_y), r_out, r_out), brush_);
                    brush_->SetColor(h.disabled ? col_f(103, 103, 103, ea) : col_f(249, 249, 249, ha));
                    rt_->FillEllipse(D2D1::Ellipse(D2D1::Point2F(cx, mid_y), r_out - ring, r_out - ring), brush_);
                    std::wstring sym = (h.action == "back") ? L"B"
                        : ((h.action == "alt" || h.action == "restore" || h.action == "hold_bench") ? L"X"
                        : ((h.action == "extra" || h.action == "search") ? L"Y" : L"A"));
                    float spx = 18.0f * k;
                    draw_text_cond(sym, cx, mid_y - spx * 0.60f, spx, DWRITE_FONT_WEIGHT_BOLD, col_f(28, 28, 33, ha), btn_d, DWRITE_TEXT_ALIGNMENT_CENTER);
                    icon_cx = cx;
                    icon_w = btn_d;
                    hx -= btn_d + word_gap;
                }
            } else if (is_ps) {
                // Exact 1:1 `30*k` white disc in `2*k` dark ring matching GTA VI's native button icon proportions & texture
                const float r_out = btn_d * 0.5f;
                const float ring = 2.0f * k;
                const float cx = hx - r_out;
                brush_->SetColor(col_f(28, 28, 33, 0.96f * ha));
                rt_->FillEllipse(D2D1::Ellipse(D2D1::Point2F(cx, mid_y), r_out, r_out), brush_);
                brush_->SetColor(h.disabled ? col_f(103, 103, 103, ea) : col_f(249, 249, 249, ha));
                rt_->FillEllipse(D2D1::Ellipse(D2D1::Point2F(cx, mid_y), r_out - ring, r_out - ring), brush_);
                const float r = btn_d * 0.24f;
                const float sw_st = 2.2f * k;
                brush_->SetColor(col_f(28, 28, 33, ha));
                if (h.action == "back") { // Circle
                    rt_->DrawEllipse(D2D1::Ellipse(D2D1::Point2F(cx, mid_y), r, r), brush_, sw_st);
                } else if (h.action == "alt" || h.action == "restore" || h.action == "hold_bench") { // Square
                    rt_->DrawRectangle(D2D1::RectF(cx - r * 0.88f, mid_y - r * 0.88f, cx + r * 0.88f, mid_y + r * 0.88f), brush_, sw_st);
                } else if (h.action == "extra" || h.action == "search") { // Triangle
                    rt_->DrawLine(D2D1::Point2F(cx, mid_y - r), D2D1::Point2F(cx + r, mid_y + r * 0.85f), brush_, sw_st);
                    rt_->DrawLine(D2D1::Point2F(cx + r, mid_y + r * 0.85f), D2D1::Point2F(cx - r, mid_y + r * 0.85f), brush_, sw_st);
                    rt_->DrawLine(D2D1::Point2F(cx - r, mid_y + r * 0.85f), D2D1::Point2F(cx, mid_y - r), brush_, sw_st);
                } else { // Cross
                    rt_->DrawLine(D2D1::Point2F(cx - r * 0.85f, mid_y - r * 0.85f), D2D1::Point2F(cx + r * 0.85f, mid_y + r * 0.85f), brush_, sw_st);
                    rt_->DrawLine(D2D1::Point2F(cx + r * 0.85f, mid_y - r * 0.85f), D2D1::Point2F(cx - r * 0.85f, mid_y + r * 0.85f), brush_, sw_st);
                }
                icon_cx = cx;
                icon_w = btn_d;
                hx -= btn_d + word_gap;
            } else {
                std::wstring sym = !h.key_override.empty() ? to_upper_w(h.key_override)
                    : ((h.action == "back") ? L"ESC"
                    : ((h.action == "alt") ? L"T"
                    : ((h.action == "extra") ? L"F"
                    : ((h.action == "search") ? L"/"
                    : ((h.action == "restore" || h.action == "hold_bench") ? L"R" : L"ENTER")))));
                const float sh_k = 28.0f * k;
                float sw_k = std::max(btn_d, measure_text(sym, cond_family_, 14.5f * k, DWRITE_FONT_WEIGHT_BOLD, DWRITE_FONT_STRETCH_CONDENSED) + 15.0f * k);
                draw_key_pill(hx - sw_k, mid_y - sh_k * 0.5f, sw_k, sh_k, sym, k, ha);
                icon_cx = hx - sw_k * 0.5f;
                icon_w = sw_k;
                hx -= sw_k + word_gap;
            }

            // UI-09: Hold-Key progress indicator — rounded-rectangle perimeter for KBM keycaps (zero corner clipping!),
            // circular arc around circular Xbox/DualSense discs!
            if (h.hold_frac > 0.005f) {
                const float frac = std::clamp(h.hold_frac, 0.01f, 1.0f);
                if (!is_xb && !is_ps) {
                    const float pad = 3.5f * k;
                    const float rx0 = icon_cx - icon_w * 0.5f - pad;
                    const float ry0 = mid_y - 14.0f * k - pad;
                    const float rw  = icon_w + pad * 2.0f;
                    const float rh  = 28.0f * k + pad * 2.0f;
                    // Subtle dark track behind fill
                    brush_->SetColor(col_f(253, 138, 180, 0.24f * ea));
                    rt_->DrawRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(rx0, ry0, rx0 + rw, ry0 + rh), 5.0f * k, 5.0f * k), brush_, 2.4f * k);
                    // Progress bar sweep along top/right/bottom/left perimeter without overlapping keycap corners
                    float perim = 2.0f * (rw + rh);
                    float rem = perim * frac;
                    ID2D1PathGeometry* hrect = nullptr;
                    if (SUCCEEDED(d2d_->CreatePathGeometry(&hrect)) && hrect) {
                        ID2D1GeometrySink* s = nullptr;
                        if (SUCCEEDED(hrect->Open(&s)) && s) {
                            s->BeginFigure(D2D1::Point2F(rx0, ry0), D2D1_FIGURE_BEGIN_HOLLOW);
                            float seg = std::min(rem, rw);
                            s->AddLine(D2D1::Point2F(rx0 + seg, ry0)); rem -= seg;
                            if (rem > 0.0f) { seg = std::min(rem, rh); s->AddLine(D2D1::Point2F(rx0 + rw, ry0 + seg)); rem -= seg; }
                            if (rem > 0.0f) { seg = std::min(rem, rw); s->AddLine(D2D1::Point2F(rx0 + rw - seg, ry0 + rh)); rem -= seg; }
                            if (rem > 0.0f) { seg = std::min(rem, rh); s->AddLine(D2D1::Point2F(rx0, ry0 + rh - seg)); }
                            s->EndFigure(D2D1_FIGURE_END_OPEN);
                            s->Close();
                            s->Release();
                        }
                        brush_->SetColor(col_f(253, 138, 180, ea));
                        rt_->DrawGeometry(hrect, brush_, 2.8f * k);
                        hrect->Release();
                    }
                } else {
                    const float hr_rad = std::max(icon_w, btn_d) * 0.5f + 4.5f * k;
                    ID2D1PathGeometry* harc = nullptr;
                    if (SUCCEEDED(d2d_->CreatePathGeometry(&harc)) && harc) {
                        ID2D1GeometrySink* s = nullptr;
                        if (SUCCEEDED(harc->Open(&s)) && s) {
                            float sweep = std::clamp(frac, 0.01f, 0.999f) * 6.2831853f;
                            float a0 = -1.5707963f;
                            float a1 = a0 + sweep;
                            s->BeginFigure(D2D1::Point2F(icon_cx + hr_rad * std::cos(a0), mid_y + hr_rad * std::sin(a0)), D2D1_FIGURE_BEGIN_HOLLOW);
                            s->AddArc(D2D1::ArcSegment(
                                D2D1::Point2F(icon_cx + hr_rad * std::cos(a1), mid_y + hr_rad * std::sin(a1)),
                                D2D1::SizeF(hr_rad, hr_rad), 0.0f, D2D1_SWEEP_DIRECTION_CLOCKWISE,
                                (sweep > 3.1415926f) ? D2D1_ARC_SIZE_LARGE : D2D1_ARC_SIZE_SMALL));
                            s->EndFigure(D2D1_FIGURE_END_OPEN);
                            s->Close();
                            s->Release();
                        }
                        brush_->SetColor(col_f(253, 138, 180, ea));
                        rt_->DrawGeometry(harc, brush_, 3.0f * k);
                        harc->Release();
                    }
                }
            }

            std::wstring word = to_upper_w(h.label);
            float ww = measure_text(word, cond_family_, hpx, DWRITE_FONT_WEIGHT_BOLD, DWRITE_FONT_STRETCH_CONDENSED);
            draw_text_outlined_cond(word, hx, cap_top - 3.5f * k, hpx, fg, ww + 12.0f * k, DWRITE_TEXT_ALIGNMENT_TRAILING);
            hx -= ww + pair_gap;
        }
    }

    // Crisp anti-aliased Direct2D arrow cursor
    void draw_vector_cursor(float x, float y, float u) {
        ID2D1PathGeometry* geo = nullptr;
        if (FAILED(d2d_->CreatePathGeometry(&geo)) || !geo) return;
        ID2D1GeometrySink* sink = nullptr;
        if (SUCCEEDED(geo->Open(&sink)) && sink) {
            sink->BeginFigure(D2D1::Point2F(x, y), D2D1_FIGURE_BEGIN_FILLED);
            sink->AddLine(D2D1::Point2F(x, y + 19.0f * u));
            sink->AddLine(D2D1::Point2F(x + 5.2f * u, y + 14.5f * u));
            sink->AddLine(D2D1::Point2F(x + 9.0f * u, y + 22.0f * u));
            sink->AddLine(D2D1::Point2F(x + 12.0f * u, y + 20.5f * u));
            sink->AddLine(D2D1::Point2F(x + 8.2f * u, y + 13.2f * u));
            sink->AddLine(D2D1::Point2F(x + 14.0f * u, y + 13.0f * u));
            sink->EndFigure(D2D1_FIGURE_END_CLOSED);
            sink->Close();
            sink->Release();
        }
        brush_->SetColor(col_f(14, 14, 22, 0.92f));
        rt_->DrawGeometry(geo, brush_, 2.4f * u);
        brush_->SetColor(col_f(249, 249, 249, 1.0f));
        rt_->FillGeometry(geo, brush_);
        geo->Release();
    }

    bool copy_unpremultiplied_rgba(uint32_t w, uint32_t h, std::vector<uint8_t>& out) {
        WICRect rc{0, 0, static_cast<INT>(w), static_cast<INT>(h)};
        IWICBitmapLock* lock = nullptr;
        if (FAILED(target_wic_->Lock(&rc, WICBitmapLockRead, &lock)) || !lock) return false;
        UINT stride = 0, buf_sz = 0;
        BYTE* src_base = nullptr;
        bool ok = false;
        if (SUCCEEDED(lock->GetStride(&stride)) && SUCCEEDED(lock->GetDataPointer(&buf_sz, &src_base)) && src_base) {
            out.resize(static_cast<size_t>(w) * h * 4u);
            for (uint32_t y = 0; y < h; ++y) {
                const uint8_t* s = src_base + static_cast<size_t>(y) * stride;
                uint8_t* d = out.data() + static_cast<size_t>(y) * w * 4u;
                for (uint32_t x = 0; x < w; ++x) {
                    const uint8_t bp = s[0], gp = s[1], rp = s[2], a = s[3];
                    if (a == 0u) {
                        d[0] = d[1] = d[2] = d[3] = 0u;
                    } else if (a == 255u) {
                        d[0] = rp; d[1] = gp; d[2] = bp; d[3] = 255u;
                    } else {
                        uint32_t half = a >> 1;
                        d[0] = static_cast<uint8_t>(std::min<uint32_t>(255u, (rp * 255u + half) / a));
                        d[1] = static_cast<uint8_t>(std::min<uint32_t>(255u, (gp * 255u + half) / a));
                        d[2] = static_cast<uint8_t>(std::min<uint32_t>(255u, (bp * 255u + half) / a));
                        d[3] = a;
                    }
                    s += 4;
                    d += 4;
                }
            }
            ok = true;
        }
        lock->Release();
        return ok;
    }
};

} // namespace gta6ui
