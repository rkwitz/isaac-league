"""Export League's own ability indicators ("targeters") for every champion.

League draws an ability's aim indicator from the spell's mClientData.mTargeterDefinitions in the champion bin: a
range ring (TargeterDefinitionRange), a skillshot arrow (TargeterDefinitionLine: a stretched base texture and an
arrowhead "target" texture), a ground circle (TargeterDefinitionAoe), a cone, a wall. Each can name its own
textures (assets/spells/textures/*.tex, shipped in the champion's wad) or fall back to League's defaults in
Global.wad.client.

Writes:
  * mod/targeters.lua (committed: numbers and texture names only, like the kit files), spell script name ->
    list of targeters, per champion; main.lua draws them in place of its flat stand-in shapes.
  * mod/resources/gfx/generated/league_targeting.pak (git-ignored), the textures as tg_<name>; the native overlay
    loads it next to the champion's HUD pak.

    python scripts/extract_league_ui.py   (once: League's default targeter textures from Global.wad)
    python scripts/export_targeting.py
"""
import json
import pathlib
import struct
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from render_champion import REPO, tex_to_image  # noqa: E402

WORKSPACE = REPO.parent
LEAGUE = WORKSPACE / "reference" / "league"
GLOBAL_TEX = LEAGUE / "ui" / "assets" / "spells" / "textures"
OUT_LUA = REPO / "mod" / "targeters.lua"
OUT_PAK = REPO / "mod" / "resources" / "gfx" / "generated" / "league_targeting.pak"
MAX_SIZE = 256        # textures are capped here (the pak is reloaded on every champion pick) ...
MAX_RING = 512        # ... except range rings, which span most of the screen

# League's defaults when a targeter names no texture of its own (Global.wad.client)
DEFAULTS = ["locallinemissilebase", "locallinemissiletarget", "circularrangeindicatorul", "aoe", "conicrangeindicator"]
LEAGUE_FINAL = pathlib.Path("C:/Riot Games/League of Legends/Game/DATA/FINAL")


class Textures:
    """texture paths the targeters name -> short pak keys (the file name; a champion HUD copy that shares a name
    with a shared texture gets a suffix)"""
    def __init__(self):
        self.paths = {}   # key -> lower-case asset path
        self.by_path = {}

    def key(self, path):
        path = str(path).lower().replace("\\", "/")
        if path in self.by_path:
            return self.by_path[path]
        k = pathlib.PurePosixPath(path).stem[:27]
        n = 2
        while k in self.paths:
            k = pathlib.PurePosixPath(path).stem[:25] + f"_{n}"
            n += 1
        self.paths[k] = path
        self.by_path[path] = k
        return k


def per_level(v):
    """FloatPerSpellLevel -> list of floats (entry 1 = rank 1) or a number when every rank is the same"""
    if isinstance(v, dict):
        vals = v.get("mPerLevelValues")
        if vals is None:
            return None
        vals = [round(x, 3) for x in vals]
        return vals[0] if len(set(vals)) == 1 else vals
    if isinstance(v, (int, float)):
        return round(v, 3)
    return None


def locator(v):
    return (v or {}).get("basePosition") if isinstance(v, dict) else None


