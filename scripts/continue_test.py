"""Check that a run's League progress comes back on Continue after the game was closed, and that a new run starts
fresh. Same mock as smoke_test.py; every "launch" is a new Lua state that shares only the mod's save data.

    python scripts/continue_test.py               every champion
    python scripts/continue_test.py nasus -v      just these, with the save data printed

Also checks (on Windows) that play.bat's copy into the mods folder leaves Isaac's save*.dat there.
"""
import pathlib
import re
import subprocess
import sys
import tempfile

from lupa import lua53

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from smoke_test import REPO, SMOKE, players  # noqa: E402

# what a kit gathered by the time of the exit, for the kits with hooks.keep
STATE = {
    "ahri": "p.frags = 5", "anivia": "p.eggCd = 900", "zac": "p.reviveCd = 900", "zaahen": "p.reviveCd = 900",
    "aphelios": "p.main, p.off, p.queue, p.ammo = 'gravitum', 'infernum', { 'crescendum', 'calibrum', 'severum' }, { gravitum = 12, infernum = 33 }",
    "aurelionsol": "p.dust, p.cal, p.skies = 90, 15, true", "bard": "p.chimes = 17", "belveth": "p.stacks = 12",
    "chogath": "p.stacks, p.small = 4, 2", "draven": "p.stacks, p.gold = 21, 130",
    "gangplank": "p.serpents, p.upgrades, p.has = 120, { 'fire', 'daughter' }, { fire = true, daughter = true }",
    "kaisa": "p.evo = { Q = true, W = true }", "khazix": "p.evo = { Q = true, E = true }", "kindred": "p.marks = 6",
    "locke": "p.seals = 3", "nasus": "p.stacks = 44", "rengar": "p.trophies, p.killed = 2, { ['20.0'] = true, ['19.1'] = true }",
    "senna": "p.stacks = 25", "shyvana": "p.stacks = 9", "sion": "p.kills = 64", "smolder": "p.stacks = 60",
    "sona": "p.stacks = 30", "swain": "p.fragments = 8", "syndra": "p.earned = 45", "thresh": "p.soulCount = 14",
    "veigar": "p.stacks = 73", "viktor": "p.frags, p.banked, p.aug = 40, 1, { Q = true }",
    "kayn": "p.pts, p.orbs, p.full, p.form = { slayer = 400, assassin = 120 }, { slayer = 4, assassin = 1 }, true, 'assassin'; p.ready = { slayer = 5000, assassin = 0 }",
}
# spell ranges a kept form or evolution sets (the test writes the state directly, so only the continue applies them)
RANGES = {"khazix": {"rangeQ=375", "rangeE=1000"}, "kayn": {"rangeW=900", "rangeR=750"}}
BUFFS = {"shyvana": "scalemail armor", "sion": "Furnace hp=64", "swain": "Souls hp=120", "thresh": "Damnation armor=14",
         "chogath": "Feast hp=480", "belveth": "lavender as"}
