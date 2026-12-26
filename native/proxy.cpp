// Isaac League native layer: a proxy for Isaac's Lua5.3.3r.dll.
//
// isaac-ng.exe loads Lua5.3.3r.dll at startup. Ours forwards every Lua function to Lua5.3.3f.dll (Isaac ships
// that identical copy), and adds two things:
//   1. a Lua table `IsaacLeagueNative` that the mod can call (registered when the game opens its Lua libs);
//   2. a hook on the game's SwapBuffers call, so we can draw with OpenGL after Isaac finishes each frame.
//
// Log: isaac-league-native.log next to this DLL (the Isaac install folder).

#include <windows.h>
#include <GL/gl.h>
#include <cstdio>
#include <cstdarg>
#include <cstring>
#include <cmath>
#include <string>
#include <initializer_list>
#include <cstdint>

#include "renderer.h"
#include "overlay.h"
#include "vfx.h"
#include "audio.h"
#include <shlobj.h>

// ------------------------------------------------------------------------------------------------
// Minimal Lua 5.3 declarations (calls go through our own thunks to Lua5.3.3f.dll)
// ------------------------------------------------------------------------------------------------
extern "C" {
typedef struct lua_State lua_State;
typedef int (*lua_CFunction)(lua_State*);
typedef double lua_Number;
typedef long long lua_Integer;
void lua_pushcclosure(lua_State*, lua_CFunction, int);
void lua_createtable(lua_State*, int, int);
void lua_setfield(lua_State*, int, const char*);
void lua_setglobal(lua_State*, const char*);
void lua_pushstring(lua_State*, const char*);
void lua_pushboolean(lua_State*, int);
int lua_toboolean(lua_State*, int);
void lua_pushnumber(lua_State*, lua_Number);
int lua_gettop(lua_State*);
lua_Number luaL_checknumber(lua_State*, int);
lua_Number luaL_optnumber(lua_State*, int, lua_Number);
const char* luaL_checklstring(lua_State*, int, size_t*);
const char* luaL_optlstring(lua_State*, int, const char*, size_t*);
int luaL_loadbufferx(lua_State*, const char*, size_t, const char*, const char*);
void lua_pushnil(lua_State*);
void lua_rotate(lua_State*, int, int);
void lua_rawseti(lua_State*, int, lua_Integer);
}

// The real luaL_newstate / luaL_openlibs in Lua5.3.3f.dll, through its import table.
extern "C" lua_State* (*real_luaL_newstate)(void) __asm__("__imp__F_luaL_newstate");
extern "C" void (*real_luaL_openlibs)(lua_State*) __asm__("__imp__F_luaL_openlibs");

// ------------------------------------------------------------------------------------------------
// Logging
// ------------------------------------------------------------------------------------------------
static FILE* g_log = nullptr;
static char g_dir[MAX_PATH] = {0};

void nlog(const char* fmt, ...) {
    if (!g_log) return;
    SYSTEMTIME t;
    GetLocalTime(&t);
    fprintf(g_log, "%02d:%02d:%02d.%03d ", t.wHour, t.wMinute, t.wSecond, t.wMilliseconds);
    va_list ap;
    va_start(ap, fmt);
    vfprintf(g_log, fmt, ap);
    va_end(ap);
    fputc('\n', g_log);
    fflush(g_log);
}

static void open_log(HMODULE self) {
    GetModuleFileNameA(self, g_dir, MAX_PATH);
    char* slash = strrchr(g_dir, '\\');
    if (slash) *(slash + 1) = 0;
    std::string path = std::string(g_dir) + "isaac-league-native.log";
    g_log = fopen(path.c_str(), "w");
    nlog("Isaac League native layer loaded from %s", g_dir);
}

// ------------------------------------------------------------------------------------------------
// Draw requests from Lua, consumed by the SwapBuffers hook
// ------------------------------------------------------------------------------------------------
static DrawRequest g_req;
static bool g_has_req = false;
static int g_frames = 0;

// IsaacLeagueNative.draw(x, y, yaw, anim, time, scale, flags, mouse_x, mouse_y)
//   x, y   Isaac screen points (Isaac.WorldToScreen)
//   yaw    radians, 0 = facing the camera (down), pi/2 = facing right
//   anim   animation name, time = seconds into it, scale = model size multiplier
static int l_draw(lua_State* L) {
    g_req.x = (float)luaL_checknumber(L, 1);
    g_req.y = (float)luaL_checknumber(L, 2);
    g_req.yaw = (float)luaL_optnumber(L, 3, 0.0);
    const char* anim = luaL_optlstring(L, 4, "", nullptr);
    strncpy(g_req.anim, anim, sizeof(g_req.anim) - 1);
    g_req.time = (float)luaL_optnumber(L, 5, 0.0);
    g_req.scale = (float)luaL_optnumber(L, 6, 1.0);
    // flags: 1 = show hidden submeshes (wings), 2 = play once (no loop), 4 = no cross-fade, 8 = see-through, 16 = dying (hide the death clip's submeshes)
    int flags = (int)luaL_optnumber(L, 7, 0.0);
    g_req.show_hidden = (flags & 1) != 0;
    g_req.dying = (flags & 16) != 0;
    g_req.loop = (flags & 2) == 0;
    g_req.snap = (flags & 4) != 0;
    g_req.ghost = (flags & 8) != 0;   // 8 = see-through (camouflage)
    g_req.hidden = (flags & 32) != 0;   // 32 = not drawn yet (spawning in)
    g_req.blend = (float)luaL_optnumber(L, 10, 0.1);   // arg 10: cross-fade seconds
    // args 8, 9: the mouse in Isaac screen points, for the points -> pixels calibration
    g_req.has_mouse = lua_gettop(L) >= 9;
    if (g_req.has_mouse) {
        g_req.mouse_pt_x = (float)luaL_checknumber(L, 8);
        g_req.mouse_pt_y = (float)luaL_checknumber(L, 9);
    }
    g_has_req = true;
    return 0;
}

// IsaacLeagueNative.drawExtra(model, id, x, y, yaw, anim, time, scale, flags, blend): another League model this
// frame (a pet, clone or prop: "annie_tibbers" -> annie_tibbers.l3d), posed like draw's. id keeps its animation blend.
static int l_draw_extra(lua_State* L) {
    DrawRequest r;
    const char* model = luaL_checklstring(L, 1, nullptr);
    int id = (int)luaL_checknumber(L, 2);
    r.x = (float)luaL_checknumber(L, 3);
    r.y = (float)luaL_checknumber(L, 4);
    r.yaw = (float)luaL_optnumber(L, 5, 0.0);
    strncpy(r.anim, luaL_optlstring(L, 6, "", nullptr), sizeof(r.anim) - 1);
    r.time = (float)luaL_optnumber(L, 7, 0.0);
    r.scale = (float)luaL_optnumber(L, 8, 1.0);
    int flags = (int)luaL_optnumber(L, 9, 0.0);
    r.show_hidden = (flags & 1) != 0;
    r.loop = (flags & 2) == 0;
    r.snap = (flags & 4) != 0;
    r.ghost = (flags & 8) != 0;
    r.dying = (flags & 16) != 0;
    r.blend = (float)luaL_optnumber(L, 10, 0.1);
    renderer_add_extra(model, id, r);
    return 0;
}

