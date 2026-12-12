"""Flag ability widths in mod/champions/*.lua that are twice a width in the champion's League bin.

The toolkit (T.inLine, T.launch, T.dash hitPath) takes a line's width from its centre to its edge, as League's
mLineWidth / mMissileWidth. The wiki gives widths edge to edge, so a number copied from the wiki is twice too wide
unless it is halved. Run after adding a champion:

    python scripts/hitbox_audit.py
"""
import json
import pathlib
import re

REPO = pathlib.Path(__file__).resolve().parents[1]
LEAGUE = REPO.parent / "reference" / "league"


def nums(o):
    if isinstance(o, (int, float)) and not isinstance(o, bool):
        yield float(o)
    elif isinstance(o, list):
        for v in o:
            yield from nums(v)
    elif isinstance(o, dict):
        for v in o.values():
            yield from nums(v)


def bin_widths(d):
    out = set()

    def walk(o):
        if isinstance(o, dict):
            if "mName" in o and "mValues" in o and "width" in str(o["mName"]).lower():
                out.update(nums(o["mValues"]))
            for k, v in o.items():
                if k in ("mLineWidth", "mMissileWidth", "lineWidth"):
                    out.update(nums(v))
                else:
                    walk(v)
        elif isinstance(o, list):
            for v in o:
                walk(v)
    walk(d)
    return out


def main():
    flagged = 0
    for f in sorted((REPO / "mod" / "champions").glob("*.lua")):
        c = f.stem
        p = LEAGUE / c / "data_json" / f"{c}.json"
        if not p.is_file():
            continue
        widths = bin_widths(json.loads(p.read_text()))
        src = f.read_text(encoding="utf-8")
        found = []
        for m in re.finditer(r"^([A-Z][A-Z0-9]*\.[A-Z0-9_, .]*?) = ([0-9., ]+)(.*)$", src, re.M):
            names = [n.strip() for n in m.group(1).split(",")]
            vals = [v.strip() for v in m.group(2).split(",") if v.strip()]
            for n, v in zip(names, vals):
                if "WIDTH" in n:
                    try:
                        found.append((n, float(v)))
                    except ValueError:
                        pass
        for m in re.finditer(r"\bwidth = ([0-9.]+)", src):
            found.append((f"width at line {src.count(chr(10), 0, m.start()) + 1}", float(m.group(1))))
        for n, x in found:
            if x <= 2 or any(abs(x - w) < 0.6 for w in widths):
                continue
            if any(abs(x - 2 * w) < 0.6 for w in widths):
                print(f"{c}: {n} = {x:g} is twice a bin width (edge to edge?)")
                flagged += 1
    print(flagged, "flagged")


if __name__ == "__main__":
    main()