LUA = r"""
local function upvalue(name)   -- main.lua's locals, through its callbacks
    local seen = {}
    local function look(f, depth)
        if seen[f] or depth > 4 then return end
        seen[f] = true
        for i = 1, 255 do
            local n, v = debug.getupvalue(f, i)
            if not n then break end
            if n == name then return v end
            if type(v) == "function" then local r = look(v, depth + 1); if r then return r end end
        end
    end
    for _, list in pairs(MOCK.callbacks) do for _, cb in ipairs(list) do local r = look(cb.fn, 0); if r then return r end end end
end
local function frames(n)
    for _ = 1, n do
        MOCK.frame = MOCK.frame + 1
        MOCK.fire(ModCallbacks.MC_POST_UPDATE)
        MOCK.fire(ModCallbacks.MC_POST_PEFFECT_UPDATE, PLAYER)
        for _ = 1, 2 do MOCK.render = MOCK.render + 1; MOCK.fire(ModCallbacks.MC_POST_PLAYER_RENDER, PLAYER, Vector(0, 0)); MOCK.fire(ModCallbacks.MC_POST_RENDER) end
    end
end
local function flat(v, path, out)
    if type(v) == "table" then for k, x in pairs(v) do flat(x, path .. "/" .. tostring(k), out) end
    else out[#out + 1] = path .. "=" .. tostring(v) end
end
function START(continued)
    MOCK.fire(ModCallbacks.MC_POST_NEW_ROOM)   -- Isaac enters the room before the start callback
    MOCK.fire(ModCallbacks.MC_POST_GAME_STARTED, continued)
end
FRAMES = frames
function PLAY(code, frame)
    MOCK.frame = frame
    frames(5)
    local A, H = upvalue("A"), upvalue("H")
    A.level, A.xp = 14, 321
    A.rank = { Q = 5, W = 4, E = 1, R = 2 }
    LI.addGold(1234)
    LI.state.inv[1], LI.state.inv[2] = { id = 3084, cd = 0, stacks = 0 }, { id = 1043, cd = 0, stacks = 3 }
    LI.state.P.heart, LI.changed = 70, true
    if code ~= "" then load("local p = ...; " .. code)(A.K.p) end
    frames(2)
    H.hp = H.hp - 100
    MOCK.fire(ModCallbacks.MC_PRE_GAME_EXIT, true)
end
function LOOK(hooks)
    local A, H, L, out = upvalue("A"), upvalue("H"), LI.state, {}
    flat({ level = A.level, xp = A.xp, rank = A.rank, gold = L.gold, heart = math.floor(L.P.heart), hp = math.floor(H.hp) }, "", out)
    for i, s in ipairs(L.inv) do out[#out + 1] = "item" .. i .. "=" .. s.id .. "x" .. (s.stacks or 0) end
    local p = A.K and A.K.p or {}
    for k in ("frags eggCd reviveCd main off queue ammo dust cal skies chimes small feastHp gold serpents upgrades has evo marks seals trophies killed kills fragments earned soulCount banked aug pts bucket orbs full form"):gmatch("%a+") do
        if KEEP[k] and p[k] ~= nil then flat(p[k], "kit/" .. k, out) end
    end
    if KEEP.stacks and p.stacks then flat(p.stacks, "kit/stacks", out) end
    if p.readyIn and KEEP.readyIn and p.ready.slayer then out[#out + 1] = "readyIn=" .. p.ready.slayer - MOCK.frame end
    for n, b in pairs(A.K and A.K.buffs or {}) do
        if (b.total or 0) > 1e6 then for _, s in ipairs({ "hp", "armor", "mr", "as", "ap" }) do if b[s] and b[s] ~= 0 then out[#out + 1] = "buff " .. n .. " " .. s .. "=" .. string.format("%.3f", b[s]) end end end
    end
    local k = upvalue("KITS")
    local def = k and k[CHAMPKEY] and k[CHAMPKEY].def
    for _, s in ipairs(def and { "Q", "W", "E", "R" } or {}) do
        local r = def[s] and def[s].range
        if type(r) == "number" then out[#out + 1] = "range" .. s .. "=" .. r end
    end
    table.sort(out)
    return table.concat(out, "\n")
end
"""


def launch(champ, names, data):
    L = lua53.LuaRuntime(unpack_returned_tuples=True)
    g = L.globals()
    g.MOCK_PLAYERS = L.table_from(names)
    L.execute((SMOKE / "mock_isaac.lua").read_text())
    if data:
        g.Isaac.SaveModData(None, data)
    g.PLAYER.ptype = 18 + [n.lower() for n in names].index(champ)
    load = L.eval("function(s, name) local f, e = load(s, '@' .. name); if not f then error(e) end; return f end")
    N = g.IsaacLeagueNative
    N.include = lambda rel: load((REPO / "mod" / rel).read_text(encoding="utf-8"), rel)
    N.listdir = lambda rel, ext="": L.table_from(sorted(f.name for f in (REPO / "mod" / rel).glob("*" + (ext or ""))))
    load((REPO / "mod" / "main.lua").read_text(encoding="utf-8"), "main.lua")()
    f = REPO / "mod" / "champions" / f"{champ}.lua"
    m = re.search(r"^        keep = \{(.*?)\}", f.read_text(encoding="utf-8"), re.M) if f.exists() else None
    keep = re.findall(r'"(\w+)"', m[1]) if m else []
    g.KEEP, g.CHAMPKEY = L.table_from({k: True for k in keep}), champ
    L.execute(LUA)
    return g, keep