// the installed mod's folder (Documents\My Games\Binding of Isaac Afterbirth+ Mods\isaac-league\), else next to this DLL
static std::string mod_path(const std::string& rel) {
    char docs[MAX_PATH];
    if (SUCCEEDED(SHGetFolderPathA(nullptr, CSIDL_PERSONAL, nullptr, 0, docs))) {
        std::string p = std::string(docs) + "/My Games/Binding of Isaac Afterbirth+ Mods/isaac-league/" + rel;
        if (GetFileAttributesA(p.c_str()) != INVALID_FILE_ATTRIBUTES) return p;
    }
    return std::string(g_dir) + rel;
}

// where the mod's generated assets are: the installed mod's resources/gfx/generated, else next to this DLL
static std::string asset_path(const std::string& file) {
    std::string p = mod_path("resources/gfx/generated/" + file);
    if (GetFileAttributesA(p.c_str()) != INVALID_FILE_ATTRIBUTES) return p;
    return std::string(g_dir) + file;
}

// include("champions/annie.lua") -> the file compiled as a Lua function, or nil and the error. Afterbirth+ has no
// include and its require doesn't look in the mod's folder, so the champions' own files come through here.
static int l_include(lua_State* L) {
    std::string rel = luaL_checklstring(L, 1, nullptr);
    std::string path = mod_path(rel);   // Windows takes forward slashes
    FILE* f = fopen(path.c_str(), "rb");
    if (!f) {
        lua_pushnil(L);
        lua_pushstring(L, ("not found: " + path).c_str());
        return 2;
    }
    std::string buf;
    char chunk[65536];
    size_t n;
    while ((n = fread(chunk, 1, sizeof chunk, f)) > 0) buf.append(chunk, n);
    fclose(f);
    if (luaL_loadbufferx(L, buf.data(), buf.size(), ("@" + rel).c_str(), "t") != 0) {
        lua_pushnil(L);
        lua_rotate(L, -2, 1);   // nil, message
        return 2;
    }
    return 1;
}

// listdir("champions", ".lua") -> { "annie.lua", ... } (sorted by Windows, which is by name on NTFS)
static int l_listdir(lua_State* L) {
    std::string rel = luaL_checklstring(L, 1, nullptr);
    std::string ext = luaL_optlstring(L, 2, "", nullptr);
    lua_createtable(L, 0, 0);
    WIN32_FIND_DATAA fd;
    HANDLE h = FindFirstFileA((mod_path(rel) + "/*" + ext).c_str(), &fd);
    if (h == INVALID_HANDLE_VALUE) return 1;
    lua_Integer i = 0;
    do {
        if (!(fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)) {
            lua_pushstring(L, fd.cFileName);
            lua_rawseti(L, -2, ++i);
        }
    } while (FindNextFileA(h, &fd));
    FindClose(h);
    return 1;
}

static int l_model(lua_State* L) {   // model("pyke"): draw this champion (and its HUD, effects, sounds) from now on
    const char* champ = luaL_optlstring(L, 1, "aatrox", nullptr);
    renderer_set_champion(champ);
    static std::string last;   // Lua calls this every frame
    if (last == champ) return 0;
    last = champ;
    audio_set_pak(asset_path(std::string(champ) + "_sfx.pak").c_str());
    return 0;
}

// camera(pitch): the model camera's elevation in degrees (League's camera looks down at about 56); no argument resets
static int l_camera(lua_State* L) {
    renderer_set_pitch(lua_gettop(L) >= 1 ? (float)luaL_checknumber(L, 1) : -1.0f);
    return 0;
}

static int l_log(lua_State* L) {
    nlog("[lua] %s", luaL_checklstring(L, 1, nullptr));
    return 0;
}

static int l_version(lua_State* L) {
    lua_pushstring(L, "isaac-league-native 0.8");
    return 1;
}

// IsaacLeagueNative.status() -> string with renderer state, for the mod's on-screen debug line
static int l_ready(lua_State* L) {
    lua_pushboolean(L, renderer_ready());
    return 1;
}

static int l_status(lua_State* L) {
    lua_pushstring(L, renderer_status());
    return 1;
}

// ------------------------------------------------------------------------------------------------
// Character select: League characters only
// ------------------------------------------------------------------------------------------------
// AB+'s character wheel lists slots 0-15 (Random, Isaac ... The Forgotten) and then one slot per modded character
// (slot 16 + i = player type 18 + i). Read from the decrypted game image: these patches make the wheel hold only the
// modded slots (size, starting slot, left/right wrap, the random spin). Every patch site is checked first, and nothing
// is changed unless all of them match, so another game version is left alone.
struct SelectPatch { unsigned rva; unsigned len; const char* mask; const char* old_bytes; const char* new_bytes; };
// Generated from the isaac-ng.exe image (AB+ 1.06 + Booster Pack). RVA, original bytes, new bytes.
static const SelectPatch kSelectPatches[] = {
    // a "?" in mask skips a byte the loader relocates
    {0x26b26b, 7, "xxxxxxx", "\xc7\x47\x10\x01\x00\x00\x00", "\xc7\x47\x10\x10\x00\x00\x00"},   // start on the first modded character, not Isaac
    {0x26b356, 6, "xxxxxx", "\x01\x87\xb8\x2b\x00\x00", "\x89\x87\xb8\x2b\x00\x00"},   // wheel size = modded character count only
    {0x26b472, 3, "xxx", "\x8d\x41\xff", "\x31\xc0\x90"},   // wheel starts rotated to index 0
    {0x26b52d, 3, "xxx", "\x8b\x47\x10", "\x31\xc0\x90"},   // vanilla page sprite gets a harmless animation
    {0x26bf04, 8, "xx????xx", "\x8b\x0d\xe0\xa0\xc7\x00\x8b\xd6", "\x8d\x56\x10\xe9\xbf\x00\x00\x00"},   // wheel index i shows character slot 16+i
    {0x26d97a, 5, "xxxxx", "\x83\x7e\x10\x05\x8b", "\xe9\x73\x00\x00\x00"},   // right: no vanilla unlock skips
    {0x26da00, 7, "xxxxxxx", "\xc7\x46\x10\x00\x00\x00\x00", "\xc7\x46\x10\x10\x00\x00\x00"},   // right: wrap to the first modded slot
    {0x26da26, 4, "xxxx", "\x83\x7e\x10\x00", "\x83\x7e\x10\x10"},   // left: wrap below the first modded slot
    {0x26da57, 5, "xxxxx", "\x83\x7e\x10\x0f\x8b", "\xe9\x73\x00\x00\x00"},   // left: no vanilla unlock skips
    {0x26edbb, 5, "xxxxx", "\x83\xfe\x05\x75\x33", "\xe9\xcd\x00\x00\x00"},   // random spin: no vanilla unlock skips
    {0x26ee9b, 7, "xxxxxxx", "\xc7\x47\x10\x00\x00\x00\x00", "\xc7\x47\x10\x10\x00\x00\x00"},   // random spin: wrap to the first modded slot
    {0x26f121, 5, "xxxxx", "\x83\xfa\x0e\x0f\x87", "\xe9\xb6\x01\x00\x00"},   // random pick: modded characters only
    {0x26f355, 11, "xxxxxxxxxxx", "\x83\xfe\x05\x7e\x25\x80\x7a\x64\x00\x75\x1f", "\x83\xe8\x10\x89\x43\x1c\xe9\xa3\x00\x00\x00"},   // random pick: spin target in wheel indexes
};

