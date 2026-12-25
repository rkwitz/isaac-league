"""Check that enemies made of several hittable parts (Larry Jr., Pin, Mom, Mega Satan...) are attacked as one target:
any part in reach is hit, and the champion walks only when none is. Same mock as smoke_test.py.

    python scripts/bodies_test.py                 a ranged and a melee champion
    python scripts/bodies_test.py ashe garen      just these
    python scripts/bodies_test.py --main old.lua  against another copy of main.lua
"""
import pathlib
import sys

from lupa import lua53

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from smoke_test import REPO, SMOKE, players  # noqa: E402


def run(champ, names, main):
    L = lua53.LuaRuntime(unpack_returned_tuples=True)
    g = L.globals()
    g.MOCK_PLAYERS = L.table_from(names)
    L.execute((SMOKE / "mock_isaac.lua").read_text())
    g.PLAYER.ptype = 18 + [n.lower() for n in names].index(champ)
    load = L.eval("function(s, name) return load(s, '@' .. name) end")
    N = g.IsaacLeagueNative
    N.include = lambda rel: load((REPO / "mod" / rel).read_text(encoding="utf-8"), rel)
    N.listdir = lambda rel, ext="": L.table_from(sorted(f.name for f in (REPO / "mod" / rel).glob("*" + (ext or ""))))
    src = main.read_text(encoding="utf-8")
    fn = load(src, "main.lua")
    if isinstance(fn, tuple):
        raise SystemExit(fn[1])
    fn()
    g.BODIES_MELEE = champ in MELEE
    L.execute((SMOKE / "bodies.lua").read_text())
    bad = 0
    for e in g.MOCK.errors.values():
        print("   ERROR", e)
        bad += 1
    for r in g.BODIES_OUT.values():
        print("  ", "ok  " if r.ok else "FAIL", r.name, f"({r.note})" if r.note else "")
        bad += not r.ok
    return bad


MELEE = {"garen", "aatrox", "darius", "masteryi"}

if __name__ == "__main__":
    args = sys.argv[1:]
    main = REPO / "mod" / "main.lua"
    if "--main" in args:
        i = args.index("--main")
        main = pathlib.Path(args[i + 1])
        del args[i:i + 2]
    names, bad = players(), 0
    for c in [a.lower() for a in args] or ["missfortune", "garen"]:
        print(c)
        bad += run(c, names, main)
    sys.exit(1 if bad else 0)
