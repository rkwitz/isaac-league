"""Run mod/main.lua outside the game against a mock of Afterbirth+'s Lua API and play each champion through a short
scripted fight (level 18, every ability three times, basic attacks, a new room, dying). Catches runtime errors in kit
code, which otherwise only show up in Isaac's log.txt; it says nothing about feel or balance.

Needs `pip install lupa`.

    python scripts/smoke_test.py                 every champion in players.xml
    python scripts/smoke_test.py annie ashe      just these
"""
import json
import pathlib
import re
import struct
import sys

from lupa import lua53

REPO = pathlib.Path(__file__).resolve().parent.parent
SMOKE = REPO / "scripts" / "smoke"

# charged or multi-press spells: how long to hold each key, how many recasts (champion key -> {key: frames})
HOLD = {"xerath": {"Q": 40}, "pyke": {"Q": 30}, "vi": {"Q": 30}, "sion": {"Q": 40}, "ksante": {"W": 20}}
RECAST = {"xerath": {"R": 3}, "aatrox": {"Q": 2}, "renekton": {"E": 1}, "riven": {"Q": 2, "R": 1}, "jarvaniv": {"R": 1}, "leesin": {"Q": 1, "W": 1, "E": 1}, "galio": {"W": 1}, "nocturne": {"R": 1}, "ahri": {"R": 2}, "lucian": {"R": 1}, "lissandra": {"E": 2}, "viktor": {"R": 1}, "akali": {"E": 1, "R": 1}, "swain": {"E": 1, "R": 1}, "urgot": {"W": 1}, "ziggs": {"W": 1}, "sion": {"R": 1}, "draven": {"R": 1}, "jhin": {"R": 4}, "thresh": {"Q": 1}, "khazix": {"R": 1}, "vex": {"R": 1}, "camille": {"Q": 1, "E": 1}, "rakan": {"E": 1}, "velkoz": {"Q": 1}, "nunu": {"W": 1, "E": 2, "R": 1}, "ornn": {"R": 1}, "skarner": {"Q": 1, "E": 1}, "briar": {"W": 1, "E": 1}, "zoe": {"Q": 1}, "zac": {"E": 1}, "tahmkench": {"R": 1}, "reksai": {"W": 1}, "anivia": {"Q": 1, "R": 1}, "ambessa": {"Q": 1}, "aurelionsol": {"Q": 1, "W": 1}, "aurora": {"Q": 1, "R": 1}, "hwei": {"Q": 1, "W": 1, "E": 1}, "locke": {"Q": 2, "W": 1}, "annie": {"R": 1}, "leblanc": {"W": 1, "R": 1}, "ivern": {"Q": 1, "R": 1}, "naafiri": {"Q": 2, "R": 1}, "neeko": {"W": 1}, "kayn": {"R": 1}, "belveth": {"E": 1}, "shyvana": {"Q": 2, "W": 1}, "sylas": {"E": 1, "R": 1}, "viego": {"W": 1}}
# --items: the player holds everything, so every path of mod/isaac_items.lua runs (tears, lasers, bombs, familiars)
ITEMS_LUA = """
local P = PLAYER
P.TearFlags = (1 << 61) - 1
function P:HasCollectible() return true end
function P:HasWeaponType() return true end
function P:HasPlayerForm() return true end
local function shot(pos, vel)
    local t = Isaac.Spawn(EntityType.ENTITY_TEAR, 0, 0, pos, vel, P)
    t.TearFlags, t.CollisionDamage, t.FallingSpeed, t.FallingAcceleration = P.TearFlags, P.Damage, 0, 0
    t.ToTear = function(self) return self end
    MOCK.itemShots = (MOCK.itemShots or 0) + 1
    return t
end
function P:FireTear(pos, vel) return shot(pos, vel) end
function P:FireBrimstone(dir) local l = shot(self.Position, dir); l.SetTimeout = function() end; return l end
function P:FireTechLaser(pos, off, dir) return shot(pos, dir) end
function P:FireTechXLaser(pos, vel) return shot(pos, vel) end
function P:FireBomb(pos, vel) return shot(pos, vel) end
EntityLaser = { ShootAngle = function(v, pos) return shot(pos, Vector(0, 0)) end }
local spawn = Isaac.Spawn
function Isaac.Spawn(t, v, s, pos, vel, spawner)
    local e = spawn(t, v, s, pos, vel, spawner)
    e.ToTear = function(self) return self end
    return e
end
"""
SEQ = {}   # per champion: the keys pressed each round instead of Q W E R (forced tests set it)


