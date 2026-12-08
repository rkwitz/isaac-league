"""Export a champion's League particle systems for the native effect renderer (native/vfx.cpp).

Writes mod/resources/gfx/generated/<champ>_vfx.pak (git-ignored), built only from your own extracted League
files (../reference/league/<champ>/wad, see extract_league.py):

  * every VfxSystemDefinitionData the base skin's ResourceResolver names, kept in the bin's own field layout
    (as cdtb serialises it), with asset paths swapped for texture and mesh indices,
  * the textures (decoded to RGBA) and particle meshes (.scb/.sco) those systems use,
  * the skeleton's bind pose (for effects that ride a bone) and the skin's submesh names,
  * the ParticleEventData of every animation clip (effects an animation starts on a bone at a frame).

    python scripts/export_vfx.py [--champ aatrox] [--max-tex 512]

File layout (little endian):
  "ILVX" u32 version=1
  u32 json_bytes, then UTF-8 JSON {systems, resolver, events, joints, submeshes, textures, meshes}
  u32 textures, then per texture { u16 w, h; u8 rgba[w*h*4] }   (straight alpha, rows top to bottom)
  u32 meshes, then per mesh { u32 verts; verts * { f32 pos[3], uv[2]; u8 rgba[4] } }   (a triangle list)
"""
import argparse
import glob
import json
import os
import pathlib
import struct
import sys

import numpy as np

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from render_champion import CHAMPS, REPO, WORKSPACE, Model, tex_to_image  # noqa: E402

from pyritofile import skn as _skn, so as _so  # noqa: E402

os.environ.setdefault("CDTB_HASHES_DIR", str(WORKSPACE / "tools" / "cdtb" / "hashes" / "lol"))
from cdtb.binfile import BinFile  # noqa: E402
import binfix  # noqa: E402,F401  (bin types newer than cdtb 1.3.0)
import enum  # noqa: E402


class _SOFlag(enum.IntFlag, **({"boundary": enum.KEEP} if hasattr(enum, "KEEP") else {})):   # pyritofile 0.2.6 rejects .scb flag bits newer than it (KEEP: Python 3.11+, older Pythons keep unknown bits anyway)
    HasVcp = 1
    HasLocalOriginLocatorAndPivot = 2


_so.SOFlag = _SOFlag
import xxhash  # noqa: E402

SHARED = WORKSPACE / "reference" / "league" / "shared"   # League's shared systems (scripts/extract_shared_vfx.py)

# Class names cdtb cannot name (fnv1a of the lowercase name, checked against the hash)
CLASS_NAMES = {"{ee39916f}": "VfxShapePointDoNotUse"}


def fnv1a(s):
    h = 0x811C9DC5
    for c in s.lower().encode():
        h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF
    return h


def load_bin(path):
    with open(path, "rb") as f:
        return BinFile(f).to_serializable()


def wad_path(wad, asset):
    """An asset path as a bin writes it -> the extracted file (lowercase), or None. Falls back to the shared
    systems' assets (extract_shared_vfx.py)."""
    for root in (wad, SHARED / "wad"):
        p = root / asset.lower().replace("\\", "/")
        if p.exists():
            return p
        for ext in (".tex", ".dds"):
            q = p.with_suffix(ext)
            if q.exists():
                return q
    return None


TEX_FIELDS = ("texture", "erosionMapName", "paletteTexture", "particleColorTexture", "textureMult",
              "falloffTexture", "normalMapTexture", "reflectionMapTexture", "rimColorTexture")
MESH_FIELDS = ("mSimpleMeshName", "emissionMeshName")