def check(champ, names, verbose):
    bad = []
    g, keep = launch(champ, names, None)
    g.START(False)
    new = g.LOOK()
    if bool(keep) != (champ in STATE):
        bad.append("hooks.keep and STATE in this test disagree")
    g.PLAY(STATE.get(champ, ""), 7000 if champ != "kayn" else 1000)
    before, data, errors = g.LOOK(), g.Isaac.LoadModData(), list(g.MOCK.errors.values())
    if verbose:
        print(data)
    g, _ = launch(champ, names, data)
    g.START(True)
    after = g.LOOK()
    a, b = ({x for x in s.split("\n") if not x.startswith(("range", "buff"))} for s in (before, after))
    if not RANGES.get(champ, set()) <= set(after.split("\n")):
        bad.append(f"continue: ranges not {RANGES[champ]}")
    g.FRAMES(5)   # some kits renew their lasting buffs in their tick
    later = g.LOOK().split("\n")
    gone = {x for x in before.split("\n") if x.startswith("buff")} - set(later)
    if gone or not any(x.startswith("buff " + BUFFS.get(champ, "")) for x in later + ["buff "]):
        bad.append(f"continue: buffs missing {sorted(gone) or BUFFS[champ]}")
    if a != b:
        bad.append(f"continue: lost {sorted(a - b)} got {sorted(b - a)}")
    errors += g.MOCK.errors.values()
    g, _ = launch(champ, names, data)
    g.START(False)
    if g.LOOK() != new:
        bad.append(f"new run not fresh: {sorted(set(g.LOOK().split(chr(10))) ^ set(new.split(chr(10))))}")
    # a crash right after a new run began: Continue must not bring the run before it back
    g2, _ = launch(champ, names, g.Isaac.LoadModData())
    g2.START(True)
    if "/level=1" not in g2.LOOK().split("\n"):
        bad.append("the old run's save outlived a new run's start")
    errors += list(g.MOCK.errors.values()) + list(g2.MOCK.errors.values())
    return bad + [f"error: {e}" for e in errors[:2]]


def check_copy():
    if sys.platform != "win32":
        return []
    line = next(s for s in (REPO / "play.bat").read_text().splitlines() if s.startswith("robocopy"))
    opts = line.split('" ')[-1].split(">")[0].split()
    with tempfile.TemporaryDirectory() as d:
        src, dst = pathlib.Path(d, "src"), pathlib.Path(d, "dst")
        src.mkdir(); dst.mkdir()
        (src / "main.lua").write_text("new"); (dst / "save1.dat").write_text("level=5"); (dst / "old.lua").write_text("x")
        subprocess.run(["robocopy", str(src), str(dst), *opts], stdout=subprocess.DEVNULL)
        left = sorted(f.name for f in dst.iterdir())
    return [] if left == ["main.lua", "save1.dat"] else [f"play.bat's copy leaves {left}"]


if __name__ == "__main__":
    names, failed = players(), 0
    for what, fails in [("play.bat copy", check_copy())]:
        print(what, "ok" if not fails else fails)
        failed += bool(fails)
    for c in [a.lower() for a in sys.argv[1:] if a[0] != "-"] or [n.lower() for n in names]:
        fails = check(c, names, "-v" in sys.argv)
        failed += bool(fails)
        if fails or "-v" in sys.argv:
            print(c, "FAIL" if fails else "ok", *fails, sep="\n   ", flush=True)
    print(f"{failed} failed")
    sys.exit(1 if failed else 0)
