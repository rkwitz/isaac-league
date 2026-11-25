"""Export a champion's model for the native 3D renderer (native/renderer.cpp).

Writes mod/resources/gfx/generated/<champ>.l3d (git-ignored): mesh, textures and every animation baked to
per-frame skinning matrices. Built only from your own extracted League files.

    python scripts/export_model.py [--champ aatrox]

File layout (little endian):
  "IL3D" u32 version=1
  u32 verts, indices, joints, submeshes, textures, anims
  f32 self_illumination, camera_pitch_deg, units_to_points
  verts * { f32 pos[3], normal[3], uv[2]; u8 joint[4]; f32 weight[4] }
  indices * u16
  submeshes * { u32 index_start, index_count, texture; u8 hidden }
  textures * { u32 w, h; u8 rgba[w*h*4] }          (alpha is 0 or 255: cut-out)
  anims * { char name[32]; u32 frames; f32 fps; f32 mats[frames][joints][3][4] }
"""
import argparse
import pathlib
import struct
import sys

import numpy as np

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from render_champion import CHAMPS, LU, POINTS_PER_WORLD, REPO, Model, tex_to_image  # noqa: E402
from pyritofile import skn as _skn  # noqa: E402

ANIMS = {"aatrox": [  # League .anm names to bake (first one is the fallback when the mod asks for an unknown name)
    "aatrox_idle1", "aatrox_sheath_run01", "aatrox_passive_run", "aatrox_attack1", "aatrox_attack3",
    "aatrox_crit", "aatrox_passive_attack", "aatrox_ground_q1", "aatrox_ground_q2", "aatrox_ground_q3",
    "aatrox_channel", "aatrox_spell3", "aatrox_spell3_dash", "aatrox_ult", "aatrox_ult_idle", "aatrox_ult_run",
    "aatrox_ult_q1", "aatrox_ult_q2", "aatrox_ult_q3", "aatrox_death", "aatrox_stunned", "aatrox_taunt",
    "aatrox_laugh", "aatrox_dance_loop", "aatrox_recall",
    "aatrox_unsheath_run01", "aatrox_unsheath_idle1", "aatrox_passive_idle", "aatrox_spell4", "aatrox_ult_into",
    "aatrox_ult_attack1", "aatrox_ult_attack2", "aatrox_ult_spell_dash", "aatrox_spell3_ult", "aatrox_channel_windup",
    "aatrox_idle_in_sheath", "aatrox_passive_into_idle1", "aatrox_resheath_fullbody", "aatrox_unsheath_to_passive",
    "aatrox_unsheath",
]}
# Other champions: every base-skin .anm, with <champ>_idle1 first (skin-specific clips skipped)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--champ", default="aatrox")
    ap.add_argument("--pitch", type=float, default=30.0)
    ap.add_argument("--out", type=pathlib.Path)
    args = ap.parse_args()
    out = args.out or REPO / "mod" / "resources" / "gfx" / "generated" / f"{args.champ}.l3d"
    out.parent.mkdir(parents=True, exist_ok=True)

    m = Model(args.champ)
    cfg = CHAMPS[args.champ]
    skn = _skn.SKN()
    skn.read(str(m.base / cfg["skn"]))

    tex_names, sub_rows = [], []
    for sm in skn.submeshes:
        tname = cfg["textures"].get(sm.name, cfg["textures"]["Body"])
        if tname not in tex_names:
            tex_names.append(tname)
        sub_rows.append((sm.index_start, sm.index_count, tex_names.index(tname), 1 if sm.name in cfg["hidden"] else 0))

    nv, nj = len(m.pos), len(m.skl.joints)
    idx = np.array(skn.indices, dtype=np.uint16)
    anims = []
    names = ANIMS.get(args.champ)
    if names is None:
        found = sorted(p.stem for p in (m.base / "animations").glob("*.anm") if "_skin" not in p.stem)
        first = f"{args.champ}_idle1"
        names = ([first] if first in found else []) + [n for n in found if n != first]
    for name in names:
        path = m.base / "animations" / f"{name}.anm"
        if not path.is_file():
            print("skip (missing)", name)
            continue
        a = m.load_anim(name)
        frames = a.frame_count
        mats = np.stack([m.joint_matrices(a, f)[:, :3, :4] for f in range(frames)]).astype(np.float32)
        anims.append((name, frames, float(a.fps), mats))
        print(f"{name}: {frames} frames", flush=True)

    with open(out, "wb") as f:
        f.write(b"IL3D" + struct.pack("<I", 1))
        f.write(struct.pack("<6I", nv, len(idx), nj, len(sub_rows), len(tex_names), len(anims)))
        f.write(struct.pack("<3f", cfg["self_illumination"], args.pitch, LU * POINTS_PER_WORLD))
        vt = np.dtype([("p", "<f4", 3), ("n", "<f4", 3), ("uv", "<f4", 2), ("j", "u1", 4), ("w", "<f4", 4)])
        verts = np.zeros(nv, dtype=vt)
        verts["p"] = m.pos[:, :3]
        verts["n"] = m.nrm
        verts["uv"] = m.uv
        verts["j"] = m.joint_of
        verts["w"] = m.weights
        f.write(verts.tobytes())
        f.write(idx.tobytes())
        for row in sub_rows:
            f.write(struct.pack("<3IB", *row))
        for tname in tex_names:
            img = np.asarray(tex_to_image(m.base / tname)).copy()
            img[..., 3] = np.where(img[..., 3] > 76, 255, 0)
            f.write(struct.pack("<2I", img.shape[1], img.shape[0]) + img.tobytes())
        for name, frames, fps, mats in anims:
            f.write(name.encode()[:31].ljust(32, b"\0") + struct.pack("<If", frames, fps) + mats.tobytes())
    print("wrote", out, round(out.stat().st_size / 1e6, 1), "MB")


if __name__ == "__main__":
    main()
