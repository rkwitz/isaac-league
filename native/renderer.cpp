// OpenGL renderer for League models inside Isaac's frame.
//
// Called from the SwapBuffers hook, after Isaac has drawn everything. Skins the model on the CPU from baked
// joint matrices (written by scripts/export_model.py), draws it into an 8x MSAA framebuffer with its League
// textures, resolves that, and composites it over Isaac's image with premultiplied alpha.
// All GL state we touch is saved and restored so Isaac's renderer never notices.

#include <windows.h>
#include <shlobj.h>
#include <GL/gl.h>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>
#include <algorithm>
#include <map>

#include "renderer.h"
#include "overlay.h"
#include "vfx.h"

// ------------------------------------------------------------------------------------------------
// GL entry points beyond 1.1
// ------------------------------------------------------------------------------------------------
#define GL_FRAMEBUFFER 0x8D40
#define GL_READ_FRAMEBUFFER 0x8CA8
#define GL_DRAW_FRAMEBUFFER 0x8CA9
#define GL_RENDERBUFFER 0x8D41
#define GL_COLOR_ATTACHMENT0 0x8CE0
#define GL_DEPTH_ATTACHMENT 0x8D00
#define GL_FRAMEBUFFER_COMPLETE 0x8CD5
#define GL_DRAW_FRAMEBUFFER_BINDING 0x8CA6
#define GL_READ_FRAMEBUFFER_BINDING 0x8CAA
#define GL_RENDERBUFFER_BINDING 0x8CA7
#define GL_CURRENT_PROGRAM 0x8B8D
#define GL_VERTEX_ARRAY_BINDING 0x85B5
#define GL_ARRAY_BUFFER 0x8892
#define GL_ELEMENT_ARRAY_BUFFER 0x8893
#define GL_ARRAY_BUFFER_BINDING 0x8894
#define GL_ACTIVE_TEXTURE 0x84E0
#define GL_TEXTURE0 0x84C0
#define GL_SAMPLER_BINDING 0x8919
#define GL_DEPTH_COMPONENT24 0x81A6
#define GL_DEPTH24_STENCIL8 0x88F0
#define GL_DEPTH_STENCIL_ATTACHMENT 0x821A
#define GL_GENERATE_MIPMAP 0x8191
#define GL_CLAMP_TO_EDGE 0x812F
#define GL_MAX_SAMPLES 0x8D57
#define GL_CONTEXT_PROFILE_MASK 0x9126
#define GL_RGBA8 0x8058

typedef void (APIENTRY* PFNGENFB)(GLsizei, GLuint*);
typedef void (APIENTRY* PFNBINDFB)(GLenum, GLuint);
typedef void (APIENTRY* PFNFBRB)(GLenum, GLenum, GLenum, GLuint);
typedef void (APIENTRY* PFNFBTEX)(GLenum, GLenum, GLenum, GLuint, GLint);
typedef void (APIENTRY* PFNRBSTORAGEMS)(GLenum, GLsizei, GLenum, GLsizei, GLsizei);
typedef GLenum (APIENTRY* PFNCHECKFB)(GLenum);
typedef void (APIENTRY* PFNBLITFB)(GLint, GLint, GLint, GLint, GLint, GLint, GLint, GLint, GLbitfield, GLenum);
typedef void (APIENTRY* PFNDELFB)(GLsizei, const GLuint*);
typedef void (APIENTRY* PFNUSEPROGRAM)(GLuint);
typedef void (APIENTRY* PFNBINDVAO)(GLuint);
typedef void (APIENTRY* PFNBINDBUFFER)(GLenum, GLuint);
typedef void (APIENTRY* PFNACTIVETEX)(GLenum);
typedef void (APIENTRY* PFNBINDSAMPLER)(GLuint, GLuint);

static PFNGENFB glGenFramebuffers_, glGenRenderbuffers_;
static PFNBINDFB glBindFramebuffer_, glBindRenderbuffer_;
static PFNFBRB glFramebufferRenderbuffer_;
static PFNFBTEX glFramebufferTexture2D_;
static PFNRBSTORAGEMS glRenderbufferStorageMultisample_;
static PFNCHECKFB glCheckFramebufferStatus_;
static PFNBLITFB glBlitFramebuffer_;
static PFNDELFB glDeleteFramebuffers_, glDeleteRenderbuffers_;
static PFNUSEPROGRAM glUseProgram_;
static PFNBINDVAO glBindVertexArray_;
static PFNBINDBUFFER glBindBuffer_;
static PFNACTIVETEX glActiveTexture_;
static PFNBINDSAMPLER glBindSampler_;

#ifndef GL_TEXTURE1
#define GL_TEXTURE1 0x84C1
#endif

template <class T> static bool load(T& fn, const char* name) {
    fn = (T)wglGetProcAddress(name);
    return fn != nullptr;
}

// ------------------------------------------------------------------------------------------------
// Model file (.l3d, written by scripts/export_model.py)
// ------------------------------------------------------------------------------------------------
struct Vtx { float p[3], n[3], uv[2]; unsigned char j[4]; float w[4]; };
// base_tex: the opaque cut-out body texture (-1: none, e.g. Aatrox's banner). fx_tex/fx_scroll_tex: the League
// material's glow or see-through layer and its scrolling detail (see scripts/export_model.py MATERIALS).
struct Submesh {
    unsigned start = 0, count = 0;
    int base_tex = -1, fx_tex = -1, fx_scroll_tex = -1;
    unsigned char hidden = 0, casts_shadow = 1, fx_blend = 0;   // fx_blend: 0 none, 1 alpha, 2 additive
    float scroll_u = 0, scroll_v = 0, pulse_rate = 0, pulse_max = 0;
};
struct Anim { std::string name; unsigned frames; float fps; std::vector<float> mats; };   // frames*joints*12
struct Model {
    std::vector<Vtx> v;
    std::vector<unsigned short> idx;
    std::vector<Submesh> sub;
    std::vector<GLuint> tex;
    std::vector<Anim> anims;
    unsigned joints = 0;
    float selfillum = 0.7f, pitch_deg = 30.0f, units_to_points = 0.13f;
};

static Model g_model;
static float g_pitch_override = -1;   // degrees; < 0: the model file's (Lua: IsaacLeagueNative.camera(pitch))
void renderer_set_pitch(float deg) { g_pitch_override = deg; }
// a model's last drawn pose / the pose being faded from (see pose_for), per drawn model
struct PoseState { std::vector<float> pose, from; std::string anim; double t0 = -1; };
static PoseState g_ps;   // the champion's
static bool g_loaded = false, g_load_failed = false, g_gl_ok = false;
static char g_status[256] = "native: idle";

