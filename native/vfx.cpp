// League particle systems for the native renderer.
//
// The rules follow public reverse engineering of the League client's particle code (LeagueToolkit's ltk-manager
// VFX renderer notes, read for behaviour only): emission counts, the integrator, linger, the spawn shapes, the
// orientation stack, the UV transform and flipbook, the palette / colour ramp / erosion fragment chain, blend
// states and the draw-order comparator. Values are the champion's own bin data, untouched.
//
// Spaces: particles live in League's own (left-handed) engine space, in League units, Y up. The view mirrors X
// into the renderer's right-handed camera space, exactly as the model renderer does, so a champion's right hand and
// every asymmetric effect land where League shows them. Each system has a world scale (Isaac points per League
// unit) from Lua: the model's scale for effects on the champion, gameplay scale for areas and hits.
#include "vfx.h"

#include <GL/gl.h>
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdarg>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <memory>
#include <string>
#include <unordered_map>

#ifndef APIENTRY
#define APIENTRY
#endif
#ifndef GL_TEXTURE0
#define GL_TEXTURE0 0x84C0
#endif
#ifndef GL_CLAMP_TO_EDGE
#define GL_CLAMP_TO_EDGE 0x812F
#endif

static void (*g_log)(const char*) = nullptr;
static void vlog(const char* fmt, ...) {
    if (!g_log) return;
    char buf[1024];
    va_list ap; va_start(ap, fmt); vsnprintf(buf, sizeof buf, fmt, ap); va_end(ap);
    g_log(buf);
}
void vfx_set_log(void (*fn)(const char*)) { g_log = fn; }

static const float PI = 3.14159265358979f;
static const float DEG = PI / 180.0f;
static const float POINTS_PER_UNIT = 0.2f * 0.65f;   // main.lua LU x screen points per Isaac world unit

// =================================================================================================
// JSON (the pak's description block)
// =================================================================================================
struct J {
    enum T { NUL, BOOL, NUM, STR, ARR, OBJ } t = NUL;
    double n = 0;
    std::string s;
    std::vector<J> a;
    std::vector<std::pair<std::string, J>> o;
    const J* get(const char* k) const {
        if (t != OBJ) return nullptr;
        for (auto& kv : o) if (kv.first == k) return &kv.second;
        return nullptr;
    }
    double num(double d = 0) const { return t == NUM ? n : t == BOOL ? (n != 0) : d; }
    bool truthy() const { return (t == BOOL || t == NUM) && n != 0; }
    const char* type() const { const J* ty = get("__type"); return ty && ty->t == STR ? ty->s.c_str() : ""; }
};
struct JParser {
    const char* p; const char* e;
    void ws() { while (p < e && (*p == ' ' || *p == '\n' || *p == '\r' || *p == '\t')) p++; }
    bool parse(J& out) {
        ws();
        if (p >= e) return false;
        char c = *p;
        if (c == '{') {
            out.t = J::OBJ; p++; ws();
            if (*p == '}') { p++; return true; }
            for (;;) {
                ws(); J key; if (!parse(key) || key.t != J::STR) return false;
                ws(); if (*p != ':') return false; p++;
                out.o.emplace_back(std::move(key.s), J());
                if (!parse(out.o.back().second)) return false;
                ws(); if (*p == ',') { p++; continue; }
                if (*p == '}') { p++; return true; }
                return false;
            }
        }
        if (c == '[') {
            out.t = J::ARR; p++; ws();
            if (*p == ']') { p++; return true; }
            for (;;) {
                out.a.emplace_back();
                if (!parse(out.a.back())) return false;
                ws(); if (*p == ',') { p++; continue; }
                if (*p == ']') { p++; return true; }
                return false;
            }
        }
        if (c == '"') {
            out.t = J::STR; p++;
            while (p < e && *p != '"') {
                if (*p == '\\' && p + 1 < e) {
                    p++;
                    char x = *p++;
                    if (x == 'n') out.s += '\n'; else if (x == 't') out.s += '\t';
                    else if (x == 'u') { unsigned v = 0; for (int i = 0; i < 4 && p < e; i++) { char h = *p++; v = v * 16 + (h <= '9' ? h - '0' : (h | 32) - 'a' + 10); } out.s += v < 128 ? (char)v : '?'; }
                    else out.s += x;
                } else out.s += *p++;
            }
            p++;
            return true;
        }
        if (c == 't') { out.t = J::BOOL; out.n = 1; p += 4; return true; }
        if (c == 'f') { out.t = J::BOOL; out.n = 0; p += 5; return true; }
        if (c == 'n') { out.t = J::NUL; p += 4; return true; }
        char* end = nullptr;
        out.t = J::NUM; out.n = strtod(p, &end);
        if (end == p) return false;
        p = end;
        return true;
    }
};

// =================================================================================================
// Random numbers
// =================================================================================================
struct Rng {
    uint32_t s = 0x9e3779b9u;
    float unit() { s ^= s << 13; s ^= s >> 17; s ^= s << 5; return (s >> 8) * (1.0f / 16777216.0f); }
    float range(float a, float b) { return a + (b - a) * unit(); }
};
static Rng g_rng;

// =================================================================================================
// Values: a constant, or a piecewise-linear curve held flat past its ends, times per-channel probability tables
// drawn at birth (or at every step for an over-life value: it flickers). Integrated values are read through their
// running integral, baked to 64 entries, once or twice over.
// =================================================================================================
struct Curve {
    int dims = 1;
    float c[4] = {0, 0, 0, 0};
    std::vector<float> t, v;   // keys: times, then dims values each
    struct Tab { int ch = 0; std::vector<float> t, v; float single = 1; };
    std::vector<Tab> tabs;
    std::vector<float> int1, int2;   // baked integrals (64 * dims)

    bool keyed() const { return !t.empty(); }
    void sample(float x, float* out) const {
        if (t.empty()) { for (int i = 0; i < dims; i++) out[i] = c[i]; return; }
        int under = -1;
        for (size_t k = 0; k < t.size(); k++) { if (t[k] > x) break; under = (int)k; }
        int lo = std::max(under, 0);
        int hi = under + 1;
        for (int i = 0; i < dims; i++) {
            float a = v[lo * dims + i];
            if (hi >= (int)t.size() || t[hi] - t[lo] <= 0 || under < 0) { out[i] = a; continue; }
            float b = v[hi * dims + i];
            out[i] = a + (b - a) * ((x - t[lo]) / (t[hi] - t[lo]));
        }
    }
    float s1(float x) const { float o[4]; sample(x, o); return o[0]; }
    static float table(const Tab& tb, float u) {
        if (tb.t.empty()) return tb.single;
        int under = -1;
        for (size_t k = 0; k < tb.t.size(); k++) { if (tb.t[k] > u) break; under = (int)k; }
        int lo = std::max(under, 0);
        float a = tb.v[lo];
        if (under < 0 || under + 1 >= (int)tb.t.size()) return a;
        float span = tb.t[under + 1] - tb.t[lo];
        return span > 0 ? a + (tb.v[under + 1] - a) * ((u - tb.t[lo]) / span) : a;
    }
    // a birth value: one draw per table
    void draw(float x, Rng& r, float* out) const {
        sample(x, out);
        for (auto& tb : tabs) { float u = r.unit(); if (tb.ch < dims) out[tb.ch] *= table(tb, u); }
    }
    // a birth value drawing one shared chance for every table (the UV births, a particle's shared number)
    void drawShared(float x, float chance, float* out) const {
        sample(x, out);
        for (auto& tb : tabs) if (tb.ch < dims) out[tb.ch] *= table(tb, chance);
    }
    void flicker(Rng& r, float* out) const {
        for (auto& tb : tabs) { float u = r.unit(); if (tb.ch < dims) out[tb.ch] *= table(tb, u); }
    }
    float maximum() const {
        if (t.empty()) return c[0];
        float m = -1e30f;
        for (size_t k = 0; k < t.size(); k++) m = std::max(m, v[k * dims]);
        return m;
    }
    float integralTo(int ch, float upTo) const {
        float sum = v[ch] * std::min(upTo, std::max(t[0], 0.0f));
        for (size_t k = 0; k + 1 < t.size(); k++) {
            float lo = t[k], hi = t[k + 1];
            float from = std::max(lo, 0.0f), to = std::min(hi, upTo);
            if (to <= from || hi <= lo) continue;
            float a = v[k * dims + ch], b = v[(k + 1) * dims + ch];
            float va = a + (b - a) * (from - lo) / (hi - lo), vb = a + (b - a) * (to - lo) / (hi - lo);
            sum += (va + vb) * 0.5f * (to - from);
        }
        float last = t.back();
        if (upTo > last) sum += v[(t.size() - 1) * dims + ch] * (upTo - std::max(last, 0.0f));
        return sum;
    }
    void bake() {
        if (t.empty()) return;
        const int N = 64, CUTS = 8;
        int1.assign(N * dims, 0); int2.assign(N * dims, 0);
        for (int e = 0; e < N; e++)
            for (int ch = 0; ch < dims; ch++) int1[e * dims + ch] = integralTo(ch, e / (float)(N - 1));
        float cut = 1.0f / ((N - 1) * CUTS);
        for (int ch = 0; ch < dims; ch++) {
            double sum = 0;
            for (int e = 1; e < N; e++) {
                float from = (e - 1) / (float)(N - 1);
                for (int k = 0; k < CUTS; k++) {
                    float a = from + k * cut;
                    sum += (cut / 6.0) * (integralTo(ch, a) + 4 * integralTo(ch, a + cut / 2) + integralTo(ch, a + cut));
                }
                int2[e * dims + ch] = (float)sum;
            }
        }
    }
    // the running integral (order 1 or 2) at age01; a constant-only value reads as its constant
    void integrated(float a01, int order, float* out) const {
        if (t.empty()) { for (int i = 0; i < dims; i++) out[i] = c[i]; return; }
        const std::vector<float>& b = order == 1 ? int1 : int2;
        float placed = std::min(std::max(a01, 0.0f), 1.0f) * 63;
        int under = std::min((int)placed, 62);
        float share = placed - under;
        for (int i = 0; i < dims; i++) out[i] = b[under * dims + i] + (b[(under + 1) * dims + i] - b[under * dims + i]) * share;
    }
};

static void jnums(const J* n, float* out, int dims) {
    if (!n) return;
    if (n->t == J::NUM || n->t == J::BOOL) { out[0] = (float)n->num(); return; }
    if (n->t == J::ARR) for (int i = 0; i < dims && i < (int)n->a.size(); i++) out[i] = (float)n->a[i].num();
}

// A value field: absent (the default), a bare number or vector, or {constantValue, dynamics{times, values,
// probabilityTables}}.
static Curve curve(const J* n, int dims, std::initializer_list<float> def, bool integrate = false) {
    Curve c;
    c.dims = dims;
    int i = 0;
    for (float d : def) if (i < 4) c.c[i++] = d;
    if (!n) return c;
    if (n->t != J::OBJ) { jnums(n, c.c, dims); return c; }
    if (const J* cv = n->get("constantValue")) jnums(cv, c.c, dims);
    if (const J* dyn = n->get("dynamics")) {
        const J* ts = dyn->get("times");
        const J* vs = dyn->get("values");
        if (ts && vs && ts->t == J::ARR && vs->t == J::ARR && !ts->a.empty() && ts->a.size() == vs->a.size()) {
            for (size_t k = 0; k < ts->a.size(); k++) {
                c.t.push_back((float)ts->a[k].num());
                float tmp[4] = {c.c[0], c.c[1], c.c[2], c.c[3]};
                jnums(&vs->a[k], tmp, dims);
                for (int d = 0; d < dims; d++) c.v.push_back(tmp[d]);
            }
        }
        if (const J* pt = dyn->get("probabilityTables")) {
            for (size_t k = 0; k < pt->a.size(); k++) {
                Curve::Tab tb;
                tb.ch = (int)k;
                const J& tj = pt->a[k];
                if (const J* s = tj.get("singleValue")) tb.single = (float)s->num(1);
                const J* kt = tj.get("keyTimes");
                const J* kv = tj.get("keyValues");
                if (kt && kv) for (size_t q = 0; q < kt->a.size() && q < kv->a.size(); q++) {
                    tb.t.push_back((float)kt->a[q].num()); tb.v.push_back((float)kv->a[q].num());
                }
                c.tabs.push_back(tb);
            }
        }
    }
    if (integrate) c.bake();
    return c;
}
static float jf(const J* o, const char* k, float d) { const J* n = o ? o->get(k) : nullptr; return n ? (float)n->num(d) : d; }
static bool jb(const J* o, const char* k, bool d = false) { const J* n = o ? o->get(k) : nullptr; return n ? n->truthy() : d; }
static int jtex(const J* o, const char* k) { const J* n = o ? o->get(k) : nullptr; const J* t = n ? n->get("tex") : nullptr; return t ? (int)t->num(-1) : -1; }
static int jmesh(const J* o, const char* k) { const J* n = o ? o->get(k) : nullptr; const J* t = n ? n->get("mesh") : nullptr; return t ? (int)t->num(-1) : -1; }

// =================================================================================================
// Definitions
// =================================================================================================
enum Prim { P_QUAD, P_ARB, P_RAY, P_MESH, P_ATTACHED, P_BEAM, P_TRAIL, P_PLANAR, P_NONE };
enum Blend { B_ADD = 0, B_ALPHA, B_SUB, B_NONE, B_ALPHAADD, B_PREMUL, B_MIN, B_MAX, B_TARGET };

struct Layer {
    bool present = false;
    int tex = -1;
    int cols = 1, rows = 1;
    int frames = 1, start = 0;
    float rate = 0;
    Curve birthRate, scale, rotation, birthOffset, birthScroll, birthRotate, scrollRate, rotateRate;
    float emitterScroll[2] = {0, 0};
    float center[2] = {0.5f, 0.5f};
    bool flipU = false, flipV = false, clampScroll = false, randomStart = false;
    int address = 0;   // 0 wrap, 1 mirror, 2 clamp, 3 border
};

struct Shape {
    enum K { POINT, LEGACY, BOX, CYL, SPHERE } kind = POINT;
    float size[3] = {0, 0, 0}, radius = 0, height = 0, offset[3] = {0, 0, 0};
    bool volume = false;
    Curve loff, ltrans;
    std::vector<Curve> angles;
    std::vector<std::array<float, 3>> axes;
};

struct FieldDef {
    enum K { ACCEL, ATTRACT, NOISE, DRAG, ORBIT } kind;
    Curve pos, accel, radius, strength, freq, delta, dir;
    float axes[3] = {1, 1, 1};
    bool local = false;
};

struct EmDef {
    std::string name;
    int index = 0;
    bool disabled = false;
    Curve rate, life;
    bool hasLifetime = false;
    float lifetime = 0, tFirst = 0, particleLinger = 0, emitterLinger = 0;
    int lingerType = 0;
    bool single = false;
    Curve bVel, bAcc, acc, drag, bDrag, vel, worldAcc, bindWeight, emitterPos;
    Shape shape;
    int emissionMesh = -1;
    float emissionMeshScale = 1;
    bool emissionNormal = true;
    float rotOverride[3] = {0, 0, 0}, scaleOverride[3] = {1, 1, 1}, transOverride[3] = {0, 0, 0};
    bool localOrient = true, particleLocal = false, uniformScale = false;
    bool rotationEnabled = false, directionOriented = false;
    float dirVelScale = 0, dirVelMin = 1;
    Curve rotation0, bOrbital, bRot, bRotVel, bRotAcc;
    Curve scale0, bScale, color, bColor;
    float modulation[4] = {1, 1, 1, 1};
    Layer uv, mult;
    int uvMode = 0;
    int blend = B_ADD;
    int pass = 0, misc = 0;
    bool ground = false;
    float alphaRef = 5.0f / 255.0f;
    int stencilMode = 0, stencilRef = 0;
    Prim prim = P_QUAD;
    int mesh = -1;
    std::vector<uint32_t> submeshes;
    bool cull = true;
    // palette, colour ramp, erosion, distortion
    bool palette = false;
    int paletteTex = -1, paletteCount = 1, paletteAddress = 1;
    float paletteMix[4] = {0.299f, 0.587f, 0.114f, 0}, paletteRow = 0.5f;
    Curve paletteScrollU, paletteScrollV;
    int rampTex = -1;
    int lookupX = 1, lookupY = 0;
    float lookupOff[2] = {0, 0}, lookupScale[2] = {1, 1};
    bool erosion = false;
    int erosionTex = -1, erosionAddress = 1;
    float erosionMix[4] = {0, 0, 0, 1}, featherIn = 0.1f, featherOut = 0.1f, sliceWidth = 1.5f;
    Curve erosionDrive;
    bool distort = false;
    int normalTex = -1;
    float distortion = 0;
    // beam
    float beamSrc[3] = {0, 0, 0}, beamDst[3] = {0, 0, 0};
    int beamSegments = 1;
    Curve beamTiling, beamColorDist;
    bool beamColorBound = false;
    Curve projColor;   // a planar projection's colorModulate (over the particle's life)
    // trail (VfxPrimitiveCameraTrail / ArbitraryTrail): the emitter's particles joined into a ribbon, newest first
    bool trailArb = false;
    float trailCutoff = 0;      // mCutoff: the ribbon stops this far (League units) from its head; 0 = no limit
    Curve trailTiling;          // mBirthTilingSize: x = League units per texture repeat along the ribbon (0 = stretch)
    std::vector<FieldDef> fields;
    // child systems (childParticleSetDefinition): each particle starts these effects where it is, and they ride it.
    // Many emitters have no texture of their own and exist only for this (Miss Fortune's E: a musket ball shot up,
    // bullets raining down), so without it those effects drew nothing.
    std::vector<std::string> children;
    bool childOnDeath = false;
    bool childOnBone = false;    // boneToSpawnAt: on a joint of the particle's own mesh, whose pose isn't known here
    bool boundSized = false;     // FlexShapeDefinition: sized by the height of the thing it is bound to, which isn't known here
    // emission end: lifetime, or for a single burst the particle lifetime (League's rewrite)
    float emissionEnd() const {
        if (!single) return hasLifetime ? lifetime : INFINITY;
        float pl = life.maximum();
        if (pl == -1) return hasLifetime ? lifetime : INFINITY;
        return (!hasLifetime || lifetime > pl + 10) ? pl : lifetime;
    }
    float phase(float now) const {
        float span = emissionEnd();
        if (!std::isfinite(span) || fabsf(span) <= 1e-6f) return 0;
        return (now - tFirst) / span;
    }
    float stopWait() const { return std::min(emissionEnd() + 10, std::max(emitterLinger, 0.0f)); }
    float lingerSeconds() const { return std::min(life.maximum() + 10, std::max(particleLinger, 0.0f)); }
};