def convert(td, used):
    """one TargeterDefinition -> a small dict for Lua, or None for kinds main.lua doesn't draw (minimap)"""
    ty = td.get("__type", "")
    out = {}

    def tex(field, key):
        n = td.get(field)
        if n:
            out[key] = used.key(n)

    def num(field, key):
        x = per_level(td.get(field))
        if x is not None:
            out[key] = x

    def spot(field, key, prefix, default):
        """one locator: its base position, how far along the aim it is moved and by what angle that is turned"""
        v = td.get(field) or {}
        if (locator(v) or 0) != default:
            out[key] = locator(v) or 0
        if v.get("distanceOffset"):
            out[prefix + "Off"] = round(v["distanceOffset"], 3)
            if v.get("angleOffsetRadian"):
                out[prefix + "Ang"] = round(v["angleOffsetRadian"], 4)

    def ends():
        """where a line or cone starts and the point it runs towards. Left out: a start on the caster (0), an end at
        the cursor (3)."""
        spot("startLocator", "start", "start", 0)
        spot("endLocator", "endAt", "end", 3)

    if ty == "TargeterDefinitionRange":
        out["t"] = "range"
        tex("textureOverrideName", "tex")
        tex("textureMaxGrowName", "texMax")
        num("overrideBaseRange", "range")
        num("rangeGrowthMax", "growMax")
        num("rangeGrowthDuration", "growTime")
        if td.get("hideWithLineIndicator"):
            out["hideWithLine"] = True
        spot("centerLocator", "center", "center", 0)
        if td.get("textureOrientation") == 3:
            out["face"] = True
    elif ty == "TargeterDefinitionLine":
        out["t"] = "line"
        num("lineWidth", "w")
        num("overrideBaseRange", "range")
        num("minimumDisplayedRange", "minRange")
        num("rangeGrowthMax", "growMax")
        num("rangeGrowthDuration", "growTime")
        num("arrowSize", "arrow")
        tex("textureBaseOverrideName", "base")
        tex("textureTargetOverrideName", "tip")
        tex("textureBaseMaxGrowName", "baseMax")
        tex("textureTargetMaxGrowName", "tipMax")
        if td.get("lineStopsAtEndPosition"):
            out["stops"] = True
        ends()
    elif ty == "TargeterDefinitionAoe":
        out["t"] = "aoe"
        num("overrideRadius", "r")
        tex("textureRadiusOverrideName", "tex")
        num("constraintRange", "maxRange")
        out["center"] = 0
        spot("centerLocator", "center", "center", 0)
        if td.get("textureOrientation") == 3:   # the picture is turned towards the cursor
            out["face"] = True
        if td.get("isConstrainedToRange") and td.get("constraintPosLocator"):   # maxRange is measured from here
            out["con"] = 0
            spot("constraintPosLocator", "con", "con", 0)
    elif ty == "TargeterDefinitionCone":
        out["t"] = "cone"
        num("coneAngleDegrees", "angle")
        num("coneRange", "range")
        tex("textureConeOverrideName", "tex")
        ends()
    elif ty == "TargeterDefinitionWall":
        out["t"] = "wall"
        num("length", "len")
        num("thickness", "thick")
        tex("textureWallOverrideName", "tex")
        spot("centerLocator", "center", "center", 3)
    elif ty == "TargeterDefinitionArc":
        out["t"] = "arc"
        num("overrideRadius", "r")
        num("constraintRange", "maxRange")
        tex("textureArcOverrideName", "tex")
        num("thicknessOffset", "thick")
    elif ty == "TargeterDefinitionSpline":
        out["t"] = "spline"
        num("splineWidth", "w")
        num("constraintRange", "maxRange")
        tex("baseTextureName", "tex")
        # the missile's own curve: {right, forward} of its start, and how it leaves and arrives (x the distance)
        s = td.get("overrideSpline") or {}
        for field, key in (("mStartPositionOffset", "off"), ("mControlPoint1", "m0"), ("mControlPoint2", "m1")):
            v = s.get(field) or [0, 0, 0]
            out[key] = [round(v[0], 4), round(v[2], 4)]
    elif ty == "TargeterDefinitionMultiAOE":
        num("overrideAOERadius", "r")
        num("overrideMaxCastRange", "maxRange")
        if str(td.get("innerTextureName", "")).lower().endswith("/blank.tex"):   # only one circle shows (Ryze R)
            out["t"], out["center"] = "aoe", 3
        else:
            out["t"] = "multi"
            out["n"] = td.get("numOfInnerAOE", 0) + 2   # the inner ones and one at each end
            out["step"] = round(td.get("angelOffsetRadian", 0), 4)
            tex("leftTextureName", "left")
            tex("innerTextureName", "tex")
            tex("rightTextureName", "right")
    else:
        return None
    return out