// Holding left/right on the wheel: the game steps once, then waits a fixed 10 menu frames before each repeat
// ("mov dword [esi+0xc], 10" after a step; the held branch counts it down). We replace that constant with the usual
// key-repeat curve (an OS-style delay before the first repeat, then repeats that speed up the longer the key is
// held, like a long list in a phone or console UI):
//   first repeat after 350 ms, then 8 a second, 16 a second after 0.8 s of repeating, every frame after 1.8 s.
// The menu's frame time is measured from the repeats themselves (one comes counter + 1 frames after the last).
// (The first version guessed 60 frames a second to tell a held key from a new press; the menu runs slower, so
// every repeat looked like a new press and waited the full first delay: slower than before.)
static const unsigned kScrollSites[2] = {0x26d964, 0x26da30};   // right, left
static const unsigned char kScrollOld[7] = {0xc7, 0x46, 0x0c, 0x0a, 0x00, 0x00, 0x00};
// The held branch also requires [esi+6], which the wheel sets only once its angle lands exactly on the selected
// slot; with 173 slots it never does, so the countdown never ran (only the input's slow re-trigger stepped).
// "cmp byte [esi+6], 0; je +0x11" -> the je becomes two nops, at the right and left checks.
static const unsigned kSettledSites[2] = {0x26d7f9, 0x26d83c};
static const unsigned char kSettledOld[6] = {0x80, 0x7e, 0x06, 0x00, 0x74, 0x11};

// counter: the game's countdown when the step happened. The held-key branch steps only once it ran out (it is
// then below 0); a fresh press steps with it at 0 or more, so that tells a repeat from a new press without timing.
extern "C" int __cdecl wheel_repeat_frames(int counter) {
    static LARGE_INTEGER freq = {}, last = {}, hold_start = {};
    static int last_frames = 10;
    static double frame_ms = 1000.0 / 60.0;   // measured below from the repeats themselves
    if (!freq.QuadPart) QueryPerformanceFrequency(&freq);
    LARGE_INTEGER now;
    QueryPerformanceCounter(&now);
    // the game's own input also re-triggers a held arrow every 12 frames (that is the slow repeat Ryan saw): a step
    // within 450 ms of the last one is the same hold, not a new press
    double since = last.QuadPart ? (now.QuadPart - last.QuadPart) * 1000.0 / freq.QuadPart : 1e9;
    bool held = last.QuadPart != 0 && (counter < 0 || since < 450);
    if (counter < 0 && last.QuadPart) {   // our countdown ran out: it came last_frames + 1 menu frames after the last step
        double f = since / (last_frames + 1);
        if (f > 4 && f < 60) frame_ms = f;
    } else {
        hold_start = now;
    }
    last = now;
    double held_ms = (now.QuadPart - hold_start.QuadPart) * 1000.0 / freq.QuadPart;
    double want = !held ? 350 : held_ms < 350 + 800 ? 125 : held_ms < 350 + 1800 ? 62 : 0;
    int frames = (int)(want / frame_ms + 0.5) - 1;   // the next step comes frames + 1 frames later
    if (frames < 0) frames = 0;
    last_frames = frames;
    static int logged = 0;
    if (logged < 40) {   // the first steps of a session, to check the curve in the log
        logged++;
        nlog("wheel step: %s, counter %d, held %.0f ms, menu frame %.1f ms -> next in %d frames",
             held ? "repeat" : "press", counter, held_ms, frame_ms, frames + 1);
    }
    return frames;
}

// The wheel's turn. Each frame the game moves the wheel's angle (menu+0x3094, degrees) toward the selected index's
// angle (360 / size * index, index at menu+0x2bbc, size at menu+0x2bb8) the SHORT way round (0x26ec9e-0x26ed1c:
// more than 180 degrees one way goes the other way). With 173 champions and a held arrow the wheel falls behind
// the selection; once it lags by more than half a turn the short way is backwards, so going round the whole roster
// it suddenly spun back the other way (Ryan, 2026-12-13). Now it turns the way the arrows step (an index change of
// +1 or -1, wrapping); a jump (the random spin) still takes the short way.
static const unsigned kWheelTurnSite = 0x26ec9e;   // movss xmm0, [edi+0x3094]: first instruction of the turn
static const unsigned char kWheelTurnOld[8] = {0xf3, 0x0f, 0x10, 0x87, 0x94, 0x30, 0x00, 0x00};
static const unsigned kWheelTurnDone = 0x26eeec, kWheelTurnSettled = 0x26ed21;   // moved / already on target
static volatile int g_wheel_moved = 0;

extern "C" void __cdecl wheel_turn(unsigned char* menu, float target, float speed) {
    static int last_idx = -1, dir = 0;
    int idx = *(int*)(menu + 0x2bbc), size = *(int*)(menu + 0x2bb8);
    if (idx != last_idx) {
        if (last_idx >= 0 && size > 1) {
            int d = ((idx - last_idx) % size + size) % size;
            dir = d == 1 ? 1 : d == size - 1 ? -1 : 0;
        }
        last_idx = idx;
    }
    float* cur = (float*)(menu + 0x3094);
    if (*cur == target) { g_wheel_moved = 0; return; }
    float up = fmodf(target - *cur + 720.0f, 360.0f), down = 360.0f - up;   // degrees to go each way
    int go = dir != 0 ? dir : (up <= down ? 1 : -1);
    float dist = go > 0 ? up : down;
    float slot = size > 0 ? 360.0f / size : 360.0f;
    if (dist > 360.0f - slot * 0.5f || dist <= speed || dist < 1e-4f) {
        *cur = target;   // there (or a hair past it, from float rounding): land exactly, so the wheel settles
    } else {
        // never more than WHEEL_MAX_LAG slots behind the selection: a held arrow steps faster than the wheel turns,
        // and the backlog kept it spinning for seconds after the key was let go (Ryan, 2026-12-18). The skipped
        // part is jumped over, so it still turns smoothly while held and settles within a moment of letting go.
        const float WHEEL_MAX_LAG = 1.5f;
        float step = fmaxf(speed, dist - slot * WHEEL_MAX_LAG);
        float a = *cur + go * step;
        if (a < 0) a += 360.0f;
        if (a >= 360.0f) a -= 360.0f;
        *cur = a;
    }
    g_wheel_moved = 1;
}

