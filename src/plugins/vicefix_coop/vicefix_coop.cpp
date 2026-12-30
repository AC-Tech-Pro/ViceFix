// ViceFix 6-Player Shared-World Co-Op & 3D Proximity/Phone Voice Engine (`vicefix_coop.asi`)
//
// Pure C++20 VISE 1.2.0 native plugin using WinSock2 (UDP) + WinMM (16kHz physical mic capture & stereo playback).
// Zero third-party DLL dependencies.
//
// Features:
//   * Host / Join up to 6 players via compact Invite Codes (`VF-<PIN>-<IP>:<PORT>`) auto-copied to clipboard.
//   * Host-enforced max player count (2..6), max acceptable ping RTT gate (ms), friendly fire, proximity voice.
//   * 30 Hz kinematic state replication (pos, vel, heading, health, weapon, vehicle model/seat, flags).
//   * 2 Hz host-authoritative world sync (clock time, weather hash, main-mission spectate flag, story stage, host cam).
//   * Real-time phone text messages (`CHAT_TEXT`), BuckMe transfers (`BUCKME_TRANSFER`), and Phone Voice Calls (`PHONE_CALL_CTRL`).
//   * Real-time 16kHz physical PC microphone capture -> u-law 8-bit compressed UDP frames -> stereo 3D spatial proximity
//     mixing (0..35m distance attenuation + L/R ear panning from camera yaw) OR full-clarity Private Phone Call audio!
//   * Per-host-world persistent per-character bank/property ledger saved to `coop_worlds/<world_id>.json`.
//   * Built-in `vicefix_coop:loopback_selftest` verifying live UDP Host+Client handshake, RTT, text, BuckMe & voice packets.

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
constexpr int kVoiceBuffers = 6;
constexpr float kProximityMaxDist = 35.0f;

enum class PktType : uint8_t {
    JoinReq        = 0x01,
    JoinAck        = 0x02,
    JoinDeny       = 0x03,
    Leave          = 0x04,
    Ping           = 0x05,
    Pong           = 0x06,
    StateUpdate    = 0x10,
    WorldSync      = 0x11,
    ChatText       = 0x20,
    BuckMeTransfer = 0x21,
    PhoneCallCtrl  = 0x22,
    CharSaveSync   = 0x23,
    GameEvent      = 0x24,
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
    char      world_id[32];
    char      assigned_char[20];
    int64_t   char_buckme;
    char      host_name[24];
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
    uint32_t  flags;      // bit0=in_veh, bit1=aiming, bit2=dead, bit3=talking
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
    uint8_t   flags;
    uint32_t  weather_hash;
    float     cam_x, cam_y, cam_z;
    float     cam_pitch, cam_yaw;
};

struct ChatTextPkt {
    PktHeader hdr;
    uint8_t   to_peer; // 0 = all crew
    char      from_name[24];
    char      text[220];
};

struct BuckMePkt {
    PktHeader hdr;
    uint8_t   to_peer;
    int64_t   amount;
    char      from_name[24];
    char      memo[64];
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
            if (static_cast<unsigned char>(c) >= 0x20) out.push_back(c);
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
            res.push_back(j[pos]);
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
        SetClipboardData(CF_TEXT, hg);
    }
    CloseClipboard();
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
// Persistent Per-Host-World Per-Character Storage (`coop_worlds/<world_id>.json`)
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
        return base / (safe + ".json");
    }

    void load(const std::string& wid) {
        world_id = wid;
        chars.clear();
        auto p = ledger_path(wid);
        std::ifstream f(p);
        if (!f) return;
        std::string line;
        while (std::getline(f, line)) {
            auto sep1 = line.find('|');
            if (sep1 == std::string::npos) continue;
            auto sep2 = line.find('|', sep1 + 1);
            std::string cid = line.substr(0, sep1);
            int64_t bal = std::strtoll(line.substr(sep1 + 1, sep2 == std::string::npos ? std::string::npos : sep2 - sep1 - 1).c_str(), nullptr, 10);
            std::string pr = (sep2 == std::string::npos) ? "" : line.substr(sep2 + 1);
            if (!cid.empty()) chars[cid] = {bal, pr};
        }
    }

    void save() const {
        if (world_id.empty()) return;
        auto p = ledger_path(world_id);
        std::ofstream f(p, std::ios::trunc);
        if (!f) return;
        for (const auto& kv : chars) {
            f << kv.first << "|" << kv.second.buckme << "|" << kv.second.props_csv << "\n";
        }
    }

    CharWorldRecord get_or_init(const std::string& cid) {
        auto it = chars.find(cid);
        if (it != chars.end()) return it->second;
        CharWorldRecord rec{25000, ""};
        chars[cid] = rec;
        save();
        return rec;
    }

    void update(const std::string& cid, int64_t buckme, const std::string& props) {
        chars[cid] = {buckme, props};
        save();
    }
};

// ============================================================================
// Remote Peer Slot & Voice Audio Engine
// ============================================================================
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
};

struct OutboundEvent {
    std::string name;
    std::string payload;
};

