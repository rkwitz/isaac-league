# Roadmap

- **M0 Skeleton** (done): repo, docs, empty mod that loads.
- **M1 Controls** (working in game 2026-11-22): `scripts/setup.py` (doctor + link), Aatrox selectable (placeholder art), tears off, right-click to move, cursor, vanilla keys remapped.
- **M2+M3 Kit** (first pass 2026-11-22, untested in game): passive, Q1-3 with sweet spots and knock-up, W chain + slow + pull,
  E dash (also during Q), R fear/AD/speed/wings/extension, League overlay HUD (2026-11-22), then (2026-11-23) League HP, XP and levels, Ctrl+key ranks, tooltips, League minimap, A* pathfinding, E through walls, R flight, Q hit-stop/knockback. Later: ability VFX, voice/SFX from League, tuning.
- **M4 Generic items**: stat mapping and tear effects on blade hits.
- **M5 Special items**: the hand-built table in DESIGN.md section 3.
- **M6 Art**: `scripts/render_champion.py frames` + `pack` render the League model at full resolution (4 px per screen point, no pixelation) (idle/walk/attack x 4 directions) into
  `mod/resources/gfx/generated/aatrox.{png,anm2}`. First pass done; later: Q/W/E/R animations, VFX, tuning.
- **M7 Real 3D** (2026-11-22: first test showed sprites because Isaac never calls luaL_openlibs; table now registered in luaL_newstate): `native/` proxy DLL draws the League model with OpenGL over
  Isaac's frame, smooth facing, all 25 baked animations available. Later: draw under the HUD, depth vs. other entities.
- **League audio + VFX** (2026-11-24): `scripts/extract_sounds.py` turns Aatrox's Wwise sound/voice banks into Isaac
  sounds (content/sounds.xml, needs `pip install wem2ogg` + ffmpeg); ability effects drawn from his particle textures
  through `native.fx`; attack/Q damage timed to the animations' contact frames; W plays no animation (as in League).