template <class T> static bool rd(FILE* f, T& out) { return fread(&out, sizeof(T), 1, f) == 1; }

static bool load_model(Model& M, const std::string& path) {
    FILE* f = fopen(path.c_str(), "rb");
    if (!f) { nlog("model not found: %s", path.c_str()); return false; }
    char magic[4];
    unsigned ver, nv, ni, nj, ns, nt, na;
    bool ok = fread(magic, 1, 4, f) == 4 && memcmp(magic, "IL3D", 4) == 0 && rd(f, ver) && (ver == 1 || ver == 2);
    ok = ok && rd(f, nv) && rd(f, ni) && rd(f, nj) && rd(f, ns) && rd(f, nt) && rd(f, na);
    ok = ok && rd(f, M.selfillum) && rd(f, M.pitch_deg) && rd(f, M.units_to_points);
    if (!ok) { nlog("bad model header: %s", path.c_str()); fclose(f); return false; }
    M.joints = nj;
    M.v.resize(nv);
    M.idx.resize(ni);
    ok = fread(M.v.data(), sizeof(Vtx), nv, f) == nv && fread(M.idx.data(), 2, ni, f) == ni;
    M.sub.resize(ns);
    for (auto& s : M.sub) {
        if (ver == 1) {   // older export: one cut-out texture per submesh
            unsigned tex = 0;
            ok = ok && rd(f, s.start) && rd(f, s.count) && rd(f, tex) && rd(f, s.hidden);
            s.base_tex = (int)tex;
        } else {
            ok = ok && rd(f, s.start) && rd(f, s.count) && rd(f, s.base_tex) && rd(f, s.fx_tex) &&
                 rd(f, s.fx_scroll_tex) && rd(f, s.hidden) && rd(f, s.casts_shadow) && rd(f, s.fx_blend) &&
                 rd(f, s.scroll_u) && rd(f, s.scroll_v) && rd(f, s.pulse_rate) && rd(f, s.pulse_max);
        }
        // the exporter's reader drops zero-area triangles but keeps League's counts: Kassadin, Aurora, Syndra, Rakan
        // and Zac end a few indices past the buffer, and drawing those crashed about half the time
        s.start = std::min(s.start, ni);
        s.count = std::min(s.count, ni - s.start);
    }
    for (unsigned i = 0; ok && i < nt; i++) {
        unsigned w, h;
        ok = rd(f, w) && rd(f, h);
        std::vector<unsigned char> px((size_t)w * h * 4);
        ok = ok && fread(px.data(), 1, px.size(), f) == px.size();
        GLuint t;
        glGenTextures(1, &t);
        glBindTexture(GL_TEXTURE_2D, t);
        glTexParameteri(GL_TEXTURE_2D, GL_GENERATE_MIPMAP, GL_TRUE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR_MIPMAP_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_REPEAT);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_REPEAT);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, px.data());
        M.tex.push_back(t);
    }
    for (unsigned i = 0; ok && i < na; i++) {
        Anim a;
        char name[32];
        ok = fread(name, 1, 32, f) == 32 && rd(f, a.frames) && rd(f, a.fps);
        name[31] = 0;
        a.name = name;
        a.mats.resize((size_t)a.frames * nj * 12);
        ok = ok && fread(a.mats.data(), 4, a.mats.size(), f) == a.mats.size();
        M.anims.push_back(std::move(a));
    }
    fclose(f);
    nlog("model %s: %s, %u verts, %u tris, %u joints, %u textures, %u anims", path.c_str(), ok ? "ok" : "TRUNCATED",
         nv, ni / 3, nj, nt, na);
    for (auto& a : M.anims) nlog("  anim %s: %u frames @ %.1f fps", a.name.c_str(), a.frames, a.fps);
    return ok;
}

static std::string model_path(const char* dll_dir, const char* champ) {
    std::string file = std::string(champ) + ".l3d";
    char docs[MAX_PATH];
    if (SUCCEEDED(SHGetFolderPathA(nullptr, CSIDL_PERSONAL, nullptr, 0, docs))) {
        std::string p = std::string(docs) +
                        "\\My Games\\Binding of Isaac Afterbirth+ Mods\\isaac-league\\resources\\gfx\\generated\\" + file;
        if (GetFileAttributesA(p.c_str()) != INVALID_FILE_ATTRIBUTES) return p;
    }
    return std::string(dll_dir) + file;
}

// Which champion's model and HUD to use (Lua: IsaacLeagueNative.model("pyke")); switching reloads both.
static std::string g_champ = "aatrox", g_loaded_champ;
void renderer_set_champion(const char* name) { if (name && *name) g_champ = name; }

static void unload_model() {
    for (GLuint t : g_model.tex) glDeleteTextures(1, &t);
    g_model = Model();
    g_loaded = g_load_failed = false;
    g_ps = PoseState();
}

// ------------------------------------------------------------------------------------------------
// GL setup: MSAA target + resolve target, recreated when the window size changes
// ------------------------------------------------------------------------------------------------
static GLuint g_ms_fb = 0, g_ms_color = 0, g_ms_depth = 0, g_res_fb = 0, g_res_tex = 0;
static int g_fb_w = 0, g_fb_h = 0, g_samples = 8;

static bool init_gl() {
    bool ok = load(glGenFramebuffers_, "glGenFramebuffers") && load(glGenRenderbuffers_, "glGenRenderbuffers") &&
              load(glBindFramebuffer_, "glBindFramebuffer") && load(glBindRenderbuffer_, "glBindRenderbuffer") &&
              load(glFramebufferRenderbuffer_, "glFramebufferRenderbuffer") &&
              load(glFramebufferTexture2D_, "glFramebufferTexture2D") &&
              load(glRenderbufferStorageMultisample_, "glRenderbufferStorageMultisample") &&
              load(glCheckFramebufferStatus_, "glCheckFramebufferStatus") &&
              load(glBlitFramebuffer_, "glBlitFramebuffer") && load(glDeleteFramebuffers_, "glDeleteFramebuffers") &&
              load(glDeleteRenderbuffers_, "glDeleteRenderbuffers") && load(glUseProgram_, "glUseProgram") &&
              load(glBindBuffer_, "glBindBuffer") && load(glActiveTexture_, "glActiveTexture");
    load(glBindVertexArray_, "glBindVertexArray");   // optional
    load(glBindSampler_, "glBindSampler");           // optional
    GLint profile = 0, maxs = 0;
    glGetIntegerv(GL_CONTEXT_PROFILE_MASK, &profile);
    glGetIntegerv(GL_MAX_SAMPLES, &maxs);
    glGetError();
    g_samples = std::min(8, std::max(1, (int)maxs));
    nlog("GL %s | %s | profile mask %d | max samples %d | entry points %s", (const char*)glGetString(GL_VERSION),
         (const char*)glGetString(GL_RENDERER), profile, maxs, ok ? "ok" : "MISSING");
    return ok;
}