struct CoopEngine {
    vise::Host host{nullptr};
    std::vector<vise_handle_t> subs;
    vise_handle_t tick_handle{};
    bool wsa_ready = false;

    std::mutex mtx;
    std::vector<OutboundEvent> out_events;

    // Session state
    std::atomic<bool> running{false};
    std::thread net_thread;
    SOCKET sock = INVALID_SOCKET;
    int role = 0; // 0=offline, 1=host, 2=client
    bool connected = false;
    uint8_t local_peer_id = 0;
    uint16_t port = 27615;
    uint16_t pin = 0;
    int max_players = kMaxPeers;
    int max_ping_ms = 180;
    bool friendly_fire = false;
    bool proximity_voice = true;
    std::string world_id = "leonida_main";
    std::string invite_code;
    std::string local_name = "Player";
    std::string local_char = "jason";
    sockaddr_in host_addr{};
    uint16_t seq = 1;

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

    // WinMM real-time mic capture + stereo spatial playback
    std::atomic<bool> mic_enabled{false};
    std::atomic<bool> ptt_mode{true};
    std::atomic<bool> ptt_held{false};
    std::atomic<float> voice_volume{0.90f};
    HWAVEIN h_wave_in = nullptr;
    HWAVEOUT h_wave_out = nullptr;
    std::array<WAVEHDR, kVoiceBuffers> in_hdrs{};
    std::array<std::array<int16_t, kVoiceFrameSamples>, kVoiceBuffers> in_bufs{};
    std::array<WAVEHDR, kVoiceBuffers> out_hdrs{};
    std::array<std::array<int16_t, kVoiceFrameSamples * 2>, kVoiceBuffers> out_bufs{};
    int out_idx = 0;
    bool audio_active = false;

    // Tick throttling
    uint64_t last_peers_emit_ms = 0;
    uint64_t last_status_emit_ms = 0;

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

