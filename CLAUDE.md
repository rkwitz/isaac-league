# Notes for coding agents

Read `README.md`, then `docs/ARCHITECTURE.md`, `docs/DESIGN.md` and `docs/ROADMAP.md`.

- Target is **Afterbirth+** and its vanilla Lua API only. No Repentance, no REPENTOGON, no Spirit Sword/Forgotten
  code paths. Check every API call against https://wofsauge.github.io/IsaacDocs/abp/ (the `rep/` pages are
  Repentance and will mislead you).
- Never commit League or Isaac assets: no sprites, sounds, .wad files, or anything generated from them. They live in
  `../reference/league/` and `../reference/isaac/`; build scripts read from there and write to `build/` (ignored).
- Placeholder art that we draw ourselves may be committed under `mod/resources/gfx/placeholder/`.
- League-style controls are the design (see `docs/DESIGN.md`): right-click to move, QWER at the cursor. Vanilla
  Isaac actions are remapped through `MC_INPUT_ACTION`, never by asking the player to edit their keybinds.
- Shared tools across projects live in `../tools/`; don't duplicate them here.
- Lua style: one module per ability/system under `mod/lua/`, loaded from `mod/main.lua` with `include`-style
  `require`. Keep per-run state in a table saved with `Isaac.SaveModData`.
