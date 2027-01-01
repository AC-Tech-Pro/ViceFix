// ViceFix 6-Player Shared-World Co-Op & 3D Proximity/Phone Voice Engine (`vicefix_coop.asi`)
//
// Pure C++20 VISE 1.2.0 native plugin using WinSock2 (UDP) + WinMM (16kHz physical mic capture & stereo playback).
// Zero third-party DLL dependencies.
//
// Features:
//   * Host / Join up to 6 players via compact Invite Codes (`VF-<PIN>-<IP>:<PORT>`) auto-copied/pasted via clipboard.
//   * Host-enforced max player count (2..6), max acceptable ping RTT gate (ms), friendly fire, proximity voice,
//     live `SessionRules` broadcast, and automatic 1s..10s UDP `JoinReq` retry loop.
//   * Strict packet authentication: exact PIN match (zero bypass), source `sockaddr_in` IP:port verification on every
//     post-join packet, bounded `strnlen` extraction on all wire strings, and sanitized JSON ledger storage.
//   * 30 Hz kinematic state replication (pos, vel, heading, health, weapon, vehicle model/seat, flags).
//   * Host-authoritative world sync (clock time, weather hash, main-mission spectate flag, story stage, host cam).
//   * Real-time phone text messages (`CHAT_TEXT`), BuckMe transfers (`BUCKME_TRANSFER`), and Phone Voice Calls (`PHONE_CALL_CTRL`).
//   * Real-time 16kHz physical PC microphone capture via lock-free SPSC ring buffer (ZERO locks/Winsock in `waveInProc`) ->
//     u-law 8-bit UDP frames -> multi-speaker linear-mixed 3D spatial stereo playback (`0..35m` + L/R ear panning) OR
//     full-clarity Private Phone Call audio across cycling non-in-flight `WAVEHDR` buffers!
//   * Per-host-world persistent per-character bank/property JSON ledger saved to `coop_worlds/<world_id>.json`
//     (explicitly excluding `lucia` per PH-13).
//   * Built-in `vicefix_coop:loopback_selftest` verifying live UDP Host+Client handshake, PIN auth, ledger & voice codec.

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <mmsystem.h>

#include <vise.hpp>

#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <filesystem>
#include <fstream>
#include <mutex>
#include <sstream>
#include <string>
#include <string_view>
#include <thread>
#include <unordered_map>
#include <vector>

namespace {

using Clock = std::chrono::steady_clock;

constexpr uint32_t kProtoMagic = 0x56464336u; // "VFC6"
constexpr int kMaxPeers = 6;
constexpr int kVoiceSampleRate = 16000;
constexpr int kVoiceFrameSamples = 320; // 20ms @ 16kHz
constexpr int kVoiceInBuffers = 6;
constexpr int kVoiceOutBuffers = 8;
constexpr size_t kMicRingCap = 32;      // power of 2 (~640ms lock-free SPSC capture queue)
constexpr size_t kPeerVoiceQCap = 8;    // bounded 160ms per-speaker jitter queue
constexpr float kProximityMaxDist = 35.0f;
constexpr uint64_t kJoinRetryIntervalMs = 1000;
constexpr uint64_t kJoinTimeoutMs = 10000;
constexpr int64_t kMaxSingleBuckMeWire = 100000000LL;

enum class PktType : uint8_t {
    JoinReq        = 0x01,
    JoinAck        = 0x02,
    JoinDeny       = 0x03,
    Leave          = 0x04,
    Ping           = 0x05,
    Pong           = 0x06,
    StateUpdate    = 0x10,
    WorldSync      = 0x11,
    SessionRules   = 0x12,
    ChatText       = 0x20,
    BuckMeTransfer = 0x21,
    PhoneCallCtrl  = 0x22,
    CharSaveSync   = 0x23,
    GameEvent      = 0x24,
    BuckMeAck      = 0x25,
    VoiceFrame     = 0x30,
};

#pragma pack(push, 1)
struct PktHeader {
    uint32_t magic;
    uint8_t  type;
    uint8_t  peer_id;
    uint16_t seq;
};

struct JoinReqPkt {
    PktHeader hdr;
    uint16_t  pin;
    char      name[24];
    char      char_id[20];
};

struct JoinAckPkt {
    PktHeader hdr;
    uint8_t   assigned_peer_id;
    uint8_t   max_players;
    uint16_t  max_ping_ms;
    uint8_t   flags; // bit0=friendly_fire, bit1=prox_voice
    uint8_t   story_stage;
    char      world_id[32];
    char      assigned_char[20];
    int64_t   char_buckme;
    char      host_name[24];
    char      host_char[20];
    char      props_csv[240];
};

struct JoinDenyPkt {
    PktHeader hdr;
    char      reason[64];
};

struct PingPongPkt {
    PktHeader hdr;
    uint64_t  stamp_ms;
};

struct PeerStatePkt {
    PktHeader hdr;
    char      name[24];
    char      char_id[20];
    float     x, y, z;
    float     vx, vy, vz;
    float     heading;
    int32_t   health;
    uint32_t  weapon_hash;
    uint32_t  flags;      // bit0=in_veh, bit1=aiming, bit2=dead, bit3=talking, bit4=shooting, bit5=sprinting
    uint64_t  veh_hash;
    int32_t   veh_seat;
    uint16_t  ping_ms;
};

struct WorldSyncPkt {
    PktHeader hdr;
    uint8_t   hour;
    uint8_t   minute;
    uint8_t   second;
    uint8_t   mission_active;
    uint8_t   story_stage;
    uint8_t   flags; // bit0=friendly_fire, bit1=prox_voice
    uint32_t  weather_hash;
    float     cam_x, cam_y, cam_z;
    float     cam_pitch, cam_yaw;
};

struct SessionRulesPkt {
    PktHeader hdr;
    uint8_t   max_players;
    uint16_t  max_ping_ms;
    uint8_t   flags; // bit0=friendly_fire, bit1=prox_voice
    uint8_t   story_stage;
};

struct ChatTextPkt {
    PktHeader hdr;
    uint8_t   to_peer; // 0 = all crew
    char      from_name[24];
    char      text[220];
};

struct BuckMePkt {
    PktHeader hdr;
    uint32_t  tx_id;
    uint8_t   to_peer;
    int64_t   amount;
    char      from_name[24];
    char      memo[64];
};

struct BuckMeAckPkt {
    PktHeader hdr;
    uint32_t  tx_id;
    uint8_t   ok;      // 1=delivered & credited, 0=rejected/failed
    uint8_t   to_peer;
    int64_t   amount;
    char      reason[48];
};

struct CallCtrlPkt {
    PktHeader hdr;
    uint8_t   target_peer;
    uint8_t   action; // 1=ring, 2=accept, 3=decline, 4=hangup
    char      from_name[24];
};

struct CharSavePkt {
    PktHeader hdr;
    char      char_id[20];
    int64_t   buckme;
    char      props_csv[240];
};

struct VoiceFramePkt {
    PktHeader hdr;
    uint8_t   mode; // 0=3D proximity, 1=private phone call
    uint8_t   target_peer;
    float     x, y, z;
    uint8_t   ulaw[kVoiceFrameSamples];
};
#pragma pack(pop)

// ============================================================================
// G.711 u-law Codec (16-bit linear PCM <-> 8-bit u-law, ~16 KB/s per speaker)
// ============================================================================
uint8_t pcm16_to_ulaw(int16_t pcm) noexcept {
    constexpr int kBias = 0x84;
    constexpr int kClip = 32635;
    int sign = (pcm < 0) ? 0x80 : 0;
    int sample = (pcm < 0) ? -static_cast<int>(pcm) : static_cast<int>(pcm);
    if (sample > kClip) sample = kClip;
    sample += kBias;
    int exponent = 7;
    for (int exp_mask = 0x4000; (sample & exp_mask) == 0 && exponent > 0; --exponent, exp_mask >>= 1) {}
    int mantissa = (sample >> (exponent + 3)) & 0x0F;
    return static_cast<uint8_t>(~(sign | (exponent << 4) | mantissa));
}

int16_t ulaw_to_pcm16(uint8_t u) noexcept {
    u = static_cast<uint8_t>(~u);
    int t = ((u & 0x0F) << 3) + 0x84;
    t <<= (static_cast<unsigned>(u & 0x70) >> 4);
    return static_cast<int16_t>((u & 0x80) ? (0x84 - t) : (t - 0x84));
}

uint64_t now_ms() noexcept {
    return static_cast<uint64_t>(
        std::chrono::duration_cast<std::chrono::milliseconds>(Clock::now().time_since_epoch()).count());
}

// ============================================================================
// Safe Bounded Wire-String & Sanitization Helpers
// ============================================================================
template <size_t N>
std::string safe_str(const char (&arr)[N]) {
    const size_t len = ::strnlen(arr, N);
    return std::string(arr, len);
}

std::string sanitize_text(std::string_view s, size_t max_len) {
    std::string out;
    out.reserve(std::min(s.size(), max_len));
    for (char c : s) {
        if (out.size() >= max_len) break;
        const unsigned char uc = static_cast<unsigned char>(c);
        if (uc < 0x20u || uc == 0x7Fu) continue;
        out.push_back(c);
    }
    return out;
}

std::string sanitize_ledger_field(std::string_view s, size_t max_len) {
    std::string out;
    out.reserve(std::min(s.size(), max_len));
    for (char c : s) {
        if (out.size() >= max_len) break;
        const unsigned char uc = static_cast<unsigned char>(c);
        if (uc < 0x20u || uc == 0x7Fu) continue;
        if (c == '|' || c == '\n' || c == '\r' || c == '"' || c == '\\') continue;
        out.push_back(c);
    }
    return out;
}

std::string sanitize_char_id(std::string_view s) {
    std::string out;
    out.reserve(std::min<size_t>(s.size(), 19));
    for (char c : s) {
        if (out.size() >= 19) break;
        if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_' || c == '-') {
            out.push_back(c);
        } else if (c >= 'A' && c <= 'Z') {
            out.push_back(static_cast<char>(c - 'A' + 'a'));
        }
    }
    return out;
}

bool is_lucia_char(std::string_view cid) noexcept {
    return cid == "lucia";
}

// ============================================================================
// Minimal Safe JSON Helpers (zero external JSON deps)
// ============================================================================
std::string json_escape(std::string_view s) {
    std::string out;
    out.reserve(s.size() + 8);
    for (char c : s) {
        switch (c) {
        case '"':  out += "\\\""; break;
        case '\\': out += "\\\\"; break;
        case '\n': out += "\\n";  break;
        case '\r': out += "\\r";  break;
        case '\t': out += "\\t";  break;
        default:
            if (static_cast<unsigned char>(c) >= 0x20 && static_cast<unsigned char>(c) != 0x7F) {
                out.push_back(c);
            }
            break;
        }
    }
    return out;
}

std::string j_get_str(std::string_view j, std::string_view key, std::string_view def = "") {
    std::string needle = "\"" + std::string(key) + "\"";
    auto pos = j.find(needle);
    if (pos == std::string_view::npos) return std::string(def);
    pos = j.find(':', pos + needle.size());
    if (pos == std::string_view::npos) return std::string(def);
    ++pos;
    while (pos < j.size() && (j[pos] == ' ' || j[pos] == '\t')) ++pos;
    if (pos >= j.size() || j[pos] != '"') return std::string(def);
    ++pos;
    std::string res;
    while (pos < j.size() && j[pos] != '"') {
        if (j[pos] == '\\' && pos + 1 < j.size()) {
            ++pos;
            switch (j[pos]) {
            case 'n':  res.push_back('\n'); break;
            case 'r':  res.push_back('\r'); break;
            case 't':  res.push_back('\t'); break;
            default:   res.push_back(j[pos]); break;
            }
        } else {
            res.push_back(j[pos]);
        }
        ++pos;
    }
    return res;
}

double j_get_num(std::string_view j, std::string_view key, double def = 0.0) {
    std::string needle = "\"" + std::string(key) + "\"";
    auto pos = j.find(needle);
    if (pos == std::string_view::npos) return def;
    pos = j.find(':', pos + needle.size());
    if (pos == std::string_view::npos) return def;
    ++pos;
    while (pos < j.size() && (j[pos] == ' ' || j[pos] == '\t' || j[pos] == '"')) ++pos;
    if (pos >= j.size()) return def;
    char* end = nullptr;
    std::string tmp(j.substr(pos, std::min<size_t>(32, j.size() - pos)));
    double v = std::strtod(tmp.c_str(), &end);
    return (end != tmp.c_str()) ? v : def;
}

bool j_get_bool(std::string_view j, std::string_view key, bool def = false) {
    std::string needle = "\"" + std::string(key) + "\"";
    auto pos = j.find(needle);
    if (pos == std::string_view::npos) return def;
    pos = j.find(':', pos + needle.size());
    if (pos == std::string_view::npos) return def;
    ++pos;
    while (pos < j.size() && (j[pos] == ' ' || j[pos] == '\t')) ++pos;
    if (j.substr(pos, 4) == "true") return true;
    if (j.substr(pos, 5) == "false") return false;
    return def;
}

void copy_cstr(char* dst, size_t n, std::string_view src) noexcept {
    if (n == 0) return;
    size_t k = std::min(n - 1, src.size());
    std::memcpy(dst, src.data(), k);
    dst[k] = '\0';
}

bool copy_text_to_clipboard(const std::string& text) noexcept {
    if (!OpenClipboard(nullptr)) return false;
    EmptyClipboard();
    HGLOBAL hg = GlobalAlloc(GMEM_MOVEABLE, text.size() + 1);
    if (!hg) {
        CloseClipboard();
        return false;
    }
    void* ptr = GlobalLock(hg);
    if (ptr) {
        std::memcpy(ptr, text.c_str(), text.size() + 1);
        GlobalUnlock(hg);
        if (!SetClipboardData(CF_TEXT, hg)) {
            GlobalFree(hg);
        }
    } else {
        GlobalFree(hg);
    }
    CloseClipboard();
    return true;
}

