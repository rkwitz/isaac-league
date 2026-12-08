"""Export the League HUD art for the native overlay (native/overlay.cpp).

Writes mod/resources/gfx/generated/<champ>_hud.pak (git-ignored) from your own extracted League files:
  * the HUD frame pieces, cut out of League's clarity_hudatlas (run scripts/extract_league_ui.py first),
  * the champion's portrait and ability icons, and his ability indicator textures (scripts/extract_league.py),
  * League's cursor and the green move-click arrow,
  * simple bomb/card/pill icons for the D and F slots, drawn here (no Isaac art needed).

    python scripts/export_hud.py [--champ aatrox]

File layout (little endian): "ILHD" u32 version=1, u32 count, count * { char name[32]; u32 w, h; u8 rgba[w*h*4] }
"""
import argparse
import pathlib
import struct
import sys

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from render_champion import REPO, tex_to_image  # noqa: E402
from champ_info import Derived, hud_cfg  # noqa: E402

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
    ("minimap_frame", 27, 90, 318, 311),  # the minimap's gold frame (transparent middle)
    ("levelup", 484, 197, 54, 55),        # gold level-up chevron button above an ability
    ("levelup_hover", 543, 197, 54, 55),
]




# Per champion: portrait, ability icons (slot key -> file in hud/icons2d), ability indicator textures, and the
# particle textures main.lua draws as effects (packed as fx_<name>; looked up as <champ>_base_<name>.tex).
CHAMP_HUD = Derived(hud_cfg, {
    "aatrox": {
        "portrait": "aatrox_circle.tex",
        "icons": {k: f"aatrox_{k}.dds" for k in ("passive", "q", "q2", "q3", "w", "e", "r")},
        "indicators": {n: f"skins/base/particles/aatrox_base_{n}.tex" for n in ("q_indicator_01", "q_indicator_02", "q_indicator_03")},
    },
    "pyke": {
        "portrait": "pyke_circle_0.tex",
        "icons": {"passive": "pykepassive.dds", "q": "pykeq.dds", "w": "pykew.dds", "e": "pykee.dds", "r": "pyker.dds"},
        "indicators": {"r_indicator": "hud/textures/pyke_r_indicator.tex"},
        "fx": ["ba_hit_flash", "ba_hit_glow_blend", "q_hit_glow", "q_hit_tar_flash", "q_rope_trail", "q_ranged_mis_glow",
               "q_ground_decal", "q_chargeup_glow_blend", "q_channel_flares", "q_splash_circular", "q_pullback",
               "w_flash", "w_start_burstwater", "w_wisps", "e_clone_trail", "e_land_splash", "e_puddle",
               "e_watersplashes", "e_ground_puddle", "e_hit_dark", "r_indicator_ground", "r_cas_strike", "r_slash",
               "r_spike2", "r_waterspike32", "r_execute_beam", "r_coin", "r_tarbig_splash", "r_burstsmoke",
               "z_splash_circular", "z_smoke", "z_splash_2x2", "passive_flash_halo"],
        # trail textures that run left-right in League; turned so their length runs along v like the others
        "rotate": ["q_rope_trail"],
    },    "kogmaw": {
        "portrait": "kogmaw_circle_0.tex",
        "icons": {"passive": "kogmaw_icathiansurprise.dds", "q": "kogmaw_causticspittle.dds",
                  "w": "kogmaw_bioarcanebarrage.dds", "e": "kogmaw_voidooze.dds", "r": "kogmaw_livingartillery.dds"},
        "indicators": {"r_indicator": "skins/base/particles/kogmaw_base_r_ring_indicator_v2.tex",
                       "r_warning": "skins/base/particles/kogmaw_base_r_warning_area.tex"},
        # fallback quads for when the League particle systems (kogmaw_vfx.pak) aren't there
        "fx": ["w_mis_ball", "w_void_mis_ball", "q_missile_head_half", "q_armor_mr_shred", "e_waterwave",
               "r_floor_puddle", "r_flash", "r_hit_aoering", "p_aoe_explosion", "z_hiteffect", "splash_2x2",
               "splash_2x2_yellow", "w_glow"],
    },
    "xerath": {
        "portrait": "xerath_circle.tex",
        "icons": {"passive": "xerath_passive1.dds", "q": "xerath_q1.dds", "w": "xerath_w1.dds", "e": "xerath_e1.dds",
                  "r": "xerath_r1.dds"},
        "indicators": {"w_targetring": "skins/base/particles/xerath_base_w_targetring.tex",
                       "z_aoe_ring": "skins/base/particles/xerath_base_z_aoe_ring.tex"},
        # fallback quads for when the League particle systems (xerath_vfx.pak) aren't there
        "fx": ["q_beam", "q_beamenergy", "w_blastdome", "w_scorch", "w_skybeam", "z_mortar", "z_mote", "z_nova",
               "z_rings", "z_bolts", "z_praxiswave"],
        # the beam runs left-right in League; turned so its length runs along v like the others
        "rotate": ["q_beam", "q_beamenergy"],
    },
    # Aphelios: Q shows the main-hand weapon's ability, E the off-hand weapon (hooks.icon picks them)
    "aphelios": {
        "portrait": "aphelios_circle_0.tex",
        "icons": {"passive": "apheliosp.dds", "q": "q_calibrum.dds", "w": "apheliosw.dds", "e": "severum_l.dds",
                  "r": "apheliosr.dds",
                  **{f"q_{g}": f"q_{g}.dds" for g in ("calibrum", "severum", "gravitum", "infernum", "crescendum")},
                  **{f"e_{g}": f"{g}_l.dds" for g in ("calibrum", "severum", "gravitum", "infernum", "crescendum")}},
        "indicators": {}, "fx": [],
    },
    # Nidalee: Cougar Form shows the cougar's abilities (hooks.icon picks icon_c<key>)
    "nidalee": {
        "portrait": "nidalee_circle.tex",
        "icons": {"passive": "nidalee_passive.dds", "q": "nidalee_q1.dds", "w": "nidalee_w1.dds", "e": "nidalee_e1.dds",
                  "r": "nidalee_r1.dds", "cq": "nidalee_q2.dds", "cw": "nidalee_w2.dds", "ce": "nidalee_e2.dds",
                  "cr": "nidalee_r2.dds"},
        "indicators": {}, "fx": [],
    },
    # Elise: Spider Form shows the spider's abilities (hooks.icon picks icon_c<key>); one R icon for both
    "elise": {
        "portrait": "elise_circle.tex",
        "icons": {"passive": "elisepassive.dds", "q": "elisehumanq.dds", "w": "elisehumanw.dds", "e": "elisehumane.dds",
                  "r": "eliser.dds", "cq": "elisespiderq.dds", "cw": "elisespiderw.dds", "ce": "elisespidere.dds"},
        "indicators": {}, "fx": [],
    },
    # Jayce: Mercury Cannon shows the cannon's abilities (hooks.icon picks icon_c<key>); he starts with the hammer
    "jayce": {
        "portrait": "jayce_circle.tex",
        "icons": {"passive": "jayce_passive.dds", "q": "jayceq_melee.dds", "w": "jaycew_melee.dds", "e": "jaycee_melee.dds",
                  "r": "jaycer_melee.dds", "cq": "jayceq_ranged.dds", "cw": "jaycew_ranged.dds", "ce": "jaycee_ranged.dds",
                  "cr": "jaycer_ranged.dds"},
        "indicators": {}, "fx": [],
    },
    # Gnar: Mega Gnar shows the big one's abilities (hooks.icon picks icon_c<key>)
    "gnar": {
        "portrait": "gnar_circle.tex",
        "icons": {"passive": "gnar_passive.dds", "q": "gnar_q.dds", "w": "gnar_w.dds", "e": "gnar_e.dds",
                  "r": "gnar_r_grey.dds", "cq": "gnarbig_q.dds", "cw": "gnarbig_w.dds", "ce": "gnarbig_e.dds",
                  "cr": "gnarbig_r.dds"},
        "indicators": {}, "fx": [],
    },
    # Kled: on foot Q is Pocket Pistol (hooks.icon picks icon_cq)
    "kled": {
        "portrait": "kled_circle.tex",
        "icons": {"passive": "kled_p.dds", "q": "kled_q1.dds", "w": "kled_w.dds", "e": "kled_e1.dds", "r": "kled_r.dds",
                  "cq": "kled_q2.dds", "passive_off": "kled_p2.dds"},
        "indicators": {}, "fx": [],
    },
    # LeBlanc: Mimic shows the ability it copies, Distortion's recasts their returns (hooks.icon)
    "leblanc": {
        "portrait": "leblanc_circle_0.tex",
        "icons": {"passive": "leblancp.dds", "q": "leblancq.dds", "w": "leblancw.dds", "e": "leblance.dds", "r": "leblancr.dds",
                  "rq": "leblancrq.dds", "rw": "leblancrw.dds", "re": "leblancre.dds", "wreturn": "leblancwreturn.dds",
                  "rwreturn": "leblancrwreturn.dds"},
        "indicators": {}, "fx": [],
    },
    # Kayn: Rhaast's (s) and the Shadow Assassin's (a) icons once he transforms, R's recast (hooks.icon, passive.icon)
    "kayn": {
        "portrait": "kayn_circle.tex",
        "icons": {"passive": "kayn_passive_primary.dds", "q": "kayn_q_primary.dds", "w": "kayn_w_primary.dds",
                  "e": "kayn_e_primary.dds", "r": "kayn_r1_primary.dds", "r2": "kayn_r2_primary.dds",
                  "ps": "kayn_passive_slay.dds", "qs": "kayn_q_slay.dds", "ws": "kayn_w_slay.dds", "es": "kayn_e_slay.dds",
                  "rs": "kayn_r1_slay.dds", "r2s": "kayn_r2_slay.dds",
                  "pa": "kayn_passive_ass.dds", "qa": "kayn_q_ass.dds", "wa": "kayn_w_ass.dds", "ea": "kayn_e_ass.dds",
                  "r2a": "kayn_r2_ass.dds"},
        "indicators": {}, "fx": [],
    },
    # Hwei: in a mood Q/W/E show that subject's three paintings and R the Wash Brush (hooks.icon picks them)
    "hwei": {
        "portrait": "hwei_circle_0.tex",
        "icons": {"passive": "hweipassive.dds", **{k: f"hwei{k}.dds" for k in ("q", "w", "e", "r", "washbrush",
                  "qq", "qw", "qe", "wq", "ww", "we", "eq", "ew", "ee")}},
        "indicators": {}, "fx": [],
    },
})

