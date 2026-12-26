# Notes for coding agents

Read `README.md`, then `docs/ARCHITECTURE.md`, `docs/DESIGN.md` and `docs/ROADMAP.md`.

- Target is **Afterbirth+** and its vanilla Lua API only. No Repentance, no REPENTOGON, no Spirit Sword/Forgotten
  code paths. Check every API call against https://wofsauge.github.io/IsaacDocs/abp/ (the `rep/` pages are
  Repentance and will mislead you).
- Never commit League or Isaac assets: no sprites, sounds, .wad files, or anything generated from them. They live in
  `../reference/league/` and `../reference/isaac/`; build scripts read from there and write to `build/` (ignored).
- League's text counts too: tooltips and item texts are never written out in tracked files. After writing or generating
  one (`champ_lua.py` does), run `python scripts/league_text.py take <file.lua>`, which swaps League's words for
  `LeagueText["..."]` and a recipe in `scripts/league_text.json`. `python scripts/league_text.py check` must find nothing.
- Placeholder art that we draw ourselves may be committed under `mod/resources/gfx/placeholder/`.
- League-style controls are the design (see `docs/DESIGN.md`): right-click to move, QWER at the cursor. Vanilla
  Isaac actions are remapped through `MC_INPUT_ACTION`, never by asking the player to edit their keybinds.
- Shared tools across projects live in `../tools/`; don't duplicate them here.
- The authoritative API reference is the game's own `<Isaac>/tools/LuaDocs` and `resources/scripts/enums.lua`.
- Lua style: everything lives in `mod/main.lua` (split into sections) until we've confirmed in-game how Afterbirth+
  `require` resolves mod-relative paths. Keep per-run state in a table saved with `Isaac.SaveModData`.
- Kit numbers come from `../reference/league/aatrox/data_json/aatrox.json`, never from memory. `LU` in main.lua converts
  League units to Isaac pixels.
- Afterbirth+ loads mods from `Documents\My Games\Binding of Isaac Afterbirth+ Mods\` and writes log.txt to
  `Documents\My Games\Binding of Isaac Afterbirth+\` (NOT the install folder; see `<Isaac>/savedatapath.txt`).
- Install for testing: `play.bat` (copies + launches + saves logs to logs/), or `python scripts/setup.py link` / `copy`. Debug console command `aatrox` forces
  the controls on any character.
- The 3D model is drawn by `native/` (a proxy `Lua5.3.3r.dll`, see ARCHITECTURE.md). Rebuild with `native/build.sh`
  (mingw i686) and re-export the model with `scripts/export_model.py`. Keep the sprite path working as the fallback.
