"""Export a champion's model for the native 3D renderer (native/renderer.cpp).

Writes mod/resources/gfx/generated/<champ>.l3d (git-ignored): mesh, textures and every animation baked to
per-frame skinning matrices. Built only from your own extracted League files.

    python scripts/export_model.py [--champ aatrox]

File layout (little endian):
  "IL3D" u32 version=2
  u32 verts, indices, joints, submeshes, textures, anims
  f32 self_illumination, camera_pitch_deg, units_to_points (already times the skin's skinScale)
  verts * { f32 pos[3], normal[3], uv[2]; u8 joint[4]; f32 weight[4] }
  indices * u16
  submeshes * { u32 index_start, index_count; i32 base_tex, fx_tex, fx_scroll_tex; u8 hidden (bit 0: hidden by
                default, bit 1: hidden while the death animation plays), casts_shadow,
                fx_blend (0 none, 1 alpha, 2 additive); f32 scroll_u, scroll_v, pulse_rate, pulse_max }
  textures * { u32 w, h; u8 rgba[w*h*4] }          (base textures: alpha 0 or 255, a cut-out)
  anims * { char name[32]; u32 frames; f32 fps; f32 mats[frames][joints][3][4] }
"""
import argparse
import pathlib
import struct
import sys

import numpy as np

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from champ_info import Derived, anim_dir, idle_anim, model_cfg  # noqa: E402
from render_champion import alpha_not_cutout, CHAMPS, LU, POINTS_PER_WORLD, REPO, WORKSPACE, Model, tex_to_image  # noqa: E402
from pyritofile import skn as _skn  # noqa: E402

# League's skin materials (data/characters/<champ>/skins/skin0.bin: materialOverride, the skin's Material, and
# initialSubmeshShadowsToHide), approximated for a fixed-function renderer: a glow pass (additive, the mask's
# glowing parts tinted by the material's Color or its gradient, times a scrolling detail channel) and Aatrox's
# banner, a see-through scrolling flame cape with no body texture and no shadow.
SKIN_SCALE = Derived(lambda c: model_cfg(c)["skin_scale"], {"aatrox": 1.09, "kogmaw": 0.7, "xerath": 1.7})   # skin0.bin skinMeshProperties.skinScale
MATERIALS = {
    "aatrox": {
        # Aatrox_VFXBase_inst: Aatrox_Base_R_body_mask through gradient_test_01, pulsing (Pulse_Rate 3, Pulse_Max 0.4)
        "Body": {"glow": "particles/aatrox_base_r_body_mask.tex", "gradient": "shared/gradient_test_01.tex",
                 "pulse": (3.0, 0.4)},
        "Shoulder": {"glow": "particles/aatrox_base_r_body_mask.tex", "gradient": "shared/gradient_test_01.tex",
                     "pulse": (3.0, 0.4)},
        # Sword_inst: Color (1, 0.30, 0.03) x Mask_Intensity 0.79, additive, Scrolling_Rate (0, -1)
        "Sword": {"glow": "particles/aatrox_base_p_sword_mask.tex", "color": (1.0, 0.302, 0.027), "intensity": 0.7925,
                  "scroll": (0.0, -1.0)},
        # Wing_inst: Color (1, 0.25, 0) x 0.94, Scrolling_Rate (-0.5, -0.5)
        "Wings": {"glow": "particles/aatrox_base_r_wing_mask.tex", "color": (1.0, 0.251, 0.0), "intensity": 0.94,
                  "scroll": (-0.5, -0.5)},
        # Banner_inst: red-to-alpha shape (Aatrox_Base_I_Banner R), colour ramp Aatrox_Base_I_Banner_color,
        # flames scrolling at (0, -0.3); no shadow
        "Banner": {"banner": "particles/aatrox_base_i_banner.tex", "ramp": "particles/aatrox_base_i_banner_color.tex",
                   "scroll": (0.0, -0.3), "shadow": False},
    },
}


def _rgba(m, rel):
    """A texture next to the skin (or under assets/shared/materials for "shared/...") as float RGBA 0..1."""
    path = (m.base.parents[3] / "shared" / "materials" / rel[7:]) if rel.startswith("shared/") else m.base / rel
    return np.asarray(tex_to_image(path).convert("RGBA")).astype(np.float32) / 255.0


def _u8(a):
    return (np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8)


