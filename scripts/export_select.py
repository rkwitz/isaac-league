"""Character select / versus screen art for each champion, from your own extracted League files.

Writes (git-ignored) mod/resources/gfx/generated/select/:
  * <champ>_portrait.png     a 480x1024 sheet: the versus-screen portrait in the top-left 112x80 (Isaac's
                             playerportrait frame) and a 48x48 wheel portrait in every cell the character select
                             wheel crops from (gfx/ui/main menu/CharacterPortraits.anm2 draws modded characters from
                             their portrait image with a vanilla character's crop)
  * <champ>_bigportrait.png  112x112  the floor-transition screen (Isaac's playerportraitbig size)
  * <champ>_name.png         a 480x1024 sheet: the name in the top-left 224x64 (versus screen) and in every 80x32
                             name cell of CharacterMenu.anm2
content/players.xml points portraitroot/bigportraitroot/nameimageroot at that folder.

Character select menu (needs scripts/extract_isaac.py run first, for Isaac's own menu page):
Afterbirth+ shows a modded character on the select screen only when the mod has content/gfx/CharacterMenu.anm2,
content/gfx/CharacterPortraits.anm2 and content/gfx/Death Screen.anm2, each with an animation named exactly like the
character in players.xml (found by reading the game's code: it loads <mod>/content/gfx/<file> for every modded
player). This writes those three files (git-ignored) plus their sheet, gfx/league_select/menu.png:
  * CharacterMenu "<Name>":      Isaac's menu page with our name, life/speed/power marks from League stats (STATS),
                                 and the League passive as the starting "item"
  * CharacterPortraits "<Name>": the 48x48 wheel portrait
  * Death Screen "<Name>":       the small portrait and name on the death diary
The art is League's square champion portrait (hud/<champ>_square.tex).

    python scripts/export_select.py [--champ aatrox pyke] [--names-only]   (default: every champion in players.xml)
"""
import argparse
import pathlib
import sys

import re

from PIL import Image, ImageDraw, ImageFilter, ImageFont

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from export_hud import load  # noqa: E402
from render_champion import REPO  # noqa: E402
from champ_info import Derived, roster, select_cfg, tally  # noqa: E402

WORKSPACE = REPO.parent
SQUARE = Derived(lambda c: select_cfg(c)["square"], {"aatrox": "aatrox_square.tex", "pyke": "pyke_square_0.tex", "kogmaw": "kogmaw_square_0.tex",
          "xerath": "xerath_square.tex"})
NAME = Derived(lambda c: select_cfg(c)["name"], {"aatrox": "AATROX", "pyke": "PYKE", "kogmaw": "KOG'MAW", "xerath": "XERATH"})
TITLE = Derived(lambda c: select_cfg(c)["title"], {"kogmaw": "KogMaw"})   # the players.xml name, when it isn't NAME capitalized
# Tally marks on the select page (Isaac's own 1-4 marks in charactermenu.png). Read from each champion's League base
# stats (patch 16.1) against the League roster, the way Isaac rates its characters:
#   Aatrox  life 4 (650 HP, +114 per level, and the most self-healing of the two)   speed 3 (345, above most)
#           power 3 (60 AD, +5 per level)
#   Pyke    life 3 (670 HP, but his passive turns any bonus health into AD)          speed 2 (330, among the slowest)
#           power 3 (62 AD, burst and executes)
#   Kog'Maw life 2 (635 HP, +99 per level, the frailest, though he keeps fighting after death)
#           speed 2 (330)   power 4 (61 AD, the fastest attacks and %max health damage)
#   Xerath  life 1 (575 HP, +106 per level, the frailest of them, no self-healing)   speed 2 (340)
#           power 4 (the longest-range burst: Arcanopulse, Eye of Destruction and five-shot Rite of the Arcane)
STATS = Derived(tally, {"aatrox": {"Life Stat": 4, "Speed Stat": 3, "Power Stat": 3},
         "pyke": {"Life Stat": 3, "Speed Stat": 2, "Power Stat": 3},
         "kogmaw": {"Life Stat": 2, "Speed Stat": 2, "Power Stat": 4},
         "xerath": {"Life Stat": 1, "Speed Stat": 2, "Power Stat": 4}})
