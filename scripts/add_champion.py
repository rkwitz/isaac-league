"""Everything a new champion needs from your League install, in one go (the kit itself is written by hand in
mod/main.lua, from `python scripts/champ_info.py <champ>`):

    python scripts/add_champion.py annie [--skip extract,sounds] [--league "C:\Riot Games\League of Legends"]

Steps (each one its own script, which can also be run alone):
  extract   extract_league.py      base skin files -> ../reference/league/<champ>
  model     export_model.py        mod/resources/gfx/generated/<champ>.l3d (every base animation)
  hud       export_hud.py          the HUD atlas: portrait, ability icons
  vfx       export_vfx.py          <champ>_vfx.pak: the base skin's particle systems
  sounds    extract_sounds.py      <champ>_sfx.pak: every sound and voice event
  players   (here)                 adds the champion to mod/content/players.xml
  select    export_select.py       select/versus/death screen art for every champion in players.xml
Generated files are git-ignored; players.xml is the only tracked file this touches.
"""
import argparse
import os
import pathlib
import re
import subprocess
import sys
import time

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from champ_info import PLAYERS, REF, record, roster, select_cfg  # noqa: E402

SCRIPTS = pathlib.Path(__file__).resolve().parent
STEPS = ["extract", "model", "hud", "vfx", "sounds", "borrow", "players", "targeting", "select"]


def run(*cmd):
    t = time.time()
    print(">", " ".join(str(c) for c in cmd), flush=True)
    subprocess.run([sys.executable, *map(str, cmd)], check=True)
    print(f"  ({time.time() - t:.0f} s)", flush=True)


def sort_players(s):
    """players.xml with the champions in alphabetical order: the select wheel lists them in file order. (A player's
    type id is its place in the file, so a saved run started before a reorder continues as another champion.)"""
    rows = re.findall(r'\t<player name="[^"]+"[^\n]*\n', s)
    start = s.index(rows[0])
    end = s.index("</players>")
    rows.sort(key=lambda r: re.search(r'name="([^"]+)"', r).group(1).lower())
    return s[:start] + "".join(rows) + s[end:]


def add_player(champ):
    if champ in roster():
        return
    name = select_cfg(champ)["title"]
    if name.lower() != champ:
        sys.exit(f"{champ}: players.xml name {name!r} doesn't lower-case to the folder name")
    line = (f'\t<player name="{name}" skin="league_blank.png" portrait="{champ}_portrait.png" '
            f'bigportrait="{champ}_bigportrait.png" nameimage="{champ}_name.png" hp="6" armor="0" black="0" '
            f'coins="0" bombs="1" keys="0" />\n')
    s = PLAYERS.read_text(encoding="utf-8")
    s = s.replace("</players>", line + "</players>", 1)
    PLAYERS.write_text(sort_players(s), encoding="utf-8")
    print("added", name, "to", PLAYERS)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("champ", nargs="+")
    ap.add_argument("--skip", default="", help="comma-separated steps to skip: " + ",".join(STEPS))
    ap.add_argument("--only", default="", help="comma-separated steps to run")
    ap.add_argument("--league", default=os.environ.get("LEAGUE_DIR", r"C:\Riot Games\League of Legends"))
    args = ap.parse_args()
    steps = [s for s in (args.only.split(",") if args.only else STEPS) if s and s not in args.skip.split(",")]
    for champ in (c.lower() for c in args.champ):
        if "extract" in steps and not (REF / champ / "wad" / "data").is_dir():
            run(SCRIPTS / "extract_league.py", champ, "--league", args.league)
        if not record(champ):
            sys.exit(f"{champ}: no character record (extract first)")
        if "model" in steps:
            run(SCRIPTS / "export_model.py", "--champ", champ)
            from champ_info import PETS   # and the models its kit draws beside it (Annie's Tibbers)
            for pet, (own, _) in PETS.items():
                if own == champ:
                    run(SCRIPTS / "export_model.py", "--champ", pet)
        if "hud" in steps:
            run(SCRIPTS / "export_hud.py", "--champ", champ)
        if "vfx" in steps:
            run(SCRIPTS / "export_vfx.py", "--champ", champ)
        if "sounds" in steps:
            run(SCRIPTS / "extract_sounds.py", "--champ", champ, "--league", args.league)
        if "borrow" in steps:   # other champions' effects and sounds its kit casts (Sylas: champ_info.BORROW)
            from champ_info import BORROW
            if champ in BORROW:
                run(SCRIPTS / "borrow_assets.py", "--champ", champ)
        if "players" in steps:
            add_player(champ)
    if "targeting" in steps:   # League's ability indicators, every champion at once (mod/targeters.lua + its pak)
        run(SCRIPTS / "export_targeting.py")
        run(SCRIPTS / "export_marker.py")   # League's curved move-click arrows (shared, cheap to redo)
        run(SCRIPTS / "export_joints.py")     # the joints its effects ride (mod/vfx_joints.lua)
        run(SCRIPTS / "export_missiles.py")   # effect keys League flies as missiles (mod/missile_fx.lua)
        run(SCRIPTS / "export_idle_fx.py")   # each skin's always-on effects (mod/idle_fx.lua), from the paks above
    if "select" in steps:
        run(SCRIPTS / "export_select.py")


if __name__ == "__main__":
    main()