struct SysDef {
    std::string path, name;
    std::vector<EmDef> ems;
    std::vector<int> order;   // emitter indices in League's draw order
    bool hasTransform = false, afterimage = false;
    float tb[9] = {1, 0, 0, 0, 1, 0, 0, 0, 1}, toff[3] = {0, 0, 0};
};

static uint32_t fnv1a(const char* s) {
    uint32_t h = 0x811C9DC5u;
    for (; *s; s++) { unsigned char c = (unsigned char)*s; if (c >= 'A' && c <= 'Z') c += 32; h = (h ^ c) * 0x01000193u; }
    return h;
}
static uint32_t hash_of(const std::string& s) {
    if (s.size() == 10 && s[0] == '{') return (uint32_t)strtoul(s.c_str() + 1, nullptr, 16);
    return fnv1a(s.c_str());
}

static Layer read_layer(const J* e, bool mult, const Layer* base) {
    Layer L;
    const J* src = mult ? e->get("textureMult") : e;
    if (!src) return L;
    L.present = true;
    L.tex = jtex(src, mult ? "textureMult" : "texture");
    float div[2] = {1, 1};
    jnums(src->get(mult ? "texDivMult" : "texDiv"), div, 2);
    L.cols = std::max(1, (int)lroundf(div[0])); L.rows = std::max(1, (int)lroundf(div[1]));
    if (base) {
        L.frames = base->frames; L.start = base->start; L.rate = base->rate; L.birthRate = base->birthRate;
        L.randomStart = base->randomStart;
    } else {
        L.frames = (int)jf(e, "numFrames", 1); L.start = (int)jf(e, "startFrame", 0); L.rate = jf(e, "frameRate", 0);
        L.birthRate = curve(e->get("birthFrameRate"), 1, {1});
        L.randomStart = jb(e, "isRandomStartFrame");
    }
    const char* k[12];
    if (!mult) {
        const char* b[] = {"uvScale", "uvRotation", "birthUVOffset", "birthUvScrollRate", "birthUvRotateRate",
                           "particleUVScrollRate", "particleUVRotateRate", "emitterUvScrollRate", "uvTransformCenter",
                           "TextureFlipU", "TextureFlipV", "uvScrollClamp"};
        memcpy(k, b, sizeof b);
    } else {
        const char* b[] = {"uvScaleMult", "UvRotationMult", "birthUVOffsetMult", "birthUvScrollRateMult",
                           "birthUvRotateRateMult", "ParticleIntegratedUvScrollMult", "ParticleIntegratedUvRotateMult",
                           "emitterUvScrollRateMult", "uvTransformCenterMult", "TextureMultFilpU", "TextureMultFilpV",
                           "uvScrollClampMult"};
        memcpy(k, b, sizeof b);
    }
    L.scale = curve(src->get(k[0]), 2, {1, 1});
    L.rotation = curve(src->get(k[1]), 1, {0});
    L.birthOffset = curve(src->get(k[2]), 2, {0, 0});
    L.birthScroll = curve(src->get(k[3]), 2, {0, 0});
    L.birthRotate = curve(src->get(k[4]), 1, {0});
    L.scrollRate = curve(src->get(k[5]), 2, {0, 0}, true);
    L.rotateRate = curve(src->get(k[6]), 1, {0}, true);
    jnums(src->get(k[7]), L.emitterScroll, 2);
    jnums(src->get(k[8]), L.center, 2);
    L.flipU = jb(src, k[9]); L.flipV = jb(src, k[10]); L.clampScroll = jb(src, k[11]);
    L.address = (int)jf(src, mult ? "texAddressModeMult" : "texAddressModeBase", 0);
    return L;
}

static void read_shape(const J* s, Shape& sh) {
    if (!s) return;
    std::string ty = s->type();
    sh.volume = ((int)jf(s, "flags", 0) & 1) != 0;
    if (ty == "VfxShapeBox") { sh.kind = Shape::BOX; jnums(s->get("Size"), sh.size, 3); }
    else if (ty == "VfxShapeCylinder") { sh.kind = Shape::CYL; sh.radius = jf(s, "radius", 0); sh.height = jf(s, "height", 0); }
    else if (ty == "VfxShapeSphere") { sh.kind = Shape::SPHERE; sh.radius = jf(s, "radius", 0); }
    else if (ty == "VfxShapeLegacy") {
        sh.kind = Shape::LEGACY;
        sh.loff = curve(s->get("emitOffset"), 3, {0, 0, 0});
        sh.ltrans = curve(s->get("birthTranslation"), 3, {0, 0, 0});
        if (const J* a = s->get("emitRotationAngles")) for (auto& x : a->a) sh.angles.push_back(curve(&x, 1, {0}));
        if (const J* a = s->get("emitRotationAxes")) for (auto& x : a->a) { std::array<float, 3> v = {0, 0, 0}; jnums(&x, v.data(), 3); sh.axes.push_back(v); }
    } else { sh.kind = Shape::POINT; jnums(s->get("emitOffset"), sh.offset, 3); }   // "VfxShapePointDoNotUse" and none
}

static void read_emitter(const J* e, EmDef& d) {
    d.name = e->get("emitterName") ? e->get("emitterName")->s : "";
    d.disabled = jb(e, "disabled");
    if (const J* f = e->get("Filtering")) { int pol = (int)jf(f, "spectatorPolicy", 0); if (pol != 0 && pol != 1) d.disabled = true; }
    d.rate = curve(e->get("rate"), 1, {0});
    d.life = curve(e->get("particleLifetime"), 1, {3});
    if (const J* l = e->get("lifetime")) { d.hasLifetime = true; d.lifetime = (float)l->num(); }
    d.tFirst = jf(e, "timeBeforeFirstEmission", 0);
    d.particleLinger = jf(e, "particleLinger", 0);
    d.emitterLinger = jf(e, "emitterLinger", 0);
    d.lingerType = (int)jf(e, "lingerType", 0); if (d.lingerType > 3) d.lingerType = 3;
    d.single = jb(e, "isSingleParticle");
    if (const J* c = e->get("childParticleSetDefinition")) {
        if (const J* ids = c->get("childrenIdentifiers"))
            for (auto& id : ids->a)
                if (const J* k = id.get("effectKey")) { if (k->t == J::STR && !k->s.empty()) d.children.push_back(k->s); }
        d.childOnDeath = jb(c, "childEmitOnDeath");
        d.childOnBone = c->get("boneToSpawnAt") != nullptr;
    }
    if (const J* fx = e->get("FlexShapeDefinition")) d.boundSized = fx->get("scaleBirthScaleByBoundObjectHeight") != nullptr;
    if (!d.single && d.rate.maximum() == 0) d.disabled = true;   // can never emit
    d.bVel = curve(e->get("birthVelocity"), 3, {0, 0, 0});
    d.bAcc = curve(e->get("birthAcceleration"), 3, {0, 0, 0});
    d.acc = curve(e->get("acceleration"), 3, {0, 0, 0});
    d.drag = curve(e->get("drag"), 3, {0, 0, 0});
    d.bDrag = curve(e->get("birthDrag"), 3, {0, 0, 0});
    d.vel = curve(e->get("velocity"), 3, {0, 0, 0});
    d.worldAcc = curve(e->get("worldAcceleration"), 3, {0, 0, 0}, true);
    d.bindWeight = curve(e->get("bindWeight"), 1, {0});
    d.emitterPos = curve(e->get("EmitterPosition"), 3, {0, 0, 0});
    read_shape(e->get("SpawnShape"), d.shape);
    d.emissionMesh = jmesh(e, "emissionMeshName");
    d.emissionMeshScale = jf(e, "emissionMeshScale", 1);
    d.emissionNormal = jb(e, "useEmissionMeshNormalForBirth", true);
    jnums(e->get("rotationOverride"), d.rotOverride, 3);
    jnums(e->get("scaleOverride"), d.scaleOverride, 3);
    jnums(e->get("translationOverride"), d.transOverride, 3);
    d.localOrient = jb(e, "isLocalOrientation", true);
    d.particleLocal = jb(e, "particleIsLocalOrientation");
    d.uniformScale = jb(e, "isUniformScale");
    d.rotationEnabled = jb(e, "isRotationEnabled");
    d.directionOriented = jb(e, "isDirectionOriented");
    d.dirVelScale = jf(e, "directionVelocityScale", 0);
    d.dirVelMin = jf(e, "directionVelocityMinScale", 1);
    d.rotation0 = curve(e->get("rotation0"), 3, {0, 0, 0}, true);
    d.bOrbital = curve(e->get("birthOrbitalVelocity"), 3, {0, 0, 0});
    d.bRot = curve(e->get("birthRotation0"), 3, {0, 0, 0});
    d.bRotVel = curve(e->get("birthRotationalVelocity0"), 3, {0, 0, 0});
    d.bRotAcc = curve(e->get("birthRotationalAcceleration"), 3, {0, 0, 0});
    d.scale0 = curve(e->get("scale0"), 3, {1, 1, 1});
    d.bScale = curve(e->get("birthScale0"), 3, {1, 1, 1});
    d.color = curve(e->get("Color"), 4, {1, 1, 1, 1});
    d.bColor = curve(e->get("birthColor"), 4, {1, 1, 1, 1});
    jnums(e->get("modulationFactor"), d.modulation, 4);
    d.uv = read_layer(e, false, nullptr);
    d.uv.present = true;
    if (e->get("textureMult")) d.mult = read_layer(e, true, &d.uv);
    d.uvMode = (int)jf(e, "uvMode", 0);
    d.blend = (int)jf(e, "blendMode", 0);
    d.pass = (int)jf(e, "pass", 0);
    d.misc = (int)jf(e, "miscRenderFlags", 0);
    d.ground = jb(e, "isGroundLayer");
    d.alphaRef = jf(e, "alphaRef", 5) / 255.0f;
    d.stencilMode = (int)jf(e, "stencilMode", 0);
    d.stencilRef = d.stencilMode ? (int)jf(e, "stencilRef", 0) : 0;
    d.cull = !jb(e, "disableBackfaceCull");

    const J* prim = e->get("primitive");
    std::string pt = prim ? prim->type() : "";
    if (pt.empty() || pt == "VfxPrimitiveCameraQuad" || pt == "VfxPrimitiveCameraUnitQuad") d.prim = P_QUAD;
    else if (pt == "VfxPrimitiveArbitraryQuad") d.prim = P_ARB;
    else if (pt == "VfxPrimitiveRay") d.prim = P_RAY;
    else if (pt == "VfxPrimitiveMesh") d.prim = P_MESH;
    else if (pt == "VfxPrimitiveAttachedMesh") d.prim = P_ATTACHED;
    else if (pt == "VfxPrimitiveBeam") d.prim = P_BEAM;
    else if (pt == "VfxPrimitiveCameraTrail" || pt == "VfxPrimitiveArbitraryTrail") d.prim = P_TRAIL;
    else if (pt == "VfxPrimitivePlanarProjection") { d.prim = P_PLANAR; d.ground = true; }   // a decal on the floor
    else d.prim = P_NONE;
    if (prim) {
        if (const J* m = prim->get("mMesh")) {
            d.mesh = jmesh(m, "mSimpleMeshName");
            if (const J* sm = m->get("mSubmeshesToDraw")) for (auto& x : sm->a) d.submeshes.push_back(hash_of(x.s));
        }
        if (const J* b = prim->get("mBeam")) {
            jnums(b->get("mLocalSpaceSourceOffset"), d.beamSrc, 3);
            jnums(b->get("mLocalSpaceTargetOffset"), d.beamDst, 3);
            d.beamSegments = std::max(1, (int)jf(b, "mSegments", 1));
            d.beamTiling = curve(b->get("mBirthTilingSize"), 3, {0, 0, 0});
            d.beamColorDist = curve(b->get("mAnimatedColorWithDistance"), 4, {1, 1, 1, 1});
            d.beamColorBound = jb(b, "mIsColorBindedWithDistance");
        }
        const J* pj = prim->get("mProjection");
        d.projColor = curve(pj ? pj->get("colorModulate") : nullptr, 4, {1, 1, 1, 1});
        // (unread before: Milio's warm ground glow under his backpack fire was drawn as a full-white disc)
    }
    if (d.prim == P_TRAIL && prim) {
        d.trailArb = pt == "VfxPrimitiveArbitraryTrail";
        if (const J* t = prim->get("mTrail")) {
            d.trailCutoff = jf(t, "mCutoff", 0);
            d.trailTiling = curve(t->get("mBirthTilingSize"), 3, {0, 0, 0});
        } else d.trailTiling = curve(nullptr, 3, {0, 0, 0});
    }
    if (d.prim == P_NONE) d.disabled = true;   // camera segment beams (Xerath Q's crackle): not drawn yet

    if (const J* p = e->get("paletteDefinition")) {
        d.paletteTex = jtex(p, "paletteTexture");
        d.paletteCount = (int)jf(p, "paletteCount", 1);
        d.palette = d.paletteTex >= 0 && d.paletteCount > 0;
        Curve mix = curve(p->get("palleteSrcMixColor"), 4, {0.299f, 0.587f, 0.114f, 0});
        mix.sample(0, d.paletteMix);
        Curve sel = curve(p->get("paletteSelector"), 3, {0, 0, 0});
        d.paletteRow = (sel.s1(0) + 0.5f) / std::max(1, d.paletteCount);
        d.paletteScrollU = curve(p->get("paletteUOffsetCurve"), 1, {0});
        d.paletteScrollV = curve(p->get("paletteVOffsetCurve"), 1, {0});
        d.paletteAddress = (int)jf(p, "paletteTextureAddressMode", 1);
    }
    d.rampTex = jtex(e, "particleColorTexture");
    d.lookupX = (int)jf(e, "colorLookUpTypeX", 1);
    d.lookupY = (int)jf(e, "colorLookUpTypeY", 0);
    jnums(e->get("colorLookUpOffsets"), d.lookupOff, 2);
    jnums(e->get("colorLookUpScales"), d.lookupScale, 2);
    if (const J* er = e->get("alphaErosionDefinition")) {
        d.erosion = true;
        d.erosionTex = jtex(er, "erosionMapName");
        int authored = (int)jf(er, "erosionMapAddressMode", 2);
        static const int SAMPLER[4] = {0, 2, 1, 3};   // the sampler's enum swaps mirror and clamp
        d.erosionAddress = SAMPLER[std::min(std::max(authored, 0), 3)];
        Curve mix = curve(er->get("erosionMapChannelMixer"), 4, {0, 0, 0, 1});
        mix.sample(0, d.erosionMix);
        d.erosionDrive = curve(er->get("erosionDriveCurve"), 1, {1});
        d.featherIn = jf(er, "erosionFeatherIn", 0.1f);
        d.featherOut = jf(er, "erosionFeatherOut", 0.1f);
        d.sliceWidth = jf(er, "erosionSliceWidth", 1.5f);
    }
    if (const J* ds = e->get("distortionDefinition")) {
        d.distort = true;
        d.distortion = jf(ds, "distortion", 0);
        d.normalTex = jtex(ds, "normalMapTexture");
    }
    if (const J* fc = e->get("fieldCollectionDefinition")) {
        if (const J* l = fc->get("fieldAccelerationDefinitions")) for (auto& x : l->a) {
            FieldDef f; f.kind = FieldDef::ACCEL; f.accel = curve(x.get("acceleration"), 3, {0, 0, 0}); f.local = jb(&x, "isLocalSpace"); d.fields.push_back(f);
        }
        if (const J* l = fc->get("fieldAttractionDefinitions")) for (auto& x : l->a) {
            FieldDef f; f.kind = FieldDef::ATTRACT; f.pos = curve(x.get("Position"), 3, {0, 0, 0});
            f.accel = curve(x.get("acceleration"), 1, {0}); f.radius = curve(x.get("radius"), 1, {0}); d.fields.push_back(f);
        }
        if (const J* l = fc->get("fieldNoiseDefinitions")) for (auto& x : l->a) {
            FieldDef f; f.kind = FieldDef::NOISE; f.pos = curve(x.get("Position"), 3, {0, 0, 0});
            f.radius = curve(x.get("radius"), 1, {0}); f.freq = curve(x.get("frequency"), 1, {0});
            f.delta = curve(x.get("velocityDelta"), 1, {0}); jnums(x.get("axisFraction"), f.axes, 3); d.fields.push_back(f);
        }
        if (const J* l = fc->get("fieldDragDefinitions")) for (auto& x : l->a) {
            FieldDef f; f.kind = FieldDef::DRAG; f.pos = curve(x.get("Position"), 3, {0, 0, 0});
            f.strength = curve(x.get("strength"), 1, {0}); f.radius = curve(x.get("radius"), 1, {0}); d.fields.push_back(f);
        }
        if (const J* l = fc->get("fieldOrbitalDefinitions")) for (auto& x : l->a) {
            FieldDef f; f.kind = FieldDef::ORBIT; f.dir = curve(x.get("direction"), 3, {0, 1, 0}); f.local = jb(&x, "isLocalSpace"); d.fields.push_back(f);
        }
    }
}

static int blend_rank(int b) { static const int R[9] = {1, 2, 1, 0, 2, 2, 2, 2, 3}; return (b >= 0 && b < 9) ? R[b] : 1; }

