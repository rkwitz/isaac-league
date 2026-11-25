"""Character select / versus screen art for each champion, from your own extracted League files.

Writes (git-ignored) mod/resources/gfx/generated/select/:
  * <champ>_portrait.png     112x78   versus screen before a boss (Isaac's playerportrait size), art on the right
  * <champ>_bigportrait.png  112x112  the floor-transition screen (Isaac's playerportraitbig size)
  * <champ>_name.png         224x64   the champion's name, League style (Isaac's playername frame)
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


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--champ", nargs="+", default=list(SQUARE))
    args = ap.parse_args()
    out = REPO / "mod" / "resources" / "gfx" / "generated" / "select"
    out.mkdir(parents=True, exist_ok=True)
    for champ in args.champ:
        hud = WORKSPACE / "reference" / "league" / champ / "wad" / "assets" / "characters" / champ / "hud"
        art = load(hud / SQUARE[champ])
        portrait = Image.new("RGBA", (112, 78), (0, 0, 0, 0))
        portrait.alpha_composite(framed(art, 70), (112 - 70 - 4, 78 - 70 - 2))   # bottom right, like Isaac's
        portrait.save(out / f"{champ}_portrait.png")
        big = Image.new("RGBA", (112, 112), (0, 0, 0, 0))
        big.alpha_composite(framed(art, 104), (4, 4))
        big.save(out / f"{champ}_bigportrait.png")
        name_image(NAME[champ]).save(out / f"{champ}_name.png")
        print("wrote", champ, "select art to", out)


if __name__ == "__main__":
    main()
