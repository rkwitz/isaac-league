"""League's move-click marker: the four arrows are a curved mesh (movement_indicator4.scb), not flat sprites. They
start high and far out and bend down into the ground at the click point, which is why flat quads looked wrong.

Writes mod/resources/gfx/generated/move_marker.mesh (git-ignored) from your own extracted League files:
    "ILMK" u32 version 1, u32 triangle count, then per corner x y z u v (float32; League units, y up, z toward the
    camera). The texture is move_arrow in each champion's HUD pak (export_hud.py). The native overlay loads it.

    python scripts/export_marker.py
"""
import struct
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
SRC = REPO.parent / "reference" / "league" / "ui" / "assets" / "shared" / "particles" / "movement_indicator4.scb"
OUT = REPO / "mod" / "resources" / "gfx" / "generated" / "move_marker.mesh"


def read_scb(path):
    d = path.read_bytes()
    assert d[:8] == b"r3d2Mesh", path
    major, minor = struct.unpack_from("<HH", d, 8)
    nv, nf, _flags = struct.unpack_from("<III", d, 140)
    off = 176
    colors = 0
    if (major, minor) >= (3, 2):
        colors, = struct.unpack_from("<I", d, off)
        off += 4
    verts = [struct.unpack_from("<3f", d, off + 12 * i) for i in range(nv)]
    off += 12 * nv
    if colors:
        off += 4 * nv
    off += 12   # central point
    tris = []
    for _ in range(nf):
        idx = struct.unpack_from("<3I", d, off)
        u = struct.unpack_from("<3f", d, off + 76)
        v = struct.unpack_from("<3f", d, off + 88)
        off += 100
        tris.append([(*verts[idx[k]], u[k], v[k]) for k in range(3)])
    return tris


def main():
    tris = read_scb(SRC)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    with open(OUT, "wb") as f:
        f.write(b"ILMK" + struct.pack("<II", 1, len(tris)))
        for t in tris:
            for c in t:
                f.write(struct.pack("<5f", *c))
    print(f"{OUT}: {len(tris)} triangles")


if __name__ == "__main__":
    main()