// =================================================================================================
// The pak: systems, textures, meshes, joints, animation events
// =================================================================================================
struct Tex { int w = 0, h = 0; std::vector<uint8_t> rgba; GLuint gl = 0; };
struct MeshVert { float p[3], uv[2]; uint8_t c[4]; };
struct Mesh { std::vector<MeshVert> v; std::vector<float> area; float total = 0; };   // triangle list
struct Joint { uint32_t hash; std::string name; float bind[12]; };
struct AnimEvent { std::string anim, key; float start; uint32_t bone, target; bool scaleSpeed, kill; };

static std::vector<SysDef> g_sys;
static std::unordered_map<std::string, int> g_by_path;
static std::unordered_map<std::string, std::string> g_resolver;   // effect key -> system path
static std::vector<Tex> g_tex;
static std::vector<Mesh> g_mesh;
static std::vector<Joint> g_joints;
static std::vector<uint32_t> g_submesh_hash;
static std::vector<AnimEvent> g_events;
static bool g_loaded = false;

static void build_order(SysDef& s) {
    s.order.resize(s.ems.size());
    for (size_t i = 0; i < s.ems.size(); i++) s.order[i] = (int)i;
    std::stable_sort(s.order.begin(), s.order.end(), [&](int a, int b) {
        const EmDef& l = s.ems[a]; const EmDef& r = s.ems[b];
        if (l.ground != r.ground) return l.ground;
        if (l.pass != r.pass) return l.pass < r.pass;
        if (blend_rank(l.blend) != blend_rank(r.blend)) return blend_rank(l.blend) < blend_rank(r.blend);
        if (l.misc != r.misc) return l.misc < r.misc;
        return a < b;
    });
}

bool vfx_load(const char* path) {
    g_loaded = false;
    FILE* f = fopen(path, "rb");
    if (!f) { vlog("vfx: no effect file %s", path); return false; }
    char magic[4]; uint32_t ver = 0, jl = 0;
    bool ok = fread(magic, 1, 4, f) == 4 && memcmp(magic, "ILVX", 4) == 0 && fread(&ver, 4, 1, f) == 1 && ver == 1 &&
              fread(&jl, 4, 1, f) == 1;
    std::string js(ok ? jl : 0, '\0');
    ok = ok && fread(&js[0], 1, jl, f) == jl;
    J doc;
    if (ok) { JParser p{js.data(), js.data() + js.size()}; ok = p.parse(doc); }
    uint32_t nt = 0;
    std::vector<Tex> tex;
    if (ok && fread(&nt, 4, 1, f) == 1) {
        tex.resize(nt);
        for (auto& t : tex) {
            uint16_t wh[2];
            if (fread(wh, 2, 2, f) != 2) { ok = false; break; }
            t.w = wh[0]; t.h = wh[1];
            t.rgba.resize((size_t)t.w * t.h * 4);
            if (fread(t.rgba.data(), 1, t.rgba.size(), f) != t.rgba.size()) { ok = false; break; }
        }
    } else ok = false;
    uint32_t nm = 0;
    std::vector<Mesh> meshes;
    if (ok && fread(&nm, 4, 1, f) == 1) {
        meshes.resize(nm);
        for (auto& m : meshes) {
            uint32_t nv = 0;
            if (fread(&nv, 4, 1, f) != 1) { ok = false; break; }
            m.v.resize(nv);
            if (nv && fread(m.v.data(), sizeof(MeshVert), nv, f) != nv) { ok = false; break; }
            for (size_t i = 0; i + 2 < m.v.size(); i += 3) {
                const float* a = m.v[i].p; const float* b = m.v[i + 1].p; const float* c = m.v[i + 2].p;
                float e1[3] = {b[0] - a[0], b[1] - a[1], b[2] - a[2]}, e2[3] = {c[0] - a[0], c[1] - a[1], c[2] - a[2]};
                float n[3] = {e1[1] * e2[2] - e1[2] * e2[1], e1[2] * e2[0] - e1[0] * e2[2], e1[0] * e2[1] - e1[1] * e2[0]};
                m.total += sqrtf(n[0] * n[0] + n[1] * n[1] + n[2] * n[2]) * 0.5f;
                m.area.push_back(m.total);
            }
        }
    } else ok = false;
    fclose(f);
    if (!ok) { vlog("vfx: %s is damaged or from another version", path); return false; }

    for (auto& t : g_tex) if (t.gl) glDeleteTextures(1, &t.gl);
    g_tex.swap(tex); g_mesh.swap(meshes);
    g_sys.clear(); g_by_path.clear(); g_resolver.clear(); g_joints.clear(); g_events.clear(); g_submesh_hash.clear();
    if (const J* sys = doc.get("systems")) for (auto& kv : sys->o) {
        SysDef s;
        s.path = kv.first;
        const J& sj = kv.second;
        s.name = sj.get("particleName") ? sj.get("particleName")->s : kv.first;
        s.afterimage = jb(&sj, "mIsPoseAfterimage");
        if (const J* tr = sj.get("transform")) {
            if (tr->t == J::ARR && tr->a.size() == 4) {
                s.hasTransform = true;
                float m[16];
                for (int r = 0; r < 4; r++) for (int c = 0; c < 4; c++) m[r * 4 + c] = (float)tr->a[r].a[c].num();
                for (int r = 0; r < 3; r++) for (int c = 0; c < 3; c++) s.tb[r * 3 + c] = m[c * 4 + r];
                s.toff[0] = m[12]; s.toff[1] = m[13]; s.toff[2] = m[14];
            }
        }
        for (const char* list : {"complexEmitterDefinitionData", "simpleEmitterDefinitionData"}) {
            const J* l = sj.get(list);
            if (!l) continue;
            for (auto& e : l->a) {
                EmDef d;
                read_emitter(&e, d);
                d.index = (int)s.ems.size();
                s.ems.push_back(std::move(d));
            }
        }
        build_order(s);
        g_by_path[s.path] = (int)g_sys.size();
        g_sys.push_back(std::move(s));
    }
    if (const J* r = doc.get("resolver")) for (auto& kv : r->o) if (kv.second.t == J::STR) g_resolver[kv.first] = kv.second.s;
    if (const J* jl2 = doc.get("joints")) for (auto& j : jl2->a) {
        Joint jt;
        jt.name = j.get("name") ? j.get("name")->s : "";
        jt.hash = hash_of(j.get("hash") ? j.get("hash")->s : jt.name);
        jnums(j.get("bind"), jt.bind, 12);
        g_joints.push_back(jt);
    }
    if (const J* sm = doc.get("submeshes")) for (auto& h : sm->a) g_submesh_hash.push_back(hash_of(h.s));
    if (const J* ev = doc.get("events")) for (auto& e : ev->a) {
        AnimEvent a;
        a.anim = e.get("anim")->s; a.key = e.get("key")->s;
        a.start = (float)jf(&e, "start", 0);
        const J* b = e.get("bone"); a.bone = b && !b->s.empty() ? hash_of(b->s) : 0;
        const J* tb = e.get("target"); a.target = tb && !tb->s.empty() ? hash_of(tb->s) : 0;
        a.scaleSpeed = jb(&e, "scaleSpeed"); a.kill = jb(&e, "kill");
        g_events.push_back(a);
    }
    size_t ne = 0;
    for (auto& s : g_sys) ne += s.ems.size();
    vlog("vfx: loaded %s: %zu systems, %zu emitters, %zu textures, %zu meshes, %zu events", path, g_sys.size(), ne,
         g_tex.size(), g_mesh.size(), g_events.size());
    g_loaded = true;
    return true;
}

static int find_joint(const char* name) {
    if (!name || !*name) return -1;
    uint32_t h = hash_of(name);
    for (size_t i = 0; i < g_joints.size(); i++) if (g_joints[i].hash == h) return (int)i;
    return -1;
}
static int find_joint_hash(uint32_t h) {
    for (size_t i = 0; i < g_joints.size(); i++) if (g_joints[i].hash == h) return (int)i;
    return -1;
}
static const SysDef* resolve(const char* key) {
    auto it = g_resolver.find(key);
    std::string path = it != g_resolver.end() ? it->second : key;
    auto s = g_by_path.find(path);
    if (s == g_by_path.end()) {
        // a hashed key: try its fnv1a spelling
        char hk[16]; snprintf(hk, sizeof hk, "{%08x}", fnv1a(key));
        auto it2 = g_resolver.find(hk);
        if (it2 != g_resolver.end()) s = g_by_path.find(it2->second);
        if (s == g_by_path.end()) return nullptr;
    }
    return &g_sys[s->second];
}

// =================================================================================================
// 3x3 helpers (row-major; a basis's columns are its local axes)
// =================================================================================================
static void standing(const float* deg, float* o) {
    float cx = cosf(deg[0] * DEG), sx = sinf(deg[0] * DEG), cy = cosf(deg[1] * DEG), sy = sinf(deg[1] * DEG);
    float cz = cosf(deg[2] * DEG), sz = sinf(deg[2] * DEG);
    o[0] = cy * cz + sy * sx * sz; o[1] = -cy * sz + sy * sx * cz; o[2] = sy * cx;
    o[3] = cx * sz;                o[4] = cx * cz;                 o[5] = -sx;
    o[6] = -sy * cz + cy * sx * sz; o[7] = sy * sz + cy * sx * cz; o[8] = cy * cx;
}
static void mul3(const float* a, const float* b, float* o) {
    float r[9];
    for (int i = 0; i < 3; i++) for (int j = 0; j < 3; j++) r[i * 3 + j] = a[i * 3] * b[j] + a[i * 3 + 1] * b[3 + j] + a[i * 3 + 2] * b[6 + j];
    memcpy(o, r, sizeof r);
}
static void turn3(const float* m, float* v) {
    float x = v[0], y = v[1], z = v[2];
    v[0] = m[0] * x + m[1] * y + m[2] * z; v[1] = m[3] * x + m[4] * y + m[5] * z; v[2] = m[6] * x + m[7] * y + m[8] * z;
}
static void ident3(float* o) { static const float I[9] = {1, 0, 0, 0, 1, 0, 0, 0, 1}; memcpy(o, I, sizeof I); }
static void axis_angle(const float* ax, float rad, float* o) {
    float l = sqrtf(ax[0] * ax[0] + ax[1] * ax[1] + ax[2] * ax[2]);
    if (l == 0) { ident3(o); return; }
    float x = ax[0] / l, y = ax[1] / l, z = ax[2] / l, c = cosf(rad), s = sinf(rad), t = 1 - c;
    o[0] = t * x * x + c;     o[1] = t * x * y - s * z; o[2] = t * x * z + s * y;
    o[3] = t * x * y + s * z; o[4] = t * y * y + c;     o[5] = t * y * z - s * x;
    o[6] = t * x * z - s * y; o[7] = t * y * z + s * x; o[8] = t * z * z + c;
}
static void along(const float* d, float* o) {
    float l = sqrtf(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]);
    if (l == 0) { ident3(o); return; }
    float zx = d[0] / l, zy = d[1] / l, zz = d[2] / l;
    float xx = zz, xy = 0, xz = -zx, a = sqrtf(xx * xx + xz * xz);
    if (a < 1e-5f) { xx = 1; xz = 0; } else { xx /= a; xz /= a; }
    o[0] = xx; o[1] = zy * xz - zz * xy; o[2] = zx;
    o[3] = xy; o[4] = zz * xx - zx * xz; o[5] = zy;
    o[6] = xz; o[7] = zx * xy - zy * xx; o[8] = zz;
}
static void yaw3(float engine_yaw, float* o) {   // turns +Z to (sin, 0, cos)
    float c = cosf(engine_yaw), s = sinf(engine_yaw);
    o[0] = c; o[1] = 0; o[2] = s; o[3] = 0; o[4] = 1; o[5] = 0; o[6] = -s; o[7] = 0; o[8] = c;
}

// =================================================================================================
// Live systems
// =================================================================================================
struct UvState { float off[2], scroll[2], rotate, phase, frameRate; };
struct Particle {
    int em;
    uint32_t serial;
    float birth, life, lingerFrom;
    bool fresh;
    float pos[3], vel[3], bAcc[3], bDrag[3], bRot[3], rotVel[3], rotAcc[3], rot[3], bScale[3], orbital[3];
    float bColor[4];
    float frame[9];
    float anchor[3], bound[3], placed[3], drift[3], travel[3];
    float roll;
    bool childSpawned;   // its child systems started (memset to false at birth)
    UvState uv[2];
    float depth;   // for back-to-front sorting
};
struct NoiseClock { bool started = false; float last = 0; };
struct EmState {
    bool emitted = false, finishedSet = false;
    float lastSpawn = 0, finishedAt = 0;
    float frame[9], offset[3], position[3];
    std::vector<NoiseClock> noise;
};
struct System {
    int id;
    const SysDef* def;
    float age = 0, timescale = 1;
    bool stopped = false, follow = false, onGround = false, missile = false;
    bool event = false, claimed = false;   // started by the animation / then handed to Lua (claim_event)
    int bone = -1, targetBone = -1;
    float scale = 1, kpt = POINTS_PER_UNIT;      // Isaac points per League unit
    float x_pt = 0, y_pt = 0, height = 0, yaw = 0;
    bool hasTarget = false;
    float tx_pt = 0, ty_pt = 0, theight = 0;
    float origin[3] = {0, 0, 0}, prevOrigin[3] = {0, 0, 0}, moved[3] = {0, 0, 0}, target[3] = {0, 0, 0};
    float yawm[9];
    bool placedOnce = false;
    uint32_t serial = 0;
    bool snapped = false;                 // an after-image: the model's pose when the system started
    std::vector<float> snapPos;
    float snapX = 0, snapY = 0, snapYaw = 0, snapScale = 1;
    std::vector<EmState> es;
    std::vector<Particle> parts;
    int group = 0;                 // a stand-in for an empty system (stand_ins): the first one's id, which Lua holds
    bool turned = false;           // a missile's child: `turn` (its parent particle's own turn) is its frame, not the yaw
    float turn[9];
    int parentId = 0;              // a child system: the system and particle it rides (0: none)
    uint32_t parentSerial = 0;
    int childCount = 0;            // children this system has started (capped)
};
// child systems waiting to start: they're started after the frame's simulation loop, which they'd disturb
struct ChildSpawn { std::string key; float x_pt, y_pt, height, yaw, scale; int parentId; uint32_t serial; bool ride, turned; float turn[9]; };
static std::vector<ChildSpawn> g_child_queue;
static std::vector<std::unique_ptr<System>> g_live;
static int g_next_id = 1;
static float g_sp = sinf(56 * DEG), g_cp = cosf(56 * DEG);
static float g_map_ax = 1, g_map_bx = 0, g_map_ay = 1, g_map_by = 0;
// The room's scroll: where Isaac draws the world's origin (Isaac.WorldToScreen(0, 0), points), sent by Lua (vfxcam)
// before it places effects and each render. Effects are simulated in points relative to it, so a system and the
// particles it already emitted stay on their spot in the room while the camera moves; it is added back only when
// drawing. (They used to live in screen points: Aatrox W's chains slid with the view: Ryan, 2026-12-13.)
static float g_cam[2] = {0, 0};
void vfx_set_mapping(float ax, float bx, float ay, float by) { g_map_ax = ax; g_map_bx = bx; g_map_ay = ay; g_map_by = by; }

// The model as last seen (bones, mesh), for effects that ride it
static VfxModelFrame g_mf;
static std::vector<float> g_bone_pos;   // joints * 3, model space * skin scale
static std::vector<float> g_bone_rot;   // joints * 9, the joints' turns in model space (columns: their axes)

static void model_point_to_world(const System& s, const float* p_model_scaled, float* out) {
    // model space (League units, skin-scaled) -> this system's engine world
    float k = g_mf.scale / s.scale;
    float r[9]; yaw3(-g_mf.yaw, r);
    float v[3] = {p_model_scaled[0] * k, p_model_scaled[1] * k, p_model_scaled[2] * k};
    turn3(r, v);
    out[0] = -g_mf.x_pt / s.kpt + v[0];
    out[1] = v[1];
    out[2] = g_mf.y_pt / (g_sp * s.kpt) + v[2];
}
static void place_system(System& s) {
    if (s.follow && g_mf.valid) {
        if (s.bone >= 0 && s.bone < (int)g_bone_pos.size() / 3) model_point_to_world(s, &g_bone_pos[s.bone * 3], s.origin);
        else { float z[3] = {0, 0, 0}; model_point_to_world(s, z, s.origin); }
        s.origin[1] += s.height;
        yaw3(-g_mf.yaw, s.yawm);
        // on a joint, League's effects turn with it: Miss Fortune W's gun glows lie along her guns, Ekko's along his
        // sword, and attack swipes (on C_Buffbone_Glb_Layout_Loc) land in front instead of behind (Ryan, 2026-12-25)
        if (s.bone >= 0 && s.bone < (int)g_bone_rot.size() / 9) mul3(s.yawm, &g_bone_rot[s.bone * 9], s.yawm);
        if (s.targetBone >= 0 && s.targetBone < (int)g_bone_pos.size() / 3) { model_point_to_world(s, &g_bone_pos[s.targetBone * 3], s.target); s.hasTarget = true; }
    } else {
        s.origin[0] = -s.x_pt / s.kpt;
        s.origin[1] = s.height;
        s.origin[2] = s.y_pt / (g_sp * s.kpt);
        yaw3(-s.yaw, s.yawm);
        if (s.missile) {   // a missile's frame: +Y along the flight, +Z up (VFX_MISSILE). Xerath's auto-attack bolt
            // stood upright and vanished edge-on when fired sideways (Ryan, 2026-12-24). Up, not down: League puts the
            // missiles' ground glows and shadows at -Z (Ahri, Lux, Varus, Jinx W...), and they floated above them
            static const float PITCH[9] = {-1, 0, 0, 0, 0, 1, 0, 1, 0};
            mul3(s.yawm, PITCH, s.yawm);
        }
    }
    if (s.turned) memcpy(s.yawm, s.turn, sizeof s.yawm);
    if (s.hasTarget && !(s.follow && s.targetBone >= 0)) {
        s.target[0] = -s.tx_pt / s.kpt; s.target[1] = s.theight; s.target[2] = s.ty_pt / (g_sp * s.kpt);
    }
}

