// League overlay. See overlay.h.
#include "overlay.h"
#include "renderer.h"

#include <GL/gl.h>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>
#include <map>
#include <algorithm>

extern "C" {
typedef int (*lua_CFunction)(lua_State*);
typedef double lua_Number;
void lua_pushcclosure(lua_State*, lua_CFunction, int);
void lua_setfield(lua_State*, int, const char*);
int lua_gettop(lua_State*);
lua_Number luaL_checknumber(lua_State*, int);
lua_Number luaL_optnumber(lua_State*, int, lua_Number);
const char* luaL_checklstring(lua_State*, int, size_t*);
const char* luaL_optlstring(lua_State*, int, const char*, size_t*);
}

#ifndef GL_CLAMP_TO_EDGE
#define GL_CLAMP_TO_EDGE 0x812F
#endif
#ifndef GL_GENERATE_MIPMAP
#define GL_GENERATE_MIPMAP 0x8191
#endif
typedef void (APIENTRY* PFNBLENDSEP)(GLenum, GLenum, GLenum, GLenum);
static PFNBLENDSEP glBlendFuncSeparate_ = nullptr;

// ------------------------------------------------------------------------------------------------
// Textures from the .pak
// ------------------------------------------------------------------------------------------------
struct Tex { GLuint id = 0; int w = 0, h = 0; };
static std::map<std::string, Tex> g_tex;
static std::string g_pak_path;
static bool g_pak_tried = false;

void overlay_load(const char* path) { g_pak_path = path; }

static void load_pak() {
    g_pak_tried = true;
    glBlendFuncSeparate_ = (PFNBLENDSEP)wglGetProcAddress("glBlendFuncSeparate");
    FILE* f = fopen(g_pak_path.c_str(), "rb");
    if (!f) { nlog("hud pak %s: missing (run scripts/export_hud.py)", g_pak_path.c_str()); return; }
    char magic[4]; unsigned ver = 0, count = 0;
    if (fread(magic, 1, 4, f) != 4 || memcmp(magic, "ILHD", 4) || fread(&ver, 4, 1, f) != 1 || fread(&count, 4, 1, f) != 1) {
        nlog("hud pak: bad header"); fclose(f); return;
    }
    std::vector<unsigned char> px;
    for (unsigned i = 0; i < count; i++) {
        char name[33] = {0}; unsigned w = 0, h = 0;
        if (fread(name, 1, 32, f) != 32 || fread(&w, 4, 1, f) != 1 || fread(&h, 4, 1, f) != 1) break;
        px.resize((size_t)w * h * 4);
        if (fread(px.data(), 1, px.size(), f) != px.size()) break;
        Tex t; t.w = w; t.h = h;
        glGenTextures(1, &t.id);
        glBindTexture(GL_TEXTURE_2D, t.id);
        glTexParameteri(GL_TEXTURE_2D, GL_GENERATE_MIPMAP, GL_TRUE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR_MIPMAP_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, px.data());
        g_tex[name] = t;
    }
    fclose(f);
    nlog("hud pak %s: %d textures", g_pak_path.c_str(), (int)g_tex.size());
}

static const Tex* tex(const char* name) {
    auto it = g_tex.find(name);
    return it == g_tex.end() ? nullptr : &it->second;
}

// ------------------------------------------------------------------------------------------------
// Commands from Lua
// ------------------------------------------------------------------------------------------------
struct Ground { std::string kind; float x, y, dx, dy, len, width, r, g, b, a; };
struct Marker { float x, y, age; };
struct Slot { std::string icon; float cd, cdmax; int flags; std::string label; bool set = false; };
struct Hud { bool set = false; int level; float hp, maxhp, shield, well, wellmax; std::string d, f; };

static std::vector<Ground> g_ground;
static std::vector<Marker> g_markers;
static Slot g_slots[7];
static Hud g_hud;
static bool g_cursor = false, g_cursor_enemy = false;

void overlay_clear() {
    g_ground.clear(); g_markers.clear();
    for (auto& s : g_slots) s.set = false;
    g_hud.set = false; g_cursor = false;
}

