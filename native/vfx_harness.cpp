// Offline check of League effects (scripts/vfx_visible.py): loads a champion's <champ>_vfx.pak, plays each effect key
// given on stdin (one per line) for 3 s with no model and no GL, and prints how many particles it had at its peak and
// how many of those have a texture or mesh to draw. An effect that peaks at 0 drawable particles is invisible in game.
//   vfx_harness.exe <champ>_vfx.pak < keys.txt   ->   key<TAB>systems<TAB>particles<TAB>drawable
#include "vfx.h"
#include <cmath>
#include <cstdio>
#include <cstring>
#include <string>

typedef double lua_Number;
typedef int (*lua_CFunction)(lua_State*);
extern "C" {   // vfx.cpp's Lua bindings, unused here
void lua_pushcclosure(lua_State*, lua_CFunction, int) {}
void lua_setfield(lua_State*, int, const char*) {}
void lua_pushnumber(lua_State*, lua_Number) {}
lua_Number luaL_checknumber(lua_State*, int) { return 0; }
lua_Number luaL_optnumber(lua_State*, int, lua_Number d) { return d; }
const char* luaL_checklstring(lua_State*, int, size_t*) { return ""; }
const char* luaL_optlstring(lua_State*, int, const char* d, size_t*) { return d; }
int lua_gettop(lua_State*) { return 0; }
}

int main(int argc, char** argv) {
    if (argc < 2 || !vfx_load(argv[1])) { fprintf(stderr, "can't load %s\n", argc > 1 ? argv[1] : "(no pak)"); return 1; }
    VfxModelFrame mf;
    char line[512];
    while (fgets(line, sizeof line, stdin)) {
        std::string key(line);
        while (!key.empty() && (key.back() == '\n' || key.back() == '\r' || key.back() == ' ')) key.pop_back();
        if (key.empty()) continue;
        vfx_clear();
        vfx_spawn(key.c_str(), 200, 200, 0, 1, 0, 0, "", NAN, 0, 0);
        int peakSys = 0, peakAll = 0, peakDraw = 0;
        for (int f = 0; f < 180; f++) {
            vfx_frame(mf, 1.0 / 60);
            int d = 0, n = vfx_particles(&d);
            if (n > peakAll) peakAll = n;
            if (d > peakDraw) peakDraw = d;
            if (vfx_live() > peakSys) peakSys = vfx_live();
        }
        printf("%s\t%d\t%d\t%d\n", key.c_str(), peakSys, peakAll, peakDraw);
        fflush(stdout);
    }
    return 0;
}