static System* find_sys(int id) {
    for (auto& s : g_live) if (s->id == id) return s.get();
    return nullptr;
}

// An effect key whose system has no emitters draws nothing: League keeps such placeholders for a script's choice or a
// skin's own version (Miss Fortune's E_Hit stands for E_Hit_Dirt / E_Hit_Water, Akali's E_Run for _Dust / _Snow /
// _Water, Riven's R_Buff for _Back / _L_Hand / _R_Hand). Play its named variants instead: a terrain choice takes the
// dirt one, anything else every variant except a sound, a child piece or a later stage.
static bool has_emitters(const SysDef* d) { if (!d) return false; for (auto& e : d->ems) if (!e.disabled) return true; return false; }
static const std::vector<std::string>& stand_ins(const std::string& key) {
    static std::unordered_map<std::string, std::vector<std::string>> cache;
    auto it = cache.find(key);
    if (it != cache.end()) return it->second;
    auto lower = [](std::string v) { for (auto& c : v) c = (char)tolower((unsigned char)c); return v; };
    std::string pre = lower(key) + "_";
    std::vector<std::string> all, ground;
    for (auto& kv : g_resolver) {
        std::string k = lower(kv.first);
        if (k.compare(0, pre.size(), pre) != 0 || !has_emitters(resolve(kv.first.c_str()))) continue;
        std::string rest = k.substr(pre.size());
        if (rest.find("sound") != std::string::npos || rest.find("child") != std::string::npos ||
            rest.find("finale") != std::string::npos || rest.find("explode") != std::string::npos) continue;
        if (rest == "dirt" || rest == "dust") ground.push_back(kv.first);
        else if (rest == "water" || rest == "snow" || rest == "grass") continue;
        else all.push_back(kv.first);
    }
    auto& out = cache[key];
    out = ground.empty() ? all : std::vector<std::string>{ground.front()};
    std::sort(out.begin(), out.end());
    if (out.size() > 4) out.resize(4);
    return out;
}
static int spawn_one(const SysDef* d, float x_pt, float y_pt, float yaw, float scale, int flags, float height,
                     const char* bone, float tx_pt, float ty_pt, float theight);
int vfx_spawn(const char* key, float x_pt, float y_pt, float yaw, float scale, int flags, float height,
              const char* bone, float tx_pt, float ty_pt, float theight) {
    if (!g_loaded) return 0;
    const SysDef* d = resolve(key);
    if (!d) { static int warned = 0; if (warned++ < 20) vlog("vfx: no system for effect key %s", key); return 0; }
    if (!has_emitters(d)) {
        int first = 0;
        for (auto& k : stand_ins(key)) {
            int id = spawn_one(resolve(k.c_str()), x_pt, y_pt, yaw, scale, flags, height, bone, tx_pt, ty_pt, theight);
            if (!first) first = id; else if (System* s = find_sys(id)) s->group = first;
        }
        return first;
    }
    return spawn_one(d, x_pt, y_pt, yaw, scale, flags, height, bone, tx_pt, ty_pt, theight);
}
static int spawn_one(const SysDef* d, float x_pt, float y_pt, float yaw, float scale, int flags, float height,
                     const char* bone, float tx_pt, float ty_pt, float theight) {
    if (!d) return 0;
    if (g_live.size() >= 400) g_live.erase(g_live.begin());   // child systems (queue_children) add many short ones
    auto s = std::make_unique<System>();
    s->id = g_next_id++;
    s->def = d;
    s->scale = scale > 0 ? scale : 1;
    s->kpt = POINTS_PER_UNIT * s->scale;
    s->x_pt = x_pt; s->y_pt = y_pt; s->yaw = yaw; s->height = height;
    s->follow = (flags & VFX_FOLLOW_MODEL) != 0;
    s->missile = (flags & VFX_MISSILE) != 0;
    s->bone = find_joint(bone);
    if (!std::isnan(tx_pt)) { s->hasTarget = true; s->tx_pt = tx_pt; s->ty_pt = ty_pt; s->theight = theight; }
    s->es.resize(d->ems.size());
    for (size_t i = 0; i < d->ems.size(); i++) s->es[i].noise.resize(d->ems[i].fields.size());
    place_system(*s);
    memcpy(s->prevOrigin, s->origin, sizeof s->origin);
    int id = s->id;
    g_live.push_back(std::move(s));
    return id;
}
// these act on the system and on the stand-ins started with it (System::group)
void vfx_move(int id, float x_pt, float y_pt, float yaw, bool has_target, float tx_pt, float ty_pt) {
    if (id <= 0) return;
    for (auto& s : g_live) if (s->id == id || s->group == id) {
        s->x_pt = x_pt; s->y_pt = y_pt; s->yaw = yaw;
        if (has_target) { s->hasTarget = true; s->tx_pt = tx_pt; s->ty_pt = ty_pt; }
    }
}
void vfx_set_height(int id, float height) { if (id > 0) for (auto& s : g_live) if (s->id == id || s->group == id) s->height = height; }
void vfx_stop(int id) { if (id > 0) for (auto& s : g_live) if (s->id == id || s->group == id) s->stopped = true; }
void vfx_kill(int id) {
    if (id <= 0) return;
    for (size_t i = 0; i < g_live.size();) { if (g_live[i]->id == id || g_live[i]->group == id) g_live.erase(g_live.begin() + i); else i++; }
}
void vfx_clear() { g_live.clear(); }
int vfx_live() { return (int)g_live.size(); }
// diagnostics for a harness: live particles in all, and those of emitters with something to draw (a texture or mesh)
int vfx_particles(int* drawable) {
    int n = 0, d = 0;
    for (auto& s : g_live) for (auto& p : s->parts) {
        n++;
        const EmDef& e = s->def->ems[p.em];
        if (e.uv.tex >= 0 || e.mesh >= 0) d++;
    }
    if (drawable) *drawable = d;
    return n;
}

// ---- spawn shapes ------------------------------------------------------------------------------
static void sample_shape(const Shape& sh, float phase, float* off, float* turn, bool& turned) {
    ident3(turn); turned = false;
    auto spin = [&](const float* ax, float rad) {
        if (rad == 0) return;
        float m[9]; axis_angle(ax, rad, m); mul3(m, turn, turn); turned = true;
    };
    static const float X[3] = {1, 0, 0}, Y[3] = {0, 1, 0}, Z[3] = {0, 0, 1};
    switch (sh.kind) {
    case Shape::POINT: memcpy(off, sh.offset, 12); return;
    case Shape::LEGACY: {
        float a[4] = {0, 0, 0, 0}, b[4] = {0, 0, 0, 0};
        sh.loff.draw(phase, g_rng, a); sh.ltrans.draw(phase, g_rng, b);
        for (int i = 0; i < 3; i++) off[i] = a[i] + b[i];
        size_t n = std::min(sh.angles.size(), sh.axes.size());
        for (size_t k = 0; k < n; k++) { float ang[4] = {0}; sh.angles[k].draw(phase, g_rng, ang); spin(sh.axes[k].data(), ang[0] * DEG); }
        break;
    }
    case Shape::BOX:
        off[0] = g_rng.range(-1, 1) * sh.size[0];
        off[1] = g_rng.range(-1, 1) * sh.size[1];
        off[2] = (sh.volume ? g_rng.range(-1, 1) : 1) * sh.size[2];
        if (!sh.volume) { spin(Y, floorf(g_rng.unit() * 4) * PI / 2); spin(Z, floorf(g_rng.unit() * 2) * PI / 2); }
        break;
    case Shape::CYL:
        off[0] = (sh.volume ? g_rng.range(-1, 1) : 1) * sh.radius;
        off[1] = g_rng.unit() * sh.height;
        off[2] = 0;
        spin(Y, g_rng.unit() * 2 * PI);
        break;
    case Shape::SPHERE:
        off[0] = (sh.volume ? g_rng.unit() : 1) * sh.radius; off[1] = 0; off[2] = 0;
        spin(Y, g_rng.unit() * 2 * PI); spin(Z, g_rng.unit() * 2 * PI);
        break;
    }
    (void)X;
    if (turned) turn3(turn, off);
}

static bool sample_mesh_surface(const Mesh& m, float* pos, float* nrm) {
    if (m.total < 1e-5f || m.area.empty()) return false;
    float pick = g_rng.unit() * m.total;
    size_t t = 0;
    while (t + 1 < m.area.size() && pick >= m.area[t]) t++;
    const float* a = m.v[t * 3].p; const float* b = m.v[t * 3 + 1].p; const float* c = m.v[t * 3 + 2].p;
    float u = g_rng.unit(), v = g_rng.unit();
    for (int i = 0; i < 3; i++) pos[i] = a[i] * (1 - u) * (1 - v) + b[i] * (1 - u) * v + c[i] * u;
    float e1[3] = {b[0] - a[0], b[1] - a[1], b[2] - a[2]}, e2[3] = {c[0] - a[0], c[1] - a[1], c[2] - a[2]};
    nrm[0] = e1[1] * e2[2] - e1[2] * e2[1]; nrm[1] = e1[2] * e2[0] - e1[0] * e2[2]; nrm[2] = e1[0] * e2[1] - e1[1] * e2[0];
    float l = sqrtf(nrm[0] * nrm[0] + nrm[1] * nrm[1] + nrm[2] * nrm[2]);
    if (l > 0) for (int i = 0; i < 3; i++) nrm[i] /= l;
    return true;
}

// ---- emission ------------------------------------------------------------------------------------
static void frame_into(const EmDef& e, EmState& st, const System& s) {
    float ov[9]; standing(e.rotOverride, ov);
    for (int r = 0; r < 3; r++) for (int c = 0; c < 3; c++) ov[r * 3 + c] *= e.scaleOverride[c];
    memcpy(st.offset, e.transOverride, 12);
    if (!e.localOrient) { memcpy(st.frame, ov, sizeof ov); return; }
    mul3(s.yawm, ov, st.frame);
    turn3(s.yawm, st.offset);
}

static void born_uv(Particle& p, const Layer& L, float phase, float chance, int which) {
    UvState& u = p.uv[which];
    float o[4] = {0, 0, 0, 0};
    L.birthOffset.drawShared(phase, chance, o); u.off[0] = o[0]; u.off[1] = o[1];
    L.birthScroll.drawShared(phase, chance, o); u.scroll[0] = o[0]; u.scroll[1] = o[1];
    L.birthRotate.drawShared(phase, chance, o); u.rotate = o[0];
    L.birthRate.drawShared(phase, chance, o);
    u.phase = L.randomStart ? chance * std::max(L.frames, 0) : 0;
    u.frameRate = L.rate * o[0];
}

static void emit(System& s, int ei, float dt) {
    const EmDef& e = s.def->ems[ei];
    EmState& st = s.es[ei];
    if (e.disabled) return;
    if (e.single && st.emitted) return;
    float now = s.age;
    if (s.stopped && now > e.stopWait()) return;
    float end = e.emissionEnd();
    if (now < e.tFirst || now >= end) return;
    float phase = e.phase(now);
    float rate = e.rate.s1(phase);
    for (auto& tb : e.rate.tabs) { float u = g_rng.unit(); if (tb.ch == 0) rate *= Curve::table(tb, u); }
    rate = std::max(rate, 0.0f);
    int count = std::min((int)((now - st.lastSpawn) * rate) & 0xffff, ((int)(rate * 0.33f) + 1) & 0xffff);
    if (!st.emitted) {
        if (count == 0) count = 1;
        if (e.single) count = std::max((int)rate & 0xffff, 1);
    }
    count = std::min(count, 1000);
    if (count <= 0) return;
    if (s.parts.size() > 4000) return;
    for (int b = 0; b < count; b++) {
        float chance = g_rng.unit();
        float share = (b + 1) / (float)count;
        Particle p;
        memset(&p, 0, sizeof p);
        p.em = ei;
        p.serial = s.serial++;
        p.birth = now - dt * (1 - share);
        p.fresh = true;
        p.lingerFrom = -1;
        p.roll = chance;
        float lt = e.life.s1(phase);
        for (auto& tb : e.life.tabs) { float u = g_rng.unit(); if (tb.ch == 0) lt *= Curve::table(tb, u); }
        p.life = lt < 0 ? INFINITY : lt;
        memcpy(p.frame, st.frame, sizeof p.frame);
        float base[3];
        for (int a = 0; a < 3; a++) { p.anchor[a] = s.origin[a] - s.moved[a] * (1 - share) + st.offset[a]; base[a] = st.position[a]; }
        float t4[4];
        e.bVel.draw(phase, g_rng, t4); memcpy(p.vel, t4, 12);
        e.bAcc.draw(phase, g_rng, t4); memcpy(p.bAcc, t4, 12);
        e.bRot.draw(phase, g_rng, t4); memcpy(p.bRot, t4, 12);
        e.bRotVel.draw(phase, g_rng, t4); memcpy(p.rotVel, t4, 12);
        e.bScale.draw(phase, g_rng, t4); memcpy(p.bScale, t4, 12);
        e.bRotAcc.draw(phase, g_rng, t4); memcpy(p.rotAcc, t4, 12);
        e.bDrag.draw(phase, g_rng, t4); memcpy(p.bDrag, t4, 12);
        e.bOrbital.draw(phase, g_rng, t4); memcpy(p.orbital, t4, 12);
        e.bColor.draw(phase, g_rng, p.bColor);
        float off[3], turn[9]; bool turned;
        sample_shape(e.shape, phase, off, turn, turned);
        if (e.emissionMesh >= 0 && e.emissionMesh < (int)g_mesh.size()) {
            float mp[3], mn[3];
            if (sample_mesh_surface(g_mesh[e.emissionMesh], mp, mn)) {
                for (int a = 0; a < 3; a++) base[a] += mp[a] * e.emissionMeshScale;
                if (e.emissionNormal) {
                    float lv = sqrtf(p.vel[0] * p.vel[0] + p.vel[1] * p.vel[1] + p.vel[2] * p.vel[2]);
                    float la = sqrtf(p.bAcc[0] * p.bAcc[0] + p.bAcc[1] * p.bAcc[1] + p.bAcc[2] * p.bAcc[2]);
                    for (int a = 0; a < 3; a++) { p.vel[a] = mn[a] * lv; p.bAcc[a] = mn[a] * la; }
                }
            }
        }
        if (turned) { turn3(turn, p.vel); turn3(turn, p.bAcc); }
        for (int a = 0; a < 3; a++) p.pos[a] = base[a] + off[a];
        born_uv(p, e.uv, phase, chance, 0);
        if (e.mult.present) born_uv(p, e.mult, phase, chance, 1);
        s.parts.push_back(p);
    }
    st.emitted = true;
    st.lastSpawn = now;
}

static bool emitter_finished(const EmDef& e, const EmState& st, const System& s) {
    if (e.single && st.emitted && st.lastSpawn < s.age) return true;
    if (s.stopped) return s.age > e.stopWait();
    return s.age > e.emissionEnd();
}

static void settle(System& s, int ei) {
    const EmDef& e = s.def->ems[ei];
    EmState& st = s.es[ei];
    int kind = e.lingerType;
    if (kind == 3) return;
    if (!s.stopped && kind != 2) return;
    if (!emitter_finished(e, st, s)) return;
    bool capped = kind == 0;
    if (!capped && st.finishedSet) return;
    if (!st.finishedSet) { st.finishedSet = true; st.finishedAt = s.age; }
    float secs = e.lingerSeconds();
    for (auto& p : s.parts) {
        if (p.em != ei) continue;
        if (p.lingerFrom < 0) p.lingerFrom = st.finishedAt;
        p.life = capped ? std::min(p.life, secs) : s.age - p.birth + secs;
    }
}

// ---- integration -------------------------------------------------------------------------------
static float age01(const Particle& p, float now) { return p.life > 0 ? std::min(std::max((now - p.birth) / p.life, 0.0f), 1.0f) : 1; }

static bool orbit_of(const Particle& p, float age, float* m) {
    if (p.orbital[0] == 0 && p.orbital[1] == 0 && p.orbital[2] == 0) return false;
    float d[3] = {p.orbital[0] * age / DEG, p.orbital[1] * age / DEG, p.orbital[2] * age / DEG};
    standing(d, m);
    return true;
}

// a particle's place in its system's engine world (as look_of places it)
static void particle_world(const System& s, const EmDef& e, const Particle& p, float* out) {
    float pl[3] = {p.placed[0], p.placed[1], p.placed[2]};
    if (!e.particleLocal) turn3(p.frame, pl);
    for (int a = 0; a < 3; a++) out[a] = pl[a] + p.anchor[a] + p.bound[a];
}
// a particle's own turn in the engine world (its basis in look_of)
static void particle_basis(const System& s, const EmDef& e, const Particle& p, float* out) {
    float own[9]; standing(p.rot, own);
    if (e.particleLocal) mul3(s.yawm, own, own);
    float om[9];
    if (orbit_of(p, s.age - p.birth, om)) mul3(om, own, own);
    if (s.def->hasTransform) mul3(s.def->tb, own, own);
    if (e.directionOriented && (e.prim == P_ARB || e.prim == P_MESH || e.prim == P_ATTACHED) &&
        (p.drift[0] != 0 || p.drift[1] != 0 || p.drift[2] != 0)) { float al[9]; along(p.drift, al); mul3(al, own, own); }
    if (!e.particleLocal) mul3(p.frame, own, out); else memcpy(out, own, sizeof own);
}
// Irelia R's blades each carry a 1000 long glow League shrinks to the blade: turned flat at full size it is a white wall
static bool bound_sized(const SysDef* d) { if (d) for (auto& e : d->ems) if (e.boundSized) return true; return false; }
// A missile's children take the particle's own turn: Miss Fortune R's bullets lay their flames along the flight with
// it, and Nami R's unseen carriers stand their splashes upright. With the yaw alone the flames lay across the flight.
static void queue_children(System& s, const EmDef& e, const Particle& p, bool ride) {
    if (e.children.empty() || s.childCount >= 96) return;
    float w[3]; particle_world(s, e, p, w);
    bool turned = (s.missile || s.turned) && !e.childOnBone;
    float turn[9] = {1, 0, 0, 0, 1, 0, 0, 0, 1};
    if (turned) particle_basis(s, e, p, turn);
    for (auto& k : e.children) {
        if (s.childCount++ >= 96) break;
        g_child_queue.push_back({k, -w[0] * s.kpt, w[2] * g_sp * s.kpt, w[1], s.follow ? g_mf.yaw : s.yaw, s.scale, s.id, p.serial, ride, turned && !bound_sized(resolve(k.c_str())), {}});
        memcpy(g_child_queue.back().turn, turn, sizeof turn);
    }
}