bool overlay_wants_cursor() { return g_cursor; }

// ground(kind, x, y, dx, dy, len, width, r, g, b, a)   positions/sizes in Isaac screen points
static int l_ground(lua_State* L) {
    Ground c;
    c.kind = luaL_checklstring(L, 1, nullptr);
    c.x = (float)luaL_checknumber(L, 2); c.y = (float)luaL_checknumber(L, 3);
    c.dx = (float)luaL_optnumber(L, 4, 0); c.dy = (float)luaL_optnumber(L, 5, 1);
    c.len = (float)luaL_optnumber(L, 6, 50); c.width = (float)luaL_optnumber(L, 7, 20);
    c.r = (float)luaL_optnumber(L, 8, 1); c.g = (float)luaL_optnumber(L, 9, 1);
    c.b = (float)luaL_optnumber(L, 10, 1); c.a = (float)luaL_optnumber(L, 11, 0.6);
    if (g_ground.size() < 64) g_ground.push_back(c);
    return 0;
}

// marker(x, y, age_seconds)   League's green move-click arrows
static int l_marker(lua_State* L) {
    if (g_markers.size() < 8)
        g_markers.push_back({(float)luaL_checknumber(L, 1), (float)luaL_checknumber(L, 2), (float)luaL_checknumber(L, 3)});
    return 0;
}

// hud(level, hp, maxhp, shield, well, wellmax, d_text, f_text)   hp numbers in League HP
static int l_hud(lua_State* L) {
    g_hud.set = true;
    g_hud.level = (int)luaL_checknumber(L, 1);
    g_hud.hp = (float)luaL_checknumber(L, 2); g_hud.maxhp = (float)luaL_checknumber(L, 3);
    g_hud.shield = (float)luaL_optnumber(L, 4, 0);
    g_hud.well = (float)luaL_optnumber(L, 5, 0); g_hud.wellmax = (float)luaL_optnumber(L, 6, 1);
    g_hud.d = luaL_optlstring(L, 7, "", nullptr); g_hud.f = luaL_optlstring(L, 8, "", nullptr);
    return 0;
}

// slot(index 0-6 = passive Q W E R D F, icon, cd, cdmax, flags, label)   flags: 1 highlight, 2 unavailable
static int l_slot(lua_State* L) {
    int i = (int)luaL_checknumber(L, 1);
    if (i < 0 || i > 6) return 0;
    Slot& s = g_slots[i];
    s.set = true;
    s.icon = luaL_optlstring(L, 2, "", nullptr);
    s.cd = (float)luaL_optnumber(L, 3, 0); s.cdmax = (float)luaL_optnumber(L, 4, 1);
    s.flags = (int)luaL_optnumber(L, 5, 0);
    s.label = luaL_optlstring(L, 6, "", nullptr);
    return 0;
}

// cursor(over_enemy)
static int l_cursor(lua_State* L) {
    g_cursor = true;
    g_cursor_enemy = luaL_optnumber(L, 1, 0) != 0;
    return 0;
}

void overlay_register(lua_State* L) {
    lua_pushcclosure(L, l_ground, 0); lua_setfield(L, -2, "ground");
    lua_pushcclosure(L, l_marker, 0); lua_setfield(L, -2, "marker");
    lua_pushcclosure(L, l_hud, 0);    lua_setfield(L, -2, "hud");
    lua_pushcclosure(L, l_slot, 0);   lua_setfield(L, -2, "slot");
    lua_pushcclosure(L, l_cursor, 0); lua_setfield(L, -2, "cursor");
}

// ------------------------------------------------------------------------------------------------
// Drawing helpers (pixel space, y down)
// ------------------------------------------------------------------------------------------------
static void bind(const Tex* t) {
    if (t) { glEnable(GL_TEXTURE_2D); glBindTexture(GL_TEXTURE_2D, t->id); } else glDisable(GL_TEXTURE_2D);
}

