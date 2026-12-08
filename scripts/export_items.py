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

# item id -> inventoryIcon path inside Global.wad.client (from items.bin's mItemDataClient.inventoryIcon), every item in
# the shop (scripts/gen_shop_items.py)
ICONS = {
    1001: "assets/items/icons2d/1001_class_t1_bootsofspeed.dds",
    1004: "assets/items/icons2d/1004_class_t1_faeriecharm.dds",
    1006: "assets/items/icons2d/1006_tank_t1_rejuvenationbead.dds",
    1011: "assets/items/icons2d/1011_class_t2_giantsbelt.dds",
    1018: "assets/items/icons2d/1018_base_t1_cloakagility.dds",
    1026: "assets/items/icons2d/1026_mage_t1_blastingwand.dds",
    1027: "assets/items/icons2d/1027_base_t1_saphirecrystal.dds",
    1028: "assets/items/icons2d/1028_base_t1_rubycrystal.dds",
    1029: "assets/items/icons2d/1029_base_t1_clotharmor.dds",
    1031: "assets/items/icons2d/1031_base_t2_chainvest.dds",
    1033: "assets/items/icons2d/1033_base_t1_magicmantle.dds",
    1036: "assets/items/icons2d/1036_class_t1_longsword.dds",
    1037: "assets/items/icons2d/1037_class_t1_pickaxe.dds",
    1038: "assets/items/icons2d/1038_marksman_t1_bfsword.dds",
    1042: "assets/items/icons2d/1042_base_t1_dagger.dds",
    1043: "assets/items/icons2d/1043_base_t2_recurvebow.dds",
    1052: "assets/items/icons2d/1052_mage_t2_amptome.dds",
    1053: "assets/items/icons2d/1053_fighter_t2_vampiricscepter.dds",
    1054: "assets/items/icons2d/1054_dorans_shield.tex",
    1055: "assets/items/icons2d/1055_marksman_t1_doransblade.dds",
    1056: "assets/items/icons2d/1056_mage_t1_doransring.dds",
    1057: "assets/items/icons2d/1057_tank_t2_negatroncloak.dds",
    1058: "assets/items/icons2d/1058_mage_t1_largerod.dds",
    1082: "assets/items/icons2d/1082_mage_t1_darkseal.dds",
    1083: "assets/items/icons2d/1083_marksman_t1_cull.dds",
    1086: "assets/items/icons2d/1086_dorans_bow.tex",
    1120: "assets/items/icons2d/1120_dorans_helm.tex",
    2003: "assets/items/icons2d/autoatlas/smallicons/2003_healthpotion_64px.dds",
    2019: "assets/items/icons2d/2019_steel_sigil.dds",
    2020: "assets/items/icons2d/2020_thebrutalizer.dds",
    2021: "assets/items/icons2d/2012_tunneler.dds",
    2022: "assets/items/icons2d/2022_glowingmote.dds",
    2065: "assets/items/icons2d/2065_tank_t4_shurelyasbattlesong.dds",
    2420: "assets/items/icons2d/3191_battlemage_t2_seekersarmguard.dds",
    2421: "assets/items/icons2d/2420_shatteredarmguard.dds",
    2501: "assets/items/icons2d/7111_overlordsbloodmail.dds",
    2502: "assets/items/icons2d/2502_unendingdespair.dds",
    2503: "assets/items/icons2d/2503_blackfiretorch64.dds",
    2504: "assets/items/icons2d/2504_kaenicrookern.dds",
    2508: "assets/items/icons2d/2508_fatedashes64.dds",
    2510: "assets/items/icons2d/2510_apfightersheen.dds",
    2512: "assets/items/icons2d/2512_adcallin.dds",
    2517: "assets/items/icons2d/2517_adfighteromnivamp.dds",
    2522: "assets/items/icons2d/2522_manaactive.dds",
    2523: "assets/items/icons2d/2523_adcscope.dds",
    2524: "assets/items/icons2d/2524_tankasaura.dds",
    2525: "assets/items/icons2d/2525_tanklifeline.dds",
    2526: "assets/items/icons2d/2526_enchantertearbase.dds",
    3003: "assets/items/icons2d/3003_mage_t3_archangelstaff.dds",
    3004: "assets/items/icons2d/3004_marksman_t3_manamune.dds",
    3006: "assets/items/icons2d/3006_class_t2_berserkersgreaves.dds",
    3008: "assets/items/icons2d/3008_gluttonousgreaves.tex",
    3009: "assets/items/icons2d/3009_class_t2_bootsofswiftness.dds",
    3020: "assets/items/icons2d/3020_class_t2_sorcerersshoes.dds",
    3024: "assets/items/icons2d/3024_tank_t2_glacialshroud.dds",
    3031: "assets/items/icons2d/3031_marksman_t3_infinityedge.dds",
    3032: "assets/items/icons2d/3032_yuntalwildarrows.dds",
    3033: "assets/items/icons2d/3033_marksman_t3_mortalreminder.dds",
    3035: "assets/items/icons2d/3035_marksman_t2_lastwhisper.dds",
    3036: "assets/items/icons2d/3036_marksman_t3_dominikregards.dds",
    3041: "assets/items/icons2d/3041_mage_t2_mejaissoulstealer.dds",
    3044: "assets/items/icons2d/3044_fighter_t2_phage.dds",
    3046: "assets/items/icons2d/3046_marksman_t3_phantomdancer.dds",
    3047: "assets/items/icons2d/3047_class_t2_ninjatabi.dds",
    3050: "assets/items/icons2d/3050_enchanter_t3_zekesconvergence.dds",
    3051: "assets/items/icons2d/3051_fighter_t2_axeofavarosa.dds",
    3053: "assets/items/icons2d/3053_steraks_gage.dds",
    3057: "assets/items/icons2d/3057_fighter_t2_sheen.dds",
    3065: "assets/items/icons2d/3065_tank_t3_spiritvisage.dds",
    3066: "assets/items/icons2d/3066_tank_t3_wingedmoonplate.dds",
    3067: "assets/items/icons2d/3067_tank_t1_kindlegem.dds",
    3068: "assets/items/icons2d/3068_tank_t4_sunfireaegis.dds",
    3070: "assets/items/icons2d/3070_all_t1_tearofthegoddess.dds",
    3071: "assets/items/icons2d/3071_fighter_t3_blackcleaver.dds",
    3072: "assets/items/icons2d/3072_fighter_t3_bloodthirster.dds",
    3073: "assets/items/icons2d/3073_hexaegis.dds",
    3074: "assets/items/icons2d/3074_fighter_t3_ravenoushydra.dds",
    3075: "assets/items/icons2d/3075_tank_t3_thornmail.dds",
    3076: "assets/items/icons2d/3076_tank_t2_bramblevest.dds",
    3077: "assets/items/icons2d/3077_fighter_t2_tiamat.dds",
    3078: "assets/items/icons2d/3078_fighter_t4_trinityforce.dds",
    3082: "assets/items/icons2d/3082_tank_t2_wardensmail.dds",
    3083: "assets/items/icons2d/3083_tank_t3_warmogs.dds",
    3084: "assets/items/icons2d/3084_tank_t4_heartsteel.dds",
    3085: "assets/items/icons2d/3085_marksman_t3_runaans.dds",
    3086: "assets/items/icons2d/3086_fighter_t2_zeal.dds",
    3087: "assets/items/icons2d/3087_statikk_shiv.dds",
    3089: "assets/items/icons2d/3089_mage_t3_deathcap.dds",
    3091: "assets/items/icons2d/3091_fighter_t3_witsend.dds",
    3094: "assets/items/icons2d/3094_marksman_t3_rapidfirehandcannon.dds",
    3095: "assets/items/icons2d/3095_windblade.dds",
    3100: "assets/items/icons2d/3100_mage_t3_lichbane.dds",
    3102: "assets/items/icons2d/3102_mage_t3_bansheesveil.dds",
    3107: "assets/items/icons2d/3107_enchanter_t3_redemption.dds",
    3108: "assets/items/icons2d/3108_mage_t2_fiendishcodex.dds",
    3109: "assets/items/icons2d/3109_tank_t3_knightsvow.dds",
    3110: "assets/items/icons2d/3110_tank_t3_frozenheart.dds",
    3111: "assets/items/icons2d/3111_class_t2_mercurystreads.dds",
    3113: "assets/items/icons2d/3113_mage_t2_aetherwisp.dds",
    3114: "assets/items/icons2d/3114_mage_t2_forbiddenidol.dds",
    3115: "assets/items/icons2d/3115_mage_t3_nashorstooth.dds",
    3116: "assets/items/icons2d/3116_mage_t3_rylajscrystalscepter.dds",
    3118: "assets/items/icons2d/3118_malignance.dds",
    3119: "assets/items/icons2d/3119_wintersapproach.dds",
    3123: "assets/items/icons2d/3123_fighter_t2_executionerscalling.dds",
    3124: "assets/items/icons2d/3124_marksman_t3_guinsoosrageblade.dds",
    3133: "assets/items/icons2d/3133_fighter_t2_caulfieldswarhammer.dds",
    3134: "assets/items/icons2d/3134_assassin_t2_serrateddirk.dds",
    3135: "assets/items/icons2d/3135_mage_t3_voidstaff.dds",
    3137: "assets/items/icons2d/3137_cryptbloom.dds",
    3139: "assets/items/icons2d/3139_marksman_t3_mercurialscimitar.dds",
    3140: "assets/items/icons2d/3140_marksman_t2_quicksilversash.dds",
    3142: "assets/items/icons2d/3142_assassin_t3_youmuusghostblade.dds",
    3143: "assets/items/icons2d/3143_tank_t3_randuinsomen.dds",
    3144: "assets/items/icons2d/3144_scoutslingshot.dds",
    3145: "assets/items/icons2d/3145_mage_t2_hextechalternator.dds",
    3146: "assets/items/icons2d/3146_hextechgunblade.dds",
    3147: "assets/items/icons2d/3147_hauntingguise.dds",
    3152: "assets/items/icons2d/3152_mage_t4_hextechrocketbelt.dds",
    3153: "assets/items/icons2d/3153_fighter_t3_bladeoftheruinedking.dds",
    3155: "assets/items/icons2d/3155_fighter_t2_hexdrinker.dds",
    3156: "assets/items/icons2d/3156_fighter_t3_mawofmalmortius.dds",
    3157: "assets/items/icons2d/3157_mage_t3_zhonyashourglass.dds",
    3158: "assets/items/icons2d/3158_class_t2_ionianbootsoflucidity.dds",
    3161: "assets/items/icons2d/3161_fighter_t3_spearofshojin.dds",
    3165: "assets/items/icons2d/3165_mage_t3_morellonomicon.dds",
    3179: "assets/items/icons2d/3179_assassin_t3_umbralglaive.dds",
    3181: "assets/items/icons2d/3181_hullbreaker.dds",
    3190: "assets/items/icons2d/3190_enchanter_t4_locketofironsolari.dds",
    3211: "assets/items/icons2d/3211_tank_t2_spectrescowl.dds",
    3222: "assets/items/icons2d/3222_enchanter_t3_mikaelsblessing.dds",
    3302: "assets/items/icons2d/3302_terminus.dds",
    3504: "assets/items/icons2d/3504_enchanter_t3_ardentcenser.dds",
    3508: "assets/items/icons2d/3508_marksman_t3_essencereaver.dds",
    3742: "assets/items/icons2d/3742_tank_t3_deadmansplate.dds",
    3748: "assets/items/icons2d/3748_fighter_t3_titanichydra.dds",
    3801: "assets/items/icons2d/3801_tank_t2_crystallinebracer.dds",
    3802: "assets/items/icons2d/3802_mage_tier2_lostchapter.dds",
    3803: "assets/items/icons2d/3803_mage_t2_catalystofaeons.dds",
    3814: "assets/items/icons2d/3814_assassin_t3_edgeofnight.dds",
    3865: "assets/items/icons2d/3865_worldatlas.dds",
    3916: "assets/items/icons2d/3916_mage_t2_oblivionorb.dds",
    4005: "assets/items/icons2d/4005_enchanter_t4_imperialmandate.dds",
    4401: "assets/items/icons2d/4401_tank_t3_forceofnature.dds",
    4628: "assets/items/icons2d/4628_mage_t3_horizonfocus.dds",
    4629: "assets/items/icons2d/4629_mage_t3_cosmicdrive.dds",
    4630: "assets/items/icons2d/4630_mage_t2_voidcrystal.dds",
    4632: "assets/items/icons2d/4632_tank_t2_verdantbarrier.dds",
    4633: "assets/items/icons2d/4633_mage_t4_riftmaker.dds",
    4642: "assets/items/icons2d/4642_enchanter_t2_bandleglassmirror.dds",
    4645: "assets/items/icons2d/4645_shadowflame.dds",
    4646: "assets/items/icons2d/4646_stormsurge.dds",
    6333: "assets/items/icons2d/6333_fighter_t3_deathsdance.dds",
    6609: "assets/items/icons2d/6609_fighter_t3_chempunkchainsword.dds",
    6610: "assets/items/icons2d/6610_sunderedsky.dds",
    6616: "assets/items/icons2d/3744_enchanter_t3_staffofflowingwater.dds",
    6617: "assets/items/icons2d/6617_enchanter_t4_moonstonerenewer.dds",
    6620: "assets/items/icons2d/6620_echoes_of_helia.dds",
    6621: "assets/items/icons2d/6621_dawncore.dds",
    6631: "assets/items/icons2d/6631_fighter_t4_stridebreaker.dds",
    6653: "assets/items/icons2d/6653_mage_t4_liandrysanguish.dds",
    6655: "assets/items/icons2d/6655_mage_t4_ludenstempest.dds",
    6657: "assets/items/icons2d/6657_mage_t4_rodofages.dds",
    6660: "assets/items/icons2d/6660_tank_t2_bamiscinder.dds",
    6662: "assets/items/icons2d/6662_tank_t3_iceborngauntlet.dds",
    6664: "assets/items/icons2d/6664_hollowradiance.dds",
    6665: "assets/items/icons2d/6665_tank_t4_jakshotheprotean.dds",
    6670: "assets/items/icons2d/6670_marksman_t2_noonquiver.dds",
    6672: "assets/items/icons2d/6672_marksman_t4_behemothslayer.dds",
    6673: "assets/items/icons2d/6673_marksman_t4_crimsonshieldbow.dds",
    6675: "assets/items/icons2d/6675_navoriflickerblade.dds",
    6676: "assets/items/icons2d/6676_marksman_t3_thecollector.dds",
    6690: "assets/items/icons2d/6690_rectrix.dds",
    6692: "assets/items/icons2d/6692_assassin_t4_eclipse.dds",
    6694: "assets/items/icons2d/6694_assasin_t3_seryldasgrudge.dds",
    6695: "assets/items/icons2d/6695_assassin_t3_serpentsfang.dds",
    6696: "assets/items/icons2d/6696_axiomarc.dds",
    6698: "assets/items/icons2d/6698_profanehydra.dds",
    6699: "assets/items/icons2d/6699_voltaiccyclosword.dds",
    8010: "assets/items/icons2d/8010_bloodletterscurse.dds",
    8020: "assets/items/icons2d/8020_tank_t3_abyssalmask.dds",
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
    # path hashes are matched below, so cdtb needs no hash lists of its own (an empty dir keeps it from asking)
    if "CDTB_HASHES_DIR" not in os.environ:
        import tempfile
        d = pathlib.Path(tempfile.gettempdir()) / "isaac_league_nohashes"
        d.mkdir(exist_ok=True)
        for n in ("hashes.game.txt", "hashes.lcu.txt"):
            (d / n).touch()
        os.environ["CDTB_HASHES_DIR"] = str(d)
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
            if ICONS[i].endswith(".tex"):   # Doran's Shield/Bow/Helm ship as League .tex
                import tempfile
                with tempfile.NamedTemporaryFile(suffix=".tex", delete=False) as t:
                    t.write(data)
                im = tex_to_image(t.name).convert("RGBA")
                os.unlink(t.name)
            else:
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