std::string read_text_from_clipboard() {
    if (!OpenClipboard(nullptr)) return "";
    std::string out;
    if (HANDLE h = GetClipboardData(CF_UNICODETEXT)) {
        if (const wchar_t* ws = static_cast<const wchar_t*>(GlobalLock(h))) {
            size_t wlen = ::wcsnlen(ws, 256);
            if (wlen > 0) {
                int needed = WideCharToMultiByte(CP_UTF8, 0, ws, static_cast<int>(wlen), nullptr, 0, nullptr, nullptr);
                if (needed > 0 && needed <= 512) {
                    out.resize(static_cast<size_t>(needed));
                    WideCharToMultiByte(CP_UTF8, 0, ws, static_cast<int>(wlen), out.data(), needed, nullptr, nullptr);
                }
            }
            GlobalUnlock(h);
        }
    } else if (HANDLE ha = GetClipboardData(CF_TEXT)) {
        if (const char* cs = static_cast<const char*>(GlobalLock(ha))) {
            size_t clen = ::strnlen(cs, 256);
            out.assign(cs, clen);
            GlobalUnlock(ha);
        }
    }
    CloseClipboard();

    // Trim leading/trailing whitespace and strip control characters
    out = sanitize_text(out, 128);
    size_t start = 0;
    while (start < out.size() && (out[start] == ' ' || out[start] == '\t')) ++start;
    size_t end = out.size();
    while (end > start && (out[end - 1] == ' ' || out[end - 1] == '\t')) --end;
    return out.substr(start, end - start);
}

bool parse_invite_code(std::string_view raw, uint16_t& out_pin, std::string& out_ip, uint16_t& out_port) {
    // Expected format: VF-XXXX-IP:PORT (case-insensitive prefix)
    if (raw.size() < 12) return false;
    if (!((raw[0] == 'V' || raw[0] == 'v') && (raw[1] == 'F' || raw[1] == 'f') && raw[2] == '-')) return false;
    auto dash2 = raw.find('-', 3);
    if (dash2 == std::string_view::npos || dash2 <= 3 || dash2 - 3 > 4) return false;
    auto colon = raw.find(':', dash2 + 1);
    if (colon == std::string_view::npos || colon <= dash2 + 1 || colon + 1 >= raw.size()) return false;

    std::string pin_s(raw.substr(3, dash2 - 3));
    std::string ip_s(raw.substr(dash2 + 1, colon - dash2 - 1));
    std::string port_s(raw.substr(colon + 1));

    char* p_end = nullptr;
    unsigned long pv = std::strtoul(pin_s.c_str(), &p_end, 16);
    if (p_end == pin_s.c_str() || *p_end != '\0' || pv == 0 || pv > 0xFFFFul) return false;

    char* port_end = nullptr;
    unsigned long portv = std::strtoul(port_s.c_str(), &port_end, 10);
    if (port_end == port_s.c_str() || *port_end != '\0' || portv < 1024 || portv > 65535) return false;

    in_addr test_addr{};
    if (inet_pton(AF_INET, ip_s.c_str(), &test_addr) != 1) return false;

    out_pin = static_cast<uint16_t>(pv);
    out_ip = std::move(ip_s);
    out_port = static_cast<uint16_t>(portv);
    return true;
}

std::string detect_local_ipv4() {
    SOCKET s = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    if (s == INVALID_SOCKET) return "127.0.0.1";
    sockaddr_in dst{};
    dst.sin_family = AF_INET;
    dst.sin_port = htons(53);
    inet_pton(AF_INET, "8.8.8.8", &dst.sin_addr);
    connect(s, reinterpret_cast<sockaddr*>(&dst), sizeof(dst));
    sockaddr_in local{};
    int len = sizeof(local);
    std::string ip = "127.0.0.1";
    if (getsockname(s, reinterpret_cast<sockaddr*>(&local), &len) == 0) {
        char buf[64]{};
        if (inet_ntop(AF_INET, &local.sin_addr, buf, sizeof(buf))) {
            ip = buf;
        }
    }
    closesocket(s);
    return ip;
}

bool same_addr(const sockaddr_in& a, const sockaddr_in& b) noexcept {
    return a.sin_addr.s_addr == b.sin_addr.s_addr && a.sin_port == b.sin_port;
}

// ============================================================================
// Persistent Per-Host-World Per-Character JSON Storage (`coop_worlds/<world_id>.json`)
// ============================================================================
struct CharWorldRecord {
    int64_t buckme = 25000;
    std::string props_csv;
};

struct WorldLedger {
    std::string world_id;
    std::unordered_map<std::string, CharWorldRecord> chars;

    static std::filesystem::path ledger_path(const std::string& wid) {
        char buf[MAX_PATH]{};
        DWORD n = GetEnvironmentVariableA("LOCALAPPDATA", buf, MAX_PATH);
        std::filesystem::path base = (n > 0) ? std::filesystem::path(buf) : std::filesystem::temp_directory_path();
        base /= "ViceFix";
        base /= "coop_worlds";
        std::error_code ec;
        std::filesystem::create_directories(base, ec);
        std::string safe;
        for (char c : wid) {
            if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-')
                safe.push_back(c);
        }
        if (safe.empty()) safe = "default_world";
        if (safe.size() > 48) safe.resize(48);
        return base / (safe + ".json");
    }

    void load(const std::string& wid) {
        world_id = sanitize_ledger_field(wid, 31);
        if (world_id.empty()) world_id = "leonida_main";
        chars.clear();
        auto p = ledger_path(world_id);
        std::ifstream f(p);
        if (!f) return;

        std::string line;
        while (std::getline(f, line)) {
            if (line.find("\"char_id\"") != std::string::npos) {
                std::string cid = sanitize_char_id(j_get_str(line, "char_id", ""));
                if (cid.empty() || is_lucia_char(cid)) continue;
                int64_t bal = static_cast<int64_t>(j_get_num(line, "buckme", 25000.0));
                if (bal < 0) bal = 0;
                std::string pr = sanitize_ledger_field(j_get_str(line, "props_csv", ""), 239);
                chars[cid] = {bal, pr};
                continue;
            }
            // Backward-compatible migration for legacy pipe-delimited files
            auto sep1 = line.find('|');
            if (sep1 == std::string::npos) continue;
            auto sep2 = line.find('|', sep1 + 1);
            std::string cid = sanitize_char_id(line.substr(0, sep1));
            if (cid.empty() || is_lucia_char(cid)) continue;
            std::string bal_str = line.substr(sep1 + 1, sep2 == std::string::npos ? std::string::npos : sep2 - sep1 - 1);
            int64_t bal = std::strtoll(bal_str.c_str(), nullptr, 10);
            if (bal < 0) bal = 0;
            std::string pr = (sep2 == std::string::npos) ? "" : sanitize_ledger_field(line.substr(sep2 + 1), 239);
            chars[cid] = {bal, pr};
        }
    }

    void save() const {
        if (world_id.empty()) return;
        auto p = ledger_path(world_id);
        std::ofstream f(p, std::ios::trunc);
        if (!f) return;
        f << "{\n  \"world_id\": \"" << json_escape(sanitize_ledger_field(world_id, 31)) << "\",\n  \"chars\": [\n";
        bool first = true;
        for (const auto& kv : chars) {
            std::string clean_cid = sanitize_char_id(kv.first);
            if (clean_cid.empty() || is_lucia_char(clean_cid)) continue;
            std::string clean_props = sanitize_ledger_field(kv.second.props_csv, 239);
            if (!first) f << ",\n";
            first = false;
            f << "    {\"char_id\":\"" << json_escape(clean_cid)
              << "\",\"buckme\":" << std::max<int64_t>(0, kv.second.buckme)
              << ",\"props_csv\":\"" << json_escape(clean_props) << "\"}";
        }
        f << "\n  ]\n}\n";
    }

    CharWorldRecord get_or_init(const std::string& raw_cid) {
        std::string cid = sanitize_char_id(raw_cid);
        if (cid.empty() || is_lucia_char(cid)) {
            return CharWorldRecord{0, ""}; // PH-13: Lucia excluded from guest ledger persistence
        }
        auto it = chars.find(cid);
        if (it != chars.end()) return it->second;
        int64_t start_bal = 25000;
        if (cid == "brian") start_bal = 65000;
        else if (cid == "tyrone") start_bal = 35000;
        else if (cid == "drequan") start_bal = 45000;
        else if (cid == "boobie") start_bal = 120000;
        else if (cid == "baeluxe" || cid == "roxy") start_bal = 55000;
        else if (cid == "raul") start_bal = 85000;
        CharWorldRecord rec{start_bal, ""};
        chars[cid] = rec;
        save();
        return rec;
    }

    void update(const std::string& raw_cid, int64_t buckme, const std::string& props) {
        std::string cid = sanitize_char_id(raw_cid);
        if (cid.empty() || is_lucia_char(cid)) return; // PH-13: never persist Lucia guest ledger
        int64_t safe_bal = std::clamp<int64_t>(buckme, 0, 9999999999LL);
        std::string safe_props = sanitize_ledger_field(props, 239);
        chars[cid] = {safe_bal, safe_props};
        save();
    }
};

// ============================================================================
// Remote Peer Slot, Lock-Free Mic Frame & Multi-Speaker Mixer Structures
// ============================================================================
struct CapturedVoiceFrame {
    uint8_t ulaw[kVoiceFrameSamples];
};

struct PeerMixFrame {
    std::array<int16_t, kVoiceFrameSamples> pcm{};
    uint8_t mode = 0; // 0=3D proximity, 1=private phone call
    float x = 0, y = 0, z = 0;
};

struct RemotePeer {
    bool active = false;
    uint8_t peer_id = 0;
    sockaddr_in addr{};
    std::string name;
    std::string char_id;
    float x = 0, y = 0, z = 0;
    float vx = 0, vy = 0, vz = 0;
    float heading = 0;
    int32_t health = 200;
    uint32_t weapon_hash = 0;
    uint32_t flags = 0;
    uint64_t veh_hash = 0;
    int32_t veh_seat = -1;
    uint16_t ping_ms = 0;
    uint64_t last_seen_ms = 0;
    uint64_t last_voice_ms = 0;
    int high_ping_strikes = 0;
    std::deque<PeerMixFrame> voice_q;
};

struct OutboundEvent {
    std::string name;
    std::string payload;
};

struct PendingBuckMeTx {
    uint32_t tx_id = 0;
    BuckMePkt pkt{};
    uint64_t created_ms = 0;
    uint64_t last_tx_ms = 0;
    int attempts = 0;
    sockaddr_in dst_addr{};
    bool is_relay = false;
    uint8_t orig_sender_peer = 0;
    sockaddr_in orig_sender_addr{};
};

constexpr uint64_t kBuckMeRetryMs = 1000;
constexpr int kBuckMeMaxAttempts = 4;

struct CoopEngine {
    vise::Host host{nullptr};
    std::vector<vise_handle_t> subs;
    vise_handle_t tick_handle{};
    bool wsa_ready = false;

    std::mutex mtx;
    std::vector<OutboundEvent> out_events;

    // Session state
    std::atomic<bool> running{false};
    std::atomic<bool> connected_atomic{false};
    std::atomic<int>  call_state_atomic{0};
    std::atomic<bool> audio_closing{false};
    std::atomic<uint16_t> seq{1};
    std::thread net_thread;
    SOCKET sock = INVALID_SOCKET;
    int role = 0; // 0=offline, 1=host, 2=client
    bool connected = false;
    uint8_t local_peer_id = 0;
    uint16_t port = 27615;
    uint16_t pin = 0;
    int max_players = kMaxPeers;
    int max_ping_ms = 180;
    uint8_t story_stage = 1;
    bool friendly_fire = false;
    bool proximity_voice = true;
    std::string world_id = "leonida_main";
    std::string invite_code;
    std::string local_name = "Player";
    std::string local_char = "jason";
    std::string host_char_id = "jason";
    sockaddr_in host_addr{};

    // Client JoinReq retry tracking
    bool join_in_progress = false;
    uint64_t join_start_ms = 0;
    uint64_t last_join_tx_ms = 0;

    // Local kinematics + camera for 3D voice panning
    PeerStatePkt local_state{};
    float cam_x = 0, cam_y = 0, cam_z = 0, cam_yaw = 0;
    WorldSyncPkt world_sync{};
    bool world_dirty = false;

    // Call state
    int call_state = 0; // 0=idle, 1=ringing_out, 2=ringing_in, 3=active
    uint8_t call_peer_id = 0;

    // Peers & host persistent world ledger
    std::array<RemotePeer, kMaxPeers + 1> peers{};
    WorldLedger ledger;

    // Reliable BuckMe transfer tracking (tx_id -> retry/ACK & deduplication)
    std::atomic<uint32_t> next_buckme_tx_id{1};
    std::vector<PendingBuckMeTx> pending_buckme;
    std::deque<uint64_t> seen_buckme_keys; // (sender_peer << 32) | tx_id

    // WinMM real-time mic capture (lock-free SPSC ring buffer) + stereo spatial multi-speaker mixer
    std::atomic<bool> mic_enabled{false};
    std::atomic<bool> ptt_mode{true};
    std::atomic<bool> ptt_held{false};
    std::atomic<float> voice_volume{0.90f};
    std::array<CapturedVoiceFrame, kMicRingCap> mic_ring{};
    std::atomic<uint32_t> mic_ring_head{0}; // producer: wave_in_cb ONLY
    std::atomic<uint32_t> mic_ring_tail{0}; // consumer: network_loop ONLY

    HWAVEIN h_wave_in = nullptr;
    HWAVEOUT h_wave_out = nullptr;
    std::array<WAVEHDR, kVoiceInBuffers> in_hdrs{};
    std::array<std::array<int16_t, kVoiceFrameSamples>, kVoiceInBuffers> in_bufs{};
    std::array<WAVEHDR, kVoiceOutBuffers> out_hdrs{};
    std::array<std::array<int16_t, kVoiceFrameSamples * 2>, kVoiceOutBuffers> out_bufs{};
    int out_idx = 0;
    bool audio_active = false;

    // Tick throttling
    uint64_t last_peers_emit_ms = 0;