// textured quad given 4 corners (tl, tr, br, bl) and a uv window
static void quad4(const float* p, float u0 = 0, float v0 = 0, float u1 = 1, float v1 = 1) {
    glBegin(GL_QUADS);
    glTexCoord2f(u0, v0); glVertex2f(p[0], p[1]);
    glTexCoord2f(u1, v0); glVertex2f(p[2], p[3]);
    glTexCoord2f(u1, v1); glVertex2f(p[4], p[5]);
    glTexCoord2f(u0, v1); glVertex2f(p[6], p[7]);
    glEnd();
}

static void rect(float x, float y, float w, float h, float u0 = 0, float v0 = 0, float u1 = 1, float v1 = 1) {
    float p[8] = {x, y, x + w, y, x + w, y + h, x, y + h};
    quad4(p, u0, v0, u1, v1);
}

static void image(const char* name, float x, float y, float w, float h, float a = 1) {
    const Tex* t = tex(name);
    if (!t) return;
    bind(t);
    glColor4f(1, 1, 1, a);
    rect(x, y, w, h);
}

// ------------------------------------------------------------------------------------------------
// Ground indicators
// ------------------------------------------------------------------------------------------------
// oriented quad on the ground: from origin along dir for `len`, `width` wide (points), texture v runs along dir
static void ground_quad(const Ground& c, float back, float len, float width) {
    float dl = sqrtf(c.dx * c.dx + c.dy * c.dy);
    float dx = dl > 0 ? c.dx / dl : 0, dy = dl > 0 ? c.dy / dl : 1;
    float px = -dy, py = dx;
    float pts[4][2] = {
        {c.x - px * width / 2 - dx * back, c.y - py * width / 2 - dy * back},
        {c.x + px * width / 2 - dx * back, c.y + py * width / 2 - dy * back},
        {c.x + px * width / 2 + dx * len, c.y + py * width / 2 + dy * len},
        {c.x - px * width / 2 + dx * len, c.y - py * width / 2 + dy * len},
    };
    float p[8];
    for (int i = 0; i < 4; i++) map_point(pts[i][0], pts[i][1], p[i * 2], p[i * 2 + 1]);
    quad4(p);
}

static void ground_ring(float cx, float cy, float r, float thick, int seg = 64) {
    glBegin(GL_TRIANGLE_STRIP);
    for (int i = 0; i <= seg; i++) {
        float a = i * 6.2831853f / seg, c = cosf(a), s = sinf(a), x, y;
        map_point(cx + c * (r - thick / 2), cy + s * (r - thick / 2), x, y); glVertex2f(x, y);
        map_point(cx + c * (r + thick / 2), cy + s * (r + thick / 2), x, y); glVertex2f(x, y);
    }
    glEnd();
}

static void ground_disc(float cx, float cy, float r, int seg = 64) {
    glBegin(GL_TRIANGLE_FAN);
    float x, y;
    map_point(cx, cy, x, y); glVertex2f(x, y);
    for (int i = 0; i <= seg; i++) {
        float a = i * 6.2831853f / seg;
        map_point(cx + cosf(a) * r, cy + sinf(a) * r, x, y); glVertex2f(x, y);
    }
    glEnd();
}

static void ground_line_outline(const Ground& c, float len, float width) {
    float dl = sqrtf(c.dx * c.dx + c.dy * c.dy);
    float dx = dl > 0 ? c.dx / dl : 0, dy = dl > 0 ? c.dy / dl : 1, px = -dy, py = dx;
    float pts[4][2] = {{c.x - px * width / 2, c.y - py * width / 2}, {c.x + px * width / 2, c.y + py * width / 2},
                       {c.x + px * width / 2 + dx * len, c.y + py * width / 2 + dy * len},
                       {c.x - px * width / 2 + dx * len, c.y - py * width / 2 + dy * len}};
    glLineWidth(std::max(1.0f, map_scale()));
    glBegin(GL_LINE_LOOP);
    for (auto& q : pts) { float x, y; map_point(q[0], q[1], x, y); glVertex2f(x, y); }
    glEnd();
}

