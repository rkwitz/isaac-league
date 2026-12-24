#pragma once
// League particle systems (the champion's own VfxSystemDefinitionData, exported by scripts/export_vfx.py into
// <champ>_vfx.pak), simulated and drawn with the client's rules. Platform-neutral apart from the GL entry points,
// which the host hands over through vfx_set_proc_loader, so it can also run in an offscreen test harness.
#include <cstddef>
#include <cstdint>
#include <vector>

struct lua_State;

// What the host knows about the champion model this frame (renderer.cpp fills it).
struct VfxModelFrame {
    bool valid = false;
    float x_pt = 0, y_pt = 0;    // feet on the Isaac screen, in points
    float yaw = 0;               // Lua's yaw: 0 faces the camera, +pi/2 faces screen right
    float scale = 1;             // the model's draw scale (main.lua modelScale)
    float skin_scale = 1;        // skinMeshProperties.skinScale (the l3d's units_to_points / LU / 0.65)
    float pitch_rad = 0;         // camera elevation
    const char* anim = "";       // animation name and time (seconds) the model is drawn at
    float anim_time = 0, anim_len = 0;
    bool anim_loop = true;
    int joints = 0;
    const float* pose = nullptr;         // joints * 3x4 skinning matrices (pose * inverse bind), League units
    // the skinned mesh in model space (League units, before skinScale), for attached-mesh emitters
    size_t verts = 0;
    const float* skin_pos = nullptr;     // verts * 3
    const float* uv = nullptr;           // verts * 2
    const unsigned short* idx = nullptr;
    struct Sub { unsigned start, count; bool visible; };
    std::vector<Sub> subs;               // in .skn order (the pak names their hashes)
};

typedef void* (*VfxProcLoader)(const char* name);
void vfx_set_proc_loader(VfxProcLoader fn);
void vfx_set_log(void (*fn)(const char*));
void vfx_set_mapping(float ax, float bx, float ay, float by);    // Isaac points -> window pixels

bool vfx_load(const char* path);            // <champ>_vfx.pak (no GL needed)
void vfx_register(lua_State* L);            // adds the vfx* functions to the table on top of the stack

// Lua-side API, also callable from C (the harness)
int vfx_spawn(const char* key, float x_pt, float y_pt, float yaw, float scale, int flags, float height,
              const char* bone, float tx_pt, float ty_pt, float target_height);
int vfx_link(const char* key, float scale, const char* bone, const char* target);   // joint to joint, riding the model
void vfx_set_height(int id, float height);
void vfx_move(int id, float x_pt, float y_pt, float yaw, bool has_target, float tx_pt, float ty_pt);
void vfx_stop(int id);
void vfx_kill(int id);
void vfx_clear();
// VFX_MISSILE: the system is a League missile's (a spell's mMissileEffectKey, or named _mis): League turns those so
// their local +Y points along the flight and +Z down, not +Z forward and +Y up like other effects
enum { VFX_FOLLOW_MODEL = 1, VFX_ON_GROUND = 2, VFX_MISSILE = 4 };

void vfx_frame(const VfxModelFrame& mf, double dt);   // simulate one frame (animation events fire here)
void vfx_draw(bool ground, int w, int h);              // into the bound framebuffer (the model's MSAA target)
void vfx_draw_distortion(int w, int h);                // on the final back buffer, after compositing
int vfx_live();                                        // live systems (diagnostics)
int vfx_particles(int* drawable);                      // live particles; *drawable: those with a texture or mesh
