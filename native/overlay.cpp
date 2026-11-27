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
void lua_pushnumber(lua_State*, lua_Number);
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

void overlay_load(const char* path) {
    if (g_pak_path == path) return;
    for (auto& kv : g_tex) glDeleteTextures(1, &kv.second.id);   // another champion: drop the old HUD art
    g_tex.clear();
    g_pak_path = path;
    g_pak_tried = false;
}

static void load_one(const std::string& path, const char* script) {
    FILE* f = fopen(path.c_str(), "rb");
    if (!f) { nlog("pak %s: missing (run scripts/%s)", path.c_str(), script); return; }
    char magic[4]; unsigned ver = 0, count = 0;
    if (fread(magic, 1, 4, f) != 4 || memcmp(magic, "ILHD", 4) || fread(&ver, 4, 1, f) != 1 || fread(&count, 4, 1, f) != 1) {
        nlog("pak %s: bad header", path.c_str()); fclose(f); return;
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
    nlog("pak %s: %d textures in all", path.c_str(), (int)g_tex.size());
}

static void load_pak() {
    g_pak_tried = true;
    glBlendFuncSeparate_ = (PFNBLENDSEP)wglGetProcAddress("glBlendFuncSeparate");
    load_one(g_pak_path, "export_hud.py");
    // League item icons and the inventory frame (scripts/export_items.py), next to the champion's HUD pak
    size_t cut = g_pak_path.find_last_of("/\\");
    load_one((cut == std::string::npos ? std::string() : g_pak_path.substr(0, cut + 1)) + "league_items.pak", "export_items.py");
}

static const Tex* tex(const char* name) {
    auto it = g_tex.find(name);
    return it == g_tex.end() ? nullptr : &it->second;
}

// ------------------------------------------------------------------------------------------------
// Commands from Lua
// ------------------------------------------------------------------------------------------------
struct Ground { std::string kind; float x, y, dx, dy, len, width, r, g, b, a; };
struct Marker { float x, y, age, r = 1, g = 1, b = 1; };
struct Slot { std::string icon; float cd, cdmax; int flags; std::string label; int rank = 0, maxrank = 0; bool set = false;
              std::string tip_title, tip_body; };
struct Hud { bool set = false; int level; float hp, maxhp, shield, xp; int points; float grey = 0, mana = 0, maxmana = 0; };
struct Room { int col, row, shape, flags, type; };
struct Fx { std::string tex; float x, y, dx, dy, w, h, a, r, g, b; int mode, layer; float u0, v0, u1, v1; };
static std::vector<Fx> g_fx;
struct UnitBar { float x, y, w, frac, lost, maxhp, shield, mana; int kind, level; };
struct FloatText { std::string s; float x, y, size, r, g, b, a; };
static std::vector<UnitBar> g_bars;
struct BossBar { bool set = false; float frac = 0, lost = 0; std::string name; };
static BossBar g_boss;
static std::vector<FloatText> g_texts;
static int g_click_slot = -1;   // level-up button clicked since Lua last asked
// League inventory: six item slots (keys 1-6), the gold counter, and a tooltip for things in the world (shop stands)
struct ItemSlot { bool set = false; std::string icon; float cd = 0, cdmax = 1; int stacks = 0, flags = 0;
                  std::string key, tip_title, tip_body; };
static ItemSlot g_items[6];
static float g_item_px[6][4];
static int g_gold = -1;
struct WorldTip { bool set = false; float x = 0, y = 0; std::string title, body; };
static WorldTip g_wtip;
static bool g_lmb_prev = false;

static std::vector<Ground> g_ground;
static std::vector<Marker> g_markers;
static Slot g_slots[7];
static Hud g_hud;
static std::vector<Room> g_rooms;
static bool g_cursor = false, g_cursor_enemy = false;

void overlay_clear() {
    g_ground.clear(); g_markers.clear(); g_fx.clear(); g_bars.clear(); g_texts.clear();
    for (auto& s : g_slots) { s.set = false; s.tip_title.clear(); }
    g_rooms.clear();
    g_hud.set = false; g_cursor = false; g_boss.set = false;
    for (auto& it : g_items) { it.set = false; it.tip_title.clear(); }
    g_gold = -1; g_wtip.set = false;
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

// marker(x, y, age_seconds [, r, g, b])   League's click arrows: green texture as is for moves, tinted red for attacks
static int l_marker(lua_State* L) {
    if (g_markers.size() < 8)
        g_markers.push_back({(float)luaL_checknumber(L, 1), (float)luaL_checknumber(L, 2), (float)luaL_checknumber(L, 3),
                             (float)luaL_optnumber(L, 4, 1), (float)luaL_optnumber(L, 5, 1), (float)luaL_optnumber(L, 6, 1)});
    return 0;
}

// hud(level, hp, maxhp, shield, xp_fraction, skill_points, grey, mana, maxmana)   hp numbers in League HP
static int l_hud(lua_State* L) {
    g_hud.set = true;
    g_hud.level = (int)luaL_checknumber(L, 1);
    g_hud.hp = (float)luaL_checknumber(L, 2); g_hud.maxhp = (float)luaL_checknumber(L, 3);
    g_hud.shield = (float)luaL_optnumber(L, 4, 0);
    g_hud.xp = (float)luaL_optnumber(L, 5, 0);
    g_hud.points = (int)luaL_optnumber(L, 6, 0);
    g_hud.grey = (float)luaL_optnumber(L, 7, 0);   // Pyke's stored damage (League's grey health), after the HP
    g_hud.mana = (float)luaL_optnumber(L, 8, 0); g_hud.maxmana = (float)luaL_optnumber(L, 9, 0);   // 0: no resource
    return 0;
}

// tooltip(index, title, body)   shown while the cursor is over that slot; body lines split on \n
static int l_tooltip(lua_State* L) {
    int i = (int)luaL_checknumber(L, 1);
    if (i < 0 || i > 6) return 0;
    g_slots[i].tip_title = luaL_checklstring(L, 2, nullptr);
    g_slots[i].tip_body = luaL_optlstring(L, 3, "", nullptr);
    return 0;
}

// item(index 0-5, icon, cd, cdmax, stacks, flags, key)   an inventory slot; flags 1 active ready, 2 dimmed
static int l_item(lua_State* L) {
    int i = (int)luaL_checknumber(L, 1);
    if (i < 0 || i > 5) return 0;
    ItemSlot& it = g_items[i];
    it.set = true;
    it.icon = luaL_optlstring(L, 2, "", nullptr);
    it.cd = (float)luaL_optnumber(L, 3, 0); it.cdmax = (float)luaL_optnumber(L, 4, 1);
    it.stacks = (int)luaL_optnumber(L, 5, 0); it.flags = (int)luaL_optnumber(L, 6, 0);
    it.key = luaL_optlstring(L, 7, "", nullptr);
    return 0;
}

// itemtip(index 0-5, title, body)   tooltip while the cursor is over that inventory slot
static int l_itemtip(lua_State* L) {
    int i = (int)luaL_checknumber(L, 1);
    if (i < 0 || i > 5) return 0;
    g_items[i].tip_title = luaL_checklstring(L, 2, nullptr);
    g_items[i].tip_body = luaL_optlstring(L, 3, "", nullptr);
    return 0;
}

// gold(amount)   League's gold counter under the inventory (the inventory is drawn once this is set)
static int l_gold(lua_State* L) { g_gold = (int)luaL_checknumber(L, 1); return 0; }

// worldtip(title, body, x, y)   a tooltip box above a point in Isaac screen points (a shop stand under the cursor)
static int l_worldtip(lua_State* L) {
    g_wtip.set = true;
    g_wtip.title = luaL_checklstring(L, 1, nullptr);
    g_wtip.body = luaL_optlstring(L, 2, "", nullptr);
    g_wtip.x = (float)luaL_checknumber(L, 3); g_wtip.y = (float)luaL_checknumber(L, 4);
    return 0;
}

// room(col, row, shape, flags, type)   minimap cell on the floor's 13-wide grid; flags 1 visited, 2 current, 8 clear
static int l_room(lua_State* L) {
    if (g_rooms.size() < 200)
        g_rooms.push_back({(int)luaL_checknumber(L, 1), (int)luaL_checknumber(L, 2), (int)luaL_optnumber(L, 3, 1),
                           (int)luaL_optnumber(L, 4, 0), (int)luaL_optnumber(L, 5, 1)});
    return 0;
}

// slot(index 0-6 = passive Q W E R D F, icon, cd, cdmax, flags, label, rank, maxrank)
//   flags: 1 highlight, 2 not learned (dimmed), 4 can be levelled up (Ctrl+key)
static int l_slot(lua_State* L) {
    int i = (int)luaL_checknumber(L, 1);
    if (i < 0 || i > 6) return 0;
    Slot& s = g_slots[i];
    s.set = true;
    s.icon = luaL_optlstring(L, 2, "", nullptr);
    s.cd = (float)luaL_optnumber(L, 3, 0); s.cdmax = (float)luaL_optnumber(L, 4, 1);
    s.flags = (int)luaL_optnumber(L, 5, 0);
    s.label = luaL_optlstring(L, 6, "", nullptr);
    s.rank = (int)luaL_optnumber(L, 7, 0);
    s.maxrank = (int)luaL_optnumber(L, 8, 0);
    return 0;
}

// cursor(over_enemy)
static int l_hit(lua_State* L);
static int l_clicked(lua_State* L);

// fx(texture, x, y, dx, dy, w, h, alpha, r, g, b, mode, layer, u0, v0, u1, v1)
//   a textured quad centred on (x, y) in Isaac screen points, its height running along (dx, dy).
//   mode 0 = alpha blend, 1 = additive (League's glows: black is transparent). layer 0 = ground (under him), 1 = above.
static int l_fx(lua_State* L) {
    if (g_fx.size() >= 300) return 0;
    Fx f;
    f.tex = luaL_checklstring(L, 1, nullptr);
    f.x = (float)luaL_checknumber(L, 2); f.y = (float)luaL_checknumber(L, 3);
    f.dx = (float)luaL_optnumber(L, 4, 0); f.dy = (float)luaL_optnumber(L, 5, -1);
    f.w = (float)luaL_optnumber(L, 6, 20); f.h = (float)luaL_optnumber(L, 7, 20);
    f.a = (float)luaL_optnumber(L, 8, 1);
    f.r = (float)luaL_optnumber(L, 9, 1); f.g = (float)luaL_optnumber(L, 10, 1); f.b = (float)luaL_optnumber(L, 11, 1);
    f.mode = (int)luaL_optnumber(L, 12, 0); f.layer = (int)luaL_optnumber(L, 13, 0);
    f.u0 = (float)luaL_optnumber(L, 14, 0); f.v0 = (float)luaL_optnumber(L, 15, 0);
    f.u1 = (float)luaL_optnumber(L, 16, 1); f.v1 = (float)luaL_optnumber(L, 17, 1);
    g_fx.push_back(f);
    return 0;
}

// screen(w, h)   Isaac's screen size in points, used to place the model before the mouse has calibrated the mapping
// unitbar(x, y, width, hp_frac, lost_frac, kind, level, maxhp_league, shield_frac, mana_frac)   League health bar over a unit.
//   x, y: bar centre in points; kind 0 minion/monster (thin), 1 champion/boss (thick, level box, 100-HP ticks);
//   lost_frac >= hp_frac: the chunk just lost, drawn lighter while it drains (League's damage indicator)
static int l_unitbar(lua_State* L) {
    if (g_bars.size() >= 64) return 0;
    UnitBar b;
    b.x = (float)luaL_checknumber(L, 1); b.y = (float)luaL_checknumber(L, 2); b.w = (float)luaL_checknumber(L, 3);
    b.frac = (float)luaL_checknumber(L, 4); b.lost = (float)luaL_optnumber(L, 5, b.frac);
    b.kind = (int)luaL_optnumber(L, 6, 0); b.level = (int)luaL_optnumber(L, 7, 0);
    b.maxhp = (float)luaL_optnumber(L, 8, 0); b.shield = (float)luaL_optnumber(L, 9, 0);
    b.mana = (float)luaL_optnumber(L, 10, -1);   // < 0: no resource bar under the health
    g_bars.push_back(b);
    return 0;
}

// text(x, y, string, size_points, r, g, b, a)   floating combat text, centred on x, y (points)
static int l_text(lua_State* L) {
    if (g_texts.size() >= 64) return 0;
    FloatText t;
    t.x = (float)luaL_checknumber(L, 1); t.y = (float)luaL_checknumber(L, 2);
    t.s = luaL_checklstring(L, 3, nullptr);
    t.size = (float)luaL_optnumber(L, 4, 8); t.r = (float)luaL_optnumber(L, 5, 1); t.g = (float)luaL_optnumber(L, 6, 1);
    t.b = (float)luaL_optnumber(L, 7, 1); t.a = (float)luaL_optnumber(L, 8, 1);
    g_texts.push_back(t);
    return 0;
}

// bossbar(hp_frac, lost_frac, name)   the boss's health, at the top of the screen like League's target frame
//   (Isaac's own boss bar is blanked by mod/resources/gfx/ui/ui_bosshealthbar.png: the HUD would cover it)
static int l_bossbar(lua_State* L) {
    g_boss.set = true;
    g_boss.frac = (float)luaL_checknumber(L, 1); g_boss.lost = (float)luaL_optnumber(L, 2, g_boss.frac);
    g_boss.name = luaL_optlstring(L, 3, "", nullptr);
    return 0;
}

// viewfix() -> view, offx, offy   Isaac's picture is shrunk to make room for the HUD; the point really under the
//   mouse is q / view + off (q: the mouse in points as Isaac reads it)
static int l_viewfix(lua_State* L) {
    float v, ox, oy;
    view_fix(v, ox, oy);
    lua_pushnumber(L, v); lua_pushnumber(L, ox); lua_pushnumber(L, oy);
    return 3;
}

static int l_screen(lua_State* L) {
    set_screen_points((float)luaL_checknumber(L, 1), (float)luaL_checknumber(L, 2));
    return 0;
}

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
    lua_pushcclosure(L, l_hit, 0);    lua_setfield(L, -2, "hit");
    lua_pushcclosure(L, l_clicked, 0); lua_setfield(L, -2, "clicked");
    lua_pushcclosure(L, l_fx, 0);     lua_setfield(L, -2, "fx");
    lua_pushcclosure(L, l_screen, 0); lua_setfield(L, -2, "screen");
    lua_pushcclosure(L, l_tooltip, 0); lua_setfield(L, -2, "tooltip");
    lua_pushcclosure(L, l_room, 0);   lua_setfield(L, -2, "room");
    lua_pushcclosure(L, l_unitbar, 0); lua_setfield(L, -2, "unitbar");
    lua_pushcclosure(L, l_text, 0);   lua_setfield(L, -2, "text");
    lua_pushcclosure(L, l_bossbar, 0); lua_setfield(L, -2, "bossbar");
    lua_pushcclosure(L, l_viewfix, 0); lua_setfield(L, -2, "viewfix");
    lua_pushcclosure(L, l_item, 0);   lua_setfield(L, -2, "item");
    lua_pushcclosure(L, l_itemtip, 0); lua_setfield(L, -2, "itemtip");
    lua_pushcclosure(L, l_gold, 0);   lua_setfield(L, -2, "gold");
    lua_pushcclosure(L, l_worldtip, 0); lua_setfield(L, -2, "worldtip");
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
    if (m.r < 0.99f || m.g < 0.99f || m.b < 0.99f) {
        // the arrow texture is green: use its brightness for a red attack marker
        glColor4f(m.r * 2.2f, m.g * 0.5f, m.b * 0.5f, alpha);
    } else glColor4f(1, 1, 1, alpha);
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

static void draw_fx(int layer, bool premul) {
    for (auto& f : g_fx) {
        if (f.layer != layer) continue;
        const Tex* t = tex(f.tex.c_str());
        if (!t) continue;
        bind(t);
        if (f.mode == 1) {
            if (premul && glBlendFuncSeparate_) glBlendFuncSeparate_(GL_SRC_ALPHA, GL_ONE, GL_ZERO, GL_ONE);
            else glBlendFunc(GL_SRC_ALPHA, GL_ONE);
        } else {
            if (premul && glBlendFuncSeparate_) glBlendFuncSeparate_(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA, GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
            else glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
        }
        glColor4f(f.r, f.g, f.b, f.a);
        float l = sqrtf(f.dx * f.dx + f.dy * f.dy);
        float lx = l > 0 ? f.dx / l : 0, ly = l > 0 ? f.dy / l : -1;   // along (texture top = far end)
        float px = -ly, py = lx;                                       // across
        float hw = f.w / 2, hh = f.h / 2;
        float pts[4][2] = {
            {f.x - px * hw + lx * hh, f.y - py * hw + ly * hh}, {f.x + px * hw + lx * hh, f.y + py * hw + ly * hh},
            {f.x + px * hw - lx * hh, f.y + py * hw - ly * hh}, {f.x - px * hw - lx * hh, f.y - py * hw - ly * hh}};
        float p[8];
        for (int i = 0; i < 4; i++) map_point(pts[i][0], pts[i][1], p[i * 2], p[i * 2 + 1]);
        quad4(p, f.u0, f.v0, f.u1, f.v1);
    }
    if (premul && glBlendFuncSeparate_) glBlendFuncSeparate_(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA, GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
    else glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
}

void overlay_ground(int w, int h) {
    if (!g_pak_tried) load_pak();
    if (g_ground.empty() && g_markers.empty() && g_fx.empty()) return;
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
    draw_fx(0, true);   // ground effects (cracks, burns, rings) under the indicators and the model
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
static float g_slot_px[7][4];   // slot rectangles in pixels from the last HUD draw (for tooltips and clicks)
static float g_plus_px[7][4];   // level-up buttons (w = 0 when not shown)
static HWND g_wnd = nullptr;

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

static float hud_scale(int h) { return h / 1080.0f * 1.15f; }   // League's HUD at ~115% scale for a 1080p window
float hud_top(int w, int h) { (void)w; return h - 177 * hud_scale(h); }

static void draw_hud(int w, int h, HDC dc) {
    if (!g_hud.set || !tex("panel")) return;
    float s = hud_scale(h);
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
        g_slot_px[i][0] = x; g_slot_px[i][1] = y; g_slot_px[i][2] = sw; g_slot_px[i][3] = sh;
        float inset = 3 * s;
        bool has_icon = sl.set && !sl.icon.empty() && tex(sl.icon.c_str());
        if (sl.set && !sl.icon.empty() && !has_icon && i >= 5) {   // no Isaac icon exported yet: name it
            text(dc, small, i == 5 ? "Bomb" : (sl.icon == "isaac_card" ? "Card" : "Pill"), x + sw / 2, y + sh * 0.35f, 1,
                 0.9f, 0.85f, 0.7f);
        }
        if (has_icon) {
            float a = (sl.flags & 2) ? 0.35f : 1.0f;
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
        if (sl.set && !sl.label.empty()) {
            if (i >= 5) text(dc, small, sl.label.c_str(), x + 6 * s, y + sh - 7 * s, 0, 1, 1, 1);   // bomb count, corner
            else text(dc, small, sl.label.c_str(), x + sw / 2, y + sh / 2, 1, 1, 1, 1);
        }
        if (sl.set && sl.maxrank > 0) {   // rank pips under the icon, gold when learned
            float pw2 = (sw - 10 * s) / sl.maxrank, py2 = y + sh + 3 * s;
            glDisable(GL_TEXTURE_2D);
            for (int r = 0; r < sl.maxrank; r++) {
                if (r < sl.rank) glColor4f(0.95f, 0.78f, 0.3f, 1); else glColor4f(0.15f, 0.2f, 0.2f, 1);
                float px0 = x + 5 * s + r * pw2;
                glBegin(GL_QUADS);
                glVertex2f(px0 + 1, py2); glVertex2f(px0 + pw2 - 1, py2);
                glVertex2f(px0 + pw2 - 1, py2 + 3 * s); glVertex2f(px0 + 1, py2 + 3 * s);
                glEnd();
            }
        }
        g_plus_px[i][2] = 0;
        if (sl.set && (sl.flags & 4)) {   // League's gold level-up chevron button above the slot (click or Ctrl+key)
            float bs = std::max(18.0f, 0.62f * SLOT[2][2] * s), bx2 = x + (sw - bs) / 2, by2 = y - bs - 4 * s;
            g_plus_px[i][0] = bx2; g_plus_px[i][1] = by2; g_plus_px[i][2] = bs; g_plus_px[i][3] = bs;
            POINT mp; bool hover = false;
            if (g_wnd && GetCursorPos(&mp) && ScreenToClient(g_wnd, &mp))
                hover = mp.x >= bx2 && mp.x <= bx2 + bs && mp.y >= by2 && mp.y <= by2 + bs;
            float pulse = 0.85f + 0.15f * sinf(GetTickCount() * 0.006f);
            if (tex("levelup")) image(hover ? "levelup_hover" : "levelup", bx2, by2, bs, bs, hover ? 1.0f : pulse);
            else {
                glDisable(GL_TEXTURE_2D);
                glColor4f(0.95f, 0.8f, 0.3f, pulse);
                glBegin(GL_TRIANGLES);
                glVertex2f(bx2 + bs * 0.2f, by2 + bs * 0.65f); glVertex2f(bx2 + bs * 0.5f, by2 + bs * 0.25f); glVertex2f(bx2 + bs * 0.8f, by2 + bs * 0.65f);
                glEnd();
            }
        }
        if (KEY[i][0]) text(dc, small, KEY[i], x + sw - 5 * s, y + sh - 6 * s, 2, 0.85f, 0.85f, 0.78f);
    }

    // health bar (green, soul hearts as a white shield after it) and the Blood Well bar
    float bx = px + 72 * s, bw = 464 * s;
    float hy = py + 121 * s, hh = 19 * s, wy = py + 142 * s, wh = 18 * s;
    float total = std::max(g_hud.maxhp, g_hud.hp + g_hud.shield);
    // League's damage indicator: the health just lost stays as a light chunk, holds a moment, then drains
    {
        static float trail = -1, last = -1; static DWORD hold = 0, prev = 0;
        DWORD now = GetTickCount();
        float dt = prev ? std::min(0.1f, (now - prev) / 1000.0f) : 0; prev = now;
        float cur = g_hud.hp + g_hud.shield;
        if (trail < 0 || cur > trail) trail = cur;
        if (last >= 0 && cur < last - 0.01f) hold = now + 250;
        last = cur;
        if (now >= hold) trail = std::max(cur, trail - std::max(1.0f, total) * 0.9f * dt);
        if (trail > cur && total > 0) {
            float x0 = bw * cur / total, x1 = bw * std::min(1.0f, trail / total);
            glDisable(GL_TEXTURE_2D); glColor4f(1.0f, 0.86f, 0.78f, 0.95f); rect(bx + x0, hy, x1 - x0, hh);
        }
    }
    bar("bar_green", bx, hy, bw, hh, total > 0 ? g_hud.hp / total : 0);
    if (g_hud.shield > 0 && total > 0) {
        const Tex* t = tex("bar_white");
        if (t) {
            float x0 = bw * g_hud.hp / total, x1 = bw * (g_hud.hp + g_hud.shield) / total;
            bind(t); glColor4f(1, 1, 1, 0.9f);
            rect(bx + x0, hy, x1 - x0, hh, x0 / bw, 0, x1 / bw, 1);
        }
    }
    if (g_hud.grey > 0 && total > 0) {
        float x0 = bw * g_hud.hp / total, x1 = bw * std::min(1.0f, (g_hud.hp + g_hud.grey) / total);
        if (x1 > x0) { glDisable(GL_TEXTURE_2D); glColor4f(0.55f, 0.55f, 0.58f, 0.85f); rect(bx + x0, hy, x1 - x0, hh); }
    }
    char buf[64];
    snprintf(buf, sizeof buf, g_hud.shield > 0 ? "%d / %d  (+%d)" : "%d / %d", (int)g_hud.hp, (int)g_hud.maxhp, (int)g_hud.shield);
    text(dc, num, buf, bx + bw / 2, hy + hh / 2, 1, 1, 1, 1);
    // resource bar under the health: League's blue mana bar, left empty for champions without a resource (Aatrox)
    if (g_hud.maxmana > 0) {
        bar("bar_blue", bx, wy, bw, wh, std::max(0.0f, std::min(1.0f, g_hud.mana / g_hud.maxmana)));
        snprintf(buf, sizeof buf, "%d / %d", (int)g_hud.mana, (int)g_hud.maxmana);
        text(dc, num, buf, bx + bw / 2, wy + wh / 2, 1, 1, 1, 1);
    }

    // portrait ring with the level badge, left of the bar
    float rs = s, rx = px - 118 * rs, ry = py + ph - 167 * rs;
    // measured from the ring art: portrait opening centred at (72, 78) radius 52; XP groove on the right at radius
    // 70.5-75 from 32 deg (bottom) up to -57 deg (top); level badge centred at (108.5, 135)
    image("portrait", rx + (72 - 52) * rs, ry + (78 - 52) * rs, 104 * rs, 104 * rs);
    image("ring", rx, ry, 161 * rs, 167 * rs);
    // experience: League's purple bar filling the ring's right-hand groove from the bottom up
    {
        float cx = rx + 72 * rs, cy = ry + 78 * rs, r0 = 70.5f * rs, r1 = 75.0f * rs;
        float frac = std::max(0.0f, std::min(1.0f, g_hud.xp));
        const float a0 = 32.0f * 3.14159265f / 180, a1 = -57.0f * 3.14159265f / 180;
        glDisable(GL_TEXTURE_2D);
        glBegin(GL_TRIANGLE_STRIP);
        int seg = 48, n = (int)(seg * frac + 0.5f);
        for (int k = 0; k <= n; k++) {
            float a = a0 + (a1 - a0) * k / seg;
            glColor4f(0.45f, 0.22f, 0.85f, 0.95f); glVertex2f(cx + cosf(a) * r0, cy + sinf(a) * r0);
            glColor4f(0.75f, 0.5f, 1.0f, 0.95f);   glVertex2f(cx + cosf(a) * r1, cy + sinf(a) * r1);
        }
        glEnd();
    }
    snprintf(buf, sizeof buf, "%d", g_hud.level);
    text(dc, num, buf, rx + 108.5f * rs, ry + 135 * rs, 1, 1, 1, 1);
}

// ------------------------------------------------------------------------------------------------
// Minimap, bottom-right like League
// ------------------------------------------------------------------------------------------------
static void room_color(const Room& r) {
    bool cur = r.flags & 2, visited = r.flags & 1;
    float k = cur ? 1.0f : (visited ? 0.75f : 0.4f);
    switch (r.type) {
        case 5: glColor4f(0.85f * k, 0.15f * k, 0.12f * k, 0.95f); return;              // boss
        case 4: glColor4f(0.95f * k, 0.8f * k, 0.25f * k, 0.95f); return;               // treasure
        case 2: case 22: glColor4f(0.35f * k, 0.8f * k, 0.35f * k, 0.95f); return;      // shop
        case 7: case 8: glColor4f(0.55f * k, 0.35f * k, 0.8f * k, 0.95f); return;       // secret
        case 10: case 14: glColor4f(0.6f * k, 0.1f * k, 0.15f * k, 0.95f); return;      // curse, devil
        case 15: glColor4f(0.9f * k, 0.9f * k, 1.0f * k, 0.95f); return;                // angel
        default: glColor4f(0.55f * k, 0.62f * k, 0.6f * k, 0.95f); return;
    }
}

static void draw_minimap(int w, int h) {
    if (g_rooms.empty()) return;
    float s = hud_scale(h);
    float size = 250 * s, x0 = w - size - 6 * s, y0 = h - size - 6 * s;
    // frame: League's dark square with a gold edge
    glDisable(GL_TEXTURE_2D);
    glColor4f(0.02f, 0.06f, 0.07f, 0.88f);
    rect(x0, y0, size, size);
    const Tex* fr = tex("minimap_frame");
    if (fr) { image("minimap_frame", x0 - 8 * s, y0 - 8 * s, size + 16 * s, size + 16 * s); glDisable(GL_TEXTURE_2D); }
    else {
        glColor4f(0.75f, 0.62f, 0.35f, 1); glLineWidth(std::max(1.0f, 2 * s));
        glBegin(GL_LINE_LOOP); glVertex2f(x0, y0); glVertex2f(x0 + size, y0); glVertex2f(x0 + size, y0 + size); glVertex2f(x0, y0 + size); glEnd();
    }
    // fit the known rooms
    int minc = 99, maxc = -99, minr = 99, maxr = -99;
    auto span = [](int shape, int& cw, int& ch) {
        cw = (shape == 6 || shape == 7 || shape >= 8) ? 2 : 1;
        ch = (shape == 4 || shape == 5 || shape >= 8) ? 2 : 1;
    };
    for (auto& r : g_rooms) {
        int cw, ch; span(r.shape, cw, ch);
        minc = std::min(minc, r.col); maxc = std::max(maxc, r.col + cw - 1);
        minr = std::min(minr, r.row); maxr = std::max(maxr, r.row + ch - 1);
    }
    float inner = size - 24 * s;
    float cell = std::min(inner / (maxc - minc + 1), inner / (maxr - minr + 1));
    cell = std::min(cell, 34 * s);
    float ox = x0 + (size - cell * (maxc - minc + 1)) / 2, oy = y0 + (size - cell * (maxr - minr + 1)) / 2;
    float gap = std::max(1.0f, cell * 0.08f);
    for (auto& r : g_rooms) {
        int cw, ch; span(r.shape, cw, ch);
        room_color(r);
        for (int dy = 0; dy < ch; dy++)
            for (int dx = 0; dx < cw; dx++) {
                // L rooms: one quadrant missing (9 top-left, 10 top-right, 11 bottom-left, 12 bottom-right)
                if ((r.shape == 9 && dx == 0 && dy == 0) || (r.shape == 10 && dx == 1 && dy == 0) ||
                    (r.shape == 11 && dx == 0 && dy == 1) || (r.shape == 12 && dx == 1 && dy == 1)) continue;
                float cx = ox + (r.col + dx - minc) * cell, cy = oy + (r.row + dy - minr) * cell;
                // merge cells of the same room: only leave gaps on the room's outer edge
                float l = dx == 0 ? gap : 0, t = dy == 0 ? gap : 0, rr = dx == cw - 1 ? gap : 0, b = dy == ch - 1 ? gap : 0;
                rect(cx + l, cy + t, cell - l - rr, cell - t - b);
            }
        if (r.flags & 2) {   // you are here: white outline
            float cx = ox + (r.col - minc) * cell, cy = oy + (r.row - minr) * cell;
            glColor4f(1, 1, 1, 1); glLineWidth(std::max(1.0f, 2 * s));
            glBegin(GL_LINE_LOOP);
            glVertex2f(cx + gap, cy + gap); glVertex2f(cx + cw * cell - gap, cy + gap);
            glVertex2f(cx + cw * cell - gap, cy + ch * cell - gap); glVertex2f(cx + gap, cy + ch * cell - gap);
            glEnd();
            glColor4f(0.95f, 0.85f, 0.4f, 1);
            float mx = cx + cw * cell / 2, my = cy + ch * cell / 2, d = cell * 0.15f;
            glBegin(GL_QUADS); glVertex2f(mx - d, my - d); glVertex2f(mx + d, my - d); glVertex2f(mx + d, my + d); glVertex2f(mx - d, my + d); glEnd();
        }
    }
}

// ------------------------------------------------------------------------------------------------
// Inventory: League's item panel right of the ability bar, six slots (keys 1-6) and the gold counter
// ------------------------------------------------------------------------------------------------
static void draw_inventory(int w, int h, HDC dc) {
    if (!g_hud.set || g_gold < 0) return;
    float s = hud_scale(h);
    float pw = 577 * s, iw = 243 * s, ih = 173 * s;
    float ix = (w - pw) / 2 + 50 * s + pw + 2 * s, iy = h - ih;
    if (!g_rooms.empty()) ix = std::min(ix, w - 256 * s - iw - 4 * s);   // keep clear of the minimap
    if (tex("inv_panel")) image("inv_panel", ix, iy, iw, ih);
    else { glDisable(GL_TEXTURE_2D); glColor4f(0.03f, 0.08f, 0.09f, 0.92f); rect(ix, iy, iw, ih); }
    Font& small = font(dc, 0, std::max(9, (int)(13 * s)));
    Font& num = font(dc, 1, std::max(10, (int)(15 * s)));
    // slot squares measured from the panel art: columns at 16, 68, 120, rows at 26, 78, 46 wide
    for (int i = 0; i < 6; i++) {
        float x = ix + (16 + 52 * (i % 3)) * s, y = iy + (26 + 52 * (i / 3)) * s, sz = 46 * s;
        g_item_px[i][0] = x; g_item_px[i][1] = y; g_item_px[i][2] = sz; g_item_px[i][3] = sz;
        const ItemSlot& it = g_items[i];
        if (it.set && !it.icon.empty() && tex(it.icon.c_str())) {
            image(it.icon.c_str(), x + 1, y + 1, sz - 2, sz - 2, (it.flags & 2) ? 0.4f : 1.0f);
            if (it.cd > 0 && it.cdmax > 0) {
                cooldown_sweep(x + 1, y + 1, sz - 2, sz - 2, std::min(1.0f, it.cd / it.cdmax));
                char buf[16];
                if (it.cd < 1) snprintf(buf, sizeof buf, "%.1f", it.cd); else snprintf(buf, sizeof buf, "%d", (int)ceilf(it.cd));
                text(dc, num, buf, x + sz / 2, y + sz / 2, 1, 1, 1, 1);
            }
            if (it.stacks > 0) {
                char buf[16]; snprintf(buf, sizeof buf, "%d", it.stacks);
                text(dc, small, buf, x + sz - 4 * s, y + sz - 7 * s, 2, 1, 1, 1);
            }
        }
        if (it.set && !it.key.empty()) text(dc, small, it.key.c_str(), x + 4 * s, y + sz - 7 * s, 0, 0.85f, 0.85f, 0.78f);
    }
    // gold: League's coin frame in the strip under the slots
    float gx = ix + 22 * s, gy = iy + 132 * s, gw = 198 * s, gh = 33 * s;
    if (tex("gold_frame")) image("gold_frame", gx, gy, gw, gh);
    char buf[32]; snprintf(buf, sizeof buf, "%d", g_gold);
    text(dc, num, buf, gx + 76 * s, gy + gh / 2, 0, 1.0f, 0.86f, 0.42f);
}

// ------------------------------------------------------------------------------------------------
// Tooltip: League style box above the hovered ability
// ------------------------------------------------------------------------------------------------
static std::vector<std::string> wrap(HDC dc, Font& f, const std::string& body, int maxw) {
    std::vector<std::string> lines;
    size_t start = 0;
    while (start <= body.size()) {
        size_t nl = body.find('\n', start);
        std::string para = body.substr(start, nl == std::string::npos ? std::string::npos : nl - start);
        std::string line, word;
        size_t i = 0;
        while (i <= para.size()) {
            if (i == para.size() || para[i] == ' ') {
                std::string trial = line.empty() ? word : line + " " + word;
                if (!line.empty() && text_width(dc, f, trial.c_str()) > maxw) { lines.push_back(line); line = word; }
                else line = trial;
                word.clear();
            } else word += para[i];
            i++;
        }
        lines.push_back(line);
        if (nl == std::string::npos) break;
        start = nl + 1;
    }
    return lines;
}

// League style box whose bottom edge sits 14 points above `top`, centred on cx; body lines split on \n
static void tooltip_box(int w, int h, HDC dc, float cx, float top, const std::string& tip_title, const std::string& tip_body) {
    float s = h / 1080.0f * 1.15f;
    Font& title = font(dc, 1, std::max(10, (int)(16 * s)));
    Font& body = font(dc, 0, std::max(9, (int)(13 * s)));
    int bw = (int)(330 * s), pad = (int)(10 * s);
    auto lines = wrap(dc, body, tip_body, bw - 2 * pad);
    float lh = body.px * 1.3f;
    float th = pad * 2 + title.px * 1.6f + lines.size() * lh;
    float x = std::min(std::max(4.0f, cx - bw / 2), (float)w - bw - 4);
    float y = std::max(4.0f, top - th - 14 * s);
    glDisable(GL_TEXTURE_2D);
    glColor4f(0.01f, 0.04f, 0.05f, 0.95f);
    rect(x, y, (float)bw, th);
    glColor4f(0.72f, 0.6f, 0.33f, 1); glLineWidth(std::max(1.0f, 1.5f * s));
    glBegin(GL_LINE_LOOP); glVertex2f(x, y); glVertex2f(x + bw, y); glVertex2f(x + bw, y + th); glVertex2f(x, y + th); glEnd();
    text(dc, title, tip_title.c_str(), x + pad, y + pad + title.px * 0.6f, 0, 0.96f, 0.86f, 0.55f);
    float ly = y + pad + title.px * 1.6f + lh * 0.5f;
    for (auto& ln : lines) {   // a line starting with '>' is gold (League's stat lines and prices)
        bool gold = !ln.empty() && ln[0] == '>';
        text(dc, body, gold ? ln.c_str() + 1 : ln.c_str(), x + pad, ly, 0, gold ? 0.95f : 0.85f, gold ? 0.8f : 0.88f,
             gold ? 0.4f : 0.86f);
        ly += lh;
    }
}

static void draw_tooltip(int w, int h, HDC dc, HWND wnd) {
    POINT p;
    if (!wnd || !GetCursorPos(&p) || !ScreenToClient(wnd, &p)) return;
    for (int i = 0; i < 7; i++) {
        const Slot& sl = g_slots[i];
        const float* r = g_slot_px[i];
        if (sl.tip_title.empty() || p.x < r[0] || p.x > r[0] + r[2] || p.y < r[1] || p.y > r[1] + r[3]) continue;
        tooltip_box(w, h, dc, r[0] + r[2] / 2, r[1], sl.tip_title, sl.tip_body);
        return;
    }
    for (int i = 0; i < 6; i++) {
        const ItemSlot& it = g_items[i];
        const float* r = g_item_px[i];
        if (!it.set || it.tip_title.empty() || p.x < r[0] || p.x > r[0] + r[2] || p.y < r[1] || p.y > r[1] + r[3]) continue;
        tooltip_box(w, h, dc, r[0] + r[2] / 2, r[1], it.tip_title, it.tip_body);
        return;
    }
    if (g_wtip.set) {
        float px, py;
        map_point(g_wtip.x, g_wtip.y, px, py);
        tooltip_box(w, h, dc, px, py, g_wtip.title, g_wtip.body);
    }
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

// clicked() -> index of the slot whose level-up button was left-clicked since the last call (-1 none).
// Read from Windows directly, so it doesn't depend on Isaac's mouse settings.
static int l_clicked(lua_State* L) {
    lua_pushnumber(L, g_click_slot);
    g_click_slot = -1;
    return 1;
}

static void poll_click() {
    if (!g_wnd) return;
    bool down = (GetAsyncKeyState(GetSystemMetrics(SM_SWAPBUTTON) ? VK_RBUTTON : VK_LBUTTON) & 0x8000) != 0;
    if (down && !g_lmb_prev) {
        POINT p;
        if (GetCursorPos(&p) && ScreenToClient(g_wnd, &p)) {
            for (int i = 0; i < 7; i++) {
                const float* b = g_plus_px[i];
                if (b[2] > 0 && p.x >= b[0] && p.x <= b[0] + b[2] && p.y >= b[1] && p.y <= b[1] + b[3]) g_click_slot = i;
            }
            nlog("left click at %ld,%ld -> level-up slot %d", p.x, p.y, g_click_slot);
        }
    }
    g_lmb_prev = down;
}

// hit() -> slot index under the mouse (-1 none; 0-6 abilities, 7-12 inventory), and 1 when it is that slot's level-up button
static int l_hit(lua_State* L) {
    POINT p;
    int idx = -1, plus = 0;
    if (g_wnd && GetCursorPos(&p) && ScreenToClient(g_wnd, &p)) {
        for (int i = 0; i < 7 && idx < 0; i++) {
            const float* b = g_plus_px[i];
            if (b[2] > 0 && p.x >= b[0] && p.x <= b[0] + b[2] && p.y >= b[1] && p.y <= b[1] + b[3]) { idx = i; plus = 1; }
        }
        for (int i = 0; i < 7 && idx < 0; i++) {
            const float* r = g_slot_px[i];
            if (r[2] > 0 && p.x >= r[0] && p.x <= r[0] + r[2] && p.y >= r[1] && p.y <= r[1] + r[3]) idx = i;
        }
        for (int i = 0; i < 6 && idx < 0; i++) {   // inventory slots: 7 + index
            const float* r = g_item_px[i];
            if (g_gold >= 0 && r[2] > 0 && p.x >= r[0] && p.x <= r[0] + r[2] && p.y >= r[1] && p.y <= r[1] + r[3]) idx = 7 + i;
        }
    }
    lua_pushnumber(L, idx);
    lua_pushnumber(L, plus);
    return 2;
}

// ------------------------------------------------------------------------------------------------
// Unit health bars and floating combat text
// ------------------------------------------------------------------------------------------------
static void solid(float x, float y, float w, float h, float r, float g, float b, float a) {
    glDisable(GL_TEXTURE_2D);
    glColor4f(r, g, b, a);
    rect(x, y, w, h);
}

static void draw_unit_bars(HDC dc) {
    float k = map_scale();   // pixels per point
    for (auto& b : g_bars) {
        bool big = b.kind >= 1;   // 1 enemy champion / boss, 2 your own champion (green)
        float bw = b.w * k, bh = (big ? 5.0f : 3.0f) * k, pad = std::max(1.0f, 0.6f * k);
        float lvl = big ? bh + 2 * pad : 0;             // level box on the left of champion bars
        float px, py;
        map_point(b.x, b.y, px, py);
        float x = px - (bw + lvl) / 2 + lvl, y = py - bh / 2;
        float f = std::max(0.0f, std::min(1.0f, b.frac)), lost = std::max(f, std::min(1.0f, b.lost));
        float sh = std::max(0.0f, std::min(1.0f - f, b.shield));
        // frame: black border, dark well
        solid(x - pad - lvl, y - pad, bw + lvl + 2 * pad, bh + 2 * pad, 0.02f, 0.02f, 0.03f, 0.92f);
        solid(x, y, bw, bh, 0.16f, 0.05f, 0.05f, 0.95f);
        // the chunk just lost (light, drains toward the fill), then the health itself in League's enemy red
        if (lost > f) solid(x + bw * f, y, bw * (lost - f), bh, 1.0f, 0.86f, 0.78f, 0.95f);
        const Tex* fill = tex(b.kind == 2 ? "bar_green" : "bar_red");
        if (fill) { bind(fill); glColor4f(1, 1, 1, 1); rect(x, y, bw * f, bh, 0, 0, f, 1); }
        else if (b.kind == 2) solid(x, y, bw * f, bh, 0.2f, 0.75f, 0.2f, 1);
        else solid(x, y, bw * f, bh, 0.82f, 0.13f, 0.11f, 1);
        if (sh > 0) solid(x + bw * f, y, bw * sh, bh, 0.92f, 0.92f, 0.92f, 1);
        // top highlight
        solid(x, y, bw * f, std::max(1.0f, bh * 0.25f), 1, 1, 1, 0.12f);
        // League's tick marks: thin every 100 HP, thick every 1000 (champion bars)
        if (big && b.maxhp > 0) {
            float step = 100.0f / b.maxhp;
            if (step * bw >= 3) {
                for (int i = 1; i * step < 1.0f; i++) {
                    bool thick = i % 10 == 0;
                    solid(x + bw * i * step - (thick ? 1.0f : 0.5f), y, thick ? 2.0f : 1.0f, thick ? bh : bh * 0.55f,
                          0, 0, 0, 0.85f);
                }
            }
        }
        // the resource (mana) strip right under the health, inside the same frame, like League's own champion bar
        if (b.mana >= 0) {
            float my = y + bh + pad, mh = std::max(1.5f, bh * 0.45f), m = std::min(1.0f, b.mana);
            solid(x - pad - lvl, my - pad * 0.5f, bw + lvl + 2 * pad, mh + 1.5f * pad, 0.02f, 0.02f, 0.03f, 0.92f);
            solid(x, my, bw, mh, 0.04f, 0.06f, 0.14f, 0.95f);
            const Tex* blue = tex("bar_blue");
            if (blue) { bind(blue); glColor4f(1, 1, 1, 1); rect(x, my, bw * m, mh, 0, 0, m, 1); }
            else solid(x, my, bw * m, mh, 0.2f, 0.45f, 0.95f, 1);
        }
        if (big && b.level > 0) {
            solid(x - lvl - pad, y - pad, lvl, bh + 2 * pad, 0.08f, 0.07f, 0.06f, 1);
            char t[8]; snprintf(t, sizeof t, "%d", b.level);
            int px_size = std::max(8, (int)(bh + 2 * pad - 2));
            text(dc, font(dc, 0, px_size), t, x - lvl / 2 - pad, y + bh / 2, 1, 0.95f, 0.9f, 0.75f);
        }
    }
}

static void draw_boss_bar(int w, int h, HDC dc) {
    if (!g_boss.set) return;
    float s = hud_scale(h);
    float bw = 420 * s, bh = 16 * s, pad = std::max(1.0f, 2 * s);
    float x = (w - bw) / 2, y = 30 * s;
    float f = std::max(0.0f, std::min(1.0f, g_boss.frac)), lost = std::max(f, std::min(1.0f, g_boss.lost));
    solid(x - pad, y - pad, bw + 2 * pad, bh + 2 * pad, 0.02f, 0.02f, 0.03f, 0.92f);
    solid(x, y, bw, bh, 0.16f, 0.05f, 0.05f, 0.95f);
    if (lost > f) solid(x + bw * f, y, bw * (lost - f), bh, 1.0f, 0.86f, 0.78f, 0.95f);
    const Tex* red = tex("bar_red");
    if (red) { bind(red); glColor4f(1, 1, 1, 1); rect(x, y, bw * f, bh, 0, 0, f, 1); }
    else solid(x, y, bw * f, bh, 0.82f, 0.13f, 0.11f, 1);
    solid(x, y, bw * f, std::max(1.0f, bh * 0.25f), 1, 1, 1, 0.12f);
    if (!g_boss.name.empty())
        text(dc, font(dc, 1, std::max(10, (int)(15 * s))), g_boss.name.c_str(), w / 2.0f, y - 11 * s, 1, 0.95f, 0.9f, 0.8f, 1);
}

static void draw_float_texts(HDC dc) {
    float k = map_scale();
    for (auto& t : g_texts) {
        float px, py;
        map_point(t.x, t.y, px, py);
        int size = std::max(9, std::min(64, (int)(t.size * k)));
        text(dc, font(dc, 2, size), t.s.c_str(), px, py, 1, t.r, t.g, t.b, t.a);
    }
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
    g_wnd = WindowFromDC(dc);
    poll_click();
    draw_fx(1, false);
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
    draw_unit_bars(dc);
    draw_float_texts(dc);
    draw_minimap(w, h);
    draw_hud(w, h, dc);
    draw_inventory(w, h, dc);
    draw_boss_bar(w, h, dc);
    if (g_hud.set) draw_tooltip(w, h, dc, WindowFromDC(dc));
    if (g_cursor) draw_cursor(w, h, WindowFromDC(dc));
    glDisable(GL_BLEND);
}