TALLY = {1: (80, 480), 2: (112, 480), 3: (80, 512), 4: (112, 512)}   # XCrop, YCrop of 1-4 marks (32x32)
GOLD = (240, 230, 210, 255)        # League's title text: warm off-white with a gold edge
EDGE = (120, 90, 40, 255)
FONTS = ["C:/Windows/Fonts/georgiab.ttf", "C:/Windows/Fonts/timesbd.ttf",
         "/usr/share/fonts/truetype/google-fonts/Cinzel-Bold.ttf", "/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf",
         "/usr/share/fonts/truetype/liberation/LiberationSerif-Bold.ttf"]


def font(size):
    for f in FONTS:
        try:
            return ImageFont.truetype(f, size)
        except OSError:
            continue
    return ImageFont.load_default()


def framed(art, size):
    """The square art scaled to `size`, with a thin dark-gold League frame."""
    im = art.resize((size, size), Image.LANCZOS)
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, size - 1, size - 1], outline=(20, 16, 10, 255), width=2)
    d.rectangle([2, 2, size - 3, size - 3], outline=(160, 125, 60, 255), width=1)
    return im


# The versus screen (gfx/ui/boss/versusscreen.anm2) draws the name image's 224x64 with its left 14 px off a 480 px wide
# screen and the VS lettering over its right end, and "Double Trouble" fights only draw the first 192 px. Isaac's own
# names stay within about 170 px and put long two-word ones on two lines (Headless Horseman), so ours do too.
NAME_LEFT, NAME_RIGHT = 22, 190   # px of the name image the whole name, outline and shadow included, stays between
NAME_SIZE, NAME_SPLIT = 30, 24    # font size of short names; a two-word name that would need less than NAME_SPLIT on
                                  # one line goes on two, at NAME_SPLIT at most


def draw_name(lines, size):
    """The name's lines, centred on each other, cropped to what was drawn. Drawn on a canvas nothing can run off."""
    f = font(size)
    im = Image.new("RGBA", (800, 200), (0, 0, 0, 0))
    shadow = im.copy()
    d, ds = ImageDraw.Draw(im), ImageDraw.Draw(shadow)
    for i, line in enumerate(lines):
        at = (400, 60 + i * round(size * 0.96))
        ds.text((at[0] + 1, at[1] + 2), line, font=f, anchor="ms", fill=(0, 0, 0, 200), stroke_width=3,
                stroke_fill=(0, 0, 0, 200))
        d.text(at, line, font=f, anchor="ms", fill=GOLD, stroke_width=2, stroke_fill=EDGE)
    shadow = shadow.filter(ImageFilter.GaussianBlur(1))
    shadow.alpha_composite(im)
    return shadow.crop(shadow.getbbox())


