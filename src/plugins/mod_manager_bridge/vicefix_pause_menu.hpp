#pragma once
// ViceFix Native Pause Menu Order & Custom Rockstar-Style Icons (`vicefix_pause_menu.hpp`)
//
// 1. Uploads 4 crisp 4x4 supersampled 64x64 Rockstar-style vector icons (modular isometric cube for
//    `Mods` and championship trophy cup for `Achievements`, in both unfocused #F5F5F8 and focused
//    #1C1C28 styles) directly into GTA VI's native TxdStore via `g_gui.picture_rgba`.
// 2. Hooks GTA VI 1.0.2.1's unhooked post-attach container-insert function (`RVA 0x0196A0C0`, zero
//    conflict with VISE's 4 pause detours) to arrange the finalized Pause Menu StackPanel children
//    in the exact 9-item order:
//      Map -> Game -> Store -> Photo Studio -> Mods -> Settings -> Achievements -> Help -> Quit Game
// 3. Rebinds the `fwuiImage` widgets on `Mods` and `Achievements` natively by setting BOTH:
//      - `[img + 0x188]` = 64-bit TxdStore dictionary key returned by `picture_rgba`
//      - `[img + 0x190]` = 32-bit `joaat(name)` texture hash inside that TxdStore dictionary
//    GTA VI's own UI engine renders our custom icons natively with 100% native focus switching,
//    fade/slide animation, scaling across 16:9 & 21:9, and zero DX12 overlay overhead!

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

#include "vise.h"
#include "vise/game_ui.hpp"
#include "vicefix_aob.hpp"

namespace vicefix_pm {

// Verified GTA VI 1.0.2.1 RVAs (checked against game_scarlett_master.exe COFF 0x6AF783D4)
constexpr uint64_t RVA_POST_ATTACH_INSERT      = 0x0196A0C0ULL;
constexpr uint64_t RVA_VTABLE_PAUSE_ROW        = 0x06310470ULL;
constexpr uint64_t RVA_VTABLE_IMAGE            = 0x0619DBA0ULL;
// Unhooked internal callees of DATABINDING::_REGISTER_OBJECT (+0x44CCEE0 -> +0x59D4340),
// DATABINDING::_UNREGISTER_OBJECT (+0x44CE460 -> +0x1A1B1C0), and
// UIEVENTS::_EVENTS_UI_NOTIFY_FIELD_CHANGED (+0x44CC9A0 -> +0x1517F10):
// VISE detours the outer native wrappers, so hooking these clean internal callees avoids
// `hook refused` warnings AND calls `NOTIFY_FIELD_CHANGED` safely without double-acquiring
// the global native mutex at `+0xAAD44E0`!
constexpr uint64_t RVA_DB_REGISTER_CALLEE      = 0x059D4340ULL; // void(uint32_t obj_hash, void** p_obj_ptr)
constexpr uint64_t RVA_DB_UNREGISTER_CALLEE    = 0x01A1B1C0ULL; // void(void** p_obj_ptr)
constexpr uint64_t RVA_UI_NOTIFY_FIELD_CALLEE  = 0x01517F10ULL; // void(void* field_addr)
// Unhooked callee of settings_pages.fill_tabs (+0x023A5590 -> +0x023A5790):
// VISE detours fill_tabs and calls add_tab with 0x4C4155xx for custom Mods pages, whereas
// Rockstar's stock Pause > Settings calls add_tab with *p_tab_hash == 0x1B243ADF (Control Scheme).
constexpr uint64_t RVA_SETTINGS_ADD_TAB        = 0x023A5790ULL;
constexpr uint32_t HASH_STOCK_SETTINGS_TAB0    = 0x1B243ADFu;
// Unhooked GTA VI 1.0.2.1 GameInput pad & keyboard pollers (verified against game_scarlett_master.exe):
// Used to hermetically isolate GTA VI from gamepad + KBM-to-gamepad input while any VicePlus DX12
// overlay (Settings, Save Manager, Achievements, Mod Browser, Benchmark) is open, and to inject a
// single clean hardware-independent GameInput B (Back) edge when closing Settings / Save Manager!
constexpr uint64_t RVA_GAMEINPUT_GET_CUR_PAD   = 0x02211B40ULL; // void(void* dev, void** out_reading)
constexpr uint64_t RVA_GAMEINPUT_GET_NEXT_PAD  = 0x02211BE0ULL; // void(void* dev, void** out_reading, void* prev)
constexpr uint64_t RVA_GAMEINPUT_POLL_KEYBOARD = 0x043A1C30ULL; // void()
constexpr uint64_t RVA_KB_STATE_CUR            = 0x09AB19E8ULL; // 256-byte live keyboard table
constexpr uint64_t RVA_KB_STATE_DBL            = 0x09AB17E8ULL; // 512-byte double-buffered keyboard table
constexpr uint64_t TXD_PAUSE_TABS              = 0xF12C8D5E71C5119BULL;

static constexpr uint8_t kExpectedGameInputGetCurPad[16] = {
    0x41, 0x56, 0x56, 0x57, 0x53, 0x48, 0x83, 0xEC,
    0x28, 0x48, 0x8D, 0x71, 0x28, 0x48, 0x89, 0xCB
};
static constexpr uint8_t kExpectedGameInputGetNextPad[16] = {
    0x41, 0x57, 0x41, 0x56, 0x56, 0x57, 0x53, 0x48,
    0x83, 0xEC, 0x30, 0x48, 0x8D, 0x71, 0x28, 0x49
};
static constexpr uint8_t kExpectedGameInputPollKb[16] = {
    0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54,
    0x56, 0x57, 0x55, 0x53, 0x48, 0x81, 0xEC, 0x48
};

static constexpr uint8_t kExpectedDbRegCallee[16] = {
    0x41, 0x57, 0x41, 0x56, 0x56, 0x57, 0x53, 0x48,
    0x83, 0xEC, 0x70, 0x89, 0x4C, 0x24, 0x2C, 0x85
};
static constexpr uint8_t kExpectedDbUnregCallee[16] = {
    0x41, 0x57, 0x41, 0x56, 0x41, 0x54, 0x56, 0x57,
    0x55, 0x53, 0x48, 0x83, 0xEC, 0x40, 0x48, 0x83
};
static constexpr uint8_t kExpectedSettingsAddTab[21] = {
    0x41, 0x57, 0x41, 0x56, 0x41, 0x54, 0x56, 0x57,
    0x55, 0x53, 0x48, 0x83, 0xEC, 0x40, 0x48, 0x8B,
    0x81, 0xD8, 0x0E, 0x00, 0x00
};

// Verified GTA VI 1.0.2.1 Phone Home Databinding Type/Object Hashes (from vise_core.dll RE)
constexpr uint32_t HASH_DB_PHONE_HOME_OBJ      = 0x5AF9E133u;
constexpr uint32_t HASH_DB_PHONE_HOME_CLASS    = 0x910D6A0Fu;
constexpr uint32_t HASH_DB_PHONE_TILE_WRAPPER  = 0x3300F2B0u;
constexpr uint32_t HASH_DB_PHONE_TILE_DATA     = 0x5E564F80u;

// Stock Pause Menu icon texture hashes inside TXD_PAUSE_TABS (unfocused & focused)
constexpr uint32_t TEX_SETTINGS       = 0xEEEF2841u;
constexpr uint32_t TEX_SETTINGS_FOCUS = 0xB832F9A3u;
constexpr uint32_t TEX_MAP            = 0x54853F96u;
constexpr uint32_t TEX_GAME           = 0x49F450F8u;
constexpr uint32_t TEX_STORE          = 0xFC40FF6Eu;
constexpr uint32_t TEX_HELP           = 0xBC3F3895u;
constexpr uint32_t TEX_PHOTO          = 0x22160851u;
constexpr uint32_t TEX_QUIT           = 0x0BC80642u;

static constexpr uint8_t kExpectedPostAttach[16] = {
    0x41, 0x56, 0x56, 0x57, 0x53, 0x48, 0x81, 0xEC,
    0x88, 0x00, 0x00, 0x00, 0x80, 0xB9, 0x24, 0x01
};
static constexpr const char* kAobPostAttach =
    "41 56 56 57 53 48 81 EC 88 00 00 00 80 B9 24 01 00 00 00";

inline uint32_t joaat_lower(const char* s) {
    uint32_t h = 0;
    if (!s) return 0;
    for (; *s; ++s) {
        uint8_t c = static_cast<uint8_t>(*s);
        if (c >= 'A' && c <= 'Z') c = static_cast<uint8_t>(c + 32);
        h += c;
        h += (h << 10);
        h ^= (h >> 6);
    }
    h += (h << 3);
    h ^= (h >> 11);
    h += (h << 15);
    return h;
}

struct PhoneTileSnapshot {
    bool valid = false;
    uint32_t app_id = 0;
    uint32_t label_hash = 0;
    uint64_t icon_key = 0;
    uint8_t enabled = 1;
    uint8_t visible = 1;
    uint8_t faded = 0;
};

struct State {
    const vise_host_api_v1* host = nullptr;
    uint64_t game_base = 0;
    vise_handle_t hook_attach{};
    void* orig_post_attach = nullptr;
    vise_handle_t hook_db_reg{};
    void* orig_db_reg = nullptr;
    vise_handle_t hook_db_unreg{};
    void* orig_db_unreg = nullptr;
    vise_handle_t hook_settings_add_tab{};
    void* orig_settings_add_tab = nullptr;
    vise_handle_t hook_gi_cur_pad{};
    void* orig_gi_cur_pad = nullptr;
    vise_handle_t hook_gi_next_pad{};
    void* orig_gi_next_pad = nullptr;
    vise_handle_t hook_gi_poll_kb{};
    void* orig_gi_poll_kb = nullptr;
    bool installed = false;

    // Hermetic GameInput isolation while any VicePlus DX12 overlay is open + clean Back injection
    std::atomic<bool>     block_game_input{false};
    std::atomic<bool>     settings_passthrough{false};
    std::atomic<uint64_t> inject_b_press_until_ms{0};
    std::atomic<uint64_t> inject_b_release_until_ms{0};

    // Native TxdStore dictionary keys (+0x188) and joaat texture hashes (+0x190)
    std::atomic<uint64_t> key_mods_norm{0};
    std::atomic<uint64_t> key_mods_foc{0};
    std::atomic<uint64_t> key_ach_norm{0};
    std::atomic<uint64_t> key_ach_foc{0};

    std::atomic<uint32_t> tex_mods_norm{0};
    std::atomic<uint32_t> tex_mods_foc{0};
    std::atomic<uint32_t> tex_ach_norm{0};
    std::atomic<uint32_t> tex_ach_foc{0};

    std::atomic<bool> icons_uploaded{false};
    std::atomic<uint64_t> settings_attach_count{0};
    std::atomic<uint64_t> last_settings_attach_ms{0};
    std::atomic<uint64_t> game_attach_count{0};
    std::atomic<uint64_t> last_game_attach_ms{0};
    std::atomic<bool>     game_menu_passthrough{false};
    std::atomic<uint64_t> last_pause_root_ms{0};
    // UI-03: Pause Menu depth tracking (so ESC only calls pause_close() at root!)
    std::atomic<void*>    last_pause_root_panel{nullptr};
    std::atomic<bool>     pause_at_root{false};
    std::atomic<int>      pause_submenu_depth{0};
    std::atomic<uint64_t> last_submenu_attach_ms{0};
    std::atomic<uint64_t> last_submenu_back_ms{0};

