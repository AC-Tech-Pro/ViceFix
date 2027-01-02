#pragma once
// VicePlus CNF 2.0 DirectStorage Compatibility Bridge (`vicefix_cnf_dstorage.hpp`)
//
// `vise-textures.asi` (VISE 1.3.0) serves custom `.dgtex` texture pools by rewriting
// file-queue DirectStorage reads into uncompressed memory-to-memory requests
// (`Options == 0x400000`, DSTORAGE_REQUEST_SOURCE_MEMORY). While LMB/Vodka accept
// memory-source requests on a file queue, CNF 2.0's `dstorage.cpp` fatally aborts
// on `SourceType != Queue.SourceType`.
//
// When running inside CNF 2.0 (`cnf.exe`), this tiny bridge detours CNF's internal
// `IDStorageQueueX1::EnqueueRequest` entry point (signature-scanned, zero hardcoded
// RVAs) and fulfills uncompressed `Options == 0x400000` CPU memory-to-memory copies
// synchronously via `memcpy`, so all custom 2048px PBR textures & 3D add-on streams
// work natively on CNF 2.0 with zero crashes.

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

#include "vise.h"

namespace vicefix_cnf_ds {

using FnEnqueueRequest = void(__fastcall*)(void* queue, const void* req);

static FnEnqueueRequest g_orig_enqueue = nullptr;
static std::atomic<uint64_t> g_served_mem_reqs{0};
static std::atomic<uint64_t> g_served_bytes{0};
static std::atomic<bool> g_installed{false};
static const vise_host_api_v1* g_host = nullptr;

static void __fastcall hook_enqueue_request(void* queue, const void* req) {
    if (req) {
        const auto* base = static_cast<const uint8_t*>(req);
        uint64_t opts = 0;
        std::memcpy(&opts, base + 0x00, sizeof(opts));
        // Bit 22 (0x400000) = DSTORAGE_REQUEST_SOURCE_MEMORY, all other option bits 0
        // (uncompressed, unswizzled, CPU memory source -> CPU memory destination).
        if (opts == 0x400000ULL) {
            void* dst = nullptr;
            uint32_t dst_sz = 0;
            const void* src = nullptr;
            uint32_t src_sz = 0;
            std::memcpy(&dst, base + 0x08, sizeof(dst));
            std::memcpy(&dst_sz, base + 0x18, sizeof(dst_sz));
            std::memcpy(&src, base + 0x20, sizeof(src));
            std::memcpy(&src_sz, base + 0x30, sizeof(src_sz));
            const uint32_t n = (src_sz < dst_sz) ? src_sz : dst_sz;
            if (dst && src && n > 0) {
                std::memcpy(dst, src, n);
            }
            const uint64_t cnt = g_served_mem_reqs.fetch_add(1, std::memory_order_relaxed) + 1;
            g_served_bytes.fetch_add(n, std::memory_order_relaxed);
            if (cnt == 1 && g_host && g_host->log) {
                const char* msg = "[VicePlus CNF-DS] Fulfilled memory-source texture request on CNF File queue cleanly.";
                vise_str_view sv{msg, std::strlen(msg)};
                g_host->log(g_host->ctx, VISE_LOG_INFO, sv);
            }
            return;
        }
    }
    if (g_orig_enqueue) {
        g_orig_enqueue(queue, req);
    }
}

inline bool install(const vise_host_api_v1* host) {
    if (g_installed.load(std::memory_order_acquire)) return true;
    HMODULE cnf = GetModuleHandleW(L"cnf.exe");
    if (!cnf) return false;
    g_host = host;

    const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(cnf);
    if (!dos || dos->e_magic != IMAGE_DOS_SIGNATURE) return false;
    const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(
        reinterpret_cast<const uint8_t*>(cnf) + dos->e_lfanew);
    if (!nt || nt->Signature != IMAGE_NT_SIGNATURE) return false;

    const auto* sec = IMAGE_FIRST_SECTION(nt);
    const uint8_t* text_base = nullptr;
    size_t text_size = 0;
    for (WORD i = 0; i < nt->FileHeader.NumberOfSections; ++i) {
        if (std::memcmp(sec[i].Name, ".text", 5) == 0) {
            text_base = reinterpret_cast<const uint8_t*>(cnf) + sec[i].VirtualAddress;
            text_size = sec[i].Misc.VirtualSize;
            break;
        }
    }
    if (!text_base || text_size < 64) return false;

    // Exact unique signature of CNF 2.0 `IDStorageQueueX1::EnqueueRequest`:
    //   40 55                   push rbp
    //   48 8d 6c 24 e0          lea  rbp, [rsp - 0x20]
    //   48 81 ec 20 01 00 00    sub  rsp, 0x120
    //   0f 57 d2                xorps xmm2, xmm2
    //   45 33 c9                xor  r9d, r9d
    //   0f 11 54 24 20          movups [rsp + 0x20], xmm2
    // First 14 bytes have zero RIP-relative operands, making a 14-byte absolute jump detour exact.
    static constexpr uint8_t kSig[] = {
        0x40, 0x55,
        0x48, 0x8D, 0x6C, 0x24, 0xE0,
        0x48, 0x81, 0xEC, 0x20, 0x01, 0x00, 0x00,
        0x0F, 0x57, 0xD2,
        0x45, 0x33, 0xC9,
        0x0F, 0x11, 0x54, 0x24, 0x20
    };
    const uint8_t* target = nullptr;
    size_t hits = 0;
    for (size_t i = 0; i + sizeof(kSig) <= text_size; ++i) {
        if (text_base[i] == kSig[0] && std::memcmp(text_base + i, kSig, sizeof(kSig)) == 0) {
            target = text_base + i;
            ++hits;
            if (hits > 1) break;
        }
    }
    if (hits != 1 || !target) {
        if (host && host->log) {
            std::string m = "[VicePlus CNF-DS] EnqueueRequest signature not matched uniquely (hits=" +
                            std::to_string(hits) + "); bridge inactive.";
            vise_str_view sv{m.data(), m.size()};
            host->log(host->ctx, VISE_LOG_WARN, sv);
        }
        return false;
    }

    // Build executable trampoline: 14 stolen bytes + 14-byte FF 25 [0] <target+14>
    uint8_t* tramp = static_cast<uint8_t*>(
        VirtualAlloc(nullptr, 64, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE));
    if (!tramp) return false;

    std::memcpy(tramp, target, 14);
    tramp[14] = 0xFF;
    tramp[15] = 0x25;
    std::memset(tramp + 16, 0, 4);
    const uint64_t resume_addr = reinterpret_cast<uint64_t>(target + 14);
    std::memcpy(tramp + 20, &resume_addr, 8);
    FlushInstructionCache(GetCurrentProcess(), tramp, 32);
    g_orig_enqueue = reinterpret_cast<FnEnqueueRequest>(tramp);

    // Patch target entry with 14-byte absolute indirect jump: FF 25 00 00 00 00 <hook_addr>
    uint8_t patch[14]{};
    patch[0] = 0xFF;
    patch[1] = 0x25;
    const uint64_t hook_addr = reinterpret_cast<uint64_t>(&hook_enqueue_request);
    std::memcpy(patch + 6, &hook_addr, 8);

    DWORD old_prot = 0;
    void* rw_target = const_cast<uint8_t*>(target);
    if (!VirtualProtect(rw_target, sizeof(patch), PAGE_EXECUTE_READWRITE, &old_prot)) {
        return false;
    }
    std::memcpy(rw_target, patch, sizeof(patch));
    FlushInstructionCache(GetCurrentProcess(), rw_target, sizeof(patch));
    DWORD tmp = 0;
    VirtualProtect(rw_target, sizeof(patch), old_prot, &tmp);

    g_installed.store(true, std::memory_order_release);
    if (host && host->log) {
        const char* msg = "[VicePlus CNF-DS] Installed CNF 2.0 DirectStorage Memory-on-File-Queue bridge cleanly.";
        vise_str_view sv{msg, std::strlen(msg)};
        host->log(host->ctx, VISE_LOG_INFO, sv);
    }
    return true;
}

} // namespace vicefix_cnf_ds