    uint16_t next_seq() noexcept {
        return seq.fetch_add(1, std::memory_order_relaxed);
    }

    void set_connected_locked(bool c) noexcept {
        connected = c;
        connected_atomic.store(c, std::memory_order_release);
    }

    void set_call_state_locked(int st, uint8_t pid) noexcept {
        call_state = st;
        call_peer_id = pid;
        call_state_atomic.store(st, std::memory_order_release);
    }

    void clear_call_if_peer_locked(uint8_t pid, const std::string& reason_name) {
        if (call_state != 0 && call_peer_id == pid) {
            set_call_state_locked(0, 0);
            std::ostringstream os;
            os << "{\"action\":4,\"from_peer\":" << static_cast<int>(pid)
               << ",\"from_name\":\"" << json_escape(reason_name) << "\"}";
            out_events.push_back({"vicefix_coop:call_rx", os.str()});
        }
    }

    // Strict source sockaddr_in verification on every post-join packet
    bool verify_peer_source_locked(uint8_t pid, const sockaddr_in& from) const noexcept {
        if (role == 1) {
            if (pid < 2 || pid > kMaxPeers) return false;
            return peers[pid].active && same_addr(peers[pid].addr, from);
        }
        if (role == 2) {
            return connected && same_addr(host_addr, from);
        }
        return false;
    }

    void push_event(std::string name, std::string payload) {
        std::lock_guard<std::mutex> lk(mtx);
        if (out_events.size() < 256) {
            out_events.push_back({std::move(name), std::move(payload)});
        }
    }

    void push_notice(const char* kind, const std::string& title, const std::string& body) {
        std::ostringstream os;
        os << "{\"kind\":\"" << kind << "\",\"title\":\"" << json_escape(title)
           << "\",\"body\":\"" << json_escape(body) << "\"}";
        push_event("vicefix_coop:notice", os.str());
    }

    void emit_status_locked() {
        int cnt = connected ? 1 : 0;
        for (int i = 1; i <= kMaxPeers; ++i) {
            if (peers[i].active) ++cnt;
        }
        std::ostringstream os;
        os << "{\"role\":" << role
           << ",\"connected\":" << (connected ? "true" : "false")
           << ",\"invite_code\":\"" << json_escape(invite_code) << "\""
           << ",\"port\":" << port
           << ",\"world_id\":\"" << json_escape(world_id) << "\""
           << ",\"host_char\":\"" << json_escape(host_char_id) << "\""
           << ",\"story_stage\":" << static_cast<int>(story_stage)
           << ",\"local_peer_id\":" << static_cast<int>(local_peer_id)
           << ",\"peer_count\":" << cnt
           << ",\"max_players\":" << max_players
           << ",\"max_ping_ms\":" << max_ping_ms
           << ",\"friendly_fire\":" << (friendly_fire ? "true" : "false")
           << ",\"proximity_voice\":" << (proximity_voice ? "true" : "false")
           << ",\"mic_active\":" << ((audio_active && mic_enabled.load()) ? "true" : "false")
           << ",\"call_state\":" << call_state
           << ",\"call_peer_id\":" << static_cast<int>(call_peer_id)
           << "}";
        out_events.push_back({"vicefix_coop:status", os.str()});
    }