static int apply_wheel_turn_patch(unsigned char* base) {
    if (memcmp(base + kWheelTurnSite, kWheelTurnOld, sizeof kWheelTurnOld) != 0) {
        nlog("wheel turn patch: bytes at rva 0x%06x do not match; the wheel keeps the short way round", kWheelTurnSite);
        return -1;
    }
    unsigned char* cave = (unsigned char*)VirtualAlloc(nullptr, 256, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
    if (!cave) return -1;
    unsigned char* c = cave;
    auto put = [&](std::initializer_list<unsigned char> b) { for (unsigned char x : b) *c++ = x; };
    auto put32 = [&](unsigned v) { memcpy(c, &v, 4); c += 4; };
    put({0x81, 0xec}); put32(128);                       // sub esp, 128: keep xmm0-7 (cdecl may clobber them)
    for (int r = 0; r < 8; r++) {                         // movups [esp + 16r], xmm r
        put({0x0f, 0x11, (unsigned char)(0x44 | (r << 3)), 0x24, (unsigned char)(16 * r)});
    }
    put({0x60});                                         // pushad
    put({0x83, 0xec, 0x08});                             // sub esp, 8
    put({0xf3, 0x0f, 0x11, 0x14, 0x24});                 // movss [esp], xmm2      (target)
    put({0xf3, 0x0f, 0x11, 0x5c, 0x24, 0x04});           // movss [esp+4], xmm3    (speed)
    put({0x57});                                         // push edi               (menu)
    put({0xe8}); put32((unsigned)((unsigned char*)&wheel_turn - (c + 4)));   // call wheel_turn
    put({0x83, 0xc4, 0x0c});                             // add esp, 12
    put({0x61});                                         // popad
    for (int r = 0; r < 8; r++) {                         // movups xmm r, [esp + 16r]
        put({0x0f, 0x10, (unsigned char)(0x44 | (r << 3)), 0x24, (unsigned char)(16 * r)});
    }
    put({0x81, 0xc4}); put32(128);                       // add esp, 128
    for (unsigned char x : kWheelTurnOld) *c++ = x;      // movss xmm0, [edi+0x3094]: the instruction replaced
    put({0x83, 0x3d}); put32((unsigned)(uintptr_t)&g_wheel_moved); put({0x00});   // cmp dword [g_wheel_moved], 0
    put({0x0f, 0x84}); put32((unsigned)((base + kWheelTurnSettled) - (c + 4)));    // je settled path
    put({0xe9}); put32((unsigned)((base + kWheelTurnDone) - (c + 4)));             // jmp past the turn
    unsigned char jmp[8] = {0xe9, 0, 0, 0, 0, 0x90, 0x90, 0x90};
    int r = (int)(cave - (base + kWheelTurnSite + 5));
    memcpy(jmp + 1, &r, 4);
    DWORD old;
    VirtualProtect(base + kWheelTurnSite, sizeof jmp, PAGE_EXECUTE_READWRITE, &old);
    memcpy(base + kWheelTurnSite, jmp, sizeof jmp);
    VirtualProtect(base + kWheelTurnSite, sizeof jmp, old, &old);
    FlushInstructionCache(GetCurrentProcess(), base + kWheelTurnSite, sizeof jmp);
    nlog("wheel turn patch: the wheel turns the way the arrows step");
    return 1;
}

static int apply_scroll_patch(unsigned char* base) {
    for (unsigned s : kScrollSites)
        if (memcmp(base + s, kScrollOld, sizeof kScrollOld) != 0) {
            nlog("scroll patch: bytes at rva 0x%06x do not match; the wheel keeps its fixed repeat", s);
            return -1;
        }
    for (unsigned s : kSettledSites)
        if (memcmp(base + s, kSettledOld, sizeof kSettledOld) != 0) {
            nlog("scroll patch: bytes at rva 0x%06x do not match; the wheel keeps its fixed repeat", s);
            return -1;
        }
    for (unsigned s : kSettledSites) {
        DWORD old;
        VirtualProtect(base + s + 4, 2, PAGE_EXECUTE_READWRITE, &old);
        base[s + 4] = 0x90; base[s + 5] = 0x90;
        VirtualProtect(base + s + 4, 2, old, &old);
    }
    unsigned char* cave = (unsigned char*)VirtualAlloc(nullptr, 64, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
    if (!cave) return -1;
    // pushfd; pushad; push dword [esi+0xc]; call wheel_repeat_frames; add esp, 4; mov [esi+0xc], eax; popad; popfd; ret
    // (flags kept: the game branches on them right after; esi survives the call, cdecl keeps it)
    unsigned char stub[] = {0x9c, 0x60, 0xff, 0x76, 0x0c, 0xe8, 0, 0, 0, 0, 0x83, 0xc4, 0x04, 0x89, 0x46, 0x0c, 0x61, 0x9d, 0xc3};
    int rel = (int)((unsigned char*)&wheel_repeat_frames - (cave + 10));
    memcpy(stub + 6, &rel, 4);
    memcpy(cave, stub, sizeof stub);
    for (unsigned s : kScrollSites) {
        unsigned char call[7] = {0xe8, 0, 0, 0, 0, 0x90, 0x90};
        int r = (int)(cave - (base + s + 5));
        memcpy(call + 1, &r, 4);
        DWORD old;
        VirtualProtect(base + s, sizeof call, PAGE_EXECUTE_READWRITE, &old);
        memcpy(base + s, call, sizeof call);
        VirtualProtect(base + s, sizeof call, old, &old);
    }
    FlushInstructionCache(GetCurrentProcess(), base, 0x400000);
    nlog("scroll patch: holding left/right on the wheel speeds up");
    return 1;
}

// ------------------------------------------------------------------------------------------------
// League camera: Lua says where the camera looks (a world point: the champion, or further when the mouse pushes the
// screen edge). The game's camera writes the room's render scroll (Room+0xe84/0xe88) at three places each frame
// (room entry 0x266e01, follow 0x2684c1, the other follow path 0x2689da); each now calls cam_written after its
// write, which replaces the scroll with the one for the look point, clamped to the room by the game's own clamp
// (0x267450, thiscall on the camera: (out, x, y) -> the scroll that centres x, y, kept inside the room).
// ------------------------------------------------------------------------------------------------
static volatile bool g_look_on = false;
static float g_look[2] = {0, 0};
typedef void* (__attribute__((thiscall)) *CamClamp)(void* cam, float* out, float x, float y);
static CamClamp g_cam_clamp = nullptr;

// Room for the League HUD. It covers the bottom of the screen, so every room is drawn higher: its scroll gets
// room_lift() on top, which centres a one-screen room between the screen's top and the HUD's top edge (the whole
// floor shows, and as much of the top wall as of the bottom one). Isaac's picture stays full size, so there is no
// border in any room, and Isaac's own HUD stays put. Isaac adds the scroll wherever it converts between world and
// screen (drawing, WorldToScreen, the mouse, the slide between rooms), so nothing else needs correcting.
static bool g_hud_room = false;
static int g_win_w = 0, g_win_h = 0;         // window client size in pixels (hooked_swap)
static const unsigned kScreenPointsH = 0x53daa8;   // float: Isaac's screen height in points

static float room_lift() {
    if (!g_hud_room || g_win_h <= 0) return 0;
    float points = *(float*)((unsigned char*)GetModuleHandleA(nullptr) + kScreenPointsH);
    float hud = 1 - hud_top(g_win_w, g_win_h) / g_win_h;   // the HUD's share of the window's height
    float lift = floorf(points * hud / 2);                 // whole points keep the pixel art on its grid
    static float logged = -1;
    if (lift != logged) {
        logged = lift;
        nlog("rooms drawn %.0f of %.0f points higher, clear of the HUD (window %dx%d)", lift, points, g_win_w, g_win_h);
    }
    return lift;
}

extern "C" void __cdecl cam_written(unsigned char* cam) {
    if (!cam) return;
    unsigned char* room = *(unsigned char**)(cam + 0x68);
    if (!room) return;
    float* scroll = (float*)(room + 0xe84);   // the game has just written its own scroll here
    if (g_look_on && g_cam_clamp) {
        float out[2];
        g_cam_clamp(cam, out, g_look[0], g_look[1]);
        scroll[0] = out[0];
        scroll[1] = out[1];
    }
    scroll[1] -= room_lift();
}

static const unsigned char kCamEsi[21] = {0x8b, 0x4e, 0x68, 0x8b, 0x46, 0x6c, 0x89, 0x81, 0x84, 0x0e, 0x00, 0x00,
                                          0x8b, 0x46, 0x70, 0x89, 0x81, 0x88, 0x0e, 0x00, 0x00};
static const unsigned char kCamEdi[22] = {0x8b, 0x4f, 0x68, 0x8b, 0x47, 0x6c, 0x89, 0x81, 0x84, 0x0e, 0x00, 0x00,
                                          0x8b, 0x47, 0x70, 0x5f, 0x89, 0x81, 0x88, 0x0e, 0x00, 0x00};
static int g_cam_patched = 0;

static int apply_camera_patch() {
    if (g_cam_patched) return g_cam_patched;
    unsigned char* base = (unsigned char*)GetModuleHandleA(nullptr);
    const unsigned esiSites[2] = {0x266e01, 0x2684c1};
    const unsigned ediSite = 0x2689da;
    for (unsigned s : esiSites)
        if (memcmp(base + s, kCamEsi, sizeof kCamEsi) != 0) {
            nlog("camera patch: bytes at rva 0x%06x do not match; Isaac's camera kept", s);
            return g_cam_patched = -1;
        }
    if (memcmp(base + ediSite, kCamEdi, sizeof kCamEdi) != 0) {
        nlog("camera patch: bytes at rva 0x%06x do not match; Isaac's camera kept", ediSite);
        return g_cam_patched = -1;
    }
    unsigned char* cave = (unsigned char*)VirtualAlloc(nullptr, 128, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
    if (!cave) return g_cam_patched = -1;
    // stub = the game's own stores; pushfd; pushad; push <cam reg>; call cam_written; add esp, 4; popad; popfd; ret
    auto stub = [&](unsigned char* at, const unsigned char* orig, size_t n, unsigned char pushReg) -> unsigned char* {
        memcpy(at, orig, n);
        unsigned char* p = at + n;
        unsigned char tail[] = {0x9c, 0x60, pushReg, 0xe8, 0, 0, 0, 0, 0x83, 0xc4, 0x04, 0x61, 0x9d, 0xc3};
        int rel = (int)((unsigned char*)&cam_written - (p + 8));
        memcpy(tail + 4, &rel, 4);
        memcpy(p, tail, sizeof tail);
        return p + sizeof tail;
    };
    unsigned char ediOrig[21];   // the edi site without its "pop edi" (that stays at the site, after the call)
    memcpy(ediOrig, kCamEdi, 15);
    memcpy(ediOrig + 15, kCamEdi + 16, 6);
    unsigned char* stubEsi = cave;
    unsigned char* stubEdi = stub(stubEsi, kCamEsi, sizeof kCamEsi, 0x56);   // push esi
    stub(stubEdi, ediOrig, sizeof ediOrig, 0x57);                              // push edi
    auto put = [&](unsigned site, unsigned char* target, size_t n, bool popEdi) {
        unsigned char buf[22];
        memset(buf, 0x90, sizeof buf);
        buf[0] = 0xe8;
        int r = (int)(target - (base + site + 5));
        memcpy(buf + 1, &r, 4);
        if (popEdi) buf[5] = 0x5f;
        DWORD old;
        VirtualProtect(base + site, n, PAGE_EXECUTE_READWRITE, &old);
        memcpy(base + site, buf, n);
        VirtualProtect(base + site, n, old, &old);
    };
    for (unsigned s : esiSites) put(s, stubEsi, sizeof kCamEsi, false);
    put(ediSite, stubEdi, sizeof kCamEdi, true);
    g_cam_clamp = (CamClamp)(base + 0x267450);
    FlushInstructionCache(GetCurrentProcess(), base, 0x400000);
    nlog("camera patch: the champion's camera can look past him (edge pan)");
    return g_cam_patched = 1;
}

// ------------------------------------------------------------------------------------------------
// Isaac's item banner over the champion
// ------------------------------------------------------------------------------------------------
// We draw after Isaac's whole frame, so the champion and the health bars covered the banner Isaac shows for a picked-up
// item (Ryan, 2026-12-26). The game's HUD draws the banner with one call (at rva 0x2abae7, to 0x2ac110: thiscall on the
// HUD; ui_streak.anm2 at HUD+0xc1d64, the fortune paper at +0xc2238 and their text). That call now comes here: while
// the champion is on screen the banner goes to a texture (renderer.cpp, banner_*), drawn later over the champion.
// Isaac queues sprites and draws them in batches (0x2db930 draws all that are queued), so the queue is emptied before
// and after: the first time to the screen, the second to the texture.
typedef void (__attribute__((thiscall)) *HudBanner)(unsigned char* hud);
typedef void (__cdecl *DrawQueued)();
typedef void (APIENTRY *BlendSep)(GLenum, GLenum, GLenum, GLenum);
static const unsigned kBannerCall = 0x2abae5, kBannerFn = 0x2ac110, kDrawQueued = 0x2db930;
static const unsigned kGraphics = 0x53ddb0;    // the graphics manager: +4 blend mode (4 ints), +0x14 shader, +0x18 target
static const unsigned kBlendSepPtr = 0x533b98;   // the game's pointer to glBlendFuncSeparate
static BlendSep g_game_blend = nullptr;
static bool g_drew_last = false;   // the last frame had the champion in it (hooked_swap)

// Isaac blends for an opaque screen. The texture also needs right alpha: colour as the game asks, alpha as coverage.
static void APIENTRY banner_blend(GLenum src, GLenum dst, GLenum, GLenum) {
    g_game_blend(src, dst, GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
}

static void draw_queued(unsigned char* base) {
    // as the game does before it changes targets: no current shader (so the first batch sets its own), and the blend
    // mode and shader that the code around us had chosen are put back afterwards
    int* state = (int*)(base + kGraphics + 4);
    int keep[5];
    memcpy(keep, state, sizeof keep);
    state[4] = 0;
    ((DrawQueued)(base + kDrawQueued))();
    memcpy(state, keep, sizeof keep);
}

static void __attribute__((thiscall)) hud_banner(unsigned char* hud) {
    unsigned char* base = (unsigned char*)GetModuleHandleA(nullptr);
    HudBanner draw = (HudBanner)(base + kBannerFn);
    // the game's own test (0x40e0): an .anm2 is playing with an animation (+0x34) and its playing flag (+0x23c) set.
    // With neither sprite playing the game draws nothing
    auto playing = [&](unsigned at) { return *(void**)(hud + at + 0x34) && hud[at + 0x23c]; };
    bool shown = playing(0xc1d64) || playing(0xc2238);
    if (!shown || !g_drew_last || *(void**)(base + kGraphics + 0x18)) { draw(hud); return; }
    draw_queued(base);
    if (!banner_begin(g_win_w, g_win_h)) { draw(hud); return; }
    static bool said = false;
    if (!said) { said = true; nlog("item banner: drawn over the champion"); }
    BlendSep* slot = (BlendSep*)(base + kBlendSepPtr);
    g_game_blend = *slot;
    *slot = banner_blend;
    draw(hud);
    draw_queued(base);
    *slot = g_game_blend;
    banner_end();
}

static void apply_banner_patch() {
    static bool done = false;
    if (done) return;
    done = true;
    unsigned char* base = (unsigned char*)GetModuleHandleA(nullptr);
    struct Check { unsigned rva; const char* bytes; unsigned len; };
    const Check checks[] = {
        {kBannerCall, "\x8b\xcf\xe8\x24\x06\x00\x00", 7},                        // mov ecx, edi; call 0x2ac110
        {kBannerFn, "\x55\x8b\xec\x83\xec\x3c\xf3\x0f\x10\x0d", 10},
        {kDrawQueued, "\x53\x8b\xdc\x83\xec\x08\x83\xe4\xf8\x83\xc4\x04\x55", 13},
        {0x2d2893, "\xff\x15", 2},                                               // call [glBlendFuncSeparate]
    };
    bool ok = true;
    for (const Check& c : checks) ok = ok && memcmp(base + c.rva, c.bytes, c.len) == 0;
    ok = ok && *(unsigned*)(base + 0x2d2895) == (unsigned)(uintptr_t)(base + kBlendSepPtr) &&
         *(unsigned*)(base + 0x2d289d) == (unsigned)(uintptr_t)(base + kGraphics);
    if (!ok) { nlog("banner patch: this game version does not match; the champion stays over the item banner"); return; }
    int rel = (int)((unsigned char*)&hud_banner - (base + kBannerCall + 7));
    DWORD old;
    VirtualProtect(base + kBannerCall + 3, 4, PAGE_EXECUTE_READWRITE, &old);
    memcpy(base + kBannerCall + 3, &rel, 4);
    VirtualProtect(base + kBannerCall + 3, 4, old, &old);
    FlushInstructionCache(GetCurrentProcess(), base + kBannerCall, 7);
    nlog("banner patch: Isaac's item banner goes over the champion");
}

// camlook(x, y): the camera centres world point x, y (kept inside the room); camlook() gives it back to Isaac
static int l_camlook(lua_State* L) {
    if (apply_camera_patch() != 1) { lua_pushboolean(L, 0); return 1; }
    if (lua_gettop(L) >= 2) {
        g_look[0] = (float)luaL_checknumber(L, 1);
        g_look[1] = (float)luaL_checknumber(L, 2);
        g_look_on = true;
    } else {
        g_look_on = false;
    }
    lua_pushboolean(L, 1);
    return 1;
}

// hudroom(on): draw rooms higher, clear of the League HUD (room_lift)
static int l_hudroom(lua_State* L) {
    bool on = lua_toboolean(L, 1) != 0;
    g_hud_room = on && apply_camera_patch() == 1;
    lua_pushboolean(L, g_hud_room);
    return 1;
}

// mouseedge() -> dx, dy: -1 / 0 / 1 when the cursor is against the game window's left / right (top / bottom) edge,
// as in League's edge pan (the cursor is held inside the window while playing)
static int l_mouseedge(lua_State* L) {
    int dx = 0, dy = 0;
    HWND wnd = GetForegroundWindow();
    DWORD pid = 0;
    if (wnd) GetWindowThreadProcessId(wnd, &pid);
    if (wnd && pid == GetCurrentProcessId() && !IsIconic(wnd)) {
        POINT c;
        RECT rc;
        GetCursorPos(&c);
        ScreenToClient(wnd, &c);
        GetClientRect(wnd, &rc);
        const int m = 3;
        if (c.x <= rc.left + m) dx = -1; else if (c.x >= rc.right - 1 - m) dx = 1;
        if (c.y <= rc.top + m) dy = -1; else if (c.y >= rc.bottom - 1 - m) dy = 1;
    }
    lua_pushnumber(L, dx);
    lua_pushnumber(L, dy);
    return 2;
}

static int g_select_patched = 0;   // 0 not tried, 1 patched, -1 refused (bytes did not match)

static int apply_select_patches() {
    if (g_select_patched) return g_select_patched;
    unsigned char* base = (unsigned char*)GetModuleHandleA(nullptr);
    for (const SelectPatch& p : kSelectPatches) {
        for (unsigned i = 0; i < p.len; i++) {
            if (p.mask[i] == '?') continue;
            if (base[p.rva + i] != (unsigned char)p.old_bytes[i]) {
                nlog("select patch: bytes at rva 0x%06x do not match this game version; vanilla wheel kept", p.rva);
                return g_select_patched = -1;
            }
        }
    }
    for (const SelectPatch& p : kSelectPatches) {
        DWORD old;
        VirtualProtect(base + p.rva, p.len, PAGE_EXECUTE_READWRITE, &old);
        memcpy(base + p.rva, p.new_bytes, p.len);
        VirtualProtect(base + p.rva, p.len, old, &old);
    }
    FlushInstructionCache(GetCurrentProcess(), base, 0x400000);
    nlog("select patch: character wheel now shows modded characters only (%u sites)",
         (unsigned)(sizeof kSelectPatches / sizeof kSelectPatches[0]));
    apply_scroll_patch(base);
    apply_wheel_turn_patch(base);
    return g_select_patched = 1;
}

// IsaacLeagueNative.hideVanillaCharacters() -> true when the wheel was patched
static int l_hide_vanilla(lua_State* L) {
    lua_pushboolean(L, apply_select_patches() == 1);
    return 1;
}

static void register_native(lua_State* L) {
    lua_createtable(L, 0, 4);
    lua_pushcclosure(L, l_draw, 0);    lua_setfield(L, -2, "draw");
    lua_pushcclosure(L, l_draw_extra, 0); lua_setfield(L, -2, "drawExtra");
    lua_pushcclosure(L, l_log, 0);     lua_setfield(L, -2, "log");
    lua_pushcclosure(L, l_model, 0);   lua_setfield(L, -2, "model");
    lua_pushcclosure(L, l_camera, 0);  lua_setfield(L, -2, "camera");
    lua_pushcclosure(L, l_camlook, 0); lua_setfield(L, -2, "camlook");
    lua_pushcclosure(L, l_hudroom, 0); lua_setfield(L, -2, "hudroom");
    lua_pushcclosure(L, l_mouseedge, 0); lua_setfield(L, -2, "mouseedge");
    lua_pushcclosure(L, l_version, 0); lua_setfield(L, -2, "version");
    lua_pushcclosure(L, l_status, 0);  lua_setfield(L, -2, "status");
    lua_pushcclosure(L, l_ready, 0);   lua_setfield(L, -2, "ready");
    lua_pushcclosure(L, l_hide_vanilla, 0); lua_setfield(L, -2, "hideVanillaCharacters");
    lua_pushcclosure(L, l_include, 0); lua_setfield(L, -2, "include");
    lua_pushcclosure(L, l_listdir, 0); lua_setfield(L, -2, "listdir");
    overlay_register(L);
    vfx_register(L);
    audio_register(L);
    lua_setglobal(L, "IsaacLeagueNative");
    nlog("registered IsaacLeagueNative in lua_State %p", (void*)L);
}

// ------------------------------------------------------------------------------------------------
// SwapBuffers hook (import table patch on isaac-ng.exe)
// ------------------------------------------------------------------------------------------------
typedef BOOL (WINAPI* SwapBuffers_t)(HDC);
static SwapBuffers_t g_real_swap = nullptr;

static BOOL WINAPI hooked_swap(HDC dc) {
    g_frames++;
    {   // the window's size, for room_lift
        HWND wnd = WindowFromDC(dc);
        RECT rc;
        if (wnd && GetClientRect(wnd, &rc) && rc.right > 0 && rc.bottom > 0) { g_win_w = rc.right; g_win_h = rc.bottom; }
    }
    {   // League keeps the mouse inside the game window while you play: clip it to the client area while the champion
        // is being drawn (not in menus, while paused, or once you tab out), so screen-edge moves don't leave the window
        static int idle = 0;
        static bool clipped = false;
        static RECT last = {0, 0, 0, 0};
        HWND wnd = WindowFromDC(dc);
        idle = g_has_req ? 0 : idle + 1;
        bool want = wnd && idle < 10 && GetForegroundWindow() == wnd && !IsIconic(wnd);
        if (want) {
            RECT rc;
            POINT tl = {0, 0}, br;
            GetClientRect(wnd, &rc);
            br.x = rc.right; br.y = rc.bottom;
            ClientToScreen(wnd, &tl); ClientToScreen(wnd, &br);
            RECT clip = {tl.x, tl.y, br.x, br.y};
            RECT cur;
            // re-apply when it moved or something else (a dialog, Windows itself) dropped the clip
            if (!clipped || memcmp(&clip, &last, sizeof clip) != 0 || !GetClipCursor(&cur) || memcmp(&cur, &clip, sizeof clip) != 0) {
                ClipCursor(&clip);
                last = clip;
                clipped = true;
            }
        } else if (clipped) {
            ClipCursor(nullptr);
            clipped = false;
        }
    }
    if (g_has_req) {
        HWND wnd = WindowFromDC(dc);
        RECT rc = {0, 0, 0, 0};
        if (wnd) GetClientRect(wnd, &rc);
        POINT cur;
        if (wnd && GetCursorPos(&cur) && ScreenToClient(wnd, &cur)) {
            g_req.mouse_px_x = (float)cur.x;
            g_req.mouse_px_y = (float)cur.y;
        } else {
            g_req.has_mouse = false;
        }
        renderer_draw(g_req, rc.right - rc.left, rc.bottom - rc.top, g_dir, dc);
        g_drew_last = true;
        g_has_req = false;   // Lua must ask again every frame; stops drawing when the mod stops (or pauses)
    } else {
        g_drew_last = false;
    }
    banner_composite();   // one the champion's frame didn't take (it stopped being drawn this frame)
    // League cursor replaces the system one only while the overlay draws it (not in menus or while paused)
    static bool cursor_hidden = false;
    bool want_hidden = overlay_wants_cursor();
    if (want_hidden != cursor_hidden) {
        if (want_hidden) { while (ShowCursor(FALSE) >= 0) {} } else { while (ShowCursor(TRUE) < 0) {} }
        cursor_hidden = want_hidden;
    }
    overlay_clear();
    renderer_end_frame();
    return g_real_swap(dc);
}

static bool patch_iat(HMODULE mod, const char* dll, const char* func, void* hook, void** orig) {
    auto base = (BYTE*)mod;
    auto dos = (IMAGE_DOS_HEADER*)base;
    auto nt = (IMAGE_NT_HEADERS*)(base + dos->e_lfanew);
    auto dir = nt->OptionalHeader.DataDirectory[IMAGE_DIRECTORY_ENTRY_IMPORT];
    auto imp = (IMAGE_IMPORT_DESCRIPTOR*)(base + dir.VirtualAddress);
    for (; imp->Name; imp++) {
        if (_stricmp((char*)(base + imp->Name), dll) != 0) continue;
        auto names = (IMAGE_THUNK_DATA*)(base + imp->OriginalFirstThunk);
        auto addrs = (IMAGE_THUNK_DATA*)(base + imp->FirstThunk);
        for (; names->u1.AddressOfData; names++, addrs++) {
            if (IMAGE_SNAP_BY_ORDINAL(names->u1.Ordinal)) continue;
            auto ibn = (IMAGE_IMPORT_BY_NAME*)(base + names->u1.AddressOfData);
            if (strcmp((char*)ibn->Name, func) != 0) continue;
            DWORD old;
            VirtualProtect(&addrs->u1.Function, sizeof(void*), PAGE_READWRITE, &old);
            *orig = (void*)addrs->u1.Function;
            addrs->u1.Function = (DWORD_PTR)hook;
            VirtualProtect(&addrs->u1.Function, sizeof(void*), old, &old);
            return true;
        }
    }
    return false;
}

static void install_hooks() {
    static bool done = false;
    if (done) return;
    done = true;
    bool ok = patch_iat(GetModuleHandleA(nullptr), "GDI32.dll", "SwapBuffers", (void*)hooked_swap,
                        (void**)&g_real_swap);
    nlog("SwapBuffers hook %s", ok ? "installed" : "FAILED (not found in isaac-ng.exe imports)");
}

// Research aid: the exe on disk is SteamStub-encrypted, so once per install write the game's decrypted image (as
// mapped in memory) next to the DLL. Used to learn how the character select screen draws modded characters.
static void dump_game_image() {
    std::string path = std::string(g_dir) + "isaac-ng.image.bin";
    if (GetFileAttributesA(path.c_str()) != INVALID_FILE_ATTRIBUTES) return;
    unsigned char* base = (unsigned char*)GetModuleHandleA(nullptr);
    IMAGE_DOS_HEADER* dos = (IMAGE_DOS_HEADER*)base;
    IMAGE_NT_HEADERS* nt = (IMAGE_NT_HEADERS*)(base + dos->e_lfanew);
    size_t size = nt->OptionalHeader.SizeOfImage;
    FILE* f = fopen(path.c_str(), "wb");
    if (!f) return;
    static unsigned char zero[4096];
    for (size_t off = 0; off < size; off += 4096) {
        MEMORY_BASIC_INFORMATION mi;
        bool ok = VirtualQuery(base + off, &mi, sizeof mi) && mi.State == MEM_COMMIT &&
                  !(mi.Protect & (PAGE_NOACCESS | PAGE_GUARD));
        fwrite(ok ? base + off : zero, 1, 4096, f);
    }
    fclose(f);
    nlog("wrote game image (%u bytes at %p) to %s", (unsigned)size, (void*)base, path.c_str());
}

// ------------------------------------------------------------------------------------------------
// Overridden Lua exports
// ------------------------------------------------------------------------------------------------
// ------------------------------------------------------------------------------------------------
// .anm2 files with more than 64 animations
// ------------------------------------------------------------------------------------------------
// AB+'s .anm2 parser (isaac-ng.exe RVA 0xa5b0) reads animations into a table of 64 on its own stack and indexes it
// with no bounds check, so the select screen's CharacterMenu/CharacterPortraits/Death Screen files (one animation per
// character) crashed the game at startup past 64 characters. This moves that table to a bigger one below the
// function's frame: the frame grows by kAnimMax * 0x13c bytes (AB+'s stack is 1 MB; this frame becomes ~180 KB),
// the five places that address the table get the new offset, and the three that build or destroy its entries
// (a fixed count of 64 in "eh vector constructor/destructor iterator" calls) go through small stubs with the new count.
// Every site is checked first and nothing changes unless all match. Must run before mods load (luaL_newstate).
static const int kAnimMax = 256;
static int g_anim_patched = 0;

static int apply_anim_table_patch_at(unsigned char* base) {
    const int oldDisp = -0x77d8;
    const unsigned oldFrame = 0x17920, extra = kAnimMax * 0x13c;
    const int newDisp = -(int)(0x10 + oldFrame + extra);   // the new frame's lowest bytes, under every old local
    struct Check { unsigned rva; const char* bytes; unsigned len; };
    const Check checks[] = {
        {0xa5c2, "\xb8\x20\x79\x01\x00\xe8", 6},                                     // mov eax, 0x17920; call __chkstk
        {0xb264, "\x68", 1}, {0xb269, "\x68", 1}, {0xb26e, "\x6a\x40\x89\x78\x20\x8d\x85", 7},
        {0xb279, "\x68\x3c\x01\x00\x00\x50\xe8", 7},                                 // constructor: 64 x 0x13c
        {0xb69a, "\x8d\xb5", 2},                                                     // lea esi, table
        {0xdf74, "\x8d\x9d", 2},                                                     // lea ebx, table
        {0xe026, "\x8d\x85", 2}, {0xe02c, "\x68", 1}, {0xe031, "\x6a\x40\x68\x3c\x01\x00\x00\x50\xe8", 9},
        {0x386a42, "\x68", 1}, {0x386a47, "\x6a\x40\x68\x3c\x01\x00\x00\x8d\x85", 9}, {0x386a54, "\x50\xe8", 2},
        {0x386a5a, "\xc3", 1},                                                       // unwind funclet: destructor
    };
    for (const Check& c : checks)
        if (memcmp(base + c.rva, c.bytes, c.len) != 0) {
            nlog("anm2 patch: bytes at rva 0x%06x do not match this game version; 64-animation limit kept", c.rva);
            return g_anim_patched = -1;
        }
    for (unsigned rva : {0xb275u, 0xb69cu, 0xdf76u, 0xe028u, 0x386a50u})
        if (*(int*)(base + rva) != oldDisp) {
            nlog("anm2 patch: table offset at rva 0x%06x does not match; 64-animation limit kept", rva);
            return g_anim_patched = -1;
        }
    auto target = [&](unsigned callRva) { return base + callRva + 5 + *(int*)(base + callRva + 1); };
    unsigned char* ctor = target(0xb27f);
    unsigned char* dtor = target(0xe039);
    unsigned char* dtor2 = target(0x386a55);
    unsigned p5620 = *(unsigned*)(base + 0xb265), p55c0 = *(unsigned*)(base + 0xb26a);   // relocated already
    unsigned char* cave = (unsigned char*)VirtualAlloc(nullptr, 4096, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
    if (!cave) return g_anim_patched = -1;
    unsigned char* w = cave;
    auto b1 = [&](unsigned char v) { *w++ = v; };
    auto d4 = [&](unsigned v) { memcpy(w, &v, 4); w += 4; };
    auto rel = [&](unsigned char op, unsigned char* to) { b1(op); d4((unsigned)(to - (w + 4))); };
    auto leaEax = [&]() { b1(0x8d); b1(0x85); d4((unsigned)newDisp); };
    // stub A (constructor, from rva 0xb264 to 0xb284)
    unsigned char* stubA = w;
    b1(0x68); d4(p5620); b1(0x68); d4(p55c0); b1(0x68); d4(kAnimMax);
    b1(0x89); b1(0x78); b1(0x20);                                   // mov [eax+0x20], edi
    leaEax(); b1(0x68); d4(0x13c); b1(0x50); rel(0xe8, ctor); rel(0xe9, base + 0xb284);
    // stub B (destructor, from rva 0xe026 to 0xe03e)
    unsigned char* stubB = w;
    leaEax(); b1(0x68); d4(p5620); b1(0x68); d4(kAnimMax); b1(0x68); d4(0x13c); b1(0x50);
    rel(0xe8, dtor); rel(0xe9, base + 0xe03e);
    // stub C (the unwind funclet at rva 0x386a42, which ends in ret)
    unsigned char* stubC = w;
    b1(0x68); d4(p5620); b1(0x68); d4(kAnimMax); b1(0x68); d4(0x13c); leaEax(); b1(0x50); rel(0xe8, dtor2); b1(0xc3);
    auto write = [&](unsigned rva, const void* src, unsigned len) {
        DWORD old;
        VirtualProtect(base + rva, len, PAGE_EXECUTE_READWRITE, &old);
        memcpy(base + rva, src, len);
        VirtualProtect(base + rva, len, old, &old);
    };
    auto jmpTo = [&](unsigned rva, unsigned char* to, unsigned len) {
        unsigned char buf[32];
        memset(buf, 0x90, sizeof buf);
        buf[0] = 0xe9;
        unsigned r = (unsigned)(to - (base + rva + 5));
        memcpy(buf + 1, &r, 4);
        write(rva, buf, len);
    };
    unsigned frame = oldFrame + extra;
    write(0xa5c3, &frame, 4);
    for (unsigned rva : {0xb69cu, 0xdf76u}) write(rva, &newDisp, 4);
    jmpTo(0xb264, stubA, 0x20);
    jmpTo(0xe026, stubB, 0x18);
    jmpTo(0x386a42, stubC, 0x19);
    FlushInstructionCache(GetCurrentProcess(), nullptr, 0);
    nlog("anm2 patch: .anm2 files can hold %d animations (was 64)", kAnimMax);
    return g_anim_patched = 1;
}

static int apply_anim_table_patch() {
    if (g_anim_patched) return g_anim_patched;
    return apply_anim_table_patch_at((unsigned char*)GetModuleHandleA(nullptr));
}

extern "C" __declspec(dllexport) lua_State* luaL_newstate(void) {
    lua_State* L = real_luaL_newstate();
    nlog("luaL_newstate -> %p", (void*)L);
    dump_game_image();
    apply_anim_table_patch();
    apply_banner_patch();
    install_hooks();
    // Isaac opens its libs one by one with luaL_requiref (luaL_openlibs only with --luadebug), so register here:
    // the base lib later adds its functions to this same global table without replacing it.
    if (L) register_native(L);
    return L;
}

extern "C" __declspec(dllexport) void luaL_openlibs(lua_State* L) {
    real_luaL_openlibs(L);
    nlog("luaL_openlibs(%p)", (void*)L);
    install_hooks();
    register_native(L);   // again, harmless: replaces the table with an identical one
}

BOOL WINAPI DllMain(HINSTANCE inst, DWORD reason, LPVOID) {
    if (reason == DLL_PROCESS_ATTACH) {
        DisableThreadLibraryCalls(inst);
        open_log(inst);
    } else if (reason == DLL_PROCESS_DETACH) {
        nlog("unloading after %d frames", g_frames);
        ClipCursor(nullptr);   // never leave the mouse trapped behind us
        if (g_log) fclose(g_log);
    }
    return TRUE;
}
