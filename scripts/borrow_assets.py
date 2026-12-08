"""Copy other champions' spell effects, sounds and icons into a champion's packs (Sylas casts the ultimates he
hijacks with their own League effects, and the DLL loads one champion's packs at a time).

    python scripts/borrow_assets.py --champ sylas

champ_info.BORROW[champ] names, for each source champion, the spell keys borrowed ("R"; "attack" for its basic attacks,
"passive" for its passive), and any other effect or
sound names the spell's code plays (Amumu's curse). From the source's packs
(built by export_vfx.py, extract_sounds.py and export_hud.py) it takes:
  * effects: every effect key the source kit (mod/champions/<source>.lua) names inside that spell's block, every
    key named <Source>_<Key>_..., and the systems those systems name in turn,
  * sounds: every event named inside that spell's block, and every event carrying the spell's League name
    (EzrealR, UFSlash...),
  * the spell's icon, as icon_<key>_<source> (hooks.icon picks it).
Run it after the champion's own vfx/sounds/hud steps (add_champion.py does): it rewrites the three packs in place.
"""
import argparse
import json
import pathlib
import re
import struct
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from render_champion import REPO  # noqa: E402
from champ_info import BORROW, BORROW_TEX  # noqa: E402

GEN = REPO / "mod" / "resources" / "gfx" / "generated"
KITS = REPO / "mod" / "champions"


# --- the three pack formats (see export_vfx.py, extract_sounds.py, export_hud.py)
def read_vfx(p):
    b = p.read_bytes()
    assert b[:4] == b"ILVX", p
    n = struct.unpack_from("<I", b, 8)[0]
    doc = json.loads(b[12:12 + n])
    pos = 12 + n
    texs = []
    count = struct.unpack_from("<I", b, pos)[0]
    pos += 4
    for _ in range(count):
        w, h = struct.unpack_from("<2H", b, pos)
        texs.append(b[pos:pos + 4 + w * h * 4])
        pos += 4 + w * h * 4
    meshes = []
    count = struct.unpack_from("<I", b, pos)[0]
    pos += 4
    for _ in range(count):
        nv = struct.unpack_from("<I", b, pos)[0]
        meshes.append(b[pos:pos + 4 + nv * 24])
        pos += 4 + nv * 24
    return doc, texs, meshes


def write_vfx(p, doc, texs, meshes):
    blob = json.dumps(doc, separators=(",", ":")).encode()
    with open(p, "wb") as f:
        f.write(b"ILVX" + struct.pack("<I", 1) + struct.pack("<I", len(blob)) + blob)
        f.write(struct.pack("<I", len(texs)) + b"".join(texs))
        f.write(struct.pack("<I", len(meshes)) + b"".join(meshes))


def read_sfx(p):
    b = p.read_bytes()
    assert b[:4] == b"LSFX", p
    pos, events = 12, []
    for _ in range(struct.unpack_from("<I", b, 8)[0]):
        n = struct.unpack_from("<H", b, pos)[0]
        name = b[pos + 2:pos + 2 + n].decode()
        pos += 2 + n
        nv = struct.unpack_from("<H", b, pos)[0]
        pos += 2
        oggs = []
        for _ in range(nv):
            off, sz = struct.unpack_from("<II", b, pos)
            oggs.append(b[off:off + sz])
            pos += 8
        events.append((name, oggs))
    return events


def write_sfx(p, events):
    head = bytearray(b"LSFX" + struct.pack("<II", 1, len(events)))
    for name, oggs in events:
        nb = name.encode()
        head += struct.pack("<H", len(nb)) + nb + struct.pack("<H", len(oggs)) + bytes(8 * len(oggs))
    blob, off, pos = bytearray(), len(head), 12
    for name, oggs in events:
        pos += 2 + len(name.encode()) + 2
        for o in oggs:
            struct.pack_into("<II", head, pos, off + len(blob), len(o))
            blob += o
            pos += 8
    p.write_bytes(bytes(head) + bytes(blob))


def read_hud(p):
    b = p.read_bytes()
    assert b[:4] == b"ILHD", p
    pos, imgs = 12, []
    for _ in range(struct.unpack_from("<I", b, 8)[0]):
        name = b[pos:pos + 32].split(b"\0")[0].decode()
        w, h = struct.unpack_from("<II", b, pos + 32)
        imgs.append((name, b[pos + 32:pos + 40 + w * h * 4]))
        pos += 40 + w * h * 4
    return imgs


def write_hud(p, imgs):
    with open(p, "wb") as f:
        f.write(b"ILHD" + struct.pack("<II", 1, len(imgs)))
        for name, rest in imgs:
            f.write(name.encode()[:31].ljust(32, b"\0") + rest)


MAX_TEX = 256   # borrowed textures are capped smaller than a champion's own (twelve ultimates in one pack)


