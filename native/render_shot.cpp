// Offline look at a champion and his League effects, drawn by the game's own renderer.cpp + vfx.cpp into a hidden
// 1920x1080 window (Isaac's 480x270 points at 4 px a point), saved as a PPM. Run from anywhere: the model and paks
// are read from the installed mod (Documents\My Games\...\isaac-league\resources\gfx\generated).
//   render_shot.exe <champ> <out.ppm> <anim> <seconds> [effect joint targetJoint|-]...
//     effect joint target: an effect riding the model (vfxlink), as mod/idle_fx.lua lists them
//   env RS_SCALE (draw scale, 1.375 as in game), RS_Y (feet, Isaac points), RS_FX="key dx dy height": a world effect
//   from his feet to a point dx, dy points away (a beam: Xerath_Q_beam 180 0 100), VFX_SOLO=<emitter>: draw only it
#include <windows.h>
#include <GL/gl.h>
#include <cstdio>
#include <cstdarg>
#include <cstring>
#include <cmath>
#include <vector>
#include <string>
#include <cstdlib>
#include "renderer.h"
#include "overlay.h"
#include "vfx.h"
typedef double lua_Number;
typedef int (*lua_CFunction)(lua_State*);
extern "C" {
void lua_pushcclosure(lua_State*, lua_CFunction, int) {}
void lua_setfield(lua_State*, int, const char*) {}
void lua_pushnumber(lua_State*, lua_Number) {}
lua_Number luaL_checknumber(lua_State*, int) { return 0; }
lua_Number luaL_optnumber(lua_State*, int, lua_Number d) { return d; }
const char* luaL_checklstring(lua_State*, int, size_t*) { return ""; }
const char* luaL_optlstring(lua_State*, int, const char* d, size_t*) { return d; }
int lua_gettop(lua_State*) { return 0; }
}
void nlog(const char* fmt, ...) { va_list a; va_start(a, fmt); vfprintf(stderr, fmt, a); va_end(a); fputc('\n', stderr); }
void overlay_ground(int, int) {}
void overlay_screen(int, int, HDC) {}
void overlay_load(const char*) {}

int main(int argc, char** argv) {
    if (argc < 5) { fprintf(stderr, "usage\n"); return 1; }
    const int W = 1920, H = 1080;
    WNDCLASSA wc = {}; wc.lpfnWndProc = DefWindowProcA; wc.hInstance = GetModuleHandle(0); wc.lpszClassName = "rshot";
    wc.style = CS_OWNDC; RegisterClassA(&wc);
    HWND hw = CreateWindowA("rshot", "rshot", WS_POPUP, 0, 0, W, H, 0, 0, wc.hInstance, 0);
    HDC dc = GetDC(hw);
    PIXELFORMATDESCRIPTOR pfd = {sizeof pfd, 1, PFD_DRAW_TO_WINDOW | PFD_SUPPORT_OPENGL | PFD_DOUBLEBUFFER, PFD_TYPE_RGBA, 32};
    pfd.cDepthBits = 24; pfd.cStencilBits = 8; pfd.cAlphaBits = 8;
    SetPixelFormat(dc, ChoosePixelFormat(dc, &pfd), &pfd);
    HGLRC rc = wglCreateContext(dc); wglMakeCurrent(dc, rc);
    set_screen_points(480, 270);
    renderer_set_champion(argv[1]);
    char dir[MAX_PATH]; GetCurrentDirectoryA(MAX_PATH, dir); strcat(dir, "\\");
    DrawRequest req; req.x = 240; req.y = 150; req.yaw = 0; req.scale = getenv("RS_SCALE") ? (float)atof(getenv("RS_SCALE")) : 1.375f; if (getenv("RS_Y")) req.y = (float)atof(getenv("RS_Y")); req.time = 0;
    strncpy(req.anim, argv[3], sizeof req.anim - 1);
    float secs = (float)atof(argv[4]);
    int frames = (int)(secs * 60);
    int spawnAt = getenv("RS_AT") ? atoi(getenv("RS_AT")) : 0;
    bool linked = false;
    std::vector<unsigned char> px(W * H * 3);
    for (int f = 0; f <= frames; f++) {
        glViewport(0, 0, W, H);
        glClearColor(0.24f, 0.20f, 0.17f, 1); glClear(GL_COLOR_BUFFER_BIT);
        req.time = f / 60.0f;
        renderer_draw(req, W, H, dir, dc);
        if (!linked) {
            linked = true;
            for (int i = 5; i + 2 < argc; i += 3) vfx_link(argv[i], req.scale, argv[i + 1], argv[i + 2]);
            if (const char* fx = getenv("RS_FX")) {   // "key dx dy height": a world effect from his feet to a target
                char key[128]; float dx = 0, dy = 0, hgt = 0;
                sscanf(fx, "%127s %f %f %f", key, &dx, &dy, &hgt);
                vfx_spawn(key, req.x, req.y, atan2f(dx, dy), 1.0f, getenv("RS_FLAGS") ? atoi(getenv("RS_FLAGS")) : 0, hgt, "", req.x + dx, req.y + dy, hgt);
            }
        }
        if (f == frames) { glFinish(); glReadBuffer(GL_BACK); glReadPixels(0, 0, W, H, GL_RGB, GL_UNSIGNED_BYTE, px.data()); }
        SwapBuffers(dc);
        renderer_end_frame();
        Sleep(16);
    }
    fprintf(stderr, "%s\n", renderer_status());
    FILE* o = fopen(argv[2], "wb"); fprintf(o, "P6 %d %d 255\n", W, H);
    for (int y = H - 1; y >= 0; y--) fwrite(&px[y * W * 3], 1, W * 3, o);
    fclose(o);
    return 0;
}
