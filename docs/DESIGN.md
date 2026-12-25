# Design: Aatrox in Afterbirth+

Status: draft for Ryan to review. Numbers are starting points to tune in play.

## 1. Controls (League scheme)

| Input | Does | How (Afterbirth+ API) |
|---|---|---|
| Right-click ground | Move to that point | `Input.IsMouseBtnPressed(1)` + `Input.GetMousePosition(true)`; steer by overriding `ACTION_LEFT/RIGHT/UP/DOWN` values in `MC_INPUT_ACTION`, so Speed items still apply |
| Right-click enemy | Walk into range and auto-attack | Same, plus a target lock; auto-attack fires when in range. An enemy made of several parts (worms, Mom, Mega Satan) is one target |
| Q / W / E / R | Abilities, aimed at the cursor (quick cast) | `Input.IsButtonTriggered(Keyboard.KEY_Q, 0)` etc. |
| S | Stop | Clears the move target |
| Ctrl + Q/W/E/R | Rank up that ability with a skill point | League's level-up shortcut |
| G | Isaac active item (Space is League's centre camera) | `ACTION_ITEM` remapped |
| D | Place bomb (was E) | `MC_INPUT_ACTION` on `ACTION_BOMB`: true only while D is pressed |
| F | Use card/pill (was Q) | same on `ACTION_PILLCARD` |
| Left Ctrl | Drop (unchanged) | vanilla |
| WASD, arrow keys | Blocked | `MC_INPUT_ACTION` returns 0/false for movement and shooting actions from the keyboard |
| R (hold) | Normally restarts the run, so it is blocked | `ACTION_RESTART` returns false; restart moves to holding Backspace |

Because WASD is Isaac's movement and Q/E/R are its card/bomb/restart keys, the mod takes over every vanilla action in
`MC_INPUT_ACTION` and re-emits the ones we keep from our own keys. Nothing needs rebinding in the game options.

A custom cursor sprite is drawn in `MC_POST_RENDER` at `GetMousePosition(false)`, with a ground marker on right-click,
League style. Controller support is out of scope for now.

## 2. Aatrox's kit in Isaac

Implemented in `mod/main.lua` ("Aatrox's kit" section), which also explains how League levels, AD and healing map onto
Isaac. All numbers come from `aatrox.json`; only the hitbox shapes (Q lengths/widths, W tether radius) are from the wiki.
The text below is the original design.

Vanilla tears are turned off (shoot actions blocked). Aatrox only deals damage through his blade.

**Auto-attack.** Short melee swing at the locked target. Rate comes from the Tears stat.

**Passive: Deathbringer Stance.** Every ~8 s (shorter with Tears), his next auto-attack reaches further and deals
bonus damage equal to a % of the enemy's max HP, then fills the Blood Well (see section 4). Against bosses the % is
capped so it doesn't trivialise them. Each blade hit shortens the timer.

**Q: The Darkin Blade.** Three casts within a ~4 s window, then the full cooldown starts.
- Q1: long forward slash. Q2: shorter, wider slash. Q3: overhead slam in a circle in front of him.
- Each cast has a "sweet spot" at the far edge: more damage and a knock-up. Isaac has no airborne state, so a
  knock-up is a short stun (`AddFreeze`) plus a hop drawn with a render offset.
- Hit detection: we spawn our own blade effect and test enemies with `Isaac.FindInRadius` against a rectangle/circle.

**W: Infernal Chains.** Skillshot chain toward the cursor. On hit: damage and a slow (`AddSlowing`). If the enemy is
still inside the chain's area after 1.5 s, it is pulled to the centre and hit again. Bosses aren't pulled; they take
the second hit and a longer slow.

**E: Umbral Dash.** Short dash toward the cursor. It can be cast during Q to reposition between slashes, which is the
core League combo. Passive: blade damage heals into the Blood Well.

**R: World Ender.** For ~10 s he grows (sprite scale), gains damage and movement speed, his healing is boosted, and
non-boss enemies nearby are feared (`AddFear`). Clearing a room or killing a champion enemy while R is up extends it.
League's "champions" map neatly onto Isaac's champion enemies and bosses.

Cooldowns are shown as four ability icons above the bottom of the screen, drawn in `MC_POST_RENDER`.

## 2b. Kog'Maw's kit in Isaac

Implemented in `mod/main.lua` ("Kog'Maw" section). Numbers from `kogmaw.json` (patch 16.23), tooltips from League's
`lol.stringtable`. Isaac has no ability power, armor or magic resist, so his AP ratios use his bonus AD (damage ups)
and Caustic Spittle's shred makes the target take that much more damage from him. He uses League mana.

**Auto-attack.** Ranged (500 units): after the wind-up a spit flies to the target at 1800 units/s and deals damage on
arrival. Attack speed grows with his level and Caustic Spittle's passive.

**Passive: Icathian Surprise.** At 0 HP he keeps running for 4 s (ghosted, 10% to 40% move speed, no attacks or
spells, hits ignored), then explodes for 140-650 true damage around him; only then does Isaac's death run, so extra
lives still work. The explosion radius is not in the client data (275 units, our pick).

**Q: Caustic Spittle.** Passive attack speed. Active: a spit that hits the first enemy for magic damage and shreds it
for 4 s.

**W: Bio-Arcane Barrage.** 8 s of extra attack range and % max health magic damage on his attacks (capped at 100
against enemies that aren't bosses or champions).

**E: Void Ooze.** A wave that damages everything it passes and leaves a trail that slows for 3 s.

**R: Living Artillery.** Lands in an area after a short delay (1.1 s, not in the client data); more damage the less
health the target has left, double below 40%. Each shot within 8 s costs 40 more mana, up to 400.

Effects are his own League particle systems (`scripts/export_vfx.py --champ kogmaw`).

## 2c. Xerath's kit in Isaac

Implemented in `mod/main.lua` ("Xerath" section). Numbers from `xerath.json` (patch 16.23), tooltips from League's
`lol.stringtable`. As with Kog'Maw, his AP ratios use his bonus AD and he uses League mana (400 + 22 per level).

**Auto-attack.** Ranged (525 units): an arcane bolt that flies at 2000 units/s; attack speed grows with his level.

**Passive: Mana Surge.** Every 16 s his next attack that lands restores mana (30 at level 1, rising by League's
level breakpoints), double against bosses and champion enemies. Every enemy that dies takes 3.5 s off the cooldown.

**Q: Arcanopulse.** Hold Q to charge: range grows from 750 to 1500 over 1.5 s while he slows himself 20%, plus 10%
every 0.5 s up to 50%. Release fires a 145-wide beam after 0.5 s that hits everything in the line. Holding past
3 s cancels it and refunds half the mana.

**W: Eye of Destruction.** A blast lands 0.5 s after the cast (250 radius). The 100-unit centre deals 1.667x damage
and slows 55-85% decaying to the normal 25% over 2.5 s.

**E: Shocking Orb.** Hits the first enemy and stuns it for 0.5 s + 0.17 s per 100 units between him and it, clamped
to 0.75-2.25 s (our reading of the bin's StunScaling values).

**R: Rite of the Arcane.** Press R to root himself for up to 10 s; each further R press fires a shell at the cursor
(3/4/5/6 shots, 0.6 s apart, 0.6 s to land, 200 radius). Each boss or champion enemy hit adds damage to the later
shells. A right-click move order ends it early; if he fires none, half the cooldown comes back.

Effects are his own League particle systems (`scripts/export_vfx.py --champ xerath`), including the skin's idle
arcane bonds between his floating stones, spawned joint to joint with the native `vfxlink`.

## 3. How Isaac items map onto the kit

General rule: **everything an item does to tears, it does to the blade instead**, and every stat has a League
meaning. Items with their own behaviour (familiars, orbitals, actives, pickups) work unchanged.

### Stats
| Isaac stat | Aatrox meaning |
|---|---|
| Damage | Blade damage (AD). All abilities scale from it |
| Tears (fire delay) | Attack speed for autos, plus ability haste (shorter cooldowns, faster passive) |
| Range | Q length and where the sweet spot sits; W chain length |
| Shot speed | Swing speed and W chain travel speed |
| Speed | Movement speed (works automatically through the movement override) |
| Luck | Proc chance for tear effects, as in Isaac |
| Flight | Flies over gaps, same as Isaac |

### Tear effects on blade hits
Read `player.TearFlags` and apply the matching status on every blade hit: poison, slow, freeze (petrify), charm,
fear, confusion, burn, knockback and the rest through the `Entity:Add*` calls. Homing becomes aim assist on Q and W.
Piercing and spectral are already true for a sweep. Split and explosive effects trigger on Q sweet-spot hits only, so
Q3 doesn't explode six times.

### Tear-replacing items (hand-built, one module each)
| Item | Aatrox version |
|---|---|
| Brimstone | Q slashes fire short blood beams forward |
| Technology | W becomes a laser chain |
| Tech X | Q3 slam leaves a laser ring |
| Mom's Knife | Auto-attacks throw the blade like the knife; Q is unchanged |
| Dr. Fetus | W's chain plants a bomb on whatever it hits |
| Epic Fetus | R's start drops a rocket at the cursor |
| Ipecac | Q3 slam is an explosion crater (with Ipecac's damage) |
| Ludovico Technique | The blade floats at the cursor and auto-swings there |
| Monstro's Lung, Chocolate Milk, Cursed Eye | Charge-up items: hold Q to charge a stronger Q1 |
| The Inner Eye, 20/20, Mutant Spider | Each Q cast hits twice/three/four times at lower damage |

Anything not on this list falls back to the generic rule (stats + flags). New items get added to the table as we
test them.

### Health, levels and XP (League style)
Isaac's hearts are replaced by a League HP bar (650 + 114 per level for Aatrox; every extra heart container adds
108 HP). Hits are converted to League damage (one half heart = 54 HP x a floor multiplier, +12% per floor) and come
off a shield first, then HP. Isaac's heart HUD and minimap are hidden by transparent overrides in
`mod/resources/gfx/ui/`; the overlay draws League's HP bar and minimap instead. Red hearts heal, soul/black hearts
become a shield, and at 0 HP Isaac's own death (and revive items) take over. Healing (passive, Q sweet spots, R)
goes straight into HP.

Aatrox starts each run at level 1 and earns XP from kills (League's curve: 180 + 100 x level to the next level).
Each level gives one skill point; hold **Ctrl + Q/W/E/R** or click the gold arrow above the ability to rank it up (R at 6/11/16, basics max 5, rank n
needs level 2n-1). Hovering an ability on the bar shows its tooltip with the current numbers.

### Actives, batteries, transformations
- Isaac's active item is on G (Space centres the camera, as in League), so you keep both systems.
- Battery items (The Battery, 9 Volt, Car Battery) also shorten Aatrox's cooldowns.
- Transformations keep their vanilla effects. Leviathan also gives R its darkin wings, purely as flavour.

## 4. Open questions for Ryan
- Do these key choices (D bomb, F card/pill, Backspace restart) feel right?
- How hard should %max-HP damage hit bosses?
- What format are your extracted League sprites in (PNG icons, splash art, 3D models)? That decides the art pipeline.