def shrink(t):
    """A texture record (u16 w, h; rgba) no larger than MAX_TEX on its long side."""
    w, h = struct.unpack_from("<2H", t, 0)
    if max(w, h) <= MAX_TEX:
        return t
    from PIL import Image
    img = Image.frombytes("RGBA", (w, h), t[4:])
    s = max(w, h)
    img = img.resize((max(1, w * MAX_TEX // s), max(1, h * MAX_TEX // s)), 1)
    return struct.pack("<2H", *img.size) + img.tobytes()


# --- what a spell names
def spell_block(src, key):
    """The text of `key = {` ... `},` in the source kit, and its League spell name."""
    s = (KITS / f"{src}.lua").read_text(encoding="utf-8")
    i = s.find(f"\n    {key} = {{")
    if i < 0:
        sys.exit(f"{src}.lua has no {key} block")
    j = s.find("\n    },", i)
    blk = s[i:j]
    m = re.search(r'spell = "(\w+)"', blk)
    return blk, (m.group(1) if m else None)


def remap(o, tmap, mmap):
    if isinstance(o, dict):
        if "tex" in o and "path" in o and len(o) == 2:
            return {"tex": tmap.get(o["tex"], -1), "path": o["path"]}
        if "mesh" in o and "path" in o and len(o) == 2:
            return {"mesh": mmap.get(o["mesh"], -1), "path": o["path"]}
        return {k: remap(v, tmap, mmap) for k, v in o.items()}
    if isinstance(o, list):
        return [remap(v, tmap, mmap) for v in o]
    return o


def strings(o, out):
    if isinstance(o, dict):
        for v in o.values():
            strings(v, out)
    elif isinstance(o, list):
        for v in o:
            strings(v, out)
    elif isinstance(o, str):
        out.add(o)
    return out


def indices(o, field, out):
    if isinstance(o, dict):
        if field in o and "path" in o and isinstance(o[field], int) and o[field] >= 0:
            out.add(o[field])
        for v in o.values():
            indices(v, field, out)
    elif isinstance(o, list):
        for v in o:
            indices(v, field, out)
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--champ", required=True)
    args = ap.parse_args()
    champ = args.champ
    global MAX_TEX
    MAX_TEX = BORROW_TEX.get(champ, MAX_TEX)
    plan = BORROW.get(champ)
    if not plan:
        sys.exit(f"{champ}: nothing to borrow (champ_info.BORROW)")
    vdoc, vtex, vmesh = read_vfx(GEN / f"{champ}_vfx.pak")
    sfx = read_sfx(GEN / f"{champ}_sfx.pak")
    hud = read_hud(GEN / f"{champ}_hud.pak")
    have_snd = {n for n, _ in sfx}
    have_img = {n for n, _ in hud}
    for src, keys in plan.items():
        sdoc, stex, smesh = read_vfx(GEN / f"{src}_vfx.pak")
        ssfx = read_sfx(GEN / f"{src}_sfx.pak")
        shud = dict(read_hud(GEN / f"{src}_hud.pak"))
        nfx = nsnd = 0
        extra = {k for k in keys if k not in ("Q", "W", "E", "R", "attack", "passive")}   # effect or sound names the spell's code borrows
        for key in (k for k in keys if k in ("Q", "W", "E", "R", "attack", "passive")):
            blk, spell = spell_block(src, key)
            tag = {"passive": "P", "attack": "BA"}.get(key, key)   # Garen_P_Heal, Garen_BA_...
            if key == "passive":
                spell = "Passive"
            lits = set(re.findall(r'"([^"\n]+)"', blk)) | extra
            # effects: named in the block, or <Source>_<Key>_...
            want = {k for k in sdoc["resolver"] if k in lits or re.match(rf"[A-Za-z]+_(Base_)?{tag}(_|$)", k)}
            # the systems they resolve to, and the systems those name
            todo = [sdoc["resolver"][k] for k in want]
            seen = set()
            while todo:
                t = todo.pop()
                if t in seen or t not in sdoc["systems"]:
                    continue
                seen.add(t)
                for s in strings(sdoc["systems"][t], set()):
                    if s in sdoc["systems"]:
                        todo.append(s)
                    elif s in sdoc["resolver"]:
                        want.add(s)
                        todo.append(sdoc["resolver"][s])
            seen = [t for t in sorted(seen) if t not in vdoc["systems"]]   # (run twice, nothing doubles)
            tmap, mmap = {}, {}
            for t in seen:
                for i in sorted(indices(sdoc["systems"][t], "tex", set())):
                    if i not in tmap:
                        tmap[i] = len(vtex)
                        vtex.append(shrink(stex[i]))
                for i in sorted(indices(sdoc["systems"][t], "mesh", set())):
                    if i not in mmap:
                        mmap[i] = len(vmesh)
                        vmesh.append(smesh[i])
            for t in seen:
                vdoc["systems"][t] = remap(sdoc["systems"][t], tmap, mmap)
            for k in want:
                tgt = sdoc["resolver"][k]   # (a key the source pack can't draw either stays as it is there)
                if k not in vdoc["resolver"] and (tgt in vdoc["systems"] or tgt not in sdoc["systems"]):
                    vdoc["resolver"][k] = sdoc["resolver"][k]
                    nfx += 1
            vdoc["textures"] = vdoc.get("textures", []) + [sdoc["textures"][i] for i in sorted(tmap, key=tmap.get)]
            vdoc["meshes"] = vdoc.get("meshes", []) + [sdoc["meshes"][i] for i in sorted(mmap, key=mmap.get)]
            # sounds: named in the block, or carrying the spell's League name
            for name, oggs in ssfx:
                if name in have_snd:
                    continue
                if name in lits or any(name.startswith(x + "_") for x in lits if x.startswith("sfx_")) or (spell and re.search(rf"_[A-Za-z]*{re.escape(spell)}", name)):
                    sfx.append((name, oggs))
                    have_snd.add(name)
                    nsnd += 1
            if key in ("attack", "passive"):
                continue
            icon = f"icon_{key.lower()}"
            new = f"{icon}_{src}"
            if icon in shud and new not in have_img:
                hud.append((new, shud[icon]))
                have_img.add(new)
        print(f"{src}: {nfx} effects, {nsnd} sounds")
    write_vfx(GEN / f"{champ}_vfx.pak", vdoc, vtex, vmesh)
    write_sfx(GEN / f"{champ}_sfx.pak", sfx)
    write_hud(GEN / f"{champ}_hud.pak", hud)
    for k in ("vfx", "sfx", "hud"):
        p = GEN / f"{champ}_{k}.pak"
        print(f"wrote {p} ({p.stat().st_size / 1e6:.1f} MB)")


if __name__ == "__main__":
    main()