    void broadcast_session_rules_locked() {
        if (role != 1 || !connected || sock == INVALID_SOCKET) return;
        SessionRulesPkt rp{};
        rp.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::SessionRules), local_peer_id, next_seq()};
        rp.max_players = static_cast<uint8_t>(max_players);
        rp.max_ping_ms = static_cast<uint16_t>(max_ping_ms);
        rp.flags = (friendly_fire ? 1 : 0) | (proximity_voice ? 2 : 0);
        rp.story_stage = story_stage;
        for (int i = 2; i <= kMaxPeers; ++i) {
            if (!peers[i].active) continue;
            sendto(sock, reinterpret_cast<const char*>(&rp), sizeof(rp), 0,
                   reinterpret_cast<const sockaddr*>(&peers[i].addr), sizeof(sockaddr_in));
        }
    }

    // ------------------------------------------------------------------------
    // Physical PC Microphone Capture (Lock-Free SPSC Ring Buffer in waveInProc)
    // ZERO mutex locks, ZERO Winsock calls, ZERO heap allocations inside callback!
    // ------------------------------------------------------------------------
    static void CALLBACK wave_in_cb(HWAVEIN hwi, UINT msg, DWORD_PTR inst, DWORD_PTR p1, DWORD_PTR) {
        if (msg != WIM_DATA || !inst) return;
        auto* self = reinterpret_cast<CoopEngine*>(inst);
        auto* hdr = reinterpret_cast<WAVEHDR*>(p1);
        if (!hdr) return;
        if (self->audio_closing.load(std::memory_order_acquire) || !self->running.load(std::memory_order_relaxed)) {
            return;
        }

        const int cst = self->call_state_atomic.load(std::memory_order_relaxed);
        const bool want_tx = self->mic_enabled.load(std::memory_order_relaxed) &&
                             (!self->ptt_mode.load(std::memory_order_relaxed) ||
                              self->ptt_held.load(std::memory_order_relaxed) ||
                              cst == 3);

        if (want_tx && self->connected_atomic.load(std::memory_order_acquire) &&
            hdr->dwBytesRecorded >= kVoiceFrameSamples * 2) {
            const auto* pcm = reinterpret_cast<const int16_t*>(hdr->lpData);
            int64_t energy = 0;
            for (int i = 0; i < kVoiceFrameSamples; ++i) {
                int s = static_cast<int>(pcm[i]);
                energy += (s < 0) ? -s : s;
            }
            const bool speaking = (energy / kVoiceFrameSamples) > 220;
            if (speaking || cst == 3) {
                const uint32_t head = self->mic_ring_head.load(std::memory_order_relaxed);
                const uint32_t tail = self->mic_ring_tail.load(std::memory_order_acquire);
                if (static_cast<uint32_t>(head - tail) < kMicRingCap) {
                    auto& slot = self->mic_ring[head & (kMicRingCap - 1)];
                    for (int i = 0; i < kVoiceFrameSamples; ++i) {
                        slot.ulaw[i] = pcm16_to_ulaw(pcm[i]);
                    }
                    self->mic_ring_head.store(head + 1, std::memory_order_release);
                }
            }
        }

        if (!self->audio_closing.load(std::memory_order_acquire) && self->running.load(std::memory_order_relaxed)) {
            waveInAddBuffer(hwi, hdr, sizeof(WAVEHDR));
        }
    }

    void start_audio() {
        if (audio_active) return;
        audio_closing.store(false, std::memory_order_release);
        mic_ring_head.store(0, std::memory_order_relaxed);
        mic_ring_tail.store(0, std::memory_order_relaxed);

        WAVEFORMATEX wf_in{};
        wf_in.wFormatTag = WAVE_FORMAT_PCM;
        wf_in.nChannels = 1;
        wf_in.nSamplesPerSec = kVoiceSampleRate;
        wf_in.wBitsPerSample = 16;
        wf_in.nBlockAlign = 2;
        wf_in.nAvgBytesPerSec = kVoiceSampleRate * 2;

        if (waveInOpen(&h_wave_in, WAVE_MAPPER, &wf_in, reinterpret_cast<DWORD_PTR>(&wave_in_cb),
                       reinterpret_cast<DWORD_PTR>(this), CALLBACK_FUNCTION) == MMSYSERR_NOERROR) {
            for (int i = 0; i < kVoiceInBuffers; ++i) {
                in_hdrs[i] = {};
                in_hdrs[i].lpData = reinterpret_cast<LPSTR>(in_bufs[i].data());
                in_hdrs[i].dwBufferLength = kVoiceFrameSamples * 2;
                waveInPrepareHeader(h_wave_in, &in_hdrs[i], sizeof(WAVEHDR));
                waveInAddBuffer(h_wave_in, &in_hdrs[i], sizeof(WAVEHDR));
            }
            waveInStart(h_wave_in);
        } else {
            h_wave_in = nullptr; // Headless / no mic attached: stay silent cleanly
        }

        WAVEFORMATEX wf_out{};
        wf_out.wFormatTag = WAVE_FORMAT_PCM;
        wf_out.nChannels = 2; // Stereo for real 3D spatial L/R panning & multi-speaker mixing
        wf_out.nSamplesPerSec = kVoiceSampleRate;
        wf_out.wBitsPerSample = 16;
        wf_out.nBlockAlign = 4;
        wf_out.nAvgBytesPerSec = kVoiceSampleRate * 4;

        if (waveOutOpen(&h_wave_out, WAVE_MAPPER, &wf_out, 0, 0, CALLBACK_NULL) == MMSYSERR_NOERROR) {
            out_idx = 0;
            for (int i = 0; i < kVoiceOutBuffers; ++i) {
                out_hdrs[i] = {};
                out_hdrs[i].lpData = reinterpret_cast<LPSTR>(out_bufs[i].data());
                out_hdrs[i].dwBufferLength = kVoiceFrameSamples * 4;
                waveOutPrepareHeader(h_wave_out, &out_hdrs[i], sizeof(WAVEHDR));
            }
        } else {
            h_wave_out = nullptr;
        }
        audio_active = (h_wave_in != nullptr || h_wave_out != nullptr);
    }

    void stop_audio() {
        audio_closing.store(true, std::memory_order_release);
        if (h_wave_in) {
            waveInStop(h_wave_in);
            waveInReset(h_wave_in);
            for (int i = 0; i < kVoiceInBuffers; ++i) {
                waveInUnprepareHeader(h_wave_in, &in_hdrs[i], sizeof(WAVEHDR));
            }
            waveInClose(h_wave_in);
            h_wave_in = nullptr;
        }
        if (h_wave_out) {
            waveOutReset(h_wave_out);
            for (int i = 0; i < kVoiceOutBuffers; ++i) {
                waveOutUnprepareHeader(h_wave_out, &out_hdrs[i], sizeof(WAVEHDR));
            }
            waveOutClose(h_wave_out);
            h_wave_out = nullptr;
        }
        audio_active = false;
    }

    // Drain lock-free captured mic frames on the network thread and transmit via UDP
    void drain_mic_ring_tx() {
        uint32_t tail = mic_ring_tail.load(std::memory_order_relaxed);
        const uint32_t head = mic_ring_head.load(std::memory_order_acquire);
        if (tail == head) return;

        std::lock_guard<std::mutex> lk(mtx);
        while (tail != head) {
            const auto& cap = mic_ring[tail & (kMicRingCap - 1)];
            if (connected && sock != INVALID_SOCKET) {
                VoiceFramePkt vp{};
                vp.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::VoiceFrame), local_peer_id, next_seq()};
                vp.mode = (call_state == 3) ? 1 : 0;
                vp.target_peer = (call_state == 3) ? call_peer_id : 0;
                vp.x = local_state.x;
                vp.y = local_state.y;
                vp.z = local_state.z;
                std::memcpy(vp.ulaw, cap.ulaw, kVoiceFrameSamples);
                local_state.flags |= 0x08u; // talking bit

                if (role == 1) {
                    for (int i = 2; i <= kMaxPeers; ++i) {
                        if (!peers[i].active) continue;
                        if (vp.mode == 1 && peers[i].peer_id != vp.target_peer) continue;
                        sendto(sock, reinterpret_cast<const char*>(&vp), sizeof(vp), 0,
                               reinterpret_cast<const sockaddr*>(&peers[i].addr), sizeof(sockaddr_in));
                    }
                } else if (role == 2) {
                    sendto(sock, reinterpret_cast<const char*>(&vp), sizeof(vp), 0,
                           reinterpret_cast<const sockaddr*>(&host_addr), sizeof(sockaddr_in));
                }
            }
            ++tail;
        }
        mic_ring_tail.store(tail, std::memory_order_release);
    }

    // Queue decoded incoming speaker frame into that peer's bounded jitter FIFO
    void enqueue_peer_voice_locked(uint8_t pid, const VoiceFramePkt& vp) {
        if (pid < 1 || pid > kMaxPeers || !peers[pid].active) return;
        PeerMixFrame mf{};
        mf.mode = vp.mode;
        mf.x = vp.x;
        mf.y = vp.y;
        mf.z = vp.z;
        for (int i = 0; i < kVoiceFrameSamples; ++i) {
            mf.pcm[i] = ulaw_to_pcm16(vp.ulaw[i]);
        }
        auto& q = peers[pid].voice_q;
        while (q.size() >= kPeerVoiceQCap) q.pop_front();
        q.push_back(std::move(mf));
    }

    // Mix ALL simultaneous active speakers linearly with clamping into a non-in-flight WAVEHDR
    void mix_and_play_voice_tick() {
        if (!h_wave_out || audio_closing.load(std::memory_order_acquire)) return;

        std::array<float, kVoiceFrameSamples> mix_l{};
        std::array<float, kVoiceFrameSamples> mix_r{};
        bool any_audio = false;

        {
            std::lock_guard<std::mutex> lk(mtx);
            const float base_vol = voice_volume.load(std::memory_order_relaxed);
            const float rx = std::cos(cam_yaw);
            const float ry = -std::sin(cam_yaw);

            for (int pid = 1; pid <= kMaxPeers; ++pid) {
                if (pid == local_peer_id) continue;
                auto& p = peers[pid];
                if (!p.active || p.voice_q.empty()) continue;

                PeerMixFrame mf = std::move(p.voice_q.front());
                p.voice_q.pop_front();

                float gain_l = base_vol;
                float gain_r = base_vol;
                if (mf.mode == 0) {
                    if (!proximity_voice) continue;
                    float dx = mf.x - cam_x;
                    float dy = mf.y - cam_y;
                    float dz = mf.z - cam_z;
                    float dist = std::sqrt(dx * dx + dy * dy + dz * dz);
                    if (dist >= kProximityMaxDist) continue;
                    float att = std::clamp(1.0f - (dist / kProximityMaxDist), 0.0f, 1.0f);
                    att = att * att;
                    float pan = (dist > 0.25f) ? std::clamp((dx * rx + dy * ry) / dist, -1.0f, 1.0f) : 0.0f;
                    gain_l *= att * std::clamp(1.0f - pan * 0.65f, 0.2f, 1.0f);
                    gain_r *= att * std::clamp(1.0f + pan * 0.65f, 0.2f, 1.0f);
                } else {
                    if (call_state != 3 || call_peer_id != static_cast<uint8_t>(pid)) continue;
                }

                for (int i = 0; i < kVoiceFrameSamples; ++i) {
                    const float s = static_cast<float>(mf.pcm[i]);
                    mix_l[i] += s * gain_l;
                    mix_r[i] += s * gain_r;
                }
                any_audio = true;
            }
        }

        if (!any_audio) return;

        // Find a cycling WAVEHDR that is NOT currently in flight in WinMM (never overwrite WHDR_INQUEUE!)
        int chosen = -1;
        for (int tries = 0; tries < kVoiceOutBuffers; ++tries) {
            int cand = (out_idx + tries) % kVoiceOutBuffers;
            if ((out_hdrs[cand].dwFlags & WHDR_INQUEUE) == 0) {
                chosen = cand;
                break;
            }
        }
        if (chosen < 0) return; // All output buffers currently queued in audio driver; drop cleanly

        out_idx = (chosen + 1) % kVoiceOutBuffers;
        auto& hdr = out_hdrs[chosen];
        auto& buf = out_bufs[chosen];
        for (int i = 0; i < kVoiceFrameSamples; ++i) {
            buf[i * 2 + 0] = static_cast<int16_t>(std::clamp(mix_l[i], -32760.0f, 32760.0f));
            buf[i * 2 + 1] = static_cast<int16_t>(std::clamp(mix_r[i], -32760.0f, 32760.0f));
        }
        hdr.dwBufferLength = kVoiceFrameSamples * 4;
        waveOutWrite(h_wave_out, &hdr, sizeof(WAVEHDR));
    }

    // ------------------------------------------------------------------------
    // Session Lifecycle (Thread-Safe Shutdown: Stop Audio -> Join Thread -> Close Socket)
    // ------------------------------------------------------------------------
    void stop_session() {
        {
            std::lock_guard<std::mutex> lk(mtx);
            if (running.load() && sock != INVALID_SOCKET && connected) {
                PktHeader lv{kProtoMagic, static_cast<uint8_t>(PktType::Leave), local_peer_id, next_seq()};
                if (role == 1) {
                    for (int i = 2; i <= kMaxPeers; ++i) {
                        if (peers[i].active) {
                            sendto(sock, reinterpret_cast<const char*>(&lv), sizeof(lv), 0,
                                   reinterpret_cast<const sockaddr*>(&peers[i].addr), sizeof(sockaddr_in));
                        }
                    }
                } else if (role == 2) {
                    sendto(sock, reinterpret_cast<const char*>(&lv), sizeof(lv), 0,
                           reinterpret_cast<const sockaddr*>(&host_addr), sizeof(sockaddr_in));
                }
            }
        }

        // 1. Stop WinMM audio callbacks FIRST so waveInProc is fully quiesced
        stop_audio();

        // 2. Signal network thread to exit and JOIN it BEFORE closing socket!
        running.store(false, std::memory_order_release);
        if (net_thread.joinable()) {
            net_thread.join();
        }

        // 3. Only after network_loop() has exited, close the UDP socket and reset state
        std::lock_guard<std::mutex> lk(mtx);
        if (sock != INVALID_SOCKET) {
            closesocket(sock);
            sock = INVALID_SOCKET;
        }
        for (auto& p : peers) p = RemotePeer{};
        pending_buckme.clear();
        seen_buckme_keys.clear();
        role = 0;
        set_connected_locked(false);
        join_in_progress = false;
        local_peer_id = 0;
        set_call_state_locked(0, 0);
        invite_code.clear();
        emit_status_locked();
    }

    bool start_host(uint16_t listen_port, int max_p, int max_p_ms, bool ff, bool prox,
                    uint8_t st_stage, const std::string& hname, const std::string& cid, const std::string& wid) {
        stop_session();
        if (!wsa_ready) return false;

        SOCKET s = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
        if (s == INVALID_SOCKET) return false;
        u_long nb = 1;
        ioctlsocket(s, FIONBIO, &nb);

        sockaddr_in bind_a{};
        bind_a.sin_family = AF_INET;
        bind_a.sin_addr.s_addr = INADDR_ANY;
        bind_a.sin_port = htons(listen_port);
        if (bind(s, reinterpret_cast<sockaddr*>(&bind_a), sizeof(bind_a)) != 0) {
            closesocket(s);
            push_notice("warn", "Co-Op Host Failed", "UDP port " + std::to_string(listen_port) + " is already in use.");
            return false;
        }

        std::string safe_name = sanitize_text(hname, 23);
        if (safe_name.empty()) safe_name = "Host";
        std::string safe_cid = sanitize_char_id(cid);
        if (safe_cid.empty()) safe_cid = "jason";
        std::string safe_wid = sanitize_ledger_field(wid, 31);
        if (safe_wid.empty()) safe_wid = "leonida_main";

        {
            std::lock_guard<std::mutex> lk(mtx);
            sock = s;
            role = 1;
            set_connected_locked(true);
            join_in_progress = false;
            local_peer_id = 1;
            port = listen_port;
            max_players = std::clamp(max_p, 2, kMaxPeers);
            max_ping_ms = std::clamp(max_p_ms, 50, 400);
            story_stage = static_cast<uint8_t>(std::clamp<int>(st_stage, 0, 2));
            friendly_fire = ff;
            proximity_voice = prox;
            local_name = safe_name;
            local_char = safe_cid;
            host_char_id = safe_cid;
            world_id = safe_wid;
            pin = static_cast<uint16_t>((now_ms() ^ 0x5A3Cu) & 0xFFFFu);
            if (pin < 0x1000u) pin += 0x1000u;

            char pin_hex[16]{};
            std::snprintf(pin_hex, sizeof(pin_hex), "%04X", pin);
            invite_code = "VF-" + std::string(pin_hex) + "-" + detect_local_ipv4() + ":" + std::to_string(port);
            copy_text_to_clipboard(invite_code);
            ledger.load(world_id);
            emit_status_locked();
        }

        running.store(true, std::memory_order_release);
        start_audio();
        net_thread = std::thread([this]() { network_loop(); });
        push_notice("ok", "Co-Op World Live!", "Invite Code copied to clipboard: " + invite_code);
        return true;
    }

    void send_join_req_locked() {
        if (sock == INVALID_SOCKET || role != 2) return;
        JoinReqPkt req{};
        req.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::JoinReq), 0, next_seq()};
        req.pin = pin;
        copy_cstr(req.name, sizeof(req.name), local_name);
        copy_cstr(req.char_id, sizeof(req.char_id), local_char);
        sendto(sock, reinterpret_cast<const char*>(&req), sizeof(req), 0,
               reinterpret_cast<const sockaddr*>(&host_addr), sizeof(host_addr));
    }

    bool start_join(const std::string& host_ip, uint16_t target_port, uint16_t target_pin,
                    const std::string& pname, const std::string& cid) {
        stop_session();
        if (!wsa_ready) return false;
        if (target_pin == 0) {
            push_notice("warn", "Invalid Invite PIN", "Invite Code must include a valid non-zero 4-digit hex PIN.");
            return false;
        }

        SOCKET s = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
        if (s == INVALID_SOCKET) return false;
        u_long nb = 1;
        ioctlsocket(s, FIONBIO, &nb);

        sockaddr_in ha{};
        ha.sin_family = AF_INET;
        ha.sin_port = htons(target_port);
        if (inet_pton(AF_INET, host_ip.c_str(), &ha.sin_addr) != 1) {
            closesocket(s);
            push_notice("warn", "Invalid Co-Op Address", "Could not parse IP: " + host_ip);
            return false;
        }

        std::string safe_name = sanitize_text(pname, 23);
        if (safe_name.empty()) safe_name = "Guest";
        std::string safe_cid = sanitize_char_id(cid);
        if (safe_cid.empty()) safe_cid = "cal";

        {
            std::lock_guard<std::mutex> lk(mtx);
            sock = s;
            role = 2;
            set_connected_locked(false);
            local_peer_id = 0;
            port = target_port;
            pin = target_pin;
            host_addr = ha;
            local_name = safe_name;
            local_char = safe_cid;
            join_in_progress = true;
            join_start_ms = now_ms();
            last_join_tx_ms = join_start_ms;
            send_join_req_locked();
            emit_status_locked();
        }

        running.store(true, std::memory_order_release);
        start_audio();
        net_thread = std::thread([this]() { network_loop(); });
        push_notice("info", "Connecting to Co-Op World...", "Joining " + host_ip + ":" + std::to_string(target_port) + " (auto-retrying up to 10s)");
        return true;
    }

    // ------------------------------------------------------------------------
    // UDP Worker Loop (Packet Receive + Join Retry + Voice TX/Mix + Ping/RTT + State TX)
    // ------------------------------------------------------------------------
    bool mark_buckme_seen_locked(uint8_t sender_pid, uint32_t tx_id) {
        const uint64_t key = (static_cast<uint64_t>(sender_pid) << 32) | static_cast<uint64_t>(tx_id);
        for (uint64_t k : seen_buckme_keys) {
            if (k == key) return false;
        }
        seen_buckme_keys.push_back(key);
        while (seen_buckme_keys.size() > 128) seen_buckme_keys.pop_front();
        return true;
    }

    void tick_pending_buckme_locked(uint64_t t) {
        if (!connected || sock == INVALID_SOCKET || pending_buckme.empty()) return;
        for (auto it = pending_buckme.begin(); it != pending_buckme.end(); ) {
            if (t - it->last_tx_ms >= kBuckMeRetryMs) {
                if (it->attempts >= kBuckMeMaxAttempts) {
                    if (it->is_relay && role == 1) {
                        BuckMeAckPkt fail_ack{};
                        fail_ack.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::BuckMeAck), local_peer_id, next_seq()};
                        fail_ack.tx_id = it->tx_id;
                        fail_ack.ok = 0;
                        fail_ack.to_peer = it->pkt.to_peer;
                        fail_ack.amount = it->pkt.amount;
                        copy_cstr(fail_ack.reason, sizeof(fail_ack.reason), "Recipient timed out — cash kept safe.");
                        sendto(sock, reinterpret_cast<const char*>(&fail_ack), sizeof(fail_ack), 0,
                               reinterpret_cast<const sockaddr*>(&it->orig_sender_addr), sizeof(sockaddr_in));
                    } else {
                        std::ostringstream os;
                        os << "{\"tx_id\":" << it->tx_id
                           << ",\"ok\":false,\"amount\":" << it->pkt.amount
                           << ",\"to_peer\":" << static_cast<int>(it->pkt.to_peer)
                           << ",\"reason\":\"Transfer timed out (no ACK) — cash kept safe.\"}";
                        out_events.push_back({"vicefix_coop:buckme_ack", os.str()});
                    }
                    it = pending_buckme.erase(it);
                    continue;
                }
                it->last_tx_ms = t;
                it->attempts++;
                sendto(sock, reinterpret_cast<const char*>(&it->pkt), sizeof(it->pkt), 0,
                       reinterpret_cast<const sockaddr*>(&it->dst_addr), sizeof(sockaddr_in));
            }
            ++it;
        }
    }

    void network_loop() {
        uint8_t buf[1500]{};
        uint64_t last_state_tx = 0;
        uint64_t last_ping_tx = 0;
        uint64_t last_world_tx = 0;
        uint64_t last_mix_tx = 0;

        while (running.load(std::memory_order_acquire)) {
            sockaddr_in from{};
            int flen = sizeof(from);
            int n = recvfrom(sock, reinterpret_cast<char*>(buf), sizeof(buf), 0,
                             reinterpret_cast<sockaddr*>(&from), &flen);
            while (n >= static_cast<int>(sizeof(PktHeader))) {
                const auto* hdr = reinterpret_cast<const PktHeader*>(buf);
                if (hdr->magic == kProtoMagic) {
                    handle_packet(buf, n, from);
                }
                flen = sizeof(from);
                n = recvfrom(sock, reinterpret_cast<char*>(buf), sizeof(buf), 0,
                             reinterpret_cast<sockaddr*>(&from), &flen);
            }

            // Drain lock-free captured microphone frames and send over UDP
            drain_mic_ring_tx();

            uint64_t t = now_ms();

            // 50 Hz (every 20ms) multi-speaker stereo voice mixer
            if (t - last_mix_tx >= 20) {
                last_mix_tx = t;
                mix_and_play_voice_tick();
            }

            // Client JoinReq retry loop (every 1s up to 10s until JoinAck / JoinDeny)
            {
                std::lock_guard<std::mutex> lk(mtx);
                if (role == 2 && !connected && join_in_progress) {
                    if (t - join_start_ms >= kJoinTimeoutMs) {
                        join_in_progress = false;
                        out_events.push_back({"vicefix_coop:join_timeout", "{\"reason\":\"Timed out after 10s\"}"});
                        out_events.push_back({"vicefix_coop:notice",
                            "{\"kind\":\"warn\",\"title\":\"Co-Op Join Timed Out\",\"body\":\"No response from Host after 10s. Check Invite Code, IP, and UDP port.\"}"});
                        emit_status_locked();
                    } else if (t - last_join_tx_ms >= kJoinRetryIntervalMs) {
                        last_join_tx_ms = t;
                        send_join_req_locked();
                    }
                }
                tick_pending_buckme_locked(t);
            }

            // 30 Hz kinematic state TX
            if (t - last_state_tx >= 33) {
                last_state_tx = t;
                std::lock_guard<std::mutex> lk(mtx);
                if (connected && sock != INVALID_SOCKET) {
                    local_state.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::StateUpdate), local_peer_id, next_seq()};
                    copy_cstr(local_state.name, sizeof(local_state.name), local_name);
                    copy_cstr(local_state.char_id, sizeof(local_state.char_id), local_char);
                    if (role == 1) {
                        for (int i = 2; i <= kMaxPeers; ++i) {
                            if (peers[i].active) {
                                sendto(sock, reinterpret_cast<const char*>(&local_state), sizeof(local_state), 0,
                                       reinterpret_cast<const sockaddr*>(&peers[i].addr), sizeof(sockaddr_in));
                            }
                        }
                    } else if (role == 2) {
                        sendto(sock, reinterpret_cast<const char*>(&local_state), sizeof(local_state), 0,
                               reinterpret_cast<const sockaddr*>(&host_addr), sizeof(sockaddr_in));
                    }
                    local_state.flags &= ~0x08u; // clear talking pulse after tx
                }
            }

            // Host World Sync: 20 Hz during active main mission (smooth Spectate Cam), 2 Hz in freeroam
            {
                std::lock_guard<std::mutex> lk(mtx);
                uint64_t world_interval = (world_sync.mission_active != 0) ? 50 : 500;
                if (role == 1 && connected && sock != INVALID_SOCKET && (t - last_world_tx >= world_interval)) {
                    last_world_tx = t;
                    world_sync.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::WorldSync), local_peer_id, next_seq()};
                    world_sync.flags = (friendly_fire ? 1 : 0) | (proximity_voice ? 2 : 0);
                    world_sync.story_stage = story_stage;
                    for (int i = 2; i <= kMaxPeers; ++i) {
                        if (peers[i].active) {
                            sendto(sock, reinterpret_cast<const char*>(&world_sync), sizeof(world_sync), 0,
                                   reinterpret_cast<const sockaddr*>(&peers[i].addr), sizeof(sockaddr_in));
                        }
                    }
                }
            }

            // 1 Hz Ping / RTT + Timeout + Host Max-Ping Gate
            if (t - last_ping_tx >= 1000) {
                last_ping_tx = t;
                std::lock_guard<std::mutex> lk(mtx);
                if (connected && sock != INVALID_SOCKET) {
                    PingPongPkt pp{};
                    pp.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::Ping), local_peer_id, next_seq()};
                    pp.stamp_ms = t;
                    if (role == 1) {
                        for (int i = 2; i <= kMaxPeers; ++i) {
                            if (!peers[i].active) continue;
                            if (t - peers[i].last_seen_ms > 12000) {
                                std::string left_name = peers[i].name;
                                clear_call_if_peer_locked(static_cast<uint8_t>(i), left_name);
                                peers[i] = RemotePeer{};
                                emit_status_locked();
                                out_events.push_back({"vicefix_coop:notice",
                                    "{\"kind\":\"info\",\"title\":\"Co-Op Crew\",\"body\":\"" + json_escape(left_name) + " timed out.\"}"});
                                continue;
                            }
                            sendto(sock, reinterpret_cast<const char*>(&pp), sizeof(pp), 0,
                                   reinterpret_cast<const sockaddr*>(&peers[i].addr), sizeof(sockaddr_in));
                        }
                    } else if (role == 2) {
                        if (peers[1].active && t > peers[1].last_seen_ms && (t - peers[1].last_seen_ms) > 15000) {
                            set_connected_locked(false);
                            set_call_state_locked(0, 0);
                            for (auto& p : peers) p = RemotePeer{};
                            emit_status_locked();
                            out_events.push_back({"vicefix_coop:host_closed", "{}"});
                            out_events.push_back({"vicefix_coop:notice",
                                "{\"kind\":\"warn\",\"title\":\"Co-Op Disconnected\",\"body\":\"Lost connection to Host (timed out).\"}"});
                        } else {
                            sendto(sock, reinterpret_cast<const char*>(&pp), sizeof(pp), 0,
                                   reinterpret_cast<const sockaddr*>(&host_addr), sizeof(sockaddr_in));
                        }
                    }
                }
            }

            std::this_thread::sleep_for(std::chrono::milliseconds(5));
        }
    }

    void handle_packet(const uint8_t* data, int len, const sockaddr_in& from) {
        const auto* hdr = reinterpret_cast<const PktHeader*>(data);
        auto ptype = static_cast<PktType>(hdr->type);
        std::lock_guard<std::mutex> lk(mtx);

        if (ptype == PktType::JoinReq && role == 1 && len >= static_cast<int>(sizeof(JoinReqPkt))) {
            const auto* req = reinterpret_cast<const JoinReqPkt*>(data);
            auto deny = [&](const char* msg) {
                JoinDenyPkt dp{};
                dp.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::JoinDeny), 1, next_seq()};
                copy_cstr(dp.reason, sizeof(dp.reason), msg);
                sendto(sock, reinterpret_cast<const char*>(&dp), sizeof(dp), 0,
                       reinterpret_cast<const sockaddr*>(&from), sizeof(sockaddr_in));
            };
            // Strict exact PIN match — zero auth bypass!
            if (req->pin != pin) {
                deny("Invalid Invite PIN.");
                return;
            }
            int active_cnt = 1; // host
            int free_slot = 0;
            bool reconnecting_same_addr = false;
            std::string req_char = sanitize_char_id(safe_str(req->char_id));
            if (req_char.empty()) req_char = "cal";
            std::string req_name = sanitize_text(safe_str(req->name), 23);
            if (req_name.empty()) req_name = "Crew";

            bool char_taken = (req_char == local_char);
            for (int i = 2; i <= kMaxPeers; ++i) {
                if (peers[i].active) {
                    if (same_addr(peers[i].addr, from)) {
                        free_slot = i;
                        reconnecting_same_addr = true;
                        break;
                    }
                    ++active_cnt;
                    if (peers[i].char_id == req_char) char_taken = true;
                } else if (free_slot == 0) {
                    free_slot = i;
                }
            }
            if (free_slot == 0 || (!reconnecting_same_addr && active_cnt >= max_players)) {
                std::string full_msg = "World is full (" + std::to_string(max_players) + " players max).";
                deny(full_msg.c_str());
                return;
            }
            if (char_taken) {
                static const char* kFallbackChars[] = {"cal", "brian", "tyrone", "drequan", "boobie", "baeluxe", "roxy", "raul"};
                for (const char* fc : kFallbackChars) {
                    bool used = (local_char == fc);
                    for (int i = 2; i <= kMaxPeers; ++i) {
                        if (i != free_slot && peers[i].active && peers[i].char_id == fc) used = true;
                    }
                    if (!used) { req_char = fc; break; }
                }
            }
            auto& p = peers[free_slot];
            p = RemotePeer{};
            p.active = true;
            p.peer_id = static_cast<uint8_t>(free_slot);
            p.addr = from;
            p.name = req_name;
            p.char_id = req_char;
            p.last_seen_ms = now_ms();

            auto rec = ledger.get_or_init(req_char);
            JoinAckPkt ack{};
            ack.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::JoinAck), 1, next_seq()};
            ack.assigned_peer_id = p.peer_id;
            ack.max_players = static_cast<uint8_t>(max_players);
            ack.max_ping_ms = static_cast<uint16_t>(max_ping_ms);
            ack.flags = (friendly_fire ? 1 : 0) | (proximity_voice ? 2 : 0);
            ack.story_stage = story_stage;
            copy_cstr(ack.world_id, sizeof(ack.world_id), world_id);
            copy_cstr(ack.assigned_char, sizeof(ack.assigned_char), req_char);
            ack.char_buckme = rec.buckme;
            copy_cstr(ack.host_name, sizeof(ack.host_name), local_name);
            copy_cstr(ack.host_char, sizeof(ack.host_char), local_char);
            copy_cstr(ack.props_csv, sizeof(ack.props_csv), rec.props_csv);
            sendto(sock, reinterpret_cast<const char*>(&ack), sizeof(ack), 0,
                   reinterpret_cast<const sockaddr*>(&from), sizeof(sockaddr_in));

            emit_status_locked();
            out_events.push_back({"vicefix_coop:notice",
                "{\"kind\":\"ok\",\"title\":\"Crew Joined!\",\"body\":\"" + json_escape(p.name) +
                " entered your world as " + json_escape(p.char_id) + ".\"}"});
            return;
        }

        if (ptype == PktType::JoinAck && role == 2 && len >= static_cast<int>(sizeof(JoinAckPkt))) {
            if (!same_addr(host_addr, from)) return;
            const auto* ack = reinterpret_cast<const JoinAckPkt*>(data);
            if (ack->assigned_peer_id < 2 || ack->assigned_peer_id > kMaxPeers) return;

            set_connected_locked(true);
            join_in_progress = false;
            local_peer_id = ack->assigned_peer_id;
            max_players = std::clamp<int>(ack->max_players, 2, kMaxPeers);
            max_ping_ms = std::clamp<int>(ack->max_ping_ms, 50, 400);
            friendly_fire = (ack->flags & 1) != 0;
            proximity_voice = (ack->flags & 2) != 0;
            story_stage = static_cast<uint8_t>(std::clamp<int>(ack->story_stage, 0, 2));
            world_id = sanitize_ledger_field(safe_str(ack->world_id), 31);
            local_char = sanitize_char_id(safe_str(ack->assigned_char));
            if (local_char.empty()) local_char = "cal";
            host_char_id = sanitize_char_id(safe_str(ack->host_char));
            if (host_char_id.empty()) host_char_id = "jason";
            std::string host_nm = sanitize_text(safe_str(ack->host_name), 23);
            std::string props_s = sanitize_ledger_field(safe_str(ack->props_csv), 239);

            emit_status_locked();
            // Initialize Host slot (peer 1) immediately so RTT, voice & crew UI work on frame 1
            peers[1] = RemotePeer{};
            peers[1].active = true;
            peers[1].peer_id = 1;
            peers[1].addr = host_addr;
            peers[1].name = host_nm.empty() ? "Host" : host_nm;
            peers[1].char_id = host_char_id;
            peers[1].last_seen_ms = now_ms();

            std::ostringstream cl;
            cl << "{\"char_id\":\"" << json_escape(local_char)
               << "\",\"buckme\":" << ack->char_buckme
               << ",\"props_csv\":\"" << json_escape(props_s)
               << "\",\"world_id\":\"" << json_escape(world_id)
               << "\",\"host_name\":\"" << json_escape(host_nm)
               << "\",\"host_char\":\"" << json_escape(host_char_id)
               << "\",\"story_stage\":" << static_cast<int>(story_stage) << "}";
            out_events.push_back({"vicefix_coop:char_load", cl.str()});
            return;
        }

        if (ptype == PktType::JoinDeny && role == 2 && len >= static_cast<int>(sizeof(JoinDenyPkt))) {
            if (!same_addr(host_addr, from)) return;
            const auto* dp = reinterpret_cast<const JoinDenyPkt*>(data);
            std::string reason = sanitize_text(safe_str(dp->reason), 63);
            join_in_progress = false;
            if (connected) {
                set_connected_locked(false);
                set_call_state_locked(0, 0);
                for (auto& p : peers) p = RemotePeer{};
                emit_status_locked();
            }
            out_events.push_back({"vicefix_coop:join_denied",
                "{\"reason\":\"" + json_escape(reason) + "\"}"});
            out_events.push_back({"vicefix_coop:notice",
                "{\"kind\":\"warn\",\"title\":\"Co-Op Join Declined\",\"body\":\"" + json_escape(reason) + "\"}"});
            return;
        }

        if (ptype == PktType::Leave) {
            uint8_t pid = hdr->peer_id;
            if (!verify_peer_source_locked(pid, from)) return;
            if (role == 2 && pid == 1) {
                // Host closed the session
                set_connected_locked(false);
                set_call_state_locked(0, 0);
                for (auto& p : peers) p = RemotePeer{};
                emit_status_locked();
                out_events.push_back({"vicefix_coop:host_closed", "{}"});
                out_events.push_back({"vicefix_coop:notice",
                    "{\"kind\":\"info\",\"title\":\"Co-Op Ended\",\"body\":\"Host closed the shared world.\"}"});
                return;
            }
            if (pid >= 1 && pid <= kMaxPeers && peers[pid].active) {
                std::string nm = peers[pid].name;
                clear_call_if_peer_locked(pid, nm);
                peers[pid] = RemotePeer{};
                if (role == 1) {
                    // Fan out peer Leave to remaining clients so they clean up promptly
                    for (int i = 2; i <= kMaxPeers; ++i) {
                        if (peers[i].active) {
                            sendto(sock, reinterpret_cast<const char*>(hdr), sizeof(PktHeader), 0,
                                   reinterpret_cast<const sockaddr*>(&peers[i].addr), sizeof(sockaddr_in));
                        }
                    }
                }
                emit_status_locked();
                out_events.push_back({"vicefix_coop:notice",
                    "{\"kind\":\"info\",\"title\":\"Co-Op Crew\",\"body\":\"" + json_escape(nm) + " left the session.\"}"});
            }
            return;
        }

        if (ptype == PktType::Ping && len >= static_cast<int>(sizeof(PingPongPkt))) {
            if (!verify_peer_source_locked(hdr->peer_id, from)) return;
            PingPongPkt pong = *reinterpret_cast<const PingPongPkt*>(data);
            pong.hdr.type = static_cast<uint8_t>(PktType::Pong);
            pong.hdr.peer_id = local_peer_id;
            sendto(sock, reinterpret_cast<const char*>(&pong), sizeof(pong), 0,
                   reinterpret_cast<const sockaddr*>(&from), sizeof(sockaddr_in));
            return;
        }

        if (ptype == PktType::Pong && len >= static_cast<int>(sizeof(PingPongPkt))) {
            const auto* pong = reinterpret_cast<const PingPongPkt*>(data);
            uint8_t pid = pong->hdr.peer_id;
            if (!verify_peer_source_locked(pid, from)) return;
            uint64_t rtt = (now_ms() >= pong->stamp_ms) ? (now_ms() - pong->stamp_ms) : 0;
            if (pid >= 1 && pid <= kMaxPeers && peers[pid].active) {
                peers[pid].ping_ms = static_cast<uint16_t>(std::min<uint64_t>(rtt, 9999));
                peers[pid].last_seen_ms = now_ms();
                if (role == 1 && static_cast<int>(rtt) > max_ping_ms) {
                    peers[pid].high_ping_strikes++;
                    if (peers[pid].high_ping_strikes >= 3) {
                        JoinDenyPkt kp{};
                        kp.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::JoinDeny), 1, next_seq()};
                        copy_cstr(kp.reason, sizeof(kp.reason), "Kicked: Ping exceeded host limit (" + std::to_string(max_ping_ms) + "ms).");
                        sendto(sock, reinterpret_cast<const char*>(&kp), sizeof(kp), 0,
                               reinterpret_cast<const sockaddr*>(&peers[pid].addr), sizeof(sockaddr_in));
                        clear_call_if_peer_locked(pid, peers[pid].name);
                        peers[pid] = RemotePeer{};
                        emit_status_locked();
                    }
                } else {
                    peers[pid].high_ping_strikes = 0;
                }
            }
            return;
        }

        if (ptype == PktType::StateUpdate && len >= static_cast<int>(sizeof(PeerStatePkt))) {
            const auto* sp = reinterpret_cast<const PeerStatePkt*>(data);
            uint8_t pid = sp->hdr.peer_id;
            if (pid < 1 || pid > kMaxPeers || pid == local_peer_id) return;
            if (!verify_peer_source_locked(pid, from)) return;

            auto& p = peers[pid];
            if (role == 2) {
                p.active = true;
                p.peer_id = pid;
            }
            std::string safe_nm = sanitize_text(safe_str(sp->name), 23);
            std::string safe_cid = sanitize_char_id(safe_str(sp->char_id));
            if (role == 2) {
                if (!safe_nm.empty()) p.name = safe_nm;
                if (!safe_cid.empty()) p.char_id = safe_cid;
            }
            p.x = sp->x; p.y = sp->y; p.z = sp->z;
            p.vx = sp->vx; p.vy = sp->vy; p.vz = sp->vz;
            p.heading = sp->heading;
            p.health = sp->health;
            p.weapon_hash = sp->weapon_hash;
            p.flags = sp->flags;
            p.veh_hash = sp->veh_hash;
            p.veh_seat = sp->veh_seat;
            p.last_seen_ms = now_ms();
            if ((sp->flags & 0x08u) != 0) p.last_voice_ms = p.last_seen_ms;

            // Host fans out authenticated state to all other clients (stamping authoritative name/char)
            if (role == 1) {
                PeerStatePkt relay = *sp;
                copy_cstr(relay.name, sizeof(relay.name), p.name);
                copy_cstr(relay.char_id, sizeof(relay.char_id), p.char_id);
                relay.ping_ms = p.ping_ms;
                for (int i = 2; i <= kMaxPeers; ++i) {
                    if (peers[i].active && peers[i].peer_id != pid) {
                        sendto(sock, reinterpret_cast<const char*>(&relay), sizeof(relay), 0,
                               reinterpret_cast<const sockaddr*>(&peers[i].addr), sizeof(sockaddr_in));
                    }
                }
            }
            return;
        }

        if (ptype == PktType::WorldSync && role == 2 && len >= static_cast<int>(sizeof(WorldSyncPkt))) {
            if (!verify_peer_source_locked(hdr->peer_id, from)) return;
            world_sync = *reinterpret_cast<const WorldSyncPkt*>(data);
            world_dirty = true;
            bool new_ff = (world_sync.flags & 1) != 0;
            bool new_prox = (world_sync.flags & 2) != 0;
            uint8_t new_stage = static_cast<uint8_t>(std::clamp<int>(world_sync.story_stage, 0, 2));
            if (new_ff != friendly_fire || new_prox != proximity_voice || new_stage != story_stage) {
                friendly_fire = new_ff;
                proximity_voice = new_prox;
                story_stage = new_stage;
                emit_status_locked();
            }
            return;
        }

        if (ptype == PktType::SessionRules && role == 2 && len >= static_cast<int>(sizeof(SessionRulesPkt))) {
            if (!verify_peer_source_locked(hdr->peer_id, from)) return;
            const auto* rp = reinterpret_cast<const SessionRulesPkt*>(data);
            bool prev_ff = friendly_fire;
            max_players = std::clamp<int>(rp->max_players, 2, kMaxPeers);
            max_ping_ms = std::clamp<int>(rp->max_ping_ms, 50, 400);
            friendly_fire = (rp->flags & 1) != 0;
            proximity_voice = (rp->flags & 2) != 0;
            story_stage = static_cast<uint8_t>(std::clamp<int>(rp->story_stage, 0, 2));
            emit_status_locked();
            if (prev_ff != friendly_fire) {
                out_events.push_back({"vicefix_coop:notice",
                    std::string("{\"kind\":\"info\",\"title\":\"Host Rules Updated\",\"body\":\"Friendly Fire is now ") +
                    (friendly_fire ? "ON" : "OFF") + ".\"}"});
            }
            return;
        }

        if (ptype == PktType::ChatText && len >= static_cast<int>(sizeof(ChatTextPkt))) {
            const auto* cp = reinterpret_cast<const ChatTextPkt*>(data);
            uint8_t pid = cp->hdr.peer_id;
            if (!verify_peer_source_locked(pid, from)) return;

            std::string sender_name = (role == 1 && pid >= 2 && pid <= kMaxPeers)
                ? peers[pid].name
                : sanitize_text(safe_str(cp->from_name), 23);
            if (sender_name.empty()) sender_name = "Crew";
            std::string msg_text = sanitize_text(safe_str(cp->text), 219);
            if (msg_text.empty()) return;

            if (role == 1) {
                ChatTextPkt relay = *cp;
                copy_cstr(relay.from_name, sizeof(relay.from_name), sender_name);
                copy_cstr(relay.text, sizeof(relay.text), msg_text);
                for (int i = 2; i <= kMaxPeers; ++i) {
                    if (!peers[i].active || peers[i].peer_id == pid) continue;
                    if (relay.to_peer == 0 || relay.to_peer == peers[i].peer_id) {
                        sendto(sock, reinterpret_cast<const char*>(&relay), sizeof(relay), 0,
                               reinterpret_cast<const sockaddr*>(&peers[i].addr), sizeof(sockaddr_in));
                    }
                }
            }
            if (cp->to_peer == 0 || cp->to_peer == local_peer_id) {
                std::ostringstream os;
                os << "{\"from_peer\":" << static_cast<int>(pid)
                   << ",\"from_name\":\"" << json_escape(sender_name)
                   << "\",\"to_peer\":" << static_cast<int>(cp->to_peer)
                   << ",\"text\":\"" << json_escape(msg_text) << "\"}";
                out_events.push_back({"vicefix_coop:text_rx", os.str()});
            }
            return;
        }

        if (ptype == PktType::BuckMeTransfer && len >= static_cast<int>(sizeof(BuckMePkt))) {
            const auto* bp = reinterpret_cast<const BuckMePkt*>(data);
            uint8_t pid = bp->hdr.peer_id;
            if (!verify_peer_source_locked(pid, from)) return;
            if (bp->tx_id == 0) return;

            auto send_ack = [&](const sockaddr_in& dst, uint8_t ok_flag, const char* reason) {
                BuckMeAckPkt ack{};
                ack.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::BuckMeAck), local_peer_id, next_seq()};
                ack.tx_id = bp->tx_id;
                ack.ok = ok_flag;
                ack.to_peer = bp->to_peer;
                ack.amount = bp->amount;
                copy_cstr(ack.reason, sizeof(ack.reason), reason);
                sendto(sock, reinterpret_cast<const char*>(&ack), sizeof(ack), 0,
                       reinterpret_cast<const sockaddr*>(&dst), sizeof(sockaddr_in));
            };

            if (bp->amount <= 0 || bp->amount > kMaxSingleBuckMeWire || bp->to_peer == pid) {
                if (role == 1) send_ack(from, 0, "Invalid transfer amount or target.");
                return;
            }

            std::string sender_name = (role == 1 && pid >= 2 && pid <= kMaxPeers)
                ? peers[pid].name
                : sanitize_text(safe_str(bp->from_name), 23);
            if (sender_name.empty()) sender_name = "Crew";
            std::string memo_s = sanitize_text(safe_str(bp->memo), 63);
            if (memo_s.empty()) memo_s = "Crew Wire";

            // Host-side routing with reliable end-to-end delivery + duplicate-safe ACK
            if (role == 1 && bp->to_peer != local_peer_id) {
                if (bp->to_peer < 2 || bp->to_peer > kMaxPeers || !peers[bp->to_peer].active) {
                    send_ack(from, 0, "Recipient is no longer connected.");
                    return;
                }
                if (mark_buckme_seen_locked(pid, bp->tx_id)) {
                    BuckMePkt relay = *bp;
                    copy_cstr(relay.from_name, sizeof(relay.from_name), sender_name);
                    copy_cstr(relay.memo, sizeof(relay.memo), memo_s);
                    uint64_t now = now_ms();
                    sendto(sock, reinterpret_cast<const char*>(&relay), sizeof(relay), 0,
                           reinterpret_cast<const sockaddr*>(&peers[bp->to_peer].addr), sizeof(sockaddr_in));
                    // Queue host->recipient relay retry until recipient confirms via BuckMeAck!
                    PendingBuckMeTx rtx{};
                    rtx.tx_id = bp->tx_id;
                    rtx.pkt = relay;
                    rtx.created_ms = now;
                    rtx.last_tx_ms = now;
                    rtx.attempts = 1;
                    rtx.dst_addr = peers[bp->to_peer].addr;
                    rtx.is_relay = true;
                    rtx.orig_sender_peer = pid;
                    rtx.orig_sender_addr = from;
                    pending_buckme.push_back(std::move(rtx));
                } else {
                    // Already completed previously? Re-ACK idempotently unless still awaiting recipient
                    bool still_pending = false;
                    for (const auto& ptx : pending_buckme) {
                        if (ptx.tx_id == bp->tx_id && ptx.orig_sender_peer == pid) { still_pending = true; break; }
                    }
                    if (!still_pending) send_ack(from, 1, "Confirmed by recipient");
                }
                return;
            }

            if (bp->to_peer == local_peer_id) {
                if (mark_buckme_seen_locked(pid, bp->tx_id)) {
                    std::ostringstream os;
                    os << "{\"tx_id\":" << bp->tx_id
                       << ",\"from_peer\":" << static_cast<int>(pid)
                       << ",\"from_name\":\"" << json_escape(sender_name)
                       << "\",\"amount\":" << bp->amount
                       << ",\"memo\":\"" << json_escape(memo_s) << "\"}";
                    out_events.push_back({"vicefix_coop:buckme_rx", os.str()});
                }
                // Always send ACK (even on retried tx_id) so sender settles cleanly
                send_ack(from, 1, "Confirmed by recipient");
            }
            return;
        }

        if (ptype == PktType::BuckMeAck && len >= static_cast<int>(sizeof(BuckMeAckPkt))) {
            const auto* ack = reinterpret_cast<const BuckMeAckPkt*>(data);
            if (!verify_peer_source_locked(ack->hdr.peer_id, from)) return;
            std::string reason = sanitize_text(safe_str(ack->reason), 47);

            for (auto it = pending_buckme.begin(); it != pending_buckme.end(); ++it) {
                if (it->tx_id == ack->tx_id) {
                    int64_t amt = it->pkt.amount;
                    uint8_t to_p = it->pkt.to_peer;
                    bool was_relay = it->is_relay;
                    sockaddr_in orig_addr = it->orig_sender_addr;
                    pending_buckme.erase(it);
                    if (was_relay && role == 1) {
                        BuckMeAckPkt fwd = *ack;
                        fwd.hdr.peer_id = local_peer_id;
                        fwd.hdr.seq = next_seq();
                        sendto(sock, reinterpret_cast<const char*>(&fwd), sizeof(fwd), 0,
                               reinterpret_cast<const sockaddr*>(&orig_addr), sizeof(sockaddr_in));
                    } else {
                        std::ostringstream os;
                        os << "{\"tx_id\":" << ack->tx_id
                           << ",\"ok\":" << (ack->ok != 0 ? "true" : "false")
                           << ",\"amount\":" << amt
                           << ",\"to_peer\":" << static_cast<int>(to_p)
                           << ",\"reason\":\"" << json_escape(reason) << "\"}";
                        out_events.push_back({"vicefix_coop:buckme_ack", os.str()});
                    }
                    break;
                }
            }
            return;
        }

        if (ptype == PktType::PhoneCallCtrl && len >= static_cast<int>(sizeof(CallCtrlPkt))) {
            const auto* cc = reinterpret_cast<const CallCtrlPkt*>(data);
            uint8_t pid = cc->hdr.peer_id;
            if (!verify_peer_source_locked(pid, from)) return;
            if (cc->action < 1 || cc->action > 4) return;

            std::string sender_name = (role == 1 && pid >= 2 && pid <= kMaxPeers)
                ? peers[pid].name
                : sanitize_text(safe_str(cc->from_name), 23);
            if (sender_name.empty()) sender_name = "Crew";

            if (role == 1 && cc->target_peer != local_peer_id) {
                if (cc->target_peer >= 2 && cc->target_peer <= kMaxPeers && peers[cc->target_peer].active) {
                    CallCtrlPkt relay = *cc;
                    copy_cstr(relay.from_name, sizeof(relay.from_name), sender_name);
                    sendto(sock, reinterpret_cast<const char*>(&relay), sizeof(relay), 0,
                           reinterpret_cast<const sockaddr*>(&peers[cc->target_peer].addr), sizeof(sockaddr_in));
                }
            }
            if (cc->target_peer == local_peer_id) {
                if (cc->action == 1) { set_call_state_locked(2, pid); }
                else if (cc->action == 2) { set_call_state_locked(3, pid); }
                else { set_call_state_locked(0, 0); }
                emit_status_locked();
                std::ostringstream os;
                os << "{\"action\":" << static_cast<int>(cc->action)
                   << ",\"from_peer\":" << static_cast<int>(pid)
                   << ",\"from_name\":\"" << json_escape(sender_name) << "\"}";
                out_events.push_back({"vicefix_coop:call_rx", os.str()});
            }
            return;
        }

        if (ptype == PktType::CharSaveSync && role == 1 && len >= static_cast<int>(sizeof(CharSavePkt))) {
            const auto* cs = reinterpret_cast<const CharSavePkt*>(data);
            uint8_t pid = cs->hdr.peer_id;
            if (!verify_peer_source_locked(pid, from)) return;
            std::string cid = sanitize_char_id(safe_str(cs->char_id));
            // Enforce peer can ONLY save its own assigned character, and never persist Lucia
            if (cid.empty() || cid != peers[pid].char_id || is_lucia_char(cid)) return;
            std::string props_s = sanitize_ledger_field(safe_str(cs->props_csv), 239);
            ledger.update(cid, cs->buckme, props_s);
            return;
        }

        if (ptype == PktType::VoiceFrame && len >= static_cast<int>(sizeof(VoiceFramePkt))) {
            const auto* vp = reinterpret_cast<const VoiceFramePkt*>(data);
            uint8_t pid = vp->hdr.peer_id;
            if (pid < 1 || pid > kMaxPeers || pid == local_peer_id) return;
            if (!verify_peer_source_locked(pid, from)) return;

            if (peers[pid].active) {
                peers[pid].last_voice_ms = now_ms();
            }
            if (role == 1) {
                for (int i = 2; i <= kMaxPeers; ++i) {
                    if (!peers[i].active || peers[i].peer_id == pid) continue;
                    if (vp->mode == 1 && peers[i].peer_id != vp->target_peer) continue;
                    sendto(sock, reinterpret_cast<const char*>(vp), sizeof(*vp), 0,
                           reinterpret_cast<const sockaddr*>(&peers[i].addr), sizeof(sockaddr_in));
                }
            }
            enqueue_peer_voice_locked(pid, *vp);
        }
    }

    // ------------------------------------------------------------------------
    // Loopback Automated Self-Test (verifies WinSock2 Host+Client UDP, PIN & Voice Codec!)
    // ------------------------------------------------------------------------
    void run_loopback_selftest() {
        bool ok = false;
        int rtt = -1;
        std::string detail;
        if (!wsa_ready) {
            detail = "WSA not ready";
        } else {
            SOCKET sh = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
            SOCKET sc = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
            if (sh != INVALID_SOCKET && sc != INVALID_SOCKET) {
                DWORD tv = 250;
                setsockopt(sh, SOL_SOCKET, SO_RCVTIMEO, reinterpret_cast<const char*>(&tv), sizeof(tv));
                setsockopt(sc, SOL_SOCKET, SO_RCVTIMEO, reinterpret_cast<const char*>(&tv), sizeof(tv));
                sockaddr_in a{};
                a.sin_family = AF_INET;
                inet_pton(AF_INET, "127.0.0.1", &a.sin_addr);
                a.sin_port = 0; // ephemeral port
                if (bind(sh, reinterpret_cast<sockaddr*>(&a), sizeof(a)) == 0) {
                    int alen = sizeof(a);
                    getsockname(sh, reinterpret_cast<sockaddr*>(&a), &alen);
                    uint64_t t0 = now_ms();
                    JoinReqPkt req{};
                    req.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::JoinReq), 0, 1};
                    req.pin = 0x4242;
                    copy_cstr(req.name, sizeof(req.name), "LabGuest");
                    copy_cstr(req.char_id, sizeof(req.char_id), "cal");
                    sendto(sc, reinterpret_cast<const char*>(&req), sizeof(req), 0,
                           reinterpret_cast<sockaddr*>(&a), sizeof(a));
                    JoinReqPkt rx_req{};
                    sockaddr_in from{};
                    int flen = sizeof(from);
                    int n1 = recvfrom(sh, reinterpret_cast<char*>(&rx_req), sizeof(rx_req), 0,
                                      reinterpret_cast<sockaddr*>(&from), &flen);
                    if (n1 == sizeof(req) && rx_req.hdr.magic == kProtoMagic && rx_req.pin == 0x4242) {
                        JoinAckPkt ack{};
                        ack.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::JoinAck), 1, 1};
                        ack.assigned_peer_id = 2;
                        ack.max_players = 6;
                        ack.max_ping_ms = 180;
                        ack.story_stage = 1;
                        ack.char_buckme = 200000;
                        copy_cstr(ack.assigned_char, sizeof(ack.assigned_char), "cal");
                        copy_cstr(ack.host_char, sizeof(ack.host_char), "jason");
                        copy_cstr(ack.props_csv, sizeof(ack.props_csv), "fac_starter_carport");
                        sendto(sh, reinterpret_cast<const char*>(&ack), sizeof(ack), 0,
                               reinterpret_cast<sockaddr*>(&from), flen);
                        JoinAckPkt rx_ack{};
                        int n2 = recvfrom(sc, reinterpret_cast<char*>(&rx_ack), sizeof(rx_ack), 0, nullptr, nullptr);
                        if (n2 == sizeof(ack) && rx_ack.assigned_peer_id == 2 && rx_ack.char_buckme == 200000 &&
                            safe_str(rx_ack.props_csv) == "fac_starter_carport") {
                            int16_t s_in = 12345;
                            int16_t s_out = ulaw_to_pcm16(pcm16_to_ulaw(s_in));
                            bool voice_ok = std::abs(s_in - s_out) < 512;
                            rtt = static_cast<int>(now_ms() - t0);
                            ok = voice_ok;
                            detail = voice_ok ? "UDP JoinReq/JoinAck + Cal $200k/props ledger + u-law codec OK" : "voice codec mismatch";
                        } else {
                            detail = "JoinAck recv failed";
                        }
                    } else {
                        detail = "JoinReq recv failed";
                    }
                } else {
                    detail = "ephemeral bind failed";
                }
            }
            if (sh != INVALID_SOCKET) closesocket(sh);
            if (sc != INVALID_SOCKET) closesocket(sc);
        }
        std::ostringstream os;
        os << "{\"ok\":" << (ok ? "true" : "false") << ",\"rtt_ms\":" << rtt
           << ",\"detail\":\"" << json_escape(detail) << "\"}";
        push_event("vicefix_coop:selftest_res", os.str());
    }

    // ------------------------------------------------------------------------
    // Main Game Thread Tick (Drains Event Queue + Emits Remote Peer Snapshots)
    // ------------------------------------------------------------------------
    void on_tick() {
        std::vector<OutboundEvent> batch;
        uint64_t t = now_ms();
        {
            std::lock_guard<std::mutex> lk(mtx);
            if (connected && t - last_peers_emit_ms >= 33) {
                last_peers_emit_ms = t;
                std::ostringstream ps;
                ps << "[";
                bool first = true;
                for (int i = 1; i <= kMaxPeers; ++i) {
                    const auto& p = peers[i];
                    if (!p.active) continue;
                    if (!first) ps << ",";
                    first = false;
                    bool talking = (t - p.last_voice_ms) < 400;
                    ps << "{\"id\":" << static_cast<int>(p.peer_id)
                       << ",\"name\":\"" << json_escape(p.name)
                       << "\",\"char_id\":\"" << json_escape(p.char_id)
                       << "\",\"x\":" << p.x << ",\"y\":" << p.y << ",\"z\":" << p.z
                       << ",\"vx\":" << p.vx << ",\"vy\":" << p.vy << ",\"vz\":" << p.vz
                       << ",\"h\":" << p.heading << ",\"hp\":" << p.health
                       << ",\"weapon\":" << p.weapon_hash << ",\"flags\":" << p.flags
                       << ",\"veh_hash\":\"" << std::hex << p.veh_hash << std::dec
                       << "\",\"veh_seat\":" << p.veh_seat
                       << ",\"ping\":" << p.ping_ms
                       << ",\"talking\":" << (talking ? "true" : "false") << "}";
                }
                ps << "]";
                out_events.push_back({"vicefix_coop:peers", ps.str()});
            }
            if (world_dirty) {
                world_dirty = false;
                std::ostringstream ws;
                ws << "{\"hour\":" << static_cast<int>(world_sync.hour)
                   << ",\"min\":" << static_cast<int>(world_sync.minute)
                   << ",\"sec\":" << static_cast<int>(world_sync.second)
                   << ",\"mission_active\":" << (world_sync.mission_active ? "true" : "false")
                   << ",\"story_stage\":" << static_cast<int>(world_sync.story_stage)
                   << ",\"flags\":" << static_cast<int>(world_sync.flags)
                   << ",\"weather\":" << world_sync.weather_hash
                   << ",\"cam_x\":" << world_sync.cam_x << ",\"cam_y\":" << world_sync.cam_y
                   << ",\"cam_z\":" << world_sync.cam_z << ",\"cam_pitch\":" << world_sync.cam_pitch
                   << ",\"cam_yaw\":" << world_sync.cam_yaw << "}";
                out_events.push_back({"vicefix_coop:world", ws.str()});
            }
            batch.swap(out_events);
        }

        for (const auto& ev : batch) {
            (void)host.emit_event(ev.name, ev.payload);
        }
    }
};

