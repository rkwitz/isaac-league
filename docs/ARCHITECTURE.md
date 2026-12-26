# Architecture

## Layout
```
isaac-league/
  mod/                  the Isaac mod folder (copied/linked into My Games\Binding of Isaac Afterbirth+ Mods\isaac-league)
    metadata.xml
    main.lua            registers the mod, the first four hand-written kits, and the champion toolkit
    champions/<champ>.lua  later champions as data on the toolkit (loaded by the native layer's include/listdir)
    lua/                one module per system: input, movement, cursor, hud, abilities/q.lua ...
    content/players.xml every champion as a selectable character (Afterbirth+ custom characters)
    resources/gfx/placeholder/   our own placeholder art (committable)
    resources/gfx/generated/     sprites built from your League files (ignored by git)
  scripts/
    extract_league.py   copies a champion out of your League install into ../reference/league/<champ>
    setup.py            doctor (find Isaac, check DLC/version), link the mod folder
    render_champion.py  renders the League model into Isaac sprite sheets + .anm2 in mod/resources/gfx/generated
    export_model.py     bakes the model (mesh, textures, animations) into gfx/generated/<champ>.l3d for native/
    extract_league_ui.py  copies League's HUD atlases, cursors and move-click arrow into ../reference/league/ui
    export_hud.py       cuts the HUD pieces, icons and indicator textures into gfx/generated/<champ>_hud.pak
    export_vfx.py       the champion's League particle systems, their textures and meshes into gfx/generated/<champ>_vfx.pak
    export_items.py     League item icons, the inventory frame and gold counter into gfx/generated/league_items.pak
    export_shop_ui.py   League's item shop art (frame, class and stat filter buttons, panels) into gfx/generated/league_shop.pak
    gen_shop_tags.py    each shop item's League class bits and stat-filter categories for main.lua's L.TAGS
    champ_info.py       one champion's numbers out of the extracted bins (stats, spells, calculations, effects, sounds)
    champ_lua.py        writes a first mod/champions/<champ>.lua from those numbers (kinds and extras are then hand-finished)
    add_champion.py     runs every asset step for a champion (extract, model, hud, vfx, sounds, players.xml, select)
    league_text.py      tooltips: writes mod/league_text.lua (ignored) from your League files and scripts/league_text.json
    smoke_test.py       plays each champion against a mock Isaac API (scripts/smoke/) and checks effect and sound names
    bodies_test.py      checks that enemies made of several parts are attacked as one target
    item_test.py        checks each League item's effect against League's numbers on the same mock
  native/               the 3D layer: a proxy for Isaac's Lua5.3.3r.dll (build with native/build.sh, mingw i686)
  docs/
```

## Data flow
1. `python scripts/extract_league.py aatrox` extracts Aatrox's WAD into `../reference/league/aatrox/`.
   League champions are 3D (.skn mesh, .skl skeleton, .anm animations), so step 2 renders them to 2D frames.
2. `python scripts/render_champion.py sheet` skins the model with each League animation, software-renders it
   from Isaac's camera angle in 4 directions, pixelizes it, and writes a sprite sheet + .anm2 (git-ignored).
3. `python scripts/setup.py link` points `Documents\My Games\Binding of Isaac Afterbirth+ Mods\isaac-league` at `mod/` (a directory junction), so edits
   show up after `luamod isaac-league` in the debug console, with no copying.

