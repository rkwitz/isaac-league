"""Check what ends each champion's stand-still channel (T.channel's hold): a fresh move or attack order does, being
hit, pushed, or losing the enemy he was attacking doesn't. Same mock as smoke_test.py.

    python scripts/channel_test.py                  every champion with such a channel
    python scripts/channel_test.py missfortune      just this one
    python scripts/channel_test.py --mod old/mod    against another copy of mod/
"""
import pathlib
import sys

from lupa import lua53

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from smoke_test import REPO, SMOKE, players  # noqa: E402

# champion: (key, orders are ignored rather than ending it: the spell's mCantCancelWhileChanneling)
CHANNELS = {"missfortune": ("R", False), "katarina": ("R", False), "masteryi": ("W", False), "fiddlesticks": ("W", False),
            "janna": ("R", False), "shen": ("R", True), "caitlyn": ("R", True), "jhin": ("R", False)}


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
    g.CHANNEL_CHAMP = champ
    g.CHANNEL_KEY, g.CHANNEL_LOCK = CHANNELS[champ]
    L.execute((SMOKE / "channel.lua").read_text())
    bad = 0
    for e in g.MOCK.errors.values():
        print("   ERROR", e)
        bad += 1
    for r in g.CHANNEL_OUT.values():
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
    for c in [a.lower() for a in args] or CHANNELS:
        print(c)
        bad += run(c, names, mod)
    sys.exit(1 if bad else 0)