static void step_system(System& s, float dt) {
    const SysDef& d = *s.def;
    s.age += dt;
    place_system(s);
    for (int a = 0; a < 3; a++) { s.moved[a] = s.placedOnce ? s.origin[a] - s.prevOrigin[a] : 0; s.prevOrigin[a] = s.origin[a]; }
    s.placedOnce = true;
    for (size_t i = 0; i < d.ems.size(); i++) {
        frame_into(d.ems[i], s.es[i], s);
        float pos[4]; d.ems[i].emitterPos.sample(d.ems[i].phase(s.age), pos);
        memcpy(s.es[i].position, pos, 12);
    }
    for (size_t i = 0; i < d.ems.size(); i++) emit(s, (int)i, dt);
    for (size_t i = 0; i < d.ems.size(); i++) settle(s, (int)i);

    // force fields, sampled once a step per emitter
    struct Noise { float centre[3], radius, delta; const float* axes; int kicks; };
    struct Reach { float centre[3], strength, radius; };
    struct Fields { float accel[3]; std::vector<Reach> attract, drag; std::vector<Noise> noise; std::vector<std::array<float, 3>> orbit; bool any = false; };
    std::vector<Fields> fs(d.ems.size());
    for (size_t i = 0; i < d.ems.size(); i++) {
        const EmDef& e = d.ems[i];
        if (e.fields.empty()) continue;
        Fields& F = fs[i];
        F.any = true;
        F.accel[0] = F.accel[1] = F.accel[2] = 0;
        float ph = e.phase(s.age);
        for (size_t k = 0; k < e.fields.size(); k++) {
            const FieldDef& f = e.fields[k];
            float c[4] = {0, 0, 0, 0};
            switch (f.kind) {
            case FieldDef::ACCEL: f.accel.sample(ph, c); if (f.local && e.localOrient) turn3(s.yawm, c); for (int a = 0; a < 3; a++) F.accel[a] += c[a]; break;
            case FieldDef::ATTRACT: { Reach r; f.pos.sample(ph, c); memcpy(r.centre, c, 12); r.strength = f.accel.s1(ph); r.radius = f.radius.s1(ph); F.attract.push_back(r); break; }
            case FieldDef::DRAG: { Reach r; f.pos.sample(ph, c); memcpy(r.centre, c, 12); r.strength = f.strength.s1(ph); r.radius = f.radius.s1(ph); F.drag.push_back(r); break; }
            case FieldDef::NOISE: {
                Noise n; f.pos.sample(ph, c); memcpy(n.centre, c, 12);
                n.radius = f.radius.s1(ph); n.delta = f.delta.s1(ph); n.axes = f.axes;
                NoiseClock& clk = s.es[i].noise[k];
                float rate = f.freq.s1(ph);
                int owed = !clk.started ? 1 : std::max((int)(rate * s.age) - (int)(rate * clk.last), 0);
                if (owed > 0) { clk.started = true; clk.last = s.age; }
                n.kicks = std::min(owed, 256);
                F.noise.push_back(n);
                break;
            }
            case FieldDef::ORBIT: {
                f.dir.sample(ph, c); if (f.local && e.localOrient) turn3(s.yawm, c);
                float l = sqrtf(c[0] * c[0] + c[1] * c[1] + c[2] * c[2]);
                if (l > 0) F.orbit.push_back({c[0] / l, c[1] / l, c[2] / l});
                break;
            }
            }
        }
    }

    float now = s.age;
    for (size_t pi = 0; pi < s.parts.size();) {
        Particle& p = s.parts[pi];
        float age = now - p.birth;
        if (age >= p.life) {
            if (d.ems[p.em].childOnDeath) queue_children(s, d.ems[p.em], p, false);
            s.parts[pi] = s.parts.back(); s.parts.pop_back(); continue;
        }
        const EmDef& e = d.ems[p.em];
        float pdt = p.fresh ? 0 : dt;
        float th = age01(p, now);
        float acc[4] = {0, 0, 0, 0}, vel[4] = {0, 0, 0, 0}, drg[4] = {0, 0, 0, 0};
        e.acc.sample(th, acc); e.acc.flicker(g_rng, acc);
        float kept[3], moving[3];
        for (int a = 0; a < 3; a++) kept[a] = p.vel[a] + (p.bAcc[a] + acc[a]) * pdt;
        e.vel.sample(th, vel); e.vel.flicker(g_rng, vel);
        for (int a = 0; a < 3; a++) moving[a] = kept[a] + vel[a];
        e.drag.sample(th, drg); e.drag.flicker(g_rng, drg);
        for (int a = 0; a < 3; a++) {
            float dd = drg[a] + p.bDrag[a];
            if (dd == 0) continue;
            float m = moving[a], ch = -dd * m * pdt;
            if ((m + ch) * m < 0) ch = -m;
            moving[a] += ch; kept[a] += ch;
        }
        if (fs[p.em].any) {
            Fields& F = fs[p.em];
            float before[3] = {moving[0], moving[1], moving[2]};
            float* v = moving; const float* at = p.pos;
            for (int a = 0; a < 3; a++) v[a] += F.accel[a] * pdt;
            auto within = [&](const float* c, float r) { float dx = c[0] - at[0], dy = c[1] - at[1], dz = c[2] - at[2]; float q = dx * dx + dy * dy + dz * dz; return q <= r * r ? q : -1.0f; };
            for (auto& r : F.attract) { float q = within(r.centre, r.radius); if (q < 0) continue; float sc = r.strength * pdt / sqrtf(std::max(q, 1.0f)); for (int a = 0; a < 3; a++) v[a] += (r.centre[a] - at[a]) * sc; }
            for (auto& n : F.noise) {
                if (n.kicks == 0 || within(n.centre, n.radius) < 0) continue;
                for (int k = 0; k < n.kicks; k++) {
                    float dir[3] = {g_rng.range(-1, 1), g_rng.range(-1, 1), g_rng.range(-1, 1)};
                    float l = sqrtf(dir[0] * dir[0] + dir[1] * dir[1] + dir[2] * dir[2]);
                    if (l > 1e-6f) for (int a = 0; a < 3; a++) dir[a] /= l;
                    for (int a = 0; a < 3; a++) v[a] += dir[a] * n.delta * n.axes[a];
                }
            }
            for (auto& r : F.drag) { if (within(r.centre, r.radius) < 0) continue; float k2 = std::max(1 - r.strength * pdt, 0.0f); for (int a = 0; a < 3; a++) v[a] *= k2; }
            for (auto& ax : F.orbit) {
                float al = v[0] * ax[0] + v[1] * ax[1] + v[2] * ax[2];
                float px = v[0] - al * ax[0], py = v[1] - al * ax[1], pz = v[2] - al * ax[2];
                float sp = sqrtf(px * px + py * py + pz * pz);
                if (sp <= 0.001f) continue;
                float dx = at[0], dy = at[1], dz = at[2], rr = sqrtf(dx * dx + dy * dy + dz * dz);
                if (rr == 0) continue;
                dx /= rr; dy /= rr; dz /= rr;
                if (fabsf(1 - (ax[0] * dx + ax[1] * dy + ax[2] * dz)) <= 1e-4f) continue;
                float tx = dy * ax[2] - dz * ax[1], ty = dz * ax[0] - dx * ax[2], tz = dx * ax[1] - dy * ax[0];
                float tl = sqrtf(tx * tx + ty * ty + tz * tz);
                if (tl == 0) continue;
                float sc = sp / tl; if (tx * px + ty * py + tz * pz < 0) sc = -sc;
                v[0] = al * ax[0] + tx * sc; v[1] = al * ax[1] + ty * sc; v[2] = al * ax[2] + tz * sc;
            }
            for (int a = 0; a < 3; a++) kept[a] += moving[a] - before[a];
        }
        for (int a = 0; a < 3; a++) { p.vel[a] = kept[a]; p.pos[a] += moving[a] * pdt; }
        // turn
        for (int a = 0; a < 3; a++) p.rot[a] = p.bRot[a] + age * (p.rotVel[a] + 0.5f * age * p.rotAcc[a]);
        if (e.rotationEnabled && std::isfinite(p.life)) {
            float r0[4] = {0, 0, 0, 0}; e.rotation0.integrated(th, 1, r0);
            for (int a = 0; a < 3; a++) p.rot[a] += r0[a] * 60.0f * p.life;
        }
        // place
        float placed[3] = {p.pos[0], p.pos[1], p.pos[2]};
        if (e.particleLocal) turn3(s.yawm, placed);
        float om[9];
        if (orbit_of(p, age, om)) turn3(om, placed);
        if (d.hasTransform) { turn3(d.tb, placed); for (int a = 0; a < 3; a++) placed[a] += d.toff[a]; }
        for (int a = 0; a < 3; a++) { p.drift[a] = pdt > 0 ? (placed[a] - p.placed[a]) / pdt : 0; p.placed[a] = placed[a]; }
        // carry
        float travel[3] = {p.drift[0], p.drift[1], p.drift[2]};
        if (!e.particleLocal) turn3(p.frame, travel);
        float w = pdt > 0 ? e.bindWeight.s1(th) : 0;
        for (int a = 0; a < 3; a++) {
            if (w > 0) { p.bound[a] += w * s.moved[a]; travel[a] += w * s.moved[a] / pdt; }
            p.travel[a] = travel[a];
        }
        p.fresh = false;
        if (!p.childSpawned && !e.childOnDeath && !e.children.empty()) { p.childSpawned = true; queue_children(s, e, p, true); }
        pi++;
    }
}

static bool system_done(const System& s) {
    if (!s.parts.empty()) return false;
    if (s.age > 120) return true;
    for (size_t i = 0; i < s.def->ems.size(); i++) {
        const EmDef& e = s.def->ems[i];
        if (e.disabled) continue;
        if (!emitter_finished(e, s.es[i], s) && !(e.single && s.es[i].emitted)) return false;
    }
    return true;
}

// =================================================================================================
// Per frame: the model's bones, animation events, simulation
// =================================================================================================
static std::string g_last_anim;
static float g_last_anim_t = 0, g_anim_speed = 1;

// League starts many cast effects from the animation, and the kits start the same ones: one copy shows, on the
// animation's joint and time, under the id the kit holds. Either can come first, a few frames apart.
static const float SAME_CAST = 0.6f;   // seconds
static int claim_event(const char* key) {   // the kit asks for an effect the animation has just started
    const SysDef* d = resolve(key);
    if (d) for (auto& s : g_live) if (s->event && !s->claimed && !s->stopped && s->def == d && s->age < SAME_CAST) { s->claimed = true; return s->id; }
    return 0;
}
static bool replace_kit_copy(System& ev) {   // the animation starts an effect the kit has just started
    size_t hit = g_live.size();
    for (size_t i = 0; i < g_live.size(); i++) {
        System& s = *g_live[i];
        if (&s == &ev || s.event || !s.follow || s.stopped || s.def != ev.def || s.age >= SAME_CAST) continue;
        if (hit == g_live.size() || s.bone == ev.bone) hit = i;
        if (s.bone == ev.bone) break;
    }
    if (hit == g_live.size()) return false;
    ev.id = g_live[hit]->id; ev.group = g_live[hit]->group; ev.claimed = true;
    g_live.erase(g_live.begin() + hit);
    return true;
}
static void fire_event(const AnimEvent& ev) {
    if (ev.kill) {
        for (auto& s : g_live) if (s->follow && s->def == resolve(ev.key.c_str())) s->stopped = true;
        return;
    }
    const SysDef* d = resolve(ev.key.c_str());
    if (!d) return;
    int bone = find_joint_hash(ev.bone);
    int id = vfx_spawn(ev.key.c_str(), g_mf.x_pt, g_mf.y_pt, g_mf.yaw, g_mf.scale, VFX_FOLLOW_MODEL, 0, "", NAN, 0, 0);
    if (System* s = find_sys(id)) {
        s->bone = bone;
        s->event = true;
        replace_kit_copy(*s);
        s->targetBone = ev.target ? find_joint_hash(ev.target) : -1;
        if (ev.scaleSpeed) s->timescale = g_anim_speed;
        place_system(*s);
        memcpy(s->prevOrigin, s->origin, sizeof s->origin);
    }
}

void vfx_frame(const VfxModelFrame& mf, double dt_in) {
    float dt = (float)std::min(std::max(dt_in, 0.0), 0.1);
    g_mf = mf;
    g_mf.x_pt -= g_cam[0]; g_mf.y_pt -= g_cam[1];   // the model's feet, relative to the room like the effects
    if (mf.pitch_rad > 0) { g_sp = sinf(mf.pitch_rad); g_cp = cosf(mf.pitch_rad); }
    if (mf.valid && mf.pose && mf.joints > 0) {
        int n = std::min(mf.joints, (int)g_joints.size());
        g_bone_pos.assign((size_t)n * 3, 0);
        g_bone_rot.assign((size_t)n * 9, 0);
        for (int j = 0; j < n; j++) {
            const float* M = mf.pose + j * 12;
            const float* B = g_joints[j].bind;
            for (int r = 0; r < 3; r++)
                g_bone_pos[j * 3 + r] = (M[r * 4] * B[3] + M[r * 4 + 1] * B[7] + M[r * 4 + 2] * B[11] + M[r * 4 + 3]) * mf.skin_scale;
            float* R = &g_bone_rot[j * 9];
            for (int c = 0; c < 3; c++) {
                float l = 0;
                for (int r = 0; r < 3; r++) { R[r * 3 + c] = M[r * 4] * B[c] + M[r * 4 + 1] * B[4 + c] + M[r * 4 + 2] * B[8 + c]; l += R[r * 3 + c] * R[r * 3 + c]; }
                l = l > 0 ? 1 / sqrtf(l) : 0;
                for (int r = 0; r < 3; r++) R[r * 3 + c] *= l;
            }
        }
        // animation events: an event fires when the drawn time crosses its start
        std::string anim = mf.anim ? mf.anim : "";
        float t = mf.anim_time;
        float len = mf.anim_len > 0 ? mf.anim_len : 1e9f;
        float cur = mf.anim_loop ? fmodf(std::max(t, 0.0f), len) : std::min(t, len);
        bool same = anim == g_last_anim;
        float prev = same ? g_last_anim_t : -1e-4f;
        if (same && dt > 0) {
            float adv = cur - prev;
            if (adv < 0 && mf.anim_loop) adv += len;
            if (adv >= 0 && adv < 2) g_anim_speed = std::max(0.05f, adv / dt);
        } else g_anim_speed = 1;
        for (auto& ev : g_events) {
            if (ev.anim != anim) continue;
            bool hit = (cur >= prev) ? (ev.start > prev && ev.start <= cur) : (ev.start > prev || ev.start <= cur);
            if (!same && ev.start <= cur && ev.start >= 0 && cur - ev.start < 0.25f) hit = true;
            if (!same && ev.start == 0) hit = true;
            if (hit) fire_event(ev);
        }
        g_last_anim = anim;
        g_last_anim_t = cur;
    }
    for (size_t i = 0; i < g_live.size();) {
        System& s = *g_live[i];
        if (s.def->afterimage && !s.snapped && mf.valid && mf.skin_pos) {
            s.snapped = true;
            s.snapPos.assign(mf.skin_pos, mf.skin_pos + mf.verts * 3);
            // g_mf, not mf: the feet relative to the room (g_cam taken off), as the draw adds g_cam back. With mf the
            // afterimage sat Isaac.WorldToScreen(0, 0) away from where he was (Ryan, 2026-12-18: Aatrox E off center)
            s.snapX = g_mf.x_pt; s.snapY = g_mf.y_pt; s.snapYaw = mf.yaw; s.snapScale = mf.scale;
        }
        if (s.parentId) {   // a child rides its parent's particle while that particle lives
            System* par = find_sys(s.parentId);
            const Particle* pp = nullptr;
            if (par) for (auto& q : par->parts) if (q.serial == s.parentSerial) { pp = &q; break; }
            if (pp) {
                float w[3]; particle_world(*par, par->def->ems[pp->em], *pp, w);
                s.x_pt = -w[0] * s.kpt; s.y_pt = w[2] * g_sp * s.kpt; s.height = w[1];
                if (s.turned) particle_basis(*par, par->def->ems[pp->em], *pp, s.turn);
            } else {
                // the particle is gone: League stops the child where it stood, and its particles last only as long as
                // their emitters' linger (none written: gone at once). It used to play out its full time, so Miss
                // Fortune's E bullets hung over the ground for most of a second (Ryan, 2026-12-24)
                s.parentId = 0;
                s.stopped = true;
            }
        }
        step_system(s, dt * s.timescale);
        if (system_done(s)) { g_live.erase(g_live.begin() + i); continue; }
        i++;
    }
    std::vector<ChildSpawn> q;
    q.swap(g_child_queue);
    for (auto& c : q) {
        int id = vfx_spawn(c.key.c_str(), c.x_pt, c.y_pt, c.yaw, c.scale, 0, c.height, "", NAN, 0, 0);
        if (id > 0) for (auto& cs : g_live) if (cs->id == id || cs->group == id) {   // with its stand-ins
            if (c.turned) { cs->turned = true; memcpy(cs->turn, c.turn, sizeof cs->turn); place_system(*cs); }
            if (c.ride && cs->id == id) { cs->parentId = c.parentId; cs->parentSerial = c.serial; }
        }
    }
}

