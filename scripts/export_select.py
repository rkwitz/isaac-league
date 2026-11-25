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
The art is League's square champion portrait (hud/<champ>_square.tex).

    python scripts/export_select.py [--champ aatrox pyke]
"""
import argparse
import pathlib
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from export_hud import load  # noqa: E402
from render_champion import REPO  # noqa: E402

WORKSPACE = REPO.parent
SQUARE = {"aatrox": "aatrox_square.tex", "pyke": "pyke_square_0.tex"}
NAME = {"aatrox": "AATROX", "pyke": "PYKE"}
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


def name_image(text):
    im = Image.new("RGBA", (224, 64), (0, 0, 0, 0))
    f = font(30)
    d = ImageDraw.Draw(im)
    l, t, r, b = d.textbbox((0, 0), text, font=f)
    x, y = (224 - (r - l)) // 2 - l, 20 - (b - t) // 2 - t
    shadow = Image.new("RGBA", im.size, (0, 0, 0, 0))
    ImageDraw.Draw(shadow).text((x + 1, y + 2), text, font=f, fill=(0, 0, 0, 200), stroke_width=3, stroke_fill=(0, 0, 0, 200))
    im.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(1)))
    d.text((x, y), text, font=f, fill=GOLD, stroke_width=2, stroke_fill=EDGE)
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


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--champ", nargs="+", default=list(SQUARE))
    args = ap.parse_args()
    out = REPO / "mod" / "resources" / "gfx" / "generated" / "select"
    out.mkdir(parents=True, exist_ok=True)
    for champ in args.champ:
        hud = WORKSPACE / "reference" / "league" / champ / "wad" / "assets" / "characters" / champ / "hud"
        art = load(hud / SQUARE[champ])
        portrait = Image.new("RGBA", SHEET, (0, 0, 0, 0))
        portrait.alpha_composite(framed(art, 70), (112 - 70 - 4, 78 - 70 - 2))   # bottom right, like Isaac's
        face = wheel_face(art)
        for x, y, w, h in WHEEL:
            portrait.alpha_composite(face, (x, y))
        portrait.save(out / f"{champ}_portrait.png")
        big = Image.new("RGBA", (112, 112), (0, 0, 0, 0))
        big.alpha_composite(framed(art, 104), (4, 4))
        big.save(out / f"{champ}_bigportrait.png")
        name = Image.new("RGBA", SHEET, (0, 0, 0, 0))
        big_name = name_image(NAME[champ])
        name.alpha_composite(big_name, (0, 0))
        bb = big_name.getbbox()
        tight = big_name.crop(bb)
        for x, y, w, h in NAMES:
            t = tight.copy()
            t.thumbnail((w - 4, h - 4), Image.LANCZOS)
            name.alpha_composite(t, (x + (w - t.width) // 2, y + (h - t.height) // 2))
        name.save(out / f"{champ}_name.png")
        print("wrote", champ, "select art to", out)


if __name__ == "__main__":
    main()
