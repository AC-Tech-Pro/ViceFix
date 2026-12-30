#pragma once
// ViceFix Port-Update Resilient AOB Pattern Scanner & External-Hook Detector (`vicefix_aob.hpp`)
//
// Ensures ViceFix survives GTA VI port updates (`larp-more-better`, `vodka`, `larp`,
// `larp-epoch3-frontier`, and future runners/patches) without hard crashes or stale offsets:
//   1. Fast O(1) verification at the known 1.0.2.1 hint RVA first.
//   2. External detour detection (`E9 rel32`, `FF 25`, `48 B8 .. FF E0`, `EB F9`) so hooks
//      already installed by a newer port release are recognized cleanly rather than corrupted.
//   3. Full SEH-protected PE executable-section AOB wildcard scan fallback if a port/update
//      shifts function RVAs or builds an extended image.
//   4. RIP-relative displacement resolver for locating globals/vtables dynamically from matched code.

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <cctype>
#include <cstdint>
#include <cstring>
#include <string>
#include <string_view>
#include <vector>

namespace vicefix_aob {

struct PatternByte {
    uint8_t value = 0;
    bool wildcard = false;
};

struct ExecSection {
    uintptr_t start = 0;
    size_t size = 0;
};

enum class ResolveKind : uint8_t {
    NotFound = 0,
    MatchedHint = 1,
    AlreadyHookedAtHint = 2,
    FoundByAob = 3,
};

struct ResolveResult {
    uint64_t rva = 0;
    ResolveKind kind = ResolveKind::NotFound;
};

inline bool parse_pattern(std::string_view spec, std::vector<PatternByte>& out) {
    out.clear();
    size_t i = 0;
    while (i < spec.size()) {
        while (i < spec.size() && std::isspace(static_cast<unsigned char>(spec[i]))) ++i;
        if (i >= spec.size()) break;
        if (spec[i] == '?') {
            while (i < spec.size() && spec[i] == '?') ++i;
            out.push_back(PatternByte{0, true});
            continue;
        }
        if (i + 1 >= spec.size()) return false;
        auto hex = [](char c) -> int {
            if (c >= '0' && c <= '9') return c - '0';
            if (c >= 'a' && c <= 'f') return c - 'a' + 10;
            if (c >= 'A' && c <= 'F') return c - 'A' + 10;
            return -1;
        };
        int hi = hex(spec[i]);
        int lo = hex(spec[i + 1]);
        if (hi < 0 || lo < 0) return false;
        out.push_back(PatternByte{static_cast<uint8_t>((hi << 4) | lo), false});
        i += 2;
    }
    return !out.empty();
}

inline bool is_readable_range(uintptr_t addr, size_t len) {
    if (addr < 0x10000ULL || len == 0) return false;
    MEMORY_BASIC_INFORMATION mbi{};
    if (VirtualQuery(reinterpret_cast<const void*>(addr), &mbi, sizeof(mbi)) == 0) return false;
    if (mbi.State != MEM_COMMIT) return false;
    if ((mbi.Protect & (PAGE_NOACCESS | PAGE_GUARD)) != 0) return false;
    uintptr_t region_end = reinterpret_cast<uintptr_t>(mbi.BaseAddress) + mbi.RegionSize;
    return region_end >= addr + len;
}

inline bool is_exec_range(uintptr_t addr, size_t len) {
    if (addr < 0x10000ULL || len == 0) return false;
    MEMORY_BASIC_INFORMATION mbi{};
    if (VirtualQuery(reinterpret_cast<const void*>(addr), &mbi, sizeof(mbi)) == 0) return false;
    if (mbi.State != MEM_COMMIT) return false;
    if ((mbi.Protect & (PAGE_NOACCESS | PAGE_GUARD)) != 0) return false;
    constexpr DWORD kExec = PAGE_EXECUTE | PAGE_EXECUTE_READ | PAGE_EXECUTE_READWRITE | PAGE_EXECUTE_WRITECOPY;
    if ((mbi.Protect & kExec) == 0) return false;
    uintptr_t region_end = reinterpret_cast<uintptr_t>(mbi.BaseAddress) + mbi.RegionSize;
    return region_end >= addr + len;
}

// Detect common inline detours placed by ports/other mods so we never overwrite or misidentify them.
inline bool looks_externally_hooked_seh(uintptr_t target) {
    __try {
        if (!is_exec_range(target, 14)) return false;
        const uint8_t* p = reinterpret_cast<const uint8_t*>(target);
        // E9 rel32
        if (p[0] == 0xE9) {
            int32_t rel = 0;
            std::memcpy(&rel, p + 1, 4);
            uintptr_t dest = static_cast<uintptr_t>(static_cast<int64_t>(target + 5) + rel);
            if (dest != target && is_exec_range(dest, 1)) return true;
        }
        // FF 25 rel32 (both [rip+0] 14-byte jump and RIP-indirect 6-byte jump)
        if (p[0] == 0xFF && p[1] == 0x25) {
            int32_t disp = 0;
            std::memcpy(&disp, p + 2, 4);
            if (disp == 0) {
                uint64_t dest = 0;
                std::memcpy(&dest, p + 6, 8);
                if (dest != target && is_exec_range(static_cast<uintptr_t>(dest), 1)) return true;
            } else {
                uintptr_t slot = static_cast<uintptr_t>(static_cast<int64_t>(target + 6) + disp);
                if (is_readable_range(slot, 8)) {
                    uint64_t dest = 0;
                    std::memcpy(&dest, reinterpret_cast<const void*>(slot), 8);
                    if (dest != target && is_exec_range(static_cast<uintptr_t>(dest), 1)) return true;
                }
            }
        }
        // 48 B8 <imm64> FF E0 (mov rax, imm64; jmp rax)
        if (p[0] == 0x48 && p[1] == 0xB8 && p[10] == 0xFF && p[11] == 0xE0) {
            uint64_t dest = 0;
            std::memcpy(&dest, p + 2, 8);
            if (dest != target && is_exec_range(static_cast<uintptr_t>(dest), 1)) return true;
        }
        // EB F9 hotpatch trampoline
        if (p[0] == 0xEB && p[1] == 0xF9 && target > 5 && is_exec_range(target - 5, 5)) {
            if (*reinterpret_cast<const uint8_t*>(target - 5) == 0xE9) return true;
        }
        return false;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

inline bool get_exec_sections_seh(uintptr_t base, std::vector<ExecSection>& out) {
    out.clear();
    __try {
        if (!is_readable_range(base, sizeof(IMAGE_DOS_HEADER))) return false;
        const auto* dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
        if (dos->e_magic != IMAGE_DOS_SIGNATURE || dos->e_lfanew <= 0 || dos->e_lfanew > 0x4000) return false;
        uintptr_t nt_addr = base + static_cast<uintptr_t>(dos->e_lfanew);
        if (!is_readable_range(nt_addr, sizeof(IMAGE_NT_HEADERS64))) return false;
        const auto* nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(nt_addr);
        if (nt->Signature != IMAGE_NT_SIGNATURE || nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC) return false;

        const WORD nsec = nt->FileHeader.NumberOfSections;
        const auto* secs = IMAGE_FIRST_SECTION(nt);
        if (nsec == 0 || nsec > 128) return false;
        if (!is_readable_range(reinterpret_cast<uintptr_t>(secs), nsec * sizeof(IMAGE_SECTION_HEADER))) return false;

        for (WORD i = 0; i < nsec; ++i) {
            const auto& s = secs[i];
            if ((s.Characteristics & IMAGE_SCN_MEM_EXECUTE) == 0) continue;
            size_t sz = std::max<size_t>(s.Misc.VirtualSize, s.SizeOfRawData);
            if (sz == 0) continue;
            uintptr_t start = base + s.VirtualAddress;
            if (is_readable_range(start, std::min<size_t>(sz, 4096))) {
                out.push_back(ExecSection{start, sz});
            }
        }
        return !out.empty();
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        out.clear();
        return false;
    }
}

inline uint64_t scan_sections_pod_seh(uintptr_t base, const ExecSection* secs, size_t nsec,
                                      const PatternByte* pat, size_t plen,
                                      size_t anchor, uint8_t anchor_byte) {
    __try {
        for (size_t si = 0; si < nsec; ++si) {
            const ExecSection& sec = secs[si];
            if (sec.size < plen) continue;
            uintptr_t cur = sec.start;
            uintptr_t sec_end = sec.start + sec.size;
            while (cur < sec_end) {
                MEMORY_BASIC_INFORMATION mbi{};
                if (VirtualQuery(reinterpret_cast<const void*>(cur), &mbi, sizeof(mbi)) == 0) break;
                uintptr_t mbi_end = reinterpret_cast<uintptr_t>(mbi.BaseAddress) + mbi.RegionSize;
                uintptr_t reg_end = (mbi_end < sec_end) ? mbi_end : sec_end;
                if (mbi.State == MEM_COMMIT && (mbi.Protect & (PAGE_NOACCESS | PAGE_GUARD)) == 0 &&
                    reg_end > cur + plen) {
                    const uint8_t* p = reinterpret_cast<const uint8_t*>(cur);
                    const size_t avail = static_cast<size_t>(reg_end - cur);
                    size_t pos = anchor;
                    const size_t limit = avail - (plen - anchor);
                    while (pos <= limit) {
                        const void* hit = std::memchr(p + pos, anchor_byte, limit - pos + 1);
                        if (!hit) break;
                        size_t hit_pos = static_cast<size_t>(static_cast<const uint8_t*>(hit) - p);
                        size_t start_off = hit_pos - anchor;
                        bool ok = true;
                        for (size_t k = 0; k < plen; ++k) {
                            if (!pat[k].wildcard && p[start_off + k] != pat[k].value) {
                                ok = false;
                                break;
                            }
                        }
                        if (ok) {
                            return static_cast<uint64_t>((cur + start_off) - base);
                        }
                        pos = hit_pos + 1;
                    }
                }
                if (reg_end <= cur) break;
                cur = reg_end;
            }
        }
        return 0;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return 0;
    }
}

inline uint64_t scan_pattern_in_image_seh(uintptr_t base, const std::vector<PatternByte>& pat) {
    if (base < 0x10000ULL || pat.empty()) return 0;
    std::vector<ExecSection> secs;
    if (!get_exec_sections_seh(base, secs)) return 0;

    size_t anchor = 0;
    while (anchor < pat.size() && pat[anchor].wildcard) ++anchor;
    if (anchor >= pat.size()) return 0;
    return scan_sections_pod_seh(base, secs.data(), secs.size(), pat.data(), pat.size(), anchor, pat[anchor].value);
}

inline uint64_t scan_pattern(uintptr_t base, std::string_view pattern_str) {
    std::vector<PatternByte> pat;
    if (!parse_pattern(pattern_str, pat)) return 0;
    return scan_pattern_in_image_seh(base, pat);
}

inline bool memcmp_seh(uintptr_t addr, const uint8_t* expected, size_t len) {
    if (!expected || len == 0 || !is_readable_range(addr, len)) return false;
    __try {
        return std::memcmp(reinterpret_cast<const void*>(addr), expected, len) == 0;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return false;
    }
}

// Primary port-resilient resolver:
//   1. Checks hint RVA against expected bytes (O(1) on 1.0.2.1).
//   2. Checks if hint RVA already carries an external port/mod detour.
//   3. Falls back to PE executable-section AOB scan when hint bytes shifted.
inline ResolveResult resolve_rva(uintptr_t base,
                                 uint64_t hint_rva,
                                 const uint8_t* expected,
                                 size_t expected_len,
                                 std::string_view fallback_aob) {
    if (base < 0x10000ULL) return {0, ResolveKind::NotFound};
    if (hint_rva != 0) {
        if (expected && expected_len > 0 && memcmp_seh(base + static_cast<uintptr_t>(hint_rva), expected, expected_len)) {
            return {hint_rva, ResolveKind::MatchedHint};
        }
        if (looks_externally_hooked_seh(base + static_cast<uintptr_t>(hint_rva))) {
            return {hint_rva, ResolveKind::AlreadyHookedAtHint};
        }
    }
    if (!fallback_aob.empty()) {
        uint64_t found = scan_pattern(base, fallback_aob);
        if (found != 0) {
            return {found, ResolveKind::FoundByAob};
        }
    }
    return {0, ResolveKind::NotFound};
}

// Resolve a RIP-relative target (e.g. `E8 rel32` call target or `48 8D 05 disp32` lea global)
inline uint64_t resolve_rip_rel32_seh(uintptr_t base, uint64_t instr_rva, size_t disp_offset, size_t instr_len) {
    if (base < 0x10000ULL || instr_rva == 0) return 0;
    uintptr_t addr = base + static_cast<uintptr_t>(instr_rva) + disp_offset;
    if (!is_readable_range(addr, 4)) return 0;
    __try {
        int32_t disp = 0;
        std::memcpy(&disp, reinterpret_cast<const void*>(addr), 4);
        int64_t target_rva = static_cast<int64_t>(instr_rva + instr_len) + static_cast<int64_t>(disp);
        if (target_rva <= 0) return 0;
        return static_cast<uint64_t>(target_rva);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return 0;
    }
}

} // namespace vicefix_aob