// =================================================================================================
// GL
// =================================================================================================
typedef char GLchar_;
typedef GLuint (APIENTRY* PFN_CREATESHADER)(GLenum);
typedef void (APIENTRY* PFN_SHADERSOURCE)(GLuint, GLsizei, const GLchar_* const*, const GLint*);
typedef void (APIENTRY* PFN_COMPILESHADER)(GLuint);
typedef void (APIENTRY* PFN_GETSHADERIV)(GLuint, GLenum, GLint*);
typedef void (APIENTRY* PFN_GETLOG)(GLuint, GLsizei, GLsizei*, GLchar_*);
typedef GLuint (APIENTRY* PFN_CREATEPROGRAM)(void);
typedef void (APIENTRY* PFN_ATTACH)(GLuint, GLuint);
typedef void (APIENTRY* PFN_BINDATTRIB)(GLuint, GLuint, const GLchar_*);
typedef void (APIENTRY* PFN_LINK)(GLuint);
typedef void (APIENTRY* PFN_USEPROGRAM)(GLuint);
typedef GLint (APIENTRY* PFN_GETUNIFORM)(GLuint, const GLchar_*);
typedef void (APIENTRY* PFN_UNIFORM1I)(GLint, GLint);
typedef void (APIENTRY* PFN_UNIFORM1F)(GLint, GLfloat);
typedef void (APIENTRY* PFN_UNIFORM2F)(GLint, GLfloat, GLfloat);
typedef void (APIENTRY* PFN_UNIFORM4F)(GLint, GLfloat, GLfloat, GLfloat, GLfloat);
typedef void (APIENTRY* PFN_ATTRIBPTR)(GLuint, GLint, GLenum, GLboolean, GLsizei, const void*);
typedef void (APIENTRY* PFN_ENABLEATTR)(GLuint);
typedef void (APIENTRY* PFN_ACTIVETEX)(GLenum);
typedef void (APIENTRY* PFN_BLENDSEP)(GLenum, GLenum, GLenum, GLenum);
typedef void (APIENTRY* PFN_BLENDEQ)(GLenum);
typedef void (APIENTRY* PFN_GENMIP)(GLenum);
static struct {
    PFN_CREATESHADER createShader; PFN_SHADERSOURCE shaderSource; PFN_COMPILESHADER compileShader;
    PFN_GETSHADERIV getShaderiv, getProgramiv; PFN_GETLOG shaderLog, programLog; PFN_CREATEPROGRAM createProgram;
    PFN_ATTACH attach; PFN_BINDATTRIB bindAttrib; PFN_LINK link; PFN_USEPROGRAM useProgram; PFN_GETUNIFORM uniform;
    PFN_UNIFORM1I u1i; PFN_UNIFORM1F u1f; PFN_UNIFORM2F u2f; PFN_UNIFORM4F u4f; PFN_ATTRIBPTR attribPtr;
    PFN_ENABLEATTR enableAttr, disableAttr; PFN_ACTIVETEX activeTex; PFN_BLENDSEP blendSep; PFN_BLENDEQ blendEq;
    PFN_GENMIP genMip;
} gl;
static VfxProcLoader g_proc = nullptr;
void vfx_set_proc_loader(VfxProcLoader fn) { g_proc = fn; }
static int g_gl_state = 0;   // 0 untried, 1 ok, -1 failed
static GLuint g_prog = 0, g_frame_tex = 0;
static int g_frame_w = 0, g_frame_h = 0;
static struct { GLint swapUv, map, mapMult, mapErosion, mapPalette, mapRamp, mapNormal, frameTex, hasMap, hasMult, lockAlpha,
    hasPalette, hasRamp, rampAtMult, erosion, hasErosionMap, distorts, subOut, cell, center, flip, address, cellM,
    centerM, flipM, addressM, paletteMix, paletteRow, paletteScroll, addressPalette, erosionMix, featherRate,
    sliceWidth, addressErosion, alphaRef, warp, viewport; } U;

static const char* VS = R"(#version 120
attribute vec2 aUv; attribute vec4 aCol; attribute vec3 aTurn; attribute vec4 aShift;
attribute vec3 aTurnM; attribute vec4 aShiftM; attribute vec3 aLook; attribute vec2 aBase;
varying vec2 vUv, vBase; varying vec4 vCol; varying vec3 vTurn; varying vec4 vShift; varying vec3 vTurnM; varying vec4 vShiftM;
varying vec3 vLook;
void main() {
  gl_Position = gl_ModelViewProjectionMatrix * gl_Vertex;
  vUv = aUv; vCol = aCol; vTurn = aTurn; vShift = aShift; vTurnM = aTurnM; vShiftM = aShiftM; vLook = aLook; vBase = aBase;
}
)";
static const char* FS = R"(#version 120
uniform sampler2D map, mapMult, mapErosion, mapPalette, mapRamp, mapNormal, frameTex;
uniform int swapUv;   // a beam: its UV transform runs (along, across), the texture is (across, along)
uniform int hasMap, hasMult, lockAlpha, hasPalette, hasRamp, rampAtMult, erosion, hasErosionMap, distorts, subOut;
uniform vec2 cell, center, flip; uniform int address;
uniform vec2 cellM, centerM, flipM; uniform int addressM;
uniform vec4 paletteMix; uniform float paletteRow; uniform vec2 paletteScroll; uniform int addressPalette;
uniform vec4 erosionMix; uniform vec2 featherRate; uniform float sliceWidth; uniform int addressErosion;
uniform float alphaRef, warp; uniform vec2 viewport;
varying vec2 vUv, vBase; varying vec4 vCol; varying vec3 vTurn; varying vec4 vShift; varying vec3 vTurnM; varying vec4 vShiftM;
varying vec3 vLook;
vec2 layerUv(vec2 uv, vec3 turn, vec4 shift, vec2 about, vec2 mirrored) {
  vec2 p = (uv - about) * turn.yz;
  float c = cos(turn.x), s = sin(turn.x);
  p = vec2(p.x * c - p.y * s, p.x * s + p.y * c) + about + shift.xy;
  return mix(p, 1.0 - p, mirrored);
}
vec4 fetch(sampler2D tex, vec2 placed, vec4 shift, vec2 size, int mode) {
  vec2 held;
  if (mode >= 2) held = clamp(placed, 0.0, 1.0);
  else if (mode == 1) { vec2 f = mod(placed, 2.0); held = 1.0 - abs(f - 1.0); }
  // repeat: a whole texture wraps in the sampler (GL_REPEAT). fract() here jumped from 1 back to 0 at a quad's edge,
  // the derivative spike picked the smallest mip and left a 1-pixel frame of the texture's average colour around
  // every quad (the square around Kog'Maw during W). Only a flipbook cell, a part of the texture, needs fract.
  else held = (size.x >= 1.0 && size.y >= 1.0) ? placed : fract(placed);
  vec4 t = texture2D(tex, shift.zw + held * size);
  bool outside = any(lessThan(placed, vec2(0.0))) || any(greaterThan(placed, vec2(1.0)));
  return (mode == 3 && outside) ? vec4(0.0) : t;
}
void main() {
  vec4 texel = vec4(0.0);
  vec2 placed = layerUv(vUv, vTurn, vShift, center, flip);
  if (swapUv == 1) placed = placed.yx;
  if (hasMap == 1) {
    texel = fetch(map, placed, vShift, cell, address);
    if (lockAlpha == 1) texel.a = texture2D(map, swapUv == 1 ? vBase.yx : vBase).a;
    else if (lockAlpha == 2) {
      vec2 h = vUv * vTurn.yz;
      float c = cos(vTurn.x), s = sin(vTurn.x);
      h = vec2(h.x * c - h.y * s, h.x * s + h.y * c);
      texel.a = fetch(map, mix(h, 1.0 - h, flip), vec4(0.0), vec2(1.0), address).a;
    }
  }
  float share = 1.0;
  if (erosion == 1) {
    vec4 rd = hasErosionMap == 1 ? fetch(mapErosion, vShift.zw + placed * cell, vec4(0.0), vec2(1.0), addressErosion) : vec4(1.0);
    float val = clamp(dot(rd, erosionMix), 0.0, 1.0);
    float upper = clamp((vLook.z - val + sliceWidth) * featherRate.x, 0.0, 1.0);
    float lower = clamp((vLook.z - val) * featherRate.y, 0.0, 1.0);
    share = upper - lower;
  }
  // a beam's mult layer is its mask over the whole beam (Xerath Q's teardrop): untiled, so it doesn't end mid-repeat
  vec2 atMult = layerUv(swapUv == 1 ? vBase : vUv, vTurnM, vShiftM, centerM, flipM);
  if (swapUv == 1) atMult = atMult.yx;
  if (hasPalette == 1) {
    vec2 at = vec2(clamp(dot(texel, paletteMix), 0.0, 1.0), paletteRow) + paletteScroll;
    texel.rgb = fetch(mapPalette, at, vec4(0.0), vec2(1.0), addressPalette).rgb;
  }
  if (hasRamp == 1) texel *= texture2D(mapRamp, rampAtMult == 1 ? vShiftM.zw + atMult * cellM : vLook.xy);
  if (hasMult == 1) texel *= fetch(mapMult, atMult, vShiftM, cellM, addressM);
  texel.a *= share;
  vec4 lit = texel * vCol;
  if (lit.a < alphaRef) discard;
  if (distorts == 1) {
    vec4 n = texture2D(mapNormal, fract(placed));
    float shown = lit.a * n.a;
    vec2 push = (n.xy * 2.0 - 1.0) * warp * shown * vec2(viewport.y / viewport.x, 1.0);
    vec2 taken = clamp(gl_FragCoord.xy / viewport + push, 0.0, 1.0);
    gl_FragColor = vec4(texture2D(frameTex, taken).rgb, shown);
    return;
  }
  if (subOut == 1) lit.a = dot(lit.rgb, vec3(1.0 / 3.0));
  gl_FragColor = lit;
}
)";

enum { A_UV = 1, A_COL, A_TURN, A_SHIFT, A_TURNM, A_SHIFTM, A_LOOK, A_BASE };

static bool init_gl() {
    if (!g_proc) return false;
#define LOADGL(f, n) gl.f = (decltype(gl.f))g_proc(n); if (!gl.f) { vlog("vfx: missing GL entry point %s", n); return false; }
    LOADGL(createShader, "glCreateShader"); LOADGL(shaderSource, "glShaderSource"); LOADGL(compileShader, "glCompileShader");
    LOADGL(getShaderiv, "glGetShaderiv"); LOADGL(getProgramiv, "glGetProgramiv"); LOADGL(shaderLog, "glGetShaderInfoLog");
    LOADGL(programLog, "glGetProgramInfoLog"); LOADGL(createProgram, "glCreateProgram"); LOADGL(attach, "glAttachShader");
    LOADGL(bindAttrib, "glBindAttribLocation"); LOADGL(link, "glLinkProgram"); LOADGL(useProgram, "glUseProgram");
    LOADGL(uniform, "glGetUniformLocation"); LOADGL(u1i, "glUniform1i"); LOADGL(u1f, "glUniform1f"); LOADGL(u2f, "glUniform2f");
    LOADGL(u4f, "glUniform4f"); LOADGL(attribPtr, "glVertexAttribPointer"); LOADGL(enableAttr, "glEnableVertexAttribArray");
    LOADGL(disableAttr, "glDisableVertexAttribArray"); LOADGL(activeTex, "glActiveTexture"); LOADGL(blendSep, "glBlendFuncSeparate");
    LOADGL(blendEq, "glBlendEquation");
#undef LOADGL
    gl.genMip = (PFN_GENMIP)g_proc("glGenerateMipmap");
    auto compile = [](GLenum type, const char* src) -> GLuint {
        GLuint sh = gl.createShader(type);
        gl.shaderSource(sh, 1, &src, nullptr);
        gl.compileShader(sh);
        GLint ok = 0; gl.getShaderiv(sh, 0x8B81 /*COMPILE_STATUS*/, &ok);
        if (!ok) { char logb[2048]; gl.shaderLog(sh, sizeof logb, nullptr, logb); vlog("vfx: shader compile failed: %s", logb); return 0; }
        return sh;
    };
    GLuint vs = compile(0x8B31 /*VERTEX_SHADER*/, VS), fs = compile(0x8B30 /*FRAGMENT_SHADER*/, FS);
    if (!vs || !fs) return false;
    g_prog = gl.createProgram();
    gl.attach(g_prog, vs); gl.attach(g_prog, fs);
    const char* names[] = {"aUv", "aCol", "aTurn", "aShift", "aTurnM", "aShiftM", "aLook", "aBase"};
    for (int i = 0; i < 8; i++) gl.bindAttrib(g_prog, A_UV + i, names[i]);
    gl.link(g_prog);
    GLint ok = 0; gl.getProgramiv(g_prog, 0x8B82 /*LINK_STATUS*/, &ok);
    if (!ok) { char logb[2048]; gl.programLog(g_prog, sizeof logb, nullptr, logb); vlog("vfx: shader link failed: %s", logb); return false; }
#define UNI(n) U.n = gl.uniform(g_prog, #n)
    UNI(map); UNI(mapMult); UNI(mapErosion); UNI(mapPalette); UNI(mapRamp); UNI(mapNormal); UNI(frameTex); UNI(hasMap);
    UNI(hasMult); UNI(lockAlpha); UNI(swapUv); UNI(hasPalette); UNI(hasRamp); UNI(rampAtMult); UNI(erosion); UNI(hasErosionMap);
    UNI(distorts); UNI(subOut); UNI(cell); UNI(center); UNI(flip); UNI(address); UNI(cellM); UNI(centerM); UNI(flipM);
    UNI(addressM); UNI(paletteMix); UNI(paletteRow); UNI(paletteScroll); UNI(addressPalette); UNI(erosionMix);
    UNI(featherRate); UNI(sliceWidth); UNI(addressErosion); UNI(alphaRef); UNI(warp); UNI(viewport);
#undef UNI
    vlog("vfx: GL ready (mipmaps %s)", gl.genMip ? "yes" : "no");
    return true;
}

static GLuint tex_gl(int i) {
    if (i < 0 || i >= (int)g_tex.size()) return 0;
    Tex& t = g_tex[i];
    if (!t.gl && !t.rgba.empty()) {
        glGenTextures(1, &t.gl);
        glBindTexture(GL_TEXTURE_2D, t.gl);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_REPEAT);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_REPEAT);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, t.w, t.h, 0, GL_RGBA, GL_UNSIGNED_BYTE, t.rgba.data());
        if (gl.genMip) { gl.genMip(GL_TEXTURE_2D); glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR_MIPMAP_LINEAR); }
        else glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    }
    return t.gl;
}

// =================================================================================================
// Drawing
// =================================================================================================
// base: the particle's own 0..1 UV, which lock-alpha layers read (a beam or trail tiles uv along its length)
struct V { float p[3], uv[2], col[4], turn[3], shift[4], turnM[3], shiftM[4], look[3], base[2]; };
static std::vector<V> g_verts;
static float g_zref_pt = 0;

static void project(const System& s, const float* w, float* out) {
    float vx = -w[0], vy = w[1], vz = w[2];   // engine -> the renderer's view space: X mirrored
    float xp = vx * s.kpt, yp = (g_sp * vz - g_cp * vy) * s.kpt;
    out[0] = (xp + g_cam[0]) * g_map_ax + g_map_bx;
    out[1] = (yp + g_cam[1]) * g_map_ay + g_map_by;
    out[2] = (g_sp * vy * s.kpt + g_cp * (vz * s.kpt - g_zref_pt)) * g_map_ay;
}

struct UvOut { float turn[3], shift[4]; };
static float wrapf(float v, float span) { float r = fmodf(v, span); return r < 0 ? r + span : r; }
static void uv_of(const Particle& p, const Layer& L, int which, float age, float a01, float now, UvOut& o) {
    const UvState& u = p.uv[which];
    float sc[4] = {1, 1, 0, 0}; L.scale.sample(a01, sc);
    float rot[4] = {0}; L.rotation.sample(a01, rot);
    float lived = std::isfinite(p.life) ? p.life : 0;
    float ir[4] = {0}; L.rotateRate.integrated(a01, 1, ir);
    o.turn[0] = (rot[0] + age * u.rotate + ir[0] * lived) * DEG;
    o.turn[1] = sc[0]; o.turn[2] = sc[1];
    float is[4] = {0, 0, 0, 0}; L.scrollRate.integrated(a01, 1, is);
    auto ramp = [&](float v) { return L.clampScroll ? std::min(std::max(v, -1.0f), 1.0f) : fmodf(v, 1.0f); };
    auto periodic = [&](float v) { return L.address == 0 ? wrapf(v, 1) : L.address == 1 ? wrapf(v, 2) : v; };
    float panU = L.emitterScroll[0] * now * (L.flipU ? -1 : 1), panV = L.emitterScroll[1] * now * (L.flipV ? -1 : 1);
    o.shift[0] = periodic(ramp(u.off[0] + age * u.scroll[0]) + is[0] * lived + panU);
    o.shift[1] = periodic(ramp(u.off[1] + age * u.scroll[1]) + is[1] * lived + panV);
    int frames = std::max(L.frames, 1);
    float played = wrapf(u.phase + (u.frameRate > 0 ? age * u.frameRate : 0), (float)frames);
    int cell = (int)wrapf((float)(int)(L.start + played), (float)(L.cols * L.rows));
    o.shift[2] = (cell % L.cols) / (float)L.cols;
    o.shift[3] = (cell / L.cols) / (float)L.rows;
}

static float lookup_axis(int kind, float scale, float off, const Particle& p, float a01) {
    switch (kind) {
    case 1: return scale * a01 + off;
    case 2: return scale * sqrtf(p.travel[0] * p.travel[0] + p.travel[1] * p.travel[1] + p.travel[2] * p.travel[2]) + off;
    case 3: return scale * p.roll + off;
    default: return scale;
    }
}

