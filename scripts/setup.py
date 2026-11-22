"""Checks and installs for isaac-league.

    python scripts/setup.py doctor     check Isaac, DLC, League and reference folders
    python scripts/setup.py link       link <Isaac>/mods/isaac-league to this repo's mod/ (directory junction)
    python scripts/setup.py copy       copy mod/ into <Isaac>/mods/isaac-league instead of linking
"""
import os
import pathlib
import shutil
import subprocess
import sys

REPO = pathlib.Path(__file__).resolve().parent.parent
MOD_SRC = REPO / "mod"
MOD_NAME = "isaac-league"  # must match <directory> in mod/metadata.xml


def load_env():
    env = REPO / ".env"
    if env.is_file():
        for line in env.read_text().splitlines():
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                k, v = line.split("=", 1)
                os.environ.setdefault(k.strip(), v.strip())


def workspace():
    return pathlib.Path(os.environ.get("ISAACLEAGUE_WORKSPACE", REPO.parent))


def isaac_dir():
    candidates = [os.environ.get("ISAAC_DIR"),
                  r"C:\Program Files (x86)\Steam\steamapps\common\The Binding of Isaac Rebirth",
                  r"C:\Program Files\Steam\steamapps\common\The Binding of Isaac Rebirth"]
    for c in candidates:
        if c and (pathlib.Path(c) / "isaac-ng.exe").is_file():
            return pathlib.Path(c)
    return None


def doctor():
    ok = True

    def check(cond, good, bad):
        nonlocal ok
        print(("  ok   " if cond else "  FAIL ") + (good if cond else bad))
        ok = ok and cond

    isaac = isaac_dir()
    check(isaac is not None, f"Isaac at {isaac}", "Isaac not found; set ISAAC_DIR in .env")
    if isaac:
        packed = isaac / "resources" / "packed"
        check((packed / "afterbirthp.a").is_file(), "Afterbirth+ installed", "Afterbirth+ DLC missing (needed for Lua mods)")
        check((isaac / "resources" / "scripts" / "enums.lua").is_file(), "Lua API present", "resources/scripts/enums.lua missing")
        mod = mods_dir() / MOD_NAME
        check(mod.exists(), f"mod installed at {mod}", "mod not installed; run `setup.py link`")
    ref = pathlib.Path(os.environ.get("LEAGUE_REF_DIR", workspace() / "reference" / "league"))
    check((ref / "aatrox" / "wad").is_dir(), f"Aatrox extracted in {ref}", "Aatrox not extracted; run scripts/extract_league.py aatrox")
    return 0 if ok else 1


def mods_dir():
    # Afterbirth+ loads mods from My Games, not the install folder (savedatapath.txt says "Modding Data Path").
    default = pathlib.Path.home() / "Documents" / "My Games" / "Binding of Isaac Afterbirth+ Mods"
    return pathlib.Path(os.environ.get("ISAAC_MODS_DIR", default))


def target():
    mods = mods_dir()
    mods.mkdir(parents=True, exist_ok=True)
    return mods / MOD_NAME


def link():
    dst = target()
    if dst.exists():
        sys.exit(f"{dst} already exists; remove it first if it's an old copy")
    subprocess.run(["cmd", "/c", "mklink", "/J", str(dst), str(MOD_SRC)], check=True)
    print(f"linked {dst} -> {MOD_SRC}")


def copy():
    dst = target()
    shutil.copytree(MOD_SRC, dst, dirs_exist_ok=True)
    print(f"copied {MOD_SRC} -> {dst}")


def main():
    load_env()
    cmd = sys.argv[1] if len(sys.argv) > 1 else "doctor"
    commands = {"doctor": doctor, "link": link, "copy": copy}
    if cmd not in commands:
        sys.exit(__doc__)
    sys.exit(commands[cmd]() or 0)


if __name__ == "__main__":
    main()
