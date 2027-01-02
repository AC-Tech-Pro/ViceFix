#pragma once
// VicePlus Native RAGE9 HD Texture Residency Manager (`vicefix_hd_textures.hpp`)
//
// Why this exists:
//   `vise-textures.asi` pins custom `.dgtex` textures via GTA VI's texture-set API
//   at tier 0 (base mips only = piece 0, 128x128 for 1024px BC7 textures). Because
//   RAGE9's streaming feedback never upgrades dynamically-added `.dgtex` keys beyond
//   tier 0 on its own, custom 1024x1024 / 2048x2048 textures stay stuck at 128x128.
//
//   This module scans `<vise_root>/mods/textures/**/*.dgtex` for multi-piece added
//   textures, waits for `vise-textures.asi` + GTA VI to register each pool's keys,
//   and requests tier 3 (full mip 0) residency on GTA VI 1.0.2.1 using the verified
//   texture-set entry points with strict prologue + SEH guards, releasing cleanly on
//   plugin shutdown.

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <map>
#include <string>
#include <vector>

#include "vise.h"

namespace vicefix_hdtex {

namespace fs = std::filesystem;

struct TextureSpan {
    const uint64_t* keys;
    uint32_t count;
    uint32_t pad;
};

using FindTextureFn       = void*   (__fastcall*)(uint64_t key64);
using RequestTextureSetFn = void    (__fastcall*)(uint32_t* out_handle, const TextureSpan* span, uint8_t tier, uint8_t prio, uint8_t sync);
using IsLoadedFn          = uint8_t (__fastcall*)(uint32_t handle);
using ReleaseTextureSetFn = void    (__fastcall*)(uint32_t* handle);

struct PoolGroup {
    std::string pool_rel;
    std::vector<uint64_t> keys;
    uint32_t handle = 0x80000000u;
    bool requested = false;
    bool loaded = false;
    bool failed = false;
};

struct State {
    bool initialized = false;
    bool resolved = false;
    bool unsupported = false;
    uintptr_t game_base = 0;
    uint64_t last_probe_ms = 0;
    FindTextureFn fn_find = nullptr;
    RequestTextureSetFn fn_request = nullptr;
    IsLoadedFn fn_is_loaded = nullptr;
    ReleaseTextureSetFn fn_release = nullptr;
    std::vector<PoolGroup> groups;
};

static State g_st;

inline bool check_bytes_readable(uintptr_t addr, const uint8_t* expected, size_t n) {
    if (addr == 0) return false;
    MEMORY_BASIC_INFORMATION mbi{};
    if (VirtualQuery(reinterpret_cast<const void*>(addr), &mbi, sizeof(mbi)) == 0) return false;
    if (mbi.State != MEM_COMMIT) return false;
    const DWORD prot = mbi.Protect & 0xFFu;
    if (prot == PAGE_NOACCESS || (mbi.Protect & PAGE_GUARD)) return false;
    if (addr + n > reinterpret_cast<uintptr_t>(mbi.BaseAddress) + mbi.RegionSize) return false;
    return std::memcmp(reinterpret_cast<const void*>(addr), expected, n) == 0;
}

inline bool safe_read_u64(uintptr_t addr, uint64_t& out) {
    if (addr == 0) return false;
    MEMORY_BASIC_INFORMATION mbi{};
    if (VirtualQuery(reinterpret_cast<const void*>(addr), &mbi, sizeof(mbi)) == 0) return false;
    if (mbi.State != MEM_COMMIT) return false;
    const DWORD prot = mbi.Protect & 0xFFu;
    if (prot == PAGE_NOACCESS || (mbi.Protect & PAGE_GUARD)) return false;
    if (addr + 8 > reinterpret_cast<uintptr_t>(mbi.BaseAddress) + mbi.RegionSize) return false;
    std::memcpy(&out, reinterpret_cast<const void*>(addr), sizeof(out));
    return true;
}

inline bool seh_all_keys_registered(FindTextureFn fn, const uint64_t* keys, size_t n) {
    __try {
        for (size_t i = 0; i < n; ++i) {
            if (fn(keys[i]) == nullptr) return false;
        }
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

inline bool seh_request_set(RequestTextureSetFn fn, uint32_t* handle, const TextureSpan* span, uint8_t tier, uint8_t prio) {
    __try {
        fn(handle, span, tier, prio, 0u);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

inline bool seh_is_loaded(IsLoadedFn fn, uint32_t handle, bool& out_loaded) {
    __try {
        out_loaded = (fn(handle) != 0);
        return true;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        out_loaded = false;
        return false;
    }
}

inline void seh_release_set(ReleaseTextureSetFn fn, uint32_t* handle) {
    __try {
        if (fn && handle && ((*handle) & 0x1FFFFFFFu) != 0u) {
            fn(handle);
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) {
    }
    if (handle) *handle = 0x80000000u;
}

inline void log_info(const vise_host_api_v1* host, const std::string& msg) {
    if (host && host->log) {
        vise_str_view_t s{ msg.data(), msg.size() };
        host->log(host->ctx, VISE_LOG_INFO, s);
    }
}

inline void init(uintptr_t game_base, const fs::path& vise_root, const vise_host_api_v1* host) {
    if (g_st.initialized) return;
    g_st.initialized = true;
    g_st.game_base = game_base;
    if (game_base == 0) {
        g_st.unsupported = true;
        return;
    }

    // Verify exact GTA VI 1.0.2.1 function prologues before ever calling into game code.
    static constexpr uint8_t kFindSig[]    = { 0x56, 0x48, 0x83, 0xEC, 0x20 };
    static constexpr uint8_t kReqSig[]     = { 0x41, 0x56, 0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xEC, 0x30 };
    static constexpr uint8_t kLoadedSig[]  = { 0x48, 0x8B, 0x05, 0xC1, 0xD4, 0xA8, 0x04 };
    static constexpr uint8_t kReleaseSig[] = { 0x56, 0x48, 0x83, 0xEC, 0x20 };

    const uintptr_t p_find    = game_base + 0x4F66960ull;
    const uintptr_t p_req     = game_base + 0x02EAEB0ull;
    const uintptr_t p_loaded  = game_base + 0x4E3EE00ull;
    const uintptr_t p_release = game_base + 0x4E3AF50ull;

    if (!check_bytes_readable(p_find, kFindSig, sizeof(kFindSig)) ||
        !check_bytes_readable(p_req, kReqSig, sizeof(kReqSig)) ||
        !check_bytes_readable(p_loaded, kLoadedSig, sizeof(kLoadedSig)) ||
        !check_bytes_readable(p_release, kReleaseSig, sizeof(kReleaseSig))) {
        g_st.unsupported = true;
        log_info(host, "[ViceFix HDTex] Texture-set entry points did not match GTA VI 1.0.2.1; standby.");
        return;
    }

    g_st.fn_find      = reinterpret_cast<FindTextureFn>(p_find);
    g_st.fn_request   = reinterpret_cast<RequestTextureSetFn>(p_req);
    g_st.fn_is_loaded = reinterpret_cast<IsLoadedFn>(p_loaded);
    g_st.fn_release   = reinterpret_cast<ReleaseTextureSetFn>(p_release);
    g_st.resolved = true;

    // Scan `<vise_root>/mods/textures` recursively for DGTX v2 multi-piece ADD textures.
    fs::path tex_dir = vise_root / "mods" / "textures";
    std::error_code ec;
    if (!fs::is_directory(tex_dir, ec)) return;

    std::map<std::string, std::vector<uint64_t>> by_pool;
    for (auto it = fs::recursive_directory_iterator(tex_dir, fs::directory_options::skip_permission_denied, ec);
         !ec && it != fs::recursive_directory_iterator(); it.increment(ec)) {
        if (!it->is_regular_file(ec)) continue;
        std::string ext = it->path().extension().string();
        std::transform(ext.begin(), ext.end(), ext.begin(), [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
        if (ext != ".dgtex") continue;

        std::ifstream ifs(it->path(), std::ios::binary);
        if (!ifs) continue;
        uint8_t hdr[512]{};
        if (!ifs.read(reinterpret_cast<char*>(hdr), sizeof(hdr))) continue;
        if (std::memcmp(hdr, "DGTX", 4) != 0) continue;

        uint32_t ver = 0, action = 0, piece_count = 0;
        uint64_t key64 = 0;
        uint16_t pool_len = 0;
        std::memcpy(&ver, hdr + 4, 4);
        std::memcpy(&action, hdr + 8, 4);
        std::memcpy(&key64, hdr + 16, 8);
        std::memcpy(&piece_count, hdr + 44, 4);
        std::memcpy(&pool_len, hdr + 176, 2);

        // Only pin multi-piece ADD textures (piece_count > 1); single-piece 12 KB textures already load in piece 0!
        if (ver != 2u || action != 2u || piece_count <= 1u || pool_len == 0u || pool_len > 300u) continue;
        std::string pool_rel(reinterpret_cast<const char*>(hdr + 178), pool_len);
        std::string pool_lo = pool_rel;
        std::transform(pool_lo.begin(), pool_lo.end(), pool_lo.begin(), [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
        by_pool[pool_lo].push_back(key64);
    }

    size_t total_keys = 0;
    for (auto& [pool_rel, keys] : by_pool) {
        std::sort(keys.begin(), keys.end());
        keys.erase(std::unique(keys.begin(), keys.end()), keys.end());
        if (keys.empty()) continue;
        PoolGroup pg;
        pg.pool_rel = pool_rel;
        pg.keys = std::move(keys);
        total_keys += pg.keys.size();
        g_st.groups.push_back(std::move(pg));
    }

    if (total_keys > 0) {
        char buf[200];
        std::snprintf(buf, sizeof(buf),
            "[ViceFix HDTex] Queued %zu multi-piece custom texture(s) across %zu pool(s) for tier-3 HD mip-0 residency.",
            total_keys, g_st.groups.size());
        log_info(host, buf);
    }
}

inline bool manager_ready() {
    const uintptr_t b = g_st.game_base;
    uint64_t v = 0;
    if (!safe_read_u64(b + 0x98CC2C8ull, v) || v == 0) return false;
    if (!safe_read_u64(b + 0x98CC2D8ull, v) || v == 0) return false;
    if (!safe_read_u64(b + 0x98CC260ull, v) || v == 0) return false;
    if (!safe_read_u64(b + 0x98CC278ull, v) || v == 0) return false;
    if (!safe_read_u64(b + 0x98CC208ull, v) || v == 0) return false;
    if (!safe_read_u64(b + 0x98CC258ull, v) || (((v >> 32) & 0xFFFFull) == 0xFFFFull)) return false;
    return true;
}

inline void tick(const vise_host_api_v1* host) {
    if (!g_st.resolved || g_st.unsupported || g_st.groups.empty()) return;

    bool any_pending = false;
    for (const auto& pg : g_st.groups) {
        if (!pg.loaded && !pg.failed) { any_pending = true; break; }
    }
    if (!any_pending) return;

    const uint64_t now = GetTickCount64();
    if (now - g_st.last_probe_ms < 500u) return;
    g_st.last_probe_ms = now;

    if (!manager_ready()) return;

    for (auto& pg : g_st.groups) {
        if (pg.loaded || pg.failed) continue;
        if (!pg.requested) {
            if (!seh_all_keys_registered(g_st.fn_find, pg.keys.data(), pg.keys.size())) {
                continue; // Pool not opened by the game yet; retry next probe.
            }
            TextureSpan span{ pg.keys.data(), static_cast<uint32_t>(pg.keys.size()), 0u };
            // Request tier 3 (full HD mip 0) with normal streaming priority (0) and async load (0)!
            if (!seh_request_set(g_st.fn_request, &pg.handle, &span, 3u, 0u)) {
                pg.failed = true;
                log_info(host, "[ViceFix HDTex] RequestTextureSet(tier=3) faulted for " + pg.pool_rel);
                continue;
            }
            if ((pg.handle & 0x1FFFFFFFu) == 0u) {
                continue; // Pool allocator briefly busy; retry next probe.
            }
            pg.requested = true;
            char buf[256];
            std::snprintf(buf, sizeof(buf),
                "[ViceFix HDTex] Requested tier-3 HD mip-0 residency for %zu texture(s) in %s (handle=0x%08X)",
                pg.keys.size(), pg.pool_rel.c_str(), pg.handle);
            log_info(host, buf);
        } else {
            bool is_ld = false;
            if (!seh_is_loaded(g_st.fn_is_loaded, pg.handle, is_ld)) {
                pg.failed = true;
                continue;
            }
            if (is_ld) {
                pg.loaded = true;
                char buf[256];
                std::snprintf(buf, sizeof(buf),
                    "[ViceFix HDTex] Full HD mip-0 residency ACTIVE for %zu texture(s) in %s!",
                    pg.keys.size(), pg.pool_rel.c_str());
                log_info(host, buf);
            }
        }
    }
}

inline void shutdown() {
    if (!g_st.resolved) return;
    for (auto& pg : g_st.groups) {
        if (pg.requested && ((pg.handle & 0x1FFFFFFFu) != 0u)) {
            seh_release_set(g_st.fn_release, &pg.handle);
        }
        pg.requested = false;
        pg.loaded = false;
    }
    g_st.groups.clear();
}

} // namespace vicefix_hdtex