GEN = REPO / "mod" / "resources" / "gfx" / "generated"


def known_names(champ):
    """Effect keys in <champ>_vfx.pak and sound events in <champ>_sfx.pak (None when not generated)."""
    vfx = snd = None
    p = GEN / f"{champ}_vfx.pak"
    if p.is_file():
        with open(p, "rb") as f:
            f.read(8)
            n = struct.unpack("<I", f.read(4))[0]
            j = json.loads(f.read(n))
        vfx = set(j.get("resolver", {})) | set(j.get("systems", {}))
    p = GEN / f"{champ}_sfx.pak"
    if p.is_file():
        b = p.read_bytes()
        count = struct.unpack_from("<I", b, 8)[0]
        off, snd = 12, set()
        for _ in range(count):
            ln = struct.unpack_from("<H", b, off)[0]
            snd.add(b[off + 2:off + 2 + ln].decode())
            off += 2 + ln
            nv = struct.unpack_from("<H", b, off)[0]
            off += 2 + 8 * nv
        # League's shared sounds play through Isaac's sounds.xml
        snd |= set(re.findall(r'<sound name="([^"]+)"', (REPO / "mod" / "content" / "sounds.xml").read_text()))
    return vfx, snd


def players():
    xml = (REPO / "mod" / "content" / "players.xml").read_text()
    return re.findall(r'<player name="([^"]+)"', xml)


def run(champ, names):
    L = lua53.LuaRuntime(unpack_returned_tuples=True)
    g = L.globals()
    g.MOCK_PLAYERS = L.table_from(names)
    L.execute((SMOKE / "mock_isaac.lua").read_text())
    if "--items" in sys.argv:   # every Isaac collectible, weapon and tear flag at once (mod/isaac_items.lua)
        L.execute(ITEMS_LUA)
    key = {n.lower(): i for i, n in enumerate(names)}
    g.PLAYER.ptype = 18 + key[champ]
    loader = L.eval("function(s, name) local f, e = load(s, '@' .. (name or 'main.lua')); if not f then error(e) end; return f end")
    # the native layer's champion files: include() and listdir() read mod/ like the DLL does in the game
    N = g.IsaacLeagueNative
    tryload = L.eval("function(s, name) return load(s, '@' .. name) end")
    N.include = lambda rel: tryload((REPO / "mod" / rel).read_text(encoding="utf-8"), rel)
    N.listdir = lambda rel, ext="": L.table_from(sorted(f.name for f in (REPO / "mod" / rel).glob("*" + (ext or ""))))
    vfx_ok, snd_ok = known_names(champ)
    if vfx_ok is not None:
        g.MOCK.knownVfx = L.table_from({k: True for k in vfx_ok})
    if snd_ok is not None:
        g.MOCK.knownSnd = L.table_from({k: True for k in snd_ok})
    src = (REPO / "mod" / "main.lua").read_text(encoding="utf-8")
    loader(src)()
    g.DRIVE_CHAMP = champ
    g.DRIVE_HOLD = L.table_from(HOLD.get(champ, {}))
    g.DRIVE_RECAST = L.table_from(RECAST.get(champ, {}))
    g.DRIVE_SEQ = L.table_from(SEQ[champ]) if champ in SEQ else None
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
    want = [a.lower() for a in sys.argv[1:] if not a.startswith("-")] or [n.lower() for n in names]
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
