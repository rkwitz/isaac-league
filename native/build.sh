#!/bin/sh
# Cross-compile the proxy Lua DLL (32-bit Windows) with mingw-w64.
#   sh native/build.sh            -> build/native/Lua5.3.3r.dll
# Needs i686-w64-mingw32-g++ (Debian/Ubuntu: apt install g++-mingw-w64-i686) and python3.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-$HERE/../build/native}
mkdir -p "$OUT/gen"
python3 "$HERE/gen_thunks.py" "$OUT/gen"
i686-w64-mingw32-dlltool -d "$OUT/gen/luaf.def" -l "$OUT/gen/libluaf.a" -D Lua5.3.3f.dll
i686-w64-mingw32-g++ -O2 -std=c++17 -shared -static -static-libgcc -static-libstdc++ \
  -o "$OUT/Lua5.3.3r.dll" "$HERE/proxy.cpp" "$HERE/renderer.cpp" "$HERE/overlay.cpp" "$HERE/vfx.cpp" "$HERE/audio.cpp" "$OUT/gen/thunks.S" "$OUT/gen/proxy.def" \
  "$OUT/gen/libluaf.a" -lopengl32 -lgdi32 -luser32 -lshell32 -lwinmm -Wl,--enable-stdcall-fixup
echo "built $OUT/Lua5.3.3r.dll"
# the offline effect checker (scripts/vfx_visible.py)
i686-w64-mingw32-g++ -O2 -std=c++17 -static -static-libgcc -static-libstdc++ -o "$OUT/vfx_harness.exe" \
  "$HERE/vfx_harness.cpp" "$HERE/vfx.cpp" -lopengl32 -lgdi32
echo "built $OUT/vfx_harness.exe"
# an offline look at a champion and his effects through the game's own renderer (see render_shot.cpp)
i686-w64-mingw32-g++ -O2 -std=c++17 -DVFX_SOLO -static -static-libgcc -static-libstdc++ -o "$OUT/render_shot.exe" \
  "$HERE/render_shot.cpp" "$HERE/renderer.cpp" "$HERE/vfx.cpp" -lopengl32 -lgdi32 -luser32 -lshell32
echo "built $OUT/render_shot.exe"
