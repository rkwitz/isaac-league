"""Generate the forwarding pieces of the proxy Lua DLL from lua_exports.txt.

Our Lua5.3.3r.dll exports every function the real one does. Each export is a one-instruction thunk that jumps
to the same function in Lua5.3.3f.dll (Isaac ships both files and they are byte-identical), except the ones we
override in proxy.cpp.
"""
import pathlib
import sys

here = pathlib.Path(__file__).parent
out = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else here / "gen"
out.mkdir(parents=True, exist_ok=True)
names = [n.strip() for n in (here / "lua_exports.txt").read_text().splitlines() if n.strip()]
OVERRIDDEN = {"luaL_newstate", "luaL_openlibs"}

# Import library for Lua5.3.3f.dll with our own local names (F_<name>), so they don't clash with our exports.
(out / "luaf.def").write_text('LIBRARY "Lua5.3.3f.dll"\nEXPORTS\n' + "".join(f"  F_{n} == {n}\n" for n in names))
(out / "proxy.def").write_text('LIBRARY "Lua5.3.3r.dll"\nEXPORTS\n' + "".join(f"  {n}\n" for n in names))
asm = [".text"]
for n in names:
    if n in OVERRIDDEN:
        continue
    asm += [f".globl _{n}", f"_{n}:", f"  jmp *__imp__F_{n}"]
(out / "thunks.S").write_text("\n".join(asm) + "\n")
print(f"{len(names)} exports, {len(OVERRIDDEN)} overridden")
