"""Export League item art for the item system (main.lua "League items", native/overlay.cpp inventory).

Writes mod/resources/gfx/generated/league_items.pak (git-ignored) from your own League install:
  * every pooled item's inventory icon (Global.wad.client, the path items.bin's inventoryIcon names), as item_<id>,
  * the inventory frame and the gold counter, cut out of League's clarity_hudatlas (run scripts/extract_league_ui.py
    first).

    python scripts/export_items.py

Same file layout as export_hud.py's pak ("ILHD"); the overlay loads it next to the champion's HUD pak.
The item numbers themselves (stats, prices, recipes, passives) are in mod/main.lua's ITEMS table, read from
Global.wad.client's "items" bin (items.cdtb.bin in CommunityDragon's naming) and the map11.bin item list.
"""
import io
import os
import pathlib
import struct
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from render_champion import REPO, tex_to_image  # noqa: E402

WORKSPACE = REPO.parent
UI = WORKSPACE / "reference" / "league" / "ui" / "assets"

# item id -> inventoryIcon path inside Global.wad.client (from items.bin's mItemDataClient.inventoryIcon)
ICONS = {
    1001: "assets/items/icons2d/1001_class_t1_bootsofspeed.dds",
    1006: "assets/items/icons2d/1006_tank_t1_rejuvenationbead.dds",
    1011: "assets/items/icons2d/1011_class_t2_giantsbelt.dds",
    1018: "assets/items/icons2d/1018_base_t1_cloakagility.dds",
    1028: "assets/items/icons2d/1028_base_t1_rubycrystal.dds",
    1029: "assets/items/icons2d/1029_base_t1_clotharmor.dds",
    1031: "assets/items/icons2d/1031_base_t2_chainvest.dds",
    1033: "assets/items/icons2d/1033_base_t1_magicmantle.dds",
    1036: "assets/items/icons2d/1036_class_t1_longsword.dds",
    1037: "assets/items/icons2d/1037_class_t1_pickaxe.dds",
    1038: "assets/items/icons2d/1038_marksman_t1_bfsword.dds",
    1042: "assets/items/icons2d/1042_base_t1_dagger.dds",
    1043: "assets/items/icons2d/1043_base_t2_recurvebow.dds",
    1053: "assets/items/icons2d/1053_fighter_t2_vampiricscepter.dds",
    1057: "assets/items/icons2d/1057_tank_t2_negatroncloak.dds",
    2003: "assets/items/icons2d/autoatlas/smallicons/2003_healthpotion_64px.dds",
    2019: "assets/items/icons2d/2019_steel_sigil.dds",
    2021: "assets/items/icons2d/2012_tunneler.dds",
    2022: "assets/items/icons2d/2022_glowingmote.dds",
    3006: "assets/items/icons2d/3006_class_t2_berserkersgreaves.dds",
    3031: "assets/items/icons2d/3031_marksman_t3_infinityedge.dds",
    3044: "assets/items/icons2d/3044_fighter_t2_phage.dds",
    3046: "assets/items/icons2d/3046_marksman_t3_phantomdancer.dds",
    3047: "assets/items/icons2d/3047_class_t2_ninjatabi.dds",
    3051: "assets/items/icons2d/3051_fighter_t2_axeofavarosa.dds",
    3053: "assets/items/icons2d/3053_steraks_gage.dds",
    3057: "assets/items/icons2d/3057_fighter_t2_sheen.dds",
    3066: "assets/items/icons2d/3066_tank_t3_wingedmoonplate.dds",
    3067: "assets/items/icons2d/3067_tank_t1_kindlegem.dds",
    3071: "assets/items/icons2d/3071_fighter_t3_blackcleaver.dds",
    3072: "assets/items/icons2d/3072_fighter_t3_bloodthirster.dds",
    3074: "assets/items/icons2d/3074_fighter_t3_ravenoushydra.dds",
    3077: "assets/items/icons2d/3077_fighter_t2_tiamat.dds",
    3078: "assets/items/icons2d/3078_fighter_t4_trinityforce.dds",
    3083: "assets/items/icons2d/3083_tank_t3_warmogs.dds",
    3086: "assets/items/icons2d/3086_fighter_t2_zeal.dds",
    3091: "assets/items/icons2d/3091_fighter_t3_witsend.dds",
    3111: "assets/items/icons2d/3111_class_t2_mercurystreads.dds",
    3133: "assets/items/icons2d/3133_fighter_t2_caulfieldswarhammer.dds",
    3134: "assets/items/icons2d/3134_assassin_t2_serrateddirk.dds",
    3142: "assets/items/icons2d/3142_assassin_t3_youmuusghostblade.dds",
    3153: "assets/items/icons2d/3153_fighter_t3_bladeoftheruinedking.dds",
    3158: "assets/items/icons2d/3158_class_t2_ionianbootsoflucidity.dds",
    3742: "assets/items/icons2d/3742_tank_t3_deadmansplate.dds",
    3801: "assets/items/icons2d/3801_tank_t2_crystallinebracer.dds",
    6333: "assets/items/icons2d/6333_fighter_t3_deathsdance.dds",
    6672: "assets/items/icons2d/6672_marksman_t4_behemothslayer.dds",
    6690: "assets/items/icons2d/6690_rectrix.dds",
}