FX = ["q_ground_crack_01", "q_ground_crack_03", "q_ground_marks2", "q_impact_swipe", "q_cone_hit", "q_hit_burst",
      "q_impact_glow", "q_magma_hit", "q_smoke_01", "aa_hit_flash", "aa_hit_splash", "aa_trail_01", "e_dash_burst",
      "e_dash_glow", "w_chain_beam", "w_mis_core", "w_zone_activate", "w_cast_ground", "w_circle_break", "w_ground_burn",
      "w_tar_flare", "r_fear_shock", "basic_impact_ring", "z_flash_03", "z_glow_03", "passive_debuff_symbol",
      "magma_flash001"]


def slot_background(ss):
    """A dark square like the backing of a League summoner spell icon: deep teal-blue, lighter in the middle."""
    y, x = np.mgrid[0:ss, 0:ss] / (ss - 1) - 0.5
    r = np.clip(np.sqrt(x * x + y * y) / 0.71, 0, 1)
    top = np.array([70, 112, 140]); edge = np.array([8, 16, 24])
    rgb = top * (1 - r[..., None]) ** 1.2 + edge * (1 - (1 - r[..., None]) ** 1.2)
    rgb = rgb * (1.0 - 0.25 * (y[..., None] + 0.5))   # a touch darker at the bottom
    a = np.full((ss, ss, 1), 255.0)
    im = Image.fromarray(np.concatenate([rgb, a], axis=2).clip(0, 255).astype(np.uint8), "RGBA")
    d = ImageDraw.Draw(im)
    d.rectangle((0, 0, ss - 1, ss - 1), outline=(4, 8, 10, 255), width=max(2, ss // 48))
    return im


def drawn_icons(size=64):
    """Our own icons for the item slots, so D/F show a bomb and a card/pill on a League-style square."""
    ss = size * 4
    out = []
    # bomb: dark sphere, highlight, fuse and spark
    im = Image.new("RGBA", (ss, ss), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    d.ellipse((ss * .14, ss * .26, ss * .80, ss * .92), fill=(38, 40, 46, 255), outline=(150, 158, 172, 255), width=ss // 40)
    d.ellipse((ss * .26, ss * .36, ss * .42, ss * .50), fill=(120, 124, 134, 255))
    d.rectangle((ss * .50, ss * .20, ss * .64, ss * .34), fill=(70, 70, 76, 255))
    d.line((ss * .57, ss * .22, ss * .66, ss * .10, ss * .78, ss * .08), fill=(170, 130, 70, 255), width=ss // 28)
    d.ellipse((ss * .74, ss * .02, ss * .90, ss * .16), fill=(255, 200, 60, 255))
    d.ellipse((ss * .78, ss * .05, ss * .86, ss * .13), fill=(255, 250, 200, 255))
    out.append(("isaac_bomb", im))
    # card: cream card with a red pip
    im = Image.new("RGBA", (ss, ss), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    d.rounded_rectangle((ss * .24, ss * .10, ss * .76, ss * .90), radius=ss // 14, fill=(236, 226, 200, 255),
                        outline=(60, 40, 30, 255), width=ss // 36)
    d.polygon([(ss * .5, ss * .32), (ss * .62, ss * .5), (ss * .5, ss * .68), (ss * .38, ss * .5)], fill=(190, 40, 40, 255))
    out.append(("isaac_card", im))
    # pill: two tone capsule
    im = Image.new("RGBA", (ss, ss), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
    d.rounded_rectangle((ss * .14, ss * .34, ss * .86, ss * .66), radius=int(ss * .16), fill=(230, 230, 236, 255))
    d.rounded_rectangle((ss * .14, ss * .34, ss * .52, ss * .66), radius=int(ss * .16), fill=(60, 130, 220, 255))
    d.rectangle((ss * .34, ss * .34, ss * .52, ss * .66), fill=(60, 130, 220, 255))
    d.rounded_rectangle((ss * .14, ss * .34, ss * .86, ss * .66), radius=int(ss * .16), outline=(30, 30, 40, 255), width=ss // 36)
    out.append(("isaac_pill", im))
    framed = []
    for name, icon in out:
        bg = slot_background(ss)
        # shrink the art a little so it sits inside the square like a spell icon
        art = icon.resize((int(ss * 0.86), int(ss * 0.86)), Image.LANCZOS)
        bg.alpha_composite(art, ((ss - art.width) // 2, (ss - art.height) // 2))
        framed.append((name, bg.resize((size, size), Image.LANCZOS)))
    return framed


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
    cfg = CHAMP_HUD[args.champ]
    images.append(("portrait", load(champ / "hud" / cfg["portrait"])))
    for key, fn in cfg["icons"].items():
        images.append((f"icon_{key}", load(champ / "hud" / "icons2d" / fn)))
    parts = champ / "skins" / "base" / "particles"
    for n, rel in cfg["indicators"].items():
        p = champ / rel
        if p.is_file():
            images.append((n, load(p)))
    # ability effects (League particle textures), drawn by main.lua through native.fx
    for n in cfg.get("fx", FX):
        p = parts / f"{args.champ}_base_{n}.tex"
        if not p.is_file():
            p = parts / f"{args.champ}_{n}.tex"
        try:
            im = load(p)
            if n in cfg.get("rotate", ()):
                im = im.transpose(getattr(Image, "Transpose", Image).ROTATE_90)
            images.append(("fx_" + n, im))
        except Exception as e:  # noqa: BLE001  (a few textures use formats our reader can't decode)
            print("skip", n, type(e).__name__)
    images.append(("cursor", load(UI / "ux" / "cursors" / "hover_precise.tga")))
    images.append(("cursor_enemy", load(UI / "ux" / "cursors" / "hover_enemy_precise.tga")))
    images.append(("move_arrow", load(UI / "shared" / "particles" / "movement_indicator.tex")))
    images += drawn_icons()

    with open(out, "wb") as f:
        f.write(b"ILHD" + struct.pack("<II", 1, len(images)))
        for name, img in images:
            a = np.asarray(img, dtype=np.uint8)
            f.write(name.encode()[:31].ljust(32, b"\0") + struct.pack("<II", img.width, img.height) + a.tobytes())
            print(f"{name}: {img.width}x{img.height}")
    print("wrote", out, round(out.stat().st_size / 1e6, 1), "MB")


if __name__ == "__main__":
    main()
