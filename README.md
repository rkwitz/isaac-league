# Isaac League

Play League of Legends champions in The Binding of Isaac: Afterbirth+, with League controls (right-click to move,
QWER aimed at the cursor) and every Isaac item adapted to the champion's kit. Champions: **Aatrox**, **Pyke**,
**Kog'Maw** and **Xerath**.

This repo holds scripts and Lua only. It contains no League or Isaac assets: you build the sprites yourself from
your own League install with the scripts in `scripts/`.

## Status

Design stage. See `docs/ROADMAP.md`.

## Requirements

- The Binding of Isaac: Rebirth + Afterbirth + Afterbirth+ (Steam).
- Python 3.11+ for the build scripts.
- Your own extracted League sprites in `../reference/league/` (see `docs/ARCHITECTURE.md`).

## Play

Double-click `play.bat`. It copies `mod/` into Isaac's mods folder and launches Isaac. The select wheel holds one
character, Champion Select: start a run with it and a grid of every champion opens; click one (or arrows + Enter) and
the run restarts as them. (Afterbirth+ crashes on a select-screen file with more than 64 characters, so the champions
can't all sit on Isaac's own wheel.) A run started as a vanilla character also opens the grid (`autoaatrox` in the
debug console turns that off).

## Docs

- `docs/DESIGN.md`: controls, Aatrox's kit in Isaac, how items map onto it.
- `docs/ARCHITECTURE.md`: how the mod is laid out and built.
- `docs/ROADMAP.md`: milestones.