static void draw_marker(const Marker& m) {
    const Tex* t = tex("move_arrow");
    if (!t) return;
    bind(t);
    const float life = 0.45f;
    float k = std::min(1.0f, m.age / life);
    float alpha = k < 0.7f ? 1.0f : 1.0f - (k - 0.7f) / 0.3f;
    float dist = 16 * (1 - k) + 3, size = 13;          // arrows slide in toward the click point
    glColor4f(1, 1, 1, alpha);
    for (int i = 0; i < 4; i++) {
        float a = i * 1.5707963f + 0.785398f;            // diagonals, like League's four arrows
        float ux = -cosf(a), uy = -sinf(a);              // pointing toward the centre
        float px = -uy, py = ux;
        float cx = m.x - ux * (dist + size / 2), cy = m.y - uy * (dist + size / 2) * 0.7f;
        float sy = 0.7f;                                  // lie flat on the floor
        float pts[4][2] = {
            {cx - px * size / 2 - ux * size / 2, cy + (-py * size / 2 - uy * size / 2) * sy},
            {cx + px * size / 2 - ux * size / 2, cy + (py * size / 2 - uy * size / 2) * sy},
            {cx + px * size / 2 + ux * size / 2, cy + (py * size / 2 + uy * size / 2) * sy},
            {cx - px * size / 2 + ux * size / 2, cy + (-py * size / 2 + uy * size / 2) * sy},
        };
        float p[8];
        for (int j = 0; j < 4; j++) map_point(pts[j][0], pts[j][1], p[j * 2], p[j * 2 + 1]);
        quad4(p);
    }
}

void overlay_ground(int w, int h) {
    if (!g_pak_tried) load_pak();
    if (g_ground.empty() && g_markers.empty()) return;
    glMatrixMode(GL_PROJECTION); glLoadIdentity(); glOrtho(0, w, h, 0, -1, 1);
    glMatrixMode(GL_MODELVIEW); glLoadIdentity();
    glMatrixMode(GL_TEXTURE); glLoadIdentity();
    glDisable(GL_DEPTH_TEST); glDepthMask(GL_FALSE); glDisable(GL_ALPHA_TEST); glDisable(GL_CULL_FACE);
    glDisableClientState(GL_VERTEX_ARRAY); glDisableClientState(GL_COLOR_ARRAY); glDisableClientState(GL_TEXTURE_COORD_ARRAY);
    glEnable(GL_BLEND);
    // the target is composited premultiplied: colour = src*a, alpha accumulates
    if (glBlendFuncSeparate_) glBlendFuncSeparate_(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA, GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
    else glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
    glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_MODULATE);
    for (auto& c : g_ground) {
        if (c.kind == "q1" || c.kind == "q2") {
            const Tex* t = tex(c.kind == "q1" ? "q_indicator_01" : "q_indicator_02");
            if (t) {
                bind(t);
                glColor4f(c.r, c.g, c.b, c.a);
                ground_quad(c, 0, c.len, c.width);
            } else {
                bind(nullptr); glColor4f(c.r, c.g, c.b, c.a * 0.4f);
                ground_quad(c, 0, c.len, c.width);
            }
        } else if (c.kind == "q3") {
            const Tex* t = tex("q_indicator_03");
            bind(t);
            glColor4f(c.r, c.g, c.b, t ? c.a : c.a * 0.4f);
            Ground sq = c; sq.dx = 0; sq.dy = 1;
            ground_quad(sq, c.len, c.len, c.len * 2);   // centred square, radius = len
        } else if (c.kind == "line" || c.kind == "arrow") {
            bind(nullptr);
            glColor4f(c.r, c.g, c.b, c.a * 0.35f);
            ground_quad(c, 0, c.len, c.width);
            glColor4f(c.r, c.g, c.b, c.a);
            ground_line_outline(c, c.len, c.width);
            if (c.kind == "arrow") {   // arrowhead at the end
                float dl = sqrtf(c.dx * c.dx + c.dy * c.dy);
                float dx = dl > 0 ? c.dx / dl : 0, dy = dl > 0 ? c.dy / dl : 1, px = -dy, py = dx;
                float tx = c.x + dx * c.len, ty = c.y + dy * c.len, hw = c.width * 1.6f, hl = c.width * 1.8f;
                float a[2], b[2], d[2];
                map_point(tx + dx * hl, ty + dy * hl, a[0], a[1]);
                map_point(tx + px * hw, ty + py * hw, b[0], b[1]);
                map_point(tx - px * hw, ty - py * hw, d[0], d[1]);
                glColor4f(c.r, c.g, c.b, c.a * 0.8f);
                glBegin(GL_TRIANGLES); glVertex2f(a[0], a[1]); glVertex2f(b[0], b[1]); glVertex2f(d[0], d[1]); glEnd();
            }
        } else if (c.kind == "circle") {
            bind(nullptr);
            glColor4f(c.r, c.g, c.b, c.a * 0.15f);
            ground_disc(c.x, c.y, c.len);
            glColor4f(c.r, c.g, c.b, c.a);
            ground_ring(c.x, c.y, c.len, std::max(1.0f, c.width));
        } else if (c.kind == "ring") {
            bind(nullptr);
            glColor4f(c.r, c.g, c.b, c.a);
            ground_ring(c.x, c.y, c.len, std::max(1.0f, c.width));
        }
    }
    for (auto& m : g_markers) draw_marker(m);
    glDisable(GL_BLEND);
    glDepthMask(GL_TRUE);
}