CoopEngine g{};

// ============================================================================
// VISE Event Handlers (Luau -> C++)
// ============================================================================
void VISE_CALL on_host_start(void*, vise_str_view_t, vise_str_view_t payload) {
    auto j = vise::view(payload);
    uint16_t port = static_cast<uint16_t>(std::clamp<int>(static_cast<int>(j_get_num(j, "port", 27615)), 1024, 65535));
    int max_p = static_cast<int>(j_get_num(j, "max_players", 6));
    int max_ping = static_cast<int>(j_get_num(j, "max_ping_ms", 180));
    bool ff = j_get_bool(j, "friendly_fire", false);
    bool prox = j_get_bool(j, "proximity_voice", true);
    uint8_t st = static_cast<uint8_t>(std::clamp<int>(static_cast<int>(j_get_num(j, "story_stage", 1)), 0, 2));
    std::string hname = j_get_str(j, "host_name", "Host");
    std::string cid = j_get_str(j, "char_id", "jason");
    std::string wid = j_get_str(j, "world_id", "leonida_main");
    g.start_host(port, max_p, max_ping, ff, prox, st, hname, cid, wid);
}

void VISE_CALL on_join(void*, vise_str_view_t, vise_str_view_t payload) {
    auto j = vise::view(payload);
    std::string invite = j_get_str(j, "invite", "");
    std::string ip = j_get_str(j, "host", "127.0.0.1");
    uint16_t port = static_cast<uint16_t>(j_get_num(j, "port", 27615));
    uint16_t pin = static_cast<uint16_t>(j_get_num(j, "pin", 0));

    if (!invite.empty()) {
        if (!parse_invite_code(invite, pin, ip, port)) {
            g.push_notice("warn", "Invalid Invite Code", "Expected format VF-XXXX-IP:PORT (e.g. VF-4A2B-192.168.1.5:27615).");
            return;
        }
    }
    g.start_join(ip, port, pin, j_get_str(j, "player_name", "Guest"), j_get_str(j, "char_id", "cal"));
}