struct Look { float place[3], basis[9], scale[3], color[4]; UvOut uv0, uv1; float look[3]; };

static void look_of(const System& s, const EmDef& e, const Particle& p, Look& L) {
    float now = s.age, age = now - p.birth, a01 = age01(p, now);
    // place
    float pl[3] = {p.placed[0], p.placed[1], p.placed[2]};
    if (!e.particleLocal) turn3(p.frame, pl);
    for (int a = 0; a < 3; a++) pl[a] += p.anchor[a] + p.bound[a];
    if (std::isfinite(p.life)) {
        float wa[4] = {0, 0, 0, 0}; e.worldAcc.integrated(a01, 2, wa);
        for (int a = 0; a < 3; a++) pl[a] += wa[a] * p.life * p.life;
    }
    memcpy(L.place, pl, 12);
    // basis
    particle_basis(s, e, p, L.basis);
    // appearance
    float sc[4] = {1, 1, 1, 0}; e.scale0.sample(a01, sc); e.scale0.flicker(g_rng, sc);
    for (int a = 0; a < 3; a++) L.scale[a] = sc[a] * p.bScale[a];
    if (e.uniformScale && e.prim != P_RAY && e.prim != P_BEAM) L.scale[1] = L.scale[2] = L.scale[0];
    float co[4] = {1, 1, 1, 1}; e.color.sample(a01, co); e.color.flicker(g_rng, co);
    for (int a = 0; a < 4; a++) L.color[a] = co[a] * p.bColor[a] * e.modulation[a];
    // ADD and SUBTRACT premultiply the drawn colour on the CPU and write an alpha of one (not a distortion's mask)
    if (!e.distort && (e.blend == B_ADD || e.blend == B_SUB)) { for (int a = 0; a < 3; a++) L.color[a] *= L.color[3]; L.color[3] = 1; }
    uv_of(p, e.uv, 0, age, a01, now, L.uv0);
    if (e.mult.present) uv_of(p, e.mult, 1, age, a01, now, L.uv1);
    else { L.uv1.turn[0] = 0; L.uv1.turn[1] = L.uv1.turn[2] = 1; L.uv1.shift[0] = L.uv1.shift[1] = L.uv1.shift[2] = L.uv1.shift[3] = 0; }
    L.look[0] = lookup_axis(e.lookupX, e.lookupScale[0], e.lookupOff[0], p, a01);
    L.look[1] = lookup_axis(e.lookupY, e.lookupScale[1], e.lookupOff[1], p, a01);
    L.look[2] = e.erosion ? e.erosionDrive.s1(a01) : 1;
}

static void put(const System& s, const Look& L, const float* world, float u, float v, const float* tint = nullptr,
                const float* base = nullptr) {
    V x;
    project(s, world, x.p);
    x.uv[0] = u; x.uv[1] = v;
    x.base[0] = base ? base[0] : u; x.base[1] = base ? base[1] : v;
    for (int a = 0; a < 4; a++) x.col[a] = L.color[a] * (tint ? tint[a] : 1);
    memcpy(x.turn, L.uv0.turn, 12); memcpy(x.shift, L.uv0.shift, 16);
    memcpy(x.turnM, L.uv1.turn, 12); memcpy(x.shiftM, L.uv1.shift, 16);
    memcpy(x.look, L.look, 12);
    g_verts.push_back(x);
}

static const float CORNERS[6][2] = {{-0.5f, -0.5f}, {0.5f, -0.5f}, {0.5f, 0.5f}, {-0.5f, -0.5f}, {0.5f, 0.5f}, {-0.5f, 0.5f}};

static void build_particle(const System& s, const EmDef& e, const Particle& p) {
    Look L;
    look_of(s, e, p, L);
    const float* b = L.basis;
    float eyeRight[3] = {-1, 0, 0}, eyeUp[3] = {0, g_cp, -g_sp}, toEye[3] = {0, g_sp, g_cp};
    float stretch = 1;
    if (e.dirVelScale != 0 && (e.prim == P_QUAD || e.prim == P_ARB)) {
        float sp = sqrtf(p.travel[0] * p.travel[0] + p.travel[1] * p.travel[1] + p.travel[2] * p.travel[2]);
        stretch = std::max(e.dirVelMin, sp * e.dirVelScale);
    }
    switch (e.prim) {
    case P_QUAD: {
        float sx = L.scale[0], sy = L.scale[1] * stretch;
        float upv[2] = {0, 1};
        bool directed = e.directionOriented;
        if (directed) {
            float vx = -p.travel[0], vy = p.travel[1], vz = p.travel[2];   // view space
            float scr[2] = {vx, -(g_sp * vz - g_cp * vy)};                    // screen, y up
            float l = sqrtf(scr[0] * scr[0] + scr[1] * scr[1]);
            if (l > 0) { upv[0] = scr[0] / l; upv[1] = scr[1] / l; }
        }
        float roll = p.rot[0] * DEG, cr = cosf(roll), sr = sinf(roll);
        for (auto& c : CORNERS) {
            float ax = c[0] * 2 * sx, ay = c[1] * 2 * sy, ox, oy;
            if (directed) { ox = upv[1] * ax + upv[0] * ay; oy = -upv[0] * ax + upv[1] * ay; }
            else { ox = ax * cr - ay * sr; oy = ax * sr + ay * cr; }
            float w[3];
            for (int a = 0; a < 3; a++) w[a] = L.place[a] + eyeRight[a] * ox + eyeUp[a] * oy;
            put(s, L, w, c[0] + 0.5f, 0.5f - c[1]);
        }
        break;
    }
    case P_ARB: {
        float sx = L.scale[0] * stretch, sy = L.scale[1];
        for (auto& c : CORNERS) {
            float w[3];
            for (int a = 0; a < 3; a++) w[a] = L.place[a] + b[a * 3 + 0] * (c[0] * 2 * sx) + b[a * 3 + 1] * (c[1] * 2 * sy);
            put(s, L, w, c[1] + 0.5f, 0.5f - c[0]);
        }
        break;
    }
    case P_PLANAR: {   // projected straight down onto the (flat) floor: a ground quad turned with the particle's yaw
        float tint[4] = {1, 1, 1, 1}; e.projColor.sample(age01(p, s.age), tint);
        float ax[3] = {b[0], 0, b[6]}, l = sqrtf(ax[0] * ax[0] + ax[2] * ax[2]);
        if (l < 1e-5f) { ax[0] = 1; ax[2] = 0; l = 1; }
        ax[0] /= l; ax[2] /= l;
        float az[3] = {-ax[2], 0, ax[0]};
        for (auto& c : CORNERS) {
            float w[3] = {L.place[0] + ax[0] * c[0] * 2 * L.scale[0] + az[0] * c[1] * 2 * L.scale[2], 0,
                          L.place[2] + ax[2] * c[0] * 2 * L.scale[0] + az[2] * c[1] * 2 * L.scale[2]};
            put(s, L, w, c[0] + 0.5f, 0.5f - c[1], tint);
        }
        break;
    }
    case P_RAY: {
        float axis[3] = {b[2], b[5], b[8]};
        float aside[3] = {axis[1] * toEye[2] - axis[2] * toEye[1], axis[2] * toEye[0] - axis[0] * toEye[2], axis[0] * toEye[1] - axis[1] * toEye[0]};
        float l = sqrtf(aside[0] * aside[0] + aside[1] * aside[1] + aside[2] * aside[2]);
        float across[3] = {b[0], b[3], b[6]};
        if (l > 0) for (int a = 0; a < 3; a++) across[a] = aside[a] / l;
        for (auto& c : CORNERS) {
            float w[3];
            for (int a = 0; a < 3; a++) w[a] = L.place[a] + axis[a] * (L.scale[2] + (c[1] + 0.5f) * L.scale[1]) + across[a] * (c[0] * L.scale[0]);
            put(s, L, w, c[0] + 0.5f, 0.5f - c[1]);
        }
        break;
    }
    case P_MESH: {
        if (e.mesh < 0 || e.mesh >= (int)g_mesh.size()) break;
        const Mesh& m = g_mesh[e.mesh];
        for (auto& mv : m.v) {
            float q[3] = {mv.p[0] * L.scale[0], mv.p[1] * L.scale[1], mv.p[2] * L.scale[2]};
            turn3(b, q);
            float w[3] = {L.place[0] + q[0], L.place[1] + q[1], L.place[2] + q[2]};
            float tint[4] = {mv.c[0] / 255.0f, mv.c[1] / 255.0f, mv.c[2] / 255.0f, mv.c[3] / 255.0f};
            put(s, L, w, mv.uv[0], mv.uv[1], tint);
        }
        break;
    }
    case P_ATTACHED: {
        const float* pos = s.snapped ? s.snapPos.data() : g_mf.skin_pos;
        if (!pos || !g_mf.idx || !g_mf.uv) break;
        float mx = s.snapped ? s.snapX : g_mf.x_pt, my = s.snapped ? s.snapY : g_mf.y_pt;
        float myaw = s.snapped ? s.snapYaw : g_mf.yaw, msc = s.snapped ? s.snapScale : g_mf.scale;
        float r[9]; yaw3(-myaw, r);
        float k = g_mf.skin_scale * msc / s.scale;
        float org[3] = {-mx / s.kpt, 0, my / (g_sp * s.kpt)};
        for (size_t si = 0; si < g_mf.subs.size(); si++) {
            const auto& sub = g_mf.subs[si];
            bool want;
            if (!e.submeshes.empty()) {
                uint32_t h = si < g_submesh_hash.size() ? g_submesh_hash[si] : 0;
                want = std::find(e.submeshes.begin(), e.submeshes.end(), h) != e.submeshes.end();
            } else want = sub.visible;
            if (!want) continue;
            for (unsigned i = sub.start; i < sub.start + sub.count; i++) {
                unsigned vi = g_mf.idx[i];
                const float* q0 = pos + vi * 3;
                float q[3] = {q0[0] * k * L.scale[0], q0[1] * k * L.scale[1], q0[2] * k * L.scale[2]};
                turn3(r, q);
                float w[3] = {org[0] + q[0], org[1] + q[1], org[2] + q[2]};
                put(s, L, w, g_mf.uv[vi * 2], g_mf.uv[vi * 2 + 1]);
            }
        }
        break;
    }
    case P_BEAM: {
        if (!s.hasTarget) break;
        float src[3] = {e.beamSrc[0], e.beamSrc[1], e.beamSrc[2]}, dst[3] = {e.beamDst[0], e.beamDst[1], e.beamDst[2]};
        turn3(s.yawm, src); turn3(s.yawm, dst);
        float A[3], Bp[3];
        for (int a = 0; a < 3; a++) { A[a] = s.origin[a] + src[a]; Bp[a] = s.target[a] + dst[a]; }
        float dir[3] = {Bp[0] - A[0], Bp[1] - A[1], Bp[2] - A[2]};
        float len = sqrtf(dir[0] * dir[0] + dir[1] * dir[1] + dir[2] * dir[2]);
        if (len <= 0) break;
        float aside[3] = {dir[1] * toEye[2] - dir[2] * toEye[1], dir[2] * toEye[0] - dir[0] * toEye[2], dir[0] * toEye[1] - dir[1] * toEye[0]};
        float l = sqrtf(aside[0] * aside[0] + aside[1] * aside[1] + aside[2] * aside[2]);
        if (l <= 0) break;
        for (int a = 0; a < 3; a++) aside[a] /= l;
        // League's beam UV: x runs along it (mBirthTilingSize.y world units a repeat, else once over the beam) and
        // y across (tiling x, else once over its width). Its uv scroll / rotation / flipbook work in that (along,
        // across) space, but the texture is drawn the other way round: a beam texture's V runs along the beam (Xerath's
        // teardrops and energy strands are tall). The shader swaps them (swapUv). Before, the transform ran on the
        // texture's own axes: scrolls that should stream along the beam slid sideways and wrapped, so his idle bonds
        // filled their whole width with hard-edged slabs instead of soft strands.
        float tile[4] = {0, 0, 0, 0}; e.beamTiling.sample(0, tile);
        float vlen = tile[1] > 0 ? len / tile[1] : 1;
        float across = tile[0] > 0 ? L.scale[0] / tile[0] : 1;
        int n = std::max(1, e.beamSegments);
        float half = L.scale[0] * 0.5f;
        for (int k = 0; k < n; k++) {
            float t0 = k / (float)n, t1 = (k + 1) / (float)n;
            float c0[4] = {1, 1, 1, 1}, c1[4] = {1, 1, 1, 1};
            if (e.beamColorBound) { e.beamColorDist.sample(t0, c0); e.beamColorDist.sample(t1, c1); }
            float P[4][3];
            for (int a = 0; a < 3; a++) {
                P[0][a] = A[a] + dir[a] * t0 - aside[a] * half; P[1][a] = A[a] + dir[a] * t0 + aside[a] * half;
                P[2][a] = A[a] + dir[a] * t1 + aside[a] * half; P[3][a] = A[a] + dir[a] * t1 - aside[a] * half;
            }
            const float b0[2] = {t0, 0}, b1[2] = {t0, 1}, b2[2] = {t1, 1}, b3[2] = {t1, 0};   // (along, across)
            put(s, L, P[0], t0 * vlen, 0, c0, b0); put(s, L, P[1], t0 * vlen, across, c0, b1); put(s, L, P[2], t1 * vlen, across, c1, b2);
            put(s, L, P[0], t0 * vlen, 0, c0, b0); put(s, L, P[2], t1 * vlen, across, c1, b2); put(s, L, P[3], t1 * vlen, 0, c1, b3);
        }
        break;
    }
    default: break;
    }
}

// the shader does the address mode itself, so the sampler only decides what bilinear filtering reaches across an
// edge: the far side for a wrapping layer, the edge texel for every other mode (a palette's first column)
static void bind_tex(int unit, int tex, int address = 0) {
    gl.activeTex(GL_TEXTURE0 + unit);
    glBindTexture(GL_TEXTURE_2D, tex_gl(tex));
    if (tex < 0) return;
    GLint wrap = address == 0 ? GL_REPEAT : GL_CLAMP_TO_EDGE;
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, wrap);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, wrap);
}

static void set_blend(int mode) {
    glEnable(GL_BLEND);
    gl.blendEq(0x8006 /*FUNC_ADD*/);
    switch (mode) {
    case B_ADD: gl.blendSep(GL_ONE, GL_ONE, GL_ZERO, GL_ONE); break;
    case B_ALPHA: gl.blendSep(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA, GL_ONE, GL_ONE_MINUS_SRC_ALPHA); break;
    // subtract darkens what is behind it: colour times (1 - src), and our coverage grows so the scene under the
    // layer darkens by the same share when the layer is composited
    case B_SUB: gl.blendSep(GL_ZERO, GL_ONE_MINUS_SRC_COLOR, GL_ONE, GL_ONE_MINUS_SRC_ALPHA); break;
    case B_NONE: glDisable(GL_BLEND); break;
    case B_ALPHAADD: gl.blendSep(GL_SRC_ALPHA, GL_ONE, GL_ZERO, GL_ONE); break;
    case B_PREMUL: gl.blendSep(GL_ONE, GL_ONE_MINUS_SRC_ALPHA, GL_ONE, GL_ONE_MINUS_SRC_ALPHA); break;
    case B_MIN: gl.blendEq(0x8007); gl.blendSep(GL_ONE, GL_ONE, GL_ONE, GL_ONE); break;
    case B_MAX: gl.blendEq(0x8008); gl.blendSep(GL_ONE, GL_ONE, GL_ONE, GL_ONE); break;
    default: gl.blendSep(GL_ONE_MINUS_DST_ALPHA, GL_DST_ALPHA, GL_ONE, GL_ONE); break;
    }
}