// ------------------------------------------------------------------------------------------------
// Text (GDI bitmap fonts through wglUseFontBitmaps)
// ------------------------------------------------------------------------------------------------
struct Font { GLuint base = 0; HFONT font = nullptr; int px = 0; };
static Font g_fonts[3];   // small labels, numbers, big cooldowns

static Font& font(HDC dc, int which, int px) {
    Font& f = g_fonts[which];
    if (f.base && f.px == px) return f;
    if (f.base) { glDeleteLists(f.base, 96); DeleteObject(f.font); }
    f.px = px;
    f.font = CreateFontA(-px, 0, 0, 0, which == 2 ? FW_BOLD : FW_SEMIBOLD, 0, 0, 0, ANSI_CHARSET, OUT_TT_PRECIS,
                         CLIP_DEFAULT_PRECIS, ANTIALIASED_QUALITY, DEFAULT_PITCH, "Arial");
    HGDIOBJ old = SelectObject(dc, f.font);
    f.base = glGenLists(96);
    wglUseFontBitmapsA(dc, 32, 96, f.base);
    SelectObject(dc, old);
    return f;
}

static int text_width(HDC dc, Font& f, const char* s) {
    HGDIOBJ old = SelectObject(dc, f.font);
    SIZE sz = {0, 0};
    GetTextExtentPoint32A(dc, s, (int)strlen(s), &sz);
    SelectObject(dc, old);
    return sz.cx;
}

// align: 0 left, 1 centre, 2 right; y is the text's vertical centre
static void text(HDC dc, Font& f, const char* s, float x, float y, int align, float r, float g, float b, float a = 1) {
    int tw = text_width(dc, f, s);
    float tx = align == 1 ? x - tw / 2.0f : (align == 2 ? x - tw : x);
    float ty = y + f.px * 0.35f;
    glDisable(GL_TEXTURE_2D);
    glListBase(f.base - 32);
    const int off[4][2] = {{-1, 0}, {1, 0}, {0, -1}, {0, 1}};
    glColor4f(0, 0, 0, a);
    for (auto& o : off) { glRasterPos2f(tx + o[0], ty + o[1]); glCallLists((GLsizei)strlen(s), GL_UNSIGNED_BYTE, s); }
    glColor4f(r, g, b, a);
    glRasterPos2f(tx, ty);
    glCallLists((GLsizei)strlen(s), GL_UNSIGNED_BYTE, s);
}