## Native 3D layer
`isaac-ng.exe` loads `Lua5.3.3r.dll`. Our proxy (`native/proxy.cpp`) forwards every Lua export to the identical
`Lua5.3.3f.dll` that Isaac ships, registers a Lua table `IsaacLeagueNative` when the game opens its Lua libs, and hooks
`GDI32!SwapBuffers` in the exe's import table. Each frame the mod calls `IsaacLeagueNative.draw(x, y, yaw, anim, time,
scale)`; the hook then skins the `.l3d` model on the CPU, draws it with OpenGL into an 8x MSAA framebuffer and composites
it over Isaac's finished frame (`native/renderer.cpp`). Without the DLL, the mod falls back to the 2D sprites.
The proxy also patches the game: the select wheel shows only modded characters, and AB+'s `.anm2` parser gets room
for 256 animations instead of 64 (it overran a fixed stack table, so the select-screen files with one animation per
champion crashed the game at startup). Without the DLL the game can't start with all the champions installed.
Isaac's item banner (item, floor and fortune text) goes over the champion and the health bars: the proxy takes over the
one call in Isaac's HUD that draws it (`hud_banner` in proxy.cpp) and sends it to a texture (`banner_*` in renderer.cpp),
which `overlay_screen` puts on top of the unit bars and under the League HUD. When no champion was drawn, Isaac draws it
itself as usual.
Pets and other extra models (Annie's Tibbers) come through `IsaacLeagueNative.drawExtra(model, id, x, y, yaw, anim,
time, scale, flags)`: `<model>.l3d` (`scripts/export_model.py --champ annie_tibbers`, see `PETS` in `champ_info.py`),
each with its own animation blend, drawn back to front with the champion by screen y. The toolkit's `T.pet` runs them.
`native/overlay.cpp` adds the League overlay: ability indicators and the green move-click arrows on the ground (drawn
under the model), and the ability bar (with tooltips), League HP/XP, portrait, minimap and League cursor on top. Lua queues them each
frame (`ground`, `marker`, `hud`, `slot`, `cursor`). Isaac points map to window pixels by a fit of the mouse position
in points (from Lua) against the real cursor (GetCursorPos). Nothing is drawn while the game is paused.
`play.bat` installs the DLL (original kept as `Lua5.3.3r.dll.orig`); the native log is `<Isaac>/isaac-league-native.log`.

## Runtime systems (all vanilla Afterbirth+ callbacks)
- **Input**: `MC_INPUT_ACTION` owns every vanilla action (section 1 of DESIGN.md). Raw keys via `Input.IsButton*`,
  mouse via `Input.IsMouseBtnPressed` / `Input.GetMousePosition`.
- **Movement**: right-click target; steering returned as action values so Speed is respected.
- **Abilities**: state machine per ability, ticked in `MC_POST_PLAYER_UPDATE`; damage through `Entity:TakeDamage`
  with the player as source so on-hit items still count it.
- **Stats**: `MC_EVALUATE_CACHE` turns Isaac stats into Aatrox numbers.
- **HUD**: Lua queues slots, tooltips, HP and minimap rooms each frame; the native overlay draws them. Isaac hearts/minimap are hidden by transparent PNG overrides in `mod/resources/gfx/ui/`.
  The HUD would cover the bottom wall and doorway, so the native layer lifts every room's render scroll
  (`native.hudroom`, `room_lift` in proxy.cpp) until a one-screen room is centred above the HUD. Isaac's picture stays
  full size (no border), and drawing, `WorldToScreen` and the mouse all follow the scroll. Isaac's boss bar is blanked
  (`ui_bosshealthbar.png`) and drawn League-style at the top of the screen (`native.bossbar`).
- **Movement**: right-click runs A* over the room grid (8-way, no corner cutting), flying during R ignores rocks and pits.
- **Saves**: `Isaac.SaveModData` / `LoadModData` for per-run state (cooldowns aren't saved, R state is).
- **Audio**: each champion's League events (e.g. `sfx_Aatrox_AatroxQ1_OnCast_all`) are Ogg Vorbis in `<champ>_sfx.pak`
  (`scripts/extract_sounds.py`), loaded by the native layer only for the running champion (`native/audio.cpp`:
  stb_vorbis decode, a software mixer on waveOut, Isaac's SFXVolume from options.ini). Isaac's sounds.xml is loaded
  whole at startup, so it keeps only League's shared sounds (level-up, death, recall). main.lua's `play(name)` asks
  the native layer first and falls back to Isaac's sounds. Voice lines play one at a time with League-like chances.
- **Champion registry**: each champion's section registers its kit with `champion(key, kit)`; the shared code asks the
  running champion's `kit()` for hooks (keys, tick, launch, range, mana, slots, tooltips, indicators, pose,
  locomotion, speedMult, adBonus, onKill, onDamage, ...) instead of checking names. Aatrox's kit is the default path.
- **Smoke test**: `python scripts/smoke_test.py [champ...]` runs main.lua against a mock of the AB+ API
  (`scripts/smoke/`) and plays each champion through a scripted fight, reporting Lua errors and damage per input.
  `--league` gives each champion six League items; `--league=2503,6653` gives those.
- **Item test**: `python scripts/item_test.py [champ...]` gives a champion one League item at a time, sets its effect
  off and compares the result with League's numbers (`scripts/smoke/items.lua`). Run it after touching either
  `mod/league_effects.lua` or the damage code. It works on champions from `mod/champions/`, not the four in main.lua.
- **Run progress**: `saveRun` / `loadRun` in main.lua keep level, XP, ranks, health, gold and items in the mod's save data,
  which Isaac writes to `save1.dat` in the installed mod folder (play.bat's copy must leave it there). A kit that gathers
  something for the whole run names those fields in `hooks.keep` (and re-applies their buffs in `hooks.kept`).
  `python scripts/continue_test.py [champ...]` checks Continue, a fresh new run and play.bat's copy.
- **Enemies in parts**: Larry Jr., Pin, Mom, Mega Satan and the like are one target for right-clicks and autos: any part
  in reach is attacked, and he walks only when none is (`S.CHAINED` / `S.ROOMWIDE` and `S.trackBody` in main.lua; a
  new multi-part enemy goes in one of those tables). `python scripts/bodies_test.py [champ...]` checks it.
- **Effects (Aatrox)**: League's own particle systems. `scripts/export_vfx.py` writes every `VfxSystemDefinitionData`
  the skin names (in the bin's field layout), their textures and meshes, the bind pose and each animation's
  `ParticleEventData` into `<champ>_vfx.pak`. `native/vfx.cpp` simulates them with the client's rules (emission,
  curves, fields, orientation, flipbooks, palettes, erosion, blend modes, stencil, distortion, attached meshes and
  afterimages) and draws them in the model's framebuffer, depth-tested against it. Animation events (the sword trails)
  fire on their bones by themselves; main.lua starts the rest with `native.vfx(key, x, y, yaw, scale, flags, height,
  bone[, tx, ty, theight])` and keeps world-placed ones in place with `vfxmove` (`vfxstop`, `vfxkill`, `vfxclear`).
  Effects on the champion use the model's draw scale; effects placed in the world use gameplay scale (1 League unit =
  LU world units) so they line up with the hitboxes. League's model data is left-handed, so the renderer mirrors X
  to draw the champion as League does.
- **Effects (Pyke)**: the same system. Pyke's resolver and systems are only hashes in the bin, so export_vfx.py names
  them after each system's `particleName` (`Pyke_Base_Q_Hit_tar` -> `Pyke_Q_Hit_tar`). Most of his spell effects are
  started by League's scripts rather than data, so main.lua picks them by name (missile, rope, phantom, X, marks).
  `native.fx(texture, ...)` quads remain for the R aiming targeter (League's `Pyke_R_indicator` texture).
- **Resources**: `champMana()` gives the running champion's (mana, max), or 0, 0 for none (Aatrox). It feeds the HUD's
  blue bar (`native.hud` args 8-9) and the strip under the overhead health bar (`native.unitbar` arg 10).
- **Death**: the death clip's `SubmeshVisibilityEventData` (animations/skin0.bin) is baked into each submesh's
  `hidden` byte (bit 1) by export_model.py; draw flag 16 hides those submeshes (Aatrox's banner) while dying.
- **League items** (main.lua, `LI`): gold (League's 500 start, minion/champion kill gold, passive income paid on room
  clear), the item table with stats and recipes from Global.wad's items bin, League stands in Isaac shops
  (recipe discount, basic items never sell out), free legendaries in some treasure/boss rooms, actives on keys 1-6,
  right-click a slot to sell. Stats plug into the kit through `LI.bonusAd`, `LI.itemHp`, `LI.stat("as")`,
  `LI.haste()` (cooldowns tick faster), `LI.msMult`, `LI.mitigate`. The overlay draws the inventory
  (`native.item/itemtip/gold`) and shop tooltips (`native.worldtip`); `native.hit()` reports inventory slots as 7-12.
- **League item effects** (`mod/league_effects.lua`, loaded by the LI block): every passive, active and tooltip, with
  the rules for what "champions", allies, armor and magic damage mean in Isaac at the top of the file. The kits' damage
  functions (`T.damage`, `bladeHit`, `kgHit`, `xrHit`) multiply by `LI.amp` and then call `LI.onHit`; attacks go through
  `LI.autoDamage` and `LI.onAutoHit`, crowd control through `LI.onCc`, damage taken through `LI.blockHit`,
  `LI.mitigate`, `LI.beforeDamage` and `LI.afterDamage`. If the file fails to load, items still give their stats.
- **Mapping before calibration**: Lua sends Isaac's screen size in points (`native.screen`), so the model is placed
  correctly before the mouse has moved.

## Champion toolkit
Aatrox, Pyke, Kog'Maw and Xerath are hand-written in `main.lua`. Every later champion is one file,
`mod/champions/<champ>.lua`, that gets the toolkit as `...` and calls `T.define(key, def)`: base stats, mana, clips,
attacks, passive and Q/W/E/R as data (League's DataValues and SpellCalculations become `dv` and `calc`, so tooltips
and damage read the same numbers), with kit-specific hooks where a spell does something the toolkit has no kind for.
The toolkit (`main.lua`, the "Champion toolkit" section, inside a `do` block because of the 200-local limit) does the
rest: casting (cooldowns with haste, charges, recasts, cast times), missiles, zones, dashes, channels, buffs, shields,
empowered autos, crowd control, indicators, the ability bar and tooltips. The DLL reads the files
(`IsaacLeagueNative.listdir("champions", ".lua")` and `include`) because AB+ has no mod-relative `require`.
A new champion: `python scripts/add_champion.py <champ>`, then `python scripts/champ_lua.py <champ>`, finish the TODOs,
run `python scripts/league_text.py take mod/champions/<champ>.lua` (League's words must not be committed) and
`python scripts/smoke_test.py <champ>`.