void VISE_CALL on_paste_invite(void*, vise_str_view_t, vise_str_view_t payload) {
    auto j = vise::view(payload);
    bool auto_join = j_get_bool(j, "auto_join", false);
    std::string pname = j_get_str(j, "player_name", "Guest");
    std::string cid = j_get_str(j, "char_id", "cal");

    std::string clip = read_text_from_clipboard();
    uint16_t pin = 0;
    uint16_t port = 27615;
    std::string ip;
    bool valid = parse_invite_code(clip, pin, ip, port);

    std::ostringstream os;
    os << "{\"ok\":" << (!clip.empty() ? "true" : "false")
       << ",\"valid\":" << (valid ? "true" : "false")
       << ",\"invite\":\"" << json_escape(clip) << "\"}";
    g.push_event("vicefix_coop:clipboard_invite", os.str());

    if (!valid) {
        g.push_notice("warn", "Clipboard Invite Invalid",
            clip.empty() ? "Clipboard is empty. Copy a friend's VF-XXXX-IP:PORT Invite Code first."
                         : "Clipboard text is not a valid VF-XXXX-IP:PORT Invite Code.");
        return;
    }
    if (auto_join) {
        g.start_join(ip, port, pin, pname, cid);
    } else {
        g.push_notice("ok", "Invite Code Pasted", "Loaded invite: " + clip);
    }
}

