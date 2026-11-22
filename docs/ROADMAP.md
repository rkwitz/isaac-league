# Roadmap

- **M0 Skeleton** (done): repo, docs, empty mod that loads.
- **M1 Controls** (working in game 2026-11-22): `scripts/setup.py` (doctor + link), Aatrox selectable (placeholder art), tears off, right-click to move, cursor, vanilla keys remapped.
- **M2 Q**: three-part Darkin Blade with hit detection, sweet spot and knock-up.
- **M3 Rest of the kit**: W, E, passive, R, cooldown HUD, Blood Well.
- **M4 Generic items**: stat mapping and tear effects on blade hits.
- **M5 Special items**: the hand-built table in DESIGN.md section 3.
- **M6 Art**: `scripts/render_champion.py frames` + `pack` render the League model at full resolution (4 px per screen point, no pixelation) (idle/walk/attack x 4 directions) into
  `mod/resources/gfx/generated/aatrox.{png,anm2}`. First pass done; later: Q/W/E/R animations, VFX, tuning.
- **M7 Real 3D** (built 2026-11-22, untested in game): `native/` proxy DLL draws the League model with OpenGL over
  Isaac's frame, smooth facing, all 25 baked animations available. Later: draw under the HUD, depth vs. other entities.
