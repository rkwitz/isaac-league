"""Export League's item shop art for the shop window (native/overlay.cpp draw_shop).

Writes mod/resources/gfx/generated/league_shop.pak (git-ignored), cut out of League's own item shop atlases in
../reference/league/ui/assets/ux/itemshop/ (run scripts/extract_league_ui.py first; it takes assets/ux/itemshop/).

The cut rectangles below are the mTextureUV values of the elements in League's shop scene
(UI.wad.client: clientstates/gameplay/ux/itemshop/uibase, dumped with CDTB's bin-dump). The overlay places each piece at
that element's UIRect (League lays the shop out on a 1600x1200 canvas), so the window is League's layout, not a copy.

    python scripts/export_shop_ui.py

Same file layout as export_hud.py's pak ("ILHD"); the overlay loads it next to league_items.pak.
"""
import pathlib
import struct
import sys

from PIL import Image

REPO = pathlib.Path(__file__).resolve().parents[1]
WORKSPACE = REPO.parent
SHOP = WORKSPACE / "reference" / "league" / "ui" / "assets" / "ux" / "itemshop"
OUT = REPO / "mod" / "resources" / "gfx" / "generated" / "league_shop.pak"

A1, A2, A3, A4 = "itemshop_texture_atlas", "itemshop_texture_atlas_2", "itemshop_texture_atlas_3", "itemshop_texture_atlas4"
# name -> (atlas, u0, v0, u1, v1). Names are the overlay's; the League element each comes from is in the comment.
PIECES = {
    # ItemShop/Backdrop: the window's nine-slice frame and the panel backdrops
    "shop_bd_tl": (A2, 761, 35, 815, 108), "shop_bd_t": (A2, 815, 35, 903, 108), "shop_bd_tr": (A2, 903, 35, 957, 108),
    "shop_bd_l": (A2, 761, 108, 815, 142), "shop_bd_c": (A2, 815, 108, 903, 142), "shop_bd_r": (A2, 903, 108, 957, 142),
    "shop_bd_bl": (A2, 761, 142, 815, 215), "shop_bd_b": (A2, 815, 142, 903, 215), "shop_bd_br": (A2, 903, 142, 957, 215),
    "shop_listbg": (A2, 362, 473, 1011, 1018),        # ItemShop_Magic_ListView
    "shop_treebg": (A3, 385, 446, 800, 892),          # ItemShop_Magic_BuildTree
    "shop_detbg": (A4, 175, 137, 572, 315),           # ItemShop_ItemDetails_Backdrop
    "shop_kl_h": (A1, 108, 277, 757, 278),            # ItemShop_KeyLine_Filters / _Footer
    "shop_kl_tabs": (A1, 110, 311, 759, 313),         # ItemShop_KeyLine_Tabs
    "shop_kl_v": (A1, 1011, 216, 1012, 974),          # ItemShop_KeyLine_Right
    "shop_kl_det": (A1, 206, 300, 589, 301),          # ItemShop_KeyLine_ItemDetailsTop / Tooltip
    "shop_kl_detb": (A1, 196, 289, 611, 290),         # ItemShop_KeyLine_ItemDetailsBottom
    "shop_kl_stat": (A2, 245, 373, 246, 918),         # ItemShop_StatFilters_KeyLine
    "shop_tab": (A1, 380, 199, 595, 248),             # ItemShop_TabButton_Selected
    "shop_close": (A1, 932, 6, 948, 22), "shop_close_h": (A1, 891, 6, 907, 22), "shop_close_c": (A1, 869, 6, 885, 22),
    "shop_buy": (A1, 285, 11, 667, 45), "shop_buy_h": (A1, 285, 47, 667, 81), "shop_buy_c": (A1, 284, 83, 666, 117),
    "shop_buy_d": (A1, 284, 119, 666, 153),           # ItemShop_PurchaseButton states
    "shop_btn": (A3, 871, 11, 975, 45), "shop_btn_h": (A3, 871, 52, 975, 86), "shop_btn_c": (A3, 871, 94, 975, 128),
    "shop_btn_d": (A3, 871, 137, 975, 171),           # ItemShop_SellButton states
    "shop_undo": (A3, 871, 203, 975, 237), "shop_undo_h": (A3, 871, 244, 975, 278),
    "shop_gold": (A1, 2, 2, 34, 30),                  # ItemShop_Footer_GoldIcon
    # search bar
    "shop_sb_l": (A1, 677, 85, 681, 121), "shop_sb_c": (A1, 681, 85, 685, 121), "shop_sb_r": (A1, 685, 85, 689, 121),
    "shop_sb_icon": (A1, 779, 343, 808, 372),
    # class filter row (ItemShop_TabView_AllItems/filter): icon default, hover, clicked/selected
    "shop_f_all": (A1, 222, 95, 244, 117), "shop_f_all_h": (A1, 188, 131, 210, 153), "shop_f_all_s": (A1, 251, 120, 273, 142),
    "shop_f_fighter": (A1, 869, 29, 893, 55), "shop_f_fighter_h": (A1, 897, 28, 921, 54), "shop_f_fighter_s": (A1, 928, 28, 952, 54),
    "shop_f_marksman": (A1, 869, 86, 897, 109), "shop_f_marksman_h": (A1, 899, 86, 927, 109), "shop_f_marksman_s": (A1, 929, 86, 957, 109),
    "shop_f_assassin": (A1, 940, 205, 964, 226), "shop_f_assassin_h": (A1, 940, 232, 964, 253), "shop_f_assassin_s": (A1, 940, 178, 964, 199),
    "shop_f_mage": (A1, 869, 60, 893, 82), "shop_f_mage_h": (A1, 898, 60, 922, 82), "shop_f_mage_s": (A1, 925, 62, 949, 84),
    "shop_f_tank": (A1, 875, 112, 893, 137), "shop_f_tank_h": (A1, 905, 112, 923, 137), "shop_f_tank_s": (A1, 932, 112, 950, 137),
    "shop_f_support": (A1, 843, 216, 869, 238), "shop_f_support_h": (A1, 843, 244, 869, 266), "shop_f_support_s": (A1, 843, 270, 869, 292),
    "shop_f_line": (A1, 605, 174, 633, 178),          # the selected filter's underline
    "shop_invert": (A2, 31, 381, 111, 461), "shop_invert_h": (A2, 448, 139, 528, 219), "shop_invert_c": (A2, 448, 38, 528, 118),
    # stat filters (ItemShop_TabView_AllItems/statfilters): clear-all button and the highlight behind a picked stat
    "shop_s_clear": (A2, 71, 511, 135, 575), "shop_s_clear_h": (A2, 71, 680, 135, 744), "shop_s_clear_c": (A2, 71, 596, 135, 660),
    "shop_s_sel": (A4, 179, 4, 213, 36), "shop_s_hov": (A4, 179, 46, 213, 116),
    # item icon frames (ItemShop_ItemPageTemplate)
    "shop_frame": (A1, 880, 146, 924, 190), "shop_frame_h": (A1, 880, 262, 924, 306),
    "shop_sel": (A1, 943, 316, 995, 390), "shop_hover": (A1, 488, 896, 564, 994),
    "shop_nobuy": (A1, 833, 725, 885, 777), "shop_owned": (A1, 491, 164, 517, 185),
    "shop_slider": (A1, 1000, 135, 1006, 175),         # ItemShop_AllItems_Slider
    "shop_into_empty": (A1, 808, 623, 852, 667),       # ItemShop_BuildsInto_EmptyState
    "shop_tree_v": (A3, 882, 309, 884, 313),           # ItemShop_BuildTreeLine_Vertical
    # side panels: quick-buy boots and consumables, and your inventory, closed and opened
    "shop_boots": (A1, 910, 677, 997, 933), "shop_boots_o": (A2, 212, 14, 402, 270),
    "shop_cons": (A1, 10, 272, 97, 604), "shop_cons_o": (A2, 4, 3, 194, 335),
    "shop_inv": (A3, 924, 812, 1011, 908), "shop_inv_o": (A3, 821, 914, 1011, 1010),
}
# stat filter icons in itemshop_texture_atlas4 (statfilters/*Btn): default, inactive (another stat is picked), selected,
# hover rects as League's elements give them
STATS = {
    "ad": ((2, 2, 20, 20), (28, 3, 46, 21), (54, 3, 72, 21), (82, 4, 100, 22)),
    "crit": ((5, 30, 21, 46), (30, 30, 46, 46), (56, 30, 72, 46), (84, 30, 100, 46)),
    "as": ((3, 55, 21, 73), (28, 55, 46, 73), (54, 55, 72, 73), (82, 55, 100, 73)),
    "onhit": ((2, 83, 23, 101), (27, 83, 48, 101), (53, 83, 74, 101), (81, 83, 102, 101)),
    "apen": ((3, 110, 21, 128), (28, 110, 46, 128), (54, 110, 72, 128), (82, 110, 100, 128)),
    "ap": ((2, 138, 22, 158), (27, 138, 47, 158), (53, 138, 73, 158), (81, 138, 101, 158)),
    "mana": ((5, 168, 19, 186), (30, 168, 44, 186), (56, 168, 70, 186), (84, 168, 98, 186)),
    "mpen": ((3, 195, 21, 213), (28, 195, 46, 213), (54, 195, 72, 213), (82, 195, 100, 213)),
    "hp": ((2, 223, 22, 241), (27, 223, 47, 241), (53, 223, 73, 241), (81, 223, 101, 241)),
    "armor": ((3, 251, 21, 269), (28, 251, 46, 269), (54, 251, 72, 269), (82, 251, 100, 269)),
    "mr": ((3, 278, 21, 296), (28, 278, 46, 296), (54, 278, 72, 296), (82, 278, 100, 296)),
    "ah": ((3, 306, 21, 324), (28, 306, 46, 324), (54, 306, 72, 324), (54, 306, 72, 324)),
    "ms": ((3, 333, 21, 351), (28, 333, 46, 351), (54, 333, 72, 351), (54, 333, 72, 351)),
    "vamp": ((3, 364, 23, 379), (30, 364, 50, 379), (56, 364, 76, 379), (85, 363, 105, 378)),
}


