#pragma once
// ViceFix Ultrawide Loading Screen & Stretch-Modal Fix (`vicefix_ultrawide_fix.hpp`)
//
// Fixes GTA VI 1.0.2.1 (COFF timestamp 0x6AF783D4) ultrawide Scaleform bugs:
//   1. Loading screen images use Scaleform `NoBorder` (scaleMode = 3), which zooms 16:9
//      artwork horizontally until it covers 21:9/32:9 viewports (cropping top/bottom).
//      This byte-verified hook switches `NoBorder (3)` -> `ShowAll (1)` and applies a
//      centered 16:9 scissor rect when viewport width > height * 16 / 9.
//   2. Full-screen 3840x2160 stretch modals ("LOAD SAVED GAME?", etc.) stretch horizontally
//      on ultrawide displays. This hook widens their design width to `design.h * view.w / view.h`
//      so text and dialog frames render at 1:1 aspect ratio while still spanning the screen.
//
// Algorithm & verified 1.0.2.1 RVAs derived from MIT-licensed `outcome/VI-Ultrawide`
// (attributed in `THIRD_PARTY_NOTICES.md`).
//
// Safety guarantees:
//   * Strictly gated by PE COFF timestamp `0x6AF783D4`.
//   * Verifies every original instruction byte BEFORE patching: if another port/mod
//     (e.g., Vodka's built-in VI-Ultrawide) already patched these sites, ViceFix skips
//     cleanly with zero double-patching or conflicts.
//   * Live-toggleable via `g_enabled` atomic flag checked directly in the trampoline.
//   * Restores original bytes cleanly on plugin shutdown.

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <atomic>
#include <cstdint>
#include <cstring>
#include <string>
#include <vector>
#include "vicefix_aob.hpp"

