"""Pull files out of your own Isaac install's packed archives (resources/packed/*.a) into reference/isaac/.

Afterbirth+ ships its art in "ARCH000" archives. Names are the paths in tools/ResourceExtractor/filelist.txt,
looked up by two hashes (djb2 and FNV-1a with a custom seed) of the lower-cased path. graphics.a (compression 0) is
XOR-encrypted with a xorshift keystream; the Afterbirth archives (compression 2) hold raw-deflate chunks of 1 KB.
Some Afterbirth chunks are stored encrypted in a way this reader doesn't decode; those files are skipped and the
older copy (if any) is kept. Later archives override earlier ones, as in the game.

    python scripts/extract_isaac.py [--isaac "C:/Program Files (x86)/Steam/steamapps/common/The Binding of Isaac Rebirth"]
                                    [--match "gfx/ui/main menu/|gfx/ui/death"]
"""
import argparse
import os
import pathlib
import re
import struct
import sys
import zlib

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from render_champion import REPO  # noqa: E402

M = 0xFFFFFFFF
ARCHIVES = ["graphics.a", "animations.a", "config.a", "afterbirth.a", "afterbirthp.a"]   # base first, newest last


def _norm(n):
    return n.lower().replace("\\", "/").encode("latin1")


def hash_a(n):
    h = 5381
    for c in _norm(n):
        h = (h * 33 + c) & M
    return h


def hash_b(n):
    h = 0x5BB2220E
    for c in _norm(n):
        h = ((h ^ c) * 0x1000193) & M
    return h


def decrypt(buf, key):
    b = bytearray(buf + b"\0" * ((-len(buf)) % 4))
    for i in range(0, len(b), 4):
        q = list((int.from_bytes(b[i:i + 4], "little") ^ key).to_bytes(4, "little"))
        s = key & 15
        if s == 2:
            q = q[::-1]
        elif s == 9:
            q = [q[1], q[0], q[3], q[2]]
        elif s == 13:
            q = [q[2], q[3], q[0], q[1]]
        b[i:i + 4] = bytes(q)
        key ^= (key << 8) & M
        key ^= key >> 9
        key ^= (key << 23) & M
    return bytes(b[:len(buf)])


def read_entry(comp, ha, hb, raw):
    if comp == 0:
        return decrypt(raw, (hb ^ 0xF9524287) | 1)
    out, i = b"", 0
    while i < len(raw):
        n = struct.unpack_from("<I", raw, i)[0]
        i += 4
        z = zlib.decompressobj(-15)
        out += z.decompress(raw[i:i + n]) + z.flush()
        i += n
    return out


def extract(isaac, match):
    names = [ln.strip() for ln in open(isaac / "tools" / "ResourceExtractor" / "filelist.txt", encoding="latin1")
             if ln.strip() and ln.startswith("resources/")]
    table = {(hash_a(n), hash_b(n)): n for n in names if re.search(match, n, re.I)}
    files = {}
    for arc in ARCHIVES:
        p = isaac / "resources" / "packed" / arc
        if not p.is_file():
            continue
        d = p.read_bytes()
        comp = d[7]
        index, count = struct.unpack_from("<IH", d, 8)
        for k in range(count):
            ha, hb, off, ln, _ = struct.unpack_from("<5I", d, index + 20 * k)
            name = table.get((ha, hb))
            if name:
                try:
                    files[name] = read_entry(comp, ha, hb, d[off:off + ln])
                except zlib.error:
                    print("  can't decode", arc, name, "(keeping the older copy)" if name in files else "")
    return files


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--isaac", type=pathlib.Path, default=pathlib.Path(os.environ.get(
        "ISAAC_DIR", "C:/Program Files (x86)/Steam/steamapps/common/The Binding of Isaac Rebirth")))
    ap.add_argument("--match", default=r"gfx/ui/main menu/character|gfx/ui/death screen|gfx/ui/death portraits|gfx/ui/ui_bosshealthbar")
    args = ap.parse_args()
    out = REPO.parent / "reference" / "isaac"
    for name, data in extract(args.isaac, args.match).items():
        p = out / name
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(data)
        print(name, len(data))


if __name__ == "__main__":
    main()