def lua_value(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return repr(int(v)) if float(v).is_integer() else repr(v)
    if isinstance(v, str):
        return '"' + v + '"'
    if isinstance(v, list):
        return "{ " + ", ".join(lua_value(x) for x in v) + " }"
    if isinstance(v, dict):
        return "{ " + ", ".join(f"{k} = {lua_value(x)}" for k, x in v.items()) + " }"
    raise TypeError(v)


def find_texture(path, champs):
    """the file under ../reference/league (ui/ for Global.wad, <champ>/wad/ for a champion's); missing ones are pulled
    from the champion's wad in your League install (by the xxh64 of the path, no hash list needed)"""
    for c in ["ui"] + champs:
        p = LEAGUE / c / ("" if c == "ui" else "wad") / path
        if p.is_file():
            return p
    for p in LEAGUE.glob("*/wad/" + path):
        return p
    import xxhash
    from cdtb.wad import Wad
    h = xxhash.xxh64(path.encode()).intdigest()
    for c in champs:
        for wp in LEAGUE_FINAL.glob("Champions/*.wad.client"):
            if wp.name.split(".")[0].lower() != c:
                continue
            w = Wad(str(wp), hashes={})
            for f in w.files:
                if f.path_hash == h:
                    with open(wp, "rb") as fh:
                        data = w.read_file_data(fh, f)
                    dst = LEAGUE / c / "wad" / path
                    dst.parent.mkdir(parents=True, exist_ok=True)
                    dst.write_bytes(data)
                    return dst
    return None


def main():
    champs = sorted(p.parent.parent.name for p in LEAGUE.glob("*/data_json/*.json")
                    if p.stem == p.parent.parent.name)
    used = Textures()
    for d in DEFAULTS:
        used.key(f"assets/spells/textures/{d}.tex")
    data = {}
    users = {}   # texture key -> champions using it (where to look for the file)
    for c in champs:
        bin_ = json.loads((LEAGUE / c / "data_json" / f"{c}.json").read_text())
        if not any("/Spells/" in k for k in bin_):   # some dumps (Pyke's) keep the named spells in an auto_<c>_*.json
            for extra in sorted((LEAGUE / c / "data_json").glob(f"auto_{c}_*.json")):
                bin_.update(json.loads(extra.read_text()))
        spells = {}
        for key, obj in bin_.items():
            if "/Spells/" not in key or not isinstance(obj, dict):
                continue
            cd = ((obj.get("mSpell") or {}).get("mClientData") or {})
            tds = cd.get("mTargeterDefinitions")
            if not tds:
                continue
            lst = [x for x in (convert(td, used) for td in tds) if x]
            for t in lst:
                for f in ("tex", "texMax", "base", "tip", "baseMax", "tipMax", "left", "right"):
                    if f in t:
                        users.setdefault(t[f], []).append(c)
            if not lst:
                continue
            spells[key.rsplit("/", 1)[1]] = lst
        if spells:
            data[c] = spells

    lines = ["-- League's ability indicators (spell mClientData.mTargeterDefinitions), per champion and spell script name.",
             "-- Generated by scripts/export_targeting.py from your own League files; the textures are in",
             "-- gfx/generated/league_targeting.pak as tg_<name>. Fields: t = range | line | aoe | cone | wall | arc | spline | multi;",
             "-- arc: thick (how far in from the picture's side the path runs); spline: a curved missile's path, off / m0 / m1 =",
             "-- { right, forward }; multi: n circles side by side round the caster, step radians apart, left / tex / right.",
             "-- line: w (League lineWidth, a half width), range, base/tip textures (+ baseMax/tipMax: the dim max-charge",
             "-- ghost), stops (ends at the cursor); range: tex, texMax, growMax/growTime (charged spells), hideWithLine;",
             "-- aoe: r, tex, maxRange; cone: angle (middle to edge), range, tex; wall: len, thick, tex. A number list is per rank (index 1 = rank 1).",
             "-- center / start / endAt: what it hangs on, League's locator base position: 0 caster, 1 the caster's ball,",
             "-- shadow or soldier, 2 the targeted unit, 3 cursor, 4 the far side of a wall, 5 where a drag starts, 7 where a",
             "-- trap lands (start is the caster, endAt and a wall's center the cursor when left out). <x>Off / <x>Ang: moved",
             "-- that many League units along the aim, turned by that angle (radians). con: where maxRange is measured from.",
             "-- face: the picture is turned towards the cursor (Evelynn R's half circle).",
             "return {"]
    for c in sorted(data):
        lines.append(f"    {c} = {{")
        for sp in sorted(data[c]):
            lines.append(f"        [\"{sp}\"] = {{ " + ", ".join(lua_value(t) for t in data[c][sp]) + " },")
        lines.append("    },")
    lines.append("}")
    OUT_LUA.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("wrote", OUT_LUA, sum(len(v) for v in data.values()), "spells,", len(data), "champions")

    images, missing = [], []
    for name, path in sorted(used.paths.items()):
        p = find_texture(path, sorted(set(users.get(name, []))))
        if not p:
            missing.append(path)
            continue
        im = tex_to_image(p).convert("RGBA")
        cap = MAX_RING if ("range" in name or "circular" in name) else MAX_SIZE
        if max(im.size) > cap:
            k = cap / max(im.size)
            im = im.resize((max(1, round(im.width * k)), max(1, round(im.height * k))), Image.LANCZOS)
        key = ("tg_" + name)[:31]
        images.append((key, im))
    OUT_PAK.parent.mkdir(parents=True, exist_ok=True)
    with open(OUT_PAK, "wb") as f:
        f.write(b"ILHD" + struct.pack("<II", 1, len(images)))
        for key, im in images:
            f.write(key.encode().ljust(32, b"\0") + struct.pack("<II", im.width, im.height)
                    + np.asarray(im, dtype=np.uint8).tobytes())
    print("wrote", OUT_PAK, len(images), "textures,", round(OUT_PAK.stat().st_size / 1e6, 1), "MB")
    if missing:
        print("textures not found (drawn with the default instead):", ", ".join(missing))


if __name__ == "__main__":
    main()
