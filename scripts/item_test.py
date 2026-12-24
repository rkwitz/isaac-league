"""Check what each League item does (mod/league_effects.lua) against League's numbers, outside the game, on the mock API
in scripts/smoke/. Every check gives a champion one item, sets the effect off and compares damage, healing, stats or
state with the value from League's items bin. Says nothing about how it looks or feels in Isaac.

Needs `pip install lupa`.

    python scripts/item_test.py
    python scripts/item_test.py lux jinx      on these champions instead
"""
import pathlib
import sys
from concurrent.futures import ProcessPoolExecutor

from lupa import lua53

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from smoke_test import REPO, SMOKE, players   # noqa: E402


def run(champ):
    names = players()
    L = lua53.LuaRuntime(unpack_returned_tuples=True)
    g = L.globals()
    g.MOCK_PLAYERS = L.table_from(names)
    L.execute((SMOKE / "mock_isaac.lua").read_text())
    g.PLAYER.ptype = 18 + [n.lower() for n in names].index(champ)
    N = g.IsaacLeagueNative
    # hand the test the pieces main.lua passes to league_effects.lua
    wrap = L.eval("""function(s, name)
        local f, e = load(s, '@' .. name)
        if f and name == 'league_effects.lua' then return function(x) X = x; return f(x) end end
        return f, e end""")
    N.include = lambda rel: wrap((REPO / "mod" / rel).read_text(encoding="utf-8"), rel)
    N.listdir = lambda rel, ext="": L.table_from(sorted(f.name for f in (REPO / "mod" / rel).glob("*" + (ext or ""))))
    L.eval("function(s) assert(load(s, '@main.lua'))() end")((REPO / "mod" / "main.lua").read_text(encoding="utf-8"))
    g.CHAMP_NAME = champ
    L.execute((SMOKE / "items.lua").read_text())
    out = g.RESULT
    fails = [out.fails[i] for i in range(1, len(out.fails) + 1)]
    seen = set(out.seen.keys())
    errors = list(g.MOCK.errors.values())
    every = {i for i, it in g.LI.ITEMS.items() if it.text}
    names_ = {i: it.name for i, it in g.LI.ITEMS.items()}
    return out.n, fails + ["Lua error: " + e for e in errors], seen, every, names_


def main():
    total, bad, seen, every, names = 0, 0, set(), set(), {}
    champs = sys.argv[1:] or ("annie", "garen", "ashe")   # a mage with mana, a melee without, a marksman
    with ProcessPoolExecutor() as pool:
        results = list(pool.map(run, champs))
    for champ, (n, fails, s, every, names) in zip(champs, results):
        total += n
        seen |= s
        for f in fails:
            print(f"  {champ}: {f}")
        bad += len(fails)
    left = sorted(every - seen)
    print(f"{total} checks, {bad} failed; {len(every & seen)} of {len(every)} items with an effect checked")
    if left:
        print("not checked:", ", ".join(f"{names[i]} ({i})" for i in left))
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
