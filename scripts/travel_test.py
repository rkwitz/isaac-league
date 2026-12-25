"""Check minimap travel: one click on a far room walks there through every room on the way. Same mock as smoke_test.py.

    python scripts/travel_test.py                  with garen
    python scripts/travel_test.py ashe             with another champion
    python scripts/travel_test.py --mod old/mod    against another copy of mod/
"""
import pathlib
import sys

from lupa import lua53

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from smoke_test import REPO, SMOKE, players  # noqa: E402


def run(champ, names, mod):
    L = lua53.LuaRuntime(unpack_returned_tuples=True)
    g = L.globals()
    g.MOCK_PLAYERS = L.table_from(names)
    L.execute((SMOKE / "mock_isaac.lua").read_text())
    g.PLAYER.ptype = 18 + [n.lower() for n in names].index(champ)
    load = L.eval("function(s, name) return load(s, '@' .. name) end")
    N = g.IsaacLeagueNative
    N.include = lambda rel: load((mod / rel).read_text(encoding="utf-8"), rel)
    N.listdir = lambda rel, ext="": L.table_from(sorted(f.name for f in (mod / rel).glob("*" + (ext or ""))))
    fn = load((mod / "main.lua").read_text(encoding="utf-8"), "main.lua")
    if isinstance(fn, tuple):
        raise SystemExit(fn[1])
    fn()
    L.execute((SMOKE / "travel.lua").read_text())
    bad = 0
    for e in g.MOCK.errors.values():
        print("   ERROR", e)
        bad += 1
    for r in g.TRAVEL_OUT.values():
        print("  ", "ok  " if r.ok else "FAIL", r.name, f"({r.note})" if r.note else "")
        bad += not r.ok
    return bad


if __name__ == "__main__":
    args = sys.argv[1:]
    mod = REPO / "mod"
    if "--mod" in args:
        i = args.index("--mod")
        mod = pathlib.Path(args[i + 1])
        del args[i:i + 2]
    names, bad = players(), 0
    for c in [a.lower() for a in args] or ["garen"]:
        print(c)
        bad += run(c, names, mod)
    sys.exit(1 if bad else 0)
