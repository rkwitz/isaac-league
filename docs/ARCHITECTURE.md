# Architecture

## Layout
```
isaac-league/
  mod/                  the Isaac mod folder (copied/linked into My Games\Binding of Isaac Afterbirth+ Mods\isaac-league)
    metadata.xml
    main.lua            registers the mod, loads modules
    lua/                one module per system: input, movement, cursor, hud, abilities/q.lua ...
    content/players.xml Aatrox as a selectable character (Afterbirth+ custom character)
    resources/gfx/placeholder/   our own placeholder art (committable)
    resources/gfx/generated/     sprites built from your League files (ignored by git)
  scripts/
    extract_league.py   copies a champion out of your League install into ../reference/league/<champ>
    setup.py            doctor (find Isaac, check DLC/version), link the mod folder
    render_champion.py  renders the League model into Isaac sprite sheets + .anm2 in mod/resources/gfx/generated
  docs/
```

## Data flow
1. `python scripts/extract_league.py aatrox` extracts Aatrox's WAD into `../reference/league/aatrox/`.
   League champions are 3D (.skn mesh, .skl skeleton, .anm animations), so step 2 renders them to 2D frames.
2. `python scripts/render_champion.py sheet` skins the model with each League animation, software-renders it
   from Isaac's camera angle in 4 directions, pixelizes it, and writes a sprite sheet + .anm2 (git-ignored).
3. `python scripts/setup.py link` points `Documents\My Games\Binding of Isaac Afterbirth+ Mods\isaac-league` at `mod/` (a directory junction), so edits
   show up after `luamod isaac-league` in the debug console, with no copying.

## Runtime systems (all vanilla Afterbirth+ callbacks)
- **Input**: `MC_INPUT_ACTION` owns every vanilla action (section 1 of DESIGN.md). Raw keys via `Input.IsButton*`,
  mouse via `Input.IsMouseBtnPressed` / `Input.GetMousePosition`.
- **Movement**: right-click target; steering returned as action values so Speed is respected.
- **Abilities**: state machine per ability, ticked in `MC_POST_PLAYER_UPDATE`; damage through `Entity:TakeDamage`
  with the player as source so on-hit items still count it.
- **Stats**: `MC_EVALUATE_CACHE` turns Isaac stats into Aatrox numbers.
- **HUD**: `MC_POST_RENDER` draws cooldown icons, Blood Well meter and the cursor.
- **Saves**: `Isaac.SaveModData` / `LoadModData` for per-run state (cooldowns aren't saved, R state is).