    // PH-04: Phone Home Screen Settings-Always-Last state (Databinding + VISE-compatible restore)
    std::atomic<uint64_t> phone_settings_icon_key{0};
    std::atomic<uint32_t> phone_settings_app_id{0xA4FEB6F7u};
    std::atomic<uint32_t> phone_settings_clone_id{0};
    std::atomic<void*>    last_wpan_app_list{nullptr};
    std::atomic<void*>    phone_home_obj{nullptr};
    PhoneTileSnapshot     saved_settings_tile{};
    bool                  vise_reordered_active = false;
    uint32_t              orig_grid_count = 0;
    uint64_t              orig_grid_sig = 0;
    PhoneTileSnapshot     orig_grid_snaps[32]{};
    PhoneTileSnapshot     reordered_grid_snaps[32]{};
    uint32_t              page1_stock_count = 14;
    uint32_t              page1_first_app_id = 0;
    uint64_t              last_phone_grid_sig = 0;
    int phone_reorders_done = 0;
    int reorders_done = 0;
    bool logged_once = false;
    bool logged_wpan_once = false;
    bool logged_phone_db_once = false;
};

constexpr uint32_t HASH_SCRN_SETTINGS_MENU       = 0x18087A4Fu; // legacy fallback
constexpr uint32_t HASH_MV_SETTINGS_HOST         = 0xD0A5E3F0u; // MV_Settings_Host (settings_app_host.zmt)
constexpr uint32_t HASH_PAN_SETTINGS_PAGE_HOST   = 0xEF47683Du; // PAN_Settings_Page_Host (settings_app_host.zmt)
constexpr uint32_t HASH_PAN_CUSTOM_INFO_PANEL    = 0xF003BDC4u; // PAN_Custom_Info_Panel (settings_main.zmt)
constexpr uint32_t HASH_PRE_COMMON_INFO_PANEL    = 0xFEEAD000u; // PRE_Common_Info_Panel (settings_main.zmt)
constexpr uint32_t HASH_SETTINGS_MAIN_SCREEN     = 0x1D185A67u; // settings_menu/screens/settings_main
constexpr uint32_t HASH_SETTINGS_APP_HOST        = 0x775A1F8Bu; // settings_menu/screens/settings_app_host
constexpr uint32_t HASH_PAUSE_MENU_MAIN          = 0xEC2120BEu; // pause_menu/screens/root/pause_menu_main
constexpr uint32_t HASH_PAUSE_APP_HOST           = 0xFCF008C5u; // pause_menu/screens/pause_app_host
constexpr uint32_t HASH_OPTS_SUB_SAVEGAME_INDEX  = 0xDF7134B0u; // pause_menu/controls/options_sub_savegame_index
constexpr uint32_t HASH_STACK_NAV_SAVEGAME_INDEX = 0xED0E7C22u; // STACK_Navigation_SaveGame_Index (options_sub_savegame_index.zmt)
constexpr uint32_t HASH_MV_SAVELOAD_GAME         = 0xE6327F9Cu; // MV_SaveLoad_Game (savegame_app_host.zmt)
constexpr uint32_t HASH_SCRN_SAVELOADGAME        = 0x76616B0Cu; // SCRN_SaveLoadGame (savegame_main.zmt)
constexpr uint32_t HASH_PREFAB_LIST_SAVE         = 0x293A619Du; // PREFAB_List_Item_Save (options_sub_savegame_index.zmt)
constexpr uint32_t HASH_PREFAB_LIST_LOAD         = 0x96F4A826u; // PREFAB_List_Item_Load (options_sub_savegame_index.zmt)
constexpr uint32_t HASH_SAVEGAME_MAIN            = 0x0BA62BACu; // saveload/screens/savegame_main
constexpr uint32_t HASH_SAVEGAME_APP_HOST        = 0x9582BE35u; // saveload/screens/savegame_app_host
constexpr uint32_t HASH_MISSION_INFO_PANEL       = 0xA097D09Bu; // pause_menu/controls/mission_info_options_panel
constexpr uint32_t HASH_WPAN_APP_LIST            = 0xCA2EB607u; // joaat("WPAN_AppList")
constexpr uint32_t HASH_APP_ICON_SETTINGS        = 0x0C09930Bu; // joaat("APP_ICON_SETTINGS")
constexpr uint32_t STOCK_PHONE_SETTINGS_TILE_ID  = 0xA4FEB6F7u; // Verified live GTA VI 1.0.2.1 stock Settings tile_id
constexpr uint32_t STOCK_PHONE_SETTINGS_LBL_HASH = 0x5F4B6E6Fu; // Verified live GTA VI 1.0.2.1 stock Settings label_hash
constexpr uint64_t STOCK_PHONE_SETTINGS_ICON_KEY = 0x6FC7906F07CE87BAULL; // Verified live GTA VI 1.0.2.1 Settings icon TxdStore key

inline State g_st;

// ---------------------------------------------------------------------------
// 4x4 Supersampled 64x64 Rockstar-Style Pause Menu Icon Rasterizer
// Crisp line weight matching GTA VI's native Map/Game/Store/Settings/Quit icons!
// ---------------------------------------------------------------------------
inline float sd_segment(float px, float py, float ax, float ay, float bx, float by) {
    float pax = px - ax, pay = py - ay;
    float bax = bx - ax, bay = by - ay;
    float denom = bax * bax + bay * bay;
    float h = (denom > 1e-6f) ? std::clamp((pax * bax + pay * bay) / denom, 0.0f, 1.0f) : 0.0f;
    float dx = pax - bax * h, dy = pay - bay * h;
    return std::sqrt(dx * dx + dy * dy);
}

inline float sd_round_box(float px, float py, float cx, float cy, float hx, float hy, float r) {
    float qx = std::fabs(px - cx) - hx + r;
    float qy = std::fabs(py - cy) - hy + r;
    float ox = std::max(qx, 0.0f), oy = std::max(qy, 0.0f);
    return std::sqrt(ox * ox + oy * oy) + std::min(std::max(qx, qy), 0.0f) - r;
}

inline float sd_circle(float px, float py, float cx, float cy, float r) {
    float dx = px - cx, dy = py - cy;
    return std::sqrt(dx * dx + dy * dy) - r;
}

// Mods Icon: Clean GTA VI isometric modular 3D cube with crisp inner facets
inline float sample_mods_alpha(float x, float y, bool bold) {
    const float w = bold ? 0.45f : 0.0f;
    const float vx[6] = { 32.0f, 52.5f, 52.5f, 32.0f, 11.5f, 11.5f };
    const float vy[6] = { 9.5f,  20.5f, 43.5f, 54.5f, 43.5f, 20.5f };
    float d = 1e9f;
    for (int i = 0; i < 6; ++i) {
        int j = (i + 1) % 6;
        d = std::min(d, sd_segment(x, y, vx[i], vy[i], vx[j], vy[j]) - (2.45f + w));
    }
    d = std::min(d, sd_segment(x, y, 32.0f, 32.0f, 11.5f, 20.5f) - (2.25f + w));
    d = std::min(d, sd_segment(x, y, 32.0f, 32.0f, 52.5f, 20.5f) - (2.25f + w));
    d = std::min(d, sd_segment(x, y, 32.0f, 32.0f, 32.0f, 54.5f) - (2.25f + w));
    float td = std::min({
        sd_segment(x, y, 32.0f, 15.8f, 39.8f, 20.2f),
        sd_segment(x, y, 39.8f, 20.2f, 32.0f, 24.6f),
        sd_segment(x, y, 32.0f, 24.6f, 24.2f, 20.2f),
        sd_segment(x, y, 24.2f, 20.2f, 32.0f, 15.8f)
    }) - (1.65f + w * 0.5f);
    d = std::min(d, td);
    return std::clamp(0.5f - d * 0.9f, 0.0f, 1.0f);
}

// Achievements Icon: Clean GTA VI championship trophy cup with handles, stem, base & inner star
inline float sample_ach_alpha(float x, float y, bool bold) {
    const float w = bold ? 0.45f : 0.0f;
    float d = 1e9f;
    d = std::min(d, sd_segment(x, y, 17.5f, 12.5f, 46.5f, 12.5f) - (2.45f + w));
    d = std::min(d, sd_segment(x, y, 17.5f, 12.5f, 19.5f, 28.0f) - (2.35f + w));
    d = std::min(d, sd_segment(x, y, 19.5f, 28.0f, 26.5f, 36.8f) - (2.35f + w));
    d = std::min(d, sd_segment(x, y, 26.5f, 36.8f, 37.5f, 36.8f) - (2.35f + w));
    d = std::min(d, sd_segment(x, y, 46.5f, 12.5f, 44.5f, 28.0f) - (2.35f + w));
    d = std::min(d, sd_segment(x, y, 44.5f, 28.0f, 37.5f, 36.8f) - (2.35f + w));
    d = std::min(d, sd_segment(x, y, 17.5f, 17.0f, 11.0f, 17.0f) - (2.15f + w));
    d = std::min(d, sd_segment(x, y, 11.0f, 17.0f, 11.0f, 26.0f) - (2.15f + w));
    d = std::min(d, sd_segment(x, y, 11.0f, 26.0f, 19.0f, 29.2f) - (2.15f + w));
    d = std::min(d, sd_segment(x, y, 46.5f, 17.0f, 53.0f, 17.0f) - (2.15f + w));
    d = std::min(d, sd_segment(x, y, 53.0f, 17.0f, 53.0f, 26.0f) - (2.15f + w));
    d = std::min(d, sd_segment(x, y, 53.0f, 26.0f, 45.0f, 29.2f) - (2.15f + w));
    d = std::min(d, sd_segment(x, y, 32.0f, 36.8f, 32.0f, 47.0f) - (2.55f + w));
    d = std::min(d, sd_segment(x, y, 21.5f, 47.5f, 42.5f, 47.5f) - (2.45f + w));
    d = std::min(d, sd_round_box(x, y, 32.0f, 51.0f, 14.0f, 3.1f + w * 0.5f, 1.5f));
    d = std::min(d, sd_segment(x, y, 32.0f, 18.8f, 32.0f, 29.8f) - (1.65f + w * 0.4f));
    d = std::min(d, sd_segment(x, y, 26.8f, 24.3f, 37.2f, 24.3f) - (1.65f + w * 0.4f));
    d = std::min(d, sd_circle(x, y, 32.0f, 24.3f, 2.45f + w * 0.3f));
    return std::clamp(0.5f - d * 0.9f, 0.0f, 1.0f);
}

inline std::vector<uint8_t> rasterize_icon_64(bool is_ach, bool foc) {
    const uint8_t r = foc ? 28 : 245;
    const uint8_t g = foc ? 28 : 245;
    const uint8_t b = foc ? 40 : 248;
    std::vector<uint8_t> px(64 * 64 * 4, 0);
    for (int y = 0; y < 64; ++y) {
        for (int x = 0; x < 64; ++x) {
            float sum = 0.0f;
            for (int sy = 0; sy < 4; ++sy) {
                for (int sx = 0; sx < 4; ++sx) {
                    float fx = static_cast<float>(x) + (static_cast<float>(sx) + 0.5f) * 0.25f;
                    float fy = static_cast<float>(y) + (static_cast<float>(sy) + 0.5f) * 0.25f;
                    sum += is_ach ? sample_ach_alpha(fx, fy, foc) : sample_mods_alpha(fx, fy, foc);
                }
            }
            float a = std::clamp(sum / 16.0f, 0.0f, 1.0f);
            size_t idx = (static_cast<size_t>(y) * 64u + static_cast<size_t>(x)) * 4u;
            px[idx + 0] = r;
            px[idx + 1] = g;
            px[idx + 2] = b;
            px[idx + 3] = static_cast<uint8_t>(std::lround(a * 255.0f));
        }
    }
    return px;
}

// Call on the script thread (once per session) to insert our 4 icons into GTA VI's native TxdStore
inline bool ensure_icons_uploaded(const vise_gameui_api_v1& gui) {
    if (g_st.icons_uploaded.load(std::memory_order_acquire)) return true;
    if (!gui.picture_rgba || gui.size < offsetof(vise_gameui_api_v1, picture_rgba) + sizeof(gui.picture_rgba)) {
        return false;
    }

    auto upload = [&](const char* name, bool is_ach, bool foc,
                      std::atomic<uint64_t>& out_key, std::atomic<uint32_t>& out_tex) -> bool {
        if (out_key.load(std::memory_order_relaxed) != 0) return true;
        auto px = rasterize_icon_64(is_ach, foc);
        uint64_t key = 0;
        vise_status_t st = gui.picture_rgba(gui.ctx, name, 64u, 64u, px.data(), px.size(), &key);
        if (st == VISE_OK && key != 0) {
            out_key.store(key, std::memory_order_release);
            out_tex.store(joaat_lower(name), std::memory_order_release);
            return true;
        }
        return false;
    };

    bool ok1 = upload("vicefix_pm_mods_norm", false, false, g_st.key_mods_norm, g_st.tex_mods_norm);
    bool ok2 = upload("vicefix_pm_mods_foc",  false, true,  g_st.key_mods_foc,  g_st.tex_mods_foc);
    bool ok3 = upload("vicefix_pm_ach_norm",  true,  false, g_st.key_ach_norm,  g_st.tex_ach_norm);
    bool ok4 = upload("vicefix_pm_ach_foc",   true,  true,  g_st.key_ach_foc,   g_st.tex_ach_foc);
    if (ok1 && ok2 && ok3 && ok4) {
        g_st.icons_uploaded.store(true, std::memory_order_release);
        if (g_st.host && g_st.host->log) {
            char buf[240];
            std::snprintf(buf, sizeof(buf),
                "[ViceFix PauseMenu] Uploaded 4 native TxdStore icons (mods=0x%016llX/0x%08X, ach=0x%016llX/0x%08X)",
                static_cast<unsigned long long>(g_st.key_mods_norm.load()),
                g_st.tex_mods_norm.load(),
                static_cast<unsigned long long>(g_st.key_ach_norm.load()),
                g_st.tex_ach_norm.load());
            vise_str_view_t s{buf, std::strlen(buf)};
            g_st.host->log(g_st.host->ctx, VISE_LOG_INFO, s);
        }
        return true;
    }
    return false;
}

// No DX12 overlay drawing needed — GTA VI's native fwuiImage renderer draws our TxdStore icons directly!
inline void draw_custom_icons(const vise_draw_api_v1* /*d*/) {}

// ---------------------------------------------------------------------------
// SEH-Protected Widget Tree Inspection, Native TxdStore Rebind & 9-Item Order
// ---------------------------------------------------------------------------
inline bool ptr_readable(const void* p, size_t bytes) {
    if (!p) return false;
    uintptr_t addr = reinterpret_cast<uintptr_t>(p);
    if (addr < 0x10000ULL || addr > 0x00007FFFFFFFFFFFULL) return false;
    // A detached widget can point into an unmapped or guarded page.
    // Query the region without touching it. Keep the outer SEH guards
    // because the widget can still be released after the query.
    return vicefix_aob::is_readable_range(addr, bytes);
}

inline int swap_icons_in_row(void* node, bool is_ach, int depth) {
    if (!node || depth > 8 || !ptr_readable(node, 0x1A0)) return 0;
    int swapped = 0;
    uint64_t vt = *reinterpret_cast<const uint64_t*>(node);
    if (vt == g_st.game_base + RVA_VTABLE_IMAGE) {
        auto* p_txd = reinterpret_cast<uint64_t*>(static_cast<uint8_t*>(node) + 0x188);
        auto* p_tex = reinterpret_cast<uint32_t*>(static_cast<uint8_t*>(node) + 0x190);
        if (*p_txd == TXD_PAUSE_TABS) {
            uint64_t kn = is_ach ? g_st.key_ach_norm.load(std::memory_order_acquire)
                                 : g_st.key_mods_norm.load(std::memory_order_acquire);
            uint32_t tn = is_ach ? g_st.tex_ach_norm.load(std::memory_order_acquire)
                                 : g_st.tex_mods_norm.load(std::memory_order_acquire);
            uint64_t kf = is_ach ? g_st.key_ach_foc.load(std::memory_order_acquire)
                                 : g_st.key_mods_foc.load(std::memory_order_acquire);
            uint32_t tf = is_ach ? g_st.tex_ach_foc.load(std::memory_order_acquire)
                                 : g_st.tex_mods_foc.load(std::memory_order_acquire);

            if (*p_tex == TEX_SETTINGS && kn != 0 && tn != 0) {
                *p_txd = kn;
                *p_tex = tn;
                ++swapped;
            } else if (*p_tex == TEX_SETTINGS_FOCUS && kf != 0 && tf != 0) {
                *p_txd = kf;
                *p_tex = tf;
                ++swapped;
            }
        }
    }
    uint32_t cnt = *reinterpret_cast<const uint32_t*>(static_cast<const uint8_t*>(node) + 0x16C);
    void* const* arr = *reinterpret_cast<void* const* const*>(static_cast<const uint8_t*>(node) + 0x170);
    if (arr && cnt > 0 && cnt <= 256 && ptr_readable(arr, cnt * sizeof(void*))) {
        for (uint32_t i = 0; i < cnt; ++i) {
            swapped += swap_icons_in_row(arr[i], is_ach, depth + 1);
        }
    }
    return swapped;
}

inline uint32_t find_icon_hash_in_subtree(void* node, int depth) {
    if (!node || depth > 8 || !ptr_readable(node, 0x1A0)) return 0;
    uint64_t vt = *reinterpret_cast<const uint64_t*>(node);
    if (vt == g_st.game_base + RVA_VTABLE_IMAGE) {
        uint64_t txd = *reinterpret_cast<const uint64_t*>(static_cast<const uint8_t*>(node) + 0x188);
        uint32_t tex = *reinterpret_cast<const uint32_t*>(static_cast<const uint8_t*>(node) + 0x190);
        uint64_t kmn = g_st.key_mods_norm.load(std::memory_order_relaxed);
        uint64_t kmf = g_st.key_mods_foc.load(std::memory_order_relaxed);
        uint64_t kan = g_st.key_ach_norm.load(std::memory_order_relaxed);
        uint64_t kaf = g_st.key_ach_foc.load(std::memory_order_relaxed);
        if ((kmn && txd == kmn) || (kmf && txd == kmf)) return 0x56464D4Du;
        if ((kan && txd == kan) || (kaf && txd == kaf)) return 0x56464143u;
        if (txd == TXD_PAUSE_TABS) {
            if (tex == TEX_MAP || tex == TEX_GAME || tex == TEX_STORE ||
                tex == TEX_HELP || tex == TEX_PHOTO || tex == TEX_SETTINGS || tex == TEX_QUIT) {
                return tex;
            }
        }
    }
    uint32_t cnt = *reinterpret_cast<const uint32_t*>(static_cast<const uint8_t*>(node) + 0x16C);
    void* const* arr = *reinterpret_cast<void* const* const*>(static_cast<const uint8_t*>(node) + 0x170);
    if (arr && cnt > 0 && cnt <= 256 && ptr_readable(arr, cnt * sizeof(void*))) {
        for (uint32_t i = 0; i < cnt; ++i) {
            uint32_t h = find_icon_hash_in_subtree(arr[i], depth + 1);
            if (h != 0) return h;
        }
    }
    return 0;
}

inline bool walk_and_patch_pause_panel(void* node, int depth) {
    if (!node || depth > 10 || !ptr_readable(node, 0x180)) return false;
    uint32_t cnt = *reinterpret_cast<const uint32_t*>(static_cast<const uint8_t*>(node) + 0x16C);
    void** arr = *reinterpret_cast<void***>(static_cast<uint8_t*>(node) + 0x170);
    if (!arr || cnt == 0 || cnt > 512 || !ptr_readable(arr, cnt * sizeof(void*))) return false;

    if (cnt >= 7 && cnt <= 16) {
        int row_idx[16]{};
        uint32_t row_ic[16]{};
        int row_cnt = 0;
        bool has_map = false, has_game = false, has_store = false, has_help = false, has_photo = false;
        const uint64_t row_vt = g_st.game_base + RVA_VTABLE_PAUSE_ROW;

        for (uint32_t i = 0; i < cnt && row_cnt < 16; ++i) {
            void* ch = arr[i];
            if (!ch || !ptr_readable(ch, 0x180)) continue;
            if (*reinterpret_cast<const uint64_t*>(ch) != row_vt) continue;
            uint32_t ic = find_icon_hash_in_subtree(ch, 0);
            row_idx[row_cnt] = static_cast<int>(i);
            row_ic[row_cnt] = ic;
            if (ic == TEX_MAP) has_map = true;
            else if (ic == TEX_GAME) has_game = true;
            else if (ic == TEX_STORE) has_store = true;
            else if (ic == TEX_HELP) has_help = true;
            else if (ic == TEX_PHOTO) has_photo = true;
            ++row_cnt;
        }

        if (row_cnt >= 7 && has_map && has_game && has_store && has_help && has_photo) {
            void* stock_settings = nullptr;
            void* mods_w = nullptr;
            void* ach_w = nullptr;
            int swapped_here = 0;

            for (int k = 0; k < row_cnt; ++k) {
                void* w = arr[row_idx[k]];
                uint32_t ic = row_ic[k];
                if (ic == 0x56464D4Du) { mods_w = w; continue; }
                if (ic == 0x56464143u) { ach_w = w; continue; }
                if (ic == TEX_SETTINGS) {
                    if (!stock_settings) {
                        stock_settings = w;
                    } else if (!mods_w) {
                        mods_w = w;
                        swapped_here += swap_icons_in_row(w, false, 0);
                    } else if (!ach_w) {
                        ach_w = w;
                        swapped_here += swap_icons_in_row(w, true, 0);
                    }
                }
            }

            // Target order: Map(0), Game(1), Store(2), Photo Studio(3), Mods(4), Settings(5), Achievements(6), Help(7), Quit Game(8)
            void* sorted_w[16]{};
            int ranks[16]{};
            for (int k = 0; k < row_cnt; ++k) {
                void* w = arr[row_idx[k]];
                uint32_t ic = find_icon_hash_in_subtree(w, 0);
                sorted_w[k] = w;
                if (ic == TEX_MAP)                                  ranks[k] = 0;
                else if (ic == TEX_GAME)                            ranks[k] = 1;
                else if (ic == TEX_STORE)                           ranks[k] = 2;
                else if (ic == TEX_PHOTO)                           ranks[k] = 3;
                else if (w == mods_w || ic == 0x56464D4Du)          ranks[k] = 4;
                else if (w == stock_settings || ic == TEX_SETTINGS) ranks[k] = 5;
                else if (w == ach_w || ic == 0x56464143u)           ranks[k] = 6;
                else if (ic == TEX_HELP)                            ranks[k] = 7;
                else if (ic == TEX_QUIT)                            ranks[k] = 8;
                else                                                ranks[k] = 9;
            }

            bool changed = false;
            for (int i = 1; i < row_cnt; ++i) {
                void* kw = sorted_w[i];
                int kr = ranks[i];
                int j = i - 1;
                while (j >= 0 && ranks[j] > kr) {
                    sorted_w[j + 1] = sorted_w[j];
                    ranks[j + 1] = ranks[j];
                    --j;
                    changed = true;
                }
                sorted_w[j + 1] = kw;
                ranks[j + 1] = kr;
            }

            if (changed) {
                for (int k = 0; k < row_cnt; ++k) arr[row_idx[k]] = sorted_w[k];
                ++g_st.reorders_done;
            }
            g_st.last_pause_root_panel.store(node, std::memory_order_release);
            g_st.last_pause_root_ms.store(GetTickCount64(), std::memory_order_release);
            g_st.pause_at_root.store(true, std::memory_order_release);
            g_st.pause_submenu_depth.store(0, std::memory_order_release);

            if (!g_st.logged_once && g_st.host && g_st.host->log) {
                g_st.logged_once = true;
                char buf[220];
                std::snprintf(buf, sizeof(buf),
                    "[ViceFix PauseMenu] Patched StackPanel (%d rows): reordered=%s, native_icons_swapped=%d",
                    row_cnt, changed ? "YES" : "already_sorted", swapped_here);
                vise_str_view_t s{buf, std::strlen(buf)};
                g_st.host->log(g_st.host->ctx, VISE_LOG_INFO, s);
            }
            return true;
        }
    }

    for (uint32_t i = 0; i < cnt; ++i) {
        if (walk_and_patch_pause_panel(arr[i], depth + 1)) return true;
    }
    return false;
}

inline bool object_has_hash(const void* obj, uint32_t target_hash) {
    if (!obj || !ptr_readable(obj, 0xB0)) return false;
    const auto* dw = reinterpret_cast<const uint32_t*>(obj);
    for (size_t i = 2; i < (0xB0 / 4); ++i) {
        if (dw[i] == target_hash) return true;
    }
    return false;
}

inline bool is_phone_settings_tile(void* node, int depth) {
    if (!node || depth > 8 || !ptr_readable(node, 0x1A0)) return false;
    const uint64_t want_key = g_st.phone_settings_icon_key.load(std::memory_order_relaxed);
    const uint32_t want_app = g_st.phone_settings_app_id.load(std::memory_order_relaxed);
    uint64_t vt = *reinterpret_cast<const uint64_t*>(node);
    if (vt == g_st.game_base + RVA_VTABLE_IMAGE) {
        uint64_t txd = *reinterpret_cast<const uint64_t*>(static_cast<const uint8_t*>(node) + 0x188);
        uint32_t tex = *reinterpret_cast<const uint32_t*>(static_cast<const uint8_t*>(node) + 0x190);
        if (txd == STOCK_PHONE_SETTINGS_ICON_KEY) return true;
        if (want_key != 0 && txd == want_key) return true;
        if (tex == HASH_APP_ICON_SETTINGS) return true;
    }
    if (object_has_hash(node, STOCK_PHONE_SETTINGS_TILE_ID) ||
        object_has_hash(node, STOCK_PHONE_SETTINGS_LBL_HASH) ||
        (want_app != 0 && object_has_hash(node, want_app))) {
        return true;
    }

    uint32_t cnt = *reinterpret_cast<const uint32_t*>(static_cast<const uint8_t*>(node) + 0x16C);
    void* const* arr = *reinterpret_cast<void* const* const*>(static_cast<const uint8_t*>(node) + 0x170);
    if (arr && cnt > 0 && cnt <= 64 && ptr_readable(arr, cnt * sizeof(void*))) {
        for (uint32_t i = 0; i < cnt; ++i) {
            if (is_phone_settings_tile(arr[i], depth + 1)) return true;
        }
    }
    return false;
}

inline bool move_phone_settings_tile_last(void* wpan) {
    if (!wpan || !ptr_readable(wpan, 0x180)) return false;
    uint32_t cnt = *reinterpret_cast<const uint32_t*>(static_cast<const uint8_t*>(wpan) + 0x16C);
    void** arr = *reinterpret_cast<void***>(static_cast<uint8_t*>(wpan) + 0x170);
    if (!arr || cnt < 2 || cnt > 64 || !ptr_readable(arr, cnt * sizeof(void*))) return false;

    if (!g_st.logged_wpan_once && g_st.host && g_st.host->log) {
        g_st.logged_wpan_once = true;
        char buf[160];
        std::snprintf(buf, sizeof(buf),
            "[ViceFix Phone] Captured WPAN_AppList (%u children, icon_key=0x%016llX)",
            cnt, static_cast<unsigned long long>(g_st.phone_settings_icon_key.load(std::memory_order_relaxed)));
        vise_str_view_t s{buf, std::strlen(buf)};
        g_st.host->log(g_st.host->ctx, VISE_LOG_INFO, s);
    }

    int found = -1;
    for (uint32_t i = 0; i < cnt; ++i) {
        if (is_phone_settings_tile(arr[i], 0)) {
            found = static_cast<int>(i);
            break;
        }
    }
    if (found < 0 || found == static_cast<int>(cnt) - 1) return false;

    void* settings_tile = arr[found];
    for (uint32_t i = static_cast<uint32_t>(found); i + 1 < cnt; ++i) {
        arr[i] = arr[i + 1];
    }
    arr[cnt - 1] = settings_tile;
    ++g_st.phone_reorders_done;
    if (g_st.phone_reorders_done == 1 && g_st.host && g_st.host->log) {
        char buf[160];
        std::snprintf(buf, sizeof(buf),
            "[ViceFix Phone] Moved stock Settings tile from slot %d to last slot %u in WPAN_AppList",
            found, cnt - 1u);
        vise_str_view_t s{buf, std::strlen(buf)};
        g_st.host->log(g_st.host->ctx, VISE_LOG_INFO, s);
    }
    return true;
}

inline bool walk_and_find_phone_applist(void* node, int depth) {
    if (g_st.phone_home_obj.load(std::memory_order_acquire) != nullptr) return false;
    if (!node || depth > 10 || !ptr_readable(node, 0x180)) return false;
    uint32_t cnt = *reinterpret_cast<const uint32_t*>(static_cast<const uint8_t*>(node) + 0x16C);
    void* const* arr = *reinterpret_cast<void* const* const*>(static_cast<const uint8_t*>(node) + 0x170);
    if (object_has_hash(node, HASH_WPAN_APP_LIST)) {
        g_st.last_wpan_app_list.store(node, std::memory_order_release);
        move_phone_settings_tile_last(node);
        return true;
    }
    if (!arr || cnt == 0 || cnt > 128 || !ptr_readable(arr, cnt * sizeof(void*))) return false;
    // Direct structural detection: any WrapPanel/container with 4..24 children where a direct child is the Settings tile!
    if (cnt >= 4 && cnt <= 24) {
        for (uint32_t i = 0; i < cnt; ++i) {
            if (is_phone_settings_tile(arr[i], 0)) {
                g_st.last_wpan_app_list.store(node, std::memory_order_release);
                move_phone_settings_tile_last(node);
                return true;
            }
        }
    }
    for (uint32_t i = 0; i < cnt; ++i) {
        if (walk_and_find_phone_applist(arr[i], depth + 1)) return true;
    }
    return false;
}

inline void ensure_phone_settings_last_seh() {
    // Only run the legacy WPAN_AppList fallback if live databinding capture failed;
    // when phone_home_obj is active, our multi-page databinding + clone engine owns PH-04 exclusively.
    if (g_st.phone_home_obj.load(std::memory_order_acquire) != nullptr) return;
    void* wpan = g_st.last_wpan_app_list.load(std::memory_order_acquire);
    if (!wpan) return;
    __try {
        if (ptr_readable(wpan, 0x180)) {
            move_phone_settings_tile_last(wpan);
        } else {
            g_st.last_wpan_app_list.store(nullptr, std::memory_order_release);
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        g_st.last_wpan_app_list.store(nullptr, std::memory_order_release);
    }
}

// ---------------------------------------------------------------------------
// UI-03: Pause Menu Root Depth Helpers & UI-27: Pause > Game Hook Helpers
// ---------------------------------------------------------------------------
inline void notify_pause_closed() {
    g_st.pause_at_root.store(false, std::memory_order_release);
    g_st.pause_submenu_depth.store(0, std::memory_order_release);
    g_st.last_pause_root_panel.store(nullptr, std::memory_order_release);
    g_st.game_menu_passthrough.store(false, std::memory_order_release);
}

inline void notify_pause_back_pressed() {
    int cur = g_st.pause_submenu_depth.load(std::memory_order_acquire);
    if (cur > 0) {
        int next = cur - 1;
        g_st.pause_submenu_depth.store(next, std::memory_order_release);
        g_st.last_submenu_back_ms.store(GetTickCount64(), std::memory_order_release);
        if (next == 0) {
            g_st.pause_at_root.store(true, std::memory_order_release);
        }
    }
}

inline bool is_at_pause_root() {
    if (!g_st.pause_at_root.load(std::memory_order_acquire)) return false;
    if (g_st.pause_submenu_depth.load(std::memory_order_acquire) > 0) return false;
    // Grace window right after backing out of a vanilla submenu so a single ESC never double-closes root!
    uint64_t now = GetTickCount64();
    uint64_t back_ms = g_st.last_submenu_back_ms.load(std::memory_order_acquire);
    if (back_ms > 0 && (now - back_ms) < 300u) return false;
    return true;
}

inline void set_game_menu_passthrough(bool v) {
    g_st.game_menu_passthrough.store(v, std::memory_order_release);
}

// ---------------------------------------------------------------------------
// PH-04: Live GTA VI 1.0.2.1 Phone Home Databinding Reorder Engine
// Captures the real `phone_home_apps` (`0x5AF9E133`/`0x910D6A0F`) databinding
// grid and guarantees stock `Settings` (`0xA4FEB6F7`) is ALWAYS the VERY LAST
// tile on the FINAL page across both single-page and multi-page phone grids!
// ---------------------------------------------------------------------------
inline bool read_db_class_hash(const void* obj, uint32_t& out_hash) {
    if (!obj || !ptr_readable(obj, 8)) return false;
    uint64_t hdr = (*reinterpret_cast<const uint64_t*>(obj)) & 0x00FFFFFFFFFFFFFFULL;
    if (hdr < 0x10000ULL || hdr > 0x00007FFFFFFFFFFFULL) return false;
    const void* hp = reinterpret_cast<const void*>(hdr + 0x18);
    if (!ptr_readable(hp, 4)) return false;
    out_hash = *reinterpret_cast<const uint32_t*>(hp);
    return true;
}

inline void* resolve_phone_tile_base(void* wrapper) {
    if (!wrapper || !ptr_readable(wrapper, 16)) return nullptr;
    uint32_t wh = 0;
    if (!read_db_class_hash(wrapper, wh) || wh != HASH_DB_PHONE_TILE_WRAPPER) return nullptr;
    void* td = *reinterpret_cast<void* const*>(static_cast<const uint8_t*>(wrapper) + 8);
    if (!td || !ptr_readable(td, 0x20)) return nullptr;
    uint32_t th = 0;
    if (!read_db_class_hash(td, th) || th != HASH_DB_PHONE_TILE_DATA) return nullptr;
    return static_cast<uint8_t*>(td) + 8; // tile_base: +0 app_id, +4 label, +8 icon_key, +0x10 enabled, +0x11 vis, +0x12 faded
}

inline PhoneTileSnapshot read_phone_tile(const void* tile_base) {
    PhoneTileSnapshot s{};
    const auto* p = static_cast<const uint8_t*>(tile_base);
    s.app_id     = *reinterpret_cast<const uint32_t*>(p + 0x00);
    s.label_hash = *reinterpret_cast<const uint32_t*>(p + 0x04);
    s.icon_key   = *reinterpret_cast<const uint64_t*>(p + 0x08);
    s.enabled    = *(p + 0x10);
    s.visible    = *(p + 0x11);
    s.faded      = *(p + 0x12);
    s.valid      = (s.app_id != 0);
    return s;
}

inline uint64_t compute_phone_grid_sig(const PhoneTileSnapshot* snaps, uint32_t count) {
    uint64_t sig = 14695981039346656037ULL;
    for (uint32_t i = 0; i < count; ++i) {
        sig = (sig ^ snaps[i].app_id) * 1099511628211ULL;
        sig = (sig ^ snaps[i].label_hash) * 1099511628211ULL;
        sig = (sig ^ (static_cast<uint64_t>(snaps[i].visible) | (static_cast<uint64_t>(snaps[i].faded) << 8))) * 1099511628211ULL;
    }
    return sig;
}

inline void write_phone_tile_quiet(void* tile_base, const PhoneTileSnapshot& s) {
    auto* p = static_cast<uint8_t*>(tile_base);
    *reinterpret_cast<uint32_t*>(p + 0x00) = s.app_id;
    *reinterpret_cast<uint32_t*>(p + 0x04) = s.label_hash;
    *reinterpret_cast<uint64_t*>(p + 0x08) = s.icon_key;
    *(p + 0x10) = s.enabled;
    *(p + 0x11) = s.visible;
    *(p + 0x12) = s.faded;
}

inline void write_phone_tile_and_notify(void* tile_base, const PhoneTileSnapshot& s) {
    write_phone_tile_quiet(tile_base, s);
    auto* p = static_cast<uint8_t*>(tile_base);

    if (g_st.game_base != 0) {
        using NotifyFieldFn = void(__fastcall*)(void*);
        auto notify = reinterpret_cast<NotifyFieldFn>(g_st.game_base + RVA_UI_NOTIFY_FIELD_CALLEE);
        static constexpr size_t kOffsets[5] = { 0x00, 0x08, 0x10, 0x04, 0x11 };
        for (size_t off : kOffsets) {
            notify(p + off);
        }
    }
}

// Read the exact currently rendered tiles from GTA VI's live phone_home_apps databinding grid.
inline bool read_live_phone_grid_seh(PhoneTileSnapshot out_snaps[32], uint32_t& out_count) {
    out_count = 0;
    void* home = g_st.phone_home_obj.load(std::memory_order_acquire);
    if (!home) return false;
    __try {
        if (!ptr_readable(home, 0x38)) return false;
        void* grid_holder = *reinterpret_cast<void* const*>(static_cast<const uint8_t*>(home) + 0x28);
        if (!grid_holder || !ptr_readable(grid_holder, 0x18)) return false;
        void* arr_header = *reinterpret_cast<void* const*>(static_cast<const uint8_t*>(grid_holder) + 0x08);
        uint32_t count = *reinterpret_cast<const uint32_t*>(static_cast<const uint8_t*>(grid_holder) + 0x10);
        if (!arr_header || count < 1 || count > 32 || !ptr_readable(arr_header, 0x28 + count * sizeof(void*))) {
            return false;
        }
        void* const* tiles_ptrs = reinterpret_cast<void* const*>(static_cast<const uint8_t*>(arr_header) + 0x28);
        for (uint32_t i = 0; i < count; ++i) {
            void* tb = resolve_phone_tile_base(tiles_ptrs[i]);
            if (!tb) return false;
            out_snaps[i] = read_phone_tile(tb);
        }
        out_count = count;
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        out_count = 0;
        return false;
    }
}

// Temporarily restore VISE's pristine pre-reorder tile layout across the 5us script-thread
// window of a VISE GameUI call (`phone_home_apps`, `phone_open_app`, `phone_app_add_clone`),
// keeping VISE's strict `[stock_count..count)` custom-app slot invariant 100% satisfied!
inline bool phone_grid_temp_restore_seh() {
    if (!g_st.vise_reordered_active) return false;
    void* home = g_st.phone_home_obj.load(std::memory_order_acquire);
    if (!home || g_st.orig_grid_count < 2 || g_st.orig_grid_count > 32) {
        g_st.vise_reordered_active = false;
        return false;
    }
    __try {
        if (!ptr_readable(home, 0x38)) { g_st.vise_reordered_active = false; return false; }
        void* grid_holder = *reinterpret_cast<void* const*>(static_cast<const uint8_t*>(home) + 0x28);
        if (!grid_holder || !ptr_readable(grid_holder, 0x18)) { g_st.vise_reordered_active = false; return false; }
        void* arr_header = *reinterpret_cast<void* const*>(static_cast<const uint8_t*>(grid_holder) + 0x08);
        uint32_t count = *reinterpret_cast<const uint32_t*>(static_cast<const uint8_t*>(grid_holder) + 0x10);
        if (!arr_header || count != g_st.orig_grid_count || !ptr_readable(arr_header, 0x28 + count * sizeof(void*))) {
            g_st.vise_reordered_active = false;
            return false;
        }
        void* const* tiles_ptrs = reinterpret_cast<void* const*>(static_cast<const uint8_t*>(arr_header) + 0x28);
        void* bases[32]{};
        PhoneTileSnapshot cur[32]{};
        for (uint32_t i = 0; i < count; ++i) {
            bases[i] = resolve_phone_tile_base(tiles_ptrs[i]);
            if (!bases[i]) { g_st.vise_reordered_active = false; return false; }
            cur[i] = read_phone_tile(bases[i]);
        }
        if (compute_phone_grid_sig(cur, count) != g_st.last_phone_grid_sig) {
            // VISE already turned pages or rebuilt the grid — do NOT touch it!
            g_st.vise_reordered_active = false;
            return false;
        }
        for (uint32_t i = 0; i < count; ++i) {
            write_phone_tile_quiet(bases[i], g_st.orig_grid_snaps[i]);
        }
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        g_st.vise_reordered_active = false;
        return false;
    }
}

inline void phone_grid_temp_reapply_seh() {
    void* home = g_st.phone_home_obj.load(std::memory_order_acquire);
    if (!home || g_st.orig_grid_count < 2 || g_st.orig_grid_count > 32) {
        g_st.vise_reordered_active = false;
        g_st.last_phone_grid_sig = 0;
        return;
    }
    __try {
        if (!ptr_readable(home, 0x38)) { g_st.vise_reordered_active = false; return; }
        void* grid_holder = *reinterpret_cast<void* const*>(static_cast<const uint8_t*>(home) + 0x28);
        if (!grid_holder || !ptr_readable(grid_holder, 0x18)) { g_st.vise_reordered_active = false; return; }
        void* arr_header = *reinterpret_cast<void* const*>(static_cast<const uint8_t*>(grid_holder) + 0x08);
        uint32_t count = *reinterpret_cast<const uint32_t*>(static_cast<const uint8_t*>(grid_holder) + 0x10);
        if (!arr_header || count != g_st.orig_grid_count || !ptr_readable(arr_header, 0x28 + count * sizeof(void*))) {
            g_st.vise_reordered_active = false;
            g_st.last_phone_grid_sig = 0;
            return;
        }
        void* const* tiles_ptrs = reinterpret_cast<void* const*>(static_cast<const uint8_t*>(arr_header) + 0x28);
        void* bases[32]{};
        PhoneTileSnapshot cur[32]{};
        for (uint32_t i = 0; i < count; ++i) {
            bases[i] = resolve_phone_tile_base(tiles_ptrs[i]);
            if (!bases[i]) { g_st.vise_reordered_active = false; return; }
            cur[i] = read_phone_tile(bases[i]);
        }
        if (compute_phone_grid_sig(cur, count) != g_st.orig_grid_sig) {
            // The guarded VISE call itself mutated/rebuilt the grid; let next tick re-evaluate cleanly.
            g_st.vise_reordered_active = false;
            g_st.last_phone_grid_sig = 0;
            return;
        }
        for (uint32_t i = 0; i < count; ++i) {
            write_phone_tile_quiet(bases[i], g_st.reordered_grid_snaps[i]);
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        g_st.vise_reordered_active = false;
        g_st.last_phone_grid_sig = 0;
    }
}

struct ScopedPhoneGridRestore {
    bool restored = false;
    ScopedPhoneGridRestore() { restored = phone_grid_temp_restore_seh(); }
    void discard() {
        restored = false;
        g_st.vise_reordered_active = false;
        g_st.last_phone_grid_sig = 0;
    }
    ~ScopedPhoneGridRestore() {
        if (restored) phone_grid_temp_reapply_seh();
    }
};

inline bool tick_phone_settings_order_seh(uint32_t page_index, uint32_t page_count, bool has_settings_clone) {
    void* home = g_st.phone_home_obj.load(std::memory_order_acquire);
    if (!home) return false;
    __try {
        if (!ptr_readable(home, 0x38)) {
            g_st.phone_home_obj.store(nullptr, std::memory_order_release);
            g_st.vise_reordered_active = false;
            return false;
        }
        void* grid_holder = *reinterpret_cast<void* const*>(static_cast<const uint8_t*>(home) + 0x28);
        if (!grid_holder || !ptr_readable(grid_holder, 0x18)) return false;
        void* arr_header = *reinterpret_cast<void* const*>(static_cast<const uint8_t*>(grid_holder) + 0x08);
        uint32_t count = *reinterpret_cast<const uint32_t*>(static_cast<const uint8_t*>(grid_holder) + 0x10);
        if (!arr_header || count < 1 || count > 32 || !ptr_readable(arr_header, 0x28 + count * sizeof(void*))) {
            return false;
        }
        void* const* tiles_ptrs = reinterpret_cast<void* const*>(static_cast<const uint8_t*>(arr_header) + 0x28);

        void* bases[32]{};
        PhoneTileSnapshot snaps[32]{};
        int settings_idx = -1;
        int last_vis = -1;
        int vis_count = 0;
        const uint32_t clone_id = g_st.phone_settings_clone_id.load(std::memory_order_acquire);

        for (uint32_t i = 0; i < count; ++i) {
            void* tb = resolve_phone_tile_base(tiles_ptrs[i]);
            if (!tb) return false;
            bases[i] = tb;
            snaps[i] = read_phone_tile(tb);
            if (snaps[i].visible != 0 && snaps[i].app_id != 0) {
                last_vis = static_cast<int>(i);
                ++vis_count;
            }
            if (snaps[i].visible != 0 &&
                (snaps[i].app_id == STOCK_PHONE_SETTINGS_TILE_ID ||
                 snaps[i].label_hash == STOCK_PHONE_SETTINGS_LBL_HASH ||
                 (clone_id != 0u && snaps[i].app_id == clone_id))) {
                settings_idx = static_cast<int>(i);
                if (!g_st.saved_settings_tile.valid) {
                    g_st.saved_settings_tile = snaps[i];
                    g_st.saved_settings_tile.enabled = 1;
                    g_st.saved_settings_tile.visible = 1;
                    g_st.saved_settings_tile.faded = 0;
                    if (snaps[i].icon_key != 0) {
                        g_st.phone_settings_icon_key.store(snaps[i].icon_key, std::memory_order_release);
                    }
                }
            }
        }

        if (vis_count == 0) return false;
        const uint64_t sig = compute_phone_grid_sig(snaps, count);
        if (sig == g_st.last_phone_grid_sig) return false;

        // Grid signature changed (fresh open or page turn) — clear stale restore buffer before deciding.
        g_st.vise_reordered_active = false;

        const bool is_multipage = (page_count > 1u);
        const bool is_last_page = (page_index + 1u >= std::max(1u, page_count));

        // Learn Page 1 baseline metadata whenever Settings appears on Page 1
        if (page_index == 0u && settings_idx >= 0 && snaps[0].app_id != 0) {
            if (g_st.page1_first_app_id == 0) {
                g_st.page1_first_app_id = snaps[0].app_id;
            }
            if (snaps[0].app_id == g_st.page1_first_app_id && static_cast<uint32_t>(settings_idx + 1) >= 8u &&
                static_cast<uint32_t>(settings_idx + 1) <= count) {
                g_st.page1_stock_count = static_cast<uint32_t>(settings_idx + 1);
            }
        }

        bool modified = false;

        if (is_multipage && !is_last_page && has_settings_clone) {
            // Multi-page non-final page (e.g. Page 1 of 2): VISE's native `phone_app_add_clone`
            // already placed Settings at the VERY LAST slot of the final page (Page 2), so
            // cleanly hide the duplicate stock Settings tile on Page 1 by shifting the trailing
            // custom tiles left into its slot and blanking the tail slot (zero middle gap!).
            if (settings_idx >= 0 && last_vis >= settings_idx && count >= 2) {
                for (uint32_t i = 0; i < count; ++i) g_st.orig_grid_snaps[i] = snaps[i];
                g_st.orig_grid_count = count;
                g_st.orig_grid_sig = sig;

                for (int i = settings_idx; i < last_vis; ++i) {
                    write_phone_tile_and_notify(bases[i], snaps[i + 1]);
                }
                PhoneTileSnapshot blank{};
                blank.app_id = 0;
                blank.label_hash = 0;
                blank.icon_key = 0;
                blank.enabled = 0;
                blank.visible = 0;
                blank.faded = 1;
                write_phone_tile_and_notify(bases[last_vis], blank);
                modified = true;
            }
        } else if (is_multipage && is_last_page && has_settings_clone) {
            // Final page of a multi-page phone (e.g. Page 2 of 2): our `phone_app_add_clone`
            // natively sits at `last_vis`, leaving VISE's grid 100% untouched & valid!
            // Defensive guard: only rotate if another custom app somehow landed after our clone.
            if (settings_idx >= 0 && settings_idx < last_vis && count >= 2) {
                for (uint32_t i = 0; i < count; ++i) g_st.orig_grid_snaps[i] = snaps[i];
                g_st.orig_grid_count = count;
                g_st.orig_grid_sig = sig;

                PhoneTileSnapshot st_copy = snaps[settings_idx];
                st_copy.enabled = 1; st_copy.visible = 1; st_copy.faded = 0;
                for (int i = settings_idx; i < last_vis; ++i) {
                    write_phone_tile_and_notify(bases[i], snaps[i + 1]);
                }
                write_phone_tile_and_notify(bases[last_vis], st_copy);
                modified = true;
            }
        } else if (settings_idx >= 0 && settings_idx < last_vis && count >= 2) {
            // Single-page phone (or fallback if clone API unavailable): rotate Settings to last visible slot!
            for (uint32_t i = 0; i < count; ++i) g_st.orig_grid_snaps[i] = snaps[i];
            g_st.orig_grid_count = count;
            g_st.orig_grid_sig = sig;

            PhoneTileSnapshot st_copy = g_st.saved_settings_tile.valid ? g_st.saved_settings_tile : snaps[settings_idx];
            st_copy.enabled = 1;
            st_copy.visible = 1;
            st_copy.faded = 0;
            for (int i = settings_idx; i < last_vis; ++i) {
                write_phone_tile_and_notify(bases[i], snaps[i + 1]);
            }
            write_phone_tile_and_notify(bases[last_vis], st_copy);
            modified = true;
        }

        if (modified) {
            ++g_st.phone_reorders_done;
            for (uint32_t i = 0; i < count; ++i) {
                g_st.reordered_grid_snaps[i] = read_phone_tile(bases[i]);
            }
            g_st.last_phone_grid_sig = compute_phone_grid_sig(g_st.reordered_grid_snaps, count);
            g_st.vise_reordered_active = true;

            if (g_st.phone_reorders_done <= 4 && g_st.host && g_st.host->log) {
                char buf[240];
                std::snprintf(buf, sizeof(buf),
                    "[ViceFix Phone] Reordered Settings (0x%08X) #%d: page=%u/%u clone=%d prev_slot=%d last_vis=%d",
                    STOCK_PHONE_SETTINGS_TILE_ID, g_st.phone_reorders_done,
                    page_index + 1u, std::max(1u, page_count), has_settings_clone ? 1 : 0, settings_idx, last_vis);
                vise_str_view_t s{buf, std::strlen(buf)};
                g_st.host->log(g_st.host->ctx, VISE_LOG_INFO, s);
            }
            return true;
        }
        g_st.last_phone_grid_sig = sig;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        g_st.phone_home_obj.store(nullptr, std::memory_order_release);
        g_st.vise_reordered_active = false;
    }
    return false;
}

inline void tick_phone_settings_order(uint32_t page_index, uint32_t page_count, bool has_settings_clone) {
    tick_phone_settings_order_seh(page_index, page_count, has_settings_clone);
    ensure_phone_settings_last_seh();
}

inline void capture_phone_home_from_reg_seh(uint32_t obj_hash, void** p_obj_ptr) {
    if (obj_hash != HASH_DB_PHONE_HOME_OBJ || !p_obj_ptr) return;
    __try {
        if (!ptr_readable(p_obj_ptr, 8)) return;
        void* obj_ptr = *p_obj_ptr;
        if (!obj_ptr) return;
        uint32_t cls_hash = 0;
        if (!read_db_class_hash(obj_ptr, cls_hash) || cls_hash != HASH_DB_PHONE_HOME_CLASS) return;
        void* home = static_cast<uint8_t*>(obj_ptr) + 8;
        g_st.phone_home_obj.store(home, std::memory_order_release);
        g_st.vise_reordered_active = false;
        g_st.last_phone_grid_sig = 0;
        if (!g_st.logged_phone_db_once && g_st.host && g_st.host->log) {
            g_st.logged_phone_db_once = true;
            char buf[160];
            std::snprintf(buf, sizeof(buf),
                "[ViceFix Phone] Captured live phone_home_apps databinding object home=%p", home);
            vise_str_view_t s{buf, std::strlen(buf)};
            g_st.host->log(g_st.host->ctx, VISE_LOG_INFO, s);
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) {}
}

inline void clear_phone_home_from_unreg_seh(void** p_obj_ptr) {
    void* cur = g_st.phone_home_obj.load(std::memory_order_acquire);
    if (!cur || !p_obj_ptr) return;
    __try {
        if (!ptr_readable(p_obj_ptr, 8)) return;
        void* obj_ptr = *p_obj_ptr;
        if (obj_ptr && (obj_ptr == cur || static_cast<uint8_t*>(obj_ptr) + 8 == cur)) {
            g_st.phone_home_obj.store(nullptr, std::memory_order_release);
            g_st.vise_reordered_active = false;
            g_st.last_phone_grid_sig = 0;
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) {}
}

using DbRegisterCalleeFn   = void(__fastcall*)(uint32_t obj_hash, void** p_obj_ptr);
using DbUnregisterCalleeFn = void(__fastcall*)(void** p_obj_ptr);

inline void __fastcall detour_db_register_callee(uint32_t obj_hash, void** p_obj_ptr) {
    if (g_st.orig_db_reg) {
        reinterpret_cast<DbRegisterCalleeFn>(g_st.orig_db_reg)(obj_hash, p_obj_ptr);
    }
    capture_phone_home_from_reg_seh(obj_hash, p_obj_ptr);
}

inline void __fastcall detour_db_unregister_callee(void** p_obj_ptr) {
    clear_phone_home_from_unreg_seh(p_obj_ptr);
    if (g_st.orig_db_unreg) {
        reinterpret_cast<DbUnregisterCalleeFn>(g_st.orig_db_unreg)(p_obj_ptr);
    }
}

inline bool subtree_has_hash(const void* node, uint32_t target_hash, int depth) {
    if (!node || depth < 0 || !ptr_readable(node, 0xB0)) return false;
    if (object_has_hash(node, target_hash)) return true;
    if (depth == 0 || !ptr_readable(node, 0x180)) return false;
    uint32_t cnt = *reinterpret_cast<const uint32_t*>(static_cast<const uint8_t*>(node) + 0x16C);
    void* const* arr = *reinterpret_cast<void* const* const*>(static_cast<const uint8_t*>(node) + 0x170);
    if (!arr || cnt == 0 || cnt > 64 || !ptr_readable(arr, cnt * sizeof(void*))) return false;
    for (uint32_t i = 0; i < cnt; ++i) {
        if (subtree_has_hash(arr[i], target_hash, depth - 1)) return true;
    }
    return false;
}

inline bool is_settings_screen_widget(void* container, void* widget) {
    if (container && (object_has_hash(container, HASH_PAN_SETTINGS_PAGE_HOST) ||
                      object_has_hash(container, HASH_MV_SETTINGS_HOST) ||
                      object_has_hash(container, HASH_SETTINGS_APP_HOST))) {
        return true;
    }
    return subtree_has_hash(widget, HASH_PAN_SETTINGS_PAGE_HOST, 2) ||
           subtree_has_hash(widget, HASH_MV_SETTINGS_HOST, 2) ||
           subtree_has_hash(widget, HASH_PAN_CUSTOM_INFO_PANEL, 3) ||
           subtree_has_hash(widget, HASH_PRE_COMMON_INFO_PANEL, 3) ||
           subtree_has_hash(widget, HASH_SETTINGS_MAIN_SCREEN, 2) ||
           subtree_has_hash(widget, HASH_SETTINGS_APP_HOST, 2) ||
           object_has_hash(widget, HASH_SCRN_SETTINGS_MENU);
}

inline bool is_game_save_screen_widget(void* container, void* widget) {
    static const uint32_t h_scrn_game     = joaat_lower("SCRN_GameMenu");
    static const uint32_t h_scrn_save     = joaat_lower("SCRN_SaveGame");
    static const uint32_t h_scrn_saveload = joaat_lower("SCRN_SaveLoad");
    static const uint32_t h_pan_game_host = joaat_lower("PAN_Game_Page_Host");
    if (container && (object_has_hash(container, HASH_STACK_NAV_SAVEGAME_INDEX) ||
                      object_has_hash(container, HASH_MV_SAVELOAD_GAME) ||
                      object_has_hash(container, HASH_SAVEGAME_APP_HOST))) {
        return true;
    }
    return subtree_has_hash(widget, HASH_STACK_NAV_SAVEGAME_INDEX, 3) ||
           subtree_has_hash(widget, HASH_MV_SAVELOAD_GAME, 3) ||
           subtree_has_hash(widget, HASH_SCRN_SAVELOADGAME, 3) ||
           subtree_has_hash(widget, HASH_PREFAB_LIST_SAVE, 3) ||
           subtree_has_hash(widget, HASH_PREFAB_LIST_LOAD, 3) ||
           subtree_has_hash(widget, HASH_OPTS_SUB_SAVEGAME_INDEX, 2) ||
           subtree_has_hash(widget, HASH_SAVEGAME_MAIN, 2) ||
           subtree_has_hash(widget, HASH_SAVEGAME_APP_HOST, 2) ||
           object_has_hash(widget, h_scrn_game) ||
           object_has_hash(widget, h_scrn_save) ||
           object_has_hash(widget, h_scrn_saveload) ||
           object_has_hash(widget, h_pan_game_host);
}

inline bool is_any_pause_submenu_widget(void* container, void* widget) {
    static const uint32_t h_scrn_map   = joaat_lower("SCRN_MapMenu");
    static const uint32_t h_scrn_store = joaat_lower("SCRN_StoreMenu");
    static const uint32_t h_scrn_photo = joaat_lower("SCRN_PhotoMode");
    static const uint32_t h_scrn_help  = joaat_lower("SCRN_HelpMenu");
    static const uint32_t h_scrn_quit  = joaat_lower("SCRN_QuitMenu");
    static const uint32_t h_scrn_stats = joaat_lower("SCRN_StatsMenu");
    if (container && object_has_hash(container, HASH_PAUSE_APP_HOST)) return true;
    return is_settings_screen_widget(container, widget) ||
           object_has_hash(widget, HASH_MISSION_INFO_PANEL) ||
           is_game_save_screen_widget(container, widget) ||
           object_has_hash(widget, h_scrn_map) ||
           object_has_hash(widget, h_scrn_store) ||
           object_has_hash(widget, h_scrn_photo) ||
           object_has_hash(widget, h_scrn_help) ||
           object_has_hash(widget, h_scrn_quit) ||
           object_has_hash(widget, h_scrn_stats);
}

inline void process_pause_widget_seh(void* container, void* widget) {
    __try {
        bool was_root_panel = walk_and_patch_pause_panel(widget, 0);
        // Once the live phone grid owns the ordering, skip the legacy
        // tree walk altogether, including its recursive Settings search.
        if (!g_st.phone_home_obj.load(std::memory_order_acquire)) {
            if (container && ptr_readable(container, 0x180) &&
                (object_has_hash(container, HASH_WPAN_APP_LIST) || is_phone_settings_tile(widget, 0))) {
                g_st.last_wpan_app_list.store(container, std::memory_order_release);
            }
            walk_and_find_phone_applist(widget, 0);
        }

        uint64_t now = GetTickCount64();
        uint64_t root_ms = g_st.last_pause_root_ms.load(std::memory_order_relaxed);
        if (!was_root_panel && root_ms > 0 && (now - root_ms) > 350u) {
            if (is_settings_screen_widget(container, widget)) {
                uint64_t prev = g_st.last_settings_attach_ms.load(std::memory_order_relaxed);
                if ((now - prev) > 450u) {
                    g_st.last_settings_attach_ms.store(now, std::memory_order_release);
                    g_st.settings_attach_count.fetch_add(1, std::memory_order_release);
                }
            }
            if (!g_st.game_menu_passthrough.load(std::memory_order_acquire) && is_game_save_screen_widget(container, widget)) {
                uint64_t prev = g_st.last_game_attach_ms.load(std::memory_order_relaxed);
                if ((now - prev) > 450u) {
                    g_st.last_game_attach_ms.store(now, std::memory_order_release);
                    g_st.game_attach_count.fetch_add(1, std::memory_order_release);
                    g_st.block_game_input.store(true, std::memory_order_release);
                }
            }
            if (is_any_pause_submenu_widget(container, widget)) {
                uint64_t prev_sub = g_st.last_submenu_attach_ms.load(std::memory_order_relaxed);
                if ((now - prev_sub) > 250u) {
                    g_st.last_submenu_attach_ms.store(now, std::memory_order_release);
                    g_st.pause_at_root.store(false, std::memory_order_release);
                    int d = g_st.pause_submenu_depth.load(std::memory_order_relaxed);
                    if (d < 8) g_st.pause_submenu_depth.store(d + 1, std::memory_order_release);
                }
            }
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) {}
}

using SettingsAddTabFn = void(__fastcall*)(void* self, const uint32_t* p_tab_hash, uint32_t label_hash, uint32_t grp, uint32_t unk5);

inline void __fastcall detour_settings_add_tab(void* self, const uint32_t* p_tab_hash, uint32_t label_hash, uint32_t grp, uint32_t unk5) {
    uint32_t tab_h = 0;
    __try {
        if (p_tab_hash && ptr_readable(p_tab_hash, sizeof(uint32_t))) {
            tab_h = *p_tab_hash;
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) { tab_h = 0; }

    if (g_st.orig_settings_add_tab) {
        reinterpret_cast<SettingsAddTabFn>(g_st.orig_settings_add_tab)(self, p_tab_hash, label_hash, grp, unk5);
    }

    // Stock GTA VI Pause > Settings always registers tab 0x1B243ADF (Control Scheme) first;
    // custom VISE Settings Pages (Pause > Mods) register 0x4C4155xx and never 0x1B243ADF.
    if (tab_h == HASH_STOCK_SETTINGS_TAB0) {
        uint64_t now = GetTickCount64();
        uint64_t prev = g_st.last_settings_attach_ms.load(std::memory_order_relaxed);
        if ((now - prev) > 450u) {
            g_st.last_settings_attach_ms.store(now, std::memory_order_release);
            g_st.settings_attach_count.fetch_add(1, std::memory_order_release);
            g_st.pause_at_root.store(false, std::memory_order_release);
            int d = g_st.pause_submenu_depth.load(std::memory_order_relaxed);
            if (d < 8) g_st.pause_submenu_depth.store(d + 1, std::memory_order_release);
            // Block GameInput on the exact microsecond Settings attaches so zero held/queued keys
            // can leak into Rockstar's Control Scheme screen before our overlay opens!
            if (!g_st.settings_passthrough.load(std::memory_order_acquire)) {
                g_st.block_game_input.store(true, std::memory_order_release);
            }
        }
    }
}

// ---------------------------------------------------------------------------
// Hermetic GameInput COM Reading Stub (zeroes gamepad + keyboard input while
// any VicePlus DX12 overlay is open, and injects a crisp B/Back edge on close)
// ---------------------------------------------------------------------------
struct GameInputGamepadStateRaw {
    uint32_t buttons;
    float    leftTrigger;
    float    rightTrigger;
    float    leftThumbstickX;
    float    leftThumbstickY;
    float    rightThumbstickX;
    float    rightThumbstickY;
};

inline uint64_t __fastcall fake_gi_noop(void*) { return 0; }
inline uint32_t __fastcall fake_gi_addref(void*) { return 2; }
inline uint32_t __fastcall fake_gi_release(void*) { return 1; }
inline uint32_t __fastcall fake_gi_get_kind(void*) { return 0x00040000u; } // GameInputKindGamepad
inline uint64_t __fastcall fake_gi_get_ts(void*) { return GetTickCount64() * 1000ULL; }
inline bool __fastcall fake_gi_get_gamepad_state(void*, GameInputGamepadStateRaw* out_st) {
    if (!out_st) return false;
    std::memset(out_st, 0, sizeof(*out_st));
    uint64_t now = GetTickCount64();
    if (!g_st.block_game_input.load(std::memory_order_acquire) &&
        now < g_st.inject_b_press_until_ms.load(std::memory_order_acquire)) {
        out_st->buttons = 0x00000008u; // GameInputGamepadB (Back / Cancel)
    }
    return true;
}

struct FakeGamepadReadingObj {
    void* const* vtbl;
};

inline void* get_fake_gamepad_reading() {
    static void* const kVtbl[40] = {
        reinterpret_cast<void*>(&fake_gi_noop),             // +0x00 QueryInterface
        reinterpret_cast<void*>(&fake_gi_addref),           // +0x08 AddRef
        reinterpret_cast<void*>(&fake_gi_release),          // +0x10 Release
        reinterpret_cast<void*>(&fake_gi_noop),             // +0x18
        reinterpret_cast<void*>(&fake_gi_get_kind),         // +0x20 GetInputKind
        reinterpret_cast<void*>(&fake_gi_noop),             // +0x28 GetSequenceNumber
        reinterpret_cast<void*>(&fake_gi_get_ts),           // +0x30 GetTimestamp
        reinterpret_cast<void*>(&fake_gi_noop),             // +0x38 GetDevice
        reinterpret_cast<void*>(&fake_gi_noop),             // +0x40
        reinterpret_cast<void*>(&fake_gi_noop),             // +0x48
        reinterpret_cast<void*>(&fake_gi_noop),             // +0x50
        reinterpret_cast<void*>(&fake_gi_noop),             // +0x58
        reinterpret_cast<void*>(&fake_gi_noop),             // +0x60
        reinterpret_cast<void*>(&fake_gi_noop),             // +0x68
        reinterpret_cast<void*>(&fake_gi_noop),             // +0x70
        reinterpret_cast<void*>(&fake_gi_noop),             // +0x78
        reinterpret_cast<void*>(&fake_gi_noop),             // +0x80
        reinterpret_cast<void*>(&fake_gi_noop),             // +0x88
        reinterpret_cast<void*>(&fake_gi_noop),             // +0x90
        reinterpret_cast<void*>(&fake_gi_noop),             // +0x98
        reinterpret_cast<void*>(&fake_gi_noop),             // +0xA0
        reinterpret_cast<void*>(&fake_gi_noop),             // +0xA8
        reinterpret_cast<void*>(&fake_gi_get_gamepad_state),// +0xB0 GetGamepadState
        reinterpret_cast<void*>(&fake_gi_noop),             // +0xB8
        reinterpret_cast<void*>(&fake_gi_noop),             // +0xC0
        reinterpret_cast<void*>(&fake_gi_noop),             // +0xC8
        reinterpret_cast<void*>(&fake_gi_noop),             // +0xD0
        reinterpret_cast<void*>(&fake_gi_noop),             // +0xD8
        reinterpret_cast<void*>(&fake_gi_noop),             // +0xE0
        reinterpret_cast<void*>(&fake_gi_noop),             // +0xE8
        reinterpret_cast<void*>(&fake_gi_noop),             // +0xF0
        reinterpret_cast<void*>(&fake_gi_noop),             // +0xF8
        reinterpret_cast<void*>(&fake_gi_noop),             // +0x100
        reinterpret_cast<void*>(&fake_gi_noop),             // +0x108
        reinterpret_cast<void*>(&fake_gi_noop),             // +0x110
        reinterpret_cast<void*>(&fake_gi_noop),             // +0x118
        reinterpret_cast<void*>(&fake_gi_noop),             // +0x120
        reinterpret_cast<void*>(&fake_gi_noop),             // +0x128
        reinterpret_cast<void*>(&fake_gi_noop),             // +0x130
        reinterpret_cast<void*>(&fake_gi_noop),             // +0x138
    };
    static FakeGamepadReadingObj s_obj{ kVtbl };
    return &s_obj;
}

inline void set_game_input_blocked(bool blocked) {
    g_st.block_game_input.store(blocked, std::memory_order_release);
}

inline void set_settings_passthrough(bool allow) {
    g_st.settings_passthrough.store(allow, std::memory_order_release);
    if (allow) g_st.block_game_input.store(false, std::memory_order_release);
}

inline void trigger_clean_gameinput_back() {
    uint64_t now = GetTickCount64();
    g_st.inject_b_press_until_ms.store(now + 95u, std::memory_order_release);
    g_st.inject_b_release_until_ms.store(now + 215u, std::memory_order_release);
    g_st.block_game_input.store(false, std::memory_order_release);
}

inline void drain_gameinput_briefly(uint64_t ms = 190u) {
    uint64_t now = GetTickCount64();
    g_st.inject_b_press_until_ms.store(0u, std::memory_order_release);
    g_st.inject_b_release_until_ms.store(now + ms, std::memory_order_release);
    g_st.block_game_input.store(false, std::memory_order_release);
}

inline bool is_gameinput_override_active() {
    if (g_st.block_game_input.load(std::memory_order_acquire)) return true;
    uint64_t rel = g_st.inject_b_release_until_ms.load(std::memory_order_acquire);
    return rel != 0 && GetTickCount64() < rel;
}

using GiGetCurPadFn  = void(__fastcall*)(void* dev, void** out_reading);
using GiGetNextPadFn = void(__fastcall*)(void* dev, void** out_reading, void* prev_reading);
using GiPollKbFn     = void(__fastcall*)();

inline void __fastcall detour_gi_get_cur_pad(void* dev, void** out_reading) {
    if (out_reading && is_gameinput_override_active()) {
        *out_reading = get_fake_gamepad_reading();
        return;
    }
    if (g_st.orig_gi_cur_pad) {
        reinterpret_cast<GiGetCurPadFn>(g_st.orig_gi_cur_pad)(dev, out_reading);
    }
}

inline void __fastcall detour_gi_get_next_pad(void* dev, void** out_reading, void* prev_reading) {
    if (out_reading && is_gameinput_override_active()) {
        *out_reading = nullptr;
        return;
    }
    if (g_st.orig_gi_next_pad) {
        reinterpret_cast<GiGetNextPadFn>(g_st.orig_gi_next_pad)(dev, out_reading, prev_reading);
    }
}

inline void zero_kb_tables_seh() {
    __try {
        if (g_st.game_base) {
            std::memset(reinterpret_cast<void*>(g_st.game_base + RVA_KB_STATE_CUR), 0, 256);
            std::memset(reinterpret_cast<void*>(g_st.game_base + RVA_KB_STATE_DBL), 0, 512);
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) {}
}

inline void __fastcall detour_gi_poll_keyboard() {
    if (g_st.orig_gi_poll_kb) {
        reinterpret_cast<GiPollKbFn>(g_st.orig_gi_poll_kb)();
    }
    if (is_gameinput_override_active()) {
        zero_kb_tables_seh();
    }
}

using PostAttachInsertFn = uint64_t(__fastcall*)(void* container, void* widget, uint32_t index);

inline uint64_t __fastcall detour_post_attach_insert(void* container, void* widget, uint32_t index) {
    if (widget) process_pause_widget_seh(container, widget);
    uint64_t ret = 0;
    if (g_st.orig_post_attach) {
        ret = reinterpret_cast<PostAttachInsertFn>(g_st.orig_post_attach)(container, widget, index);
    }
    if (container && g_st.last_wpan_app_list.load(std::memory_order_relaxed) == container) {
        ensure_phone_settings_last_seh();
    }
    return ret;
}

inline bool install(const vise_host_api_v1* host, uint64_t game_base) {
    if (g_st.installed || !host || !host->register_hook || game_base == 0) return g_st.installed;
    g_st.host = host;
    g_st.game_base = game_base;
    g_st.logged_once = false;

    auto res = vicefix_aob::resolve_rva(
        static_cast<uintptr_t>(game_base), RVA_POST_ATTACH_INSERT,
        kExpectedPostAttach, sizeof(kExpectedPostAttach), kAobPostAttach);
    if (res.kind == vicefix_aob::ResolveKind::NotFound || res.rva == 0) {
        return false;
    }

    vise_hook_desc_v1 d1{};
    d1.size = sizeof(d1);
    d1.target_rva = res.rva;
    d1.detour = reinterpret_cast<void*>(&detour_post_attach_insert);
    d1.original = &g_st.orig_post_attach;
    if (res.kind != vicefix_aob::ResolveKind::AlreadyHookedAtHint) {
        d1.expected = kExpectedPostAttach;
        d1.expected_len = sizeof(kExpectedPostAttach);
    }

    g_st.installed = (host->register_hook(host->ctx, &d1, &g_st.hook_attach) == VISE_OK);

    // PH-04: Hook the clean, UNHOOKED internal callees of DATABINDING::_REGISTER_OBJECT (+0x59D4340)
    // and _UNREGISTER_OBJECT (+0x1A1B1C0) so VISE never refuses our hooks (VISE detours the outer
    // native wrappers at +0x44CCEE0 / +0x44CE460, leaving these callees 100% pristine!).
    vise_hook_desc_v1 d_reg{};
    d_reg.size = sizeof(d_reg);
    d_reg.target_rva = RVA_DB_REGISTER_CALLEE;
    d_reg.detour = reinterpret_cast<void*>(&detour_db_register_callee);
    d_reg.original = &g_st.orig_db_reg;
    d_reg.expected = kExpectedDbRegCallee;
    d_reg.expected_len = sizeof(kExpectedDbRegCallee);
    host->register_hook(host->ctx, &d_reg, &g_st.hook_db_reg);

    vise_hook_desc_v1 d_unreg{};
    d_unreg.size = sizeof(d_unreg);
    d_unreg.target_rva = RVA_DB_UNREGISTER_CALLEE;
    d_unreg.detour = reinterpret_cast<void*>(&detour_db_unregister_callee);
    d_unreg.original = &g_st.orig_db_unreg;
    d_unreg.expected = kExpectedDbUnregCallee;
    d_unreg.expected_len = sizeof(kExpectedDbUnregCallee);
    host->register_hook(host->ctx, &d_unreg, &g_st.hook_db_unreg);

    // Deterministic stock Pause > Settings detector via unhooked settings_pages.add_tab (+0x023A5790)
    vise_hook_desc_v1 d_stab{};
    d_stab.size = sizeof(d_stab);
    d_stab.target_rva = RVA_SETTINGS_ADD_TAB;
    d_stab.detour = reinterpret_cast<void*>(&detour_settings_add_tab);
    d_stab.original = &g_st.orig_settings_add_tab;
    d_stab.expected = kExpectedSettingsAddTab;
    d_stab.expected_len = sizeof(kExpectedSettingsAddTab);
    if (host->register_hook(host->ctx, &d_stab, &g_st.hook_settings_add_tab) == VISE_OK && host->log) {
        static const char kLog[] = "[VicePlus PauseMenu] Hooked settings_pages.add_tab (+0x023A5790) for unified Pause > Settings";
        vise_str_view_t s{kLog, sizeof(kLog) - 1};
        host->log(host->ctx, VISE_LOG_INFO, s);
    }

    // Hermetic GameInput pad + keyboard isolation while custom VicePlus DX12 overlays are open
    int gi_ok = 0;
    {
        vise_hook_desc_v1 d_cur{};
        d_cur.size = sizeof(d_cur);
        d_cur.target_rva = RVA_GAMEINPUT_GET_CUR_PAD;
        d_cur.detour = reinterpret_cast<void*>(&detour_gi_get_cur_pad);
        d_cur.original = &g_st.orig_gi_cur_pad;
        d_cur.expected = kExpectedGameInputGetCurPad;
        d_cur.expected_len = sizeof(kExpectedGameInputGetCurPad);
        if (host->register_hook(host->ctx, &d_cur, &g_st.hook_gi_cur_pad) == VISE_OK) ++gi_ok;

        vise_hook_desc_v1 d_nxt{};
        d_nxt.size = sizeof(d_nxt);
        d_nxt.target_rva = RVA_GAMEINPUT_GET_NEXT_PAD;
        d_nxt.detour = reinterpret_cast<void*>(&detour_gi_get_next_pad);
        d_nxt.original = &g_st.orig_gi_next_pad;
        d_nxt.expected = kExpectedGameInputGetNextPad;
        d_nxt.expected_len = sizeof(kExpectedGameInputGetNextPad);
        if (host->register_hook(host->ctx, &d_nxt, &g_st.hook_gi_next_pad) == VISE_OK) ++gi_ok;

        vise_hook_desc_v1 d_kb{};
        d_kb.size = sizeof(d_kb);
        d_kb.target_rva = RVA_GAMEINPUT_POLL_KEYBOARD;
        d_kb.detour = reinterpret_cast<void*>(&detour_gi_poll_keyboard);
        d_kb.original = &g_st.orig_gi_poll_kb;
        d_kb.expected = kExpectedGameInputPollKb;
        d_kb.expected_len = sizeof(kExpectedGameInputPollKb);
        if (host->register_hook(host->ctx, &d_kb, &g_st.hook_gi_poll_kb) == VISE_OK) ++gi_ok;
    }
    if (gi_ok == 3 && host->log) {
        static const char kGiLog[] = "[VicePlus Input] Installed hermetic GameInput pad+keyboard isolation hooks (3/3)";
        vise_str_view_t s{kGiLog, sizeof(kGiLog) - 1};
        host->log(host->ctx, VISE_LOG_INFO, s);
    }

    return g_st.installed;
}

inline void shutdown(const vise_host_api_v1* host) {
    g_st.block_game_input.store(false, std::memory_order_release);
    g_st.inject_b_press_until_ms.store(0, std::memory_order_release);
    g_st.inject_b_release_until_ms.store(0, std::memory_order_release);
    if (host && host->unregister_hook) {
        if (vise_handle_valid(g_st.hook_attach)) host->unregister_hook(host->ctx, g_st.hook_attach);
        if (vise_handle_valid(g_st.hook_db_reg)) host->unregister_hook(host->ctx, g_st.hook_db_reg);
        if (vise_handle_valid(g_st.hook_db_unreg)) host->unregister_hook(host->ctx, g_st.hook_db_unreg);
        if (vise_handle_valid(g_st.hook_settings_add_tab)) host->unregister_hook(host->ctx, g_st.hook_settings_add_tab);
        if (vise_handle_valid(g_st.hook_gi_cur_pad)) host->unregister_hook(host->ctx, g_st.hook_gi_cur_pad);
        if (vise_handle_valid(g_st.hook_gi_next_pad)) host->unregister_hook(host->ctx, g_st.hook_gi_next_pad);
        if (vise_handle_valid(g_st.hook_gi_poll_kb)) host->unregister_hook(host->ctx, g_st.hook_gi_poll_kb);
    }
    g_st.installed = false;
    g_st.hook_attach = vise_handle_t{};
    g_st.hook_db_reg = vise_handle_t{};
    g_st.hook_db_unreg = vise_handle_t{};
    g_st.hook_settings_add_tab = vise_handle_t{};
    g_st.hook_gi_cur_pad = vise_handle_t{};
    g_st.hook_gi_next_pad = vise_handle_t{};
    g_st.hook_gi_poll_kb = vise_handle_t{};
    g_st.phone_home_obj.store(nullptr, std::memory_order_release);
}

} // namespace vicefix_pm
