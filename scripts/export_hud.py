"""Export the League HUD art for the native overlay (native/overlay.cpp).

Writes mod/resources/gfx/generated/<champ>_hud.pak (git-ignored) from your own extracted League files:
  * the HUD frame pieces, cut out of League's clarity_hudatlas (run scripts/extract_league_ui.py first),
  * the champion's portrait and ability icons, and his ability indicator textures (scripts/extract_league.py),
  * League's cursor and the green move-click arrow.

    python scripts/export_hud.py [--champ aatrox]

File layout (little endian): "ILHD" u32 version=1, u32 count, count * { char name[32]; u32 w, h; u8 rgba[w*h*4] }
"""
import argparse
import pathlib
import struct
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from render_champion import REPO, tex_to_image  # noqa: E402

WORKSPACE = REPO.parent
UI = WORKSPACE / "reference" / "league" / "ui" / "assets"

# (name, x, y, w, h) inside assets/ux/lol/clarity_hudatlas.tex (1024x1024), measured from the atlas
HUD_ATLAS = [
    ("panel", 194, 648, 577, 177),       # ability bar: passive, Q W E R, D F, then health/resource bars
    ("ring", 3, 653, 161, 167),          # champion portrait ring with the level badge
    ("bar_bg", 2, 854, 459, 19),
    ("bar_gold", 2, 876, 459, 18),
    ("bar_red", 2, 898, 459, 18),
    ("bar_green", 2, 920, 459, 18),
    ("bar_blue", 2, 942, 459, 19),
    ("bar_orange", 2, 964, 459, 18),
    ("bar_white", 2, 986, 459, 18),
]


def load(path):
    if path.suffix in (".tga", ".dds"):   # real DDS/TGA files: PIL reads them directly
        return Image.open(path).convert("RGBA")
    return tex_to_image(path).convert("RGBA")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--champ", default="aatrox")
    args = ap.parse_args()
    champ = WORKSPACE / "reference" / "league" / args.champ / "wad" / "assets" / "characters" / args.champ
    out = REPO / "mod" / "resources" / "gfx" / "generated" / f"{args.champ}_hud.pak"
    out.parent.mkdir(parents=True, exist_ok=True)

    images = []
    atlas = load(UI / "ux" / "lol" / "clarity_hudatlas.tex")
    for name, x, y, w, h in HUD_ATLAS:
        images.append((name, atlas.crop((x, y, x + w, y + h))))
    images.append(("portrait", load(champ / "hud" / f"{args.champ}_circle.tex")))
    for key in ("passive", "q", "q2", "q3", "w", "e", "r"):
        images.append((f"icon_{key}", load(champ / "hud" / "icons2d" / f"{args.champ}_{key}.dds")))
    parts = champ / "skins" / "base" / "particles"
    for n in ("q_indicator_01", "q_indicator_02", "q_indicator_03"):
        p = parts / f"{args.champ}_base_{n}.tex"
        if p.is_file():
            images.append((n, load(p)))
    images.append(("cursor", load(UI / "ux" / "cursors" / "hover_precise.tga")))
    images.append(("cursor_enemy", load(UI / "ux" / "cursors" / "hover_enemy_precise.tga")))
    images.append(("move_arrow", load(UI / "shared" / "particles" / "movement_indicator.tex")))

    with open(out, "wb") as f:
        f.write(b"ILHD" + struct.pack("<II", 1, len(images)))
        for name, img in images:
            a = np.asarray(img, dtype=np.uint8)
            f.write(name.encode()[:31].ljust(32, b"\0") + struct.pack("<II", img.width, img.height) + a.tobytes())
            print(f"{name}: {img.width}x{img.height}")
    print("wrote", out, round(out.stat().st_size / 1e6, 1), "MB")


if __name__ == "__main__":
    main()
