"""Extract a champion's files from your own League install into ../reference/league/<champ>.

Needs `pip install cdtb` and CommunityDragon's full hash lists in ../tools/cdtb/hashes/lol_full (see
scripts/fetch_hashes.py; CDTB_HASHES_DIR overrides). Output never goes inside this repo.

Only the base skin is extracted: other skins' models, textures and particles (assets/characters/*/skins/skinNN/) are
skipped unless a base-skin bin names the file, which keeps a champion at ~50-150 MB instead of ~500.

    python scripts/extract_league.py aatrox [--league "C:\\Riot Games\\League of Legends"]
"""
import argparse
import json
import re
import os
import pathlib
import subprocess
import sys

REPO = pathlib.Path(__file__).resolve().parent.parent
WORKSPACE = pathlib.Path(os.environ.get("ISAACLEAGUE_WORKSPACE", REPO.parent))
DEFAULT_LEAGUE = pathlib.Path(r"C:\Riot Games\League of Legends")


OTHER_SKIN = re.compile(r"^assets/characters/[^/]+/skins/(?!base/)[^/]+/")
SKIN_BIN = re.compile(r"^data/characters/[^/]+/skins/skin(\d+)\.bin$")


def extract_base(wad, out):
    """Every file except other skins' assets; those only when the base skin's bins name them."""
    wad.sanitize_paths()
    wad.set_unknown_paths("unknown")
    keep, maybe = [], {}
    for wf in wad.files:
        p = wf.path.replace("\\", "/").lower()
        m = SKIN_BIN.match(p)
        if OTHER_SKIN.match(p) or (m and m.group(1) != "0"):
            maybe[p] = wf
        else:
            keep.append(wf)
    with open(wad.path, "rb") as f:
        def write(wf):
            dst = out / wf.path
            if not dst.is_file():
                wf.extract(f, str(dst), wad.subchunk_toc)
        for wf in keep:
            write(wf)
        # files of other skins the base skin's bins refer to (shared textures and the like)
        named = set()
        for b in (out / "data").rglob("*.bin"):
            if SKIN_BIN.match(b.relative_to(out).as_posix().lower()) and not b.name.lower() == "skin0.bin":
                continue
            named.update(m.group().decode("latin1").lower() for m in re.finditer(rb"assets/[ -~]+?\.[a-z0-9]{2,4}", b.read_bytes(), re.I))
        extra = [maybe[p] for p in named if p in maybe and not SKIN_BIN.match(p)]
        for wf in extra:
            write(wf)
    print(f"extracted {len(keep) + len(extra)} files ({len(maybe) - len(extra)} of other skins skipped)")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("champion")
    ap.add_argument("--league", type=pathlib.Path, default=pathlib.Path(os.environ.get("LEAGUE_DIR", DEFAULT_LEAGUE)))
    args = ap.parse_args()

    full = WORKSPACE / "tools" / "cdtb" / "hashes" / "lol_full"
    os.environ.setdefault("CDTB_HASHES_DIR", str(full if full.is_dir() else WORKSPACE / "tools" / "cdtb" / "hashes" / "lol"))
    from cdtb.wad import Wad  # imported after CDTB_HASHES_DIR is set

    champ = args.champion.lower()
    wad_path = args.league / "Game" / "DATA" / "FINAL" / "Champions" / f"{args.champion.capitalize()}.wad.client"
    if not wad_path.is_file():
        sys.exit(f"not found: {wad_path}")
    out = WORKSPACE / "reference" / "league" / champ
    if REPO in out.resolve().parents:
        sys.exit("refusing to extract into the repo")

    wad = Wad(str(wad_path))
    unknown = sum(1 for f in wad.files if f.path is None)
    print(f"{wad_path.name}: {len(wad.files)} files, {unknown} without a known name")
    extract_base(wad, out / "wad")

    json_dir = out / "data_json"
    json_dir.mkdir(parents=True, exist_ok=True)
    sys.path.insert(0, str(REPO / "scripts"))
    import binfix  # noqa: F401  (bin types newer than cdtb 1.3.0)
    from cdtb.binfile import BinFile
    for b in (out / "wad" / "data" / "characters" / champ).glob("*.bin"):
        try:
            data = BinFile(str(b)).to_serializable()
        except ValueError as e:   # a field type newer than cdtb (and binfix) knows
            if b.stem == champ or "_skin0_" in b.stem + "_" or "root" in b.stem:   # the base skin's: needed
                raise
            print(f"skip {b.name[:60]}: {e} (another skin's bin)")
            continue
        with open(json_dir / (b.stem + ".json"), "w") as f:
            json.dump(data, f, indent=1, default=str)

    meta = args.league / "Game" / "content-metadata.json"
    if meta.is_file():
        print("League version:", json.loads(meta.read_text())["version"])
    print("extracted to", out)


if __name__ == "__main__":
    main()
