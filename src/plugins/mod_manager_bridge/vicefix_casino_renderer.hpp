#pragma once
// ViceFix 60 FPS Transparent Diegetic Direct2D Casino & Heist Renderer
// (`vicefix_casino_renderer.hpp`)
//
// Renders crisp, anti-aliased, 1:1 Rockstar / RDR2-grade diegetic table UI directly over
// GTA VI's live 3D casino table camera (transparent alpha=0 center so real seated NPCs,
// billionaires, dealers, felt tables, and Vice City Casino architecture shine behind the UI!).
//
// Supports all 8 interactive modes with Mouse + Keyboard + Xbox / DualSense input:
//   * RDR2-Grade No-Limit Texas Hold'em Poker (hole-card peek, live hand strength, tells, all-in slider)
//   * Blackjack (Hit, Stand, Double, Split, Insurance)
//   * European & American Roulette (animated 37-pocket wheel + bouncing ball + clickable felt board)
//   * 3-Theme Luxury Slot Machines (animated reels + Progressive Vice Jackpot ticker)
//   * Vice City Craps (animated dual dice + ON/OFF Point puck + full felt zones)
//   * Punto Banco Baccarat (Player/Banker squeeze + Bead Road scoreboard)
//   * Wagered 8-Ball Pool (16 shaded balls, ghost-ball aim line, animated cue pullback, Shark AI)
//   * Tactile Safe-Crack Brass Dial & Security Alarm / Armored Vault Signal Bypass

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <d2d1.h>
#include <dwrite.h>
#include <wincodec.h>
#include <xinput.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

#include "vise.h"
#include "vicefix_poker_engine.hpp"
#include "vicefix_casino_games.hpp"

namespace vicefix_casino {

enum class ActiveGame : int {
    None = 0,
    Poker,
    Blackjack,
    Roulette,
    Slots,
    Craps,
    Baccarat,
    Pool,
    HeistMini
};

struct HitBtn {
    float x0 = 0, y0 = 0, x1 = 0, y1 = 0;
    std::string id;
    bool hit(float mx, float my) const { return mx >= x0 && mx <= x1 && my >= y0 && my <= y1; }
};

struct CasinoSessionResult {
    bool dirty = false;
    std::string game;
    std::string table_id;
    int64_t chip_delta = 0;
    int64_t jackpot_pool = 1250000;
    bool hit_jackpot = false;
    bool poker_billionaire_win = false;
    bool pool_won = false;
    bool heist_success = false;
    bool heist_alarm = false;
    std::string heist_target;
    bool session_closed = false;
};

struct CasinoUiController {
    ActiveGame active = ActiveGame::None;
    PokerEngine poker{};
    BlackjackEngine bj{};
    RouletteEngine roulette{};
    SlotsEngine slots{};
    CrapsEngine craps{};
    BaccaratEngine baccarat{};
    PoolEngine pool{};
    HeistMiniEngine heist{};

    // Outbound events polled by mod_manager_bridge.cpp -> forwarded to Luau via VISE events
    std::vector<PokerEventOut> pending_npc_events;
    CasinoSessionResult pending_result{};

    // Direct2D / WIC offscreen resources (lazy-initialized)
    ID2D1Factory* d2d = nullptr;
    IDWriteFactory* dw = nullptr;
    IWICImagingFactory* wic = nullptr;
    IWICBitmap* bmp = nullptr;
    ID2D1RenderTarget* rt = nullptr;
    IDWriteTextFormat* tf_title = nullptr;
    IDWriteTextFormat* tf_bold = nullptr;
    IDWriteTextFormat* tf_reg = nullptr;
    IDWriteTextFormat* tf_small = nullptr;
    IDWriteTextFormat* tf_card = nullptr;
    IDWriteTextFormat* tf_big = nullptr;
    uint32_t rt_w = 0, rt_h = 0;
    std::vector<uint8_t> rgba_buf;

    // VISE DX12 overlay tile canvases (2 or 3 tiles <= 1024x1024 each)
    uint32_t tiles[3] = {0, 0, 0};
    uint32_t tile_w = 0, tile_h = 0;

    // Input edge tracking & clickable hit buttons
    typedef DWORD(WINAPI* pfn_XInputGetState)(DWORD, XINPUT_STATE*);
    pfn_XInputGetState xinput_fn = nullptr;
    std::vector<HitBtn> hit_btns;
    bool prev_lmb = false;
    bool prev_k[256]{};
    uint16_t prev_pad = 0;
    uint64_t last_tick_ms = 0;
    uint64_t opened_ms = 0;
    float finish_auto_close = 0.0f;
    float cursor_x = 960.0f, cursor_y = 540.0f;

    void mark_opened() {
        opened_ms = GetTickCount64();
        last_tick_ms = opened_ms;
        finish_auto_close = 0.0f;
        prev_lmb = true;
        std::memset(prev_k, 1, sizeof(prev_k));
        prev_pad = 0xFFFFu;
    }

    void shutdown() {
        active = ActiveGame::None;
        if (rt) { rt->Release(); rt = nullptr; }
        if (bmp) { bmp->Release(); bmp = nullptr; }
        if (tf_title) { tf_title->Release(); tf_title = nullptr; }
        if (tf_bold)  { tf_bold->Release();  tf_bold = nullptr; }
        if (tf_reg)   { tf_reg->Release();   tf_reg = nullptr; }
        if (tf_small) { tf_small->Release(); tf_small = nullptr; }
        if (tf_card)  { tf_card->Release();  tf_card = nullptr; }
        if (tf_big)   { tf_big->Release();   tf_big = nullptr; }
        if (wic) { wic->Release(); wic = nullptr; }
        if (dw)  { dw->Release();  dw = nullptr; }
        if (d2d) { d2d->Release(); d2d = nullptr; }
        rt_w = rt_h = 0;
        tiles[0] = tiles[1] = tiles[2] = 0;
        tile_w = tile_h = 0;
    }

    static std::wstring to_w(const std::string& s) {
        if (s.empty()) return L"";
        int n = MultiByteToWideChar(CP_UTF8, 0, s.c_str(), static_cast<int>(s.size()), nullptr, 0);
        std::wstring out(n > 0 ? n : 0, L'\0');
        if (n > 0) MultiByteToWideChar(CP_UTF8, 0, s.c_str(), static_cast<int>(s.size()), &out[0], n);
        return out;
    }

    static D2D1_COLOR_F col(uint32_t rgb, float a = 1.0f) {
        return D2D1::ColorF(((rgb >> 16) & 0xFF) / 255.0f, ((rgb >> 8) & 0xFF) / 255.0f, (rgb & 0xFF) / 255.0f, a);
    }