def name_image(text):
    def largest(lines, size):
        while True:
            art = draw_name(lines, size)
            if art.width <= NAME_RIGHT - NAME_LEFT:
                return art, size
            size -= 1

    art, size = largest([text], NAME_SIZE)
    if size < NAME_SPLIT and " " in text:
        art, size = largest(text.rsplit(" ", 1), NAME_SPLIT)
    im = Image.new("RGBA", (224, 64), (0, 0, 0, 0))
    x = min((224 - art.width) // 2, NAME_RIGHT - art.width)
    im.alpha_composite(art, (x, max(2, 23 - art.height // 2)))
    return im


# crop rectangles (x, y, w, h) read from Afterbirth+'s CharacterPortraits.anm2 / CharacterMenu.anm2 "Name" layer
WHEEL = [(x, y, 48, 48) for y in (288, 336, 384) for x in (176, 224, 272, 320, 368, 416)] + \
        [(x, 432, 48, 48) for x in (176, 224, 272, 320, 368)] + [(x, 928, 48, 48) for x in (336, 384, 432)]
NAMES = [(0, 288, 80, 32), (80, 288, 80, 32), (0, 320, 80, 32), (80, 320, 80, 32), (0, 352, 80, 32), (80, 352, 80, 32),
         (0, 384, 80, 32), (80, 384, 80, 32), (0, 416, 80, 32), (0, 448, 80, 32), (0, 480, 80, 32), (176, 480, 80, 32),
         (256, 480, 96, 32), (176, 512, 80, 32), (256, 512, 80, 32), (432, 992, 48, 32)]
SHEET = (480, 1024)


def wheel_face(art):
    """48x48 wheel cell: the art in a circle with a gold ring, like League's champion icons."""
    s = 4
    big = art.resize((44 * s, 44 * s), Image.LANCZOS)
    mask = Image.new("L", big.size, 0)
    ImageDraw.Draw(mask).ellipse([0, 0, big.width - 1, big.height - 1], fill=255)
    im = Image.new("RGBA", (48 * s, 48 * s), (0, 0, 0, 0))
    im.paste(big, (2 * s, 2 * s), mask)
    ImageDraw.Draw(im).ellipse([2 * s, 2 * s, 46 * s - 1, 46 * s - 1], outline=(200, 160, 80, 255), width=2 * s)
    return im.resize((48, 48), Image.LANCZOS)


PASSIVE = Derived(lambda c: select_cfg(c)["passive"], {"aatrox": ("aatrox_passive.dds", "Deathbringer"), "pyke": ("pykepassive.dds", "Drowned Ones"),
           "kogmaw": ("kogmaw_icathiansurprise.dds", "Icathian Surprise"),
           "xerath": ("xerath_passive1.dds", "Mana Surge")})
INK = (52, 40, 40, 255)   # Isaac's menu is drawn in dark pencil on paper
ITEM_GAP = 10             # px the passive's name moves right on the select page: a 6 px gap after its icon
ROW0 = 760                # our cells sit below Isaac's 480x752 menu sheet


def ink_text(text, w, h, size, left=False):
    """Dark pencil-coloured text fitted inside a w x h cell (drawn 4x and scaled down)."""
    im = Image.new("RGBA", (w * 4, h * 4), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    while True:
        f = font(size * 4)
        l, t, r, b = d.textbbox((0, 0), text, font=f)
        if (r - l <= (w - 2) * 4 and b - t <= (h - 2) * 4) or size <= 6:
            break
        size -= 1
    x = 4 - l if left else (w * 4 - (r - l)) // 2 - l
    d.text((x, (h * 4 - (b - t)) // 2 - t), text, font=f, fill=INK)
    return im.resize((w, h), Image.LANCZOS)


MENU_SHEET = (4096, 2048)   # Isaac's 480x752 menu page top-left; one 432x48 row of cells per champion around it
COL_W, ROW_H = 448, 52
ROWS_UNDER_PAGE = (MENU_SHEET[1] - ROW0) // ROW_H


def cells(i):
    """Where champion i's cells sit: first under Isaac's page, then in columns to its right (room for 336)."""
    if i < ROWS_UNDER_PAGE:
        x, y = 0, ROW0 + ROW_H * i
    else:
        col, row = divmod(i - ROWS_UNDER_PAGE, MENU_SHEET[1] // ROW_H)
        x, y = 480 + COL_W * col, ROW_H * row
        assert x + COL_W <= MENU_SHEET[0], "too many champions for the select sheet"
    return {k: (x + v[0], y, v[1], v[2]) for k, v in _CELLS.items()}


_CELLS = {"name": (0, 80, 32), "wheel": (96, 48, 48), "dport": (160, 32, 32), "dname": (200, 64, 16),
          "icon": (280, 32, 32), "item": (320, 112, 32)}



def frame(x, y, px, py, c, visible=True):
    return (f'<Frame XPosition="{x}" YPosition="{y}" XPivot="{px}" YPivot="{py}" XCrop="{c[0]}" YCrop="{c[1]}" '
            f'Width="{c[2]}" Height="{c[3]}" XScale="100" YScale="100" Delay="1" Visible="{str(visible).lower()}" '
            'RedTint="255" GreenTint="255" BlueTint="255" AlphaTint="255" RedOffset="0" GreenOffset="0" BlueOffset="0" '
            'Rotation="0" Interpolated="false"/>')


ROOT = ('<RootAnimation><Frame XPosition="0" YPosition="0" XScale="100" YScale="100" Delay="1" Visible="true" '
        'RedTint="255" GreenTint="255" BlueTint="255" AlphaTint="255" RedOffset="0" GreenOffset="0" BlueOffset="0" '
        'Rotation="0" Interpolated="false"/></RootAnimation>')


def anm2(layers, anims, default):
    out = ['<AnimatedActor>', '  <Info CreatedBy="isaac-league export_select.py" Version="1" Fps="30"/>', '  <Content>',
           '    <Spritesheets><Spritesheet Path="league_select/menu.png" Id="0"/></Spritesheets>', '    <Layers>']
    out += [f'      <Layer Name="{n}" Id="{i}" SpritesheetId="0"/>' for i, n in enumerate(layers)]
    out += ['    </Layers>', '    <Nulls/>', '    <Events/>', '  </Content>', f'  <Animations DefaultAnimation="{default}">']
    for name, frames in anims:
        out.append(f'    <Animation Name="{name}" FrameNum="1" Loop="false">{ROOT}<LayerAnimations>')
        for i, fr in enumerate(frames):
            out.append(f'      <LayerAnimation LayerId="{i}" Visible="true">{fr}</LayerAnimation>')
        out.append('    </LayerAnimations><NullAnimations/><Triggers/></Animation>')
    out += ['  </Animations>', '</AnimatedActor>']
    return "\n".join(out) + "\n"


def menu_files(entries):
    """The three anm2 files the select screen needs, and their sheet. entries: dicts with title (the players.xml
    name), name (shown on the page), art (square image), icon (passive icon image), item (passive name) and stats.
    AB+ reads each of these files into a fixed table of 64 animations without a bounds check (isaac-ng.exe RVA 0xb6a0)
    and crashes past it; the native layer (native/proxy.cpp, apply_anim_table_patch) raises that to 256."""
    assert len(entries) <= 256, "the native layer's .anm2 table holds 256 animations"
    ref = WORKSPACE / "reference" / "isaac" / "resources" / "gfx" / "ui"
    page = ref / "main menu" / "charactermenu.png"
    vanilla_menu = (ref / "main menu" / "charactermenu.anm2").read_text(encoding="utf-8-sig")
    sheet = Image.new("RGBA", MENU_SHEET, (0, 0, 0, 0))
    sheet.alpha_composite(Image.open(page).convert("RGBA").crop((0, 0, 480, 752)), (0, 0))
    isaac = re.search(r'<Animation Name="01_Isaac".*?</Animation>', vanilla_menu, re.S).group()
    layer_names = re.findall(r'<Layer Name="([^"]*)" Id="\d+"', vanilla_menu)
    menu, wheel, death = [], [], []
    for i, e in enumerate(entries):
        c = cells(i)
        art = e["art"]
        sheet.alpha_composite(ink_text(e["name"], *c["name"][2:], 20), c["name"][:2])
        sheet.alpha_composite(wheel_face(art), c["wheel"][:2])
        sheet.alpha_composite(art.resize((32, 32), Image.LANCZOS), c["dport"][:2])
        sheet.alpha_composite(ink_text(e["name"], *c["dname"][2:], 11), c["dname"][:2])
        sheet.alpha_composite(e["icon"].resize((28, 28), Image.LANCZOS), (c["icon"][0] + 2, c["icon"][1] + 2))
        sheet.alpha_composite(ink_text(e["item"], *c["item"][2:], 16, left=True), c["item"][:2])
        title = e["title"]
        # menu page: Isaac's own frames, with our name, icon and item name swapped in and Isaac's extra items hidden
        frames = []
        for lid in range(len(layer_names)):
            m = re.search(r'<LayerAnimation LayerId="%d"[^>]*>\s*<Frame ([^>]*)/>' % lid, isaac)
            if not m:
                frames.append(frame(0, 0, 0, 0, (0, 0, 1, 1), False))
                continue
            a = dict(re.findall(r'(\w+)="([^"]*)"', m.group(1)))
            crop = tuple(int(a[k]) for k in ("XCrop", "YCrop", "Width", "Height"))
            visible = a.get("Visible", "true") == "true" and crop[1] + crop[3] <= 752
            swap = {"Name": "name", "Item Icon": "icon", "Item Name": "item"}.get(layer_names[lid])
            x = a["XPosition"]
            if swap:
                crop, visible = c[swap], True
                if swap == "item":   # Isaac's own item names start with blank space; ours start at the cell's edge,
                    x = str(int(x) + ITEM_GAP)   # which put the text right against the icon (Ryan, 2026-12-13)
            if layer_names[lid] in ("Life Stat", "Speed Stat", "Power Stat"):
                tally = e["stats"].get(layer_names[lid])
                crop, visible = (TALLY[tally] + (32, 32), True) if tally else (crop, False)
            frames.append(frame(x, a["YPosition"], a["XPivot"], a["YPivot"], crop, visible))
        menu.append((title, frames))
        wheel.append((title, [frame(0, 0, 24, 24, c["wheel"])]))
        # death diary: the vanilla Diary's Portrait and Name spots
        death.append((title, [frame(70, -85, 32, 16, c["dport"]), frame(17, 82, 32, 8, c["dname"])]))
    default = menu[0][0]
    outs = [REPO / "mod" / "content" / "gfx", REPO / "mod" / "resources" / "gfx"]
    for gfx in outs:
        (gfx / "league_select").mkdir(parents=True, exist_ok=True)
        sheet.save(gfx / "league_select" / "menu.png")
        (gfx / "CharacterMenu.anm2").write_text(anm2(layer_names, menu, default))
        (gfx / "CharacterPortraits.anm2").write_text(anm2(["Portrait"], wheel, default))
        (gfx / "Death Screen.anm2").write_text(anm2(["Portrait", "Name"], death, default))
    print("wrote the select menu files to", ", ".join(str(g) for g in outs))


IDLE = Derived(lambda c: select_cfg(c)["idle"], {"aatrox": "aatrox_idle1", "pyke": "pyke_idle1", "kogmaw": "kogmaw_idle1", "xerath": "xerath_idle1"})


def model_image(champ):
    """The champion's League model in its idle pose, turned a little toward the camera, cropped to its outline
    (render_champion.py, so the screens show the champion itself rather than a framed square picture)."""
    import subprocess
    import tempfile
    with tempfile.TemporaryDirectory() as tmp:
        subprocess.run([sys.executable, str(REPO / "scripts" / "render_champion.py"), "anim", "--champ", champ,
                        "--anim", IDLE[champ], "--out", tmp, "--yaw", "25", "--pitch", "15", "--every", "1000",
                        "--hires", "768"], check=True, capture_output=True)
        im = Image.open(next(pathlib.Path(tmp).glob("*_hires.png"))).convert("RGBA")
        im.load()
    return im.crop(im.getbbox())


def fit(im, w, h):
    """Scale the model to fit w x h (keeping its shape)."""
    k = min(w / im.width, h / im.height)
    return im.resize((max(1, round(im.width * k)), max(1, round(im.height * k))), Image.LANCZOS)


# The floor-to-floor screen (gfx/ui/stage/nightmare*.anm2) draws the 112x112 bigportrait and puffs its thought
# bubbles from a fixed spot: the first one sits at (33, 37) of the portrait, the top of Isaac's head (his
# playerportraitbig fills y 34-112). The champion stands with the top of the head there, feet at the bottom.
HEAD_TOP, HEAD_X, FEET = 36, 40, 111


def nightmare_portrait(model):
    """112x112: the model (cropped to its outline) scaled so its head's top is at HEAD_TOP and its feet at FEET,
    moved sideways to put the head under the thought bubbles while the whole body stays in the image."""
    m = fit(model, 108, FEET - HEAD_TOP)
    a = m.getchannel("A")
    rows = a.crop((0, 0, m.width, max(1, m.height // 8)))   # the top eighth of the body: the head
    bb = rows.getbbox()
    head = (bb[0] + bb[2]) // 2 if bb else m.width // 2
    x = min(max(HEAD_X - head, 0), 112 - m.width)
    big = Image.new("RGBA", (112, 112), (0, 0, 0, 0))
    big.alpha_composite(m, (x, FEET - m.height))
    return big


def name_sheet(champ):
    """The <champ>_name.png sheet: the versus-screen name top-left, and small copies in the menu's name cells."""
    name = Image.new("RGBA", SHEET, (0, 0, 0, 0))
    big_name = name_image(NAME[champ])
    name.alpha_composite(big_name, (0, 0))
    bb = big_name.getbbox()
    tight = big_name.crop(bb)
    for x, y, w, h in NAMES:
        t = tight.copy()
        t.thumbnail((w - 4, h - 4), Image.LANCZOS)
        name.alpha_composite(t, (x + (w - t.width) // 2, y + (h - t.height) // 2))
    return name


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--champ", nargs="+", default=roster())
    ap.add_argument("--menu-only", action="store_true", help="only the select menu files (no portraits redrawn)")
    ap.add_argument("--names-only", action="store_true", help="only the <champ>_name.png images")
    args = ap.parse_args()
    if args.names_only:
        out = REPO / "mod" / "resources" / "gfx" / "generated" / "select"
        for champ in args.champ:
            name_sheet(champ).save(out / f"{champ}_name.png")
        print("wrote", len(args.champ), "names to", out)
        return
    if args.menu_only:
        args.champ = []
    out = REPO / "mod" / "resources" / "gfx" / "generated" / "select"
    out.mkdir(parents=True, exist_ok=True)
    arts = {}
    for champ in args.champ:
        hud = WORKSPACE / "reference" / "league" / champ / "wad" / "assets" / "characters" / champ / "hud"
        art = load(hud / SQUARE[champ])
        arts[champ] = art
        portrait = Image.new("RGBA", SHEET, (0, 0, 0, 0))
        # versus screen: the model standing where Isaac's own figure stands (feet near the bottom of the 112x80 cell)
        model = model_image(champ)
        vs = fit(model, 96, 72)
        portrait.alpha_composite(vs, (60 - vs.width // 2, 77 - vs.height))
        face = wheel_face(art)
        for x, y, w, h in WHEEL:
            portrait.alpha_composite(face, (x, y))
        portrait.save(out / f"{champ}_portrait.png")
        nightmare_portrait(model).save(out / f"{champ}_bigportrait.png")
        name_sheet(champ).save(out / f"{champ}_name.png")
        print("wrote", champ, "select art to", out)
    champs = roster()   # the select page always lists every champion
    for champ in champs:   # the select page needs every champion's square art, even when only some were redrawn
        if champ not in arts:
            hud = WORKSPACE / "reference" / "league" / champ / "wad" / "assets" / "characters" / champ / "hud"
            arts[champ] = load(hud / SQUARE[champ])
    menu_files([{"title": TITLE.get(c, NAME[c].capitalize()), "name": NAME[c], "art": arts[c], "item": PASSIVE[c][1],
                 "icon": load(WORKSPACE / "reference" / "league" / c / "wad" / "assets" / "characters" / c / "hud"
                              / "icons2d" / PASSIVE[c][0]),
                 "stats": STATS[c]} for c in champs])

if __name__ == "__main__":
    main()