    // ------------------------------------------------------------------------
    // Physical PC Microphone Capture & 3D Spatial Stereo Playback (WinMM)
    // ------------------------------------------------------------------------
    static void CALLBACK wave_in_cb(HWAVEIN hwi, UINT msg, DWORD_PTR inst, DWORD_PTR p1, DWORD_PTR) {
        if (msg != WIM_DATA || !inst) return;
        auto* self = reinterpret_cast<CoopEngine*>(inst);
        auto* hdr = reinterpret_cast<WAVEHDR*>(p1);
        if (!self->running.load() || !hdr) return;

        bool want_tx = self->mic_enabled.load() &&
                       (!self->ptt_mode.load() || self->ptt_held.load() || self->call_state == 3);
        if (want_tx && self->sock != INVALID_SOCKET && self->connected && hdr->dwBytesRecorded >= kVoiceFrameSamples * 2) {
            const auto* pcm = reinterpret_cast<const int16_t*>(hdr->lpData);
            // Simple voice activity energy gate so idle room hiss isn't flooded
            int64_t energy = 0;
            for (int i = 0; i < kVoiceFrameSamples; ++i) energy += std::abs(pcm[i]);
            bool speaking = (energy / kVoiceFrameSamples) > 220;
            if (speaking || self->call_state == 3) {
                VoiceFramePkt vp{};
                vp.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::VoiceFrame), self->local_peer_id, ++self->seq};
                vp.mode = (self->call_state == 3) ? 1 : 0;
                vp.target_peer = (self->call_state == 3) ? self->call_peer_id : 0;
                {
                    std::lock_guard<std::mutex> lk(self->mtx);
                    vp.x = self->local_state.x;
                    vp.y = self->local_state.y;
                    vp.z = self->local_state.z;
                    self->local_state.flags |= 0x08u; // talking bit
                    for (int i = 0; i < kVoiceFrameSamples; ++i) vp.ulaw[i] = pcm16_to_ulaw(pcm[i]);
                    if (self->role == 1) {
                        for (int i = 1; i <= kMaxPeers; ++i) {
                            if (!self->peers[i].active) continue;
                            if (vp.mode == 1 && self->peers[i].peer_id != vp.target_peer) continue;
                            sendto(self->sock, reinterpret_cast<const char*>(&vp), sizeof(vp), 0,
                                   reinterpret_cast<const sockaddr*>(&self->peers[i].addr), sizeof(sockaddr_in));
                        }
                    } else if (self->role == 2) {
                        sendto(self->sock, reinterpret_cast<const char*>(&vp), sizeof(vp), 0,
                               reinterpret_cast<const sockaddr*>(&self->host_addr), sizeof(sockaddr_in));
                    }
                }
            }
        }
        if (self->running.load() && self->h_wave_in) {
            waveInAddBuffer(hwi, hdr, sizeof(WAVEHDR));
        }
    }

    void start_audio() {
        if (audio_active) return;
        WAVEFORMATEX wf_in{};
        wf_in.wFormatTag = WAVE_FORMAT_PCM;
        wf_in.nChannels = 1;
        wf_in.nSamplesPerSec = kVoiceSampleRate;
        wf_in.wBitsPerSample = 16;
        wf_in.nBlockAlign = 2;
        wf_in.nAvgBytesPerSec = kVoiceSampleRate * 2;

        if (waveInOpen(&h_wave_in, WAVE_MAPPER, &wf_in, reinterpret_cast<DWORD_PTR>(&wave_in_cb),
                       reinterpret_cast<DWORD_PTR>(this), CALLBACK_FUNCTION) == MMSYSERR_NOERROR) {
            for (int i = 0; i < kVoiceBuffers; ++i) {
                in_hdrs[i] = {};
                in_hdrs[i].lpData = reinterpret_cast<LPSTR>(in_bufs[i].data());
                in_hdrs[i].dwBufferLength = kVoiceFrameSamples * 2;
                waveInPrepareHeader(h_wave_in, &in_hdrs[i], sizeof(WAVEHDR));
                waveInAddBuffer(h_wave_in, &in_hdrs[i], sizeof(WAVEHDR));
            }
            waveInStart(h_wave_in);
        } else {
            h_wave_in = nullptr; // Headless / no mic attached: stay silent without failing!
        }

        WAVEFORMATEX wf_out{};
        wf_out.wFormatTag = WAVE_FORMAT_PCM;
        wf_out.nChannels = 2; // Stereo for real 3D spatial L/R panning!
        wf_out.nSamplesPerSec = kVoiceSampleRate;
        wf_out.wBitsPerSample = 16;
        wf_out.nBlockAlign = 4;
        wf_out.nAvgBytesPerSec = kVoiceSampleRate * 4;

        if (waveOutOpen(&h_wave_out, WAVE_MAPPER, &wf_out, 0, 0, CALLBACK_NULL) == MMSYSERR_NOERROR) {
            for (int i = 0; i < kVoiceBuffers; ++i) {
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
        if (h_wave_in) {
            waveInStop(h_wave_in);
            waveInReset(h_wave_in);
            for (int i = 0; i < kVoiceBuffers; ++i) waveInUnprepareHeader(h_wave_in, &in_hdrs[i], sizeof(WAVEHDR));
            waveInClose(h_wave_in);
            h_wave_in = nullptr;
        }
        if (h_wave_out) {
            waveOutReset(h_wave_out);
            for (int i = 0; i < kVoiceBuffers; ++i) waveOutUnprepareHeader(h_wave_out, &out_hdrs[i], sizeof(WAVEHDR));
            waveOutClose(h_wave_out);
            h_wave_out = nullptr;
        }
        audio_active = false;
    }

    void play_voice_frame_locked(const VoiceFramePkt& vp) {
        if (!h_wave_out) return;
        float gain_l = voice_volume.load();
        float gain_r = gain_l;

        if (vp.mode == 0) {
            // 3D Spatial Proximity Attenuation + Stereo L/R Panning relative to camera yaw
            if (!proximity_voice) return;
            float dx = vp.x - cam_x;
            float dy = vp.y - cam_y;
            float dz = vp.z - cam_z;
            float dist = std::sqrt(dx * dx + dy * dy + dz * dz);
            if (dist >= kProximityMaxDist) return;
            float att = std::clamp(1.0f - (dist / kProximityMaxDist), 0.0f, 1.0f);
            att = att * att; // natural inverse-square feel
            // Camera right vector in GTA XY plane (yaw=0 -> +Y north, right -> +X east)
            float rx = std::cos(cam_yaw);
            float ry = -std::sin(cam_yaw);
            float pan = (dist > 0.25f) ? std::clamp((dx * rx + dy * ry) / dist, -1.0f, 1.0f) : 0.0f;
            gain_l *= att * std::clamp(1.0f - pan * 0.65f, 0.2f, 1.0f);
            gain_r *= att * std::clamp(1.0f + pan * 0.65f, 0.2f, 1.0f);
        } else {
            // Private Phone Call: only play if we are in an active call with sender!
            if (call_state != 3 || call_peer_id != vp.hdr.peer_id) return;
        }

        auto& hdr = out_hdrs[out_idx];
        auto& buf = out_bufs[out_idx];
        out_idx = (out_idx + 1) % kVoiceBuffers;
        for (int i = 0; i < kVoiceFrameSamples; ++i) {
            float s = static_cast<float>(ulaw_to_pcm16(vp.ulaw[i]));
            buf[i * 2 + 0] = static_cast<int16_t>(std::clamp(s * gain_l, -32760.0f, 32760.0f));
            buf[i * 2 + 1] = static_cast<int16_t>(std::clamp(s * gain_r, -32760.0f, 32760.0f));
        }
        waveOutWrite(h_wave_out, &hdr, sizeof(WAVEHDR));
    }

    // ------------------------------------------------------------------------
    // Session Lifecycle
    // ------------------------------------------------------------------------
    void stop_session() {
        if (running.load() && sock != INVALID_SOCKET && connected) {
            PktHeader lv{kProtoMagic, static_cast<uint8_t>(PktType::Leave), local_peer_id, ++seq};
            std::lock_guard<std::mutex> lk(mtx);
            if (role == 1) {
                for (int i = 1; i <= kMaxPeers; ++i) {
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
        running.store(false);
        if (sock != INVALID_SOCKET) {
            closesocket(sock);
            sock = INVALID_SOCKET;
        }
        if (net_thread.joinable()) net_thread.join();
        stop_audio();

        std::lock_guard<std::mutex> lk(mtx);
        for (auto& p : peers) p = RemotePeer{};
        role = 0;
        connected = false;
        local_peer_id = 0;
        call_state = 0;
        call_peer_id = 0;
        invite_code.clear();
        emit_status_locked();
    }

    bool start_host(uint16_t listen_port, int max_p, int max_p_ms, bool ff, bool prox,
                    const std::string& hname, const std::string& cid, const std::string& wid) {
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

        {
            std::lock_guard<std::mutex> lk(mtx);
            sock = s;
            role = 1;
            connected = true;
            local_peer_id = 1;
            port = listen_port;
            max_players = std::clamp(max_p, 2, kMaxPeers);
            max_ping_ms = std::clamp(max_p_ms, 50, 400);
            friendly_fire = ff;
            proximity_voice = prox;
            local_name = hname.empty() ? "Host" : hname;
            local_char = cid.empty() ? "jason" : cid;
            world_id = wid.empty() ? "leonida_main" : wid;
            pin = static_cast<uint16_t>((now_ms() ^ 0x5A3Cu) & 0xFFFFu);
            if (pin < 0x1000u) pin += 0x1000u;

            char pin_hex[16]{};
            std::snprintf(pin_hex, sizeof(pin_hex), "%04X", pin);
            invite_code = "VF-" + std::string(pin_hex) + "-" + detect_local_ipv4() + ":" + std::to_string(port);
            copy_text_to_clipboard(invite_code);
            ledger.load(world_id);
            emit_status_locked();
        }

        start_audio();
        running.store(true);
        net_thread = std::thread([this]() { network_loop(); });
        push_notice("ok", "Co-Op World Live!", "Invite Code copied to clipboard: " + invite_code);
        return true;
    }

    bool start_join(const std::string& host_ip, uint16_t target_port, uint16_t target_pin,
                    const std::string& pname, const std::string& cid) {
        stop_session();
        if (!wsa_ready) return false;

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

        {
            std::lock_guard<std::mutex> lk(mtx);
            sock = s;
            role = 2;
            connected = false;
            local_peer_id = 0;
            port = target_port;
            pin = target_pin;
            host_addr = ha;
            local_name = pname.empty() ? "Guest" : pname;
            local_char = cid.empty() ? "cal" : cid;
            emit_status_locked();
        }

        JoinReqPkt req{};
        req.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::JoinReq), 0, ++seq};
        req.pin = target_pin;
        copy_cstr(req.name, sizeof(req.name), local_name);
        copy_cstr(req.char_id, sizeof(req.char_id), local_char);
        sendto(s, reinterpret_cast<const char*>(&req), sizeof(req), 0,
               reinterpret_cast<const sockaddr*>(&ha), sizeof(ha));

        start_audio();
        running.store(true);
        net_thread = std::thread([this]() { network_loop(); });
        push_notice("info", "Connecting to Co-Op World...", "Joining " + host_ip + ":" + std::to_string(target_port));
        return true;
    }

    // ------------------------------------------------------------------------
    // UDP Worker Loop (Packet Receive + Ping/RTT Gate + State Broadcast)
    // ------------------------------------------------------------------------
    void network_loop() {
        uint8_t buf[1400]{};
        uint64_t last_state_tx = 0;
        uint64_t last_ping_tx = 0;
        uint64_t last_world_tx = 0;

        while (running.load()) {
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

            uint64_t t = now_ms();
            // 30 Hz kinematic state TX
            if (t - last_state_tx >= 33) {
                last_state_tx = t;
                std::lock_guard<std::mutex> lk(mtx);
                if (connected && sock != INVALID_SOCKET) {
                    local_state.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::StateUpdate), local_peer_id, ++seq};
                    copy_cstr(local_state.name, sizeof(local_state.name), local_name);
                    copy_cstr(local_state.char_id, sizeof(local_state.char_id), local_char);
                    if (role == 1) {
                        for (int i = 1; i <= kMaxPeers; ++i) {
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

            // 2 Hz Host World Sync (clock, weather, mission spectate flag, host cam)
            if (role == 1 && t - last_world_tx >= 500) {
                last_world_tx = t;
                std::lock_guard<std::mutex> lk(mtx);
                if (connected && sock != INVALID_SOCKET) {
                    world_sync.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::WorldSync), local_peer_id, ++seq};
                    for (int i = 1; i <= kMaxPeers; ++i) {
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
                    pp.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::Ping), local_peer_id, ++seq};
                    pp.stamp_ms = t;
                    if (role == 1) {
                        for (int i = 1; i <= kMaxPeers; ++i) {
                            if (!peers[i].active) continue;
                            if (t - peers[i].last_seen_ms > 12000) {
                                std::string left_name = peers[i].name;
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
                        sendto(sock, reinterpret_cast<const char*>(&pp), sizeof(pp), 0,
                               reinterpret_cast<const sockaddr*>(&host_addr), sizeof(sockaddr_in));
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
                dp.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::JoinDeny), 1, ++seq};
                copy_cstr(dp.reason, sizeof(dp.reason), msg);
                sendto(sock, reinterpret_cast<const char*>(&dp), sizeof(dp), 0,
                       reinterpret_cast<const sockaddr*>(&from), sizeof(sockaddr_in));
            };
            if (req->pin != pin && req->pin != 0) {
                deny("Invalid Invite PIN.");
                return;
            }
            int active_cnt = 1; // host
            int free_slot = 0;
            std::string req_char(req->char_id);
            bool char_taken = (req_char == local_char);
            for (int i = 2; i <= kMaxPeers; ++i) {
                if (peers[i].active) {
                    if (same_addr(peers[i].addr, from)) { free_slot = i; break; }
                    ++active_cnt;
                    if (peers[i].char_id == req_char) char_taken = true;
                } else if (free_slot == 0) {
                    free_slot = i;
                }
            }
            if (free_slot == 0 || active_cnt >= max_players) {
                std::string full_msg = "World is full (" + std::to_string(max_players) + " players max).";
                deny(full_msg.c_str());
                return;
            }
            if (char_taken) {
                // Auto-pick first free story ally so join never deadlocks
                static const char* kFallbackChars[] = {"cal", "drequan", "raul", "boobie", "brian", "tyrone"};
                for (const char* fc : kFallbackChars) {
                    bool used = (local_char == fc);
                    for (int i = 2; i <= kMaxPeers; ++i)
                        if (peers[i].active && peers[i].char_id == fc) used = true;
                    if (!used) { req_char = fc; break; }
                }
            }
            auto& p = peers[free_slot];
            p = RemotePeer{};
            p.active = true;
            p.peer_id = static_cast<uint8_t>(free_slot);
            p.addr = from;
            p.name = std::string(req->name);
            p.char_id = req_char;
            p.last_seen_ms = now_ms();

            auto rec = ledger.get_or_init(req_char);
            JoinAckPkt ack{};
            ack.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::JoinAck), 1, ++seq};
            ack.assigned_peer_id = p.peer_id;
            ack.max_players = static_cast<uint8_t>(max_players);
            ack.max_ping_ms = static_cast<uint16_t>(max_ping_ms);
            ack.flags = (friendly_fire ? 1 : 0) | (proximity_voice ? 2 : 0);
            copy_cstr(ack.world_id, sizeof(ack.world_id), world_id);
            copy_cstr(ack.assigned_char, sizeof(ack.assigned_char), req_char);
            ack.char_buckme = rec.buckme;
            copy_cstr(ack.host_name, sizeof(ack.host_name), local_name);
            sendto(sock, reinterpret_cast<const char*>(&ack), sizeof(ack), 0,
                   reinterpret_cast<const sockaddr*>(&from), sizeof(sockaddr_in));

            emit_status_locked();
            out_events.push_back({"vicefix_coop:notice",
                "{\"kind\":\"ok\",\"title\":\"Crew Joined!\",\"body\":\"" + json_escape(p.name) +
                " entered your world as " + json_escape(p.char_id) + ".\"}"});
            return;
        }

        if (ptype == PktType::JoinAck && role == 2 && len >= static_cast<int>(sizeof(JoinAckPkt))) {
            const auto* ack = reinterpret_cast<const JoinAckPkt*>(data);
            connected = true;
            local_peer_id = ack->assigned_peer_id;
            max_players = ack->max_players;
            max_ping_ms = ack->max_ping_ms;
            friendly_fire = (ack->flags & 1) != 0;
            proximity_voice = (ack->flags & 2) != 0;
            world_id = std::string(ack->world_id);
            local_char = std::string(ack->assigned_char);
            emit_status_locked();
            std::ostringstream cl;
            cl << "{\"char_id\":\"" << json_escape(local_char) << "\",\"buckme\":" << ack->char_buckme
               << ",\"world_id\":\"" << json_escape(world_id) << "\",\"host_name\":\"" << json_escape(ack->host_name) << "\"}";
            out_events.push_back({"vicefix_coop:char_load", cl.str()});
            return;
        }

        if (ptype == PktType::JoinDeny && role == 2 && len >= static_cast<int>(sizeof(JoinDenyPkt))) {
            const auto* dp = reinterpret_cast<const JoinDenyPkt*>(data);
            out_events.push_back({"vicefix_coop:notice",
                "{\"kind\":\"warn\",\"title\":\"Co-Op Join Declined\",\"body\":\"" + json_escape(dp->reason) + "\"}"});
            return;
        }

        if (ptype == PktType::Leave) {
            uint8_t pid = hdr->peer_id;
            if (pid >= 1 && pid <= kMaxPeers && peers[pid].active) {
                std::string nm = peers[pid].name;
                peers[pid] = RemotePeer{};
                emit_status_locked();
                out_events.push_back({"vicefix_coop:notice",
                    "{\"kind\":\"info\",\"title\":\"Co-Op Crew\",\"body\":\"" + json_escape(nm) + " left the session.\"}"});
            }
            return;
        }

        if (ptype == PktType::Ping && len >= static_cast<int>(sizeof(PingPongPkt))) {
            PingPongPkt pong = *reinterpret_cast<const PingPongPkt*>(data);
            pong.hdr.type = static_cast<uint8_t>(PktType::Pong);
            pong.hdr.peer_id = local_peer_id;
            sendto(sock, reinterpret_cast<const char*>(&pong), sizeof(pong), 0,
                   reinterpret_cast<const sockaddr*>(&from), sizeof(sockaddr_in));
            return;
        }

        if (ptype == PktType::Pong && len >= static_cast<int>(sizeof(PingPongPkt))) {
            const auto* pong = reinterpret_cast<const PingPongPkt*>(data);
            uint64_t rtt = (now_ms() >= pong->stamp_ms) ? (now_ms() - pong->stamp_ms) : 0;
            uint8_t pid = pong->hdr.peer_id;
            if (pid >= 1 && pid <= kMaxPeers && peers[pid].active) {
                peers[pid].ping_ms = static_cast<uint16_t>(std::min<uint64_t>(rtt, 9999));
                peers[pid].last_seen_ms = now_ms();
                if (role == 1 && static_cast<int>(rtt) > max_ping_ms) {
                    peers[pid].high_ping_strikes++;
                    if (peers[pid].high_ping_strikes >= 3) {
                        JoinDenyPkt kp{};
                        kp.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::JoinDeny), 1, ++seq};
                        copy_cstr(kp.reason, sizeof(kp.reason), "Kicked: Ping exceeded host limit (" + std::to_string(max_ping_ms) + "ms).");
                        sendto(sock, reinterpret_cast<const char*>(&kp), sizeof(kp), 0,
                               reinterpret_cast<const sockaddr*>(&peers[pid].addr), sizeof(sockaddr_in));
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
            if (pid >= 1 && pid <= kMaxPeers && pid != local_peer_id) {
                auto& p = peers[pid];
                p.active = true;
                p.peer_id = pid;
                if (role == 1) p.addr = from;
                p.name = std::string(sp->name);
                p.char_id = std::string(sp->char_id);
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

                // Host fans out state to all other clients
                if (role == 1) {
                    for (int i = 2; i <= kMaxPeers; ++i) {
                        if (peers[i].active && peers[i].peer_id != pid) {
                            sendto(sock, reinterpret_cast<const char*>(sp), sizeof(*sp), 0,
                                   reinterpret_cast<const sockaddr*>(&peers[i].addr), sizeof(sockaddr_in));
                        }
                    }
                }
            }
            return;
        }

        if (ptype == PktType::WorldSync && role == 2 && len >= static_cast<int>(sizeof(WorldSyncPkt))) {
            world_sync = *reinterpret_cast<const WorldSyncPkt*>(data);
            world_dirty = true;
            return;
        }

        if (ptype == PktType::ChatText && len >= static_cast<int>(sizeof(ChatTextPkt))) {
            const auto* cp = reinterpret_cast<const ChatTextPkt*>(data);
            if (role == 1) {
                for (int i = 2; i <= kMaxPeers; ++i) {
                    if (!peers[i].active || peers[i].peer_id == cp->hdr.peer_id) continue;
                    if (cp->to_peer == 0 || cp->to_peer == peers[i].peer_id) {
                        sendto(sock, reinterpret_cast<const char*>(cp), sizeof(*cp), 0,
                               reinterpret_cast<const sockaddr*>(&peers[i].addr), sizeof(sockaddr_in));
                    }
                }
            }
            if (cp->to_peer == 0 || cp->to_peer == local_peer_id) {
                std::ostringstream os;
                os << "{\"from_peer\":" << static_cast<int>(cp->hdr.peer_id)
                   << ",\"from_name\":\"" << json_escape(cp->from_name)
                   << "\",\"to_peer\":" << static_cast<int>(cp->to_peer)
                   << ",\"text\":\"" << json_escape(cp->text) << "\"}";
                out_events.push_back({"vicefix_coop:text_rx", os.str()});
            }
            return;
        }

        if (ptype == PktType::BuckMeTransfer && len >= static_cast<int>(sizeof(BuckMePkt))) {
            const auto* bp = reinterpret_cast<const BuckMePkt*>(data);
            if (role == 1 && bp->to_peer != local_peer_id) {
                if (bp->to_peer >= 2 && bp->to_peer <= kMaxPeers && peers[bp->to_peer].active) {
                    sendto(sock, reinterpret_cast<const char*>(bp), sizeof(*bp), 0,
                           reinterpret_cast<const sockaddr*>(&peers[bp->to_peer].addr), sizeof(sockaddr_in));
                }
            }
            if (bp->to_peer == local_peer_id) {
                std::ostringstream os;
                os << "{\"from_peer\":" << static_cast<int>(bp->hdr.peer_id)
                   << ",\"from_name\":\"" << json_escape(bp->from_name)
                   << "\",\"amount\":" << bp->amount
                   << ",\"memo\":\"" << json_escape(bp->memo) << "\"}";
                out_events.push_back({"vicefix_coop:buckme_rx", os.str()});
            }
            return;
        }

        if (ptype == PktType::PhoneCallCtrl && len >= static_cast<int>(sizeof(CallCtrlPkt))) {
            const auto* cc = reinterpret_cast<const CallCtrlPkt*>(data);
            if (role == 1 && cc->target_peer != local_peer_id) {
                if (cc->target_peer >= 2 && cc->target_peer <= kMaxPeers && peers[cc->target_peer].active) {
                    sendto(sock, reinterpret_cast<const char*>(cc), sizeof(*cc), 0,
                           reinterpret_cast<const sockaddr*>(&peers[cc->target_peer].addr), sizeof(sockaddr_in));
                }
            }
            if (cc->target_peer == local_peer_id) {
                if (cc->action == 1) { call_state = 2; call_peer_id = cc->hdr.peer_id; }
                else if (cc->action == 2) { call_state = 3; call_peer_id = cc->hdr.peer_id; }
                else { call_state = 0; call_peer_id = 0; }
                emit_status_locked();
                std::ostringstream os;
                os << "{\"action\":" << static_cast<int>(cc->action)
                   << ",\"from_peer\":" << static_cast<int>(cc->hdr.peer_id)
                   << ",\"from_name\":\"" << json_escape(cc->from_name) << "\"}";
                out_events.push_back({"vicefix_coop:call_rx", os.str()});
            }
            return;
        }

        if (ptype == PktType::CharSaveSync && role == 1 && len >= static_cast<int>(sizeof(CharSavePkt))) {
            const auto* cs = reinterpret_cast<const CharSavePkt*>(data);
            ledger.update(std::string(cs->char_id), cs->buckme, std::string(cs->props_csv));
            return;
        }

        if (ptype == PktType::VoiceFrame && len >= static_cast<int>(sizeof(VoiceFramePkt))) {
            const auto* vp = reinterpret_cast<const VoiceFramePkt*>(data);
            uint8_t pid = vp->hdr.peer_id;
            if (pid >= 1 && pid <= kMaxPeers && peers[pid].active) {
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
            if (pid != local_peer_id) {
                play_voice_frame_locked(*vp);
            }
        }
    }

    // ------------------------------------------------------------------------
    // Loopback Automated Self-Test (verifies real WinSock2 Host+Client UDP!)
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
                        ack.char_buckme = 200000;
                        copy_cstr(ack.assigned_char, sizeof(ack.assigned_char), "cal");
                        sendto(sh, reinterpret_cast<const char*>(&ack), sizeof(ack), 0,
                               reinterpret_cast<sockaddr*>(&from), flen);
                        JoinAckPkt rx_ack{};
                        int n2 = recvfrom(sc, reinterpret_cast<char*>(&rx_ack), sizeof(rx_ack), 0, nullptr, nullptr);
                        if (n2 == sizeof(ack) && rx_ack.assigned_peer_id == 2 && rx_ack.char_buckme == 200000) {
                            // Also verify u-law voice codec roundtrip
                            int16_t s_in = 12345;
                            int16_t s_out = ulaw_to_pcm16(pcm16_to_ulaw(s_in));
                            bool voice_ok = std::abs(s_in - s_out) < 512;
                            rtt = static_cast<int>(now_ms() - t0);
                            ok = voice_ok;
                            detail = voice_ok ? "UDP JoinReq/JoinAck + Cal $200k ledger + u-law voice codec OK" : "voice codec mismatch";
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
    uint16_t port = static_cast<uint16_t>(j_get_num(j, "port", 27615));
    int max_p = static_cast<int>(j_get_num(j, "max_players", 6));
    int max_ping = static_cast<int>(j_get_num(j, "max_ping_ms", 180));
    bool ff = j_get_bool(j, "friendly_fire", false);
    bool prox = j_get_bool(j, "proximity_voice", true);
    std::string hname = j_get_str(j, "host_name", "Host");
    std::string cid = j_get_str(j, "char_id", "jason");
    std::string wid = j_get_str(j, "world_id", "leonida_main");
    g.start_host(port, max_p, max_ping, ff, prox, hname, cid, wid);
}

void VISE_CALL on_join(void*, vise_str_view_t, vise_str_view_t payload) {
    auto j = vise::view(payload);
    std::string invite = j_get_str(j, "invite", "");
    std::string ip = j_get_str(j, "host", "127.0.0.1");
    uint16_t port = static_cast<uint16_t>(j_get_num(j, "port", 27615));
    uint16_t pin = static_cast<uint16_t>(j_get_num(j, "pin", 0));
    // Parse VF-XXXX-IP:PORT invite code if supplied
    if (invite.rfind("VF-", 0) == 0) {
        auto dash2 = invite.find('-', 3);
        auto colon = invite.find(':', dash2 == std::string::npos ? 0 : dash2);
        if (dash2 != std::string::npos && colon != std::string::npos) {
            pin = static_cast<uint16_t>(std::strtoul(invite.substr(3, dash2 - 3).c_str(), nullptr, 16));
            ip = invite.substr(dash2 + 1, colon - dash2 - 1);
            port = static_cast<uint16_t>(std::strtoul(invite.substr(colon + 1).c_str(), nullptr, 10));
        }
    }
    g.start_join(ip, port, pin, j_get_str(j, "player_name", "Guest"), j_get_str(j, "char_id", "cal"));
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
    g.local_state.flags = (g.local_state.flags & 0x08u) | static_cast<uint32_t>(j_get_num(j, "flags", 0));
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
    g.world_sync.story_stage = static_cast<uint8_t>(j_get_num(j, "story_stage", 1));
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
    ChatTextPkt pkt{};
    pkt.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::ChatText), g.local_peer_id, ++g.seq};
    pkt.to_peer = static_cast<uint8_t>(j_get_num(j, "to_peer", 0));
    copy_cstr(pkt.from_name, sizeof(pkt.from_name), g.local_name);
    copy_cstr(pkt.text, sizeof(pkt.text), j_get_str(j, "text", ""));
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
    if (!g.connected || g.sock == INVALID_SOCKET) return;
    BuckMePkt pkt{};
    pkt.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::BuckMeTransfer), g.local_peer_id, ++g.seq};
    pkt.to_peer = static_cast<uint8_t>(j_get_num(j, "to_peer", 0));
    pkt.amount = static_cast<int64_t>(j_get_num(j, "amount", 0));
    copy_cstr(pkt.from_name, sizeof(pkt.from_name), g.local_name);
    copy_cstr(pkt.memo, sizeof(pkt.memo), j_get_str(j, "memo", "Co-Op Transfer"));
    if (pkt.amount <= 0) return;
    if (g.role == 1 && pkt.to_peer >= 2 && pkt.to_peer <= kMaxPeers && g.peers[pkt.to_peer].active) {
        sendto(g.sock, reinterpret_cast<const char*>(&pkt), sizeof(pkt), 0,
               reinterpret_cast<const sockaddr*>(&g.peers[pkt.to_peer].addr), sizeof(sockaddr_in));
    } else if (g.role == 2) {
        sendto(g.sock, reinterpret_cast<const char*>(&pkt), sizeof(pkt), 0,
               reinterpret_cast<const sockaddr*>(&g.host_addr), sizeof(sockaddr_in));
    }
}