def tex_to_image(path):
    """League .tex (DXT1 / DXT5 / BGRA8, top mip) -> PIL RGBA."""
    data = path.read_bytes()
    if data[:4] != b"TEX\0":
        raise ValueError(f"{path} is not a League .tex")
    w, h = struct.unpack_from("<HH", data, 4)
    fmt = data[9]
    if fmt in (10, 11):
        size, n = ((w + 3) // 4) * ((h + 3) // 4) * 8, 1
    elif fmt == 12:
        size, n = ((w + 3) // 4) * ((h + 3) // 4) * 16, 3
    elif fmt == 20:
        size, n = w * h * 4, 0
    else:
        raise ValueError(f"unsupported tex format {fmt} in {path}")
    raw = data[len(data) - size:]
    if n:
        return Image.frombytes("RGBA", (w, h), raw, "bcn", n)
    return Image.frombytes("RGBA", (w, h), raw, "raw", "BGRA")


def main():
    atlases = {}
    for name in (A1, A2, A3, A4):
        p = SHOP / f"{name}.tex"
        if not p.is_file():
            sys.exit(f"missing {p}: run scripts/extract_league_ui.py first")
        atlases[name] = tex_to_image(p)
    pieces = dict(PIECES)
    for k, rects in STATS.items():
        for suffix, r in zip(("", "_i", "_s", "_h"), rects):
            pieces[f"shop_st_{k}{suffix}"] = (A4, *r)
    out = bytearray(b"ILHD" + struct.pack("<II", 1, len(pieces)))
    for name, (atlas, u0, v0, u1, v1) in pieces.items():
        im = atlases[atlas].crop((u0, v0, u1, v1)).convert("RGBA")
        out += name.encode().ljust(32, b"\0")[:32] + struct.pack("<II", *im.size) + im.tobytes()
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_bytes(bytes(out))
    print(f"wrote {OUT} ({len(pieces)} pieces)")


if __name__ == "__main__":
    main()
