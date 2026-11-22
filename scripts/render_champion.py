"""Render a League champion's 3D model into 2D sprite frames for Isaac.

Reads your own extracted files from ../reference/league/<champ>/wad (see extract_league.py) and writes PNGs to
the output folder you pass (never inside the repo unless it's an ignored build folder).

Needs: numpy, pillow, pyritofile (`pip install pyritofile`).

    python scripts/render_champion.py preview  --out <dir>                 a few test frames
    python scripts/render_champion.py anim     --out <dir> --anim idle1    every frame of one animation
    python scripts/render_champion.py sheet                                Isaac sprite sheet + .anm2 into
                                                                           mod/resources/gfx/generated (git-ignored)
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

# Aatrox base skin. Submesh -> texture, and submeshes hidden by default (skin0.bin: initialSubmeshToHide).
CHAMPS = {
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
    }
}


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


class Model:
    def __init__(self, champ):
        cfg = CHAMPS[champ]
        self.cfg = cfg
        base = WORKSPACE / "reference" / "league" / champ / "wad" / cfg["base"]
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
            if tname not in tex_cache:
                tex_cache[tname] = np.asarray(tex_to_image(base / tname), dtype=np.float32) / 255.0
            t0, t1 = sm.index_start // 3, (sm.index_start + sm.index_count) // 3
            self.tris.append((idx[t0:t1], tex_cache[tname]))
        self.ibind = [trs(j.ibind_translate, j.ibind_rotate, j.ibind_scale) for j in skl.joints]
        self.local_bind = [trs(j.local_translate, j.local_rotate, j.local_scale) for j in skl.joints]

    def load_anim(self, name):
        a = _anm.ANM()
        a.read(str(self.base / "animations" / f"{name}.anm"))
        return a

    def joint_matrices(self, anim=None, frame=0):
        tracks = {}
        if anim is not None:
            for tr in anim.tracks:
                tracks[tr.joint_hash] = tr
        glob = [None] * len(self.skl.joints)
        order = sorted(range(len(self.skl.joints)), key=lambda i: self.skl.joints[i].id)
        for i in order:
            j = self.skl.joints[i]
            local = self.local_bind[i]
            tr = tracks.get(j.hash)
            if tr is not None and tr.poses:
                times = sorted(tr.poses.keys())
                key = min(times, key=lambda k: abs(k - frame))
                p = tr.poses[key]
                t = p.translate or j.local_translate
                r = p.rotate or j.local_rotate
                s = p.scale or j.local_scale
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
DIRS = [("Down", 0), ("Left", 90), ("Up", 180), ("Right", 270)]


def downscale(img, factor, outline=(20, 8, 8, 255)):
    w, h = img.size
    small = img.resize((max(1, round(w * factor)), max(1, round(h * factor))), Image.LANCZOS)
    a = np.asarray(small).copy()
    alpha = a[..., 3] > 110
    a[..., 3] = np.where(alpha, 255, 0)
    edge = np.zeros_like(alpha)
    edge[1:, :] |= alpha[:-1, :]; edge[:-1, :] |= alpha[1:, :]
    edge[:, 1:] |= alpha[:, :-1]; edge[:, :-1] |= alpha[:, 1:]
    edge &= ~alpha
    a[edge] = outline
    return Image.fromarray(a, "RGBA")


def anm2_frame_attrs(**kw):
    base = dict(XPosition=0, YPosition=0, XScale=100, YScale=100, Delay=1, Visible="true", RedTint=255,
                GreenTint=255, BlueTint=255, AlphaTint=255, RedOffset=0, GreenOffset=0, BlueOffset=0, Rotation=0,
                Interpolated="false")
    base.update(kw)
    return " ".join(f'{k}="{v}"' for k, v in base.items())


def build_sheet(m, args, scale, center, size):
    out = args.out
    W, H = size
    origin = ((0 - center[0]) * scale + W / 2, H / 2 + center[1] * scale)
    selfillum = m.cfg["self_illumination"]

    def hires(anim, f, yaw):
        p, n = m.skin(m.joint_matrices(anim, f))
        return render(m, p, n, yaw, args.pitch, size, scale, center, selfillum)

    ref = hires(m.load_anim(SHEET_ANIMS[0][1]), 0, 0)
    bbox = ref.getbbox()
    factor = args.pixel_height / (bbox[3] - bbox[1])
    print("pixel factor", round(factor, 4))

    frames = []   # (anim_name, img, pivot_x, pivot_y, delay)
    anims = []    # (name, loop, [frame indices])
    for name, anm_name, every, loop in SHEET_ANIMS:
        a = m.load_anim(anm_name)
        n_frames = max(1, int(a.duration))
        for dname, yaw in DIRS:
            idx = []
            for f in range(0, n_frames, every):
                img = downscale(hires(a, f, yaw), factor)
                bb = img.getbbox() or (0, 0, 1, 1)
                crop = img.crop(bb)
                px, py = origin[0] * factor - bb[0], origin[1] * factor - bb[1]
                idx.append(len(frames))
                frames.append((crop, round(px), round(py), every))
            anims.append((name + dname, loop, idx))
            print(name + dname, len(idx), "frames")

    # shelf-pack frames into one sheet
    sheet_w = 1024
    x = y = row_h = 0
    places = []
    for crop, _, _, _ in frames:
        w, h = crop.size
        if x + w > sheet_w:
            x, y, row_h = 0, y + row_h + 1, 0
        places.append((x, y))
        x += w + 1
        row_h = max(row_h, h)
    sheet = Image.new("RGBA", (sheet_w, y + row_h + 1), (0, 0, 0, 0))
    for (crop, _, _, _), (px, py) in zip(frames, places):
        sheet.paste(crop, (px, py))
    sheet.save(out / f"{args.champ}.png")

    lines = ['<AnimatedActor>',
             '  <Info CreatedBy="isaac-league render_champion.py" CreatedOn="" Version="1" Fps="30"/>',
             '  <Content>',
             f'    <Spritesheets><Spritesheet Path="{args.champ}.png" Id="0"/></Spritesheets>',
             '    <Layers><Layer Name="body" Id="0" SpritesheetId="0"/></Layers>',
             '    <Nulls/>', '    <Events/>', '  </Content>',
             f'  <Animations DefaultAnimation="IdleDown">']
    for name, loop, idx in anims:
        total = sum(frames[i][3] for i in idx)
        lines.append(f'    <Animation Name="{name}" FrameNum="{total}" Loop="{str(loop).lower()}">')
        lines.append(f'      <RootAnimation><Frame {anm2_frame_attrs(Delay=total)}/></RootAnimation>')
        lines.append('      <LayerAnimations><LayerAnimation LayerId="0" Visible="true">')
        for i in idx:
            crop, pvx, pvy, delay = frames[i]
            cx, cy = places[i]
            lines.append(f'        <Frame {anm2_frame_attrs(XPivot=pvx, YPivot=pvy, XCrop=cx, YCrop=cy, Width=crop.size[0], Height=crop.size[1], Delay=delay)}/>')
        lines.append('      </LayerAnimation></LayerAnimations>')
        lines.append('      <NullAnimations/>')
        lines.append('      <Triggers/>')
        lines.append('    </Animation>')
    lines += ['  </Animations>', '</AnimatedActor>', '']
    (out / f"{args.champ}.anm2").write_text("\n".join(lines))
    print("sheet", sheet.size, "frames", len(frames))


# --------------------------------------------------------------------------------------------------
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("mode", choices=["preview", "anim", "sheet"])
    ap.add_argument("--champ", default="aatrox")
    ap.add_argument("--out", type=pathlib.Path, help="default: mod/resources/gfx/generated (git-ignored)")
    ap.add_argument("--anim", default="aatrox_idle1")
    ap.add_argument("--yaw", type=float, nargs="*", default=[0, 90, 180])
    ap.add_argument("--pitch", type=float, default=30)
    ap.add_argument("--hires", type=int, default=384)
    ap.add_argument("--pixel-height", type=int, default=44)
    ap.add_argument("--every", type=int, default=2, help="render every Nth animation frame")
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

    if args.mode == "sheet":
        build_sheet(m, args, scale, center, size)
        return

    def frame(anim, f, yaw, tag):
        p, n = m.skin(m.joint_matrices(anim, f))
        img = render(m, p, n, yaw, args.pitch, size, scale, center, m.cfg["self_illumination"])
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
        n_frames = max(1, int(a.duration))  # pyritofile: duration is a frame count
        for yaw in args.yaw:
            for f in range(0, n_frames, args.every):
                frame(a, f, yaw, f"{args.anim}_yaw{int(yaw)}_{f:03d}")
    print("wrote", args.out)


if __name__ == "__main__":
    main()
