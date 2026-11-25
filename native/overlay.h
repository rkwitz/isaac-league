#pragma once
// League overlay: ground indicators (under the model), the HUD and cursor (over everything).
// Lua queues commands each frame through IsaacLeagueNative.*; they are drawn and cleared at the next SwapBuffers.
#include <windows.h>

struct lua_State;
void overlay_register(lua_State* L);                 // adds ground/marker/hud/slot/cursor to the table on the stack
void overlay_ground(int w, int h);                   // inside the model's framebuffer, before the model
void overlay_screen(int w, int h, HDC dc);           // on the game's back buffer, after compositing
void overlay_clear();                                // drop this frame's commands
bool overlay_wants_cursor();                         // true while the HUD is drawing the League cursor
void overlay_load(const char* path);                 // <champ>_hud.pak

// points -> pixels, from renderer.cpp's measured mapping
void map_point(float x, float y, float& px, float& py);
float map_scale();
// pixels: where the HUD's top edge is in a window this size (renderer.cpp shrinks Isaac's picture above it)
float hud_top(int w, int h);