static bool ensure_targets(int w, int h) {
    if (w == g_fb_w && h == g_fb_h && g_ms_fb) return true;
    if (g_ms_fb) {
        glDeleteFramebuffers_(1, &g_ms_fb); glDeleteFramebuffers_(1, &g_res_fb);
        glDeleteRenderbuffers_(1, &g_ms_color); glDeleteRenderbuffers_(1, &g_ms_depth);
        glDeleteTextures(1, &g_res_tex);
    }
    g_fb_w = w; g_fb_h = h;
    glGenFramebuffers_(1, &g_ms_fb);
    glBindFramebuffer_(GL_FRAMEBUFFER, g_ms_fb);
    glGenRenderbuffers_(1, &g_ms_color);
    glBindRenderbuffer_(GL_RENDERBUFFER, g_ms_color);
    glRenderbufferStorageMultisample_(GL_RENDERBUFFER, g_samples, GL_RGBA8, w, h);
    glFramebufferRenderbuffer_(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_RENDERBUFFER, g_ms_color);
    glGenRenderbuffers_(1, &g_ms_depth);
    glBindRenderbuffer_(GL_RENDERBUFFER, g_ms_depth);
    // depth and stencil: League's particle stencil masks (Aatrox's W zone) need the stencil bits
    glRenderbufferStorageMultisample_(GL_RENDERBUFFER, g_samples, GL_DEPTH24_STENCIL8, w, h);
    glFramebufferRenderbuffer_(GL_FRAMEBUFFER, GL_DEPTH_STENCIL_ATTACHMENT, GL_RENDERBUFFER, g_ms_depth);
    GLenum s1 = glCheckFramebufferStatus_(GL_FRAMEBUFFER);
    glGenTextures(1, &g_res_tex);
    glBindTexture(GL_TEXTURE_2D, g_res_tex);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);
    glGenFramebuffers_(1, &g_res_fb);
    glBindFramebuffer_(GL_FRAMEBUFFER, g_res_fb);
    glFramebufferTexture2D_(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, g_res_tex, 0);
    GLenum s2 = glCheckFramebufferStatus_(GL_FRAMEBUFFER);
    nlog("render targets %dx%d, %dx MSAA: %s / %s", w, h, g_samples, s1 == GL_FRAMEBUFFER_COMPLETE ? "ok" : "INCOMPLETE",
         s2 == GL_FRAMEBUFFER_COMPLETE ? "ok" : "INCOMPLETE");
    return s1 == GL_FRAMEBUFFER_COMPLETE && s2 == GL_FRAMEBUFFER_COMPLETE;
}

// ------------------------------------------------------------------------------------------------
// Isaac's item banner (the streak with an item's name, a floor's name, a fortune), drawn over the champion
// ------------------------------------------------------------------------------------------------
// Isaac draws it in the middle of its frame, long before we draw. proxy.cpp hooks that one draw and wraps it in
// banner_begin / banner_end, which send it to a texture of its own instead of the screen. banner_composite puts it on
// the screen: from overlay_screen, over the champion and the unit bars but under the League HUD.
static GLuint g_ban_fb = 0, g_ban_tex = 0, g_ban_depth = 0;
static int g_ban_w = 0, g_ban_h = 0;
static bool g_ban_ok = false, g_ban_pending = false;
static GLint g_ban_prev_fb = 0;
static GLboolean g_ban_scissor = GL_FALSE;

static bool ensure_banner(int w, int h) {
    if (w == g_ban_w && h == g_ban_h && g_ban_fb) return g_ban_ok;
    if (g_ban_fb) {
        glDeleteFramebuffers_(1, &g_ban_fb); glDeleteRenderbuffers_(1, &g_ban_depth);
        glDeleteTextures(1, &g_ban_tex);
    }
    g_ban_w = w; g_ban_h = h;
    GLint tex = 0, rb = 0, fb = 0;
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &tex);
    glGetIntegerv(GL_RENDERBUFFER_BINDING, &rb);
    glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &fb);
    glGenTextures(1, &g_ban_tex);
    glBindTexture(GL_TEXTURE_2D, g_ban_tex);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);
    glGenRenderbuffers_(1, &g_ban_depth);   // Isaac depth-tests its sprites
    glBindRenderbuffer_(GL_RENDERBUFFER, g_ban_depth);
    glRenderbufferStorageMultisample_(GL_RENDERBUFFER, 0, GL_DEPTH24_STENCIL8, w, h);
    glGenFramebuffers_(1, &g_ban_fb);
    glBindFramebuffer_(GL_DRAW_FRAMEBUFFER, g_ban_fb);
    glFramebufferTexture2D_(GL_DRAW_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, g_ban_tex, 0);
    glFramebufferRenderbuffer_(GL_DRAW_FRAMEBUFFER, GL_DEPTH_STENCIL_ATTACHMENT, GL_RENDERBUFFER, g_ban_depth);
    g_ban_ok = glCheckFramebufferStatus_(GL_DRAW_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE;
    glBindFramebuffer_(GL_DRAW_FRAMEBUFFER, fb);
    glBindRenderbuffer_(GL_RENDERBUFFER, rb);
    glBindTexture(GL_TEXTURE_2D, tex);
    nlog("item banner target %dx%d: %s", w, h, g_ban_ok ? "ok" : "INCOMPLETE");
    return g_ban_ok;
}

bool banner_begin(int w, int h) {
    if (!g_gl_ok || w <= 0 || h <= 0) return false;
    glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &g_ban_prev_fb);
    if (g_ban_prev_fb != 0) {   // Isaac is drawing into a picture of its own, not the screen: leave it alone
        static bool said = false;
        if (!said) { said = true; nlog("item banner: Isaac draws it into framebuffer %d; left as it is", g_ban_prev_fb); }
        return false;
    }
    if (!ensure_banner(w, h)) return false;
    glBindFramebuffer_(GL_DRAW_FRAMEBUFFER, g_ban_fb);
    g_ban_scissor = glIsEnabled(GL_SCISSOR_TEST);
    glDisable(GL_SCISSOR_TEST);
    GLfloat cc[4];
    glGetFloatv(GL_COLOR_CLEAR_VALUE, cc);
    glClearColor(0, 0, 0, 0);
    glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);   // depth to Isaac's own clear value
    glClearColor(cc[0], cc[1], cc[2], cc[3]);
    return true;
}

