"""Render a League champion's 3D model into 2D sprite frames for Isaac.

Reads your own extracted files from ../reference/league/<champ>/wad (see extract_league.py) and writes PNGs to
the output folder you pass (never inside the repo unless it's an ignored build folder).

Needs: numpy, pillow, pyritofile (`pip install pyritofile`).

    python scripts/render_champion.py preview  --out <dir>                 a few test frames
    python scripts/render_champion.py anim     --out <dir> --anim idle1    every frame of one animation
    python scripts/render_champion.py frames [--only Idle Walk Attack]   render frames (slow, ~minutes per anim)
    python scripts/render_champion.py pack                                 sheets + aatrox.anm2 from rendered frames
    python scripts/render_champion.py speed                                run-cycle ground speed for main.lua
  frames/pack write to mod/resources/gfx/generated (git-ignored) unless --out is given.
"""
import argparse
import math
import os
import pathlib
import struct
import sys
from io import BytesIO

import numpy as np
from PIL import Image
from pyritofile import anm as _anm, skl as _skl, skn as _skn, tex as _tex

REPO = pathlib.Path(__file__).resolve().parent.parent
WORKSPACE = pathlib.Path(os.environ.get("ISAACLEAGUE_WORKSPACE", REPO.parent))

from champ_info import Derived, model_cfg  # noqa: E402

# Submesh -> texture, and submeshes hidden by default (skin0.bin: initialSubmeshToHide). Champions not listed here
# are read from their skin0.bin by champ_info.model_cfg.

CHAMPS = Derived(model_cfg, {
    "aatrox": {
        "base": "assets/characters/aatrox/skins/base",
        "skn": "aatrox.skn",
        "skl": "aatrox.skl",
        "textures": {
            "Body": "aatrox_base_tx_cm.tex",
            "Shoulder": "aatrox_base_tx_cm.tex",
            "Banner": "aatrox_base_tx_cm.tex",
            "Sword": "aatrox_base_sword_tx_cm.tex",
            "Wings": "aatrox_wings_tx_cm.tex",
        },
        "hidden": {"Wings"},
        "self_illumination": 0.7,
    },
    # Pyke base skin (skin0.bin: materialOverride, initialSubmeshToHide "Pyke_Base_Scroll_Mat Pyke_Base_Nensi_Mat")
    "pyke": {
        "base": "assets/characters/pyke/skins/base",
        "skn": "pyke_base.skn",
        "skl": "pyke_base.skl",
        "textures": {
            "Body": "pyke_base_tx_cm.tex",
            "Pyke_Base_Mat": "pyke_base_tx_cm.tex",
            "Pyke_Base_Weapon_A_Mat": "pyke_base_tx_harpoon.tex",
            "Pyke_Base_Scroll_Mat": "pyke_base_scroll_tx_cm.tex",
            "Pyke_Base_Scroll_Onbody_Mat": "pyke_base_scroll_tx_cm.tex",
            "Pyke_Base_Nensi_Mat": "pyke_base_nensi_tx_cm.tex",
        },
        "hidden": {"Pyke_Base_Scroll_Mat", "Pyke_Base_Nensi_Mat"},
        "self_illumination": 0.7,
    },    # Kog'Maw base skin: one submesh (skin0.bin: texture kogmaw_base_tx_cm, selfIllumination 0.7)
    "kogmaw": {
        "base": "assets/characters/kogmaw/skins/base",
        "skn": "kogmaw.skn",
        "skl": "kogmaw.skl",
        "textures": {"Body": "kogmaw_base_tx_cm.tex"},
        "hidden": set(),
        "self_illumination": 0.7,
    },
    # Xerath base skin: one submesh (skin0.bin: texture xerath_base_tx_cm, skinScale 1.7, selfIllumination 0.7)
    "xerath": {
        "base": "assets/characters/xerath/skins/base",
        "skn": "xerath.skn",
        "skl": "xerath.skl",
        "textures": {"Body": "xerath_base_tx_cm.tex"},
        "hidden": set(),
        "self_illumination": 0.7,
    },
})