namespace vicefix_uw {

static constexpr uintptr_t RVA_VIEW_UPDATE     = 0x13CC090u;
static constexpr uintptr_t RVA_SCALE_MODE_READ = 0x13CC16Fu;
static constexpr uintptr_t RVA_FIT_HOOK        = 0x12A5002u;
static constexpr uintptr_t RVA_DESIGN_GETTER   = 0x07BCD50u;

// Expected original GTA VI 1.0.2.1 bytes
static constexpr uint8_t ORIG_VIEW_UPDATE[11] = {
    0x56, 0x57, 0x55, 0x53, 0x48, 0x81, 0xEC, 0xC8, 0x00, 0x00, 0x00
};
static constexpr uint8_t ORIG_SCALE_MODE[6] = {
    0x8B, 0x86, 0xF0, 0x00, 0x00, 0x00
};
static constexpr uint8_t ORIG_FIT_HOOK[5] = {
    0xE8, 0x49, 0x7D, 0x51, 0xFF
};

struct SavedPatch {
    uintptr_t addr = 0;
    std::vector<uint8_t> orig;
};

struct State {
    std::atomic<uint8_t> enabled{1};
    bool applied_loading = false;
    bool applied_fit = false;
    bool skipped_already_patched = false;
    void* cave_mem = nullptr;
    size_t cave_size = 0;
    std::vector<SavedPatch> patches;
};

static State g_state;

inline void emit_u32(std::vector<uint8_t>& b, uint32_t v) {
    b.push_back(static_cast<uint8_t>(v & 0xFFu));
    b.push_back(static_cast<uint8_t>((v >> 8) & 0xFFu));
    b.push_back(static_cast<uint8_t>((v >> 16) & 0xFFu));
    b.push_back(static_cast<uint8_t>((v >> 24) & 0xFFu));
}

inline void emit_u64(std::vector<uint8_t>& b, uint64_t v) {
    emit_u32(b, static_cast<uint32_t>(v & 0xFFFFFFFFu));
    emit_u32(b, static_cast<uint32_t>(v >> 32));
}

inline void emit_rel32(std::vector<uint8_t>& b, uintptr_t from_next, uintptr_t target) {
    int64_t diff = static_cast<int64_t>(target) - static_cast<int64_t>(from_next);
    emit_u32(b, static_cast<uint32_t>(static_cast<int32_t>(diff)));
}

inline void emit_bytes(std::vector<uint8_t>& b, std::initializer_list<uint8_t> xs) {
    b.insert(b.end(), xs.begin(), xs.end());
}

inline bool write_code_bytes(uintptr_t addr, const uint8_t* data, size_t len, std::vector<SavedPatch>& log) {
    DWORD old_prot = 0;
    if (!VirtualProtect(reinterpret_cast<void*>(addr), len, PAGE_EXECUTE_READWRITE, &old_prot)) {
        return false;
    }
    SavedPatch sp;
    sp.addr = addr;
    sp.orig.resize(len);
    std::memcpy(sp.orig.data(), reinterpret_cast<const void*>(addr), len);
    std::memcpy(reinterpret_cast<void*>(addr), data, len);
    FlushInstructionCache(GetCurrentProcess(), reinterpret_cast<const void*>(addr), len);
    DWORD dummy = 0;
    VirtualProtect(reinterpret_cast<void*>(addr), len, old_prot, &dummy);
    log.push_back(std::move(sp));
    return true;
}

// Allocate an executable page within +-1.8 GB of `base` so 5-byte `E9 rel32` / `E8 rel32` jumps reach cleanly.
inline void* alloc_near_base(uintptr_t base, size_t size) {
    SYSTEM_INFO si{};
    GetSystemInfo(&si);
    const uintptr_t gran = std::max<uintptr_t>(si.dwAllocationGranularity, 0x10000u);
    const uintptr_t max_delta = 0x70000000u; // ~1.75 GB safe rel32 envelope

    // Scan upward from base + 0xB000000 (past image) first, then downward from base - gran
    for (int dir = 0; dir < 2; ++dir) {
        uintptr_t start = (dir == 0) ? ((base + 0x0B800000u + gran - 1) & ~(gran - 1))
                                     : ((base > gran * 2) ? ((base - gran) & ~(gran - 1)) : 0);
        if (start == 0) continue;
        for (size_t step = 0; step < 4096; ++step) {
            uintptr_t cand = (dir == 0) ? (start + step * gran) : (start - step * gran);
            if (cand < 0x10000u) break;
            uintptr_t dist = (cand > base) ? (cand - base) : (base - cand);
            if (dist > max_delta) break;
            MEMORY_BASIC_INFORMATION mbi{};
            if (VirtualQuery(reinterpret_cast<void*>(cand), &mbi, sizeof(mbi)) == 0) continue;
            if (mbi.State == MEM_FREE && mbi.RegionSize >= size) {
                void* p = VirtualAlloc(reinterpret_cast<void*>(cand), size,
                                       MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
                if (p) return p;
            }
        }
    }
    return nullptr;
}

inline void set_enabled(bool on) {
    g_state.enabled.store(on ? 1u : 0u, std::memory_order_relaxed);
}

inline bool is_enabled() {
    return g_state.enabled.load(std::memory_order_relaxed) != 0u;
}

inline bool is_active() {
    return g_state.applied_loading || g_state.applied_fit;
}

inline bool was_skipped_existing() {
    return g_state.skipped_already_patched;
}

struct ResolvedSites {
    uintptr_t view_update = RVA_VIEW_UPDATE;
    uintptr_t scale_mode_read = RVA_SCALE_MODE_READ;
    uintptr_t fit_hook = RVA_FIT_HOOK;
    uintptr_t design_getter = RVA_DESIGN_GETTER;
};

inline bool seh_probe_1021(uintptr_t base, bool& out_loading, bool& out_fit, ResolvedSites& out_sites) {
    out_loading = false;
    out_fit = false;
    out_sites = ResolvedSites{};

    // Port-update resilient lookup: O(1) hint check first, then AOB scan fallback if shifted
    auto r_view = vicefix_aob::resolve_rva(
        base, RVA_VIEW_UPDATE, ORIG_VIEW_UPDATE, sizeof(ORIG_VIEW_UPDATE),
        "56 57 55 53 48 81 EC C8 00 00 00 48 89 CE");
    if (r_view.kind == vicefix_aob::ResolveKind::MatchedHint || r_view.kind == vicefix_aob::ResolveKind::FoundByAob) {
        out_sites.view_update = static_cast<uintptr_t>(r_view.rva);
        // Scale mode read sits ~0xDF bytes after view_update entry (`8B 86 F0 00 00 00`)
        uintptr_t cand_scale = out_sites.view_update + (RVA_SCALE_MODE_READ - RVA_VIEW_UPDATE);
        if (vicefix_aob::memcmp_seh(base + cand_scale, ORIG_SCALE_MODE, sizeof(ORIG_SCALE_MODE))) {
            out_sites.scale_mode_read = cand_scale;
            out_loading = true;
        }
    }

    auto r_fit = vicefix_aob::resolve_rva(
        base, RVA_FIT_HOOK, ORIG_FIT_HOOK, sizeof(ORIG_FIT_HOOK),
        "E8 ?? ?? ?? ?? 48 8B 83 E8 00 00 00");
    if (r_fit.kind == vicefix_aob::ResolveKind::MatchedHint || r_fit.kind == vicefix_aob::ResolveKind::FoundByAob) {
        out_sites.fit_hook = static_cast<uintptr_t>(r_fit.rva);
        uint64_t dg = vicefix_aob::resolve_rip_rel32_seh(base, r_fit.rva, 1, 5);
        if (dg != 0) {
            out_sites.design_getter = static_cast<uintptr_t>(dg);
            out_fit = true;
        }
    }
    return true;
}

inline bool install_1021(uintptr_t base, bool initial_enabled, std::string& out_status) {
    g_state.enabled.store(initial_enabled ? 1u : 0u, std::memory_order_relaxed);
    if (g_state.applied_loading || g_state.applied_fit) {
        out_status = "already active";
        return true;
    }
    if (base < 0x10000u) {
        out_status = "invalid image base";
        return false;
    }

    bool can_loading = false;
    bool can_fit = false;
    ResolvedSites sites{};
    if (!seh_probe_1021(base, can_loading, can_fit, sites)) {
        out_status = "memory read fault";
        return false;
    }

    if (!can_loading && !can_fit) {
        g_state.skipped_already_patched = true;
        out_status = "skipped (already patched by port/ultrawide mod)";
        return false;
    }

    void* cave = alloc_near_base(base, 4096);
    if (!cave) {
        out_status = "failed to allocate near trampoline";
        return false;
    }
    uintptr_t cave_addr = reinterpret_cast<uintptr_t>(cave);
    // Double-check rel32 reachability to all target sites
    auto in_rel32 = [&](uintptr_t site) -> bool {
        int64_t d = static_cast<int64_t>(cave_addr) - static_cast<int64_t>(site);
        return d > -0x7FFF0000LL && d < 0x7FFF0000LL;
    };
    if (!in_rel32(base + sites.view_update) || !in_rel32(base + sites.scale_mode_read) ||
        !in_rel32(base + sites.fit_hook) || !in_rel32(base + sites.design_getter)) {
        VirtualFree(cave, 0, MEM_RELEASE);
        out_status = "trampoline out of rel32 range";
        return false;
    }

    std::vector<uint8_t> code;
    code.reserve(512);
    const uint64_t flag_ptr = reinterpret_cast<uint64_t>(&g_state.enabled);

    // -----------------------------------------------------------------------
    // Stub 1: VIEW_UPDATE (0x13CC090) — center-scissor 16:9 stage when NoBorder & aspect > 16:9
    // Volatile regs safe at function entry: rax, r9, r10, r11 (rcx holds MovieImpl*)
    // -----------------------------------------------------------------------
    size_t off_view_stub = code.size();
    if (can_loading) {
        // mov rax, &g_state.enabled; cmp byte ptr [rax], 0; je out_view
        emit_bytes(code, {0x48, 0xB8}); emit_u64(code, flag_ptr);
        emit_bytes(code, {0x80, 0x38, 0x00});
        size_t j_en = code.size(); emit_bytes(code, {0x0F, 0x84, 0, 0, 0, 0});

        // cmp dword ptr [rcx+0xF0], 3 (NoBorder); jne out_view
        emit_bytes(code, {0x83, 0xB9, 0xF0, 0x00, 0x00, 0x00, 0x03});
        size_t j_nb = code.size(); emit_bytes(code, {0x0F, 0x85, 0, 0, 0, 0});

        // Preserve rdx (not needed? rdx is 2nd arg! Preserve rdx around cdq/idiv!)
        // Wait: `cdq` clobbers `edx` (upper half of rdx) and `idiv` clobbers `edx`!
        // Save rdx on stack or in r11 before `cdq; idiv`, then restore rdx! (Extra safety vs original!)
        emit_bytes(code, {0x49, 0x89, 0xD3}); // mov r11, rdx
        // eax = [rcx+0xBC] (viewport height) * 16 / 9
        emit_bytes(code, {0x8B, 0x81, 0xBC, 0x00, 0x00, 0x00}); // mov eax, [rcx+0xBC]
        emit_bytes(code, {0x6B, 0xC0, 0x10});                   // imul eax, eax, 16
        emit_bytes(code, {0x99});                               // cdq
        emit_bytes(code, {0x41, 0xB9, 0x09, 0x00, 0x00, 0x00}); // mov r9d, 9
        emit_bytes(code, {0x41, 0xF7, 0xF9});                   // idiv r9d
        emit_bytes(code, {0x4C, 0x89, 0xDA});                   // mov rdx, r11 (restore rdx!)

        // r9d = [rcx+0xB8] (viewport width); if eax >= r9d (<= 16:9) jne/jge out_view
        emit_bytes(code, {0x44, 0x8B, 0x89, 0xB8, 0x00, 0x00, 0x00}); // mov r9d, [rcx+0xB8]
        emit_bytes(code, {0x44, 0x39, 0xC8});                         // cmp eax, r9d
        size_t j_169 = code.size(); emit_bytes(code, {0x0F, 0x8D, 0, 0, 0, 0});

        // r9d = left + (width - eax) / 2
        emit_bytes(code, {0x41, 0x29, 0xC1});                         // sub r9d, eax
        emit_bytes(code, {0x41, 0xD1, 0xF9});                         // sar r9d, 1
        emit_bytes(code, {0x44, 0x03, 0x89, 0xB0, 0x00, 0x00, 0x00}); // add r9d, [rcx+0xB0]
        // scissor rect [rcx+0xC0..0xCC]
        emit_bytes(code, {0x44, 0x89, 0x89, 0xC0, 0x00, 0x00, 0x00}); // mov [rcx+0xC0], r9d
        emit_bytes(code, {0x44, 0x8B, 0x91, 0xB4, 0x00, 0x00, 0x00}); // mov r10d, [rcx+0xB4]
        emit_bytes(code, {0x44, 0x89, 0x91, 0xC4, 0x00, 0x00, 0x00}); // mov [rcx+0xC4], r10d
        emit_bytes(code, {0x89, 0x81, 0xC8, 0x00, 0x00, 0x00});       // mov [rcx+0xC8], eax
        emit_bytes(code, {0x44, 0x8B, 0x91, 0xBC, 0x00, 0x00, 0x00}); // mov r10d, [rcx+0xBC]
        emit_bytes(code, {0x44, 0x89, 0x91, 0xCC, 0x00, 0x00, 0x00}); // mov [rcx+0xCC], r10d
        emit_bytes(code, {0x83, 0x89, 0xD0, 0x00, 0x00, 0x00, 0x04}); // or dword ptr [rcx+0xD0], 4

        size_t out_view = code.size();
        auto patch_j = [&](size_t j_at) {
            int32_t d = static_cast<int32_t>(out_view - (j_at + 6));
            std::memcpy(&code[j_at + 2], &d, 4);
        };
        patch_j(j_en); patch_j(j_nb); patch_j(j_169);

        // Execute original 11-byte entry prologue and jump back to VIEW_UPDATE + 11
        code.insert(code.end(), ORIG_VIEW_UPDATE, ORIG_VIEW_UPDATE + sizeof(ORIG_VIEW_UPDATE));
        code.push_back(0xE9);
        emit_rel32(code, cave_addr + code.size() + 4, base + sites.view_update + sizeof(ORIG_VIEW_UPDATE));
    }

    // -----------------------------------------------------------------------
    // Stub 2: SCALE_MODE_READ (0x13CC16F) — map NoBorder (3) -> ShowAll (1)
    // -----------------------------------------------------------------------
    size_t off_mode_stub = code.size();
    if (can_loading) {
        // Original: mov eax, [rsi+0xF0]
        code.insert(code.end(), ORIG_SCALE_MODE, ORIG_SCALE_MODE + sizeof(ORIG_SCALE_MODE));
        // Check enabled flag using r11 (volatile)
        emit_bytes(code, {0x49, 0xBB}); emit_u64(code, flag_ptr); // mov r11, &enabled
        emit_bytes(code, {0x41, 0x80, 0x3B, 0x00});               // cmp byte ptr [r11], 0
        emit_bytes(code, {0x74, 0x0A});                           // je +10 (skip cmp+jne+mov)
        emit_bytes(code, {0x83, 0xF8, 0x03});                     // cmp eax, 3
        emit_bytes(code, {0x75, 0x05});                           // jne +5
        emit_bytes(code, {0xB8, 0x01, 0x00, 0x00, 0x00});         // mov eax, 1 (ShowAll)
        code.push_back(0xE9);
        emit_rel32(code, cave_addr + code.size() + 4, base + sites.scale_mode_read + sizeof(ORIG_SCALE_MODE));
    }

    // -----------------------------------------------------------------------
    // Stub 3: FIT_HOOK (0x12A5002) — prevent horizontal stretch on 3840x2160 stretch modals
    // -----------------------------------------------------------------------
    size_t off_fit_stub = code.size();
    if (can_fit) {
        // mov rax, &g_state.enabled; cmp byte ptr [rax], 0; je out_fit
        emit_bytes(code, {0x48, 0xB8}); emit_u64(code, flag_ptr);
        emit_bytes(code, {0x80, 0x38, 0x00});
        size_t jf_en = code.size(); emit_bytes(code, {0x0F, 0x84, 0, 0, 0, 0});

        // mov rax, [rbx+0xE8]; test rax, rax; je out_fit
        emit_bytes(code, {0x48, 0x8B, 0x83, 0xE8, 0x00, 0x00, 0x00, 0x48, 0x85, 0xC0});
        size_t jf_1 = code.size(); emit_bytes(code, {0x0F, 0x84, 0, 0, 0, 0});
        // cmp dword ptr [rax+0x1C], 1 (stretch); jne out_fit
        emit_bytes(code, {0x83, 0x78, 0x1C, 0x01});
        size_t jf_2 = code.size(); emit_bytes(code, {0x0F, 0x85, 0, 0, 0, 0});
        // cmp byte ptr [rcx+0x155], 0; je out_fit
        emit_bytes(code, {0x80, 0xB9, 0x55, 0x01, 0x00, 0x00, 0x00});
        size_t jf_3 = code.size(); emit_bytes(code, {0x0F, 0x84, 0, 0, 0, 0});
        // mov rax, (3840.0f, 2160.0f); cmp [rcx+0x98], rax; jne out_fit
        emit_bytes(code, {0x48, 0xB8});
        uint32_t f3840 = 0, f2160 = 0;
        float v3840 = 3840.0f, v2160 = 2160.0f;
        std::memcpy(&f3840, &v3840, 4);
        std::memcpy(&f2160, &v2160, 4);
        emit_u32(code, f3840); emit_u32(code, f2160);
        emit_bytes(code, {0x48, 0x39, 0x81, 0x98, 0x00, 0x00, 0x00});
        size_t jf_4 = code.size(); emit_bytes(code, {0x0F, 0x85, 0, 0, 0, 0});
        // cmp dword ptr [rdi+4], 0; je out_fit
        emit_bytes(code, {0x83, 0x7F, 0x04, 0x00});
        size_t jf_5 = code.size(); emit_bytes(code, {0x0F, 0x84, 0, 0, 0, 0});
        // xmm0 = design.h * view.w / view.h; design.w = max(xmm0, design.w)
        emit_bytes(code, {
            0xC5, 0xFA, 0x10, 0x81, 0x9C, 0x00, 0x00, 0x00,
            0xC5, 0xFA, 0x59, 0x07,
            0xC5, 0xFA, 0x5E, 0x47, 0x04,
            0xC5, 0xFA, 0x5F, 0x81, 0x98, 0x00, 0x00, 0x00,
            0xC5, 0xFA, 0x11, 0x81, 0x98, 0x00, 0x00, 0x00
        });

        size_t out_fit = code.size();
        auto patch_jf = [&](size_t j_at) {
            int32_t d = static_cast<int32_t>(out_fit - (j_at + 6));
            std::memcpy(&code[j_at + 2], &d, 4);
        };
        patch_jf(jf_en); patch_jf(jf_1); patch_jf(jf_2); patch_jf(jf_3); patch_jf(jf_4); patch_jf(jf_5);

        code.push_back(0xE9);
        emit_rel32(code, cave_addr + code.size() + 4, base + sites.design_getter);
    }

    std::memcpy(cave, code.data(), code.size());
    FlushInstructionCache(GetCurrentProcess(), cave, code.size());
    g_state.cave_mem = cave;
    g_state.cave_size = code.size();

    if (can_loading) {
        std::vector<uint8_t> j1(sizeof(ORIG_VIEW_UPDATE), 0x90);
        j1[0] = 0xE9;
        int32_t d1 = static_cast<int32_t>((cave_addr + off_view_stub) - (base + sites.view_update + 5));
        std::memcpy(&j1[1], &d1, 4);

        std::vector<uint8_t> j2(sizeof(ORIG_SCALE_MODE), 0x90);
        j2[0] = 0xE9;
        int32_t d2 = static_cast<int32_t>((cave_addr + off_mode_stub) - (base + sites.scale_mode_read + 5));
        std::memcpy(&j2[1], &d2, 4);

        if (write_code_bytes(base + sites.view_update, j1.data(), j1.size(), g_state.patches) &&
            write_code_bytes(base + sites.scale_mode_read, j2.data(), j2.size(), g_state.patches)) {
            g_state.applied_loading = true;
        }
    }
    if (can_fit) {
        std::vector<uint8_t> c1(sizeof(ORIG_FIT_HOOK), 0x90);
        c1[0] = 0xE8; // call stub
        int32_t d3 = static_cast<int32_t>((cave_addr + off_fit_stub) - (base + sites.fit_hook + 5));
        std::memcpy(&c1[1], &d3, 4);
        if (write_code_bytes(base + sites.fit_hook, c1.data(), c1.size(), g_state.patches)) {
            g_state.applied_fit = true;
        }
    }

    out_status = std::string("installed (loading_art=") + (g_state.applied_loading ? "ok" : "skip") +
                 ", stretch_modals=" + (g_state.applied_fit ? "ok" : "skip") + ")";
    return g_state.applied_loading || g_state.applied_fit;
}

inline void shutdown() {
    for (auto it = g_state.patches.rbegin(); it != g_state.patches.rend(); ++it) {
        DWORD old_prot = 0;
        if (VirtualProtect(reinterpret_cast<void*>(it->addr), it->orig.size(), PAGE_EXECUTE_READWRITE, &old_prot)) {
            std::memcpy(reinterpret_cast<void*>(it->addr), it->orig.data(), it->orig.size());
            FlushInstructionCache(GetCurrentProcess(), reinterpret_cast<const void*>(it->addr), it->orig.size());
            DWORD dummy = 0;
            VirtualProtect(reinterpret_cast<void*>(it->addr), it->orig.size(), old_prot, &dummy);
        }
    }
    g_state.patches.clear();
    g_state.applied_loading = false;
    g_state.applied_fit = false;
    if (g_state.cave_mem) {
        VirtualFree(g_state.cave_mem, 0, MEM_RELEASE);
        g_state.cave_mem = nullptr;
        g_state.cave_size = 0;
    }
}

} // namespace vicefix_uw
