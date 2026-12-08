"""Extract League's shared (not champion) particle systems the mod uses from your own League install.

Writes ../reference/league/shared/ (outside the repo):
  * systems.json: {mod key: VfxSystemDefinitionData as cdtb serialises it}
  * wad/<asset path>: the textures and meshes those systems use, from Global.wad.client

export_vfx.py adds these systems to every champion's <champ>_vfx.pak, so the mod plays them like the champion's own.

    python scripts/extract_shared_vfx.py [--league "C:/Riot Games/League of Legends"]

The systems live in one large unnamed bin of Global.wad.client (the global particles bin). cdtb 1.3.0 can't parse every
entry in it, so entries are read one at a time by their length and only the wanted ones are decoded.
"""
import argparse
import io
import json
import os
import pathlib
import struct
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from render_champion import REPO  # noqa: E402

WORKSPACE = REPO.parent
OUT = WORKSPACE / "reference" / "league" / "shared"

# mod key -> bin entry path (fnv1a of the lowercase name is the entry hash)
SYSTEMS = {
    # recall arrival: the blue rings, sky beam and ground lights a champion appears in when he reaches the fountain
    "League_TeleportArrive": "Shared/Particles/teleportarrive",
}
TEX_FIELDS = ("texture", "erosionMapName", "paletteTexture", "particleColorTexture", "textureMult",
              "falloffTexture", "normalMapTexture", "reflectionMapTexture", "rimColorTexture")
MESH_FIELDS = ("mSimpleMeshName", "emissionMeshName")


def fnv1a(s):
    h = 0x811C9DC5
    for c in s.lower().encode():
        h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF
    return h


def assets(o, out):
    if isinstance(o, dict):
        for k, v in o.items():
            if isinstance(v, str) and k in TEX_FIELDS + MESH_FIELDS:
                out.add(v)
            else:
                assets(v, out)
    elif isinstance(o, list):
        for x in o:
            assets(x, out)
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--league", type=pathlib.Path, default=pathlib.Path(os.environ.get(
        "LEAGUE_DIR", "C:/Riot Games/League of Legends")))
    args = ap.parse_args()
    # the workspace's hash lists name the bin fields (files themselves are matched by path hash)
    os.environ.setdefault("CDTB_HASHES_DIR", str(WORKSPACE / "tools" / "cdtb" / "hashes" / "lol"))
    from cdtb.wad import Wad
    from cdtb.binfile import BinReader
    import binfix  # noqa: F401  (bin types newer than cdtb 1.3.0)
    import xxhash

    wad_file = args.league / "Game" / "DATA" / "FINAL" / "Global.wad.client"
    wad = Wad(str(wad_file))
    want = {fnv1a(p): k for k, p in SYSTEMS.items()}
    needles = [struct.pack("<I", h) for h in want]
    found = {}
    with open(wad_file, "rb") as fh:
        for wf in wad.files:
            if len(found) == len(want):
                break
            try:
                data = wf.read_data(fh)
            except Exception:  # noqa: BLE001
                continue
            if data[:4] != b"PROP" or not any(n in data for n in needles):
                continue
            f = io.BytesIO(data)
            f.read(4)
            r = BinReader(f)
            _, _, types = r.read_binfile_header()
            for t in types:
                pos = f.tell()
                length, h = struct.unpack("<LL", data[pos:pos + 8])
                if h in want and want[h] not in found:
                    found[want[h]] = r.read_binfile_entry(t).to_serializable()
                f.seek(pos + 4 + length)
        missing = sorted(set(SYSTEMS) - set(found))
        if missing:
            sys.exit(f"not found in Global.wad.client: {missing}")
        need = set()
        for sysdef in found.values():
            assets(sysdef, need)
        by_hash = {xxhash.xxh64(a.lower().encode()).intdigest(): a.lower() for a in need}
        # a bin may name .dds where the wad ships .tex (and the other way round)
        for a in list(need):
            stem, _, ext = a.lower().rpartition(".")
            for alt in ("tex", "dds"):
                if alt != ext:
                    by_hash[xxhash.xxh64(f"{stem}.{alt}".encode()).intdigest()] = f"{stem}.{alt}"
        got = 0
        for wf in wad.files:
            rel = by_hash.get(wf.path_hash)
            if rel:
                p = OUT / "wad" / rel
                p.parent.mkdir(parents=True, exist_ok=True)
                p.write_bytes(wf.read_data(fh))
                got += 1
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "systems.json").write_text(json.dumps(found, indent=1, default=str))
    print(f"{len(found)} shared systems, {got} asset files -> {OUT}")


if __name__ == "__main__":
    main()
