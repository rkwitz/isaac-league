"""Check that no champion walks over rocks or pits without a flight item (also after abilities cut off by a door), and
that walking round them still works. Same mock as smoke_test.py; Isaac's own collision is simulated, so this checks
our side of it: the grid collision, flight and path the mod hands the game.

    python scripts/terrain_test.py                    every champion
    python scripts/terrain_test.py missfortune -v     just these, every check listed
"""
import pathlib
import sys

from lupa import lua53

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from smoke_test import HOLD, RECAST, REPO, SMOKE, players  # noqa: E402


def run(champ, names):
    L = lua53.LuaRuntime(unpack_returned_tuples=True)
    g = L.globals()
    g.MOCK_PLAYERS = L.table_from(names)
    L.execute((SMOKE / "mock_isaac.lua").read_text())
    g.PLAYER.ptype = 18 + [n.lower() for n in names].index(champ)
    load = L.eval("function(s, name) local f, e = load(s, '@' .. name); if not f then error(e) end; return f end")
    N = g.IsaacLeagueNative
    N.include = lambda rel: load((REPO / "mod" / rel).read_text(encoding="utf-8"), rel)
    N.listdir = lambda rel, ext="": L.table_from(sorted(f.name for f in (REPO / "mod" / rel).glob("*" + (ext or ""))))
    load((REPO / "mod" / "main.lua").read_text(encoding="utf-8"), "main.lua")()
    g.TERRAIN_HOLD = L.table_from(HOLD.get(champ, {}))
    g.TERRAIN_RECAST = L.table_from(RECAST.get(champ, {}))
    L.execute((SMOKE / "terrain.lua").read_text())
    return [(r.ok, r.name, r.note) for r in g.TERRAIN_OUT.values()], list(g.MOCK.errors.values())


if __name__ == "__main__":
    names, bad = players(), 0
    for c in [a.lower() for a in sys.argv[1:] if a[0] != "-"] or [n.lower() for n in names]:
        res, errors = run(c, names)
        fails = [r for r in res if not r[0]]
        bad += bool(fails)
        print(f"{c}: {len(res) - len(fails)}/{len(res)}" + (f" | {len(errors)} errors: {errors[0]}" if errors else ""), flush=True)
        for ok, name, note in res if "-v" in sys.argv else fails:
            print("  ", "ok  " if ok else "FAIL", name, f"({note})" if note else "")
    sys.exit(1 if bad else 0)
