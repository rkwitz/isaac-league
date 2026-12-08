// League sounds for the running champion (see audio.h).
//
// <champ>_sfx.pak (scripts/extract_sounds.py):
//   "LSFX" u32 version (1) u32 events
//   per event: u16 name length, name (the League event without "Play_", e.g. sfx_Annie_AnnieQ_OnCast),
//              u16 variations, per variation: u32 offset, u32 size (an Ogg Vorbis file, offsets from the file start)
#include <windows.h>
#include <mmsystem.h>
#include <shlobj.h>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cmath>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <unordered_map>
#include <vector>

#include "audio.h"

#define STB_VORBIS_NO_PUSHDATA_API
#define STB_VORBIS_NO_STDIO
#include "third_party/stb_vorbis.c"
#undef L
#undef C
#undef R

void nlog(const char* fmt, ...);

extern "C" {
typedef struct lua_State lua_State;
typedef int (*lua_CFunction)(lua_State*);
typedef double lua_Number;
void lua_pushcclosure(lua_State*, lua_CFunction, int);
void lua_setfield(lua_State*, int, const char*);
void lua_pushboolean(lua_State*, int);
void lua_pushnumber(lua_State*, lua_Number);
int lua_gettop(lua_State*);
int lua_toboolean(lua_State*, int);
lua_Number luaL_checknumber(lua_State*, int);
lua_Number luaL_optnumber(lua_State*, int, lua_Number);
const char* luaL_checklstring(lua_State*, int, size_t*);
}