static void draw_emitter_verts(const EmDef& e, bool ground, bool distortPass, int w, int h) {
    if (g_verts.empty()) return;
    gl.u1i(U.hasMap, e.uv.tex >= 0); bind_tex(0, e.uv.tex, e.uv.address);
    gl.u2f(U.cell, 1.0f / e.uv.cols, 1.0f / e.uv.rows);
    gl.u2f(U.center, e.uv.center[0], e.uv.center[1]);
    gl.u2f(U.flip, e.uv.flipU, e.uv.flipV);
    gl.u1i(U.swapUv, e.prim == P_BEAM);
    gl.u1i(U.address, e.uv.address);
    bool mult = e.mult.present && e.mult.tex >= 0 && !e.distort;
    gl.u1i(U.hasMult, mult); bind_tex(1, mult ? e.mult.tex : -1, e.mult.address);
    gl.u2f(U.cellM, e.mult.present ? 1.0f / e.mult.cols : 1, e.mult.present ? 1.0f / e.mult.rows : 1);
    gl.u2f(U.centerM, e.mult.present ? e.mult.center[0] : 0.5f, e.mult.present ? e.mult.center[1] : 0.5f);
    gl.u2f(U.flipM, e.mult.present && e.mult.flipU, e.mult.present && e.mult.flipV);
    gl.u1i(U.addressM, e.mult.present ? e.mult.address : 0);
    bool meshy = e.prim == P_MESH || e.prim == P_ATTACHED;
    gl.u1i(U.lockAlpha, e.uvMode == 2 ? (meshy ? 2 : 1) : 0);
    gl.u1i(U.hasPalette, e.palette); bind_tex(3, e.palette ? e.paletteTex : -1, e.paletteAddress);
    gl.u4f(U.paletteMix, e.paletteMix[0], e.paletteMix[1], e.paletteMix[2], e.paletteMix[3]);
    gl.u1f(U.paletteRow, e.paletteRow);
    gl.u2f(U.paletteScroll, 0, 0);
    gl.u1i(U.addressPalette, e.paletteAddress);
    bool ramp = e.rampTex >= 0 && !e.erosion && !(e.mult.present && e.uvMode == 2);
    gl.u1i(U.hasRamp, ramp); bind_tex(4, ramp ? e.rampTex : -1, 2);
    gl.u1i(U.rampAtMult, e.mult.present);
    gl.u1i(U.erosion, e.erosion); gl.u1i(U.hasErosionMap, e.erosionTex >= 0); bind_tex(2, e.erosionTex, e.erosionAddress);
    gl.u4f(U.erosionMix, e.erosionMix[0], e.erosionMix[1], e.erosionMix[2], e.erosionMix[3]);
    gl.u2f(U.featherRate, 1.0f / std::max(e.featherIn, 1e-4f), 1.0f / std::max(e.featherOut, 1e-4f));
    gl.u1f(U.sliceWidth, e.sliceWidth);
    gl.u1i(U.addressErosion, e.erosionAddress);
    gl.u1f(U.alphaRef, e.alphaRef);
    gl.u1i(U.distorts, distortPass);
    gl.u1i(U.subOut, e.blend == B_SUB);
    if (distortPass) {
        bind_tex(5, e.normalTex); gl.activeTex(GL_TEXTURE0 + 6); glBindTexture(GL_TEXTURE_2D, g_frame_tex);
        gl.u1f(U.warp, e.distortion); gl.u2f(U.viewport, (float)w, (float)h);
    }
    gl.activeTex(GL_TEXTURE0);

    if (distortPass) set_blend(B_ALPHA); else set_blend(e.blend);
    bool depth = !ground && !distortPass && !(e.misc & 1);
    if (depth) { glEnable(GL_DEPTH_TEST); glDepthFunc(GL_LEQUAL); } else glDisable(GL_DEPTH_TEST);
    glDepthMask(e.blend == B_NONE && depth ? GL_TRUE : GL_FALSE);
    if (meshy && e.cull) { glEnable(GL_CULL_FACE); glCullFace(GL_BACK); glFrontFace(GL_CW); } else glDisable(GL_CULL_FACE);
    if (e.stencilMode && !distortPass) {
        glEnable(GL_STENCIL_TEST);
        GLenum fn = e.stencilMode == 1 ? GL_ALWAYS : e.stencilMode == 2 ? GL_EQUAL : GL_NOTEQUAL;
        glStencilFunc(fn, e.stencilRef & 0x3f, 0x3f);
        glStencilMask(0x3f);
        bool writes = e.stencilMode == 1 || e.stencilMode == 4;
        glStencilOp(GL_KEEP, GL_KEEP, writes ? GL_REPLACE : GL_KEEP);
    } else glDisable(GL_STENCIL_TEST);

    const V* v0 = g_verts.data();
    glVertexPointer(3, GL_FLOAT, sizeof(V), v0->p);
    gl.attribPtr(A_UV, 2, GL_FLOAT, GL_FALSE, sizeof(V), v0->uv);
    gl.attribPtr(A_COL, 4, GL_FLOAT, GL_FALSE, sizeof(V), v0->col);
    gl.attribPtr(A_TURN, 3, GL_FLOAT, GL_FALSE, sizeof(V), v0->turn);
    gl.attribPtr(A_SHIFT, 4, GL_FLOAT, GL_FALSE, sizeof(V), v0->shift);
    gl.attribPtr(A_TURNM, 3, GL_FLOAT, GL_FALSE, sizeof(V), v0->turnM);
    gl.attribPtr(A_SHIFTM, 4, GL_FLOAT, GL_FALSE, sizeof(V), v0->shiftM);
    gl.attribPtr(A_LOOK, 3, GL_FLOAT, GL_FALSE, sizeof(V), v0->look);
    gl.attribPtr(A_BASE, 2, GL_FLOAT, GL_FALSE, sizeof(V), v0->base);
    glDrawArrays(GL_TRIANGLES, 0, (GLsizei)g_verts.size());
}

static bool ready_gl() {
    if (g_gl_state == 0) g_gl_state = init_gl() ? 1 : -1;
    return g_gl_state == 1;
}

static void begin_draw(int w, int h) {
    gl.useProgram(g_prog);
    gl.u1i(U.map, 0); gl.u1i(U.mapMult, 1); gl.u1i(U.mapErosion, 2); gl.u1i(U.mapPalette, 3); gl.u1i(U.mapRamp, 4);
    gl.u1i(U.mapNormal, 5); gl.u1i(U.frameTex, 6);
    glMatrixMode(GL_PROJECTION); glLoadIdentity(); glOrtho(0, w, h, 0, -100000, 100000);
    glMatrixMode(GL_MODELVIEW); glLoadIdentity();
    glDisable(GL_ALPHA_TEST); glDisable(GL_LIGHTING); glDisable(GL_TEXTURE_2D);
    glEnableClientState(GL_VERTEX_ARRAY);
    glDisableClientState(GL_COLOR_ARRAY); glDisableClientState(GL_TEXTURE_COORD_ARRAY); glDisableClientState(GL_NORMAL_ARRAY);
    for (int a = A_UV; a <= A_BASE; a++) gl.enableAttr(a);
}
static void end_draw() {
    for (int a = A_UV; a <= A_BASE; a++) gl.disableAttr(a);
    gl.useProgram(0);
    glDisable(GL_STENCIL_TEST); glDisable(GL_CULL_FACE);
    glDepthMask(GL_TRUE); glDepthFunc(GL_LESS);
    gl.blendEq(0x8006);
    for (int u = 6; u >= 0; u--) { gl.activeTex(GL_TEXTURE0 + u); glBindTexture(GL_TEXTURE_2D, 0); }
}

struct Item { System* s; int em; };
static void collect(std::vector<Item>& items, bool ground, bool distort) {
    for (auto& sp : g_live) {
        System* s = sp.get();
        for (int ei : s->def->order) {
            const EmDef& e = s->def->ems[ei];
            if (e.disabled || e.ground != ground || e.distort != distort) continue;
#ifdef VFX_DEBUG_ONLY
            if (const char* only = getenv("VFX_ONLY")) if (e.name != only) continue;
#endif
            items.push_back({s, ei});
        }
    }
    std::stable_sort(items.begin(), items.end(), [](const Item& a, const Item& b) {
        const EmDef& l = a.s->def->ems[a.em]; const EmDef& r = b.s->def->ems[b.em];
        if (l.pass != r.pass) return l.pass < r.pass;
        if (blend_rank(l.blend) != blend_rank(r.blend)) return blend_rank(l.blend) < blend_rank(r.blend);
        return false;
    });
}

// A trail: the emitter's live particles, newest (the head) to oldest, joined into one ribbon. Each point keeps its own
// look (width = scale x, colour fading with its age); texture u runs along the ribbon (League's trail textures run
// left to right), repeating every mBirthTilingSize.x units, v across. A camera trail faces the eye; an arbitrary
// trail spreads along each particle's own up axis (a wall following a dash, a blade's swing).
static void build_trail(const System& s, const EmDef& e, std::vector<const Particle*>& ps) {
    if (ps.size() < 2) return;
    std::stable_sort(ps.begin(), ps.end(), [](const Particle* a, const Particle* b) { return a->birth > b->birth; });
    float toEye[3] = {0, g_sp, g_cp};
    float tile[4] = {0, 0, 0, 0}; e.trailTiling.sample(0, tile);
    size_t n = ps.size();
    std::vector<Look> L(n);
    for (size_t i = 0; i < n; i++) look_of(s, e, *ps[i], L[i]);
    // distance along the ribbon from the head, and where it stops
    std::vector<float> dist(n, 0);
    size_t last = n - 1;
    for (size_t i = 1; i < n; i++) {
        float d[3] = {L[i].place[0] - L[i - 1].place[0], L[i].place[1] - L[i - 1].place[1], L[i].place[2] - L[i - 1].place[2]};
        dist[i] = dist[i - 1] + sqrtf(d[0] * d[0] + d[1] * d[1] + d[2] * d[2]);
        if (e.trailCutoff > 0 && dist[i] > e.trailCutoff) { last = i; break; }
    }
    float total = dist[last] > 0 ? dist[last] : 1;
    // each point's two edge positions
    std::vector<float> edge(n * 6);
    for (size_t i = 0; i <= last; i++) {
        const float* a = L[i == 0 ? 0 : i - 1].place;
        const float* b = L[i == last ? last : i + 1].place;
        float dir[3] = {b[0] - a[0], b[1] - a[1], b[2] - a[2]};
        float side[3];
        if (e.trailArb) {
            side[0] = L[i].basis[1]; side[1] = L[i].basis[4]; side[2] = L[i].basis[7];   // the particle's up axis
        } else {
            side[0] = dir[1] * toEye[2] - dir[2] * toEye[1]; side[1] = dir[2] * toEye[0] - dir[0] * toEye[2];
            side[2] = dir[0] * toEye[1] - dir[1] * toEye[0];
        }
        float l = sqrtf(side[0] * side[0] + side[1] * side[1] + side[2] * side[2]);
        if (l < 1e-5f) { side[0] = 1; side[1] = 0; side[2] = 0; l = 1; }
        float half = L[i].scale[0] * 0.5f / l;
        for (int k = 0; k < 3; k++) {
            edge[i * 6 + k] = L[i].place[k] - side[k] * half;
            edge[i * 6 + 3 + k] = L[i].place[k] + side[k] * half;
        }
    }
    auto u_at = [&](size_t i) { return tile[0] > 0 ? dist[i] / tile[0] : dist[i] / total; };
    for (size_t i = 0; i < last; i++) {
        float u0 = u_at(i), u1 = u_at(i + 1);
        const float *a0 = &edge[i * 6], *a1 = &edge[i * 6 + 3], *b0 = &edge[(i + 1) * 6], *b1 = &edge[(i + 1) * 6 + 3];
        float n0 = total > 0 ? dist[i] / total : 0, n1 = total > 0 ? dist[i + 1] / total : 0;   // lock alpha: whole trail
        const float q0[2] = {n0, 0}, q1[2] = {n0, 1}, q2[2] = {n1, 1}, q3[2] = {n1, 0};
        put(s, L[i], a0, u0, 0, nullptr, q0); put(s, L[i], a1, u0, 1, nullptr, q1); put(s, L[i + 1], b1, u1, 1, nullptr, q2);
        put(s, L[i], a0, u0, 0, nullptr, q0); put(s, L[i + 1], b1, u1, 1, nullptr, q2); put(s, L[i + 1], b0, u1, 0, nullptr, q3);
    }
}

static void draw_items(const std::vector<Item>& items, bool ground, bool distortPass, int w, int h) {
    std::vector<const Particle*> ps;
    for (auto& it : items) {
        const System& s = *it.s;
        const EmDef& e = s.def->ems[it.em];
#ifdef VFX_SOLO   // offline renders: draw only the emitter named in $VFX_SOLO
        if (const char* solo = getenv("VFX_SOLO")) if (e.name != solo) continue;
#endif
        ps.clear();
        for (auto& p : s.parts) if (p.em == it.em) ps.push_back(&p);
        if (ps.empty()) continue;
        if (e.prim == P_TRAIL) {
            g_verts.clear();
            build_trail(s, e, ps);
            draw_emitter_verts(e, ground, distortPass, w, h);
            continue;
        }
        if (e.blend == B_ALPHA || e.blend == B_PREMUL || e.blend == B_TARGET) {
            // back to front: farther (smaller depth) first
            std::vector<std::pair<float, const Particle*>> keyed;
            for (auto* p : ps) {
                Look L; look_of(s, e, *p, L);
                float o[3]; project(s, L.place, o);
                keyed.push_back({o[2], p});
            }
            std::stable_sort(keyed.begin(), keyed.end(), [](auto& a, auto& b) { return a.first < b.first; });
            for (size_t i = 0; i < ps.size(); i++) ps[i] = keyed[i].second;
        }
        g_verts.clear();
        for (auto* p : ps) build_particle(s, e, *p);
        draw_emitter_verts(e, ground, distortPass, w, h);
    }
}

void vfx_draw(bool ground, int w, int h) {
    if (!g_loaded || g_live.empty() || !ready_gl()) return;
    g_zref_pt = g_mf.valid ? g_mf.y_pt / g_sp : 0;
    std::vector<Item> items;
    collect(items, ground, false);
    if (items.empty()) return;
    begin_draw(w, h);
    draw_items(items, ground, false, w, h);
    end_draw();
}

void vfx_draw_distortion(int w, int h) {
    if (!g_loaded || g_live.empty() || !ready_gl()) return;
    std::vector<Item> items;
    collect(items, false, true);
    collect(items, true, true);
    if (items.empty()) return;
    // a copy of the frame so far, which the warp reads from
    if (!g_frame_tex || g_frame_w != w || g_frame_h != h) {
        if (!g_frame_tex) glGenTextures(1, &g_frame_tex);
        glBindTexture(GL_TEXTURE_2D, g_frame_tex);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);
        g_frame_w = w; g_frame_h = h;
    }
    glBindTexture(GL_TEXTURE_2D, g_frame_tex);
    glCopyTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 0, 0, w, h);
    begin_draw(w, h);
    draw_items(items, false, true, w, h);
    end_draw();
}

// =================================================================================================
// Lua: IsaacLeagueNative.vfx(key, x, y, yaw, scale, flags, height, bone, tx, ty, theight) -> id
//      vfxmove(id, x, y, yaw [, tx, ty]), vfxstop(id), vfxkill(id), vfxclear(), vfxcount()
// =================================================================================================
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

static int l_vfx(lua_State* L) {
    const char* key = luaL_checklstring(L, 1, nullptr);
    float x = (float)luaL_optnumber(L, 2, 0), y = (float)luaL_optnumber(L, 3, 0);
    float yaw = (float)luaL_optnumber(L, 4, 0), scale = (float)luaL_optnumber(L, 5, 1);
    int flags = (int)luaL_optnumber(L, 6, 0);
    float height = (float)luaL_optnumber(L, 7, 0);
    const char* bone = luaL_optlstring(L, 8, "", nullptr);
    float tx = NAN, ty = 0, th = 0;
    if (lua_gettop(L) >= 10) { tx = (float)luaL_checknumber(L, 9) - g_cam[0]; ty = (float)luaL_checknumber(L, 10) - g_cam[1]; th = (float)luaL_optnumber(L, 11, 0); }
    if (flags & VFX_FOLLOW_MODEL) if (int id = claim_event(key)) { lua_pushnumber(L, id); return 1; }
    lua_pushnumber(L, vfx_spawn(key, x - g_cam[0], y - g_cam[1], yaw, scale, flags, height, bone, tx, ty, th));
    return 1;
}
// Lua: IsaacLeagueNative.vfxlink(key, scale, bone, targetBone) -> id: an effect riding the model from one joint to
// another (a skin's idleParticlesEffects: Xerath's arcane bonds between his stones), like an animation event's pair
int vfx_link(const char* key, float scale, const char* bone, const char* target) {
    int id = vfx_spawn(key, g_mf.x_pt, g_mf.y_pt, g_mf.yaw, scale, VFX_FOLLOW_MODEL, 0, bone, NAN, 0, 0);
    if (System* s = find_sys(id)) {
        s->targetBone = find_joint(target);
        place_system(*s);
        memcpy(s->prevOrigin, s->origin, sizeof s->origin);
    }
    return id;
}
static int l_vfxlink(lua_State* L) {
    const char* key = luaL_checklstring(L, 1, nullptr);
    float scale = (float)luaL_optnumber(L, 2, 1);
    const char* bone = luaL_optlstring(L, 3, "", nullptr);
    const char* target = luaL_optlstring(L, 4, "", nullptr);
    lua_pushnumber(L, vfx_link(key, scale, bone, target));
    return 1;
}
static int l_vfxmove(lua_State* L) {
    int id = (int)luaL_checknumber(L, 1);
    bool tgt = lua_gettop(L) >= 6;
    vfx_move(id, (float)luaL_checknumber(L, 2) - g_cam[0], (float)luaL_checknumber(L, 3) - g_cam[1],
             (float)luaL_optnumber(L, 4, 0), tgt,
             tgt ? (float)luaL_checknumber(L, 5) - g_cam[0] : 0, tgt ? (float)luaL_checknumber(L, 6) - g_cam[1] : 0);
    return 0;
}
// vfxcam(x, y): Isaac.WorldToScreen(Vector(0, 0)) now (see g_cam)
static int l_vfxcam(lua_State* L) {
    g_cam[0] = (float)luaL_checknumber(L, 1); g_cam[1] = (float)luaL_checknumber(L, 2);
    return 0;
}
// vfxheight(id, h): League units above the ground (a missile on an arc)
static int l_vfxheight(lua_State* L) { vfx_set_height((int)luaL_checknumber(L, 1), (float)luaL_checknumber(L, 2)); return 0; }
static int l_vfxstop(lua_State* L) { vfx_stop((int)luaL_checknumber(L, 1)); return 0; }
static int l_vfxkill(lua_State* L) { vfx_kill((int)luaL_checknumber(L, 1)); return 0; }
static int l_vfxclear(lua_State* L) { (void)L; vfx_clear(); return 0; }
static int l_vfxcount(lua_State* L) { lua_pushnumber(L, (lua_Number)g_live.size()); return 1; }

void vfx_register(lua_State* L) {
    lua_pushcclosure(L, l_vfx, 0); lua_setfield(L, -2, "vfx");
    lua_pushcclosure(L, l_vfxmove, 0); lua_setfield(L, -2, "vfxmove");
    lua_pushcclosure(L, l_vfxcam, 0); lua_setfield(L, -2, "vfxcam");
    lua_pushcclosure(L, l_vfxheight, 0); lua_setfield(L, -2, "vfxheight");
    lua_pushcclosure(L, l_vfxlink, 0); lua_setfield(L, -2, "vfxlink");
    lua_pushcclosure(L, l_vfxstop, 0); lua_setfield(L, -2, "vfxstop");
    lua_pushcclosure(L, l_vfxkill, 0); lua_setfield(L, -2, "vfxkill");
    lua_pushcclosure(L, l_vfxclear, 0); lua_setfield(L, -2, "vfxclear");
    lua_pushcclosure(L, l_vfxcount, 0); lua_setfield(L, -2, "vfxcount");
}
