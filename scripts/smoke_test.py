"""Run mod/main.lua outside the game against a mock of Afterbirth+'s Lua API and play each champion through a short
scripted fight (level 18, every ability three times, basic attacks, a new room, dying). Catches runtime errors in kit
code, which otherwise only show up in Isaac's log.txt; it says nothing about feel or balance.

Needs `pip install lupa`.

    python scripts/smoke_test.py                 every champion in players.xml
    python scripts/smoke_test.py annie ashe      just these
"""
import pathlib
import re
import sys

from lupa import lua53

REPO = pathlib.Path(__file__).resolve().parent.parent
SMOKE = REPO / "scripts" / "smoke"

# charged or multi-press spells: how long to hold each key, how many recasts (champion key -> {key: frames})
HOLD = {"xerath": {"Q": 40}, "pyke": {"Q": 30}}
RECAST = {"xerath": {"R": 3}, "aatrox": {"Q": 2}}


def players():
    xml = (REPO / "mod" / "content" / "players.xml").read_text()
    return re.findall(r'<player name="([^"]+)"', xml)


def run(champ, names):
    L = lua53.LuaRuntime(unpack_returned_tuples=True)
    g = L.globals()
    g.MOCK_PLAYERS = L.table_from(names)
    L.execute((SMOKE / "mock_isaac.lua").read_text())
    key = {n.lower(): i for i, n in enumerate(names)}
    g.PLAYER.ptype = 18 + key[champ]
    src = (REPO / "mod" / "main.lua").read_text(encoding="utf-8")
    loader = L.eval("function(s) local f, e = load(s, '@main.lua'); if not f then error(e) end; return f end")
    loader(src)()
    g.DRIVE_CHAMP = champ
    g.DRIVE_HOLD = L.table_from(HOLD.get(champ, {}))
    g.DRIVE_RECAST = L.table_from(RECAST.get(champ, {}))
    L.execute((SMOKE / "drive.lua").read_text())
    M = g.MOCK
    errors = list(M.errors.values())
    warn = [M.warn[i] for i in range(1, len(M.warn) + 1)] if len(M.warn) else []
    by = {}
    for i in range(1, len(M.dmg) + 1):
        d = M.dmg[i]
        by[d.label] = by.get(d.label, 0) + d.amount
    vfx = dict(M.vfx.items()) if M.vfx else {}
    snd = dict(M.sounds.items()) if M.sounds else {}
    return errors, warn, by, vfx, snd


def main():
    names = players()
    want = [a.lower() for a in sys.argv[1:]] or [n.lower() for n in names]
    bad = 0
    for champ in want:
        try:
            errors, warn, by, vfx, snd = run(champ, names)
        except Exception as e:   # noqa: BLE001  (a load error: report it like the others)
            errors, warn, by, vfx, snd = [f"LOAD: {e}"], [], {}, {}, {}
        dmg = "  ".join(f"{k} {v:.0f}" for k, v in sorted(by.items()))
        print(f"{champ}: {'OK' if not errors else 'ERRORS'} | damage by input: {dmg or 'none'} | "
              f"{len(vfx)} effects, {len(snd)} sounds")
        for e in errors:
            print("   ", e)
        for w in warn:
            print("    mock:", w)
        if "-v" in sys.argv or errors:
            pass
        bad += bool(errors)
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
