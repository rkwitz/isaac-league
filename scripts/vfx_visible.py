"""Find abilities whose effects draw nothing in the game.

Plays every champion through scripts/smoke_test.py's scripted fight to learn which effects each ability starts,
then plays each of those effects in build/native/vfx_harness.exe (native/vfx.cpp with no model and no GL; built by
native/build.sh) and counts the particles it draws. Reports:

  INVISIBLE  Q: every effect the ability started drew nothing (an ability you can't see)
  empty      Q: KEY: one effect that drew nothing (an empty League placeholder, a disabled emitter, ...)

Effects that only draw on the champion's model (attached meshes) can read as empty here, since the harness has no
model; check those by eye.

    python scripts/vfx_visible.py                 every champion
    python scripts/vfx_visible.py missfortune     just these
"""
import pathlib
import subprocess
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import smoke_test  # noqa: E402

REPO = smoke_test.REPO
HARNESS = REPO / "build" / "native" / "vfx_harness.exe"


def drawn(champ, keys):
    pak = smoke_test.GEN / f"{champ}_vfx.pak"
    if not pak.is_file() or not keys:
        return {}
    out = subprocess.run([str(HARNESS), str(pak)], input="\n".join(sorted(keys)) + "\n", capture_output=True,
                         text=True, timeout=600).stdout
    res = {}
    for line in out.splitlines():
        parts = line.split("\t")
        if len(parts) == 4:
            res[parts[0]] = int(parts[3])
    return res


def main():
    if not HARNESS.is_file():
        sys.exit(f"{HARNESS} missing: run native/build.sh")
    names = smoke_test.players()
    want = [a.lower() for a in sys.argv[1:] if not a.startswith("-")] or [n.lower() for n in names]
    invisible = 0
    for champ in want:
        try:
            used = smoke_test.run(champ, names)[5]
        except Exception as e:  # noqa: BLE001
            print(f"{champ}: smoke run failed: {e}")
            continue
        per = {k: used.get(k, {}).get("vfx", set()) for k in ("Q", "W", "E", "R")}
        d = drawn(champ, set().union(*per.values()))
        lines = []
        for k, keys in per.items():
            if not keys:
                continue
            if all(d.get(x, 0) == 0 for x in keys):
                lines.append(f"  INVISIBLE  {k}: {', '.join(sorted(keys))}")
                invisible += 1
            else:
                lines += [f"  empty      {k}: {x}" for x in sorted(keys) if d.get(x, 0) == 0]
        print(f"{champ}: {'ok' if not lines else ''}")
        for ln in lines:
            print(ln)
        sys.stdout.flush()
    print(invisible, "invisible abilities")


if __name__ == "__main__":
    main()
