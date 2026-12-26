#pragma once
#include <windows.h>

struct DrawRequest {
    float x = 0, y = 0;     // Isaac screen points
    float yaw = 0;          // radians, 0 = facing camera, +pi/2 = facing right
    char anim[48] = {0};
    float time = 0;         // seconds
    float scale = 1;
    bool show_hidden = false;   // draw submeshes the champion normally hides (Aatrox's wings during R)
    bool loop = true;           // false: hold the last frame instead of wrapping
    bool snap = false;          // true: no cross-fade from the previous animation
    bool dying = false;         // the death animation: hide the submeshes League hides then (Aatrox's banner)
    bool ghost = false;         // true: see-through (Pyke's camouflage, as his own player sees it)
    bool hidden = false;        // true: not drawn (still posed, effects still follow its bones): before he spawns in
    float blend = 0.1f;         // cross-fade seconds when the animation changes
    // Calibration: the mouse in Isaac screen points (from Lua) and in window pixels (GetCursorPos). Isaac's
    // points-to-pixels scale and letterbox offset depend on the window and options, so we measure them.
    bool has_mouse = false;
    float mouse_pt_x = 0, mouse_pt_y = 0, mouse_px_x = 0, mouse_px_y = 0;
};

void nlog(const char* fmt, ...);
void set_screen_points(float w, float h);   // Isaac's screen size in points, from Lua (first mapping guess)
void renderer_draw(const DrawRequest& req, int win_w, int win_h, const char* dll_dir, HDC dc);
const char* renderer_status();
bool renderer_ready();   // the champion's model and effects are loaded (they load on the first drawn frame)
void renderer_set_champion(const char* name);   // "aatrox", "pyke": which <champ>.l3d / <champ>_hud.pak to draw
void renderer_set_pitch(float deg);          // camera elevation in degrees for the model (< 0: the model file's)
// Extra models this frame (pets, clones, props): <model>.l3d posed by req, with its own animation blend per id
void renderer_add_extra(const char* model, int id, const DrawRequest& req);
// Isaac's item banner, kept out of Isaac's frame and put on top of the champion (hooked in proxy.cpp)
bool banner_begin(int win_w, int win_h);     // Isaac's next draws go to the banner's texture; false: nothing changed
void banner_end();                           // and back to the screen
void banner_composite();                     // put it on the screen, if one is waiting (once)
void renderer_end_frame();   // SwapBuffers: the extra-model list empties (Lua asks again every frame)