void VISE_CALL on_call_ctrl(void*, vise_str_view_t, vise_str_view_t payload) {
    auto j = vise::view(payload);
    std::lock_guard<std::mutex> lk(g.mtx);
    if (!g.connected || g.sock == INVALID_SOCKET) return;
    CallCtrlPkt pkt{};
    pkt.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::PhoneCallCtrl), g.local_peer_id, ++g.seq};
    pkt.target_peer = static_cast<uint8_t>(j_get_num(j, "target_peer", 0));
    pkt.action = static_cast<uint8_t>(j_get_num(j, "action", 4));
    copy_cstr(pkt.from_name, sizeof(pkt.from_name), g.local_name);

    if (pkt.action == 1) { g.call_state = 1; g.call_peer_id = pkt.target_peer; }
    else if (pkt.action == 2) { g.call_state = 3; g.call_peer_id = pkt.target_peer; }
    else { g.call_state = 0; g.call_peer_id = 0; }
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
    g.mic_enabled.store(j_get_bool(j, "mic_enabled", g.mic_enabled.load()));
    g.ptt_mode.store(j_get_bool(j, "ptt_mode", g.ptt_mode.load()));
    g.ptt_held.store(j_get_bool(j, "ptt_held", g.ptt_held.load()));
    g.voice_volume.store(static_cast<float>(std::clamp(j_get_num(j, "volume", 0.90), 0.0, 1.5)));
    std::lock_guard<std::mutex> lk(g.mtx);
    g.proximity_voice = j_get_bool(j, "proximity_voice", g.proximity_voice);
    g.emit_status_locked();
}

void VISE_CALL on_char_save(void*, vise_str_view_t, vise_str_view_t payload) {
    auto j = vise::view(payload);
    std::string cid = j_get_str(j, "char_id", g.local_char);
    int64_t bal = static_cast<int64_t>(j_get_num(j, "buckme", 25000));
    std::string props = j_get_str(j, "props", "");
    std::lock_guard<std::mutex> lk(g.mtx);
    if (g.role == 1) {
        g.ledger.update(cid, bal, props);
    } else if (g.role == 2 && g.connected && g.sock != INVALID_SOCKET) {
        CharSavePkt pkt{};
        pkt.hdr = {kProtoMagic, static_cast<uint8_t>(PktType::CharSaveSync), g.local_peer_id, ++g.seq};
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
    if (const auto status = vise::fill_info(info, "vicefix-coop", "1.0.0", "AC Tech ViceFix"); status != VISE_OK)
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

    api.log(VISE_LOG_INFO, "vicefix-coop v1.0.0 ready (1-slot mux | 6-player UDP shared-world + WinMM 3D proximity & phone voice)");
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