# (name, x, y, w, h) inside assets/ux/lol/clarity_hudatlas.tex, measured from the atlas
ATLAS = [
    ("inv_panel", 9, 413, 243, 173),     # inventory: 3x2 item slots, trinket square, shop circle, gold strip
    ("gold_frame", 6, 603, 198, 33),     # gold counter with League's coin
]


def find_league():
    env = os.environ.get("LEAGUE_DIR")
    if env:
        return pathlib.Path(env)
    for line in (REPO / ".env").read_text().splitlines() if (REPO / ".env").is_file() else []:
        if line.startswith("LEAGUE_DIR="):
            return pathlib.Path(line.split("=", 1)[1].strip().strip('"'))
    for p in (pathlib.Path("C:/Riot Games/League of Legends"), pathlib.Path.home() / "mnt" / "League of Legends"):
        if p.is_dir():
            return p
    sys.exit("League install not found: set LEAGUE_DIR in .env")


def read_icons(wad_path):
    import xxhash
    from cdtb.wad import Wad
    want = {xxhash.xxh64(p.encode()).intdigest(): i for i, p in ICONS.items()}
    wad = Wad(str(wad_path))
    out = {}
    with open(wad.path, "rb") as fh:
        for f in wad.files:
            i = want.get(f.path_hash)
            if i is not None:
                out[i] = f.read_data(fh)
    return out


def main():
    league = find_league()
    wad = league / "Game" / "DATA" / "FINAL" / "Global.wad.client"
    out = REPO / "mod" / "resources" / "gfx" / "generated" / "league_items.pak"
    out.parent.mkdir(parents=True, exist_ok=True)
    images = []
    for i, data in sorted(read_icons(wad).items()):
        try:
            im = Image.open(io.BytesIO(data)).convert("RGBA")
        except Exception as e:  # noqa: BLE001
            print("skip", i, type(e).__name__, e)
            continue
        images.append((f"item_{i}", im.resize((64, 64), Image.LANCZOS)))
    missing = sorted(set(ICONS) - {int(n[5:]) for n, _ in images})
    if missing:
        print("missing icons:", missing)
    atlas_path = UI / "ux" / "lol" / "clarity_hudatlas.tex"
    atlas = tex_to_image(atlas_path).convert("RGBA")
    for name, x, y, w, h in ATLAS:
        images.append((name, atlas.crop((x, y, x + w, y + h))))
    with open(out, "wb") as f:
        f.write(b"ILHD" + struct.pack("<II", 1, len(images)))
        for name, img in images:
            a = np.asarray(img, dtype=np.uint8)
            f.write(name.encode()[:31].ljust(32, b"\0") + struct.pack("<II", img.width, img.height) + a.tobytes())
    print("wrote", out, len(images), "images,", round(out.stat().st_size / 1e6, 2), "MB")


if __name__ == "__main__":
    main()