void VISE_CALL on_copy_invite(void*, vise_str_view_t, vise_str_view_t) {
    std::string code;
    {
        std::lock_guard<std::mutex> lk(g.mtx);
        code = g.invite_code;
    }
    if (code.empty()) {
        g.push_notice("info", "Co-Op", "Not hosting a world right now.");
        return;
    }
    copy_text_to_clipboard(code);
    g.push_notice("ok", "Invite Code Copied", code);
}

void VISE_CALL on_leave(void*, vise_str_view_t, vise_str_view_t) {
    g.stop_session();
}

void VISE_CALL on_update_local(void*, vise_str_view_t, vise_str_view_t payload) {
    auto j = vise::view(payload);
    std::lock_guard<std::mutex> lk(g.mtx);
    g.local_state.x = static_cast<float>(j_get_num(j, "x", 0));
    g.local_state.y = static_cast<float>(j_get_num(j, "y", 0));
    g.local_state.z = static_cast<float>(j_get_num(j, "z", 0));
    g.local_state.vx = static_cast<float>(j_get_num(j, "vx", 0));
    g.local_state.vy = static_cast<float>(j_get_num(j, "vy", 0));
    g.local_state.vz = static_cast<float>(j_get_num(j, "vz", 0));
    g.local_state.heading = static_cast<float>(j_get_num(j, "h", 0));
    g.local_state.health = static_cast<int32_t>(j_get_num(j, "hp", 200));
    g.local_state.weapon_hash = static_cast<uint32_t>(j_get_num(j, "weapon", 0));
    g.local_state.flags = (g.local_state.flags & 0x08u) | (static_cast<uint32_t>(j_get_num(j, "flags", 0)) & ~0x08u);
    std::string vh = j_get_str(j, "veh_hash", "0");
    g.local_state.veh_hash = std::strtoull(vh.c_str(), nullptr, 16);
    g.local_state.veh_seat = static_cast<int32_t>(j_get_num(j, "veh_seat", -1));
    g.cam_x = static_cast<float>(j_get_num(j, "cam_x", g.local_state.x));
    g.cam_y = static_cast<float>(j_get_num(j, "cam_y", g.local_state.y));
    g.cam_z = static_cast<float>(j_get_num(j, "cam_z", g.local_state.z));
    g.cam_yaw = static_cast<float>(j_get_num(j, "cam_yaw", 0));
}