void banner_end() {
    glBindFramebuffer_(GL_DRAW_FRAMEBUFFER, g_ban_prev_fb);
    if (g_ban_scissor) glEnable(GL_SCISSOR_TEST);
    g_ban_pending = true;
}

void banner_composite() {
    if (!g_ban_pending) return;
    g_ban_pending = false;
    GLint prog = 0, atex = 0, sampler = 0, vp[4];
    glGetIntegerv(GL_CURRENT_PROGRAM, &prog);
    glGetIntegerv(GL_ACTIVE_TEXTURE, &atex);
    glGetIntegerv(GL_VIEWPORT, vp);
    glActiveTexture_(GL_TEXTURE0);
    if (glBindSampler_) { glGetIntegerv(GL_SAMPLER_BINDING, &sampler); glBindSampler_(0, 0); }
    glPushAttrib(GL_ALL_ATTRIB_BITS);
    // the matrices by hand: renderer_draw has pushed them already, and some drivers' stacks are only two deep
    GLfloat mt[16], mp[16], mm[16];
    glGetFloatv(GL_TEXTURE_MATRIX, mt); glGetFloatv(GL_PROJECTION_MATRIX, mp); glGetFloatv(GL_MODELVIEW_MATRIX, mm);
    glMatrixMode(GL_TEXTURE); glLoadIdentity();
    glMatrixMode(GL_PROJECTION); glLoadIdentity(); glOrtho(0, 1, 0, 1, -1, 1);
    glMatrixMode(GL_MODELVIEW); glLoadIdentity();
    glUseProgram_(0);
    glViewport(0, 0, g_ban_w, g_ban_h);
    glDisable(GL_DEPTH_TEST); glDisable(GL_ALPHA_TEST); glDisable(GL_SCISSOR_TEST); glDisable(GL_CULL_FACE);
    glEnable(GL_TEXTURE_2D);
    glBindTexture(GL_TEXTURE_2D, g_ban_tex);
    glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_REPLACE);
    glEnable(GL_BLEND);
    glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);   // premultiplied: see banner_blend in proxy.cpp
    glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_FALSE);
    glBegin(GL_QUADS);
    glTexCoord2f(0, 0); glVertex2f(0, 0);
    glTexCoord2f(1, 0); glVertex2f(1, 0);
    glTexCoord2f(1, 1); glVertex2f(1, 1);
    glTexCoord2f(0, 1); glVertex2f(0, 1);
    glEnd();
    glMatrixMode(GL_MODELVIEW); glLoadMatrixf(mm);
    glMatrixMode(GL_PROJECTION); glLoadMatrixf(mp);
    glMatrixMode(GL_TEXTURE); glLoadMatrixf(mt);
    glPopAttrib();
    if (glBindSampler_) glBindSampler_(0, sampler);
    glActiveTexture_(atex);
    glUseProgram_(prog);
    glViewport(vp[0], vp[1], vp[2], vp[3]);
}

// ------------------------------------------------------------------------------------------------
// Isaac screen points -> window pixels, fitted from (mouse in points, mouse in pixels) pairs
// ------------------------------------------------------------------------------------------------
struct AxisFit {
    double n = 0, sx = 0, sxx = 0, sy = 0, sxy = 0;
    void add(double x, double y) {
        const double keep = 0.998;   // forget slowly, so a changed window size takes over
        n = n * keep + 1; sx = sx * keep + x; sxx = sxx * keep + x * x; sy = sy * keep + y; sxy = sxy * keep + x * y;
    }
    bool fit(double& a, double& b) const {
        if (n < 10) return false;
        double mx = sx / n, my = sy / n, var = sxx / n - mx * mx;
        if (var < 20.0 * 20.0) return false;   // the mouse hasn't moved far enough on this axis yet
        double ca = (sxy / n - mx * my) / var;
        if (ca < 0.5 || ca > 12) return false;
        a = ca; b = my - ca * mx;
        return true;
    }
    bool offset_for(double a, double& b) const {
        if (n < 10) return false;
        b = sy / n - a * sx / n;
        return true;
    }
};
static AxisFit g_fx, g_fy;
static int g_cal_w = 0, g_cal_h = 0, g_cal_frames = 0;
struct Mapping { float ax, bx, ay, by; bool fitted; };
static Mapping g_map = {1, 0, 1, 0, false};
static float g_screen_w = 0, g_screen_h = 0;
void set_screen_points(float w, float h) { if (w > 50 && h > 50) { g_screen_w = w; g_screen_h = h; } }

static void update_mapping(const DrawRequest& r, int w, int h) {
    if (w != g_cal_w || h != g_cal_h) { g_fx = AxisFit(); g_fy = AxisFit(); g_cal_w = w; g_cal_h = h; }
    if (r.has_mouse && r.mouse_px_x >= 0 && r.mouse_px_y >= 0 && r.mouse_px_x < w && r.mouse_px_y < h) {
        g_fx.add(r.mouse_pt_x, r.mouse_px_x);
        g_fy.add(r.mouse_pt_y, r.mouse_px_y);
    }
    double ax, bx, ay, by;
    bool okx = g_fx.fit(ax, bx), oky = g_fy.fit(ay, by);
    if (okx && !oky) { ay = ax; oky = g_fy.offset_for(ay, by); }
    if (oky && !okx) { ax = ay; okx = g_fx.offset_for(ax, bx); }
    if (okx && oky) {
        g_map = {(float)ax, (float)bx, (float)ay, (float)by, true};
    } else if (!g_map.fitted) {
        // until the mouse has moved: Isaac scales its screen (in points) to the window, so px = pt * window/screen
        float sx = g_screen_w > 0 ? w / g_screen_w : h / 270.0f, sy = g_screen_h > 0 ? h / g_screen_h : sx;
        g_map = {sx, 0, sy, 0, false};
    }
    if (++g_cal_frames % 600 == 1)
        nlog("mapping %s: px = %.3f*pt + %.1f, %.3f*pt + %.1f (window %dx%d, %.0f samples)",
             g_map.fitted ? "fitted" : "guess", g_map.ax, g_map.bx, g_map.ay, g_map.by, w, h, g_fx.n);
}

// ------------------------------------------------------------------------------------------------
// Skinning + drawing
// ------------------------------------------------------------------------------------------------
static std::vector<float> g_pos, g_col, g_uv, g_shadow;

static const Anim* find_anim_in(const Model& M, const char* name) {
    for (auto& a : M.anims) if (a.name == name) return &a;
    return M.anims.empty() ? nullptr : &M.anims[0];
}
static const Anim* find_anim(const char* name) { return find_anim_in(g_model, name); }

