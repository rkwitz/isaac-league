# Getting an effect to look like League the first time

Why imported League effects come out different, and the checks to run before tuning one by eye.

## Why they differ

League's effects aren't sprites. Each is one of:

- A **particle system**: emitters with dozens of curves.
- A **mesh with an animated texture**, such as the move-click arrows.
- A **UI image**.

Almost every mismatch so far had one of these causes:

1. **The asset type was guessed wrong.**
   - The move-click arrows were drawn as four flat quads of `movement_indicator.tex`.
   - In League they are `movement_indicator4.scb`: four curved ribbons that start high above the floor and bend down into the ground at the click. The arrow texture slides down them (the ribbons use v 0.01 to 0.36 and the arrow sits at v 0.5 to 0.98), so each arrow swoops in and sinks.
   - A flat copy of the texture can't look right. Always check for an `.scb` or `.sco` mesh, or a `VfxSystemDefinitionData`, named after the effect before drawing a texture by hand.
2. **The renderer ignores a feature the effect relies on.**
   - `native/vfx.cpp` implements a subset of League's emitter fields. An effect that uses an unread field (child particle sets, linger colours, palettes, fresnel, skinned particle meshes) silently loses that part.
   - `scripts/vfx_coverage.py` lists every unread field, ranked by how many emitters use it.
3. **Camera and scale.**
   - League looks down at about 56 degrees, while Isaac's floor is close to top-down.
   - Effects with height must be projected for League's angle, as the marker and the arcing missiles are. Otherwise anything above the ground (missile arcs, the arrows' curve) flattens out.
   - Sizes go through `LU` (0.2 Isaac px per League unit) and the model scale (`C.modelScale` 1.375, sized so the median champion is Isaac's height).
4. **Motion the kit has to supply.**
   - Some of League's motion comes from spell data rather than the particle system: a missile's arc or height curve, travel time, and attachment to a bone.
   - Xerath's R shell flew straight because the kit moved it in a line. It now follows a height arc (`vfxheight`).

## Checklist for a new effect

1. Find the real asset:
   ```sh
   grep -ri <effect name> ../reference/league/<champ>/wad
   ```
   - A `.scb` or `.sco` means a mesh.
   - A `VfxSystemDefinitionData` means a particle system, played through `vfx()`.
2. Run `python scripts/vfx_coverage.py --champ <champ>`. It lists the champion's effects and the fields in each that aren't drawn yet. If an effect you are adding uses one, expect a gap there. Implement the field in `vfx.cpp` (it fixes every champion at once) rather than hand-tuning that effect.
3. Check the spell data for motion: missile speed, travel time, `mMissileSpec`, height curves, and the bone it starts on. The kit drives these through `vfx()` options and `moveVfx`.
4. Use League's own numbers (bins, `data_json`), never ones chosen by eye. Note the source field in a comment next to the number.
5. After an export run, regenerate `docs/VFX_COVERAGE.md` (`python scripts/vfx_coverage.py`) so the top of the list stays the next thing to build.

## Checking that every ability's effects play

`python scripts/smoke_test.py` plays every champion through every ability (see the script) and, besides errors, reports:

- `mock: unknown animation|effect|sound NAME`: the kit asks for a clip, effect or sound its exported files don't have,
  so nothing plays in the game. Clip names come from `<champ>.l3d` (the .l3d keeps 31 characters of a name).
- `gap: Q: no animation, no effect, no sound`: an ability that set off none of that kind.
- `cut: Q: CLIP shown N of M+ frames`: an ability's clip replaced before it was on screen for a sixth of its length
  (Pantheon's Q thrust was replaced the same frame by the auto attack it let start). Short dash clips cut by the
  test's close-range target are expected.

`--effects` lists each key's clips and effects; `--actions` lists every clip started and how long it was shown.

## Checking that effects draw something

`python scripts/vfx_visible.py` (after `sh native/build.sh`, which also builds `build/native/vfx_harness.exe`) plays
every effect each ability starts in the native renderer with no model and no GL, and reports `INVISIBLE` abilities
(nothing they start draws a particle) and `empty` effects. Two renderer rules came out of it (Miss Fortune's E):

- Missile systems fly with +Y along the flight and +Z up. Their children take the parent particle's own turn, except
  children on a mesh joint (`boneToSpawnAt`) and ones sized by the height of what they are bound to (Irelia R).
- An effect that is empty in League's data plays its named variants as stand-ins (`stand_ins()` in vfx.cpp). Don't
  also play the variant yourself: Miss Fortune's R closing smoke puffed at the start too.
- An effect on a joint takes the joint's turn as well as its place (Miss Fortune W's gun glows, Ekko's sword glow,
  attack swipes on `C_Buffbone_Glb_Layout_Loc`). The joint is `boneName` in skin0.bin's `PersistentEffectConditions`
  (buff effects) and `idleParticlesEffects`; pass it as `T.vfx(key, { model = true, bone = name })`, or a list for one
  on each. Without it the effect is drawn at the feet. `track` doesn't end a `model = true` effect: stop it yourself.
- `mod/vfx_joints.lua` (`scripts/export_joints.py`) lists the joint of each effect; `vfx()` uses it when a kit starts a
  `model = true` effect without `bone`. League's files list no joint for the ones in `scripts/guessed_joints.json`:
  those were placed by eye from renders, so correct them there. An effect the animation starts itself within 0.6 s of
  the kit's copy shows once, under the kit's id (`claim_event`, `replace_kit_copy` in vfx.cpp).
- `coneAngleDegrees` and `castConeAngle` run from the middle to an edge; a kit's `angle` is the whole cone.
- Child systems (`childParticleSetDefinition`) start where each particle is and ride it. Many emitters have no
  texture and exist only to start children (her E's musket ball and falling bullets).
  When the particle dies its child is stopped where it is: only `particleLinger` lets the child's own particles
  live on. (They used to play out in place, so her E's bullets hung in the ground for a second.)
- League marks many areas with a separate effect in the caster's own colour (`_green`, `_ally`, `_Friendly`,
  `Indicator`; `_red` / `_enemy` is what the other team sees). Its script plays it beside the main one, so a kit has
  to as well: `vfx = { tell = key }` for one shown on the ground during the cast, or a `T.vfx` / `T.zone` `vfx`
  stopped with the area. Render it first (`render_shot.exe` with `RS_FX`): some are empty, hidden or for another shape.
  Left out on purpose: `Rumble_R_Team_ID_green` (alpha 0 in the data), `Yorick_E_Indicator2` (a lane from him, not
  the kit's circle), `Zilean_Q_Indicator_Green` (drawn wider than the kit's 250 blast), `JarvanIV_E_tar_green`.
- An effect key whose system has no emitters is a League placeholder for a script's choice or a skin's version: its
  named variants play instead (`E_Hit` -> `E_Hit_Dirt`, `R_Buff` -> `R_Buff_Back` / `_L_Hand` / `_R_Hand`).
