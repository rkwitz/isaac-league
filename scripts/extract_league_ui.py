"""Extract the League HUD, cursor, move-marker and default ability-indicator (assets/spells/textures) art from your League install into ../reference/league/ui.

    python scripts/extract_league_ui.py [--league "C:/Riot Games/League of Legends"]

Only files named in ../tools/cdtb/hashes/lol/hashes.ui_subset.txt (filtered from CommunityDragon's hash list) are taken (the overlay needs a few hundred out of Global/UI wads).
Output never goes inside this repo.
"""
import argparse
import os
import pathlib
import sys

REPO = pathlib.Path(__file__).resolve().parents[1]
WORKSPACE = REPO.parent
WANT = ("assets/ux/lol/", "assets/ux/itemshop/", "assets/ux/cursors/", "assets/ux/floatinghealthbars/", "assets/shared/particles/",
        "assets/particles/", "assets/spells/textures/")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--league", type=pathlib.Path, default=pathlib.Path("C:/Riot Games/League of Legends"))
    ap.add_argument("--out", type=pathlib.Path, default=WORKSPACE / "reference" / "league" / "ui")
    args = ap.parse_args()
    from cdtb.wad import Wad
    hash_file = WORKSPACE / "tools" / "cdtb" / "hashes" / "lol" / "hashes.ui_subset.txt"
    hashes = {}
    for line in hash_file.read_text().splitlines():
        h, _, name = line.partition(" ")
        hashes[int(h, 16)] = name

    final = args.league / "Game" / "DATA" / "FINAL"
    wads = [final / "Global.wad.client", final / "UI.wad.client"] + sorted(final.glob("UI.*.wad.client"))
    args.out.mkdir(parents=True, exist_ok=True)
    total = 0
    for wp in wads:
        if not wp.is_file():
            continue
        wad = Wad(str(wp), hashes=hashes)
        keep = [f for f in wad.files if f.path and f.path.startswith(WANT)]
        print(f"{wp.name}: {len(wad.files)} files, {len(keep)} wanted", flush=True)
        with open(wp, "rb") as fh:
            for f in keep:
                dst = args.out / f.path
                if dst.exists():
                    continue
                dst.parent.mkdir(parents=True, exist_ok=True)
                data = wad.read_file_data(fh, f)
                if data is None:
                    continue
                dst.write_bytes(data)
                total += 1
    print("extracted", total, "files into", args.out)


if __name__ == "__main__":
    sys.exit(main())