    bool ensure_d2d(uint32_t w, uint32_t h) {
        if (!d2d) {
            CoInitializeEx(nullptr, COINIT_MULTITHREADED);
            if (FAILED(D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, &d2d))) return false;
            if (FAILED(DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED, __uuidof(IDWriteFactory), reinterpret_cast<IUnknown**>(&dw)))) return false;
            if (FAILED(CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&wic)))) return false;
        }
        if (rt && rt_w == w && rt_h == h) return true;
        if (rt) { rt->Release(); rt = nullptr; }
        if (bmp) { bmp->Release(); bmp = nullptr; }
        if (tf_title) { tf_title->Release(); tf_title = nullptr; }
        if (tf_bold)  { tf_bold->Release();  tf_bold = nullptr; }
        if (tf_reg)   { tf_reg->Release();   tf_reg = nullptr; }
        if (tf_small) { tf_small->Release(); tf_small = nullptr; }
        if (tf_card)  { tf_card->Release();  tf_card = nullptr; }
        if (tf_big)   { tf_big->Release();   tf_big = nullptr; }

        if (FAILED(wic->CreateBitmap(w, h, GUID_WICPixelFormat32bppPBGRA, WICBitmapCacheOnLoad, &bmp))) return false;
        D2D1_RENDER_TARGET_PROPERTIES props = D2D1::RenderTargetProperties(
            D2D1_RENDER_TARGET_TYPE_SOFTWARE,
            D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED));
        if (FAILED(d2d->CreateWicBitmapRenderTarget(bmp, props, &rt))) return false;
        rt->SetTextAntialiasMode(D2D1_TEXT_ANTIALIAS_MODE_GRAYSCALE);

        float u = static_cast<float>(h) / 1080.0f;
        auto mk = [&](float sz, DWRITE_FONT_WEIGHT wt, IDWriteTextFormat** out, bool center = false) {
            dw->CreateTextFormat(L"Bahnschrift", nullptr, wt, DWRITE_FONT_STYLE_NORMAL,
                                 DWRITE_FONT_STRETCH_CONDENSED, std::max(10.0f, sz * u), L"en-us", out);
            if (*out) {
                (*out)->SetParagraphAlignment(DWRITE_PARAGRAPH_ALIGNMENT_CENTER);
                (*out)->SetTextAlignment(center ? DWRITE_TEXT_ALIGNMENT_CENTER : DWRITE_TEXT_ALIGNMENT_LEADING);
            }
        };
        mk(28.0f, DWRITE_FONT_WEIGHT_BOLD, &tf_title, false);
        mk(20.0f, DWRITE_FONT_WEIGHT_BOLD, &tf_bold, true);
        mk(17.0f, DWRITE_FONT_WEIGHT_REGULAR, &tf_reg, false);
        mk(13.5f, DWRITE_FONT_WEIGHT_SEMI_BOLD, &tf_small, true);
        mk(22.0f, DWRITE_FONT_WEIGHT_BOLD, &tf_card, true);
        mk(34.0f, DWRITE_FONT_WEIGHT_BOLD, &tf_big, true);
        rt_w = w; rt_h = h;
        rgba_buf.resize(static_cast<size_t>(w) * h * 4u);
        return true;
    }

    void fill_round(float x, float y, float w, float h, float r, uint32_t rgb, float a) {
        ID2D1SolidColorBrush* br = nullptr;
        if (SUCCEEDED(rt->CreateSolidColorBrush(col(rgb, a), &br))) {
            rt->FillRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(x, y, x + w, y + h), r, r), br);
            br->Release();
        }
    }

    void stroke_round(float x, float y, float w, float h, float r, uint32_t rgb, float a, float sw = 1.5f) {
        ID2D1SolidColorBrush* br = nullptr;
        if (SUCCEEDED(rt->CreateSolidColorBrush(col(rgb, a), &br))) {
            rt->DrawRoundedRectangle(D2D1::RoundedRect(D2D1::RectF(x, y, x + w, y + h), r, r), br, sw);
            br->Release();
        }
    }

    void draw_text(const std::string& s, IDWriteTextFormat* tf, float x, float y, float w, float h, uint32_t rgb, float a = 1.0f) {
        if (!tf || s.empty()) return;
        ID2D1SolidColorBrush* br = nullptr;
        if (SUCCEEDED(rt->CreateSolidColorBrush(col(rgb, a), &br))) {
            std::wstring ws = to_w(s);
            rt->DrawText(ws.c_str(), static_cast<UINT32>(ws.size()), tf, D2D1::RectF(x, y, x + w, y + h), br);
            br->Release();
        }
    }

    // Crisp vector playing card (ivory linen face, red/obsidian suits, gold filigree back!)
    void draw_card(float x, float y, float w, float h, const Card& c, bool face_up, bool highlight = false, float tilt_deg = 0.0f) {
        D2D1::Matrix3x2F old_m;
        rt->GetTransform(&old_m);
        if (std::fabs(tilt_deg) > 0.05f) {
            rt->SetTransform(D2D1::Matrix3x2F::Rotation(tilt_deg, D2D1::Point2F(x + w * 0.5f, y + h * 0.5f)) * old_m);
        }
        // Soft drop shadow
        fill_round(x + 3.0f, y + 5.0f, w, h, 7.0f, 0x05040A, 0.55f);
        if (!face_up || !c.valid()) {
            // Luxury obsidian & gold Vice City Casino card back
            fill_round(x, y, w, h, 7.0f, 0x1B142C, 0.98f);
            stroke_round(x, y, w, h, 7.0f, 0xE2B857, 0.95f, 1.8f);
            stroke_round(x + 5.0f, y + 5.0f, w - 10.0f, h - 10.0f, 4.0f, 0xD468A4, 0.72f, 1.2f);
            draw_text("VC", tf_bold, x, y, w, h, 0xE2B857, 0.92f);
        } else {
            // Crisp alabaster ivory card face
            fill_round(x, y, w, h, 7.0f, 0xFBF9F4, 1.0f);
            stroke_round(x, y, w, h, 7.0f, highlight ? 0xF5C84B : 0xC8C2B4, 1.0f, highlight ? 2.8f : 1.3f);
            static constexpr const char* kR[] = {"","","2","3","4","5","6","7","8","9","10","J","Q","K","A"};
            static constexpr const char* kS[] = {"\xE2\x99\xA0", "\xE2\x99\xA5", "\xE2\x99\xA6", "\xE2\x99\xA3"}; // ♠ ♥ ♦ ♣
            bool is_red = (c.suit == 1 || c.suit == 2);
            uint32_t ink = is_red ? 0xC82038 : 0x161420;
            std::string rk = kR[std::clamp(c.rank, 2, 14)];
            std::string su = kS[std::clamp(c.suit, 0, 3)];
            draw_text(rk, tf_bold, x + 4.0f, y + 3.0f, w * 0.45f, h * 0.28f, ink, 1.0f);
            draw_text(su, tf_small, x + 4.0f, y + h * 0.22f, w * 0.40f, h * 0.22f, ink, 0.95f);
            draw_text(su, tf_big, x, y + h * 0.24f, w, h * 0.56f, ink, 0.96f);
        }
        rt->SetTransform(old_m);
    }

    void draw_btn(const std::string& id, const std::string& label, float x, float y, float w, float h,
                  uint32_t bg, uint32_t border, uint32_t text_col, bool enabled = true) {
        bool hov = enabled && (cursor_x >= x && cursor_x <= x + w && cursor_y >= y && cursor_y <= y + h);
        fill_round(x, y, w, h, 6.0f, hov ? 0xF4F2EE : bg, enabled ? (hov ? 0.96f : 0.90f) : 0.42f);
        stroke_round(x, y, w, h, 6.0f, hov ? 0xE2B857 : border, enabled ? 0.95f : 0.35f, hov ? 2.0f : 1.2f);
        draw_text(label, tf_bold, x, y, w, h, hov ? 0x141220 : text_col, enabled ? 1.0f : 0.45f);
        if (enabled) hit_btns.push_back({x, y, x + w, y + h, id});
    }

    // ========================================================================
    // RENDER: RDR2-GRADE NO-LIMIT TEXAS HOLD'EM POKER (Live 3D Table Center!)
    // ========================================================================
    void render_poker(float W, float H, float u) {
        // 1. Top Luxury Header Pill (Table Title, Blinds, Live POT & 5 Community Cards)
        float top_w = std::min(W - 60.0f * u, 920.0f * u);
        float top_x = (W - top_w) * 0.5f;
        float top_y = 22.0f * u;
        fill_round(top_x, top_y, top_w, 152.0f * u, 12.0f * u, 0x100D18, 0.86f);
        stroke_round(top_x, top_y, top_w, 152.0f * u, 12.0f * u, 0xE2B857, 0.72f, 1.5f);

        draw_text(poker.table_label, tf_title, top_x + 22.0f * u, top_y + 10.0f * u, top_w * 0.55f, 34.0f * u, 0xF7F5F0);
        std::string pot_s = "POT  " + PokerEngine::fmt_chips(poker.pot);
        draw_text(pot_s, tf_title, top_x + top_w - 320.0f * u, top_y + 10.0f * u, 298.0f * u, 34.0f * u, 0xF5C84B);

        // 5 Community Cards cleanly centered inside the header showcase
        float cw = 68.0f * u, ch = 94.0f * u, cgap = 12.0f * u;
        float bx0 = W * 0.5f - (5.0f * cw + 4.0f * cgap) * 0.5f;
        float by0 = top_y + 48.0f * u;
        for (int i = 0; i < 5; ++i) {
            float cx = bx0 + i * (cw + cgap);
            if (i < static_cast<int>(poker.board.size())) {
                draw_card(cx, by0, cw, ch, poker.board[i], true, poker.phase == PokerPhase::Showdown);
            } else {
                fill_round(cx, by0, cw, ch, 7.0f * u, 0x191526, 0.60f);
                stroke_round(cx, by0, cw, ch, 7.0f * u, 0xE2B857, 0.24f, 1.0f);
            }
        }

        // 2. Compact Rival Seats along Left & Right Edges (keeps live 3D casino table 100% visible!)
        float sw = 248.0f * u, sh = 98.0f * u;
        for (size_t i = 1; i < poker.seats.size(); ++i) {
            const auto& s = poker.seats[i];
            bool left_side = (i <= 2);
            float sx = left_side ? (28.0f * u) : (W - sw - 28.0f * u);
            int slot = left_side ? static_cast<int>(i - 1) : static_cast<int>(i - 3);
            float sy = 210.0f * u + slot * (sh + 16.0f * u);
            bool acting = (poker.acting_idx == static_cast<int>(i));
            uint32_t bcol = s.is_winner ? 0x45E08A : (acting ? 0xF5C84B : (s.folded ? 0x4A4458 : 0x9B7B3A));
            fill_round(sx, sy, sw, sh, 9.0f * u, 0x110E1A, s.folded ? 0.55f : 0.86f);
            stroke_round(sx, sy, sw, sh, 9.0f * u, bcol, acting || s.is_winner ? 1.0f : 0.55f, acting || s.is_winner ? 2.2f : 1.2f);

            std::string hdr = s.name + (poker.dealer_idx == static_cast<int>(i) ? "  [D]" : "");
            draw_text(hdr, tf_reg, sx + 12.0f * u, sy + 6.0f * u, sw - 24.0f * u, 24.0f * u, s.folded ? 0x8A8498 : 0xF8F6F2);
            draw_text(s.title, tf_small, sx + 12.0f * u, sy + 27.0f * u, sw - 24.0f * u, 18.0f * u, 0xB8AECC);
            draw_text(PokerEngine::fmt_chips(s.stack), tf_reg, sx + 12.0f * u, sy + 48.0f * u, sw * 0.55f, 22.0f * u, 0xF5C84B);
            if (!s.last_action.empty()) {
                draw_text(s.last_action, tf_small, sx + sw * 0.52f, sy + 48.0f * u, sw * 0.44f, 22.0f * u, s.all_in ? 0xFF6B9D : 0x7CE8B4);
            }
            // Showdown mini hole cards
            bool show_rival = (poker.phase == PokerPhase::Showdown || poker.phase == PokerPhase::HandEnd) && !s.folded;
            if (s.active && !s.folded) {
                float mw = 34.0f * u, mh = 46.0f * u;
                float mx = left_side ? (sx + sw + 8.0f * u) : (sx - mw * 2.0f - 14.0f * u);
                draw_card(mx, sy + 24.0f * u, mw, mh, s.hole[0], show_rival, s.is_winner);
                draw_card(mx + mw + 4.0f * u, sy + 24.0f * u, mw, mh, s.hole[1], show_rival, s.is_winner);
            }
        }

        // 3. Status & Observable RDR2 Tell Banner just above Bottom Console
        float bot_h = 178.0f * u;
        float bot_y = H - bot_h - 18.0f * u;
        if (!poker.tell_banner.empty()) {
            float tw = 740.0f * u;
            fill_round((W - tw) * 0.5f, bot_y - 68.0f * u, tw, 28.0f * u, 6.0f * u, 0x1A1128, 0.84f);
            stroke_round((W - tw) * 0.5f, bot_y - 68.0f * u, tw, 28.0f * u, 6.0f * u, 0xE65FA8, 0.7f, 1.0f);
            draw_text("TELL  |  " + poker.tell_banner, tf_small, (W - tw) * 0.5f, bot_y - 68.0f * u, tw, 28.0f * u, 0xFAD2E8);
        }
        if (!poker.status_banner.empty()) {
            float bw = 740.0f * u;
            fill_round((W - bw) * 0.5f, bot_y - 36.0f * u, bw, 30.0f * u, 6.0f * u, 0x100D18, 0.88f);
            draw_text(poker.status_banner, tf_bold, (W - bw) * 0.5f, bot_y - 36.0f * u, bw, 30.0f * u, 0xF5C84B);
        }

        // 4. Bottom RDR2 Player Console (Hole Cards w/ Peek Tilt + Live Hand Rank + Raise Slider + Actions)
        float con_w = std::min(W - 60.0f * u, 1140.0f * u);
        float con_x = (W - con_w) * 0.5f;
        fill_round(con_x, bot_y, con_w, bot_h, 12.0f * u, 0x100D18, 0.90f);
        stroke_round(con_x, bot_y, con_w, bot_h, 12.0f * u, 0xE2B857, 0.80f, 1.6f);

        if (!poker.seats.empty()) {
            const auto& p = poker.seats[0];
            bool reveal_hole = poker.peek_cards || poker.is_player_turn() ||
                               poker.phase == PokerPhase::Showdown || poker.phase == PokerPhase::HandEnd;
            float lift = poker.peek_cards ? -16.0f * u : 0.0f;
            float pw = 86.0f * u, ph = 122.0f * u;
            draw_card(con_x + 24.0f * u, bot_y + 24.0f * u + lift, pw, ph, p.hole[0], reveal_hole, p.is_winner, -4.5f);
            draw_card(con_x + 24.0f * u + pw * 0.82f, bot_y + 20.0f * u + lift, pw, ph, p.hole[1], reveal_hole, p.is_winner, 4.5f);

            // Player Stack & Live Hand Strength
            float ix = con_x + 215.0f * u;
            std::string pname = p.name + (poker.dealer_idx == 0 ? "  [DEALER]" : "");
            draw_text(pname, tf_title, ix, bot_y + 14.0f * u, 310.0f * u, 32.0f * u, 0xFFFFFF);
            draw_text("STACK:  " + PokerEngine::fmt_chips(p.stack), tf_reg, ix, bot_y + 48.0f * u, 310.0f * u, 24.0f * u, 0xF5C84B);
            EvalResult live = poker.player_live_eval();
            if (!live.label.empty() && reveal_hole) {
                fill_round(ix, bot_y + 78.0f * u, 290.0f * u, 30.0f * u, 6.0f * u, 0x18382A, 0.92f);
                stroke_round(ix, bot_y + 78.0f * u, 290.0f * u, 30.0f * u, 6.0f * u, 0x45E08A, 0.85f, 1.2f);
                draw_text(live.label, tf_small, ix, bot_y + 78.0f * u, 290.0f * u, 30.0f * u, 0xA8F7CA);
            }
            draw_btn("pk_peek", poker.peek_cards ? "[TAB] HIDE CARDS" : "[TAB] PEEK CARDS",
                     ix, bot_y + 118.0f * u, 165.0f * u, 42.0f * u, 0x1F1A30, 0x9B7B3A, 0xEDEAE4, true);

            // Action & Raise Controls on Right Half
            float rx = con_x + 530.0f * u;
            float rw = con_w - 554.0f * u;
            if (poker.phase == PokerPhase::HandEnd || poker.phase == PokerPhase::Showdown) {
                draw_btn("pk_next", "[ENTER] DEAL NEXT HAND", rx, bot_y + 38.0f * u, rw * 0.58f, 56.0f * u, 0x195E3E, 0x45E08A, 0xFFFFFF, p.stack > 0);
                draw_btn("leave", "[ESC] LEAVE TABLE", rx + rw * 0.62f, bot_y + 38.0f * u, rw * 0.38f, 56.0f * u, 0x2A1822, 0xE65FA8, 0xF5D0E4, true);
            } else if (p.folded) {
                draw_btn("pk_skip", "[SPACE] SKIP TO NEXT HAND", rx, bot_y + 38.0f * u, rw * 0.58f, 56.0f * u, 0x241C3A, 0xE2B857, 0xFFFFFF, true);
                draw_btn("leave", "[ESC] LEAVE TABLE", rx + rw * 0.62f, bot_y + 38.0f * u, rw * 0.38f, 56.0f * u, 0x2A1822, 0xE65FA8, 0xF5D0E4, true);
            } else {
                bool my_turn = poker.is_player_turn();
                int64_t to_call = std::max<int64_t>(0, poker.current_bet - p.bet_round);
                // Raise preset row
                float py = bot_y + 18.0f * u, bh = 38.0f * u, g = 8.0f * u;
                float bw5 = (rw - g * 4.0f) / 5.0f;
                draw_btn("pk_rminus", "- BET", rx, py, bw5, bh, 0x1C172B, 0x7A7094, 0xEDEAE4, my_turn);
                draw_btn("pk_rhalf",  "1/2 POT", rx + (bw5 + g) * 1, py, bw5, bh, 0x1C172B, 0x7A7094, 0xEDEAE4, my_turn);
                draw_btn("pk_rpot",   "POT",     rx + (bw5 + g) * 2, py, bw5, bh, 0x1C172B, 0x7A7094, 0xEDEAE4, my_turn);
                draw_btn("pk_r2x",    "2x POT",  rx + (bw5 + g) * 3, py, bw5, bh, 0x1C172B, 0x7A7094, 0xEDEAE4, my_turn);
                draw_btn("pk_rplus",  "+ BET",   rx + (bw5 + g) * 4, py, bw5, bh, 0x1C172B, 0x7A7094, 0xEDEAE4, my_turn);

                // Primary action row
                float ay = bot_y + 68.0f * u, ah = 54.0f * u;
                float bw4 = (rw - g * 3.0f) / 4.0f;
                draw_btn("pk_fold", "[F] FOLD", rx, ay, bw4, ah, 0x3D1824, 0xD94862, 0xFFD4DC, my_turn);
                std::string call_lbl = (to_call == 0) ? "[ENTER] CHECK" : ("[ENTER] CALL " + PokerEngine::fmt_chips(std::min(to_call, p.stack)));
                draw_btn("pk_call", call_lbl, rx + (bw4 + g) * 1, ay, bw4, ah, 0x18523A, 0x45E08A, 0xFFFFFF, my_turn);
                std::string raise_lbl = "[R] RAISE " + PokerEngine::fmt_chips(poker.player_raise_amt);
                draw_btn("pk_raise", raise_lbl, rx + (bw4 + g) * 2, ay, bw4, ah, 0x4B3412, 0xF5C84B, 0xFFF3C4, my_turn && p.stack > to_call);
                draw_btn("pk_allin", "[A] ALL-IN", rx + (bw4 + g) * 3, ay, bw4, ah, 0x5A1642, 0xF478A8, 0xFFFFFF, my_turn);

                draw_btn("leave", "[ESC] LEAVE TABLE", rx + rw - 170.0f * u, bot_y + 130.0f * u, 170.0f * u, 36.0f * u, 0x1D1726, 0x6A627A, 0xCFC9DC, true);
            }
        }
    }

    // ========================================================================
    // RENDER: BLACKJACK
    // ========================================================================
    void render_blackjack(float W, float H, float u) {
        float pw = 960.0f * u, px = (W - pw) * 0.5f;
        // Top Dealer Box
        fill_round(px, 26.0f * u, pw, 160.0f * u, 12.0f * u, 0x100D18, 0.88f);
        stroke_round(px, 26.0f * u, pw, 160.0f * u, 12.0f * u, 0xE2B857, 0.78f, 1.5f);
        draw_text(bj.table_label, tf_title, px + 22.0f * u, 36.0f * u, 520.0f * u, 34.0f * u, 0xF7F5F0);
        draw_text("CHIPS  " + PokerEngine::fmt_chips(bj.chips), tf_title, px + pw - 340.0f * u, 36.0f * u, 318.0f * u, 34.0f * u, 0xF5C84B);

        std::string dv = bj.dealer.cards.empty() ? "DEALER"
            : ("DEALER  (" + (bj.dealer_hole_hidden ? std::to_string(bj.dealer.cards[0].rank == 14 ? 11 : std::min(10, bj.dealer.cards[0].rank)) : std::to_string(bj.dealer.value())) + ")");
        draw_text(dv, tf_bold, px + 22.0f * u, 88.0f * u, 180.0f * u, 34.0f * u, 0xD2C8E4);
        for (size_t i = 0; i < bj.dealer.cards.size(); ++i) {
            bool up = !(bj.dealer_hole_hidden && i == 1);
            draw_card(px + 220.0f * u + i * 82.0f * u, 74.0f * u, 72.0f * u, 102.0f * u, bj.dealer.cards[i], up);
        }

        // Bottom Player Hands & Controls
        float by = H - 270.0f * u;
        fill_round(px, by - 40.0f * u, pw, 32.0f * u, 6.0f * u, 0x100D18, 0.88f);
        draw_text(bj.banner, tf_bold, px, by - 40.0f * u, pw, 32.0f * u, 0xF5C84B);

        fill_round(px, by, pw, 248.0f * u, 12.0f * u, 0x100D18, 0.90f);
        stroke_round(px, by, pw, 248.0f * u, 12.0f * u, 0xE2B857, 0.80f, 1.5f);

        for (size_t hi = 0; hi < bj.player_hands.size(); ++hi) {
            const auto& h = bj.player_hands[hi];
            float hx = px + 26.0f * u + hi * 440.0f * u;
            bool act = (bj.phase == 1 && bj.active_hand == static_cast<int>(hi));
            std::string hl = "HAND " + std::to_string(hi + 1) + "  (" + std::to_string(h.value()) + ")  |  BET " + PokerEngine::fmt_chips(h.bet);
            draw_text(hl, tf_reg, hx, by + 12.0f * u, 400.0f * u, 24.0f * u, act ? 0x45E08A : 0xF5C84B);
            for (size_t ci = 0; ci < h.cards.size(); ++ci) {
                draw_card(hx + ci * 72.0f * u, by + 44.0f * u, 76.0f * u, 108.0f * u, h.cards[ci], true, act);
            }
        }

        float cy = by + 174.0f * u, bh = 52.0f * u, g = 10.0f * u;
        if (bj.phase == 0 || bj.phase == 3) {
            draw_btn("bj_bminus", "[-] BET", px + 26.0f * u, cy, 130.0f * u, bh, 0x1E1830, 0x9B7B3A, 0xFFFFFF);
            draw_text("BET: " + PokerEngine::fmt_chips(bj.current_wager), tf_title, px + 166.0f * u, cy, 240.0f * u, bh, 0xF5C84B);
            draw_btn("bj_bplus",  "[+] BET", px + 416.0f * u, cy, 130.0f * u, bh, 0x1E1830, 0x9B7B3A, 0xFFFFFF);
            draw_btn("bj_deal",   "[ENTER] DEAL", px + 566.0f * u, cy, 200.0f * u, bh, 0x185B3C, 0x45E08A, 0xFFFFFF);
            draw_btn("leave",     "[ESC] LEAVE",  px + pw - 170.0f * u, cy, 146.0f * u, bh, 0x2A1822, 0xE65FA8, 0xFFFFFF);
        } else {
            float bw = 152.0f * u;
            draw_btn("bj_hit",   "[SPACE] HIT",   px + 26.0f * u, cy, bw, bh, 0x185B3C, 0x45E08A, 0xFFFFFF, bj.phase == 1);
            draw_btn("bj_stand", "[ENTER] STAND", px + 26.0f * u + (bw + g) * 1, cy, bw, bh, 0x4B3412, 0xF5C84B, 0xFFFFFF, bj.phase == 1);
            draw_btn("bj_dbl",   "[D] DOUBLE",    px + 26.0f * u + (bw + g) * 2, cy, bw, bh, 0x3D1F4F, 0xE65FA8, 0xFFFFFF, bj.can_double());
            draw_btn("bj_split", "[S] SPLIT",     px + 26.0f * u + (bw + g) * 3, cy, bw, bh, 0x1F2E4D, 0x6CB4FF, 0xFFFFFF, bj.can_split());
            if (bj.can_insure()) {
                draw_btn("bj_ins", "[I] INSURE", px + 26.0f * u + (bw + g) * 4, cy, 132.0f * u, bh, 0x3A2E14, 0xE2B857, 0xFFFFFF, true);
            }
            draw_btn("leave", "[ESC] LEAVE", px + pw - 156.0f * u, cy, 132.0f * u, bh, 0x2A1822, 0xE65FA8, 0xFFFFFF);
        }
    }

    // ========================================================================
    // RENDER: EUROPEAN & AMERICAN ROULETTE (Live Animated Wheel + Felt Board!)
    // ========================================================================
    void render_roulette(float W, float H, float u) {
        float pw = 1160.0f * u, ph = 520.0f * u;
        float px = (W - pw) * 0.5f, py = H - ph - 26.0f * u;
        fill_round(px, py, pw, ph, 14.0f * u, 0x0E121A, 0.90f);
        stroke_round(px, py, pw, ph, 14.0f * u, 0xE2B857, 0.85f, 1.8f);

        draw_text(roulette.table_label, tf_title, px + 24.0f * u, py + 12.0f * u, 500.0f * u, 34.0f * u, 0xFFFFFF);
        draw_text("CHIPS " + PokerEngine::fmt_chips(roulette.chips) + "  |  ON BOARD " + PokerEngine::fmt_chips(roulette.total_bet()),
                  tf_bold, px + pw - 520.0f * u, py + 14.0f * u, 496.0f * u, 30.0f * u, 0xF5C84B);

        // Left: Physically Rotating 37-Pocket Wheel + Bouncing Ivory Ball
        float wcx = px + 210.0f * u, wcy = py + 265.0f * u, wr = 165.0f * u;
        ID2D1SolidColorBrush* br = nullptr;
        auto fill_circ = [&](float cx, float cy, float r, uint32_t c, float a) {
            if (SUCCEEDED(rt->CreateSolidColorBrush(col(c, a), &br))) {
                rt->FillEllipse(D2D1::Ellipse(D2D1::Point2F(cx, cy), r, r), br); br->Release();
            }
        };
        fill_circ(wcx, wcy, wr + 14.0f * u, 0x3D2314, 1.0f); // Mahogany rim
        fill_circ(wcx, wcy, wr + 4.0f * u, 0xE2B857, 1.0f);  // Brass track
        fill_circ(wcx, wcy, wr, 0x101016, 1.0f);
        for (int i = 0; i < 37; ++i) {
            int n = RouletteEngine::kEuroOrder[i];
            float ang = roulette.wheel_angle + (static_cast<float>(i) / 37.0f) * 6.2831853f;
            float sx = wcx + std::cos(ang) * (wr * 0.78f);
            float sy = wcy + std::sin(ang) * (wr * 0.78f);
            uint32_t sc = (n == 0) ? 0x178A47 : (RouletteEngine::is_red(n) ? 0xC62036 : 0x1C1C26);
            fill_circ(sx, sy, 10.5f * u, sc, 1.0f);
        }
        fill_circ(wcx, wcy, wr * 0.50f, 0x261B14, 1.0f);
        fill_circ(wcx, wcy, wr * 0.16f, 0xE2B857, 1.0f);
        // Ivory ball
        float bdist = wr * (0.68f + (roulette.ball_radius - 0.68f) * 0.90f);
        float bx = wcx + std::cos(roulette.ball_angle) * bdist;
        float by = wcy + std::sin(roulette.ball_angle) * bdist;
        fill_circ(bx, by, 7.0f * u, 0xFBF9F4, 1.0f);
        if (roulette.last_win_num >= 0 && !roulette.spinning) {
            draw_text(std::to_string(roulette.last_win_num), tf_big, wcx - 40.0f * u, wcy - 22.0f * u, 80.0f * u, 44.0f * u, 0xFFFFFF);
        }

        // Right: Interactive Felt Betting Board (0 + 3x12 grid + Outside Bets + Recent History)
        float gx = px + 415.0f * u, gy = py + 76.0f * u;
        // Recent history strip
        for (size_t i = 0; i < roulette.history.size() && i < 12; ++i) {
            int hn = roulette.history[i];
            uint32_t hc = (hn == 0) ? 0x178A47 : (RouletteEngine::is_red(hn) ? 0xB82034 : 0x1F202C);
            fill_round(gx + i * 38.0f * u, py + 44.0f * u, 32.0f * u, 24.0f * u, 4.0f * u, hc, 0.95f);
            draw_text(std::to_string(hn), tf_small, gx + i * 38.0f * u, py + 44.0f * u, 32.0f * u, 24.0f * u, 0xFFFFFF);
        }
        // Green 0
        draw_btn("rl_0", "0", gx, gy, 44.0f * u, 168.0f * u, 0x147A40, 0xE2B857, 0xFFFFFF, !roulette.spinning);
        float cw = 52.0f * u, ch = 52.0f * u, cg = 5.0f * u;
        for (int n = 1; n <= 36; ++n) {
            int col_i = (n - 1) / 3;
            int row_i = 2 - ((n - 1) % 3);
            float nx = gx + 50.0f * u + col_i * (cw + cg);
            float ny = gy + row_i * (ch + cg);
            uint32_t nc = RouletteEngine::is_red(n) ? 0xA41C30 : 0x181A24;
            bool cur = (roulette.cursor == n);
            draw_btn("rl_" + std::to_string(n), std::to_string(n), nx, ny, cw, ch, nc, cur ? 0xF5C84B : 0x4E5B52, 0xFFFFFF, !roulette.spinning);
        }
        // Outside bets (Dozens + Even-money)
        float oy = gy + 178.0f * u;
        float dw3 = 224.0f * u;
        draw_btn("rl_43", "1st 12 (2:1)", gx + 50.0f * u, oy, dw3, 44.0f * u, 0x144A32, 0xE2B857, 0xFFFFFF, !roulette.spinning);
        draw_btn("rl_44", "2nd 12 (2:1)", gx + 50.0f * u + dw3 + 6.0f * u, oy, dw3, 44.0f * u, 0x144A32, 0xE2B857, 0xFFFFFF, !roulette.spinning);
        draw_btn("rl_45", "3rd 12 (2:1)", gx + 50.0f * u + (dw3 + 6.0f * u) * 2, oy, dw3, 44.0f * u, 0x144A32, 0xE2B857, 0xFFFFFF, !roulette.spinning);

        float oy2 = oy + 52.0f * u;
        float dw6 = 109.0f * u;
        draw_btn("rl_41", "1-18",  gx + 50.0f * u + (dw6 + 6.0f * u) * 0, oy2, dw6, 44.0f * u, 0x144A32, 0xE2B857, 0xFFFFFF, !roulette.spinning);
        draw_btn("rl_39", "EVEN",  gx + 50.0f * u + (dw6 + 6.0f * u) * 1, oy2, dw6, 44.0f * u, 0x144A32, 0xE2B857, 0xFFFFFF, !roulette.spinning);
        draw_btn("rl_37", "RED",   gx + 50.0f * u + (dw6 + 6.0f * u) * 2, oy2, dw6, 44.0f * u, 0xA41C30, 0xF5C84B, 0xFFFFFF, !roulette.spinning);
        draw_btn("rl_38", "BLACK", gx + 50.0f * u + (dw6 + 6.0f * u) * 3, oy2, dw6, 44.0f * u, 0x161722, 0xF5C84B, 0xFFFFFF, !roulette.spinning);
        draw_btn("rl_40", "ODD",   gx + 50.0f * u + (dw6 + 6.0f * u) * 4, oy2, dw6, 44.0f * u, 0x144A32, 0xE2B857, 0xFFFFFF, !roulette.spinning);
        draw_btn("rl_42", "19-36", gx + 50.0f * u + (dw6 + 6.0f * u) * 5, oy2, dw6, 44.0f * u, 0x144A32, 0xE2B857, 0xFFFFFF, !roulette.spinning);

        // Banner & Footer buttons
        draw_text(roulette.banner, tf_bold, gx, oy2 + 54.0f * u, 720.0f * u, 28.0f * u, 0xF5C84B);
        float fy = py + ph - 66.0f * u;
        draw_btn("rl_cminus", "[-] CHIP", px + 24.0f * u, fy, 118.0f * u, 48.0f * u, 0x1D182C, 0x9B7B3A, 0xFFFFFF, !roulette.spinning);
        draw_text(PokerEngine::fmt_chips(roulette.chip_denom), tf_bold, px + 146.0f * u, fy, 128.0f * u, 48.0f * u, 0xF5C84B);
        draw_btn("rl_cplus",  "[+] CHIP", px + 278.0f * u, fy, 118.0f * u, 48.0f * u, 0x1D182C, 0x9B7B3A, 0xFFFFFF, !roulette.spinning);
        draw_btn("rl_rebet",  "[R] REBET", gx + 50.0f * u, fy, 136.0f * u, 48.0f * u, 0x262038, 0x9B7B3A, 0xFFFFFF, !roulette.spinning);
        draw_btn("rl_clear",  "[C] CLEAR", gx + 196.0f * u, fy, 136.0f * u, 48.0f * u, 0x3A1A26, 0xD94862, 0xFFFFFF, !roulette.spinning);
        draw_btn("rl_spin",   "[ENTER] SPIN WHEEL", gx + 344.0f * u, fy, 224.0f * u, 48.0f * u, 0x185B3C, 0x45E08A, 0xFFFFFF, !roulette.spinning);
        draw_btn("leave",     "[ESC] LEAVE", px + pw - 156.0f * u, fy, 134.0f * u, 48.0f * u, 0x2A1822, 0xE65FA8, 0xFFFFFF);
    }

    // ========================================================================
    // RENDER: 3-THEME LUXURY SLOT MACHINES (+ Progressive Vice Jackpot!)
    // ========================================================================
    void render_slots(float W, float H, float u) {
        float pw = 920.0f * u, ph = 520.0f * u;
        float px = (W - pw) * 0.5f, py = (H - ph) * 0.5f;
        uint32_t accent = (slots.theme == "diamond_vault") ? 0x86E5FF : ((slots.theme == "leonida_gold") ? 0xF5C84B : 0xF478A8);
        fill_round(px, py, pw, ph, 16.0f * u, 0x100B1C, 0.93f);
        stroke_round(px, py, pw, ph, 16.0f * u, accent, 0.92f, 2.4f);

        // Progressive Vice Jackpot Marquee
        fill_round(px + 28.0f * u, py + 18.0f * u, pw - 56.0f * u, 68.0f * u, 10.0f * u, 0x221032, 0.95f);
        stroke_round(px + 28.0f * u, py + 18.0f * u, pw - 56.0f * u, 68.0f * u, 10.0f * u, 0xF5C84B, 0.95f, 1.8f);
        draw_text("PROGRESSIVE VICE JACKPOT   " + PokerEngine::fmt_chips(slots.jackpot_pool),
                  tf_big, px + 28.0f * u, py + 18.0f * u, pw - 56.0f * u, 68.0f * u, 0xF5C84B);

        draw_text(slots.table_label, tf_title, px + 32.0f * u, py + 98.0f * u, 540.0f * u, 30.0f * u, 0xFFFFFF);
        draw_text("CHIPS  " + PokerEngine::fmt_chips(slots.chips), tf_title, px + pw - 340.0f * u, py + 98.0f * u, 308.0f * u, 30.0f * u, accent);

        // Reels Showcase
        int n = slots.num_reels;
        float rw = (n == 5) ? 148.0f * u : 230.0f * u;
        float rh = 200.0f * u, rg = 18.0f * u;
        float rx0 = W * 0.5f - (n * rw + (n - 1) * rg) * 0.5f;
        float ry0 = py + 146.0f * u;
        static constexpr uint32_t kSymCol[7] = {0xF24464, 0xF5C84B, 0xC8D2E8, 0xFFB84D, 0x6BE5FF, 0xE65FA8, 0xFFE65B};
        for (int i = 0; i < n; ++i) {
            float x = rx0 + i * (rw + rg);
            fill_round(x, ry0, rw, rh, 12.0f * u, 0x090710, 1.0f);
            stroke_round(x, ry0, rw, rh, 12.0f * u, slots.last_win > 0 ? 0x45E08A : 0xE2B857, 0.90f, 2.0f);
            int sym = slots.reels[i];
            draw_text(SlotsEngine::symbol_name(sym), tf_big, x, ry0 + 36.0f * u, rw, 76.0f * u, kSymCol[std::clamp(sym, 0, 6)]);
            draw_text(sym == 6 ? "JACKPOT" : (sym == 5 ? "BONUS" : "PAYLINE"), tf_small, x, ry0 + 132.0f * u, rw, 28.0f * u, 0x8E86A8);
        }

        draw_text(slots.banner, tf_bold, px + 32.0f * u, py + 366.0f * u, pw - 64.0f * u, 36.0f * u, slots.last_win > 0 ? 0x45E08A : 0xF5C84B);

        float fy = py + ph - 78.0f * u;
        draw_btn("sl_minus", "[-] BET", px + 32.0f * u, fy, 134.0f * u, 54.0f * u, 0x1E1830, 0x9B7B3A, 0xFFFFFF, !slots.spinning);
        draw_text("BET " + PokerEngine::fmt_chips(slots.bet), tf_title, px + 174.0f * u, fy, 210.0f * u, 54.0f * u, 0xF5C84B);
        draw_btn("sl_plus",  "[+] BET", px + 392.0f * u, fy, 134.0f * u, 54.0f * u, 0x1E1830, 0x9B7B3A, 0xFFFFFF, !slots.spinning);
        std::string spin_lbl = (slots.free_spins > 0) ? ("[SPACE] FREE SPIN (" + std::to_string(slots.free_spins) + ")") : "[SPACE] SPIN REELS";
        draw_btn("sl_spin", spin_lbl, px + 544.0f * u, fy, 210.0f * u, 54.0f * u, 0x185B3C, 0x45E08A, 0xFFFFFF, !slots.spinning);
        draw_btn("leave",   "[ESC] LEAVE", px + pw - 150.0f * u, fy, 120.0f * u, 54.0f * u, 0x2A1822, 0xE65FA8, 0xFFFFFF);
    }

    // ========================================================================
    // RENDER: VICE CITY CRAPS (Animated Dice + Point Puck + Bet Zones)
    // ========================================================================
    void render_craps(float W, float H, float u) {
        float pw = 1040.0f * u, ph = 420.0f * u;
        float px = (W - pw) * 0.5f, py = H - ph - 26.0f * u;
        fill_round(px, py, pw, ph, 14.0f * u, 0x0B241A, 0.92f);
        stroke_round(px, py, pw, ph, 14.0f * u, 0xE2B857, 0.88f, 2.0f);

        draw_text(craps.table_label, tf_title, px + 24.0f * u, py + 12.0f * u, 460.0f * u, 34.0f * u, 0xFFFFFF);
        draw_text("CHIPS  " + PokerEngine::fmt_chips(craps.chips), tf_title, px + pw - 340.0f * u, py + 12.0f * u, 316.0f * u, 34.0f * u, 0xF5C84B);

        // Point Puck & Dual Crimson Casino Dice
        bool on = (craps.point > 0);
        fill_round(px + 28.0f * u, py + 62.0f * u, 132.0f * u, 68.0f * u, 34.0f * u, on ? 0xFBF9F4 : 0x1B1A22, 1.0f);
        stroke_round(px + 28.0f * u, py + 62.0f * u, 132.0f * u, 68.0f * u, 34.0f * u, 0xE2B857, 1.0f, 2.0f);
        draw_text(on ? ("ON  " + std::to_string(craps.point)) : "OFF", tf_bold, px + 28.0f * u, py + 62.0f * u, 132.0f * u, 68.0f * u, on ? 0x141220 : 0xFFFFFF);

        auto draw_die = [&](float dx, float dy, int val) {
            fill_round(dx, dy, 66.0f * u, 66.0f * u, 10.0f * u, 0xB81830, 1.0f);
            stroke_round(dx, dy, 66.0f * u, 66.0f * u, 10.0f * u, 0xFBF9F4, 0.85f, 1.6f);
            draw_text(std::to_string(val), tf_big, dx, dy, 66.0f * u, 66.0f * u, 0xFFFFFF);
        };
        draw_die(W * 0.5f - 76.0f * u, py + 60.0f * u, craps.d1);
        draw_die(W * 0.5f + 10.0f * u, py + 60.0f * u, craps.d2);

        static constexpr const char* kCrapsLbl[7] = {
            "PASS LINE (1:1)", "DON'T PASS (1:1)", "FIELD (2x/3x)", "PLACE 6 (7:6)", "PLACE 8 (7:6)", "ANY 7 (4:1)", "ANY CRAPS (7:1)"
        };
        float bw = (pw - 56.0f * u - 6.0f * 8.0f * u) / 7.0f;
        for (int i = 0; i < 7; ++i) {
            float bx = px + 28.0f * u + i * (bw + 8.0f * u);
            std::string l = std::string(kCrapsLbl[i]) + (craps.bets[i] > 0 ? ("\n" + PokerEngine::fmt_chips(craps.bets[i])) : "");
            draw_btn("cr_" + std::to_string(i), l, bx, py + 150.0f * u, bw, 114.0f * u, 0x123828,
                     craps.bets[i] > 0 ? 0xF5C84B : 0x5C8A74, 0xFFFFFF, !craps.rolling);
        }
        draw_text(craps.banner, tf_bold, px + 28.0f * u, py + 280.0f * u, pw - 56.0f * u, 34.0f * u, 0xF5C84B);

        float fy = py + ph - 72.0f * u;
        draw_btn("cr_clear", "[C] CLEAR BETS", px + 28.0f * u, fy, 175.0f * u, 50.0f * u, 0x3A1A26, 0xD94862, 0xFFFFFF, !craps.rolling);
        draw_btn("cr_roll",  "[ENTER] ROLL DICE", W * 0.5f - 130.0f * u, fy, 260.0f * u, 50.0f * u, 0x185B3C, 0x45E08A, 0xFFFFFF, !craps.rolling);
        draw_btn("leave",    "[ESC] LEAVE", px + pw - 178.0f * u, fy, 150.0f * u, 50.0f * u, 0x2A1822, 0xE65FA8, 0xFFFFFF);
    }

    // ========================================================================
    // RENDER: PUNTO BANCO BACCARAT (Player vs Banker Squeeze + Bead Road)
    // ========================================================================
    void render_baccarat(float W, float H, float u) {
        float pw = 1000.0f * u, ph = 460.0f * u;
        float px = (W - pw) * 0.5f, py = H - ph - 26.0f * u;
        fill_round(px, py, pw, ph, 14.0f * u, 0x120B1C, 0.91f);
        stroke_round(px, py, pw, ph, 14.0f * u, 0xE2B857, 0.86f, 2.0f);

        draw_text(baccarat.table_label, tf_title, px + 24.0f * u, py + 12.0f * u, 520.0f * u, 34.0f * u, 0xFFFFFF);
        draw_text("CHIPS  " + PokerEngine::fmt_chips(baccarat.chips), tf_title, px + pw - 340.0f * u, py + 12.0f * u, 316.0f * u, 34.0f * u, 0xF5C84B);

        // Bead Road history
        for (size_t i = 0; i < baccarat.road.size(); ++i) {
            char r = baccarat.road[i];
            uint32_t rc = (r == 'P') ? 0x2B72D6 : (r == 'B' ? 0xC8243E : 0x249956);
            fill_round(px + 24.0f * u + i * 32.0f * u, py + 52.0f * u, 26.0f * u, 26.0f * u, 13.0f * u, rc, 0.95f);
            draw_text(std::string(1, r), tf_small, px + 24.0f * u + i * 32.0f * u, py + 52.0f * u, 26.0f * u, 26.0f * u, 0xFFFFFF);
        }

        // Player & Banker Hands
        draw_text("PLAYER (" + std::to_string(BaccaratEngine::hand_pts(baccarat.p_cards)) + ")", tf_bold, px + 60.0f * u, py + 92.0f * u, 260.0f * u, 26.0f * u, 0x6BB5FF);
        for (size_t i = 0; i < baccarat.p_cards.size(); ++i)
            draw_card(px + 60.0f * u + i * 86.0f * u, py + 124.0f * u, 78.0f * u, 110.0f * u, baccarat.p_cards[i], !baccarat.dealing || baccarat.deal_t > 0.45f * (i + 1));

        draw_text("BANKER (" + std::to_string(BaccaratEngine::hand_pts(baccarat.b_cards)) + ")", tf_bold, px + pw - 380.0f * u, py + 92.0f * u, 260.0f * u, 26.0f * u, 0xFF7B94);
        for (size_t i = 0; i < baccarat.b_cards.size(); ++i)
            draw_card(px + pw - 380.0f * u + i * 86.0f * u, py + 124.0f * u, 78.0f * u, 110.0f * u, baccarat.b_cards[i], !baccarat.dealing || baccarat.deal_t > 0.55f * (i + 1));

        // 3 Betting Zones
        float zy = py + 252.0f * u, zw = 290.0f * u;
        draw_btn("bc_p", "BET PLAYER (1:1)  " + PokerEngine::fmt_chips(baccarat.bet_player), px + 36.0f * u, zy, zw, 62.0f * u, 0x162C4E, 0x6BB5FF, 0xFFFFFF, !baccarat.dealing);
        draw_btn("bc_t", "BET TIE (8:1)  "    + PokerEngine::fmt_chips(baccarat.bet_tie),    W * 0.5f - zw * 0.5f, zy, zw, 62.0f * u, 0x143D28, 0x45E08A, 0xFFFFFF, !baccarat.dealing);
        draw_btn("bc_b", "BET BANKER (0.95:1)  " + PokerEngine::fmt_chips(baccarat.bet_banker), px + pw - zw - 36.0f * u, zy, zw, 62.0f * u, 0x4A1624, 0xFF7B94, 0xFFFFFF, !baccarat.dealing);

        draw_text(baccarat.banner, tf_bold, px + 24.0f * u, py + 332.0f * u, pw - 48.0f * u, 30.0f * u, 0xF5C84B);
        float fy = py + ph - 72.0f * u;
        draw_btn("bc_clear", "[C] CLEAR", px + 36.0f * u, fy, 150.0f * u, 50.0f * u, 0x3A1A26, 0xD94862, 0xFFFFFF, !baccarat.dealing);
        draw_btn("bc_deal",  "[ENTER] DEAL SQUEEZE", W * 0.5f - 140.0f * u, fy, 280.0f * u, 50.0f * u, 0x185B3C, 0x45E08A, 0xFFFFFF, !baccarat.dealing);
        draw_btn("leave",    "[ESC] LEAVE", px + pw - 186.0f * u, fy, 150.0f * u, 50.0f * u, 0x2A1822, 0xE65FA8, 0xFFFFFF);
    }

    // ========================================================================
    // RENDER: WAGERED 8-BALL POOL (16-Ball Rigid-Body Table + Ghost-Ball Aim!)
    // ========================================================================
    void render_pool(float W, float H, float u) {
        float tw = 920.0f * u, th = 460.0f * u;
        float tx = (W - tw) * 0.5f, ty = (H - th) * 0.5f - 10.0f * u;

        // Top Match Header
        fill_round(tx, ty - 74.0f * u, tw, 60.0f * u, 10.0f * u, 0x100D18, 0.90f);
        stroke_round(tx, ty - 74.0f * u, tw, 60.0f * u, 10.0f * u, 0xE2B857, 0.85f, 1.5f);
        std::string ptitle = "8-BALL POOL  vs  " + pool.opp_name + "   |   POT " + PokerEngine::fmt_chips(pool.wager * 2);
        draw_text(ptitle, tf_title, tx + 20.0f * u, ty - 66.0f * u, 620.0f * u, 42.0f * u, 0xFFFFFF);
        draw_text("CHIPS " + PokerEngine::fmt_chips(pool.chips), tf_bold, tx + tw - 270.0f * u, ty - 64.0f * u, 250.0f * u, 38.0f * u, 0xF5C84B);

        // Rich Mahogany Rail & Brass Corner Pockets + Championship Emerald Baize Felt
        fill_round(tx - 24.0f * u, ty - 24.0f * u, tw + 48.0f * u, th + 48.0f * u, 22.0f * u, 0x4A2514, 1.0f);
        stroke_round(tx - 24.0f * u, ty - 24.0f * u, tw + 48.0f * u, th + 48.0f * u, 22.0f * u, 0xE2B857, 0.95f, 2.5f);
        fill_round(tx, ty, tw, th, 8.0f * u, 0x0F5C3A, 1.0f);
        stroke_round(tx, ty, tw, th, 8.0f * u, 0x0A3E26, 1.0f, 3.0f);

        auto sx = [&](float bx) { return tx + (bx / PoolEngine::kW) * tw; };
        auto sy = [&](float by) { return ty + (by / PoolEngine::kH) * th; };
        float br_px = (PoolEngine::kR / PoolEngine::kW) * tw;

        ID2D1SolidColorBrush* br = nullptr;
        auto fill_c = [&](float cx, float cy, float r, uint32_t c, float a = 1.0f) {
            if (SUCCEEDED(rt->CreateSolidColorBrush(col(c, a), &br))) {
                rt->FillEllipse(D2D1::Ellipse(D2D1::Point2F(cx, cy), r, r), br); br->Release();
            }
        };

        // 6 Pockets
        for (int p = 0; p < 6; ++p) {
            fill_c(sx(PoolEngine::kPockets[p][0]), sy(PoolEngine::kPockets[p][1]), br_px * 1.65f, 0xE2B857, 0.90f);
            fill_c(sx(PoolEngine::kPockets[p][0]), sy(PoolEngine::kPockets[p][1]), br_px * 1.42f, 0x08070B, 1.0f);
        }

        // Aiming Guide Line & Wooden Cue Stick when Player Aiming
        if (pool.phase == 1 && !pool.balls[0].pocketed) {
            float cx = sx(pool.balls[0].x), cy = sy(pool.balls[0].y);
            float dx = std::cos(pool.aim_angle), dy = std::sin(pool.aim_angle);
            if (SUCCEEDED(rt->CreateSolidColorBrush(col(0xFFFFFF, 0.55f), &br))) {
                rt->DrawLine(D2D1::Point2F(cx, cy), D2D1::Point2F(cx + dx * 320.0f * u, cy + dy * 320.0f * u), br, 1.8f);
                br->Release();
            }
            float pull = 18.0f * u + pool.power * 54.0f * u;
            if (SUCCEEDED(rt->CreateSolidColorBrush(col(0xD8A860, 0.98f), &br))) {
                rt->DrawLine(D2D1::Point2F(cx - dx * pull, cy - dy * pull),
                             D2D1::Point2F(cx - dx * (pull + 210.0f * u), cy - dy * (pull + 210.0f * u)), br, 5.5f * u);
                br->Release();
            }
        }

        // 16 Shaded Billiard Balls
        static constexpr uint32_t kBallCol[16] = {
            0xFAF8F2, 0xF5D033, 0x2066D6, 0xD62839, 0x6A2CA8, 0xF07828, 0x168A4C, 0x8A1C28,
            0x141418, 0xF5D033, 0x2066D6, 0xD62839, 0x6A2CA8, 0xF07828, 0x168A4C, 0x8A1C28
        };
        for (const auto& b : pool.balls) {
            if (b.pocketed) continue;
            float bx = sx(b.x), by = sy(b.y);
            fill_c(bx + 2.0f, by + 3.0f, br_px, 0x050C08, 0.45f);
            if (b.id >= 9) {
                fill_c(bx, by, br_px, 0xFAF8F2, 1.0f);
                fill_c(bx, by, br_px * 0.72f, kBallCol[b.id], 1.0f);
            } else {
                fill_c(bx, by, br_px, kBallCol[b.id], 1.0f);
            }
            if (b.id > 0) {
                fill_c(bx, by, br_px * 0.44f, 0xFAF8F2, 0.95f);
                draw_text(std::to_string(b.id), tf_small, bx - br_px, by - br_px, br_px * 2.0f, br_px * 2.0f, 0x121216);
            }
        }

        // Bottom Pool Console
        float fy = ty + th + 38.0f * u;
        fill_round(tx, fy, tw, 114.0f * u, 10.0f * u, 0x100D18, 0.90f);
        stroke_round(tx, fy, tw, 114.0f * u, 10.0f * u, 0xE2B857, 0.80f, 1.4f);
        draw_text(pool.banner, tf_bold, tx + 20.0f * u, fy + 8.0f * u, tw - 40.0f * u, 30.0f * u, 0xF5C84B);

        if (pool.phase == 0 || pool.phase == 4) {
            draw_btn("pl_minus", "[-] WAGER", tx + 24.0f * u, fy + 48.0f * u, 140.0f * u, 50.0f * u, 0x1E1830, 0x9B7B3A, 0xFFFFFF);
            draw_text("WAGER " + PokerEngine::fmt_chips(pool.wager), tf_title, tx + 174.0f * u, fy + 48.0f * u, 250.0f * u, 50.0f * u, 0xF5C84B);
            draw_btn("pl_plus",  "[+] WAGER", tx + 434.0f * u, fy + 48.0f * u, 140.0f * u, 50.0f * u, 0x1E1830, 0x9B7B3A, 0xFFFFFF);
            draw_btn("pl_start", "[ENTER] BREAK RACK", tx + 592.0f * u, fy + 48.0f * u, 180.0f * u, 50.0f * u, 0x185B3C, 0x45E08A, 0xFFFFFF);
            draw_btn("leave",    "[ESC] LEAVE", tx + tw - 140.0f * u, fy + 48.0f * u, 120.0f * u, 50.0f * u, 0x2A1822, 0xE65FA8, 0xFFFFFF);
        } else {
            // Power meter bar
            draw_text("POWER (W/S)", tf_small, tx + 24.0f * u, fy + 48.0f * u, 118.0f * u, 46.0f * u, 0xD2C8E4);
            fill_round(tx + 148.0f * u, fy + 60.0f * u, 260.0f * u, 22.0f * u, 6.0f * u, 0x1D1A28, 1.0f);
            fill_round(tx + 148.0f * u, fy + 60.0f * u, 260.0f * u * pool.power, 22.0f * u, 6.0f * u, 0xF478A8, 1.0f);
            draw_btn("pl_shoot", "[SPACE] STRIKE CUE", tx + 436.0f * u, fy + 48.0f * u, 220.0f * u, 50.0f * u, 0x185B3C, 0x45E08A, 0xFFFFFF, pool.phase == 1);
            draw_btn("leave",    "[ESC] FORFEIT", tx + tw - 170.0f * u, fy + 48.0f * u, 150.0f * u, 50.0f * u, 0x2A1822, 0xE65FA8, 0xFFFFFF);
        }
    }

    // ========================================================================
    // RENDER: TACTILE SAFE-CRACK DIAL & ALARM / VAULT SIGNAL BYPASS
    // ========================================================================
    void render_heist_mini(float W, float H, float u) {
        float pw = 760.0f * u, ph = 460.0f * u;
        float px = (W - pw) * 0.5f, py = (H - ph) * 0.5f;
        fill_round(px, py, pw, ph, 14.0f * u, 0x0E0C14, 0.94f);
        stroke_round(px, py, pw, ph, 14.0f * u, heist.mode == 0 ? 0xE2B857 : 0x45E08A, 0.92f, 2.2f);
        draw_text(heist.title, tf_title, px + 28.0f * u, py + 18.0f * u, pw - 56.0f * u, 36.0f * u, 0xFFFFFF);

        ID2D1SolidColorBrush* br = nullptr;
        if (heist.mode == 0) {
            // Brass Rotary Safe Combination Dial
            float cx = W * 0.5f, cy = py + 218.0f * u, r = 122.0f * u;
            float prox = heist.dial_proximity();
            if (SUCCEEDED(rt->CreateSolidColorBrush(col(prox > 0.72f ? 0x45E08A : 0xE2B857, 0.25f + prox * 0.65f), &br))) {
                rt->FillEllipse(D2D1::Ellipse(D2D1::Point2F(cx, cy), r + 14.0f * u, r + 14.0f * u), br); br->Release();
            }
            if (SUCCEEDED(rt->CreateSolidColorBrush(col(0x1C1A24, 1.0f), &br))) {
                rt->FillEllipse(D2D1::Ellipse(D2D1::Point2F(cx, cy), r, r), br); br->Release();
            }
            float ang = (heist.dial_val / 100.0f) * 6.2831853f - 1.5707963f;
            if (SUCCEEDED(rt->CreateSolidColorBrush(col(prox > 0.75f ? 0x45E08A : 0xF5C84B, 1.0f), &br))) {
                rt->DrawLine(D2D1::Point2F(cx, cy), D2D1::Point2F(cx + std::cos(ang) * (r - 12.0f * u), cy + std::sin(ang) * (r - 12.0f * u)), br, 5.0f * u);
                br->Release();
            }
            draw_text(std::to_string(static_cast<int>(std::lround(heist.dial_val)) % 100), tf_big, cx - 50.0f * u, cy - 26.0f * u, 100.0f * u, 52.0f * u, 0xFFFFFF);
            // 3 Tumbler status lights
            for (int i = 0; i < 3; ++i) {
                fill_round(px + 220.0f * u + i * 116.0f * u, py + 64.0f * u, 96.0f * u, 24.0f * u, 12.0f * u,
                           i < heist.cur_pin ? 0x45E08A : 0x282334, 1.0f);
                draw_text("PIN " + std::to_string(i + 1), tf_small, px + 220.0f * u + i * 116.0f * u, py + 64.0f * u, 96.0f * u, 24.0f * u,
                          i < heist.cur_pin ? 0x0E1612 : 0xACA6BE);
            }
        } else {
            // 4-Channel Security Signal Frequency Alignment
            char tbuf[48]; std::snprintf(tbuf, sizeof(tbuf), "TRACE TIMER: %.1fs", std::max(0.0f, heist.time_left));
            draw_text(tbuf, tf_bold, px + pw - 230.0f * u, py + 18.0f * u, 200.0f * u, 36.0f * u, heist.time_left < 10.0f ? 0xFF526B : 0x45E08A);
            for (int i = 0; i < 4; ++i) {
                float by = py + 84.0f * u + i * 64.0f * u;
                float bx = px + 60.0f * u, bw = pw - 120.0f * u, bh = 42.0f * u;
                fill_round(bx, by, bw, bh, 8.0f * u, 0x161B22, 1.0f);
                // Green sweet spot in center (0.39..0.61)
                fill_round(bx + bw * 0.39f, by + 2.0f, bw * 0.22f, bh - 4.0f, 4.0f * u, 0x154A30, 0.90f);
                stroke_round(bx + bw * 0.39f, by + 2.0f, bw * 0.22f, bh - 4.0f, 4.0f * u, 0x45E08A, 0.95f, 1.5f);
                // Moving signal bar
                float sx = bx + bw * heist.sig_pos[i] - 9.0f * u;
                uint32_t sc = heist.sig_locked[i] ? 0x45E08A : (i == heist.cur_ch ? 0xF5C84B : 0x5A6274);
                fill_round(sx, by + 4.0f, 18.0f * u, bh - 8.0f, 4.0f * u, sc, 1.0f);
            }
        }

        draw_text(heist.banner, tf_bold, px + 28.0f * u, py + ph - 118.0f * u, pw - 56.0f * u, 34.0f * u, heist.success ? 0x45E08A : 0xF5C84B);
        draw_btn("hm_commit", heist.mode == 0 ? "[ENTER] LOCK PIN" : "[ENTER] LOCK FREQUENCY",
                 px + 130.0f * u, py + ph - 72.0f * u, 280.0f * u, 50.0f * u, 0x185B3C, 0x45E08A, 0xFFFFFF, !heist.finished);
        draw_btn("leave", "[ESC] ABORT", px + pw - 240.0f * u, py + ph - 72.0f * u, 160.0f * u, 50.0f * u, 0x2A1822, 0xE65FA8, 0xFFFFFF);
    }

    // ========================================================================
    // INPUT DISPATCH & SESSION LIFECYCLE
    // ========================================================================
    void handle_button(const std::string& id) {
        if (id == "leave") { close_and_commit(); return; }
        if (active == ActiveGame::Poker) {
            if (id == "pk_peek")   poker.peek_cards = !poker.peek_cards;
            else if (id == "pk_fold")   poker.player_fold();
            else if (id == "pk_call")   poker.player_check_or_call();
            else if (id == "pk_raise")  poker.player_raise();
            else if (id == "pk_allin")  poker.player_allin();
            else if (id == "pk_rminus") poker.adjust_raise(-1);
            else if (id == "pk_rplus")  poker.adjust_raise(1);
            else if (id == "pk_rhalf")  poker.set_raise_preset(0.5f);
            else if (id == "pk_rpot")   poker.set_raise_preset(1.0f);
            else if (id == "pk_r2x")    poker.set_raise_preset(2.0f);
            else if (id == "pk_skip")   { poker.fast_forward = true; poker.ai_think_timer = 0.05f; }
            else if (id == "pk_next")   poker.start_new_hand();
        } else if (active == ActiveGame::Blackjack) {
            if (id == "bj_bminus") bj.adjust_wager(-1);
            else if (id == "bj_bplus") bj.adjust_wager(1);
            else if (id == "bj_deal")  bj.deal_hand();
            else if (id == "bj_hit")   bj.hit();
            else if (id == "bj_stand") bj.stand();
            else if (id == "bj_dbl")   bj.double_down();
            else if (id == "bj_split") bj.split();
            else if (id == "bj_ins")   bj.take_insurance();
        } else if (active == ActiveGame::Roulette) {
            if (id == "rl_cminus") roulette.cycle_denom(-1);
            else if (id == "rl_cplus") roulette.cycle_denom(1);
            else if (id == "rl_clear") roulette.clear_bets();
            else if (id == "rl_rebet") roulette.rebet();
            else if (id == "rl_spin")  roulette.spin();
            else if (id.rfind("rl_", 0) == 0) roulette.place_bet_at(std::atoi(id.c_str() + 3));
        } else if (active == ActiveGame::Slots) {
            if (id == "sl_minus") slots.adjust_bet(-1);
            else if (id == "sl_plus") slots.adjust_bet(1);
            else if (id == "sl_spin") slots.spin();
        } else if (active == ActiveGame::Craps) {
            if (id == "cr_clear") craps.clear_bets();
            else if (id == "cr_roll") craps.roll_dice();
            else if (id.rfind("cr_", 0) == 0) craps.add_bet(std::atoi(id.c_str() + 3));
        } else if (active == ActiveGame::Baccarat) {
            if (id == "bc_p") baccarat.add_bet(0);
            else if (id == "bc_b") baccarat.add_bet(1);
            else if (id == "bc_t") baccarat.add_bet(2);
            else if (id == "bc_clear") baccarat.clear_bets();
            else if (id == "bc_deal")  baccarat.deal();
        } else if (active == ActiveGame::Pool) {
            if (id == "pl_minus") pool.wager = std::clamp(pool.wager - pool.min_bet * 2, pool.min_bet, std::min(pool.max_bet, std::max(pool.min_bet, pool.chips)));
            else if (id == "pl_plus") pool.wager = std::clamp(pool.wager + pool.min_bet * 2, pool.min_bet, std::min(pool.max_bet, std::max(pool.min_bet, pool.chips)));
            else if (id == "pl_start") pool.start_match();
            else if (id == "pl_shoot" && pool.phase == 1) pool.shoot(pool.aim_angle, pool.power);
        } else if (active == ActiveGame::HeistMini) {
            if (id == "hm_commit") heist.commit_action();
        }
    }

    void close_and_commit() {
        if (active == ActiveGame::None) return;
        pending_result = CasinoSessionResult{};
        pending_result.dirty = true;
        pending_result.session_closed = true;
        if (active == ActiveGame::Poker) {
            pending_result.game = "poker";
            pending_result.table_id = poker.table_id;
            pending_result.chip_delta = poker.net_session_delta();
            pending_result.poker_billionaire_win = (poker.tier == "billionaire" && pending_result.chip_delta > 0);
        } else if (active == ActiveGame::Blackjack) {
            pending_result.game = "blackjack";
            pending_result.table_id = bj.table_id;
            pending_result.chip_delta = bj.net_delta();
        } else if (active == ActiveGame::Roulette) {
            pending_result.game = "roulette";
            pending_result.table_id = roulette.table_id;
            pending_result.chip_delta = roulette.net_delta();
        } else if (active == ActiveGame::Slots) {
            pending_result.game = "slots";
            pending_result.table_id = slots.table_id;
            pending_result.chip_delta = slots.net_delta();
            pending_result.jackpot_pool = slots.jackpot_pool;
            pending_result.hit_jackpot = slots.hit_jackpot;
        } else if (active == ActiveGame::Craps) {
            pending_result.game = "craps";
            pending_result.table_id = craps.table_id;
            pending_result.chip_delta = craps.net_delta();
        } else if (active == ActiveGame::Baccarat) {
            pending_result.game = "baccarat";
            pending_result.table_id = baccarat.table_id;
            pending_result.chip_delta = baccarat.net_delta();
        } else if (active == ActiveGame::Pool) {
            pending_result.game = "pool";
            pending_result.table_id = pool.table_id;
            pending_result.chip_delta = pool.net_delta();
            pending_result.pool_won = pool.player_won;
        } else if (active == ActiveGame::HeistMini) {
            pending_result.game = "heist";
            pending_result.heist_target = heist.target_id;
            pending_result.heist_success = heist.success;
            pending_result.heist_alarm = heist.alarm_tripped;
        }
        active = ActiveGame::None;
    }

    void poll_input(HWND hw, float dt, float rw, float rh) {
        uint64_t now = GetTickCount64();
        bool fg = (!hw) || (GetForegroundWindow() == hw);
        auto down = [&](int vk) { return fg && ((GetAsyncKeyState(vk) & 0x8000) != 0); };
        auto pressed = [&](int vk) {
            bool cur = down(vk);
            bool edge = cur && !prev_k[vk & 255];
            prev_k[vk & 255] = cur;
            return edge;
        };

        // Mouse position & click
        bool lmb = down(VK_LBUTTON);
        bool lmb_click = lmb && !prev_lmb;
        prev_lmb = lmb;
        if (hw) {
            RECT cr{}; GetClientRect(hw, &cr);
            POINT pt{}; GetCursorPos(&pt); ScreenToClient(hw, &pt);
            float cw = std::max(1.0f, static_cast<float>(cr.right - cr.left));
            float ch = std::max(1.0f, static_cast<float>(cr.bottom - cr.top));
            cursor_x = std::clamp((pt.x / cw) * rw, 0.0f, rw);
            cursor_y = std::clamp((pt.y / ch) * rh, 0.0f, rh);
        }

        // Dynamic XInput gamepad support (no static xinput.lib dependency)
        uint16_t pad = 0;
        if (!xinput_fn) {
            HMODULE xm = GetModuleHandleW(L"xinput1_4.dll");
            if (!xm) xm = LoadLibraryW(L"xinput9_1_0.dll");
            if (xm) xinput_fn = reinterpret_cast<pfn_XInputGetState>(GetProcAddress(xm, "XInputGetState"));
        }
        if (xinput_fn) {
            XINPUT_STATE xs{};
            if (xinput_fn(0, &xs) == ERROR_SUCCESS) pad = xs.Gamepad.wButtons;
        }
        auto pad_edge = [&](uint16_t mask) { return ((pad & mask) != 0) && ((prev_pad & mask) == 0); };

        // Settle grace (260ms) so the trigger key used to enter the table never fires a button immediately
        if (now - opened_ms < 260u) {
            for (int vk = 0; vk < 256; ++vk) prev_k[vk] = down(vk);
            prev_pad = pad;
            return;
        }

        if (lmb_click) {
            for (const auto& hb : hit_btns) {
                if (hb.hit(cursor_x, cursor_y)) { handle_button(hb.id); prev_pad = pad; return; }
            }
            // Mouse aim directly on 8-Ball Pool felt when clicking inside the baize!
            if (active == ActiveGame::Pool && pool.phase == 1 && !pool.balls[0].pocketed) {
                float u = rh / 1080.0f;
                float tw = 920.0f * u, th = 460.0f * u;
                float tx = (rw - tw) * 0.5f, ty = (rh - th) * 0.5f - 10.0f * u;
                if (cursor_x >= tx && cursor_x <= tx + tw && cursor_y >= ty && cursor_y <= ty + th) {
                    float cbx = tx + (pool.balls[0].x / PoolEngine::kW) * tw;
                    float cby = ty + (pool.balls[0].y / PoolEngine::kH) * th;
                    pool.aim_angle = std::atan2(cursor_y - cby, cursor_x - cbx);
                    prev_pad = pad;
                    return;
                }
            }
        }
        if (pressed(VK_ESCAPE) || pad_edge(XINPUT_GAMEPAD_B)) {
            close_and_commit();
            prev_pad = pad;
            return;
        }

        // Mode-specific fast keyboard & gamepad bindings
        if (active == ActiveGame::Poker) {
            if (pressed(VK_TAB) || pad_edge(XINPUT_GAMEPAD_LEFT_SHOULDER)) handle_button("pk_peek");
            if (pressed('F') || pad_edge(XINPUT_GAMEPAD_X)) handle_button("pk_fold");
            if (pressed(VK_RETURN) || pad_edge(XINPUT_GAMEPAD_A)) {
                if (poker.phase == PokerPhase::HandEnd || poker.phase == PokerPhase::Showdown) handle_button("pk_next");
                else handle_button("pk_call");
            }
            if (pressed('R') || pad_edge(XINPUT_GAMEPAD_Y)) handle_button("pk_raise");
            if (pressed('A')) handle_button("pk_allin");
            if (pressed(VK_SPACE)) handle_button("pk_skip");
            if (pressed(VK_LEFT) || pad_edge(XINPUT_GAMEPAD_DPAD_LEFT)) handle_button("pk_rminus");
            if (pressed(VK_RIGHT) || pad_edge(XINPUT_GAMEPAD_DPAD_RIGHT)) handle_button("pk_rplus");
        } else if (active == ActiveGame::Blackjack) {
            if (bj.phase == 0 || bj.phase == 3) {
                if (pressed(VK_LEFT) || pad_edge(XINPUT_GAMEPAD_DPAD_LEFT)) handle_button("bj_bminus");
                if (pressed(VK_RIGHT) || pad_edge(XINPUT_GAMEPAD_DPAD_RIGHT)) handle_button("bj_bplus");
                if (pressed(VK_RETURN) || pressed(VK_SPACE) || pad_edge(XINPUT_GAMEPAD_A)) handle_button("bj_deal");
            } else {
                if (pressed(VK_SPACE) || pad_edge(XINPUT_GAMEPAD_X)) handle_button("bj_hit");
                if (pressed(VK_RETURN) || pad_edge(XINPUT_GAMEPAD_A)) handle_button("bj_stand");
                if (pressed('D') || pad_edge(XINPUT_GAMEPAD_Y)) handle_button("bj_dbl");
                if (pressed('S')) handle_button("bj_split");
                if (pressed('I')) handle_button("bj_ins");
            }
        } else if (active == ActiveGame::Roulette) {
            if (pressed(VK_LEFT) || pad_edge(XINPUT_GAMEPAD_DPAD_LEFT)) handle_button("rl_cminus");
            if (pressed(VK_RIGHT) || pad_edge(XINPUT_GAMEPAD_DPAD_RIGHT)) handle_button("rl_cplus");
            if (pressed('R')) handle_button("rl_rebet");
            if (pressed('C')) handle_button("rl_clear");
            if (pressed(VK_RETURN) || pressed(VK_SPACE) || pad_edge(XINPUT_GAMEPAD_A)) handle_button("rl_spin");
        } else if (active == ActiveGame::Slots) {
            if (pressed(VK_LEFT) || pad_edge(XINPUT_GAMEPAD_DPAD_LEFT)) handle_button("sl_minus");
            if (pressed(VK_RIGHT) || pad_edge(XINPUT_GAMEPAD_DPAD_RIGHT)) handle_button("sl_plus");
            if (pressed(VK_SPACE) || pressed(VK_RETURN) || pad_edge(XINPUT_GAMEPAD_A)) handle_button("sl_spin");
        } else if (active == ActiveGame::Craps) {
            if (pressed('C')) handle_button("cr_clear");
            if (pressed(VK_RETURN) || pressed(VK_SPACE) || pad_edge(XINPUT_GAMEPAD_A)) handle_button("cr_roll");
        } else if (active == ActiveGame::Baccarat) {
            if (pressed('C')) handle_button("bc_clear");
            if (pressed(VK_RETURN) || pressed(VK_SPACE) || pad_edge(XINPUT_GAMEPAD_A)) handle_button("bc_deal");
        } else if (active == ActiveGame::Pool) {
            if (pool.phase == 0 || pool.phase == 4) {
                if (pressed(VK_LEFT)) handle_button("pl_minus");
                if (pressed(VK_RIGHT)) handle_button("pl_plus");
                if (pressed(VK_RETURN) || pressed(VK_SPACE) || pad_edge(XINPUT_GAMEPAD_A)) handle_button("pl_start");
            } else if (pool.phase == 1) {
                float fine = down(VK_SHIFT) ? 0.35f : 1.35f;
                if (down(VK_LEFT) || down('A') || (pad & XINPUT_GAMEPAD_DPAD_LEFT))  pool.aim_angle -= dt * fine;
                if (down(VK_RIGHT) || down('D') || (pad & XINPUT_GAMEPAD_DPAD_RIGHT)) pool.aim_angle += dt * fine;
                if (down(VK_UP) || down('W') || (pad & XINPUT_GAMEPAD_DPAD_UP))      pool.power = std::clamp(pool.power + dt * 0.7f, 0.1f, 1.0f);
                if (down(VK_DOWN) || down('S') || (pad & XINPUT_GAMEPAD_DPAD_DOWN))  pool.power = std::clamp(pool.power - dt * 0.7f, 0.1f, 1.0f);
                if (pressed(VK_SPACE) || pressed(VK_RETURN) || pad_edge(XINPUT_GAMEPAD_A)) handle_button("pl_shoot");
            }
        } else if (active == ActiveGame::HeistMini) {
            if (heist.mode == 0) {
                float spd = down(VK_SHIFT) ? 14.0f : 34.0f;
                if (down(VK_LEFT) || down('A') || (pad & XINPUT_GAMEPAD_DPAD_LEFT))   heist.rotate_dial(-dt * spd);
                if (down(VK_RIGHT) || down('D') || (pad & XINPUT_GAMEPAD_DPAD_RIGHT)) heist.rotate_dial(dt * spd);
            }
            if (pressed(VK_RETURN) || pressed(VK_SPACE) || pad_edge(XINPUT_GAMEPAD_A)) handle_button("hm_commit");
        }
        prev_pad = pad;
    }

    // Main 60 FPS Render-Thread Entry Point (called from `on_pause_hud_draw` when `active != None`)
    void draw_overlay(const vise_draw_api_v1* d, HWND hw) {
        if (active == ActiveGame::None || !d || !d->draw_canvas || !d->create_canvas || !d->update_canvas) return;

        uint64_t now = GetTickCount64();
        float dt = (last_tick_ms == 0) ? (1.0f / 60.0f) : std::clamp((now - last_tick_ms) / 1000.0f, 0.001f, 0.05f);
        last_tick_ms = now;

        float sw = std::max(640.0f, d->viewport_width);
        float sh = std::max(480.0f, d->viewport_height);
        uint32_t rh = static_cast<uint32_t>(std::clamp(static_cast<int>(sh), 480, 900));
        uint32_t rw = static_cast<uint32_t>(std::clamp(static_cast<int>(std::lround(static_cast<double>(rh) * sw / sh)), 960, 2700));
        rw = (rw / 3u) * 3u;
        if (!ensure_d2d(rw, rh)) return;

        // Tick active game engine & forward NPC events
        if (active == ActiveGame::Poker) {
            poker.tick(dt);
            if (!poker.out_events.empty()) {
                for (auto& e : poker.out_events) pending_npc_events.push_back(std::move(e));
                poker.out_events.clear();
            }
        } else if (active == ActiveGame::Blackjack) bj.tick(dt);
        else if (active == ActiveGame::Roulette)    roulette.tick(dt);
        else if (active == ActiveGame::Slots)       slots.tick(dt);
        else if (active == ActiveGame::Craps)       craps.tick(dt);
        else if (active == ActiveGame::Baccarat)    baccarat.tick(dt);
        else if (active == ActiveGame::Pool)        pool.tick(dt);
        else if (active == ActiveGame::HeistMini) {
            heist.tick(dt);
            if (heist.finished) {
                finish_auto_close += dt;
                if (finish_auto_close >= 1.55f) {
                    finish_auto_close = 0.0f;
                    close_and_commit();
                    return;
                }
            }
        }

        poll_input(hw, dt, static_cast<float>(rw), static_cast<float>(rh));
        if (active == ActiveGame::None) return;

        // Render transparent diegetic frame!
        hit_btns.clear();
        float W = static_cast<float>(rw), H = static_cast<float>(rh), u = H / 1080.0f;
        rt->BeginDraw();
        rt->Clear(D2D1::ColorF(0.0f, 0.0f, 0.0f, 0.0f)); // 100% transparent center -> live 3D GTA VI world!

        if (active == ActiveGame::Poker)          render_poker(W, H, u);
        else if (active == ActiveGame::Blackjack) render_blackjack(W, H, u);
        else if (active == ActiveGame::Roulette)  render_roulette(W, H, u);
        else if (active == ActiveGame::Slots)     render_slots(W, H, u);
        else if (active == ActiveGame::Craps)     render_craps(W, H, u);
        else if (active == ActiveGame::Baccarat)  render_baccarat(W, H, u);
        else if (active == ActiveGame::Pool)      render_pool(W, H, u);
        else if (active == ActiveGame::HeistMini) render_heist_mini(W, H, u);

        // Crisp champagne-gold pointer cursor
        fill_round(cursor_x - 4.0f, cursor_y - 4.0f, 10.0f, 10.0f, 5.0f, 0xF5C84B, 0.95f);
        stroke_round(cursor_x - 4.0f, cursor_y - 4.0f, 10.0f, 10.0f, 5.0f, 0x100D18, 1.0f, 1.4f);

        if (FAILED(rt->EndDraw())) return;

        // Copy PBGRA -> straight RGBA8 and upload into 3 VISE DX12 tiles (<= 1024x1024 each)
        WICRect rc = {0, 0, static_cast<INT>(rw), static_cast<INT>(rh)};
        IWICBitmapLock* lk = nullptr;
        if (FAILED(bmp->Lock(&rc, WICBitmapLockRead, &lk))) return;
        UINT stride = 0, sz = 0;
        BYTE* src = nullptr;
        if (SUCCEEDED(lk->GetStride(&stride)) && SUCCEEDED(lk->GetDataPointer(&sz, &src)) && src) {
            for (uint32_t y = 0; y < rh; ++y) {
                const uint8_t* sp = src + y * stride;
                uint8_t* dp = rgba_buf.data() + static_cast<size_t>(y) * rw * 4u;
                for (uint32_t x = 0; x < rw; ++x) {
                    uint8_t b = sp[0], g = sp[1], r = sp[2], a = sp[3];
                    if (a > 0 && a < 255) {
                        r = static_cast<uint8_t>(std::min(255u, (static_cast<uint32_t>(r) * 255u) / a));
                        g = static_cast<uint8_t>(std::min(255u, (static_cast<uint32_t>(g) * 255u) / a));
                        b = static_cast<uint8_t>(std::min(255u, (static_cast<uint32_t>(b) * 255u) / a));
                    }
                    dp[0] = r; dp[1] = g; dp[2] = b; dp[3] = a;
                    sp += 4; dp += 4;
                }
            }
        }
        lk->Release();

        uint32_t tw = rw / 3u;
        if (tile_w != tw || tile_h != rh || tiles[0] == 0) {
            for (int t = 0; t < 3; ++t) {
                if (tiles[t] != 0 && d->destroy_canvas) d->destroy_canvas(d->ctx, tiles[t]);
                tiles[t] = d->create_canvas(d->ctx, tw, rh);
            }
            tile_w = tw; tile_h = rh;
        }
        std::vector<uint8_t> strip(static_cast<size_t>(tw) * rh * 4u);
        float draw_tw = sw / 3.0f;
        for (int t = 0; t < 3; ++t) {
            if (!tiles[t]) continue;
            for (uint32_t y = 0; y < rh; ++y) {
                std::memcpy(strip.data() + static_cast<size_t>(y) * tw * 4u,
                            rgba_buf.data() + (static_cast<size_t>(y) * rw + static_cast<size_t>(t) * tw) * 4u,
                            static_cast<size_t>(tw) * 4u);
            }
            d->update_canvas(d->ctx, tiles[t], strip.data(), strip.size(), tw * 4u);
            d->draw_canvas(d->ctx, tiles[t], draw_tw * t, 0.0f, draw_tw, sh, 1.0f, 1.0f, 1.0f, 1.0f);
        }
    }
};

} // namespace vicefix_casino
