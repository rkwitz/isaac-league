#pragma once

struct DrawRequest {
    float x = 0, y = 0;     // Isaac screen points
    float yaw = 0;          // radians, 0 = facing camera, +pi/2 = facing right
    char anim[48] = {0};
    float time = 0;         // seconds
    float scale = 1;
    bool show_hidden = false;   // draw submeshes the champion normally hides (Aatrox's wings during R)
    bool loop = true;           // false: hold the last frame instead of wrapping
};

void nlog(const char* fmt, ...);
void renderer_draw(const DrawRequest& req, int win_w, int win_h, const char* dll_dir);
const char* renderer_status();