def _is_file(p):
    try:
        return p.is_file()
    except OSError:   # ENAMETOOLONG on Linux for the longest linked bin names
        return False


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--champ", default="aatrox")
    ap.add_argument("--max-tex", type=int, default=512)
    ap.add_argument("--out", type=pathlib.Path)
    ap.add_argument("--dump-json", type=pathlib.Path, help="also write the JSON part here (for inspection)")
    args = ap.parse_args()
    champ = args.champ
    out = args.out or REPO / "mod" / "resources" / "gfx" / "generated" / f"{champ}_vfx.pak"
    out.parent.mkdir(parents=True, exist_ok=True)
    wad = WORKSPACE / "reference" / "league" / champ / "wad"
    data = wad / "data"

    # --- bins: the skin, every bin it links (systems shared between skins), the animation graph, the character
    entries = {}
    skin = load_bin(data / "characters" / champ / "skins" / "skin0.bin")
    entries.update({k: v for k, v in skin.items() if isinstance(v, dict)})
    linked = sorted(glob.glob(str(data / f"{champ}_skins_*.bin")))
    for rel in skin.get("__linked", []):   # the skin's own list (Kog'Maw keeps them under data/characters/<champ>/)
        rel = rel.lower()
        p = wad / rel
        if not _is_file(p):   # names too long for Windows stay under unknown/<path hash>
            h = xxhash.xxh64(rel.encode()).hexdigest()
            p = wad / "unknown" / h
            if not _is_file(p):   # or cdtb shortened them to <start of the name>.<path hash>.bin (Xerath)
                short = glob.glob(str(wad / pathlib.PurePosixPath(rel).parent / f"*.{h}.bin"))
                if short:
                    p = pathlib.Path(short[0])
        if _is_file(p) and str(p) not in linked:
            linked.append(str(p))
    for f in linked:
        for k, v in load_bin(f).items():
            # the systems, and the skin's resolver when it lives in a linked bin (Mel)
            if isinstance(v, dict) and v.get("__type") in ("VfxSystemDefinitionData", "ResourceResolver"):
                entries.setdefault(k, v)
    # the champion's pets (Annie's Tibbers): their skins' systems and resolver go in the same pak
    from champ_info import PETS
    for pet, (own, folder) in PETS.items():
        if own != champ:
            continue
        pskin = load_bin(data / "characters" / folder / "skins" / "skin0.bin")
        entries.update({k: v for k, v in pskin.items() if isinstance(v, dict)})
        for rel in pskin.get("__linked", []):
            rel = rel.lower()
            p = wad / rel
            if not _is_file(p):
                h = xxhash.xxh64(rel.encode()).hexdigest()
                short = glob.glob(str(wad / pathlib.PurePosixPath(rel).parent / f"*.{h}.bin"))
                p = pathlib.Path(short[0]) if short else wad / "unknown" / h
            if _is_file(p):
                for k, v in load_bin(p).items():
                    if isinstance(v, dict) and v.get("__type") in ("VfxSystemDefinitionData", "ResourceResolver"):
                        entries.setdefault(k, v)
    anim = load_bin(data / "characters" / champ / "animations" / "skin0.bin")
    character = load_bin(data / "characters" / champ / f"{champ}.bin")

    resolver = {}
    # the skin's own resolver: SkinCharacterDataProperties.mResourceResolver, or by name
    # ("Characters/Aatrox/Skins/Skin0/Resources"); Pyke's is only a hash
    own = {v.get("mResourceResolver") for v in skin.values()
           if isinstance(v, dict) and v.get("__type") == "SkinCharacterDataProperties"}
    for k, v in entries.items():
        if v.get("__type") == "ResourceResolver" and ("Skin0" in k or k in own):
            resolver.update(v.get("resourceMap", {}))
    # hashed keys: name them after the system they point at (Aatrox_Base_AA_Hit_Tar01 -> Aatrox_AA_Hit_Tar01)
    for key, target in list(resolver.items()):
        if not key.startswith("{"):
            continue
        if target.startswith("{"):   # hashed target too (Pyke): the system's own particleName names it
            stem = (entries.get(target) or {}).get("particleName") or ""
        else:
            stem = target.rsplit("/", 1)[-1]
        if not stem:
            continue
        cands = (stem.replace("_Base_", "_", 1), stem)
        named = [c for c in cands if "{%08x}" % fnv1a(c) == key]
        # a key that hashes from neither spelling (Pyke_E_Tar for Pyke_Base_E_Tar...) still gets the short name,
        # unless another key already owns it
        for cand in named or [c for c in cands[:1] if c not in resolver]:
            resolver[cand] = target

    systems = {}
    for key, target in resolver.items():
        if target in entries and entries[target].get("__type") == "VfxSystemDefinitionData":
            systems[target] = entries[target]
    # League's shared systems (the recall arrival...), under their mod keys, in every champion's pak
    shared = SHARED / "systems.json"
    if shared.is_file():
        for key, sysdef in json.loads(shared.read_text()).items():
            systems[key], resolver[key] = sysdef, key
    else:
        print("no shared systems: run scripts/extract_shared_vfx.py")
    missing = sorted({t for t in resolver.values() if t not in systems and not t.startswith("{")})
    print(f"{len(systems)} systems, unresolved targets: {missing}")

    # --- assets
    textures, tex_index, meshes, mesh_index = [], {}, [], {}
    absent = set()

    def tex(asset):
        if asset in tex_index:
            return tex_index[asset]
        p = wad_path(wad, asset) if asset else None   # an empty texture name: the emitter draws without one
        if p is None or not p.is_file():
            absent.add(asset)
            return -1
        try:
            if p.suffix == ".dds":   # a real DDS file: PIL reads it (cubemaps and odd formats may not decode)
                from PIL import Image
                img = Image.open(p).convert("RGBA")
            else:
                img = tex_to_image(p).convert("RGBA")
        except Exception as e:  # noqa: BLE001
            print("skip texture", asset, type(e).__name__)
            absent.add(asset)
            return -1
        w, h = img.size
        s = max(w, h)
        if s > args.max_tex:
            img = img.resize((max(1, w * args.max_tex // s), max(1, h * args.max_tex // s)), 1)  # LANCZOS
        tex_index[asset] = len(textures)
        textures.append(img)
        return tex_index[asset]

    def mesh(asset):
        if asset in mesh_index:
            return mesh_index[asset]
        p = wad_path(wad, asset)
        if p is None:
            absent.add(asset)
            return -1
        so = _so.SO()
        try:
            (so.read_scb if p.suffix.lower() == ".scb" else so.read_sco)(str(p))
        except Exception as e:  # noqa: BLE001  (newer mesh layouts pyritofile can't read)
            print("skip mesh", asset, type(e).__name__, e)
            absent.add(asset)
            return -1
        pos = np.array([[v.x, v.y, v.z] for v in so.positions], np.float32)
        idx = np.array(so.indices, np.int64)
        uv = np.array([[u.x, u.y] for u in so.uvs], np.float32) if so.uvs else np.zeros((len(idx), 2), np.float32)
        if getattr(so, "colors", None):
            col = np.array([[c.r, c.g, c.b, c.a] if hasattr(c, "r") else list(c) for c in so.colors], np.float64)
            if col.max() <= 1.0:
                col = col * 255
            col = np.clip(col, 0, 255).astype(np.uint8)
            col = col[idx]
        else:
            col = np.full((len(idx), 4), 255, np.uint8)
        verts = np.zeros(len(idx), dtype=[("p", "<f4", 3), ("uv", "<f4", 2), ("c", "u1", 4)])
        verts["p"] = pos[idx]
        verts["uv"] = uv
        verts["c"] = col
        mesh_index[asset] = len(meshes)
        meshes.append(verts)
        return mesh_index[asset]

    def walk(o):
        if isinstance(o, dict):
            r = {}
            for k, v in o.items():
                if k == "__type" and v in CLASS_NAMES:
                    v = CLASS_NAMES[v]
                if isinstance(v, str) and k in TEX_FIELDS:
                    r[k] = {"tex": tex(v), "path": v}
                elif isinstance(v, str) and k in MESH_FIELDS:
                    r[k] = {"mesh": mesh(v), "path": v}
                else:
                    r[k] = walk(v)
            return r
        if isinstance(o, list):
            return [walk(x) for x in o]
        return o

    systems = {k: walk(v) for k, v in systems.items()}

    # --- animation events (ParticleEventData on each atomic clip)
    graph = next(v for v in anim.values() if isinstance(v, dict) and v.get("__type") == "AnimationGraphData")
    events = []
    for ck, clip in graph.get("mClipDataMap", {}).items():
        res = clip.get("mAnimationResourceData") or {}
        path = res.get("mAnimationFilePath")
        if not path:
            continue
        stem = path.rsplit("/", 1)[-1].rsplit(".", 1)[0].lower()
        tick = clip.get("mTickDuration", 1.0 / 30.0)
        for ek, ev in (clip.get("mEventDataMap") or {}).items():
            if ev.get("__type") != "ParticleEventData":
                continue
            pairs = ev.get("mParticleEventDataPairList") or [{}]
            for pair in pairs:
                events.append({
                    "anim": stem, "key": ev.get("mEffectKey", ""),
                    "start": ev.get("mStartFrame", 0.0) * tick,
                    "end": ev["mEndFrame"] * tick if "mEndFrame" in ev else -1.0,
                    "bone": pair.get("mBoneName", ""), "target": pair.get("mTargetBoneName", ""),
                    "scaleSpeed": bool(ev.get("mScalePlaySpeedWithAnimation", False)),
                    "kill": bool(ev.get("mIsKillEvent", False)),
                    "detach": bool(ev.get("mIsDetachable", False)),
                    "loop": bool(ev.get("mIsLoop", True)),
                })
    print(f"{len(events)} animation particle events")

    # --- skeleton bind pose (global, League units) and submesh names, in the .skl / .skn order the l3d uses
    m = Model(champ)
    joints = []
    for j, jt in enumerate(m.skl.joints):
        glob_bind = np.linalg.inv(m.ibind[j])
        joints.append({"name": jt.name, "hash": "{%08x}" % fnv1a(jt.name),
                       "bind": [round(float(x), 6) for x in glob_bind[:3, :4].reshape(-1)]})
    skn = _skn.SKN()
    skn.read(str(m.base / CHAMPS[champ]["skn"]))
    submeshes = ["{%08x}" % fnv1a(sm.name) for sm in skn.submeshes]

    # --- what the character's spells name (hit effects on basic attacks, missiles, buffs), for the mod
    spells = {}
    for k, v in character.items():
        if isinstance(v, dict) and v.get("__type") == "SpellObject":
            sd = v.get("mSpell") or {}
            info = {f: sd[f] for f in ("mHitEffectKey", "mMissileEffectKey", "mCastTime", "mCastFrame")
                    if f in sd}
            if info:
                spells[v.get("mScriptName", k)] = info

    doc = {"champ": champ, "systems": systems, "resolver": resolver, "events": events, "joints": joints,
           "submeshes": submeshes, "spells": spells,
           "textures": sorted(tex_index, key=tex_index.get), "meshes": sorted(mesh_index, key=mesh_index.get)}
    blob = json.dumps(doc, separators=(",", ":")).encode()
    if args.dump_json:
        args.dump_json.write_text(json.dumps(doc, indent=1))

    with open(out, "wb") as f:
        f.write(b"ILVX" + struct.pack("<I", 1))
        f.write(struct.pack("<I", len(blob)) + blob)
        f.write(struct.pack("<I", len(textures)))
        for img in textures:
            f.write(struct.pack("<2H", *img.size) + img.tobytes())
        f.write(struct.pack("<I", len(meshes)))
        for v in meshes:
            f.write(struct.pack("<I", len(v)) + v.tobytes())
    tex_bytes = sum(i.size[0] * i.size[1] * 4 for i in textures)
    print(f"wrote {out} ({out.stat().st_size / 1e6:.1f} MB: {len(textures)} textures {tex_bytes / 1e6:.1f} MB, "
          f"{len(meshes)} meshes)")
    if absent:
        print("MISSING assets:", *sorted(absent), sep="\n  ")


if __name__ == "__main__":
    main()