def bake_material(m, mat):
    """(fx texture, scrolling detail texture, blend mode) as uint8 RGBA arrays for one submesh's material."""
    if "banner" in mat:
        shape = _rgba(m, mat["banner"])
        ramp = _rgba(m, mat["ramp"])
        h = shape.shape[0]
        rows = ramp[:, ramp.shape[1] // 2, :3]                       # the ramp runs top to bottom
        col = rows[(np.arange(h) * rows.shape[0] // h)]
        fx = np.zeros_like(shape)
        fx[..., :3] = col[:, None, :]
        fx[..., 3] = shape[..., 0]
        detail = np.ones_like(shape)
        detail[..., 3] = np.clip(0.25 + 0.9 * np.maximum(shape[..., 1], shape[..., 2]), 0, 1)
        return _u8(fx), _u8(detail), 1
    mask = _rgba(m, mat["glow"])
    v = mask[..., 0]
    fx = np.ones_like(mask)
    if "gradient" in mat:   # glow colour from the gradient: bright yellow at full mask, deep red as it fades
        g = _rgba(m, mat["gradient"])[0, :, :3]
        v = v * (0.55 + 0.45 * mask[..., 1])
        idx = np.clip(((1 - v) * (g.shape[0] - 1)).astype(int), 0, g.shape[0] - 1)
        fx[..., :3] = g[idx] * v[..., None]
    else:
        fx[..., :3] = np.array(mat["color"], np.float32) * mat["intensity"] * v[..., None]
    detail = np.ones_like(mask)
    detail[..., :3] = (0.45 + 0.55 * mask[..., 1])[..., None]
    return _u8(fx), _u8(detail), 2


ANIMS = {"aatrox": [  # League .anm names to bake (first one is the fallback when the mod asks for an unknown name)
    "aatrox_idle1", "aatrox_sheath_run01", "aatrox_passive_run", "aatrox_attack1", "aatrox_attack3",
    "aatrox_crit", "aatrox_passive_attack", "aatrox_ground_q1", "aatrox_ground_q2", "aatrox_ground_q3",
    "aatrox_channel", "aatrox_spell3", "aatrox_spell3_dash", "aatrox_ult", "aatrox_ult_idle", "aatrox_ult_run",
    "aatrox_ult_q1", "aatrox_ult_q2", "aatrox_ult_q3", "aatrox_death", "aatrox_stunned", "aatrox_taunt",
    "aatrox_laugh", "aatrox_dance_loop", "aatrox_recall", "aatrox_recall_winddown",
    "aatrox_unsheath_run01", "aatrox_unsheath_idle1", "aatrox_passive_idle", "aatrox_spell4", "aatrox_ult_into",
    "aatrox_ult_attack1", "aatrox_ult_attack2", "aatrox_ult_spell_dash", "aatrox_spell3_ult", "aatrox_channel_windup",
    "aatrox_idle_in_sheath", "aatrox_passive_into_idle1", "aatrox_resheath_fullbody", "aatrox_unsheath_to_passive",
    "aatrox_unsheath", "aatrox_sheath_to_attack", "aatrox_attack_into_run", "aatrox_towerattack",
    "aatrox_ground_q1_into_idle", "aatrox_q1_into_run", "aatrox_ground_q2_to_idle", "aatrox_q2_into_run",
    "aatrox_ground_q3_into_idle1", "aatrox_ground_q3_into_run", "aatrox_spell3_to_walk", "aatrox_spell3_dash_to_walk",
    "aatrox_ult_out", "aatrox_ult_idlein", "aatrox_passive_attack_out",
]}
# Other champions: every base-skin .anm, with <champ>_idle1 first (skin-specific clips skipped)


def _fnv1a(s):
    h = 0x811C9DC5
    for c in s.lower().encode():
        h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF
    return h


def death_hidden(champ, names):
    """Submeshes League hides while <champ>_death plays: the death clip's SubmeshVisibilityEventData
    mHideSubmeshList in data/characters/<champ>/animations/skin0.bin (hashed submesh names). Aatrox hides his
    banner there; without it the banner stays rigged to joints the death clip never moves and stretches."""
    from champ_info import char_dir, wad_dir
    path = wad_dir(champ) / char_dir(champ) / "animations" / "skin0.bin"
    try:
        import os
        os.environ.setdefault("CDTB_HASHES_DIR", str(WORKSPACE / "tools" / "cdtb" / "hashes" / "lol"))
        from cdtb.binfile import BinFile
        data = BinFile(str(path)).to_serializable()
    except Exception as e:   # noqa: BLE001
        print("death submeshes: can't read", path, e)
        return set()
    want = f"/{champ}_death.anm"
    hashes = set()

    def walk(x):
        if isinstance(x, dict):
            res = x.get("mAnimationResourceData")
            if isinstance(res, dict) and str(res.get("mAnimationFilePath", "")).lower().endswith(want):
                for ev in (x.get("mEventDataMap") or {}).values():
                    for h in (ev.get("mHideSubmeshList") or []) if isinstance(ev, dict) else []:
                        h = str(h).strip("{}")   # an unhashed name if cdtb knows it (Brand: riotRig:lambert4)
                        hashes.add(int(h, 16) if all(c in "0123456789abcdefABCDEF" for c in h) else _fnv1a(h))
            for v in x.values():
                walk(v)
        elif isinstance(x, list):
            for v in x:
                walk(v)
    walk(data)
    out = {n for n in names if _fnv1a(n) in hashes}
    print("hidden during death:", sorted(out))
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--champ", default="aatrox")
    ap.add_argument("--pitch", type=float, default=56.0, help="camera elevation in degrees (League's camera)")
    ap.add_argument("--out", type=pathlib.Path)
    args = ap.parse_args()
    out = args.out or REPO / "mod" / "resources" / "gfx" / "generated" / f"{args.champ}.l3d"
    out.parent.mkdir(parents=True, exist_ok=True)

    m = Model(args.champ)
    cfg = CHAMPS[args.champ]
    skn = _skn.SKN()
    skn.read(str(m.base / cfg["skn"]))

    textures, tex_names, sub_rows = [], [], []

    def add_tex(key, img):
        if key not in tex_names:
            tex_names.append(key)
            textures.append(img)
        return tex_names.index(key)

    mats = MATERIALS.get(args.champ, {})
    dead_hide = death_hidden(args.champ, [sm.name for sm in skn.submeshes])
    # a champion with forms drawn as other models (Kayn's: champ_info.FORM_SUBMESHES): the submeshes a form hides
    # also go under bit 1, so the kit's skin hook (main.lua: flag 16 on the champion, the form drawn in its pose)
    # leaves only the skeleton, which model-attached effects still follow
    from champ_info import FORM_SUBMESHES, PETS
    for form, (show, hide) in FORM_SUBMESHES.items():
        if PETS[form][0] == args.champ:
            dead_hide = set(dead_hide) | {sm.name for sm in skn.submeshes if sm.name in hide and sm.name not in cfg["hidden"]}
    for sm in skn.submeshes:
        tname = cfg["textures"].get(sm.name, cfg["textures"]["Body"])
        if not (m.base / tname).is_file() and sm.name in cfg["hidden"]:   # Senna's Cloak: hidden, its texture not shipped
            tname = cfg["textures"]["Body"]
        mat = mats.get(sm.name, {})
        base = -1
        if "banner" not in mat:
            img = np.asarray(tex_to_image(m.base / tname)).copy()
            tri = np.array(skn.indices, dtype=np.int64)[sm.index_start:sm.index_start + sm.index_count]
            if alpha_not_cutout(img, m.uv, tri):   # a shader mask, not a cut-out (Evelynn)
                img[..., 3] = 255
            img[..., 3] = np.where(img[..., 3] > 76, 255, 0)
            base = add_tex(tname, img)
        fx = detail = -1
        blend = 0
        if mat:
            fx_img, detail_img, blend = bake_material(m, mat)
            fx = add_tex(sm.name + ":fx", fx_img)
            detail = add_tex(sm.name + ":detail", detail_img)
        scroll = mat.get("scroll", (0.0, 0.0))
        pulse = mat.get("pulse", (0.0, 0.0))
        sub_rows.append((sm.index_start, sm.index_count, base, fx, detail, (1 if sm.name in cfg["hidden"] else 0) | (2 if sm.name in dead_hide else 0),
                         1 if mat.get("shadow", True) else 0, blend, scroll[0], scroll[1], pulse[0], pulse[1]))

    nv, nj = len(m.pos), len(m.skl.joints)
    idx = np.array(skn.indices, dtype=np.uint16)
    anims = []
    names = ANIMS.get(args.champ)
    if names is None:
        found = sorted(p.stem for p in anim_dir(args.champ).glob("*.anm") if "_skin" not in p.stem)
        first = idle_anim(args.champ)   # the first one is the fallback when the mod asks for an unknown name
        names = ([first] if first in found else []) + [n for n in found if n != first]
    for name in names:
        path = anim_dir(args.champ) / f"{name}.anm"
        if not path.is_file():
            print("skip (missing)", name)
            continue
        a = m.load_anim(name)
        frames = a.frame_count
        mats = np.stack([m.joint_matrices(a, f)[:, :3, :4] for f in range(frames)]).astype(np.float32)
        anims.append((name, frames, float(a.fps), mats))
        print(f"{name}: {frames} frames", flush=True)
    if not anims:   # a prop with no clips (Bel'Veth's Void Coral): one frame of its bind pose, so it is drawn
        anims.append(("bind", 1, 30.0, np.stack([m.joint_matrices(None, 0)[:, :3, :4]]).astype(np.float32)))
        print("bind: 1 frame (no clips)", flush=True)

    with open(out, "wb") as f:
        f.write(b"IL3D" + struct.pack("<I", 2))
        f.write(struct.pack("<6I", nv, len(idx), nj, len(sub_rows), len(tex_names), len(anims)))
        f.write(struct.pack("<3f", cfg["self_illumination"], args.pitch,
                            LU * POINTS_PER_WORLD * SKIN_SCALE.get(args.champ, 1.0)))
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
            f.write(struct.pack("<2I3i3B4f", *row))
        for img in textures:
            img = np.ascontiguousarray(img, dtype=np.uint8)
            f.write(struct.pack("<2I", img.shape[1], img.shape[0]) + img.tobytes())
        for name, frames, fps, mats in anims:
            f.write(name.encode()[:31].ljust(32, b"\0") + struct.pack("<If", frames, fps) + mats.tobytes())
    print("wrote", out, round(out.stat().st_size / 1e6, 1), "MB")


if __name__ == "__main__":
    main()