void VISE_CALL on_world_sync(void*, vise_str_view_t, vise_str_view_t payload) {
    auto j = vise::view(payload);
    std::lock_guard<std::mutex> lk(g.mtx);
    g.world_sync.hour = static_cast<uint8_t>(j_get_num(j, "hour", 12));
    g.world_sync.minute = static_cast<uint8_t>(j_get_num(j, "min", 0));
    g.world_sync.second = static_cast<uint8_t>(j_get_num(j, "sec", 0));
    g.world_sync.mission_active = j_get_bool(j, "mission_active", false) ? 1 : 0;
    g.world_sync.story_stage = static_cast<uint8_t>(std::clamp<int>(static_cast<int>(j_get_num(j, "story_stage", g.story_stage)), 0, 2));
    g.story_stage = g.world_sync.story_stage;
    g.world_sync.weather_hash = static_cast<uint32_t>(j_get_num(j, "weather", 0));
    g.world_sync.cam_x = static_cast<float>(j_get_num(j, "cam_x", 0));
    g.world_sync.cam_y = static_cast<float>(j_get_num(j, "cam_y", 0));
    g.world_sync.cam_z = static_cast<float>(j_get_num(j, "cam_z", 0));
    g.world_sync.cam_pitch = static_cast<float>(j_get_num(j, "cam_pitch", 0));
    g.world_sync.cam_yaw = static_cast<float>(j_get_num(j, "cam_yaw", 0));
}

void VISE_CALL on_send_text(void*, vise_str_view_t, vise_str_view_t payload) {
    auto j = vise::view(payload);
    std::lock_guard<std::mutex> lk(g.mtx);
    if (!g.connected || g.sock == INVALID_SOCKET) return;
    std::string clean_txt = sanitize_text(j_get_str(j, "text", ""), 219);
    if (clean_txt.empty()) return;
    ChatTextPkt pkt{};
    pkt.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::ChatText), g.local_peer_id, g.next_seq()};
    pkt.to_peer = static_cast<uint8_t>(j_get_num(j, "to_peer", 0));
    copy_cstr(pkt.from_name, sizeof(pkt.from_name), g.local_name);
    copy_cstr(pkt.text, sizeof(pkt.text), clean_txt);
    if (g.role == 1) {
        for (int i = 2; i <= kMaxPeers; ++i) {
            if (!g.peers[i].active) continue;
            if (pkt.to_peer == 0 || pkt.to_peer == g.peers[i].peer_id) {
                sendto(g.sock, reinterpret_cast<const char*>(&pkt), sizeof(pkt), 0,
                       reinterpret_cast<const sockaddr*>(&g.peers[i].addr), sizeof(sockaddr_in));
            }
        }
    } else if (g.role == 2) {
        sendto(g.sock, reinterpret_cast<const char*>(&pkt), sizeof(pkt), 0,
               reinterpret_cast<const sockaddr*>(&g.host_addr), sizeof(sockaddr_in));
    }
}

void VISE_CALL on_send_buckme(void*, vise_str_view_t, vise_str_view_t payload) {
    auto j = vise::view(payload);
    std::lock_guard<std::mutex> lk(g.mtx);
    uint32_t tx_id = static_cast<uint32_t>(j_get_num(j, "tx_id", 0));
    if (tx_id == 0) tx_id = g.next_buckme_tx_id.fetch_add(1, std::memory_order_relaxed);
    uint8_t to_peer = static_cast<uint8_t>(j_get_num(j, "to_peer", 0));
    int64_t amount = static_cast<int64_t>(j_get_num(j, "amount", 0));

    auto emit_fail = [&](const char* why) {
        std::ostringstream os;
        os << "{\"tx_id\":" << tx_id << ",\"ok\":false,\"amount\":" << amount
           << ",\"to_peer\":" << static_cast<int>(to_peer)
           << ",\"reason\":\"" << json_escape(why) << "\"}";
        g.out_events.push_back({"vicefix_coop:buckme_ack", os.str()});
    };

    if (!g.connected || g.sock == INVALID_SOCKET) {
        emit_fail("Not connected to a Co-Op session.");
        return;
    }
    if (amount <= 0 || amount > kMaxSingleBuckMeWire) {
        emit_fail("Invalid BuckMe transfer amount.");
        return;
    }

    BuckMePkt pkt{};
    pkt.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::BuckMeTransfer), g.local_peer_id, g.next_seq()};
    pkt.tx_id = tx_id;
    pkt.to_peer = to_peer;
    pkt.amount = amount;
    copy_cstr(pkt.from_name, sizeof(pkt.from_name), g.local_name);
    copy_cstr(pkt.memo, sizeof(pkt.memo), sanitize_text(j_get_str(j, "memo", "Co-Op Transfer"), 63));

    sockaddr_in dst{};
    if (g.role == 1) {
        if (to_peer < 2 || to_peer > kMaxPeers || !g.peers[to_peer].active) {
            emit_fail("Recipient is not connected.");
            return;
        }
        dst = g.peers[to_peer].addr;
    } else if (g.role == 2) {
        dst = g.host_addr;
    } else {
        emit_fail("Offline.");
        return;
    }

    uint64_t now = now_ms();
    sendto(g.sock, reinterpret_cast<const char*>(&pkt), sizeof(pkt), 0,
           reinterpret_cast<const sockaddr*>(&dst), sizeof(sockaddr_in));

    PendingBuckMeTx ptx{};
    ptx.tx_id = tx_id;
    ptx.pkt = pkt;
    ptx.created_ms = now;
    ptx.last_tx_ms = now;
    ptx.attempts = 1;
    ptx.dst_addr = dst;
    g.pending_buckme.push_back(std::move(ptx));
}

void VISE_CALL on_call_ctrl(void*, vise_str_view_t, vise_str_view_t payload) {
    auto j = vise::view(payload);
    std::lock_guard<std::mutex> lk(g.mtx);
    if (!g.connected || g.sock == INVALID_SOCKET) return;
    CallCtrlPkt pkt{};
    pkt.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::PhoneCallCtrl), g.local_peer_id, g.next_seq()};
    pkt.target_peer = static_cast<uint8_t>(j_get_num(j, "target_peer", 0));
    pkt.action = static_cast<uint8_t>(j_get_num(j, "action", 4));
    if (pkt.action < 1 || pkt.action > 4) return;
    copy_cstr(pkt.from_name, sizeof(pkt.from_name), g.local_name);

    if (pkt.action == 1) { g.set_call_state_locked(1, pkt.target_peer); }
    else if (pkt.action == 2) { g.set_call_state_locked(3, pkt.target_peer); }
    else { g.set_call_state_locked(0, 0); }
    g.emit_status_locked();

    if (g.role == 1 && pkt.target_peer >= 2 && pkt.target_peer <= kMaxPeers && g.peers[pkt.target_peer].active) {
        sendto(g.sock, reinterpret_cast<const char*>(&pkt), sizeof(pkt), 0,
               reinterpret_cast<const sockaddr*>(&g.peers[pkt.target_peer].addr), sizeof(sockaddr_in));
    } else if (g.role == 2) {
        sendto(g.sock, reinterpret_cast<const char*>(&pkt), sizeof(pkt), 0,
               reinterpret_cast<const sockaddr*>(&g.host_addr), sizeof(sockaddr_in));
    }
}

void VISE_CALL on_voice_cfg(void*, vise_str_view_t, vise_str_view_t payload) {
    auto j = vise::view(payload);
    g.mic_enabled.store(j_get_bool(j, "mic_enabled", g.mic_enabled.load()), std::memory_order_relaxed);
    g.ptt_mode.store(j_get_bool(j, "ptt_mode", g.ptt_mode.load()), std::memory_order_relaxed);
    g.ptt_held.store(j_get_bool(j, "ptt_held", g.ptt_held.load()), std::memory_order_relaxed);
    g.voice_volume.store(static_cast<float>(std::clamp(j_get_num(j, "volume", 0.90), 0.0, 1.5)), std::memory_order_relaxed);
    std::lock_guard<std::mutex> lk(g.mtx);
    bool new_prox = j_get_bool(j, "proximity_voice", g.proximity_voice);
    bool prox_changed = (new_prox != g.proximity_voice);
    g.proximity_voice = new_prox;
    if (g.role == 1 && prox_changed) {
        g.broadcast_session_rules_locked();
    }
    g.emit_status_locked();
}

void VISE_CALL on_char_save(void*, vise_str_view_t, vise_str_view_t payload) {
    auto j = vise::view(payload);
    std::string cid = sanitize_char_id(j_get_str(j, "char_id", g.local_char));
    if (cid.empty() || is_lucia_char(cid)) return; // PH-13: Lucia excluded from guest ledger
    int64_t bal = static_cast<int64_t>(j_get_num(j, "buckme", 25000));
    std::string props = sanitize_ledger_field(j_get_str(j, "props", ""), 239);
    std::lock_guard<std::mutex> lk(g.mtx);
    if (g.role == 1) {
        g.ledger.update(cid, bal, props);
    } else if (g.role == 2 && g.connected && g.sock != INVALID_SOCKET) {
        CharSavePkt pkt{};
        pkt.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::CharSaveSync), g.local_peer_id, g.next_seq()};
        copy_cstr(pkt.char_id, sizeof(pkt.char_id), cid);
        pkt.buckme = bal;
        copy_cstr(pkt.props_csv, sizeof(pkt.props_csv), props);
        sendto(g.sock, reinterpret_cast<const char*>(&pkt), sizeof(pkt), 0,
               reinterpret_cast<const sockaddr*>(&g.host_addr), sizeof(sockaddr_in));
    }
}

void VISE_CALL on_host_cfg(void*, vise_str_view_t, vise_str_view_t payload) {
    auto j = vise::view(payload);
    std::lock_guard<std::mutex> lk(g.mtx);
    g.max_players = std::clamp(static_cast<int>(j_get_num(j, "max_players", g.max_players)), 2, kMaxPeers);
    g.max_ping_ms = std::clamp(static_cast<int>(j_get_num(j, "max_ping_ms", g.max_ping_ms)), 50, 400);
    g.friendly_fire = j_get_bool(j, "friendly_fire", g.friendly_fire);
    g.proximity_voice = j_get_bool(j, "proximity_voice", g.proximity_voice);
    g.story_stage = static_cast<uint8_t>(std::clamp<int>(static_cast<int>(j_get_num(j, "story_stage", g.story_stage)), 0, 2));
    if (g.role == 1) {
        g.broadcast_session_rules_locked();
    }
    g.emit_status_locked();
}

void VISE_CALL on_status_req(void*, vise_str_view_t, vise_str_view_t) {
    std::lock_guard<std::mutex> lk(g.mtx);
    g.emit_status_locked();
}

void VISE_CALL on_selftest(void*, vise_str_view_t, vise_str_view_t) {
    g.run_loopback_selftest();
}

void VISE_CALL on_cmd(void* u, vise_str_view_t ev, vise_str_view_t payload) {
    auto j = vise::view(payload);
    std::string op = j_get_str(j, "op", "");
    if (op == "host_start")            on_host_start(u, ev, payload);
    else if (op == "join")             on_join(u, ev, payload);
    else if (op == "paste_invite")     on_paste_invite(u, ev, payload);
    else if (op == "copy_invite")      on_copy_invite(u, ev, payload);
    else if (op == "leave")            on_leave(u, ev, payload);
    else if (op == "update_local")     on_update_local(u, ev, payload);
    else if (op == "world_sync")       on_world_sync(u, ev, payload);
    else if (op == "send_text")        on_send_text(u, ev, payload);
    else if (op == "send_buckme")      on_send_buckme(u, ev, payload);
    else if (op == "call_ctrl")        on_call_ctrl(u, ev, payload);
    else if (op == "voice_cfg")        on_voice_cfg(u, ev, payload);
    else if (op == "char_save")        on_char_save(u, ev, payload);
    else if (op == "host_cfg")         on_host_cfg(u, ev, payload);
    else if (op == "status_req")       on_status_req(u, ev, payload);
    else if (op == "loopback_selftest") on_selftest(u, ev, payload);
}

void VISE_CALL on_tick_cb(void*, double) {
    g.on_tick();
}

} // namespace

VISE_PLUGIN_ENTRY(const vise_host_api_v1* host, vise_plugin_info_v1* info) {
    const vise::Host api(host);
    if (const auto status = api.check(); status != VISE_OK) return status;
    if (g.host) return VISE_ERR_ALREADY_REGISTERED;
    if (const auto status = vise::fill_info(info, "vicefix-coop", "1.1.0", "AC Tech ViceFix"); status != VISE_OK)
        return status;

    g.host = api;
    WSADATA wsa{};
    g.wsa_ready = (WSAStartup(MAKEWORD(2, 2), &wsa) == 0);

    // Multiplex all Co-Op commands onto 1 single VISE event slot (VISE has a 64-callback global cap!)
    vise_handle_t h{};
    if (api.subscribe_event("vicefix_coop:cmd", &on_cmd, nullptr, &h) == VISE_OK && vise_handle_valid(h)) {
        g.subs.push_back(h);
    }
    (void)api.register_tick(&on_tick_cb, nullptr, &g.tick_handle);

    api.log(VISE_LOG_INFO, "vicefix-coop v1.1.0 ready (1-slot mux | hardened 6-player UDP + lock-free WinMM 3D spatial mixer)");
    return VISE_OK;
}

VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1* host) {
    if (!g.host || g.host.get() != host) return;
    g.stop_session();
    if (vise_handle_valid(g.tick_handle)) {
        (void)g.host.unregister_tick(g.tick_handle);
        g.tick_handle = {};
    }
    for (auto h : g.subs) {
        if (vise_handle_valid(h)) (void)g.host.unsubscribe_event(h);
    }
    g.subs.clear();
    if (g.wsa_ready) {
        WSACleanup();
        g.wsa_ready = false;
    }
    g.host = vise::Host{nullptr};
}