// Pose for this draw: the baked frames are interpolated (smooth at any frame rate), and a change of animation
// cross-fades from the last drawn pose like League's animation graph (TimeBlendData, 0.1 s for Aatrox's
// locomotion). Flag 4 (r.snap) skips the fade.
typedef void (APIENTRY* PFNGLBLENDSEP_)(GLenum, GLenum, GLenum, GLenum);
static double now_s() {
    static LARGE_INTEGER f = {};
    if (!f.QuadPart) QueryPerformanceFrequency(&f);
    LARGE_INTEGER c; QueryPerformanceCounter(&c);
    return (double)c.QuadPart / (double)f.QuadPart;
}
static const float* pose_for(const Model& M, PoseState& S, const DrawRequest& r, const Anim* a) {
    const size_t n = (size_t)M.joints * 12;
    float ft = std::max(0.0f, r.time * a->fps);
    unsigned i0 = (unsigned)ft, i1;
    float u = ft - (float)i0;
    if (r.loop) { i0 %= a->frames; i1 = (i0 + 1) % a->frames; }
    else if (i0 >= a->frames - 1) { i0 = i1 = a->frames - 1; u = 0; }
    else i1 = i0 + 1;
    const float* A = &a->mats[(size_t)i0 * n];
    const float* B = &a->mats[(size_t)i1 * n];
    std::vector<float> cur(n);
    for (size_t k = 0; k < n; k++) cur[k] = A[k] + (B[k] - A[k]) * u;
    double t = now_s();
    if (S.anim != a->name) {
        if (!S.anim.empty() && S.pose.size() == n && !r.snap) { S.from = S.pose; S.t0 = t; }
        else S.t0 = -1;
        S.anim = a->name;
    }
    if (S.t0 >= 0) {
        float w = (float)((t - S.t0) / r.blend);
        if (w >= 1 || S.from.size() != n) S.t0 = -1;
        else for (size_t k = 0; k < n; k++) cur[k] = S.from[k] + (cur[k] - S.from[k]) * w;
    }
    S.pose.swap(cur);
    return S.pose.data();
}

// The skinned mesh in model space (League units, League's own left-handed axes), for this frame's pose. The
// particle system reads it too (effects that ride the body), so it is computed once, before either draws.
static std::vector<float> g_skin_p, g_skin_n;
static void skin_into(const Model& Mo, const float* M, std::vector<float>& P, std::vector<float>& N) {
    size_t nv = Mo.v.size();
    P.assign(nv * 3, 0); N.assign(nv * 3, 0);
    for (size_t i = 0; i < nv; i++) {
        const Vtx& v = Mo.v[i];
        float* p = &P[i * 3]; float* n = &N[i * 3];
        for (int k4 = 0; k4 < 4; k4++) {
            float wgt = v.w[k4];
            if (wgt <= 0) continue;
            const float* m = M + v.j[k4] * 12;
            for (int r3 = 0; r3 < 3; r3++) {
                p[r3] += wgt * (m[r3 * 4] * v.p[0] + m[r3 * 4 + 1] * v.p[1] + m[r3 * 4 + 2] * v.p[2] + m[r3 * 4 + 3]);
                n[r3] += wgt * (m[r3 * 4] * v.n[0] + m[r3 * 4 + 1] * v.n[1] + m[r3 * 4 + 2] * v.n[2]);
            }
        }
    }
}

static void skin_model(const float* M) { skin_into(g_model, M, g_skin_p, g_skin_n); }

