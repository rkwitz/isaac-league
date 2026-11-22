"""Extract a champion's files from your own League install into ../reference/league/<champ>.

Needs `pip install cdtb` and hash lists (`cdtb fetch-hashes`, or set CDTB_HASHES_DIR to
../tools/cdtb/hashes/lol). Output never goes inside this repo.

    python scripts/extract_league.py aatrox [--league "C:\\Riot Games\\League of Legends"]
"""
import argparse
import json
import os
import pathlib
import subprocess
import sys

REPO = pathlib.Path(__file__).resolve().parent.parent
WORKSPACE = pathlib.Path(os.environ.get("ISAACLEAGUE_WORKSPACE", REPO.parent))
DEFAULT_LEAGUE = pathlib.Path(r"C:\Riot Games\League of Legends")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("champion")
    ap.add_argument("--league", type=pathlib.Path, default=pathlib.Path(os.environ.get("LEAGUE_DIR", DEFAULT_LEAGUE)))
    args = ap.parse_args()

    os.environ.setdefault("CDTB_HASHES_DIR", str(WORKSPACE / "tools" / "cdtb" / "hashes" / "lol"))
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
    wad.extract(str(out / "wad"), overwrite=False)

    json_dir = out / "data_json"
    json_dir.mkdir(parents=True, exist_ok=True)
    for b in (out / "wad" / "data" / "characters" / champ).glob("*.bin"):
        with open(json_dir / (b.stem + ".json"), "w") as f:
            subprocess.run([sys.executable, "-m", "cdtb", "bin-dump", "--json", str(b)], stdout=f, check=True)

    meta = args.league / "Game" / "content-metadata.json"
    if meta.is_file():
        print("League version:", json.loads(meta.read_text())["version"])
    print("extracted to", out)


if __name__ == "__main__":
    main()