// ------------------------------------------------------------------------------------------------
// HUD
// ------------------------------------------------------------------------------------------------
// slot rectangles inside the atlas "panel" piece (577x177), measured from clarity_hudatlas
static const float SLOT[7][4] = {
    {70, 30, 50, 50}, {125, 30, 70, 68}, {200, 30, 68, 68}, {274, 30, 68, 68}, {348, 30, 68, 68},
    {433, 30, 50, 50}, {489, 30, 50, 50},
};
static const char* KEY[7] = {"", "Q", "W", "E", "R", "D", "F"};

static void cooldown_sweep(float x, float y, float w, float h, float frac) {
    // dark wedge over the part still on cooldown, shrinking clockwise from 12 o'clock like League
    glDisable(GL_TEXTURE_2D);
    glColor4f(0, 0, 0, 0.62f);
    float cx = x + w / 2, cy = y + h / 2, R = std::max(w, h);
    glEnable(GL_SCISSOR_TEST);
    GLint vp[4]; glGetIntegerv(GL_VIEWPORT, vp);
    glScissor((GLint)x, (GLint)(vp[3] - (y + h)), (GLsizei)ceilf(w), (GLsizei)ceilf(h));
    glBegin(GL_TRIANGLE_FAN);
    glVertex2f(cx, cy);
    int seg = 48;
    float start = 6.2831853f * (1 - frac);
    for (int i = 0; i <= seg; i++) {
        float a = start + (6.2831853f - start) * i / seg - 1.5707963f;
        glVertex2f(cx + cosf(a) * R, cy + sinf(a) * R);
    }
    glEnd();
    glDisable(GL_SCISSOR_TEST);
}

static void bar(const char* fill, float x, float y, float w, float h, float frac) {
    frac = std::max(0.0f, std::min(1.0f, frac));
    const Tex* t = tex(fill);
    if (!t || frac <= 0) return;
    bind(t);
    glColor4f(1, 1, 1, 1);
    rect(x, y, w * frac, h, 0, 0, frac, 1);
}