static void draw_model_of(const Model& M_, const std::vector<float>& skp, const std::vector<float>& skn,
                          const DrawRequest& r, int w, int h) {
    if (skp.size() != M_.v.size() * 3) return;

    float px_per_point = g_map.ay;
    float k = M_.units_to_points * px_per_point * r.scale;
    float ox = r.x * g_map.ax + g_map.bx, oy = r.y * g_map.ay + g_map.by;
    float cy = cosf(r.yaw), sy = sinf(r.yaw);
    float pitch = (g_pitch_override >= 0 ? g_pitch_override : M_.pitch_deg) * 3.14159265f / 180.0f;
    float cp = cosf(pitch), sp = sinf(pitch);
    // League's character shadow: the model flattened onto the ground along the light, falling down and to the right
    const float shx = 0.45f, shz = 0.35f;
    float lx = -0.4f, ly = 0.7f, lz = 0.6f, ll = sqrtf(lx * lx + ly * ly + lz * lz);
    lx /= ll; ly /= ll; lz /= ll;

    size_t nv = M_.v.size();
    g_pos.resize(nv * 3); g_col.resize(nv * 4); g_uv.resize(nv * 2); g_shadow.resize(nv * 3);
    for (size_t i = 0; i < nv; i++) {
        const Vtx& v = M_.v[i];
        // League's data is left-handed: mirror X so the champion is drawn as League draws him (weapon hand, part
        // layout), not as his mirror image. Triangle winding flips too, which is harmless with culling off.
        const float* sp3 = &skp[i * 3]; const float* sn3 = &skn[i * 3];
        float p[3] = {-sp3[0], sp3[1], sp3[2]}, n[3] = {-sn3[0], sn3[1], sn3[2]};
        // yaw around Y, then pitch around X (same camera as render_champion.py)
        float x1 = cy * p[0] + sy * p[2], z1 = -sy * p[0] + cy * p[2], y1 = p[1];
        float y2 = cp * y1 - sp * z1, z2 = sp * y1 + cp * z1;
        float nx1 = cy * n[0] + sy * n[2], nz1 = -sy * n[0] + cy * n[2], ny1 = n[1];
        float ny2 = cp * ny1 - sp * nz1, nz2 = sp * ny1 + cp * nz1;
        float nl = sqrtf(nx1 * nx1 + ny2 * ny2 + nz2 * nz2) + 1e-6f;
        float lam = std::max(0.0f, (nx1 * lx + ny2 * ly + nz2 * lz) / nl);
        float rim = powf(1.0f - std::max(0.0f, nz2 / nl), 3.0f) * 0.25f;
        float shade = M_.selfillum + (1 - M_.selfillum) * lam + rim;
        g_pos[i * 3] = ox + x1 * k;
        g_pos[i * 3 + 1] = oy - y2 * k;
        g_pos[i * 3 + 2] = z2 * k;
        float gx = x1 + y1 * shx, gz = z1 + y1 * shz;   // ground point (y = 0) under this vertex along the light
        g_shadow[i * 3] = ox + gx * k;
        g_shadow[i * 3 + 1] = oy + sp * gz * k;
        g_shadow[i * 3 + 2] = 99000.0f;                 // one depth for the whole shadow: overlaps don't darken twice
        if (r.ghost) {   // camouflage: dim, blue-grey, see-through
            g_col[i * 4] = shade * 0.55f; g_col[i * 4 + 1] = shade * 0.7f; g_col[i * 4 + 2] = shade * 0.8f;
            g_col[i * 4 + 3] = 0.38f;
        } else {
            g_col[i * 4] = g_col[i * 4 + 1] = g_col[i * 4 + 2] = shade;
            g_col[i * 4 + 3] = 1;
        }
        g_uv[i * 2] = v.uv[0];
        g_uv[i * 2 + 1] = v.uv[1];
    }

    glMatrixMode(GL_PROJECTION); glLoadIdentity();
    glOrtho(0, w, h, 0, -100000, 100000);
    glMatrixMode(GL_MODELVIEW); glLoadIdentity();
    glMatrixMode(GL_TEXTURE); glLoadIdentity();
    // glOrtho maps larger z (nearer the camera) to smaller depth, so the usual LESS test keeps the nearest.
    glEnable(GL_DEPTH_TEST); glDepthFunc(GL_LESS); glDepthMask(GL_TRUE);
    glClearDepth(1.0);
    glDisable(GL_BLEND); glDisable(GL_CULL_FACE); glDisable(GL_LIGHTING); glDisable(GL_SCISSOR_TEST);
    glEnable(GL_ALPHA_TEST); glAlphaFunc(GL_GREATER, 0.5f);
    static PFNGLBLENDSEP_ blendSep = (PFNGLBLENDSEP_)wglGetProcAddress("glBlendFuncSeparate");
    if (r.ghost && blendSep) {
        // texture alpha is a 0/1 cut-out times the vertex alpha: keep the cut-out, blend premultiplied
        glAlphaFunc(GL_GREATER, 0.1f);
        glEnable(GL_BLEND);
        blendSep(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA, GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
    }
    glEnable(GL_TEXTURE_2D);
    glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_MODULATE);
    glEnableClientState(GL_VERTEX_ARRAY); glEnableClientState(GL_COLOR_ARRAY); glEnableClientState(GL_TEXTURE_COORD_ARRAY);
    glDisableClientState(GL_NORMAL_ARRAY);
    glTexCoordPointer(2, GL_FLOAT, 0, g_uv.data());
    auto visible = [&](const Submesh& s) { return !((s.hidden & 1) && !r.show_hidden) && !((s.hidden & 2) && r.dying); };
    auto texture = [&](int t) { return t >= 0 && (size_t)t < M_.tex.size(); };

    // ---- shadow (not while see-through): black at 35%, one depth so overlapping parts darken once
    if (!r.ghost && blendSep) {
        glVertexPointer(3, GL_FLOAT, 0, g_shadow.data());
        glDisableClientState(GL_COLOR_ARRAY);
        glColor4f(0, 0, 0, 0.35f);
        glEnable(GL_BLEND);
        blendSep(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA, GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
        glAlphaFunc(GL_GREATER, 0.1f);
        for (auto& s : M_.sub) {
            if (!visible(s) || !s.casts_shadow || !texture(s.base_tex)) continue;
            glBindTexture(GL_TEXTURE_2D, M_.tex[s.base_tex]);
            glDrawElements(GL_TRIANGLES, s.count, GL_UNSIGNED_SHORT, M_.idx.data() + s.start);
        }
        glClear(GL_DEPTH_BUFFER_BIT);
        glDisable(GL_BLEND);
        glAlphaFunc(GL_GREATER, r.ghost ? 0.1f : 0.5f);
        glEnableClientState(GL_COLOR_ARRAY);
    }

    // ---- body: opaque cut-out textures
    glVertexPointer(3, GL_FLOAT, 0, g_pos.data());
    glColorPointer(4, GL_FLOAT, 0, g_col.data());
    if (r.ghost && blendSep) {
        glEnable(GL_BLEND);
        blendSep(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA, GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
    }
    for (auto& s : M_.sub) {
        if (!visible(s) || !texture(s.base_tex)) continue;
        glBindTexture(GL_TEXTURE_2D, M_.tex[s.base_tex]);
        glDrawElements(GL_TRIANGLES, s.count, GL_UNSIGNED_SHORT, M_.idx.data() + s.start);
    }

    // ---- League material layers: glow (additive) and see-through flames (alpha), each times a scrolling detail
    static PFNACTIVETEX clientActive = (PFNACTIVETEX)wglGetProcAddress("glClientActiveTexture");
    if (!r.ghost && blendSep && clientActive) {
        double now = GetTickCount64() / 1000.0;
        glDisableClientState(GL_COLOR_ARRAY);
        glDisable(GL_ALPHA_TEST);
        glDepthMask(GL_FALSE);
        glDepthFunc(GL_LEQUAL);
        glEnable(GL_BLEND);
        for (auto& s : M_.sub) {
            if (!visible(s) || !s.fx_blend || !texture(s.fx_tex)) continue;
            float pulse = 1.0f;
            if (s.pulse_rate > 0) pulse = 1 - s.pulse_max + s.pulse_max * (0.5f + 0.5f * (float)sin(now * s.pulse_rate));
            if (s.fx_blend == 2) blendSep(GL_ONE, GL_ONE, GL_ZERO, GL_ONE);   // add light, keep coverage
            else blendSep(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA, GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
            glColor4f(pulse, pulse, pulse, 1);
            glActiveTexture_(GL_TEXTURE0);
            glBindTexture(GL_TEXTURE_2D, M_.tex[s.fx_tex]);
            bool detail = texture(s.fx_scroll_tex);
            if (detail) {
                glActiveTexture_(GL_TEXTURE1);
                glEnable(GL_TEXTURE_2D);
                glBindTexture(GL_TEXTURE_2D, M_.tex[s.fx_scroll_tex]);
                glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_MODULATE);
                glMatrixMode(GL_TEXTURE); glLoadIdentity();
                glTranslatef((float)fmod(now * s.scroll_u, 1.0), (float)fmod(now * s.scroll_v, 1.0), 0);
                clientActive(GL_TEXTURE1);
                glEnableClientState(GL_TEXTURE_COORD_ARRAY);
                glTexCoordPointer(2, GL_FLOAT, 0, g_uv.data());
            }
            glDrawElements(GL_TRIANGLES, s.count, GL_UNSIGNED_SHORT, M_.idx.data() + s.start);
            if (detail) {
                glDisableClientState(GL_TEXTURE_COORD_ARRAY);
                clientActive(GL_TEXTURE0);
                glLoadIdentity();
                glDisable(GL_TEXTURE_2D);
                glActiveTexture_(GL_TEXTURE0);
            }
        }
        glDepthMask(GL_TRUE);
        glDepthFunc(GL_LESS);
        glDisable(GL_BLEND);
        glEnableClientState(GL_COLOR_ARRAY);
    }
}

static void draw_model(const DrawRequest& r, int w, int h) { draw_model_of(g_model, g_skin_p, g_skin_n, r, w, h); }

static void draw_marker(const DrawRequest& r, int w, int h) {
    float x = r.x * g_map.ax + g_map.bx, y = r.y * g_map.ay + g_map.by;
    glMatrixMode(GL_PROJECTION); glLoadIdentity(); glOrtho(0, w, h, 0, -1, 1);
    glMatrixMode(GL_MODELVIEW); glLoadIdentity();
    glDisable(GL_DEPTH_TEST); glDisable(GL_TEXTURE_2D); glDisable(GL_ALPHA_TEST);
    glColor4f(1, 0.1f, 0.1f, 1);
    glLineWidth(3);
    glBegin(GL_LINES);
    glVertex2f(x - 20, y); glVertex2f(x + 20, y);
    glVertex2f(x, y - 20); glVertex2f(x, y + 20);
    glEnd();
}

// ------------------------------------------------------------------------------------------------
// Extra models (pets, clones, props: Annie's Tibbers): other .l3d files drawn like the champion, each with its own
// pose. Lua asks for them every frame (IsaacLeagueNative.drawExtra); the list empties at every SwapBuffers.
// ------------------------------------------------------------------------------------------------
struct ExtraReq { std::string model; int id; DrawRequest req; };
static std::vector<ExtraReq> g_xreqs;
static std::map<std::string, Model*> g_xmodels;   // nullptr: the file failed to load
static std::map<int, PoseState> g_xpose;
static std::vector<float> g_xp, g_xn;
void renderer_add_extra(const char* model, int id, const DrawRequest& req) {
    if (model && *model && g_xreqs.size() < 32) g_xreqs.push_back({model, id, req});
}
void renderer_end_frame() { g_xreqs.clear(); }
static void unload_extras() {
    for (auto& kv : g_xmodels) {
        if (!kv.second) continue;
        for (GLuint t : kv.second->tex) glDeleteTextures(1, &t);
        delete kv.second;
    }
    g_xmodels.clear();
    g_xpose.clear();
}
static const Model* extra_model(const std::string& name, const char* dll_dir) {
    auto it = g_xmodels.find(name);
    if (it != g_xmodels.end()) return it->second;
    Model* m = new Model();
    if (!load_model(*m, model_path(dll_dir, name.c_str()))) { delete m; m = nullptr; }
    g_xmodels[name] = m;
    return m;
}
static void draw_extra(const ExtraReq& x, int w, int h, const char* dll_dir) {
    const Model* m = extra_model(x.model, dll_dir);
    if (!m) { draw_marker(x.req, w, h); return; }
    const Anim* a = find_anim_in(*m, x.req.anim);
    if (!a || a->frames == 0) return;
    skin_into(*m, pose_for(*m, g_xpose[x.id], x.req, a), g_xp, g_xn);
    draw_model_of(*m, g_xp, g_xn, x.req, w, h);
}

void map_point(float x, float y, float& px, float& py) { px = x * g_map.ax + g_map.bx; py = y * g_map.ay + g_map.by; }
float map_scale() { return g_map.ay; }
void renderer_draw(const DrawRequest& req, int w, int h, const char* dll_dir, HDC dc) {
    if (w <= 0 || h <= 0) return;
    static bool tried_gl = false;
    if (!tried_gl) { tried_gl = true; g_gl_ok = init_gl(); }
    if (!g_gl_ok) { snprintf(g_status, sizeof g_status, "native: GL entry points missing"); return; }

    // ---- save Isaac's GL state
    GLint prog = 0, vao = 0, abuf = 0, dfb = 0, rfb = 0, rb = 0, atex = 0, sampler = 0, vp[4];
    glGetIntegerv(GL_CURRENT_PROGRAM, &prog);
    if (glBindVertexArray_) glGetIntegerv(GL_VERTEX_ARRAY_BINDING, &vao);
    glGetIntegerv(GL_ARRAY_BUFFER_BINDING, &abuf);
    glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &dfb);
    glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &rfb);
    glGetIntegerv(GL_RENDERBUFFER_BINDING, &rb);
    glGetIntegerv(GL_ACTIVE_TEXTURE, &atex);
    glGetIntegerv(GL_VIEWPORT, vp);
    glActiveTexture_(GL_TEXTURE0);
    if (glBindSampler_) { glGetIntegerv(GL_SAMPLER_BINDING, &sampler); glBindSampler_(0, 0); }
    glPushAttrib(GL_ALL_ATTRIB_BITS);
    glPushClientAttrib(GL_CLIENT_ALL_ATTRIB_BITS);
    glMatrixMode(GL_TEXTURE); glPushMatrix();
    glMatrixMode(GL_PROJECTION); glPushMatrix();
    glMatrixMode(GL_MODELVIEW); glPushMatrix();
    glUseProgram_(0);
    if (glBindVertexArray_) glBindVertexArray_(0);
    glBindBuffer_(GL_ARRAY_BUFFER, 0);
    glBindBuffer_(GL_ELEMENT_ARRAY_BUFFER, 0);

    if (g_loaded_champ != g_champ) {
        if (!g_loaded_champ.empty()) { unload_model(); unload_extras(); }
        g_loaded_champ = g_champ;
    }
    if (!g_loaded && !g_load_failed) {
        std::string mp = model_path(dll_dir, g_champ.c_str());
        g_loaded = load_model(g_model, mp);
        g_load_failed = !g_loaded;
        overlay_load((mp.substr(0, mp.size() - 4) + "_hud.pak").c_str());   // aatrox.l3d -> aatrox_hud.pak
        vfx_clear();
        vfx_load((mp.substr(0, mp.size() - 4) + "_vfx.pak").c_str());       // aatrox.l3d -> aatrox_vfx.pak
    }
    // ---- this frame's pose, then the particle simulation (animation events start effects on bones)
    static bool vfx_hooked = false;
    if (!vfx_hooked) {
        vfx_hooked = true;
        vfx_set_log([](const char* m) { nlog("%s", m); });
        vfx_set_proc_loader([](const char* n) { return (void*)wglGetProcAddress(n); });
    }
    VfxModelFrame mf;
    const Anim* anim = g_loaded ? find_anim(req.anim) : nullptr;
    float pitch_deg = g_pitch_override >= 0 ? g_pitch_override : g_model.pitch_deg;
    mf.pitch_rad = pitch_deg * 3.14159265f / 180.0f;
    if (anim && anim->frames > 0) {
        skin_model(pose_for(g_model, g_ps, req, anim));
        mf.valid = true;
        mf.x_pt = req.x; mf.y_pt = req.y; mf.yaw = req.yaw; mf.scale = req.scale;
        mf.skin_scale = g_model.units_to_points / 0.13f;
        mf.anim = anim->name.c_str();
        mf.anim_time = req.time; mf.anim_len = anim->fps > 0 ? anim->frames / anim->fps : 0; mf.anim_loop = req.loop;
        mf.joints = (int)g_model.joints; mf.pose = g_ps.pose.data();
        mf.verts = g_model.v.size(); mf.skin_pos = g_skin_p.data();
        static std::vector<float> uvs;
        if (uvs.size() != g_model.v.size() * 2) {
            uvs.resize(g_model.v.size() * 2);
            for (size_t i = 0; i < g_model.v.size(); i++) { uvs[i * 2] = g_model.v[i].uv[0]; uvs[i * 2 + 1] = g_model.v[i].uv[1]; }
        }
        mf.uv = uvs.data(); mf.idx = g_model.idx.data();
        for (auto& s : g_model.sub) mf.subs.push_back({s.start, s.count, !((s.hidden & 1) && !req.show_hidden) && !((s.hidden & 2) && req.dying)});
    }
    static double vfx_t = -1;
    double tnow = now_s();
    vfx_frame(mf, vfx_t < 0 ? 0 : tnow - vfx_t);
    vfx_t = tnow;
    if (ensure_targets(w, h)) {
        update_mapping(req, w, h);
        // ---- draw into the MSAA target
        glBindFramebuffer_(GL_FRAMEBUFFER, g_ms_fb);
        glViewport(0, 0, w, h);
        glDepthMask(GL_TRUE);
        glClearColor(0, 0, 0, 0); glClearDepth(1.0); glClearStencil(0); glStencilMask(0xFF);
        glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT | GL_STENCIL_BUFFER_BIT);
        vfx_set_mapping(g_map.ax, g_map.bx, g_map.ay, g_map.by);
        overlay_ground(w, h);                       // indicators and move arrows, under the model
        vfx_draw(true, w, h);                       // League ground effects (decals, indicators)
        {   // the champion and the extra models, back to front by their ground point (Isaac's own draw order)
            std::vector<const ExtraReq*> order;
            for (auto& x : g_xreqs) order.push_back(&x);
            std::stable_sort(order.begin(), order.end(), [](const ExtraReq* a, const ExtraReq* b) { return a->req.y < b->req.y; });
            bool champ_done = false;
            for (const ExtraReq* x : order) {
                if (!champ_done && x->req.y >= req.y) {
                    champ_done = true;
                    if (req.hidden) {} else if (g_loaded) draw_model(req, w, h); else draw_marker(req, w, h);
                }
                draw_extra(*x, w, h, dll_dir);
            }
            if (!champ_done) { if (req.hidden) {} else if (g_loaded) draw_model(req, w, h); else draw_marker(req, w, h); }
        }
        vfx_draw(false, w, h);                      // League particles, depth-tested against the model
        // ---- resolve, then composite over the game's back buffer
        glBindFramebuffer_(GL_READ_FRAMEBUFFER, g_ms_fb);
        glBindFramebuffer_(GL_DRAW_FRAMEBUFFER, g_res_fb);
        glBlitFramebuffer_(0, 0, w, h, 0, 0, w, h, GL_COLOR_BUFFER_BIT, GL_NEAREST);
        glBindFramebuffer_(GL_FRAMEBUFFER, 0);
        glViewport(0, 0, w, h);
        glDisable(GL_DEPTH_TEST); glDisable(GL_ALPHA_TEST); glDisable(GL_SCISSOR_TEST); glDisable(GL_CULL_FACE);
        glDisableClientState(GL_COLOR_ARRAY); glDisableClientState(GL_TEXTURE_COORD_ARRAY);
        glDisableClientState(GL_VERTEX_ARRAY);
        glEnable(GL_TEXTURE_2D);
        glBindTexture(GL_TEXTURE_2D, g_res_tex);
        glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_REPLACE);
        glEnable(GL_BLEND);
        glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);   // resolved MSAA colour is premultiplied
        glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_FALSE);
        glMatrixMode(GL_PROJECTION); glLoadIdentity(); glOrtho(0, 1, 0, 1, -1, 1);
        glMatrixMode(GL_MODELVIEW); glLoadIdentity();
        glMatrixMode(GL_TEXTURE); glLoadIdentity();
        glBegin(GL_QUADS);
        glTexCoord2f(0, 0); glVertex2f(0, 0);
        glTexCoord2f(1, 0); glVertex2f(1, 0);
        glTexCoord2f(1, 1); glVertex2f(1, 1);
        glTexCoord2f(0, 1); glVertex2f(0, 1);
        glEnd();
        vfx_draw_distortion(w, h);                  // heat-haze warps read the finished frame (colour only)
        overlay_screen(w, h, dc);                    // HUD and cursor on top
    }
    snprintf(g_status, sizeof g_status, "native: %s, window %dx%d, scale %.2f %s, anim %s",
             g_loaded ? "3D model" : "marker (no model)", w, h, g_map.ay, g_map.fitted ? "(measured)" : "(guess: move the mouse)",
             req.anim);

    // ---- restore
    glMatrixMode(GL_MODELVIEW); glPopMatrix();
    glMatrixMode(GL_PROJECTION); glPopMatrix();
    glMatrixMode(GL_TEXTURE); glPopMatrix();
    glPopClientAttrib();
    glPopAttrib();
    glBindFramebuffer_(GL_DRAW_FRAMEBUFFER, dfb);
    glBindFramebuffer_(GL_READ_FRAMEBUFFER, rfb);
    glBindRenderbuffer_(GL_RENDERBUFFER, rb);
    glBindBuffer_(GL_ARRAY_BUFFER, abuf);
    if (glBindVertexArray_) glBindVertexArray_(vao);
    if (glBindSampler_) glBindSampler_(0, sampler);
    glActiveTexture_(atex);
    glUseProgram_(prog);
    glViewport(vp[0], vp[1], vp[2], vp[3]);
    GLenum err = glGetError();
    static int errs = 0;
    if (err != GL_NO_ERROR && errs++ < 10) nlog("GL error 0x%x after draw", err);
}

const char* renderer_status() { return g_status; }
bool renderer_ready() { return g_loaded || g_load_failed; }