namespace {

const int RATE = 44100;             // output: 44.1 kHz, 16-bit stereo
const int BUF_FRAMES = 1024;        // ~23 ms per buffer
const int NBUF = 4;                 // ~93 ms queued: low enough that hits line up with the picture
const size_t CACHE_BYTES = 96u << 20;   // decoded PCM kept for replays; dropped wholesale past this

typedef std::vector<short> Pcm;     // interleaved stereo at RATE

struct Event { std::vector<std::pair<unsigned, unsigned>> vars; };

struct Voice {
    int id;
    std::shared_ptr<const Pcm> pcm;
    size_t pos;           // in frames
    float vol;
    bool loop;
};

std::mutex g_mu;                                  // guards everything below (Lua thread vs mixer thread)
std::string g_pak_path;
std::vector<unsigned char> g_pak;
std::unordered_map<std::string, Event> g_events;
std::unordered_map<unsigned long long, std::shared_ptr<const Pcm>> g_cache;   // (event index << 16 | variation)
std::unordered_map<std::string, unsigned> g_event_index;
size_t g_cache_bytes = 0;
std::vector<Voice> g_voices;
int g_next_id = 1;
float g_master = 1.0f;                            // Isaac's SFXVolume

HWAVEOUT g_wo = nullptr;
HANDLE g_evt = nullptr;
WAVEHDR g_hdr[NBUF];
short g_buf[NBUF][BUF_FRAMES * 2];
bool g_started = false, g_failed = false;

std::string options_ini() {
    char docs[MAX_PATH];
    if (FAILED(SHGetFolderPathA(nullptr, CSIDL_PERSONAL, nullptr, 0, docs))) return "";
    return std::string(docs) + "\\My Games\\Binding of Isaac Afterbirth+\\options.ini";
}

// Isaac's sound effect volume (options.ini [Options] SFXVolume=0..1), so League sounds follow the game's slider
float read_sfx_volume() {
    std::string p = options_ini();
    FILE* f = p.empty() ? nullptr : fopen(p.c_str(), "r");
    if (!f) return 1.0f;
    char line[256];
    float v = 1.0f;
    while (fgets(line, sizeof line, f)) {
        if (_strnicmp(line, "SFXVolume=", 10) == 0) v = (float)atof(line + 10);
    }
    fclose(f);
    return v < 0 ? 0 : (v > 1 ? 1 : v);
}

void mix(short* out) {
    static float acc[BUF_FRAMES * 2];
    memset(acc, 0, sizeof acc);
    {
        std::lock_guard<std::mutex> lk(g_mu);
        for (size_t i = 0; i < g_voices.size();) {
            Voice& v = g_voices[i];
            const Pcm& p = *v.pcm;
            size_t frames = p.size() / 2;
            float g = v.vol * g_master;
            int n = 0;
            while (n < BUF_FRAMES && frames > 0) {
                if (v.pos >= frames) {
                    if (!v.loop) break;
                    v.pos = 0;
                }
                acc[2 * n] += p[2 * v.pos] * g;
                acc[2 * n + 1] += p[2 * v.pos + 1] * g;
                v.pos++;
                n++;
            }
            if (frames == 0 || (!v.loop && v.pos >= frames)) g_voices.erase(g_voices.begin() + i);
            else i++;
        }
    }
    for (int k = 0; k < BUF_FRAMES * 2; k++) {
        float s = acc[k];
        // soft knee instead of hard clipping when many voices stack up
        if (s > 24000.f) s = 24000.f + (s - 24000.f) * 0.25f;
        if (s < -24000.f) s = -24000.f + (s + 24000.f) * 0.25f;
        out[k] = (short)(s > 32767.f ? 32767 : (s < -32768.f ? -32768 : s));
    }
}

void mixer_thread() {
    DWORD last_ini = 0;
    for (int b = 0; b < NBUF; b++) {
        mix(g_buf[b]);
        waveOutWrite(g_wo, &g_hdr[b], sizeof(WAVEHDR));
    }
    for (;;) {
        WaitForSingleObject(g_evt, 100);
        DWORD now = GetTickCount();
        if (now - last_ini > 3000) {   // the volume slider: re-read now and then
            last_ini = now;
            float v = read_sfx_volume();
            std::lock_guard<std::mutex> lk(g_mu);
            g_master = v;
        }
        for (int b = 0; b < NBUF; b++) {
            if (g_hdr[b].dwFlags & WHDR_DONE) {
                mix(g_buf[b]);
                g_hdr[b].dwFlags &= ~WHDR_DONE;
                waveOutWrite(g_wo, &g_hdr[b], sizeof(WAVEHDR));
            }
        }
    }
}

bool start_output() {
    if (g_started) return true;
    if (g_failed) return false;
    WAVEFORMATEX wf = {};
    wf.wFormatTag = WAVE_FORMAT_PCM;
    wf.nChannels = 2;
    wf.nSamplesPerSec = RATE;
    wf.wBitsPerSample = 16;
    wf.nBlockAlign = 4;
    wf.nAvgBytesPerSec = RATE * 4;
    g_evt = CreateEventA(nullptr, FALSE, FALSE, nullptr);
    MMRESULT r = waveOutOpen(&g_wo, WAVE_MAPPER, &wf, (DWORD_PTR)g_evt, 0, CALLBACK_EVENT);
    if (r != MMSYSERR_NOERROR) {
        nlog("audio: waveOutOpen failed (%u); League sounds off", (unsigned)r);
        g_failed = true;
        return false;
    }
    for (int b = 0; b < NBUF; b++) {
        memset(&g_hdr[b], 0, sizeof(WAVEHDR));
        g_hdr[b].lpData = (LPSTR)g_buf[b];
        g_hdr[b].dwBufferLength = sizeof g_buf[b];
        waveOutPrepareHeader(g_wo, &g_hdr[b], sizeof(WAVEHDR));
    }
    g_master = read_sfx_volume();
    std::thread(mixer_thread).detach();
    g_started = true;
    nlog("audio: output open (44.1 kHz stereo), SFX volume %.2f", g_master);
    return true;
}

// one Ogg variation -> stereo PCM at RATE (linear resampling: League's wems are mostly 48 kHz)
std::shared_ptr<const Pcm> decode(const unsigned char* data, unsigned size) {
    int ch = 0, rate = 0;
    short* out = nullptr;
    int n = stb_vorbis_decode_memory(data, (int)size, &ch, &rate, &out);
    auto pcm = std::make_shared<Pcm>();
    if (n <= 0 || !out || ch <= 0 || rate <= 0) {
        if (out) free(out);
        return pcm;
    }
    auto sample = [&](int i, int c) -> float { return out[i * ch + (ch == 1 ? 0 : c)]; };
    if (rate == RATE) {
        pcm->resize((size_t)n * 2);
        for (int i = 0; i < n; i++) { (*pcm)[2 * i] = (short)sample(i, 0); (*pcm)[2 * i + 1] = (short)sample(i, 1); }
    } else {
        size_t m = (size_t)((double)n * RATE / rate);
        pcm->resize(m * 2);
        double step = (double)rate / RATE;
        for (size_t j = 0; j < m; j++) {
            double s = j * step;
            int i = (int)s;
            float f = (float)(s - i);
            int i2 = i + 1 < n ? i + 1 : i;
            for (int c = 0; c < 2; c++) (*pcm)[2 * j + c] = (short)(sample(i, c) * (1 - f) + sample(i2, c) * f);
        }
    }
    free(out);
    return pcm;
}

bool load_pak(const std::string& path) {
    g_pak.clear(); g_events.clear(); g_event_index.clear(); g_cache.clear(); g_cache_bytes = 0;
    FILE* f = fopen(path.c_str(), "rb");
    if (!f) { nlog("audio: no sound pack %s", path.c_str()); return false; }
    fseek(f, 0, SEEK_END);
    long size = ftell(f);
    fseek(f, 0, SEEK_SET);
    g_pak.resize(size > 0 ? (size_t)size : 0);
    bool ok = size > 12 && fread(g_pak.data(), 1, g_pak.size(), f) == g_pak.size();
    fclose(f);
    if (!ok || memcmp(g_pak.data(), "LSFX", 4) != 0) { nlog("audio: bad sound pack %s", path.c_str()); g_pak.clear(); return false; }
    size_t p = 12;
    unsigned count;
    memcpy(&count, &g_pak[8], 4);
    auto need = [&](size_t n) { return p + n <= g_pak.size(); };
    for (unsigned e = 0; e < count && need(2); e++) {
        unsigned short len; memcpy(&len, &g_pak[p], 2); p += 2;
        if (!need(len + 2)) break;
        std::string name((const char*)&g_pak[p], len); p += len;
        unsigned short nv; memcpy(&nv, &g_pak[p], 2); p += 2;
        Event ev;
        for (unsigned v = 0; v < nv && need(8); v++) {
            unsigned off, sz;
            memcpy(&off, &g_pak[p], 4); memcpy(&sz, &g_pak[p + 4], 4); p += 8;
            if ((size_t)off + sz <= g_pak.size()) ev.vars.push_back({off, sz});
        }
        g_event_index[name] = e;
        g_events[name] = std::move(ev);
    }
    nlog("audio: %s: %u events, %.1f MB", path.c_str(), (unsigned)g_events.size(), g_pak.size() / 1048576.0);
    return true;
}

// sound(name [, volume [, loop]]) -> voice id, or 0 when the running champion's pack has no such event
int l_sound(lua_State* L) {
    std::string name = luaL_checklstring(L, 1, nullptr);
    float vol = (float)luaL_optnumber(L, 2, 1.0);
    bool loop = lua_gettop(L) >= 3 && lua_toboolean(L, 3);
    if (!start_output()) { lua_pushnumber(L, 0); return 1; }
    std::shared_ptr<const Pcm> pcm;
    unsigned long long key = 0;
    std::pair<unsigned, unsigned> var(0, 0);
    {
        std::lock_guard<std::mutex> lk(g_mu);
        auto it = g_events.find(name);
        if (it == g_events.end() || it->second.vars.empty()) { lua_pushnumber(L, 0); return 1; }
        unsigned v = (unsigned)(rand() % (int)it->second.vars.size());
        key = ((unsigned long long)g_event_index[name] << 16) | v;
        auto c = g_cache.find(key);
        if (c != g_cache.end()) pcm = c->second;
        var = it->second.vars[v];
    }
    if (!pcm) {
        // decode without the lock (a long voice line takes a few ms; the mixer must not wait). The pak only changes
        // from this same Lua thread, so its bytes stay put meanwhile.
        pcm = decode(&g_pak[var.first], var.second);
        std::lock_guard<std::mutex> lk(g_mu);
        if (g_cache_bytes > CACHE_BYTES) { g_cache.clear(); g_cache_bytes = 0; }
        g_cache[key] = pcm;
        g_cache_bytes += pcm->size() * sizeof(short);
    }
    std::lock_guard<std::mutex> lk(g_mu);
    if (pcm->empty()) { lua_pushnumber(L, 0); return 1; }
    if (g_voices.size() >= 48) g_voices.erase(g_voices.begin());   // League caps voices too; drop the oldest
    int id = g_next_id++;
    g_voices.push_back({id, pcm, 0, vol, loop});
    lua_pushnumber(L, id);
    return 1;
}

int l_soundplaying(lua_State* L) {
    int id = (int)luaL_checknumber(L, 1);
    std::lock_guard<std::mutex> lk(g_mu);
    bool on = false;
    for (auto& v : g_voices) if (v.id == id) { on = true; break; }
    lua_pushboolean(L, on);
    return 1;
}

int l_soundstop(lua_State* L) {
    int id = (int)luaL_checknumber(L, 1);
    std::lock_guard<std::mutex> lk(g_mu);
    for (size_t i = 0; i < g_voices.size(); i++) if (g_voices[i].id == id) { g_voices.erase(g_voices.begin() + i); break; }
    return 0;
}

int l_soundstopall(lua_State*) {
    std::lock_guard<std::mutex> lk(g_mu);
    g_voices.clear();
    return 0;
}

// soundhas(name) -> how many variations the running champion's pack has for that event (0: none)
int l_soundhas(lua_State* L) {
    std::string name = luaL_checklstring(L, 1, nullptr);
    std::lock_guard<std::mutex> lk(g_mu);
    auto it = g_events.find(name);
    lua_pushnumber(L, it == g_events.end() ? 0 : (lua_Number)it->second.vars.size());
    return 1;
}

}  // namespace

void audio_set_pak(const char* path) {
    std::lock_guard<std::mutex> lk(g_mu);
    if (g_pak_path == path) return;
    g_pak_path = path;
    g_voices.clear();
    load_pak(path);
}

void audio_register(lua_State* L) {
    lua_pushcclosure(L, l_sound, 0);        lua_setfield(L, -2, "sound");
    lua_pushcclosure(L, l_soundplaying, 0); lua_setfield(L, -2, "soundplaying");
    lua_pushcclosure(L, l_soundstop, 0);    lua_setfield(L, -2, "soundstop");
    lua_pushcclosure(L, l_soundstopall, 0); lua_setfield(L, -2, "soundstopall");
    lua_pushcclosure(L, l_soundhas, 0);     lua_setfield(L, -2, "soundhas");
}