static void draw_hud(int w, int h, HDC dc) {
    if (!g_hud.set || !tex("panel")) return;
    float s = h / 1080.0f * 1.15f;                       // League's HUD at ~115% scale for a 1080p window
    float pw = 577 * s, ph = 177 * s;
    float px = (w - pw) / 2 + 50 * s, py = h - ph;
    Font& small = font(dc, 0, std::max(9, (int)(13 * s)));
    Font& num = font(dc, 1, std::max(10, (int)(15 * s)));
    Font& big = font(dc, 2, std::max(12, (int)(26 * s)));

    image("panel", px, py, pw, ph);

    // ability slots
    for (int i = 0; i < 7; i++) {
        const Slot& sl = g_slots[i];
        float x = px + SLOT[i][0] * s, y = py + SLOT[i][1] * s, sw = SLOT[i][2] * s, sh = SLOT[i][3] * s;
        float inset = 3 * s;
        if (sl.set && !sl.icon.empty()) {
            float a = (sl.flags & 2) ? 0.45f : 1.0f;
            image(sl.icon.c_str(), x + inset, y + inset, sw - 2 * inset, sh - 2 * inset, a);
            if (sl.cd > 0 && sl.cdmax > 0) {
                cooldown_sweep(x + inset, y + inset, sw - 2 * inset, sh - 2 * inset, sl.cd / sl.cdmax);
                char buf[16];
                if (sl.cd < 1) snprintf(buf, sizeof buf, "%.1f", sl.cd); else snprintf(buf, sizeof buf, "%d", (int)ceilf(sl.cd));
                text(dc, i == 0 || i >= 5 ? num : big, buf, x + sw / 2, y + sh / 2, 1, 1, 1, 1);
            }
            if (sl.flags & 1) {   // highlighted: gold frame (Q recast window, R active)
                glDisable(GL_TEXTURE_2D);
                glColor4f(1.0f, 0.82f, 0.35f, 0.95f);
                glLineWidth(std::max(1.5f, 2.2f * s));
                glBegin(GL_LINE_LOOP);
                glVertex2f(x + inset, y + inset); glVertex2f(x + sw - inset, y + inset);
                glVertex2f(x + sw - inset, y + sh - inset); glVertex2f(x + inset, y + sh - inset);
                glEnd();
            }
        }
        if (sl.set && !sl.label.empty())
            text(dc, small, sl.label.c_str(), x + sw / 2, y + sh / 2, 1, 1, 1, 1);
        if (KEY[i][0]) text(dc, small, KEY[i], x + sw - 5 * s, y + sh - 6 * s, 2, 0.85f, 0.85f, 0.78f);
    }

    // health bar (green, soul hearts as a white shield after it) and the Blood Well bar
    float bx = px + 72 * s, bw = 464 * s;
    float hy = py + 121 * s, hh = 19 * s, wy = py + 142 * s, wh = 18 * s;
    float total = std::max(g_hud.maxhp, g_hud.hp + g_hud.shield);
    bar("bar_green", bx, hy, bw, hh, total > 0 ? g_hud.hp / total : 0);
    if (g_hud.shield > 0 && total > 0) {
        const Tex* t = tex("bar_white");
        if (t) {
            float x0 = bw * g_hud.hp / total, x1 = bw * (g_hud.hp + g_hud.shield) / total;
            bind(t); glColor4f(1, 1, 1, 0.9f);
            rect(bx + x0, hy, x1 - x0, hh, x0 / bw, 0, x1 / bw, 1);
        }
    }
    char buf[64];
    snprintf(buf, sizeof buf, g_hud.shield > 0 ? "%d / %d  (+%d)" : "%d / %d", (int)g_hud.hp, (int)g_hud.maxhp, (int)g_hud.shield);
    text(dc, num, buf, bx + bw / 2, hy + hh / 2, 1, 1, 1, 1);
    bar("bar_red", bx, wy, bw, wh, g_hud.wellmax > 0 ? g_hud.well / g_hud.wellmax : 0);
    snprintf(buf, sizeof buf, "Blood Well  %d / %d", (int)g_hud.well, (int)g_hud.wellmax);
    text(dc, small, buf, bx + bw / 2, wy + wh / 2, 1, 1, 0.9f, 0.9f);

    // portrait ring with the level badge, left of the bar
    float rs = s, rx = px - 118 * rs, ry = py + ph - 167 * rs;
    image("portrait", rx + (65 - 50) * rs, ry + (82 - 50) * rs, 100 * rs, 100 * rs);
    image("ring", rx, ry, 161 * rs, 167 * rs);
    snprintf(buf, sizeof buf, "%d", g_hud.level);
    text(dc, num, buf, rx + 112 * rs, ry + 132 * rs, 1, 1, 1, 1);
}

static void draw_cursor(int w, int h, HWND wnd) {
    POINT p;
    if (!GetCursorPos(&p) || !ScreenToClient(wnd, &p)) return;
    const Tex* t = tex(g_cursor_enemy ? "cursor_enemy" : "cursor");
    if (!t) return;
    float size = std::max(24.0f, 44.0f * h / 1080.0f);
    bind(t);
    glColor4f(1, 1, 1, 1);
    rect((float)p.x - size * 0.06f, (float)p.y - size * 0.06f, size, size);
}

void overlay_screen(int w, int h, HDC dc) {
    if (!g_pak_tried) load_pak();
    glMatrixMode(GL_PROJECTION); glLoadIdentity(); glOrtho(0, w, h, 0, -1, 1);
    glMatrixMode(GL_MODELVIEW); glLoadIdentity();
    glMatrixMode(GL_TEXTURE); glLoadIdentity();
    glDisable(GL_DEPTH_TEST); glDisable(GL_ALPHA_TEST); glDisable(GL_CULL_FACE);
    glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_FALSE);
    glEnable(GL_BLEND);
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
    glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_MODULATE);
    draw_hud(w, h, dc);
    if (g_cursor) draw_cursor(w, h, WindowFromDC(dc));
    glDisable(GL_BLEND);
}