# --------------------------------------------------------------------------------------------------
# File loading
# --------------------------------------------------------------------------------------------------
def tex_to_image(path):
    """League .tex -> PIL RGBA image (top mip only)."""
    t = _tex.TEX()
    t.read(str(path))
    data = t.data[-1]
    w, h = t.width, t.height
    fmt = t.format.name
    if fmt in ("DXT1", "DXT1_", "DXT5"):
        fourcc = b"DXT1" if fmt.startswith("DXT1") else b"DXT5"
        header = (b"DDS " + struct.pack("<7I", 124, 0x1007, h, w, len(data), 0, 1) + b"\0" * 44
                  + struct.pack("<2I", 32, 4) + fourcc + struct.pack("<5I", 0, 0, 0, 0, 0)
                  + struct.pack("<5I", 0x1000, 0, 0, 0, 0))
        return Image.open(BytesIO(header + data)).convert("RGBA")
    if fmt == "RGBA8":
        return Image.frombytes("RGBA", (w, h), data, "raw", "BGRA")
    raise ValueError(f"unsupported tex format {fmt} in {path}")


def quat_to_mat(q):
    x, y, z, w = q.x, q.y, q.z, q.w
    return np.array([
        [1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
        [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
        [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)],
    ], dtype=np.float64)


def trs(t, r, s):
    m = np.eye(4)
    m[:3, :3] = quat_to_mat(r) * np.array([s.x, s.y, s.z])[None, :]
    m[:3, 3] = [t.x, t.y, t.z]
    return m


class _V:
    def __init__(self, x, y, z, w=None):
        self.x, self.y, self.z, self.w = x, y, z, w


class Clip:
    """A loaded .anm with its frame count and per-joint key channels."""
    def __init__(self, a):
        self.anm, self.fps, self.tracks, self.duration = a, a.fps, a.tracks, a.duration
        self.frame_count = anim_frames(a)
        self.channels = {tr.joint_hash: track_channels(tr) for tr in a.tracks}


def anim_frames(a):
    """Frame count. pyritofile reports (max_time + 1) * fps for compressed clips, which overshoots."""
    if a.signature == "r3d2canm":
        return max(1, int(round((a.duration / a.fps - 1) * a.fps)) + 1) if a.fps else 1
    return max(1, int(a.duration))


def track_channels(tr):
    """([(time, translate)], [(time, rotate)], [(time, scale)]) sorted by time, only the keys that set them."""
    out = ([], [], [])
    for t in sorted(tr.poses):
        p = tr.poses[t]
        for k, v in enumerate((p.translate, p.rotate, p.scale)):
            if v is not None:
                out[k].append((t, v))
    return out


def _bracket(keys, f):
    if not keys:
        return None
    if f <= keys[0][0]:
        return keys[0][1], keys[0][1], 0.0
    if f >= keys[-1][0]:
        return keys[-1][1], keys[-1][1], 0.0
    lo, hi = 0, len(keys) - 1
    while hi - lo > 1:
        mid = (lo + hi) // 2
        if keys[mid][0] <= f:
            lo = mid
        else:
            hi = mid
    (t0, a), (t1, b) = keys[lo], keys[hi]
    return a, b, (f - t0) / (t1 - t0) if t1 > t0 else 0.0


def sample_vec(keys, f):
    br = _bracket(keys, f)
    if br is None:
        return None
    a, b, u = br
    return _V(a.x + (b.x - a.x) * u, a.y + (b.y - a.y) * u, a.z + (b.z - a.z) * u)


def sample_quat(keys, f):
    br = _bracket(keys, f)
    if br is None:
        return None
    a, b, u = br
    qa, qb = np.array([a.x, a.y, a.z, a.w]), np.array([b.x, b.y, b.z, b.w])
    if qa @ qb < 0:
        qb = -qb
    q = qa + (qb - qa) * u   # nlerp: keys are a frame or two apart
    q /= np.linalg.norm(q) + 1e-12
    return _V(*q)


def alpha_not_cutout(img, uv, tri_idx):
    """True when a texture's alpha isn't a cut-out for these triangles: most of the mesh would vanish under it.
    (Evelynn's diffuse alpha is a mask her shader reads; 93% of it is under half.)"""
    a = np.asarray(img)[..., 3].astype(np.float32)
    if a.max() > 1.5:
        a = a / 255.0
    h, w = a.shape
    vs = np.unique(np.asarray(tri_idx).reshape(-1))
    u = np.clip((uv[vs, 0] % 1.0) * (w - 1), 0, w - 1).astype(int)
    v = np.clip((uv[vs, 1] % 1.0) * (h - 1), 0, h - 1).astype(int)
    return len(vs) > 0 and (a[v, u] < 0.3).mean() > 0.5


class Model:
    def __init__(self, champ):
        cfg = CHAMPS[champ]
        self.cfg = cfg
        self.champ = champ
        from champ_info import wad_dir
        base = wad_dir(champ) / cfg["base"]
        self.base = base
        skn = _skn.SKN()
        skn.read(str(base / cfg["skn"]))
        skl = _skl.SKL()
        skl.read(str(base / cfg["skl"]))
        self.skl = skl
        verts = skn.vertices
        self.pos = np.array([[v.position.x, v.position.y, v.position.z, 1.0] for v in verts])
        self.nrm = np.array([[v.normal.x, v.normal.y, v.normal.z] for v in verts])
        self.uv = np.array([[v.uv.x, v.uv.y] for v in verts])
        infl = np.array([list(v.influences) for v in verts], dtype=np.int64)
        self.joint_of = np.array(skl.influences, dtype=np.int64)[infl]      # (V,4) joint ids
        self.weights = np.array([list(v.weights) for v in verts])
        idx = np.array(skn.indices, dtype=np.int64).reshape(-1, 3)
        self.tris = []      # (indices (T,3), texture array)
        tex_cache = {}
        for sm in skn.submeshes:
            if sm.name in cfg["hidden"]:
                continue
            tname = cfg["textures"].get(sm.name, cfg["textures"]["Body"])
            t0, t1 = sm.index_start // 3, (sm.index_start + sm.index_count) // 3
            if tname not in tex_cache:
                img = np.asarray(tex_to_image(base / tname), dtype=np.float32) / 255.0
                if alpha_not_cutout(img, self.uv, idx[t0:t1]):
                    img = img.copy(); img[..., 3] = 1.0
                tex_cache[tname] = img
            self.tris.append((idx[t0:t1], tex_cache[tname]))
        self.ibind = [trs(j.ibind_translate, j.ibind_rotate, j.ibind_scale) for j in skl.joints]
        self.local_bind = [trs(j.local_translate, j.local_rotate, j.local_scale) for j in skl.joints]

    def load_anim(self, name):
        a = _anm.ANM()
        from champ_info import anim_dir
        a.read(str(anim_dir(self.champ) / f"{name}.anm"))
        return Clip(a)

    def joint_matrices(self, anim=None, frame=0):
        """Skinning matrices at a (possibly fractional) frame. Each channel (translate/rotate/scale) is
        interpolated between its own keys: compressed clips (r3d2canm) key the channels separately and sparsely."""
        chans = getattr(anim, "channels", None) or {}
        glob = [None] * len(self.skl.joints)
        order = sorted(range(len(self.skl.joints)), key=lambda i: self.skl.joints[i].id)
        for i in order:
            j = self.skl.joints[i]
            local = self.local_bind[i]
            ch = chans.get(j.hash)
            if ch is not None:
                t = sample_vec(ch[0], frame) or j.local_translate
                r = sample_quat(ch[1], frame) or j.local_rotate
                s = sample_vec(ch[2], frame) or j.local_scale
                local = trs(t, r, s)
            glob[i] = local if j.parent < 0 else glob[j.parent] @ local
        return np.stack([g @ ib for g, ib in zip(glob, self.ibind)])

    def skin(self, mats):
        M = mats[self.joint_of]                              # (V,4,4,4)
        p = np.einsum("vkij,vj->vki", M, self.pos)           # (V,4,4)
        p = (p * self.weights[:, :, None]).sum(1)[:, :3]
        n = np.einsum("vkij,vj->vki", M[:, :, :3, :3], self.nrm)
        n = (n * self.weights[:, :, None]).sum(1)
        n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-9
        return p, n


# --------------------------------------------------------------------------------------------------
# Software rasterizer (orthographic, z-buffer, nearest texture sampling)
# --------------------------------------------------------------------------------------------------
def view_matrix(yaw_deg, pitch_deg):
    y, p = math.radians(yaw_deg), math.radians(pitch_deg)
    ry = np.array([[math.cos(y), 0, math.sin(y)], [0, 1, 0], [-math.sin(y), 0, math.cos(y)]])
    rx = np.array([[1, 0, 0], [0, math.cos(p), -math.sin(p)], [0, math.sin(p), math.cos(p)]])
    return rx @ ry


def render(model, pos, nrm, yaw, pitch, size, scale, center, selfillum):
    R = view_matrix(yaw, pitch)
    v = pos @ R.T
    n = nrm @ R.T
    sx = (v[:, 0] - center[0]) * scale + size[0] / 2
    sy = size[1] / 2 - (v[:, 1] - center[1]) * scale
    sz = v[:, 2]
    W, H = size
    color = np.zeros((H, W, 4), dtype=np.float32)
    depth = np.full((H, W), -1e9, dtype=np.float32)
    light = np.array([-0.4, 0.7, 0.6]); light /= np.linalg.norm(light)
    for tris, tex in model.tris:
        th, tw = tex.shape[:2]
        for a, b, c in tris:
            x0, y0, x1, y1, x2, y2 = sx[a], sy[a], sx[b], sy[b], sx[c], sy[c]
            area = (x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0)
            if abs(area) < 1e-9:
                continue
            minx, maxx = max(int(min(x0, x1, x2)), 0), min(int(max(x0, x1, x2)) + 1, W - 1)
            miny, maxy = max(int(min(y0, y1, y2)), 0), min(int(max(y0, y1, y2)) + 1, H - 1)
            if minx > maxx or miny > maxy:
                continue
            xs, ys = np.meshgrid(np.arange(minx, maxx + 1) + 0.5, np.arange(miny, maxy + 1) + 0.5)
            w0 = ((x1 - xs) * (y2 - ys) - (x2 - xs) * (y1 - ys)) / area
            w1 = ((x2 - xs) * (y0 - ys) - (x0 - xs) * (y2 - ys)) / area
            w2 = 1 - w0 - w1
            inside = (w0 >= 0) & (w1 >= 0) & (w2 >= 0)
            if not inside.any():
                continue
            z = w0 * sz[a] + w1 * sz[b] + w2 * sz[c]
            sub = depth[miny:maxy + 1, minx:maxx + 1]
            mask = inside & (z > sub)
            if not mask.any():
                continue
            u = w0 * model.uv[a, 0] + w1 * model.uv[b, 0] + w2 * model.uv[c, 0]
            vv = w0 * model.uv[a, 1] + w1 * model.uv[b, 1] + w2 * model.uv[c, 1]
            tx = np.clip((u % 1.0) * tw, 0, tw - 1).astype(np.int64)
            ty = np.clip((vv % 1.0) * th, 0, th - 1).astype(np.int64)
            texel = tex[ty, tx]
            mask &= texel[..., 3] > 0.3
            nn = n[a] + n[b] + n[c]
            nn /= np.linalg.norm(nn) + 1e-9
            shade = selfillum + (1 - selfillum) * max(0.0, float(nn @ light))
            col = color[miny:maxy + 1, minx:maxx + 1]
            col[mask, :3] = texel[mask, :3] * shade
            col[mask, 3] = 1.0
            sub[mask] = z[mask]
    return Image.fromarray((np.clip(color, 0, 1) * 255).astype(np.uint8), "RGBA")


def pixelize(img, target_h, outline=(20, 8, 8, 255)):
    """Downscale to Isaac pixel size and add a 1 px dark outline."""
    w, h = img.size
    small = img.resize((max(1, round(w * target_h / h)), target_h), Image.LANCZOS)
    a = np.asarray(small).copy()
    alpha = a[..., 3] > 110
    a[..., 3] = np.where(alpha, 255, 0)
    edge = np.zeros_like(alpha)
    edge[1:, :] |= alpha[:-1, :]; edge[:-1, :] |= alpha[1:, :]
    edge[:, 1:] |= alpha[:, :-1]; edge[:, :-1] |= alpha[:, 1:]
    edge &= ~alpha
    a[edge] = outline
    return Image.fromarray(a, "RGBA")


# --------------------------------------------------------------------------------------------------
# Sprite sheet + .anm2 for Isaac
# --------------------------------------------------------------------------------------------------
SHEET_ANIMS = [  # (Isaac animation name, League .anm, render every Nth frame, loops)
    ("Idle", "aatrox_idle1", 3, True),
    ("Walk", "aatrox_sheath_run01", 2, True),
    ("Attack", "aatrox_attack1", 2, False),
]
# Yaw that makes the model face each Isaac direction (Left/Right checked in game 2026-11-22).
DIRS = [("Down", 0), ("Left", 270), ("Up", 180), ("Right", 90)]

# Size: same scale as the gameplay code, so the model is as big relative to his ranges as in League.
LU = 0.2                 # Isaac world units per League unit (main.lua LU)
POINTS_PER_WORLD = 0.65  # Isaac screen points per world unit (a 40-unit tile is 26 points)


def joint_world_positions(m, anim, frame, names):
    tracks = {tr.joint_hash: tr for tr in anim.tracks}
    glob = [None] * len(m.skl.joints)
    for i in sorted(range(len(m.skl.joints)), key=lambda i: m.skl.joints[i].id):
        j = m.skl.joints[i]
        local = m.local_bind[i]
        tr = tracks.get(j.hash)
        if tr is not None and tr.poses:
            key = min(tr.poses.keys(), key=lambda k: abs(k - frame))
            p = tr.poses[key]
            local = trs(p.translate or j.local_translate, p.rotate or j.local_rotate, p.scale or j.local_scale)
        glob[i] = local if j.parent < 0 else glob[j.parent] @ local
    by_name = {j.name: i for i, j in enumerate(m.skl.joints)}
    return {n: glob[by_name[n]][:3, 3].copy() for n in names}


def ground_speed(m, anm_name, feet=("L_Toe", "R_Toe")):
    """League units/second the run cycle covers: how fast a planted foot slides backward at 1x playback."""
    a = m.load_anim(anm_name)
    n = a.frame_count
    pos = [joint_world_positions(m, a, f, feet) for f in range(n)]
    speeds = []
    for foot in feet:
        ys = np.array([p[foot][1] for p in pos])
        floor = ys.min()
        for f in range(n - 1):
            if ys[f] < floor + 4 and ys[f + 1] < floor + 4:
                d = pos[f + 1][foot] - pos[f][foot]
                speeds.append(math.hypot(d[0], d[2]) * a.fps)
    return float(np.median(speeds)) if speeds else 0.0


def soften(img, ss):
    """Supersampled render -> final size with smooth (premultiplied) edges."""
    w, h = img.size
    return img.convert("RGBa").resize((w // ss, h // ss), Image.LANCZOS).convert("RGBA")


def anm2_frame_attrs(**kw):
    base = dict(XPosition=0, YPosition=0, XScale=100, YScale=100, Delay=1, Visible="true", RedTint=255,
                GreenTint=255, BlueTint=255, AlphaTint=255, RedOffset=0, GreenOffset=0, BlueOffset=0, Rotation=0,
                Interpolated="false")
    base.update(kw)
    return " ".join(f'{k}="{v}"' for k, v in base.items())


def frames_dir(args):
    return REPO / "build" / "render_frames" / args.champ   # git-ignored, not copied into the game


def build_frames(m, args, only):
    """Render frames for the chosen animations into build/render_frames/<champ>/<Anim><Dir>/ (+ pivots.json)."""
    import json
    ss = args.supersample
    px_per_unit = LU * POINTS_PER_WORLD * args.density * ss
    bind_p, _ = m.skin(m.joint_matrices(None))
    lo, hi = bind_p.min(0), bind_p.max(0)
    extent = max(hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2]) * 1.6
    side = int(extent * px_per_unit) // ss * ss
    size = (side, side)
    center = (0.0, (lo[1] + hi[1]) / 2)
    origin = (side / 2, side / 2 + center[1] * px_per_unit)   # model origin (feet) in the hires canvas
    selfillum = m.cfg["self_illumination"]
    for name, anm_name, every, loop in SHEET_ANIMS:
        if only and name not in only:
            continue
        a = m.load_anim(anm_name)
        for dname, yaw in DIRS:
            d = frames_dir(args) / (name + dname)
            d.mkdir(parents=True, exist_ok=True)
            meta = {"loop": loop, "delay": every, "frames": []}
            for f in range(0, a.frame_count, every):
                png, side_json = d / f"{f:03d}.png", d / f"{f:03d}.json"
                if not (png.is_file() and side_json.is_file()):      # resumable: skip frames already rendered
                    p, n = m.skin(m.joint_matrices(a, f))
                    img = soften(render(m, p, n, yaw, args.pitch, size, px_per_unit, center, selfillum), ss)
                    bb = img.getbbox() or (0, 0, 1, 1)
                    img.crop(bb).save(png)
                    side_json.write_text(json.dumps([round(origin[0] / ss - bb[0]), round(origin[1] / ss - bb[1])]))
                meta["frames"].append({"file": png.name, "pivot": json.loads(side_json.read_text())})
            (d / "pivots.json").write_text(json.dumps(meta))
            print(name + dname, len(meta["frames"]), "frames", flush=True)


def pack(args):
    """Pack every build/render_frames/<champ>/<Anim><Dir> into its own sheet and write one .anm2 (one layer per sheet)."""
    import json
    out = args.out
    dirs = sorted(p for p in frames_dir(args).iterdir() if (p / "pivots.json").is_file())
    sheets, layers, anim_xml = [], [], []
    for sid, d in enumerate(dirs):
        meta = json.loads((d / "pivots.json").read_text())
        crops = [Image.open(d / fr["file"]) for fr in meta["frames"]]
        sheet_w = 2048
        x = y = row_h = 0
        places = []
        for c in crops:
            w, h = c.size
            if x + w > sheet_w:
                x, y, row_h = 0, y + row_h + 1, 0
            places.append((x, y))
            x += w + 1
            row_h = max(row_h, h)
        sheet = Image.new("RGBA", (sheet_w if y else x, y + row_h + 1), (0, 0, 0, 0))
        for c, pl in zip(crops, places):
            sheet.paste(c, pl)
        fname = f"{args.champ}_{d.name}.png"
        sheet.save(out / fname)
        sheets.append(f'      <Spritesheet Path="{fname}" Id="{sid}"/>')
        layers.append(f'      <Layer Name="{d.name}" Id="{sid}" SpritesheetId="{sid}"/>')
        delay = meta["delay"]
        total = delay * len(crops)
        anim_xml.append(f'    <Animation Name="{d.name}" FrameNum="{total}" Loop="{str(meta["loop"]).lower()}">')
        anim_xml.append(f'      <RootAnimation><Frame {anm2_frame_attrs(Delay=total)}/></RootAnimation>')
        anim_xml.append(f'      <LayerAnimations><LayerAnimation LayerId="{sid}" Visible="true">')
        for c, (cx, cy), fr in zip(crops, places, meta["frames"]):
            pvx, pvy = fr["pivot"]
            anim_xml.append(f'        <Frame {anm2_frame_attrs(XPivot=pvx, YPivot=pvy, XCrop=cx, YCrop=cy, Width=c.size[0], Height=c.size[1], Delay=delay)}/>')
        anim_xml.append('      </LayerAnimation></LayerAnimations>')
        anim_xml.append('      <NullAnimations/>')
        anim_xml.append('      <Triggers/>')
        anim_xml.append('    </Animation>')
        print(fname, sheet.size)
    lines = ['<AnimatedActor>',
             f'  <Info CreatedBy="isaac-league render_champion.py density={args.density}" CreatedOn="" Version="1" Fps="30"/>',
             '  <Content>', '    <Spritesheets>', *sheets, '    </Spritesheets>',
             '    <Layers>', *layers, '    </Layers>',
             '    <Nulls/>', '    <Events/>', '  </Content>',
             '  <Animations DefaultAnimation="IdleDown">', *anim_xml, '  </Animations>', '</AnimatedActor>', '']
    (out / f"{args.champ}.anm2").write_text("\n".join(lines))
    print("wrote", out / f"{args.champ}.anm2")


# --------------------------------------------------------------------------------------------------
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("mode", choices=["preview", "anim", "frames", "pack", "speed"])
    ap.add_argument("--champ", default="aatrox")
    ap.add_argument("--out", type=pathlib.Path, help="default: mod/resources/gfx/generated (git-ignored)")
    ap.add_argument("--anim", default="aatrox_idle1")
    ap.add_argument("--yaw", type=float, nargs="*", default=[0, 90, 180])
    ap.add_argument("--pitch", type=float, default=30)
    ap.add_argument("--hires", type=int, default=384)
    ap.add_argument("--pixel-height", type=int, default=44)
    ap.add_argument("--every", type=int, default=2, help="render every Nth animation frame")
    ap.add_argument("--density", type=int, default=4, help="sprite pixels per Isaac screen point (mod draws at 1/density)")
    ap.add_argument("--supersample", type=int, default=3)
    ap.add_argument("--only", nargs="*", help="frames mode: only these Isaac animations (Idle Walk Attack)")
    args = ap.parse_args()
    generated = REPO / "mod" / "resources" / "gfx" / "generated"
    if args.out is None:
        args.out = generated
    out = args.out.resolve()
    if REPO in out.parents and out != generated and generated not in out.parents and "build" not in out.parts:
        sys.exit("write renders to ../reference, build/ or mod/resources/gfx/generated, not tracked repo folders")
    args.out.mkdir(parents=True, exist_ok=True)

    m = Model(args.champ)
    bind_p, _ = m.skin(m.joint_matrices(None))
    lo, hi = bind_p.min(0), bind_p.max(0)
    center = ((lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2)
    extent = max(hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2]) * 1.25
    scale = args.hires / extent
    size = (args.hires, args.hires)
    print("bounds", lo.round(1), hi.round(1))

    if args.mode == "frames":
        build_frames(m, args, args.only)
        return
    if args.mode == "pack":
        pack(args)
        return
    if args.mode == "speed":
        names = [args.anim] if args.anim != "aatrox_idle1" else [a for n, a, _, _ in SHEET_ANIMS if n == "Walk"]
        for anm_name in names:
            print(anm_name, "ground speed (League units/s at 1x):", round(ground_speed(m, anm_name), 1))
        return

    def frame(anim, f, yaw, tag):
        p, n = m.skin(m.joint_matrices(anim, f))
        # frame the posed model too: a pose that rises above the bind pose (Xerath floats in his idle) was cut off at
        # the top of the canvas, and the versus screen showed him without his head
        plo, phi = np.minimum(lo, p.min(0)), np.maximum(hi, p.max(0))
        pcenter = ((plo[0] + phi[0]) / 2, (plo[1] + phi[1]) / 2)
        pscale = args.hires / (max(phi[0] - plo[0], phi[1] - plo[1], phi[2] - plo[2]) * 1.4)   # room to turn (yaw)
        img = render(m, p, n, yaw, args.pitch, size, pscale, pcenter, m.cfg["self_illumination"])
        img.save(args.out / f"{tag}_hires.png")
        bbox = img.getbbox()
        pixelize(img, args.pixel_height * args.hires // max(1, (bbox[3] - bbox[1]) if bbox else 1)).save(
            args.out / f"{tag}.png")

    if args.mode == "preview":
        a = m.load_anim(args.anim)
        print(args.anim, "duration", a.duration, "fps", a.fps, "tracks", len(a.tracks))
        for yaw in args.yaw:
            frame(None, 0, yaw, f"bind_yaw{int(yaw)}")
            frame(a, 0, yaw, f"{args.anim}_yaw{int(yaw)}")
    else:
        a = m.load_anim(args.anim)
        n_frames = a.frame_count
        for yaw in args.yaw:
            for f in range(0, n_frames, args.every):
                frame(a, f, yaw, f"{args.anim}_yaw{int(yaw)}_{f:03d}")
    print("wrote", args.out)


if __name__ == "__main__":
    main()
